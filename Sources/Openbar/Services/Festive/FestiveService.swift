// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import AppKit
import Combine

/// What the holiday look shows now: which parts are on, the turns that
/// finished today, what the lights say, the greeting and New Year
/// (festive/store.ts and service.ts). An option of the island, on in season;
/// switched off, nothing of it runs. Times are on the media clock.
final class FestiveService: ObservableObject {
    static let shared = FestiveService()

    @Published private(set) var parts = FestiveParts.off
    /// The turns that finished today, which the snowman grows by.
    @Published private(set) var finished = 0
    /// When the lights last swept green for a finished turn.
    @Published private(set) var sweep: CFTimeInterval?
    /// Fireworks light the open island until then.
    @Published private(set) var fireworksUntil: CFTimeInterval = 0
    @Published private(set) var mood = FestiveLights.Mood.rest
    /// Reduce Motion: nothing moves by itself.
    @Published private(set) var still = false
    /// Low Power Mode, or Reduce Motion: nothing falls and the lights are steady.
    @Published private(set) var calm = false

    private var tally = FestiveTally.load()
    private var counted = false
    private var party = false
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var subscriptions: Set<AnyCancellable> = []
    private var greetingWork: DispatchWorkItem?
    private var newYearWork: DispatchWorkItem?
    private var partyWork: DispatchWorkItem?
    private init() {}

    private var text: FestiveStrings { .localized(L10n.shared.language) }

    /// Called with the island's own preferences, and at midnight.
    func syncWithPreferences() {
        guard NotchSupport.isEnabled() else { return stop() }
        observe()
        syncMotion()
        show(.current())
    }

    /// The island is gone, and the look with it.
    func stop() {
        stopObserving()
        show(.off)
    }

    private func show(_ next: FestiveParts) {
        let started = next.on && !parts.on
        if FestiveOutfits.on != next.outfits {
            FestiveOutfits.on = next.outfits
            ClaudeSessionService.shared.objectWillChange.send()
        }
        if parts != next {
            parts = next
            // The open page and the island's menu read this as they draw.
            NotchService.shared.objectWillChange.send()
        }
        if next.on { follow() } else { subscriptions.removeAll(); counted = false; set(mood: .rest) }
        if started { greet(after: 7) }
        if !next.on { greetingWork?.cancel(); greetingWork = nil }
        followNewYear()
    }

    /// The island's menu offers to hide the look, and to bring it back while the season lasts.
    var menuTitle: String? {
        if parts.on { return text.hide }
        let mode = UserDefaults.standard.string(forKey: DefaultsKey.notchFestive)
        return mode == FestiveMode.never.rawValue && FestiveSeason.contains(Date()) ? text.show : nil
    }

    func toggleFromMenu() {
        UserDefaults.standard.set((parts.on ? FestiveMode.never : .season).rawValue, forKey: DefaultsKey.notchFestive)
        NotchService.shared.syncWithPreferences()
    }

    // MARK: The day and the Mac

    private func observe() {
        guard observers.isEmpty else { return }
        for name: Notification.Name in [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            observe(.default, name) { $0.syncWithPreferences() }
        }
        observe(.default, .NSProcessInfoPowerStateDidChange) { $0.syncMotion() }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) {
            $0.syncMotion()
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping (FestiveService) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            action(self)
        }))
    }

    private func stopObserving() {
        observers.forEach { $0.center.removeObserver($0.token) }
        observers.removeAll()
    }

    private func syncMotion() {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let calm = still || ProcessInfo.processInfo.isLowPowerModeEnabled
        if self.still != still { self.still = still }
        if self.calm != calm { self.calm = calm }
    }

    // MARK: Sessions

    private func follow() {
        guard subscriptions.isEmpty else { set(counts: ClaudeSessionService.shared.counts); return }
        ClaudeSessionService.shared.$sessions.sink { [weak self] in self?.count($0) }.store(in: &subscriptions)
        ClaudeSessionService.shared.$counts.sink { [weak self] in self?.set(counts: $0) }.store(in: &subscriptions)
    }

    private func count(_ sessions: [ClaudeSession]) {
        let ends = sessions.compactMap { session -> Date? in
            guard let end = NotchSessionWaitingSound.terminal(session), end.kind == .finished else { return nil }
            return end.at
        }
        let next = tally.counting(ends, on: Date())
        // Turns that ended before the app started count, with no sweep for them.
        let fresh = counted && next.day == tally.day && next.count > tally.count
        counted = true
        if next != tally { tally = next; next.save() }
        if finished != next.count { finished = next.count }
        if fresh { sweep = CACurrentMediaTime() }
    }

    private func set(counts: ClaudeSessionCounts) {
        guard !party else { return set(mood: .party) }
        guard NotchClaudeSessionsSupport.inIsland() else { return set(mood: .rest) }
        set(mood: counts.waiting > 0 ? .wait : counts.working > 0 ? .work : .rest)
    }

    private func set(mood next: FestiveLights.Mood) {
        if mood != next { mood = next }
    }

    // MARK: The greeting

    /// One notice a winter says what the snow is; a click on it opens the
    /// island. While something else is up it waits, longer each time.
    private func greet(after seconds: TimeInterval) {
        greetingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.parts.on else { return }
            let winter = FestiveSeason.winter(of: Date())
            guard UserDefaults.standard.integer(forKey: DefaultsKey.notchFestiveGreeted) != winter else { return }
            let notch = NotchService.shared
            guard !notch.expanded, notch.notice == nil,
                  self.show(self.text.greeting, detail: self.text.greetingDetail, symbol: "snowflake", tint: Self.ice,
                            mascot: .celebrate) else {
                return self.greet(after: min(3600, max(60, seconds * 2)))
            }
            UserDefaults.standard.set(winter, forKey: DefaultsKey.notchFestiveGreeted)
        }
        greetingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private static let ice = NotchArtworkTint(red: 169 / 255, green: 216 / 255, blue: 1)
    private static let gold = NotchArtworkTint(red: 1, green: 207 / 255, blue: 90 / 255)

    private func show(_ title: String, detail: String = "", symbol: String, tint: NotchArtworkTint,
                      mascot: NotchMascotReaction? = nil) -> Bool {
        NotchService.shared.show(NotchNotice(event: .festive, title: title, detail: detail, symbol: symbol, mascot: mascot,
                                             tint: tint))
    }

    // MARK: New Year

    /// Looks again at least once an hour, by the wall clock, so a Mac that
    /// slept still finds midnight.
    private func followNewYear() {
        newYearWork?.cancel(); newYearWork = nil
        guard parts.visits, let midnight = FestiveSeason.nextNewYear(after: Date().addingTimeInterval(-1)) else { return }
        checkNewYear(midnight: midnight)
    }

    private func checkNewYear(midnight: Date) {
        func again(in seconds: Double, midnight: Date) {
            let work = DispatchWorkItem { [weak self] in self?.checkNewYear(midnight: midnight) }
            newYearWork = work
            DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(0.02, min(3600, seconds)), execute: work)
        }
        func followNextYear() {
            guard let next = FestiveSeason.nextNewYear(after: Date().addingTimeInterval(60)) else { return }
            again(in: 3600, midnight: next)
        }
        switch FestiveNewYear.moment(at: Date(), midnight: midnight) {
        case .waits(let seconds): again(in: seconds, midnight: midnight)
        case .counts(let left, let next):
            _ = show(text.newYearIn.replacingOccurrences(of: "%@", with: String(left)), symbol: "party.popper", tint: Self.gold)
            again(in: next, midnight: midnight)
        case .begins:
            celebrate()
            followNextYear()
        case .missed: followNextYear()
        }
    }

    /// Fireworks in the open island, and the lights run for a while.
    private func celebrate() {
        fireworksUntil = CACurrentMediaTime() + FestiveNewYear.fireworksLast
        party = true
        set(mood: .party)
        partyWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.party = false
            self.set(counts: ClaudeSessionService.shared.counts)
        }
        partyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + FestiveNewYear.partyLasts, execute: work)
        _ = show(text.happyNewYear, symbol: "party.popper", tint: Self.gold, mascot: .celebrate)
    }
}
