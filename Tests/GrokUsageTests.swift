// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What `grok usage <session-id>` prints, read into usage records: the
/// token mapping, a cost that is reported or not, and when the CLI is asked.
/// The fixtures in `Fixtures/grok-usage` are real output of Grok CLI 1.0.112
/// unless named `synthetic-`; their README says where the shapes come from.
enum GrokUsageTests {
    static func run(_ suite: TestSuite) {
        mapping(suite)
        unreportedCosts(suite)
        laterRead(suite)
        storing(suite)
        askingTheCLI(suite)
        discovery(suite)
        planLimit(suite)
        sessionTotal(suite)
    }

    private static let now = Date(timeIntervalSince1970: 1_790_000_000)

    private static func fixture(_ name: String) -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/grok-usage/\(name)")
        return (try? Data(contentsOf: url)) ?? Data()
    }

    private static func json(_ name: String) -> [String: Any] {
        AgentLogParser.object(fixture(name)) ?? [:]
    }

    private static func read(_ name: String, project: String = "example") -> [AgentUsageRecord] {
        var state = AgentLogState()
        state.project = project
        return GrokReader().parse(fixture(name), state: &state, now: now).compactMap {
            if case .usage(_, let record, _) = $0 { return record }
            return nil
        }
    }

    // MARK: Mapping

    private static func mapping(_ suite: TestSuite) {
        suite.run("grok usage mapping") {
            let one = read("grok-usage-one-turn.json")
            suite.expect(one.count == 1, "a one turn session gives one record")
            guard let first = one.first else { return }
            // The headless result of the same prompt counts uncached input only.
            let headless = json("grok-headless-one-turn.json")["usage"] as? [String: Any] ?? [:]
            suite.expect(first.tokens.input == AgentLogParser.int(headless["input_tokens"])
                            && first.tokens.cacheRead == AgentLogParser.int(headless["cache_read_input_tokens"])
                            && first.tokens.cacheWrite == AgentLogParser.int(headless["cache_creation_input_tokens"]),
                         "input leaves out what the model read from the cache, as headless output counts it")
            suite.expect(first.tokens == AgentTokens(input: 16768, cacheWrite: 0, cacheRead: 1536, output: 36, reasoning: 28),
                         "tokens: input, cache read, output with its reasoning")
            suite.expect(first.tokens.total == 18340 && first.tokens.prompt == 18304,
                         "a record's total is the CLI's totalTokens, and its prompt is inputTokens")
            suite.expectClose(first.cost ?? -1, 0.03452, "the cost is ticks over ten billion")
            suite.expect(first.reportedCost && first.provider == .grok && first.model == "grok-4.7-build"
                            && first.project == "example" && first.session == "00000000-0000-7000-8000-000000000001"
                            && first.requests == 1,
                         "a cost the CLI reported is marked as reported, with the session, model and project")

            let two = read("grok-usage-two-turns.json")
            suite.expect(two.map(\.tokens.input) == [8331, 432] && two.map(\.tokens.cacheRead) == [28416, 36736],
                         "each turn is its own record, with the same input headless output reports for it")
            let cancelled = json("grok-headless-cancelled-turn.json")
            suite.expect(cancelled["stopReason"] as? String == "cancelled" && two.first?.reportedCost == true,
                         "a turn that was cancelled still counts: it was billed")
            suite.expectClose(two.reduce(0) { $0 + ($1.cost ?? 0) }, 0.05308, "the turns add up to the session's cost")
            let session = json("grok-usage-two-turns.json")["session"] as? [String: Any] ?? [:]
            suite.expect(two.reduce(0) { $0 + $1.tokens.total } == AgentLogParser.int(session["totalTokens"]),
                         "the turns add up to the session's tokens")
            suite.expect(two.first.map { abs($0.date.timeIntervalSince1970 - 1_797_361_566.304876) < 0.001 } == true,
                         "a record is dated when its turn ended")

            // The only turn listed is the one asked for.
            suite.expect(read("grok-usage-turn2-only.json").map(\.tokens.output) == [373],
                         "asking for one turn lists just that turn")

            let written = read("synthetic-grok-usage-cache-write.json")
            suite.expect(written.first?.tokens == AgentTokens(input: 5000, cacheWrite: 3000, cacheRead: 4000, output: 200, reasoning: 50),
                         "cache writes leave input too, and count as writes")

            var state = AgentLogState()
            let odd = Data(#"{"sessionId":"s","turns":[{"turnNumber":1,"inputTokens":10,"cachedReadTokens":40,"cacheCreationTokens":30,"outputTokens":5,"endedAt":"2026-12-15T20:00:00Z"}]}"#.utf8)
            let entries = GrokReader().parse(odd, state: &state, now: now)
            if case .usage(_, let record, _)? = entries.first {
                suite.expect(record.tokens.input == 0 && record.cost == nil, "input never goes below zero")
            } else {
                suite.expect(false, "a turn with more cache than input still gives a record")
            }
            suite.expect(GrokReader().parse(Data("not json".utf8), state: &state, now: now).isEmpty
                            && GrokReader().parse(Data(#"{"sessionId":"s"}"#.utf8), state: &state, now: now).isEmpty
                            && GrokReader().parse(Data(#"{"sessionId":"s","turns":[{"turnNumber":1}]}"#.utf8), state: &state, now: now).isEmpty,
                         "output that is not usage, and turns that used nothing, give nothing")
        }
    }

    // MARK: Unreported costs

    private static func unreportedCosts(_ suite: TestSuite) {
        suite.run("grok unreported costs") {
            let records = read("synthetic-grok-usage-unreported-costs.json")
            suite.expect(records.count == 5, "every turn gives a record, whatever its cost")
            suite.expect(records.map(\.reportedCost) == [true, false, false, false, false],
                         "only a cost the CLI reported completely is a reported cost")
            suite.expect(records[0].cost.map { abs($0 - 0.01) < 1e-9 } == true,
                         "a complete cost is used")
            suite.expect(records[1].cost == nil, "a partial cost is unreported, not the part that was added up")
            suite.expect(records[2].cost == nil, "a turn with no cost key is unreported")
            suite.expect(records[3].cost == nil, "a turn with incomplete usage is unreported, whatever cost it has")
            suite.expect(records[4].cost == nil, "a cost of zero is unreported, never free")
            suite.expect(records.map(\.tokens.output) == [100, 200, 300, 400, 500]
                            && records.map(\.tokens.input) == [600, 1200, 1800, 2400, 3000],
                         "the tokens of every turn count")

            // A model the price list does not know stays unpriced; none of
            // these turns adds a zero to the spend.
            let store = AgentUsageStore()
            var state = AgentLogState()
            let entries = GrokReader().parse(fixture("synthetic-grok-usage-unreported-costs.json"), state: &state, now: now)
            store.apply(entries, file: "grok", provider: .grok, tracksTurns: true, modified: now, now: now)
            suite.expect(store.records.count == 5 && store.records.filter { $0.cost == nil }.count == 4,
                         "the store keeps the four turns without a cost as unreported")
            suite.expectClose(store.records.reduce(0) { $0 + ($1.cost ?? 0) }, 0.01, "they add nothing to the total")
            store.reprice()
            suite.expect(store.records.filter { $0.cost == nil }.count == 4 && store.records.first?.reportedCost == true
                            && store.records.first?.cost.map({ abs($0 - 0.01) < 1e-9 }) == true,
                         "a new price list leaves a reported cost alone and a missing one missing")

            // A model the price list does know is not priced for a turn without
            // a reported cost: only what Grok reported is shown.
            let known = String(decoding: fixture("synthetic-grok-usage-unreported-costs.json"), as: UTF8.self)
                .replacingOccurrences(of: "grok-4.7-build", with: "gpt-5")
            var knownState = AgentLogState()
            let knownEntries = GrokReader().parse(Data(known.utf8), state: &knownState, now: now)
            let pricedElsewhere = AgentPricing.cost(AgentBillable(tokens: AgentTokens(input: 600, output: 100)), model: "gpt-5")
            suite.expect(pricedElsewhere.cost != nil, "the price list knows the model these turns now name")
            let knownStore = AgentUsageStore()
            knownStore.apply(knownEntries, file: "grok", provider: .grok, tracksTurns: true, modified: now, now: now)
            suite.expect(knownStore.records.filter { $0.cost == nil }.count == 4,
                         "a turn without a reported cost stays unreported when the list could price it")
            knownStore.reprice()
            suite.expect(knownStore.records.filter { $0.cost == nil }.count == 4,
                         "a new price list does not price it either")

            // Read again, as it is when the CLI is asked about a session again.
            store.apply(entries, file: "grok", provider: .grok, tracksTurns: true, modified: now, now: now)
            suite.expect(store.records.count == 5, "asking again counts nothing twice")
            let later = Date(timeIntervalSince1970: 1_797_422_400)
            let summary = store.snapshot(plans: [:], providers: [.grok], now: later)
            let total = summary.usage(.month).total
            suite.expect(total.unpriced == 4 && abs(total.cost - 0.01) < 1e-9 && total.tokens.output == 1500,
                         "the summary counts four unpriced turns, a cost of one cent, and every token")
        }
    }

    /// The entries for one session reading, from a changed copy of a fixture.
    private static func entries(_ name: String, changing change: (inout [String: Any]) -> Void) -> [AgentLogEntry] {
        var turn = (json(name)["turns"] as? [[String: Any]])?.first ?? [:]
        change(&turn)
        let object: [String: Any] = ["sessionId": "late", "turns": [turn]]
        var state = AgentLogState()
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return GrokReader().parse(data, state: &state, now: now)
    }

    private static func laterRead(_ suite: TestSuite) {
        suite.run("grok a later read of a turn decides its cost") {
            let store = AgentUsageStore()
            let complete = entries("grok-usage-one-turn.json") { _ in }
            store.apply(complete, file: "late", provider: .grok, tracksTurns: true, modified: now, now: now)
            suite.expect(store.records.count == 1 && store.records[0].reportedCost && store.records[0].cost != nil,
                         "a turn read with a complete cost shows it")
            let before = store.records[0].tokens.output

            // The turn grew and its cost is now only partly known: the older,
            // lower cost must not stay.
            let partial = entries("grok-usage-one-turn.json") {
                $0["costIsPartial"] = true
                $0["outputTokens"] = (($0["outputTokens"] as? Int) ?? 0) + 50
                $0["totalTokens"] = (($0["totalTokens"] as? Int) ?? 0) + 50
            }
            store.apply(partial, file: "late", provider: .grok, tracksTurns: true, modified: now, now: now)
            suite.expect(store.records.count == 1 && store.records[0].tokens.output == before + 50,
                         "the grown turn counts its new tokens once")
            suite.expect(store.records[0].cost == nil && !store.records[0].reportedCost,
                         "a partial cost read later makes the turn unreported")

            // Same tokens, cost partial: also unreported.
            let again = AgentUsageStore()
            again.apply(complete, file: "late", provider: .grok, tracksTurns: true, modified: now, now: now)
            let same = entries("grok-usage-one-turn.json") { $0["costIsPartial"] = true }
            again.apply(same, file: "late", provider: .grok, tracksTurns: true, modified: now, now: now)
            suite.expect(again.records[0].cost == nil && !again.records[0].reportedCost,
                         "so is a read with the same tokens and a partial cost")

            // And a complete cost read after a missing one is taken.
            let healed = AgentUsageStore()
            healed.apply(same, file: "late", provider: .grok, tracksTurns: true, modified: now, now: now)
            healed.apply(complete, file: "late", provider: .grok, tracksTurns: true, modified: now, now: now)
            suite.expect(healed.records[0].reportedCost && healed.records[0].cost != nil,
                         "a complete cost read later is shown")
        }
    }

    // MARK: Store and archive

    private static func storing(_ suite: TestSuite) {
        suite.run("grok records are saved with their cost") {
            let store = AgentUsageStore()
            var state = AgentLogState()
            state.project = "example"
            let entries = GrokReader().parse(fixture("grok-usage-two-turns.json"), state: &state, now: now)
            store.apply(entries, file: "session", provider: .grok, tracksTurns: true, modified: now, now: now)
            suite.expect(store.saved.records.count == 2 && store.saved.records.allSatisfy { $0.record.reportedCost },
                         "Grok's records are kept between launches, unlike OpenCode's")

            let folder = FileManager.default.temporaryDirectory
            let cursor = AgentLogCursor(path: folder.path, provider: .grok)
            var info = stat()
            _ = stat(folder.path, &info)
            cursor.identity = UInt64(info.st_ino)
            cursor.offset = 1_790_000_000_000
            let contents = AgentUsageArchive.Contents(providers: [.grok], store: store.saved, cursors: [cursor.saved])
            let decoded = AgentUsageArchive.decode(AgentUsageArchive.encode(contents, build: "test"), build: "test")
            suite.expect(decoded == contents && decoded?.store.records.allSatisfy { $0.record.reportedCost } == true,
                         "a reported cost survives saving and reading back")
            let resumed = decoded?.cursors.first.flatMap(AgentLogCursor.init(saved:))
            suite.expect(resumed?.offset == 1_790_000_000_000 && resumed?.provider == .grok,
                         "a session folder's progress resumes without bytes to compare")
            let again = AgentUsageStore(saved: decoded?.store ?? .init())
            again.reprice()
            suite.expect(again.records.count == 2 && again.records.allSatisfy { $0.reportedCost && $0.cost != nil },
                         "a resumed launch keeps the costs Grok reported")
        }
    }

    // MARK: Asking the CLI

    private static func temporaryHome() -> URL {
        let home = FileManager.default.temporaryDirectory.appending(path: "grok-usage-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private static func ok(_ output: Data) -> BoundedProcessRunner.Result {
        BoundedProcessRunner.Result(status: 0, output: output, timedOut: false)
    }

    private static func askingTheCLI(_ suite: TestSuite) {
        suite.run("grok usage is asked only when a session changed") {
            let home = temporaryHome()
            defer { try? FileManager.default.removeItem(at: home) }
            let id = "00000000-0000-7000-8000-000000000010"
            let session = home.appending(path: ".grok/sessions/%2FUsers%2Fme%2Fcode%2Fapp/\(id)", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
            let summary = session.appending(path: "summary.json")
            try? Data("{}".utf8).write(to: summary)
            let updates = session.appending(path: "updates.jsonl")
            try? Data("{}\n".utf8).write(to: updates)

            var asked: [[String]] = []
            var answer = fixture("grok-usage-two-turns.json")
            var status: Int32 = 0
            var timedOut = false
            let run: (String, [String]) -> BoundedProcessRunner.Result = { _, arguments in
                asked.append(arguments)
                return BoundedProcessRunner.Result(status: status, output: answer, timedOut: timedOut)
            }
            var lines: [Data] = []
            let cursor = AgentLogCursor(path: session.path, provider: .grok)
            func look(after seconds: TimeInterval, locate: @escaping (URL) -> String? = { _ in "/usr/bin/grok" }) {
                AgentGrokReader.readAppended(cursor, home: home, locate: locate, run: run,
                                             now: now.addingTimeInterval(seconds)) { lines.append($0) }
            }
            func touch(_ file: URL, secondsAfter: TimeInterval) {
                let date = Date().addingTimeInterval(secondsAfter)
                try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
            }
            // Pin the files' times: `now` is a made up clock.
            touch(summary, secondsAfter: -100)
            touch(updates, secondsAfter: -100)

            look(after: 0)
            suite.expect(asked == [["usage", id]] && lines.count == 1, "a session never read is asked about by its id")
            suite.expect(cursor.state.session == id && cursor.state.project == "app",
                         "the session and its project, from its folder, come with what the CLI said")
            var state = cursor.state
            let records = lines.first.map { GrokReader().parse($0, state: &state, now: now) } ?? []
            suite.expect(records.count == 2, "what is handed over is the CLI's own output")

            look(after: 60)
            suite.expect(asked.count == 1, "a session whose files did not change is not asked about again")

            touch(updates, secondsAfter: 10)
            look(after: 5)
            suite.expect(asked.count == 1 && lines.count == 1,
                         "a session written to every moment is asked about at most every ten seconds")

            look(after: 12)
            suite.expect(asked.count == 2 && lines.count == 1,
                         "an answer with the same updatedAt as the one kept is not read again")

            touch(updates, secondsAfter: 20)
            answer = Data((String(data: fixture("grok-usage-one-turn.json"), encoding: .utf8) ?? "")
                .replacingOccurrences(of: "2026-12-15T18:47:19.751855+00:00", with: "2026-12-16T09:00:00.000000+00:00").utf8)
            look(after: 90)
            suite.expect(asked.count == 3 && lines.count == 2, "a newer updatedAt is read")

            // A session the CLI knows nothing of yet.
            let fresh = AgentLogCursor(path: session.path, provider: .grok)
            status = 1
            answer = fixture("grok-usage-no-usage.stderr.txt")
            AgentGrokReader.readAppended(fresh, home: home, locate: { _ in "/usr/bin/grok" }, run: run,
                                         now: now.addingTimeInterval(200)) { lines.append($0) }
            AgentGrokReader.readAppended(fresh, home: home, locate: { _ in "/usr/bin/grok" }, run: run,
                                         now: now.addingTimeInterval(400)) { lines.append($0) }
            suite.expect(asked.count == 4 && lines.count == 2,
                         "a session with no usage yet is no error, and is asked about again only once it changes")

            // A CLI that did not answer in time is asked again.
            let slow = AgentLogCursor(path: session.path, provider: .grok)
            status = -1
            timedOut = true
            AgentGrokReader.readAppended(slow, home: home, locate: { _ in "/usr/bin/grok" }, run: run,
                                         now: now.addingTimeInterval(500)) { lines.append($0) }
            timedOut = false
            status = 0
            answer = fixture("grok-usage-two-turns.json")
            AgentGrokReader.readAppended(slow, home: home, locate: { _ in "/usr/bin/grok" }, run: run,
                                         now: now.addingTimeInterval(520)) { lines.append($0) }
            suite.expect(asked.count == 6 && lines.count == 3, "a run that timed out is tried again")

            // Grok not installed: nothing runs, nothing is said.
            let before = asked.count
            let absent = AgentLogCursor(path: session.path, provider: .grok)
            AgentGrokReader.readAppended(absent, home: home, locate: { _ in nil }, run: run,
                                         now: now.addingTimeInterval(700)) { lines.append($0) }
            suite.expect(asked.count == before && lines.count == 3, "without the grok command, Grok is skipped quietly")

            // The usual places an installer puts it, with no shell's PATH.
            let local = home.appending(path: ".local/bin", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
            let binary = local.appending(path: "grok")
            try? Data("#!/bin/sh\n".utf8).write(to: binary)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
            suite.expect(AgentGrokReader.executable(home: home, path: "") == binary.path,
                         "grok is found in ~/.local/bin without a PATH")
            let own = home.appending(path: ".grok/bin", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
            let other = own.appending(path: "grok")
            try? Data("#!/bin/sh\n".utf8).write(to: other)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: other.path)
            suite.expect(AgentGrokReader.executable(home: home, path: local.path) == other.path,
                         "xAI's own grok in ~/.grok/bin comes before another grok (the npm @vibe-kit/grok-cli)")
            try? FileManager.default.removeItem(at: binary)
            suite.expect(AgentGrokReader.executable(home: home, path: "") == other.path,
                         "grok is found in ~/.grok/bin too")
            try? FileManager.default.removeItem(at: other)
            suite.expect(AgentGrokReader.executable(home: home, path: "") == nil, "no grok, no command")

            suite.expect(AgentGrokReader.json(from: Data("warning {x}\n{\"a\":1}\n".utf8)).flatMap { String(data: $0, encoding: .utf8) } == "{x}\n{\"a\":1}",
                         "the JSON is cut from whatever surrounds it")
            suite.expect(AgentGrokReader.environment(home: home, base: ["GROK_HOME": "/x", "XAI_API_KEY": "secret"])
                            == ["HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "GROK_HOME": "/x"],
                         "the CLI gets its home and nothing of the app's environment")
            suite.expect(AgentGrokReader.environment(home: home, executable: "/Users/me/.grok/bin/grok", base: [:])["PATH"]
                            == "/Users/me/.grok/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                         "the folder grok is in comes first on its PATH")
            let echo = BoundedProcessRunner.run("/bin/sh", ["-c", "echo '{oops}' >&2; echo '{\"a\":1}'"], timeout: 5,
                                                maxOutputBytes: 1 << 10, discardingErrors: true)
            suite.expect(echo.status == 0 && String(data: echo.output, encoding: .utf8) == "{\"a\":1}\n",
                         "what grok warns about on stderr stays out of the JSON")
        }
    }

    // MARK: A session's total

    private static func sessionTotal(_ suite: TestSuite) {
        suite.run("grok: a session's use is all its turns, with a cost only when each has one") {
            let turns = Data(#"{"sessionId":"s","turns":[{"turnNumber":1,"inputTokens":10,"outputTokens":5,"costUsdTicks":10000000000,"endedAt":"2026-12-15T20:00:00Z"},{"turnNumber":2,"inputTokens":20,"outputTokens":7,"costUsdTicks":5000000000,"endedAt":"2026-12-15T20:01:00Z"}]}"#.utf8)
            let all = AgentGrokReader.total(turns)
            suite.expect(all?.tokens.input == 30 && all?.tokens.output == 12 && all?.cost == 1.5, "summed up: \(String(describing: all))")
            let part = Data(#"{"turns":[{"turnNumber":1,"inputTokens":10,"costUsdTicks":10000000000},{"turnNumber":2,"inputTokens":20}]}"#.utf8)
            suite.expect(AgentGrokReader.total(part)?.cost == 0 && AgentGrokReader.total(part)?.tokens.input == 30,
                         "a cost not told in full is none")
            suite.expect(AgentGrokReader.total(Data(#"{"turns":[]}"#.utf8)) == nil, "no turn, nothing used")
            var asked: [[String]] = []
            func cost(_ id: String) -> Double? {
                AgentGrokReader.sessionTotal(id, locate: { _ in "/bin/grok" }, run: { _, arguments in
                    asked.append(arguments)
                    return ok(turns)
                })?.cost
            }
            suite.expect(cost("01a1-b_c") == 1.5 && cost("--help") == nil && cost("a b") == nil && cost("") == nil
                         && asked == [["usage", "01a1-b_c"]], "asked by an id that can't read as an option: \(asked)")
        }
    }

    // MARK: Plan limit

    /// `grok agent stdio` answers `x.ai/billing` with the allowance Grok's
    /// own `/usage` shows (grok_plan.rs has the same cases).
    private static func planLimit(_ suite: TestSuite) {
        func answer(_ text: String) -> [String: Any] {
            (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
        }
        suite.run("grok's weekly allowance is a weekly window that resets at the period end") {
            let reading = try? AgentGrokServer.reading(answer(#"{"config":{"creditUsagePercent":37.5,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-12-14T00:00:00Z","end":"2026-12-21T00:00:00Z"}},"subscription_tier":"SuperGrok"}"#),
                                                       observed: now).get()
            let window = reading?.windows.first
            suite.expect(reading?.plan == "SuperGrok", "the plan's name comes along")
            let limits = reading.flatMap { AgentGrokServer.limits($0.windows, observedAt: $0.observedAt, now: now) }
            suite.expect(limits?.provider == .grok && limits?.source == .account && reading?.credit == nil, "asked of the account")
            suite.expect(window?.id == "grok.weekly" && window?.kind == .weekly && window?.minutes == 10_080,
                         "a week long")
            suite.expect(window?.usedPercent == 37.5 && window?.scope == nil, "the share Grok shows")
            suite.expect(window?.resetsAt == Date(timeIntervalSince1970: 1_797_811_200), "it renews at the period end")
        }
        suite.run("grok's older fields and a monthly period still read") {
            func read(_ answer: [String: Any]) -> AgentLimitWindow? {
                (try? AgentGrokServer.reading(answer, observed: now).get())?.windows.first
            }
            let older = read(answer(#"{"config":{"monthlyLimit":{"val":-5000},"used":{"val":-1250},"billingPeriodStart":"2026-12-01T00:00:00Z","billingPeriodEnd":"2026-12-31T00:00:00Z"}}"#))
            suite.expect(older?.usedPercent == 25 && older?.minutes == 30 * 1440 && older?.kind == .other,
                         "used of the monthly limit, over the period's length")
            let monthly = read(answer(#"{"config":{"creditUsagePercent":120,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_MONTHLY","end":"2026-12-31T00:00:00Z"}}}"#))
            suite.expect(monthly?.id == "grok.monthly" && monthly?.usedPercent == 100, "a month, capped at 100%")
            let fresh = read(answer(#"{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY"}}}"#))
            suite.expect(fresh?.usedPercent == 0, "Grok leaves out a zero: nothing used yet")
            for none in [#"{}"#, #"{"config":null}"#, #"{"config":{"history":[]}}"#] {
                suite.expect(AgentGrokServer.reading(answer(none), observed: now) == .failure(.noPlan), "no allowance: \(none)")
            }
        }
        suite.run("grok's errors say whether to sign in, update or wait") {
            suite.expect(AgentGrokServer.failure(["code": -32000, "message": "Authentication required"]) == .needsSignIn,
                         "signed out")
            suite.expect(AgentGrokServer.failure(["code": -32601, "message": "Method not found"]) == .outdated,
                         "too old for x.ai/billing")
            suite.expect(AgentGrokServer.failure(["code": -32603, "data": "Billing service error: HTTP 503"]) == .refused,
                         "its service failed")
            suite.expect(AgentGrokServer.interval(after: nil, pageVisible: true) == 60
                         && AgentGrokServer.interval(after: nil, pageVisible: false) == 300
                         && AgentGrokServer.interval(after: .needsSignIn, pageVisible: true) == 1800
                         && AgentGrokServer.interval(after: .unreachable, repeated: 9, pageVisible: true) == 1800,
                         "checked as often as Claude, and failures back off")
        }
        suite.run("a real conversation with grok agent stdio brings the allowance") {
            let home = temporaryHome()
            defer { try? FileManager.default.removeItem(at: home) }
            let grok = home.appending(path: "grok")
            let billing = #"{"jsonrpc":"2.0","id":2,"result":{"config":{"creditUsagePercent":61,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-12-21T00:00:00Z"}},"subscription_tier":"SuperGrok Heavy"}}"#
            let script = """
            #!/bin/sh
            [ "$1 $2" = 'agent stdio' ] || exit 2
            echo 'not json'
            while IFS= read -r line; do
              case "$line" in
                *'"initialize"'*) echo '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1,"_meta":{"modelState":{"currentModelId":"grok-4.6"}}}}' ;;
                *'"_x.ai/billing"'*) echo '{"jsonrpc":"2.0","method":"_x.ai/notice","params":{}}'; echo '\(billing)' ;;
              esac
            done

            """
            try? Data(script.utf8).write(to: grok)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: grok.path)
            var models: [String: Any]?
            let reading = try? AgentGrokServer.check(grok, environment: ["PATH": "/usr/bin:/bin"], now: { now },
                                                     models: { models = $0 }).get()
            suite.expect(reading?.plan == "SuperGrok Heavy" && reading?.windows.first?.usedPercent == 61
                         && reading?.observedAt == now, "initialize, then x.ai/billing")
            suite.expect(models?["currentModelId"] as? String == "grok-4.6"
                         && AgentGrokServer.models(grok, environment: ["PATH": "/usr/bin:/bin"])?["currentModelId"] as? String == "grok-4.6",
                         "and the models it lists as it starts")
        }
    }

    // MARK: Discovery

    private static func discovery(_ suite: TestSuite) {
        suite.run("grok sessions are found where Grok keeps them") {
            let home = temporaryHome()
            defer { try? FileManager.default.removeItem(at: home) }
            let root = AgentGrokReader.sessionsFolder(home: home, environment: [:])
            suite.expect(root.path == home.path + "/.grok/sessions", "sessions live in ~/.grok/sessions")
            suite.expect(AgentGrokReader.sessionsFolder(home: home, environment: ["GROK_HOME": "/elsewhere"]).path == "/elsewhere/sessions",
                         "GROK_HOME moves them")
            let manager = FileManager.default
            func make(_ path: String, files: [String]) {
                let folder = root.appending(path: path, directoryHint: .isDirectory)
                try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
                for file in files { try? Data("x".utf8).write(to: folder.appending(path: file)) }
            }
            make("%2FUsers%2Fme%2Fapp/recent", files: ["summary.json", "chat_history.jsonl"])
            make("%2FUsers%2Fme%2Fapp/old", files: ["updates.jsonl"])
            make("%2FUsers%2Fme%2Fapp/unrelated", files: ["chat_history.jsonl"])
            make("%2FUsers%2Fme%2Fapp/.hidden", files: ["summary.json"])
            try? Data("x".utf8).write(to: root.appending(path: "session_search.sqlite"))
            try? manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)],
                                       ofItemAtPath: root.appending(path: "%2FUsers%2Fme%2Fapp/old/updates.jsonl").path)

            let found = AgentGrokReader.discover(root, since: Date().addingTimeInterval(-3600))
            suite.expect(found.map { URL(fileURLWithPath: $0.path).lastPathComponent } == ["recent"],
                         "only sessions written since the horizon, and only folders that hold one of the two files, are found")
            let path = root.appending(path: "%2FUsers%2Fme%2Fapp/recent").path
            suite.expect(AgentGrokReader.project(of: path) == "app", "the project is the folder Grok ran in")
            make("deep-0123456789abcdef/long", files: ["summary.json"])
            try? Data("/Users/me/a/very/long/deep\n".utf8).write(to: root.appending(path: "deep-0123456789abcdef/.cwd"))
            make("slug-without-cwd/s", files: ["summary.json"])
            suite.expect(AgentGrokReader.project(of: root.appending(path: "deep-0123456789abcdef/long").path) == "deep"
                            && AgentGrokReader.project(of: root.appending(path: "slug-without-cwd/s").path) == "",
                         "a path too long for a folder name is read from the .cwd file Grok writes beside its sessions")
            suite.expect(AgentGrokReader.session(ofChanged: path + "/updates.jsonl", under: root) == path
                            && AgentGrokReader.session(ofChanged: path + "/summary.json", under: root) == path
                            && AgentGrokReader.session(ofChanged: path + "/chat_history.jsonl", under: root) == nil
                            && AgentGrokReader.session(ofChanged: root.path + "/session_search.sqlite", under: root) == nil,
                         "a change to a session's two files names the session, and a change to anything else names none")
            let logRoot = AgentLogRoot(provider: .grok, url: root)
            suite.expect(logRoot.accepts(path) && !logRoot.accepts(root.path + "/%2FUsers%2Fme%2Fapp")
                            && !logRoot.accepts(path + "/updates.jsonl"),
                         "a Grok log is a session folder, two levels down")
        }
    }
}
