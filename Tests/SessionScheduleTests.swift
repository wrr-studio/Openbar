// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Start a session later, and queue a prompt for when a turn ends (#512):
/// the same cases as the tests in windows/src-tauri/src/sessions/scheduled.rs.
enum SessionScheduleTests {
    typealias S = SessionSchedule

    static func session(_ id: String, _ phase: ClaudeSessionPhase, turnStarted: Date? = nil) -> ClaudeSession {
        ClaudeSession(id: id, pid: 4242, cwd: "/x/shop", project: "shop", name: "shop",
                      host: .tmux(ClaudeTmuxPane(tmux: "/tmp/t,42,0", pane: "%1")!), phase: phase,
                      phaseSince: Date(timeIntervalSince1970: 0), turnStarted: turnStarted,
                      timeline: [], subagents: [], tokens: AgentTokens(), cost: 0, hooked: true)
    }

    static let replies: (ClaudeSession) -> Bool = { _ in true }
    static let noReplies: (ClaudeSession) -> Bool = { _ in false }

    static func request(_ prompt: String = "fix the tests", background: Bool = true) -> S.StartRequest {
        S.StartRequest(folder: "/x/shop", configHome: "/x/.claude-work", prompt: prompt, background: background,
                       agent: "codex", model: "gpt-6-luna", effort: "low", worktree: true, worktreeName: "later",
                       safeCommands: ["npm test"])
    }

    static func run(_ suite: TestSuite) {
        suite.run("later: a start goes at its time with every choice") {
            var s = S()
            let id = s.add(request(), at: 100, limitReset: false, now: 0)
            suite.expect(id != nil, "added")
            suite.expect(s.step([], now: 99, takesReplies: replies).isEmpty, "not before its time")
            let due = s.step([], now: 100, takesReplies: replies)
            suite.expect(due.starts == [id!], "due at its time")
            suite.expect(s.start(id!)?.request == request(), "with every choice kept")
            suite.expect(s.start(id!)?.state == .starting, "and starting")
            suite.expect(s.step([], now: 101, takesReplies: replies).isEmpty, "only once")
            s.started(id!, failure: nil)
            suite.expect(s.starts.isEmpty, "gone once started")
        }

        suite.run("later: when limits reset is the plan's, Grok's too") {
            let now = Date(timeIntervalSince1970: 1_000_000)
            func window(_ id: String, _ kind: AgentLimitWindow.Kind, _ percent: Double, _ resets: TimeInterval) -> AgentLimitWindow {
                AgentLimitWindow(id: id, kind: kind, minutes: nil, scope: nil, usedPercent: percent, resetsAt: now.addingTimeInterval(resets))
            }
            let week = window("grok.weekly", .weekly, 40, 500)
            let money = AgentLimitWindow.spending(id: AgentGrokServer.payAsYouGo, used: 50, limit: 50, resetsAt: now.addingTimeInterval(900))!
            suite.expect(S.accountReset([week, money], now: now, anyWindow: true) == now.addingTimeInterval(500),
                         "Grok's week, never its limit in money")
            suite.expect(S.accountReset([week], now: now) == nil, "a week not spent is no session's reset")
            suite.expect(S.accountReset([money], now: now, anyWindow: true) == nil, "money alone resets no plan")
            suite.expect(S.accountReset([window("s", .session, 10, 100), window("w", .weekly, 100, 700)], now: now)
                         == now.addingTimeInterval(700), "a spent week is waited for")
        }

        suite.run("later: a start long past its time asks instead") {
            var s = S()
            let late = s.add(request(), at: 100, limitReset: false, now: 0)!
            let soon = s.add(request(), at: 1_000, limitReset: false, now: 0)!
            suite.expect(s.step([], now: 100 + S.grace - 1, takesReplies: replies).starts == [late],
                         "just past its time still goes")
            var asleep = S()
            let missed = asleep.add(request(), at: 100, limitReset: false, now: 0)!
            suite.expect(asleep.step([], now: 100 + S.grace + 1, takesReplies: replies).isEmpty, "never by surprise")
            suite.expect(asleep.start(missed)?.state == .missed, "it asks")
            suite.expect(asleep.update(missed, at: 5_000, limitReset: false, prompt: "again"), "edit makes it wait")
            suite.expect(asleep.start(missed)?.state == .waiting, "waiting again")
            suite.expect(s.start(soon)?.state == .waiting, "the other one waits")
        }

        suite.run("later: starts and prompts survive a restart") {
            var s = S()
            let waiting = s.add(request(), at: 500, limitReset: true, now: 0)!
            let going = s.add(request(), at: 10, limitReset: false, now: 0)!
            _ = s.step([], now: 10, takesReplies: replies)
            let working = session("s1", .generating)
            let queued = s.queue(working, text: "then the docs", now: 0)!
            let sending = s.queue(session("s2", .finished), text: "and this", now: 0)!
            _ = s.step([working, session("s2", .finished)], now: 11, takesReplies: replies)
            let back = S(data: s.encoded())
            suite.expect(back.start(waiting)?.limitReset == true && back.start(waiting)?.state == .waiting, "a start waits")
            suite.expect(back.start(going)?.state == .missed, "one going when Openbar quit asks, never twice")
            suite.expect(back.prompts.first { $0.id == queued }?.state == .waiting, "a queued prompt waits")
            let unknown = back.prompts.first { $0.id == sending }
            suite.expect(unknown?.state == .unsent && unknown?.reason == "unknown", "one on its way is kept unsent")
            suite.expect(S(data: Data("not json".utf8)).starts.isEmpty, "an unreadable file starts empty")
        }

        suite.run("later: a setup has a row until its session starts") {
            var s = S()
            let made = S.Setup(worktree: "/x/shop/.openbar/worktrees/fix", name: "fix", folder: "/x/shop/.openbar/worktrees/fix",
                               base: "abc", command: "npm ci", copied: [".env"], copiedCount: 1, began: 5)
            let id = s.setUp(nil, request(), made, now: 5)
            suite.expect(s.start(id)?.state == .settingUp, "it is set up first")
            suite.expect(s.takeNow(id) == nil && s.step([], now: 6, takesReplies: replies).isEmpty, "not before it ended")
            s.setupSaid(id, "added 3")
            suite.expect(s.setupEnded(id, code: 1), "its row is there")
            suite.expect(s.start(id)?.state == .setupFailed && s.start(id)?.setup?.code == 1
                         && s.start(id)?.setup?.output == "added 3", "a failure asks, with its output")
            suite.expect(!s.update(id, at: 9, limitReset: false, prompt: "x"), "nothing to edit")
            suite.expect(s.setUpAgain(id, now: 7)?.setup?.output == "", "Try again starts clean")
            suite.expect(s.setUpAgain(id, now: 7) == nil, "once at a time")
            // Openbar quit meanwhile: it asks, with the worktree still known.
            var back = S(data: s.encoded())
            suite.expect(back.start(id)?.state == .setupFailed && back.start(id)?.reason == S.SetupProblem.interrupted.rawValue
                         && back.start(id)?.setup?.worktree == made.worktree, "an interrupted setup asks")
            suite.expect(back.takeNow(id) != nil, "Start anyway")
            back.started(id, failure: "unavailable")
            suite.expect(back.start(id)?.setup != nil && back.cancel(id), "and the worktree is still known")
        }

        suite.run("later: a scheduled start is set up on its own row") {
            var s = S()
            let id = s.add(request(), at: 10, limitReset: false, now: 0)!
            _ = s.step([], now: 10, takesReplies: replies)
            suite.expect(s.setUp(id, request(), S.Setup(command: "npm ci"), now: 11) == id && s.starts.count == 1, "the same row")
            suite.expect(s.setupEnded(id, code: 0) && s.start(id)?.state == .starting, "then it starts")
            let other = s.setUp(nil, request(), S.Setup(missed: [".env"]), problem: .copy, now: 12)
            suite.expect(s.start(other)?.state == .setupFailed, "a file that couldn't be copied asks before the command")
            let third = s.setUp(nil, request(), S.Setup(command: "npm ci"), now: 13)
            suite.expect(s.cancel(third) && !s.setupEnded(third, code: 0), "cancelled while it runs: its end finds no row")
        }

        suite.run("later: a queued prompt waits for the turn to end, past asks") {
            var s = S()
            var working = session("s1", .generating)
            let id = s.queue(working, text: "next", now: 0)!
            suite.expect(s.step([working], now: 1, takesReplies: replies).prompts.isEmpty, "not while it works")
            working.phase = .waitingPermission
            suite.expect(s.step([working], now: 2, takesReplies: replies).prompts.isEmpty, "not past a permission")
            working.phase = .waitingInput
            suite.expect(s.step([working], now: 3, takesReplies: replies).prompts.isEmpty, "not past a question")
            working.phase = .limited
            suite.expect(s.step([working], now: 4, takesReplies: replies).prompts.isEmpty, "not while limited")
            working.phase = .background
            let due = s.step([working], now: 5, takesReplies: replies)
            suite.expect(due.prompts == [S.Send(id: id, session: "s1", text: "next")],
                         "a command left running is an ended turn")
        }

        suite.run("later: several go one turn apart, in order") {
            var s = S()
            var done = session("s1", .finished, turnStarted: Date(timeIntervalSince1970: 1))
            let a = s.queue(done, text: "one", now: 0)!
            _ = s.queue(done, text: "two", now: 0)
            suite.expect(s.step([done], now: 10, takesReplies: replies).prompts.map(\.text) == ["one"], "the oldest first")
            suite.expect(s.step([done], now: 10.5, takesReplies: replies).prompts.isEmpty,
                         "the next waits while one is on its way")
            s.sent(a, refusal: nil, now: 12)
            suite.expect(s.step([done], now: 13, takesReplies: replies).prompts.isEmpty,
                         "and for the turn it began")
            var working = done
            working.phase = .generating
            working.turnStarted = Date(timeIntervalSince1970: 10.04)
            suite.expect(s.step([working], now: 14, takesReplies: replies).prompts.isEmpty, "not while it works")
            done = working
            done.phase = .finished
            suite.expect(s.step([done], now: 20, takesReplies: replies).prompts.map(\.text) == ["two"],
                         "then the next, a moment after that turn")
        }

        suite.run("later: the next goes anyway when no turn ever shows") {
            var s = S()
            let done = session("s1", .finished)
            let a = s.queue(done, text: "one", now: 0)!
            _ = s.queue(done, text: "two", now: 0)
            _ = s.step([done], now: 1, takesReplies: replies)
            s.sent(a, refusal: nil, now: 1)
            suite.expect(s.step([done], now: 1 + S.turnShowsWithin - 1, takesReplies: replies).prompts.isEmpty, "waits")
            suite.expect(s.step([done], now: 1 + S.turnShowsWithin + 1, takesReplies: replies).prompts.count == 1,
                         "then goes")
        }

        suite.run("later: a prompt whose session ended is kept unsent") {
            var s = S()
            let working = session("s1", .generating)
            let id = s.queue(working, text: "keep me", now: 0)!
            _ = s.step([working], now: 1, takesReplies: replies)
            suite.expect(s.step([], now: 2, takesReplies: replies).prompts.isEmpty, "a moment's absence")
            suite.expect(s.prompts[0].state == .waiting, "isn't an end yet")
            _ = s.step([], now: 1 + S.missingFor + 1, takesReplies: replies)
            suite.expect(s.prompts[0].state == .unsent && s.prompts[0].reason == "ended", "then it's kept unsent")
            suite.expect(s.prompts[0].text == "keep me" && s.prompts[0].project == "shop", "with its words and project")
            suite.expect(s.step([session("s1", .idle)], now: 100, takesReplies: replies).prompts.isEmpty,
                         "never sent by itself afterwards")
            suite.expect(s.remove(id), "removed by hand")

            var ended = S()
            var gone = session("s2", .generating)
            _ = ended.queue(gone, text: "keep me", now: 0)
            gone.phase = .finished
            gone.ended = Date(timeIntervalSince1970: 1)
            _ = ended.step([gone], now: 1, takesReplies: replies)
            suite.expect(ended.prompts[0].state == .unsent, "an agent that exited leaves it unsent at once")
        }

        suite.run("later: a resting session nothing can be typed into leaves it unsent") {
            var s = S()
            var working = session("s1", .generating)
            _ = s.queue(working, text: "keep me", now: 0)
            _ = s.step([working], now: 1, takesReplies: noReplies)
            _ = s.step([working], now: 100, takesReplies: noReplies)
            suite.expect(s.prompts[0].state == .waiting, "waits while it works")
            working.phase = .finished
            _ = s.step([working], now: 110, takesReplies: noReplies)
            suite.expect(s.prompts[0].state == .waiting, "a moment's grace at rest")
            _ = s.step([working], now: 100 + S.missingFor + 1, takesReplies: noReplies)
            suite.expect(s.prompts[0].state == .unsent && s.prompts[0].reason == "unreachable", "then unsent")
        }

        suite.run("later: a refused reply is unsent, a busy one waits again") {
            var s = S()
            let done = session("s1", .idle)
            let a = s.queue(done, text: "a", now: 0)!
            _ = s.step([done], now: 1, takesReplies: replies)
            s.sent(a, refusal: "waiting", now: 1)
            suite.expect(s.prompts[0].state == .waiting, "a question came up: it waits again")
            _ = s.step([done], now: 2, takesReplies: replies)
            s.sent(a, refusal: "unreachable", now: 2)
            suite.expect(s.prompts[0].state == .unsent && s.prompts[0].reason == "unreachable", "kept, never dropped")
        }

        suite.run("later: edits and removals wait for a send under way") {
            var s = S()
            let done = session("s1", .idle)
            let a = s.queue(done, text: "a", now: 0)!
            suite.expect(s.edit(a, text: "b") && s.prompts[0].text == "b", "edited while it waits")
            suite.expect(!s.edit(a, text: "   "), "never emptied")
            _ = s.step([done], now: 1, takesReplies: replies)
            suite.expect(!s.edit(a, text: "c") && !s.remove(a), "not while it goes")
            suite.expect(s.queue(done, text: "  ", now: 0) == nil, "empty prompts are not queued")
        }

        suite.run("later: times, the reset and what shows") {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
            let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 18, minute: 20))!
            let first = S.firstPick(now: now, calendar: calendar)
            suite.expect(first.day == .today && first.hour == 19 && first.minute == 0, "the next full hour")
            let late = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 23, minute: 10))!
            suite.expect(S.firstPick(now: late, calendar: calendar).day == .tomorrow, "tomorrow after 23:00")
            let tomorrow = S.date(day: .tomorrow, hour: 9, minute: 30, now: now, calendar: calendar)
            suite.expect(calendar.component(.day, from: tomorrow) == 16 && calendar.component(.hour, from: tomorrow) == 9,
                         "tomorrow at a time")
            suite.expect(S.pick(of: tomorrow, now: now, calendar: calendar).day == .tomorrow, "read back for Edit")
            suite.expect(S.wrap(-1, size: 24) == 23 && S.wrap(60, size: 60) == 0, "the clock comes round")
            suite.expect(S.project(of: "C:\\code\\shop\\") == "shop" && S.project(of: "/x/app") == "app",
                         "project names from either separator")
            suite.expect(S.line("  first\nsecond") == "first", "a row shows the first line")
            let working = session("s1", .generating)
            suite.expect(S.offersSendWhenDone(working, hasText: true, hasImages: false), "Send when done while it works")
            suite.expect(!S.offersSendWhenDone(working, hasText: true, hasImages: true), "words only")
            suite.expect(!S.offersSendWhenDone(session("s1", .finished), hasText: true, hasImages: false), "not at rest")
        }
    }
}
