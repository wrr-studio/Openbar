// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import ApplicationServices
import Foundation

/// Open and a reply in Warp (#325): see `ClaudeWarp`.
extension ClaudeWarp {
    // MARK: Open

    /// Opens the pane's focus link in the very Warp the session runs in, and
    /// waits until Warp is in front. Warp then shows the pane's window with
    /// its tab selected and the pane focused.
    static func bringForward(_ pane: ClaudeWarpPane, app: NSRunningApplication) -> Bool {
        guard let location = app.bundleURL else { return false }
        // Openbar holds no activation to hand over unless it takes it first.
        DispatchQueue.main.sync { ActivationHandoff.yield(to: app) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let opened = DispatchSemaphore(value: 0)
        let result = OpenResult()
        NSWorkspace.shared.open([pane.focus], withApplicationAt: location, configuration: configuration) { _, error in
            result.set(error == nil)
            opened.signal()
        }
        guard opened.wait(timeout: .now() + 3) == .success, result.value else { return false }
        let deadline = Date().addingTimeInterval(1.5)
        while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
            guard Date() < deadline else { return false }
            usleep(20_000)
        }
        return true
    }

    private final class StopReason: @unchecked Sendable {
        var reason: ClaudeTabDoubt.Reason?
    }

    private final class OpenResult: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = false
        var value: Bool {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }

        func set(_ value: Bool) {
            lock.lock()
            stored = value
            lock.unlock()
        }
    }

    /// Brings the session's pane forward; false when Warp can't be reached.
    static func focus(_ pane: ClaudeWarpPane, pid: Int32) -> Bool {
        guard let app = runningApp(for: pane, pid: pid) else { return false }
        return bringForward(pane, app: app)
    }

    /// Types the steps into the session's pane, then puts the title, the
    /// clipboard and the app that was in front back.
    static func send(_ steps: [ClaudeTypingStep], to pane: ClaudeWarpPane, pid: Int32) -> ClaudeReplyFailure? {
        // The island stays open through Warp coming forward, to say why if nothing is typed.
        beginReply()
        defer { endReply() }
        ClaudeAlacritty.typing.lock()
        defer { ClaudeAlacritty.typing.unlock() }
        guard AXIsProcessTrusted(), let app = runningApp(for: pane, pid: pid) else { return .unreachable }
        switch inForeground(pid: pid) {
        case true?: break
        case false?: return doubt(.taken)
        case nil: return .unreachable
        }
        let previous = NSWorkspace.shared.frontmostApplication
        defer {
            if let previous, previous.processIdentifier != app.processIdentifier, !previous.isTerminated {
                _ = DispatchQueue.main.sync {
                    ActivationHandoff.yield(to: previous)
                    return previous.activate(options: [])
                }
            }
        }
        // A clipboard that can't be read whole is not pasted through: it couldn't be put back.
        guard let saved = ClaudeAlacritty.Clipboard.save() else { return .unreachable }
        guard bringForward(pane, app: app) else {
            AppAccess.report(pid: app.processIdentifier)
            return doubt(.notShown)
        }
        marking.lock()
        defer { marking.unlock() }
        let mark = ClaudeAlacritty.newMark()
        guard ClaudeAlacritty.write(ClaudeAlacritty.markSequence(mark), tty: pane.tty) else { return .unreachable }
        defer { _ = ClaudeAlacritty.write(ClaudeAlacritty.restoreSequence, tty: pane.tty) }
        switch settle(mark, app: app.processIdentifier, retitle: {
            _ = ClaudeAlacritty.write(retitleSequence(mark), tty: pane.tty)
        }) {
        case .focused: break
        case .several: return doubt(.several)
        case .none, .elsewhere: return doubt(.notShown)
        }
        let session = pid
        let warp = app.processIdentifier
        // Before every step: the session still reads its tab, and its window alone has the mark and the keyboard.
        let tty = pane.tty
        // What stopped the typing, to say why.
        let stopped = StopReason()
        let typed = ClaudeAlacritty.play(steps, typist: ClaudeAlacritty.Keyboard(app: warp) {
            guard inForeground(pid: session) == true else { stopped.reason = .taken; return false }
            let found = remarked(mark, tty: tty, app: warp)
            if found != .focused { stopped.reason = found == .several ? .several : .notShown }
            return found == .focused
        })
        ClaudeAlacritty.Clipboard.restore(saved)
        return typed ? nil : stopped.reason.map(doubt) ?? .unreachable
    }
}
