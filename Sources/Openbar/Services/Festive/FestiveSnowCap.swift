// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// Snow on a round button. It lies inside the circle, so the button's shape
/// stays the same (festive/SnowCap.tsx).
enum FestiveSnowCap {
    enum Shade { case top, middle, low }

    struct Cell: Equatable {
        var x, y: CGFloat
        var shade: Shade
    }

    /// The snow at the top of a circle `size` across.
    static func cells(size: CGFloat, seed: Int) -> [Cell] {
        let radius = size / 2, step = FestiveSnow.cell
        return (0..<Int(size / step)).flatMap { column -> [Cell] in
            let across = (CGFloat(column) + 0.5) * step - radius, share = abs(across) / radius
            guard share <= 0.8 else { return [] }
            let at = Double(column)
            let thick = 3.1 - 2.6 * share * share + 0.9 * sin(at * 0.62 + Double(seed)) + 0.5 * sin(at * 1.7 + Double(seed) * 2)
            let count = max(0, Int(thick.rounded()))
            let rim = ((radius - (radius * radius - across * across).squareRoot()) / step).rounded(.down) * step
            return (0..<count).map { row in
                Cell(x: CGFloat(column) * step, y: rim + CGFloat(row) * step,
                     shade: row == 0 ? .top : row == count - 1 ? .low : .middle)
            }
        }
    }
}
