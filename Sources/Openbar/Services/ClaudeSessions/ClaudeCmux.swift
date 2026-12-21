// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import Darwin
import Foundation

/// A cmux terminal a session runs in (#327): the surface and workspace cmux
/// names in the environment of every shell it starts, the socket it listens
/// on, and the cmux app above the session.
struct ClaudeCmuxSurface: Equatable {
    /// The terminal (`CMUX_SURFACE_ID`): a UUID that stays the terminal's
    /// when it moves to another pane or workspace.
    let surface: String
    /// Its workspace when the shell started (`CMUX_WORKSPACE_ID`).
    let workspace: String
    /// cmux's control socket (`CMUX_SOCKET_PATH`).
    let socket: String?
    /// The app's identifier (`CMUX_BUNDLE_ID`): a nightly or a debug build
    /// has one of its own. The app found above the session says it last.
    var bundle: String
    /// The cmux process above the session; 0 until it is found, which is
    /// what makes the surface the session's own.
    var app: Int32 = 0

    /// The variables a session's environment is read for.
    static let keys = ["CMUX_SURFACE_ID", "CMUX_WORKSPACE_ID", "CMUX_SOCKET_PATH", "CMUX_BUNDLE_ID"]

    init?(environment: [String: String]) {
        guard let surface = environment["CMUX_SURFACE_ID"].flatMap(Self.uuid),
              let workspace = environment["CMUX_WORKSPACE_ID"].flatMap(Self.uuid) else { return nil }
        self.surface = surface
        self.workspace = workspace
        let socket = environment["CMUX_SOCKET_PATH"] ?? ""
        self.socket = socket.hasPrefix("/") && !socket.contains("\n")
            && socket.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) ? socket : nil
        let bundle = environment["CMUX_BUNDLE_ID"] ?? ""
        self.bundle = ClaudeCmux.isBundle(bundle) ? bundle : ClaudeCmux.bundle
    }

    init(surface: String, workspace: String, socket: String?, bundle: String = ClaudeCmux.bundle, app: Int32 = 0) {
        self.surface = surface
        self.workspace = workspace
        self.socket = socket
        self.bundle = bundle
        self.app = app
    }

    /// A UUID, as cmux writes it (upper case), or nil.
    static func uuid(_ text: String) -> String? {
        UUID(uuidString: text)?.uuidString
    }
}

/// Reaches a session in cmux (cmux.com, manaflow-ai/cmux), a Mac terminal
/// built on Ghostty's engine with workspaces down the side, panes and tabs.
///
/// cmux answers on a socket, one JSON request per line, but only processes
/// started in its own terminals by default ("cmux processes only"); with
/// "Automation mode" in its Settings it takes other apps of the same user
/// too. Where the socket turns the island away, cmux's AppleScript does the
/// same, with the Automation permission macOS asks for once, as for
/// Terminal, iTerm2 and Ghostty. Both name a terminal by the surface id the
/// session's environment holds, so a reply never depends on what is in front.
enum ClaudeCmux {
    static let bundle = "com.cmuxterm.app"

    /// cmux's own identifier, a nightly's (`com.cmuxterm.app.nightly`) or
    /// a debug build's.
    static func isBundle(_ id: String?) -> Bool {
        guard let id else { return false }
        return id == bundle || id.hasPrefix(bundle + ".")
    }

    // MARK: Which process is cmux

    /// The cmux process the session runs under: cmux starts each terminal's
    /// shell itself, through `login`, so it is the nearest app above the
    /// session, whether it shows in the Dock or only in the menu bar. An app
    /// started from a cmux terminal (an editor, another terminal) keeps the
    /// variables but is the nearer app; a tmux, zellij or Herdr started in
    /// one runs its own server, whose panes are that one's. The session has
    /// to be on the surface's own terminal device, the one of the process
    /// cmux started: a program with terminals of its own (an editor's
    /// terminal, GNU screen) runs the session on another, which a paste into
    /// the surface wouldn't reach.
    static func app(above pid: Int32,
                    parent: (Int32) -> Int32? = parent(of:),
                    app: (Int32) -> (bundle: String, regular: Bool)? = runningApp,
                    isServer: (Int32) -> Bool = isMultiplexerServer,
                    device: (Int32) -> Int32? = device(of:)) -> Int32? {
        var current = pid
        for _ in 0..<32 {
            guard let next = parent(current), next > 1 else { return nil }
            if let found = app(next) {
                if isBundle(found.bundle) {
                    guard let own = device(pid), own == device(current) else { return nil }
                    return next
                }
                if found.regular { return nil }
            }
            if isServer(next) { return nil }
            current = next
        }
        return nil
    }

    /// The parent of any process, `login` too: it runs as root, and
    /// `proc_pidinfo` tells another user nothing about it, while the kernel's
    /// process table does.
    static func parent(of pid: Int32) -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid,
              info.kp_eproc.e_ppid > 1 else { return nil }
        return info.kp_eproc.e_ppid
    }

    /// The controlling terminal's device of any process (`login`'s too, see
    /// `parent(of:)`); nil without one.
    static func device(of pid: Int32) -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid,
              info.kp_eproc.e_tdev != -1, info.kp_eproc.e_tdev != 0 else { return nil }
        return info.kp_eproc.e_tdev
    }

    /// An app's identifier and whether it is a regular one (in the Dock);
    /// nil for a process that is no app.
    static func runningApp(_ pid: Int32) -> (bundle: String, regular: Bool)? {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        return (app.bundleIdentifier ?? "", app.activationPolicy == .regular)
    }

    /// A tmux, zellij or Herdr server, which a cmux terminal's shell never runs under.
    static func isMultiplexerServer(_ pid: Int32) -> Bool {
        ClaudeHerdr.isOtherMultiplexer(pid: pid) || ClaudeHerdr.isServer(pid: pid)
    }

    /// The surface still runs the session: the cmux found above it is.
    static func holds(_ target: ClaudeCmuxSurface, pid: Int32) -> Bool {
        target.app > 1 && app(above: pid) == target.app
    }

    static func running(_ target: ClaudeCmuxSurface) -> NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: target.app), !app.isTerminated,
              isBundle(app.bundleIdentifier) else { return nil }
        return app
    }

    // MARK: The socket

    /// What a request came to.
    enum Answer {
        /// cmux did it; its `result`.
        case done([String: Any])
        /// cmux took the request and refused it (the surface is gone, say),
        /// or took it and didn't answer in time, when it may still act on it.
        case failed
        /// No socket, or one that turns the island away before reading the
        /// request ("cmux processes only", a password): AppleScript is tried.
        case closed
    }

    static func request(_ target: ClaudeCmuxSurface, _ method: String, _ params: [String: Any],
                        timeout: TimeInterval = 3) -> Answer {
        guard let socket = target.socket, ClaudeHerdr.ownSocket(socket),
              let body = try? JSONSerialization.data(withJSONObject: ["id": "openbar", "method": method, "params": params])
        else { return .closed }
        switch exchange(socket, body + Data([0x0A]), timeout: timeout) {
        case .unsent: return .closed
        case .unanswered: return .failed
        case .answered(let line): return answer(line)
        }
    }

    /// The error codes of a socket that doesn't take requests from the island.
    static let refusals: Set<String> = ["unauthorized", "unauthenticated", "authentication_required", "auth_required", "forbidden", "access_denied"]

    /// An answer line: `{"ok":true,"result":{…}}`, `{"ok":false,"error":{…}}`,
    /// or a line of plain text (`ERROR: Access denied …`) when the socket
    /// doesn't take requests from the island.
    static func answer(_ line: Data) -> Answer {
        guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let ok = object["ok"] as? Bool else { return .closed }
        guard ok else {
            let code = (object["error"] as? [String: Any])?["code"] as? String
            return code.map(refusals.contains) == true ? .closed : .failed
        }
        return .done(object["result"] as? [String: Any] ?? [:])
    }

    enum Exchange {
        /// Never written: no connection, or a write that didn't go through.
        case unsent
        /// Written, and no whole answer line came in time.
        case unanswered
        case answered(Data)
    }

    /// One request line and its one answer line over cmux's socket.
    static func exchange(_ path: String, _ request: Data, timeout: TimeInterval) -> Exchange {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return .unsent }
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var wait = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return .unsent }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return .unsent }
        let sent = request.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        // Part of a line is no request: cmux acts on whole lines only.
        guard sent == request.count else { return .unsent }
        let deadline = Date().addingTimeInterval(timeout)
        var answer = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while Date() < deadline, answer.count < 8 << 20 {
            let count = read(fd, &chunk, chunk.count)
            guard count > 0 else { break }
            answer.append(contentsOf: chunk.prefix(count))
            if let end = answer.firstIndex(of: 0x0A) { return .answered(answer.prefix(upTo: end)) }
        }
        // A plain-text refusal closes the connection after its line; one
        // without its line break is still a whole answer.
        if !answer.isEmpty, answer.allSatisfy({ $0 != 0 }), !answer.starts(with: Data("{".utf8)) {
            return .answered(answer)
        }
        return .unanswered
    }

    // MARK: Reply and keys

    static func send(_ steps: [ClaudeTypingStep], to target: ClaudeCmuxSurface, pid: Int32) -> ClaudeReplyFailure? {
        guard holds(target, pid: pid) else { return .unreachable }
        return play(steps, to: target)
    }

    /// Types the steps into the surface through the socket, or, when the
    /// socket turns the island away before anything is typed, through
    /// AppleScript (`script`).
    static func play(_ steps: [ClaudeTypingStep], to target: ClaudeCmuxSurface,
                     script: ([ClaudeTypingStep], ClaudeCmuxSurface) -> ClaudeReplyFailure? = sendWithScript) -> ClaudeReplyFailure? {
        var first = true
        for step in steps {
            let answer: Answer
            switch step {
            case .wait(let seconds):
                Thread.sleep(forTimeInterval: seconds)
                continue
            case .paste(let text):
                // Ghostty's paste: bracketed when the program asked for it,
                // so line breaks stay text. Nothing is pressed after it.
                answer = request(target, "terminal.paste", ["surface_id": target.surface, "text": text, "submit_key": "none"])
            case .enter:
                answer = request(target, "surface.send_key", ["surface_id": target.surface, "key": "enter"])
            case .interrupt:
                answer = request(target, "surface.send_key", ["surface_id": target.surface, "key": "ctrl+c"])
            case .keys(let keys):
                // As typed: the arrow's escape sequence, digits and letters.
                answer = request(target, "surface.send_text", ["surface_id": target.surface, "text": keys.map(\.bytes).joined()])
            }
            switch answer {
            case .done: first = false
            case .failed:
                DiagnosticsLog.warn("sessions", "cmux took a reply step and failed it")
                return .unreachable
            // Turned away before anything was typed: AppleScript types it all.
            case .closed:
                DiagnosticsLog.info("sessions", first ? "cmux socket turned the reply away; typing it through AppleScript"
                                                      : "cmux socket closed in the middle of a reply")
                return first ? script(steps, target) : .unreachable
            }
        }
        return nil
    }

    static func sendWithScript(_ steps: [ClaudeTypingStep], to target: ClaudeCmuxSurface) -> ClaudeReplyFailure? {
        guard AppleScriptRunner.consentToAutomate(bundleID: target.bundle) else {
            DiagnosticsLog.warn("sessions", "Automation of \(target.bundle) not allowed: the reply was not typed")
            return .unreachable
        }
        let result = AppleScriptRunner.runDetailed(Scripts.type(steps, target: target))
        guard result.ok, result.output == "sent" else {
            DiagnosticsLog.warn("sessions", "AppleScript reply to \(target.bundle) failed (\(result.errorNumber.map(String.init) ?? "no error number"))")
            return .unreachable
        }
        return nil
    }

    // MARK: Open

    /// Brings cmux forward on the session's surface: its window, its
    /// workspace and its pane, and the surface selected among the pane's tabs.
    static func focus(_ target: ClaudeCmuxSurface, pid: Int32) -> Bool {
        guard holds(target, pid: pid), let app = running(target) else { return false }
        // cmux comes forward first: activated afterwards, it would bring back
        // the window that was in front. Openbar holds no activation to hand
        // over unless it takes it first.
        _ = DispatchQueue.main.sync {
            ActivationHandoff.yield(to: app)
            return app.activate(options: [])
        }
        // `surface.focus` selects the surface's workspace and pane, and makes
        // its window the key one when cmux has several. It never activates
        // cmux itself: cmux keeps socket commands from taking the focus.
        switch request(target, "surface.focus", ["surface_id": target.surface]) {
        case .done, .failed:
            return true
        case .closed:
            guard AppleScriptRunner.consentToAutomate(bundleID: target.bundle) else { return true }
            _ = AppleScriptRunner.run(Scripts.focus(target))
            return true
        }
    }

    // MARK: Which surface is in front (#210)

    /// Whether cmux shows the surface: it is the focused one of cmux's key
    /// window, or of cmux when no window is key. Asked once cmux is the app
    /// in front, with a window of it frontmost on screen; nil when cmux can't be
    /// asked (no socket and no Automation permission), which never puts a
    /// prompt in front of the person.
    static func shown(_ target: ClaudeCmuxSurface, timeout: TimeInterval = 1) -> Bool? {
        switch request(target, "system.identify", [:], timeout: timeout) {
        case .done(let result):
            guard let focused = result["focused"] as? [String: Any] else { return nil }
            guard (focused["surface_id"] as? String).flatMap(ClaudeCmuxSurface.uuid) == target.surface else { return false }
            guard case .done(let windows) = request(target, "window.list", [:], timeout: timeout) else { return nil }
            // cmux brought forward without a click can have no key window
            // (seen after unhiding it by script); with one window its focus is
            // then still the one in front, with several it can't be told.
            guard let key = keyWindow(windows) else { return windowCount(windows) == 1 ? true : nil }
            return sameID(key, focused["window_id"] as? String)
        case .failed:
            return nil
        case .closed:
            guard AppleScriptRunner.consentToAutomate(bundleID: target.bundle, ask: false) else { return nil }
            let result = AppleScriptRunner.run(Scripts.front(target, timeout: timeout))
            guard result.ok, let front = ClaudeCmuxSurface.uuid(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
            else { return nil }
            return front == target.surface
        }
    }

    /// The key window of a `window.list` answer.
    static func keyWindow(_ result: [String: Any]) -> String? {
        let windows = result["windows"] as? [[String: Any]] ?? []
        return windows.first { $0["key"] as? Bool == true }?["id"] as? String
    }

    /// Two of cmux's ids, a UUID in either case.
    static func sameID(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        return (ClaudeCmuxSurface.uuid(a) ?? a) == (ClaudeCmuxSurface.uuid(b) ?? b)
    }

    static func windowCount(_ result: [String: Any]) -> Int {
        (result["windows"] as? [[String: Any]] ?? []).count
    }

    // MARK: AppleScript

    /// cmux's AppleScript dictionary is Ghostty's: windows, tabs (cmux's
    /// workspaces) and terminals, whose ids are the surface ids.
    enum Scripts {
        static func focus(_ target: ClaudeCmuxSurface) -> String {
            """
            tell application id \(AppleScriptRunner.literal(target.bundle))
                focus terminal id \(AppleScriptRunner.literal(target.surface))
            end tell
            return "found"
            """
        }

        /// `input text` is Ghostty's paste, bracketed when the program asks
        /// for it; Ghostty's `text:` action types bytes as keys.
        static func type(_ steps: [ClaudeTypingStep], target: ClaudeCmuxSurface) -> String {
            let lines = steps.map { step -> String in
                switch step {
                case .paste(let text): "input text \(AppleScriptRunner.literal(text)) to theTerminal"
                case .wait(let seconds): "delay \(seconds)"
                case .enter: press(action("\r"))
                case .interrupt: press(action("\u{3}"))
                case .keys(let keys): press(action(keys.map(\.bytes).joined()))
                }
            }
            return """
            tell application id \(AppleScriptRunner.literal(target.bundle))
                set theTerminal to terminal id \(AppleScriptRunner.literal(target.surface))
                \(lines.joined(separator: "\n    "))
            end tell
            return "sent"
            """
        }

        /// `perform action` says whether cmux did it; a key it didn't take
        /// ends the reply as not sent.
        private static func press(_ action: String) -> String {
            "if not (perform action \(AppleScriptRunner.literal(action)) on theTerminal) then return \"missing\""
        }

        /// The surface cmux's front window has focused.
        static func front(_ target: ClaudeCmuxSurface, timeout: TimeInterval) -> String {
            """
            with timeout of \(max(1, Int(timeout.rounded(.up)))) seconds
            tell application id \(AppleScriptRunner.literal(target.bundle)) to return id of focused terminal of selected tab of front window
            end timeout
            """
        }

        /// Ghostty's `text:` action for these bytes: its string escapes
        /// (`\r`, `\x1b`), and a backslash doubled.
        static func action(_ bytes: String) -> String {
            var text = "text:"
            for scalar in bytes.unicodeScalars {
                switch scalar {
                case "\\": text += "\\\\"
                case " "..."~": text.unicodeScalars.append(scalar)
                default:
                    guard scalar.value < 0x80 else { text.unicodeScalars.append(scalar); continue }
                    text += String(format: "\\x%02x", scalar.value)
                }
            }
            return text
        }
    }
}
