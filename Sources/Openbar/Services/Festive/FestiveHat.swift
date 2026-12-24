// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

/// A pixel Santa hat for whatever stands still, such as an empty page's glyph
/// (festive/SantaHat.tsx). The figures that move wear their own.
enum FestiveHat {
    static let rows = [
        "......RRRR....",
        "....RRRRRRRr..",
        "...RRRRRRRRrr.",
        "..RRRRRRRRrrr.",
        "..RRRRRRRr.rr.",
        ".RRRRRRRRr.WW.",
        "WWWWWWWWWWVWWV",
        "WWWWWWWWWWV.V.",
        ".VVVVVVVVV....",
    ]
    static let colors: [Character: FestiveColor] = [
        "R": .init(hex: 0xD8393B), "r": .init(hex: 0xA62B34), "W": .init(hex: 0xF6F7FA), "V": .init(hex: 0xCBD5E4),
    ]

    /// The hat, one pixel a cell.
    static let picture: FestivePixels = {
        var picture = FestivePixels(width: rows[0].count, height: rows.count)
        for (y, row) in rows.enumerated() {
            for (x, letter) in row.enumerated() {
                if let color = colors[letter] { picture.fill(x, y, 1, 1, color) }
            }
        }
        return picture
    }()
}
