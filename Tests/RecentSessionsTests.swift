// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Recent (#332): the same cases the Windows and Linux app reads
/// (`windows/src-tauri/src/sessions/recent_cases`), scanning that changes
/// nothing, command lines, hiding, and a removed worktree made again.
enum RecentSessionsTests {
    static let casesFolder = "windows/src-tauri/src/sessions/recent_cases"
    /// The cases were written on 2026-11-20; the tests look at them from the day after.
    static let fixtureNow = Date(timeIntervalSince1970: 1_795_255_200)

    static func run(_ suite: TestSuite) {
        suite.run("recent shared cases") { sharedCases(suite) }
        suite.run("recent keeps prompts out without previews") { privacy(suite) }
        suite.run("recent reads only a long file's ends") { longFile(suite) }
        suite.run("recent scanning changes nothing") { scanning(suite) }
        suite.run("recent window and live sessions") { window(suite) }
        suite.run("recent arguments and command lines") { commands(suite) }
        suite.run("recent lists Grok's sessions") { grok(suite) }
        suite.run("recent hiding, names, search, groups") { showing(suite) }
        suite.run("recent folders and a worktree made again") { folders(suite) }
    }

    static func cases(_ suite: TestSuite) -> [[String: Any]] {
        guard let data = FileManager.default.contents(atPath: casesFolder + "/cases.json"),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            suite.expect(false, "recent cases readable at \(casesFolder)")
            return []
        }
        return list
    }

    static func url(_ file: String) -> URL { URL(fileURLWithPath: casesFolder).appending(path: file) }

    static func facts(_ item: [String: Any], previews: Bool) -> (RecentSessions.Agent, RecentSessions.Facts) {
        let file = item["file"] as? String ?? ""
        let (head, tail) = RecentSessions.headAndTail(url(file)) ?? (Data(), Data())
        if item["agent"] as? String == "codex" {
            return (.codex, RecentSessions.codexFacts(head: head, tail: tail, previews: previews))
        }
        let id = String(file.dropLast(".jsonl".count))
        return (.claude, RecentSessions.claudeFacts(id: id, head: head, tail: tail, previews: previews))
    }

    static func row(_ item: [String: Any], previews: Bool) -> RecentSessions.Row? {
        var (agent, facts) = facts(item, previews: previews)
        if facts.id.isEmpty { facts.id = RecentSessions.rolloutID(item["file"] as? String ?? "") ?? "" }
        let names = previews
            ? RecentSessions.codexNames(FileManager.default.contents(atPath: casesFolder + "/session_index.jsonl") ?? Data())
            : [:]
        return RecentSessions.row(agent, facts: facts, home: "/h", modified: Date(timeIntervalSince1970: 1000),
                                  agentTitle: names[facts.id], exists: { _ in true })
    }

    static func sharedCases(_ suite: TestSuite) {
        let all = cases(suite)
        suite.expect(all.count >= 18, "all recent cases read")
        for item in all {
            let file = item["file"] as? String ?? "?"
            for previews in [false, true] {
                let row = row(item, previews: previews)
                suite.expect((row != nil) == (item["included"] as? Bool == true), "\(file) included (previews \(previews))")
                guard let row else { continue }
                if let ending = item["ending"] as? String { suite.expect(row.ending.rawValue == ending, "\(file) ending \(row.ending)") }
                if let cwd = item["cwd"] as? String { suite.expect(row.cwd == cwd, "\(file) cwd \(row.cwd)") }
                if let branch = item["branch"] as? String { suite.expect(row.branch == branch, "\(file) branch \(row.branch ?? "nil")") }
                if let project = item["project"] as? String { suite.expect(row.project == project, "\(file) project \(row.project)") }
                if let id = item["id"] as? String { suite.expect(row.id == id, "\(file) id") }
                if let resets = item["resetsAt"] as? Double {
                    suite.expect(row.resetsAt?.timeIntervalSince1970 == resets, "\(file) resetsAt")
                }
                if let background = item["canBackground"] as? Bool { suite.expect(row.canBackground == background, "\(file) canBackground") }
                let key = previews ? "titleOn" : "titleOff"
                if item.keys.contains(key) {
                    let want = item[key] as? String
                    suite.expect(row.title == want, "\(file) \(key): \(row.title ?? "nil") ≠ \(want ?? "nil")")
                }
            }
        }
    }

    static func privacy(_ suite: TestSuite) {
        for item in cases(suite) {
            let (_, facts) = facts(item, previews: false)
            suite.expect(facts.firstPrompt == nil && facts.agentTitle == nil, "\(item["file"] ?? "") keeps no prompt")
            guard let row = row(item, previews: false) else { continue }
            let shown = [row.title ?? "", row.project, row.branch ?? "", row.cwd].joined(separator: " ")
            for word in ["PELICAN", "OTTER", "delete the build", "refactor", "LIMIT please", "long task"] {
                suite.expect(!shown.contains(word), "\(item["file"] ?? "") shows \(word)")
            }
        }
    }

    static func longFile(_ suite: TestSuite) {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: "openbar-recent-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: folder) }
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "big.jsonl")
        var data = Data()
        func line(_ object: [String: Any]) {
            data.append(try! JSONSerialization.data(withJSONObject: object))
            data.append(0x0A)
        }
        line(["type": "user", "cwd": "/repo/big", "entrypoint": "cli", "timestamp": "2026-11-20T10:00:00Z",
              "message": ["content": "first words"]])
        let filler = String(repeating: "x", count: 900)
        for _ in 0..<4000 { line(["type": "attachment", "cwd": "/repo/middle", "pad": filler]) }
        line(["type": "user", "cwd": "/repo/big", "timestamp": "2026-11-21T10:00:00Z", "message": ["content": "last words"]])
        line(["type": "assistant", "timestamp": "2026-11-21T10:00:05Z", "message": ["stop_reason": "end_turn", "content": []]])
        try? data.write(to: file)
        suite.expect(data.count > 3_000_000, "the file is long")
        guard let (head, tail) = RecentSessions.headAndTail(file) else { return suite.expect(false, "read") }
        suite.expect(head.count <= RecentSessions.headBytes && tail.count <= RecentSessions.tailBytes, "only the ends are read")
        let facts = RecentSessions.claudeFacts(id: "big", head: head, tail: tail, previews: true)
        suite.expect(facts.firstPrompt == "first words", "the first prompt comes from the head")
        suite.expect(facts.cwd == "/repo/big", "the last folder comes from the tail")
        suite.expect(facts.ending == .finished, "the ending comes from the tail")
        suite.expect(facts.ended == AgentTimestamp.parse("2026-11-21T10:00:05Z"), "the end time comes from the tail")

        let short = folder.appending(path: "s.jsonl")
        try? Data("{\"a\":1}\n{\"b\":2}".utf8).write(to: short)
        let ends = RecentSessions.headAndTail(short)
        suite.expect(ends?.tail.isEmpty == true && RecentSessions.records(ends?.head ?? Data()).count == 2,
                     "a short file is read once, its last line too")
        suite.expect(RecentSessions.headAndTail(folder.appending(path: "missing.jsonl")) == nil, "a missing file reads as nothing")
        let empty = RecentSessions.claudeFacts(id: "x", head: Data(), tail: Data(), previews: true)
        suite.expect(RecentSessions.row(.claude, facts: empty, home: "/h", modified: Date(), agentTitle: nil, exists: { _ in true }) == nil,
                     "an empty file makes no row")
    }

    /// A home laid out as the agents keep them, with every case in it.
    static func home(_ suite: TestSuite) -> (root: URL, claude: URL, codex: URL) {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: "openbar-recent-\(UUID().uuidString)")
        let claude = root.appending(path: ".claude"), codex = root.appending(path: ".codex")
        let project = claude.appending(path: "projects/-repo-app"), day = codex.appending(path: "sessions/2026/11/20")
        try? manager.createDirectory(at: project.appending(path: "S1/subagents"), withIntermediateDirectories: true)
        try? manager.createDirectory(at: day, withIntermediateDirectories: true)
        for item in cases(suite) {
            let file = item["file"] as? String ?? ""
            let to = (item["agent"] as? String == "codex" ? day : project).appending(path: file)
            try? manager.copyItem(at: url(file), to: to)
        }
        // A subagent's transcript, a level deeper, is never listed.
        try? manager.copyItem(at: url("claude-finished.jsonl"), to: project.appending(path: "S1/subagents/agent-1.jsonl"))
        try? manager.copyItem(at: url("session_index.jsonl"), to: codex.appending(path: "session_index.jsonl"))
        return (root, claude, codex)
    }

    static func snapshot(_ root: URL) -> [String] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let all = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys)?.allObjects as? [URL] ?? []
        return all.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            let data = (try? Data(contentsOf: url)).map { String($0.hashValue) } ?? "-"
            return "\(url.path) \(values?.fileSize ?? -1) \(values?.contentModificationDate?.timeIntervalSince1970 ?? -1) \(data)"
        }.sorted()
    }

    static func scanning(_ suite: TestSuite) {
        let (root, claude, codex) = home(suite)
        defer { try? FileManager.default.removeItem(at: root) }
        let before = snapshot(root)
        let cache = RecentSessions.Cache()
        let rows = RecentSessions.scan(claudeHomes: [claude], codexHomes: [codex], days: 30, previews: true, live: [],
                                       cache: cache, now: fixtureNow)
        let included = cases(suite).filter { $0["included"] as? Bool == true }.count
        suite.expect(rows.count == included, "every included case lists once (\(rows.count) of \(included))")
        suite.expect(rows.allSatisfy { $0.folder == .missing }, "the cases' folders aren't on this Mac")
        suite.expect(zip(rows, rows.dropFirst()).allSatisfy { $0.endedAt >= $1.endedAt }, "newest first")
        let again = RecentSessions.scan(claudeHomes: [claude], codexHomes: [codex], days: 30, previews: true, live: [],
                                        cache: cache, now: fixtureNow)
        suite.expect(again == rows, "a second scan from the cache gives the same rows")
        suite.expect(snapshot(root) == before, "scanning changed nothing in the agents' folders")
    }

    static func window(_ suite: TestSuite) {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: "openbar-recent-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: root) }
        let project = root.appending(path: "projects/-repo")
        try? manager.createDirectory(at: project, withIntermediateDirectories: true)
        let file = project.appending(path: "s.jsonl")
        try? manager.copyItem(at: url("claude-finished.jsonl"), to: file)
        let scan = { (days: Int, now: Date, live: Set<String>, cache: RecentSessions.Cache) in
            RecentSessions.scan(claudeHomes: [root], codexHomes: [], days: days, previews: false, live: live, cache: cache, now: now)
        }
        let cache = RecentSessions.Cache()
        suite.expect(scan(2, fixtureNow, [], cache).count == 1, "ended inside the window")
        suite.expect(scan(1, fixtureNow.addingTimeInterval(86_400), [], cache).isEmpty, "ended before the window")
        suite.expect(scan(2, fixtureNow, ["s"], cache).isEmpty, "running again: left out")
        try? manager.setAttributes([.modificationDate: fixtureNow.addingTimeInterval(-5 * 86_400)], ofItemAtPath: file.path)
        suite.expect(scan(2, fixtureNow, [], RecentSessions.Cache()).isEmpty, "a file older than the window isn't opened")
        suite.expect(RecentSessions.clampDays(0) == 1 && RecentSessions.clampDays(400) == 90 && RecentSessions.clampDays(7) == 7,
                     "days stay between 1 and 90")
        let row = { (key: String, ended: Double) in
            RecentSessions.Row(key: key, id: String(key.split(separator: ":")[1]), agent: .claude, home: "/h", cwd: "/r",
                               project: "r", startedAt: Date(timeIntervalSince1970: ended - 10),
                               endedAt: Date(timeIntervalSince1970: ended), ending: .finished, folder: .ok,
                               canBackground: true, canFork: true)
        }
        let settled = RecentSessions.settle([row("claude:a", 10), row("claude:run", 50), row("claude:b", 30), row("claude:a", 20)],
                                            live: ["run"])
        suite.expect(settled.map(\.key) == ["claude:b", "claude:a"] && settled.last?.endedAt.timeIntervalSince1970 == 20,
                     "settle drops live ones and keeps the newer copy")
    }

    static func commands(_ suite: TestSuite) {
        typealias R = RecentSessions
        suite.expect(R.arguments(.claude, id: "S1", mode: .terminal) == ["--resume", "S1"], "claude resume")
        suite.expect(R.arguments(.claude, id: "S1", mode: .background) == ["--bg", "--resume", "S1"], "claude in the background, no flags")
        suite.expect(R.arguments(.claude, id: "S1", mode: .background, prompt: " go on ") == ["--bg", "--resume", "S1", "--", "go on"],
                     "a prompt goes after --")
        suite.expect(R.arguments(.claude, id: "S1", mode: .fork) == ["--resume", "S1", "--fork-session"], "claude fork")
        suite.expect(R.arguments(.claude, id: "S1", mode: .fork, forkWorktree: "fix-fork")
            == ["--resume", "S1", "--fork-session", "--worktree", "fix-fork"], "a fork in a worktree of its own")
        suite.expect(R.arguments(.codex, id: "T1", mode: .terminal) == ["resume", "T1"], "codex resume")
        suite.expect(R.arguments(.codex, id: "T1", mode: .fork) == ["fork", "T1"], "codex fork")
        suite.expect(R.arguments(.codex, id: "T1", mode: .background).isEmpty, "codex's background has no command line")
        suite.expect(R.commandLine(.claude, id: "abc-1", folder: "/Users/me/My Project", variable: nil)
            == "cd '/Users/me/My Project' && claude --resume abc-1", "a folder with a space is quoted")
        suite.expect(R.commandLine(.claude, id: "abc-1", folder: "/r/it's", variable: ("CLAUDE_CONFIG_DIR", "/Users/me/.claude 2"))
            == "cd '/r/it'\\''s' && CLAUDE_CONFIG_DIR='/Users/me/.claude 2' claude --resume abc-1", "a quote and an account")
        suite.expect(R.commandLine(.codex, id: "t1", folder: "/r/zażółć", variable: ("CODEX_HOME", "/h/.codex-work"))
            == "cd '/r/zażółć' && CODEX_HOME=/h/.codex-work codex resume t1", "unicode, and a Codex home")
        suite.expect(R.arguments(.grok, id: "s-1", mode: .terminal) == ["--resume=s-1"]
            && R.arguments(.grok, id: "s-1", mode: .fork) == ["--resume=s-1", "--fork-session"]
            && R.arguments(.grok, id: "s-1", mode: .background).isEmpty, "grok resume and fork, in a terminal only")
        suite.expect(R.commandLine(.grok, id: "s-1", folder: "/work/shop", variable: nil) == "cd /work/shop && grok --resume=s-1",
                     "grok's command line")
        let user = URL(fileURLWithPath: "/Users/me")
        suite.expect(R.codexVariable("/Users/me/.codex", user: user) == nil, "the usual Codex home needs nothing")
        suite.expect(R.codexVariable("/Users/me/.codex-work", user: user)?.1 == "/Users/me/.codex-work", "another home is named")
        suite.expect(R.rolloutID("rollout-2026-12-03T15-57-28-01a23c69-114c-77b1-880d-287069dd0cf4.jsonl")
            == "01a23c69-114c-77b1-880d-287069dd0cf4", "a rollout's thread id")
        suite.expect(R.rolloutID("rollout-short.jsonl") == nil && R.rolloutID("other.jsonl") == nil, "not a rollout")
        let long = String(repeating: "word ", count: 60)
        suite.expect(R.oneLine("  fix\n the   login\tbug ") == "fix the login bug", "one line")
        suite.expect(R.oneLine(long).count == R.titleLimit && R.oneLine(long).hasSuffix("…"), "a long title is cut")
    }

    /// Grok CLI's `sessions/<folder>/<id>/summary.json` (#602).
    static func grok(_ suite: TestSuite) {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appending(path: "openbar-recent-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: home) }
        let now = Date(), iso = ISO8601DateFormatter()
        func write(_ id: String, ended: TimeInterval = 60, _ extra: [String: Any]?) {
            let folder = home.appending(path: "sessions/work-shop/\(id)")
            try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
            var data = Data("{".utf8)
            if let extra {
                let common: [String: Any] = [
                    "info": ["id": id, "cwd": "/work/shop"], "created_at": iso.string(from: now.addingTimeInterval(-3600)),
                    "updated_at": iso.string(from: now.addingTimeInterval(-ended)), "session_summary": "x",
                    "generated_title": "Cart\n totals", "num_messages": 3, "num_chat_messages": 5,
                ]
                data = (try? JSONSerialization.data(withJSONObject: common.merging(extra) { $1 })) ?? data
            }
            try? data.write(to: folder.appending(path: "summary.json"))
        }
        write("s-1", [:])
        // Renamed just now, last used two minutes ago.
        write("s-2", ended: 5, ["last_active_at": iso.string(from: now.addingTimeInterval(-120)), "title_is_manual": true, "generated_title": "Mine", "session_kind": "fork", "head_branch": "fix/cart"])
        // Left out: opened and closed again (Grok's own opening messages
        // count as chat), a `grok -p` run, a subagent's, one hidden, one at
        // work now and one that can't be read.
        write("empty", ["num_messages": 0, "num_chat_messages": 2])
        write("script", ["session_kind": "headless"])
        write("child", ["session_kind": "subagent_fork"])
        write("hidden", ["hidden": true])
        write("live", [:])
        write("broken", nil)
        let before = snapshot(home)
        func scan(previews: Bool) -> [RecentSessions.Row] {
            RecentSessions.scan(claudeHomes: [], codexHomes: [], grokHome: home, days: 7, previews: previews, live: ["grok:live"],
                                cache: RecentSessions.Cache(), now: now)
        }
        let rows = scan(previews: true)
        suite.expect(rows.map(\.key) == ["grok:s-1", "grok:s-2"], "only what the person ran and ended: \(rows.map(\.key))")
        guard rows.count == 2 else { return }
        suite.expect(rows[0].title == "Cart totals" && rows[0].cwd == "/work/shop" && rows[0].project == "shop"
                     && rows[0].provider == .grok && !rows[0].canBackground && rows[0].canFork && rows[0].ending == .unknown,
                     "with its title and folder: \(rows[0])")
        suite.expect(rows[0].branch == nil && rows[1].branch == "fix/cart", "and its branch")
        suite.expect(abs(now.timeIntervalSince(rows[0].endedAt) - 60) < 2 && abs(now.timeIntervalSince(rows[1].endedAt) - 120) < 2,
                     "and when it was last used")
        suite.expect(scan(previews: false).map(\.title) == [nil, "Mine"], "without previews only a name the person gave")
        suite.expect(RecentSessions.customName(rows[0], in: ["grok:s-1": "Totals"]) == "Totals"
                     && RecentSessions.customName(rows[1], in: ["grok:s-1": "Totals"]) == nil,
                     "a name given in the island while it ran stays")
        suite.expect(snapshot(home) == before, "nothing in Grok's folder changed")
    }

    static func showing(_ suite: TestSuite) {
        typealias R = RecentSessions
        let now = Date(timeIntervalSince1970: 1_796_310_000)
        let row = { (id: String, project: String, title: String?, ended: Double) in
            R.Row(key: "claude:\(id)", id: id, agent: .claude, home: "/h", cwd: "/r/\(project)", project: project,
                  branch: "feat/login", title: title, startedAt: now.addingTimeInterval(-ended - 60),
                  endedAt: now.addingTimeInterval(-ended), ending: .finished, folder: .ok, canBackground: true, canFork: true)
        }
        var raw = R.hiding("claude:a", in: "")
        raw = R.hiding("claude:b", in: raw)
        raw = R.hiding("claude:a", in: raw)
        suite.expect(R.hiddenKeys(raw) == ["claude:b", "claude:a"], "a key hidden twice is kept once, newest last")
        suite.expect(R.hiddenKeys(R.showing(["claude:a"], in: raw)) == ["claude:b"], "undo shows it again")
        let many = (0..<(R.hiddenLimit + 5)).reduce("") { R.hiding("claude:\($1)", in: $0) }
        suite.expect(R.hiddenKeys(many).count == R.hiddenLimit, "the oldest hidden keys go first")
        let rows = [row("a", "app", "A", 10), row("b", "app", nil, 20), row("c", "Café", "Login form", 30)]
        let visible = R.visible(rows, hidden: "claude:a", clearedAt: now.addingTimeInterval(-25).timeIntervalSince1970)
        suite.expect(visible.map(\.id) == ["b"], "hidden and cleared ones leave")
        suite.expect(R.name(rows[0], custom: "Mine", now: now) == "Mine", "the island's own name first")
        suite.expect(R.name(rows[0], custom: " ", now: now) == "A", "then the agent's title")
        suite.expect(R.name(rows[1], custom: nil, now: now).hasPrefix("Claude Code · "), "then the agent and when")
        let name = { R.name($0, custom: nil, now: now) }
        suite.expect(R.search(rows, "cafe", name: name).map(\.id) == ["c"], "search folds accents and case")
        suite.expect(R.search(rows, "login FORM", name: name).map(\.id) == ["c"], "every word must match")
        suite.expect(R.search(rows, "  ", name: name).count == 3, "an empty search keeps all")
        suite.expect(R.search([row("d", "x", nil, 1)], "secret", name: name).isEmpty, "a title left out can't match")
        let groups = R.groups([rows[2], rows[0], rows[1]], by: .project)
        suite.expect(groups.map(\.title) == ["Café", "app"] && groups[1].rows.map(\.id) == ["a", "b"], "groups by project in order")
        suite.expect(R.groups(rows, by: .agent).map(\.title) == ["Claude Code"], "groups by agent")
        suite.expect(R.groups(rows, by: .none).isEmpty, "no groups for one list")
        let en = Locale(identifier: "en_US")
        suite.expect(R.ago(now.addingTimeInterval(-5), now: now, locale: en) == "1m", "a moment ago")
        suite.expect(R.ago(now.addingTimeInterval(-3 * 3600 - 1800), now: now, locale: en) == "3h", "hours, whole")
        suite.expect(R.ago(now.addingTimeInterval(-2 * 86_400), now: now, locale: en) == "2d", "days")
        suite.expect(R.ago(now.addingTimeInterval(-15 * 86_400), now: now, locale: en) == "2w", "weeks")
        suite.expect(R.ago(now.addingTimeInterval(30), now: now, locale: en) == "1m", "a clock ahead isn't negative")
    }

    static func folders(_ suite: TestSuite) {
        let there: Set<String> = ["/repo/app"]
        let exists = { there.contains($0) }
        suite.expect(RecentSessions.folderState("/repo/app", exists: exists) == .ok, "a folder that's there")
        suite.expect(RecentSessions.folderState("/repo/app/.claude/worktrees/fix", exists: exists) == .worktreeGone,
                     "Claude Code's removed worktree")
        suite.expect(RecentSessions.folderState("/repo/app/.openbar/worktrees/fix/web", exists: exists) == .worktreeGone,
                     "the island's removed worktree, deeper inside")
        suite.expect(RecentSessions.folderState("/repo/gone/.claude/worktrees/fix", exists: exists) == .missing, "repository gone too")
        suite.expect(RecentSessions.folderState("/elsewhere", exists: exists) == .missing, "a folder that's gone")

        // A real repository: the island's worktree removed, then made again on its kept branch.
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: "openbar-recent-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: folder) }
        let root = folder.appending(path: "repo")
        try? manager.createDirectory(at: root, withIntermediateDirectories: true)
        guard SessionWorktrees.gitExecutable(path: ClaudeCLI.shell().environment["PATH"]) != nil else {
            return suite.expect(true, "git is not installed here")
        }
        let git = { (arguments: [String]) in
            _ = SessionWorktrees.git(["-c", "user.name=t", "-c", "user.email=t@t"] + arguments, in: root.path)
        }
        try? "one\n".write(to: root.appending(path: "a.txt"), atomically: true, encoding: .utf8)
        git(["init", "-q", "-b", "main"])
        git(["add", "."])
        git(["commit", "-qm", "init"])
        guard let realRoot = SessionWorktrees.state(of: root.path).root,
              case .success(let path) = SessionWorktrees.create(root: realRoot, name: "fix") else {
            return suite.expect(false, "a worktree to remove")
        }
        try? "work\n".write(to: URL(fileURLWithPath: path).appending(path: "b.txt"), atomically: true, encoding: .utf8)
        _ = SessionWorktrees.git(["-c", "user.name=t", "-c", "user.email=t@t", "add", "."], in: path)
        _ = SessionWorktrees.git(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "work"], in: path)
        suite.expect(SessionWorktrees.remove(path, force: false) == .removed, "the worktree is removed, its branch kept")
        suite.expect(RecentSessions.folderState(path, exists: { manager.fileExists(atPath: $0) }) == .worktreeGone,
                     "Recent sees it gone")
        switch SessionWorktrees.recreate(cwd: path, branch: nil) {
        case .success(let back):
            suite.expect(back == path && manager.fileExists(atPath: path + "/b.txt"), "made again with its commit")
        case .failure(let failure):
            suite.expect(false, "recreate failed: \(failure.message)")
        }
        // Made again a second time from nothing on that branch: git says why not.
        if case .success = SessionWorktrees.recreate(cwd: path, branch: nil) {
            suite.expect(false, "a worktree that's there can't be made twice")
        }
        let claudeGone = realRoot + "/.claude/worktrees/new-one"
        if case .success = SessionWorktrees.recreate(cwd: claudeGone, branch: nil) {
            suite.expect(manager.fileExists(atPath: claudeGone), "a branch that's gone too starts from HEAD")
        } else {
            suite.expect(false, "a worktree whose branch is gone starts from HEAD")
        }
    }
}
