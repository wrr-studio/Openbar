// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The steps of finishing a session's work (#618) for its page and the
/// phone: `SessionFinish` on a session, off the main thread. The drawing
/// probe puts a sample in its place.
struct SessionFinishCalls {
    var status: @MainActor (ClaudeSession, String, SessionFinish.Look) async -> SessionFinish.Status?
    var changes: @MainActor (ClaudeSession) async -> [ClaudeFileDiff]?
    /// The commit it was read at, the picked files, the message, a new branch's name.
    var commit: @MainActor (ClaudeSession, String, [String], String, String?) async -> Result<String, SessionFinish.Problem>
    var openPR: @MainActor (ClaudeSession, String, String?) async -> Result<SessionFinish.Opened, SessionFinish.Problem>
    var log: @MainActor (ClaudeSession, String) async -> Result<String, SessionFinish.Problem>
    var cleanUp: @MainActor (ClaudeSession, String, Bool) async -> SessionFinish.Problem?
    var keep: @MainActor (ClaudeSession, String) async -> SessionFinish.Problem?

    @MainActor static var shared = live

    /// Posted on the main thread once a step was taken anywhere.
    static let changed = Notification.Name("com.openbar.session-finish-changed")

    /// A session whose agent rests, on this Mac: one on a host or in a
    /// container keeps its checkout there.
    static func rests(_ session: ClaudeSession) -> Bool {
        (session.phase == .finished || session.phase == .idle) && session.host.remoteAlias == nil
    }

    /// Kept worktrees are read, and actions told, from the first call on.
    private static let ready: Void = {
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            SessionFinish.loadKept(support.appending(path: Bundle.main.bundleIdentifier ?? "com.openbar.app")
                .appending(path: "finish-kept.json"))
        }
        SessionFinish.onAction {
            DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        }
    }()

    /// The session as it is now: nil once its agent works again.
    @MainActor private static func work(_ session: ClaudeSession) -> (folder: String, keys: Set<UInt64>)? {
        _ = ready
        guard let now = ClaudeSessionService.shared.sessions.first(where: { $0.id == session.id }), rests(now) else { return nil }
        return (now.cwd, Set((now.sessionHandoff?.changedKeys ?? []) + (now.handoff?.changedKeys ?? [])))
    }

    /// Whether any session's agent is at work in the worktree `folder` is in.
    @MainActor private static func workedIn(_ folder: String) -> Bool {
        guard let place = SessionWorktrees.worktreeFolder(folder) else { return false }
        return ClaudeSessionService.shared.sessions.contains {
            $0.host.remoteAlias == nil && ($0.phase.isActive || $0.phase.isWaiting) && SessionWorktrees.worktreeFolder($0.cwd) == place
        }
    }

    /// Notes whose work is on the branch just made for it in the folder
    /// itself: the next session there gets a worktree without it (#686).
    private static func noteBranch(_ branch: String?, in folder: String, of agent: ClaudeSessionProvider) {
        if let branch { SessionWorktrees.noteBranch(folder, branch, agent: agent) }
    }

    private static func off<T>(_ body: @escaping () -> T) async -> T {
        await withCheckedContinuation { done in
            // git, hooks and GitHub may take minutes: not one of the few threads of Swift's own.
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: body()) }
        }
    }

    static let live = SessionFinishCalls(
        status: { session, name, look in
            guard let (folder, keys) = work(session) else { return nil }
            return await off { SessionFinish.status(folder, keys: keys, name: name, look: look, gh: SessionFinish.gh()) }
        },
        changes: { session in
            guard let (folder, _) = work(session) else { return nil }
            return await off { SessionFinish.changes(folder) }
        },
        commit: { session, head, files, message, branch in
            guard let (folder, _) = work(session) else { return .failure(.working) }
            let agent = session.provider
            return await off {
                let done = SessionFinish.commit(folder, head: head, picked: files, message: message, branch: branch)
                noteBranch(branch, in: folder, of: agent)
                return done
            }
        },
        openPR: { session, head, branch in
            guard let (folder, _) = work(session) else { return .failure(.working) }
            let agent = session.provider
            return await off {
                let done = SessionFinish.openPR(folder, head: head, branch: branch, gh: SessionFinish.gh())
                noteBranch(branch, in: folder, of: agent)
                return done
            }
        },
        log: { session, check in
            guard let (folder, _) = work(session) else { return .failure(.working) }
            return await off { SessionFinish.log(folder, check: check, gh: SessionFinish.gh()) }
        },
        cleanUp: { session, head, anyway in
            guard let (folder, _) = work(session), !workedIn(folder) else { return .working }
            // A background session of Claude Code's goes with its worktree, as its
            // Remove does; the island's own and a terminal's lose only the folder.
            let job = SessionWorktrees.isOwn(folder) ? nil : session.background
            let problem = await off {
                SessionFinish.cleanUp(folder, head: head, anyway: anyway, gh: SessionFinish.gh()) { anyway in
                    // GitHub took a moment to answer: an agent may be at work here by now.
                    let free = DispatchQueue.main.sync { MainActor.assumeIsolated { work(session) != nil && !workedIn(folder) } }
                    guard free else { return .failed("") }
                    if let job {
                        return SessionWorktrees.removeClaudeJob(job.job, configHome: job.configHome, cwd: folder, anyway: anyway)
                    }
                    return SessionFinish.removeMade(folder, force: anyway)
                }
            }
            if job != nil { ClaudeSessionService.shared.readBackgroundJobs() }
            return problem
        },
        keep: { session, head in
            guard let (folder, _) = work(session) else { return .working }
            return await off { SessionFinish.keep(folder, head: head) }
        })
}
