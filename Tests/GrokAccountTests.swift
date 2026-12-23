// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation
import Security

/// Grok's money (#602): the credit and pay as you go of its plan, an xAI API
/// team's balance and spending limit, and the AI page's cards that tell them,
/// with the same answers as grok_plan.rs and xai_team.rs; and Grok's turns on
/// that page, followed from the sessions its hooks tell of.
enum GrokAccountTests {
    typealias Team = AgentXAITeam
    typealias Server = AgentGrokServer

    // 22 December 2026.
    static let now = Date(timeIntervalSince1970: 1_797_926_400)
    static let teamID = "65c1e471-205f-4566-9c5a-07198badf4ce"

    static func json(_ text: String) -> Any? {
        try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)
    }

    static func run(_ suite: TestSuite) {
        suite.run("grok money: credit and pay as you go of the plan") { plan(suite) }
        suite.run("grok money: a team's credit and month") { readings(suite) }
        suite.run("grok money: the key's team and what goes wrong") { checks(suite) }
        suite.run("grok money: limits and balances together") { together(suite) }
        suite.run("grok money: the cards") { cards(suite) }
        suite.run("grok turns: live and finished") { turns(suite) }
    }

    // MARK: The plan

    static func read(_ text: String) -> Result<Server.Reading, Server.Failure> {
        Server.reading(json(text) as? [String: Any] ?? [:], observed: now)
    }

    static func windows(_ text: String) -> [AgentLimitWindow] { (try? read(text).get())?.windows ?? [] }

    static func plan(_ suite: TestSuite) {
        let reading = try? read(#"""
        {"config":{"creditUsagePercent":100,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-12-28T00:00:00Z"},
        "prepaidBalance":{"val":-1234},"onDemandCap":{"val":5000},"onDemandUsed":{"val":355}},"on_demand_enabled":true}
        """#).get()
        suite.expect(reading?.credit == 12.34 && reading?.windows.count == 2, "credit and a second window come along")
        let spent = reading?.windows.last
        suite.expect(spent?.id == Server.payAsYouGo && spent?.kind == .other && spent?.spend == AgentSpend(used: 3.55, limit: 50),
                     "what was spent past the allowance, of its limit: \(String(describing: spent))")
        suite.expectClose(spent?.usedPercent ?? 0, 7.1, "as a share")
        suite.expect(spent?.resetsAt == reading?.windows.first?.resetsAt, "it renews with the allowance")
        let unused = windows(#"{"config":{"onDemandCap":{"val":5000},"onDemandUsed":{}}}"#)
        suite.expect(unused.count == 1 && unused.first?.spend?.used == 0, "Grok leaves out a zero")
        for off in [#"{"config":{"creditUsagePercent":5,"onDemandCap":{"val":5000}},"on_demand_enabled":false}"#,
                    #"{"config":{"creditUsagePercent":5,"onDemandUsed":{"val":355}}}"#] {
            suite.expect(windows(off).count == 1, "off, or without a limit, there is nothing to measure: \(off)")
        }
        let older = windows(#"{"config":{"monthlyLimit":{"val":2000},"used":{"val":2600},"onDemandCap":{"val":1000}}}"#)
        suite.expect(older.last?.spend?.used == 6, "an older answer tells it as use past the plan's limit")
        let credit = try? read(#"{"config":{"prepaidBalance":{"val":500}}}"#).get()
        suite.expect(credit?.credit == 5 && credit?.windows.isEmpty == true, "credit alone is a reading")
        suite.expect(read(#"{"config":{"prepaidBalance":{},"onDemandCap":{},"onDemandUsed":{}}}"#) == .failure(.noPlan),
                     "zeros alone are no plan")
    }

    // MARK: The team

    static func invoice(used: String, invoiced: String, limit: String, month: Int = 12) -> Any? {
        json("""
        {"coreInvoice":{"lines":[],"amountBeforeVat":"\(invoiced)","vatCost":"0","amountAfterVat":"\(invoiced)",
        "prepaidCredits":{"val":"-4500"},"prepaidCreditsUsed":\(used)},"effectiveSpendingLimit":"\(limit)",
        "billingCycle":{"year":2026,"month":\(month)}}
        """)
    }

    static func readings(_ suite: TestSuite) {
        let balance = json(#"{"changes":[],"total":{"val":"-4500"}}"#)
        func read(_ invoice: Any?, balance: Any?) -> Team.Reading? {
            try? Team.reading(balance: balance, invoice: invoice, now: now).get()
        }
        let left = read(invoice(used: #"{"val":"-1216"}"#, invoiced: "0", limit: "20000"), balance: balance)
        suite.expect(left?.credit == 32.84 && left?.creditIsPosted == false && left?.observedAt == now,
                     "the balance less what this month took")
        let none = read(invoice(used: "null", invoiced: "0", limit: "0"), balance: balance)
        suite.expect(none?.credit == 45 && none?.creditIsPosted == false && none?.spending == nil,
                     "nothing taken yet, and no limit to measure")
        let posted = read(nil, balance: balance)
        suite.expect(posted?.credit == 45 && posted?.creditIsPosted == true, "without the invoice it says it is what was posted")
        suite.expect(read(invoice(used: #"{"val":"-5000"}"#, invoiced: "500", limit: "20000"), balance: balance)?.credit == 0,
                     "more taken than posted is no debt")

        let empty = json(#"{"total":{"val":"0"}}"#)
        let month = read(invoice(used: #"{"val":"0"}"#, invoiced: "4210", limit: "20000"), balance: empty)?.spending
        suite.expect(month?.id == Team.spending && month?.spend == AgentSpend(used: 42.1, limit: 200) && month?.resetsAt == nil
                     && month?.estimatedResetsAt == Date(timeIntervalSince1970: 1_798_761_600),
                     "the month's invoice of the limit, until about the month's end: \(String(describing: month))")
        suite.expectClose(month?.usedPercent ?? 0, 21.05, "as a share")
        let taxed = read(json(#"{"coreInvoice":{"amountBeforeVat":"1000","vatCost":"230","amountAfterVat":"1230"},"effectiveSpendingLimit":"2000"}"#),
                         balance: empty)?.spending
        suite.expect(taxed?.spend?.used == 10 && taxed?.estimatedResetsAt == nil, "tax takes nothing of the limit")
        let gone = read(invoice(used: #"{"val":"0"}"#, invoiced: "1", limit: "2", month: 11), balance: empty)?.spending
        suite.expect(gone != nil && gone?.estimatedResetsAt == nil, "a month gone by does not renew in the past")

        for odd in ["{}", #"{"total":{}}"#, #"{"total":{"val":"soon"}}"#, #"{"total":{"val":null}}"#, #"{"total":{"val":true}}"#, "null"] {
            suite.expect(Team.reading(balance: json(odd), invoice: nil, now: now) == .failure(.refused),
                         "a balance that can't be read is never $0: \(odd)")
        }
        suite.expect(read(nil, balance: json(#"{"total":{"val":-250}}"#))?.credit == 2.5, "a number does as well as text")
    }

    static func checks(_ suite: TestSuite) {
        suite.expect(Team.team(["scope": "SCOPE_TEAM", "scopeId": teamID, "teamId": "old"]) == .success(teamID)
                     && Team.team(["teamId": teamID]) == .success(teamID), "a key names its team")
        suite.expect(Team.team(["scope": "SCOPE_ORGANIZATION", "scopeId": "org"]) == .failure(.organization),
                     "an organization's key has none")
        for odd in ["", " ", "../../auth", "a/b", "a?b", "ą"] {
            suite.expect(Team.team(["scopeId": odd]) == .failure(.refused), "an id that would change the path is refused: \(odd)")
        }

        var asked: [String] = []
        let answers: Team.Get = { path in
            asked.append(path)
            if path.hasSuffix("/validation") { return (200, ["scope": "SCOPE_TEAM", "scopeId": teamID]) }
            if path.hasSuffix("/prepaid/balance") { return (200, json(#"{"total":{"val":"-1000"}}"#)) }
            return (200, invoice(used: #"{"val":"-100"}"#, invoiced: "0", limit: "5000"))
        }
        let reading = try? Team.check(answers, now: { now }).get()
        suite.expect(reading?.credit == 9 && reading?.spending != nil, "the team, its balance, then its invoice")
        suite.expect(asked == ["/auth/management-keys/validation", "/v1/billing/teams/\(teamID)/prepaid/balance",
                               "/v1/billing/teams/\(teamID)/postpaid/invoice/preview"], "asked in turn: \(asked)")

        func with(_ validation: Int, _ balance: Int, _ preview: Int?) -> Result<Team.Reading, Team.Failure> {
            let get: Team.Get = { path in
                if path.hasPrefix("/auth/") { return (validation, ["scopeId": teamID]) }
                if path.hasSuffix("/balance") {
                    suite.expect(validation == 200, "nothing asked past a refused key")
                    return (balance, json(#"{"total":{"val":"-1000"}}"#))
                }
                suite.expect(balance == 200, "nothing asked past a refused balance")
                guard let preview else { return nil }
                return (preview, [String: Any]())
            }
            return Team.check(get, now: { now })
        }
        suite.expect(with(401, 200, 200) == .failure(.invalidKey) && with(503, 200, 200) == .failure(.refused)
                     && with(200, 403, 200) == .failure(.notAllowed) && with(200, 429, 200) == .failure(.refused),
                     "a refusal says what the person can do")
        let posted = try? with(200, 200, 403).get()
        suite.expect(posted?.credit == 10 && posted?.creditIsPosted == true, "an invoice the key may not see leaves the posted balance")
        suite.expect(with(200, 200, 500) == .failure(.refused) && with(200, 200, nil) == .failure(.unreachable),
                     "one that did not come would overstate it")
        let silent: Team.Get = { _ in nil }
        suite.expect(Team.check(silent, now: { now }) == .failure(.unreachable), "no answer at all")

        suite.expect(Team.cleanKey("  xai-token-abc123\n") == "xai-token-abc123"
                     && ["", "   ", "two words", "line\nbreak", "klucz-ą", String(repeating: "x", count: Team.keyMaximum + 1)]
                        .allSatisfy { Team.cleanKey($0) == nil }, "only what can be a key is taken for one")
        suite.expect(Team.key(.found(" k1\n")) == .success("k1") && Team.key(.missing) == .failure(.noKey)
                     && Team.key(.locked) == .failure(.locked), "a locked keychain is not one without the key")
        suite.expect(KeychainSecret.answer(errSecSuccess, Data("k".utf8)) == .found("k")
                     && KeychainSecret.answer(errSecItemNotFound, nil) == .missing
                     && [errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled].allSatisfy {
                         KeychainSecret.answer($0, nil) == .locked
                     }, "nor is one the person did not open")
        suite.expect(Team.Failure.locked.passing && Team.interval(after: .locked, repeated: 9, pageVisible: false) == 300,
                     "it is looked at again soon, and takes no reading along")
        suite.expect(Team.interval(after: nil, pageVisible: true) == 300 && Team.interval(after: nil, pageVisible: false) == 1800
                     && Team.interval(after: .unreachable, repeated: 1, pageVisible: true) == 300
                     && Team.interval(after: .refused, repeated: 9, pageVisible: true) == 1800
                     && Team.interval(after: .invalidKey, pageVisible: true) == 43_200, "checks are rare, and rarer after failures")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchAgentsGrokTeam] as? Bool == false
                     && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchAgentsGrokTeam),
                     "that a key was added stays on this Mac")
    }

    // MARK: Together

    static func share(_ id: String, _ percent: Double, resets: TimeInterval? = 86_400,
                      kind: AgentLimitWindow.Kind = .weekly) -> AgentLimitWindow {
        AgentLimitWindow(id: id, kind: kind, minutes: 10_080, scope: nil, usedPercent: percent,
                         resetsAt: resets.map { now.addingTimeInterval($0) })
    }

    static func money(_ id: String, _ used: Double, of limit: Double) -> AgentLimitWindow {
        AgentLimitWindow.spending(id: id, used: used, limit: limit, resetsAt: nil)!
    }

    static func limits(_ windows: [AgentLimitWindow]) -> AgentLimits {
        AgentLimits(provider: .grok, windows: windows, observedAt: now, source: .account)
    }

    static func reading(_ windows: [AgentLimitWindow], credit: Double? = nil) -> Server.Reading {
        Server.Reading(windows: windows, credit: credit, plan: nil, observedAt: now)
    }

    static func together(_ suite: TestSuite) {
        let plan = Server.Reading(windows: [share("grok.weekly", 61), money(Server.payAsYouGo, 3.55, of: 50)], credit: 12.34,
                                  plan: "SuperGrok", observedAt: now.addingTimeInterval(-60))
        let team = Team.Reading(credit: 32.84, creditIsPosted: true, spending: money(Team.spending, 42.1, of: 200), observedAt: now)
        let both = Server.limits(plan: plan, team: team, now: now)
        suite.expect(both?.windows.map(\.id) == ["grok.weekly", Server.payAsYouGo, Team.spending]
                     && both?.observedAt == plan.observedAt && both?.source == .account, "the plan's windows, then the team's")
        let later = Server.Reading(windows: plan.windows, plan: nil, observedAt: now.addingTimeInterval(60))
        suite.expect(Server.limits(plan: later, team: team, now: now)?.observedAt == later.observedAt, "as old as the plan's reading, which comes oftener")
        suite.expect(Server.limits(plan: nil, team: team, now: now)?.windows.map(\.id) == [Team.spending]
                     && Server.limits(plan: nil, team: nil, now: now) == nil, "either stands alone")
        let balances = Server.balances(plan: plan, team: team)
        suite.expect(balances.map(\.id) == [AgentBalance.plan, AgentBalance.team] && balances.map(\.estimated) == [false, true]
                     && Server.balances(plan: nil, team: nil).isEmpty, "the plan's credit first, and a posted one is an estimate")
        // What the last run saved stays until each source answers.
        let saved = AgentLimits(provider: .grok, windows: [share("grok.weekly", 90), money(Server.payAsYouGo, 1, of: 50), money(Team.spending, 85, of: 100)],
                                observedAt: now.addingTimeInterval(-3600), source: .account)
        let first = Server.limits(plan: plan, team: nil, saved: saved, teamAnswered: false, now: now)
        suite.expect(first?.windows.map(\.usedPercent) == [61, 7.1, 85] && first?.observedAt == plan.observedAt,
                     "the plan answers, the team's saved limit stays: \(String(describing: first))")
        let second = Server.limits(plan: nil, team: team, saved: saved, planAnswered: false, now: now)
        suite.expect(second?.windows.map(\.usedPercent) == [90, 2, 21.05] && second?.observedAt == saved.observedAt,
                     "and the other way round")
        suite.expect(Server.limits(plan: nil, team: nil, saved: saved, planAnswered: false, teamAnswered: false, now: now)?.windows == saved.windows
                     && Server.limits(plan: nil, team: nil, saved: saved, now: now) == nil, "all of it before, nothing after")
        let old = Server.Reading(windows: [share("grok.weekly", 61, resets: -1)], plan: nil, observedAt: now)
        suite.expect(Server.stands(plan, at: now.addingTimeInterval(86_000)) && !Server.stands(old, at: now),
                     "a reading stands until its windows renew, its credit for a day")

        for (windows, why) in [([share("a", 80)], "not spent"), ([share("a", 100, resets: -5)], "renewed"),
                               ([share("a", 100, resets: nil)], "no reset known"), ([money(Server.payAsYouGo, 50, of: 50)], "money")] {
            suite.expect(Server.spentUntil(reading(windows), now: now) == nil, "nothing to wait for: \(why)")
        }
        suite.expect(Server.spentUntil(nil, now: now) == nil, "nothing read, nothing to wait for")
        let spentPlan = [share("a", 99.6, resets: 100), share("b", 100, resets: 500)]
        suite.expect(Server.spentUntil(reading(spentPlan), now: now) == now.addingTimeInterval(500), "the latest reset of the spent ones")
        suite.expect(Server.spentUntil(reading(spentPlan, credit: 12.5), now: now) == nil
                     && Server.spentUntil(reading(spentPlan + [money(Server.payAsYouGo, 3.55, of: 50)]), now: now) == nil,
                     "Grok goes on with credit, or as pay as you go up to its limit")
        suite.expect(Server.spentUntil(reading(spentPlan + [money(Server.payAsYouGo, 50, of: 50)], credit: 0), now: now)
                     == now.addingTimeInterval(500), "with both used up, the plan is waited for")

        let past = AgentLimitWindow.spending(id: "x", used: 5, limit: 50, resetsAt: now.addingTimeInterval(-1))!
        let renewed = AgentLimitSupport.current(past, at: now)
        suite.expect(renewed.spend == AgentSpend(used: 0, limit: 50) && renewed.usedPercent == 0, "a renewed limit in money starts over")

        // Raising a limit in money makes its share fall, and renews nothing.
        let before = money(Team.spending, 90, of: 100)
        suite.expect(!AgentLimitSupport.renewed(before, to: money(Team.spending, 90, of: 200), observedAt: now)
                     && AgentLimitSupport.renewed(before, to: money(Team.spending, 2, of: 100), observedAt: now)
                     && AgentLimitSupport.renewed(share("a", 90), to: share("a", 10), observedAt: now), "fewer dollars used do")

        // A limit in money never stands for the plan.
        let spent = money(Team.spending, 90, of: 100)
        suite.expect(AgentLimitSupport.binding(limits([share("grok.weekly", 20), spent]), now: now)?.id == "grok.weekly"
                     && AgentLimitSupport.binding(limits([spent]), now: now)?.id == Team.spending,
                     "it is the closest to running out only with no share of a plan")
        var snapshot = AgentUsageSnapshot()
        snapshot.limits[.grok] = limits([share("grok.weekly", 20), spent])
        suite.expect(NotchAgentSupport.restingLimit(snapshot, focus: .mostUsed, now: now)?.window.id == "grok.weekly"
                     && NotchSessionLimitsSupport.stripLimit(snapshot, agents: [.grok], focus: .mostUsed, threshold: 80, now: now) == nil,
                     "so neither the resting island nor the Sessions strip takes it")
    }

    // MARK: Cards

    static func cards(_ suite: TestSuite) {
        typealias S = NotchAgentSupport
        func ids(_ windows: [AgentLimitWindow]) -> [String] { S.cardWindows(limits(windows), now: now).map(\.id) }
        let session = share("claude.session", 10, resets: 3600, kind: .session)
        suite.expect(ids([session, share("w1", 20), share("w2", 40)]) == ["claude.session", "w2"], "the session and the fullest longer window")
        suite.expect(ids([share("grok.weekly", 61), money(Server.payAsYouGo, 1, of: 50), money(Team.spending, 100, of: 200)])
                     == ["grok.weekly", Team.spending], "Grok's allowance, then the fullest limit in money")
        suite.expect(ids([session, share("w1", 20), money("m", 9, of: 10)]) == ["claude.session", "w1"], "two rows fit")
        suite.expect(ids([money("m", 9, of: 10)]) == ["m"] && S.cardWindows(nil, now: now).isEmpty, "money alone, or nothing")

        // The limit in the ring, the one the closed island shows, always has a row (#619).
        func opus(_ used: Double) -> AgentLimitWindow {
            AgentLimitWindow(id: "opus", kind: .weekly, minutes: 10_080, scope: "Opus", usedPercent: used,
                             resetsAt: now.addingTimeInterval(5000))
        }
        func week(_ used: Double, resets: TimeInterval = 9000) -> AgentLimitWindow {
            AgentLimitWindow(id: "week", kind: .weekly, minutes: 10_080, scope: nil, usedPercent: used,
                             resetsAt: now.addingTimeInterval(resets))
        }
        let spent = share("claude.session", 96, resets: 3600, kind: .session)
        let ring: [([AgentLimitWindow], NotchAgentLimitFocus, String, String)] = [
            ([session, week(96)], .mostUsed, "week", "week"),
            ([spent, week(10)], .mostUsed, "claude.session", "week"),
            ([session, week(10)], .mostUsed, "week", "week"),
            ([session, week(30), opus(90)], .mostUsed, "opus", "opus"),
            ([session, week(60), opus(60)], .mostUsed, "week", "week"),
            ([session, week(96, resets: -1)], .mostUsed, "claude.session", "week"),
            ([session, week(96)], .session, "claude.session", "week"),
            ([session, week(30), opus(90)], .weekly, "week", "week"),
        ]
        for (index, (windows, focus, headline, longer)) in ring.enumerated() {
            let reading = limits(windows)
            suite.expect(S.focusedLimit(reading, focus: focus, now: now)?.id == headline
                         && S.cardWindows(reading, focus: focus, now: now).map(\.id) == ["claude.session", longer],
                         "the ring's limit has its row, case \(index)")
            // The closed island gives the ring's limit too: at rest, and beside a working agent as left or used.
            var snapshot = AgentUsageSnapshot()
            snapshot.limits = [reading.provider: reading]
            snapshot.live = [AgentLiveSession(id: "live", provider: reading.provider, started: now, lastActivity: now, model: "",
                                              project: "", tokens: AgentTokens(), cost: 0)]
            let shown = S.focusedLimit(reading, focus: focus, now: now)
            func strip(_ display: NotchAgentLimitDisplay) -> String {
                S.stripReading(snapshot, readout: .limit, display: display, focus: focus, now: now)
            }
            suite.expect(S.restingLimit(snapshot, focus: focus, now: now)?.window.id == headline
                         && strip(.remaining) == shown.map { AgentFormat.percent($0.remainingFraction) }
                         && strip(.used) == shown.map { AgentFormat.percent($0.usedFraction) },
                         "the closed island agrees with the ring, case \(index)")
        }

        suite.expect(S.moneyName(money(Server.payAsYouGo, 1, of: 2), language: .enUS) == "Pay as you go"
                     && S.moneyName(money(Team.spending, 1, of: 2), language: .enUS) == "API spending limit"
                     && S.moneyName(share("grok.weekly", 1), language: .enUS) == nil, "a limit in money says what it is for")
        let written = [(3.55, 50.0), (41.2, 100), (99.99, 100), (142.7, 1500), (0, 5)].map {
            S.spendText(AgentSpend(used: $0.0, limit: $0.1), locale: Locale(identifier: "en_US"))
        }
        suite.expect(written == ["$3.55 / $50", "$41 / $100", "$99 / $100", "$142 / $1,500", "$0.00 / $5.00"],
                     "and how much of it was spent, in short and never rounded up: \(written)")
        let failures: [Server.Failure] = [.missing, .needsSignIn, .noPlan, .outdated, .refused, .unreachable]
        suite.expect(failures.allSatisfy { !S.grokFailure($0, language: .enUS).isEmpty }, "every failure has words")

        var snapshot = AgentUsageSnapshot()
        snapshot.balances = [AgentBalance(id: AgentBalance.plan, provider: .grok, amount: 12.34, estimated: false),
                             AgentBalance(id: AgentBalance.team, provider: .grok, amount: 32.84, estimated: true)]
        suite.expect(S.shownBalances(snapshot, providers: [.claude, .grok]).count == 2
                     && S.shownBalances(snapshot, providers: [.claude]).isEmpty, "Grok's credit leaves with Grok")
        let told = S.tiles(cards: [.spend], providers: [.grok], balances: 2).map { S.height(of: $0) }
        let plain = S.tiles(cards: [.spend], providers: [.grok]).map { S.height(of: $0) }
        suite.expect(told == [S.cardHeight + 2 * S.balanceHeight] && plain == [S.cardHeight], "each balance adds a line to the Spend card")
        var status = AgentGrokStatus()
        status.failure = .missing
        suite.expect(S.limitsProviders(snapshot, providers: [.claude, .grok, .copilot], grok: status) == [.claude, .grok],
                     "without a team Grok's card says the CLI is missing")
        status.team.added = true
        suite.expect(S.limitsProviders(snapshot, providers: [.claude, .grok], grok: status) == [.claude],
                     "a team alone, with no limit, has no limits card")
        snapshot.limits[.grok] = limits([money(Team.spending, 1, of: 2)])
        suite.expect(S.limitsProviders(snapshot, providers: [.claude, .grok], grok: status) == [.claude, .grok],
                     "until it has a limit")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func reset(_ days: Double, short: Bool = false) -> String {
            S.resetTime(now.addingTimeInterval(days * 86_400 + 3600), now: now, short: short, locale: Locale(identifier: "en_GB"),
                        calendar: calendar)
        }
        let (today, week, date, later) = (reset(0), reset(6), reset(7), reset(20, short: true))
        suite.expect(today.contains(":00") && week.contains("Mon") && week.contains(":00") && !date.contains(":00")
                     && date.contains("29") && later.contains("11"), "a reset a week off or more tells its date: \(today), \(week), \(date), \(later)")
        let names = ["grok-4.6", "grok-code-fast", "grok-4-0709", "grok-4-latest"].map(AgentPricing.displayName)
        suite.expect(names == ["Grok 4.6", "Grok Code Fast", "Grok 4", "Grok 4"], "Grok's models read as people say them: \(names)")
    }

    // MARK: Turns

    static func session(_ id: String, _ phase: ClaudeSessionPhase, started: TimeInterval?, ended: TimeInterval? = nil,
                        completed: Bool = false, provider: ClaudeSessionProvider = .grok) -> ClaudeSession {
        var session = ClaudeSession(id: id, pid: 1, cwd: "/w/shop", project: "shop", name: "shop", host: .unknown, phase: phase,
                                    phaseSince: now, turnStarted: started.map { now.addingTimeInterval($0) },
                                    timeline: [], subagents: [], tokens: AgentTokens(), cost: 0, hooked: true, provider: provider)
        session.turnEndedAt = ended.map { now.addingTimeInterval($0) }
        session.turnCompleted = completed
        return session
    }

    static func turns(_ suite: TestSuite) {
        var turns = AgentGrokTurns()
        suite.expect(turns.follow([session("grok:a", .finished, started: -60, ended: -30, completed: true)]).isEmpty && turns.live.isEmpty,
                     "a turn that ended before it was first heard of says nothing")
        _ = turns.follow([session("grok:a", .generating, started: 0), session("claude:b", .generating, started: 0, provider: .claude)])
        suite.expect(turns.live.map(\.id) == ["grok:a"] && turns.live.first?.provider == .grok && turns.live.first?.project == "shop"
                     && turns.live.first?.started == now, "only Grok's turn shows as live")
        suite.expect(turns.follow([session("grok:a", .waitingPermission, started: 0)]).isEmpty && turns.live.count == 1,
                     "one that waits is still under way")
        var snapshot = AgentUsageSnapshot()
        snapshot.live = turns.live
        func reading(_ readout: NotchAgentReadout) -> String {
            NotchAgentSupport.stripReading(snapshot, readout: readout, display: .remaining, now: now.addingTimeInterval(754))
        }
        suite.expect([.elapsed, .tokens, .cost, .limit].map(reading) == Array(repeating: "12:34", count: 4),
                     "Grok tells what a turn used once it ended, so the strip shows its time")
        let done = turns.follow([session("grok:a", .finished, started: 0, ended: 30, completed: true)])
        guard case .finished(let provider, let duration, let cost, let tokens, let project)? = done.first else {
            return suite.expect(false, "a turn that ends is told: \(done)")
        }
        suite.expect(done.count == 1 && provider == .grok && duration == 30 && cost == 0 && tokens == 0 && project == "shop"
                     && turns.live.isEmpty, "with how long it took, once")
        suite.expect(turns.follow([session("grok:a", .finished, started: 0, ended: 30, completed: true)]).isEmpty, "and not again")
        _ = turns.follow([session("grok:a", .generating, started: 40), session("grok:c", .generating, started: 40)])
        suite.expect(turns.follow([session("grok:a", .idle, started: 40, ended: 50)]).isEmpty && turns.live.isEmpty,
                     "a failed turn, and a session that left, end without a word")
    }
}
