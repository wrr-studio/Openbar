// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// What the groups of the Agents pages (Sessions, Approvals, Phone) say in a
/// line, and which agents More agents lists first (#615). The same lines as
/// windows/src/settings/agentPages.ts gives them on Windows and Linux.
enum AgentPagesSummary {
    /// Whether an editor or an IDE has the bridge replies are typed through.
    enum Bridge { case missing, outdated, current }

    /// A bot's state, on its card.
    enum Channel { case off, waiting, connected }

    static func off(_ language: AppLanguage) -> String { FeatureStrings.notchAgents(language).off }

    /// The first few names, then how many more: "api, web, docs +2".
    static func names(_ all: [String], shown: Int = 3, language: AppLanguage) -> String {
        guard !all.isEmpty else { return FeatureStrings.agentPages(language).none }
        let rest = all.count - shown
        return all.prefix(shown).joined(separator: ", ") + (rest > 0 ? " +\(rest)" : "")
    }

    // MARK: Sessions

    static func placement(_ placement: NotchSessionsPlacement, language: AppLanguage) -> String {
        let text = FeatureStrings.notchClaudeSessions(language)
        switch placement {
        case .island: return text.placementIsland
        case .menuBar: return text.placementMenuBar
        case .both: return text.placementBoth
        }
    }

    /// "One list · Recent sessions: 14 days"; no days while they are off.
    static func list(grouping: NotchSessionGrouping, recentDays: Int?, language: AppLanguage) -> String {
        let text = FeatureStrings.notchClaudeSessions(language)
        let groups: String
        switch grouping {
        case .none: groups = text.groupNone
        case .project: groups = text.groupByProject
        case .agent: groups = text.groupByAgent
        }
        return joined([groups, text.recentSetting + ": " + (recentDays.map(text.recentDaysValue) ?? off(language))])
    }

    static func sounds(volume: Double, language: AppLanguage) -> String {
        SessionSoundStrings.forLanguage(language).volume + ": \(Int(volume.rounded()))%"
    }

    /// "Remind after: 5 min · Once"; `every` is 0 for once.
    static func reminders(on: Bool, after: Int, every: Int, language: AppLanguage) -> String {
        guard on else { return off(language) }
        let text = FeatureStrings.notchClaudeSessions(language)
        return joined([text.remindAfter + ": " + text.minutes(after),
                       every == 0 ? text.remindOnce : text.remindEveryMinutes(every)])
    }

    /// The muted and hidden folders by their own names.
    static func folders(_ paths: [String], language: AppLanguage) -> String {
        names(paths.map { ($0 as NSString).lastPathComponent }, language: language)
    }

    /// "22:00 to 08:00", from the times as they are stored.
    static func quietHours(from: String, to: String, language: AppLanguage) -> String {
        String(format: FeatureStrings.agentPages(language).quietRange,
               SessionQuiet.Hours.text(SessionQuiet.Hours.minutes(from) ?? 22 * 60),
               SessionQuiet.Hours.text(SessionQuiet.Hours.minutes(to) ?? 8 * 60))
    }

    static func keepGoing(keepsAwake: Bool, limit: SessionLimitResume.Mode, language: AppLanguage) -> String {
        let text = FeatureStrings.notchClaudeSessions(language)
        return joined([keepsAwake ? FeatureStrings.keepAwakeAutomation(language).agentWorkToggle : nil,
                       text.continueAfterLimitSetting + ": " + text.continueAfterLimitMode(limit)])
    }

    /// "29 of 30 on": how many of the agents under More agents show.
    static func agentCount(shown: Set<ClaudeSessionProvider>, language: AppLanguage) -> String {
        let agents = ClaudeSessionProvider.hookAgents
        return String(format: FeatureStrings.agentPages(language).agentsOn,
                      agents.filter(shown.contains).count, agents.count)
    }

    /// The agents found on this Mac, then the rest, each in the usual order.
    static func foundFirst(_ found: Set<ClaudeSessionProvider>)
        -> (here: [ClaudeSessionProvider], others: [ClaudeSessionProvider]) {
        (ClaudeSessionProvider.hookAgents.filter(found.contains),
         ClaudeSessionProvider.hookAgents.filter { !found.contains($0) })
    }

    /// The Claude app's tabs whose sessions show. Cowork's need the Code tab's.
    static func claudeDesktop(codeTab: Bool, cowork: Bool, language: AppLanguage) -> String {
        let text = FeatureStrings.notchClaudeSessions(language)
        guard codeTab else { return off(language) }
        return names([text.claudeDesktopCodeTab] + (cowork ? [text.claudeDesktopCowork] : []), language: language)
    }

    /// The editors or IDEs that have the bridge, or that it isn't in any; the
    /// ones that want an update come before all else. `empty` says that none
    /// was found, `update` is the word on their button.
    static func bridges(_ found: [(name: String, state: Bridge)], empty: String, update: String,
                        language: AppLanguage) -> String {
        guard !found.isEmpty else { return empty }
        let text = FeatureStrings.notchClaudeSessions(language)
        let outdated = found.filter { $0.state == .outdated }.map(\.name)
        if !outdated.isEmpty { return update + ": " + names(outdated, language: language) }
        let current = found.filter { $0.state == .current }.map(\.name)
        return current.isEmpty ? text.hooksMissing : text.hooksInstalled + ": " + names(current, language: language)
    }

    // MARK: Approvals

    /// "Allow 2 · Deny 1": how many of the rules that are on do what.
    static func rules(_ rules: [ApprovalRules.Rule], language: AppLanguage) -> String {
        let text = FeatureStrings.notchClaudeSessions(language)
        guard !rules.isEmpty else { return text.rulesEmpty }
        let counts = [ApprovalRules.Action.allow, .ask, .deny].compactMap { action -> String? in
            let count = rules.filter { $0.on && $0.action == action }.count
            return count > 0 ? "\(text.ruleAction(action)) \(count)" : nil
        }
        return counts.isEmpty ? off(language) : joined(counts)
    }

    /// The agents a switch is on for, all by name.
    static func agents(_ on: [ClaudeSessionProvider], language: AppLanguage) -> String {
        on.isEmpty ? off(language) : on.map(\.displayName).joined(separator: ", ")
    }

    // MARK: Phone

    /// Linked, a bot is connected while its switch is on; before that it
    /// waits only while its code is shown.
    static func channel(linked: Bool, linking: Bool, enabled: Bool) -> Channel {
        if linked { return enabled ? .connected : .off }
        return linking ? .waiting : .off
    }

    static func channel(_ state: Channel, language: AppLanguage) -> String {
        switch state {
        case .off: return off(language)
        case .waiting: return FeatureStrings.agentPages(language).waitingForCode
        case .connected: return FeatureStrings.notchActivities(language).connected
        }
    }

    private static func joined(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.joined(separator: " · ")
    }
}
