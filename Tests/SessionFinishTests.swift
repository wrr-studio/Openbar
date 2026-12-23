// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Finishing a session's work (#618), on real temporary repositories with a
/// real remote beside them and a stand-in `gh`. The same cases as
/// `finish_tests.rs`.
enum SessionFinishTests {
    static func run(_ suite: TestSuite) {
        suite.run("finish: addresses") { addresses(suite) }
        suite.run("finish: checks and logs") { checks(suite) }
        suite.run("finish: what the strip shows") { views(suite) }
        guard SessionWorktrees.gitInstalled else { return }
        SessionFinish.forTests()
        suite.run("finish: steps from the repository") { steps(suite) }
        suite.run("finish: commit") { commits(suite) }
        suite.run("finish: refused commits") { refused(suite) }
        suite.run("finish: new branch") { branches(suite) }
        suite.run("finish: see changes") { changes(suite) }
        suite.run("finish: push") { pushes(suite) }
        suite.run("finish: pull request") { pullRequest(suite) }
        suite.run("finish: checks followed") { followed(suite) }
        suite.run("finish: clean up") { cleanUp(suite) }
        suite.run("finish: what stays") { stays(suite) }
        suite.run("finish: edge cases") { edges(suite) }
    }

    // MARK: A repository

    /// A clone on `feat/x` with one commit on the remote's `main`.
    final class Repo {
        let base: URL
        let root: String
        let bare: String

        init() {
            base = FileManager.default.temporaryDirectory.appending(path: "openbar-finish-\(UUID().uuidString)")
            let folder = base.appending(path: "repo").path
            bare = base.appending(path: "remote.git").path
            for path in [folder, bare] { try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true) }
            _ = SessionFinish.git(["init", "-q", "--bare", "-b", "main"], bare)
            _ = SessionFinish.git(["init", "-q", "-b", "main"], folder)
            root = SessionFinish.rootOf(folder) ?? folder
            for (key, value) in [("user.name", "Sample"), ("user.email", "sample@example.com"), ("commit.gpgsign", "false"),
                                 ("core.hooksPath", ".git/hooks")] { git("config", key, value) }
            write("a.txt", "one\n")
            write("b.txt", "one\n")
            git("add", ".")
            git("commit", "-qm", "First")
            git("remote", "add", "origin", bare)
            git("push", "-q", "origin", "main")
            git("fetch", "-q")
            git("switch", "-q", "-c", "feat/x")
        }

        deinit { try? FileManager.default.removeItem(at: base) }

        @discardableResult func git(_ arguments: String...) -> String { SessionFinishTests.at(root, arguments) }

        func write(_ path: String, _ text: String) { SessionFinishTests.write(root + "/" + path, text) }

        func hook(_ name: String, _ script: String) {
            write(".git/hooks/\(name)", "#!/bin/sh\n\(script)\n")
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root + "/.git/hooks/\(name)")
        }

        var head: String { git("rev-parse", "HEAD") }

        func status(_ touched: [String] = [], _ gh: SessionFinish.GH? = nil,
                    look: SessionFinish.Look = .online) -> SessionFinish.Status? {
            SessionFinish.status(root, keys: Set(touched.map { SessionHandoffLedger.key(root + "/" + $0) }), name: "Dark mode",
                                 look: look, gh: gh)
        }

        @discardableResult func commit(_ files: [String], _ message: String, branch: String? = nil) -> Result<String, SessionFinish.Problem> {
            SessionFinish.commit(root, head: head, picked: files, message: message, branch: branch)
        }

        func open(_ head: String? = nil) -> Result<SessionFinish.Opened, SessionFinish.Problem> {
            SessionFinish.openPR(root, head: head ?? self.head, branch: nil, gh: nil)
        }

        /// The branch as the remote has it.
        func pushed(_ branch: String) -> String? {
            git("ls-remote", bare, "refs/heads/\(branch)").split(separator: "\t").first.map(String.init)
        }

        /// Reads as a GitHub repository, while git still talks to the folder.
        func onGitHub() { git("remote", "set-url", "--push", "origin", "https://github.com/sample/app.git") }

        /// A worktree made on `openbar/x`, one commit ahead.
        func worktree(_ maker: String = ".openbar") -> String {
            onGitHub()
            let folder = "\(root)/\(maker)/worktrees/x"
            git("worktree", "add", "-q", "-b", "openbar/x", folder, "origin/main")
            SessionFinishTests.write(folder + "/a.txt", "two\n")
            SessionFinishTests.at(folder, ["commit", "-qam", "Change a"])
            return folder
        }
    }

    @discardableResult static func at(_ folder: String, _ arguments: [String]) -> String {
        let output = SessionFinish.git(arguments, folder)
        return output.map { String(decoding: $0.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
    }

    static func write(_ path: String, _ text: String) {
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try? text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    static func ok(_ text: String) -> ClaudeCLI.Output { ClaudeCLI.Output(status: 0, out: Data(text.utf8), error: "") }
    static func no(_ error: String) -> ClaudeCLI.Output { ClaudeCLI.Output(status: 1, out: Data(), error: error) }

    static func listed(_ state: String, _ head: String, owner: String = "sample") -> String {
        #"[{"number":7,"url":"https://github.com/sample/app/pull/7","state":"\#(state)","isDraft":true,"headRefOid":"\#(head)","headRepositoryOwner":{"login":"\#(owner)"}}]"#
    }

    static func check(_ name: String, _ status: String, _ conclusion: String, _ started: String = "2026-01-01T10:00:00Z", job: Int = 1) -> String {
        #"{"__typename":"CheckRun","name":"\#(name)","workflowName":"CI","status":"\#(status)","conclusion":"\#(conclusion)","startedAt":"\#(started)","detailsUrl":"https://github.com/sample/app/actions/runs/1/job/\#(job)"}"#
    }

    static let log = "\u{feff}2026-01-01T10:00:00.0000000Z ##[group]Run tests\n"
        + "2026-01-01T10:00:01.0000000Z \u{1b}[31mThemeTests\u{1b}[0m: 1 of 48\r\n"
        + "2026-01-01T10:00:02.0000000Z ##[error]Process completed with exit code 1.\n"
        + "2026-01-01T10:00:03.0000000Z Post job cleanup.\n"

    /// A `gh` with one pull request, whose checks are `rollup`.
    static func gitHub(_ state: String, _ head: String, _ rollup: String = "[]") -> SessionFinish.GH {
        { arguments, _ in
            precondition(!arguments.contains("merge"), "nothing here merges")
            switch (arguments[0], arguments[1]) {
            case ("pr", "list"): return ok(listed(state, head))
            case ("pr", "view"): return ok(#"{"headRefOid":"\#(head)","statusCheckRollup":\#(rollup)}"#)
            case ("api", _) where arguments[3].contains("/compare/"): return ok("diverged\n")
            // As gh 2.97 and later answers for a log with colors.
            case ("api", _) where arguments[3].hasSuffix("/logs") && !arguments.contains("--allow-escape-sequences"):
                return no("the response contains terminal escape sequences; pass --allow-escape-sequences to output it anyway")
            case ("api", _) where arguments[3].hasSuffix("/logs"): return ok(log)
            default: return ok("")
            }
        }
    }

    static func failure<T>(_ result: Result<T, SessionFinish.Problem>) -> SessionFinish.Problem? {
        if case .failure(let problem) = result { return problem }
        return nil
    }

    // MARK: Reading alone

    static func addresses(_ suite: TestSuite) {
        for url in ["https://github.com/o/r.git", "https://user:token@github.com/o/r", "git@github.com:o/r.git",
                    "git@github-work:o/r.git", "ssh://git@github.com:22/o/r.git"] {
            let address = SessionFinish.Address(url)
            suite.expect(address?.name == "github.com/o/r" && address?.isGitHub == true, "read \(url)")
        }
        suite.expect(SessionFinish.Address("git@gitlab.com:g/s/r.git")?.name == "gitlab.com/g/s/r", "a deeper path")
        for url in ["/srv/r.git", "file:///srv/o/r", "C:/repos/r.git"] {
            suite.expect(SessionFinish.Address(url) == nil, "\(url) is a folder")
        }
        let page = { (url: String) in SessionFinish.Address(url)?.newPR("fix/a#1", base: "main") }
        suite.expect(page("git@gitlab.com:g/r.git")
            == "https://gitlab.com/g/r/-/merge_requests/new?merge_request%5Bsource_branch%5D=fix%2Fa%231", "GitLab's page")
        suite.expect(page("https://github.com/o/r") == "https://github.com/o/r/compare/main...fix/a%231?expand=1", "GitHub's page")
        suite.expect(page("https://git.example.com/o/r") == nil, "no page known")
        let arguments = SessionFinish.pushArguments(remote: "origin", branch: "x")
        suite.expect(!arguments.contains { $0.hasPrefix("+") || $0.contains("force") || $0.contains("no-verify") || $0.contains("upstream") },
                     "a push forces and skips nothing")
        suite.expect((0..<7).map { Int(SessionFinish.pauseLength($0) / 60) } == [1, 2, 4, 8, 16, 30, 30], "the pause grows")
    }

    static func parsed(_ items: [String]) -> [SessionFinish.Check] {
        SessionFinish.parseChecks(try? JSONSerialization.jsonObject(with: Data("[\(items.joined(separator: ","))]".utf8)))
    }

    static func checks(_ suite: TestSuite) {
        let found = parsed([check("Tests", "COMPLETED", "FAILURE"), check("Build", "COMPLETED", "SUCCESS"),
                            check("Tests", "IN_PROGRESS", "", "2026-01-01T11:00:00Z"), check("Docs", "COMPLETED", "SKIPPED"),
                            check("Slow", "COMPLETED", "CANCELLED"), #"{"context":"ci/old","state":"ERROR"}"#])
        suite.expect(found.map(\.name) == ["Tests", "Build", "Docs", "Slow", "ci/old"], "each check once")
        suite.expect(found.map(\.state) == [.running, .passed, .skipped, .cancelled, .failed], "the latest run counts")
        suite.expect(found.map(\.hasLog) == [true, true, true, true, false], "GitHub's own have a log")
        suite.expect(SessionFinish.parseChecks(nil).isEmpty, "no checks")
        suite.expect(SessionFinish.logEnd(log) == "Run tests\nThemeTests: 1 of 48\nProcess completed with exit code 1.",
                     "the log ends at its error")
        suite.expect(SessionFinish.plain("\u{1b}[31mred\u{1b}[0m\r\nnext\rlast") == "red\nnext\nlast", "no terminal codes")
    }

    static func views(_ suite: TestSuite) {
        var status = SessionFinish.Status(step: .open, head: "a")
        var pr = SessionFinish.PR(number: 7, url: "", draft: true, checks: parsed([check("Tests", "QUEUED", "")]))
        status.pr = pr
        suite.expect(SessionFinish.view(status) == .open && SessionFinish.stepsDone(.open, pr: pr) == 2, "checks run")
        pr.checks = parsed([check("Tests", "COMPLETED", "SUCCESS")])
        suite.expect(pr.allPassed && SessionFinish.stepsDone(.open, pr: pr) == 3, "checks passed")
        pr.checks = parsed([check("Slow", "COMPLETED", "CANCELLED"), check("Tests", "COMPLETED", "FAILURE")])
        status.pr = pr
        suite.expect(SessionFinish.view(status) == .failed && pr.broken?.name == "Tests", "a failed one before a cancelled one")
        status.step = .checking
        suite.expect(SessionFinish.view(status) == nil, "nothing is claimed until GitHub answers")
        status.step = .openPR
        suite.expect(SessionFinish.view(status, pushedHead: "a") == .pushed, "left to the browser")
        suite.expect(SessionFinish.firstMessage("  Fix\n the   login ") == "Fix the login", "the message is one line")
        suite.expect(SessionFinish.firstMessage(String(repeating: "a", count: 90)).count == 72, "and no longer than 72")
    }

    // MARK: On a repository

    static func steps(_ suite: TestSuite) {
        let repo = Repo()
        suite.expect(repo.status() == nil, "nothing left to do")
        repo.write("a.txt", "two\n")
        repo.write("b.txt", "two\n")
        let ready = repo.status(["a.txt"])
        suite.expect(ready?.step == .commit && ready?.branch == "feat/x" && ready?.needsBranch == false, "changes to commit")
        suite.expect(ready?.files.map(\.path) == ["a.txt", "b.txt"] && ready?.files.map(\.touched) == [true, false],
                     "the session's own come first")
        repo.commit(["a.txt"], "Change a")
        let next = repo.status(["a.txt"])
        suite.expect(next?.step == .openPR && next?.ahead == 1 && next?.fileCount == 1, "the file nobody picked holds nothing up")
        suite.expect(SessionFinish.status("/not/here", name: "", gh: nil) == nil, "no folder")
        suite.expect(SessionFinish.status(repo.base.path, name: "", gh: nil) == nil, "not a repository")
        // However the agent names the file.
        repo.write("web/app.ts", "x\n")
        let touched = { (name: String) in
            SessionFinish.status(repo.root + "/web", keys: [SessionHandoffLedger.key(name)], name: "", gh: nil)?
                .files.first { $0.path == "web/app.ts" }?.touched
        }
        suite.expect(touched(repo.root + "/web/app.ts") == true && touched("app.ts") == true && touched("web/app.ts") == true,
                     "found by each name")
        suite.expect(touched("other/app.ts") == false, "and by no other")
    }

    static func commits(_ suite: TestSuite) {
        let repo = Repo()
        repo.write("a.txt", "two\n")
        repo.write("b.txt", "two\n")
        repo.write("new [1].txt", "new\n")
        repo.write("staged.txt", "staged\n")
        repo.git("add", "staged.txt")
        let made = repo.commit(["a.txt", "new [1].txt"], "  Change a\n\nWith a body  ")
        suite.expect(made == .success(repo.head), "committed")
        suite.expect(repo.git("show", "--name-only", "--format=", "HEAD") == "a.txt\nnew [1].txt", "only what was picked")
        suite.expect(repo.git("log", "-1", "--format=%B") == "Change a\n\nWith a body", "the message")
        let left = repo.git("status", "--porcelain")
        suite.expect(left.contains("M b.txt") && left.contains("A  staged.txt"), "the rest stays")
        repo.git("mv", "a.txt", "moved.txt")
        try? FileManager.default.removeItem(atPath: repo.root + "/b.txt")
        repo.commit(["moved.txt", "b.txt"], "Move")
        suite.expect(repo.git("ls-files") == "moved.txt\nnew [1].txt\nstaged.txt", "a move and a delete go whole")

        // Two clicks from the same page.
        repo.write("moved.txt", "x\n")
        let head = repo.head
        suite.expect(failure(SessionFinish.commit(repo.root, head: head, picked: ["moved.txt"], message: "x", branch: nil)) == nil, "first")
        repo.write("moved.txt", "y\n")
        suite.expect(failure(SessionFinish.commit(repo.root, head: head, picked: ["moved.txt"], message: "x", branch: nil)) == .moved,
                     "the second click does nothing")
        repo.hook("pre-commit", "sleep 1")
        let group = DispatchGroup()
        let now = repo.head
        DispatchQueue.global().async(group: group) {
            _ = SessionFinish.commit(repo.root, head: now, picked: ["moved.txt"], message: "x", branch: nil)
        }
        Thread.sleep(forTimeInterval: 0.6)
        suite.expect(failure(repo.commit(["moved.txt"], "x")) == .busy, "one action at a time")
        group.wait()
    }

    static func refused(_ suite: TestSuite) {
        let repo = Repo()
        repo.write("a.txt", "two\n")
        suite.expect(failure(repo.commit(["a.txt"], " \n ")) == .emptyMessage, "no message")
        suite.expect(failure(repo.commit([], "x")) == .nothingPicked, "no file")
        suite.expect(failure(repo.commit(["b.txt"], "x")) == .nothingPicked, "a file with no changes")
        repo.write(".env", "KEY=1\n")
        repo.write("id_rsa", "key\n")
        let ready = repo.status()
        suite.expect(ready?.fileCount == 1 && ready?.leftOut == 2, "secrets are left out")
        suite.expect(failure(repo.commit([".env"], "x")) == .nothingPicked, "and can't be asked for")
        repo.write("new.txt", "new\n")
        repo.hook("pre-commit", "echo 'checking'; echo 'lint: 2 errors' >&2; exit 1")
        let head = repo.head
        if case .hook(let message, let output)? = failure(repo.commit(["a.txt", "new.txt"], "x")) {
            suite.expect(message == "lint: 2 errors" && output.contains("checking"), "the hook's words")
        } else {
            suite.expect(false, "the hook refuses")
        }
        suite.expect(repo.head == head && repo.git("status", "--porcelain").contains("?? new.txt"), "a new file is new again")

        let merge = Repo()
        merge.write("a.txt", "ours\n")
        merge.commit(["a.txt"], "Ours")
        merge.git("switch", "-q", "-c", "other", "main")
        merge.write("a.txt", "theirs\n")
        merge.commit(["a.txt"], "Theirs")
        merge.git("merge", "feat/x")
        suite.expect(merge.status(["a.txt"])?.merging == true, "a merge is under way")
        suite.expect(failure(merge.commit(["a.txt"], "x")) == .merging, "and left alone")
    }

    static func branches(_ suite: TestSuite) {
        let repo = Repo()
        repo.git("switch", "-q", "main")
        repo.write("a.txt", "two\n")
        let ready = repo.status(["a.txt"])
        suite.expect(ready?.needsBranch == true && ready?.branchIdea == "dark-mode", "a branch comes first")
        let head = repo.head
        for (name, problem) in [(nil, .needsBranch), ("main", .badBranch), ("a b", .badBranch), ("--force", .badBranch),
                                ("feat/x", .branchTaken)] as [(String?, SessionFinish.Problem)] {
            suite.expect(failure(repo.commit(["a.txt"], "x", branch: name)) == problem, "refused \(name ?? "none")")
        }
        repo.commit(["a.txt"], "x", branch: "dark-mode")
        suite.expect(repo.git("branch", "--show-current") == "dark-mode" && repo.git("rev-parse", "main") == head, "main stays put")
        repo.git("checkout", "-q", "--detach")
        repo.write("a.txt", "three\n")
        let detached = repo.status(["a.txt"])
        suite.expect(detached?.needsBranch == true && detached?.branch == nil && detached?.branchIdea == "dark-mode-2", "a detached HEAD")
    }

    static func changes(_ suite: TestSuite) {
        let repo = Repo()
        repo.write("a.txt", "two\n")
        repo.write("new.txt", "new\n")
        repo.write("empty.txt", "")
        repo.write(".env", "KEY=1\n")
        let diffs = (SessionFinish.changes(repo.root) ?? []).sorted { $0.path < $1.path }
        suite.expect(diffs.map(\.path) == ["a.txt", "empty.txt", "new.txt"], "every file but the secret")
        suite.expect(diffs.map(\.change) == [.update, .add, .add], "what happened to each")
        suite.expect(diffs.first?.added == 1 && diffs.first?.removed == 1, "its lines")
        suite.expect(repo.git("status", "--porcelain").contains("?? new.txt"), "the index is left alone")
    }

    static func pushes(_ suite: TestSuite) {
        let repo = Repo()
        repo.write("a.txt", "two\n")
        repo.commit(["a.txt"], "Change a")
        let head = repo.head
        let main = repo.pushed("main")
        let settings = repo.git("config", "--local", "--list")
        repo.hook("pre-push", "echo 'tests: 1 failed' >&2; exit 1")
        if case .hook(let message, _)? = failure(repo.open()) {
            suite.expect(message == "tests: 1 failed", "a push hook's words")
        } else {
            suite.expect(false, "a push hook refuses")
        }
        try? FileManager.default.removeItem(atPath: repo.root + "/.git/hooks/pre-push")
        suite.expect(repo.open() == .success(.pushed(nil)), "pushed, with no page to open")
        suite.expect(repo.pushed("feat/x") == head && repo.pushed("main") == main, "the branch and nothing else")
        suite.expect(repo.git("config", "--local", "--list") == settings, "no setting written")
        suite.expect(failure(repo.open("0000")) == .moved, "an old page")
        repo.git("commit", "-q", "--amend", "-m", "Again")
        suite.expect(failure(repo.open()) == .rejected && repo.pushed("feat/x") == head, "never overwritten")

        // The remote calls another branch its default than the last fetch said.
        let other = Repo()
        other.write("a.txt", "two\n")
        other.commit(["a.txt"], "Change a")
        _ = other.open()
        _ = SessionFinish.git(["symbolic-ref", "HEAD", "refs/heads/feat/x"], other.bare)
        other.write("a.txt", "three\n")
        other.commit(["a.txt"], "More")
        suite.expect(failure(other.open()) == .defaultBranch, "the remote's own default")
        other.git("switch", "-q", "main")
        other.write("b.txt", "two\n")
        other.git("commit", "-qam", "On main")
        suite.expect(failure(other.open()) == .needsBranch, "main asks for a branch")
        other.git("remote", "remove", "origin")
        suite.expect(failure(other.open()) == .noRemote, "nowhere to push")
    }

    static func pullRequest(_ suite: TestSuite) {
        let repo = Repo()
        // git reaches the folder by GitHub's address, which `gh` is asked with.
        repo.git("remote", "set-url", "origin", "https://github.com/sample/app.git")
        repo.git("config", "url.\(repo.bare).insteadOf", "https://github.com/sample/app.git")
        repo.write("a.txt", "two\n")
        repo.commit(["a.txt"], "Change a\n\nBecause.")
        repo.write("b.txt", "two\n")
        repo.commit(["b.txt"], "Change b")
        // `remote get-url` already gives the folder back, so the address is told apart by --push.
        repo.git("remote", "set-url", "--push", "origin", "git@github.com:sample/app.git")
        repo.git("config", "url.\(repo.bare).pushInsteadOf", "git@nowhere:")
        suite.expect(repo.status(look: .here)?.host == .github, "read as GitHub's")
        var answer = "[]"
        let gh: SessionFinish.GH = { arguments, _ in
            arguments[0] == "repo" ? ok(#"{"isFork":false,"parent":null}"#)
                : arguments[1] == "view" ? ok("{}") : ok(answer)
        }
        let head = repo.head
        suite.expect(repo.status([], gh, look: .here)?.step == .checking, "not asked yet")
        suite.expect(repo.status([], gh)?.step == .openPR, "none yet")
        answer = listed("OPEN", head)
        suite.expect(repo.status([], gh)?.pr?.number == 7, "found")
        suite.expect(repo.status([], gh, look: .here)?.pr?.number == 7, "and remembered")
        answer = listed("OPEN", head, owner: "someone-else")
        suite.expect(repo.status([], gh)?.step == .openPR, "another fork's branch")
        answer = listed("MERGED", head)
        suite.expect(repo.status([], gh) == nil, "merged, the main checkout has nothing left to do")
        answer = listed("CLOSED", head)
        suite.expect(repo.status([], gh)?.step == .openPR, "closed without merging")
        repo.git("branch", "-m", "feat/y")
        suite.expect(repo.status([]) { _, _ in no("gh auth login") }?.step == .openPR, "signed out")
    }

    static func followed(_ suite: TestSuite) {
        let repo = Repo()
        let folder = repo.worktree()
        let head = at(folder, ["rev-parse", "HEAD"])
        let look = { (items: [String]) in
            SessionFinish.status(folder, name: "", gh: gitHub("OPEN", head, "[\(items.joined(separator: ","))]"))?.pr
        }
        suite.expect(look([])?.running == false, "no checks")
        suite.expect(look([check("Tests", "QUEUED", "")])?.running == true, "running")
        suite.expect(look([check("Tests", "COMPLETED", "SUCCESS")])?.allPassed == true, "passed")
        suite.expect(look([check("Tests", "COMPLETED", "CANCELLED")])?.broken?.state == .cancelled, "cancelled")
        suite.expect(look([check("Tests", "COMPLETED", "FAILURE")])?.broken?.name == "Tests", "failed")
        let gh = gitHub("OPEN", head)
        suite.expect((try? SessionFinish.log(folder, check: "Tests", gh: gh).get())?.hasPrefix("Run tests") == true, "its log")
        suite.expect(failure(SessionFinish.log(folder, check: "Other", gh: gh)) == .noLog, "no such check")
    }

    static func cleanUp(_ suite: TestSuite) {
        // Squashed or rebased, the default branch has other commits: only the
        // pull request's own head counts, so none of the three needs a fetch.
        for maker in [".openbar", ".claude"] {
            let repo = Repo()
            let folder = repo.worktree(maker)
            let head = at(folder, ["rev-parse", "HEAD"])
            let gh = gitHub("MERGED", head)
            let merged = SessionFinish.status(folder, name: "", gh: gh)
            suite.expect(merged?.step == .merged && merged?.worktree == true, "\(maker): merged")
            let remove = { (force: Bool) in SessionFinish.removeMade(folder, force: force) }
            write(folder + "/new.txt", "x\n")
            suite.expect(SessionFinish.cleanUp(folder, head: head, anyway: false, gh: gh, remove: remove) == .unsaved,
                         "\(maker): a file nobody committed is asked about")
            suite.expect(FileManager.default.fileExists(atPath: folder + "/new.txt"), "\(maker): and stays")
            suite.expect(SessionFinish.cleanUp(folder, head: head, anyway: true, gh: gh, remove: remove) == nil, "\(maker): gone")
            suite.expect(!FileManager.default.fileExists(atPath: folder), "\(maker): the folder too")
            suite.expect(repo.git("branch", "--list", "openbar/x").isEmpty, "\(maker): and its branch")
            suite.expect(SessionFinish.cleanUp(folder, head: head, anyway: true, gh: gh, remove: remove) == .moved,
                         "\(maker): a second click finds nothing")
        }
    }

    /// Found in the review of #626.
    static func edges(_ suite: TestSuite) {
        let format = Repo()
        format.hook("pre-commit", "for f in a.txt new.txt; do sed 's/ugly/pretty/' $f > $f.t && cat $f.t > $f && rm $f.t && git add $f; done\n"
            + "echo made > made.txt && git add made.txt")
        format.write("a.txt", "ugly\n")
        format.write("new.txt", "ugly\n")
        format.write("b.txt", "mine\n")
        format.git("add", "b.txt")
        format.commit(["a.txt", "new.txt"], "Format")
        suite.expect(format.git("show", "HEAD:a.txt") == "pretty", "the hook's version is committed")
        suite.expect(format.git("status", "--porcelain") == "M  b.txt", "a hook that formats leaves nothing behind")

        let secret = Repo()
        secret.write(".env", "KEY=1\n")
        secret.git("add", "-N", ".env")
        suite.expect(failure(secret.commit([".env"], "x")) == .nothingPicked, "a secret the index knows of stays out")
        let renamed = Repo()
        renamed.git("mv", "a.txt", ".env")
        suite.expect(failure(renamed.commit([".env"], "x")) == .nothingPicked, "a file renamed to a secret stays out")

        let nested = Repo()
        nested.onGitHub()
        let outer = nested.root + "/.claude/worktrees/foo", inner = outer + "/.openbar/worktrees/bar"
        nested.git("worktree", "add", "-q", "-b", "worktree-foo", outer, "origin/main")
        write(nested.root + "/.git/info/exclude", "/.openbar/\n")
        write(outer + "/a.txt", "unsaved work of foo\n")
        at(outer, ["worktree", "add", "-q", "-b", "openbar/bar", inner, "HEAD"])
        write(inner + "/b.txt", "two\n")
        at(inner, ["commit", "-qam", "Change b"])
        let head = at(inner, ["rev-parse", "HEAD"])
        for anyway in [false, true] {
            _ = SessionFinish.cleanUp(inner, head: head, anyway: anyway, gh: gitHub("MERGED", head)) {
                SessionFinish.removeMade(inner, force: $0)
            }
        }
        suite.expect(FileManager.default.fileExists(atPath: outer + "/a.txt"), "clean up leaves the worktree around it")

        let quiet = Repo()
        let folder = quiet.worktree()
        quiet.git("config", "status.showUntrackedFiles", "no")
        write(folder + "/new.txt", "precious\n")
        let last = at(folder, ["rev-parse", "HEAD"])
        let asked = SessionFinish.cleanUp(folder, head: last, anyway: false, gh: gitHub("MERGED", last)) {
            SessionFinish.removeMade(folder, force: $0)
        }
        suite.expect(asked == .unsaved && FileManager.default.fileExists(atPath: folder + "/new.txt"), "new files git was told not to list")

        func bare(_ repo: Repo, _ branch: String) -> String {
            let path = repo.base.appending(path: "fork.git").path
            try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            _ = SessionFinish.git(["init", "-q", "--bare", "-b", branch], path)
            return path
        }
        let away = Repo(), fork = bare(away, "develop")
        away.git("push", "-q", fork, "main:develop")
        away.git("remote", "set-url", "--push", "origin", fork)
        away.git("switch", "-q", "-c", "develop")
        away.write("a.txt", "two\n")
        away.commit(["a.txt"], "Change a")
        suite.expect(failure(away.open()) == .defaultBranch, "the default of where it pushes counts")
        for setting in ["remote.pushDefault", "branch.feat/x.pushRemote"] {
            let triangle = Repo(), own = bare(triangle, "main")
            triangle.git("push", "-q", own, "main")
            triangle.git("remote", "add", "fork", own)
            triangle.git("fetch", "-q", "fork")
            triangle.git("config", setting, "fork")
            triangle.write("a.txt", "two\n")
            triangle.commit(["a.txt"], "Change a")
            _ = triangle.open()
            suite.expect(triangle.pushed("feat/x") == nil && !triangle.git("ls-remote", own, "refs/heads/feat/x").isEmpty,
                         "\(setting): it pushes where git push would")
        }
        suite.expect(SessionFinish.Address("git@github.com-work:sample/app.git")?.host == "github.com", "an SSH alias of GitHub's")
    }

    static func stays(_ suite: TestSuite) {
        let repo = Repo()
        let folder = repo.worktree()
        let pushed = at(folder, ["rev-parse", "HEAD"])
        var removed = false
        let never = { (_: Bool) -> WorktreeRemoval in removed = true; return .failed("") }
        for state in ["OPEN", "CLOSED"] {
            suite.expect(SessionFinish.cleanUp(folder, head: pushed, anyway: true, gh: gitHub(state, pushed), remove: never) == .notMerged,
                         "\(state) is not merged")
        }
        suite.expect(SessionFinish.cleanUp(folder, head: pushed, anyway: true, gh: nil, remove: never) == .notMerged, "nor known without gh")

        // Kept: not asked about again.
        let gh = gitHub("MERGED", pushed)
        suite.expect(SessionFinish.status(folder, name: "", gh: gh)?.step == .merged, "merged")
        suite.expect(SessionFinish.keep(folder, head: pushed) == nil, "kept")
        suite.expect(SessionFinish.status(folder, name: "", gh: gh) == nil, "and quiet")

        // A commit made after the merge is in no pull request.
        write(folder + "/a.txt", "three\n")
        at(folder, ["commit", "-qam", "Later"])
        let later = at(folder, ["rev-parse", "HEAD"])
        suite.expect(SessionFinish.cleanUp(folder, head: later, anyway: true, gh: gh, remove: never) == .notMerged, "work after the merge")

        // Someone else's worktree, and the main checkout.
        let other = repo.base.appending(path: "other").path
        repo.git("worktree", "add", "-q", "-b", "theirs", other, "openbar/x")
        for path in [other, repo.root] {
            let head = at(path, ["rev-parse", "HEAD"])
            suite.expect(SessionFinish.cleanUp(path, head: head, anyway: true, gh: gitHub("MERGED", head), remove: never) == .notMerged,
                         "a checkout Openbar didn't make")
        }
        suite.expect(!removed, "nothing was removed")
    }
}
