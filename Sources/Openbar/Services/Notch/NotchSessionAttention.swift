// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// When a session's request may take the island. While the person works in
/// another app, a request says so in a notice, once, and adds to the closed
/// island's waiting count (#594); it is presented once they are back at the
/// desktop or in Openbar. The sessions on hand are the authority, so a
/// request whose event was missed, or came before launch, is presented on
/// return all the same, and one answered meanwhile never is. The same as
/// Windows' `sessions/attention.ts`.
struct NotchSessionAttention {
    /// One prompt a session waits on. The terminal's own record and the
    /// hook can tell of the same prompt a moment apart, the hook naming it
    /// and the record not, so one wait with no name on either side is the
    /// same prompt; two names differ only when both are known.
    struct Request: Equatable {
        /// The wait the prompt belongs to: its phase and when it began.
        let wait: String
        /// The hook's request, once it has asked.
        let id: String?

        func isSame(as other: Request) -> Bool {
            guard wait == other.wait else { return id != nil && id == other.id }
            guard let id, let other = other.id else { return true }
            return id == other
        }
    }

    /// Requests held back while another app was in front, by session.
    private(set) var deferred: [String: Request] = [:]
    /// The request each session last had presented, so neither a repeated
    /// reading nor a return to the desktop brings back what the person
    /// already saw or dismissed.
    private var presented: [String: Request] = [:]
    /// The held request a notice is on its way for, or last told of, by
    /// session, so each is told of once however often the sessions are read.
    private var told: [String: Request] = [:]
    /// The ones of them whose notice was seen.
    private var seen: [String: Request] = [:]

    /// How long held requests are gathered before one notice tells of them.
    static let gatherDelay: TimeInterval = 0.3
    /// How long until one the island could not show is tried again.
    static let retryDelay: TimeInterval = 1

    static func request(of session: ClaudeSession) -> Request? {
        switch session.phase {
        case .waitingPermission, .waitingInput:
            return Request(wait: "\(session.phase.rawValue):\(session.phaseSince.timeIntervalSinceReferenceDate)",
                           id: session.permission?.requestID)
        default:
            return nil
        }
    }

    /// Whether the request is to be presented now. One that may not be is
    /// held until presenting is allowed again. One already presented stays
    /// presented: shown again on each return to the desktop, it opened the
    /// island on every Cmd-Tab to Finder and after each unlock (#382).
    mutating func handle(_ id: String, request: Request, allowed: Bool) -> Bool {
        if let shown = presented[id], shown.isSame(as: request) {
            deferred[id] = nil
            // The hook's name for a prompt already shown is kept, so the
            // next prompt in the same wait is told apart from it.
            if shown.id == nil { presented[id] = request }
            return false
        }
        guard allowed else {
            deferred[id] = request
            return false
        }
        deferred[id] = nil
        presented[id] = request
        return true
    }

    /// Reconciles with the requests the sessions wait on now, by session,
    /// and returns the sessions whose request is to be presented now, none of
    /// them of the sessions `held` back for a reason of their own.
    mutating func sync(_ waiting: [String: Request], allowed: Bool, held: Set<String> = []) -> [String] {
        deferred = deferred.filter { waiting[$0.key] != nil }
        presented = presented.filter { waiting[$0.key] != nil }
        told = told.filter { waiting[$0.key] != nil }
        seen = seen.filter { waiting[$0.key] != nil }
        return waiting.keys.sorted().filter {
            handle($0, request: waiting[$0]!, allowed: allowed && !held.contains($0))
        }
    }

    /// Nothing could show the request that was to be presented, so it waits on.
    mutating func postpone(_ id: String, _ request: Request) {
        presented[id] = nil
        deferred[id] = request
    }

    /// A held request nothing has told of yet.
    var hasUntold: Bool {
        deferred.contains { id, request in told[id].map { !$0.isSame(as: request) } ?? true }
    }

    /// The held requests nothing has told of yet, by session, which count
    /// as told of from now on.
    mutating func tell(where reaches: (String) -> Bool = { _ in true }) -> [String: Request] {
        var fresh: [String: Request] = [:]
        for (id, request) in deferred where reaches(id) {
            if let known = told[id], known.isSame(as: request) {
                if known.id == nil { told[id] = request }
                continue
            }
            told[id] = request
            fresh[id] = request
        }
        return fresh
    }

    /// Whether the session's request is still the one held.
    func holds(_ id: String, _ request: Request) -> Bool {
        deferred[id].map { $0.isSame(as: request) } ?? false
    }

    /// How telling went: the person saw it, or nothing could show, behind the
    /// lock say, and it is told of later.
    mutating func settle(_ held: [String: Request], seen shown: Bool) {
        for (id, request) in held {
            // The session may have asked something else meanwhile.
            guard let known = told[id], known.isSame(as: request) else { continue }
            if shown { seen[id] = known } else { told[id] = nil }
        }
    }

    /// Whether a notice has named the request already.
    func wasSeen(_ id: String, _ request: Request) -> Bool {
        seen[id].map { $0.isSame(as: request) } ?? false
    }

    /// Whether a held request may be told of over what is in front: any app
    /// that is work, one without a bundle identifier too. With no app known
    /// in front nothing is, and at the desktop it is about to be presented.
    static func allowsTelling(appInFront: Bool, frontmost bundleID: String?, own: String?) -> Bool {
        appInFront && !allowsPresenting(frontmost: bundleID, own: own)
    }

    /// The person is at the desktop, whose owner Finder is, or in Openbar
    /// itself; any other app in front is work not to be interrupted.
    static func allowsPresenting(frontmost bundleID: String?, own: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleID == own || bundleID == Defaults.finderBundleIdentifier
    }
}
