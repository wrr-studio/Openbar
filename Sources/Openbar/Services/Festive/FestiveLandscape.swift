// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// The winter night behind the settings' preview: a sky with stars, two
/// ranges of snowy hills and pines, in the same pixels as the snow
/// (festive/landscape.ts).
enum FestiveLandscape {
    private static let sky: [FestiveColor] = [
        .init(13, 22, 41), .init(18, 31, 55), .init(26, 44, 73), .init(38, 62, 94), .init(56, 84, 116),
    ]
    private static let star = FestiveColor(226, 236, 250)
    private static let farHill = FestiveColor(92, 121, 153), farEdge = FestiveColor(128, 156, 186)
    private static let nearHill = FestiveColor(203, 217, 234), nearEdge = FestiveColor(240, 245, 251)
    private static let nearShade = FestiveColor(176, 194, 218)
    private static let pine = FestiveColor(27, 58, 57), pineShade = FestiveColor(20, 44, 47)
    private static let farPine = FestiveColor(58, 87, 112)

    /// A fixed row of numbers in 0..<1, so the picture is the same every time.
    static func scatter(_ index: Int, _ salt: Double) -> Double {
        let value = sin(Double(index) * 127.1 + salt * 311.7) * 43758.5453
        return value - value.rounded(.down)
    }

    /// How high the hills stand in a column, in cells.
    static func far(_ column: Int) -> Int {
        let x = Double(column)
        return Int((26 + 7 * sin(x * 0.031 + 0.6) + 4 * sin(x * 0.073 + 2)).rounded())
    }
    static func near(_ column: Int) -> Int {
        let x = Double(column)
        return Int((11 + 5 * sin(x * 0.022 + 3.4) + 2.4 * sin(x * 0.061)).rounded())
    }

    /// The night `width` by `height` points, its ground at the bottom.
    static func picture(width: Int, height: Int) -> FestivePixels {
        var picture = FestivePixels(width: width, height: height)
        let step = Int(FestiveSnow.cell)
        let columns = (width + step - 1) / step, rows = (height + step - 1) / step
        guard columns > 0, rows > 0 else { return picture }
        func cell(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: FestiveColor, _ alpha: Double = 1) {
            picture.fill(x * step, y * step, w * step, h * step, color, alpha: alpha)
        }

        let band = Double(rows) / Double(sky.count)
        for (index, color) in sky.enumerated() {
            let top = Int(Double(index) * band)
            cell(0, top, columns, Int(band.rounded(.up)) + 1, color)
            guard index > 0 else { continue }
            // Bands meet in a dither of two rows.
            for x in 0..<columns {
                if x % 2 == 0 { cell(x, top, 1, 1, sky[index - 1]) }
                if x % 4 == 1 { cell(x, top + 1, 1, 1, sky[index - 1]) }
            }
        }
        for index in 0..<Int((Double(columns) / 9).rounded()) {
            cell(Int(scatter(index, 1) * Double(columns)), Int(scatter(index, 2) * Double(rows) * 0.5), 1, 1, star,
                 0.25 + 0.6 * scatter(index, 3))
        }

        func tree(_ x: Int, _ ground: Int, _ tall: Int, _ color: FestiveColor, _ shade: FestiveColor, snow: FestiveColor?) {
            for row in 0..<tall {
                let half = Int(Double(row) * 0.36) + (row % 4 == 3 ? 1 : 0), y = ground - tall + row
                cell(x - half, y, half * 2 + 1, 1, color)
                if half > 0 { cell(x + 1, y, half, 1, shade) }
                if let snow, row % 4 == 0, half > 0 { cell(x - half, y, half, 1, snow) }
            }
            if let snow { cell(x, ground - tall, 1, 1, snow) }
            cell(x, ground, 1, 1, shade)
        }

        for index in 0..<(columns + 12) / 13 {
            let x = Int((Double(index) + scatter(index, 4)) * 13)
            tree(x, rows - far(x) + 1, 5 + Int(scatter(index, 5) * 4), farPine, farPine, snow: nil)
        }
        for x in 0..<columns {
            cell(x, rows - far(x), 1, far(x), farHill)
            cell(x, rows - far(x), 1, 1, farEdge)
        }
        for index in 0..<(columns + 29) / 30 {
            let x = Int((Double(index) + 0.15 + scatter(index, 6) * 0.7) * 30)
            tree(x, rows - near(x) + 1, 12 + Int(scatter(index, 7) * 9), pine, pineShade, snow: nearEdge)
        }
        for x in 0..<columns {
            let top = rows - near(x)
            cell(x, top, 1, rows - top, nearHill)
            cell(x, top, 1, 1, nearEdge)
            if scatter(x, 8) < 0.16 { cell(x, top + 2 + Int(scatter(x, 9) * 6), 2, 1, nearShade) }
        }
        return picture
    }
}
