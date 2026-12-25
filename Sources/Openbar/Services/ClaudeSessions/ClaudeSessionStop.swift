// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Stop a Claude Code turn, and compact a conversation, from the island
/// (#309): the rules for when each may go, shared by the service and tests.
enum ClaudeSessionStop {
    /// Why Stop can't go to a session, nil when it can. Escape interrupts a
    /// Claude Code turn, so it goes only to one that is working, never while
    /// a dialog waits (there it would answer the dialog, which is Deny's job),
    /// and only where the island can press Escape on its own.
    static func refusal(_ session: ClaudeSession, asking: Bool, takesEscape: Bool) -> Refusal? {
        if session.provider != .claude || session.host.remoteAlias != nil || session.background != nil
            || session.origin != nil || session.pid <= 1 {
            return .unreachable
        }
        if session.phase.isWaiting || session.waitingFor != nil || session.permission != nil || asking {
            return .waiting
        }
        if !session.phase.isWorking { return .idle }
        return takesEscape ? nil : .unreachable
    }

    /// Why `/compact` can't be typed into a session, nil when it can: the
    /// ways a reply reaches it, while it isn't working.
    static func compactRefusal(_ session: ClaudeSession, asking: Bool) -> Refusal? {
        if session.provider != .claude || session.host.remoteAlias != nil || session.origin != nil {
            return .unreachable
        }
        if session.phase.isActive { return .working }
        if !NotchClaudeSessionsSupport.canReply(session) { return .unreachable }
        return asking || session.permission != nil ? .waiting : nil
    }

    /// Why the phone can't type a command (`/compact`, `/model`, `/plan`)
    /// into a session now (#497): Compact's rules, but a session waiting on
    /// the person says so, where the island would just grey the button.
    static func phoneRefusal(_ session: ClaudeSession, asking: Bool) -> Refusal? {
        let refusal = compactRefusal(session, asking: asking)
        guard refusal == .unreachable, session.provider == .claude, session.host.remoteAlias == nil, session.origin == nil,
              session.phase.isWaiting || session.waitingFor != nil || session.permission != nil || asking else { return refusal }
        return .waiting
    }

    enum Refusal: Equatable {
        case unreachable, waiting, idle, working
    }

    /// Whether the island can press Escape alone in the session's terminal.
    /// Terminal's `do script` always sends a return after the text, and
    /// Escape with a return in one write reads as Option-Return to Claude
    /// Code, which breaks the line instead of stopping the turn.
    static func takesEscape(_ host: ClaudeSessionHost) -> Bool {
        if case .terminal = host { return false }
        return ClaudeTyping.takesKeys(host)
    }

    /// Whether the island can stop a turn there: with Escape, or as Orca
    /// stops a chat's, which has no terminal (#630).
    static func stops(_ host: ClaudeSessionHost) -> Bool {
        if case .orcaChat = host { return true }
        return takesEscape(host)
    }

    /// What clears the prompt Escape put back in Claude Code's input when the
    /// turn it stopped was never answered (#309), so the next reply isn't
    /// typed after it: Ctrl-U clears a row a press, as wrapped on screen, a
    /// line break takes a press of its own, and a press with nothing left
    /// clears nothing. Rows are counted 20 columns wide, narrower than a pane
    /// Claude Code is usable in, with two presses to spare; words not read
    /// count as 40.
    static func clearRestored(_ prompt: String) -> [ClaudeKey] {
        let lines = prompt.split(separator: "\n", omittingEmptySubsequences: false)
        let presses = prompt.isEmpty ? 40 : lines.reduce(2 + lines.count - 1) { $0 + max(1, ($1.count + 19) / 20) }
        return Array(repeating: .clearRow, count: min(presses, 400))
    }

    /// Whether a stop's wait for the session to rest goes on (nil), or ends
    /// with its input free (true) or not to be touched (false): a dialog that
    /// opened, another session in its place, or a status not known. A record
    /// not read, as one caught mid-rewrite, is waited for.
    static func rests(found: Bool, sameSession: Bool, status: ClaudeRegistryStatus?) -> Bool? {
        guard found else { return nil }
        guard sameSession else { return false }
        switch status {
        case .busy: return nil
        case .idle, .shell: return true
        case .waiting, nil: return false
        }
    }

    /// Whether what Claude Code wrote after a stop shows it took the turn
    /// back as interrupted: then the prompt didn't go back to its input.
    static func interrupted(_ written: String) -> Bool {
        written.contains("[Request interrupted by user")
    }

    /// What Compact types: `/compact`, and the person's note on one line.
    static func command(_ note: String) -> String {
        let note = String(note.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(1000))
        return note.isEmpty ? "/compact" : "/compact \(note)"
    }

    /// The sessions still stopped by the person: a turn that began after the
    /// stop, or a session that left, clears it.
    static func stillStopped(_ stopped: [String: Date], in sessions: [ClaudeSession]) -> [String: Date] {
        stopped.filter { id, at in
            guard let session = sessions.first(where: { $0.id == id }) else { return false }
            return session.turnStarted.map { $0 <= at.addingTimeInterval(1) } ?? true
        }
    }
}
