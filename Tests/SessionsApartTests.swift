// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// When a new session gets a worktree of its own (#686), in real
/// repositories. The same cases as `apart_tests.rs` on Windows and Linux.
enum SessionsApartTests {
    typealias Place = WorktreeSetupTests.Place

    static func run(_ suite: TestSuite) {
        guard SessionWorktrees.gitExecutable(path: ClaudeCLI.shell().environment["PATH"]) != nil else {
            suite.expect(true, "git is not installed here")
            return
        }
        suite.run("apart: only an agent at work there takes a folder") { atWork(suite) }
        suite.run("apart: a session in its own worktree is in nobody's way") { ownWorktree(suite) }
        suite.run("apart: finished work counts until it is committed") { finished(suite) }
        suite.run("apart: a folder that can't be kept apart is shared") { cannot(suite) }
        suite.run("apart: two starts at once don't share a folder") { twice(suite) }
        suite.run("apart: a start that fails lets go of its own hold only") { fails(suite) }
        suite.run("apart: an old start says nothing about a session opened later") { later(suite) }
        suite.run("apart: a background session whose process is gone frees the folder") { gone(suite) }
        suite.run("apart: a limit counts only while the session goes on by itself") { limit(suite) }
        suite.run("apart: a branch made for one session's work is not the next one's") { branch(suite) }
        suite.run("apart: a linked checkout's worktrees are in the main one") { linked(suite) }
    }

    static func repository() -> Place {
        let place = Place([:])
        place.write("app.txt", "one")
        place.write("web/a.txt", "one")
        place.commit()
        return place
    }

    static func open(_ id: String, _ phase: ClaudeSessionPhase, _ cwd: String, host: ClaudeSessionHost = .unknown) -> ClaudeSession {
        ClaudeSession(id: id, pid: 1, cwd: cwd, project: "shop", name: "shop", host: host, phase: phase,
                      phaseSince: Date(timeIntervalSince1970: 1), turnStarted: Date(timeIntervalSince1970: 1),
                      timeline: [], subagents: [], tokens: AgentTokens(), cost: 0, hooked: true)
    }

    static func seats(_ sessions: [ClaudeSession]) -> [SessionsApart.Seat] { sessions.compactMap(SessionsApart.Seat.init) }

    static func uses(_ place: Place, _ sessions: [ClaudeSession]) -> Bool {
        SessionsApart.use(of: place.path, seats(sessions)).agent != nil
    }

    static func start(_ place: Place, _ sessions: [ClaudeSession], share: Bool = false) -> SessionsApart.Place {
        SessionsApart.place(place.path, for: .codex, share: share, seats: { seats(sessions) })
    }

    /// The hold on the folder the start got, nil for one in a worktree.
    static func held(_ place: SessionsApart.Place) -> Int? {
        if case .folder(let id) = place { return id }
        return nil
    }

    static func handoff(_ file: String) -> SessionHandoff {
        var handoff = SessionHandoff()
        handoff.changedKeys = [SessionHandoffLedger.key(file)]
        return handoff
    }

    static func atWork(_ suite: TestSuite) {
        let place = repository()
        suite.expect(!uses(place, []), "nobody there")
        for phase in [ClaudeSessionPhase.generating, .runningTool, .waitingPermission, .waitingInput, .background] {
            suite.expect(uses(place, [open("a", phase, place.path)]), "\(phase) takes it")
        }
        for phase in [ClaudeSessionPhase.idle, .finished, .limited] {
            suite.expect(!uses(place, [open("a", phase, place.path)]), "\(phase) leaves it free")
        }
        let busy = open("a", .generating, place.path + "/web")
        suite.expect(SessionsApart.use(of: place.path, seats([busy])) == .init(repository: true, agent: .claude),
                     "deeper in the same checkout is the same checkout")
        let away = open("a", .generating, place.path, host: .remote(alias: "server", tmux: false))
        suite.expect(!uses(place, [away]), "on another computer")
        var gone = busy
        gone.ended = Date(timeIntervalSince1970: 2)
        suite.expect(!uses(place, [gone]), "its agent has exited")
    }

    static func ownWorktree(_ suite: TestSuite) {
        let place = repository()
        let own = place.worktree("fix")
        let busy = open("a", .generating, own)
        suite.expect(!own.isEmpty && !uses(place, [busy]), "the folder is free")
        suite.expect(SessionsApart.use(of: own, seats([busy])).agent == .claude, "its own worktree isn't")
    }

    static func finished(_ suite: TestSuite) {
        let place = repository()
        var done = open("a", .finished, place.path)
        done.sessionHandoff = handoff("app.txt")
        place.write("notes.txt", "the person's own")
        suite.expect(!uses(place, [done]), "not a file it changed")
        place.write("app.txt", "two")
        suite.expect(uses(place, [done]), "its work is still uncommitted")
        place.commit()
        suite.expect(!uses(place, [done]), "and then it isn't")
    }

    static func cannot(_ suite: TestSuite) {
        let plain = Place()
        let busy = [open("a", .generating, plain.path)]
        suite.expect(SessionsApart.use(of: plain.path, seats(busy)) == .init(), "not a repository")
        suite.expect(held(start(plain, busy)) != nil, "starts in the folder")
        plain.git("init", "-q", "-b", "main")
        suite.expect(SessionsApart.use(of: plain.path, seats(busy)) == .init(repository: true), "a repository now")
        suite.expect(held(start(plain, busy)) != nil, "with no commit to start a worktree from")
    }

    static func twice(_ suite: TestSuite) {
        let place = repository()
        suite.expect(held(start(place, [])) != nil, "the first has the folder")
        suite.expect(start(place, []) == .worktree(place.path), "the next one doesn't")

        // Listed: it still has the folder until its first prompt.
        var first = open("new", .idle, place.path)
        first.turnStarted = nil
        suite.expect(uses(place, [first]), "its first prompt is still to come")
        first.turnStarted = Date(timeIntervalSince1970: 3)
        suite.expect(!uses(place, [first]), "its turn is over and left nothing behind")
    }

    static func fails(_ suite: TestSuite) {
        let place = repository()
        guard let first = held(start(place, [])), let second = held(start(place, [], share: true)) else {
            return suite.expect(false, "both in the folder, the second one asked to share")
        }
        SessionsApart.release(second)
        suite.expect(uses(place, []), "the first one is still on its way")
        SessionsApart.release(first)
        suite.expect(!uses(place, []), "neither is")
    }

    static func later(_ suite: TestSuite) {
        let place = repository()
        suite.expect(held(start(place, [])) != nil, "starts in the folder")
        var later = open("later", .idle, place.path)
        later.turnStarted = nil
        suite.expect(uses(place, [later]), "its first prompt is still to come")
        SessionsApart.expireForTesting()
        suite.expect(!uses(place, []), "it never came")
        suite.expect(!uses(place, [later]), "one the person opened")
    }

    static func gone(_ suite: TestSuite) {
        let place = repository()
        suite.expect(held(start(place, [])) != nil, "starts in the folder")
        let job = ClaudeBackgroundJob(id: "j", sessionID: "a", cwd: place.path, name: "fix", state: nil, pid: nil, started: nil)
        let row = ClaudeBackgroundJobs.session(job, ended: Date(timeIntervalSince1970: 2), branch: nil)
        suite.expect(row.background?.ended == true && !uses(place, [row]), "its process is gone")
        var coming = row
        coming.background?.state = .working
        suite.expect(uses(place, [coming]), "listed at work before its process runs: still on its way")
        SessionsApart.expireForTesting()
        suite.expect(!uses(place, [coming]), "it never came")

        // What it left uncommitted still counts, though its row no longer says.
        var live = open("a", .finished, place.path)
        live.sessionHandoff = handoff("app.txt")
        SessionsApart.remember(live)
        place.write("app.txt", "two")
        suite.expect(uses(place, [row]), "its work is still uncommitted")
        place.commit()
        suite.expect(!uses(place, [row]), "and then it isn't")
    }

    static func limit(_ suite: TestSuite) {
        let place = repository()
        let check = { (state: SessionAutoContinue.State, on: Bool) -> Bool in
            var limited = open("a", .limited, place.path)
            let at = Date(timeIntervalSince1970: 9)
            limited.autoContinue = SessionAutoContinue(state: state, resetsAt: at, dueAt: at, on: on)
            return uses(place, [limited])
        }
        suite.expect(check(.scheduled, true), "it goes on by itself")
        suite.expect(!check(.scheduled, false), "the person turned that off")
        suite.expect(!check(.gaveUp, true), "it stopped trying")
    }

    static func branch(_ suite: TestSuite) {
        let place = repository()
        let main = SessionWorktrees.head(place.path)
        place.git("switch", "-q", "-c", "own-idea")
        suite.expect(!uses(place, []), "a branch the person made")
        place.git("switch", "-q", "-c", "fix-login")
        SessionWorktrees.noteBranch(place.path, "other", agent: .codex)
        suite.expect(!uses(place, []), "not the one checked out")
        SessionWorktrees.noteBranch(place.path, "fix-login", agent: .codex)
        place.write("app.txt", "two")
        place.commit()
        suite.expect(SessionsApart.use(of: place.path, []).agent == .codex, "a session's work is on it")
        if case .success(let made) = SessionWorktrees.create(root: place.path, name: "next") {
            suite.expect(SessionWorktrees.head(made) == main, "the next session's worktree has none of that work")
        } else {
            suite.expect(false, "a worktree for the next session")
        }
        place.git("switch", "-q", "main")
        suite.expect(!uses(place, []), "back on the default branch")
    }

    static func linked(_ suite: TestSuite) {
        let place = repository()
        let side = place.path + "/../side-\(UUID().uuidString)"
        place.git("worktree", "add", "-q", "-b", "side", side)
        defer { try? FileManager.default.removeItem(atPath: side) }
        guard let root = SessionFinish.rootOf(side) else { return suite.expect(false, "a linked checkout") }
        try? "side".write(toFile: root + "/app.txt", atomically: true, encoding: .utf8)
        _ = SessionWorktrees.git(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qam", "side"], in: root)
        let head = SessionWorktrees.head(root)
        guard case .success(let claudes) = SessionWorktrees.createForClaude(root: root, name: "fix"),
              case .success(let own) = SessionWorktrees.create(root: root, name: "fix") else {
            return suite.expect(false, "both worktrees")
        }
        suite.expect(claudes == place.path + "/.claude/worktrees/fix", "where Claude Code looks: \(claudes)")
        suite.expect(own == place.path + "/.openbar/worktrees/fix", "beside the other agents': \(own)")
        suite.expect(head != nil && SessionWorktrees.head(claudes) == head && SessionWorktrees.head(own) == head,
                     "from the checkout picked")
        let nested = own + "/deeper/.openbar/worktrees/x"
        try? FileManager.default.createDirectory(atPath: nested, withIntermediateDirectories: true)
        suite.expect(!SessionWorktrees.takeBack(nested, base: "") && FileManager.default.fileExists(atPath: own + "/app.txt"),
                     "taking back one leaves the one around it")
    }
}
