// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// The snowman of the open island. Every turn that finishes today dresses him
/// a little more; he looks at the pointer, and a snowball knocks his hat off
/// (festive/snowman.ts). Rows of letters, one letter a cell, as the figures.
struct FestiveSnowman {
    /// What each letter paints.
    static let colors: [Character: FestiveColor] = [
        "W": FestiveColor(246, 249, 253), "w": FestiveColor(211, 222, 236), "s": FestiveColor(172, 188, 212),
        "K": FestiveColor(30, 34, 44), "O": FestiveColor(255, 141, 61), "o": FestiveColor(222, 100, 38),
        "R": FestiveColor(226, 62, 58), "r": FestiveColor(172, 40, 48), "H": FestiveColor(46, 51, 64),
        "h": FestiveColor(70, 78, 98), "B": FestiveColor(140, 92, 56), "b": FestiveColor(102, 66, 42),
        "G": FestiveColor(56, 158, 92), "g": FestiveColor(34, 116, 72), "Y": FestiveColor(255, 205, 84),
        "C": FestiveColor(92, 172, 255), "c": FestiveColor(52, 118, 206), "P": FestiveColor(238, 236, 230),
    ]

    /// How many finished turns bring each thing; more bring presents.
    enum Dressed {
        static let arms = 1, buttons = 2, scarf = 3, hat = 4, tree = 5, lights = 6, present = 7
    }
    static let mostPresents = 3

    enum Hat { case on, tipped, off }

    struct Pose: Hashable {
        var look = 0
        var blink = false
        /// Cells he is off the ground.
        var hop = 0
        /// How far his head leans, in cells; his middle leans half as far.
        var lean = 0.0
        var hat = Hat.on
        var armsUp = false
        var tick = 0
        /// 0…3 snowballs stand when he is being built again, 3 in full.
        var balls = 3
        /// Fallen apart into a heap.
        var heap = false
        /// Which presents are open.
        var opened: Set<Int> = []
    }

    /// The picture's size in cells: room for a hop above, the tree on the
    /// left and presents on the right.
    static let columns = 38, rows = 25
    /// Where he himself stands in it, for a snowball or the pointer.
    static let body = CGRect(x: 12, y: 4, width: 17, height: 21)

    private static let bottom = [
        "...WWWWWWW...",
        "..WWWWWWWWW..",
        ".WWWWWWWWWWw.",
        "WWWWWWWWWWWww",
        "WWWWWWWWWWWww",
        "wWWWWWWWWWwws",
        ".wwWWWWWwwws.",
        "..ssswwwsss..",
    ]
    private static let middle = ["..WWWWW..", ".WWWWWWw.", "WWWWWWWWw", "WWWWWWWww", "wWWWWWwws", ".sswwwss."]
    private static let head = [".WWWWW.", "WWWWWWw", "WWWWWWw", "WWWWWww", "wWWWwws", ".swwws."]
    private static let hat = ["..HHHHH..", "..HhHHH..", "..HHHHH..", "..RRRRr..", "HHHHHHHHH"]
    private static let heap = [
        "......WWWWWW........",
        "....WWWWWWWWWww.....",
        "..WWWWWWWWWWWWWww...",
        ".WWWWWWWWWWWWWWwww..",
        "wWWWWWWWWWWWWWwwwws.",
        ".sswwwwwwwwwwwsss..",
    ]
    private static let tree = [
        "....Y....",
        "....G....",
        "...GGg...",
        "..GGGGg..",
        "...GGg...",
        "..GGGGg..",
        ".GGGGGGg.",
        "..GGGGg..",
        ".GGGGGGg.",
        "GGGGGGGgg",
        "gggggggg.",
        "...BBb...",
        "...BBb...",
    ]
    /// Where the tree's lights sit, and their colours, which take turns; a
    /// resting one keeps a dark glass.
    private static let treeLights: [(x: Int, y: Int, lit: String, dark: String)] = [
        (4, 3, "R", "r"), (3, 5, "Y", "o"), (5, 6, "C", "c"), (2, 6, "R", "r"), (4, 8, "Y", "o"), (2, 9, "C", "c"),
        (6, 9, "R", "r"),
    ]
    private static let presents = [
        [".Y.Y.", "RRYRr", "YYYYY", "RRYRr", "rrYrr"],
        ["Y.Y.", "CYCc", "YYYY", "cYcc"],
        [".R.R.", "PPRPP", "RRRRR", "PPRPP"],
    ]
    /// The same boxes with their lids off.
    private static let openPresents = [
        ["Y...Y", "KKKKK", "RKKKr", "RRYRr", "rrYrr"],
        ["Y..Y", "KKKK", "CKKc", "cYcc"],
        ["R...R", "KKKKK", "PKKKP", "PPRPP"],
    ]

    /// The picture's letters, row after row, for `count` turns finished today
    /// and `presents` beside him, `raised` by the snow.
    static func cells(_ count: Int, pose: Pose, presents: Int? = nil, raised: Int = 0) -> [Character?] {
        var grid = [Character?](repeating: nil, count: columns * rows)
        func stamp(_ x: Int, _ y: Int, _ picture: [String]) {
            for (dy, row) in picture.enumerated() {
                for (dx, letter) in row.enumerated() where letter != "." {
                    guard (0..<columns).contains(x + dx), (0..<rows).contains(y + dy) else { continue }
                    grid[(y + dy) * columns + x + dx] = letter
                }
            }
        }
        let left = Int(body.minX), ground = rows

        if count >= Dressed.tree {
            stamp(0, ground - tree.count, tree)
            if count >= Dressed.lights {
                for (index, light) in treeLights.enumerated() {
                    stamp(light.x, ground - tree.count + light.y, [index % 2 == pose.tick ? light.lit : light.dark])
                }
            }
        }

        if pose.heap {
            stamp(left - 1, ground - heap.count, heap)
            stamp(left + 4, ground - 4, ["OOo"])
            if count >= Dressed.arms { stamp(left + 13, ground - 8, ["..B", ".B.", "B.."]) }
            if count >= Dressed.scarf { stamp(left + 1, ground - 3, ["RRRr", "...R"]) }
        } else {
            let middleLean = Int((pose.lean / 2).rounded()), headLean = Int(pose.lean.rounded())
            let bottomTop = ground - bottom.count - pose.hop
            let middleTop = bottomTop - middle.count + 2
            let headTop = middleTop - head.count + 1
            if pose.balls >= 1 { stamp(left + 2, bottomTop, bottom) }
            if pose.balls >= 2 { stamp(left + 4 + middleLean, middleTop, middle) }
            if count >= Dressed.arms, pose.balls >= 3 {
                let x = left + middleLean
                if pose.armsUp {
                    stamp(x, middleTop - 3, ["B...", "bB..", ".B..", "..B.", "...B"])
                    stamp(x + 13, middleTop - 3, ["...B", "..Bb", "..B.", ".B..", "B..."])
                } else {
                    stamp(x, middleTop, ["B.B.", ".BB.", "...B"])
                    stamp(x + 13, middleTop, [".B.B", ".BB.", "B..."])
                }
            }
            if count >= Dressed.buttons, pose.balls >= 2 {
                stamp(left + 8 + middleLean, middleTop + 2, ["K", ".", "K"])
                stamp(left + 8, bottomTop + 3, ["K"])
            }
            if pose.balls >= 3 {
                let x = left + 5 + headLean
                stamp(x, headTop, head)
                stamp(x + 2 + pose.look, headTop + 1, pose.blink ? ["...", "s.s"] : ["K.K", "K.K"])
                if pose.look < 0 { stamp(x, headTop + 3, ["oOO"]) }
                else { stamp(x + 3 + pose.look, headTop + 3, ["OOo"]) }
                if count >= Dressed.scarf {
                    stamp(x, headTop + 5, ["RRRRRRr"])
                    stamp(x - 1, headTop + 6, [".RRRRRr"])
                    stamp(x - 1, headTop + 6, pose.tick == 0 ? ["RR", "Rr", "R."] : ["RR", "rR", ".R"])
                }
                if count >= Dressed.hat, pose.hat != .off {
                    let tipped = pose.hat == .tipped
                    stamp(x - (tipped ? 0 : 1), headTop - hat.count + 1 - (tipped ? 2 : 0), hat)
                }
            }
        }

        for index in 0..<(presents ?? Self.presents(for: count)) {
            let place = present(index, raised: raised)
            stamp(Int(place.minX), Int(place.minY), (pose.opened.contains(index) ? openPresents : Self.presents)[index])
        }
        return grid
    }

    /// The presents that many turns bring.
    static func presents(for count: Int) -> Int { min(mostPresents, max(0, count - Dressed.present + 1)) }

    /// Where a present stands in the picture, `raised` by the snow, and its
    /// size, in cells. The third stands on the first two.
    static func present(_ index: Int, raised: Int = 0) -> CGRect {
        let picture = presents[index], x = Int(body.minX) + [17, 22, 19][index]
        return CGRect(x: x, y: rows - picture.count - (index == 2 ? 4 : 0) - raised, width: picture[1].count,
                      height: picture.count)
    }

    // MARK: What he is doing

    /// Knocks in a row that bring him down, and how long until he starts over.
    static let fallsAfter = 5
    private static let forgets = 6.0
    private static let hatBack = 3.0
    private static let heapLasts = 3.2
    private static let rebuildStep = 0.32

    private var lastHit = -Double.infinity
    private var hits = 0
    private var from = 1.0
    private var strength = 0.0
    private var hatOff = -Double.infinity
    private var fell = -Double.infinity
    private var hopped = -Double.infinity
    private var cheered = -Double.infinity
    private var nextBlink = 2.0
    private var blinked = -Double.infinity
    private let random: () -> Double

    init(random: @escaping () -> Double = { .random(in: 0..<1) }) { self.random = random }

    /// A snowball hits him from the left (-1) or the right (1). True when he
    /// falls apart.
    mutating func hit(at time: Double, from: CGFloat, mass: CGFloat) -> Bool {
        guard !isDown(at: time) else { return false }
        hits = time - lastHit > Self.forgets ? 1 : hits + 1
        lastHit = time
        self.from = from
        strength = min(1, 0.45 + mass / 40)
        if hits >= Self.fallsAfter || mass > 120 {
            hits = 0
            fell = time
            return true
        }
        if hits >= 2 || mass > 24 { hatOff = time }
        return false
    }

    /// A click on him: he lifts his hat.
    mutating func poke(at time: Double) {
        if !isDown(at: time) { hopped = time }
    }

    /// A turn finished: his arms go up.
    mutating func cheer(at time: Double) { cheered = time }

    /// Whether he lies in a heap or is being put back together.
    func isDown(at time: Double) -> Bool { time - fell < Self.heapLasts + 3 * Self.rebuildStep }

    /// Something about him moves at this moment, beyond the blink and the scarf.
    func isBusy(at time: Double) -> Bool {
        isDown(at: time) || time - lastHit < 1.4 || time - hopped < 0.9 || time - cheered < 2
            || time - hatOff < Self.hatBack + 0.4
    }

    /// Him at `time`, in seconds; `pointer` is how far right of him the
    /// pointer is, in points, if it is near.
    mutating func pose(at time: Double, pointer: CGFloat?) -> Pose {
        if time > nextBlink {
            blinked = time
            nextBlink = time + 2.4 + random() * 3.4
        }
        var pose = Pose()
        pose.tick = Int((time * 2).rounded(.down)) % 2 == 0 ? 0 : 1
        pose.blink = time - blinked < 0.14
        if let pointer, abs(pointer) >= 14 { pose.look = pointer < 0 ? -1 : 1 }
        let fallen = time - fell
        if fallen < Self.heapLasts {
            pose.heap = true
            pose.balls = 0
            return pose
        }
        if fallen < Self.heapLasts + 3 * Self.rebuildStep {
            pose.balls = min(3, 1 + Int((fallen - Self.heapLasts) / Self.rebuildStep))
            pose.hat = .off
            pose.blink = false
            return pose
        }
        let hit = time - lastHit
        if hit < 1.4 {
            pose.lean = -from * 2.6 * strength * cos(hit * 17) * exp(-hit * 3.1)
            if hit < 0.35 { pose.blink = true }
        }
        let hop = time - hopped
        if hop < 0.9 {
            pose.hop = Int((max(0, sin(min(1, hop / 0.32) * .pi)) * 2).rounded())
            if hop < 0.75 { pose.hat = .tipped }
        }
        let cheer = time - cheered
        if cheer < 2 {
            pose.armsUp = true
            pose.hop = max(pose.hop, Int((abs(sin(cheer * .pi * 2)) * 2).rounded()))
        }
        if time - hatOff < Self.hatBack { pose.hat = .off }
        return pose
    }
}
