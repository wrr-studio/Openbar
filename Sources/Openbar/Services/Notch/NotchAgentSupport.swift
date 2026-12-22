// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The cards the AI page can show, in the order a person arranges them. Raw
/// values are stored in the saved order, so cases are never renamed.
enum NotchAgentCard: String, CaseIterable, Identifiable {
    case limits, spend, live, trend, models, projects, activity, resets

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .limits: return "gauge.with.dots.needle.33percent"
        case .spend: return "dollarsign.circle"
        case .live: return "waveform.path.ecg"
        case .trend: return "chart.bar.xaxis"
        case .models: return "cpu"
        case .projects: return "folder"
        case .activity: return "square.grid.3x3.fill"
        case .resets: return "arrow.counterclockwise.circle"
        }
    }

    /// Charts need the island's width; everything else pairs up.
    var fullWidth: Bool { self == .trend || self == .activity }

    /// Cards that cover the period chosen in the island's top row.
    var followsPeriod: Bool { self == .spend || self == .trend || self == .models || self == .projects }
}

/// What the closed island shows beside the camera while an agent works.
enum NotchAgentReadout: String, CaseIterable, Identifiable {
    case elapsed, tokens, cost, limit
    var id: String { rawValue }

    /// Tokens and cost change only with a new snapshot. Limits still need
    /// the clock: an allowance can renew, or show elapsed time while unknown.
    var advancesWithClock: Bool { self == .elapsed || self == .limit }
}

enum NotchAgentLimitDisplay: String, CaseIterable, Identifiable {
    case remaining, used
    var id: String { rawValue }
}

/// Which allowance the closed island shows.
enum NotchAgentLimitFocus: String, CaseIterable, Identifiable {
    case mostUsed, session, weekly
    var id: String { rawValue }
}

struct NotchAgentTile: Identifiable, Equatable {
    let card: NotchAgentCard
    /// The account a limits card belongs to.
    let provider: AgentProvider?
    /// An added Codex home's card; nil for the one the logs feed.
    var accountID: String? = nil
    /// The Resets card beside added Codex homes, which says whose resets they are.
    var namesDefaultAccount = false
    /// How many balances the Spend card tells under its bar (#602).
    var balances = 0
    var id: String { card.rawValue + (provider.map { "." + $0.rawValue } ?? "") + (accountID.map { "." + $0 } ?? "") }
}

enum NotchAgentSupport {
    static let defaultFinishMinimum: TimeInterval = 60
    static let finishMinimums: [TimeInterval] = [0, 30, 60, 120, 300]
    static let defaultLimitThreshold = 80.0
    static let limitThresholds = [50.0, 75.0, 80.0, 90.0, 95.0]
    static let budgets = [0.0, 5, 10, 25, 50, 100, 250]
    /// A turn silent for this long is not shown as working.
    static let idleTurn: TimeInterval = 10 * 60

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.isEnabled(in: defaults) && sectionShows(in: defaults)
    }

    /// The AI section is installed, switched on and shown, whether or not the
    /// island itself is.
    static func sectionShows(in defaults: UserDefaults = .standard) -> Bool {
        AppFeature.notchAgents.isAvailable(in: defaults) && defaults.bool(forKey: DefaultsKey.notchAgentsEnabled)
            && NotchSupport.modules(in: defaults).contains(.agents)
    }

    static func providers(in defaults: UserDefaults = .standard) -> [AgentProvider] {
        AgentProvider.allCases.filter {
            defaults.object(forKey: key(for: $0)) as? Bool ?? true
        }
    }

    static func key(for provider: AgentProvider) -> String {
        switch provider {
        case .claude: return DefaultsKey.notchAgentsClaude
        case .codex: return DefaultsKey.notchAgentsCodex
        case .opencode: return DefaultsKey.notchAgentsOpenCode
        case .copilot: return DefaultsKey.notchAgentsCopilot
        case .grok: return DefaultsKey.notchAgentsGrok
        }
    }

    /// Every card in the saved order; cards added later join at the end.
    static func orderedCards(in defaults: UserDefaults = .standard) -> [NotchAgentCard] {
        let stored = (defaults.string(forKey: DefaultsKey.notchAgentsCardOrder) ?? "")
            .split(separator: ",").compactMap { NotchAgentCard(rawValue: String($0)) }
        var seen = Set<NotchAgentCard>()
        return (stored + NotchAgentCard.allCases).filter { seen.insert($0).inserted }
    }

    static func hiddenCards(in defaults: UserDefaults = .standard) -> Set<NotchAgentCard> {
        Set((defaults.string(forKey: DefaultsKey.notchAgentsHiddenCards) ?? "")
            .split(separator: ",").compactMap { NotchAgentCard(rawValue: String($0)) })
    }

    static func cards(in defaults: UserDefaults = .standard) -> [NotchAgentCard] {
        let hidden = hiddenCards(in: defaults)
        return orderedCards(in: defaults).filter { !hidden.contains($0) }
    }

    /// The Spend card also tells the credit Grok's plan and team have left (#602).
    static func showsSpend(in defaults: UserDefaults = .standard) -> Bool {
        !hiddenCards(in: defaults).contains(.spend)
    }

    /// Added Codex accounts have cards only in the Limits card's place.
    static func showsCodexAccounts(in defaults: UserDefaults = .standard) -> Bool {
        providers(in: defaults).contains(.codex) && !hiddenCards(in: defaults).contains(.limits)
    }

    static func period(in defaults: UserDefaults = .standard) -> AgentPeriod {
        AgentPeriod(rawValue: defaults.string(forKey: DefaultsKey.notchAgentsPeriod) ?? "") ?? .today
    }

    static func limitDisplay(in defaults: UserDefaults = .standard) -> NotchAgentLimitDisplay {
        NotchAgentLimitDisplay(rawValue: defaults.string(forKey: DefaultsKey.notchAgentsLimitDisplay) ?? "") ?? .remaining
    }

    static func limitFocus(in defaults: UserDefaults = .standard) -> NotchAgentLimitFocus {
        NotchAgentLimitFocus(rawValue: defaults.string(forKey: DefaultsKey.notchAgentsLimitFocus) ?? "") ?? .mostUsed
    }

    /// The allowance the closed island and a card's ring show: the window the person chose,
    /// or the one closest to running out while the account reports no such
    /// window. A model's own allowance is never the chosen one.
    static func focusedLimit(_ limits: AgentLimits?, focus: NotchAgentLimitFocus, now: Date) -> AgentLimitWindow? {
        chosenLimit(limits, focus: focus, now: now) ?? AgentLimitSupport.binding(limits, now: now)
    }

    /// The plan-wide window of the chosen kind; nil for the most used one or
    /// while the account reports no such window.
    private static func chosenLimit(_ limits: AgentLimits?, focus: NotchAgentLimitFocus, now: Date) -> AgentLimitWindow? {
        let kind: AgentLimitWindow.Kind
        switch focus {
        case .mostUsed: return nil
        case .session: kind = .session
        case .weekly: kind = .weekly
        }
        return limits?.windows.first { $0.kind == kind && $0.scope == nil }.map { AgentLimitSupport.current($0, at: now) }
    }

    /// The resting island's allowance across every account: the most spent
    /// of the chosen windows, or of each account's most used window while no
    /// account reports the chosen one.
    static func restingLimit(_ snapshot: AgentUsageSnapshot, focus: NotchAgentLimitFocus,
                             now: Date) -> (provider: AgentProvider, window: AgentLimitWindow)? {
        func mostSpent(_ pick: (AgentLimits) -> AgentLimitWindow?) -> (provider: AgentProvider, window: AgentLimitWindow)? {
            snapshot.limits.compactMap { provider, limits in pick(limits).map { (provider: provider, window: $0) } }.max {
                $0.window.usedPercent != $1.window.usedPercent ? $0.window.usedPercent < $1.window.usedPercent
                    : $0.provider.rawValue > $1.provider.rawValue
            }
        }
        return mostSpent { chosenLimit($0, focus: focus, now: now) }
            ?? mostSpent { AgentLimitSupport.binding($0, now: now) }
    }

    static func showsLiveActivity(in defaults: UserDefaults = .standard) -> Bool {
        isEnabled(in: defaults) && (defaults.object(forKey: DefaultsKey.notchAgentsLiveActivity) as? Bool ?? true)
    }

    static func readout(in defaults: UserDefaults = .standard) -> NotchAgentReadout {
        NotchAgentReadout(rawValue: defaults.string(forKey: DefaultsKey.notchAgentsReadout) ?? "") ?? .elapsed
    }

    /// The shortest turn worth a notice when it ends; nil while those are off.
    static func finishMinimum(in defaults: UserDefaults = .standard) -> TimeInterval? {
        guard defaults.object(forKey: DefaultsKey.notchAgentsFinishAlert) as? Bool ?? true else { return nil }
        let value = defaults.object(forKey: DefaultsKey.notchAgentsFinishMinimum) as? Double ?? defaultFinishMinimum
        return value.isFinite ? min(3600, max(0, value)) : defaultFinishMinimum
    }

    /// Percent used that earns a warning; nil while warnings are off.
    static func limitThreshold(in defaults: UserDefaults = .standard) -> Double? {
        guard defaults.object(forKey: DefaultsKey.notchAgentsLimitAlert) as? Bool ?? true else { return nil }
        let value = defaults.object(forKey: DefaultsKey.notchAgentsLimitThreshold) as? Double ?? defaultLimitThreshold
        return value.isFinite ? min(100, max(1, value)) : defaultLimitThreshold
    }

    static func dailyBudget(in defaults: UserDefaults = .standard) -> Double? {
        let value = defaults.double(forKey: DefaultsKey.notchAgentsDailyBudget)
        return value.isFinite && value > 0 ? value : nil
    }

    /// Whether the public price list may be downloaded once a day.
    static func updatesPrices(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: DefaultsKey.notchAgentsPriceUpdates) as? Bool ?? true
    }

    /// Whether anything shows or alerts on the plan limits: their alerts, the
    /// live reading when it shows a limit, the resting island's allowance,
    /// the Sessions section beside its sessions or, while the AI page shows,
    /// its Limits card. Nothing asks for them otherwise.
    static func limitsInUse(pageShown: Bool, in defaults: UserDefaults = .standard) -> Bool {
        limitThreshold(in: defaults) != nil
            || NotchSessionLimitsSupport.isEnabled(in: defaults)
            || (showsLiveActivity(in: defaults) && readout(in: defaults) == .limit)
            || NotchSupport.idleContent(in: defaults) == .agents
            || (pageShown && !hiddenCards(in: defaults).contains(.limits))
    }

    // MARK: Strip

    /// A wing is never narrower than the music strip's, nor wide enough to
    /// crowd the menus beside the camera.
    static let stripWingRange: ClosedRange<CGFloat> = 44...80
    /// Air between the camera and what sits beside it.
    static let stripCameraGap: CGFloat = 6

    static func stripTextSize(height: CGFloat) -> CGFloat { min(15, height - 7) }

    /// The reading the strip can give of the turns under way. Grok tells what
    /// a turn used only once it ended (#602), so its turns alone read as time.
    static func liveReadout(_ readout: NotchAgentReadout, live: [AgentLiveSession]) -> NotchAgentReadout {
        let unknown = !live.isEmpty && live.allSatisfy { $0.provider == .grok }
        return unknown && (readout == .tokens || readout == .cost) ? .elapsed : readout
    }

    /// What the strip shows beside the camera while agents work: the reading
    /// the person chose, or the time elapsed while that one is unknown.
    static func stripReading(_ snapshot: AgentUsageSnapshot, readout: NotchAgentReadout,
                             display: NotchAgentLimitDisplay, focus: NotchAgentLimitFocus = .mostUsed,
                             now: Date) -> String {
        let live = snapshot.live
        func elapsed() -> String { AgentFormat.clock(now.timeIntervalSince(live.map(\.started).min() ?? now)) }
        switch liveReadout(readout, live: live) {
        case .elapsed:
            return elapsed()
        case .tokens:
            // What the agent wrote, the count its own window shows; the
            // context it reads again on every call is in the cost.
            return AgentFormat.tokens(live.reduce(0) { $0 + $1.tokens.output })
        case .cost:
            return AgentFormat.cost(live.reduce(0) { $0 + $1.cost })
        case .limit:
            guard let provider = AgentProvider.allCases.first(where: { provider in live.contains { $0.provider == provider } }),
                  let window = focusedLimit(snapshot.limits[provider], focus: focus, now: now) else { return elapsed() }
            return AgentFormat.percent(display == .used ? window.usedFraction : window.remainingFraction)
        }
    }

    /// Every digit takes the same width, so a reading's shape, not its value,
    /// sets the strip's width: "12:34" and "59:59" match, "1:00:00" is wider.
    static func readingShape(_ reading: String) -> String {
        String(reading.map { $0.isNumber ? "0" : $0 })
    }

    // MARK: Layout

    static let spacing: CGFloat = 10
    static let cardHeight: CGFloat = 96
    static let chartHeight: CGFloat = 118
    /// An account card also says when it was checked, and the Resets card
    /// beside account cards names the account its resets belong to.
    static let accountCardHeight: CGFloat = 116
    /// Each balance the Spend card tells: a line, and the gap above it.
    static let balanceHeight: CGFloat = 20
    /// A usage card: the ring and its share beside the title and two windows.
    static let limitsCardHeight: CGFloat = 136
    /// An account's usage card adds the line that says when it was checked.
    static let accountLimitsCardHeight: CGFloat = 156
    /// An account card's reading, checked every five minutes, has missed two.
    static let accountStaleness: TimeInterval = 10 * 60
    /// Below this width every card takes a row of its own.
    static let pairWidth: CGFloat = 390

    /// Codex homes the person added take the place of Codex's one limits
    /// card, the usual home among them when they add it.
    /// Claude accounts in use side by side each get a card too, the one the
    /// reading follows first (#216).
    /// `limited` are the agents with a limits card, when not all that report them.
    static func tiles(cards: [NotchAgentCard], providers: [AgentProvider],
                      codexAccounts: [String] = [], claudeAccounts: [String] = [],
                      balances: Int = 0, limited: [AgentProvider]? = nil) -> [NotchAgentTile] {
        cards.flatMap { card -> [NotchAgentTile] in
            switch card {
            case .limits: return (limited ?? providers.filter(\.reportsLimits)).flatMap { provider -> [NotchAgentTile] in
                if provider == .claude, claudeAccounts.count > 1 {
                    return claudeAccounts.map { NotchAgentTile(card: .limits, provider: provider, accountID: $0) }
                }
                guard provider == .codex, !codexAccounts.isEmpty else { return [NotchAgentTile(card: .limits, provider: provider)] }
                return codexAccounts.map { NotchAgentTile(card: .limits, provider: provider, accountID: $0) }
            }
            // Banked resets belong to a Codex account: the default one, which
            // the card names once others have cards.
            case .resets: return providers.contains(.codex)
                ? [NotchAgentTile(card: .resets, provider: .codex, namesDefaultAccount: !codexAccounts.isEmpty)] : []
            case .spend: return [NotchAgentTile(card: .spend, provider: nil, balances: balances)]
            default: return [NotchAgentTile(card: card, provider: nil)]
            }
        }
    }

    /// Cards pair up in reading order; a chart, or a card left without a
    /// partner, takes the whole row.
    static func rows(_ tiles: [NotchAgentTile], width: CGFloat) -> [[NotchAgentTile]] {
        let pairs = width >= pairWidth
        var rows: [[NotchAgentTile]] = []
        var waiting: NotchAgentTile?
        for tile in tiles {
            if tile.card.fullWidth || !pairs {
                if let waiting { rows.append([waiting]) }
                waiting = nil
                rows.append([tile])
            } else if let partner = waiting {
                rows.append([partner, tile])
                waiting = nil
            } else {
                waiting = tile
            }
        }
        if let waiting { rows.append([waiting]) }
        return rows
    }

    /// How tall a card asks to be; a row is as tall as its tallest card.
    static func height(of tile: NotchAgentTile) -> CGFloat {
        if tile.card.fullWidth { return chartHeight }
        if tile.card == .limits { return tile.accountID == nil ? limitsCardHeight : accountLimitsCardHeight }
        if tile.namesDefaultAccount { return accountCardHeight }
        return cardHeight + balanceHeight * CGFloat(tile.balances)
    }

    /// The balances the Spend card tells, of the agents on the page.
    static func shownBalances(_ snapshot: AgentUsageSnapshot, providers: [AgentProvider]) -> [AgentBalance] {
        snapshot.balances.filter { providers.contains($0.provider) }
    }

    /// The agents with a limits card: not Grok's for someone who only has an
    /// xAI API team without a limit to show.
    static func limitsProviders(_ snapshot: AgentUsageSnapshot, providers: [AgentProvider],
                                grok: AgentGrokStatus) -> [AgentProvider] {
        providers.filter { $0.reportsLimits && !($0 == .grok && grok.teamAlone && snapshot.limits[.grok] == nil) }
    }

    /// What a limit in money is for; nil for a share of the plan (#602).
    static func moneyName(_ window: AgentLimitWindow, language: AppLanguage) -> String? {
        guard window.spend != nil else { return nil }
        let text = FeatureStrings.grokAccount(language)
        return window.id == AgentGrokServer.payAsYouGo ? text.payAsYouGo : text.spendingLimit
    }

    /// "$3.55 / $50", "$41 / $100": what was spent of a limit in money. The
    /// cents show only below $10, since the card's line has room for little
    /// more, and an amount is never rounded up.
    static func spendText(_ spend: AgentSpend, locale: Locale = .autoupdatingCurrent) -> String {
        func short(_ value: Double) -> String {
            guard value >= 10, value < 10_000 else { return AgentFormat.cost(value, locale: locale) }
            return "$" + value.rounded(.down).formatted(.number.precision(.fractionLength(0)).grouping(.automatic).locale(locale))
        }
        return short(spend.used) + " / " + short(spend.limit)
    }

    /// Why Grok's card has no window, once its CLI said (#602).
    static func grokFailure(_ failure: AgentGrokServer.Failure, language: AppLanguage) -> String {
        let text = FeatureStrings.grokAccount(language)
        switch failure {
        case .missing: return text.missing
        case .needsSignIn: return text.signedOut
        case .noPlan: return text.noPlan
        case .outdated: return text.outdated
        case .refused, .unreachable: return text.unreachable
        }
    }

    /// Why the xAI API team's money could not be read, or its key kept.
    static func grokTeamFailure(_ failure: AgentXAITeam.Failure, language: AppLanguage) -> String {
        let text = FeatureStrings.grokAccount(language)
        switch failure {
        case .noKey: return text.noKey
        case .invalidKey: return text.invalidKey
        case .notAllowed: return text.notAllowed
        case .organization: return text.organization
        case .refused: return text.teamRefused
        case .unreachable: return text.teamUnreachable
        case .notStored: return text.notStored
        case .locked: return text.locked
        case .notRemoved: return text.notRemoved
        }
    }

    /// When a window renews: the time on the same day, else with the weekday,
    /// and only the date from a week on, where a weekday would name the wrong one.
    static func resetTime(_ date: Date, now: Date, short: Bool, locale: Locale,
                          calendar: Calendar = .autoupdatingCurrent) -> String {
        var calendar = calendar
        calendar.locale = locale
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        func written(_ style: Date.FormatStyle) -> String {
            var style = style.locale(locale)
            style.calendar = calendar
            style.timeZone = calendar.timeZone
            return date.formatted(style)
        }
        if days >= 7 { return written(Date.FormatStyle().month(.abbreviated).day()) }
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        return written(short || days == 0 ? time : time.weekday(.abbreviated))
    }

    /// Two rows fit: the session and whichever longer window binds first.
    /// Grok has no session, which leaves the second row for the limit in
    /// money closest to running out (#602). The limit the ring shows always
    /// keeps its row (#619).
    static func cardWindows(_ limits: AgentLimits?, focus: NotchAgentLimitFocus = .mostUsed,
                            now: Date) -> [AgentLimitWindow] {
        let all = (limits?.windows ?? []).map { AgentLimitSupport.current($0, at: now) }
        let headline = focusedLimit(limits, focus: focus, now: now)?.id
        func shown(_ windows: [AgentLimitWindow]) -> AgentLimitWindow? { windows.first { $0.id == headline } }
        let shares = all.filter { $0.spend == nil }
        let sessions = shares.filter { $0.kind == .session }
        let others = shares.filter { $0.kind != .session }
        let spending = all.filter { $0.spend != nil }
        let session = shown(sessions) ?? sessions.first
        let longer = shown(others) ?? others.max { $0.usedPercent < $1.usedPercent }
        let money = shown(spending) ?? spending.max { $0.usedPercent < $1.usedPercent }
        return Array([session, longer, money].compactMap { $0 }.prefix(2))
    }

    static func height(of row: [NotchAgentTile]) -> CGFloat {
        row.map { height(of: $0) }.max() ?? 0
    }

    /// An account card's line in place of its windows while it has none, or
    /// under them: a failure takes one of the two, never both.
    static func accountNotes(hasWindows: Bool, checking: Bool, failure: String?, hint: String, loading: String,
                             updated: String?) -> (placeholder: String?, caption: String?) {
        guard hasWindows else { return (checking ? loading : failure ?? hint, nil) }
        return (nil, failure ?? updated)
    }

    /// A reading old enough to have missed use elsewhere shows quieter: an
    /// account card's after missed checks, and among the others Claude's and
    /// Grok's, which their CLIs (or the Claude app) took a while ago.
    static func limitsAreStale(_ limits: AgentLimits?, provider: AgentProvider, account: Bool, now: Date) -> Bool {
        guard let limits else { return false }
        let age = now.timeIntervalSince(limits.observedAt)
        if account { return age >= accountStaleness }
        return (provider == .claude || provider == .grok) && age >= AgentClaudeAppUsage.freshness
    }

    static func contentHeight(_ rows: [[NotchAgentTile]]) -> CGFloat {
        guard !rows.isEmpty else { return 0 }
        return rows.map(height).reduce(0, +) + spacing * CGFloat(rows.count - 1)
    }
}

/// Numbers in the reader's region; costs in US dollars, the currency both
/// providers list their prices in.
enum AgentFormat {
    static func cost(_ value: Double, locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return "$0" }
        let magnitude = abs(value)
        if magnitude >= 10_000 { return "$" + scaled(magnitude / 1000, locale: locale) + "K" }
        let digits = magnitude >= 100 ? 0 : 2
        return "$" + value.formatted(.number.precision(.fractionLength(digits)).grouping(.automatic).locale(locale))
    }

    static func tokens(_ value: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let magnitude = Double(max(0, value))
        switch magnitude {
        case ..<1000: return Int(magnitude).formatted(.number.locale(locale))
        case ..<1_000_000: return scaled(magnitude / 1000, locale: locale) + "K"
        case ..<1_000_000_000: return scaled(magnitude / 1_000_000, locale: locale) + "M"
        default: return scaled(magnitude / 1_000_000_000, locale: locale) + "B"
        }
    }

    /// One decimal below ten, none above: "4.2", "48", "120".
    private static func scaled(_ value: Double, locale: Locale) -> String {
        let digits = value < 10 ? 1 : 0
        let rounded = (value * (digits == 1 ? 10 : 1)).rounded(.down) / (digits == 1 ? 10 : 1)
        return rounded.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
    }

    static func percent(_ fraction: Double, locale: Locale = .autoupdatingCurrent) -> String {
        let value = fraction.isFinite ? min(1, max(0, fraction)) : 0
        return value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// "4m 12s", "1h 05m", "2d 3h", in the app's language.
    static func duration(_ seconds: TimeInterval, locale: Locale, units: Int = 2,
                         style: DateComponentsFormatter.UnitsStyle = .abbreviated) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = style
        formatter.maximumUnitCount = units
        formatter.allowedUnits = seconds >= 86_400 ? [.day, .hour] : seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: max(0, seconds.isFinite ? seconds : 0)) ?? ""
    }

    /// "13 weeks" or "30 days", spelled out in the app's language.
    static func span(days: Int, locale: Locale) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        let weeks = days % 7 == 0
        formatter.allowedUnits = weeks ? [.weekOfMonth] : [.day]
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        // Components, not an interval: an interval is measured from today and
        // can lose a week across a month.
        let count = max(0, days)
        return formatter.string(from: weeks ? DateComponents(weekOfMonth: count / 7) : DateComponents(day: count)) ?? ""
    }

    /// A running stopwatch: "0:42", "12:05", "1:02:05".
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// A calendar day kept in UTC, like the price list's, read as that same
    /// day wherever the Mac is.
    static func day(_ date: Date, locale: Locale) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
        style.timeZone = .gmt
        return date.formatted(style)
    }
}
