// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import CoreGraphics
import Foundation

// The companion as pixel art: a little figure in the metal mask from the
// Openbar logo, in a suit, with arms and legs. Everything here is a grid of
// cells, built from the same rows of letters as windows/src/mascot/pixel.ts,
// so both apps draw the same figure without image files. The figure stands
// on a 23-cell grid; the eyes are drawn apart from it, so they can blink and
// change shape, and a sign (a heart, a note, a crossed-out microphone...)
// pops up beside its head for what it reacts to.
//
// It also knows how much room it takes: which columns each row of it covers
// in any pose, with or without a sign, so the island can give it a place that
// never touches its outline, its camera or the screen's edge (as fit.ts on
// Windows and Linux does).

/// One cell of the grid: its column and row, and its colour as `#RRGGBB`.
struct NotchMascotCell: Hashable {
    let x: Int
    let y: Int
    let color: String
}

/// What it does with its arms, and what it holds. `stepLeft` and `stepRight`
/// are its walk, a foot up at a time.
enum NotchMascotPose: String, CaseIterable {
    case rest, wave, cheer, flex, mouth, laptop, hourglass, camera, mug, phones, stepLeft, stepRight

    /// The two frames of its walk, played in turn while it moves.
    static let walk: [NotchMascotPose] = [.stepLeft, .stepRight]
}

/// What it shows beside its head for something that happened.
enum NotchMascotSign: String, CaseIterable {
    case heart, zzz, note, check, cross, bang, hourglass, camera, sparkles, micOff, mic, mug, bolt, battery, unlock,
         calendar
}

/// A sign's picture and its size in cells.
struct NotchMascotSignIcon: Equatable {
    let width: Int
    let height: Int
    let cells: [NotchMascotCell]
}

/// How it shows a sign: the pose it takes, and a colour its eyes light up in.
struct NotchMascotSignLook: Equatable {
    let pose: NotchMascotPose
    let tint: String?
}

/// A row's columns, from its first to just past its last, in cells of the grid.
struct NotchMascotSpan: Equatable {
    var from: Int
    var to: Int
}

/// Where it fits in a strip: the size of a cell, its box, its box's middle,
/// the room left above its figure and the side its sign shows on.
struct NotchMascotPlace: Equatable {
    /// Points a cell of it takes; its box is 18 cells.
    let cell: CGFloat
    /// Its box, 18 cells.
    let size: CGFloat
    /// Its box's middle, across and down.
    let x: CGFloat
    let y: CGFloat
    /// Room above its figure, for hops and stretches, before it would come near the top.
    let headroom: CGFloat
    /// Which side of its head a sign shows on: -1 left, 1 right, 0 where there is no room for one.
    let signSide: Int
}

/// The room it has across, for a band of the strip from `top` to `bottom`.
typealias NotchMascotRoom = (_ top: CGFloat, _ bottom: CGFloat) -> (left: CGFloat, right: CGFloat)

/// A hanging island's black: its ears `shoulder` in from each end below
/// `rise`, its bottom corners `bottom` round.
struct NotchMascotHangingOutline: Equatable {
    var width: CGFloat
    var height: CGFloat
    var shoulder: CGFloat
    var rise: CGFloat
    var bottom: CGFloat
}

/// A capsule's body, and how round its corners are.
struct NotchMascotCapsuleOutline: Equatable {
    var body: CGRect
    var radius: CGFloat
}

enum NotchMascotPixel {
    /// One cell, as a share of the companion's box.
    static let unit: CGFloat = 1.0 / 18
    static let grid = 23
    /// How many whole cells the grid's top left corner sits up and left of
    /// the companion's box, so every cell of the figure, its eyes and its
    /// sign lands on one grid with the box.
    static let frameCells = 3
    /// The column halfway between the eyes, the figure's own middle.
    static let figureMiddleColumn: CGFloat = 11.5
    /// The eyes' centres, as grid lines: an eye's cell (x, y) around its
    /// centre is the grid's cell (centre + x, centre + y).
    static let leftEye = (x: 8, y: 9)
    static let rightEye = (x: 15, y: 9)

    // MARK: Colours

    static let mask = "#F2F2F4"
    static let eyeColor = "#7FE7FF"
    static let glintColor = "#E8FCFF"
    /// Its shadow on the ground barely shows on the island's black, so it
    /// may reach into the room kept around it.
    static let shadow = "#1A1A20"

    private static let colors: [Character: String] = [
        "W": "#F2F2F4", // the mask
        "H": "#FFFFFF", // its light
        "L": "#D3D5DD", // its soft shade
        "S": "#A9A9B4", // its shade
        "M": "#5E6170", // its deep shade, under the brow
        "K": "#16161B", // the eye holes
        "B": "#6E7383", // the suit
        "C": "#8C91A2", // the suit's lit side
        "D": "#4B4F5C", // the suit's dark side, the legs
        "X": "#2C2E37", // the tie
        "T": "#E6E6EA", // the shirt, hands and shoes
        "F": "#B9BBC6", // the shoes' shade
        "G": "#1A1A20", // its shadow on the ground
    ]

    // MARK: The figure

    private static let head = [
        ".......H.......",
        "......LHL......",
        "....WWLHLWW....",
        "..WWWWLHLWWWW..",
        ".LWWWWLHLWWWWL.",
        "LWSWWWWHWWWWSWL",
        "SKKKMWWHWWMKKKS",
        "SKKKKMWHWMKKKKS",
        "SKKKKKMHMKKKKKS",
        ".LKKKKKWKKKKKL.",
        "..LKKKWHWKKKL..",
        "..SWK.WLW.KWS..",
        "...S..SWS..S...",
        ".......S.......",
    ]
    /// Santa's hat over the top of its mask, no higher than its tip and no
    /// wider than its headphones.
    private static let santaHat = Stamp(rows: [
        ".....RRRRR.....",
        "...RRRRRRRRRR..",
        "..RRRRRRRRRRRR.",
        ".WWWWWWWWWWWWRR",
        "WWWWWWWWWWWWVPP",
        ".............PP",
    ], color: "", palette: ["R": "#D8393B", "W": "#F6F7FA", "V": "#CBD5E4", "P": "#F6F7FA"])
    private static let torso = ["CBBTXTBBD", "CBBBXBBBD", "CBBBXBBBD", "CBBBBBBBD", "DDDDDDDDD"]
    private static let headX = 4
    private static let headY = 1
    private static let torsoX = 7
    private static let torsoY = headY + 13

    private enum Arm { case down, up, hold, front, mouth, flex, swing }

    private static func arms(_ pose: NotchMascotPose) -> (left: Arm, right: Arm) {
        switch pose {
        case .rest, .phones: return (.down, .down)
        case .wave: return (.down, .up)
        case .cheer: return (.up, .up)
        case .flex: return (.flex, .flex)
        case .mouth: return (.mouth, .down)
        case .laptop: return (.front, .front)
        case .hourglass, .camera, .mug: return (.down, .hold)
        // The arm across from the foot it lifts swings forward.
        case .stepLeft: return (.down, .swing)
        case .stepRight: return (.swing, .down)
        }
    }

    /// Which foot is up as it walks: -1 its left (on screen), 1 its right.
    private static func lifted(_ pose: NotchMascotPose) -> Int? {
        switch pose {
        case .stepLeft: return -1
        case .stepRight: return 1
        default: return nil
        }
    }

    /// A small picture: `#` takes `color`, other letters what `palette`
    /// gives them, `.` nothing.
    private struct Stamp {
        let rows: [String]
        let color: String
        var palette: [Character: String] = [:]

        /// Its cells with their colours, from its own top left corner.
        var cells: [(x: Int, y: Int, color: String)] {
            var result: [(x: Int, y: Int, color: String)] = []
            for (r, row) in rows.enumerated() {
                for (c, character) in row.enumerated() where character != "." {
                    let color = character == "#" ? self.color : palette[character]
                    if let color, !color.isEmpty { result.append((c, r, color)) }
                }
            }
            return result
        }
    }

    private static func held(_ pose: NotchMascotPose) -> (stamp: Stamp, x: Int, y: Int)? {
        switch pose {
        case .hourglass:
            return (Stamp(rows: ["###", "#a#", ".a.", "#a#", "###"], color: "#C9A86A", palette: ["a": "#F6CC46"]), 19, 13)
        case .camera:
            return (Stamp(rows: [".##..", "#####", "#.o.#", "#####"], color: "#C7CAD3", palette: ["o": "#7FE7FF"]), 18, 13)
        case .mug:
            return (Stamp(rows: [".s.s.", "..s..", "####.", "#..##", "####."], color: "#C98B5A", palette: ["s": "#A9A9B4"]),
                    18, 11)
        case .laptop:
            return (Stamp(rows: [".#######.", ".#ccccc#.", ".#c.c.c#.", ".#######.", "ggggggggg"], color: "#9AA0B0",
                          palette: ["c": "#7FE7FF", "g": "#C7CAD3"]), 7, 17)
        default:
            return nil
        }
    }

    /// Cells set one after another, a later one taking the place of an
    /// earlier one, and nothing outside the grid.
    private struct Canvas {
        var cells: [Int: NotchMascotCell] = [:]

        mutating func put(_ x: Int, _ y: Int, _ color: String) {
            guard x >= 0, y >= 0, x < NotchMascotPixel.grid, y < NotchMascotPixel.grid else { return }
            cells[y * NotchMascotPixel.grid + x] = NotchMascotCell(x: x, y: y, color: color)
        }

        mutating func stamp(_ stamp: Stamp, x: Int, y: Int) {
            for cell in stamp.cells { put(x + cell.x, y + cell.y, cell.color) }
        }

        var sorted: [NotchMascotCell] { cells.keys.sorted().compactMap { cells[$0] } }
    }

    private static func arm(_ canvas: inout Canvas, side: Int, _ kind: Arm) {
        let x0 = side < 0 ? torsoX - 1 : torsoX + 9
        let y0 = torsoY + 1
        let s = side
        let points: [(dx: Int, dy: Int, hand: Bool)]
        switch kind {
        case .down: points = [(0, 0, false), (0, 1, false), (0, 2, true)]
        case .up: points = [(0, 0, false), (s, -1, false), (s, -2, false), (s, -3, true)]
        case .hold: points = [(0, 0, false), (s, 0, false), (2 * s, 0, true)]
        case .front: points = [(0, 0, false), (-s, 1, false), (-2 * s, 2, true)]
        case .mouth: points = [(0, 0, false), (-s, -1, false), (-2 * s, -2, true), (-3 * s, -2, true)]
        case .flex: points = [(0, 0, false), (s, 0, false), (s, -1, false), (s, -2, true)]
        // Forward, toward you: shorter, the hand a row higher.
        case .swing: points = [(0, 0, false), (0, 1, true)]
        }
        for point in points { canvas.put(x0 + point.dx, y0 + point.dy, colors[point.hand ? "T" : "B"]!) }
    }

    /// Its legs and shoes, a foot a row up while it walks, and its shadow under them.
    private static func legs(_ canvas: inout Canvas, lifted: Int?) {
        let legTop = torsoY + 5
        for (side, columns) in [(-1, [8, 9]), (1, [13, 14])] {
            let up = lifted == side ? 1 : 0
            for row in 0..<(2 - up) { for x in columns { canvas.put(x, legTop + row, colors["D"]!) } }
            let shoe = side < 0 ? [7, 8, 9] : [13, 14, 15]
            for x in shoe { canvas.put(x, legTop + 2 - up, x == 9 || x == 15 ? colors["F"]! : colors["T"]!) }
        }
        for x in 7...15 { canvas.put(x, legTop + 3, shadow) }
    }

    private static func makeFigure(_ pose: NotchMascotPose, santa: Bool) -> [NotchMascotCell] {
        var canvas = Canvas()
        for (r, row) in torso.enumerated() {
            for (c, character) in row.enumerated() { canvas.put(torsoX + c, torsoY + r, colors[character]!) }
        }
        legs(&canvas, lifted: lifted(pose))
        let (left, right) = arms(pose)
        arm(&canvas, side: -1, left)
        arm(&canvas, side: 1, right)
        for (r, row) in head.enumerated() {
            for (c, character) in row.enumerated() where character != "." {
                canvas.put(headX + c, headY + r, colors[character]!)
            }
        }
        if pose == .phones {
            let band = "#3A3D48", cup = "#E86068"
            // The band lies over the top of its mask, no higher than its tip.
            for c in 3...11 { canvas.put(headX + c, headY, band) }
            for (x, y) in [(2, 0), (1, 1), (0, 2), (-1, 3), (-1, 4)] {
                canvas.put(headX + x, headY + y, band)
                canvas.put(headX + 14 - x, headY + y, band)
            }
            for r in 5...8 { for x in [-2, -1, 15, 16] { canvas.put(headX + x, headY + r, cup) } }
        }
        if santa { canvas.stamp(santaHat, x: headX, y: headY) }
        if let held = held(pose) { canvas.stamp(held.stamp, x: held.x, y: held.y) }
        return canvas.sorted
    }

    private static let figures: [NotchMascotPose: [NotchMascotCell]] =
        Dictionary(uniqueKeysWithValues: NotchMascotPose.allCases.map { ($0, makeFigure($0, santa: false)) })
    private static let santas: [NotchMascotPose: [NotchMascotCell]] =
        Dictionary(uniqueKeysWithValues: NotchMascotPose.allCases.map { ($0, makeFigure($0, santa: true)) })

    /// The cells of the figure in `pose`, without its eyes, row by row;
    /// `santa` puts the holiday hat on it.
    static func figureCells(_ pose: NotchMascotPose, santa: Bool = false) -> [NotchMascotCell] {
        (santa ? santas : figures)[pose] ?? []
    }

    // MARK: Eyes

    /// Each eye's cells around its centre, for the left eye: the right one is its mirror image.
    private static func eyeOffsets(_ eye: NotchMascotEye) -> [(x: Int, y: Int)] {
        switch eye {
        case .open: return [(-1, -1), (0, -1), (-1, 0), (0, 0)]
        case .wide: return [(-1, -1), (0, -1), (-1, 0), (0, 0), (-1, 1), (0, 1)]
        case .closed: return [(-2, 0), (-1, 0), (0, 0), (1, 0)]
        case .happy: return [(-2, 0), (-1, -1), (0, -1), (1, 0)]
        case .heart:
            return [(-2, -2), (0, -2), (-3, -1), (-2, -1), (-1, -1), (0, -1), (1, -1), (-2, 0), (-1, 0), (0, 0), (-1, 1)]
        case .sleepy: return [(-1, 0), (0, 0)]
        case .squint: return [(-1, -1), (0, -1), (-2, 0), (-1, 0), (0, 0), (1, 0)]
        case .determined: return [(-2, -1), (-1, -1), (-2, 0), (-1, 0), (0, 0)]
        }
    }

    private static func glintOffsets(_ eye: NotchMascotEye) -> [(x: Int, y: Int)] {
        eye == .open || eye == .wide ? [(-1, -1)] : []
    }

    /// How many cells either side of an eye's centre its drawing may reach.
    static let eyeReach = 4

    private static func placed(_ offsets: [(x: Int, y: Int)], right: Bool) -> [(x: Int, y: Int)] {
        let center = right ? rightEye : leftEye
        return offsets.map { (center.x + (right ? -1 - $0.x : $0.x), center.y + $0.y) }
    }

    /// An eye's cells on the grid.
    static func eyeCells(_ eye: NotchMascotEye, right: Bool) -> [(x: Int, y: Int)] {
        placed(eyeOffsets(eye), right: right)
    }

    /// The light in an eye that has one, on the grid; none for the rest.
    static func glintCells(_ eye: NotchMascotEye, right: Bool) -> [(x: Int, y: Int)] {
        placed(glintOffsets(eye), right: right)
    }

    /// An eye shut for a blink: its bottom row alone, so it closes where it stands.
    static func blinkCells(_ eye: NotchMascotEye, right: Bool) -> [(x: Int, y: Int)] {
        let offsets = eyeOffsets(eye)
        let bottom = offsets.map(\.y).max() ?? 0
        return placed(offsets.filter { $0.y == bottom }, right: right)
    }

    // MARK: Signs

    /// A microphone: its head, the cup around it and the stand, in two tones.
    private static let mic = [
        "...h#...",
        "..h###..",
        "..####..",
        "c.####.c",
        "c..##..c",
        ".c....c.",
        "..cccc..",
        "...cc...",
        "..cccc..",
    ]
    /// A red stroke across the microphone, corner to corner.
    private static let slash: [String] = mic.indices.map { row in
        let x = 7 - Int((Double(row * 7) / Double(mic.count - 1)).rounded())
        return String(repeating: ".", count: x) + "r" + String(repeating: ".", count: 7 - x)
    }

    /// Each icon is a few stamps placed together, `x` and `y` in cells.
    private static func iconParts(_ sign: NotchMascotSign) -> [(stamp: Stamp, x: Int, y: Int)]? {
        switch sign {
        case .heart:
            return [(Stamp(rows: ["h#.##", "#####", ".###.", "..#.."], color: "#FF6F9F", palette: ["h": "#FFC2D6"]), 0, 3),
                    (Stamp(rows: ["#.#", "###", ".#."], color: "#FF9EC7"), 5, 0)]
        case .zzz:
            return [(Stamp(rows: ["####", "...#", "..#.", ".#..", "####"], color: "#EDEDF2"), 3, 0),
                    (Stamp(rows: ["###", ".#.", "###"], color: "#A9A9B4"), 0, 5)]
        case .note:
            return [(Stamp(rows: ["..###", "..#.#", "..#..", "###..", "###.."], color: "#AC80E4"), 0, 2),
                    (Stamp(rows: [".#", ".#", "##"], color: "#C9A8F2"), 5, 0)]
        case .check:
            return [(Stamp(rows: [".....#", "....##", "#..##.", "####..", ".##..."], color: "#7CF29A"), 0, 1)]
        case .cross:
            return [(Stamp(rows: ["#...#", "##.##", ".###.", "##.##", "#...#"], color: "#FF6B6B"), 0, 1)]
        case .bang:
            return [(Stamp(rows: ["##", "##", "##", "..", "##"], color: "#FFC94A"), 0, 1),
                    (Stamp(rows: ["#", "#", ".", "#"], color: "#FF6B6B"), 3, 0)]
        case .camera:
            return [(Stamp(rows: ["..#..", "..#..", "##h##", "..#..", "..#.."], color: "#FFFFFF", palette: ["h": "#FFF6C2"]),
                     0, 0)]
        case .sparkles:
            return [(Stamp(rows: ["..#..", "..#..", "##h##", "..#..", "..#.."], color: "#AC80E4", palette: ["h": "#E5D4FF"]),
                     0, 2),
                    (Stamp(rows: [".#.", "###", ".#."], color: "#7FE7FF"), 5, 0)]
        case .micOff:
            return [(Stamp(rows: mic, color: "#C7CAD3", palette: ["h": "#F2F2F4", "c": "#8C91A2"]), 0, 0),
                    (Stamp(rows: slash, color: "", palette: ["r": "#FF5A5F"]), 0, 0)]
        case .mic:
            return [(Stamp(rows: mic, color: "#7CF29A", palette: ["h": "#D4FFE0", "c": "#3FA866"]), 0, 0)]
        case .bolt:
            return [(Stamp(rows: ["..##", ".##.", "####", ".##.", "##.."], color: "#F6CC46"), 0, 1)]
        case .battery:
            return [(Stamp(rows: ["######.", "#rr...#", "#rr...#", "######."], color: "#C7CAD3", palette: ["r": "#FF6B6B"]),
                     0, 2)]
        case .unlock:
            return [(Stamp(rows: [".###.", "#...#", "#....", "#####", "##.##", "#####"], color: "#7CF29A"), 0, 0)]
        case .calendar:
            return [(Stamp(rows: [".k..k.", "rrrrrr", "rrrrrr", "wwwwww", "wkwkww", "wwwwww"], color: "",
                           palette: ["r": "#FF6B6B", "w": "#EDEDF2", "k": "#3A3D48"]), 0, 0)]
        case .hourglass, .mug:
            // Shown by what it holds: the pose says it all.
            return nil
        }
    }

    private static func makeIcon(_ sign: NotchMascotSign) -> NotchMascotSignIcon? {
        guard let parts = iconParts(sign) else { return nil }
        var cells: [NotchMascotCell] = []
        var width = 0, height = 0
        for part in parts {
            for cell in part.stamp.cells {
                cells.append(NotchMascotCell(x: part.x + cell.x, y: part.y + cell.y, color: cell.color))
                width = max(width, part.x + cell.x + 1)
                height = max(height, part.y + cell.y + 1)
            }
        }
        return NotchMascotSignIcon(width: width, height: height, cells: cells)
    }

    private static let icons: [NotchMascotSign: NotchMascotSignIcon] =
        Dictionary(uniqueKeysWithValues: NotchMascotSign.allCases.compactMap { sign in makeIcon(sign).map { (sign, $0) } })

    /// The picture of `sign`, or nil for a sign that only changes its pose.
    static func icon(_ sign: NotchMascotSign) -> NotchMascotSignIcon? { icons[sign] }

    /// How it shows each sign: the pose it takes, and a colour its eyes light up in.
    static func look(_ sign: NotchMascotSign) -> NotchMascotSignLook {
        switch sign {
        case .heart: return NotchMascotSignLook(pose: .rest, tint: "#FF8FC0")
        case .zzz: return NotchMascotSignLook(pose: .mouth, tint: nil)
        case .note: return NotchMascotSignLook(pose: .phones, tint: nil)
        case .check: return NotchMascotSignLook(pose: .cheer, tint: "#7CF29A")
        case .cross: return NotchMascotSignLook(pose: .rest, tint: "#FF6B6B")
        case .bang: return NotchMascotSignLook(pose: .cheer, tint: "#FFC94A")
        case .hourglass: return NotchMascotSignLook(pose: .hourglass, tint: nil)
        case .camera: return NotchMascotSignLook(pose: .camera, tint: nil)
        case .sparkles: return NotchMascotSignLook(pose: .laptop, tint: nil)
        case .micOff: return NotchMascotSignLook(pose: .mouth, tint: nil)
        case .mic: return NotchMascotSignLook(pose: .wave, tint: nil)
        case .mug: return NotchMascotSignLook(pose: .mug, tint: "#FFC94A")
        case .bolt: return NotchMascotSignLook(pose: .flex, tint: "#F6CC46")
        case .battery: return NotchMascotSignLook(pose: .rest, tint: nil)
        case .unlock: return NotchMascotSignLook(pose: .wave, tint: "#7CF29A")
        case .calendar: return NotchMascotSignLook(pose: .cheer, tint: "#FFC94A")
        }
    }

    // MARK: The room it takes

    private static func add(_ spans: inout [NotchMascotSpan?], row: Int, from: Int, to: Int) {
        guard row >= 0 else { return }
        while spans.count <= row { spans.append(nil) }
        if let span = spans[row] {
            spans[row] = NotchMascotSpan(from: min(span.from, from), to: max(span.to, to))
        } else {
            spans[row] = NotchMascotSpan(from: from, to: to)
        }
    }

    /// Every row any pose of the figure draws in (index = row), with the
    /// columns it may cover there. Its shadow is left out.
    static let figureRowSpans: [NotchMascotSpan?] = {
        var spans: [NotchMascotSpan?] = []
        for pose in NotchMascotPose.allCases {
            for cell in figureCells(pose) where cell.color != shadow { add(&spans, row: cell.y, from: cell.x, to: cell.x + 1) }
        }
        return spans
    }()

    /// The first row the figure draws in, the tip of its mask, and the row after its shoes.
    static let figureTopRow = figureRowSpans.firstIndex { $0 != nil } ?? 0
    static let figureEndRow = figureRowSpans.count
    /// How many rows tall it stands, tip to toe.
    static let figureRows = figureEndRow - figureTopRow

    /// Where an icon sits beside its head, in cells of the grid, toward
    /// `side`: clear of its head, its headphones and what it holds, and
    /// never higher than the tip of its mask, so a sign takes no room the
    /// figure does not.
    static func signPlace(width: Int, height: Int, side: Int) -> (x: Int, y: Int) {
        let x = side > 0 ? headX + 17 : headX - 2 - width
        return (x, max(figureTopRow, headY + 4 - height))
    }

    /// Columns it may sway or squash out by, either side, as it reacts.
    static let motionCells = 2

    private static func reach(signSide: Int) -> [NotchMascotSpan?] {
        var all = figureRowSpans
        if signSide != 0 {
            for sign in NotchMascotSign.allCases {
                guard let icon = icon(sign) else { continue }
                let place = signPlace(width: icon.width, height: icon.height, side: signSide)
                for row in 0..<icon.height { add(&all, row: place.y + row, from: place.x, to: place.x + icon.width) }
            }
        }
        return all.map { $0.map { NotchMascotSpan(from: $0.from - motionCells, to: $0.to + motionCells) } }
    }

    private static let reaches: [Int: [NotchMascotSpan?]] = [-1: reach(signSide: -1), 0: reach(signSide: 0),
                                                              1: reach(signSide: 1)]

    /// The columns every row of it may cover, in any pose and as it moves,
    /// with a sign on `signSide` (0 for none): what the island keeps clear for it.
    static func companionReach(signSide: Int) -> [NotchMascotSpan?] { reaches[signSide.signum()] ?? [] }

    /// Where its box's middle may go across, least and most, so that every
    /// row of `reach` drawn `cell` points a cell, with the box's middle at
    /// `middleY`, stays inside `room`; nil when it cannot.
    static func acrossRange(_ reach: [NotchMascotSpan?], cell: CGFloat, middleY: CGFloat,
                            room: NotchMascotRoom) -> (least: CGFloat, most: CGFloat)? {
        let half = 9 * cell
        let boxTop = middleY - half
        var least = -CGFloat.infinity, most = CGFloat.infinity
        for (row, span) in reach.enumerated() {
            guard let span else { continue }
            let top = boxTop + CGFloat(row - frameCells) * cell
            let (left, right) = room(top, top + cell)
            least = max(least, left - (CGFloat(span.from - frameCells) * cell - half))
            most = min(most, right - (CGFloat(span.to - frameCells) * cell - half))
        }
        return least <= most + 1e-6 ? (least, max(least, most)) : nil
    }

    /// From its box's middle down to the middle of the rows it stands in, in
    /// cells: it stands half a cell high.
    static let figureMiddleRowOffset = CGFloat(figureTopRow + figureEndRow) / 2 - CGFloat(frameCells) - 9

    /// From its box's middle across to its figure's own middle, in cells.
    static let figureMiddleColumnOffset = figureMiddleColumn - CGFloat(frameCells) - 9

    /// Its box's middle across, for the figure's own middle at `x`.
    static func boxMiddle(forFigureAt x: CGFloat, cell: CGFloat) -> CGFloat { x - figureMiddleColumnOffset * cell }

    /// From its box's middle down to the line its shoes stand on, in cells.
    static let footLineOffset = CGFloat(figureEndRow - frameCells - 9)

    // MARK: Its size

    /// The tallest it stands, in points: about a menu bar's height, however
    /// much room a tall strip has.
    static let maxFigureHeight: CGFloat = 26

    /// The points a cell of it takes, at most `most`: whole device pixels
    /// where it can, so every cell is the same size and sharp; a fraction of
    /// one only when whole ones would make it much smaller (still sharp, a
    /// few cells a pixel wider); and below one device pixel a cell, when
    /// nothing larger fits, a little softer.
    static func crispCell(_ most: CGFloat, scale: CGFloat) -> CGFloat {
        let ratio = scale > 0 ? scale : 1
        let device = max(0, most) * ratio
        if device < 1 { return max(0, most) }
        let whole = (device + 1e-6).rounded(.down)
        return (whole >= device * 0.75 ? whole : device) / ratio
    }

    /// The sizes of a cell to try, largest first, when it must step down to
    /// fit: whole device pixels, then less.
    static func cellsDown(from most: CGFloat, scale: CGFloat) -> [CGFloat] {
        let ratio = scale > 0 ? scale : 1
        let first = crispCell(most, scale: ratio)
        var sizes = [first]
        var device = Int((first * ratio - 1e-6).rounded(.up)) - 1
        while device >= 1 {
            if CGFloat(device) / ratio < first - 1e-6 { sizes.append(CGFloat(device) / ratio) }
            device -= 1
        }
        var below = min(first, 1 / ratio)
        for _ in 0..<6 {
            below *= 0.88
            sizes.append(below)
        }
        return sizes
    }

    /// Whether a cell of `cell` points is a device pixel or more, drawn with
    /// hard edges, rather than smoothed down.
    static func sharpCell(_ cell: CGFloat, scale: CGFloat) -> Bool { cell * scale >= 1 - 1e-6 }

    /// The cell a figure standing in a slot `height` points tall takes, as
    /// in a notice or the Command Bar's field: the whole figure inside it.
    static func cell(fitting height: CGFloat, scale: CGFloat) -> CGFloat {
        crispCell(max(0, height) / CGFloat(figureRows), scale: scale)
    }

    // MARK: Where it fits

    /// Room it keeps from the island's outline and from the camera.
    static let outlineClear: CGFloat = 2
    /// Room it keeps from the screen's edge, where the island's black goes on to the bezel.
    static let edgeClear: CGFloat = 1

    /// The largest it can stand in `band` (the rows it may draw in, top and
    /// bottom), at whole device pixels a cell where it can, with every row
    /// inside `room`, its sign toward `signSide` if that fits too. Its
    /// figure's middle goes to `center` across when given, else to the
    /// middle of its room; it moves aside only as far as its sign needs.
    /// Nil when it does not fit.
    static func place(band: (top: CGFloat, bottom: CGFloat), room given: NotchMascotRoom, scale: CGFloat, signSide: Int,
                      center: CGFloat? = nil, signs: Bool = true,
                      tallest: CGFloat = maxFigureHeight) -> NotchMascotPlace? {
        // The band on whole device pixels, so a figure of whole-pixel cells
        // lands on them as placed. Put on the screen's pixels, it may still
        // move half a device pixel: across, as the island is centred on the
        // screen, and down too when its cells are a fraction of a pixel.
        let ratio = scale > 0 ? scale : 1
        let slack = 0.5 / ratio
        let top = (band.top * ratio - 1e-6).rounded(.up) / ratio
        let bottom = (band.bottom * ratio + 1e-6).rounded(.down) / ratio
        let height = bottom - top
        guard height > 0 else { return nil }
        let room: NotchMascotRoom = { from, to in
            let edges = given(from, to)
            return (edges.left + slack, edges.right - slack)
        }
        let rows = CGFloat(figureRows)
        let most = min(height, tallest) / rows
        for candidate in cellsDown(from: most, scale: ratio) {
            let whole = abs(candidate * ratio - (candidate * ratio).rounded()) < 1e-6
            let cell = whole ? candidate : min(candidate, (height - 2 * slack) / rows)
            guard cell > 0, cell * rows <= height + 1e-6 else { continue }
            // Its figure in the middle of the band, its top on a pixel when its cells are whole ones.
            let spare = height - rows * cell
            let above = whole ? ((spare / 2) * ratio + 1e-6).rounded(.down) / ratio : spare / 2
            let y = top + above - CGFloat(figureTopRow - frameCells - 9) * cell
            let headroom = max(0, whole ? above : above - slack)
            guard let alone = acrossRange(companionReach(signSide: 0), cell: cell, middleY: y, room: room) else { continue }
            for side in signs ? [signSide, 0] : [0] {
                let range = side == 0 ? alone : acrossRange(companionReach(signSide: side), cell: cell, middleY: y, room: room)
                guard let range else { continue }
                let wanted = center.map { boxMiddle(forFigureAt: $0, cell: cell) } ?? (alone.least + alone.most) / 2
                let x = min(range.most, max(range.least, wanted))
                return NotchMascotPlace(cell: cell, size: cell * 18, x: x, y: y, headroom: headroom, signSide: side)
            }
        }
        return nil
    }

    /// The cell it stands at in `band` with all the room in the world across:
    /// as large as the band's height lets it stand.
    static func tallestCell(in band: (top: CGFloat, bottom: CGFloat), scale: CGFloat) -> CGFloat {
        place(band: band, room: { _, _ in (-1e6, 1e6) }, scale: scale, signSide: -1)?.cell ?? .infinity
    }

    /// How far in from an end the hanging island's black starts, at the
    /// worst point between `top` and `bottom`.
    static func hangingInset(_ outline: NotchMascotHangingOutline, top: CGFloat, bottom: CGFloat) -> CGFloat {
        let h = outline.height, s = outline.shoulder, b = outline.bottom
        let y = min(h, max(top, bottom))
        if b <= 0 || y <= h - b { return s }
        let into = y - (h - b)
        return s + b - sqrt(max(0, b * b - into * into))
    }

    /// The least a row from `top` to `bottom` may start in from an end for
    /// every point of it to keep `clear` from an outline whose inset at a
    /// height is `inset`: past the outline beside it, and past a rounded
    /// corner just above or below it, as far as `clear` reaches round it,
    /// not only straight across. Heights outside `heights` are the outline's
    /// top or bottom, which the rows it may draw in keep clear of already.
    static func clearInset(top: CGFloat, bottom: CGFloat, clear: CGFloat, heights: ClosedRange<CGFloat>,
                           inset: (CGFloat) -> CGFloat) -> CGFloat {
        let upper = min(top, bottom), lower = max(top, bottom)
        var most = max(inset(min(max(upper, heights.lowerBound), heights.upperBound)),
                       inset(min(max(lower, heights.lowerBound), heights.upperBound))) + clear
        let steps = 16
        for step in 1...steps {
            let away = clear * CGFloat(step) / CGFloat(steps)
            let across = sqrt(max(0, clear * clear - away * away))
            for y in [upper - away, lower + away] where heights.contains(y) {
                most = max(most, inset(y) + across)
            }
        }
        return most
    }

    /// The room in the wing on `side` of a hanging island whose camera is
    /// `camera` wide in its middle. `overhang` is how far the physical
    /// camera reaches past that into each wing.
    static func wingRoom(_ outline: NotchMascotHangingOutline, camera: CGFloat, side: NotchMascotSide,
                         overhang: CGFloat = 0) -> NotchMascotRoom {
        let wing = (outline.width - camera) / 2
        let reach = max(0, overhang)
        func inset(_ top: CGFloat, _ bottom: CGFloat) -> CGFloat {
            clearInset(top: top, bottom: bottom, clear: outlineClear, heights: 0...outline.height) {
                hangingInset(outline, top: $0, bottom: $0)
            }
        }
        switch side {
        case .left:
            return { top, bottom in (inset(top, bottom), wing - reach - outlineClear) }
        case .right:
            return { top, bottom in (wing + camera + reach + outlineClear, outline.width - inset(top, bottom)) }
        }
    }

    /// The rows a hanging island `height` tall leaves it: clear of the
    /// screen's edge above and its outline below.
    static func hangingBand(height: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        (edgeClear, height - outlineClear)
    }

    /// How far in from an end a capsule's black starts between `top` and
    /// `bottom`, past its rounded corners.
    static func capsuleInset(_ capsule: NotchMascotCapsuleOutline, top: CGFloat, bottom: CGFloat) -> CGFloat {
        let body = capsule.body
        let r = max(0, min(capsule.radius, body.height / 2, body.width / 2))
        let upper = body.minY + r - max(body.minY, top)
        let lower = min(body.maxY, bottom) - (body.maxY - r)
        let into = max(upper, lower, 0)
        if r <= 0 || into <= 0 { return body.minX }
        let depth = min(r, into)
        return body.minX + r - sqrt(max(0, r * r - depth * depth))
    }

    /// The room across a capsule's body, kept clear of its rounded ends.
    static func capsuleRoom(_ capsule: NotchMascotCapsuleOutline) -> NotchMascotRoom {
        { top, bottom in
            let body = capsule.body
            let inset = clearInset(top: top, bottom: bottom, clear: outlineClear, heights: body.minY...body.maxY) {
                capsuleInset(capsule, top: $0, bottom: $0) - body.minX
            }
            return (body.minX + inset, body.maxX - inset)
        }
    }

    /// The rows a capsule's body leaves it.
    static func capsuleBand(_ capsule: NotchMascotCapsuleOutline) -> (top: CGFloat, bottom: CGFloat) {
        (capsule.body.minY + outlineClear, capsule.body.maxY - outlineClear)
    }
}

extension NotchMascotColor {
    /// A colour written `#RRGGBB`, as the pixel art's tables give them.
    init(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(digits, radix: 16) ?? 0
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255)
    }
}

extension NotchMascotReaction {
    /// What it shows beside its head unless told otherwise. Waking up shows
    /// nothing: the pointer does it too.
    var sign: NotchMascotSign? {
        switch self {
        case .celebrate: return .check
        case .love: return .heart
        case .surprised: return .bang
        case .flash: return .camera
        case .confused: return .cross
        case .wakeUp: return nil
        case .yawn: return .zzz
        case .perk: return .bang
        case .bounce: return .calendar
        case .hush: return .micOff
        case .ready: return .hourglass
        case .groove: return .note
        }
    }
}

extension NotchMascotMoment {
    /// What it shows beside its head for each moment in the Settings preview.
    var sign: NotchMascotSign? {
        switch self {
        case .visit: return nil
        case .timerStarted: return .hourglass
        case .timeIsUp: return .bang
        case .music: return .note
        case .agents: return .sparkles
        case .eventStarts: return .calendar
        case .downloadFinished: return .check
        case .downloadFailed: return .cross
        case .screenshot: return .camera
        case .micMuted: return .micOff
        case .keepAwake: return .mug
        case .charging: return .bolt
        case .lowBattery: return .battery
        case .unlocked: return .unlock
        }
    }
}
