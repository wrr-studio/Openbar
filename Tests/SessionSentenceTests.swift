// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One sentence for a turn that ended (#658): replies, recaps and prompts
/// read against the fixture Windows and Linux share, which turns get a
/// sentence and which source wins, who is asked for the line, and where a
/// question at the end sorts, counts, sounds and shows.
enum SessionSentenceTests {
    static func run(_ suite: TestSuite) {
        suite.run("sentence: replies match the shared fixture") { replies(suite) }
        suite.run("sentence: the request, prompts and recaps") { request(suite) }
        suite.run("sentence: who is asked for a line") { asked(suite) }
        suite.run("sentence: the other agents are asked in their own forms") { agents(suite) }
        suite.run("sentence: a long reply keeps its last paragraph") { longReplies(suite) }
        suite.run("sentence: which turns get one") { turns(suite) }
        suite.run("sentence: the best source wins") { sources(suite) }
        suite.run("sentence: Claude Code's recap in the transcript") { recaps(suite) }
        suite.run("sentence: a question's place, count and sound") { questions(suite) }
        suite.run("sentence: words cut to the room they have") { fits(suite) }
        suite.run("sentence: the row, the notice and the away card") { surfaces(suite) }
    }

    // MARK: Fixture

    private struct Fixture: Decodable {
        struct Reply: Decodable {
            let name: String, reply: String
            let said: String?, ask: String?
            let asks: Bool, needs: Bool, whole: Bool
            let lines: [String]
        }
        struct Recap: Decodable { let name: String, content: String; let text: String? }
        struct Prompt: Decodable { let prompt: String; let asked: Bool }
        let cases: [Reply]
        let recaps: [Recap]
        let request: String
        let prompts: [Prompt]
    }

    private static let shared: Fixture? = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/session-sentences.json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Fixture.self, from: $0) }
    }()

    static func replies(_ suite: TestSuite) {
        guard let shared else { return suite.expect(false, "the shared sentences fixture reads") }
        suite.expect(shared.cases.count > 100, "the fixture has its cases")
        for item in shared.cases {
            let read = SessionSentence.read(item.reply)
            suite.expect(read.said == item.said && read.ask == item.ask && read.asks == item.asks && read.needs == item.needs
                         && read.whole == item.whole && read.lines == item.lines,
                         "\(item.name): said \(read.said ?? "nil"), ask \(read.ask ?? "nil"), asks \(read.asks), needs \(read.needs), "
                             + "whole \(read.whole), lines \(read.lines)")
        }
        for language in ["en", "pt-BR", "es", "fr", "de", "it", "ru", "uk", "sk", "tr", "pl", "ja", "ko", "zh-Hans", "zh-TW", "zh-HK"] {
            let cases = shared.cases.filter { $0.name.hasPrefix(language + ": ") }
            suite.expect(cases.filter(\.asks).count >= 2 && cases.contains { !$0.asks }, "\(language) has replies of both kinds")
        }
    }

    static func request(_ suite: TestSuite) {
        guard let shared else { return suite.expect(false, "the shared sentences fixture reads") }
        suite.expect(shared.request == SessionSentence.request, "both sides ask in the same words")
        for item in shared.prompts {
            suite.expect(SessionSentence.takesRequest(item.prompt) == item.asked, "\(item.prompt.debugDescription) asked: \(item.asked)")
        }
        for item in shared.recaps {
            suite.expect(SessionSentence.recapText(item.content) == item.text, item.name)
        }
        suite.expect(PhoneHint.isHint(SessionSentence.request) && PhoneHint.isHint(PhoneHint.text + "\n\n" + SessionSentence.request)
                     && !PhoneHint.isHint("fix it"), "the request never shows among the person's words")
    }

    // MARK: Asking

    private static func hook(_ event: String = "UserPromptSubmit", session: String = "s1", prompt: String = "fix it",
                             agent: String? = nil) -> Data {
        var json = ["hook_event_name": event, "session_id": session, "prompt": prompt]
        json["agent_id"] = agent
        return (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
    }

    private static func record(_ id: String, _ entrypoint: String?, job: String? = nil) -> ClaudeSessionRecord {
        ClaudeSessionRecord(pid: 7, sessionID: id, cwd: "/w", name: id, status: .busy, waitingFor: nil,
                            version: "2.1.200", job: job, entrypoint: entrypoint)
    }

    static func asked(_ suite: TestSuite) {
        // The registry calls `claude -p` and the SDKs interactive all the same.
        for (entrypoint, sits) in [("cli", true), ("claude-vscode", true), ("claude-desktop", true), ("sdk-cli", false),
                                   ("sdk-ts", false), ("sdk-py", false), ("claude-code-github-action", false), (nil, false)]
            as [(String?, Bool)] {
            suite.expect(SessionSentence.attended(entrypoint: entrypoint) == sits, "\(entrypoint ?? "nil") sits: \(sits)")
        }
        suite.expect(SessionSentence.asksFor(hook()), "a person's prompt")
        suite.expect(!SessionSentence.asksFor(hook("Stop")), "only the prompt hook")
        suite.expect(!SessionSentence.asksFor(hook(agent: "a1")), "not a subagent's")
        suite.expect(!SessionSentence.asksFor(hook(prompt: "/compact")), "nor a slash command")
        suite.expect(!SessionSentence.asksFor(Data("not json".utf8)), "nor anything else")

        guard let defaults = UserDefaults(suiteName: "com.openbar.tests.session-sentence") else {
            return suite.expect(false, "a scratch suite opens")
        }
        defer { defaults.removePersistentDomain(forName: "com.openbar.tests.session-sentence") }
        let asking = SessionSentenceRequest()
        asking.note([record("s1", "cli"), record("s2", "sdk-cli"), record("s3", "cli", job: "bg")])
        func answer(_ session: String, read: [ClaudeSessionRecord] = []) -> String? {
            asking.answer(to: hook(session: session), defaults, read: { read })
        }
        defaults.set(true, forKey: DefaultsKey.notchSessionsContentPreview)
        for mode in [SessionSummaryMode.off, .found] {
            defaults.set(mode.rawValue, forKey: DefaultsKey.notchSessionsShortSummary)
            suite.expect(answer("s1") == nil && SessionSentenceRequest.hint(for: "fix it", defaults) == nil, "\(mode) adds nothing to a prompt")
        }
        defaults.set(SessionSummaryMode.ask.rawValue, forKey: DefaultsKey.notchSessionsShortSummary)
        suite.expect(answer("s1") == SessionSentence.request, "a terminal session is asked")
        suite.expect(answer("s2") == nil && answer("s3") == nil, "never `claude -p` nor a job in the background")
        suite.expect(answer("s4") == nil, "nor a session nobody knows")
        suite.expect(answer("s4", read: [record("s4", "cli")]) == SessionSentence.request, "one just started is looked up")
        suite.expect(SessionSentenceRequest.hint(for: "fix it", defaults) == SessionSentence.request
                     && SessionSentenceRequest.hint(for: "/compact", defaults) == nil, "a prompt sent from the island too")
        defaults.set(false, forKey: DefaultsKey.notchSessionsContentPreview)
        suite.expect(answer("s1") == nil, "previews off, nothing would show the line")

        let both = (try? JSONSerialization.jsonObject(with: PhoneHint.hookReply(["one", "two"]))) as? [String: Any]
        let output = both?["hookSpecificOutput"] as? [String: Any]
        suite.expect(both?.count == 1 && output?["additionalContext"] as? String == "one\n\ntwo"
                     && output?["hookEventName"] as? String == "UserPromptSubmit", "the hint and the request go in one answer")
    }

    /// The request put where the fixture names it.
    private static func filled(_ form: Any) -> Any {
        switch form {
        case let words as String: words == "REQUEST" ? SessionSentence.request : words
        case let list as [Any]: list.map(filled)
        case let fields as [String: Any]: fields.mapValues(filled)
        default: form
        }
    }

    static func agents(_ suite: TestSuite) {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/session-sentence-agents.json")
        guard let fixture = (try? Data(contentsOf: url)).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
              let cases = fixture["cases"] as? [[String: Any]], let headless = fixture["headless"] as? [[String: Any]] else {
            return suite.expect(false, "the shared agents fixture reads")
        }
        suite.expect(cases.count > 30 && headless.count > 20, "the fixture has its cases")
        for item in cases {
            let name = item["name"] as? String ?? ""
            let payload = (try? JSONSerialization.data(withJSONObject: item["payload"] ?? [:])) ?? Data()
            let answer = SessionSentenceAgents.read(payload)?.answer { item["args"] as? [String] ?? [] }
            switch item["answer"] {
            case is String:
                suite.expect(answer == Data(SessionSentence.request.utf8), "\(name): the words as they are")
            case let form as [String: Any]:
                let got = answer.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? NSDictionary
                suite.expect(got == filled(form) as? NSDictionary, "\(name): \(got ?? [:])")
            default:
                suite.expect(answer == nil, "\(name): not asked")
            }
        }
        for item in headless {
            let args = item["args"] as? [String] ?? []
            suite.expect(SessionSentenceAgents.headless(args, profiles: item["codex"] as? Bool ?? false) == item["headless"] as? Bool,
                         "\(args) headless: \(item["headless"] ?? "nil")")
        }

        // A program that wrote over its arguments is told by its terminal.
        var master: Int32 = -1, slave: Int32 = -1
        guard openpty(&master, &slave, nil, nil, nil) == 0 else { return suite.expect(false, "a terminal opens") }
        let terminal = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        func seated(_ input: Any, _ output: Any) -> Bool {
            let sleeper = Process()
            sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
            sleeper.arguments = ["20"]
            (sleeper.standardInput, sleeper.standardOutput) = (input, output)
            guard (try? sleeper.run()) != nil else { return false }
            defer { sleeper.terminate() }
            return ClaudeSessionHosts.atTerminal(sleeper.processIdentifier)
        }
        suite.expect(seated(terminal, terminal), "a program at a terminal")
        suite.expect(!seated(terminal, Pipe()) && !seated(FileHandle.nullDevice, terminal), "one a script reads, or feeds")
        close(master)

        // Who is asked at all, by the setting and what the island knows.
        guard let defaults = UserDefaults(suiteName: "com.openbar.tests.session-sentence-agents") else {
            return suite.expect(false, "a scratch suite opens")
        }
        defer { defaults.removePersistentDomain(forName: "com.openbar.tests.session-sentence-agents") }
        let asking = SessionSentenceRequest()
        let prompt = Data(#"{"openbar":"qwen","hook":"UserPromptSubmit","pid":7,"event":{"session_id":"s1","prompt":"fix it"}}"#.utf8)
        func asked(_ peer: pid_t = 0) -> Bool { asking.answer(agent: prompt, from: peer, defaults, arguments: { _ in ["qwen"] }) != nil }
        defaults.set(true, forKey: DefaultsKey.notchSessionsContentPreview)
        defaults.set(SessionSummaryMode.found.rawValue, forKey: DefaultsKey.notchSessionsShortSummary)
        suite.expect(!asked(), "only Ask the agent asks")
        defaults.set(SessionSummaryMode.ask.rawValue, forKey: DefaultsKey.notchSessionsShortSummary)
        suite.expect(asked(), "a prompt in a terminal is asked")
        asking.note(hidden: ["qwen:s1"], relays: [], shown: [.qwen])
        suite.expect(!asked(), "not in a session the person hid")
        asking.note(hidden: [], relays: [70_001], shown: [.qwen])
        suite.expect(asked() && !asked(70_001), "nor through another host's connection")
        asking.note(hidden: [], relays: [], shown: [.claude])
        suite.expect(!asked(), "nor of an agent that isn't shown")
        // A plugin's own ask is no event of the session's.
        let line = Data(#"{"openbar":"pi","pid":7,"event":{"kind":"line","session":"s1","text":"fix it","args":["pi"]}}"#.utf8)
        suite.expect(AgentHookMessage.decode(line, now: at, policy: ClaudeContentPolicy(previews: true))?.events.isEmpty == true
                     && !AgentHookMessage.waits(line), "a plugin that asks tells nothing else")
    }

    static func longReplies(_ suite: TestSuite) {
        let limit = ClaudeTranscriptReader.replyLimit
        suite.expect(ClaudeTranscriptReader.reply(" \n ") == nil && ClaudeTranscriptReader.reply(" Done. ") == "Done.", "a short one is as it was")
        let long = ClaudeTranscriptReader.reply(String(repeating: "word ", count: limit) + "\n\nTL;DR: all of it is done") ?? ""
        suite.expect(long.count <= limit && long.hasPrefix("word word") && long.hasSuffix("…\n\nTL;DR: all of it is done"),
                     "a long one keeps its line: \(long.suffix(60))")
        suite.expect(SessionSentence.read(long).said == "all of it is done", "which is read from it")
        // A code block cut in the middle is closed, so what follows isn't code.
        let code = "Look:\n\n```js\n" + String(repeating: "let a = 1;\n", count: limit / 5) + "```\n\nShould I go on?"
        let cut = ClaudeTranscriptReader.reply(code) ?? ""
        suite.expect(cut.count <= limit && cut.hasSuffix("```\n…\n\nShould I go on?") && SessionSentence.read(cut).asks,
                     "a question past a long code block is still one: \(cut.suffix(60))")
        for whole in [String(repeating: "a", count: limit * 2), "a\n\n" + String(repeating: "b", count: limit * 2)] {
            let cut = ClaudeTranscriptReader.reply(whole) ?? ""
            suite.expect(cut.count == limit && cut.hasSuffix("…"), "with no last paragraph to keep, only its start stays")
        }
    }

    // MARK: Sessions

    static let at = NotchAwayTests.at
    static let asks = "Fixed the login redirect. Should the old links redirect too?"

    static func ended(_ reply: String?, _ phase: ClaudeSessionPhase = .finished, id: String = "s1",
                      change: (inout ClaudeSession) -> Void = { _ in }) -> ClaudeSession {
        NotchAwayTests.session(id, phase, since: 20) {
            $0.turnStarted = at.addingTimeInterval(10)
            $0.turnEndedAt = at.addingTimeInterval(20)
            $0.turnDone = true
            $0.turnCompleted = true
            $0.lastText = reply
            change(&$0)
        }
    }

    static func shown(_ session: ClaudeSession, _ mode: SessionSummaryMode = .found, after seconds: TimeInterval = 30,
                      stopped: Set<String> = []) -> ClaudeSession {
        SessionSentence.decorate([session], mode: mode, now: at.addingTimeInterval(seconds), stopped: stopped)[0]
    }

    static func turns(_ suite: TestSuite) {
        let plain = shown(ended(asks))
        suite.expect(plain.sentence?.said == "Fixed the login redirect." && plain.sentence?.ask == "Should the old links redirect too?"
                     && plain.sentence?.source == .reply, "a finished turn says what it did and asks")
        suite.expect(plain.asksYou && !plain.needsAnswer && plain.look == .waitingInput, "an offer looks like a wait and doesn't ring")
        let marked = shown(ended("Two ways.\n\nTL;DR?: Which table do I drop?"))
        suite.expect(marked.asksYou && marked.needsAnswer && marked.sentence?.source == .agent, "one the agent marked rings")
        let off = shown(ended(asks), .off)
        suite.expect(off.sentence == nil && off.asksYou, "Off drops the sentence and keeps the question")

        func bare(_ session: ClaudeSession, stopped: Set<String> = []) -> Bool {
            let session = shown(session, .ask, stopped: stopped)
            return session.sentence == nil && !session.endsAsking && !session.asksYou
        }
        suite.expect(bare(ended(nil)), "previews off: no words, no sentence")
        suite.expect(bare(ended("  ")) && bare(ended("```\nx\n```")), "never an empty line")
        suite.expect(bare(ended(asks) { $0.turnDone = false }), "stopped in the terminal")
        suite.expect(bare(ended(asks), stopped: ["s1"]), "stopped from the island")
        suite.expect(bare(ended(asks) { $0.failedAt = at.addingTimeInterval(19) }), "ended on an error")
        suite.expect(!bare(ended(asks) { $0.failedAt = at.addingTimeInterval(5) }), "an error in a turn before is over")
        let words = ClaudeChatMessage(id: 1, role: .assistant, text: asks, at: at)
        let prompt = ClaudeChatMessage(id: 2, role: .user, text: "go on", at: at.addingTimeInterval(10))
        suite.expect(bare(ended(asks) { $0.chat = [words, prompt] }), "a turn that said nothing doesn't ask the last one's question")
        suite.expect(!bare(ended(asks) { $0.chat = [prompt, words] }), "one that did asks its own")
        for phase in [ClaudeSessionPhase.limited, .generating, .waitingInput] {
            suite.expect(bare(ended(asks, phase)), "none while \(phase)")
        }

        // A question nobody saw outlasts a finished turn; one looked at keeps its sentence.
        let later = shown(ended(asks, .idle), after: 3600)
        suite.expect(later.phase == .finished && later.phaseSince == at.addingTimeInterval(20), "an hour on, it still asks")
        let seen = shown(ended(asks, .idle) { $0.lookedAt = at.addingTimeInterval(25) }, after: 3600)
        suite.expect(seen.phase == .idle && seen.sentence != nil && !seen.asksYou, "looked at, only the sentence stays")
        suite.expect(shown(ended(asks, .idle), after: 90_000).phase == .idle, "a day on, it is let go")
        suite.expect(shown(ended("Fixed it.", .idle)).phase == .idle, "a turn that asks nothing goes idle")
    }

    static func sources(_ suite: TestSuite) {
        let recap = "Fixing the login. Next: check the old links."
        let own = shown(ended("Done with it.\n\nTL;DR: Login fixed.") { $0.recap = recap }).sentence
        suite.expect(own?.said == "Login fixed." && own?.source == .agent && own?.lines == ["TL;DR: Login fixed."],
                     "the agent's line wins over the recap")
        let second = shown(ended(asks) { $0.recap = recap }).sentence
        suite.expect(second?.said == recap && second?.source == .recap && second?.ask == "Should the old links redirect too?",
                     "the recap over the reply, whose question stays")
        suite.expect(shown(ended(nil) { $0.recap = recap }).sentence?.said == recap, "a recap alone will do")
        let holds = SessionSentence.recapHolds
        func date(_ seconds: TimeInterval) -> Date { at.addingTimeInterval(seconds) }
        suite.expect(holds(date(30), date(10), date(20)), "a recap is of the turn it followed")
        suite.expect(!holds(date(30), date(40), date(20)), "the next prompt came first")
        suite.expect(!holds(date(30), date(25), date(50)), "written while the next turn ran")
        suite.expect(!holds(date(30), date(10), nil), "no turn ended")
        suite.expect(NotchClaudeSessionsSupport.withoutLines("Done with it.\n\nTL;DR: Login fixed.", ["TL;DR: Login fixed."]) == "Done with it.",
                     "the line shows above, not again in the reply")
    }

    static func recaps(_ suite: TestSuite) {
        // The record as Claude Code writes it.
        func facts(_ content: String, sidechain: Bool = false, previews: Bool = true) -> [ClaudeTranscriptFact] {
            let line = """
                {"parentUuid":"a1","isSidechain":\(sidechain),"type":"system","subtype":"away_summary","content":"\(content)",\
                "timestamp":"2026-11-05T22:45:55.432Z","uuid":"b2","isMeta":false,"userType":"external","entrypoint":"cli",\
                "cwd":"/w","sessionId":"s1","version":"2.1.200","gitBranch":"main"}
                """
            var reader = ClaudeTranscriptReader(policy: ClaudeContentPolicy(previews: previews), path: "/w/s1.jsonl")
            return reader.parse(Data(line.utf8), now: at)
        }
        func recap(_ facts: [ClaudeTranscriptFact]) -> String? {
            facts.compactMap { if case .recap(let text, _) = $0 { return text } else { return nil } }.first
        }
        suite.expect(recap(facts("Fixing the login. Next: the old links. (turn off recaps in /config)"))
                     == "Fixing the login. Next: the old links.", "Claude Code's recap is read, without its hint")
        suite.expect(recap(facts("Secret.", previews: false)) == nil, "never with previews off")
        suite.expect(recap(facts("A subagent's.", sidechain: true)) == nil, "nor a subagent's")
        suite.expect(recap(facts(" ")) == nil, "nor an empty one")
    }

    static func questions(_ suite: TestSuite) {
        let list = SessionSentence.decorate([
            ended("Fixed it.", id: "done"), NotchAwayTests.session("works", .generating), ended(asks, id: "asks"),
            NotchAwayTests.session("waits", .waitingPermission),
        ], mode: .found, now: at.addingTimeInterval(30))
        suite.expect(NotchClaudeSessionsSupport.sorted(list).map(\.id) == ["waits", "asks", "works", "done"],
                     "a question sorts below requests and above the rest")
        let counts = ClaudeSessionCounts(list)
        suite.expect(counts.asking == 1 && counts.finished == 1 && counts.waiting == 1 && !counts.isEmpty, "counted apart from finished ones")
        suite.expect(NotchClaudeSessionsSupport.stripReading(counts).map(\.phase) == [.waitingPermission, .waitingInput, .generating, .finished],
                     "the closed island counts it after what waits")
        let muted = ClaudeSessionCounts([shown(ended(asks)) ].map { var one = $0; one.quiet = .init(mode: .mute, byFolder: false); return one })
        suite.expect(muted.asking == 0 && muted.finished == 1, "a muted one never counts as waiting for an answer")

        // One sound for the end of a turn.
        let offer = shown(ended(asks)), marked = shown(ended("Two ways.\n\nTL;DR?: Which table do I drop?"))
        suite.expect(NotchSessionWaitingSound.ending(offer)?.kind == .finished, "an offer sounds as the end it is")
        suite.expect(NotchSessionWaitingSound.ending(marked)?.kind == .question, "what it can't go on without rings as a question")
        suite.expect(NotchSessionWaitingSound.terminal(marked)?.kind == .finished, "to everyone else the turn ended")
        var sound = NotchSessionWaitingSound(since: at)
        _ = sound.events([])
        let bare = ended(nil)
        suite.expect(sound.events([bare]).map(\.kind) == [.finished], "a turn's end sounds")
        suite.expect(sound.events([marked]).isEmpty, "and not again as a question once its words come")
        suite.expect(AwayEvent.of(.finished, offer) == .finished && AwayEvent.of(.finished, marked) == .question
                     && AwayEvent.of(.error, marked) == AwayEvent.of(.error), "the phone's setting for questions, for the same ones")
    }

    // MARK: Drawing

    static func fits(_ suite: TestSuite) {
        let words = NotchSentenceWords(facts: "4 files", said: "Fixed the login redirect.", ask: "Should the old links go too?")
        suite.expect(words.text == "4 files · Fixed the login redirect. Should the old links go too?", "the whole of it")
        func fit(_ words: NotchSentenceWords, _ room: Int) -> NotchSentenceWords {
            NotchSentenceFit.fit(words) { $0.text.count <= room }
        }
        suite.expect(fit(words, 100) == words, "whole when it fits")
        suite.expect(fit(words, 55) == NotchSentenceWords(said: words.said, ask: words.ask), "the figures go first")
        suite.expect(fit(words, 45) == NotchSentenceWords(said: "Fixed the login…", ask: words.ask), "then what was done, at a word")
        suite.expect(fit(words, 30) == NotchSentenceWords(ask: words.ask), "the question stays whole as long as it can")
        suite.expect(fit(words, 20) == NotchSentenceWords(ask: "Should the old…"), "and is cut at a word too")
        let plain = NotchSentenceWords(facts: "4 files", said: "Fixed the login redirect.")
        suite.expect(fit(plain, 30) == NotchSentenceWords(facts: "4 files", said: "Fixed the login…"), "with no question the figures stay")
        suite.expect(fit(plain, 25) == NotchSentenceWords(said: "Fixed the login redirect.")
                     && fit(plain, 18) == NotchSentenceWords(said: "Fixed the login…"), "unless they leave less than half of it")
        let ends = NotchSentenceFit.wordEnds("Fixed auth.ts now.").map { "Fixed auth.ts now."[..<$0] }
        suite.expect(ends == ["Fixed", "Fixed auth.ts", "Fixed auth.ts now"], "a file's name is one word: \(ends)")
        suite.expect(NotchSentenceFit.wordEnds("ログインを直しました。").count > 1, "scripts without spaces are cut between words")

        let long = NotchSentenceWords(said: String(repeating: "Fixed the login redirect and the tests pass. ", count: 6))
        for lines in 1...2 {
            let cut = NotchSentenceFit.fit(long, lines: lines, width: 300, size: 11)
            suite.expect(NotchSentenceFit.lineCount(cut, width: 300, size: 11) == lines && cut.said?.hasSuffix("…") == true,
                         "cut to \(lines) measured lines")
        }
    }

    static func surfaces(_ suite: TestSuite) {
        typealias Support = NotchClaudeSessionsSupport
        let text = FeatureStrings.notchClaudeSessions(.enUS)
        var handoff = SessionHandoff()
        handoff.changedCount = 4
        handoff.checks = [.init(kind: .lint, label: nil, outcome: .passed, exitCode: 0), .init(kind: .test, label: nil, outcome: .passed, exitCode: 0)]
        handoff.open = [.init(source: .reply), .init(source: .task)]
        let asking = shown(ended(asks) { $0.handoff = handoff }), done = shown(ended("Fixed it.") { $0.handoff = handoff })
        suite.expect(Support.sentenceFacts(done, text: text) == "4 files · Tests passed", "the handoff's figures before a worked-out sentence")
        handoff.checks[0].outcome = .failed
        suite.expect(Support.sentenceFacts(shown(ended("Fixed it.") { $0.handoff = handoff }), text: text) == "4 files · Lint failed",
                     "a failed check comes before one that passed")
        suite.expect(Support.sentenceFacts(shown(ended("Long.\n\nTL;DR: Fixed.") { $0.handoff = handoff }), text: text) == nil,
                     "the agent's own words say it themselves")
        let finished = Support.finishedNotice("Done after 4m", session: done, text: text)
        suite.expect(finished.detail == "Done after 4m · 2 open" && finished.accent == "2 open", "a finished turn's notice")
        let question = Support.finishedNotice("Done after 4m", session: asking, text: text)
        suite.expect(question.detail == "Has a question · 2 open" && question.accent == question.detail, "one that asks says so")
        suite.expect(Support.motion(asking, now: at) == .ask && Support.cheer(asking) == nil && Support.cheer(done) != nil,
                     "its Clawd asks and doesn't cheer")

        let before = NotchAway.mark([NotchAwayTests.session("s1", .runningTool) { $0.lastActive = at.addingTimeInterval(-50) }], at: at)
        let lines = NotchAway.lines(since: before, sessions: [asking].map { var one = $0; one.lastActive = at.addingTimeInterval(20); return one })
        suite.expect(lines.first?.outcome == .asking && lines.first?.open == 2, "the away card tells a question apart")
        suite.expect(NotchAway.Outcome.waiting < .asking && NotchAway.Outcome.asking < .error, "right after what waits")
        suite.expect(NotchAway.canReopen(lines, sessions: [done]) && !NotchAway.canReopen(lines, sessions: [])
                     && !NotchAway.canReopen([], sessions: [done]), "the card comes back while it has a session to show")

        let geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32, cameraWidth: 180)
        var notice = NotchNotice(event: .sessions, title: "web", detail: "Done after 4m", symbol: Support.symbol(.finished), sessionID: "s1")
        let strip = notice.size(in: geometry)
        suite.expect(strip == geometry.noticeSize(wings: notice.wings(in: geometry)), "a notice with no sentence is its strip")
        notice.sentence = NotchSentenceWords(said: "Fixed the login redirect and the tests pass.", ask: "Should the old links go too?")
        let spoken = notice.size(in: geometry)
        suite.expect(spoken.height > strip.height && spoken.width >= strip.width && spoken.width <= max(strip.width, NotchNoticeSentence.widest) + 1,
                     "a sentence goes below it: \(spoken)")
        suite.expect(notice.accessibilityText.hasSuffix("Should the old links go too?"), "and VoiceOver reads it")
    }
}
