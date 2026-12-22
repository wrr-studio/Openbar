// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Grok's turns under way, as Sessions' hooks tell them (#602): Grok's own
/// files say only what a turn that ended used, so its turns would otherwise
/// never show as working on the AI page.
struct AgentGrokTurns: Equatable {
    /// Turns at work, by session.
    private(set) var open: [String: AgentLiveSession] = [:]

    var live: [AgentLiveSession] { Array(open.values) }

    /// Takes the sessions as listed now and returns the turns that finished
    /// since. One that failed, was cancelled, or whose session is gone ends
    /// without a word: nothing finished.
    mutating func follow(_ sessions: [ClaudeSession]) -> [AgentUsageEvent] {
        var next: [String: AgentLiveSession] = [:]
        var events: [AgentUsageEvent] = []
        for session in sessions where session.provider == .grok && session.host.remoteAlias == nil {
            guard let started = session.turnStarted else { continue }
            if session.turnEndedAt == nil, session.phase.isActive || session.phase.isWaiting {
                // What the turn used comes once it ended, so it shows its model and time.
                next[session.id] = AgentLiveSession(id: session.id, provider: .grok, started: started, lastActivity: started,
                                                    model: session.model ?? "", project: session.project,
                                                    tokens: AgentTokens(), cost: 0)
            } else if let turn = open[session.id], turn.started == started, session.turnCompleted,
                      let ended = session.turnEndedAt {
                events.append(.finished(provider: .grok, duration: max(0, ended.timeIntervalSince(started)), cost: 0,
                                        tokens: 0, project: turn.project))
            }
        }
        open = next
        return events
    }
}
