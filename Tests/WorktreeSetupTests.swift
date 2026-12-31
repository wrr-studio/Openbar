// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Setting up new worktrees (#639), on real temporary repositories with real
/// git and real commands: the same cases as worktree_setup_tests.rs.
enum WorktreeSetupTests {
    static let casesPath = "windows/src-tauri/src/sessions/worktree_setup_cases.json"

    static func run(_ suite: TestSuite) {
        guard let data = FileManager.default.contents(atPath: casesPath),
              let cases = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let repository = cases["repository"] as? [String: Any] else {
            suite.run("worktree setup: shared cases") { suite.expect(false, "cases readable at \(casesPath)") }
            return
        }
        suite.run("worktree setup: text as the shared cases say") { text(suite, cases) }
        suite.run("worktree setup: the row's own words") { settings(suite) }
        guard SessionWorktrees.git(["--version"], in: "/")?.status == 0 else { return }
        suite.run("worktree setup: git picks the files") { matching(suite, repository) }
        suite.run("worktree setup: a copy is the worktree's own") { copying(suite, repository) }
        suite.run("worktree setup: links never lead out") { links(suite, repository) }
        suite.run("worktree setup: what the page shows") { overview(suite, repository) }
        suite.run("worktree setup: Claude Code's worktrees") { claude(suite, repository) }
        suite.run("worktree setup: where a worktree starts") { base(suite, repository) }
        suite.run("worktree setup: the command") { command(suite) }
        suite.run("worktree setup: stopping the command") { stopping(suite) }
    }

    // MARK: Places

    /// A folder of its own that goes with the test.
    final class Place {
        let path: String

        init() {
            let url = FileManager.default.temporaryDirectory.appending(path: "openbar-setup-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            // /var is a link to /private/var, and git names the real one.
            let real = realpath(url.path, nil)
            defer { free(real) }
            path = real.map { String(cString: $0) } ?? url.path
        }

        convenience init(_ repository: [String: Any]) {
            self.init()
            for (file, text) in repository["tracked"] as? [String: String] ?? [:] { write(file, text) }
            git("init", "-q", "-b", "main")
            commit()
            for file in repository["ignored"] as? [String] ?? [] { write(file, "own \(file)") }
            for file in repository["untracked"] as? [String] ?? [] { write(file, "untracked") }
        }

        deinit { try? FileManager.default.removeItem(atPath: path) }

        func write(_ file: String, _ text: String) {
            let url = URL(fileURLWithPath: path + "/" + file)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: url)
        }

        func read(_ file: String) -> String? { WorktreeSetupTests.read(path + "/" + file) }

        func git(_ arguments: String...) {
            _ = SessionWorktrees.git(["-c", "user.name=t", "-c", "user.email=t@t"] + arguments, in: path)
        }

        func commit() {
            git("add", ".")
            git("commit", "-qm", "work")
        }

        func worktree(_ name: String) -> String {
            guard case .success(let made) = SessionWorktrees.create(root: path, name: name) else { return "" }
            return made
        }
    }

    static func read(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }

    static func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    // MARK: Cases

    static func text(_ suite: TestSuite, _ cases: [String: Any]) {
        func each(_ group: String, _ key: String, _ read: (String) -> String?) {
            let items = cases[group] as? [[String: Any]] ?? []
            suite.expect(!items.isEmpty, "\(group) has cases")
            for item in items {
                let text = item[key] as? String ?? ""
                suite.expect(read(text) == item["expect"] as? String, "\(group): \(text.debugDescription)")
            }
        }
        each("patterns", "text", WorktreeSetup.cleanedPattern)
        each("scripts", "script", WorktreeSetup.oneLine)
        each("orca", "text", WorktreeSetup.orcaSetup)
        each("output", "printed") { WorktreeSetup.readable(Data($0.utf8)) }
        let long = WorktreeSetup.readable(Data((0..<2000).map { "line \($0)" }.joined(separator: "\n").utf8))
        suite.expect(long.hasSuffix("line 1999") && long.hasPrefix("line ") && long.count <= WorktreeSetup.longestOutput,
                     "a long output keeps its end, from a line's start")
    }

    static func settings(_ suite: TestSuite) {
        let name = "com.openbar.tests.worktree-setup"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        WorktreeSetup.Store.save("/r", copy: [" .env", "../out", ".env"], command: " npm ci\n", now: now, defaults)
        suite.expect(WorktreeSetup.Store.load("/r", defaults) == WorktreeSetup.Settings(copy: [".env"], command: "npm ci", used: now),
                     "a repository's settings come back clean")
        suite.expect(WorktreeSetup.Store.load("/elsewhere", defaults) == WorktreeSetup.Settings(), "another one has none")
        WorktreeSetup.Store.save("/r", copy: [], command: " ", now: now, defaults)
        suite.expect(WorktreeSetup.Store.all(defaults).isEmpty, "an empty setting is no setting")
        for index in 0...WorktreeSetup.Store.limit {
            WorktreeSetup.Store.save("/r\(index)", copy: [".env"], command: "", now: now.addingTimeInterval(Double(index)), defaults)
        }
        suite.expect(WorktreeSetup.Store.all(defaults).count == WorktreeSetup.Store.limit
                     && WorktreeSetup.Store.all(defaults)["/r0"] == nil, "past the limit the oldest goes")
        suite.expect(SessionSchedule.namesLine(["a", "b", "c", "d"], total: 9) == "a, b, c +6", "three names and how many more")
        suite.expect(SessionSchedule.namesLine(["a"], total: 1) == "a", "one name alone")
    }

    static func matching(_ suite: TestSuite, _ repository: [String: Any]) {
        let place = Place(repository)
        // Another session's worktree has files of its own.
        try? Data("other".utf8).write(to: URL(fileURLWithPath: place.worktree("other") + "/.env"))
        let matches = repository["matches"] as? [[String: Any]] ?? []
        suite.expect(!matches.isEmpty, "there are cases")
        for item in matches {
            let patterns = item["patterns"] as? [String] ?? []
            let found = WorktreeSetup.matching(place.path, patterns)
            suite.expect(found == item["expect"] as? [String], "\(patterns) gives \(found)")
        }
        suite.expect(WorktreeSetup.sharedPatterns(place.path) == nil, "no shared list")
        place.write(WorktreeSetup.includeFile, "# for everyone\r\n.env\r\n\r\ncerts/dev.pem\r\n")
        suite.expect(WorktreeSetup.sharedPatterns(place.path) == [".env", "certs/dev.pem"], "a shared list, without its comments")
        suite.expect(WorktreeSetup.toCopy(place.path, own: ["config/dev.local.json", "!web/.env"])
                     == [".env", "certs/dev.pem", "config/dev.local.json"], "the person's own adds and takes back")
        var wide = Data([0xFF, 0xFE])
        wide.append(".env\r\n".data(using: .utf16LittleEndian)!)
        try? wide.write(to: URL(fileURLWithPath: place.path + "/" + WorktreeSetup.includeFile))
        suite.expect(WorktreeSetup.sharedPatterns(place.path) == [".env"], "UTF-16 is read too")
    }

    static func copying(_ suite: TestSuite, _ repository: [String: Any]) {
        let place = Place(repository)
        let worktree = place.worktree("fix")
        try? FileManager.default.createDirectory(atPath: worktree + "/config", withIntermediateDirectories: true)
        try? Data("already here".utf8).write(to: URL(fileURLWithPath: worktree + "/config/dev.local.json"))
        let went = WorktreeSetup.copy([".env", "config/dev.local.json", "web/.env", "gone"], from: place.path, to: worktree)
        suite.expect(went == WorktreeSetup.Copied(copied: [".env", "web/.env"]), "copies what is there and new: \(went)")
        suite.expect(read(worktree + "/web/.env") == "own web/.env", "with its contents")
        suite.expect(read(worktree + "/config/dev.local.json") == "already here", "never over a file")
        try? Data("changed by the session".utf8).write(to: URL(fileURLWithPath: worktree + "/.env"))
        suite.expect(place.read(".env") == "own .env", "the checkout's file stays as it was")
        // Ignored files don't keep a worktree nobody worked in.
        let base = SessionWorktrees.head(worktree) ?? ""
        suite.expect(!base.isEmpty && SessionWorktrees.takeBack(worktree, base: base) && !exists(worktree), "an unused worktree goes")
        suite.expect(SessionWorktrees.git(["rev-parse", "--verify", "--quiet", "refs/heads/openbar/fix"], in: place.path)?.status != 0,
                     "and its branch")
        let kept = place.worktree("kept")
        try? Data("edited".utf8).write(to: URL(fileURLWithPath: kept + "/app.txt"))
        suite.expect(!SessionWorktrees.takeBack(kept, base: base) && exists(kept), "one with work in it stays")
        place.git("branch", "develop")
        let moved = place.worktree("moved")
        // As a setup command may do.
        _ = SessionWorktrees.git(["switch", "-q", "develop"], in: moved)
        func there(_ branch: String) -> Bool {
            SessionWorktrees.git(["rev-parse", "--verify", "--quiet", "refs/heads/\(branch)"], in: place.path)?.status == 0
        }
        suite.expect(SessionWorktrees.takeBack(moved, base: base) && there("develop") && !there("openbar/moved"),
                     "the branch made with it goes, the person's own stays")
        let quiet = place.worktree("quiet")
        place.git("config", "status.showUntrackedFiles", "no")
        try? Data("new".utf8).write(to: URL(fileURLWithPath: quiet + "/new.txt"))
        suite.expect(!SessionWorktrees.takeBack(quiet, base: base) && exists(quiet + "/new.txt"),
                     "a new file counts even when git is set not to show it")
    }

    static func links(_ suite: TestSuite, _ repository: [String: Any]) {
        let place = Place(repository), outside = Place()
        let manager = FileManager.default
        outside.write("secret", "shared secret")
        let worktree = place.worktree("fix")
        // A linked file is copied with its contents.
        try? manager.removeItem(atPath: place.path + "/.env")
        try? manager.createSymbolicLink(atPath: place.path + "/.env", withDestinationPath: outside.path + "/secret")
        // A folder that is a link in the worktree would write somewhere else.
        try? manager.createSymbolicLink(atPath: worktree + "/certs", withDestinationPath: outside.path)
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: place.path + "/web/.env")
        let went = WorktreeSetup.copy([".env", "certs/dev.pem", "web/.env"], from: place.path, to: worktree)
        suite.expect(went == WorktreeSetup.Copied(copied: [".env", "web/.env"], missed: ["certs/dev.pem"]), "\(went)")
        suite.expect(!exists(outside.path + "/dev.pem"), "nothing is written outside")
        let copied = try? manager.attributesOfItem(atPath: worktree + "/.env")
        suite.expect(copied?[.type] as? FileAttributeType == .typeRegular && read(worktree + "/.env") == "shared secret",
                     "a file, not the link")
        let mode = (try? manager.attributesOfItem(atPath: worktree + "/web/.env"))?[.posixPermissions] as? Int
        suite.expect(mode == 0o600, "a private file stays private")
    }

    static func overview(_ suite: TestSuite, _ repository: [String: Any]) {
        let name = "com.openbar.tests.worktree-overview"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let place = Place(repository), home = Place()
        place.write("package-lock.json", "{}")
        place.write("conductor.json", #"{"scripts":{"setup":"npm ci\nnpm run db"}}"#)
        func look() -> WorktreeSetup.Overview { WorktreeSetup.overview(place.path, configHome: home.path, defaults) }
        let first = look()
        suite.expect(first.shared.isEmpty && first.copy.isEmpty && first.files.isEmpty, "nothing is copied until asked")
        suite.expect(first.suggested == [".env", ".env.local"], "the .env files are offered: \(first.suggested)")
        suite.expect(first.commands == [.init(command: "npm ci && npm run db", source: "conductor.json"),
                                        .init(command: "npm ci", source: "package-lock.json")], "and the repository's own scripts")
        WorktreeSetup.Store.save(place.path, copy: [".env"], command: "npm ci", defaults)
        let set = look()
        suite.expect(set.files == [".env", "web/.env"] && set.suggested == [".env.local"] && set.command == "npm ci",
                     "what is set shows with its files")
    }

    static func claude(_ suite: TestSuite, _ repository: [String: Any]) {
        let place = Place(repository), home = Place()
        func settings() -> WorktreeSetup.ClaudeWorktrees { WorktreeSetup.claudeWorktrees(configHome: home.path, root: place.path) }
        suite.expect(settings() == .init(), "no settings, no hook")
        home.write("settings.json", #"{"worktree":{"baseRef":"head","symlinkDirectories":[]}}"#)
        suite.expect(settings() == .init(), "where it starts is the island's to say")
        home.write("settings.json", #"{"worktree":{"symlinkDirectories":["node_modules"]}}"#)
        suite.expect(settings() == .init(shaped: true), "the person's own settings")
        place.write(".claude/settings.local.json", #"{"hooks":{"WorktreeCreate":[{"hooks":[]}]}}"#)
        suite.expect(settings() == .init(shaped: true, hook: true), "and the repository's")
    }

    /// Where a worktree starts (#686): never behind the remote, never
    /// without the person's own commits.
    static func base(_ suite: TestSuite, _ repository: [String: Any]) {
        let upstream = Place(repository), place = Place()
        suite.expect(SessionWorktrees.base(upstream.path) == "HEAD", "no remote: from the last commit")
        place.git("clone", "-q", upstream.path, ".")
        upstream.write("theirs.txt", "a commit this Mac lacks")
        upstream.commit()
        let newer = SessionWorktrees.head(upstream.path)
        guard case .success(let made) = SessionWorktrees.createForClaude(root: place.path, name: "fix") else {
            suite.expect(false, "a worktree for Claude Code")
            return
        }
        suite.expect(newer != nil && SessionWorktrees.head(made) == newer, "behind the remote: from the remote's commit")
        suite.expect(SessionWorktrees.branch(made) == "worktree-fix" && made.hasSuffix("/.claude/worktrees/fix"),
                     "with the name and place Claude Code gives it")
        place.write("local.txt", "a commit of this Mac's own")
        place.commit()
        let own = SessionWorktrees.head(place.path)
        guard case .success(let second) = SessionWorktrees.create(root: place.path, name: "next") else {
            suite.expect(false, "a worktree for another agent")
            return
        }
        suite.expect(own != nil && SessionWorktrees.head(second) == own, "commits never pushed always come along")
    }

    // MARK: The command

    static func ran(_ line: String, in place: Place) -> (WorktreeSetup.Ending, String) {
        var last = ""
        let ending = WorktreeSetup.run(line, root: place.path, worktree: place.path,
                                       environment: ["PATH": "/usr/bin:/bin"], stop: .init()) { last = $0 }
        return (ending, last)
    }

    static func command(_ suite: TestSuite) {
        let place = Place()
        let went = ran("echo one && echo two > made.txt", in: place)
        suite.expect(went == (.exited(0), "one") && place.read("made.txt") == "two\n", "runs in the worktree: \(went)")
        let broke = ran("echo 'it broke' 1>&2 && exit 3", in: place)
        suite.expect(broke == (.exited(3), "it broke"), "says how it ended: \(broke)")
        let missing = ran("openbar-no-such-command", in: place)
        suite.expect(missing.0 == .exited(127) && missing.1.contains("openbar-no-such-command"), "a command not there: \(missing)")
        suite.expect(ran("echo $OPENBAR_WORKTREE_PATH", in: place).1 == place.path, "it is told its worktree")
    }

    static func stopping(_ suite: TestSuite) {
        let place = Place()
        let stop = WorktreeSetup.Stop()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { stop.ask() }
        let started = Date()
        // It would write the file a few seconds after it was stopped.
        let ending = WorktreeSetup.run("(sleep 4; echo late > late.txt) & sleep 30", root: place.path, worktree: place.path,
                                       environment: ["PATH": "/usr/bin:/bin"], stop: stop) { _ in }
        suite.expect(ending == .stopped && Date().timeIntervalSince(started) < 4, "ends at once")
        Thread.sleep(forTimeInterval: 5)
        suite.expect(place.read("late.txt") == nil, "and what it started goes with it")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { WorktreeSetup.endAll() }
        let quit = WorktreeSetup.run("sleep 30", root: place.path, worktree: place.path,
                                     environment: ["PATH": "/usr/bin:/bin"], stop: WorktreeSetup.Stop()) { _ in }
        suite.expect(quit == .stopped, "one the app ends on its way out was stopped, and didn't fail")
        // No line ends, bytes that are no UTF-8, and no end.
        func peak() -> Int {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return usage.ru_maxrss
        }
        let before = peak()
        var longest = 0
        let flood = WorktreeSetup.Stop()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { flood.ask() }
        let endless = WorktreeSetup.run(#"tr '\0' '\377' </dev/zero & yes warn 1>&2"#, root: place.path, worktree: place.path,
                                        environment: ["PATH": "/usr/bin:/bin"], stop: flood) { longest = max(longest, $0.count) }
        suite.expect(endless == .stopped && longest > 0 && longest <= WorktreeSetup.longestOutput, "an endless output is cut: \(longest)")
        suite.expect(peak() - before < 100_000_000, "and doesn't fill the memory: \(before) then \(peak())")
    }
}
