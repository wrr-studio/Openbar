// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// How many turns finished today: the snowman is dressed by them
/// (festive/tally.ts).
struct FestiveTally: Codable, Equatable {
    var day = ""
    var count = 0
    /// The latest turn's end counted so far.
    var last = Date.distantPast

    /// Counts the turns in `ends` that finished on `date`'s day after the
    /// last one counted; a new day starts from none.
    func counting(_ ends: [Date], on date: Date, calendar: Calendar = FestiveSeason.calendar) -> FestiveTally {
        let today = FestiveSeason.dayKey(date, calendar: calendar)
        var next = day == today ? self : FestiveTally(day: today, last: last)
        for end in ends.sorted() where end > next.last && FestiveSeason.dayKey(end, calendar: calendar) == today {
            next.count += 1
            next.last = end
        }
        return next
    }

    static func load(from defaults: UserDefaults = .standard) -> FestiveTally {
        defaults.data(forKey: DefaultsKey.notchFestiveTally)
            .flatMap { try? JSONDecoder().decode(FestiveTally.self, from: $0) } ?? FestiveTally()
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: DefaultsKey.notchFestiveTally)
    }
}
