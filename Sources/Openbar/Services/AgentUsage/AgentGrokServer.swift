// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Grok's plan limit, asked of Grok CLI's own agent server (grok_plan.rs on
/// Windows and Linux). `grok agent stdio` speaks the Agent Client Protocol
/// over stdio, and its `x.ai/billing` method is what Grok's own `/usage`
/// shows: the share of the plan's weekly or monthly allowance used and when
/// that period ends (`xai-grok-shell/src/extensions/billing.rs` and
/// `credit_balance_from_config` in `xai-grok-pager` in xai-org/grok-build),
/// with what was spent past it and the credit bought beside it (#602).
/// Grok signs in with its own credentials, which Openbar never reads, and
/// hears only these questions.
enum AgentGrokServer {
    enum Failure: Error, Equatable {
        /// Grok CLI is not on this Mac.
        case missing
        /// Signed out, or signed in with an API key, which has no plan.
        case needsSignIn
        /// Signed in, with no allowance to show.
        case noPlan
        /// A Grok from before `x.ai/billing`.
        case outdated
        /// It answered with an error of its own.
        case refused
        /// No answer: it stopped, or ran out of time.
        case unreachable
    }

    struct Reading: Equatable {
        /// The plan's allowance, then what was spent past it.
        let windows: [AgentLimitWindow]
        /// Credit bought beside the plan and not spent yet, in US dollars;
        /// nil without any, as Grok's `/usage` leaves it out.
        var credit: Double? = nil
        /// The plan's name, as Grok shows it ("SuperGrok").
        let plan: String?
        let observedAt: Date
    }

    /// The window of what is spent past the plan's allowance.
    static let payAsYouGo = "grok.payg"

    static let checkTimeout: TimeInterval = 20
    /// An extension method goes over the wire with a leading underscore.
    static let billing = "_x.ai/billing"
    static let weekMinutes = 7 * 24 * 60

    /// Every minute while the page shows, every five otherwise, as Claude's;
    /// a failure only the person can fix waits half an hour.
    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? 60 : 300
        case .unreachable?, .refused?: return min(1800, 300 * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?, .noPlan?, .outdated?: return 1800
        }
    }

    /// ACP's errors: -32000 asks for authentication, -32601 is a method this
    /// Grok does not have.
    static func failure(_ error: Any?) -> Failure {
        let error = error as? [String: Any]
        let code = (error?["code"] as? NSNumber)?.intValue
        let message = (error?["message"] as? String ?? "").lowercased()
        let data = error?["data"].map { "\($0)".lowercased() } ?? ""
        if code == -32601 || message.contains("method not found") { return .outdated }
        if code == -32000 || message.contains("auth") || data.contains("grok login") || data.contains("authentication") {
            return .needsSignIn
        }
        return .refused
    }

    /// An amount in the answer's `config`, in cents. Grok keeps what the
    /// person has as a negative number, so only its size counts, and leaves
    /// out a zero.
    private static func cents(_ config: [String: Any], _ key: String) -> Double {
        abs(((config[key] as? [String: Any])?["val"] as? NSNumber)?.doubleValue.nonInfinite ?? 0)
    }

    /// When the answer's period began and ends: the newer `currentPeriod` first.
    private static func period(_ config: [String: Any]) -> (start: Date?, end: Date?) {
        let current = config["currentPeriod"] as? [String: Any]
        return (AgentLogParser.timestamp(current?["start"]) ?? AgentLogParser.timestamp(config["billingPeriodStart"]),
                AgentLogParser.timestamp(current?["end"]) ?? AgentLogParser.timestamp(config["billingPeriodEnd"]))
    }

    /// The allowance in an `x.ai/billing` answer, read as Grok reads it: the
    /// newer `creditUsagePercent` and `currentPeriod` first, then the older
    /// `used` of `monthlyLimit` and `billingPeriodEnd`. Grok leaves out a
    /// field that is zero, so an allowance with nothing used yet has no percent.
    static func allowance(_ config: [String: Any]) -> AgentLimitWindow? {
        let current = config["currentPeriod"] as? [String: Any]
        let (start, end) = period(config)
        let limit = cents(config, "monthlyLimit")
        let percent = (config["creditUsagePercent"] as? NSNumber)?.doubleValue.nonInfinite
        guard percent != nil || limit > 0 || current != nil || end != nil else { return nil }
        let used = percent ?? (limit > 0 ? cents(config, "used") / limit * 100 : 0)
        let named = current?["type"] as? String ?? ""
        let span: Int? = {
            guard let start, let end else { return nil }
            let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
            return minutes > 0 ? minutes : nil
        }()
        let shape: (id: String, kind: AgentLimitWindow.Kind, minutes: Int?)
        if named.contains("WEEKLY") {
            shape = ("grok.weekly", .weekly, span ?? weekMinutes)
        } else if named.contains("MONTHLY") {
            shape = ("grok.monthly", .other, span)
        } else {
            shape = ("grok.period", AgentLogParser.kind(minutes: span), span)
        }
        return AgentLimitWindow(id: shape.id, kind: shape.kind, minutes: shape.minutes, scope: nil,
                                usedPercent: min(100, max(0, used)), resetsAt: end)
    }

    /// What was spent past the allowance, of the limit the person set for it:
    /// `onDemandUsed` of `onDemandCap`. An older answer has no
    /// `onDemandUsed`, only a `used` past the `monthlyLimit`. Nil while it is off.
    static func spentPastAllowance(_ answer: [String: Any], _ config: [String: Any]) -> AgentLimitWindow? {
        if (answer["on_demand_enabled"] as? NSNumber)?.boolValue == false { return nil }
        let used = config["onDemandUsed"] is [String: Any] ? cents(config, "onDemandUsed")
            : max(0, cents(config, "used") - cents(config, "monthlyLimit"))
        return .spending(id: payAsYouGo, used: used / 100, limit: cents(config, "onDemandCap") / 100,
                         resetsAt: period(config).end)
    }

    /// The plan's name Grok shows beside the allowance.
    static func plan(_ answer: [String: Any]) -> String? {
        let name = (answer["subscription_tier"] as? String ?? answer["subscriptionTier"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name?.isEmpty == false ? name : nil
    }

    static func reading(_ answer: [String: Any], observed: Date) -> Result<Reading, Failure> {
        guard let config = answer["config"] as? [String: Any] else { return .failure(.noPlan) }
        let windows = [allowance(config), spentPastAllowance(answer, config)].compactMap { $0 }
        let prepaid = cents(config, "prepaidBalance") / 100
        let credit = prepaid > 0 ? prepaid : nil
        guard !windows.isEmpty || credit != nil else { return .failure(.noPlan) }
        return .success(Reading(windows: windows, credit: credit, plan: plan(answer), observedAt: observed))
    }

    /// Grok's limits from windows of one reading, without those that renewed
    /// since; nil when none is left.
    static func limits(_ windows: [AgentLimitWindow], observedAt: Date, now: Date) -> AgentLimits? {
        AgentClaudeServer.current(AgentLimits(provider: .grok, windows: windows, observedAt: observedAt, source: .account),
                                  now: now)
    }

    /// Whether a reading still says something after a check that got no
    /// answer: its windows until they renew, its credit for a day.
    static func stands(_ reading: Reading, at now: Date) -> Bool {
        (reading.credit != nil && now.timeIntervalSince(reading.observedAt) < 86_400)
            || limits(reading.windows, observedAt: reading.observedAt, now: now) != nil
    }

    /// Grok's limits, from its plan and its xAI API team: each one's last
    /// reading stands while the other fails, and until one answers for the
    /// first time since the start, what was `saved` of it. The plan's reading
    /// says how old they are.
    static func limits(plan: Reading?, team: AgentXAITeam.Reading?, saved: AgentLimits? = nil,
                       planAnswered: Bool = true, teamAnswered: Bool = true, now: Date) -> AgentLimits? {
        func kept(team: Bool) -> AgentLimits? {
            guard let saved, !(team ? teamAnswered : planAnswered) else { return nil }
            return limits(saved.windows.filter { ($0.id == AgentXAITeam.spending) == team }, observedAt: saved.observedAt, now: now)
        }
        let plan = plan.flatMap { limits($0.windows, observedAt: $0.observedAt, now: now) } ?? kept(team: false)
        let team = team.flatMap { limits($0.spending.map { [$0] } ?? [], observedAt: $0.observedAt, now: now) } ?? kept(team: true)
        guard let plan, let team else { return plan ?? team }
        return AgentLimits(provider: .grok, windows: plan.windows + team.windows,
                           observedAt: plan.observedAt, source: .account)
    }

    /// The credit left beside the plan, then the API team's.
    static func balances(plan: Reading?, team: AgentXAITeam.Reading?) -> [AgentBalance] {
        [plan?.credit.map { AgentBalance(id: AgentBalance.plan, provider: .grok, amount: $0, estimated: false) },
         team.map { AgentBalance(id: AgentBalance.team, provider: .grok, amount: $0.credit, estimated: $0.creditIsPosted) }]
            .compactMap { $0 }
    }

    /// The reset of the plan's window that is all spent, the latest of them:
    /// a session its limit stopped waits for it. Not while something else
    /// pays, credit bought beside the plan or pay as you go with room left:
    /// then the plan stopped nothing. Money is not waited for.
    static func spentUntil(_ plan: Reading?, now: Date) -> Date? {
        guard let plan, (plan.credit ?? 0) <= 0 else { return nil }
        let windows = plan.windows.map { AgentLimitSupport.current($0, at: now) }
        let spent = 99.5
        guard !windows.contains(where: { $0.spend != nil && $0.usedPercent < spent }) else { return nil }
        return windows
            .filter { $0.spend == nil && $0.usedPercent >= spent }
            .compactMap(\.resetsAt)
            .filter { $0 > now }
            .max()
    }

    /// The models Grok lists as it starts, which it keeps in no file:
    /// `NewSessionModels.grok` reads them (#602).
    static func modelState(_ answer: [String: Any]) -> [String: Any]? {
        (answer["_meta"] as? [String: Any])?["modelState"] as? [String: Any]
    }

    /// `initialize`, then `x.ai/billing`, in one short conversation. The
    /// models `initialize` lists go to `models`, whatever billing answers.
    static func check(_ executable: URL, environment: [String: String],
                      now: @escaping () -> Date = Date.init,
                      models: (([String: Any]) -> Void)? = nil) -> Result<Reading, Failure> {
        guard let conversation = AgentGrokConversation(executable, environment: environment,
                                                       timeout: checkTimeout) else { return .failure(.unreachable) }
        defer { conversation.end() }
        return conversation.start()
            .flatMap { answer in
                if let state = modelState(answer) { models?(state) }
                return conversation.ask(billing)
            }
            .flatMap { reading($0, observed: now()) }
    }

    /// Only the models, for New session before any plan check ran: the same
    /// `initialize`, and nothing asked after it.
    static func models(_ executable: URL, environment: [String: String]) -> [String: Any]? {
        guard let conversation = AgentGrokConversation(executable, environment: environment,
                                                       timeout: checkTimeout) else { return nil }
        defer { conversation.end() }
        guard case .success(let answer) = conversation.start() else { return nil }
        return modelState(answer)
    }
}

/// What is known of Grok's plan when a rate limit ends a turn (#602).
struct AgentGrokPlanState: Equatable {
    /// Grok CLI is asked for its plan here.
    var asks = false
    /// When the last check that is done began.
    var askedAt: Date?
    /// The reset of the plan, while it is spent and nothing else pays.
    var spentUntil: Date?
}

private extension Double {
    var nonInfinite: Double? { isFinite ? self : nil }
}

/// The Agent Client Protocol on the shared bounded CLI transport.
final class AgentGrokConversation: AgentCLIConversation {
    private var lastID = 0
    init?(_ executable: URL, environment: [String: String], timeout: TimeInterval) {
        super.init(executable, arguments: ["agent", "stdio"], environment: environment, timeout: timeout)
    }

    /// Introduces the app, as every conversation must begin, and returns what
    /// Grok says of itself.
    func start() -> Result<[String: Any], AgentGrokServer.Failure> {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let capabilities: [String: Any] = ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false]
        return ask("initialize", ["protocolVersion": 1, "clientCapabilities": capabilities,
                                  "clientInfo": ["name": "openbar", "title": "Openbar", "version": version]])
    }

    func ask(_ method: String, _ params: [String: Any] = [:]) -> Result<[String: Any], AgentGrokServer.Failure> {
        lastID += 1
        let id = lastID
        guard send(["jsonrpc": "2.0", "id": id, "method": method, "params": params]) else { return .failure(.unreachable) }
        while let message = next() {
            // Notifications and the server's own requests are not the answer.
            guard message["method"] == nil, (message["id"] as? NSNumber)?.intValue == id else { continue }
            if let result = message["result"] as? [String: Any] { return .success(result) }
            return .failure(AgentGrokServer.failure(message["error"]))
        }
        return .failure(.unreachable)
    }
}
