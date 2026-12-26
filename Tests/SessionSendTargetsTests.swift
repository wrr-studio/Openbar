// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Who a screenshot can go to, and who is picked in advance (#659).
enum SessionSendTargetsTests {
    private static func session(_ id: String, _ phase: ClaudeSessionPhase = .finished, at: TimeInterval = 0,
                                project: String? = nil, provider: ClaudeSessionProvider = .claude) -> ClaudeSession {
        var session = ClaudeSession(id: id, pid: 7, cwd: "/x/\(project ?? id)", project: project ?? id, name: id,
                                    host: .terminal(tty: "/dev/ttys001"), phase: phase,
                                    phaseSince: Date(timeIntervalSinceReferenceDate: at), turnStarted: nil,
                                    timeline: [], subagents: [], tokens: AgentTokens(), cost: 0, hooked: true)
        session.provider = provider
        return session
    }

    static func run(_ suite: TestSuite) {
        suite.run("send to session: who is listed") {
            var ended = session("ended", at: 90)
            ended.ended = Date()
            var hidden = session("hidden", at: 80)
            hidden.quiet = SessionQuiet.State(mode: .hide, byFolder: false)
            var active = session("active", at: 1)
            active.lastActive = Date(timeIntervalSinceReferenceDate: 100)
            let targets = SessionSendTargets.targets([session("old", at: 10), ended, hidden, session("b", at: 20),
                                                      session("a", at: 20), active, session("asks", .waitingPermission, at: 30)])
            suite.expect(targets.map(\.id) == ["active", "asks", "a", "b", "old"],
                         "newest work first, without ended and hidden ones: \(targets.map(\.id))")
            suite.expect(targets.filter { $0.block == .asking }.map(\.id) == ["asks"], "one that asks something says so")
        }

        suite.run("send to session: who is picked in advance") {
            let targets = SessionSendTargets.targets([session("a", at: 40), session("b", at: 30), session("c", at: 20),
                                                      session("asks", .waitingPermission, at: 50)])
            let pick = { SessionSendTargets.pickedInAdvance(targets, open: $0, captured: $1) }
            suite.expect(pick("c", ["b"]) == "c", "the page that was open, before the captured window")
            suite.expect(pick(nil, ["b"]) == "b", "the captured window's, before the last at work")
            suite.expect(pick(nil, ["c", "b"]) == "b", "two in one project: the last at work of them")
            suite.expect(pick(nil, ["asks", "c"]) == "c", "of two, the one that can take it")
            suite.expect(pick("asks", []) == "asks", "its page open, one that asks is picked and says so")
            suite.expect(pick(nil, []) == "a", "else the last at work that asks nothing")
            suite.expect(pick("gone", ["gone"]) == "a", "one that left is passed over")
            suite.expect(SessionSendTargets.pickedInAdvance([], open: "a", captured: ["a"]) == nil, "none to pick")
        }

        suite.run("send to session: typing and the arrow keys") {
            let targets = SessionSendTargets.targets([session("Zażółć koszyk", at: 3, project: "shop"),
                                                      session("Rate limits", at: 2, project: "api", provider: .codex),
                                                      session("docs", at: 1)])
            let filter = { SessionSendTargets.filter(targets, typed: $0) { $0.name }.map(\.id) }
            suite.expect(filter("") == targets.map(\.id) && filter("  ") == targets.map(\.id), "nothing typed, all of them")
            suite.expect(filter("zazolc") == ["Zażółć koszyk"], "without the accents")
            suite.expect(filter("api rate") == ["Rate limits"] && filter("codex") == ["Rate limits"], "by project and agent too")
            suite.expect(filter("shop rate").isEmpty, "every word has to be there")
            let step = { SessionSendTargets.step(targets, from: $0, by: $1, extra: ["new"]) }
            suite.expect(step("Zażółć koszyk", 1) == "Rate limits" && step("docs", 1) == "new", "down, to New session last")
            suite.expect(step("new", 1) == "new" && step("Zażółć koszyk", -1) == "Zażółć koszyk", "it stops at the ends")
            suite.expect(step(nil, 1) == "Zażółć koszyk" && step(nil, -1) == "new", "from nothing, the nearer end")
        }
    }
}
