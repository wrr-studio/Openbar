// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Whether a new session can start in the folder picked, or needs a worktree
/// of its own because another agent already uses that checkout (#686). Nobody
/// picks this: whatever starts a new session asks here. The same rules as
/// `apart.rs` on Windows and Linux.
enum SessionsApart {
    /// What a folder is to a session about to start there, for New session.
    struct FolderUse: Equatable {
        var repository = false
        /// The agent that uses its checkout: a new session gets a worktree.
        var agent: ClaudeSessionProvider?
    }

    /// Where a new session starts.
    enum Place: Equatable {
        /// In the folder picked, held for it: `release` lets go again.
        case folder(Int)
        /// In a worktree of the repository at this root.
        case worktree(String)
    }

    /// What a session means to the checkout it is in: only this is kept of
    /// it, as a session carries its whole chat.
    struct Seat {
        let id: String
        let agent: ClaudeSessionProvider
        let cwd: String
        let atWork: Bool
        /// Since when it is open without a prompt.
        let unused: Date?
        /// A background session listed before its process is there.
        let coming: Bool
        let changed: Set<UInt64>

        /// Nil for a session on another computer or in a container, which
        /// has a checkout of its own.
        init?(_ session: ClaudeSession) {
            guard session.host.remoteAlias == nil else { return nil }
            id = session.id
            agent = session.provider
            cwd = session.cwd
            // In the middle of something: a turn, a wait for the person, work
            // it left running, or a limit it goes on after by itself.
            let goesOn = session.autoContinue.map { $0.on && ($0.state == .scheduled || $0.state == .sending) } ?? false
            atWork = session.ended == nil
                && (session.phase.isActive || session.phase.isWaiting || (session.phase == .limited && goesOn))
            // Opened and never given a prompt. One whose process is gone
            // reads the same and waits for nothing.
            let gone = session.ended != nil || session.background?.ended == true
            unused = !gone && session.phase == .idle && session.turnStarted == nil ? session.phaseSince : nil
            // Claude Code lists a background session at work a moment before
            // its process runs, and one that is done as anything else.
            coming = session.background.map { $0.ended && $0.state == .working } ?? false
            let keys = SessionsApart.keys(of: session)
            changed = keys.isEmpty && session.background != nil ? SessionsApart.remembered(session.id) : Set(keys)
        }
    }

    /// A start under way in a checkout: its session is listed only seconds
    /// later, and until then another start would find the folder free.
    private struct Hold {
        let id: Int
        var until: Date
        let agent: ClaudeSessionProvider
        /// The sessions listed before it.
        let before: Set<String>
    }

    /// The starts under way in one checkout, with a lock of their own, as git
    /// may take its time in one of them.
    private final class Holds {
        let lock = NSLock()
        var list: [Hold] = []
    }

    private static let lock = NSLock()
    /// By the checkout's root. Under `lock`, as the two below.
    private static var held: [String: Holds] = [:]
    private static var last = 0
    /// What background sessions changed, by their id: the row left once the
    /// process is gone doesn't say.
    private static var changes: [String: [UInt64]] = [:]
    /// How long a start may take to be listed.
    private static let span: TimeInterval = 120

    private static func holds(_ root: String) -> Holds {
        lock.lock()
        defer { lock.unlock() }
        if let there = held[root] { return there }
        let new = Holds()
        held[root] = new
        return new
    }

    /// The files a session changed, by the keys of their paths (#618).
    private static func keys(of session: ClaudeSession) -> [UInt64] {
        (session.sessionHandoff?.changedKeys ?? []) + (session.handoff?.changedKeys ?? [])
    }

    /// Keeps what a background session changed for when its process is gone.
    static func remember(_ session: ClaudeSession) {
        let keys = keys(of: session)
        guard !keys.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        if changes[session.id]?.count != keys.count { changes[session.id] = keys }
    }

    private static func remembered(_ id: String) -> Set<UInt64> {
        lock.lock()
        defer { lock.unlock() }
        return Set(changes[id] ?? [])
    }

    /// Which of `seats` uses the checkout at `root`: one at work there, one
    /// that is done and left files it changed uncommitted, or one whose work
    /// Openbar committed on a branch of its own that is still checked out. An
    /// open session with nothing of its own there is in nobody's way, and
    /// neither are changes the person made.
    private static func user(of root: String, _ seats: [Seat], _ held: [Hold]) -> ClaudeSessionProvider? {
        let here = seated(root, seats)
        if let seat = here.first(where: \.atWork) { return seat.agent }
        for hold in held {
            if let agent = starting(hold, here) { return agent }
        }
        let left = here.filter { !$0.changed.isEmpty }
        if let at = SessionFinish.leftUncommitted(root, left.map { ($0.cwd, $0.changed) }) { return left[at].agent }
        return SessionWorktrees.branchAgent(root)
    }

    /// The seats in the checkout at `root`, or anywhere below it.
    private static func seated(_ root: String, _ seats: [Seat]) -> [Seat] {
        var roots: [String: Bool] = [:]
        return seats.filter { seat in
            if let known = roots[seat.cwd] { return known }
            let same = SessionFinish.rootOf(seat.cwd) == root
            roots[seat.cwd] = same
            return same
        }
    }

    /// Whose start `hold` still stands for: nobody's once its session has had
    /// a prompt, or never came.
    private static func starting(_ hold: Hold, _ here: [Seat]) -> ClaudeSessionProvider? {
        let since = here.filter { !$0.coming && !hold.before.contains($0.id) }
        if since.isEmpty { return hold.until > Date() ? hold.agent : nil }
        // Listed by now, and its first prompt is still to come. One opened
        // later is none of this start's.
        return since.first { $0.unused.map { $0 <= hold.until } ?? false }?.agent
    }

    /// The checkout a worktree can be made from: none outside a repository,
    /// nor in one without a commit yet.
    private static func checkout(_ folder: String) -> String? {
        guard let root = SessionFinish.rootOf(folder), SessionWorktrees.head(root) != nil else { return nil }
        return root
    }

    /// Who a session started in `folder` now would share it with, when it can
    /// be kept apart there. Runs git, so never on the main thread.
    static func use(of folder: String, _ seats: [Seat]) -> FolderUse {
        guard let root = checkout(folder) else { return FolderUse(repository: SessionFinish.rootOf(folder) != nil) }
        let holds = holds(root)
        holds.lock.lock()
        let list = holds.list
        holds.lock.unlock()
        return FolderUse(repository: true, agent: user(of: root, seats, list))
    }

    /// Picks where a session of `agent` starts, and holds the folder for it
    /// when that is where. One start at a time in a checkout, so two at once
    /// don't both find it free. `share` starts in the folder whoever is there.
    static func place(_ folder: String, for agent: ClaudeSessionProvider, share: Bool, seats: () -> [Seat]) -> Place {
        lock.lock()
        last += 1
        let id = last
        lock.unlock()
        guard let root = checkout(folder) else { return .folder(id) }
        let holds = holds(root)
        holds.lock.lock()
        defer { holds.lock.unlock() }
        // Read under the lock: a start just before this one may be listed by now.
        let listed = seats()
        if !share, user(of: root, listed, holds.list) != nil { return .worktree(root) }
        let here = seated(root, listed)
        holds.list.removeAll { starting($0, here) == nil }
        holds.list.append(Hold(id: id, until: Date().addingTimeInterval(span), agent: agent, before: Set(listed.map(\.id))))
        return .folder(id)
    }

    /// Lets the folder go again after a start that failed.
    static func release(_ id: Int) {
        change { $0.id == id ? nil : $0 }
    }

    /// As if every start under way was longer ago than a start may take, for the tests.
    static func expireForTesting() {
        change { hold in
            var hold = hold
            hold.until = .distantPast
            return hold
        }
    }

    private static func change(_ each: (Hold) -> Hold?) {
        lock.lock()
        let all = Array(held.values)
        lock.unlock()
        for holds in all {
            holds.lock.lock()
            holds.list = holds.list.compactMap(each)
            holds.lock.unlock()
        }
    }
}
