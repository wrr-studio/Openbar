// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Gemini CLI's and Copilot CLI's dialogs answered from the island (#417):
/// which releases are answered, the keys each answer presses, when Always is
/// offered, how a dialog answered in the agent is read from its log, and the
/// plain line agents the island never answers get. Payloads and log lines are
/// as Gemini CLI 0.72.1 and Copilot CLI 1.0.122 wrote them, run live against
/// a stand-in model.
enum TerminalApprovalTests {
    static func run(_ suite: TestSuite) {
        suite.run("terminal approvals: versions") { versions(suite) }
        suite.run("terminal approvals: keys") { keys(suite) }
        suite.run("terminal approvals: gemini") { gemini(suite) }
        suite.run("terminal approvals: the dialog names the whole subject") { dialogs(suite) }
        suite.run("terminal approvals: copilot") { copilot(suite) }
        suite.run("terminal approvals: answered in the agent") { settled(suite) }
        suite.run("terminal approvals: agents the island never answers") { never(suite) }
    }

    typealias T = AgentHookSessionTests
    typealias A = AgentTerminalApprovals

    /// Dialogs both agents drew, and the cards that may answer them (#671):
    /// the same cases as terminal_approvals.rs.
    static func dialogs(_ suite: TestSuite) {
        let path = "windows/src-tauri/src/sessions/terminal_dialog_cases.json"
        guard let data = FileManager.default.contents(atPath: path),
              let shared = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let screens = shared["screens"] as? [String: [String]], let cases = shared["cases"] as? [[String: Any]],
              cases.count > 80 else { return suite.expect(false, "cases readable at \(path)") }
        for one in cases {
            guard let name = one["name"] as? String, let lines = screens[one["screen"] as? String ?? ""],
                  let subject = one["subject"] as? String, let folder = one["folder"] as? String,
                  let always = one["always"] as? Bool, let shows = one["shows"] as? Bool else {
                suite.expect(false, "a case reads whole: \(one["name"] ?? "?")")
                continue
            }
            suite.expect(A.dialogShows(one["agent"] as? String == "gemini" ? .gemini : .copilot, always: always, lines: lines,
                                       subject: subject, folder: folder) == shows, name)
        }
        typealias D = TerminalDialog
        suite.expect(D.relative("/w/app/src/a.ts", to: "/w/app") == "src/a.ts"
                     && D.relative("/w/other/a.ts", to: "/w/app/") == "../other/a.ts"
                     && D.relative("/w/application/a.ts", to: "/w/app") == "../application/a.ts"
                     && D.relative("src/a.ts", to: "/w/app") == "src/a.ts", "a file's path from the session's folder")
        func named(_ header: String) -> Bool { D.geminiHeader(header, width: 60, names: "src/a.ts") }
        suite.expect(named("? Edit  src/a.ts: one => two") && !named("? WriteFile  Writing to src/a.tsx")
                     && !named("? WriteFile  Writing to lib/src/a.ts") && !named("? Edit  lib/src/a.ts: one => two")
                     && !named("? WriteFile  Writing to src/a.t…"),
                     "Gemini's first row names the file whole")
        suite.expect(named("? Edit  Create src/a.ts".padding(toLength: 53, withPad: " ", startingAt: 0) + "2 of 11")
                     && !named("? WriteFile  Writing to src/a.ts  1 of 2") && !named("? WriteFile  Writing to src\\a.ts"),
                     "a count of the calls that wait stands at the row's very end")
    }

    /// A dialog about `touch g1.txt`, the command in a frame of its own.
    static func drawn(_ below: [String]) -> [String] {
        func framed(_ rows: [String], _ width: Int) -> [String] {
            let line = String(repeating: "─", count: width + 2)
            return ["╭\(line)╮"] + rows.map { "│ " + $0.padding(toLength: width, withPad: " ", startingAt: 0) + " │" } + ["╰\(line)╯"]
        }
        return framed(framed(["touch g1.txt"], 36) + below, 70)
    }

    static func versions(_ suite: TestSuite) {
        suite.expect(A.supports(.gemini, version: "0.72.1") && A.supports(.gemini, version: "0.66.0")
                     && !A.supports(.gemini, version: "0.65.9") && !A.supports(.gemini, version: "0.26.0"),
                     "Gemini CLI from 0.66.0, the oldest whose dialog was checked")
        suite.expect(A.supports(.copilot, version: "1.0.122") && A.supports(.copilot, version: "1.0.105")
                     && !A.supports(.copilot, version: "1.0.104") && !A.supports(.copilot, version: "0.0.396"),
                     "Copilot CLI from 1.0.105")
        suite.expect(!A.supports(.gemini, version: nil) && !A.supports(.copilot, version: "")
                     && !A.supports(.copilot, version: "unknown") && !A.supports(.claude, version: "9.9.9"),
                     "a version not known, or another agent, keeps the old way: answered in the agent")
        suite.expect(A.atLeast("1.0.122-3", "1.0.122") && A.atLeast("v0.70.0", "0.66.0") && A.atLeast("1.1", "1.0.105")
                     && A.atLeast("2.0.0", "1.0.105") && !A.atLeast("1.0", "1.0.105") && A.atLeast("0.66", "0.66.0")
                     && !A.atLeast("1..2", "1.0.0") && !A.atLeast("99999999999.0", "1.0.0"),
                     "versions compare by their leading numbers; a broken one is never enough")
    }

    static func keys(_ suite: TestSuite) {
        let always = ClaudePermission(requestID: "r", tool: "Bash", summary: "make", offersAlways: true, since: T.now)
        let once = ClaudePermission(requestID: "r", tool: "Bash", summary: "make", offersAlways: false, since: T.now)
        suite.expect(A.keys(.allow, once) == [.keys([.digit(1)])] && A.keys(.deny, once) == [.keys([.escape])],
                     "the dialog's first choice allows once; Escape turns it down")
        suite.expect(A.keys(.allowAlways, always) == [.keys([.digit(2)])] && A.keys(.allowAlways, once) == nil,
                     "its second choice only where it allows again")
        var question = once
        question.questions = [ClaudeQuestion(question: "Which?", options: [.init(label: "A")])]
        suite.expect(A.keys(.allow, question) == nil && A.keys(.answer([:]), once) == nil && A.keys(.approvePlan(.manual), once) == nil,
                     "nothing else is pressed")
    }

    static func gemini(_ suite: TestSuite) {
        suite.expect(A.geminiOffersAlways(["type": "exec", "command": "make", "rootCommand": "make"])
                     && A.geminiOffersAlways(["type": "edit", "fileName": "a.ts"]) && A.geminiOffersAlways(["type": "info"]),
                     "a command, an edit or a fetch has Allow for this session second")
        suite.expect(!A.geminiOffersAlways(["type": "exec", "untrustedFlags": ["--exec"]])
                     && !A.geminiOffersAlways(["type": "exec", "modifiedBuildFiles": ["Makefile"]])
                     && !A.geminiOffersAlways(["type": "edit", "isBuildFile": true])
                     && !A.geminiOffersAlways(["type": "mcp"]) && !A.geminiOffersAlways([:]),
                     "not where Gemini leaves it out, or for a kind not checked")
        suite.expect(A.geminiOffersAlways(["type": "exec", "untrustedFlags": [] as [String]]), "an empty list is no flag")
        // Gemini's hooks don't say an edit is of a build file: the island tells it from the name, as Gemini does.
        suite.expect(!A.geminiOffersAlways(["type": "edit", "filePath": "/w/package.json", "fileName": "package.json"])
                     && !A.geminiOffersAlways(["type": "edit", "filePath": "/w/Dockerfile.dev"])
                     && !A.geminiOffersAlways(["type": "edit", "filePath": "/w/tools/rules.MK"])
                     && !A.geminiOffersAlways(["type": "edit", "filePath": "C:\\w\\Cargo.toml"])
                     && A.geminiOffersAlways(["type": "edit", "filePath": "/w/src/package.ts"]),
                     "an edit of a build file has no Allow for this session")
        let path = "/Users/someone/.gemini/tmp/work/chats/session-2026-12-07T23-05-a2f00832.jsonl"
        suite.expect(A.geminiSettings(transcript: path)?.path == "/Users/someone/.gemini/settings.json"
                     && A.geminiSettings(transcript: "/tmp/x.jsonl") == nil,
                     "its settings sit above its transcript's tmp folder")
        let folder = FileManager.default.temporaryDirectory.appending(path: "openbar-417-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let settings = folder.appending(path: "settings.json")
        let project = folder.appending(path: "code/app").path
        try? FileManager.default.createDirectory(atPath: project, withIntermediateDirectories: true)
        suite.expect(!A.geminiAllowsAlways(settings: settings, folder: project),
                     "folder trust is on by default: a folder no rule trusts gets no Always")
        let trusted = folder.appending(path: "trustedFolders.json")
        try? JSONSerialization.data(withJSONObject: [folder.appending(path: "code").path: "TRUST_FOLDER"]).write(to: trusted)
        suite.expect(A.geminiAllowsAlways(settings: settings, folder: project), "a folder under a trusted one has it")
        try? JSONSerialization.data(withJSONObject: [folder.appending(path: "code").path: "TRUST_FOLDER",
                                                     project: "DO_NOT_TRUST"]).write(to: trusted)
        suite.expect(!A.geminiAllowsAlways(settings: settings, folder: project), "the longest rule decides")
        try? JSONSerialization.data(withJSONObject: [project + "/x": "TRUST_PARENT"]).write(to: trusted)
        suite.expect(A.geminiAllowsAlways(settings: settings, folder: project), "TRUST_PARENT trusts the folder above")
        try? Data("// mine\n{\"security\": {\"folderTrust\": {\"enabled\": false}},}\n".utf8).write(to: settings)
        suite.expect(A.geminiAllowsAlways(settings: settings, folder: "/anywhere"),
                     "folder trust off, comments and a trailing comma read: every folder has it")
        try? Data(#"{"security": {"folderTrust": {"enabled": false}, "disableAlwaysAllow": true}}"#.utf8).write(to: settings)
        suite.expect(!A.geminiAllowsAlways(settings: settings, folder: "/anywhere"), "disableAlwaysAllow takes it away")
        try? Data(#"{"security": {"folderTrust": {"enabled": false}}, "admin": {"secureModeEnabled": true}}"#.utf8).write(to: settings)
        suite.expect(!A.geminiAllowsAlways(settings: settings, folder: "/anywhere"), "so does secure mode")
        try? Data("{not json".utf8).write(to: settings)
        suite.expect(!A.geminiAllowsAlways(settings: settings, folder: "/anywhere"), "settings that can't be read offer nothing")

        // The dialog on the terminal's screen, read just before keys are pressed (Gemini 0.72.1, Copilot 1.0.122).
        func shows(_ provider: ClaudeSessionProvider, always: Bool, lines: [String]) -> Bool? {
            A.dialogShows(provider, always: always, lines: lines, subject: "touch g1.txt", folder: "/w")
        }
        let geminiScreen = drawn(["Allow execution of [Shell]?", "", "● 1. Allow once", "  2. Allow for this session",
                                  "  3. No, suggest changes (esc)"])
        let editorScreen = drawn(["Allow execution of [Shell]?", "", "● 1. Allow once", "  2. Modify with external editor",
                                  "  3. No, suggest changes (esc)"])
        let idle = [" >   Type your message or @path/to/file", " workspace (/directory)"]
        let copilotScreen = drawn(["", "Do you want to run this command?", "", "❯ 1. Yes",
                                   "  2. Yes, and don't ask again for `touch` in this directory"])
        let copilotOnce = drawn(["", "Do you want to run this command?", "", "❯ 1. Yes", "  2. No (Esc)"])
        let copilotIdle = ["❯", " ← open sidebar · Interactive · Manual Approval · / commands · ? help"]
        suite.expect(shows(.gemini, always: true, lines: geminiScreen) == true
                     && shows(.gemini, always: false, lines: editorScreen) == true
                     && shows(.gemini, always: true, lines: editorScreen) == false
                     && shows(.gemini, always: false, lines: idle) == false,
                     "Gemini's dialog must still be up, with its second choice allowing again for Always")
        suite.expect(shows(.copilot, always: true, lines: copilotScreen) == true
                     && shows(.copilot, always: true, lines: copilotOnce) == false
                     && shows(.copilot, always: false, lines: copilotOnce) == true
                     && shows(.copilot, always: false, lines: copilotIdle) == false
                     && shows(.claude, always: false, lines: copilotScreen) == false,
                     "so must Copilot's")
        suite.expect(shows(.copilot, always: false, lines: ["C:\\vors\\work>", ""]) == nil
                     && shows(.gemini, always: false, lines: []) == nil,
                     "a screen showing nothing of the agent (a console's other buffer) leaves the check to its log")
        suite.expect(shows(.gemini, always: false, lines: geminiScreen + idle + Array(repeating: "output", count: 40)) != true,
                     "only the bottom of the screen counts: an old dialog scrolled up is none")
        // Its version, from the package its script belongs to, links followed.
        let package = folder.appending(path: "lib/node_modules/@google/gemini-cli")
        try? FileManager.default.createDirectory(at: package.appending(path: "bundle"), withIntermediateDirectories: true)
        try? Data(#"{"name":"@google/gemini-cli","version":"0.72.1"}"#.utf8).write(to: package.appending(path: "package.json"))
        try? Data("".utf8).write(to: package.appending(path: "bundle/gemini.js"))
        try? Data(#"{"name":"some-workspace","version":"9.9.9"}"#.utf8).write(to: folder.appending(path: "lib/package.json"))
        let bin = folder.appending(path: "bin")
        try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try? FileManager.default.createSymbolicLink(atPath: bin.appending(path: "gemini").path,
                                                    withDestinationPath: package.appending(path: "bundle/gemini.js").path)
        suite.expect(A.geminiVersion(arguments: ["node", bin.appending(path: "gemini").path, "-m", "x"]) == "0.72.1",
                     "read from the package.json named @google/gemini-cli above the script")
        suite.expect(A.geminiVersion(arguments: ["node", "/nowhere/gemini.js"]) == nil
                     && A.geminiVersion(arguments: ["node", folder.appending(path: "lib/other.js").path]) == nil,
                     "none where no such package is found")

        // The island's card: the tool, its command, Always where it is second.
        let tracker = AgentHookSessions()
        let base: [String: Any] = ["session_id": "a2f0", "cwd": "/w/work", "transcript_path": path,
                                   "timestamp": "2026-12-07T23:05:32.032Z"]
        func event(_ name: String, _ extra: [String: Any] = [:]) -> Data {
            T.envelope("gemini", base.merging(["hook_event_name": name]) { $1 }.merging(extra) { $1 })
        }
        T.feed(tracker, event("BeforeAgent", ["prompt": "run: touch g1.txt"]))
        T.feed(tracker, event("BeforeTool", ["tool_name": "run_shell_command",
                                             "tool_input": ["command": "touch g1.txt", "description": "test command"]]))
        let decoded = AgentHookMessage.decode(event("Notification", [
            "notification_type": "ToolPermission", "message": "Tool Confirm Shell Command requires execution",
            "details": ["type": "exec", "title": "Confirm Shell Command", "command": "touch g1.txt", "rootCommand": "touch"]]),
            now: T.now, policy: T.on)
        suite.expect(decoded?.transcript == path, "its hooks name the log that tells of a dialog turned down")
        for event in decoded?.events ?? [] { tracker.ingest(event, now: T.now) }
        var shown = T.snapshot(tracker).sessions[0]
        suite.expect(shown.permission?.tool == "Bash" && shown.permission?.detail == "touch g1.txt"
                     && shown.permission?.offersAlways == true && shown.waitingFor == nil
                     && shown.permission?.content?.complete == true,
                     "the dialog shows as a card with Allow, Always and Deny, its command whole: \(String(describing: shown.permission))")
        if let request = shown.permission?.requestID { tracker.keepInAgent("gemini:a2f0", request: request) }
        shown = T.snapshot(tracker).sessions[0]
        suite.expect(shown.permission == nil && shown.waitingFor == CodexSessionState.answerInTerminal,
                     "a release too old for the island waits in Gemini, as before")
        // A fetch names its addresses, which the card shows whole.
        let fetch = AgentHookMessage.decode(event("Notification", [
            "notification_type": "ToolPermission", "message": "Tool Web Fetch requires information",
            "details": ["type": "info", "title": "Confirm Web Fetch", "prompt": "summarize",
                        "urls": ["https://example.com/a", "https://example.com/b"]]]), now: T.now, policy: T.on)
        if case .permission(let p)? = fetch?.events.first?.kind {
            suite.expect(p.detail == "https://example.com/a\nhttps://example.com/b" && p.content?.complete == true,
                         "a fetch's card names its addresses: \(p.detail)")
        } else {
            suite.expect(false, "a fetch's notification is a permission")
        }
        T.feed(tracker, event("AfterTool", ["tool_name": "run_shell_command", "tool_input": ["command": "touch g1.txt"],
                                            "tool_response": ["llmContent": "ok"]]))
        shown = T.snapshot(tracker).sessions[0]
        suite.expect(shown.phase == .generating && shown.permission == nil, "the tool running closes the card")
    }

    static func copilot(_ suite: TestSuite) {
        let folder = URL(fileURLWithPath: "/Users/someone/.copilot")
        suite.expect(A.copilotEvents(folder: folder, session: "e079b027-bfd2-46e5-9df7-28b378350516")?.path
                     == "/Users/someone/.copilot/session-state/e079b027-bfd2-46e5-9df7-28b378350516/events.jsonl"
                     && A.copilotEvents(folder: folder, session: "../x") == nil && A.copilotEvents(folder: folder, session: "") == nil,
                     "its session's log, and never a path out of the folder")
        let asked: [Substring] = [
            #"{"type":"hook.end","data":{"hookType":"permissionRequest","success":true},"timestamp":"2026-12-07T23:02:15.217Z"}"#,
            #"{"type":"permission.requested","data":{"requestId":"ceea","permissionRequest":{"kind":"shell","fullCommandText":"rm made1.txt","canOfferSessionApproval":true},"promptRequest":{"kind":"commands","fullCommandText":"rm made1.txt","commandIdentifiers":["rm"],"canOfferSessionApproval":true}},"timestamp":"2026-12-07T23:02:15.217Z"}"#,
            #"{"type":"hook.start","data":{"hookType":"notification"},"timestamp":"2026-12-07T23:02:15.218Z"}"#,
        ]
        suite.expect(A.copilotAsk(lines: asked) == .init(request: "ceea", offersAlways: true),
                     "a command's prompt that can approve it for the folder offers Always")
        let at = ISO8601DateFormatter().date(from: "2026-12-07T23:02:15Z")!
        suite.expect(A.copilotAsk(lines: asked, since: at)?.request == "ceea" && A.copilotAsk(lines: asked, since: at.addingTimeInterval(60)) == nil,
                     "a prompt logged before the card is another's")
        let write: [Substring] = [
            #"{"type":"permission.requested","data":{"requestId":"w1","promptRequest":{"kind":"write","canOfferSessionApproval":true}},"timestamp":"2026-12-07T23:02:15.217Z"}"#,
        ]
        let cannot: [Substring] = [
            #"{"type":"permission.requested","data":{"requestId":"c1","promptRequest":{"kind":"commands","canOfferSessionApproval":false}},"timestamp":"2026-12-07T23:02:15.217Z"}"#,
        ]
        suite.expect(A.copilotAsk(lines: write)?.offersAlways == false && A.copilotAsk(lines: cannot)?.offersAlways == false
                     && A.copilotAsk(lines: ["not json", "{}"]) == nil,
                     "not for a prompt of another kind, one that can't, or no prompt at all")
        suite.expect(AgentHookMessage.copilotArguments(["path": "/w/a.ts", "old_str": "a", "new_str": "b"])["file_path"] as? String == "/w/a.ts"
                     && AgentHookMessage.copilotArguments(["path": "/w/a.ts", "file_text": "x"])["content"] as? String == "x",
                     "its file tools read with Claude Code's argument names")

        // The card: the tool its preToolUse named, its message where none did.
        let tracker = AgentHookSessions()
        func event(_ hook: String, _ extra: [String: Any] = [:]) -> Data {
            T.envelope("copilot", hook: hook, ["sessionId": "e079", "timestamp": 1_796_684_535_191.0, "cwd": "/w/work"]
                .merging(extra) { $1 })
        }
        T.feed(tracker, event("notification", ["notification_type": "permission_prompt", "message": "Run command: rm made1.txt",
                                               "title": "Permission needed"]))
        var shown = T.snapshot(tracker).sessions[0]
        suite.expect(shown.permission?.tool == "Tool" && shown.permission?.content?.full == "Run command: rm made1.txt"
                     && shown.permission?.detail.hasPrefix("Run command: rm made1.txt") == true
                     && shown.permission?.content?.complete == false,
                     "a prompt with no tool named before reads as its message, which only Deny answers: \(String(describing: shown.permission))")
        T.feed(tracker, event("postToolUseFailure", ["toolName": "bash", "toolArgs": ["command": "rm made1.txt"]]))
        T.feed(tracker, event("preToolUse", ["toolCallId": "call_1", "toolName": "edit",
                                             "toolArgs": ["path": "/w/work/a.ts", "old_str": "a\n", "new_str": "b\n"]]))
        var data = try! JSONSerialization.jsonObject(with: event("notification", [
            "notification_type": "permission_prompt", "message": "Edit a.ts"])) as! [String: Any]
        data["version"] = "1.0.122"
        let decoded = AgentHookMessage.decode(try! JSONSerialization.data(withJSONObject: data), now: T.now, policy: T.on)
        suite.expect(decoded?.version == "1.0.122", "the hook names its version")
        for event in decoded?.events ?? [] {
            if case .permission(let p) = event.kind {
                tracker.ingest(AgentHookEvent(provider: event.provider, sessionID: event.sessionID, pid: event.pid, cwd: event.cwd,
                                              date: event.date, kind: .permission(p.offering(always: true))), now: T.now)
            } else {
                tracker.ingest(event, now: T.now)
            }
        }
        shown = T.snapshot(tracker).sessions[0]
        suite.expect(shown.permission?.tool == "Edit" && shown.permission?.detail == "/w/work/a.ts"
                     && shown.permission?.diffs.first?.path == "/w/work/a.ts" && shown.permission?.offersAlways == true,
                     "an edit's card names its file and shows its diff; Always where its prompt offers it: \(String(describing: shown.permission))")
        T.feed(tracker, event("postToolUse", ["toolName": "edit", "toolArgs": ["path": "/w/work/a.ts"],
                                              "toolResult": ["resultType": "success"]]))
        suite.expect(T.snapshot(tracker).sessions[0].permission == nil, "the tool running closes the card")
    }

    static func settled(_ suite: TestSuite) {
        let since = ISO8601DateFormatter().date(from: "2026-12-07T23:05:49Z")!
        let gemini: [Substring] = [
            #"{"id":"bf18","timestamp":"2026-12-07T23:05:49.828Z","type":"gemini","content":"","toolCalls":[{"id":"run_shell_command_1","name":"run_shell_command","status":"cancelled"}]}"#,
            #"{"id":"7b41","timestamp":"2026-12-07T23:06:00.705Z","type":"info","content":"Request cancelled."}"#,
            #"{"$set":{"lastUpdated":"2026-12-07T23:06:00.705Z"}}"#,
        ]
        suite.expect(A.settled(.gemini, lines: gemini, since: since) == .denied, "Gemini's dialog turned down: Request cancelled.")
        suite.expect(A.settled(.gemini, lines: gemini, since: since.addingTimeInterval(60)) == nil,
                     "one from before the card is another request's")
        suite.expect(A.settled(.gemini, lines: Array(gemini.prefix(1)), since: since) == nil,
                     "a call marked cancelled alone, as the dialog's own record, says nothing yet")
        let copilot: [Substring] = [
            #"{"type":"permission.requested","data":{"requestId":"ceea"},"timestamp":"2026-12-07T23:02:15.217Z"}"#,
            #"{"type":"permission.completed","data":{"requestId":"ceea","toolCallId":"call_1","result":{"kind":"denied-interactively-by-user"},"decisionSource":"human_response"},"timestamp":"2026-12-07T23:02:25.231Z"}"#,
        ]
        let asked = ISO8601DateFormatter().date(from: "2026-12-07T23:02:15Z")!
        suite.expect(A.settled(.copilot, lines: copilot, since: asked, request: "ceea") == .denied,
                     "Copilot's dialog turned down in its terminal")
        suite.expect(A.settled(.copilot, lines: copilot, since: asked, request: "other") == nil,
                     "another request's answer is not this one's")
        let approved: [Substring] = [
            #"{"type":"permission.completed","data":{"requestId":"599b","result":{"kind":"approved-for-location"}},"timestamp":"2026-12-07T23:01:14.548Z"}"#,
        ]
        suite.expect(A.settled(.copilot, lines: approved, since: asked.addingTimeInterval(-70)) == .allowed,
                     "allowed there for the folder")
        suite.expect(A.settled(.claude, lines: copilot, since: asked) == nil && A.settled(.copilot, lines: [], since: asked) == nil,
                     "nothing for another agent or an empty log")
        let folder = FileManager.default.temporaryDirectory.appending(path: "openbar-417-tail-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = folder.appending(path: "events.jsonl")
        try? Data((String(repeating: "x", count: 300) + "\nline two\nline three\n").utf8).write(to: log)
        suite.expect(A.tail(log, limit: 30) == ["line two", "line three"] && A.tail(log).count == 3
                     && A.tail(folder.appending(path: "none")).isEmpty,
                     "a log's tail drops its cut first line")
    }

    static func never(_ suite: TestSuite) {
        let text = NotchClaudeSessionStrings.enUS
        suite.expect(text.answerIn(.cursor) == "Only Cursor can answer this." && text.answerIn(.amp) == "Only Amp can answer this."
                     && text.answerIn(.antigravity) == "Only Google Antigravity can answer this."
                     && text.answerIn(.trae) == "Only Trae can answer this." && text.answerIn(.pi) == "Only Pi can answer this."
                     && text.answerIn(.devin) == "Only Devin CLI can answer this."
                     && text.answerIn(.vibe) == "Only Mistral Vibe can answer this.",
                     "an agent the island never answers says so plainly")
        suite.expect(text.answerIn(.gemini) == "Answer this one in Gemini CLI." && text.answerIn(.copilot) == "Answer this one in Copilot CLI."
                     && text.answerIn(.claude) == text.answerInTerminal,
                     "one it answers, kept in the agent this time, keeps the old line")
        suite.expect(ClaudeSessionProvider.gemini.answersPermissions && ClaudeSessionProvider.copilot.answersPermissions
                     && ![ClaudeSessionProvider.cursor, .pi, .vibe, .devin, .antigravity, .amp, .trae].contains { $0.answersPermissions },
                     "Gemini CLI and Copilot CLI are answered on the island; the rest in themselves")
    }
}
