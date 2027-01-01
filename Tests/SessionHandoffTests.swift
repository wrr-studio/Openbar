// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What a turn left behind (#404): the checks shell commands run and the
/// open items replies name, both against the fixtures Windows and Linux
/// share, and each agent's turn ledger, which counts a turn's files and
/// checks and keeps no command, path or text without previews.
enum SessionHandoffTests {
    static func run(_ suite: TestSuite) {
        suite.run("handoff: commands match the shared fixture") { commands(suite) }
        suite.run("handoff: replies match the shared fixture") { replies(suite) }
        suite.run("handoff: claude turn ledger") { claudeTurns(suite) }
        suite.run("handoff: claude previews off") { claudePrivacy(suite) }
        suite.run("handoff: claude transcript and hooks") { claudeReading(suite) }
        suite.run("handoff: codex") { codex(suite) }
        suite.run("handoff: hook agents") { hookAgents(suite) }
        suite.run("handoff: open items") { openItems(suite) }
        suite.run("handoff: away card, strip and status") { surfaces(suite) }
        suite.run("handoff: words on the island") { words(suite) }
        suite.run("handoff: shells, quotes and flags") { shells(suite) }
        suite.run("handoff: calls turned down or cut short") { refusals(suite) }
        suite.run("handoff: transcripts read again") { rereads(suite) }
        suite.run("handoff: caps and paths") { caps(suite) }
        suite.run("handoff: hook agents' diffs and unfinished edits") { hookDiffs(suite) }
        suite.run("handoff: the turn's changes page") { turnDiffPage(suite) }
    }

    // MARK: Fixtures

    private struct CommandFixture: Decodable {
        struct Case: Decodable { let command: String; let kind: String?; let unknown: Bool? }
        let cases: [Case]
    }

    private struct ReplyFixture: Decodable {
        struct Case: Decodable { let name: String; let reply: String; let items: [String] }
        let cases: [Case]
    }

    private static func fixture<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/\(name)")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    static func commands(_ suite: TestSuite) {
        guard let fixture = fixture("handoff-commands.json", as: CommandFixture.self) else {
            return suite.expect(false, "the shared commands fixture reads")
        }
        suite.expect(fixture.cases.count >= 80, "the fixture has its cases")
        for item in fixture.cases {
            let kind = SessionHandoffCommands.classify(item.command)?.rawValue
            suite.expect(kind == item.kind, "\(item.command.debugDescription): got \(kind ?? "nil"), expected \(item.kind ?? "nil")")
            guard let unknown = item.unknown else { continue }
            guard let mark = SessionHandoffMark.of(
                tool: "Bash", input: ["command": item.command], previews: false
            ) else {
                suite.expect(false, "missing check for \(item.command)")
                continue
            }
            var ledger = SessionHandoffLedger()
            ledger.started(tool: "c", mark)
            ledger.finished(tool: "c", failed: false, exitCode: 0)
            suite.expect(ledger.checks.first?.outcome == (unknown ? .unknown : .passed), item.command)
        }
        // Where the spec left it open, as the Rust side reads them.
        let agreed: [(String, SessionHandoff.CheckKind?)] = [
            ("npm ci", nil), ("pnpm ci", nil), ("bun ci", nil), ("yarn ci", .test), ("npm run ci", .test),
            ("mvn clean install", .build), ("mvn clean verify", .test), ("./gradlew clean build", .build),
            ("gradle :app:test", .test), ("make -C windows test", .test), ("sudo -E env FOO=1 make test", .test),
        ]
        for (command, kind) in agreed {
            suite.expect(SessionHandoffCommands.classify(command) == kind, "\(command): \(String(describing: kind))")
        }
        suite.expect(SessionHandoffReplies.sentences("还需要部署。然后测试。") == ["还需要部署。", "然后测试。"],
                     "full-width stops end a sentence with no space after them")
        suite.expect(SessionHandoffCommands.key("npm   test\n") == SessionHandoffCommands.key(" npm test"),
                     "runs of one command spaced apart share a key")
        suite.expect(SessionHandoffCommands.key("npm test") != SessionHandoffCommands.key("npm run lint"), "other commands don't")
        // FNV-1a 64 of "npm test", as the Rust side computes it.
        suite.expect(SessionHandoffLedger.key("") == 0xcbf2_9ce4_8422_2325, "FNV-1a's offset for nothing")
        suite.expect(SessionHandoffLedger.key("a") == 0xaf63_dc4c_8601_ec8c, "FNV-1a 64 of \"a\"")
        suite.expect(SessionHandoffCommands.label(String(repeating: "x", count: 120) + "\nsecond")?.count == 80,
                     "the label is the first line, clipped to 80")
    }

    static func replies(_ suite: TestSuite) {
        guard let fixture = fixture("handoff-replies.json", as: ReplyFixture.self) else {
            return suite.expect(false, "the shared replies fixture reads")
        }
        suite.expect(fixture.cases.count >= 25, "the fixture has its cases")
        for item in fixture.cases {
            let items = SessionHandoffReplies.openItems(item.reply)
            suite.expect(items == item.items, "\(item.name): got \(items), expected \(item.items)")
        }
        let many = "## Next steps\n" + (1...30).map { "- Step \($0)" }.joined(separator: "\n")
        suite.expect(SessionHandoffReplies.openItems(many).count == 20, "at most 20 items")
    }

    // MARK: Claude Code

    typealias E = ClaudeSessionEngineTests
    static let cwd = "/Users/me/code/app"

    static func bash(_ id: String, _ seconds: TimeInterval, _ command: String, previews: Bool = true) -> ClaudeToolUse {
        var tool = ClaudeToolUse(id: id, name: "Bash", summary: previews ? command : nil, started: E.at(seconds))
        tool.handoff = SessionHandoffMark.of(tool: "Bash", input: ["command": command], previews: previews, files: false)
        return tool
    }

    static func claudeTurns(_ suite: TestSuite) {
        let engine = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        engine.ingest(records: [E.record(status: .idle)], now: E.at(0))
        engine.ingest(hook: E.hook(.promptSubmitted, 1), now: E.at(1))
        engine.ingest(sessionID: "s1", facts: [.edited(path: cwd + "/src/a.swift", added: 3, removed: 1, at: E.at(2)),
                                              .edited(path: cwd + "/src/a.swift", added: 2, removed: 0, at: E.at(3)),
                                              .edited(path: cwd + "/README.md", added: 1, removed: 1, at: E.at(4))], now: E.at(4))
        engine.ingest(hook: E.hook(.toolStarted(bash("b1", 5, "npm test")), 5), now: E.at(5))
        suite.expect(E.only(engine, 6)?.handoff == nil, "nothing while the turn runs")
        engine.ingest(hook: E.hook(.toolFinished(id: "b1", failed: true), 7), now: E.at(7))
        engine.ingest(hook: E.hook(.toolStarted(bash("b2", 8, "npm run lint")), 8), now: E.at(8))
        engine.ingest(hook: E.hook(.toolFinished(id: "b2", failed: false), 9), now: E.at(9))
        engine.ingest(hook: E.hook(.toolStarted(bash("b3", 10, "npm   test")), 10), now: E.at(10))
        engine.ingest(hook: E.hook(.toolFinished(id: "b3", failed: false), 11), now: E.at(11))
        engine.ingest(hook: E.hook(.toolStarted(bash("b4", 12, "git status")), 12), now: E.at(12))
        engine.ingest(hook: E.hook(.toolFinished(id: "b4", failed: false), 12), now: E.at(12))
        engine.ingest(hook: E.hook(.stopped(lastText: "Done.\n\n## Next steps\n- Deploy"), 13), now: E.at(13))
        let first = E.only(engine, 14)
        let handoff = first?.handoff
        suite.expect(first?.phase == .finished && handoff != nil, "a turn that ended has its handoff")
        suite.expect(handoff?.changedCount == 2 && handoff?.added == 6 && handoff?.removed == 2,
                     "two files, their lines summed: \(String(describing: handoff))")
        suite.expect(handoff?.changed.map(\.path) == ["src/a.swift", "README.md"], "paths from the session's folder, in order")
        suite.expect(handoff?.checks.map(\.kind) == [.lint, .test] && handoff?.checks.last?.outcome == .passed,
                     "the same command again replaces its run and moves to the end; git is no check")
        suite.expect(handoff?.open.map(\.source) == [.reply] && handoff?.open.first?.text == "Deploy" && handoff?.replyRead == true,
                     "the reply's next step is open, the failed run before is not")
        suite.expect(first?.sessionHandoff?.changedCount == 2, "the whole session counts the same so far")

        // The next turn counts its own.
        engine.ingest(hook: E.hook(.promptSubmitted, 20), now: E.at(20))
        engine.ingest(hook: E.hook(.toolStarted(bash("c1", 21, "swift build")), 21), now: E.at(21))
        engine.ingest(hook: E.hook(.toolFinished(id: "c1", failed: true), 22), now: E.at(22))
        // A line of the turn before, read late, stays with that turn.
        engine.ingest(sessionID: "s1", facts: [.edited(path: cwd + "/late.swift", added: 9, removed: 0, at: E.at(6))], now: E.at(22))
        engine.ingest(hook: E.hook(.stopped(lastText: "The build fails."), 23), now: E.at(23))
        let second = E.only(engine, 24)
        suite.expect(second?.handoff?.changedCount == 0 && second?.handoff?.checks.map(\.kind) == [.build],
                     "a new turn starts its ledger empty")
        suite.expect(second?.handoff?.checks.first?.outcome == .failed && second?.handoff?.open.map(\.source) == [.check]
                     && second?.handoff?.open.first?.text == "swift build", "a failed check is open, named by its command")
        suite.expect(second?.sessionHandoff?.changedCount == 3 && second?.sessionHandoff?.checks.map(\.kind) == [.lint, .test, .build],
                     "the whole session keeps every file and each check's latest run")
        suite.expect(second?.sessionHandoff?.open == second?.handoff?.open, "its open items are the turn's")

        // Facts read again, as when transcripts are read from the start, count once.
        engine.ingest(sessionID: "s1", facts: [.edited(path: cwd + "/src/a.swift", added: 3, removed: 1, at: E.at(2))], now: E.at(25))
        suite.expect(E.only(engine, 25)?.sessionHandoff?.added == 15, "a line read twice is one edit")

        // A turn with nothing to tell keeps no handoff.
        let quiet = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        quiet.ingest(records: [E.record(status: .idle)], now: E.at(0))
        quiet.ingest(hook: E.hook(.promptSubmitted, 1), now: E.at(1))
        quiet.ingest(hook: E.hook(.toolStarted(E.tool("r1", 2, "Read", summary: "a.swift")), 2), now: E.at(2))
        quiet.ingest(hook: E.hook(.toolFinished(id: "r1", failed: false), 3), now: E.at(3))
        quiet.ingest(hook: E.hook(.stopped(lastText: "It reads fine."), 4), now: E.at(4))
        suite.expect(E.only(quiet, 5)?.handoff == nil && E.only(quiet, 5)?.sessionHandoff == nil,
                     "a turn that changed, checked and left nothing open has no handoff")

        // A turn the registry alone began, as a recap, keeps the turn before's.
        let recap = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        recap.ingest(records: [E.record(status: .idle)], now: E.at(0))
        recap.ingest(hook: E.hook(.promptSubmitted, 1), now: E.at(1))
        recap.ingest(hook: E.hook(.toolStarted(bash("t1", 2, "cargo test")), 2), now: E.at(2))
        recap.ingest(hook: E.hook(.toolFinished(id: "t1", failed: false), 3), now: E.at(3))
        recap.ingest(hook: E.hook(.stopped(lastText: nil), 4), now: E.at(4))
        recap.ingest(records: [E.record(status: .busy, changed: 10)], now: E.at(10))
        recap.ingest(records: [E.record(status: .idle, changed: 12)], now: E.at(12))
        suite.expect(E.only(recap, 13)?.handoff?.checks.map(\.kind) == [.test], "a recap leaves the last turn's handoff")

        // A check whose end never came is unknown once the turn ended.
        let cut = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        cut.ingest(records: [E.record(status: .idle)], now: E.at(0))
        cut.ingest(hook: E.hook(.promptSubmitted, 1), now: E.at(1))
        cut.ingest(hook: E.hook(.toolStarted(bash("t1", 2, "pytest")), 2), now: E.at(2))
        cut.ingest(hook: E.hook(.stopped(lastText: nil), 3), now: E.at(3))
        suite.expect(E.only(cut, 4)?.handoff?.checks.first?.outcome == .unknown, "no result told: unknown")
    }

    static func claudePrivacy(_ suite: TestSuite) {
        let diff = ClaudeFileDiffs.patch(path: cwd + "/a.swift", "@@ -1,1 +1,1 @@\n-old\n+new\n")
        func feed(_ engine: ClaudeSessionEngine, previews: Bool) {
            engine.ingest(records: [E.record(status: .idle)], now: E.at(0))
            engine.ingest(hook: E.hook(.promptSubmitted, 1), now: E.at(1))
            engine.ingest(sessionID: "s1", facts: [.edited(path: cwd + "/a.swift", added: 1, removed: 1, at: E.at(2)),
                                                  .editDiff(diff, at: E.at(2)),
                                                  .tasks(ClaudeTaskProgress.from([("Write it", "", .done), ("Ship it", "", .pending)],
                                                                                 previews: previews)!)], now: E.at(2))
            engine.ingest(hook: E.hook(.toolStarted(bash("b1", 3, "make test", previews: previews)), 3), now: E.at(3))
            engine.ingest(hook: E.hook(.toolFinished(id: "b1", failed: true), 4), now: E.at(4))
            engine.ingest(hook: E.hook(.stopped(lastText: "## Next steps\n- Tell the team"), 5), now: E.at(5))
        }
        let on = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        feed(on, previews: true)
        let shown = E.only(on, 6)?.handoff
        suite.expect(shown?.changed.first?.path == "a.swift" && shown?.checks.first?.label == "make test"
                     && shown?.diffs.count == 1 && shown?.diffs.first?.path == "a.swift", "with previews: paths, labels, diffs")
        suite.expect(shown?.open.map(\.source) == [.task, .check, .reply]
                     && shown?.open.map(\.text) == ["Ship it", "make test", "Tell the team"],
                     "tasks, then failed checks, then the reply: \(String(describing: shown?.open))")

        let off = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: false))
        feed(off, previews: false)
        let quiet = E.only(off, 6)?.handoff
        suite.expect(quiet?.changedCount == 1 && quiet?.added == 1 && quiet?.changed.first?.path == nil,
                     "without previews the files count, unnamed")
        suite.expect(quiet?.checks.first?.kind == .test && quiet?.checks.first?.label == nil && quiet?.checks.first?.outcome == .failed,
                     "the check's kind and result, no command")
        suite.expect(quiet?.diffs.isEmpty == true && quiet?.replyRead == false, "no diffs, and the reply was not read")
        suite.expect(quiet?.openCount == 2 && quiet?.open.allSatisfy { $0.text == nil } == true,
                     "the task left and the failed check count, with no words")

        // Turning previews off drops what was kept.
        on.policy = ClaudeContentPolicy(previews: false)
        let purged = E.only(on, 7)
        suite.expect(purged?.handoff?.changed.first?.path == nil && purged?.handoff?.checks.first?.label == nil
                     && purged?.handoff?.diffs.isEmpty == true && purged?.handoff?.open.allSatisfy { $0.text == nil } == true
                     && purged?.sessionHandoff?.changed.first?.path == nil,
                     "previews off forgets paths, labels, open items' words and diffs")
        suite.expect(purged?.timeline.allSatisfy { $0.handoff == nil } == true, "the published tools carry no marks")
    }

    static func claudeReading(_ suite: TestSuite) {
        func line(_ json: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: json) }
        let use = line(["type": "assistant", "timestamp": "2026-12-06T10:00:00Z", "message": [
            "model": "claude-opus-5-5", "content": [
                ["type": "tool_use", "id": "tu1", "name": "Bash", "input": ["command": "cd app && npm run typecheck"]],
                ["type": "tool_use", "id": "tu2", "name": "Bash", "input": ["command": "npm test", "run_in_background": true]],
            ]]])
        let result = line(["type": "user", "timestamp": "2026-12-06T10:00:05Z",
                           "message": ["content": [["type": "tool_result", "tool_use_id": "tu3"]]],
                           "toolUseResult": ["filePath": "/w/a.swift", "structuredPatch": [
                               ["oldStart": 1, "oldLines": 1, "newStart": 1, "newLines": 2, "lines": ["-a", "+b", "+c"]]]]])
        for previews in [true, false] {
            var reader = ClaudeTranscriptReader(policy: ClaudeContentPolicy(previews: previews), path: "/x/s.jsonl")
            let facts = reader.parse(use, now: Date()) + reader.parse(result, now: Date())
            let marks = facts.compactMap { fact -> SessionHandoffMark? in
                if case .toolStarted(let tool) = fact { return tool.handoff } else { return nil }
            }
            suite.expect(marks.map(\.check) == [.typecheck, .test], "the transcript's commands are matched")
            suite.expect(marks.last?.unknownOutcome == true, "a command sent to the background tells no result")
            suite.expect(marks.first?.label == (previews ? "cd app && npm run typecheck" : nil), "the label only with previews")
            let diffs = facts.compactMap { fact -> [ClaudeFileDiff]? in
                if case .editDiff(let diffs, _, _) = fact { return diffs } else { return nil }
            }
            suite.expect(previews ? diffs.first?.first?.added == 2 && diffs.first?.first?.removed == 1 : diffs.isEmpty,
                         "the patch is read as a diff only with previews")
        }
        let hook = try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PreToolUse", "session_id": "s1", "tool_name": "Bash", "tool_use_id": "tu9",
            "tool_input": ["command": "swift test"]])
        let off = ClaudeHookMessage.decode(hook, requestID: "r", now: Date(), policy: ClaudeContentPolicy(previews: false))
        if case .toolStarted(let tool)? = off?.fact.event {
            suite.expect(tool.handoff?.check == .test && tool.handoff?.label == nil && tool.summary == nil,
                         "the hook's command is matched in memory and not kept")
        } else {
            suite.expect(false, "PreToolUse starts a tool")
        }
    }

    // MARK: Codex

    static func codex(_ suite: TestSuite) {
        let state = CodexSessionTests.stateWithThread()
        state.setPreviews(true)
        func notify(_ method: String, _ params: [String: Any], _ seconds: TimeInterval) {
            _ = state.notify(method, params: params.merging(["threadId": "t1"]) { $1 }, now: E.at(seconds))
        }
        func command(_ id: String, _ text: String, status: String, exit: Int?, at seconds: TimeInterval) {
            var item: [String: Any] = ["type": "commandExecution", "id": id, "command": "/bin/zsh -lc '\(text)'", "status": "inProgress"]
            notify("item/started", ["item": item], seconds)
            item["status"] = status
            if let exit { item["exitCode"] = exit }
            notify("item/completed", ["item": item], seconds + 1)
        }
        notify("turn/started", ["turn": ["id": "u1"]], 1)
        command("c1", "cargo test", status: "completed", exit: 101, at: 2)
        command("c2", "cargo clippy -- -D warnings", status: "completed", exit: 0, at: 4)
        command("c3", "ls -la", status: "completed", exit: 0, at: 6)
        let change: [String: Any] = ["type": "fileChange", "id": "f1", "status": "completed", "changes": [
            ["path": "/Users/vors/Projekty/checkout-api/src/lib.rs", "kind": ["type": "update"], "diff": "@@ -1,2 +1,2 @@\n-old\n+new\n keep\n"]]]
        notify("item/started", ["item": change], 7)
        notify("item/completed", ["item": change], 8)
        suite.expect(state.snapshot(now: E.at(9), previews: true).sessions.first?.handoff == nil, "nothing while the turn runs")
        notify("turn/completed", ["turn": ["id": "u1", "status": "completed"]], 9)
        let handoff = state.snapshot(now: E.at(10), previews: true).sessions.first?.handoff
        suite.expect(handoff?.checks.map(\.kind) == [.test, .lint], "Codex's commands are matched, ls is not")
        suite.expect(handoff?.checks.first?.outcome == .failed && handoff?.checks.first?.exitCode == 101,
                     "a command that exits non-zero failed, its exit code kept")
        suite.expect(handoff?.checks.first?.label == "cargo test", "the label is the command Codex's terminal shows")
        suite.expect(handoff?.checks.last?.outcome == .passed && handoff?.checks.last?.exitCode == 0, "exit 0 passed")
        suite.expect(handoff?.changed.first?.path == "src/lib.rs" && handoff?.added == 1 && handoff?.removed == 1
                     && handoff?.diffs.count == 1, "the file change counts, with its diff")
        suite.expect(handoff?.open.map(\.source) == [.check], "the failed tests are open")

        let quiet = state.snapshot(now: E.at(10), previews: false).sessions.first?.handoff
        suite.expect(quiet?.checks.first?.label == nil && quiet?.diffs.isEmpty == true && quiet?.changed.first?.path == nil,
                     "without previews no label, path or diff goes out")
        state.setPreviews(false)
        state.setPreviews(true)
        let purged = state.snapshot(now: E.at(10), previews: true).sessions.first?.handoff
        suite.expect(purged?.checks.first?.label == nil && purged?.diffs.isEmpty == true, "turning previews off forgets them")

        notify("turn/started", ["turn": ["id": "u2"]], 20)
        command("c4", "npm run build", status: "failed", exit: nil, at: 21)
        command("c5", "npm test", status: "declined", exit: nil, at: 22)
        notify("turn/completed", ["turn": ["id": "u2", "status": "completed"]], 23)
        let next = state.snapshot(now: E.at(24), previews: true).sessions.first
        suite.expect(next?.handoff?.checks.map(\.kind) == [.build, .test] && next?.handoff?.checks.first?.outcome == .failed
                     && next?.handoff?.changedCount == 0, "the next turn counts its own; a failed status fails")
        suite.expect(next?.handoff?.checks.last?.outcome == .unknown, "a declined command never ran: unknown")
        suite.expect(next?.sessionHandoff?.checks.map(\.kind) == [.test, .lint, .build, .test] && next?.sessionHandoff?.changedCount == 1
                     && next?.sessionHandoff?.diffs.isEmpty == true,
                     "the whole thread keeps each command's latest run, and no diffs")
    }

    // MARK: Other agents

    static func hookAgents(_ suite: TestSuite) {
        let tracker = AgentHookSessions()
        let now = AgentHookSessionTests.now
        func gemini(_ hook: String, _ extra: [String: Any], at seconds: TimeInterval, policy: ClaudeContentPolicy) {
            var event: [String: Any] = ["hook_event_name": hook, "session_id": "g1", "cwd": "/w/app"]
            event.merge(extra) { $1 }
            AgentHookSessionTests.feed(tracker, AgentHookSessionTests.envelope("gemini", event), policy: policy,
                                       at: now.addingTimeInterval(seconds))
        }
        for previews in [true, false] {
            let policy = ClaudeContentPolicy(previews: previews)
            gemini("BeforeAgent", ["prompt": "fix it"], at: 0, policy: policy)
            gemini("BeforeTool", ["tool_name": "run_shell_command", "tool_input": ["command": "pnpm run lint"]], at: 1, policy: policy)
            gemini("AfterTool", ["tool_name": "run_shell_command", "tool_input": ["command": "pnpm run lint"],
                                 "tool_response": ["error": "exit 1"]], at: 2, policy: policy)
            let replace: [String: Any] = ["file_path": "/w/app/src/x.ts", "old_string": "a\nb\nc", "new_string": "a\nB\nc\nd"]
            gemini("BeforeTool", ["tool_name": "replace", "tool_input": replace], at: 3, policy: policy)
            gemini("AfterTool", ["tool_name": "replace", "tool_input": replace], at: 4, policy: policy)
            // A write that failed changed nothing.
            let write: [String: Any] = ["file_path": "/w/app/other.ts", "content": "x\n"]
            gemini("BeforeTool", ["tool_name": "write_file", "tool_input": write], at: 4.5, policy: policy)
            gemini("AfterTool", ["tool_name": "write_file", "tool_input": write, "tool_response": ["error": "denied"]], at: 4.6,
                   policy: policy)
            gemini("AfterAgent", ["prompt_response": "Fixed.\n- [ ] Run the e2e suite"], at: 5, policy: policy)
            let session = AgentHookSessionTests.snapshot(tracker, at: now.addingTimeInterval(6), previews: previews).sessions.first
            let handoff = session?.handoff
            suite.expect(handoff?.checks.map(\.kind) == [.lint] && handoff?.checks.first?.outcome == .failed,
                         "a hook agent's shell runs a check, failed as its hook says (previews \(previews))")
            suite.expect(handoff?.changedCount == 1 && handoff?.changed.first?.path == (previews ? "src/x.ts" : nil)
                         && handoff?.added == 2 && handoff?.removed == 1,
                         "its edit changed one file, its lines read from the edit's input (previews \(previews))")
            suite.expect(handoff?.open.map(\.source) == (previews ? [.check, .reply] : [.check]),
                         "open: the failed check, and the reply's item with previews (previews \(previews))")
            suite.expect(session?.timeline.allSatisfy { $0.handoff == nil } == true, "no marks go out")
        }

        // Aider never tells a command failed.
        let aider = AgentHookSessions()
        let id = "aider-1"
        func ingest(_ kind: AgentHookEvent.Kind, _ seconds: TimeInterval) {
            aider.ingest(AgentHookEvent(provider: .aider, sessionID: id, pid: 0, cwd: "/w/app",
                                        date: now.addingTimeInterval(seconds), kind: kind), now: now.addingTimeInterval(seconds))
        }
        ingest(.prompt(nil), 0)
        let use = AgentHookMessage.toolUse("Bash", input: ["command": "pytest -q"], at: now.addingTimeInterval(1),
                                           policy: ClaudeContentPolicy(previews: false))
        ingest(.toolStarted(use), 1)
        ingest(.toolFinished(id: use.id, name: "Bash", inputKey: use.inputKey, failed: false, started: nil), 2)
        ingest(.stopped(lastText: nil, failed: false), 3)
        let check = AgentHookSessionTests.snapshot(aider, at: now.addingTimeInterval(4), previews: false).sessions.first?.handoff?.checks.first
        suite.expect(check?.kind == .test && check?.outcome == .unknown, "Aider's result stays unknown")

        // The next prompt starts the turn's ledger anew.
        ingest(.prompt(nil), 10)
        ingest(.stopped(lastText: nil, failed: false), 11)
        suite.expect(AgentHookSessionTests.snapshot(aider, at: now.addingTimeInterval(12), previews: false).sessions.first?.handoff == nil,
                     "a turn that ran nothing has no handoff")
    }

    static func openItems(_ suite: TestSuite) {
        let tasks = ClaudeTaskProgress.from([("Deploy to staging", "", .current), ("Write tests", "", .done)], previews: true)
        let open = SessionHandoff.openItems(tasks: tasks, checks: [], lastText: "## Next steps\n- deploy to staging\n- Tell the team",
                                            previews: true)
        suite.expect(open.map(\.text) == ["Deploy to staging", "Tell the team"], "the reply's items skip the tasks it repeats")
        let counted = SessionHandoff.openItems(tasks: ClaudeTaskProgress(done: 1, total: 4), checks: [], lastText: nil, previews: false)
        suite.expect(counted.count == 3 && counted.allSatisfy { $0.source == .task && $0.text == nil },
                     "without previews, the tasks left as counts")
        suite.expect(SessionHandoff.relative("/w/app/a.swift", to: "/w/app") == "a.swift"
                     && SessionHandoff.relative("/w/apple/a.swift", to: "/w/app") == "/w/apple/a.swift",
                     "only paths inside the folder are shortened")
        suite.expect(SessionHandoffMark.of(tool: "Write", input: ["file_path": "/w/a"], previews: false)?.path == nil
                     && SessionHandoffMark.of(tool: "Write", input: ["file_path": "/w/a"], previews: false)?.file != nil,
                     "an edit's mark keeps its path only with previews")
    }

    // MARK: Surfaces

    static func surfaces(_ suite: TestSuite) {
        var handoff = SessionHandoff()
        handoff.open = [SessionHandoff.Open(source: .reply), SessionHandoff.Open(source: .task)]
        let at = NotchAwayTests.at
        let working = NotchAwayTests.session("a", .runningTool) { $0.lastActive = at.addingTimeInterval(-50) }
        let done = NotchAwayTests.session("a", .finished, since: 50) {
            $0.lastActive = at.addingTimeInterval(60)
            $0.handoff = handoff
        }
        let line = NotchAway.lines(since: NotchAway.mark([working], at: at), sessions: [done]).first
        suite.expect(line?.outcome == .finished && line?.open == 2, "the away card's line carries what is open")

        var counts = ClaudeSessionCounts([done, NotchAwayTests.session("b", .finished) { $0.handoff = handoff },
                                          NotchAwayTests.session("c", .idle) { $0.handoff = handoff }])
        suite.expect(counts.open == 4, "finished sessions' open items add up; an idle one's don't")
        let reading = NotchClaudeSessionsSupport.stripReading(counts)
        suite.expect(reading.last?.open == true && reading.last?.count == 4 && reading.dropLast().last?.phase == .finished,
                     "the strip's open count comes after the finished one")
        counts.open = 0
        suite.expect(!NotchClaudeSessionsSupport.stripReading(counts).contains { $0.open }, "none open, no count")

        let text = FeatureStrings.notchClaudeSessions(.enUS)
        suite.expect(text.handoffOpen(2) == "2 open" && text.handoffFiles(1) == "1 file" && text.handoffFiles(3) == "3 files"
                     && text.handoffKind(.typecheck) == "Typecheck" && text.handoffTurnChanges == "Changes in this turn",
                     "the handoff's words")
    }

    // MARK: Words on the island

    static func words(_ suite: TestSuite) {
        // Inline code in open items, as the Windows island renders it.
        suite.expect(SessionHandoff.codeSpans("Fix `npm test` now")?.map(\.text) == ["Fix ", "npm test", " now"]
                     && SessionHandoff.codeSpans("Fix `npm test` now")?.map(\.code) == [false, true, false],
                     "a backtick pair is code")
        suite.expect(SessionHandoff.codeSpans("it`s fine") == nil && SessionHandoff.codeSpans("plain") == nil,
                     "an odd backtick or none leaves the words as written")
        suite.expect(SessionHandoff.codeSpans("`a`")?.map(\.text) == ["a"], "empty plain parts drop")

        // Without previews a failed check is named by its kind, in the open list's order.
        var off = SessionHandoff()
        off.checks = [.init(kind: .lint, label: nil, outcome: .failed, exitCode: nil),
                      .init(kind: .test, label: nil, outcome: .passed, exitCode: nil),
                      .init(kind: .build, label: nil, outcome: .failed, exitCode: nil)]
        off.open = [SessionHandoff.Open(source: .task), SessionHandoff.Open(source: .check), SessionHandoff.Open(source: .check)]
        suite.expect(off.failedKind(of: off.open[1], at: 1) == .lint && off.failedKind(of: off.open[2], at: 2) == .build
                     && off.failedKind(of: off.open[0], at: 0) == nil, "previews off: Lint failed, then Build failed")
        var on = off
        on.checks[0].label = "npm run lint"
        on.checks[2].label = "swift build"
        on.open = [SessionHandoff.Open(source: .check, text: "swift build")]
        suite.expect(on.failedKind(of: on.open[0], at: 0) == .build, "previews on: the command names its check")

        // "Done · 2 open" only for a finished turn that left work open.
        let text = FeatureStrings.notchClaudeSessions(.enUS)
        var handoff = SessionHandoff()
        handoff.open = [SessionHandoff.Open(source: .reply), SessionHandoff.Open(source: .task)]
        let done = NotchAwayTests.session("a", .finished) { $0.handoff = handoff }
        suite.expect(NotchClaudeSessionsSupport.openMark(done, text: text) == "2 open", "a finished turn's open mark")
        suite.expect(NotchClaudeSessionsSupport.openMark(NotchAwayTests.session("a", .idle) { $0.handoff = handoff },
                                                         text: text) == nil, "none once it went idle")
        suite.expect(NotchClaudeSessionsSupport.openMark(NotchAwayTests.session("a", .finished), text: text) == nil,
                     "none without a handoff")
        let notice = NotchClaudeSessionsSupport.finishedNotice("Done after 4m", session: done, text: text)
        suite.expect(notice.detail == "Done after 4m · 2 open" && notice.accent == "2 open",
                     "the finished notice ends in its open count, the amber part")
        let clean = NotchClaudeSessionsSupport.finishedNotice("Done after 4m", session: NotchAwayTests.session("a", .finished),
                                                              text: text)
        suite.expect(clean.detail == "Done after 4m" && clean.accent == nil, "a clean turn's notice is as before")

        // Parity with windows/src/sessions/away.ts: the away card's open count.
        let at = NotchAwayTests.at
        let working = NotchAwayTests.session("a", .runningTool) { $0.lastActive = at.addingTimeInterval(-50) }
        let looked = NotchAwayTests.session("a", .idle, since: 50) {
            $0.lastActive = at.addingTimeInterval(60)
            $0.handoff = handoff
        }
        let line = NotchAway.lines(since: NotchAway.mark([working], at: at), sessions: [looked]).first
        suite.expect(line?.outcome == .finished, "a session opened since it finished still reads finished")
        suite.expect(line?.open == 2, "PARITY: the Mac counts its open items; Windows/Linux (away.ts openCount) does not")
    }

    // MARK: Round 2

    static func shells(_ suite: TestSuite) {
        // Quotes never split a command, and are taken off its words.
        suite.expect(SessionHandoffCommands.segments(#"git commit -m "a && b" && npm test"#)
                     == [#"git commit -m "a && b""#, "npm test"], "a quoted && splits nothing")
        suite.expect(SessionHandoffCommands.segments("a | b || c; d\ne\r\nf") == ["a", "b", "c", "d", "e", "f"],
                     "|, ||, ;, and line ends split")
        suite.expect(SessionHandoffCommands.segments("npm test 2>&1 &") == ["npm test 2>&1 &"], "a lone & does not")
        suite.expect(SessionHandoffCommands.tokens(#"'npm' "run  it" C:\tools\x.cmd "say \"hi\"" ''"#)
                     == ["npm", "run  it", #"C:\tools\x.cmd"#, #"say "hi""#, ""], "the words as a shell reads them")
        suite.expect(SessionHandoffCommands.base(#"C:\tools\NPM.CMD"#) == "npm" && SessionHandoffCommands.base("cargo.exe") == "cargo"
                     && SessionHandoffCommands.base("gradlew.bat") == "gradlew" && SessionHandoffCommands.base("./build.ps1") == "build.ps1"
                     && SessionHandoffCommands.base(".exe") == ".exe", "a Windows ending comes off, .ps1 stays")

        // The command a shell is handed names and keys the check.
        let wrapped = SessionHandoffMark.check("bash -lc 'npm   test'", previews: true)
        suite.expect(wrapped?.check == .test && wrapped?.label == "npm   test"
                     && wrapped?.key == SessionHandoffCommands.key("npm test"), "bash -lc: the inner command's label and key")
        suite.expect(SessionHandoffMark.check(#"sh -c "zsh -c 'cargo build'""#, previews: true)?.label == "cargo build",
                     "shells in shells")
        suite.expect(SessionHandoffCommands.inner("bash -c 'npm test' && ls") == "bash -c 'npm test' && ls",
                     "a shell that is not the whole command stays in the label")
        suite.expect(SessionHandoffCommands.inner("bash script.sh") == "bash script.sh"
                     && SessionHandoffCommands.classify("bash script.sh") == nil, "a shell given a script runs no known check")
        let claude = SessionHandoffMark.of(tool: "Bash", input: ["command": #"bash -c "npm run lint""#], previews: true, files: false)
        suite.expect(claude?.check == .lint && claude?.label == "npm run lint", "Claude's Bash is unwrapped too")

        let more: [(String, SessionHandoff.CheckKind?)] = [
            ("make -j test", .test), ("make -j8 -k -s check", .test), ("make -f other.mk -C app -l 2 lint", .lint),
            ("just -f ci.just typecheck", .typecheck), ("timeout -s KILL 60 npm test", .test),
            ("timeout --kill-after=5 60 pytest", .test), ("nice -5 cargo t", .test), ("python3.12 -W error -X dev -m mypy .", .typecheck),
            ("py -3 -m pytest", .test), ("python script.py", nil), ("python -m", nil), ("pnpm -r --silent run build", .build),
            ("npm -w app run lint", .lint), ("pnpm -C web --filter=x test", .test), ("yarn workspace web run typecheck", .typecheck),
            ("yarn workspace web", nil), ("npm -s tst", .test), ("prettier --list-different src", .format),
            ("cargo c --all-targets", .typecheck), ("cargo r", nil), (#"echo "a" && 'cargo' 'b'"#, .build),
            ("sudo -u ci make test", .test), ("env -u HOME FOO=1 npm test", .test),
            (#"git commit -m 'make test; npm test'"#, nil), ("dash -ec 'go vet ./...'", .lint),
        ]
        for (command, kind) in more {
            suite.expect(SessionHandoffCommands.classify(command) == kind, "\(command): \(String(describing: kind))")
        }
        // Replies: a line across, a full-width colon in a bold heading, a tab after the marker.
        suite.expect(SessionHandoffReplies.openItems("## TODO\n- Ship\n- - -\n___\n- And this") == ["Ship", "And this"],
                     "a line across is no item and leaves the list open")
        suite.expect(SessionHandoffReplies.openItems("**下一步：**\n-\t部署") == ["部署"], "a bold heading may end in a full-width colon")
        suite.expect(SessionHandoffReplies.openItems("- [x]done\n- [ ]   \n- [ ] Real") == ["Real"], "boxes without words or room")
    }

    static func refusals(_ suite: TestSuite) {
        suite.expect(SessionHandoff.isRefusal("The user doesn't want to proceed with this tool use. The tool use was rejected."),
                     "the person said no")
        suite.expect(SessionHandoff.isRefusal("Permission to use Bash has been DENIED by the auto mode classifier"),
                     "a permission denied")
        suite.expect(SessionHandoff.isRefusal("[Request interrupted by user for tool use]"), "cut short")
        suite.expect(!SessionHandoff.isRefusal("Exit code 1\nFAIL src/a.test.ts") && !SessionHandoff.isRefusal("")
                     && !SessionHandoff.isRefusal("Permission to use the cache"), "a command that failed is no refusal")

        func line(_ json: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: json) }
        func result(_ id: String, _ content: Any, at second: Int) -> Data {
            line(["type": "user", "timestamp": "2026-12-06T10:00:0\(second)Z",
                  "message": ["content": [["type": "tool_result", "tool_use_id": id, "content": content, "is_error": true]]]])
        }
        var reader = ClaudeTranscriptReader(policy: ClaudeContentPolicy(previews: true), path: "/x/s.jsonl")
        let facts = reader.parse(result("r1", "The user doesn't want to proceed with this tool use.", at: 1), now: Date())
            + reader.parse(result("r2", [["type": "text", "text": "[Request interrupted by user for tool use]"]], at: 2), now: Date())
            + reader.parse(result("r3", "Exit code 1", at: 3), now: Date())
        let finished = facts.compactMap { fact -> (String, Bool, Bool)? in
            if case .toolFinished(let id, _, let failed, let unknown) = fact { return (id, failed, unknown) } else { return nil }
        }
        suite.expect(finished.map(\.0) == ["r1", "r2", "r3"] && finished.map(\.1) == [true, true, true]
                     && finished.map(\.2) == [true, true, false], "turned down and cut short read unknown; a failure fails")

        let hook = { (extra: [String: Any]) -> ClaudeHookFact.Event? in
            var json: [String: Any] = ["hook_event_name": "PostToolUseFailure", "session_id": "s1", "tool_name": "Bash",
                                       "tool_use_id": "h1", "tool_input": ["command": "npm test"]]
            json.merge(extra) { $1 }
            let data = try! JSONSerialization.data(withJSONObject: json)
            return ClaudeHookMessage.decode(data, requestID: "r", now: Date(), policy: ClaudeContentPolicy(previews: false))?.fact.event
        }
        suite.expect(hook(["is_interrupt": true]) == .toolFinished(id: "h1", failed: true, unknown: true)
                     && hook(["error": "Permission to use Bash has been denied."]) == .toolFinished(id: "h1", failed: true, unknown: true)
                     && hook(["error": "Exit code 2"]) == .toolFinished(id: "h1", failed: true), "the hook tells the same")

        // The check goes unknown; the tool itself still reads failed among the recent tools.
        let engine = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        engine.ingest(records: [E.record(status: .idle)], now: E.at(0))
        engine.ingest(hook: E.hook(.promptSubmitted, 1), now: E.at(1))
        engine.ingest(hook: E.hook(.toolStarted(bash("t1", 2, "npm test")), 2), now: E.at(2))
        engine.ingest(sessionID: "s1", facts: [.toolFinished(id: "t1", at: E.at(3), failed: true, unknown: true)], now: E.at(3))
        engine.ingest(hook: E.hook(.toolStarted(bash("t2", 4, "npm run lint")), 4), now: E.at(4))
        engine.ingest(hook: E.hook(.toolFinished(id: "t2", failed: true, unknown: true), 5), now: E.at(5))
        engine.ingest(hook: E.hook(.toolStarted(bash("t3", 6, "swift build")), 6), now: E.at(6))
        engine.ingest(hook: E.hook(.toolFinished(id: "t3", failed: true), 7), now: E.at(7))
        engine.ingest(hook: E.hook(.stopped(lastText: nil), 8), now: E.at(8))
        let session = E.only(engine, 9)
        suite.expect(session?.handoff?.checks.map(\.outcome) == [.unknown, .unknown, .failed],
                     "turned down: unknown; failed: failed \(String(describing: session?.handoff?.checks))")
        suite.expect(session?.handoff?.open.map(\.text) == ["swift build"], "only the check that failed is open")
        suite.expect(session?.timeline.filter(\.failed).count == 3, "the recent tools keep their own failed mark")

        // A command left in the background and still running when the turn ends: unknown.
        let background = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        background.ingest(records: [E.record(status: .idle)], now: E.at(0))
        background.ingest(hook: E.hook(.promptSubmitted, 1), now: E.at(1))
        var job = E.tool("b1", 2, "Bash", summary: "npm test")
        job.handoff = SessionHandoffMark.of(tool: "Bash", input: ["command": "npm test", "run_in_background": true],
                                            previews: true, files: false)
        background.ingest(hook: E.hook(.toolStarted(job), 2), now: E.at(2))
        background.ingest(hook: E.hook(.stopped(lastText: nil), 3), now: E.at(3))
        suite.expect(E.only(background, 4)?.handoff?.checks.first?.outcome == .unknown, "still running at the turn's end: unknown")
    }

    static func rereads(_ suite: TestSuite) {
        let diff1 = ClaudeFileDiffs.patch(path: cwd + "/one.swift", "@@ -1,1 +1,1 @@\n-a\n+b\n")
        let diff2 = ClaudeFileDiffs.patch(path: cwd + "/two.swift", "@@ -1,1 +1,1 @@\n-c\n+d\n")
        func turn1() -> [ClaudeTranscriptFact] {
            [.turnBegan(E.at(90)), .toolStarted(E.tool("e1", 99, "Edit", summary: nil)),
             .toolFinished(id: "e1", at: E.at(100), failed: false),
             .edited(path: cwd + "/one.swift", added: 1, removed: 1, at: E.at(100), tool: "e1"),
             .editDiff(diff1, at: E.at(100), tool: "e1"), .turnEnded(E.at(101), completed: true)]
        }
        func turn2(ended: Bool = true) -> [ClaudeTranscriptFact] {
            [.turnBegan(E.at(103)), .toolStarted(E.tool("e2", 104, "Edit", summary: nil)),
             .toolFinished(id: "e2", at: E.at(105), failed: false),
             .edited(path: cwd + "/two.swift", added: 1, removed: 1, at: E.at(105), tool: "e2"),
             .editDiff(diff2, at: E.at(105), tool: "e2")] + (ended ? [.turnEnded(E.at(107), completed: true)] : [])
        }
        let engine = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        engine.ingest(records: [E.record(status: .idle)], now: E.at(0))
        engine.ingest(sessionID: "s1", facts: turn1(), now: E.at(101))
        // The next turn begins 2 s after the last edit, inside the old 5 s room.
        engine.ingest(hook: E.hook(.promptSubmitted, 103), now: E.at(103))
        engine.ingest(sessionID: "s1", facts: turn2(ended: false), now: E.at(105))
        // Read again from the start while the turn runs, as when previews are turned on.
        engine.ingest(sessionID: "s1", facts: turn1() + turn2(ended: false), now: E.at(106))
        engine.ingest(sessionID: "s1", facts: [.turnEnded(E.at(107), completed: true)], now: E.at(107))
        let session = E.only(engine, 108)
        suite.expect(session?.handoff?.changed.map(\.path) == ["two.swift"] && session?.handoff?.added == 1,
                     "the turn before's edit, read again, stays out of this turn: \(String(describing: session?.handoff?.changed))")
        suite.expect(session?.handoff?.diffs.map(\.path) == ["two.swift"], "and so does its diff, and this turn's comes once")
        suite.expect(session?.sessionHandoff?.changedCount == 2 && session?.sessionHandoff?.added == 2,
                     "the whole session counts each call once")

        // Previews off, then on: the turn's diffs come back once on the read again.
        engine.policy = ClaudeContentPolicy(previews: false)
        suite.expect(E.only(engine, 109)?.handoff?.diffs.isEmpty != false, "previews off: no diffs")
        engine.policy = ClaudeContentPolicy(previews: true)
        engine.ingest(sessionID: "s1", facts: turn1() + turn2(), now: E.at(110))
        engine.ingest(sessionID: "s1", facts: turn2(), now: E.at(111))
        let back = E.only(engine, 112)
        suite.expect(back?.handoff?.diffs.map(\.path) == ["two.swift"] && back?.handoff?.added == 1,
                     "previews on again: this turn's diff is back, once \(String(describing: back?.handoff?.diffs.map(\.path)))")

        // A ledger on its own: a call's edit counts once, a line without a call keeps its room.
        var ledger = SessionHandoffLedger(since: E.at(100))
        ledger.edited(path: "/a", added: 1, removed: 0, at: E.at(97), previews: true)
        ledger.edited(path: "/b", added: 1, removed: 0, at: E.at(97), tool: "x", previews: true)
        suite.expect(ledger.files.count == 1 && ledger.files.first?.path == "/a",
                     "the room for the clocks is only for lines that name no call")
        ledger.started(tool: "y", nil, at: E.at(100))
        ledger.edited(path: "/c", added: 1, removed: 0, at: E.at(95), tool: "y", previews: true)
        ledger.edited(path: "/c", added: 1, removed: 0, at: E.at(101), tool: "y", previews: true)
        suite.expect(ledger.files.map(\.path) == ["/a", "/c"] && ledger.added == 2,
                     "a call this turn began counts whatever its clock says, once")
        ledger.add(diffs: diff1, at: E.at(101), tool: "y")
        ledger.add(diffs: diff1, at: E.at(101), tool: "y")
        ledger.add(diffs: diff2, at: E.at(99), tool: "z")
        suite.expect(ledger.diffs.count == 1, "a call's diff is kept once, and a turn before's not at all")
        ledger.purge()
        ledger.add(diffs: diff1, at: E.at(101), tool: "y")
        suite.expect(ledger.diffs.count == 1, "after previews went off, the call's diff may come back")
        var next = ledger
        next.begin(at: E.at(200))
        suite.expect(next.isEmpty && next.diffs.isEmpty && next.since == E.at(200), "the next turn starts empty")

        // A turn the registry saw begin dates from its prompt once that is read.
        let early = ClaudeSessionEngine(policy: ClaudeContentPolicy(previews: true))
        early.ingest(records: [E.record(status: .idle)], now: E.at(0))
        early.ingest(records: [E.record(status: .busy, changed: 10)], now: E.at(10))
        early.ingest(sessionID: "s1", facts: [.turnBegan(E.at(9)), .toolStarted(bash("k1", 9.5, "npm test")),
                                              .toolFinished(id: "k1", at: E.at(11), failed: false)], now: E.at(11))
        early.ingest(hook: E.hook(.stopped(lastText: nil), 12), now: E.at(12))
        suite.expect(E.only(early, 13)?.handoff?.checks.map(\.kind) == [.test], "a check begun before the registry said busy counts")
    }

    static func caps(_ suite: TestSuite) {
        var ledger = SessionHandoffLedger()
        for index in 0..<405 {
            ledger.edited(path: "/w/f\(index).swift", added: 2, removed: 1, tool: "t\(index)", previews: true)
        }
        ledger.edited(path: "/w/f404.swift", added: 1, removed: 0, tool: "again", previews: true)
        for index in 0..<45 {
            ledger.started(tool: "c\(index)", SessionHandoffMark.check("npm run test:\(index)", previews: true))
        }
        let built = SessionHandoff.build(turn: ledger, session: ledger, tasks: nil, lastText: nil, previews: true, cwd: "/w")
        suite.expect(built.turn?.changed.count == 400 && built.turn?.changedCount == 405, "400 files listed, every one counted")
        suite.expect(built.turn?.added == 811 && built.turn?.removed == 405, "the lines of files past the list count too")
        suite.expect(built.turn?.checks.count == 40 && built.turn?.checks.first?.label == "npm run test:5", "the latest 40 checks")
        suite.expect(built.session?.diffs.isEmpty == true, "the whole session's handoff carries no diffs")

        // Paths from the session's folder.
        let cases: [(String, String, String)] = [
            ("/w/app/a.swift", "/w/app", "a.swift"), ("/w/app/a.swift", "/w/app/", "a.swift"),
            ("/w/apple/a.swift", "/w/app", "/w/apple/a.swift"), ("/papp/a.ts", "/p", "/papp/a.ts"),
            ("/W/App/a.swift", "/w/app", "/W/App/a.swift"), ("/w/app", "/w/app", "/w/app"),
            (#"C:\Users\Me\App\src\Main.ts"#, #"c:\users\me\app"#, #"src\Main.ts"#),
            ("C:/Users/me/app/src/a.ts", #"C:\Users\me\app\"#, "src/a.ts"),
            (#"C:\Users\me\app\src/a.ts"#, "c:/users/me/app", "src/a.ts"),
            (#"D:\other\a.ts"#, #"C:\Users\me\app"#, #"D:\other\a.ts"#), (#"C:\appx\a.ts"#, #"C:\app"#, #"C:\appx\a.ts"#),
            ("/w/app/a.swift", "", "/w/app/a.swift"),
        ]
        for (path, cwd, expected) in cases {
            let got = SessionHandoff.relative(path, to: cwd)
            suite.expect(got == expected, "relative(\(path), \(cwd)): got \(got), expected \(expected)")
        }
        suite.expect(SessionHandoff.isWindowsPath("C:") && SessionHandoff.isWindowsPath(#"a\b"#) && !SessionHandoff.isWindowsPath("/a:b")
                     && !SessionHandoff.isWindowsPath("é:"), "a drive or a backslash")
    }

    static func hookDiffs(_ suite: TestSuite) {
        let now = AgentHookSessionTests.now
        for previews in [true, false] {
            let tracker = AgentHookSessions()
            let policy = ClaudeContentPolicy(previews: previews)
            func gemini(_ hook: String, _ extra: [String: Any], at seconds: TimeInterval) {
                var event: [String: Any] = ["hook_event_name": hook, "session_id": "g2", "cwd": "/w/app"]
                event.merge(extra) { $1 }
                AgentHookSessionTests.feed(tracker, AgentHookSessionTests.envelope("gemini", event), policy: policy,
                                           at: now.addingTimeInterval(seconds))
            }
            gemini("BeforeAgent", ["prompt": "fix it"], at: 0)
            let replace: [String: Any] = ["file_path": "/w/app/src/x.ts", "old_string": "a\nb", "new_string": "a\nB"]
            gemini("BeforeTool", ["tool_name": "replace", "tool_input": replace], at: 1)
            gemini("AfterTool", ["tool_name": "replace", "tool_input": replace], at: 2)
            // An edit whose end never came, as the turn stopped first, changed nothing known.
            let write: [String: Any] = ["file_path": "/w/app/lost.ts", "content": "x\ny\n"]
            gemini("BeforeTool", ["tool_name": "write_file", "tool_input": write], at: 3)
            gemini("AfterAgent", ["prompt_response": "Done."], at: 4)
            let handoff = AgentHookSessionTests.snapshot(tracker, at: now.addingTimeInterval(5), previews: previews).sessions.first?.handoff
            suite.expect(handoff?.changedCount == 1 && handoff?.added == 1 && handoff?.removed == 1,
                         "only the edit that ended counts (previews \(previews)): \(String(describing: handoff))")
            suite.expect(previews ? handoff?.diffs.map(\.path) == ["src/x.ts"] && handoff?.diffs.first?.added == 1
                : handoff?.diffs.isEmpty == true, "its diff, with previews only (previews \(previews))")
            let whole = AgentHookSessionTests.snapshot(tracker, at: now.addingTimeInterval(5), previews: previews).sessions.first?.sessionHandoff
            suite.expect(whole?.diffs.isEmpty == true, "the whole session's handoff has none")
            if previews {
                // A new turn's diffs are its own.
                gemini("BeforeAgent", ["prompt": "again"], at: 10)
                gemini("AfterAgent", ["prompt_response": "Nothing to do."], at: 11)
                suite.expect(AgentHookSessionTests.snapshot(tracker, at: now.addingTimeInterval(12)).sessions.first?.handoff == nil,
                             "the next turn starts with no diffs")
            }
        }
        // At most 30 diffs, the latest.
        var ledger = SessionHandoffLedger()
        for index in 0..<35 {
            let mark = SessionHandoffMark.of(tool: "Write", input: ["file_path": "/w/f\(index)", "content": "x\n"], previews: true)
            ledger.started(tool: "w\(index)", mark)
            ledger.finished(tool: "w\(index)", failed: false)
        }
        suite.expect(ledger.diffs.count == 30 && ledger.diffs.first?.path == "/w/f5" && ledger.changedCount == 35,
                     "the latest 30 diffs stay")
        ledger.purge()
        suite.expect(ledger.diffs.isEmpty && ledger.files.allSatisfy { $0.path == nil }, "previews off forgets them")
        suite.expect(SessionHandoffMark.of(tool: "Edit", input: ["file_path": "/w/a", "old_string": "a", "new_string": "b"],
                                           previews: false)?.diff == nil, "no diff is made without previews")
    }

    static func turnDiffPage(_ suite: TestSuite) {
        var handoff = SessionHandoff()
        handoff.changedCount = 1
        handoff.diffs = [ClaudeFileDiffs.patch(path: "a.swift", "@@ -1,1 +1,1 @@\n-a\n+b\n")].flatMap { $0 }
        let ended = NotchAwayTests.at.addingTimeInterval(-10)
        let done = NotchAwayTests.session("a", .finished) {
            $0.handoff = handoff
            $0.turnEndedAt = ended
        }
        typealias Page = NotchClaudeSessionsSupport
        suite.expect(Page.turnDiff(done, shown: true, of: ended) != nil, "opened on this turn: shown")
        suite.expect(Page.turnDiff(done, shown: false, of: ended) == nil, "closed: not shown")
        let working = NotchAwayTests.session("a", .generating) {
            $0.handoff = handoff
            $0.turnEndedAt = ended
        }
        suite.expect(Page.turnDiff(working, shown: true, of: ended) == nil, "a new turn under way closes it")
        let next = NotchAwayTests.session("a", .finished) {
            $0.handoff = handoff
            $0.turnEndedAt = ended.addingTimeInterval(30)
        }
        suite.expect(Page.turnDiff(next, shown: true, of: ended) == nil,
                     "the next turn's end never opens it again by itself")
        var empty = handoff
        empty.diffs = []
        suite.expect(Page.turnDiff(NotchAwayTests.session("a", .finished) { $0.handoff = empty; $0.turnEndedAt = ended },
                                   shown: true, of: ended) == nil, "no diffs, no page")
    }
}

