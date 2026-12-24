// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// The holiday look's arithmetic, checked against the same numbers as
/// Windows' and Linux's copy (windows/src/festive/festive.test.ts).
enum FestiveTests {
    static func run(_ suite: TestSuite) {
        seasonContracts(suite)
        partContracts(suite)
        tallyContracts(suite)
        lightContracts(suite)
        flurryContracts(suite)
        snowContracts(suite)
        capContracts(suite)
        snowmanContracts(suite)
        skyContracts(suite)
        sceneContracts(suite)
        pictureContracts(suite)
        newYearContracts(suite)
    }

    /// The same numbers every run.
    private static func dice(_ seed: UInt32 = 7) -> () -> Double {
        var state = seed
        return {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Double(state) / 4_294_967_296
        }
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0,
                             _ second: Int = 0) -> Date {
        FestiveSeason.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour,
                                                         minute: minute, second: second))!
    }

    private static func seasonContracts(_ suite: TestSuite) {
        suite.expect(!FestiveSeason.contains(date(2026, 11, 30, 23, 59)) && FestiveSeason.contains(date(2026, 12, 1))
                     && FestiveSeason.contains(date(2027, 1, 7, 23, 59)) && !FestiveSeason.contains(date(2027, 1, 8)),
                     "the season runs from 1 December through 7 January")
        suite.expect(FestiveMode.always.isOn(date(2026, 7, 1)) && !FestiveMode.never.isOn(date(2026, 12, 24)),
                     "always and never do not look at the date")
        suite.expect(FestiveSeason.nextChange(after: date(2026, 6, 1)) == date(2026, 12, 1)
                     && FestiveSeason.nextChange(after: date(2026, 12, 24)) == date(2027, 1, 8)
                     && FestiveSeason.nextChange(after: date(2027, 1, 3)) == date(2027, 1, 8)
                     && FestiveSeason.nextNewYear(after: date(2026, 12, 31, 23, 59)) == date(2027, 1, 1),
                     "the next midnight it starts or ends at is known")
        suite.expect(FestiveSeason.winter(of: date(2026, 12, 24)) == 2026
                     && FestiveSeason.winter(of: date(2027, 1, 3)) == 2026,
                     "January belongs to the winter that began the year before")
        suite.expect(!FestiveSeason.bringsPresents(date(2026, 12, 23)) && FestiveSeason.bringsPresents(date(2026, 12, 24))
                     && FestiveSeason.bringsPresents(date(2026, 12, 26)), "presents wait from the 24th to the 26th")
        suite.expect(FestiveSeason.dayKey(date(2027, 1, 3)) == "2027-01-03", "a day reads as text")
    }

    private static func partContracts(_ suite: TestSuite) {
        let name = "com.openbar.tests.festive"
        guard let defaults = UserDefaults(suiteName: name) else { return suite.expect(false, "no test preferences") }
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.removePersistentDomain(forName: name)
        for key in [DefaultsKey.notchFestiveSnow, DefaultsKey.notchFestiveOutfits, DefaultsKey.notchFestiveVisits] {
            defaults.set(true, forKey: key)
        }
        defaults.set(false, forKey: DefaultsKey.notchFestiveLights)
        let eve = date(2026, 12, 24)
        suite.expect(FestiveParts.current(in: defaults, date: eve)
                     == FestiveParts(on: true, snow: true, lights: false, outfits: true, visits: true),
                     "each switch is followed in season")
        suite.expect(FestiveParts.current(in: defaults, date: date(2026, 7, 1)) == .off, "nothing shows out of season")
        defaults.set(FestiveMode.never.rawValue, forKey: DefaultsKey.notchFestive)
        suite.expect(FestiveParts.current(in: defaults, date: eve) == .off, "never hides everything")
        defaults.set(FestiveMode.always.rawValue, forKey: DefaultsKey.notchFestive)
        suite.expect(FestiveParts.current(in: defaults, date: date(2026, 7, 1)).snow, "always shows it in July")
    }

    private static func tallyContracts(_ suite: TestSuite) {
        let day = date(2026, 12, 24, 12), nine = date(2026, 12, 24, 9), ten = date(2026, 12, 24, 10)
        let old = date(2026, 12, 23, 9)
        let first = FestiveTally().counting([nine, ten, old], on: day)
        suite.expect(first == FestiveTally(day: "2026-12-24", count: 2, last: ten), "today's finished turns are counted")
        suite.expect(first.counting([nine, ten, old], on: day) == first, "each is counted once")
        suite.expect(first.counting([nine, ten, date(2026, 12, 24, 11)], on: day).count == 3, "a new one is added")
        suite.expect(FestiveTally(day: "2026-12-23", count: 9, last: old).counting([nine], on: day)
                     == FestiveTally(day: "2026-12-24", count: 1, last: nine), "a new day starts from none")
    }

    // MARK: The lights

    private static func string(_ size: CGSize, _ edge: NotchEdge = .top, gap: CGFloat? = nil) -> FestiveLights.LightString {
        FestiveLights.string(size: size, edge: edge, shapeFit: .standard, floatingGap: gap)
    }

    private static func lightContracts(_ suite: TestSuite) {
        let size = CGSize(width: 300, height: 32), hung = string(size)
        suite.expect(hung.bulbs.count > 12 && hung.bulbs.allSatisfy { bulb in
            bulb.middle.y <= size.height + FestiveLights.depth && hung.bulbs.contains {
                abs($0.along + bulb.along) < 1e-6 && abs($0.middle.x + bulb.middle.x - size.width) < 1e-6
            }
        }, "bulbs hang evenly from the middle, close to the outline")
        let small = hung.bulbs.first { $0.index == 2 }!
        let large = string(CGSize(width: 340, height: 32)).bulbs.first { $0.index == 2 }!
        suite.expectClose(Double(large.middle.x - 170), Double(small.middle.x - 150), "bulbs keep their places as the island grows")
        let tall = CGSize(width: 32, height: 260)
        suite.expect(string(tall, .left).bulbs.map(\.middle.x).max()! > 32 && string(tall, .right).bulbs.map(\.middle.x).min()! < 0,
                     "the string hangs from the free side on a side edge")
        suite.expect(string(size, gap: 2).bulbs.map(\.middle.y).max()! > 30, "a capsule's string hangs under it")
        suite.expect(string(.zero).bulbs.isEmpty && string(CGSize(width: 200, height: 0)).cord.allSatisfy { $0.y.isFinite },
                     "a closed-away island has no bulbs, and nothing goes astray")

        let widths = stride(from: CGFloat(180), to: 260, by: 1.5)
        suite.expect(widths.allSatisfy { width in
            let size = CGSize(width: width, height: 32), hung = string(size, gap: 2)
            let body = FestiveLights.Contour(size: size, shapeFit: .standard, floatingGap: 2), reach = body.flat + body.radius
            return abs(hung.cord.first!.x - (body.middle - reach - 0.6)) < 1e-6
                && abs(hung.cord.last!.x - (body.middle + reach + 0.6)) < 1e-6
                && hung.bulbs.filter { $0.scale < 1 }.count <= 2
                && hung.bulbs.allSatisfy { $0.scale > 0 && hung.half - abs($0.along) > 3 }
        }, "its ends are pinned to the outline, without a speck of a bulb")

        let bulb = hung.bulbs.first { $0.index == 0 }!
        func look(_ mood: FestiveLights.Mood, _ time: Double, sweep: Double? = nil) -> FestiveLights.Look {
            FestiveLights.look(bulb, half: hung.half, at: .init(mood: mood, time: time, sweep: sweep))
        }
        suite.expect(look(.rest, 3).color == FestiveLights.colors[0], "at rest a bulb keeps its colour")
        let waits = look(.wait, 1.2)
        suite.expect(waits.level > 0.9 && abs(waits.color.green - FestiveLights.amber.green) < 1, "one waiting turns them amber")
        suite.expect(abs(look(.rest, 0.06, sweep: 0).color.red - FestiveLights.finished.red) < 30,
                     "a finished turn's green passes the middle first")
        let levels = stride(from: 0.0, to: 5, by: 0.13).flatMap { time in
            [FestiveLights.Mood.rest, .work, .wait, .party].map {
                FestiveLights.look(bulb, half: hung.half, at: .init(mood: $0, time: time, near: { _ in 1 })).level
            }
        }
        suite.expect(levels.allSatisfy { (0...1).contains($0) }, "a bulb is never brighter than lit")

        var swing = FestiveLights.Swing()
        swing.push(3, by: 6)
        swing.step(0.05)
        suite.expect(abs(swing.lean(3)) > 0.05, "a pushed bulb swings")
        for _ in 0..<80 { swing.step(0.05) }
        suite.expect(!swing.moves, "and hangs still again")

        suite.expectClose(FestiveBeat.wait(rate: 10, at: 1.04), 0.06, "a frame waits for the shared beat")
        suite.expectClose(FestiveBeat.wait(rate: 10, at: 1.095), 0.105, "a beat about to fall is skipped")
    }

    private static func flurryContracts(_ suite: TestSuite) {
        let size = CGSize(width: 240, height: 32)
        let sky = FestiveFlurry.Sky(size: size, edge: .top, shapeFit: .standard, floatingGap: nil)
        var flurry = FestiveFlurry(random: dice())
        for _ in 0..<30 { flurry.step(0.1, in: sky, rate: 5) }
        suite.expect(flurry.flakes.count > 6 && flurry.flakes.allSatisfy { $0.y < sky.bottom }, "flakes fall through the island")
        for _ in 0..<120 { flurry.step(0.1, in: sky, rate: 0) }
        suite.expect(!flurry.falls, "and are gone a little way under it")
        flurry.shake(9, in: sky)
        suite.expect(flurry.flakes.count == 9, "a shake lets some loose")

        func alpha(_ y: CGFloat) -> Double {
            FestiveFlurry.look(.init(x: 0, y: y, vx: 0, fall: 20, phase: 0, far: false, tint: nil), in: sky).alpha
        }
        suite.expect(alpha(34) > alpha(15) * 1.8 && alpha(32 + FestiveFlurry.reach) < 0.05,
                     "a flake is dim behind what the island says and clear outside it")
        let left = FestiveFlurry.Sky(size: CGSize(width: 32, height: 260), edge: .left, shapeFit: .standard, floatingGap: nil)
        let wide = FestiveFlurry.Sky(size: CGSize(width: 700, height: 32), edge: .top, shapeFit: .standard, floatingGap: nil)
        suite.expect(left.right <= 32 && left.bottom == left.innerBottom + FestiveFlurry.reach && wide.rate <= 6,
                     "the snowfall keeps to the island on a side edge")
    }

    // MARK: The snow

    private static func snowContracts(_ suite: TestSuite) {
        let floor = FestiveSnow.Ground(key: "floor", kind: .floor, x: 0, y: 300, width: 400, radius: 20)
        let card = FestiveSnow.Ground(key: 1, kind: .card, x: 40, y: 120, width: 200, height: 60, radius: 12)
        func field() -> FestiveSnow {
            let field = FestiveSnow(random: dice())
            field.lay([floor, card], in: CGSize(width: 400, height: 300))
            return field
        }
        func run(_ field: FestiveSnow, _ seconds: Double) {
            for _ in 0..<Int(seconds / 0.03) { field.step(0.03) }
        }
        func lying(_ field: FestiveSnow, _ key: AnyHashable) -> CGFloat { field.pile(key)!.heights.reduce(0, +) }

        let first = field()
        suite.expect(lying(first, 1) > 20 && lying(first, "floor") > 200, "snow lies on every card and the floor")
        first.fill()
        run(first, 60)
        suite.expect(first.piles.allSatisfy { pile in pile.heights.allSatisfy { $0 < pile.most * 1.6 } },
                     "it never piles up without end")

        let ploughed = field(), pile = ploughed.pile("floor")!, before = pile.heights[100]
        for x in stride(from: CGFloat(180), to: 224, by: 6) { ploughed.brush(x: x, y: 296, dx: 6, dy: 0) }
        suite.expect(pile.heights[100] < before * 0.6 && !ploughed.clumps.isEmpty, "it gives way to the pointer")
        ploughed.fill()
        run(ploughed, 100)
        suite.expect(pile.heights[100] > before * 0.6 && !ploughed.busy, "and comes back")

        let swept = field(), lay = lying(swept, 1)
        for x in stride(from: CGFloat(10), through: 280, by: 30) { swept.brush(x: x, y: 120, dx: 30, dy: 0) }
        suite.expect(lying(swept, 1) < lay * 0.15, "it keeps nothing on the way of a quick hand")
        run(swept, 1.5)
        suite.expect(lying(swept, 1) < lay * 0.2, "and what flew up falls to the floor, not back on the card")

        let shaken = field(), full = lying(shaken, 1)
        shaken.shake(1)
        let left = lying(shaken, 1)
        suite.expect(left < full * 0.5, "it falls off a card that is pressed")
        var moved = card
        moved.y = 90
        shaken.lay([floor, moved], in: CGSize(width: 400, height: 300))
        suite.expect(abs(lying(shaken, 1) - left) < 1e-6 && shaken.pile(1)?.place.y == 90, "a drift moves with its card")
        shaken.lay([floor], in: CGSize(width: 400, height: 300))
        suite.expect(shaken.pile(1) == nil, "and goes with it")

        let thrown = field()
        var hits: [CGFloat] = []
        thrown.onHit = { from, _ in hits.append(from) }
        thrown.target = CGRect(x: 330, y: 230, width: 30, height: 40)
        thrown.grab(x: 60, y: 290)
        for x in stride(from: CGFloat(60), to: 200, by: 5) { thrown.drag(x: x, y: 290) }
        suite.expect((thrown.ball?.mass ?? 0) > 20 && (thrown.ball?.radius ?? 99) <= 13, "a rolled snowball grows")
        thrown.release(vx: 700, vy: -260)
        run(thrown, 1)
        suite.expect(hits == [-1] && thrown.ball == nil, "and hits what it is thrown at")

        func rolled(_ step: CGFloat) -> CGFloat {
            let field = FestiveSnow(random: dice())
            field.lay([floor], in: CGSize(width: 400, height: 300))
            field.grab(x: 60, y: 290)
            for x in stride(from: 60 + step, through: 340, by: step) { field.drag(x: x, y: 290) }
            return field.ball?.mass ?? 0
        }
        suite.expect(abs(rolled(40) / rolled(8) - 1) < 0.05, "a quick hand rolls the same ball")

        let calm = field()
        calm.flies = false
        calm.grab(x: 60, y: 290)
        calm.shake(1)
        suite.expect(calm.ball == nil && calm.clumps.isEmpty, "nothing flies with reduced motion")
    }

    private static func capContracts(_ suite: TestSuite) {
        var stays = true
        for size in [CGFloat(28), 32, 36, 44] {
            for seed in 0..<9 {
                let cells = FestiveSnowCap.cells(size: size, seed: seed)
                stays = stays && cells.count > 8 && cells.allSatisfy {
                    hypot($0.x + 1 - size / 2, $0.y + 1 - size / 2) < size / 2 + 1 && $0.y < size / 2
                }
            }
        }
        suite.expect(stays, "the snow on a round button stays inside it, in the middle of its top")
    }

    // MARK: The snowman

    private static func snowmanContracts(_ suite: TestSuite) {
        typealias Man = FestiveSnowman
        let steps = Man.Dressed.present + Man.mostPresents
        let pictures = (0...steps).map { Man.cells($0, pose: .init()) }
        suite.expect(Set(pictures.prefix(steps)).count == steps && pictures[steps] == pictures[steps - 1],
                     "every finished turn brings something, until everything is there")
        suite.expect(!Man.cells(Man.Dressed.scarf - 1, pose: .init()).contains("R")
                     && Man.cells(Man.Dressed.scarf, pose: .init()).contains("R")
                     && !Man.cells(Man.Dressed.tree - 1, pose: .init()).contains("G"), "the scarf and the tree come in turn")
        var known = true
        for hat in [Man.Hat.on, .tipped, .off] {
            for heap in [false, true] {
                for tick in 0...1 {
                    let pose = Man.Pose(hat: hat, armsUp: tick == 1, tick: tick, heap: heap, opened: tick == 1 ? [0, 1, 2] : [])
                    known = known && Man.cells(12, pose: pose).allSatisfy { $0.map { Man.colors[$0] != nil } ?? true }
                }
            }
        }
        suite.expect(known, "every pose is painted with known colours")
        suite.expect(Man.presents(for: Man.Dressed.present - 1) == 0 && Man.presents(for: 99) == Man.mostPresents,
                     "presents come last, three at most")
        let closed = Man.cells(0, pose: .init(), presents: Man.mostPresents)
        suite.expect((0..<Man.mostPresents).allSatisfy { index in
            let box = Man.present(index)
            return box.maxX <= CGFloat(Man.columns) && box.maxY <= CGFloat(Man.rows)
                && Man.cells(0, pose: .init(opened: [index]), presents: Man.mostPresents) != closed
        }, "presents stand in the picture and open one by one")
        let lowest = (0...2).map { Man.cells(0, pose: .init(), presents: 1, raised: $0).lastIndex(of: "Y")! }
        suite.expect(lowest[0] - lowest[2] == 2 * Man.columns, "deep snow lifts the presents")

        var man = Man(random: dice())
        suite.expect(!man.hit(at: 10, from: -1, mass: 5) && man.pose(at: 10.1, pointer: nil).hat == .on, "one snowball only rocks him")
        _ = man.hit(at: 11, from: -1, mass: 5)
        suite.expect(man.pose(at: 11.1, pointer: nil).hat == .off, "a second knocks his hat off")
        var fell = false
        for hit in 2..<Man.fallsAfter { fell = man.hit(at: Double(11 + hit), from: 1, mass: 5) }
        suite.expect(fell && man.pose(at: 16, pointer: nil).heap && !man.hit(at: 16, from: 1, mass: 5), "enough of them bring him down")
        let again = man.pose(at: 30, pointer: nil)
        suite.expect(!again.heap && again.balls == 3 && again.hat == .on, "and he stands up again")

        var other = Man(random: dice())
        suite.expect(other.pose(at: 1, pointer: -80).look == -1 && other.pose(at: 1, pointer: 80).look == 1, "he looks at the pointer")
        other.poke(at: 2)
        suite.expect(other.pose(at: 2.1, pointer: nil).hat == .tipped && other.isBusy(at: 2.1) && !other.isBusy(at: 9),
                     "and lifts his hat when pressed")
    }

    private static func skyContracts(_ suite: TestSuite) {
        func x(_ age: Double) -> CGFloat? { FestiveSleigh.place(at: age, width: 500, top: 10)?.origin.x }
        suite.expect(x(0)! > 500 && x(3)! < x(2)! && x(FestiveSleigh.passLength(500) + 0.1) == nil,
                     "the sleigh crosses from right to left and is gone")
        suite.expect(FestiveSleigh.frames.allSatisfy { frame in
            frame.count == Int(FestiveSleigh.size.height) && frame.allSatisfy { row in
                row.count == Int(FestiveSleigh.size.width) && row.allSatisfy { $0 == "." || FestiveSleigh.colors[$0] != nil }
            }
        }, "both of its pictures are whole")
        var fireworks = FestiveFireworks(random: dice())
        let size = CGSize(width: 500, height: 300)
        var launched = 0
        for _ in 0..<333 {
            let before = fireworks.rockets.count
            fireworks.step(0.03, in: size, launching: true)
            if fireworks.rockets.count > before { launched += 1 }
        }
        suite.expect((6...20).contains(launched), "fireworks open at most twice a second")
        for _ in 0..<200 { fireworks.step(0.03, in: size, launching: false) }
        suite.expect(!fireworks.busy, "and burn out")
    }

    // MARK: The scene

    private static func sceneContracts(_ suite: TestSuite) {
        typealias Scene = FestiveScene
        let size = CGSize(width: 620, height: 300)
        func card(_ key: Int, _ frame: CGRect, radius: CGFloat = 12, clip: CGRect? = nil) -> Scene.Card {
            .init(key: key, frame: frame, radius: radius, clip: clip)
        }
        let large = card(1, CGRect(x: 20, y: 90, width: 280, height: 90))
        let small = [card(2, large.frame.insetBy(dx: 10, dy: 10)), card(3, CGRect(x: 320, y: 90, width: 60, height: 60)),
                     card(4, CGRect(x: 320, y: 90, width: 200, height: 12)),
                     card(5, CGRect(x: 320, y: 90, width: 200, height: 60), radius: 4), card(6, large.frame),
                     card(7, CGRect(x: 320, y: 90, width: 200, height: 60), clip: CGRect(x: 320, y: 200, width: 200, height: 90))]
        suite.expect(Scene.cards(among: [large] + small, in: size).map(\.key) == [1],
                     "snow settles on the outermost large cards that are in sight")

        suite.expect(Scene.clear(in: 20...600, leading: 120, trailing: 500, besideCamera: nil, leadingTaken: false) == [120...500]
                     && Scene.clear(in: 20...600, leading: 120, trailing: 500, besideCamera: 190, leadingTaken: false) == [410...500, 120...210]
                     && Scene.clear(in: 20...600, leading: nil, trailing: 400, besideCamera: 190, leadingTaken: true).isEmpty,
                     "the free stretches of the top row are on both sides of a camera")

        let top = Scene.floor(size: size, edge: .top, shapeFit: .standard, floatingGap: nil)
        suite.expect(abs(top.x + top.width / 2 - 310) < 0.5 && (500...620).contains(top.width) && top.y == 300,
                     "the floor lies along the bottom, between the corners")
        func side(_ edge: NotchEdge, gap: CGFloat? = nil) -> FestiveSnow.Ground {
            Scene.floor(size: size, edge: edge, shapeFit: .standard, floatingGap: gap, overhang: 6)
        }
        // The outline's shoulders take 14 points of its ends, the page's inset 6.
        let (left, right, capsule) = (side(.left), side(.right), side(.left, gap: 4))
        suite.expect([left, right, capsule].allSatisfy { $0.y == 292 && $0.radius == 28 }
                     && left.x == -28 && left.x + left.width == size.width && right.x == 0 && right.width == 648
                     && capsule.x == 4 && capsule.width == 612,
                     "on a side edge it lies on the outline and runs on to the display's edge")

        func scene(_ day: Date, at time: Double = 0, free: ClosedRange<CGFloat> = 200...500, finished: Int = 0,
                   card: Scene.Card? = nil, memory: Scene.Memory = .init()) -> Scene {
            let scene = Scene(at: time, memory: memory, random: dice(), today: { day })
            scene.visits = true
            scene.finished = finished
            var layout = Scene.Layout()
            layout.size = size
            layout.floor = top
            layout.cards = [card ?? large]
            layout.clear = [free]
            layout.ground = 62
            scene.update(layout, at: time)
            return scene
        }
        let advent = date(2026, 12, 10), eve = date(2026, 12, 24)
        let cell = FestiveSnow.cell, body = FestiveSnowman.body
        suite.expect(scene(advent).stand.map {
            $0.presents == 0 && $0.x + body.minX * cell >= 200 && $0.x + body.maxX * cell <= 500 && $0.y == 62
        } == true, "the snowman stands in the free stretch")
        suite.expect(scene(advent, free: 200...230).stand == nil, "and stays away where he does not fit")
        suite.expect(scene(eve).stand?.presents == FestiveSnowman.mostPresents && scene(advent, finished: 99).stand?.presents == 3
                     && scene(eve, free: 200...(226 + (body.width + 7) * cell)).stand?.presents == 0,
                     "presents wait by him at Christmas, where there is room")
        func under(_ y: CGFloat) -> Int? {
            scene(advent, card: card(1, CGRect(x: 20, y: y, width: 580, height: 90))).field.pile("shelf")?.place.under
        }
        suite.expect(under(63) == 0 && under(72) == 3 && under(200) == 5, "he stands on a card, or on a small cloud in the air")

        let gifts = scene(eve)
        gifts.calm = true
        let closed = gifts.draw(at: 1), stand = gifts.stand!, box = FestiveSnowman.present(0, raised: stand.raised)
        gifts.press(at: CGPoint(x: stand.x + box.midX * cell, y: stand.y - (CGFloat(FestiveSnowman.rows) - box.midY) * cell), time: 1)
        suite.expect(gifts.draw(at: 1) != closed && !gifts.holds && gifts.rate(at: 9) == 0, "a pressed present opens")

        let memory = Scene.Memory(), first = scene(advent, memory: memory)
        _ = first.draw(at: 0)
        let whole = first.field.pile("floor")!.heights.reduce(0, +)
        for step in 0..<60 { first.move(to: CGPoint(x: 100 + CGFloat(step) * 7, y: 296), at: Double(step) * 0.01) }
        let ploughed = first.field.pile("floor")!.heights.reduce(0, +)
        first.leaveFloor(at: 1)
        let soon = scene(advent, at: 3, memory: memory).field.pile("floor")!.heights.reduce(0, +)
        let later = scene(advent, at: 900, memory: memory).field.pile("floor")!.heights.reduce(0, +)
        suite.expect(ploughed < whole * 0.7 && soon < whole * 0.8 && later > soon, "cleared snow stays cleared for a while")

        let full = first.field.pile(1)!.heights.reduce(0, +)
        first.shake(at: CGPoint(x: large.frame.midX, y: large.frame.midY), time: 2)
        suite.expect(first.field.pile(1)!.heights.reduce(0, +) < full * 0.5, "a pressed card loses its snow")
        first.press(at: CGPoint(x: 320, y: 292), time: 2)
        suite.expect(first.holds && first.rate(at: 2) == Scene.everyFrame, "a press on the floor makes a snowball")
        first.leave()
        first.letGo(at: 3)
        for step in 0..<400 { _ = first.draw(at: 3 + Double(step) * 0.05) }
        suite.expect(!first.holds && first.rate(at: 120) == 0, "left alone, it comes to rest")
    }

    private static func pictureContracts(_ suite: TestSuite) {
        var picture = FestivePixels(width: 2, height: 1)
        picture.fill(0, 0, 9, 9, FestiveColor(0, 0, 0))
        picture.fill(1, 0, 1, 1, FestiveColor(255, 255, 255), alpha: 0.5)
        suite.expect(picture.pixels[0] == 0xFF00_0000 && [0xFF7F_7F7F, 0xFF80_8080].contains(picture.pixels[1]), "colours blend")
        let double = picture.enlarged(by: 2)
        suite.expect(double.width == 4 && double.height == 2 && double.pixels == [0, 0, 1, 1, 0, 0, 1, 1].map { picture.pixels[$0] },
                     "a picture grows without smoothing")
        let hat = FestiveHat.picture
        suite.expect(hat.pixels.filter { $0 != 0 }.count == FestiveHat.rows.joined().filter { $0 != "." }.count
                     && FestiveHat.rows.allSatisfy { $0.count == hat.width }, "the hat is whole")
        let night = FestiveLandscape.picture(width: 301, height: 244)
        suite.expect(night.width == 301 && night.pixels.allSatisfy { $0 >> 24 == 255 }
                     && night.pixels.last.map { $0 & 0xFF > 150 } == true, "the winter night fills its picture, snow at the bottom")
    }

    private static func newYearContracts(_ suite: TestSuite) {
        let midnight = date(2027, 1, 1)
        func moment(_ left: Double) -> FestiveNewYear.Moment { FestiveNewYear.moment(at: midnight.addingTimeInterval(-left), midnight: midnight) }
        suite.expect(moment(30) == .waits(20) && moment(10) == .counts(10, next: 1) && moment(0.5) == .counts(1, next: 0.5),
                     "New Year is counted down from ten")
        suite.expect(moment(0) == .begins && moment(-20) == .begins && moment(-3600) == .missed,
                     "it begins at midnight, and a Mac that slept through it says nothing")
    }
}
