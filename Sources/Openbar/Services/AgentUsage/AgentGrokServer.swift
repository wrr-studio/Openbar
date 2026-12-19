// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Grok's plan limit, asked of Grok CLI's own agent server (grok_plan.rs on
/// Windows and Linux). `grok agent stdio` speaks the Agent Client Protocol
/// over stdio, and its `x.ai/billing` method is what Grok's own `/usage`
/// shows: the share of the plan's weekly or monthly allowance used and when
/// that period ends (`xai-grok-shell/src/extensions/billing.rs` and
/// `credit_balance_from_config` in `xai-grok-pager` in xai-org/grok-build).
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
        let limits: AgentLimits
        /// The plan's name, as Grok shows it ("SuperGrok").
        let plan: String?
    }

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

    /// The allowance in an `x.ai/billing` answer, read as Grok reads it: the
    /// newer `creditUsagePercent` and `currentPeriod` first, then the older
    /// `used` of `monthlyLimit` and `billingPeriodEnd`. Grok leaves out a
    /// field that is zero, so an allowance with nothing used yet has no percent.
    static func limits(_ answer: [String: Any], observed: Date) -> AgentLimits? {
        guard let config = answer["config"] as? [String: Any] else { return nil }
        func cents(_ key: String) -> Double {
            abs(((config[key] as? [String: Any])?["val"] as? NSNumber)?.doubleValue ?? 0)
        }
        let period = config["currentPeriod"] as? [String: Any]
        let end = AgentLogParser.timestamp(period?["end"]) ?? AgentLogParser.timestamp(config["billingPeriodEnd"])
        let start = AgentLogParser.timestamp(period?["start"]) ?? AgentLogParser.timestamp(config["billingPeriodStart"])
        let limit = cents("monthlyLimit")
        let percent = (config["creditUsagePercent"] as? NSNumber)?.doubleValue.nonInfinite
        guard percent != nil || limit > 0 || period != nil || end != nil else { return nil }
        let used = percent ?? (limit > 0 ? cents("used") / limit * 100 : 0)
        let named = period?["type"] as? String ?? ""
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
        let window = AgentLimitWindow(id: shape.id, kind: shape.kind, minutes: shape.minutes, scope: nil,
                                      usedPercent: min(100, max(0, used)), resetsAt: end)
        return AgentLimits(provider: .grok, windows: [window], observedAt: observed, source: .account)
    }

    /// The plan's name Grok shows beside the allowance.
    static func plan(_ answer: [String: Any]) -> String? {
        let name = (answer["subscription_tier"] as? String ?? answer["subscriptionTier"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name?.isEmpty == false ? name : nil
    }

    static func reading(_ answer: [String: Any], observed: Date) -> Result<Reading, Failure> {
        guard let limits = limits(answer, observed: observed) else { return .failure(.noPlan) }
        return .success(Reading(limits: limits, plan: plan(answer)))
    }

    /// `initialize`, then `x.ai/billing`, in one short conversation.
    static func check(_ executable: URL, environment: [String: String],
                      now: @escaping () -> Date = Date.init) -> Result<Reading, Failure> {
        guard let conversation = AgentGrokConversation(executable, environment: environment,
                                                       timeout: checkTimeout) else { return .failure(.unreachable) }
        defer { conversation.end() }
        return conversation.start()
            .flatMap { _ in conversation.ask(billing) }
            .flatMap { reading($0, observed: now()) }
    }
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

    /// Introduces the app, as every conversation must begin.
    func start() -> Result<Void, AgentGrokServer.Failure> {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let capabilities: [String: Any] = ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false]
        return ask("initialize", ["protocolVersion": 1, "clientCapabilities": capabilities,
                                  "clientInfo": ["name": "openbar", "title": "Openbar", "version": version]])
            .map { _ in () }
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
