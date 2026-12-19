// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads what `grok usage <session-id>` prints, as handed over whole by
/// `AgentGrokReader`: one record for each turn the session lists.
///
/// The mapping follows the shape the Grok CLI writes (`SessionUsageFile` in
/// xai-org/grok-build, `xai-grok-shell/src/session/usage_file.rs`), checked
/// against real output of Grok CLI 1.0.112:
/// - `inputTokens` counts everything the model read, cache reads and writes
///   included, so `input` is what is left of it, and never negative.
/// - `outputTokens` already contains `reasoningTokens`.
/// - `costUsdTicks` is the cost in ten-billionths of a dollar. It is left out
///   when no call reported one, and `costIsPartial` or `usageIsIncomplete`
///   say that some did not. A cost like that is unreported, never zero, and
///   its tokens still count.
struct GrokReader: AgentHarnessReader {
    var provider: AgentProvider { .grok }

    /// Ticks in one US dollar.
    static let ticksPerDollar = 10_000_000_000.0

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let json = AgentLogParser.object(line), let turns = json["turns"] as? [[String: Any]] else { return [] }
        let session = (json["sessionId"] as? String).map(AgentLogParser.native) ?? state.session
        if !session.isEmpty { state.session = session }
        let sessionModel = ((json["session"] as? [String: Any])?["primaryModelId"] as? String) ?? ""
        var entries: [AgentLogEntry] = []
        for turn in turns {
            guard let entry = usage(turn, session: session, sessionModel: sessionModel, project: state.project, now: now)
            else { continue }
            entries.append(entry)
        }
        return entries
    }

    /// The tokens one usage object holds, in OpenBar's terms.
    static func tokens(_ usage: [String: Any]) -> AgentTokens {
        let cacheRead = AgentLogParser.int(usage["cachedReadTokens"])
        let cacheWrite = AgentLogParser.int(usage["cacheCreationTokens"])
        return AgentTokens(input: max(0, AgentLogParser.int(usage["inputTokens"]) - cacheRead - cacheWrite),
                           cacheWrite: cacheWrite, cacheRead: cacheRead,
                           output: AgentLogParser.int(usage["outputTokens"]),
                           reasoning: AgentLogParser.int(usage["reasoningTokens"]))
    }

    /// The cost in US dollars when Grok reported all of it; nil when it did
    /// not, or only part of it.
    static func reportedCost(_ usage: [String: Any]) -> Double? {
        var parts = [usage]
        parts.append(contentsOf: (usage["modelUsage"] as? [String: Any] ?? [:]).values.compactMap { $0 as? [String: Any] })
        for part in parts where flag(part["costIsPartial"]) || flag(part["usageIsIncomplete"]) { return nil }
        guard let ticks = (usage["costUsdTicks"] as? NSNumber)?.doubleValue, ticks.isFinite, ticks > 0 else { return nil }
        return ticks / ticksPerDollar
    }

    private static func flag(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? false
    }

    private func usage(_ turn: [String: Any], session: String, sessionModel: String,
                       project: String, now: Date) -> AgentLogEntry? {
        let tokens = Self.tokens(turn)
        let reported = Self.reportedCost(turn)
        guard tokens.total > 0 || reported != nil else { return nil }
        let number = AgentLogParser.int(turn["turnNumber"])
        let date = AgentLogParser.timestamp(turn["endedAt"]) ?? now
        let model = AgentLogParser.native((turn["primaryModelId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (turn["modelUsage"] as? [String: Any])?.keys.sorted().first ?? sessionModel)
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: model)
        // Only a cost Grok reported counts: a turn without a complete one stays
        // unreported, whatever the price list knows about the model.
        let record = AgentUsageRecord(provider: .grok, date: date, model: model, project: project, session: session,
                                      requests: max(1, AgentLogParser.int(turn["modelCalls"])), tokens: tokens,
                                      cost: reported, savings: priced.savings,
                                      reportedCost: reported != nil)
        return .usage(key: "grok:\(session):\(number)", record: record, billable: billable)
    }
}
