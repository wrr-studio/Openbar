// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// The last seconds before New Year (festive/service.ts).
enum FestiveNewYear {
    /// The countdown starts this many seconds before midnight.
    static let countsFrom = 10
    /// Fireworks light the open island, and the lights run, this long.
    static let fireworksLast = 3.0 * 60
    static let partyLasts = 25.0

    enum Moment: Equatable {
        /// Nothing yet, for this many seconds.
        case waits(Double)
        /// So many seconds left, and the next number after `next`.
        case counts(Int, next: Double)
        case begins
        /// The Mac slept through midnight.
        case missed
    }

    static func moment(at date: Date, midnight: Date) -> Moment {
        let left = midnight.timeIntervalSince(date)
        if left > Double(countsFrom) { return .waits(left - Double(countsFrom)) }
        if left <= 0 { return left > -30 ? .begins : .missed }
        let seconds = Int(left.rounded(.up))
        return .counts(seconds, next: left - Double(seconds - 1))
    }
}
