// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// When the holiday look is on: 1 December to 7 January, or always, or never
/// (festive/season.ts).
enum FestiveMode: String, CaseIterable, Identifiable {
    case season, always, never

    var id: String { rawValue }

    func isOn(_ date: Date, calendar: Calendar = FestiveSeason.calendar) -> Bool {
        self == .always || (self == .season && FestiveSeason.contains(date, calendar: calendar))
    }
}

enum FestiveSeason {
    /// The first day, in December, and the last, in January.
    private static let firstDay = 1
    private static let lastDay = 7

    /// The holidays fall on these dates whichever calendar the Mac shows.
    static var calendar: Calendar { Calendar(identifier: .gregorian) }

    static func contains(_ date: Date, calendar: Calendar = calendar) -> Bool {
        let month = calendar.component(.month, from: date), day = calendar.component(.day, from: date)
        return (month == 12 && day >= firstDay) || (month == 1 && day <= lastDay)
    }

    /// The winter a date belongs to, by its December: one greeting a winter.
    static func winter(of date: Date, calendar: Calendar = calendar) -> Int {
        calendar.component(.year, from: date) - (calendar.component(.month, from: date) < 7 ? 1 : 0)
    }

    private static func midnight(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    /// The next midnight the season starts or ends at.
    static func nextChange(after date: Date, calendar: Calendar = calendar) -> Date? {
        let year = calendar.component(.year, from: date)
        return [midnight(year, 1, lastDay + 1, calendar), midnight(year, 12, firstDay, calendar),
                midnight(year + 1, 1, lastDay + 1, calendar)].compactMap { $0 }.first { $0 > date }
    }

    static func nextNewYear(after date: Date, calendar: Calendar = calendar) -> Date? {
        midnight(calendar.component(.year, from: date) + 1, 1, 1, calendar)
    }

    /// 24, 25 and 26 December: presents wait by the snowman.
    static func bringsPresents(_ date: Date, calendar: Calendar = calendar) -> Bool {
        calendar.component(.month, from: date) == 12 && (24...26).contains(calendar.component(.day, from: date))
    }

    /// A local day as text, for what is counted by the day.
    static func dayKey(_ date: Date, calendar: Calendar = calendar) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }
}

/// Which parts of the look are on.
struct FestiveParts: Equatable {
    var on = false
    var snow = false
    var lights = false
    var outfits = false
    var visits = false

    static let off = FestiveParts()

    static func current(in defaults: UserDefaults = .standard, date: Date = Date()) -> FestiveParts {
        let mode = defaults.string(forKey: DefaultsKey.notchFestive).flatMap(FestiveMode.init) ?? .season
        guard mode.isOn(date) else { return .off }
        return FestiveParts(on: true, snow: defaults.bool(forKey: DefaultsKey.notchFestiveSnow),
                            lights: defaults.bool(forKey: DefaultsKey.notchFestiveLights),
                            outfits: defaults.bool(forKey: DefaultsKey.notchFestiveOutfits),
                            visits: defaults.bool(forKey: DefaultsKey.notchFestiveVisits))
    }
}

/// Whether sessions are dressed for winter. FestiveService sets it, on the
/// main thread; off until then, so tests do not change with the date.
enum FestiveOutfits {
    nonisolated(unsafe) static var on = false
}
