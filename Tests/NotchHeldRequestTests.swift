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
            func unseen(_ sessions: [ClaudeSession], then answer: @escaping (Set<String>) -> Void) {
                let visible = Set(sessions.map(\.id)).subtracting(inFront)
                if holds { held.append { answer(visible) } } else { answer(visible) }
            }
        }
    }
    class State {
        var running = true, suspended = false, hiddenInFullscreen = false, expanded = false
        var selected = NotchModule.music
        var autoExpands = true, routesSessions = true, noticesAccepted = true
        var sessionPresentingAllowed = false
        var sessionPresentingWork: DispatchWorkItem?
        var sessionAttention = NotchSessionAttention()
        var heldRequests: [String: NotchSessionAttention.Request] = [:]
        var heldRequestsWork: DispatchWorkItem?
        var notices: [NotchNotice] = []
        var openings = 0
        func open(_ module: NotchModule, takeFocus: Bool, automatic: Bool) {
            openings += 1; expanded = true; selected = module
        }
        @discardableResult
        func show(_ notice: NotchNotice) -> Bool {
            if noticesAccepted { notices.append(notice) }
            return noticesAccepted
        }
    }

    static func run(_ suite: TestSuite) {
        suite.run("held requests are told of over another app (#594)") { overAnotherApp(suite) }
        suite.run("held requests stay quiet when they are seen or can't show") { quiet(suite) }
        suite.run("requests at the desktop open the island") { atTheDesktop(suite) }
    }

    static func fixture(front: String?) -> Service {
        DispatchQueue.main = NotchScreenRefreshContract.Scheduler()
        NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: front)
        ClaudeSessionService.shared.sessions = []
        ClaudeSessionService.shared.focusedID = nil
        SessionsMenuBar.shared.panelShown = false
        SessionAlerts.shared.inFront = []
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
            held[keyPath: blocked] = true
            publish([asks("a")], to: held, event: "a")
            DispatchQueue.main.advance(1)
            suite.expect(held.notices.isEmpty, "nothing is told of where nothing can show")
            held[keyPath: blocked] = false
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
        publish([asks("a")], to: refused)
        DispatchQueue.main.advance(1)
        suite.expect(refused.notices.count == 1, "a notice another one kept out comes at the next reading")

        let panel = fixture(front: "com.apple.TextEdit")
        SessionsMenuBar.shared.panelShown = true
        publish([asks("a")], to: panel, event: "a")
        DispatchQueue.main.advance(1)
        suite.expect(panel.notices.isEmpty, "the menu bar's open panel shows it already (#331)")
        SessionsMenuBar.shared.panelShown = false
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
