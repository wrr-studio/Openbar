// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Phone approvals through Telegram (#214): the cases Windows checks too, and
/// what a phone answer may and may not do.
enum PhoneApprovalTests {
    static let casesPath = "windows/src-tauri/src/phone/phone_cases.json"
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func session(_ json: [String: Any], asks: [ClaudePermission] = [], lastText: String? = nil) -> ClaudeSession {
        let provider = ClaudeSessionProvider(rawValue: json["provider"] as? String ?? "claude") ?? .claude
        let project = json["project"] as? String ?? "p"
        var session = ClaudeSession(id: "s-" + project, pid: 1, cwd: "/w/" + project, project: project,
                                    name: json["name"] as? String ?? "", branch: nil, model: nil, host: .unknown,
                                    phase: asks.isEmpty ? .idle : .waitingPermission, phaseSince: start, turnStarted: nil,
                                    waitingFor: nil, currentTool: nil, permission: asks.first, laterAsks: Array(asks.dropFirst()),
                                    timeline: [], subagents: [], tasks: nil, tokens: AgentTokens(), cost: 0, hooked: true,
                                    provider: provider)
        session.lastText = lastText
        return session
    }

    static func ask(_ json: [String: Any]) -> ClaudePermission {
        let repeated = json["repeat"] as? Int ?? 1
        let text = String(repeating: json["detail"] as? String ?? "", count: repeated)
        let content = PermissionContent(full: text, complete: true, originalLength: text.unicodeScalars.count)
        var ask = ClaudePermission(requestID: "r1", tool: json["tool"] as? String ?? "Bash", summary: nil, detail: content.preview,
                                   content: content, offersAlways: json["offersAlways"] as? Bool ?? false, since: start)
        ask.questions = (json["questions"] as? [[String: Any]] ?? []).map { q in
            ClaudeQuestion(question: q["question"] as? String ?? "", header: nil,
                           options: (q["options"] as? [[String: Any]] ?? []).map {
                               ClaudeQuestion.Option(label: $0["label"] as? String ?? "", description: $0["description"] as? String)
                           },
                           multiSelect: q["multiSelect"] as? Bool ?? false)
        }
        ask.planModes = (json["planModes"] as? [String] ?? []).compactMap(ClaudePlanMode.init(rawValue:))
        ask.diffs = (json["diffs"] as? [[String: Any]] ?? []).map { d in
            var diff = ClaudeFileDiff(path: d["path"] as? String ?? "",
                                      change: ClaudeFileDiff.Change(rawValue: d["change"] as? String ?? "") ?? .update)
            diff.lines = (d["lines"] as? [[String]] ?? []).map {
                ClaudeFileDiff.Line(kind: ClaudeFileDiff.Line.Kind(rawValue: $0[0]) ?? .context, text: $0[1])
            }
            return diff
        }
        return ask
    }

    static func outcome(_ json: [String: Any]) -> PhoneOutcome? {
        switch json["outcome"] as? String {
        case "allowed": return .allowed
        case "always": return .always
        case "denied": return .denied
        case "planApproved": return .planApproved(json["mode"] as? String)
        case "keptPlanning": return .keptPlanning
        case "answered": return .answered(json["answers"] as? [String] ?? [])
        case "skipped": return .skipped
        case "answeredElsewhere": return .answeredElsewhere
        case "gone": return .gone
        case "changed": return .changed
        case "failed": return .failed
        default: return nil
        }
    }

    static func run(_ suite: TestSuite) {
        suite.run("phone approvals: a reply's words that went in but weren't sent (#497)") {
            suite.expect(PhoneMessages.replyFailed(.askedFirst, name: "a&b")
                         == "a&amp;b started asking something before your words were sent. Answer that first; they may still be typed in its prompt.",
                         "a dialog opened before the return")
            suite.expect(PhoneMessages.replyFailed(.notReturned, name: "web")
                         == "Couldn’t press Return for web. Your words may be typed in its prompt; look at it on the computer.",
                         "the return failed once the words went in: never 'nothing was typed'")
        }
        guard let data = FileManager.default.contents(atPath: casesPath),
              let cases = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            suite.run("phone approvals: shared cases") { suite.expect(false, "phone cases readable at \(casesPath)") }
            return
        }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!

        suite.run("phone approvals: away, events, quiet hours, codes, callbacks") {
            for item in cases["away"] as? [[String: Any]] ?? [] {
                var settings = PhoneSettings()
                settings.awayMinutes = item["awayMinutes"] as? Int ?? 5
                settings.sendAlways = item["sendAlways"] as? Bool ?? false
                let got = PhoneAway.sends(settings, locked: item["locked"] as? Bool ?? false,
                                          idle: TimeInterval(item["idle"] as? Int ?? 0))
                suite.expect(got == item["expect"] as? Bool, "away \(item)")
            }
            for item in cases["events"] as? [[String: Any]] ?? [] {
                let got = AwayEvent.parse(item["text"] as? String ?? "")
                let want = Set((item["expect"] as? [String] ?? []).compactMap(AwayEvent.init(rawValue:)))
                suite.expect(got == want, "events in \(item["text"] ?? "")")
                suite.expect(AwayEvent.parse(AwayEvent.text(want)) == want, "events round trip \(want)")
            }
            let iso = ISO8601DateFormatter()
            for item in cases["delivery"] as? [[String: Any]] ?? [] {
                let json = item["hours"] as? [String: Any] ?? [:]
                let hours = SessionQuiet.Hours(on: json["on"] as? Bool ?? false,
                                               from: SessionQuiet.Hours.minutes(json["from"] as? String) ?? 0,
                                               to: SessionQuiet.Hours.minutes(json["to"] as? String) ?? 0,
                                               days: Set(json["days"] as? [Int] ?? []),
                                               asksThrough: json["asksThrough"] as? Bool ?? true,
                                               focus: json["focus"] as? Bool ?? false)
                var subject = session(["project": "web"])
                switch item["quiet"] as? String {
                case "mute": subject.quiet = SessionQuiet.State(mode: .mute, byFolder: true)
                case "hide": subject.quiet = SessionQuiet.State(mode: .hide, byFolder: false)
                default: break
                }
                let event = AwayEvent(rawValue: item["event"] as? String ?? "") ?? .finished
                let at = iso.date(from: item["at"] as? String ?? "") ?? start
                let got = PhoneAway.delivery(subject, event: event, hours: hours, at: at,
                                             focusOn: item["focusOn"] as? Bool, calendar: utc)
                suite.expect(got.rawValue == item["expect"] as? String, "delivery: \(item["about"] ?? "") → \(got)")
            }
            for item in cases["codes"] as? [[String: Any]] ?? [] {
                let got = PhoneLinkCode.code(in: item["text"] as? String ?? "")
                suite.expect(got == item["expect"] as? String, "code in \(item["text"] ?? ""), got \(got ?? "nil")")
            }
            for item in cases["callbacks"] as? [[String: Any]] ?? [] {
                let got = PhoneCallback.parse(item["data"] as? String ?? "")
                suite.expect(got?.run == item["run"] as? String && (got == nil || got?.number == item["number"] as? Int),
                             "callback \(item["data"] ?? "")")
            }
            let code = PhoneLinkCode.make()
            suite.expect(code.count == PhoneLinkCode.length && PhoneLinkCode.code(in: code) == code, "a made code reads back")
            suite.expect(PhoneLinkCode.make() != PhoneLinkCode.make(), "codes differ")
            let run = PhoneCallback.newRun()
            suite.expect(PhoneCallback.parse(PhoneCallback.data(run: run, number: 42))?.number == 42
                         && PhoneCallback.data(run: run, number: 999_999).utf8.count <= 64, "button data fits Telegram's 64 bytes")
        }

        suite.run("phone approvals: escaping and clipping") {
            for item in cases["escape"] as? [[String: Any]] ?? [] {
                suite.expect(PhoneHTML.escape(item["text"] as? String ?? "") == item["expect"] as? String, "escape \(item)")
            }
            for item in cases["markdown"] as? [[String: Any]] ?? [] {
                let got = PhoneHTML.markdown(item["text"] as? String ?? "")
                suite.expect(got == item["expect"] as? String, "markdown \(item) -> \(got)")
            }
            for item in cases["clip"] as? [[String: Any]] ?? [] {
                let got = PhoneHTML.clip(item["text"] as? String ?? "", utf16: item["limit"] as? Int ?? 0)
                suite.expect(got.text == item["shown"] as? String && got.left == item["left"] as? Int, "clip \(item)")
            }
        }

        suite.run("phone approvals: checking threaded mode while its hint shows (#688)") {
            let t0 = Date(timeIntervalSince1970: 10_000)
            suite.expect(PhoneThreadsCheck.shouldAsk(linked: true, threads: false, asking: false, lastAskedAt: nil, now: t0),
                         "an open hint asks at once")
            suite.expect(!PhoneThreadsCheck.shouldAsk(linked: true, threads: false, asking: false,
                                                      lastAskedAt: t0, now: t0.addingTimeInterval(2)),
                         "focus landing on the timer's heels doesn't ask twice")
            suite.expect(PhoneThreadsCheck.shouldAsk(linked: true, threads: false, asking: false,
                                                     lastAskedAt: t0, now: t0.addingTimeInterval(PhoneThreadsCheck.minGap)),
                         "after the gap it asks again")
            suite.expect(!PhoneThreadsCheck.shouldAsk(linked: true, threads: true, asking: false,
                                                      lastAskedAt: nil, now: t0.addingTimeInterval(60)),
                         "threads on: never asked from the hint")
            suite.expect(!PhoneThreadsCheck.shouldAsk(linked: false, threads: false, asking: false,
                                                      lastAskedAt: nil, now: t0.addingTimeInterval(60)),
                         "unlinked: never asked from the hint")
            suite.expect(!PhoneThreadsCheck.shouldAsk(linked: true, threads: false, asking: true,
                                                      lastAskedAt: t0, now: t0.addingTimeInterval(60)),
                         "an ask still waiting for its answer isn't joined by another")
        }

        suite.run("phone approvals: threads and pictures") {
            let defaults = UserDefaults(suiteName: "com.openbar.tests.phone-topics")!
            defaults.removePersistentDomain(forName: "com.openbar.tests.phone-topics")
            defer { defaults.removePersistentDomain(forName: "com.openbar.tests.phone-topics") }
            suite.expect(PhoneSettings.load(defaults).screenshots, "screenshots on request start on")
            var records: [String: PhoneTopicRecord] = [:]
            for index in 0..<(PhoneTopicRecord.most + 5) {
                records["s\(index)"] = PhoneTopicRecord(thread: Int64(index), name: "s\(index)",
                                                       used: Date(timeIntervalSince1970: Double(index)))
            }
            PhoneTopicRecord.save(records, defaults)
            let kept = PhoneTopicRecord.load(defaults)
            suite.expect(kept.count == PhoneTopicRecord.most && kept["s0"] == nil && kept["s\(PhoneTopicRecord.most + 4)"] != nil,
                         "the oldest threads go past the limit")
            PhoneLink(chat: 1, user: 1, name: "me").save(defaults)
            PhoneLink.clear(defaults)
            suite.expect(PhoneTopicRecord.load(defaults).isEmpty, "Unlink forgets the threads")

            let topics = cases["topics"] as? [String: Any] ?? [:]
            for item in topics["names"] as? [[String: Any]] ?? [] {
                let got = PhoneTopic.name(project: item["project"] as? String ?? "", name: item["name"] as? String ?? "")
                suite.expect(got == item["expect"] as? String, "topic name \(item) -> \(got)")
            }
            for item in topics["colors"] as? [[String: Any]] ?? [] {
                suite.expect(PhoneTopic.color(item["session"] as? String ?? "") == item["expect"] as? Int, "topic color \(item)")
            }
            suite.expect((topics["names"] as? [Any])?.isEmpty == false, "topic cases present")
            // What an agent that takes only words is sent with pictures, from
            // the island and the phone (#655); service.rs reads the same texts.
            let withPictures = cases["withPictures"] as? [[String: Any]] ?? []
            suite.expect(!withPictures.isEmpty, "phone_cases.json has replies with pictures")
            for item in withPictures {
                let pictures = item["pictures"] as? [String] ?? []
                let sent = AgentCLI.reply(item["text"] as? String ?? "", images: pictures)
                suite.expect(sent == item["expect"] as? String, "a reply with \(pictures.count) pictures reads \(sent)")
                suite.expect(pictures.allSatisfy { sent.contains($0) && !sent.hasPrefix($0) },
                             "it names every picture and never starts with a path")
            }
            let images = cases["images"] as? [[String: Any]] ?? []
            suite.expect(!images.isEmpty, "image cases present")
            for item in images {
                let got = PhoneImages.paths(in: item["text"] as? String ?? "", cwd: item["cwd"] as? String ?? "",
                                            home: item["home"] as? String ?? "")
                suite.expect(got == item["expect"] as? [String], "image paths \(item) -> \(got)")
            }
            // A turn's pictures are looked for in its last reply, then in every reply of the turn.
            let began = Date(timeIntervalSince1970: 1000)
            let chat = [
                ClaudeChatMessage(id: 1, role: .assistant, text: "old.png", at: began.addingTimeInterval(-10)),
                ClaudeChatMessage(id: 2, role: .user, text: "mine.png", at: began),
                ClaudeChatMessage(id: 3, role: .assistant, text: "a.png", at: began),
                ClaudeChatMessage(id: 4, role: .assistant, text: "b.png", at: began.addingTimeInterval(5), endsTurn: true),
            ]
            suite.expect(PhoneImages.turnTexts(lastText: "last.png", chat: chat, since: began) == ["last.png", "a.png", "b.png"],
                         "a turn's replies after its last one")
            suite.expect(PhoneImages.turnTexts(lastText: "last.png", chat: chat, since: nil) == ["last.png"],
                         "a turn whose start isn't known: its last reply alone")
            suite.expect(PhoneImages.turnTexts(lastText: nil, chat: [], since: began).isEmpty, "nothing said, nothing looked in")
            // What a turn sent on the way doesn't go again, four a turn in all; the next turn starts afresh.
            var pictured = PhoneTurnPictures()
            suite.expect(pictured.left(in: began) == PhoneImages.most, "nothing sent yet")
            pictured.add(["/a.png", "/b.png", "/a.png"], in: began)
            suite.expect(pictured.sent(in: began) == ["/a.png", "/b.png"] && pictured.left(in: began) == 2, "sent once each")
            suite.expect(pictured.sent(in: nil).isEmpty && pictured.left(in: began.addingTimeInterval(60)) == 4,
                         "another turn's count is its own")
            pictured.add(["/c.png", "/d.png"], in: began)
            suite.expect(pictured.left(in: began) == 0, "four a turn")
            pictured.add(["/e.png"], in: began.addingTimeInterval(60))
            suite.expect(pictured.sent(in: began.addingTimeInterval(60)) == ["/e.png"] && pictured.sent(in: began).isEmpty,
                         "the next turn starts afresh")
            pictured.add(["/f.png"], in: nil)
            suite.expect(pictured.sent(in: nil).isEmpty && pictured.left(in: nil) == PhoneImages.most
                             && pictured.sent(in: began.addingTimeInterval(60)) == ["/e.png"],
                         "a turn whose start isn't known keeps nothing, so no later one loses a picture")
        }

        suite.run("phone approvals: messages and buttons") {
            for item in cases["messages"] as? [[String: Any]] ?? [] {
                let name = item["name"] as? String ?? "?"
                let ask = ask(item["ask"] as? [String: Any] ?? [:])
                let sessionJSON = item["session"] as? [String: Any] ?? [:]
                let session = session(sessionJSON, asks: [ask])
                var picked: [Int: Set<Int>] = [:]
                for (key, value) in item["picked"] as? [String: [Int]] ?? [:] { picked[Int(key) ?? 0] = Set(value) }
                let message = PhoneMessages.ask(ask, of: session, name: sessionJSON["name"] as? String ?? "",
                                                hideCode: item["hideCode"] as? Bool ?? false, picked: picked)
                if let text = item["text"] as? String {
                    suite.expect(message.text == text, "\(name): text\n\(message.text)")
                }
                for part in item["contains"] as? [String] ?? [] {
                    suite.expect(message.text.contains(part), "\(name): holds \(part)")
                }
                if let most = item["maxLength"] as? Int {
                    suite.expect(message.text.utf16.count <= most, "\(name): \(message.text.utf16.count) ≤ \(most)")
                }
                if let buttons = item["buttons"] as? [[String]] {
                    let titles = message.buttons.map { $0.map(\.title) }
                    suite.expect(titles == buttons, "\(name): buttons \(titles)")
                }
                if let answers = item["answers"] as? [String: [String]] {
                    suite.expect(PhoneMessages.answers(ask, picked: picked) == answers, "\(name): answers")
                }
            }
        }

        suite.run("phone approvals: outcomes and ends") {
            for item in cases["outcomes"] as? [[String: Any]] ?? [] {
                guard let outcome = outcome(item) else { suite.expect(false, "outcome \(item)"); continue }
                let got = PhoneMessages.outcome(outcome)
                suite.expect(got == item["expect"] as? String, "outcome \(item["outcome"] ?? ""): \(got)")
            }
            for item in cases["ended"] as? [[String: Any]] ?? [] {
                let kind = SessionSoundKind(rawValue: item["kind"] as? String ?? "") ?? .finished
                let json = item["session"] as? [String: Any] ?? [:]
                let session = session(json, lastText: item["lastText"] as? String)
                let got = PhoneMessages.ended(kind, of: session, name: json["name"] as? String ?? "",
                                              hideCode: item["hideCode"] as? Bool ?? false)
                suite.expect(got.text == item["expect"] as? String && got.buttons.isEmpty, "ended \(kind): \(got.text)")
            }
        }

        suite.run("phone approvals: a session's thread as a chat") {
            let chat = cases["chat"] as? [String: Any] ?? [:]
            let asks = chat["asks"] as? [[String: Any]] ?? []
            suite.expect(asks.count >= 10, "chat ask cases present")
            for item in asks {
                let name = item["name"] as? String ?? "?"
                let ask = ask(item["ask"] as? [String: Any] ?? [:])
                let session = session(item["session"] as? [String: Any] ?? [:], asks: [ask])
                var picked: [Int: Set<Int>] = [:]
                for (key, value) in item["picked"] as? [String: [Int]] ?? [:] { picked[Int(key) ?? 0] = Set(value) }
                let message = PhoneMessages.chatAsk(ask, of: session, hideCode: item["hideCode"] as? Bool ?? false, picked: picked)
                if let text = item["text"] as? String { suite.expect(message.text == text, "chat \(name): text\n\(message.text)") }
                for part in item["contains"] as? [String] ?? [] { suite.expect(message.text.contains(part), "chat \(name): holds \(part)") }
                if let most = item["maxLength"] as? Int {
                    suite.expect(message.text.utf16.count <= most, "chat \(name): \(message.text.utf16.count) ≤ \(most)")
                }
                if let buttons = item["buttons"] as? [[String]] {
                    suite.expect(message.buttons.map { $0.map(\.title) } == buttons, "chat \(name): buttons")
                }
            }
            let ends = chat["ended"] as? [[String: Any]] ?? []
            suite.expect(!ends.isEmpty, "chat end cases present")
            for item in ends {
                let kind = SessionSoundKind(rawValue: item["kind"] as? String ?? "") ?? .finished
                let last = (item["lastText"] as? String).map {
                    String(repeating: $0, count: item["repeat"] as? Int ?? 1) + (item["suffix"] as? String ?? "")
                }
                let got = PhoneMessages.chatEnded(kind, last: last, hideCode: item["hideCode"] as? Bool ?? false).text
                if let expect = item["expect"] as? String { suite.expect(got == expect, "chat end \(kind): \(got)") }
                if let head = item["startsWith"] as? String { suite.expect(got.hasPrefix(head), "chat end starts \(head)") }
                if let tail = item["endsWith"] as? String { suite.expect(got.hasSuffix(tail), "chat end ends \(tail)") }
                if let most = item["maxLength"] as? Int { suite.expect(got.utf16.count <= most, "chat end \(got.utf16.count) ≤ \(most)") }
            }
            let captions = chat["captions"] as? [[String: Any]] ?? []
            suite.expect(!captions.isEmpty, "caption cases present")
            for item in captions {
                let json = item["session"] as? [String: Any] ?? [:]
                let got = PhoneMessages.figureCaption(session(json), name: json["name"] as? String ?? "", thread: item["threads"] as? Bool ?? false)
                suite.expect(got == item["expect"] as? String, "caption \(got)")
            }
        }

        suite.run("phone approvals: session cards") {
            let iso = ISO8601DateFormatter()
            let date = { (text: Any?) in (text as? String).flatMap(iso.date(from:)) }
            for item in cases["cards"] as? [[String: Any]] ?? [] {
                let name = item["name"] as? String ?? "?"
                let json = item["session"] as? [String: Any] ?? [:]
                var subject = session(json)
                subject.phase = ClaudeSessionPhase(rawValue: json["phase"] as? String ?? "") ?? .idle
                subject.phaseSince = date(json["phaseSince"]) ?? date(json["turnStarted"]) ?? start
                subject.turnStarted = date(json["turnStarted"])
                subject.stoppedAt = date(json["stoppedAt"])
                subject.title = json["title"] as? String
                subject.lastText = json["lastText"] as? String
                subject.canStop = json["canStop"] as? Bool ?? false
                subject.host = json["replies"] as? Bool == true ? .terminal(tty: "ttys001") : .unknown
                if let tool = json["tool"] as? String {
                    subject.currentTool = ClaudeToolUse(id: "t", name: tool, summary: json["toolSummary"] as? String, started: start)
                }
                if let ask = json["permission"] as? [String: Any] {
                    subject.permission = PhoneApprovalTests.ask(ask)
                }
                if let tasks = json["tasks"] as? [String: Any] {
                    subject.tasks = ClaudeTaskProgress(done: tasks["done"] as? Int ?? 0, total: tasks["total"] as? Int ?? 0,
                                                       current: tasks["current"] as? String)
                }
                let at = date(item["at"]) ?? start
                let footer: PhoneCard.Footer
                switch item["footer"] as? String {
                case "paused": footer = .paused(at)
                case "ended": footer = .ended(at)
                case "closed": footer = .closed(at)
                default: footer = .live(at)
                }
                let message = PhoneCard.message(subject, name: json["name"] as? String ?? "", hideCode: item["hideCode"] as? Bool ?? false,
                                                footer: footer, calendar: utc)
                if let text = item["text"] as? String {
                    suite.expect(message.text == text, "card \(name): text\n\(message.text)")
                }
                for part in item["contains"] as? [String] ?? [] {
                    suite.expect(message.text.contains(part), "card \(name): holds \(part.prefix(40))")
                }
                if let most = item["maxLength"] as? Int {
                    suite.expect(message.text.utf16.count <= most, "card \(name): \(message.text.utf16.count) ≤ \(most)")
                }
                if let buttons = item["buttons"] as? [[String]] {
                    let titles = message.buttons.map { $0.map(\.title) }
                    suite.expect(titles == buttons, "card \(name): buttons \(titles)")
                }
            }
        }

        suite.run("phone approvals: steps on the way in a session's thread") {
            let shared = cases["steps"] as? [String: Any] ?? [:]
            func time(_ value: Any?) -> Date? { (value as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } }
            func tool(_ json: [String: Any]) -> ClaudeToolUse {
                let summary = (json["summary"] as? String).map { String(repeating: $0, count: json["repeat"] as? Int ?? 1) }
                return ClaudeToolUse(id: json["id"] as? String ?? "t", name: json["name"] as? String ?? "Bash", summary: summary,
                                     started: time(json["started"]) ?? Date(timeIntervalSince1970: 0),
                                     finished: time(json["finished"]), failed: json["failed"] as? Bool ?? false)
            }
            let lines = shared["lines"] as? [[String: Any]] ?? []
            suite.expect(!lines.isEmpty, "step line cases present")
            for item in lines {
                let got = PhoneSteps.line(tool(item["tool"] as? [String: Any] ?? [:]))
                suite.expect(got == item["expect"] as? String, "step \(item["name"] ?? "?"): \(got)")
            }
            let runs = shared["runs"] as? [[String: Any]] ?? []
            suite.expect(runs.count >= 5, "step runs present")
            for run in runs {
                let name = run["name"] as? String ?? "?"
                var steps = PhoneSteps()
                var timeline: [ClaudeToolUse] = []
                for (index, event) in (run["events"] as? [[String: Any]] ?? []).enumerated() {
                    let at = "\(name), event \(index)"
                    let since = time(event["since"]) ?? Date(timeIntervalSince1970: 0)
                    if let tools = event["tools"] as? [[String: Any]] {
                        timeline = tools.map(tool)
                        steps.list(timeline, since: since, until: time(event["until"]))
                    }
                    if event.keys.contains("turn") { steps.turn(time(event["turn"])) }
                    if let words = time(event["words"]) {
                        steps.list(timeline, since: since, until: words)
                        steps.close(at: words)
                    }
                    if event["finish"] as? Bool == true { steps.finish() }
                    if event["skip"] as? Bool == true { steps.skip(timeline) }
                    if let serial = event["sent"] as? Int {
                        steps.sent(serial, message: (event["message"] as? NSNumber)?.int64Value)
                    }
                    let flushed: (actions: [PhoneSteps.Action], due: Date?)?
                    if let now = time(event["flush"]) {
                        flushed = steps.flush(now: now)
                    } else if let now = time(event["above"]) {
                        flushed = steps.flushAbove(now: now)
                    } else {
                        flushed = nil
                    }
                    if let flushed {
                        let (actions, due) = flushed
                        let expect: [PhoneSteps.Action] = (event["expect"] as? [[String: Any]] ?? []).compactMap { item in
                            let text = item["text"] as? String ?? ""
                            switch item["do"] as? String {
                            case "send": return .send(serial: item["serial"] as? Int ?? 0, text: text)
                            case "edit": return .edit(message: (item["message"] as? NSNumber)?.int64Value ?? 0, text: text)
                            case "delete": return .delete(message: (item["message"] as? NSNumber)?.int64Value ?? 0)
                            default: return nil
                            }
                        }
                        suite.expect(actions == expect, "\(at): \(actions)")
                        suite.expect(due == time(event["due"]), "\(at): due \(String(describing: due))")
                    }
                    if let idle = event["idle"] as? Bool { suite.expect(steps.isIdle == idle, "\(at): idle") }
                }
            }
        }

        suite.run("phone approvals: nothing from before the start") {
            // Right after a restart the island may list a session, or read its
            // transcript, only some looks later: its old end and old words are
            // still no news.
            let began = start
            var ends = PhoneEnds(since: began)
            ends.look(at: began.addingTimeInterval(2))
            suite.expect(!ends.isNew("s1\u{1}t1", endedAt: began.addingTimeInterval(-600)), "nothing is news on the first look")
            ends.looked([])
            ends.look(at: began.addingTimeInterval(15))
            suite.expect(!ends.isNew("s1\u{1}t1", endedAt: began.addingTimeInterval(-600)),
                         "an end from before the start, listed late, isn't news")
            suite.expect(ends.isNew("s2\u{1}t9", endedAt: began.addingTimeInterval(5)),
                         "a turn that began and ended between two looks after the start is")
            suite.expect(ends.isNew("s3\u{2}continued", endedAt: nil), "an end without a time is news once")
            ends.looked(["s2\u{1}t9", "s3\u{2}continued"])
            suite.expect(!ends.isNew("s2\u{1}t9", endedAt: began.addingTimeInterval(5)), "once")
            suite.expect(ends.since == began, "listening began at the start, not at the first look")
            // Listening again (relinked, switched back on): from then on.
            ends.reset()
            ends.look(at: began.addingTimeInterval(100))
            ends.looked([])
            suite.expect(!ends.isNew("s4\u{1}t1", endedAt: began.addingTimeInterval(50))
                             && ends.isNew("s4\u{1}t2", endedAt: began.addingTimeInterval(101)),
                         "what ended while no one listened stays unsaid")
            suite.expect(ends.since == began.addingTimeInterval(100), "listening began again at the first look after")
            // The clock set back an hour: what comes after it is news all the same.
            let back = began.addingTimeInterval(-3600)
            ends.look(at: back)
            suite.expect(ends.since == back && ends.isNew("s5\u{1}t1", endedAt: back.addingTimeInterval(10)),
                         "a clock set back moves the start back with it")
            func reply(_ id: Int, at offset: TimeInterval, endsTurn: Bool = false,
                       role: ClaudeChatMessage.Role = .assistant) -> ClaudeChatMessage {
                ClaudeChatMessage(id: id, role: role, text: "words \(id)", at: began.addingTimeInterval(offset), endsTurn: endsTurn)
            }
            suite.expect(!PhoneFeed.goes(reply(1, at: -600), since: began, closedAt: nil),
                         "words written before the start never go, however late the transcript is read")
            suite.expect(PhoneFeed.goes(reply(2, at: 1), since: began, closedAt: nil),
                         "words written since do, before the first look too")
            suite.expect(!PhoneFeed.goes(reply(3, at: 5, endsTurn: true), since: began, closedAt: nil),
                         "the words a turn ends on are its end's")
            suite.expect(!PhoneFeed.goes(reply(4, at: 5), since: began, closedAt: began.addingTimeInterval(6))
                             && PhoneFeed.goes(reply(5, at: 7), since: began, closedAt: began.addingTimeInterval(6)),
                         "what came before an end that went is the end's")
            suite.expect(!PhoneFeed.goes(reply(6, at: 5, role: .user), since: began, closedAt: nil), "the person's own words never")
        }

        suite.run("phone approvals: the hint about pictures") {
            let origins = PhoneOrigins()
            func hook(_ session: String, _ prompt: String, event: String = "UserPromptSubmit") -> Data {
                (try? JSONSerialization.data(withJSONObject: ["hook_event_name": event, "session_id": session, "prompt": prompt,
                                                              "cwd": "/w"])) ?? Data()
            }
            let at = start
            suite.expect(PhoneHint.hint(for: hook("s1", "hi"), origins: origins, now: at) == nil, "nothing from the phone, no hint")
            origins.note(session: "s1", text: "  Show me\n\nthe  result ", at: at)
            suite.expect(PhoneHint.hint(for: hook("s2", "Show me the result"), origins: origins, now: at) == nil,
                         "another session's prompt isn't the one")
            suite.expect(PhoneHint.hint(for: hook("s1", "Show me the result", event: "Stop"), origins: origins, now: at) == nil,
                         "only the prompt hook")
            suite.expect(PhoneHint.hint(for: hook("s1", "Show me something else"), origins: origins, now: at) == nil,
                         "other words aren't the phone's")
            let hint = PhoneHint.hint(for: hook("s1", "Show me the\nresult"), origins: origins, now: at.addingTimeInterval(59))
            let reply = hint.map { PhoneHint.hookReply([$0]) }
            let answer = reply.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
            let output = answer?["hookSpecificOutput"] as? [String: Any]
            suite.expect(answer?.count == 1 && output?.count == 2 && output?["hookEventName"] as? String == "UserPromptSubmit"
                             && output?["additionalContext"] as? String == PhoneHint.text,
                         "the phone's prompt gets the hint as context: \(String(decoding: reply ?? Data(), as: UTF8.self))")
            suite.expect(PhoneHint.hint(for: hook("s1", "Show me the result"), origins: origins, now: at) == nil, "told once")
            origins.note(session: "s1", text: "late", at: at)
            suite.expect(!origins.take(session: "s1", prompt: "late", at: at.addingTimeInterval(61)) && origins.isEmpty,
                         "a minute on, it's forgotten")
            origins.note(session: "s1", text: "Look at this", at: at)
            suite.expect(origins.take(session: "s1", prompt: "[Image #1] Look at this [image #2]", at: at),
                         "pasted pictures' labels")
            origins.note(session: "s1", text: "Look", at: at)
            suite.expect(origins.take(session: "s1", prompt: "Look\n\n[Image: /tmp/a b.png]\n/tmp/c.png C:\\x\\d.png", at: at),
                         "pictures' paths after the words")
            origins.note(session: "s1", text: "Look", at: at)
            suite.expect(!origins.take(session: "s1", prompt: "Looks fine", at: at)
                             && !origins.take(session: "s1", prompt: "Look here /tmp/a.png", at: at),
                         "only paths may follow")
            origins.note(session: "s1", text: "Again  please", at: at)
            origins.note(session: "s2", text: "Again please", at: at)
            origins.forget(session: "s1", text: "Again please")
            suite.expect(!origins.take(session: "s1", prompt: "Again please", at: at)
                             && origins.take(session: "s2", prompt: "Again please", at: at),
                         "not typed after all: forgotten, the other session's kept")
            origins.note(session: "s1", text: "", at: at)
            suite.expect(origins.take(session: "s1", prompt: "[Image #1]", at: at), "pictures alone")
            suite.expect(PhoneOrigins.normalized(" a \t b\n") == "a b" && PhoneOrigins.withoutImageLabels("[Image #x] [Imag #1]")
                             == "[Image #x] [Imag #1]", "only whole labels go")
            for index in 0..<(PhoneOrigins.most + 5) { origins.note(session: "s\(index)", text: "x", at: at) }
            suite.expect(!origins.take(session: "s0", prompt: "x", at: at)
                             && origins.take(session: "s\(PhoneOrigins.most + 4)", prompt: "x", at: at),
                         "the oldest go past the limit")
            suite.expect(PhoneHint.isHint("\n" + PhoneHint.text + " ") && !PhoneHint.isHint("hi"), "the hint is known when it comes back")
            suite.expect(PhoneHint.text == cases["hint"] as? String, "the hint reads as on Windows and Linux (phone_cases.json)")
            // Told only while the phone gets the pictures the agent names.
            suite.expect(PhoneHint.goes(hideCode: false, previews: true, remote: false), "pictures go: the hint goes")
            suite.expect(!PhoneHint.goes(hideCode: true, previews: true, remote: false), "not with Don't send code on")
            suite.expect(!PhoneHint.goes(hideCode: false, previews: false, remote: false), "not with Show previews off")
            suite.expect(!PhoneHint.goes(hideCode: false, previews: true, remote: true), "not to a session on another host")
        }

        suite.run("phone approvals: model and effort picks (#497)") {
            let picks = cases["picks"] as? [String: Any] ?? [:]
            // A model is [id, name, detail, efforts, default effort]; an effort [id, name].
            func model(_ json: Any?) -> NewSessionModel {
                let row = json as? [Any] ?? []
                func at(_ index: Int) -> Any? { row.indices.contains(index) ? row[index] : nil }
                var model = NewSessionModel(id: at(0) as? String, name: at(1) as? String ?? "", detail: at(2) as? String)
                model.efforts = (at(3) as? [[String]] ?? []).map { NewSessionEffort(id: $0[0], name: $0[1]) }
                model.defaultEffort = at(4) as? String
                return model
            }
            let lists = (picks["lists"] as? [String: [Any]] ?? [:]).mapValues { $0.map(model) }
            func list(_ item: [String: Any]) -> [NewSessionModel] { lists[item["list"] as? String ?? ""] ?? [] }
            func picked(_ item: [String: Any]) -> NewSessionModel {
                let models = list(item)
                let index = item["model"] as? Int ?? -1
                return models.indices.contains(index) ? models[index] : NewSessionModel(id: "?", name: "?")
            }
            let modelCases = picks["models"] as? [[String: Any]] ?? []
            suite.expect(!modelCases.isEmpty && !lists.isEmpty, "phone_cases.json has model picks")
            for item in modelCases {
                let got = PhonePicks.models(list(item), last: item["last"] as? String,
                                            withDefault: item["withDefault"] as? Bool ?? true)
                let expected = (item["expect"] as? [[Any]] ?? []).map { "\($0[0] as? Int ?? -1)|\($0[1] as? String ?? "")" }
                suite.expect(got.map { "\($0.index)|\($0.title)" } == expected, "models: \(item["name"] ?? "")")
            }
            for item in picks["efforts"] as? [[String: Any]] ?? [] {
                let got = PhonePicks.efforts(picked(item), last: item["last"] as? String,
                                             withDefault: item["withDefault"] as? Bool ?? true)
                let expected = (item["expect"] as? [[String]] ?? []).map { "\($0[0])|\($0[1])" }
                suite.expect(got.map { "\($0.id)|\($0.title)" } == expected, "efforts: \(item["name"] ?? "")")
            }
            for item in picks["summaries"] as? [[String: Any]] ?? [] {
                suite.expect(PhonePicks.summary(picked(item), effort: item["effort"] as? String) == item["expect"] as? String,
                             "summary: \(item["expect"] ?? "")")
            }
            for item in picks["current"] as? [[String: Any]] ?? [] {
                let got = PhonePicks.current(list(item), running: item["running"] as? String, named: item["named"] as? String)
                suite.expect(got == item["expect"] as? String, "current: \(item["running"] ?? "none")")
            }
            for item in picks["commands"] as? [[String: Any]] ?? [] {
                let got = ClaudeModelCommands.typed(model: item["model"] as? String, effort: item["effort"] as? String)
                suite.expect(got == item["expect"] as? [String], "commands: \(item["model"] ?? "default") \(item["effort"] ?? "-")")
            }
            // Codex's thread settings carry only what was picked.
            let update = CodexSessionClient.settingsUpdate(thread: "t1", model: "gpt-5.5", effort: "high")
            suite.expect(update?["threadId"] as? String == "t1" && update?["model"] as? String == "gpt-5.5"
                             && update?["effort"] as? String == "high", "settings: model and effort")
            let effortOnly = CodexSessionClient.settingsUpdate(thread: "t1", model: nil, effort: "low")
            suite.expect(effortOnly != nil && effortOnly?["model"] == nil && effortOnly?["effort"] as? String == "low"
                             && effortOnly?["threadId"] as? String == "t1",
                         "settings: the effort alone")
            suite.expect(CodexSessionClient.settingsUpdate(thread: "t1", model: nil, effort: "no way") == nil,
                         "settings: nothing to set")
            // How Claude Code took a typed /model or /effort, read from its transcript.
            for item in picks["outcomes"] as? [[String: Any]] ?? [] {
                let text = (item["lines"] as? [String] ?? []).joined(separator: "\n")
                let got = ClaudeModelSwitch.outcome(text, command: item["command"] as? String ?? "",
                                                    expected: item["expected"] as? String)
                let word: String? = got.map { if case .switched = $0 { return "switched" } else { return "kept" } }
                suite.expect(word == item["expect"] as? String, "outcome: \(item["name"] ?? "")")
            }
            for item in picks["confirms"] as? [[String: Any]] ?? [] {
                suite.expect(ClaudeModelSwitch.confirms(waitingFor: item["waitingFor"] as? String,
                                                        openAsk: item["openAsk"] as? Bool ?? true,
                                                        hookAsks: item["hookAsks"] as? Bool ?? true) == item["expect"] as? Bool,
                             "confirms: \(item)")
            }
            for item in picks["screens"] as? [[String: Any]] ?? [] {
                suite.expect(ClaudeModelSwitch.asksToSwitch(screen: item["screen"] as? String ?? "") == item["expect"] as? Bool,
                             "screen: \(item["screen"] ?? "")")
            }
            for item in picks["hooks"] as? [[String: Any]] ?? [] {
                let settings = (item["settings"] as? [Any] ?? []).compactMap { try? JSONSerialization.data(withJSONObject: $0) }
                suite.expect(ClaudeModelSwitch.hookAsks(settings) == item["expect"] as? Bool, "hooks: \(item)")
            }
            suite.expect(!(picks["outcomes"] as? [Any] ?? []).isEmpty && !(picks["confirms"] as? [Any] ?? []).isEmpty,
                         "phone_cases.json has switch outcomes")
            // A PreModelSwitch hook may be set where Claude Code reads managed
            // settings too: the file and the .json drop-ins beside it.
            let managed = FileManager.default.temporaryDirectory.appending(path: "phone-managed-\(UUID().uuidString)")
            let dropIns = managed.appending(path: "managed-settings.d")
            try? FileManager.default.createDirectory(at: dropIns, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: managed) }
            let hook = #"{"hooks":{"PreModelSwitch":[{"hooks":[{"type":"command","command":"check"}]}]}}"#
            try? Data(hook.utf8).write(to: dropIns.appending(path: "20-models.json"))
            try? Data(hook.utf8).write(to: dropIns.appending(path: "notes.txt"))
            let files = ClaudeModelSwitch.settingsFiles(configHome: "/Users/me/.claude-work", cwd: "/w/app",
                                                        home: URL(fileURLWithPath: "/Users/me"), managed: managed)
            suite.expect(files.map(\.lastPathComponent) == ["settings.json", "settings.json", "settings.local.json",
                                                            "managed-settings.json", "20-models.json"],
                         "the account's, the project's, the managed file and its .json drop-ins: \(files.map(\.path))")
            suite.expect(ClaudeModelSwitch.hookAsks(files.compactMap { try? Data(contentsOf: $0) }),
                         "a hook in a drop-in counts")
            suite.expect(ClaudeModelSwitch.managedFolder.path == "/Library/Application Support/ClaudeCode",
                         "where Claude Code 2.1.318 reads managed settings on a Mac")
            // The next command waits for the dialog to close, never longer than it may take.
            var looks = 0
            suite.expect(ClaudeModelSwitch.waitUntil(tries: 5, pause: 0) { looks += 1; return looks == 3 } && looks == 3,
                         "a dialog still closing: the next command waits for it")
            looks = 0
            suite.expect(!ClaudeModelSwitch.waitUntil(tries: 4, pause: 0) { looks += 1; return false } && looks == 4,
                         "one that stays: it gives up after its looks")
            // A tap on an older step's button picks nothing (#497).
            var steps = PhonePickSteps()
            let claude = lists["claude"] ?? []
            let first = steps.offer(claude)
            let second = steps.offer(lists["codex"] ?? [])
            suite.expect(steps.pickModel(1, step: first) == nil, "another agent's model button answers nothing")
            suite.expect(steps.pickModel(1, step: second)?.id == "gpt-5.5", "the latest list's button picks from it")
            suite.expect(steps.pickModel(2, step: second) == nil, "a second tap on the same step answers nothing")
            let efforts = steps.offerEfforts(["low", "high"])
            suite.expect(!steps.pickEffort("low", step: second), "an effort tap needs the effort step")
            suite.expect(!steps.pickEffort("max", step: efforts), "an effort not offered answers nothing")
            suite.expect(steps.pickEffort("high", step: efforts) && steps.effort == "high", "the effort offered is picked")
            suite.expect(!steps.pickEffort("low", step: efforts), "and only once")
            steps.reset()
            suite.expect(steps.model == nil && !steps.pickEffort("high", step: efforts), "a new /new or an unlink drops it all")
            // What the phone started a session with is kept as New session keeps it.
            let suiteName = "com.openbar.tests.phone-picks"
            let defaults = UserDefaults(suiteName: suiteName)!
            defaults.removePersistentDomain(forName: suiteName)
            defer { defaults.removePersistentDomain(forName: suiteName) }
            NewSessionChoiceStore.save(NewSessionChoices(agent: "claude", background: true), for: "/w/app", defaults)
            NewSessionChoiceStore.remember(agent: "codex", model: "gpt-5.5", effort: "high", for: "/w/app", defaults)
            let kept = NewSessionChoiceStore.load("/w/app", defaults)
            suite.expect(kept?.agent == "codex" && kept?.models?["codex"] == "gpt-5.5"
                             && kept?.efforts?["codex|gpt-5.5"] == "high" && kept?.background == true,
                         "the folder keeps the pick and its other choices")
            suite.expect(NewSessionChoiceStore.lastModel(agent: "codex", path: "/w/other", defaults) == "gpt-5.5"
                             && NewSessionChoiceStore.lastEffort(agent: "codex", model: "gpt-5.5", path: "/w/other", defaults) == "high",
                         "another folder offers the last of all first")
            NewSessionChoiceStore.remember(agent: "claude", model: "", effort: nil, for: "/w/app", defaults)
            suite.expect(NewSessionChoiceStore.lastModel(agent: "claude", path: "/w/app", defaults) == ""
                             && NewSessionChoiceStore.load("/w/app", defaults)?.efforts?["claude|"] == nil,
                         "a model with no effort keeps none")
        }

        suite.run("away notifications: channel payloads") {
            func canonical(_ value: Any) -> String {
                (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed]))
                    .map { String(decoding: $0, as: UTF8.self) } ?? "?"
            }
            var checked: Set<String> = []
            for item in cases["channelPayloads"] as? [[String: Any]] ?? [] {
                let name = item["name"] as? String ?? "?"
                let json = item["notice"] as? [String: Any] ?? [:]
                let notice = AwayNotice(kind: AwayNotice.Kind(rawValue: json["kind"] as? String ?? "") ?? .request,
                                        event: AwayEvent(rawValue: json["event"] as? String ?? ""),
                                        agent: json["agent"] as? String ?? "", project: json["project"] as? String ?? "",
                                        session: json["session"] as? String ?? "", summary: json["summary"] as? String ?? "",
                                        detail: json["detail"] as? String, outcome: json["outcome"] as? String,
                                        silent: json["silent"] as? Bool ?? false)
                let channel = item["channel"] as? String ?? ""
                let got: [String: Any]
                switch AwayChannelKind(rawValue: channel) {
                case .discord: got = AwayPayloads.discord(notice)
                case nil:
                    suite.expect(false, "payload \(name): a channel Openbar doesn't have, \(channel)")
                    continue
                }
                checked.insert(channel)
                let want = item["expect"] ?? [:]
                suite.expect(canonical(got) == canonical(want), "payload \(name)\n\(canonical(got))\n\(canonical(want))")
            }
            for kind in AwayChannelKind.allCases {
                suite.expect(checked.contains(kind.rawValue), "a case for \(kind.rawValue)")
            }
            suite.expect(AwayPayloads.discordMessage(URL(string: "https://discord.com/api/webhooks/1/abc?thread_id=9&wait=false")!, "42").absoluteString
                         == "https://discord.com/api/webhooks/1/abc/messages/42?thread_id=9"
                         && AwayPayloads.discordMessage(URL(string: "https://discord.com/api/webhooks/1/abc")!, "42").absoluteString
                         == "https://discord.com/api/webhooks/1/abc/messages/42",
                         "a post is edited where it is, in its thread too")
            suite.expect(!AwayChannelSecret().complete(.discord), "Discord needs a webhook address")
            suite.expect(AwayChannelSecret(url: "ftp://x.y/z").complete(.discord) == false
                         && AwayChannelSecret(url: "https://").complete(.discord) == false
                         && AwayChannelSecret(url: " https://discord.com/api/webhooks/1/abc ").complete(.discord),
                         "only web addresses")
            suite.expect(AwayChannelSecret.decode(AwayChannelSecret(url: "https://a.b/c").text)?.url == "https://a.b/c"
                         && AwayChannelSecret.decode(#"{"key":"K","server":"https://a.b","url":"https://c.d/e"}"#)?.url
                         == "https://c.d/e", "secrets read back, old fields passed over")

            // A channel this build doesn't have keeps the rest of the list.
            let suiteName = "com.openbar.tests.away-channels"
            let defaults = UserDefaults(suiteName: suiteName)!
            defaults.removePersistentDomain(forName: suiteName)
            defer { defaults.removePersistentDomain(forName: suiteName) }
            defaults.set(#"[{"kind":"bark","enabled":true,"events":["permission"],"hideCode":false},"#
                         + #"{"kind":"discord","enabled":false,"events":["finished"],"hideCode":true},"#
                         + #"{"kind":"discord","enabled":true,"events":[],"hideCode":false}]"#,
                         forKey: DefaultsKey.notchSessionsAwayChannels)
            let loaded = AwayChannelSettings.load(defaults)
            suite.expect(loaded.count == 1 && loaded.first?.kind == .discord && loaded.first?.enabled == false
                         && loaded.first?.eventSet == [.finished] && loaded.first?.hideCode == true,
                         "unknown kinds passed over, one Discord kept: \(loaded)")
            defaults.set("not json", forKey: DefaultsKey.notchSessionsAwayChannels)
            suite.expect(AwayChannelSettings.load(defaults).isEmpty, "unreadable list")
        }

        suite.run("phone approvals: the phone answers what its message showed") {
            let gate = PermissionInspectionGate()
            // Too long to read whole on the island without its viewer.
            let long = String(repeating: "a", count: PermissionContent.previewLimit + 10)
            let content = PermissionContent(full: long, complete: true, originalLength: long.unicodeScalars.count)
            let p = ClaudePermission(requestID: "r", tool: "Bash", summary: nil, detail: content.preview, content: content,
                                     offersAlways: false, since: start)
            let revision = content.revision(p)
            suite.expect(!gate.allows("s", p, revision: revision, token: nil), "the island needs the full command opened")
            suite.expect(gate.allows("s", p, revision: revision, token: nil, origin: .phone), "the phone allows what it showed")
            suite.expect(!gate.allows("s", p, revision: "other", token: nil, origin: .phone), "a changed request is never allowed")
            suite.expect(!gate.allows("s", p, revision: nil, token: nil, origin: .phone), "no revision, no allow")
            let partial = PermissionContent(full: "rm", complete: false, originalLength: nil)
            let q = ClaudePermission(requestID: "q", tool: "Bash", summary: nil, detail: partial.preview, content: partial,
                                     offersAlways: false, since: start)
            suite.expect(!gate.allows("s", q, revision: partial.revision(q), token: nil, origin: .phone),
                         "a command Openbar could not read whole is not allowed from the phone either")
            let none = ClaudePermission(requestID: "n", tool: "Bash", summary: nil, offersAlways: false, since: start)
            suite.expect(!gate.allows("s", none, revision: nil, token: nil, origin: .phone), "a request without content is not allowed")
        }

        suite.run("phone approvals: denials say they came from the phone") {
            func message(_ data: Data) -> String? {
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                return ((json?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any])?["message"] as? String
            }
            suite.expect(message(ClaudeHookMessage.reply(.deny, suggestions: nil, origin: .phone)) == ClaudeHookMessage.phoneDenyMessage,
                         "deny")
            suite.expect(message(ClaudeHookMessage.reply(.deny, suggestions: nil, input: ["questions": []], origin: .phone))
                         == ClaudeHookMessage.phoneSkipMessage, "skip")
            suite.expect(message(ClaudeHookMessage.reply(.deny, suggestions: nil, approved: ["plan": "x"], origin: .phone))
                         == ClaudeHookMessage.phonePlanDenyMessage, "plan")
            suite.expect(message(ClaudeHookMessage.reply(.deny, suggestions: nil)) == ClaudeHookMessage.denyMessage, "island unchanged")
        }

        suite.run("phone approvals: answers on the session page and reply targets") {
            let plan = ClaudePermission(requestID: "p", tool: ClaudeToolSummary.planTool, summary: nil, offersAlways: false, since: start)
            var question = ClaudePermission(requestID: "q", tool: ClaudeQuestion.tool, summary: nil, offersAlways: false, since: start)
            question.questions = [ClaudeQuestion(question: "Q?", header: nil, options: [], multiSelect: false)]
            let bash = ClaudePermission(requestID: "b", tool: "Bash", summary: "ls", offersAlways: true, since: start)
            let verdicts: [(ClaudePermission?, ClaudeHookMessage.Decision, ClaudePhoneAnswer.Verdict)] = [
                (bash, .allow, .allowed), (bash, .allowAlways, .always), (bash, .deny, .denied),
                (plan, .allow, .planApproved), (plan, .approvePlan(.auto), .planApproved), (plan, .deny, .keptPlanning),
                (question, .deny, .skipped), (question, .answer(["Q?": ["x"]]), .answered), (nil, .deny, .denied),
            ]
            for (p, decision, verdict) in verdicts {
                let entry = ClaudePhoneAnswer(p, request: p?.requestID ?? "x", decision: decision, at: start)
                suite.expect(entry.verdict == verdict, "\(p?.tool ?? "none") \(decision) → \(verdict)")
            }
            let log = PhoneAnswerLog()
            log.add(ClaudePhoneAnswer(bash, request: "b", decision: .allow, at: start), to: "s-web")
            let decorated = log.decorate([session(["project": "web"]), session(["project": "api"])])
            suite.expect(decorated[0].phoneAnswers.count == 1 && decorated[1].phoneAnswers.isEmpty, "answers go to their session")
            log.prune(listed: [], now: start.addingTimeInterval(601))
            suite.expect(log.decorate([session(["project": "web"])])[0].phoneAnswers.isEmpty, "a session long gone is forgotten")

            let idle = session(["project": "web"])
            var waiting = session(["project": "api"], asks: [bash])
            waiting.phase = .waitingPermission
            suite.expect(PhoneReplyTarget.session(replyingTo: "s-api", sessions: [idle, waiting]) == "s-api", "a reply goes where it points")
            suite.expect(PhoneReplyTarget.session(replyingTo: "gone", sessions: [idle]) == nil, "never to a session that left")

            var answered = session(["project": "web"])
            answered.phoneAnswers = [ClaudePhoneAnswer(bash, request: "b", decision: .deny, at: start)]
            suite.expect(PhoneOutcome.ended("b", in: answered) == .denied, "answered through another channel says so")
            suite.expect(PhoneOutcome.ended("x", in: answered) == .answeredElsewhere, "else it was the computer")
            suite.expect(PhoneOutcome.ended("b", in: nil) == .gone, "a session that left")
        }
    }
}
