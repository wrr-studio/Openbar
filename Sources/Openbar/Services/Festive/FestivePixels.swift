// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// A small picture, one pixel a point, which a layer scales up unsmoothed.
struct FestivePixels: Equatable {
    private(set) var width = 0
    private(set) var height = 0
    /// Row after row from the top, premultiplied, blue in the lowest byte.
    private(set) var pixels: [UInt32] = []

    init(width: Int = 0, height: Int = 0) { clear(width: width, height: height) }

    /// Empties the picture, at this size.
    mutating func clear(width: Int, height: Int) {
        let count = max(0, width) * max(0, height)
        if count == pixels.count {
            pixels.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        } else {
            pixels = [UInt32](repeating: 0, count: count)
        }
        self.width = max(0, width)
        self.height = max(0, height)
    }

    private static func premultiplied(_ color: FestiveColor, _ alpha: Double) -> UInt32 {
        func part(_ value: Double) -> UInt32 { UInt32(min(255, max(0, (value * alpha).rounded()))) }
        return part(255) << 24 | part(color.red) << 16 | part(color.green) << 8 | part(color.blue)
    }

    /// One premultiplied pixel over another.
    private static func over(_ top: UInt32, _ below: UInt32) -> UInt32 {
        let left = 255 - (top >> 24)
        // Two channels at a time; each product keeps to its own sixteen bits.
        let evens = (below & 0x00FF_00FF) * left + 0x0080_0080, odds = (below >> 8 & 0x00FF_00FF) * left + 0x0080_0080
        let low = (evens + (evens >> 8 & 0x00FF_00FF)) >> 8 & 0x00FF_00FF
        let high = (odds + (odds >> 8 & 0x00FF_00FF)) & 0xFF00_FF00
        return top &+ (low | high)
    }

    mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: FestiveColor, alpha: Double = 1) {
        let left = max(0, x), right = min(width, x + w), top = max(0, y), bottom = min(height, y + h)
        guard left < right, top < bottom, alpha > 0 else { return }
        let paint = Self.premultiplied(color, min(1, alpha)), covers = paint >> 24 == 255, width = width
        pixels.withUnsafeMutableBufferPointer { pixels in
            for row in top..<bottom {
                for index in (row * width + left)..<(row * width + right) {
                    pixels[index] = covers ? paint : Self.over(paint, pixels[index])
                }
            }
        }
    }

    /// The picture with each pixel `scale` pixels wide and high.
    func enlarged(by scale: Int) -> FestivePixels {
        var large = FestivePixels(width: width * scale, height: height * scale)
        for index in large.pixels.indices {
            large.pixels[index] = pixels[index / large.width / scale * width + index % large.width / scale]
        }
        return large
    }

    /// Lays a picture of the same size over this one.
    mutating func draw(_ picture: FestivePixels) {
        guard picture.width == width, picture.height == height else { return }
        pixels.withUnsafeMutableBufferPointer { pixels in
            picture.pixels.withUnsafeBufferPointer { picture in
                for index in pixels.indices where picture[index] != 0 {
                    pixels[index] = picture[index] >> 24 == 255 ? picture[index] : Self.over(picture[index], pixels[index])
                }
            }
        }
    }
}

// MARK: The snow, the snowman and the sky

/// What the scene draws (festive/snowPainter.ts).
extension FestivePixels {
    static let snow = FestiveColor(246, 249, 253)
    static let snowMiddle = FestiveColor(219, 229, 241)
    static let snowLow = FestiveColor(176, 192, 216)

    private static func whole(_ value: CGFloat) -> Int { Int(value.rounded()) }

    /// Row by row in runs of one shade, so a whole drift is a few dozen rectangles.
    mutating func paint(_ pile: FestiveSnow.Pile) {
        let alpha = pile.place.alpha, columns = pile.heights.count, step = Int(FestiveSnow.cell)
        guard alpha > 0 else { return }
        let left = Self.whole(pile.place.x)
        let cells = pile.heights.indices.map { pile.holds($0) ? max(0, Self.whole(pile.heights[$0])) : 0 }
        let bases = pile.heights.indices.map { pile.holds($0) ? Self.whole(pile.place.y + pile.ground[$0]) : 0 }
        func run(_ shade: (Int) -> FestiveColor?, top: (Int) -> Int) {
            var start = 0, color = shade(0)
            for column in 1...columns {
                let next = column < columns ? shade(column) : nil
                if column < columns, next == color, next == nil || bases[column] == bases[start] { continue }
                if let color { fill(left + start * step, top(start), (column - start) * step, step, color, alpha: alpha) }
                start = column
                color = next
            }
        }
        for level in 0..<(cells.max() ?? 0) {
            run({ column in
                guard cells[column] > level else { return nil }
                return level == cells[column] - 1 ? Self.snow : level == 0 && cells[column] > 2 ? Self.snowLow : Self.snowMiddle
            }, top: { bases[$0] - (level + 1) * step })
        }
        let hangs = pile.heights.indices.map(pile.hang)
        for row in 0..<(hangs.max() ?? 0) {
            run({ hangs[$0] <= row ? nil : row == hangs[$0] - 1 ? Self.snowLow : Self.snowMiddle },
                top: { bases[$0] + row * step })
        }
    }

    /// Far flakes and near ones, each dimmer behind a card.
    mutating func paintFlakes(of field: FestiveSnow) {
        for flake in field.flakes {
            let behind = field.isInCard(x: flake.x, y: flake.y), size = flake.far ? 1 : Int(FestiveSnow.cell)
            fill(Self.whole(flake.x), Self.whole(flake.y), size, size, flake.far ? Self.snowLow : Self.snow,
                 alpha: flake.far ? (behind ? 0.16 : 0.42) : (behind ? 0.2 : 0.86))
        }
    }

    mutating func paintClumps(of field: FestiveSnow) {
        for clump in field.clumps {
            fill(Self.whole(clump.x), Self.whole(clump.y), Int(clump.size), Int(clump.size),
                 clump.age < 0.12 ? Self.snow : Self.snowMiddle, alpha: field.isInCard(x: clump.x, y: clump.y) ? 0.45 : 1)
        }
    }

    mutating func paint(_ ball: FestiveSnow.Ball) {
        let step = Int(FestiveSnow.cell), cells = max(2, Self.whole(ball.radius / FestiveSnow.cell))
        let x = Self.whole(ball.x), y = Self.whole(ball.y)
        for row in -cells..<cells {
            let from = CGFloat(row) + 0.5, across = Self.whole(max(0, CGFloat(cells * cells) - from * from).squareRoot())
            guard across > 0 else { continue }
            fill(x - across * step, y + row * step, across * 2 * step, step, Self.snow)
            // The shade stays below and to the right, like the light.
            let shade = max(0, Self.whole(CGFloat(across) * 0.55 + CGFloat(row) * 0.5))
            fill(x + (across - shade) * step, y + row * step, shade * step, step,
                 CGFloat(row) > CGFloat(cells) * 0.35 ? Self.snowLow : Self.snowMiddle)
        }
        guard cells >= 3 else { return }
        // Two dents turn with it.
        for turn in [0, 2.4] {
            let angle = ball.angle + turn, reach = CGFloat(cells) * 0.5
            fill(x + Self.whole(cos(angle) * reach) * step, y + Self.whole(sin(angle) * reach) * step, step, step, Self.snowLow)
        }
    }

    /// The snowman with his things, where he stands.
    mutating func paintSnowman(_ stand: FestiveScene.Stand, pose: FestiveSnowman.Pose) {
        let step = Int(FestiveSnow.cell), columns = FestiveSnowman.columns, rows = FestiveSnowman.rows
        let left = Self.whole(stand.x), top = Self.whole(stand.y) - rows * step
        let cells = FestiveSnowman.cells(stand.count, pose: pose, presents: stand.presents, raised: stand.raised)
        for (index, letter) in cells.enumerated() {
            guard let letter, let color = FestiveSnowman.colors[letter] else { continue }
            fill(left + index % columns * step, top + index / columns * step, step, step, color)
        }
    }

    /// The far sleigh, clear in the open and only a shadow where it passes
    /// behind the row's words and buttons.
    mutating func paintSleigh(at origin: CGPoint, frame: Int, clear: [ClosedRange<CGFloat>]) {
        let left = Self.whole(origin.x), top = Self.whole(origin.y)
        for (dy, row) in FestiveSleigh.frames[frame % FestiveSleigh.frames.count].enumerated() {
            for (dx, letter) in row.enumerated() {
                guard let color = FestiveSleigh.colors[letter] else { continue }
                let open = clear.contains { $0.contains(CGFloat(left + dx)) }
                fill(left + dx, top + dy, 1, 1, color, alpha: open ? 0.72 : 0.2)
            }
        }
    }

    /// The trail behind a spark: how long ago it was there, and how much of it is left.
    private static let trail = [(0.13, 0.2), (0.065, 0.45), (0, 1)]

    mutating func paint(_ fireworks: FestiveFireworks) {
        for rocket in fireworks.rockets {
            fill(Self.whole(rocket.x), Self.whole(rocket.y), 2, 4, rocket.color, alpha: 0.9)
            fill(Self.whole(rocket.x), Self.whole(rocket.y) + 4, 1, 8, rocket.color, alpha: 0.3)
        }
        for spark in fireworks.sparks {
            let left = 1 - spark.age / spark.life
            for (back, dim) in Self.trail {
                let ago = min(back, spark.age), size = back == 0 && left > 0.55 ? 2 : 1
                fill(Self.whole(spark.x - spark.vx * ago), Self.whole(spark.y - spark.vy * ago), size, size, spark.color,
                     alpha: min(1, left * 1.6) * dim)
            }
        }
    }
}
