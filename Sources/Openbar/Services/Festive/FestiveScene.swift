// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// The winter scene behind the open island's page: snow that falls and piles
/// up on the cards, a snowman in the free part of the top row, a sleigh now
/// and then (festive/Scene.tsx). It rests when nobody has touched it for a
/// while. It draws into a picture of one pixel a point; FestiveSceneView
/// shows that and passes the pointer on. Times are in seconds, on one clock.
final class FestiveScene {
    /// A card of the page, in the island's points.
    struct Card: Equatable {
        var key: AnyHashable
        var frame: CGRect
        var radius: CGFloat
        /// What it scrolls in, if it does.
        var clip: CGRect?

        /// A card's snow fades with its list's ends, and once a side is cut off.
        fileprivate var alpha: Double {
            guard let clip else { return 1 }
            let sides = min(frame.minX - clip.minX, clip.maxX - frame.maxX)
            return max(0, min(1, (frame.minY - clip.minY + 6) / 6, (clip.maxY - frame.minY) / 18, (sides + 24) / 24))
        }
    }

    /// The cards of a page that snow settles on: the outermost, round and large enough.
    static func cards(among found: [Card], in size: CGSize) -> [Card] {
        let large = found.filter {
            $0.alpha > 0 && $0.radius >= 7 && $0.frame.height >= 28 && $0.frame.width >= min(90, size.width * 0.3)
        }
        let outermost = large.indices.filter { index in
            !large.indices.contains {
                $0 != index && large[$0].frame.contains(large[index].frame) && (large[$0].frame != large[index].frame || $0 < index)
            }
        }
        return outermost.prefix(24).map { large[$0] }
    }

    /// Where everything is, as the page reports it.
    struct Layout: Equatable {
        var size = CGSize.zero
        var floor = FestiveSnow.Ground(key: "floor", kind: .floor, x: 0, y: 0, width: 0)
        var cards: [Card] = []
        /// The stretches of the top row with nothing on them, the best place
        /// for the snowman first.
        var clear: [ClosedRange<CGFloat>] = []
        /// The ground he stands on, under the row.
        var ground: CGFloat = 0
    }

    /// What stays while the island is closed: the floor as it was left, the
    /// presents someone opened, and when the next sleigh passes.
    final class Memory {
        static let shared = Memory()
        fileprivate var floor: (heights: [CGFloat], at: Double)?
        fileprivate var opened: Set<Int> = []
        fileprivate var openedAt = -Double.infinity
        fileprivate var sleighDue: Double?
        init() {}
    }

    /// The snowman's place: the left side of his picture and his ground, and
    /// as much of what he earned as fits there.
    struct Stand: Equatable {
        var x, y: CGFloat
        var count, presents: Int
        /// Cells the snow lifts the presents by.
        var raised = 0
    }

    /// As many frames a second as the display gives.
    static let everyFrame = 60.0
    /// The snow stops falling after this long without the pointer.
    private static let restsAfter = 90.0
    /// The snow keeps up with a page that scrolls, and this long after.
    private static let moves = 0.35
    /// The deepest the snowman's shelf is, in cells.
    private static let mostUnder = 5
    /// A while later there are new presents.
    private static let newPresentsAfter = 900.0

    let field: FestiveSnow
    private(set) var stand: Stand?
    private var man: FestiveSnowman
    private var fireworks: FestiveFireworks
    private var layout = Layout()
    private let memory: Memory
    private let random: () -> Double
    private let today: () -> Date
    private var last: Double?
    private var touched: Double
    private var movedAt = -Double.infinity
    private var pointer: CGPoint?
    private var trail: [(point: CGPoint, at: Double)] = []
    private var sleigh: (start: Double, top: CGFloat)?
    private var fireworksUntil = -Double.infinity
    private var picture = FestivePixels()
    /// The drifts and the snowman, drawn again only when a cell of them changes.
    private var lying = FestivePixels()
    private var lyingKey: Int?

    /// The turns that finished today, which dress the snowman.
    var finished = 0 { didSet { if finished != oldValue { place() } } }
    /// The sleigh passes, and presents wait at Christmas.
    var visits = false
    /// Reduced motion: nothing moves but what the pointer pushes.
    var still = false
    /// Low Power Mode, or reduced motion: no snow falls.
    var calm = false

    init(at time: Double, memory: Memory = .shared, random: @escaping () -> Double = { .random(in: 0..<1) },
         today: @escaping () -> Date = Date.init) {
        field = FestiveSnow(random: random)
        man = FestiveSnowman(random: random)
        fireworks = FestiveFireworks(random: random)
        self.memory = memory
        self.random = random
        self.today = today
        touched = time
        field.onHit = { [weak self] from, mass in
            guard let self, let time = self.last, let stand = self.stand, self.man.hit(at: time, from: from, mass: mass)
            else { return }
            self.field.puff(x: self.middle(of: stand), y: stand.y - 24, pieces: 40, speed: 190)
        }
    }

    // MARK: Where things are

    /// The stretches of the top row between what its sides hold, the
    /// snowman's best place first: beside a camera, whose sides are that
    /// wide, the trailing one, where the page's controls are fewer.
    static func clear(in row: ClosedRange<CGFloat>, leading: CGFloat?, trailing: CGFloat?, besideCamera side: CGFloat?,
                      leadingTaken: Bool) -> [ClosedRange<CGFloat>] {
        func stretch(_ from: CGFloat, _ to: CGFloat) -> ClosedRange<CGFloat>? { from < to ? from...to : nil }
        let left = leading ?? row.lowerBound, right = trailing ?? row.upperBound
        guard let side else { return leadingTaken ? [] : [stretch(left, right)].compactMap { $0 } }
        return [stretch(row.upperBound - side, right), leadingTaken ? nil : stretch(left, row.lowerBound + side)].compactMap { $0 }
    }

    /// The floor of an open page of screen `size`: along its bottom, rising
    /// in its corners. On a side edge the outline is `overhang` longer than
    /// the page each way, and a hanging one's snow runs on past the display's edge.
    static func floor(size: CGSize, edge: NotchEdge, shapeFit: NotchShapeFit, floatingGap: CGFloat?,
                      overhang: CGFloat = 0) -> FestiveSnow.Ground {
        let surface = edge.isSide ? CGSize(width: size.width, height: size.height + 2 * overhang) : size
        let contour = FestiveLights.Contour(size: edge.local(surface), shapeFit: shapeFit, floatingGap: floatingGap)
        let half = contour.flat + contour.radius, radius = contour.radius
        guard edge.isSide else {
            return .init(key: "floor", kind: .floor, x: contour.middle - half, y: contour.depth, width: 2 * half, radius: radius)
        }
        let y = contour.middle + half - overhang
        if let gap = floatingGap {
            return .init(key: "floor", kind: .floor, x: gap, y: y, width: max(0, size.width - gap * 2), radius: radius)
        }
        return .init(key: "floor", kind: .floor, x: edge == .left ? -radius : 0, y: y, width: size.width + radius, radius: radius)
    }

    /// Takes in where everything is now. Drifts keep their snow as cards move.
    func update(_ layout: Layout, at time: Double) {
        guard layout != self.layout else { return }
        let first = self.layout.size == .zero
        self.layout = layout
        movedAt = time
        place()
        guard first, let floor = field.pile("floor"), let kept = memory.floor else { return }
        // What the person cleared stays cleared for a while.
        floor.recall(kept.heights, regrown: (time - kept.at) * 0.03)
    }

    private func place() {
        guard layout.size != .zero else { return }
        stand = layout.clear.lazy.compactMap(stand(in:)).first
        var grounds = [layout.floor]
        for card in layout.cards where card.alpha > 0 {
            grounds.append(.init(key: card.key, kind: .card, x: card.frame.minX, y: card.frame.minY, width: card.frame.width,
                                 height: card.frame.height, radius: min(card.radius, card.frame.height / 2), alpha: card.alpha))
        }
        let cell = FestiveSnow.cell, body = FestiveSnowman.body
        if let stand {
            let from = stand.count >= FestiveSnowman.Dressed.tree ? 0 : body.minX
            let to = stand.presents > 0 ? CGFloat(FestiveSnowman.columns) : body.maxX
            var shelf = FestiveSnow.Ground(key: "shelf", kind: .shelf, x: stand.x + (from - 7) * cell, y: stand.y,
                                           width: (to - from + 14) * cell)
            shelf.under = Self.room(under: shelf, over: grounds)
            grounds.append(shelf)
        }
        field.target = stand.map {
            CGRect(x: $0.x + (body.minX + 3) * cell, y: $0.y - body.height * cell, width: (body.width - 6) * cell,
                   height: body.height * cell)
        }
        field.lay(grounds, in: layout.size)
    }

    /// Cells of snow that fit under the snowman's shelf before the next card:
    /// none where he stands on one.
    private static func room(under shelf: FestiveSnow.Ground, over grounds: [FestiveSnow.Ground]) -> Int {
        let below = grounds.filter {
            $0.kind == .card && $0.y > shelf.y - 6 && $0.x < shelf.x + shelf.width && $0.x + $0.width > shelf.x
        }
        let nearest = below.map { Int((($0.y - shelf.y) / FestiveSnow.cell).rounded(.down)) - 2 }.min()
        return max(0, min(mostUnder, nearest ?? mostUnder))
    }

    /// The snowman at the right end of a free stretch, when he fits there.
    private func stand(in free: ClosedRange<CGFloat>) -> Stand? {
        let cell = FestiveSnow.cell, body = FestiveSnowman.body
        let right = free.upperBound - 12, room = (right - free.lowerBound - 14) / cell
        guard room >= body.width + 6, layout.ground >= body.height * cell - 6 else { return nil }
        // At Christmas the presents are there before any work is done, and matter more than the tree.
        let boxes = CGFloat(FestiveSnowman.columns) - body.maxX
        let earned = visits && FestiveSeason.bringsPresents(today()) ? FestiveSnowman.mostPresents
            : FestiveSnowman.presents(for: finished)
        let presents = room < body.width + boxes + 8 ? 0 : earned
        let end = presents > 0 ? CGFloat(FestiveSnowman.columns) : body.maxX
        let count = room < end + 8 ? min(finished, FestiveSnowman.Dressed.tree - 1) : finished
        return Stand(x: (right - (end + 3) * cell).rounded(), y: layout.ground.rounded(), count: count, presents: presents)
    }

    /// Cells the snow lifts the presents by: they sink one cell in.
    private func raised(for stand: Stand) -> Int {
        guard stand.presents > 0, let snow = field.pile("shelf") else { return 0 }
        let first = FestiveSnowman.present(0), last = FestiveSnowman.present(1)
        let from = snow.column(at: stand.x + first.minX * FestiveSnow.cell)
        let under = (from..<from + Int(last.maxX - first.minX)).filter(snow.holds).map { snow.heights[$0] }
        return max(0, Int((under.min() ?? 0).rounded()) - 1)
    }

    private func middle(of stand: Stand) -> CGFloat { stand.x + FestiveSnowman.body.midX * FestiveSnow.cell }

    /// Where the snowman is, for the tip that says how many turns finished.
    var snowmanFrame: CGRect? { field.target }

    // MARK: Drawing

    /// Frames a second worth drawing now; none once all is still.
    func rate(at time: Double) -> Double {
        if field.busy || time - movedAt < Self.moves { return Self.everyFrame }
        if fireworks.busy { return FestiveBeat.lively }
        if calm { return man.isBusy(at: time) ? FestiveBeat.slow : 0 }
        if sleigh != nil || time < fireworksUntil { return FestiveBeat.lively }
        if time - touched >= Self.restsAfter { return 0 }
        return pointer == nil ? FestiveBeat.slow : FestiveBeat.lively
    }

    /// The picture at `time`, everything moved on to it.
    func draw(at time: Double) -> FestivePixels {
        let passed = min(0.1, max(0, time - (last ?? time)))
        last = time
        field.snows = !calm && (time - touched < Self.restsAfter || field.flakes.isEmpty)
        field.flies = !still
        if calm { field.melt() } else { field.fill() }
        // Slow frames are made up in two steps, so nothing jumps.
        for left in stride(from: passed, to: 0, by: -0.05) { field.step(min(0.05, left)) }

        let width = Int(layout.size.width.rounded(.up)), height = Int(layout.size.height.rounded(.up))
        picture.clear(width: width, height: height)
        if !calm { paintSky(at: time, passed: passed) }
        picture.paintFlakes(of: field)
        paintLying(at: time, width: width, height: height)
        picture.draw(lying)
        picture.paintClumps(of: field)
        if let ball = field.ball { picture.paint(ball) }
        return picture
    }

    private func paintLying(at time: Double, width: Int, height: Int) {
        var pose = FestiveSnowman.Pose()
        if var stand {
            stand.raised = raised(for: stand)
            self.stand = stand
            if time - memory.openedAt > Self.newPresentsAfter { memory.opened = [] }
            if !still { pose = man.pose(at: time, pointer: pointer.map { $0.x - middle(of: stand) }) }
            pose.opened = memory.opened
        }
        var hasher = Hasher()
        hasher.combine(width)
        hasher.combine(height)
        hasher.combine(stand?.x)
        hasher.combine(stand?.y)
        hasher.combine(stand?.count)
        hasher.combine(stand?.presents)
        hasher.combine(stand?.raised)
        if stand != nil { hasher.combine(pose) }
        for pile in field.piles { pile.combine(into: &hasher) }
        let key = hasher.finalize()
        guard key != lyingKey else { return }
        lyingKey = key
        lying.clear(width: width, height: height)
        if let stand { lying.paintSnowman(stand, pose: pose) }
        for pile in field.piles { lying.paint(pile) }
    }

    private func paintSky(at time: Double, passed: Double) {
        let due = memory.sleighDue ?? time + 5
        memory.sleighDue = due
        if sleigh == nil, visits, time > due {
            sleigh = (time, 8 + random() * 14)
            memory.sleighDue = time + FestiveSleigh.passLength(layout.size.width) + FestiveSleigh.nextPass(today(), random: random())
        }
        if let pass = sleigh {
            if let place = FestiveSleigh.place(at: time - pass.start, width: layout.size.width, top: pass.top) {
                picture.paintSleigh(at: place.origin, frame: place.frame, clear: layout.clear)
            } else {
                sleigh = nil
            }
        }
        fireworks.step(passed, in: layout.size, launching: time < fireworksUntil)
        picture.paint(fireworks)
    }

    // MARK: What happens

    /// The island is closing: the floor stays as it is.
    func leaveFloor(at time: Double) {
        memory.floor = field.pile("floor").map { ($0.heights, time) }
    }

    /// A turn finished: the snowman's arms go up.
    func cheer(at time: Double) {
        if !still { man.cheer(at: time) }
    }

    func celebrate(until time: Double) { fireworksUntil = time }

    /// The sleigh sets off now, with a few rockets.
    func show(at time: Double) {
        guard !calm else { return }
        touched = time
        if sleigh == nil { sleigh = (time, 9) }
        fireworksUntil = max(fireworksUntil, time + 2.6)
    }

    // MARK: The pointer

    /// A snowball is in the hand.
    var holds: Bool { field.ball?.held == true }

    func move(to point: CGPoint, at time: Double) {
        let before = pointer
        pointer = point
        touched = time
        trail.append((point, time))
        while trail.count > 2, time - trail[0].at > 0.09 { trail.removeFirst() }
        if holds { field.drag(x: point.x, y: point.y) }
        else if let before { field.brush(x: point.x, y: point.y, dx: point.x - before.x, dy: point.y - before.y) }
    }

    /// A press anywhere: a card shakes its snow off.
    func shake(at point: CGPoint, time: Double) {
        touched = time
        guard let card = layout.cards.last(where: { $0.alpha > 0 && $0.frame.contains(point) }) else { return }
        field.shake(card.key)
    }

    /// A press on free ground: a present opens, the snowman lifts his hat,
    /// or a snowball is in the hand.
    func press(at point: CGPoint, time: Double) {
        touched = time
        pointer = point
        trail = [(point, time)]
        if let present = present(at: point), let stand {
            memory.opened.insert(present)
            memory.openedAt = time
            let cell = FestiveSnow.cell, box = FestiveSnowman.present(present, raised: stand.raised)
            guard !calm else { return }
            fireworks.pop(x: stand.x + box.midX * cell, y: stand.y - (CGFloat(FestiveSnowman.rows) - box.minY - 1) * cell)
        } else if let man = snowmanFrame, man.insetBy(dx: -4, dy: 0).contains(point) {
            self.man.poke(at: time)
        } else {
            field.grab(x: point.x, y: point.y)
        }
    }

    /// The closed present at a point, the one on top first.
    private func present(at point: CGPoint) -> Int? {
        guard let stand else { return nil }
        let cell = FestiveSnow.cell, top = stand.y - CGFloat(FestiveSnowman.rows) * cell
        return (0..<stand.presents).reversed().first { index in
            let box = FestiveSnowman.present(index, raised: stand.raised)
            return !memory.opened.contains(index)
                && CGRect(x: stand.x + box.minX * cell - 2, y: top + box.minY * cell, width: box.width * cell + 4,
                          height: box.height * cell).contains(point)
        }
    }

    func letGo(at time: Double) {
        guard holds else { return }
        guard let first = trail.first, let end = trail.last, time - end.at <= 0.12, end.at - first.at >= 0.004 else {
            return field.release(vx: 0, vy: 0)
        }
        let took = CGFloat(end.at - first.at)
        field.release(vx: (end.point.x - first.point.x) / took, vy: (end.point.y - first.point.y) / took)
    }

    func leave() { pointer = nil }
}
