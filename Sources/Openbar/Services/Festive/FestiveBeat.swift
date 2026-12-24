// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// One beat for everything the holiday look draws, so the lights and the snow
/// change in the same frames (festive/beat.ts). Showing a frame costs far
/// more than drawing it.
enum FestiveBeat {
    /// Frames a second of what moves slowly, and of what someone watches.
    static let slow = 12.0
    static let lively = 24.0

    /// Seconds until the next of `rate` beats a second.
    static func wait(rate: Double, at time: Double) -> Double {
        let beat = 1 / rate
        let left = beat - time.truncatingRemainder(dividingBy: beat)
        return left < beat * 0.2 ? left + beat : left
    }
}
