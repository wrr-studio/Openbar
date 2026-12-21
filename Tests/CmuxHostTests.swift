// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Darwin
import Foundation

/// cmux on the Mac (#327): which session is cmux's, what its socket is asked
/// and how it answers, and the AppleScript used when the socket turns the
/// island away.
enum CmuxHostTests {
    static let surface = "F47AB4B5-663A-4289-882C-D0A5D2EE8580"
    static let workspace = "4809193C-D027-44A6-86FF-72121406FB07"

    static func run(_ suite: TestSuite) {
        environment(suite)
        processes(suite)
        answers(suite)
        overTheSocket(suite)
        edges(suite)
        scripts(suite)
    }

    /// Edges of the surface, the answers and the fallback the tests above leave out.
    static func edges(_ suite: TestSuite) {
        let base = ["CMUX_SURFACE_ID": surface, "CMUX_WORKSPACE_ID": workspace]
        let long = "/" + String(repeating: "a", count: 120)
        suite.expect(ClaudeCmuxSurface(environment: base.merging(["CMUX_SOCKET_PATH": long]) { $1 })?.socket == nil
                     && ClaudeCmuxSurface(environment: base.merging(["CMUX_SOCKET_PATH": "/x\n/y.sock"]) { $1 })?.socket == nil
                     && ClaudeCmuxSurface(environment: base)?.socket == nil
                     && ClaudeCmuxSurface(environment: base)?.bundle == ClaudeCmux.bundle,
                     "a socket path too long for a unix socket, or with a line break, or none, is not taken")
        guard case .done(let empty) = ClaudeCmux.answer(Data(#"{"ok":true,"id":"o"}"#.utf8)), empty.isEmpty else {
            suite.expect(false, "an ok answer without a result is done")
            return
        }
        suite.expect(ClaudeCmux.Scripts.action("\u{7F}\u{E9}\t") == "text:\\x7f\u{E9}\\x09",
                     "DEL and controls are hex escapes, other letters stay as they are")

        guard let fake = FakeSocket(reply: { _ in "ERROR: Access denied" }) else {
            suite.expect(false, "a stand-in socket can be made")
            return
        }
        defer { fake.stop() }
        let target = ClaudeCmuxSurface(surface: surface, workspace: workspace, socket: fake.path)
        // Turned away: AppleScript gets the whole reply, waits included.
        var handed: [ClaudeTypingStep] = []
        let steps: [ClaudeTypingStep] = [.wait(0), .paste("a"), .wait(0), .enter]
        _ = ClaudeCmux.play(steps, to: target) { all, surface in
            handed = all
            return surface.surface == target.surface ? nil : .unreachable
        }
        suite.expect(handed == steps, "turned away, AppleScript is handed every step")
        // #210: a refusal of either question is can't tell.
        fake.reply = { _ in #"{"ok":false,"error":{"code":"x"},"id":"o"}"# }
        suite.expect(ClaudeCmux.shown(target) == nil, "a refused identify can't tell")
        fake.reply = { method in
            method == "system.identify"
                ? #"{"ok":true,"result":{"focused":{"surface_id":"\#(surface)","window_id":"W1"}},"id":"o"}"#
                : "ERROR: gone"
        }
        suite.expect(ClaudeCmux.shown(target) == nil, "an unanswered window list can't tell")
        fake.reply = { _ in #"{"ok":true,"result":{},"id":"o"}"# }
        suite.expect(ClaudeCmux.shown(target) == nil, "an identify without a focus can't tell")
    }

    static func environment(_ suite: TestSuite) {
        // As cmux 0.65 sets them: Ghostty's TERM_PROGRAM, a plain TERM.
        let cmux = ["CMUX_SURFACE_ID": surface, "CMUX_WORKSPACE_ID": workspace,
                    "CMUX_SOCKET_PATH": "/Users/x/.local/state/cmux/cmux.sock", "CMUX_BUNDLE_ID": "com.cmuxterm.app",
                    "TERM_PROGRAM": "ghostty", "TERM": "xterm-256color", "__CFBundleIdentifier": "com.cmuxterm.app"]
        let target = ClaudeCmuxSurface(environment: cmux)
        suite.expect(target?.surface == surface && target?.workspace == workspace && target?.bundle == "com.cmuxterm.app"
                     && target?.socket == "/Users/x/.local/state/cmux/cmux.sock" && target?.app == 0,
                     "cmux names the surface, its workspace, its socket and its app")
        var lower = cmux
        lower["CMUX_SURFACE_ID"] = surface.lowercased()
        suite.expect(ClaudeCmuxSurface(environment: lower)?.surface == surface, "a surface id is read in any case")
        var nightly = cmux
        nightly["CMUX_BUNDLE_ID"] = "com.cmuxterm.app.nightly"
        suite.expect(ClaudeCmuxSurface(environment: nightly)?.bundle == "com.cmuxterm.app.nightly", "a nightly is its own app")
        var foreign = cmux
        foreign["CMUX_BUNDLE_ID"] = "com.example.other"
        foreign["CMUX_SOCKET_PATH"] = "relative.sock"
        suite.expect(ClaudeCmuxSurface(environment: foreign)?.bundle == "com.cmuxterm.app"
                     && ClaudeCmuxSurface(environment: foreign)?.socket == nil,
                     "an identifier that isn't cmux's, or a socket path that isn't absolute, is not taken")
        let bad: [[String: String]] = [
            cmux.filter { $0.key != "CMUX_SURFACE_ID" }, cmux.filter { $0.key != "CMUX_WORKSPACE_ID" },
            cmux.merging(["CMUX_SURFACE_ID": "surface:3"]) { $1 }, cmux.merging(["CMUX_WORKSPACE_ID": ""]) { $1 },
        ]
        suite.expect(bad.allSatisfy { ClaudeCmuxSurface(environment: $0) == nil }, "without both ids there is no surface")
        suite.expect(ClaudeCmuxSurface.keys.allSatisfy(ClaudeSessionHosts.hostKeys.contains)
                     && !ClaudeSessionHosts.hostKeys.contains("CMUX_SOCKET_CAPABILITY"),
                     "the variables are read, and cmux's socket capability never is")

        let host = ClaudeSessionHosts.classify(bundle: "com.cmuxterm.app", tty: "/dev/ttys030", port: nil, environment: cmux)
        suite.expect(host == .cmux(target!), "a session in cmux is cmux's, not Ghostty's, whose TERM_PROGRAM it carries")
        var placed = target!
        placed.app = 93753
        let found = ClaudeSessionHost.cmux(placed)
        suite.expect(found.acceptsReplies && ClaudeTyping.takesKeys(found) && found.bundle == "com.cmuxterm.app"
                     && found.multiplexer == "cmux" && found.displayName == "cmux"
                     && UsageStatsSupport.terminalID(found) == "cmux" && UsageStatsSupport.appIDs["com.cmuxterm.app"] == "cmux",
                     "a cmux terminal takes replies and keys, with a cmux chip, and counts as cmux")

        // The innermost terminal wins: a multiplexer started in a cmux pane
        // keeps cmux's variables, and is asked first.
        var inTmux = cmux
        inTmux["TERM_PROGRAM"] = "tmux"
        inTmux["TMUX"] = "/private/tmp/tmux-501/default,4242,0"
        inTmux["TMUX_PANE"] = "%3"
        guard case .tmux = ClaudeSessionHosts.classify(bundle: "com.cmuxterm.app", tty: "/dev/ttys033", port: nil,
                                                        environment: inTmux) else {
            suite.expect(false, "a tmux in cmux is the inner terminal")
            return
        }
        var inZellij = cmux
        inZellij["ZELLIJ"] = "0"
        inZellij["ZELLIJ_SESSION_NAME"] = "work"
        inZellij["ZELLIJ_PANE_ID"] = "2"
        guard case .zellij = ClaudeSessionHosts.classify(bundle: nil, tty: nil, port: nil, environment: inZellij) else {
            suite.expect(false, "a zellij in cmux is the inner terminal")
            return
        }
        suite.expect(ClaudeSessionHost.tmux(ClaudeTmuxPane(tmux: "/t,4242,0", pane: "%3")!.with(outer: "com.cmuxterm.app"))
                     .displayName == "tmux in cmux", "a tmux in cmux is named with it")
        suite.expect(ClaudeTerminalApps.name(of: ClaudeTerminalApps.cmux) == "cmux", "cmux is named cmux")

        // A tmux with no terminal attached is attached again in a new cmux
        // workspace when cmux is where the sessions run: cmux runs a `.command`.
        var session = NotchSessionAgentTests.session("c", .idle, provider: .claude)
        session.host = found
        var tmuxed = session
        tmuxed.host = .tmux(ClaudeTmuxPane(tmux: "/t,4242,0", pane: "%3")!.with(outer: "com.cmuxterm.app"))
        suite.expect(ClaudeTerminalLauncher.preferred(from: [session]) == "com.cmuxterm.app"
                     && ClaudeTerminalLauncher.preferred(from: [tmuxed]) == "com.cmuxterm.app",
                     "attach lines open in cmux for sessions in cmux")
        var nightlySession = session
        nightlySession.host = .cmux(ClaudeCmuxSurface(surface: surface, workspace: workspace, socket: nil,
                                                      bundle: "com.cmuxterm.app.nightly", app: 93753))
        suite.expect(ClaudeTerminalLauncher.preferred(from: [nightlySession]) == "com.cmuxterm.app.nightly",
                     "a nightly cmux runs them too")
    }

    static func processes(_ suite: TestSuite) {
        // 500 (agent) → 400 (zsh) → 300 (login) → 200 (cmux) → 1
        // 700 (agent) → 650 (zsh) → 600 (tmux server) → 550 (tmux client) → 400
        // 800 (agent) → 760 (zsh) → 750 (an editor, an app) → 400
        let parents: [Int32: Int32] = [500: 400, 400: 300, 300: 200, 200: 1, 700: 650, 650: 600, 600: 1,
                                       550: 400, 800: 760, 760: 750, 750: 400]
        let apps: [Int32: String] = [200: "com.cmuxterm.app", 750: "com.microsoft.VSCode"]
        // Every process on the surface's terminal, but 900, which an editor's
        // own terminal (nvim's :terminal, Emacs's vterm) or GNU screen runs on.
        let parentsOf = parents.merging([900: 400]) { $1 }
        let device = { (pid: Int32) -> Int32? in pid == 900 ? 7 : 3 }
        let app = { (pid: Int32) in
            ClaudeCmux.app(above: pid, parent: { parentsOf[$0] }, app: { apps[$0].map { ($0, true) } },
                           isServer: { $0 == 600 }, device: device)
        }
        suite.expect(app(500) == 200, "a shell's program in cmux is cmux's")
        suite.expect(app(700) == nil, "a tmux started in cmux runs its own server, whose panes aren't cmux's")
        suite.expect(app(800) == nil, "an editor started from cmux is the nearer app")
        suite.expect(app(900) == nil, "a session on a terminal of a program in cmux isn't on the surface")
        let menuBarOnly = ClaudeCmux.app(above: 500, parent: { parents[$0] }, app: { $0 == 200 ? ("com.cmuxterm.app", false) : nil },
                                         isServer: { _ in false }, device: device)
        suite.expect(menuBarOnly == 200, "cmux in the menu bar only is still cmux")
        let noDevice = ClaudeCmux.app(above: 500, parent: { parents[$0] }, app: { apps[$0].map { ($0, true) } },
                                      isServer: { _ in false }, device: { _ in nil })
        suite.expect(noDevice == nil, "without a terminal device the surface can't be told to be the session's")
        suite.expect(ClaudeCmux.isBundle("com.cmuxterm.app") && ClaudeCmux.isBundle("com.cmuxterm.app.debug.tag")
                     && !ClaudeCmux.isBundle("com.cmuxterm.apple") && !ClaudeCmux.isBundle(nil),
                     "cmux is told by its identifier")
        let nightly = { (pid: Int32) in
            ClaudeCmux.app(above: pid, parent: { parents[$0] }, app: { ($0 == 200 ? "com.cmuxterm.app.nightly" : apps[$0]).map { ($0, true) } },
                           isServer: { _ in false }, device: { _ in 3 })
        }
        suite.expect(nightly(500) == 200, "a nightly cmux is cmux too")
        let target = ClaudeCmuxSurface(surface: surface, workspace: workspace, socket: nil)
        suite.expect(!ClaudeCmux.holds(target, pid: 500), "a surface whose cmux wasn't found is no one's")
        suite.expect(ClaudeCmux.device(of: 1) == nil, "launchd has no terminal")
        suite.expect(ClaudeCmux.parent(of: getpid()) == getppid() && ClaudeCmux.parent(of: 1) == nil,
                     "a process's parent comes from the kernel's process table")
    }

    static func answers(_ suite: TestSuite) {
        func answer(_ text: String) -> ClaudeCmux.Answer { ClaudeCmux.answer(Data(text.utf8)) }
        guard case .done(let result) = answer(#"{"result":{"surface_id":"S","window_id":"W"},"id":"openbar","ok":true}"#) else {
            suite.expect(false, "an ok answer is done")
            return
        }
        suite.expect(result["window_id"] as? String == "W", "an ok answer carries its result")
        guard case .failed = answer(#"{"ok":false,"error":{"code":"not_found","message":"Surface not found"},"id":"openbar"}"#),
              case .closed = answer("ERROR: Access denied - only processes started inside cmux can connect"),
              case .closed = answer("ERROR: Authentication required. Send auth <password> first."),
              // cmux in password mode answers JSON with `auth_required`: the island falls back to AppleScript.
              case .closed = answer(#"{"ok":false,"error":{"code":"auth_required","message":"Authentication required. Send auth <password> first."}}"#),
              case .closed = answer("") else {
            suite.expect(false, "a refusal is a failure; a socket that turns the island away is closed")
            return
        }
        let windows: [String: Any] = ["windows": [["id": "A", "key": false], ["id": "B", "key": true]]]
        suite.expect(ClaudeCmux.keyWindow(windows) == "B" && ClaudeCmux.keyWindow(["windows": [["id": "A", "key": false]]]) == nil,
                     "the key window is the one cmux marks so")
    }

    /// A stand-in for cmux's socket: answers each request line with `reply`
    /// and keeps what was asked.
    final class FakeSocket {
        let path: String
        private let server: Int32
        private let lock = NSLock()
        private var seen: [[String: Any]] = []
        /// The answer line; nil closes the connection without one.
        var reply: (String) -> String?

        init?(reply: @escaping (String) -> String?) {
            path = "/tmp/obcmux-\(getpid())-\(UInt32.random(in: 0...UInt32.max)).sock"
            self.reply = reply
            unlink(path)
            server = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard server >= 0 else { return nil }
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            withUnsafeMutableBytes(of: &address.sun_path) { raw in
                let bytes = Array(path.utf8)
                raw.copyBytes(from: bytes)
                raw[bytes.count] = 0
            }
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            guard bound == 0, listen(server, 8) == 0 else { close(server); return nil }
            chmod(path, 0o600)
            // Not named `server`: older Swift reads the closures above as
            // capturing this local before its declaration.
            let listening = server
            Thread.detachNewThread { [weak self] in
                while true {
                    let client = accept(listening, nil, nil)
                    guard client >= 0 else { return }
                    var line = Data()
                    var byte: UInt8 = 0
                    while read(client, &byte, 1) == 1, byte != 0x0A { line.append(byte) }
                    let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
                    let method = request["method"] as? String ?? ""
                    let text = self.flatMap { me -> String? in
                        me.lock.lock()
                        me.seen.append(request)
                        me.lock.unlock()
                        return me.reply(method)
                    }
                    if let text {
                        let out = Data((text + "\n").utf8)
                        _ = out.withUnsafeBytes { write(client, $0.baseAddress, $0.count) }
                    }
                    close(client)
                }
            }
        }

        var requests: [[String: Any]] {
            lock.lock()
            defer { lock.unlock() }
            return seen
        }

        func stop() {
            close(server)
            unlink(path)
        }
    }

    static func overTheSocket(_ suite: TestSuite) {
        guard let fake = FakeSocket(reply: { _ in #"{"ok":true,"result":{},"id":"openbar"}"# }) else {
            suite.expect(false, "a stand-in socket can be made")
            return
        }
        defer { fake.stop() }
        let target = ClaudeCmuxSurface(surface: surface, workspace: workspace, socket: fake.path)
        var scripted = 0
        let script: ([ClaudeTypingStep], ClaudeCmuxSurface) -> ClaudeReplyFailure? = { _, _ in scripted += 1; return nil }

        // A reply: one paste, Return; keys as they are typed.
        let steps = ClaudeTyping.steps("line one\nline two", images: ["/tmp/a b.png"], enterAfter: 0)
            .map { step -> ClaudeTypingStep in if case .wait = step { return .wait(0) } else { return step } }
        suite.expect(ClaudeCmux.play(steps + [.keys([.down, .digit(2), .letter("n")]), .interrupt], to: target, script: script) == nil
                     && scripted == 0, "a reply goes through the socket when cmux takes it")
        let sent = fake.requests
        let methods = sent.map { $0["method"] as? String ?? "" }
        let params = sent.map { $0["params"] as? [String: Any] ?? [:] }
        suite.expect(methods == ["terminal.paste", "terminal.paste", "surface.send_key", "surface.send_text", "surface.send_key"],
                     "images and text are pasted, Return and keys pressed")
        suite.expect(params.allSatisfy { $0["surface_id"] as? String == surface } && params[0]["text"] as? String == "/tmp/a b.png"
                     && params[1]["text"] as? String == "line one\nline two" && params[1]["submit_key"] as? String == "none"
                     && params[2]["key"] as? String == "enter" && params[3]["text"] as? String == "\u{1B}[B2n"
                     && params[4]["key"] as? String == "ctrl+c",
                     "every request names the session's surface, and the paste keeps its line breaks")

        // A socket that turns the island away before anything was typed: AppleScript types it all.
        fake.reply = { _ in "ERROR: Access denied - only processes started inside cmux can connect" }
        let marker = "cmux test \(UUID().uuidString)"
        DiagnosticsLog.info("tests", marker)
        suite.expect(ClaudeCmux.play(ClaudeTyping.steps("hi", enterAfter: 0), to: target, script: script) == nil && scripted == 1,
                     "turned away, the reply goes through AppleScript")
        let logged = DiagnosticsLog.shared.recentFiles(days: 1).last
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let afterMarker = logged.components(separatedBy: marker).dropFirst().joined()
        suite.expect(afterMarker.contains("cmux socket turned the reply away; typing it through AppleScript"),
                     "the turn to AppleScript is in the diagnostics log")
        // Each reply's line names the kind of host and the outcome, never the
        // surface, socket or device.
        suite.expect(ClaudeReplyFailure.logLine(host: .cmux(target), failure: nil) == "reply via cmux: sent"
                     && ClaudeReplyFailure.logLine(host: .terminal(tty: "/dev/ttys003"), failure: .askedFirst)
                        == "reply via terminal: askedFirst"
                     && ClaudeReplyFailure.logLine(host: .ide(bundle: "com.microsoft.VSCode", port: 4242), failure: .unreachable)
                        == "reply via ide: unreachable"
                     && ClaudeReplyFailure.logLine(host: .alacritty(tty: "/dev/ttys004"),
                                                failure: .unsure(ClaudeTabDoubt(reason: .several, terminal: "Warp")))
                        == "reply via alacritty: unsure (several)",
                     "a reply's log line says its route and outcome, nothing of the host's own")
        // A refusal (the surface is gone) is a failure, never typed again elsewhere.
        fake.reply = { _ in #"{"ok":false,"error":{"code":"not_found"},"id":"openbar"}"# }
        suite.expect(ClaudeCmux.play(ClaudeTyping.steps("hi", enterAfter: 0), to: target, script: script) == .unreachable
                     && scripted == 1, "a surface cmux doesn't know fails the reply")
        // Turned away after the paste went: the reply fails rather than pasting twice.
        fake.reply = { method in method == "terminal.paste" ? #"{"ok":true,"result":{},"id":"o"}"# : "ERROR: gone" }
        suite.expect(ClaudeCmux.play(ClaudeTyping.steps("hi", enterAfter: 0), to: target, script: script) == .unreachable
                     && scripted == 1, "half a reply is never typed again")
        // cmux read the paste and gave no answer: it may still paste it, so
        // nothing is typed again through AppleScript.
        fake.reply = { _ in nil }
        suite.expect(ClaudeCmux.play(ClaudeTyping.steps("hi", enterAfter: 0), to: target, script: script) == .unreachable
                     && scripted == 1, "a request cmux took and didn't answer is never typed again")
        // A refusal in JSON, as for a missing password, is cmux turning the island away.
        fake.reply = { _ in #"{"ok":false,"error":{"code":"unauthorized","message":"x"},"id":"o"}"# }
        suite.expect(ClaudeCmux.play(ClaudeTyping.steps("hi", enterAfter: 0), to: target, script: script) == nil
                     && scripted == 2, "a socket that wants a password hands the reply to AppleScript")

        // #210: the surface is the focused one of cmux's key window.
        let identify = #"{"ok":true,"result":{"focused":{"surface_id":"\#(surface)","window_id":"W1"}},"id":"o"}"#
        fake.reply = { method in
            method == "system.identify" ? identify
                : #"{"ok":true,"result":{"windows":[{"id":"W1","key":true},{"id":"W2","key":false}]},"id":"o"}"#
        }
        suite.expect(ClaudeCmux.shown(target) == true, "the focused surface of the key window is shown")
        fake.reply = { method in
            method == "system.identify" ? identify
                : #"{"ok":true,"result":{"windows":[{"id":"W1","key":false},{"id":"W2","key":true}]},"id":"o"}"#
        }
        suite.expect(ClaudeCmux.shown(target) == false, "focused in a window that isn't the key one, it isn't")
        fake.reply = { method in
            method == "system.identify" ? identify : #"{"ok":true,"result":{"windows":[{"id":"W1","key":false}]},"id":"o"}"#
        }
        suite.expect(ClaudeCmux.shown(target) == true, "with one window and none key, cmux's focus is the one in front")
        fake.reply = { method in
            method == "system.identify" ? identify
                : #"{"ok":true,"result":{"windows":[{"id":"W1","key":false},{"id":"W2","key":false}]},"id":"o"}"#
        }
        suite.expect(ClaudeCmux.shown(target) == nil, "with several and none key, it can't be told")
        fake.reply = { _ in #"{"ok":true,"result":{"focused":{"surface_id":"OTHER","window_id":"W1"}},"id":"o"}"# }
        suite.expect(ClaudeCmux.shown(target) == false, "another surface focused: not shown")
        // A socket that turns the island away, and no AppleScript leave: can't tell.
        fake.reply = { _ in "ERROR: Access denied" }
        let elsewhere = ClaudeCmuxSurface(surface: surface, workspace: workspace, socket: fake.path,
                                          bundle: "com.cmuxterm.app.openbar-tests")
        suite.expect(ClaudeCmux.shown(elsewhere) == nil, "unasked, cmux can't say")

        // Only a socket of this user's is ever spoken to.
        let missing = ClaudeCmuxSurface(surface: surface, workspace: workspace, socket: fake.path + ".gone")
        guard case .closed = ClaudeCmux.request(missing, "system.ping", [:]) else {
            suite.expect(false, "no socket is closed")
            return
        }
        let file = NSTemporaryDirectory() + "obcmux-\(getpid()).file"
        FileManager.default.createFile(atPath: file, contents: Data())
        defer { try? FileManager.default.removeItem(atPath: file) }
        guard case .closed = ClaudeCmux.request(ClaudeCmuxSurface(surface: surface, workspace: workspace, socket: file),
                                                "system.ping", [:]) else {
            suite.expect(false, "a file that isn't a socket is never written to")
            return
        }
    }

    static func scripts(_ suite: TestSuite) {
        let target = ClaudeCmuxSurface(surface: surface, workspace: workspace, socket: nil)
        let focus = ClaudeCmux.Scripts.focus(target)
        suite.expect(focus.contains("tell application id \"com.cmuxterm.app\"") && focus.contains("focus terminal id \"\(surface)\""),
                     "Open focuses the terminal by its surface id, which selects its window and workspace")
        let typed = ClaudeCmux.Scripts.type([.paste("say \"hi\"\\"), .wait(0.5), .enter, .interrupt, .keys([.down, .escape, .tab])],
                                            target: target)
        suite.expect(typed.contains("set theTerminal to terminal id \"\(surface)\"")
                     && typed.contains(#"input text "say \"hi\"\\" to theTerminal"#)
                     && typed.contains("delay 0.5")
                     && typed.contains(#"if not (perform action "text:\\x0d" on theTerminal) then return "missing""#)
                     && typed.contains(#"perform action "text:\\x03" on theTerminal"#)
                     && typed.contains(#"perform action "text:\\x1b[B\\x1b\\x09" on theTerminal"#)
                     && typed.hasSuffix("return \"sent\""),
                     "a reply pastes with input text and types keys through Ghostty's text action")
        suite.expect(ClaudeCmux.Scripts.action("a\\b 2") == #"text:a\\b 2"#, "a backslash is doubled for the action")
        suite.expect(ClaudeCmux.Scripts.front(target, timeout: 1)
                        .contains("return id of focused terminal of selected tab of front window"),
                     "#210 asks for the focused terminal of the front window's workspace")
    }
}

private extension ClaudeTmuxPane {
    func with(outer: String) -> ClaudeTmuxPane {
        var pane = self
        pane.outer = outer
        return pane
    }
}
