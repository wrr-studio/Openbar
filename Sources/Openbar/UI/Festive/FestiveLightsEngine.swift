// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import AppKit
import QuartzCore

/// An island as it is drawn now, on screen.
struct FestiveIsland: Equatable {
    var frame: CGRect
    var edge: NotchEdge
    var shapeFit: NotchShapeFit
    var floatingGap: CGFloat?

    /// The same outline, wherever it is.
    func hasShape(of other: FestiveIsland) -> Bool {
        frame.size == other.frame.size && edge == other.edge && shapeFit == other.shapeFit && floatingGap == other.floatingGap
    }

    /// A point of the screen in the island's own, which run down from its top left.
    func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y) }
}

/// The lights of one island. They follow its outline frame by frame, tell
/// what the agents are doing and answer the pointer (festive/FairyLights.tsx).
/// At rest a bulb blinks every few seconds and nothing runs in between.
final class FestiveLightsEngine {
    /// How far from the pointer a bulb brightens.
    private static let near: CGFloat = 42
    /// How hard each point it moves pushes a bulb: at an easy pace it swings out by some 25 degrees.
    private static let push: CGFloat = 0.22
    /// At rest one bulb blinks after this long.
    private static let blinksAfter = 2.6...6.4

    let layer = FestiveLightsLayer()
    private let view: NSView
    private lazy var ticker = FestiveTicker(view: view) { [weak self] in self?.tick() }
    private var island: FestiveIsland?
    private var string: FestiveLights.LightString?
    private var swing = FestiveLights.Swing()
    private var blinks: [Int: Double] = [:]
    private var blinkDue: Double?
    private var pointer = (point: CGPoint.zero, strength: 0.0, inside: false)
    private var last = CACurrentMediaTime()

    var mood = FestiveLights.Mood.rest { didSet { if mood != oldValue { draw() } } }
    /// Steady lights: Reduce Motion or Low Power Mode.
    var calm = false { didSet { if calm != oldValue { draw() } } }
    /// On, and on screen.
    var shown = false { didSet { if shown != oldValue { draw() } } }
    private var sweep: Double?

    init(view: NSView) { self.view = view }

    func stop() { ticker.stop() }

    /// A green wave for a turn that finished.
    func sweep(from start: Double) {
        sweep = start
        draw()
    }

    /// The outline changed: bulbs lag behind a string that grows.
    func follow(_ next: FestiveIsland) {
        guard island?.hasShape(of: next) != true else { island = next; return }
        let before = island
        island = next
        if let before, before.edge == next.edge, !calm, let string {
            let grew = next.edge.local(next.frame.size).width - next.edge.local(before.frame.size).width
            if abs(grew) > 0.4 {
                for bulb in string.bulbs {
                    let share = min(1, abs(bulb.along) / 90) * (bulb.along < 0 ? -1 : 1)
                    swing.push(bulb.index, by: min(0.5, abs(grew) * 0.02) * (grew < 0 ? -1 : 1) * share)
                }
            }
        }
        string = nil
        draw()
    }

    func point(at place: CGPoint, dx: CGFloat) {
        pointer.point = place
        pointer.inside = true
        guard shown, !calm else { return }
        for bulb in string?.bulbs ?? [] {
            let away = distance(bulb)
            guard away < Self.near * 0.7 else { continue }
            swing.push(bulb.index, by: -max(-14, min(14, dx)) * Self.push * (1 - away / Self.near))
        }
        ticker.run(at: FestiveScene.everyFrame)
    }

    func leave() {
        pointer.inside = false
        if shown { ticker.run(at: FestiveScene.everyFrame) }
    }

    private func distance(_ bulb: FestiveLights.Bulb) -> CGFloat {
        hypot(bulb.middle.x - pointer.point.x, bulb.middle.y - pointer.point.y)
    }

    private func tick() {
        let time = CACurrentMediaTime()
        if let due = blinkDue, time >= due - 0.01 {
            blinkDue = nil
            if let bulb = string?.bulbs.randomElement() { blinks[bulb.index] = time }
        }
        draw()
    }

    private func draw() {
        guard shown, let island else { return ticker.stop() }
        let time = CACurrentMediaTime(), passed = min(0.1, time - last)
        last = time
        let swung = swing.moves
        if calm { swing.still() } else { swing.step(passed) }
        let wanted = pointer.inside && !calm ? 1.0 : 0
        pointer.strength += (wanted - pointer.strength) * min(1, passed * 9)
        if abs(wanted - pointer.strength) < 0.02 { pointer.strength = wanted }
        blinks = blinks.filter { time - $0.value <= FestiveLights.blink }
        if let start = sweep, calm || time - start > FestiveLights.sweep { sweep = nil }

        let hung = string.flatMap { swung ? nil : $0 }
            ?? FestiveLights.string(size: island.frame.size, edge: island.edge, shapeFit: island.shapeFit,
                                    floatingGap: island.floatingGap, lean: swing.lean)
        string = hung
        // Steady moods stand at their brightest.
        var moment = FestiveLights.Moment(mood: mood, time: calm ? (mood == .wait ? 1.2 : 0) : time, blinks: blinks, sweep: sweep)
        if pointer.strength > 0 {
            moment.near = { [self] in pointer.strength * max(0, 1 - Double(distance($0) / Self.near)) }
        }
        layer.show(hung, at: moment, scale: view.window?.backingScaleFactor ?? 2)
        plan(at: time, settling: pointer.strength != wanted)
    }

    /// When the next frame is worth drawing: with the display while something
    /// moves, else on the beat of the mood, else at the next blink.
    private func plan(at time: Double, settling: Bool) {
        guard !calm else { return ticker.stop() }
        if swing.moves || settling { return ticker.run(at: FestiveScene.everyFrame) }
        let rate = sweep != nil ? FestiveBeat.lively : blinks.isEmpty ? FestiveLights.rate(mood) : FestiveBeat.slow
        if rate > 0 { return ticker.run(at: rate) }
        let due = blinkDue ?? time + .random(in: Self.blinksAfter)
        blinkDue = due
        ticker.wait(max(0.05, due - time))
    }
}
