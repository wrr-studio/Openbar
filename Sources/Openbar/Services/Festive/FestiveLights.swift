// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// A colour as both apps write it down, each part from 0 to 255.
struct FestiveColor: Equatable {
    var red, green, blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(hex: UInt32) {
        self.init(Double(hex >> 16 & 255), Double(hex >> 8 & 255), Double(hex & 255))
    }

    func mixed(with other: FestiveColor, _ share: Double) -> FestiveColor {
        FestiveColor(red + (other.red - red) * share, green + (other.green - green) * share,
                     blue + (other.blue - blue) * share)
    }
}

/// The string of lights along the island's free edge: where the cord and
/// each bulb hang, and how bright each is at a moment (festive/lights.ts).
/// Plain arithmetic, so both apps draw the same string.
enum FestiveLights {
    enum Mood {
        /// Nothing going on: steady, with a bulb blinking now and then.
        case rest
        /// Agents at work: a slow wave runs along the string.
        case work
        /// A session waits for the person: every bulb breathes over to amber and back.
        case wait
        /// New Year: the colours run along the string.
        case party
    }

    /// Red, gold, green, blue and warm white, in the order they hang.
    static let colors = [FestiveColor(255, 90, 78), FestiveColor(255, 194, 75), FestiveColor(79, 211, 123),
                         FestiveColor(88, 166, 255), FestiveColor(255, 236, 204)]
    static let amber = FestiveColor(255, 186, 66)
    static let finished = FestiveColor(96, 224, 138)

    /// Along the string between bulbs, in points.
    static let spacing: CGFloat = 13
    /// Bulbs between two hooks.
    static let bulbsPerSwag = 4
    /// How far the cord sags between hooks.
    static let sag: CGFloat = 3
    /// How far the string climbs each end: under half of it, so a closed
    /// island's cord stays off the display's edge.
    private static let mostRise: CGFloat = 14
    private static let riseShare: CGFloat = 0.4
    /// Within this many points of an end no bulb hangs, and as many after them
    /// the last one grows in.
    private static let bare: CGFloat = 3
    private static let growsIn: CGFloat = 4
    /// From the cord to a bulb's middle, and a bulb's own size.
    static let drop: CGFloat = 3.4
    static let bulbSize = CGSize(width: 3.8, height: 5.4)
    /// Everything the string draws stays this close to the outline.
    static let depth = sag + drop + bulbSize.height / 2 + 0.6
    /// How far a bulb's glow reaches.
    static let glow: CGFloat = 13

    struct Bulb: Equatable {
        /// Its number along the string: 0 right of the middle, -1 left of it.
        var index: Int
        var middle: CGPoint
        /// Where on the cord it hangs from.
        var hook: CGPoint
        /// The way it points, a unit vector.
        var direction: CGVector
        /// From the middle of the string, along it, negative to the left.
        var along: CGFloat
        /// 0…1: bulbs at the ends grow in as the string lengthens.
        var scale: CGFloat
    }

    struct LightString: Equatable {
        var bulbs: [Bulb]
        /// The cord as points to draw through.
        var cord: [CGPoint]
        /// From the middle to either end.
        var half: CGFloat
    }

    /// The free side of an outline as seen from its edge: a flat run, two
    /// round corners, two short ends.
    struct Contour: Equatable {
        /// Half the flat part, the corner's radius and the run up each end.
        var flat: CGFloat
        var radius: CGFloat
        var rise: CGFloat
        /// The middle of the flat part, and its depth from the edge.
        var middle: CGFloat
        var depth: CGFloat

        var half: CGFloat { flat + .pi / 2 * radius + rise }

        /// The outline of a surface of `size` as seen from its edge.
        init(size: CGSize, shapeFit: NotchShapeFit, floatingGap: CGFloat?) {
            if let floatingGap {
                let body = NotchLayout.capsuleBody(in: CGRect(origin: .zero, size: size), gap: floatingGap)
                radius = min(NotchLayout.capsuleRadius(height: body.height) * shapeFit.roundness,
                             body.height / 2, body.width / 2)
                flat = max(0, body.width / 2 - radius)
                rise = Contour.climb(body.height - 2 * radius)
                middle = body.midX
                depth = body.maxY
                return
            }
            let shoulder = shapeFit.shoulder(height: size.height, width: size.width)
            radius = max(0, min(shapeFit.radius(height: size.height), size.height / 2, size.width / 2 - shoulder))
            flat = max(0, size.width / 2 - shoulder - radius)
            rise = Contour.climb(size.height - radius - shapeFit.rise(height: size.height))
            middle = size.width / 2
            depth = size.height
        }

        private static func climb(_ straight: CGFloat) -> CGFloat {
            max(0, min(straight * FestiveLights.riseShare, FestiveLights.mostRise))
        }

        /// The outline's point `along` from the middle, with its outward normal.
        func point(at along: CGFloat) -> (point: CGPoint, normal: CGVector) {
            let side: CGFloat = along < 0 ? -1 : 1
            let distance = abs(along)
            if distance <= flat { return (CGPoint(x: middle + along, y: depth), CGVector(dx: 0, dy: 1)) }
            let arc = .pi / 2 * radius
            if distance <= flat + arc, radius > 0 {
                let angle = (distance - flat) / radius
                return (CGPoint(x: middle + side * (flat + sin(angle) * radius), y: depth - radius + cos(angle) * radius),
                        CGVector(dx: side * sin(angle), dy: cos(angle)))
            }
            return (CGPoint(x: middle + side * (flat + radius), y: depth - radius - (distance - flat - arc)),
                    CGVector(dx: side, dy: 0))
        }
    }

    /// How far the cord hangs from the outline `along` from the middle:
    /// nothing at a hook, most between two.
    static func sag(at along: CGFloat) -> CGFloat {
        let swag = CGFloat(bulbsPerSwag) * spacing
        let place = along.truncatingRemainder(dividingBy: swag)
        let share = (place < 0 ? place + swag : place) / swag
        return sag * 4 * share * (1 - share)
    }

    /// A point as seen from the edge, turned to where it is on screen in an
    /// island of screen `size`; both run down from the top left.
    static func turn(_ point: CGPoint, in size: CGSize, on edge: NotchEdge) -> CGPoint {
        switch edge {
        case .top: return point
        case .left: return CGPoint(x: point.y, y: point.x)
        case .right: return CGPoint(x: size.width - point.y, y: point.x)
        }
    }

    /// The cord's distance from the outline on a string that reaches `half`
    /// each way: its ends are pinned to it.
    private static func gap(at along: CGFloat, half: CGFloat) -> CGFloat {
        0.6 + sag(at: along) * min(1, max(0, half - abs(along)) / spacing)
    }

    /// The string of an island of screen `size`. Bulbs keep their distance
    /// from the middle, so while the island grows the string only gets
    /// longer at its ends. `lean` turns a bulb, in radians.
    static func string(size: CGSize, edge: NotchEdge, shapeFit: NotchShapeFit, floatingGap: CGFloat?,
                       lean: (Int) -> CGFloat = { _ in 0 }) -> LightString {
        let contour = Contour(size: edge.local(size), shapeFit: shapeFit, floatingGap: floatingGap)
        let half = contour.half
        let origin = turn(.zero, in: size, on: edge)
        func hung(_ along: CGFloat) -> (hook: CGPoint, normal: CGVector) {
            let (point, normal) = contour.point(at: along)
            let away = gap(at: along, half: half)
            let toward = turn(CGPoint(x: normal.dx, y: normal.dy), in: size, on: edge)
            return (turn(CGPoint(x: point.x + normal.dx * away, y: point.y + normal.dy * away), in: size, on: edge),
                    CGVector(dx: toward.x - origin.x, dy: toward.y - origin.y))
        }

        let steps = max(2, Int((2 * half / 3).rounded(.up)))
        let cord = (0...steps).map { hung(-half + 2 * half * CGFloat($0) / CGFloat(steps)).hook }

        var bulbs: [Bulb] = []
        let count = Int((half / spacing).rounded(.up))
        for index in -count..<max(count, -count) {
            let along = (CGFloat(index) + 0.5) * spacing
            let scale = min(1, (half - abs(along) - bare) / growsIn)
            guard scale > 0 else { continue }
            let (hook, normal) = hung(along)
            // On an upright run a bulb's weight pulls it down a little.
            let length = max(hypot(normal.dx, normal.dy + 0.55), 0.001)
            var direction = CGVector(dx: normal.dx / length, dy: (normal.dy + 0.55) / length)
            let angle = lean(index)
            if angle != 0 {
                direction = CGVector(dx: direction.dx * cos(angle) - direction.dy * sin(angle),
                                     dy: direction.dx * sin(angle) + direction.dy * cos(angle))
            }
            let middle = CGPoint(x: hook.x + direction.dx * drop, y: hook.y + direction.dy * drop)
            bulbs.append(Bulb(index: index, middle: middle, hook: hook, direction: direction, along: along,
                              scale: scale))
        }
        return LightString(bulbs: bulbs, cord: cord, half: half)
    }

    // MARK: Brightness

    /// A calm string's brightness, with a little difference from bulb to bulb.
    static let steady = 0.82
    /// How long a blink of one bulb takes.
    static let blink = 0.9
    /// A finished session's sweep, from the middle to both ends, twice.
    static let sweep = 1.7
    /// One turn of the wave while agents work, and one breath while a session waits.
    static let wave = 1.9
    static let breath = 2.4

    struct Moment {
        var mood: Mood
        /// Seconds.
        var time: Double
        /// The bulbs that blink, by index, with when each started.
        var blinks: [Int: Double] = [:]
        /// When a sweep for a finished session started.
        var sweep: Double?
        /// 0…1 for each bulb the pointer is near.
        var near: (Bulb) -> Double = { _ in 0 }
    }

    /// How a bulb looks at a moment.
    struct Look: Equatable {
        /// Its own colour, as a place in `colors`.
        var own: Int
        /// The colour that says something, laid over its own by `share`.
        var over: FestiveColor?
        var share: Double
        /// How bright it is, 0…1.
        var level: Double

        /// The colour it comes to.
        var color: FestiveColor {
            over.map { FestiveLights.colors[own].mixed(with: $0, share) } ?? FestiveLights.colors[own]
        }
    }

    static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private static func place(_ index: Int) -> Int {
        ((index % colors.count) + colors.count) % colors.count
    }

    static func look(_ bulb: Bulb, half: CGFloat, at moment: Moment) -> Look {
        let time = moment.time, index = Double(bulb.index)
        var look = Look(own: place(bulb.index), over: nil, share: 0, level: steady + 0.1 * sin(index * 2.4))
        switch moment.mood {
        case .wait:
            let breath = 0.5 - 0.5 * cos(time / Self.breath * 2 * .pi)
            look.over = amber
            look.share = 0.12 + 0.88 * smooth(breath * 1.25)
            look.level = 0.58 + 0.4 * breath
        case .party:
            look.own = place(bulb.index - Int((time * 2).rounded(.down)))
            look.level = 0.3 + 0.7 * smooth(0.5 + 0.5 * cos((index / 4 - time / 1.1) * 2 * .pi))
        case .work:
            // The wave runs from left to right, one bulb in three bright.
            look.level = 0.42 + 0.56 * smooth(0.5 + 0.5 * cos((index / 3 - time / wave) * 2 * .pi))
        case .rest:
            if let start = moment.blinks[bulb.index] {
                let age = (time - start) / blink
                if (0...1).contains(age) { look.level *= 1 - 0.72 * sin(age * .pi) }
            }
        }
        if let start = moment.sweep {
            let age = (time - start) / sweep
            if (0...1).contains(age) {
                let front = (age * 2).truncatingRemainder(dividingBy: 1) * (Double(half) + 40)
                let lead = 1 - min(1, abs(abs(Double(bulb.along)) - front) / 46)
                let green = smooth(lead) * (age > 0.92 ? (1 - age) / 0.08 : 1)
                // Where the green passes it takes over from the amber.
                if green > look.share || look.over == nil {
                    look.over = finished
                    look.share = green
                }
                look.level = max(look.level, 0.35 + 0.65 * green)
            }
        }
        let near = moment.near(bulb)
        if near > 0 { look.level += (1 - look.level) * near }
        look.level = min(1, max(0, look.level))
        return look
    }

    /// How many times a second the string is worth drawing in this mood; at
    /// rest it only changes when a bulb blinks.
    static func rate(_ mood: Mood) -> Double {
        switch mood {
        case .rest: return 0
        case .party: return FestiveBeat.lively
        case .work, .wait: return FestiveBeat.slow
        }
    }

    // MARK: Swinging

    /// Each bulb on its cord: pushed by the island growing or by the pointer,
    /// it swings out within about a second.
    struct Swing {
        private static let stiffness: CGFloat = 110
        private static let damping: CGFloat = 2.6
        private static let mostLean: CGFloat = 0.9
        private var bulbs: [Int: (angle: CGFloat, speed: CGFloat)] = [:]

        var moves: Bool { !bulbs.isEmpty }

        func lean(_ index: Int) -> CGFloat { bulbs[index]?.angle ?? 0 }

        mutating func push(_ index: Int, by speed: CGFloat) {
            var bulb = bulbs[index] ?? (0, 0)
            bulb.speed = min(9, max(-9, bulb.speed + speed))
            bulbs[index] = bulb
        }

        /// Moves every bulb on by `seconds`.
        mutating func step(_ seconds: Double) {
            let seconds = min(0.1, seconds)
            let steps = max(1, Int((seconds / 0.012).rounded(.up)))
            let dt = CGFloat(seconds) / CGFloat(steps)
            for (index, start) in bulbs {
                var bulb = start
                for _ in 0..<steps {
                    bulb.speed += (-Self.stiffness * bulb.angle - Self.damping * bulb.speed) * dt
                    bulb.angle = min(Self.mostLean, max(-Self.mostLean, bulb.angle + bulb.speed * dt))
                }
                bulbs[index] = abs(bulb.angle) < 0.012 && abs(bulb.speed) < 0.12 ? nil : bulb
            }
        }

        mutating func still() { bulbs.removeAll() }
    }
}
