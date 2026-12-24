// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import AppKit
import QuartzCore

/// Flakes as small plain layers around one point.
final class FestiveFlakesLayer: CALayer {
    struct Mark {
        var frame: CGRect
        var color: CGColor
        var alpha: Double
    }

    func show(_ marks: [Mark]) {
        for _ in (sublayers?.count ?? 0)..<max(sublayers?.count ?? 0, marks.count) { addSublayer(CALayer()) }
        for (index, flake) in (sublayers ?? []).enumerated() {
            flake.isHidden = index >= marks.count
            guard index < marks.count else { continue }
            flake.frame = marks[index].frame
            flake.backgroundColor = marks[index].color
            flake.opacity = Float(marks[index].alpha)
        }
    }
}

/// The closed island's snowfall (festive/IslandFlurry.tsx). It snows while
/// agents work, in a short gust every minute or so otherwise, and a few
/// flakes shake loose when the pointer comes, a turn finishes or the island
/// closes. Nothing runs in between.
final class FestiveFlurryEngine {
    private static let gust = 6.0
    private static let quiet = 40.0...70.0
    /// The pointer shakes snow loose at most this often.
    private static let shakesAgain = 4.0
    private static let snow = FestivePixels.snow.cgColor()
    private static let confetti = FestiveLights.colors.map { $0.cgColor() }

    /// Over the island's black and outside it, both around the island's
    /// middle on its edge.
    let inside = FestiveFlakesLayer()
    let outside = FestiveFlakesLayer()
    private let view: NSView
    private lazy var ticker = FestiveTicker(view: view) { [weak self] in self?.beat() }
    private var flurry = FestiveFlurry()
    private var sky: FestiveFlurry.Sky?
    private var last = 0.0
    private var gustUntil = 0.0
    private var gustDue = CACurrentMediaTime() + 3
    private var shaken = -Double.infinity

    var mood = FestiveLights.Mood.rest { didSet { if mood != oldValue { wake() } } }
    /// On, on screen, and allowed to move.
    var shown = false { didSet { if shown != oldValue { wake() } } }
    /// The island is open: its page has snow of its own.
    var away = false {
        didSet {
            guard away != oldValue else { return }
            wake()
            if !away { shake(9) }
        }
    }

    init(view: NSView) { self.view = view }

    func stop() { ticker.stop() }

    /// Where the island's middle is on its edge, in its own points. Flakes keep their places while the outline moves.
    func follow(_ island: FestiveIsland) -> CGPoint {
        let next = FestiveFlurry.Sky(size: island.frame.size, edge: island.edge, shapeFit: island.shapeFit,
                                     floatingGap: island.floatingGap)
        if next != sky { sky = next; draw() }
        return next.origin
    }

    /// A few flakes at once; the pointer's are held back a while.
    func shake(_ count: Int, often: Bool = true) {
        let time = CACurrentMediaTime()
        guard shown, !away, let sky, often || time - shaken >= Self.shakesAgain else { return }
        shaken = time
        flurry.shake(count, in: sky)
        wake()
    }

    private func wake() {
        ticker.stop()
        guard shown, !away else { flurry.clear(); return draw() }
        last = CACurrentMediaTime()
        beat()
    }

    private func beat() {
        guard shown, !away, let sky else { return }
        let time = CACurrentMediaTime(), steady = mood == .work || mood == .wait, party = mood == .party
        // After a quiet spell the clock starts over.
        if time - last > 0.5 { last = time }
        if !steady, !party, time >= gustDue {
            gustUntil = time + Self.gust
            gustDue = time + Self.gust + .random(in: Self.quiet)
        }
        let snowing = steady || party || time < gustUntil
        flurry.confetti = party
        flurry.step(min(0.25, time - last), in: sky, rate: snowing ? sky.rate * (party ? 3 : 1) : 0)
        last = time
        draw()
        if snowing || flurry.falls { ticker.run(at: FestiveBeat.slow) } else { ticker.wait(max(0.1, gustDue - time)) }
    }

    private func draw() {
        guard let sky else { return }
        var over: [FestiveFlakesLayer.Mark] = [], past: [FestiveFlakesLayer.Mark] = []
        for flake in flurry.flakes {
            let look = FestiveFlurry.look(flake, in: sky)
            guard look.alpha > 0 else { continue }
            let mark = FestiveFlakesLayer.Mark(
                frame: CGRect(x: flake.x.rounded(), y: flake.y.rounded(), width: look.cell, height: look.cell),
                color: flake.tint.map { Self.confetti[$0] } ?? Self.snow, alpha: look.alpha)
            if look.outside { past.append(mark) } else { over.append(mark) }
        }
        CATransaction.still {
            inside.show(over)
            outside.show(past)
        }
    }
}
