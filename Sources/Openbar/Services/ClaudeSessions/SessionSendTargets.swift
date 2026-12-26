// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Who a screenshot can go to (#659): the sessions its preview lists, the one
/// picked in advance, and what typing leaves of them. sendTargets.ts on
/// Windows and Linux, by the same rules.
enum SessionSendTargets {
    /// Why a session listed can't take the picture.
    enum Block: Equatable {
        /// A host or a container can't open this Mac's files.
        case textOnly
        /// It asks something first.
        case asking
    }

    struct Target: Equatable, Identifiable {
        let session: ClaudeSession
        let block: Block?
        var id: String { session.id }
    }

    private static func lastWork(_ session: ClaudeSession) -> Date { session.lastActive ?? session.phaseSince }

    /// The sessions a reply reaches, newest work first. Hidden and ended ones stay out.
    static func targets(_ sessions: [ClaudeSession]) -> [Target] {
        sessions
            .filter { NotchClaudeSessionsSupport.repliesReach($0) && $0.background?.ended != true && !$0.isHidden }
            .sorted { lastWork($0) != lastWork($1) ? lastWork($0) > lastWork($1) : $0.id < $1.id }
            .map { Target(session: $0, block: block(of: $0)) }
    }

    static func block(of session: ClaudeSession) -> Block? {
        if session.host.remoteAlias != nil { return .textOnly }
        return session.phase.isWaiting || session.waitingFor != nil ? .asking : nil
    }

    /// The session picked in advance: the one whose page is open, else the
    /// one the captured window belongs to, else the one last at work.
    /// `captured` may name several (two agents in one project): the last at
    /// work of them. The first two are picked even while they ask something,
    /// which the preview then says.
    static func pickedInAdvance(_ targets: [Target], open: String?, captured: [String]) -> String? {
        let able = targets.filter { $0.block != .textOnly }
        let taken = able.filter { captured.contains($0.id) }
        let found = able.first { $0.id == open }
            ?? taken.first { $0.block == nil } ?? taken.first
            ?? able.first { $0.block == nil } ?? able.first
        return found?.id
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ł", with: "l").lowercased()
    }

    /// Those whose name, project or agent has every word typed.
    static func filter(_ targets: [Target], typed: String, name: (ClaudeSession) -> String) -> [Target] {
        let words = plain(typed).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return targets }
        return targets.filter { target in
            let text = plain("\(name(target.session)) \(target.session.project) \(target.session.provider.displayName)")
            return words.allSatisfy { text.contains($0) }
        }
    }

    /// The entry a key moves to, past those that can't take it; stops at the ends.
    static func step(_ targets: [Target], from: String?, by: Int, extra: [String] = []) -> String? {
        let ids = targets.filter { $0.block != .textOnly }.map(\.id) + extra
        guard !ids.isEmpty else { return nil }
        guard let from, let at = ids.firstIndex(of: from) else { return by > 0 ? ids.first : ids.last }
        return ids[min(ids.count - 1, max(0, at + by))]
    }
}
