// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Orca on the Mac (#570): which session is Orca's, how its terminal is
/// named, what Orca's file and answers say.
enum OrcaHostTests {
    static let handle = "term_9f3c2b1a-77d4-4c1e-9a55-0123456789ab"
    static let data = "/Users/x/Library/Application Support/orca"

    static func run(_ suite: TestSuite) {
        let environment = ["TERM_PROGRAM": "Orca", "ORCA_TERMINAL_HANDLE": handle, "TERM": "xterm-256color"]
        let host = ClaudeSessionHosts.classify(bundle: nil, tty: "/dev/ttys040", port: nil, environment: environment)
        guard case .orca(let target) = host else {
            suite.expect(false, "a session in an Orca terminal is Orca's")
            return
        }
        suite.expect(target.handle == handle && target.userData.hasSuffix("/Library/Application Support/orca"),
                     "the terminal is named by its handle, in Orca's default data folder")
        suite.expect(host.acceptsReplies && ClaudeTyping.takesKeys(host) && ClaudeTyping.typesSteps(host)
                     && host.bundle == ClaudeOrca.bundle && host.multiplexer == "Orca",
                     "an Orca terminal takes replies and keys, and its row says Orca")
        suite.expect(UsageStatsSupport.terminalID(host) == "orca" && UsageStatsSupport.appIDs[ClaudeOrca.bundle] == "orca",
                     "counted as Orca")
        suite.expect(ClaudeSessionHosts.hostKeys.isSuperset(of: ["ORCA_TERMINAL_HANDLE", "ORCA_USER_DATA_PATH"]),
                     "the terminal's variables are read")
        suite.expect(FeatureStrings.notchClaudeSessions(.enUS).inMultiplexer("Orca") == "In an Orca pane"
                     && FeatureStrings.notchClaudeSessions(.enUS).inMultiplexer("tmux") == "In a tmux pane", "an Orca pane, a tmux pane")

        var named = environment
        named["ORCA_USER_DATA_PATH"] = "/Users/x/Library/Application Support/orca-dev"
        suite.expect(ClaudeOrcaTerminal(environment: named)?.userData == "/Users/x/Library/Application Support/orca-dev",
                     "a data folder of its own")
        named["ORCA_USER_DATA_PATH"] = "relative"
        suite.expect(ClaudeOrcaTerminal(environment: named, defaultUserData: { data })?.userData == data,
                     "a relative folder is no folder of Orca's")

        // A terminal started from an Orca tab sets its own TERM_PROGRAM.
        var wezterm = environment
        wezterm["TERM_PROGRAM"] = "WezTerm"
        wezterm["WEZTERM_PANE"] = "3"
        if case .orca = ClaudeSessionHosts.classify(bundle: nil, tty: "/dev/ttys041", port: nil, environment: wezterm) {
            suite.expect(false, "WezTerm started from an Orca tab is WezTerm's")
        }
        // A tmux started in an Orca terminal is the inner one.
        var tmux = environment
        tmux["TERM_PROGRAM"] = "tmux"
        tmux["TMUX"] = "/private/tmp/tmux-501/default,4242,0"
        tmux["TMUX_PANE"] = "%3"
        if case .tmux = ClaudeSessionHosts.classify(bundle: nil, tty: "/dev/ttys042", port: nil, environment: tmux) {} else {
            suite.expect(false, "tmux in an Orca terminal is tmux's pane")
        }
        // Orca without a handle is Orca, by its TERM_PROGRAM.
        suite.expect(ClaudeSessionHosts.classify(bundle: nil, tty: "/dev/ttys043", port: nil,
                                                 environment: ["TERM_PROGRAM": "Orca"]) == .app(ClaudeOrca.bundle),
                     "Orca without a handle still opens Orca")
        for bad in ["", "term_", "ab12", "term_a b", "term_a\nb", "term_a;rm"] {
            var environment = environment
            environment["ORCA_TERMINAL_HANDLE"] = bad
            suite.expect(ClaudeOrcaTerminal(environment: environment) == nil, "\(bad.debugDescription) is no handle")
        }

        // Nothing but Orca above the session: its daemon's shell, on one device.
        let parents: [Int32: Int32] = [500: 400, 400: 300, 300: 1, 600: 550, 550: 300, 700: 650, 650: 400]
        let devices: [Int32: Int32] = [500: 7, 400: 7, 600: 7, 550: 7, 700: 9, 650: 9]
        let apps: [Int32: (String, Bool)] = [550: ("com.microsoft.VSCode", true)]
        func holds(_ pid: Int32) -> Bool {
            ClaudeOrca.holds(pid: pid, parent: { parents[$0] }, app: { apps[$0].map { ($0.0, $0.1) } },
                             isServer: { _ in false }, device: { devices[$0] })
        }
        suite.expect(holds(500), "a session in Orca's terminal is Orca's")
        suite.expect(!holds(600), "an editor started from an Orca tab holds its own sessions")
        suite.expect(!holds(700), "a session on another device (GNU screen) is not the tab's")
        suite.expect(!ClaudeOrca.holds(pid: 500, parent: { parents[$0] }, app: { _ in nil },
                                       isServer: { $0 == 400 }, device: { devices[$0] }),
                     "a multiplexer's server between holds the session")

        // Orca's file: its unix socket, token and app.
        let file = """
        {"runtimeId":"r1","pid":4242,"transports":[{"kind":"websocket","endpoint":"ws://127.0.0.1:1"},
        {"kind":"unix","endpoint":"/Users/x/Library/Application Support/orca/o.sock"}],"authToken":"abc","startedAt":1}
        """
        suite.expect(ClaudeOrca.runtime(json: Data(file.utf8))
                     == ClaudeOrca.Runtime(socket: "/Users/x/Library/Application Support/orca/o.sock", token: "abc", pid: 4242),
                     "Orca's file names its socket, token and app")
        suite.expect(ClaudeOrca.runtime(json: Data(#"{"pid":7,"authToken":null,"transports":[{"kind":"unix","endpoint":"/s"}]}"#.utf8)) == nil,
                     "no token, nothing to talk to")
        suite.expect(ClaudeOrca.runtime(json: Data(#"{"pid":7,"authToken":"t","transport":{"kind":"unix","endpoint":"/s"}}"#.utf8))?.socket == "/s",
                     "an older Orca's single transport")

        // Answer lines.
        suite.expect(ClaudeOrca.line(Data(#"{"_keepalive":true}"#.utf8), id: "a") == .keepAlive, "a keep-alive line")
        suite.expect(ClaudeOrca.line(Data(#"{"id":"a","ok":true,"result":{"x":1}}"#.utf8), id: "a") == .done(["x": 1]), "an answer")
        suite.expect(ClaudeOrca.line(Data(#"{"id":"a","ok":false,"error":{"code":"terminal_exited"}}"#.utf8), id: "a") == .refused,
                     "a refusal")
        suite.expect(ClaudeOrca.line(Data(#"{"id":"b","ok":true,"result":{}}"#.utf8), id: "a") == .refused, "another request's answer")
        let runtime = ClaudeOrca.Runtime(socket: "/s", token: "secret", pid: 2)
        if let line = ClaudeOrca.requestLine(runtime, id: "i", method: "terminal.send", params: ["terminal": handle, "text": "hi"]),
           let sent = try? JSONSerialization.jsonObject(with: line.dropLast()) as? [String: Any] {
            suite.expect(line.last == 0x0A && sent["authToken"] as? String == "secret" && sent["method"] as? String == "terminal.send",
                         "a request carries the token, one line")
        } else {
            suite.expect(false, "a request carries the token, one line")
        }
        suite.expect(ClaudeOrca.bracketed("one\ntwo") == "\u{1B}[200~one\ntwo\u{1B}[201~", "a reply is a bracketed paste")

        // Which pane Orca's focused window shows (#210).
        let windows: [String: Any] = ["windows": [
            ["windowKey": "main", "focused": false, "live": true, "view": ["activeWorkspace": ["workspaceKey": "repo::/w/two"]]],
            ["windowKey": "w2", "focused": true, "live": true, "view": ["activeWorkspace": ["workspaceKey": "repo::/w/one"]]],
        ]]
        suite.expect(ClaudeOrca.focusedWorktree(windows) == "repo::/w/one", "the focused window's worktree")
        suite.expect(ClaudeOrca.focusedWorktree(["windows": [[String: Any]]()]) == "", "no window focused")
        func layout(tab: String, leaf: String) -> [String: Any] {
            func terminal(_ handle: String, _ leafID: String, _ tab: String, active: Bool) -> [String: Any] {
                ["type": "terminal", "handle": handle, "tabId": tab, "leafId": leafID, "active": active]
            }
            let tabs: [[String: Any]] = [
                ["tabId": "t1", "activeLeafId": leaf, "panes": ["type": "pane-split", "first": terminal("term_a", "l1", "t1", active: leaf == "l1"),
                                                                "second": terminal("term_b", "l2", "t1", active: leaf == "l2")]],
                ["tabId": "t2", "activeLeafId": "l3", "panes": terminal("term_c", "l3", "t2", active: true)],
            ]
            return ["visualLayouts": [["worktreeId": "repo::/w/one",
                                       "root": ["type": "split", "first": ["type": "group", "activeTabId": tab, "tabs": tabs],
                                                "second": ["type": "group", "tabs": [[String: Any]]()]]]]]
        }
        let listed = layout(tab: "t1", leaf: "l2")
        suite.expect(ClaudeOrca.selected(listed, worktree: "repo::/w/one", handle: "term_b") == true, "the selected pane of the selected tab")
        suite.expect(ClaudeOrca.selected(listed, worktree: "repo::/w/one", handle: "term_a") == false, "the tab's other pane")
        suite.expect(ClaudeOrca.selected(listed, worktree: "repo::/w/one", handle: "term_c") == false, "a tab not selected")
        suite.expect(ClaudeOrca.selected(listed, worktree: "repo::/w/two", handle: "term_b") == nil, "no layout, Orca can't say")

        agentTeams(suite)
        chat(suite)
        chatChanges(suite)
        chatMessages(suite)
        codexChats(suite)
        chatTabs(suite)
    }

    /// Orca takes its TERM_PROGRAM out of a pane it runs Claude Agent Teams in
    /// (#630), and names a tmux of its own there.
    private static func agentTeams(_ suite: TestSuite) {
        let pane = ["ORCA_TERMINAL_HANDLE": handle, "ORCA_USER_DATA_PATH": data, "TERM": "screen-256color"]
        suite.expect(ClaudeSessionHosts.classify(bundle: nil, tty: "/dev/ttys050", port: nil, environment: pane)
                     == .orca(ClaudeOrcaTerminal(handle: handle, userData: data)), "an Agent Teams pane is Orca's by its handle and folder")
        suite.expect(ClaudeOrcaTerminal(environment: ["ORCA_TERMINAL_HANDLE": handle], defaultUserData: { data }) == nil,
                     "without Orca's name, its folder has to be named")
    }

    static let chatID = "3cf1e67c-c26c-4562-beaa-56392f3c49ca"

    /// An agent chat or a bot's session, which has no terminal (#630).
    private static func chat(_ suite: TestSuite) {
        let environment = ["ORCA_AGENT_SESSION_ID": chatID, "ORCA_STRUCTURED_SESSION": "1", "ORCA_USER_DATA_PATH": data,
                           "__CFBundleIdentifier": ClaudeOrca.bundle, "ORCA_TERMINAL_HANDLE": handle]
        let host = ClaudeSessionHosts.classify(bundle: ClaudeOrca.bundle, tty: nil, port: nil, environment: environment)
        suite.expect(host == .orcaChat(ClaudeOrcaChat(session: chatID, userData: data)),
                     "a chat is told by its id and mark, a bot worker's own handle aside")
        suite.expect(host.acceptsReplies && host.bundle == ClaudeOrca.bundle && host.chatApp == "Orca" && host.multiplexer == nil,
                     "a chat takes replies, and its row says Orca without a pane")
        suite.expect(!ClaudeTyping.takesKeys(host) && !ClaudeTyping.typesSteps(host) && ClaudeSessionStop.stops(host)
                     && !ClaudeSessionStop.takesEscape(host), "a chat has no terminal to press keys in, but it can be stopped")
        suite.expect(UsageStatsSupport.terminalID(host) == "orca", "counted as Orca")
        suite.expect(ClaudeSessionHosts.hostKeys.isSuperset(of: ClaudeOrcaChat.keys), "the chat's variables are read")
        for (key, value) in [("ORCA_STRUCTURED_SESSION", nil), ("ORCA_STRUCTURED_SESSION", "0"), ("ORCA_AGENT_SESSION_ID", nil),
                             ("ORCA_AGENT_SESSION_ID", "short"), ("ORCA_AGENT_SESSION_ID", "a b c d e f"),
                             ("ORCA_USER_DATA_PATH", nil), ("ORCA_USER_DATA_PATH", "orca")] as [(String, String?)] {
            var bad = environment
            bad[key] = value
            suite.expect(ClaudeOrcaChat(environment: bad) == nil, "\(key)=\(value ?? "none") names no chat")
        }

        // The agent under Orca's helper; a `claude` it ran in a shell; one in
        // an editor opened from the chat.
        let parents: [Int32: Int32] = [500: 450, 450: 400, 400: 300, 300: 1, 700: 650, 650: 500, 800: 750, 750: 500, 900: 1]
        let programs: [Int32: String] = [500: "/Users/x/.local/share/claude/versions/2.1.355", 400: "/A/Orca.app/Contents/MacOS/orca-provider-exec",
                                         650: "/bin/zsh"]
        let apps: [Int32: (String, Bool)] = [300: (ClaudeOrca.bundle, true), 750: ("com.microsoft.VSCode", true)]
        func holds(_ pid: Int32, server: Int32 = 0) -> Bool {
            ClaudeOrca.holdsChat(pid: pid, parent: { parents[$0] }, app: { apps[$0].map { ($0.0, $0.1) } },
                                 isServer: { $0 == server }, program: { programs[$0] })
        }
        suite.expect(holds(500), "the chat's own agent")
        suite.expect(!holds(700), "a session the chat's agent started is not the chat")
        suite.expect(!holds(800), "an editor opened from the chat holds its own sessions")
        suite.expect(!holds(500, server: 450), "a multiplexer's server between holds the session")
        suite.expect(!holds(900), "a session the agent left in the background has no Orca above it")
        suite.expect(ClaudeOrca.isAgent(program: "/opt/homebrew/bin/codex") && !ClaudeOrca.isAgent(program: "/bin/zsh")
                     && ClaudeOrca.isAgent(program: "/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe"),
                     "agents by their program, npm's Claude Code included")
        suite.expect(ClaudeOrca.program(of: getpid()) != nil, "the program of a process is read")
    }

    /// The envelope and fingerprint Orca checks a change to a chat by.
    private static func chatChanges(_ suite: TestSuite) {
        let words = ClaudeOrca.message("Zażółć \"gęślą\"\njaźń 🐋", images: ["/tmp/a.png"])
        suite.expect(ClaudeOrca.fingerprint("agentSession.send", session: chatID, fields: words)
                     == "4ad1213b7471eb77611478add014186071d8fd6773ed02a05bf99596345ddd0b", "a message's fingerprint, as Orca takes it")
        suite.expect(ClaudeOrca.fingerprint("agentSession.cancel", session: chatID, fields: [:])
                     == "f51e1f5ce54ad7b19ef07bececb324afd3f68aa964874714767dc5289fc29ed7", "a stop's fingerprint")
        suite.expect(ClaudeOrca.canonical(["b": "/\u{1B}\t\\", "a": ["x"]]) == #"{"a":["x"],"b":"/\u001b\t\\"}"#, "JSON as JavaScript writes it")
        let sent = ClaudeOrca.change("agentSession.send", session: chatID, fence: nil, fields: words)
        let envelope = sent["envelope"] as? [String: Any] ?? [:]
        let operation = (envelope["clientOperationId"] as? String ?? "").split(separator: "-")
        suite.expect(sent["body"] != nil && envelope["sessionId"] as? String == chatID && envelope["expectedRuntimeFence"] is NSNull
                     && operation.map(\.count) == [13, 32], "a message carries its envelope")
        let stop = ClaudeOrca.change("agentSession.cancel", session: chatID, fence: 7, fields: [:])["envelope"] as? [String: Any]
        suite.expect(stop?["expectedRuntimeFence"] as? Int == 7, "a stop names the run it is meant for")
        let blocks = (words["body"] as? [String: Any])?["blocks"] as? [[String: String]]
        suite.expect(blocks?.map { $0["type"] } == ["image-ref", "text"], "pictures, then the words")

        func done(_ result: [String: Any]) -> Bool {
            if case .done = ClaudeOrca.accepted(.done(result)) { return true } else { return false }
        }
        suite.expect(done(["ok": true, "value": [String: Any]()]), "taken")
        suite.expect(!done(["ok": false, "refusal": ["code": "agent_session_ownership_unknown"]]), "a refusal inside an answer")
        suite.expect(ClaudeOrca.send("", images: [], to: ClaudeOrcaChat(session: chatID, userData: "/nope"), pid: 1) == nil,
                     "a return alone is nothing to send")
        suite.expect(ClaudeOrca.send("hi", images: [], to: ClaudeOrcaChat(session: chatID, userData: "/nope"), pid: getpid()) == .unreachable,
                     "no Orca there")
    }

    /// What becomes of a message, by a stand-in for Orca's socket.
    private static func chatMessages(_ suite: TestSuite) {
        func send(_ answer: @escaping (String, [String: Any], Int) -> ClaudeOrca.Exchange) -> (sent: Bool, asked: [(String, [String: Any])]) {
            var asked: [(String, [String: Any])] = []
            let sent = ClaudeOrca.send(ClaudeOrca.message("hi", images: []), to: chatID, pause: 0) { method, params in
                asked.append((method, params))
                return answer(method, params, asked.count)
            }
            return (sent, asked)
        }
        func operation(_ params: [String: Any]) -> String { (params["envelope"] as? [String: Any])?["clientOperationId"] as? String ?? "" }
        for (state, expected) in [("rejected", false), ("accepted", true)] {
            var id = ""
            let result = send { method, params, count in
                if method == "agentSession.send" {
                    id = operation(params)
                    return .done(["ok": true, "value": ["submission": ["clientMessageId": id, "dispatchState": "pending"]]])
                }
                return .done(["page": ["submissions": [["clientMessageId": "another", "dispatchState": "rejected"],
                                                       ["clientMessageId": id, "dispatchState": count < 4 ? "pending" : state]]]])
            }
            suite.expect(result.sent == expected && result.asked.count == 4, "a message its agent has \(state)")
            suite.expect(result.asked[0].1["delivery"] as? String == "queue-if-active", "it waits for the turn under way")
        }
        let queued = send { _, _, _ in .done(["ok": true, "value": ["queued": ["position": 1]]]) }
        suite.expect(queued.sent && queued.asked.count == 1, "a message in Orca's queue is sent")
        let again = send { _, _, count in count == 1 ? .unanswered : .done(["ok": true]) }
        suite.expect(again.sent && again.asked.count == 2 && operation(again.asked[0].1) == operation(again.asked[1].1),
                     "one with no answer is asked about again as the same one")
        suite.expect(!send { _, _, _ in .unanswered }.sent, "still no answer")
        let older = send { _, params, _ in params["delivery"] == nil ? .done(["ok": true]) : .refused }
        suite.expect(older.sent && older.asked.count == 2, "an Orca without the queue still takes it")
        suite.expect(!send { _, _, _ in .done(["ok": false, "refusal": ["code": "x"]]) }.sent, "refused")
        let seat = ClaudeSessionHost.orcaChat(ClaudeOrcaChat(session: "bot-group-member-" + chatID, userData: data))
        suite.expect(!seat.acceptsReplies && ClaudeSessionStop.stops(seat), "a bot's seat in a group room takes none, and can be stopped")
    }

    /// Codex's chats, read from the rollout their server has open.
    private static func codexChats(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "openbar-orca-codex-\(getpid())")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func line(_ type: String, _ payload: [String: Any], at: String = "2026-12-25T19:00:00Z") -> String {
            String(decoding: (try? JSONSerialization.data(withJSONObject: ["type": type, "timestamp": at, "payload": payload])) ?? Data(), as: UTF8.self) + "\n"
        }
        func said(_ role: String, _ words: [String]) -> String {
            line("response_item", ["type": "message", "role": role, "content": words.map { ["type": role == "user" ? "input_text" : "output_text", "text": $0] }])
        }
        func rollout(_ time: String, _ id: String, source: Any) -> String {
            let path = folder.appending(path: "rollout-2026-12-25T\(time)-\(id).jsonl").path
            try? line("session_meta", ["id": id, "cwd": "/w/web", "source": source]).write(toFile: path, atomically: true, encoding: .utf8)
            return path
        }
        func append(_ text: String, to path: String) {
            guard let file = FileHandle(forWritingAtPath: path) else { return }
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: Data(text.utf8))
            try? file.close()
        }
        let ids = (1...3).map { "01a2aeb4-226f-70e3-9867-e6cd20ffd6f\($0)" }
        let first = rollout("19-00-00", ids[0], source: "vscode"), second = rollout("19-10-00", ids[1], source: "vscode")
        let helper = rollout("19-20-00", ids[2], source: ["subagent": "review"])
        let chat = ClaudeOrcaChat(session: chatID, userData: data)
        func found(_ rollouts: [String], known: CodexOrcaChat? = nil) -> CodexOrcaChat? {
            CodexOrcaChat.found(pid: getpid(), chat: chat, rollouts: rollouts, known: known)
        }
        suite.expect(found([first, helper, second])?.thread == CodexOrcaChat.Thread(id: ids[1], cwd: "/w/web"),
                     "the chat's newest thread, a subagent's aside")
        suite.expect(found([helper]) == nil && found([]) == nil, "no thread of its own, no row")

        append(line("turn_context", ["model": "gpt-5.6", "effort": "high"]) + line("event_msg", ["type": "task_started"])
               + said("user", ["<environment_context>\n  <cwd>/w/web</cwd>\n</environment_context>"]) + said("user", ["Build it", PhoneHint.text]) + said("assistant", ["On it"]), to: second)
        let working = found([second])
        let row = working?.session(previews: true)
        suite.expect(row?.id == ids[1] && row?.phase == .generating && row?.provider == .codex && row?.host == .orcaChat(chat)
                     && row?.model == "gpt-5.6" && row?.effort == "high" && row?.title == "Build it" && row?.lastText == "On it"
                     && row?.chat.map(\.text) == ["Build it", "On it"], "a working chat's row, without the phone's hint or what Codex adds")
        suite.expect(row.map(NotchClaudeSessionsSupport.canReply) == true, "Orca keeps a reply until the turn ends")
        let hidden = working?.session(previews: false)
        suite.expect(hidden?.title == nil && hidden?.lastText == nil && hidden?.chat.isEmpty == true, "previews off")
        suite.expect(found([second], known: working) == working, "a rollout that hasn't grown is not read again")
        append(line("event_msg", ["type": "task_complete"], at: "2026-12-25T19:05:00Z"), to: second)
        let done = found([second], known: working)?.session(previews: true)
        suite.expect(done?.phase == .idle && done?.phaseSince == AgentTimestamp.parse("2026-12-25T19:05:00Z"), "the turn ended")
        let end = Data((String(repeating: "x", count: 50) + "\n" + said("assistant", ["still going"])).utf8)
        suite.expect(CodexOrcaChat.reading(end, cut: true).workingSince != nil && CodexOrcaChat.reading(end, cut: false).workingSince == nil,
                     "a turn longer than what is read is under way")

        let open = FileHandle(forReadingAtPath: first)
        suite.expect(CodexOrcaChat.rollouts(openIn: getpid()).map { ($0 as NSString).lastPathComponent } == [(first as NSString).lastPathComponent],
                     "the rollout a process has open")
        try? open?.close()
        suite.expect(CodexOrcaChat.rollouts(openIn: getpid()).isEmpty, "closed")
        suite.expect(row.map { NotchClaudeSessionStrings.enUS.answerIn($0) } == "Answer this one in Orca.", "a chat's ask is answered in Orca")
    }

    /// Which chat Orca's window shows (#210).
    private static func chatTabs(_ suite: TestSuite) {
        let tabs = ["one", "two", "three"].map { ["type": "agent-session", "id": "agent-session:" + $0, "sessionId": $0] }
        let listed: [String: Any] = ["activeTabId": "agent-session:one", "tabs": tabs,
                                     "tabGroups": [["activeTabId": "agent-session:one"], ["activeTabId": "agent-session:two"]]]
        suite.expect(ClaudeOrca.tabSelected(listed, session: "one") == true && ClaudeOrca.tabSelected(listed, session: "two") == true,
                     "the selected tab of either half of a split")
        suite.expect(ClaudeOrca.tabSelected(listed, session: "three") == false && ClaudeOrca.tabSelected(listed, session: "gone") == false,
                     "a tab not selected, or closed")
        suite.expect(ClaudeOrca.tabSelected([:], session: "one") == nil, "no tabs, Orca can't say")
        let windows: [String: Any] = ["windows": [["focused": false, "view": ["activeWorkspace": ["workspaceKey": "r::/w/one"]]]]]
        suite.expect(ClaudeOrca.showsWorkspace(windows, "r::/w/one") && !ClaudeOrca.showsWorkspace(windows, "r::/w/two"), "the workspace shown")
    }
}
