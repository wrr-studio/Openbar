// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

import AppKit

/// The way a session's request takes through the island, in the production
/// methods with a controlled clock, front app and sessions (#594): over
/// another app it is told of in a notice, on whichever desktop the terminal
/// is, and at the desktop the island opens on it.
enum NotchHeldRequestTests {
    typealias DispatchQueue = NotchScreenRefreshContract.DispatchQueue
    struct App { let bundleIdentifier: String? }
    enum NSWorkspace {
        static let shared = Workspace()
        final class Workspace { var frontmostApplication: App? }
    }
    enum Bundle { static let main = App(bundleIdentifier: "com.openbar.tests.held") }
    enum AssistiveKeyboard { static let bundleID = "com.apple.inputmethod.AssistiveControl" }
    enum SessionQuiet {
        struct Hours { static func load() -> Hours { Hours() } }
        static func mayInterrupt(_ session: ClaudeSession, permission: Bool, hours: Hours = .load()) -> Bool {
            session.quiet == nil
        }
    }
    enum SessionsMenuBar {
        static let shared = Panel()
        final class Panel { var panelShown = false }
    }
    enum ClaudeSessionService {
        static let shared = Sessions()
        final class Sessions {
            var sessions: [ClaudeSession] = []
            var focusedID: String?
            func focus(_ id: String?) { focusedID = id }
            func displayName(_ session: ClaudeSession) -> String { "name-" + session.id }
        }
    }
    /// The terminals answer at once unless a test holds their answer.
    enum SessionAlerts {
        static let shared = Terminals()
        final class Terminals {
            var inFront: Set<String> = []
            var holds = false
            var held: [() -> Void] = []
            var asked = 0
            func unseen(_ sessions: [ClaudeSession], then answer: @escaping (Set<String>) -> Void) {
                asked += 1
                let visible = Set(sessions.map(\.id)).subtracting(inFront)
                if holds { held.append { answer(visible) } } else { answer(visible) }
            }
        }
    }
    enum NotchAwayCard {
        static let shared = Card()
        final class Card {
            var lines: [NotchAway.Line] = []
            var isShown: Bool { !lines.isEmpty }
        }
    }
    enum NotchAwayWatcher {
        static let shared = Watcher()
        final class Watcher { var returning = false }
    }
    enum IslandNoticeService {
        static let shared = Board()
        final class Board { var items: [IslandNotice] = [] }
    }
    enum IslandNoticeStyle {
        static func symbol(_ notice: IslandNotice) -> String { "questionmark" }
        static func rgb(_ notice: IslandNotice) -> NotchArtworkTint? { nil }
    }
    class State {
        var running = true, suspended = false, hiddenInFullscreen = false, expanded = false
        /// Hidden until hover, and whether it comes into view for a notice then.
        var hiddenUntilHover = false, hiddenShowsActivity = false
        /// A message held open, and a capture or a drop over the closed island.
        var noticeExpanded = false, capturing = false
        var showsSystemFeedback: Bool {
            running && !suspended && !hiddenInFullscreen && (!hiddenUntilHover || hiddenShowsActivity)
        }
        var noticeCanPresent: Bool { !expanded && !capturing }
        func set(_ state: ReferenceWritableKeyPath<State, Bool>, _ value: Bool) { self[keyPath: state] = value }
        var selected = NotchModule.music
        var autoExpands = true, routesSessions = true, noticesAccepted = true
        var sessionPresentingAllowed = false
        var sessionPresentingWork: DispatchWorkItem?
        var sessionAttention = NotchSessionAttention()
        var heldRequests: [String: NotchSessionAttention.Request] = [:]
        var heldRequestsWork: DispatchWorkItem?
        var heldRequestsRetry: DispatchWorkItem?
        var heldQuestions: Set<String> = []
        /// The notice up now, and every one shown.
        var notice: NotchNotice?
        var notices: [NotchNotice] = []
        var openings = 0
        func open(_ module: NotchModule, takeFocus: Bool, automatic: Bool) {
            openings += 1; expanded = true; selected = module
        }
        @discardableResult
        func show(_ notice: NotchNotice) -> Bool {
            guard noticesAccepted, showsSystemFeedback else { return false }
            self.notice = notice
            notices.append(notice)
            return true
        }
    }

    static func run(_ suite: TestSuite) {
        suite.run("held requests are told of over another app (#594)") { overAnotherApp(suite) }
        suite.run("held requests stay quiet when they are seen or can't show") { quiet(suite) }
        suite.run("held requests wait for an island at something else") { busyIsland(suite) }
        suite.run("held requests are named once") { once(suite) }
        suite.run("requests at the desktop open the island") { atTheDesktop(suite) }
        suite.run("a script's question waits for the island too") { questions(suite) }
    }

    static func fixture(front: String?) -> Service {
        DispatchQueue.main = NotchScreenRefreshContract.Scheduler()
        NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: front)
        ClaudeSessionService.shared.sessions = []
        ClaudeSessionService.shared.focusedID = nil
        SessionsMenuBar.shared.panelShown = false
        NotchAwayCard.shared.lines = []
        NotchAwayWatcher.shared.returning = false
        IslandNoticeService.shared.items = []
        SessionAlerts.shared.inFront = []
        SessionAlerts.shared.asked = 0
        SessionAlerts.shared.holds = false
        SessionAlerts.shared.held = []
        let service = Service()
        service.syncSessionPresenting()
        DispatchQueue.main.advance(1)
        return service
    }

    static func asks(_ id: String, _ request: String? = "r1") -> ClaudeSession {
        NotchSessionAttentionTests.session(id, .waitingPermission, request: request)
    }

    /// The sessions as the service publishes them, and the event that comes with them.
    static func publish(_ sessions: [ClaudeSession], to service: Service, event: String? = nil) {
        ClaudeSessionService.shared.sessions = sessions
        if let event { service.showSessionEvent(.needsPermission(id: event, tool: "Bash")) }
        service.syncPendingSessions()
    }

    static func bring(_ app: String?, to service: Service) {
        NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: app)
        service.syncSessionPresenting()
    }

    static func overAnotherApp(_ suite: TestSuite) {
        // The terminal is on another desktop, and TextEdit is in front on this one.
        let service = fixture(front: "com.apple.TextEdit")
        publish([asks("a")], to: service, event: "a")
        DispatchQueue.main.advance(1)
        suite.expect(service.notices.map(\.sessionID) == ["a"] && service.notices.first?.title == "name-a",
                     "a request over another app shows one notice, on its session: \(service.notices)")
        suite.expect(service.openings == 0 && !service.expanded, "and leaves the island closed over the work")
        for _ in 0..<3 { publish([asks("a")], to: service); DispatchQueue.main.advance(1) }
        bring("com.apple.Safari", to: service)
        DispatchQueue.main.advance(1)
        suite.expect(service.notices.count == 1, "later readings and another app coming forward do not repeat it")
        publish([asks("a", "r2")], to: service, event: "a")
        DispatchQueue.main.advance(1)
        suite.expect(service.notices.count == 2, "the session's next request is told of too")
        bring("com.apple.finder", to: service)
        DispatchQueue.main.advance(1)
        suite.expect(service.openings == 1 && ClaudeSessionService.shared.focusedID == "a",
                     "back at the desktop the island opens on it, once told of or not")

        // No event: a request from before launch, or one that was missed.
        let missed = fixture(front: "com.apple.TextEdit")
        publish([asks("a")], to: missed)
        DispatchQueue.main.advance(1)
        suite.expect(missed.notices.count == 1, "a request whose event was missed is told of")

        let several = fixture(front: nil)
        publish([asks("a")], to: several, event: "a")
        publish([asks("a"), asks("b")], to: several, event: "b")
        DispatchQueue.main.advance(1)
        suite.expect(several.notices.count == 1 && several.notices.first?.sessionID == nil
                     && several.notices.first?.detail == "name-a, name-b",
                     "requests of one moment share a notice, over an app without an identifier too")

        // Told of on the way out of a full-screen app, and after the unlock.
        for blocked in [\State.hiddenInFullscreen, \State.suspended] {
            let held = fixture(front: "com.apple.TextEdit")
            held.set(blocked, true)
            publish([asks("a")], to: held, event: "a")
            DispatchQueue.main.advance(1)
            suite.expect(held.notices.isEmpty, "nothing is told of where nothing can show")
            held.set(blocked, false)
            held.syncSessionPresenting()
            DispatchQueue.main.advance(1)
            suite.expect(held.notices.count == 1, "it is once the island is back")
        }
    }

    static func quiet(_ suite: TestSuite) {
        let own = fixture(front: "com.mitchellh.ghostty")
        SessionAlerts.shared.inFront = ["a"]
        publish([asks("a")], to: own, event: "a")
        DispatchQueue.main.advance(1)
        suite.expect(own.notices.isEmpty, "a request whose own tab is in front needs no notice (#210)")
        publish([asks("a"), asks("b")], to: own, event: "b")
        DispatchQueue.main.advance(1)
        suite.expect(own.notices.map(\.sessionID) == ["b"], "another tab's request does")

        var muted = asks("a")
        muted.quiet = SessionQuiet_State.muted
        let silent = fixture(front: "com.apple.TextEdit")
        publish([muted], to: silent, event: "a")
        DispatchQueue.main.advance(1)
        suite.expect(silent.notices.isEmpty, "a muted session says nothing (#310)")

        // Answered, or locked away, while the terminals were asked.
        let answered = fixture(front: "com.apple.TextEdit")
        SessionAlerts.shared.holds = true
        publish([asks("a")], to: answered, event: "a")
        DispatchQueue.main.advance(1)
        publish([NotchSessionAttentionTests.session("a", .generating)], to: answered)
        SessionAlerts.shared.held.forEach { $0() }
        suite.expect(answered.notices.isEmpty, "a request answered meanwhile is not told of")

        let locked = fixture(front: "com.apple.TextEdit")
        SessionAlerts.shared.holds = true
        publish([asks("a")], to: locked, event: "a")
        DispatchQueue.main.advance(1)
        locked.suspended = true
        SessionAlerts.shared.held.forEach { $0() }
        SessionAlerts.shared.holds = false
        suite.expect(locked.notices.isEmpty, "nor one the lock came before")
        locked.suspended = false
        publish([asks("a")], to: locked)
        DispatchQueue.main.advance(1)
        suite.expect(locked.notices.count == 1, "which is told of after the unlock")

        let refused = fixture(front: "com.apple.TextEdit")
        refused.noticesAccepted = false
        publish([asks("a")], to: refused, event: "a")
        DispatchQueue.main.advance(1)
        refused.noticesAccepted = true
        // Nothing else changes: the sessions are published only when they do.
        for _ in 0..<4 { DispatchQueue.main.advance(1) }
        suite.expect(refused.notices.count == 1, "a notice a louder one kept out comes by itself, once")
        suite.expect(DispatchQueue.main.pending == 0, "and nothing is tried again after it")

        let panel = fixture(front: "com.apple.TextEdit")
        SessionsMenuBar.shared.panelShown = true
        publish([asks("a")], to: panel, event: "a")
        DispatchQueue.main.advance(1)
        suite.expect(panel.notices.isEmpty, "the menu bar's open panel shows it already (#331)")
        SessionsMenuBar.shared.panelShown = false
    }

    /// Only the closed island draws a notice, so one that would go unseen
    /// waits, and comes by itself with no new reading of the sessions.
    static func busyIsland(_ suite: TestSuite) {
        for (name, busy) in [("open on another page", \State.expanded), ("showing a message held open", \State.noticeExpanded),
                             ("at a capture", \State.capturing)] {
            let service = fixture(front: "com.apple.TextEdit")
            service.set(busy, true)
            publish([asks("a")], to: service, event: "a")
            for _ in 0..<3 { DispatchQueue.main.advance(1) }
            suite.expect(service.notices.isEmpty && SessionAlerts.shared.asked == 0, "an island \(name) shows no notice")
            service.set(busy, false)
            for _ in 0..<4 { DispatchQueue.main.advance(1) }
            suite.expect(service.notices.map(\.sessionID) == ["a"], "it comes once the island is free")
        }

        let list = fixture(front: "com.apple.TextEdit")
        list.expanded = true
        list.selected = .sessions
        publish([asks("a")], to: list, event: "a")
        list.expanded = false
        for _ in 0..<3 { DispatchQueue.main.advance(1) }
        suite.expect(list.notices.isEmpty, "a request the open list shows needs no notice after it")

        let desktop = fixture(front: "com.apple.finder")
        desktop.expanded = true
        publish([asks("a")], to: desktop, event: "a")
        for _ in 0..<3 { DispatchQueue.main.advance(1) }
        suite.expect(desktop.openings == 0 && desktop.selected == .music, "at the desktop, another page open stays")
        desktop.expanded = false
        DispatchQueue.main.advance(1)
        suite.expect(desktop.openings == 1 && desktop.selected == .sessions, "and the request opens the island after it")

        // Told of over the app, then the desktop with another page pinned open.
        let pinned = fixture(front: "com.apple.TextEdit")
        publish([asks("a")], to: pinned, event: "a")
        DispatchQueue.main.advance(1)
        pinned.expanded = true
        bring("com.apple.finder", to: pinned)
        for _ in 0..<3 { DispatchQueue.main.advance(1) }
        pinned.expanded = false
        DispatchQueue.main.advance(1)
        suite.expect(pinned.openings == 1, "one told of already opens it after that page too, with no new reading")

        let hidden = fixture(front: "com.apple.TextEdit")
        hidden.hiddenUntilHover = true
        publish([asks("a")], to: hidden, event: "a")
        for _ in 0..<3 { publish([asks("a")], to: hidden); DispatchQueue.main.advance(1) }
        suite.expect(hidden.notices.isEmpty && SessionAlerts.shared.asked == 0 && DispatchQueue.main.pending == 0,
                     "hidden until hover, the island shows nothing, asks no terminal and does not keep trying")
    }

    static func once(_ suite: TestSuite) {
        let second = fixture(front: "com.apple.TextEdit")
        publish([asks("a")], to: second, event: "a")
        DispatchQueue.main.advance(1)
        publish([asks("a"), asks("b")], to: second, event: "b")
        DispatchQueue.main.advance(1)
        suite.expect(second.notices.count == 2 && second.notices.last?.detail == "name-a, name-b",
                     "a second session's request keeps the first in the notice that takes its place")
        ClaudeSessionService.shared.sessions.append(NotchSessionAttentionTests.session("c", .finished))
        second.showSessionEvent(.finished(id: "c", duration: 60))
        suite.expect(second.notices.count == 2, "a finished turn does not take the place of a request")
        publish([asks("b"), NotchSessionAttentionTests.session("a", .generating)], to: second)
        publish([asks("b", "r2")], to: second, event: "b")
        DispatchQueue.main.advance(1)
        suite.expect(second.notices.last?.sessionID == "b", "an answered one is named no more")

        // Set not to open by itself (#382).
        let click = fixture(front: "com.apple.TextEdit")
        click.autoExpands = false
        publish([asks("a")], to: click, event: "a")
        DispatchQueue.main.advance(1)
        bring("com.apple.finder", to: click)
        DispatchQueue.main.advance(1)
        suite.expect(click.notices.count == 1 && click.openings == 0, "told of over the app, it is not told of again at the desktop")
        publish([asks("a", "r2")], to: click, event: "a")
        suite.expect(click.notices.count == 2, "the next request is")
        click.noticesAccepted = false
        publish([asks("a", "r3")], to: click, event: "a")
        click.noticesAccepted = true
        for _ in 0..<3 { DispatchQueue.main.advance(1) }
        suite.expect(click.notices.count == 3, "one a louder notice kept out at the desktop comes after it")

        let together = fixture(front: "com.apple.finder")
        together.autoExpands = false
        publish([asks("a"), asks("b")], to: together)
        suite.expect(together.notices.last?.detail == "name-a, name-b", "two that reach the desktop together share one there")

        // The notice clicked: Openbar comes to the front with the session's page.
        let clicked = fixture(front: "com.apple.TextEdit")
        publish([asks("a")], to: clicked, event: "a")
        DispatchQueue.main.advance(1)
        clicked.expanded = true
        clicked.selected = .sessions
        ClaudeSessionService.shared.focusedID = "a"
        bring("com.openbar.tests.held", to: clicked)
        DispatchQueue.main.advance(1)
        publish([asks("a", "r2")], to: clicked, event: "a")
        suite.expect(clicked.notices.count == 1, "no notice waits behind the page to come back once it closes")

        // After the unlock: the away card, and a reminder due by then.
        let away = fixture(front: "com.apple.TextEdit")
        NotchAwayCard.shared.lines = [NotchAway.Line(id: "a", outcome: .waiting, files: 0, added: 0, removed: 0)]
        publish([asks("a"), asks("b")], to: away, event: "a")
        DispatchQueue.main.advance(1)
        suite.expect(away.notices.map(\.sessionID) == ["b"], "a request the away card names needs no other notice (#215)")
        let back = fixture(front: "com.apple.TextEdit")
        NotchAwayWatcher.shared.returning = true
        publish([asks("a")], to: back, event: "a")
        DispatchQueue.main.advance(0.7)
        suite.expect(back.notices.isEmpty, "nor does one come before the card")
        NotchAwayWatcher.shared.returning = false
        for _ in 0..<3 { DispatchQueue.main.advance(1) }
        suite.expect(back.notices.count == 1, "with no card after all, the notice comes")

        let reminded = fixture(front: "com.apple.TextEdit")
        publish([asks("a")], to: reminded, event: "a")
        DispatchQueue.main.advance(1)
        let now = Date()
        let wait = NotchSessionReminders.Wait(session: "a", kind: .permission,
                                              request: NotchSessionAttention.request(of: asks("a"))!, since: now)
        reminded.presentSessionReminder([wait], sessions: [asks("a")], now: now)
        suite.expect(reminded.notices.count == 1, "a reminder that comes with the notice up adds no second one (#231)")
        reminded.notice = nil
        reminded.presentSessionReminder([wait], sessions: [asks("a")], now: now)
        suite.expect(reminded.notices.count == 2, "a later one does")
    }

    /// `openbar ask` (#410) comes once, so one that nothing could show waits.
    static func questions(_ suite: TestSuite) {
        let question = IslandNotice(id: "q", kind: .question(options: ["Yes", "No"], deadline: Date() + 600), source: "deploy.sh",
                                    title: nil, text: "Ship it?", project: nil, date: Date())
        for (name, blocked) in [("behind the lock", \State.suspended), ("in full screen", \State.hiddenInFullscreen),
                                ("with another page open", \State.expanded)] {
            let service = fixture(front: "com.apple.TextEdit")
            IslandNoticeService.shared.items = [question]
            service.set(blocked, true)
            service.presentIslandNotice(question)
            for _ in 0..<2 { DispatchQueue.main.advance(1) }
            suite.expect(service.notices.isEmpty, "a question \(name) shows no notice")
            service.set(blocked, false)
            service.syncSessionPresenting()
            for _ in 0..<3 { DispatchQueue.main.advance(1) }
            suite.expect(service.notices.count == 1, "it comes once something can show")
        }
        // A session's page open is another page to a question, and a louder
        // notice keeps both out until the last is told of.
        let both = fixture(front: "com.apple.TextEdit")
        let other = IslandNotice(id: "r", kind: question.kind, source: "deploy.sh", title: "second", text: "Sure?",
                                 project: nil, date: Date())
        IslandNoticeService.shared.items = [question, other]
        both.expanded = true
        both.selected = .sessions
        ClaudeSessionService.shared.focusedID = "a"
        both.presentIslandNotice(question)
        both.presentIslandNotice(other)
        both.noticesAccepted = false
        both.expanded = false
        for _ in 0..<2 { DispatchQueue.main.advance(1) }
        IslandNoticeService.shared.items = [other]
        both.noticesAccepted = true
        for _ in 0..<3 { DispatchQueue.main.advance(1) }
        suite.expect(both.notices.map(\.title) == ["second"], "one question answered meanwhile leaves the other to be told of")

        let answered = fixture(front: "com.apple.TextEdit")
        answered.suspended = true
        answered.presentIslandNotice(question)
        answered.suspended = false
        answered.syncSessionPresenting()
        suite.expect(answered.notices.isEmpty && answered.heldQuestions.isEmpty, "one timed out meanwhile does not")
    }

    static func atTheDesktop(_ suite: TestSuite) {
        let desktop = fixture(front: "com.apple.finder")
        publish([asks("a")], to: desktop, event: "a")
        DispatchQueue.main.advance(1)
        suite.expect(desktop.openings == 1 && desktop.notices.isEmpty, "at the desktop the island opens, with no notice")
        desktop.expanded = false
        bring("com.apple.TextEdit", to: desktop)
        DispatchQueue.main.advance(1)
        bring("com.apple.finder", to: desktop)
        DispatchQueue.main.advance(1)
        suite.expect(desktop.openings == 1 && desktop.notices.isEmpty,
                     "one already presented neither opens it again nor is told of afterwards (#382)")

        let passing = fixture(front: "com.apple.TextEdit")
        bring("com.apple.finder", to: passing)
        publish([asks("a")], to: passing, event: "a")
        DispatchQueue.main.advance(0.5)
        suite.expect(passing.notices.isEmpty && passing.openings == 0, "the moment before the desktop counts says nothing")
        DispatchQueue.main.advance(1)
        suite.expect(passing.openings == 1 && passing.notices.isEmpty, "and then the island opens")

        let finished = fixture(front: "com.apple.TextEdit")
        ClaudeSessionService.shared.sessions = [NotchSessionAttentionTests.session("a", .finished)]
        finished.showSessionEvent(.finished(id: "a", duration: 60))
        suite.expect(finished.notices.count == 1, "a finished turn is told of over any app")
    }
}

/// The session's own quiet mark, whose production type the harness shadows.
private enum SessionQuiet_State {
    static let muted = SessionQuiet.State(mode: .mute, byFolder: false)
}
