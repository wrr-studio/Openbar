// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import ApplicationServices
import Darwin
import Foundation

/// Alacritty on the Mac (#326). One Alacritty process owns every window, and
/// a window is one shell. On the Mac the `ALACRITTY_WINDOW_ID` in the shell's
/// environment is the address of the window object inside Alacritty, which
/// nothing outside it can look up, so the window is found by its title: the
/// island saves the title on Alacritty's own title stack, names the window
/// with a mark through the session's terminal device, finds the one window
/// bearing that mark (Accessibility), and gives the title back. Open raises
/// that window; a reply raises it, checks it has the keyboard before every
/// step, pastes (⌘V) and presses Return, then puts the clipboard and the app
/// that was in front back. Nothing is typed when the window can't be told
/// apart or loses the keyboard on the way.
enum ClaudeAlacritty {
    /// What the shell's environment holds in any Alacritty window.
    static let windowVariable = "ALACRITTY_WINDOW_ID"

    // MARK: Which process is Alacritty

    /// Whether the session runs in Alacritty: the nearest app above it is
    /// Alacritty. A program started from Alacritty that is an app itself
    /// (an editor) keeps the variable but is the nearer app, so it wins.
    static func app(above pid: Int32,
                    parent: (Int32) -> Int32? = AgentHookProcess.parent(of:),
                    name: (Int32) -> String? = processName,
                    isApp: (Int32) -> Bool = isRegularApp) -> Int32? {
        var current = pid
        for _ in 0..<12 {
            guard let next = parent(current), next > 1 else { return nil }
            if isAlacritty(name(next)) { return next }
            if isApp(next) { return nil }
            current = next
        }
        return nil
    }

    static func isAlacritty(_ name: String?) -> Bool { name?.lowercased() == "alacritty" }

    static func processName(_ pid: Int32) -> String? {
        var name = [CChar](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        guard proc_name(pid, &name, UInt32(name.count)) > 0 else { return nil }
        return String(cString: name)
    }

    private static func isRegularApp(_ pid: Int32) -> Bool {
        NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular
    }

    // MARK: The window, by a mark in its title

    /// The bytes that save the title on Alacritty's title stack and show the mark.
    static func markSequence(_ mark: String) -> String { "\u{1B}[22t\u{1B}]2;\(mark)\u{07}" }
    /// Gives the saved title back.
    static let restoreSequence = "\u{1B}[23t"

    static func newMark() -> String { "openbar-\(UUID().uuidString.prefix(12).lowercased())" }

    /// The index of the one window bearing the mark; nil for none or several.
    static func window(marked mark: String, titles: [String]) -> Int? {
        let found = titles.indices.filter { titles[$0] == mark }
        return found.count == 1 ? found[0] : nil
    }

    /// Writes to the session's terminal device: what the terminal shows, not
    /// what the program reads, so the session never sees it. Warp's tabs are
    /// told apart the same way (#325).
    static func write(_ text: String, tty: String) -> Bool {
        guard tty.hasPrefix("/dev/tty") else { return false }
        let descriptor = open(tty, O_WRONLY | O_NOCTTY | O_NONBLOCK)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        let bytes = Array(text.utf8)
        return bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) } == bytes.count
    }

    /// The Alacritty window showing the terminal device `tty`.
    static func window(tty: String, app: Int32) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let element = AXUIElementCreateApplication(app)
        AXUIElementSetMessagingTimeout(element, 0.5)
        let mark = newMark()
        guard write(markSequence(mark), tty: tty) else { return nil }
        defer { _ = write(restoreSequence, tty: tty) }
        let deadline = Date().addingTimeInterval(0.8)
        repeat {
            let windows = self.windows(of: element)
            if let index = window(marked: mark, titles: windows.map(title)) { return windows[index] }
            usleep(20_000)
        } while Date() < deadline
        AppAccess.report(pid: app)
        return nil
    }

    static func windows(of app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    static func title(_ window: AXUIElement) -> String {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value)
        return value as? String ?? ""
    }

    static func focusedWindow(of app: Int32) -> AXUIElement? {
        let element = AXUIElementCreateApplication(app)
        AXUIElementSetMessagingTimeout(element, 0.5)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    /// Alacritty is the app in front and the window is its focused one.
    static func hasKeyboard(_ window: AXUIElement, app: Int32) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app,
              let focused = focusedWindow(of: app) else { return false }
        return CFEqual(focused, window)
    }

    /// Whether the session's window is the one in front (#210); nil when
    /// that can't be told.
    static func shown(pid: Int32, tty: String) -> Bool? {
        guard let app = app(above: pid) else { return nil }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app else { return false }
        guard let window = window(tty: tty, app: app) else { return nil }
        return hasKeyboard(window, app: app)
    }

    enum Key: Equatable {
        case enter, interrupt, down, space, escape, tab
        /// Ctrl-U, with the Control key held (#309).
        case clearRow
        case text(String)
    }

    /// Plays the steps, and stops at the first one that finds the window no
    /// longer in front: what is not sure is not typed.
    static func play(_ steps: [ClaudeTypingStep], typist: ClaudeAlacrittyTypist) -> Bool {
        for step in steps {
            guard typist.inFront() else { return false }
            let done: Bool
            switch step {
            case .paste(let text): done = typist.paste(text)
            case .enter: done = typist.press(.enter)
            case .interrupt: done = typist.press(.interrupt)
            case .wait(let seconds):
                typist.wait(seconds)
                done = true
            case .keys(let keys):
                done = keys.allSatisfy { key in
                    typist.inFront() && typist.press(self.key(key))
                }
            }
            guard done else { return false }
        }
        return true
    }

    static func key(_ key: ClaudeKey) -> Key {
        switch key {
        case .down: return .down
        case .space: return .space
        case .escape: return .escape
        case .tab: return .tab
        case .digit(let number): return .text(String(number))
        case .letter(let letter): return .text(String(letter))
        case .shiftTab: return .text(ClaudeKey.shiftTab.bytes)
        case .clearRow: return .clearRow
        }
    }
}

/// What an Alacritty reply needs of the keyboard, the clock and the window.
protocol ClaudeAlacrittyTypist {
    func paste(_ text: String) -> Bool
    func press(_ key: ClaudeAlacritty.Key) -> Bool
    func wait(_ seconds: Double)
    /// Whether the session's window still has the keyboard.
    func inFront() -> Bool
}
