// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import Foundation

/// What crosses the sky of the open island: a far sleigh now and then, and
/// the fireworks of New Year's night (festive/sky.ts).
enum FestiveSleigh {
    private static let herd = [
        "..a.a.......a.a.....................",
        "...aa........aa............rr.......",
        "..ddd.......ddd............rw.......",
        "nddd.......dddd...........srrs..gg..",
        "..ddddddd...ddddddd.tttttt.srrsggggs",
        "...dddddd....dddddd.......sssssssss.",
    ]
    /// Two reindeer, the reins and the sleigh, seen from afar; one letter a point.
    static let frames = [
        herd + ["...d...d.....d...d.........sssssss..", "..d.....d...d.....d......t..t...t...",
                ".........................ttttttttt.."],
        herd + ["....d.d.......d.d..........sssssss..", "....d.d.......d.d........t..t...t...",
                ".........................ttttttttt.."],
    ]
    static let colors: [Character: FestiveColor] = [
        "a": FestiveColor(122, 98, 78), "d": FestiveColor(150, 118, 90), "n": FestiveColor(255, 82, 72),
        "r": FestiveColor(204, 58, 58), "w": FestiveColor(226, 230, 238), "g": FestiveColor(196, 158, 74),
        "s": FestiveColor(150, 52, 56), "t": FestiveColor(128, 140, 162),
    ]
    static let size = CGSize(width: 36, height: 9)
    private static let speed = 74.0

    /// One pass across `width` points takes this long, in seconds.
    static func passLength(_ width: CGFloat) -> Double { Double(width + 2 * size.width) / speed }

    /// Where the sleigh is `age` seconds into a pass, flying to the left, or
    /// nil once it is gone.
    static func place(at age: Double, width: CGFloat, top: CGFloat) -> (origin: CGPoint, frame: Int)? {
        guard age >= 0, age <= passLength(width) else { return nil }
        return (CGPoint(x: width + size.width / 2 - age * speed, y: top + sin(age * 1.5) * 5 - age * 1.6),
                Int(age * 5) % 2)
    }

    /// Seconds until the next pass: more often on Christmas Eve.
    static func nextPass(_ date: Date, random: Double, calendar: Calendar = FestiveSeason.calendar) -> Double {
        let day = calendar.dateComponents([.month, .day], from: date)
        return day.month == 12 && day.day == 24 ? 22 + random * 20 : 55 + random * 60
    }
}

/// Rockets that rise and open. Never more than two in a second, so nothing flashes.
struct FestiveFireworks {
    struct Spark {
        var x, y, vx, vy: CGFloat
        var age = 0.0
        var life: Double
        var color: FestiveColor
    }

    struct Rocket {
        var x, y, vy: CGFloat
        var burstAt: CGFloat
        var color: FestiveColor
    }

    private static let fire = [FestiveColor(255, 205, 96), FestiveColor(255, 108, 92), FestiveColor(104, 208, 255),
                               FestiveColor(122, 230, 150), FestiveColor(240, 240, 255)]

    private(set) var rockets: [Rocket] = []
    private(set) var sparks: [Spark] = []
    private var wait = 0.0
    private let random: () -> Double

    init(random: @escaping () -> Double = { .random(in: 0..<1) }) { self.random = random }

    var busy: Bool { !rockets.isEmpty || !sparks.isEmpty }

    private func color() -> FestiveColor { Self.fire[min(Self.fire.count - 1, Int(random() * Double(Self.fire.count)))] }

    /// A present opens: a small fountain out of it.
    mutating func pop(x: CGFloat, y: CGFloat) {
        for index in 0..<22 {
            let angle = -.pi / 2 + (random() - 0.5) * 1.9, speed = 46 + random() * 60
            sparks.append(Spark(x: x, y: y, vx: cos(angle) * speed, vy: sin(angle) * speed,
                                life: 0.8 + random() * 0.5, color: Self.fire[index % Self.fire.count]))
        }
    }

    mutating func step(_ dt: Double, in size: CGSize, launching: Bool) {
        if launching {
            wait -= dt
            if wait <= 0 {
                wait = 0.55 + random() * 0.7
                let color = color()
                rockets.append(Rocket(x: size.width * (0.12 + random() * 0.76), y: size.height,
                                      vy: -(size.height * (0.95 + random() * 0.4)),
                                      burstAt: size.height * (0.14 + random() * 0.4), color: color))
            }
        }
        for index in rockets.indices {
            rockets[index].y += rockets[index].vy * dt
            rockets[index].vy *= 1 - 0.55 * dt
        }
        let burst = rockets.filter { $0.y <= $0.burstAt || $0.vy >= -30 }
        rockets.removeAll { $0.y <= $0.burstAt || $0.vy >= -30 }
        for rocket in burst {
            let reach = 70 + random() * 60, pieces = Int((reach * 0.7).rounded()), second = color()
            // Every other spark flies to the rim; the rest fill the middle.
            for index in 0..<pieces {
                let angle = Double(index) / Double(pieces) * .pi * 2, fills = index % 2 == 0
                let speed = reach * (fills ? 0.2 + random() * 0.6 : 0.92 + random() * 0.16)
                sparks.append(Spark(x: rocket.x, y: rocket.y, vx: cos(angle) * speed, vy: sin(angle) * speed,
                                    life: 1 + random() * 0.6, color: fills ? second : rocket.color))
            }
        }
        for index in sparks.indices {
            sparks[index].age += dt
            sparks[index].vx *= 1 - 1.5 * dt
            sparks[index].vy = sparks[index].vy * (1 - 1.5 * dt) + 34 * dt
            sparks[index].x += sparks[index].vx * dt
            sparks[index].y += sparks[index].vy * dt
        }
        sparks.removeAll { $0.age >= $0.life }
    }
}
