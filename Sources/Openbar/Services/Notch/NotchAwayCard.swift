// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import CoreGraphics

/// The card on screen, and its clock: it closes itself unless the pointer
/// rests on it. The Sessions page can bring the last one back (#658).
@MainActor
final class NotchAwayCard: ObservableObject {
    static let shared = NotchAwayCard()
    static let closeAfter: TimeInterval = 15

    @Published private(set) var lines: [NotchAway.Line] = []
    @Published private(set) var since: Date?
    /// When the person came back.
    @Published private(set) var until: Date?
    @Published private(set) var left: TimeInterval = closeAfter
    /// Brought back from the Sessions page: it stays until it is closed.
    @Published private(set) var again = false
    /// The last card, kept while Openbar runs.
    @Published private var last: (lines: [NotchAway.Line], since: Date, until: Date)?
    var held = false
    private var timer: Timer?
    /// The card came into view since it was presented.
    private var seen = false

    var isShown: Bool { since != nil }

    func present(_ lines: [NotchAway.Line], since: Date) {
        let until = Date()
        self.lines = lines
        self.since = since
        self.until = until
        last = (lines, since, until)
        again = false
        left = Self.closeAfter
        held = false
        seen = false
        ClaudeSessionService.shared.focus(nil)
        ClaudeSessionService.shared.composingSession = false
        let notch = NotchService.shared
        switch NotchClaudeSessionsSupport.awayArrival(inIsland: notch.presentsSessions,
                                                      autoExpands: NotchClaudeSessionsSupport.autoExpands()) {
        case .opens: notch.open(.sessions, takeFocus: false)
        case .notice: notch.showAwayNotice(lines)
        case .waits: break
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let card = NotchAwayCard.shared
                guard !card.held else { return }
                card.left = max(0, card.left - 0.1)
                if card.left <= 0 { card.close() }
            }
        }
    }

    func canReopen(_ sessions: [ClaudeSession]) -> Bool {
        last.map { NotchAway.canReopen($0.lines, sessions: sessions) } ?? false
    }

    /// Brings the last card back, from the Sessions page.
    func reopen() {
        guard let last else { return }
        timer?.invalidate()
        timer = nil
        again = true
        seen = true
        lines = last.lines
        since = last.since
        until = last.until
        ClaudeSessionService.shared.focus(nil)
        ClaudeSessionService.shared.composingSession = false
    }

    /// The card is on screen: its whole time runs from now, so one that
    /// waited for a click is not cut short by the wait.
    func appeared() {
        guard isShown, !seen else { return }
        seen = true
        left = Self.closeAfter
    }

    /// Closes the card, and the island with it unless a tile opened a session.
    func close(collapse: Bool = true) {
        guard isShown else { return }
        timer?.invalidate()
        timer = nil
        since = nil
        until = nil
        lines = []
        // One brought back from the Sessions page goes back there.
        let again = again
        self.again = false
        // Only the island the card opened, never a page it shows instead,
        // and nothing when it waited unseen with the island closed.
        let notch = NotchService.shared
        if collapse, !again, notch.expanded, notch.selected == .sessions { notch.collapse() }
    }

    func open(_ id: String) {
        close(collapse: false)
        ClaudeSessionService.shared.focus(id)
    }
}

/// When the person steps away and comes back. Away begins with the lock
/// screen or after the set minutes without input; it ends with the unlock or
/// the first input after. The sessions as they stood when the person was
/// last at the Mac are kept, so the card tells what changed since, the
/// minutes it took to count as away included.
@MainActor
final class NotchAwayWatcher {
    static let shared = NotchAwayWatcher()

    /// How often input idleness is read; more often while away, to catch the return.
    private static let poll: TimeInterval = 20
    private static let pollAway: TimeInterval = 3
    /// Input this recent counts as the person being here.
    private static let here: TimeInterval = 30

    private(set) var seen: NotchAway.Mark?
    private(set) var away: NotchAway.Mark?
    /// The person is back and the card about to come: what it names needs no
    /// notice before it (#594).
    private(set) var returning = false
    /// The screen is locked: only the unlock ends this time away, never an
    /// input reading, which still holds the last key pressed before the lock.
    private var locked = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var joining: AnyCancellable?

    func start() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                NotchAwayWatcher.shared.locked = true
                NotchAwayWatcher.shared.wentAway()
            }
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                NotchAwayWatcher.shared.locked = false
                NotchAwayWatcher.shared.cameBack()
            }
        })
        seen = mark()
        // A session that shows up while the person is here joins the mark as
        // it stands, the first reading after launch included.
        joining = ClaudeSessionService.shared.$sessions.sink { sessions in
            MainActor.assumeIsolated {
                let watcher = NotchAwayWatcher.shared
                guard watcher.away == nil, let seen = watcher.seen else { return }
                watcher.seen = NotchAway.adding(sessions, to: seen)
            }
        }
        schedule(Self.poll)
    }

    private func mark() -> NotchAway.Mark {
        NotchAway.mark(ClaudeSessionService.shared.sessions, at: Date())
    }

    /// The person stepped away; the last mark from while they were here stands.
    func wentAway() {
        guard away == nil else { return }
        away = seen ?? mark()
        schedule(Self.pollAway)
    }

    /// The person is back: the card, when anything changed and it is wanted.
    func cameBack() {
        guard let since = away else { return }
        away = nil
        seen = mark()
        schedule(Self.poll)
        guard UserDefaults.standard.object(forKey: DefaultsKey.notchSessionsAwayCard) as? Bool ?? true else { return }
        // A moment after, so the island has heard of the unlock and may open.
        returning = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            self.returning = false
            let lines = NotchAway.lines(since: since, sessions: ClaudeSessionService.shared.sessions)
            if !lines.isEmpty { NotchAwayCard.shared.present(lines, since: since.at) }
        }
    }

    private func schedule(_ interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { _ in
            MainActor.assumeIsolated { NotchAwayWatcher.shared.tick() }
        }
    }

    private func tick() {
        guard !locked else { return schedule(Self.poll) }
        let anyInput = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        let minutes = UserDefaults.standard.object(forKey: DefaultsKey.notchSessionsAwayMinutes) as? Int ?? 10
        if away != nil, idle < Self.here {
            cameBack()
            return
        } else if away == nil, idle >= Double(max(1, minutes)) * 60 {
            wentAway()
            return
        } else if away == nil, idle < Self.here {
            seen = mark()
        }
        schedule(away == nil ? Self.poll : Self.pollAway)
    }
}
