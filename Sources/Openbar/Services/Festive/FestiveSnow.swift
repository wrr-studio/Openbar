// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// The snow of the open island: flakes that fall, land and pile up on every
/// card and on the floor, and what the pointer does to them. It ploughs a
/// drift, a press shakes a card clean, and a drag rolls a snowball to throw
/// (festive/snow.ts). Only arithmetic here, in points from the top left;
/// FestiveScene draws it.
final class FestiveSnow {
    /// Piles are built from cells this big, as the figures' pixels are.
    static let cell: CGFloat = 2

    enum GroundKind {
        case card, shelf, floor

        /// The most cells that lie here, and the steepest a drift stands, in
        /// cells between two columns.
        fileprivate var most: CGFloat {
            switch self {
            case .card: return 2
            case .shelf: return 4
            case .floor: return 8
            }
        }

        fileprivate var slope: CGFloat {
            switch self {
            case .card: return 0.5
            case .shelf: return 0.6
            case .floor: return 0.75
            }
        }
    }

    /// Something snow lies on, where it is now.
    struct Ground: Equatable {
        var key: AnyHashable
        var kind: GroundKind
        var x, y, width: CGFloat
        /// A card's height, behind which flakes are dimmer; 0 for the others.
        var height: CGFloat = 0
        /// A card's corner, which snow lies along, or the floor's, which rises.
        var radius: CGFloat = 0
        /// 0…1: a card fades with its list's ends.
        var alpha: Double = 1
        /// Cells of snow under a shelf that nothing holds up.
        var under = 0
    }

    final class Pile {
        fileprivate(set) var place: Ground
        /// Cells of snow in each column.
        fileprivate(set) var heights: [CGFloat]
        /// How far under the place's `y` the ground is in each column; not a
        /// number where no snow holds.
        let ground: [CGFloat]
        fileprivate let natural: [CGFloat]
        let most: CGFloat
        let seed: Double

        init(_ place: Ground, seed: Double) {
            let columns = max(1, Int(place.width / cell)), most = place.kind.most
            var ground = [CGFloat](repeating: 0, count: columns), natural = ground
            for column in 0..<columns {
                let inset = min(CGFloat(column) + 0.5, CGFloat(columns - column) - 0.5) * cell
                switch place.kind {
                case .card:
                    // Snow holds from where the corner is flat enough.
                    ground[column] = inset < place.radius * 0.36 ? .nan : Pile.cornerDrop(place.radius, inset)
                case .floor: ground[column] = -Pile.cornerDrop(place.radius, inset)
                case .shelf: break
                }
                guard !ground[column].isNaN else { continue }
                natural[column] = min(most, Pile.naturalHeight(place.kind, column: column, of: columns, seed: seed))
            }
            if place.kind == .card, let first = ground.firstIndex(where: { !$0.isNaN }) {
                // The first cells that hold are thin, whatever the corner's size.
                for step in 0..<4 {
                    for column in [first + step, columns - 1 - first - step] where (0..<columns).contains(column) {
                        natural[column] = min(natural[column], 0.5 + CGFloat(step) * 0.5)
                    }
                }
            }
            self.place = place
            self.ground = ground
            self.natural = natural
            self.most = most
            self.seed = seed
            heights = natural
        }

        /// How far below the top of a round corner its outline is, `inset`
        /// points in from the side.
        private static func cornerDrop(_ radius: CGFloat, _ inset: CGFloat) -> CGFloat {
            guard inset < radius else { return 0 }
            let across = radius - inset
            return radius - max(0, radius * radius - across * across).squareRoot()
        }

        /// The lie of the snow before anyone touches it: waves, thinning out
        /// at both ends.
        private static func naturalHeight(_ kind: GroundKind, column: Int, of columns: Int, seed: Double) -> CGFloat {
            let end = CGFloat(min(column, columns - 1 - column)), at = Double(column)
            let wave = 0.5 + 0.3 * sin(at * 0.13 + seed) + 0.2 * sin(at * 0.051 + seed * 2.7)
            switch kind {
            case .floor: return kind.most * (0.2 + 0.4 * wave) + max(0, 1 - end / 26) * 1.4
            case .shelf:
                let share = (at + 0.5) / Double(columns)
                return kind.most * (0.25 + 0.5 * wave) * min(1, sin(.pi * share) * 1.5)
            // A card's is patchy: thick here, bare there.
            case .card: return max(0, 2.9 * wave - 0.4) * min(1, (end + 1) / 4)
            }
        }

        func holds(_ column: Int) -> Bool { heights.indices.contains(column) && !ground[column].isNaN }

        func column(at x: CGFloat) -> Int { Int(((x - place.x) / cell).rounded(.down)) }

        /// Where the snow's surface is in a column.
        func surface(_ column: Int) -> CGFloat {
            place.y + (ground[column].isNaN ? 0 : ground[column]) - heights[column] * cell
        }

        /// A shelf in the air is a small cloud: the middle, half width and
        /// depth of each puff under it.
        private static let puffs: [(middle: Double, half: Double, depth: Double)] =
            [(0.2, 0.2, 0.6), (0.48, 0.3, 1), (0.79, 0.21, 0.7)]

        /// How many cells the snow in a column hangs over a card's edge, as
        /// icing does, or under a shelf.
        func hang(_ column: Int) -> Int {
            if place.kind == .shelf {
                let share = (Double(column) + 0.5) / Double(heights.count)
                let deep = Self.puffs.map { puff -> Double in
                    let across = (share - puff.middle) / puff.half
                    return puff.depth * max(0, 1 - across * across).squareRoot()
                }
                return Int((Double(place.under) * (deep.max() ?? 0)).rounded())
            }
            guard place.kind == .card, column >= 1, column <= heights.count - 2, ground[column] == 0,
                  min(heights[column - 1], heights[column], heights[column + 1]) >= 0.6 else { return 0 }
            let at = Double(column)
            let wave = 0.45 + 0.8 * sin(at * 0.31 + seed * 5) + 0.6 * sin(at * 0.117 + seed * 3.1)
            return max(0, min(2, Int((wave + 0.5).rounded(.down))))
        }

        /// Snow someone left lying here some time ago, grown back since by
        /// `regrown` cells.
        func recall(_ kept: [CGFloat], regrown: CGFloat) {
            guard !kept.isEmpty else { return }
            for column in heights.indices where holds(column) {
                let old = kept[min(kept.count - 1, column * kept.count / heights.count)]
                heights[column] = old < natural[column] ? min(natural[column], old + regrown)
                    : max(natural[column], old - regrown)
            }
        }

        /// What would change the drift's drawing: its place and its whole cells.
        func combine(into hasher: inout Hasher) {
            hasher.combine(Int(place.x.rounded()))
            hasher.combine(Int(place.y.rounded()))
            hasher.combine(Int((place.alpha * 50).rounded()))
            hasher.combine(place.under)
            for height in heights { hasher.combine(Int8(max(-1, min(100, height.rounded())))) }
        }

        /// Lays `mass` cells around a column, up to what holds there.
        fileprivate func lay(_ mass: CGFloat, around column: Int) {
            for (index, share) in FestiveSnow.spread.enumerated() where holds(column + index - 2) {
                let at = column + index - 2
                heights[at] += max(0, min(most * 1.5 - heights[at], mass * share))
            }
        }
    }

    struct Flake {
        var x, y: CGFloat
        var fall: CGFloat
        var phase: Double
        /// Far flakes are one point wide and never land.
        var far: Bool
        /// How many cards a near flake falls past before it lands on one.
        var passes: Int
    }

    /// Snow thrown by the pointer, a shaken card or a ball.
    struct Clump {
        var x, y, vx, vy: CGFloat
        var size: CGFloat
        /// Cells it adds where it lands.
        var mass: CGFloat
        var age: Double = 0
    }

    struct Ball {
        var x, y: CGFloat
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        var mass: CGFloat = 3
        var held = true
        /// Turns as it rolls, for its shading.
        var angle: CGFloat = 0

        var radius: CGFloat { Ball.radius(mass) }
        static func radius(_ mass: CGFloat) -> CGFloat { min(13, 3 + max(0, mass).squareRoot() * 0.72) }
    }

    private static let gravity: CGFloat = 620
    private static let mostClumps = 260
    private static let flakeMass: CGFloat = 0.34
    /// How a landing piece spreads over its column and the two on either side.
    private static let spread: [CGFloat] = [0.1, 0.2, 0.4, 0.2, 0.1]
    /// How fast a cleared place snows over, and an overfull one sinks, a second.
    private static let regrow: CGFloat = 0.045
    private static let sink: CGFloat = 0.02
    /// Points the pointer goes at most between two looks at the snow under it.
    private static let longestStep: CGFloat = 8

    private(set) var size = CGSize.zero
    private(set) var piles: [Pile] = []
    private(set) var flakes: [Flake] = []
    private(set) var clumps: [Clump] = []
    private(set) var ball: Ball?
    /// What a ball can hit.
    var target: CGRect?
    /// Called when a ball hits the target: from the left (-1) or the right, and how big it was.
    var onHit: ((_ from: CGFloat, _ mass: CGFloat) -> Void)?
    /// No flakes fall and nothing flies: Low Power Mode leaves the drifts, reduced motion too.
    var snows = true
    var flies = true
    private var time = 0.0
    private var loose = 0.0
    private let random: () -> Double

    init(random: @escaping () -> Double = { .random(in: 0..<1) }) { self.random = random }

    func pile(_ key: AnyHashable) -> Pile? { piles.first { $0.place.key == key } }

    /// Takes in where everything lies now. Drifts keep their snow as cards
    /// move, and a new card starts with its own.
    func lay(_ grounds: [Ground], in size: CGSize) {
        self.size = size
        let before = piles
        piles = grounds.enumerated().map { index, ground in
            let old = before.first { $0.place.key == ground.key }
            let columns = max(1, Int(ground.width / Self.cell))
            if let old, old.heights.count == columns, old.place.radius == ground.radius {
                old.place = ground
                return old
            }
            let pile = Pile(ground, seed: old?.seed ?? Double(index) * 1.9 + Double(ground.width) * 0.013)
            if let old {
                // Resized: the drift stretches with it.
                for column in 0..<columns where pile.holds(column) {
                    pile.heights[column] = old.heights[min(old.heights.count - 1, column * old.heights.count / columns)]
                }
            }
            return pile
        }
    }

    /// The wind at a moment, in points a second.
    private var wind: CGFloat { sin(time * 0.23) * 5 + sin(time * 0.071 + 1.3) * 7 }

    /// Flakes for this much sky, already spread over it.
    func fill() {
        let area = size.width * size.height
        let near = min(80, Int((area / 3800).rounded())), far = min(140, Int((area / 2000).rounded()))
        while flakes.count < near + far { flakes.append(flake(far: flakes.count >= near, anywhere: true)) }
        flakes.removeLast(flakes.count - near - far)
    }

    /// No flakes are in the air; the drifts stay.
    func melt() { flakes.removeAll() }

    func isInCard(x: CGFloat, y: CGFloat) -> Bool {
        piles.contains { pile in
            let place = pile.place
            return place.kind == .card && x >= place.x && x < place.x + place.width && y >= place.y && y < place.y + place.height
        }
    }

    private func flake(far: Bool, anywhere: Bool) -> Flake {
        Flake(x: random() * size.width, y: anywhere ? random() * size.height : -4 - random() * 20,
              fall: far ? 9 + random() * 9 : 20 + random() * 15, phase: random() * .pi * 2, far: far,
              passes: Int(random() * Double(piles.count + 1)))
    }

    /// Whether anything still moves by itself.
    var busy: Bool { !clumps.isEmpty || ball != nil || loose > 0 }

    func step(_ seconds: Double) {
        let dt = min(0.05, seconds)
        time += dt
        if snows { fall(dt) }
        throwOn(dt)
        roll(dt)
        settle(dt)
        loose = max(0, loose - dt)
    }

    private func fall(_ dt: Double) {
        let wind = wind
        for index in flakes.indices {
            var flake = flakes[index]
            let before = flake.y
            flake.x += (wind * (flake.far ? 0.45 : 1) + sin(time * 1.1 + flake.phase) * 7) * dt
            flake.y += flake.fall * dt
            if flake.x < -4 { flake.x += size.width + 8 } else if flake.x > size.width + 4 { flake.x -= size.width + 8 }
            let landed = flake.far ? nil : landing(x: flake.x, from: before, to: flake.y) { pile in
                guard pile.place.kind == .card else { return true }
                flake.passes -= 1
                return flake.passes < 0
            }
            if let landed { landed.pile.lay(Self.flakeMass, around: landed.column) }
            flakes[index] = landed != nil || flake.y > size.height + 4 ? self.flake(far: flake.far, anywhere: false) : flake
        }
    }

    /// The pile something falling from `before` to `after` meets, if any.
    private func landing(x: CGFloat, from before: CGFloat, to after: CGFloat,
                         stops: (Pile) -> Bool = { _ in true }) -> (pile: Pile, column: Int)? {
        for pile in piles where pile.place.alpha >= 0.5 {
            let column = pile.column(at: x)
            guard pile.holds(column) else { continue }
            let surface = pile.surface(column)
            if before < surface, after >= surface, stops(pile) { return (pile, column) }
        }
        return nil
    }

    private func throwOn(_ dt: Double) {
        clumps = clumps.compactMap { clump in
            var clump = clump
            let before = clump.y
            clump.age += dt
            clump.vy += Self.gravity * dt
            clump.vx *= 1 - 1.1 * dt
            clump.x += clump.vx * dt
            clump.y += clump.vy * dt
            guard clump.age <= 3, clump.y <= size.height + 6, clump.x >= -6, clump.x <= size.width + 6 else { return nil }
            // What a card loses falls past the others, down to the floor.
            guard clump.vy > 0,
                  let landed = landing(x: clump.x, from: before, to: clump.y, stops: { $0.place.kind != .card })
            else { return clump }
            landed.pile.lay(clump.mass, around: landed.column)
            return nil
        }
    }

    private func throwClump(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, mass: CGFloat) {
        guard flies, clumps.count < Self.mostClumps else { return }
        clumps.append(Clump(x: x, y: y, vx: vx, vy: vy, size: mass > 0.8 ? Self.cell : 1 + random().rounded(), mass: mass))
    }

    private func settle(_ dt: Double) {
        for pile in piles {
            let slope = pile.place.kind.slope, count = pile.heights.count
            for column in 0..<count {
                guard pile.holds(column) else {
                    pile.heights[column] = 0
                    continue
                }
                if pile.holds(column + 1) {
                    let lean = pile.heights[column] - pile.heights[column + 1]
                    if abs(lean) > slope {
                        let moved = (abs(lean) - slope) * min(0.5, dt * 9) * (lean < 0 ? -1 : 1)
                        pile.heights[column] -= moved
                        pile.heights[column + 1] += moved
                    }
                }
                let missing = pile.natural[column] - pile.heights[column]
                if missing > 0 {
                    pile.heights[column] += snows ? min(missing, Self.regrow * dt) : 0
                } else {
                    pile.heights[column] += max(missing, -Self.sink * dt * (pile.heights[column] > pile.most ? 12 : 1))
                }
            }
        }
    }

    // MARK: Playing

    /// The pointer goes through the snow to `x`, `y`, having moved by `dx`,
    /// `dy`: it pushes a heap ahead of itself and some of it flies.
    func brush(x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat) {
        let speed = hypot(dx, dy)
        guard speed >= 0.5 else { return }
        blow(x: x, y: y, dx: dx, dy: dy)
        for back in Self.way(dx, dy) { sweep(x: x - back.dx, y: y - back.dy, dx: dx, dy: dy, speed: speed) }
    }

    /// Places on the way of a move, as what is left to its end: a quick hand is seen only now and then.
    private static func way(_ dx: CGFloat, _ dy: CGFloat) -> [CGVector] {
        let steps = Int((hypot(dx, dy) / longestStep).rounded(.up))
        return (0..<steps).reversed().map { left in
            let share = CGFloat(left) / CGFloat(steps)
            return CGVector(dx: dx * share, dy: dy * share)
        }
    }

    private func sweep(x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat, speed: CGFloat) {
        let ahead = dx == 0 ? 0 : dx < 0 ? -1 : 1, reach = 5
        for pile in piles where pile.place.alpha >= 0.5 {
            let middle = pile.column(at: x)
            guard middle >= -reach, middle < pile.heights.count + reach else { continue }
            var pushed: CGFloat = 0
            for column in (middle - reach)...(middle + reach) where pile.holds(column) {
                let surface = pile.surface(column), floor = pile.place.y + pile.ground[column]
                if y < surface - 5 || y > floor + 8 { continue }
                let depth = min(pile.heights[column], (y + 5 - surface) / Self.cell)
                let off = CGFloat(column - middle) / CGFloat(reach + 1)
                let taken = max(0, depth) * (1 - off * off) * min(1, speed / 7)
                pile.heights[column] -= taken
                pushed += taken
            }
            guard pushed > 0 else { continue }
            loose = 1.5
            var flown = pushed * (ahead == 0 ? 1 : 0.3)
            if ahead != 0 {
                let share = (pushed - flown) / 4
                for step in 0..<4 {
                    let column = middle + ahead * (reach + step)
                    if pile.holds(column), pile.heights[column] < pile.most * 1.5 { pile.heights[column] += share }
                    else { flown += share }
                }
            }
            spray(x: x + CGFloat(ahead * reach), y: y, dx: dx, dy: dy, mass: flown)
        }
    }

    /// Throws `mass` cells up from a place, along with the pointer's move.
    private func spray(x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat, mass: CGFloat) {
        var left = mass
        let push = min(1, hypot(dx, dy) / 12)
        while left > 0.15 {
            let part = min(left, 0.5 + random() * 0.8)
            left -= part
            throwClump(x: x + (random() - 0.5) * 9, y: y - random() * 4,
                       vx: dx * 9 * (0.4 + random() * 0.9) + (random() - 0.5) * 46,
                       vy: -40 - random() * 110 * push + min(0, dy) * 5, mass: part)
        }
    }

    /// Flakes in the air give way to the pointer.
    private func blow(x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat) {
        for index in flakes.indices {
            let away = hypot(flakes[index].x - x, flakes[index].y - y)
            guard away <= 34 else { continue }
            let push = (1 - away / 34) * (flakes[index].far ? 0.35 : 0.8)
            flakes[index].x += max(-9, min(9, dx)) * push
            flakes[index].y += max(-5, min(5, dy)) * push
        }
    }

    /// A press on a card shakes the snow off it.
    func shake(_ key: AnyHashable) {
        guard let pile = pile(key) else { return }
        loose = 1.5
        for column in pile.heights.indices where pile.heights[column] >= 0.3 {
            let taken = pile.heights[column] * (0.55 + random() * 0.4)
            pile.heights[column] -= taken
            guard column % 3 == 0 else { continue }
            throwClump(x: pile.place.x + (CGFloat(column) + 0.5) * Self.cell, y: pile.surface(column) - 1,
                       vx: (random() - 0.5) * 70, vy: -30 - random() * 70, mass: taken)
        }
    }

    /// A press on free ground: a snowball in the hand.
    func grab(x: CGFloat, y: CGFloat) {
        guard flies else { return }
        ball = Ball(x: x, y: y)
    }

    /// The hand moves: the ball follows and takes up the snow it rolls through.
    func drag(x: CGFloat, y: CGFloat) {
        guard var ball, ball.held else { return }
        let dx = x - ball.x, dy = y - ball.y
        ball.x = x
        ball.y = y
        ball.angle += dx / max(4, ball.radius)
        if hypot(dx, dy) >= 0.5 {
            for back in Self.way(dx, dy) { gather(&ball, x: x - back.dx, y: y - back.dy) }
        }
        self.ball = ball
    }

    private func gather(_ ball: inout Ball, x: CGFloat, y: CGFloat) {
        let radius = ball.radius
        let reach = Int((radius / Self.cell).rounded(.up)) + 1
        for pile in piles where pile.place.alpha >= 0.5 {
            let middle = pile.column(at: x)
            for column in (middle - reach)...(middle + reach) where pile.holds(column) {
                let surface = pile.surface(column), off = CGFloat(column - middle) * Self.cell
                let bottom = y + max(0, (radius + 2) * (radius + 2) - off * off).squareRoot()
                if bottom < surface || y - radius > pile.place.y + pile.ground[column] + 2 { continue }
                let taken = min(pile.heights[column], (bottom - surface) / Self.cell) * 0.6
                pile.heights[column] -= taken
                ball.mass = min(230, ball.mass + taken)
                loose = 1.5
            }
        }
    }

    /// The hand lets go at this speed, in points a second.
    func release(vx: CGFloat, vy: CGFloat) {
        guard ball?.held == true else { return }
        let speed = hypot(vx, vy), share = speed > 1100 ? 1100 / speed : 1
        ball?.held = false
        ball?.vx = vx * share
        ball?.vy = vy * share
    }

    private func roll(_ dt: Double) {
        guard var ball, !ball.held else { return }
        let radius = ball.radius
        // In small steps, so a fast ball goes through nothing.
        let steps = max(1, Int((hypot(ball.vx, ball.vy) * dt / 5).rounded(.up)))
        let part = dt / Double(steps)
        for _ in 0..<steps {
            ball.vy += Self.gravity * 1.25 * part
            let before = ball.y
            ball.x += ball.vx * part
            ball.y += ball.vy * part
            ball.angle += ball.vx * part / max(4, radius)
            if let target, target.insetBy(dx: -radius, dy: -radius).contains(CGPoint(x: ball.x, y: ball.y)) {
                onHit?(ball.vx >= 0 ? -1 : 1, ball.mass)
                return burst(ball, on: nil)
            }
            if ball.x < radius || ball.x > size.width - radius { return burst(ball, on: nil) }
            if ball.vy > 0, let landed = landing(x: ball.x, from: before + radius, to: ball.y + radius) {
                return burst(ball, on: landed)
            }
            if ball.y - radius > size.height { return burst(ball, on: nil) }
        }
        self.ball = ball
    }

    /// The ball breaks: some of it stays where it landed and the rest flies.
    private func burst(_ ball: Ball, on landed: (pile: Pile, column: Int)?) {
        self.ball = nil
        loose = 1.5
        let pieces = min(34, Int((7 + ball.mass * 0.35).rounded()))
        var mass = ball.mass
        if let landed {
            let heap = mass * 0.45, spread = max(2, Int((ball.radius / Self.cell).rounded(.up)))
            mass -= heap
            for step in -spread...spread where landed.pile.holds(landed.column + step) {
                landed.pile.lay(heap / CGFloat(spread) * (1 - CGFloat(abs(step)) / CGFloat(spread + 1)),
                                around: landed.column + step)
            }
        }
        for _ in 0..<pieces {
            let angle = random() * .pi * 2, speed = 30 + random() * 130
            throwClump(x: ball.x + cos(angle) * 3, y: ball.y + sin(angle) * 3 - 2,
                       vx: cos(angle) * speed + ball.vx * (landed == nil ? -0.12 : 0.22),
                       vy: sin(angle) * speed * 0.7 - 70 + min(0, ball.vy * 0.1), mass: min(2, mass / CGFloat(pieces)))
        }
    }

    /// Snow bursting out of a place: the snowman falling apart, or a present opening.
    func puff(x: CGFloat, y: CGFloat, pieces: Int, speed: Double = 120) {
        loose = 1.5
        for _ in 0..<pieces {
            let angle = .pi + random() * .pi, fast = speed * (0.35 + random() * 0.75)
            throwClump(x: x + (random() - 0.5) * 16, y: y, vx: cos(angle) * fast, vy: sin(angle) * fast, mass: 0.7)
        }
    }
}
