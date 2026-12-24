// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// The snowfall of the closed island: a few flakes sift through it, dim
/// behind what it says, and on out of it for a little way (festive/flurry.ts).
/// Points here are measured from where the island touches its edge, in the
/// middle, so the flakes stay where they are while it changes its size.
struct FestiveFlurry {
    /// How far outside the island a flake is seen.
    static let reach: CGFloat = 36
    private static let most = 34

    struct Flake: Equatable {
        var x, y: CGFloat
        var vx: CGFloat
        var fall: CGFloat
        var phase: Double
        var far: Bool
        /// Its place among the lights' colours: confetti at New Year.
        var tint: Int?
    }

    /// Where flakes fall. `top` and `bottom` take in the stretch outside the island.
    struct Sky: Equatable {
        /// The island's middle on its edge, in the island's own points.
        var origin: CGPoint
        var left, right, top, bottom: CGFloat
        /// The part over the island, its flat half and its corner.
        var innerTop, innerBottom: CGFloat
        var flat, radius: CGFloat
        var edge: NotchEdge

        /// The sky of an island of screen `size`, which ends `reach` points outside it.
        init(size: CGSize, edge: NotchEdge, shapeFit: NotchShapeFit, floatingGap: CGFloat?,
             reach: CGFloat = FestiveFlurry.reach) {
            let contour = FestiveLights.Contour(size: edge.local(size), shapeFit: shapeFit, floatingGap: floatingGap)
            let gap = floatingGap ?? 0
            let half = max(4, contour.flat + contour.radius - 3)
            origin = FestiveLights.turn(CGPoint(x: contour.middle, y: 0), in: size, on: edge)
            flat = contour.flat
            radius = contour.radius
            self.edge = edge
            switch edge {
            case .top:
                (left, right) = (-half, half)
                (innerTop, innerBottom) = (gap, contour.depth)
            case .left, .right:
                let near = gap + 3, end = max(gap + 5, contour.depth - 3)
                (left, right) = edge == .left ? (near, end) : (-end, -near)
                (innerTop, innerBottom) = (-half, half)
            }
            top = innerTop
            bottom = innerBottom + reach
        }

        /// Where the island ends under `x`, on its free side.
        func outline(at x: CGFloat) -> CGFloat {
            let past = abs(x) - flat
            guard past > 0, edge == .top else { return innerBottom }
            return innerBottom - radius + max(0, radius * radius - past * past).squareRoot()
        }

        /// Flakes a second while it snows: a long strip needs more to look the same.
        var rate: Double { min(6, max(1.4, Double(right - left) / 62)) }
    }

    /// How a flake shows, `cell` points large: dim over the island, clear
    /// outside it, gone at the sky's end.
    static func look(_ flake: Flake, in sky: Sky) -> (alpha: Double, cell: CGFloat, outside: Bool) {
        let cell: CGFloat = flake.far ? 1 : 2, strength = flake.far ? 0.55 : 1
        let past = max(sky.top - flake.y - cell, flake.y - sky.outline(at: flake.x))
        if past > 0 {
            let reach = max(1, sky.bottom - sky.innerBottom)
            return (0.92 * strength * max(0, 1 - Double(past / reach)), cell, true)
        }
        // It comes out of the island's own top edge softly.
        return (0.42 * strength * min(1, max(0, Double(flake.y - sky.top)) / 5), cell, false)
    }

    private(set) var flakes: [Flake] = []
    /// New flakes come in the lights' colours.
    var confetti = false
    private var due = 0.0
    private let random: () -> Double

    init(random: @escaping () -> Double = { .random(in: 0..<1) }) { self.random = random }

    var falls: Bool { !flakes.isEmpty }

    private func flake(x: CGFloat, y: CGFloat, vx: CGFloat = 0) -> Flake {
        let far = random() < 0.4
        return Flake(x: x, y: y, vx: vx, fall: far ? 9 + random() * 5 : 15 + random() * 9,
                     phase: random() * .pi * 2, far: far,
                     tint: confetti ? Int(random() * Double(FestiveLights.colors.count)) : nil)
    }

    /// Moves everything on by `seconds`, letting in `rate` flakes a second.
    mutating func step(_ seconds: Double, in sky: Sky, rate: Double) {
        for index in flakes.indices {
            flakes[index].phase += seconds * 1.6
            flakes[index].vx *= exp(-seconds * 2.4)
            flakes[index].x += (flakes[index].vx + sin(flakes[index].phase) * 4) * seconds
            flakes[index].y += flakes[index].fall * seconds
        }
        flakes.removeAll { $0.y >= sky.bottom }
        guard rate > 0 else { due = 0; return }
        due += seconds * rate
        while due >= 1 {
            due -= 1
            guard flakes.count < Self.most else { continue }
            flakes.append(flake(x: sky.left + random() * (sky.right - sky.left), y: sky.top))
        }
    }

    /// Shakes `count` flakes off the island's lower side.
    mutating func shake(_ count: Int, in sky: Sky) {
        for _ in 0..<count where flakes.count < Self.most {
            let x = sky.left + random() * (sky.right - sky.left)
            let y = sky.outline(at: x) - 2 - random() * 12
            flakes.append(flake(x: x, y: y, vx: (random() - 0.5) * 22))
        }
    }

    mutating func clear() { flakes.removeAll() }
}
