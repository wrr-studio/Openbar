// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// The companion is Openbar's own little friend who lives in the Dynamic
// Island: a pixel-art figure in the metal mask from the Openbar logo, in a
// suit, with arms and legs. It rests beside the camera when the closed island
// has nothing else to show, passes by now and then, and is the Command Bar's
// face when the bar comes out of the island. The code calls it the mascot,
// because "companion" already names the second activity sharing the closed
// island.
//
// The figure, its eyes and the signs it shows are grids of cells
// (NotchMascotPixel), drawn crisp at any size without image files.
//
// It used to be a bean rendered in Blender, in a material, a colour and a
// head item of one's choosing. Those choices are still read from older
// preferences and backups, and `NotchMascotArt` still holds the bean's tables
// for Tools/companion and the Windows and Linux tests, but the figure looks
// the same whatever they say.

/// What the bean was made of.
enum NotchMascotTexture: String, CaseIterable, Identifiable {
    case plush, knit, gummy, clay

    var id: String { rawValue }
}

/// What the bean wore on its head.
enum NotchMascotItem: String, CaseIterable, Identifiable {
    case none, helmet, beanie, cap, crown, headphones

    var id: String { rawValue }
}

/// sRGB components, so the model needs no AppKit.
struct NotchMascotColor: Equatable {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    var alpha: CGFloat = 1

    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

/// The colors the bean came in, warm to cool. The first seven are the ones
/// it came in before it was Openbar's.
enum NotchMascotPalette: String, CaseIterable, Identifiable {
    case pearl, lemon, peach, rose, berry, lilac, sky, navy, mint, grass

    var id: String { rawValue }
}

/// What the bean was made of, its color and what it wore, as older
/// preferences and backups still say. The pixel figure looks the same
/// whatever they say.
struct NotchMascotLook: Equatable {
    var texture: NotchMascotTexture
    var palette: NotchMascotPalette
    var item: NotchMascotItem
    /// Santa's hat, while the winter outfits are on.
    var santa = false

    /// Pearl felt in the helmet from the logo.
    static let standard = NotchMascotLook(texture: .plush, palette: .pearl, item: .helmet)
}

enum NotchMascotMood: String, CaseIterable, Identifiable {
    case idle, happy, wink, love, sleepy, determined, surprised, searching, thinking, confused
    /// Wide awake, while Keep Awake holds the Mac up.
    case alert

    var id: String { rawValue }
}

/// Which side of the camera the companion rests on.
enum NotchMascotSide: String, CaseIterable, Identifiable {
    case left, right

    var id: String { rawValue }
}

/// How often the companion strolls through the island.
enum NotchMascotVisitFrequency: String, CaseIterable, Identifiable {
    case rare, normal, frequent

    var id: String { rawValue }

    /// How long it waits between visits, in seconds.
    var delay: ClosedRange<TimeInterval> {
        switch self {
        case .rare: return 600...1200
        case .normal: return 240...540
        case .frequent: return 90...180
        }
    }
}

/// A short reaction to something the island saw happen.
enum NotchMascotReaction: String, CaseIterable {
    /// Something finished well: an agent's task, a download, a file dropped in.
    case celebrate
    /// Plugged in to charge, or petted.
    case love
    /// A timer ran out.
    case surprised
    /// A screenshot: a hard blink, as a camera's flash.
    case flash
    /// Something failed.
    case confused
    /// The Mac was unlocked: it wakes up glad to see you.
    case wakeUp
    /// Keep Awake let go: a yawn.
    case yawn
    /// Keep Awake took hold, or the microphone opened: wide eyes and a hop.
    case perk
    /// An event the island counted down to began: wide eyes and two quick
    /// hops, time to go.
    case bounce
    /// The microphone went quiet: eyes shut a moment as it ducks.
    case hush
    /// A timer started: a determined look and a little nod.
    case ready
    /// Music started: smiling eyes and a bob to the beat.
    case groove

    /// About how long it plays, so the companion stays out for all of it
    /// when it comes out over an activity to play it.
    var length: TimeInterval {
        switch self {
        case .celebrate: return 1.0
        case .love: return 1.4
        case .surprised: return 0.9
        case .flash: return 0.5
        case .confused: return 1.2
        case .wakeUp: return 1.6
        case .yawn: return 1.2
        case .perk: return 1.0
        case .bounce: return 1.0
        case .hush: return 1.0
        case .ready: return 1.0
        case .groove: return 1.6
        }
    }
}

/// What the Settings preview can act out: a visit, and the moments the
/// island reacts to, each with the reaction it brings.
enum NotchMascotMoment: String, CaseIterable, Identifiable {
    case visit, timerStarted, timeIsUp, music, agents, eventStarts, downloadFinished, downloadFailed, screenshot,
         micMuted, keepAwake, charging, lowBattery, unlocked

    var id: String { rawValue }

    /// Nil for a visit, which is a stroll rather than a reaction.
    var reaction: NotchMascotReaction? {
        switch self {
        case .visit: return nil
        case .timerStarted: return .ready
        case .timeIsUp: return .surprised
        case .music: return .groove
        case .agents: return .ready
        case .eventStarts: return .bounce
        case .downloadFinished: return .celebrate
        case .downloadFailed: return .confused
        case .screenshot: return .flash
        case .micMuted: return .hush
        case .keepAwake: return .perk
        case .charging: return .love
        case .lowBattery: return .yawn
        case .unlocked: return .wakeUp
        }
    }

    /// What it plays once the first reaction is over, for a moment told in
    /// two beats: an AI agent getting to work, then done.
    var followUp: NotchMascotReaction? {
        self == .agents ? .celebrate : nil
    }

    var symbol: String {
        switch self {
        case .visit: return "figure.walk"
        case .timerStarted: return "timer"
        case .timeIsUp: return "alarm"
        case .music: return "music.note"
        case .agents: return "sparkles"
        case .eventStarts: return "calendar"
        case .downloadFinished: return "arrow.down.circle"
        case .downloadFailed: return "exclamationmark.triangle"
        case .screenshot: return "camera.viewfinder"
        case .micMuted: return "mic.slash"
        case .keepAwake: return "cup.and.saucer"
        case .charging: return "bolt"
        case .lowBattery: return "battery.25percent"
        case .unlocked: return "lock.open"
        }
    }
}

/// One reaction, as the island publishes it for the companion to play.
struct NotchMascotReactionEvent: Equatable {
    let id: UUID
    let reaction: NotchMascotReaction
    /// When it was published, on the media clock.
    let start: CFTimeInterval
    /// What it shows beside its head for it: the reaction's own sign unless
    /// what happened asked for another.
    var sign: NotchMascotSign?

    init(id: UUID, reaction: NotchMascotReaction, start: CFTimeInterval, sign: NotchMascotSign?? = nil) {
        self.id = id
        self.reaction = reaction
        self.start = start
        self.sign = sign ?? reaction.sign
    }
}

/// Keeps reactions short and rare. None comes within `spacing` of the last,
/// the same one does not come back within `repeatInterval`, and one the
/// companion cannot show waits for it at most `patience`.
struct NotchMascotReactionGate {
    static let spacing: TimeInterval = 2.5
    static let repeatInterval: TimeInterval = 30
    static let patience: TimeInterval = 8

    private(set) var last: (reaction: NotchMascotReaction, time: TimeInterval)?

    /// Whether `reaction` may play at `time`, remembering it when it may.
    mutating func admits(_ reaction: NotchMascotReaction, at time: TimeInterval) -> Bool {
        if let last {
            if time - last.time < Self.spacing { return false }
            if last.reaction == reaction, time - last.time < Self.repeatInterval { return false }
        }
        last = (reaction, time)
        return true
    }
}

/// How the Command Bar comes out of the island.
enum NotchCommandBarStyle: String, CaseIterable, Identifiable {
    /// A drop falls from the island's lower edge and opens into the bar.
    case droplet
    /// The bar opens inside the open island.
    case island

    var id: String { rawValue }
}

/// Where the Command Bar shows when it opens.
enum CommandBarPresentation: Equatable {
    /// Its own window, as it always has.
    case window
    /// A window below the island, reached by a falling drop.
    case droplet
    /// Inside the open island.
    case island
}

enum NotchMascotEye: Equatable {
    case open, closed, happy, heart, sleepy, wide, squint
    /// The lid slants down toward the other eye.
    case determined

    var blinks: Bool { self == .open || self == .wide || self == .squint }
}

struct NotchMascotExpression: Equatable {
    var left: NotchMascotEye
    var right: NotchMascotEye
    /// Where the eyes look, in shares of the companion's size. Y grows
    /// downward. The figure itself stays upright: only its eyes move, a
    /// whole cell at a time.
    var gaze: CGPoint = .zero

    /// Open eyes blink now and then. Closed, curved or heart eyes do not.
    var blinks: Bool { left.blinks && right.blinks }
}

extension NotchMascotMood {
    var expression: NotchMascotExpression {
        switch self {
        case .idle: return NotchMascotExpression(left: .open, right: .open)
        case .happy: return NotchMascotExpression(left: .happy, right: .happy, gaze: CGPoint(x: 0, y: -0.02))
        case .wink: return NotchMascotExpression(left: .open, right: .happy)
        case .love: return NotchMascotExpression(left: .heart, right: .heart)
        case .sleepy: return NotchMascotExpression(left: .sleepy, right: .sleepy, gaze: CGPoint(x: 0, y: 0.03))
        case .determined: return NotchMascotExpression(left: .determined, right: .determined)
        case .surprised: return NotchMascotExpression(left: .wide, right: .wide, gaze: CGPoint(x: 0, y: -0.02))
        case .searching: return NotchMascotExpression(left: .open, right: .open, gaze: CGPoint(x: 0.05, y: 0))
        case .thinking: return NotchMascotExpression(left: .squint, right: .open, gaze: CGPoint(x: 0.06, y: -0.06))
        case .confused: return NotchMascotExpression(left: .open, right: .squint, gaze: CGPoint(x: -0.03, y: 0.01))
        case .alert: return NotchMascotExpression(left: .wide, right: .wide)
        }
    }
}

/// One stroll of the companion through the closed island.
struct NotchMascotVisit: Equatable {
    enum Kind: Equatable {
        /// From its resting place, around the island and back.
        case lap
        /// In at one end and out at the other, over what the island shows.
        case pass
        /// Back from the Command Bar's drop: out from behind the camera to its place.
        case home
        /// Out from behind the camera over what the island shows, to play
        /// a reaction where it would rest, and back behind the camera,
        /// with the sign it shows for it.
        case cameo(NotchMascotReaction, sign: NotchMascotSign?)
        /// The last seconds of a countdown, this long: out over the timer's
        /// mark to watch the reading run out, and back behind the camera.
        case countdown(TimeInterval)
        /// A countdown it watched was paused: back behind the camera.
        case retreat
        /// Switched off: a glad hop where it rests and away behind the
        /// camera, before the wings it rested in fold.
        case farewell
        /// Moved to the camera's other side: from where it rested, behind
        /// the camera, across, and out to its new place.
        case cross
        /// Switched on: out from behind the camera to its place as the wings
        /// open, or in at a capsule's near end.
        case arrive
        /// Still where it rested as an activity took its place: it plays a
        /// reaction right there and goes behind the camera, rather than
        /// leaving its place only to come back out for it.
        case linger(NotchMascotReaction, sign: NotchMascotSign?)

        /// It ends out of sight, past the strip's end or behind the camera,
        /// so it can cross an activity's strip and leave nothing behind.
        var endsOutOfSight: Bool {
            switch self {
            case .pass, .cameo, .countdown, .retreat, .farewell, .linger: return true
            case .lap, .home, .cross, .arrive: return false
            }
        }

        /// It stands over the timer's mark only, and the reading stays in view.
        var watchesTimer: Bool {
            switch self {
            case .countdown, .retreat: return true
            default: return false
            }
        }

        /// Over an activity beside a camera it takes only the wing it stands
        /// in, and the other side reads on: the timer's mark while it watches
        /// a countdown, or its own wing as it reacts, with the music's bars
        /// playing on or an arriving activity reading at once. Only a stroll
        /// from end to end takes the whole strip.
        var takesOnlyItsWing: Bool {
            switch self {
            case .countdown, .retreat, .cameo, .linger: return true
            default: return false
            }
        }

        /// The reaction it comes out for, played as it lands or at once
        /// where it already stands.
        var reaction: NotchMascotReaction? {
            switch self {
            case .cameo(let reaction, _), .linger(let reaction, _): return reaction
            default: return nil
            }
        }

        /// What it shows beside its head as it plays that reaction.
        var sign: NotchMascotSign? {
            switch self {
            case .cameo(_, let sign), .linger(_, let sign): return sign
            default: return nil
            }
        }

        /// It plays its reaction where it already stands.
        var lingers: Bool {
            if case .linger = self { return true }
            return false
        }
    }

    let id: UUID
    let kind: Kind
    let greeting: NotchMascotMood
    /// When it began, on the media clock, so a strip drawn again meanwhile
    /// picks it up where it is.
    let start: CFTimeInterval

    var duration: TimeInterval { NotchMascotMotion.duration(of: kind) }
}

/// Where the companion can walk in a closed strip, in points from the
/// strip's top left corner.
struct NotchMascotTrack: Equatable {
    var width: CGFloat
    var height: CGFloat
    /// The companion's square: 18 cells of its figure, which stands a little
    /// taller than it (NotchMascotPixel).
    var size: CGFloat
    /// Its square's center while resting.
    var rest: CGFloat
    /// The camera: walking there, it is behind it.
    var hidden: ClosedRange<CGFloat>?
    /// The height of its square's center.
    var baseline: CGFloat
    /// The top of the island over it: the screen's edge, or a capsule's.
    var ceiling: CGFloat = 0
    /// It rests right of the camera, and every stroll runs the other way.
    var mirrored = false
    /// How many times larger than the island it is drawn, so the few points
    /// it keeps from edges grow with it in the Settings preview.
    var scale: CGFloat = 1
    /// Points a cell of its figure takes: whole device pixels where it can.
    var cell: CGFloat = 1
    /// Room over its figure at rest for hops and stretches, kept clear of
    /// the island's top.
    var headroom: CGFloat = 0
    /// Which side of its head a sign shows on, away from the camera: -1
    /// left, 1 right, 0 where a sign has no room.
    var signSide = 0
    /// Where it stands on the camera's other side, and its sign's side
    /// there: where it says hello on a stroll, and where it watches a
    /// countdown from when it rests on the right.
    var other: (rest: CGFloat, signSide: Int)?

    init(width: CGFloat, height: CGFloat, size: CGFloat, rest: CGFloat, hidden: ClosedRange<CGFloat>?,
         baseline: CGFloat, ceiling: CGFloat = 0, mirrored: Bool = false, scale: CGFloat = 1, cell: CGFloat? = nil,
         headroom: CGFloat = 0, signSide: Int = 0, other: (rest: CGFloat, signSide: Int)? = nil) {
        self.width = width
        self.height = height
        self.size = size
        self.rest = rest
        self.hidden = hidden
        self.baseline = baseline
        self.ceiling = ceiling
        self.mirrored = mirrored
        self.scale = scale
        self.cell = cell ?? size / 18
        self.headroom = headroom
        self.signSide = signSide
        self.other = other
    }

    static func == (lhs: NotchMascotTrack, rhs: NotchMascotTrack) -> Bool {
        lhs.width == rhs.width && lhs.height == rhs.height && lhs.size == rhs.size && lhs.rest == rhs.rest
            && lhs.hidden == rhs.hidden && lhs.baseline == rhs.baseline && lhs.ceiling == rhs.ceiling
            && lhs.mirrored == rhs.mirrored && lhs.scale == rhs.scale && lhs.cell == rhs.cell
            && lhs.headroom == rhs.headroom && lhs.signSide == rhs.signSide
            && lhs.other?.rest == rhs.other?.rest && lhs.other?.signSide == rhs.other?.signSide
    }

    /// Where its square's middle goes for its figure seen in a mirror down
    /// the strip's middle: the figure stands half a cell left of its
    /// square's middle, so the square moves a cell further.
    func mirror(_ x: CGFloat) -> CGFloat { width - x - 2 * NotchMascotPixel.figureMiddleColumnOffset * cell }

    /// How high a hop of `share` of its size lifts it: never into the room
    /// kept clear above it, so it never brushes the screen's edge or a
    /// capsule's.
    func hop(_ share: CGFloat) -> CGFloat {
        max(0, min(size * share, headroom))
    }

    /// Where it stands just out of sight behind the camera, `margin` points
    /// past the camera's edge on its side.
    func behindCamera(_ hidden: ClosedRange<CGFloat>, margin: CGFloat) -> CGFloat {
        hidden.lowerBound + size / 2 + margin * scale
    }

    /// The same track `scale` times larger, for the Settings preview, which
    /// shows the island bigger than it is. The companion is drawn with shapes,
    /// so it stays sharp at any size.
    func scaled(by scale: CGFloat) -> NotchMascotTrack {
        NotchMascotTrack(width: width * scale, height: height * scale, size: size * scale, rest: rest * scale,
                         hidden: hidden.map { ($0.lowerBound * scale)...($0.upperBound * scale) },
                         baseline: baseline * scale, ceiling: ceiling * scale, mirrored: mirrored,
                         scale: self.scale * scale, cell: cell * scale, headroom: headroom * scale, signSide: signSide,
                         other: other.map { ($0.rest * scale, $0.signSide) })
    }

    /// The same track with its resting place on the camera's left. Its sign
    /// shows on the left too, away from the camera, where the wing it came
    /// from kept room for it.
    var leftSide: NotchMascotTrack {
        guard mirrored else { return self }
        var left = self
        left.mirrored = false
        left.rest = other?.rest ?? mirror(rest)
        left.signSide = other?.signSide ?? (signSide == 0 ? 0 : -1)
        left.other = (rest, signSide)
        return left
    }

    /// Where it says hello across the strip: past the camera, as far from it
    /// as it rests, or toward a capsule's far end.
    var farSpot: CGFloat {
        if let other { return other.rest }
        guard let hidden else { return min(width - size * 0.8, rest + width * 0.22) }
        return mirror(rest) - (width - hidden.upperBound - hidden.lowerBound)
    }
}

/// The companion's walk, sampled densely enough for Core Animation to play
/// as given: where it is, how high a hop lifts it, how much a landing
/// squashes it and where it looks.
struct NotchMascotPath: Equatable {
    var keyTimes: [Double] = []
    var x: [CGFloat] = []
    var lift: [CGFloat] = []
    /// Positive squashes it flat, negative stretches it tall.
    var squash: [CGFloat] = []
    /// Where its eyes look across, in shares of its size.
    var gaze: [CGFloat] = []
    var duration: TimeInterval = 0
    /// When its greeting face shows, in seconds from the start.
    var greeting: ClosedRange<TimeInterval> = 0...0
}

enum NotchMascotMotion {
    static let lapDuration: TimeInterval = 3.6
    static let passDuration: TimeInterval = 3.4
    static let homeDuration: TimeInterval = 0.62
    /// A cameo lands where it would rest this long after it starts, and its
    /// reaction plays from there.
    static let cameoArrival: TimeInterval = 0.5
    /// It is back behind the camera as its exit ends, so the visit ends there.
    static let cameoExit: TimeInterval = 0.32
    static let farewellDuration: TimeInterval = 0.78
    static let crossDuration: TimeInterval = 1.24
    /// The closed island crossfades an activity arriving out of the companion
    /// at rest, and one leaving back into it, over this long.
    static let restCrossfade: TimeInterval = 0.2

    static func duration(of kind: NotchMascotVisit.Kind) -> TimeInterval {
        switch kind {
        case .lap: return lapDuration
        case .pass: return passDuration
        case .home, .arrive: return homeDuration
        case .cameo(let reaction, _): return cameoArrival + cameoHold(reaction) + cameoExit
        case .linger(let reaction, _): return cameoHold(reaction) + cameoExit
        case .countdown(let total): return total + countdownLinger + cameoExit
        case .retreat: return cameoExit
        case .farewell: return farewellDuration
        case .cross: return crossDuration
        }
    }

    /// How long before a countdown runs out the companion comes to watch it.
    static let countdownLead: TimeInterval = 5
    /// It stays past the end for a beat, under the notice that takes over.
    static let countdownLinger: TimeInterval = 0.1

    /// How long a cameo stays where it landed: its reaction and a beat after it.
    static func cameoHold(_ reaction: NotchMascotReaction) -> TimeInterval { reaction.length + 0.3 }

    /// When a reaction's visit gives back what it covered, from its start.
    /// Beside a camera it is behind the camera before it is halfway home, so
    /// the strip starts back as it sets off. In a capsule it walks out past
    /// the end, which it passes a little before its walk is over, so what it
    /// covered starts back a quarter of the way out and is mostly there as
    /// it goes. Later, the island stood empty for a few frames. Nil for a
    /// visit that comes out for no reaction.
    static func handBack(of kind: NotchMascotVisit.Kind, floats: Bool) -> TimeInterval? {
        guard let reaction = kind.reaction else { return nil }
        let arrival = kind.lingers ? 0 : cameoArrival
        return arrival + cameoHold(reaction) + (floats ? cameoExit / 4 : 0)
    }

    /// A stroll of `kind`. Resting right of the camera, it walks the left
    /// side's stroll seen in a mirror.
    static func path(for kind: NotchMascotVisit.Kind, on track: NotchMascotTrack) -> NotchMascotPath {
        // A countdown is watched from the camera's left, over the timer's
        // mark, whichever side it rests on: the reading is on the right.
        switch kind {
        case .countdown(let total): return countdown(on: track.leftSide, total: total)
        case .retreat: return retreat(on: track.leftSide)
        default: break
        }
        guard track.mirrored else {
            switch kind {
            case .lap: return lap(on: track)
            case .pass: return pass(on: track)
            case .home: return home(on: track)
            case .cameo(let reaction, _): return cameo(on: track, hold: cameoHold(reaction))
            case .linger(let reaction, _): return linger(on: track, hold: cameoHold(reaction))
            case .farewell: return farewell(on: track)
            case .cross: return cross(on: track)
            case .arrive: return arrive(on: track)
            case .countdown, .retreat: return NotchMascotPath()
            }
        }
        var left = track
        left.mirrored = false
        left.rest = track.mirror(track.rest)
        left.signSide = -track.signSide
        left.other = track.other.map { (track.mirror($0.rest), -$0.signSide) }
        var path = self.path(for: kind, on: left)
        path.x = path.x.map { track.mirror($0) }
        path.gaze = path.gaze.map { -$0 }
        return path
    }

    private enum Step {
        case stay(TimeInterval, bounces: Int = 0)
        case hop(to: CGFloat, TimeInterval, height: CGFloat)
        case walk(to: CGFloat, TimeInterval)
        case jump(to: CGFloat)
    }

    /// From its resting place behind the camera to the other side, a hello,
    /// out at the far end and back in at the near one to rest again.
    static func lap(on track: NotchMascotTrack) -> NotchMascotPath {
        let size = track.size
        let offstageRight = track.width + size
        let offstageLeft = -size
        var steps: [Step] = [.stay(0.18)]
        if let hidden = track.hidden {
            steps += [.hop(to: track.behindCamera(hidden, margin: 2), 0.34, height: track.hop(0.24)),
                      .walk(to: hidden.upperBound - size / 2 - 2 * track.scale, 0.50),
                      .hop(to: track.farSpot, 0.34, height: track.hop(0.24))]
        } else {
            steps += [.hop(to: track.farSpot, 0.60, height: track.hop(0.3)), .stay(0.58)]
        }
        steps += [.stay(0.94, bounces: 2),
                  .walk(to: offstageRight, 0.40),
                  .jump(to: offstageLeft),
                  .hop(to: track.rest, 0.52, height: track.hop(0.26))]
        var path = sample(steps, start: track.rest, track: track, duration: lapDuration)
        let greetStart: TimeInterval = track.hidden == nil ? 0.78 : 1.30
        path.greeting = greetStart...(greetStart + 1.0)
        return path
    }

    /// In at the near end, a hello on that side, behind the camera, out at the far end.
    static func pass(on track: NotchMascotTrack) -> NotchMascotPath {
        let size = track.size
        var steps: [Step] = [.stay(0.20), .hop(to: track.rest, 0.42, height: track.hop(0.26)), .stay(0.88, bounces: 2)]
        if let hidden = track.hidden {
            steps += [.hop(to: track.behindCamera(hidden, margin: 2), 0.34, height: track.hop(0.24)),
                      .walk(to: hidden.upperBound - size / 2 - 2 * track.scale, 0.50),
                      .hop(to: track.farSpot, 0.34, height: track.hop(0.24)),
                      .stay(0.22)]
        } else {
            steps += [.hop(to: track.farSpot, 0.60, height: track.hop(0.3)), .stay(0.80)]
        }
        steps += [.walk(to: track.width + size, 0.40)]
        var path = sample(steps, start: -size, track: track, duration: passDuration)
        path.greeting = 0.55...1.55
        return path
    }

    /// Back from the drop that rose into the island behind the camera: out
    /// from behind it with a little hop to its place, still wearing the face
    /// it left the bar with until it lands. A capsule has no camera, so it
    /// lands where it rests.
    static func home(on track: NotchMascotTrack) -> NotchMascotPath {
        guard let hidden = track.hidden else {
            var path = sample([.stay(0.08), .hop(to: track.rest, 0.36, height: track.hop(0.2))],
                              start: track.rest, track: track, duration: homeDuration)
            path.greeting = 0...0.4
            return path
        }
        var path = sample([.stay(0.06), .hop(to: track.rest, 0.42, height: track.hop(0.2))],
                          start: track.behindCamera(hidden, margin: 2), track: track, duration: homeDuration)
        path.greeting = 0...0.44
        return path
    }

    /// Out from behind the camera to where it would rest, `hold` there for
    /// its reaction, and back behind the camera. A capsule has no camera, so
    /// it comes in at the near end and leaves at the far one.
    static func cameo(on track: NotchMascotTrack, hold: TimeInterval) -> NotchMascotPath {
        let size = track.size
        let duration = cameoArrival + hold + cameoExit
        guard let hidden = track.hidden else {
            return sample([.stay(0.06), .hop(to: track.rest, cameoArrival - 0.06, height: track.hop(0.3)), .stay(hold),
                           .walk(to: track.width + size, cameoExit)],
                          start: -size, track: track, duration: duration)
        }
        // Just out of sight, so it shows the moment it moves and is gone as it lands.
        let behind = track.behindCamera(hidden, margin: 1)
        return sample([.stay(0.06), .hop(to: track.rest, cameoArrival - 0.06, height: track.hop(0.2)), .stay(hold),
                       .hop(to: behind, cameoExit, height: track.hop(0.16))],
                      start: behind, track: track, duration: duration)
    }

    /// Where it rests, `hold` for its reaction, and then behind the camera
    /// as a cameo leaves, or out at a capsule's far end.
    static func linger(on track: NotchMascotTrack, hold: TimeInterval) -> NotchMascotPath {
        let duration = hold + cameoExit
        guard let hidden = track.hidden else {
            return sample([.stay(hold), .walk(to: track.width + track.size, cameoExit)],
                          start: track.rest, track: track, duration: duration)
        }
        return sample([.stay(hold), .hop(to: track.behindCamera(hidden, margin: 1), cameoExit, height: track.hop(0.16))],
                      start: track.rest, track: track, duration: duration)
    }

    /// The last `total` seconds of a countdown: out from behind the camera
    /// over the timer's mark, eyes on the reading, a small hop with every
    /// second that goes, and back behind the camera just after it runs out.
    static func countdown(on track: NotchMascotTrack, total: TimeInterval) -> NotchMascotPath {
        let size = track.size
        let duration = total + countdownLinger + cameoExit
        guard let hidden = track.hidden else {
            return sample([.stay(duration)], start: -size, track: track, duration: duration)
        }
        let behind = track.behindCamera(hidden, margin: 1)
        var steps: [Step] = [.stay(0.06), .hop(to: track.rest, cameoArrival - 0.06, height: track.hop(0.2))]
        var time = cameoArrival
        // The reading changes on every whole second left; it hops just as it does.
        let ticks = stride(from: total.rounded(.up) - 1, through: 1, by: -1)
            .map { total - $0 }
            .filter { $0 - 0.15 > time + 0.1 }
        for tick in ticks {
            steps.append(.stay(tick - 0.15 - time))
            steps.append(.hop(to: track.rest, 0.3, height: track.hop(0.1)))
            time = tick + 0.15
        }
        steps.append(.stay(max(0, total + countdownLinger - time)))
        steps.append(.hop(to: behind, cameoExit, height: track.hop(0.16)))
        var path = sample(steps, start: behind, track: track, duration: duration)
        // Its eyes stay on the reading while it watches.
        path.gaze = zip(path.keyTimes, path.gaze).map { keyTime, gaze in
            let time = keyTime * duration
            return time >= cameoArrival && time <= total + countdownLinger ? 0.07 : gaze
        }
        return path
    }

    /// Switched on: as it comes back from the Command Bar's drop beside a
    /// camera. A capsule has no camera to come out from, and no drop rose
    /// into it, so it hops in at the near end instead of appearing in place.
    static func arrive(on track: NotchMascotTrack) -> NotchMascotPath {
        guard track.hidden == nil else { return home(on: track) }
        var path = sample([.stay(0.06), .hop(to: track.rest, 0.46, height: track.hop(0.3))],
                          start: -track.size, track: track, duration: homeDuration)
        path.greeting = 0...0.52
        return path
    }

    /// To this side of the camera from the other: from where it rested
    /// there, into the camera's far edge, across behind it, and out with a
    /// wink to its place on this side. A capsule has no sides, so it only
    /// hops where it rests.
    static func cross(on track: NotchMascotTrack) -> NotchMascotPath {
        guard let hidden = track.hidden else { return home(on: track) }
        let size = track.size
        var path = sample([.stay(0.06),
                           .hop(to: hidden.upperBound - size / 2 - 2 * track.scale, 0.34, height: track.hop(0.24)),
                           .walk(to: track.behindCamera(hidden, margin: 2), 0.38),
                           .hop(to: track.rest, 0.36, height: track.hop(0.24)), .stay(0.1)],
                          start: track.farSpot, track: track, duration: crossDuration)
        path.greeting = 0.72...crossDuration
        return path
    }

    /// Switched off: a glad little hop where it rests, then away behind the
    /// camera, out of sight before the wings fold. A capsule has no camera,
    /// so it walks out past the far end.
    static func farewell(on track: NotchMascotTrack) -> NotchMascotPath {
        let size = track.size
        guard let hidden = track.hidden else {
            var path = sample([.stay(0.06), .hop(to: track.rest, 0.3, height: track.hop(0.22)), .stay(0.02),
                               .walk(to: track.width + size, 0.4)],
                              start: track.rest, track: track, duration: farewellDuration)
            path.greeting = 0...0.44
            return path
        }
        var path = sample([.stay(0.06), .hop(to: track.rest, 0.3, height: track.hop(0.22)), .stay(0.08),
                           .hop(to: track.behindCamera(hidden, margin: 1), cameoExit, height: track.hop(0.16))],
                          start: track.rest, track: track, duration: farewellDuration)
        path.greeting = 0...0.48
        return path
    }

    /// Back behind the camera from where it watched a countdown.
    static func retreat(on track: NotchMascotTrack) -> NotchMascotPath {
        guard let hidden = track.hidden else {
            return sample([.stay(cameoExit)], start: -track.size, track: track, duration: cameoExit)
        }
        return sample([.hop(to: track.behindCamera(hidden, margin: 1), cameoExit, height: track.hop(0.16))],
                      start: track.rest, track: track, duration: cameoExit)
    }

    private static func sample(_ steps: [Step], start: CGFloat, track: NotchMascotTrack,
                               duration: TimeInterval) -> NotchMascotPath {
        let rate: Double = 60
        var path = NotchMascotPath()
        var time: TimeInterval = 0
        var position = start
        // A landing's squash eases out over the start of the next step.
        var landing: (squash: CGFloat, time: TimeInterval) = (0, 0)
        func add(_ x: CGFloat, lift: CGFloat, squash: CGFloat, gaze: CGFloat) {
            let recovery = landing.squash * CGFloat(max(0, 1 - (time - landing.time) / 0.14))
            path.keyTimes.append(min(1, time / duration))
            path.x.append(x)
            path.lift.append(lift)
            path.squash.append(squash != 0 ? squash : recovery)
            path.gaze.append(gaze)
        }
        add(position, lift: 0, squash: 0, gaze: 0)
        for step in steps {
            switch step {
            case .jump(let target):
                // Off stage at both ends, and in no time: two frames at the
                // same moment, so no frame ever draws it on the way across.
                position = target
                add(position, lift: 0, squash: 0, gaze: 0.05)
            case .stay(let length, let bounces):
                let frames = max(1, Int((length * rate).rounded()))
                for frame in 1...frames {
                    let share = CGFloat(frame) / CGFloat(frames)
                    time += length / Double(frames)
                    let wave = bounces > 0 ? abs(sin(share * .pi * CGFloat(bounces))) : 0
                    add(position, lift: wave * track.hop(0.16), squash: 0, gaze: 0)
                }
            case .hop(let target, let length, let height):
                let from = position
                let frames = max(2, Int((length * rate).rounded()))
                let direction: CGFloat = target >= from ? 1 : -1
                for frame in 1...frames {
                    let share = CGFloat(frame) / CGFloat(frames)
                    time += length / Double(frames)
                    // Eased along the ground, a parabola above it.
                    let eased = share * share * (3 - 2 * share)
                    let squash: CGFloat = share < 0.2 ? -0.12 * (1 - share / 0.2) : share > 0.88 ? 0.14 * (share - 0.88) / 0.12 : 0
                    add(from + (target - from) * eased, lift: height * 4 * share * (1 - share),
                        squash: squash, gaze: 0.05 * direction)
                }
                position = target
                landing = (0.14, time)
            case .walk(let target, let length):
                let from = position
                let frames = max(2, Int((length * rate).rounded()))
                let direction: CGFloat = target >= from ? 1 : -1
                for frame in 1...frames {
                    let share = CGFloat(frame) / CGFloat(frames)
                    time += length / Double(frames)
                    // Little steps: a small bob on each.
                    let bob = abs(sin(share * .pi * 3)) * track.hop(0.06)
                    add(from + (target - from) * share, lift: bob, squash: 0, gaze: 0.05 * direction)
                }
                position = target
            }
        }
        // The last step lands, and it stays for whatever time is left.
        if time < duration {
            time = duration
            add(position, lift: 0, squash: 0, gaze: 0)
        } else if let last = path.keyTimes.indices.last {
            path.keyTimes[last] = 1
        }
        path.duration = duration
        return path
    }
}

enum NotchMascotSupport {
    /// Turned on in Settings, the companion says hello almost at once.
    static let welcomeDelay: TimeInterval = 1.5
    /// Music starting brings it out to bob along at most this often, so
    /// pressing play again and again does not keep calling it out.
    static let grooveInterval: TimeInterval = 600
    /// It waits this long after the music starts, until the song's strip has
    /// settled, before it comes out over it.
    static let grooveDelay: TimeInterval = 1.2
    /// An AI agent getting to work where it rests has it hand the island over
    /// with a ready face at most this often, since agents start many turns.
    static let agentStartInterval: TimeInterval = 600

    /// Hiding when idle, it goes into the island this long after it last did
    /// anything, before it would doze off where it rests, even late at night.
    static let hideDelay: TimeInterval = 30
    /// Busy just then, or under the pointer, it tries again this much later.
    static let hideRetry: TimeInterval = 3
    /// How it goes into the island to hide: a yawn where it rests, then in
    /// behind the camera, or out at a capsule's far end.
    static let hideAway = NotchMascotVisit.Kind.linger(.yawn, sign: NotchMascotReaction.yawn.sign)

    /// How it takes a countdown running out: startled by a plain timer's
    /// ring, glad at the end of a focus session, and ready to go again when
    /// a break is over.
    static func timerReaction(finishing phase: NotchTimerPhase) -> NotchMascotReaction {
        switch phase {
        case .focus: return .celebrate
        case .shortBreak, .longBreak: return .ready
        case .timer, .stopwatch: return .surprised
        }
    }

    /// How it takes the Mac's power changing: glad when the charger goes in,
    /// cheering once the battery is full, and tired when it runs low.
    static func powerReaction(pluggedIn: Bool, charged: Bool, low: Bool) -> NotchMascotReaction? {
        pluggedIn ? .love : charged ? .celebrate : low ? .yawn : nil
    }

    /// Whether the event the island counted down to, as `before`, began as
    /// the countdown became `after` at `now`: it perks up then. Only just
    /// begun, so a Mac that slept through the start, or an event moved or
    /// removed before it, is no news.
    static func eventBegan(from before: NotchCalendarCountdown?, to after: NotchCalendarCountdown?,
                           at now: Date) -> Bool {
        guard let before, !before.ongoing else { return false }
        let since = now.timeIntervalSince(before.event.start)
        // Its refresh may come a second early.
        guard since >= -2, since < 60 else { return false }
        guard let after else { return true }
        return after.event.id != before.event.id || after.ongoing
    }
    static let greetings: [NotchMascotMood] = [.happy, .wink, .love]

    /// A blink comes this long after the previous one, twice as long in Low
    /// Power Mode, where it blinks less.
    static func blinkInterval(lowPower: Bool) -> ClosedRange<TimeInterval> {
        lowPower ? 5.2...12.8 : 2.6...6.4
    }

    /// The share of blinks at rest its eyes wander to one side before:
    /// about once in twenty seconds, enough to look about without fidgeting.
    static let glanceChance = 0.25

    /// After this many blinks at rest its eyes grow heavy: about three minutes
    /// by day, under a minute late at night.
    static func blinksBeforeSleep(hour: Int) -> Int {
        hour >= 22 || hour < 6 ? 12 : 36
    }

    /// Installed on the Features page, switched on, and in an island that is on.
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        AppFeature.notchMascot.isAvailable(in: defaults) && NotchSupport.isEnabled(in: defaults)
            && defaults.bool(forKey: DefaultsKey.notchMascotEnabled)
    }

    static func visits(in defaults: UserDefaults = .standard) -> Bool {
        isEnabled(in: defaults) && defaults.bool(forKey: DefaultsKey.notchMascotVisits)
    }

    /// Whether it comes out to react to what the island sees, and watches a
    /// countdown run out.
    static func reacts(in defaults: UserDefaults = .standard) -> Bool {
        isEnabled(in: defaults) && defaults.bool(forKey: DefaultsKey.notchMascotReactions)
    }

    /// Whether it hides in the island once nothing has happened for a
    /// while, and comes out only to visit or to react.
    static func hidesWhenIdle(in defaults: UserDefaults = .standard) -> Bool {
        isEnabled(in: defaults) && defaults.bool(forKey: DefaultsKey.notchMascotHidesWhenIdle)
    }

    static func visitFrequency(in defaults: UserDefaults = .standard) -> NotchMascotVisitFrequency {
        NotchMascotVisitFrequency(rawValue: defaults.string(forKey: DefaultsKey.notchMascotVisitFrequency) ?? "") ?? .normal
    }

    static func side(in defaults: UserDefaults = .standard) -> NotchMascotSide {
        NotchMascotSide(rawValue: defaults.string(forKey: DefaultsKey.notchMascotSide) ?? "") ?? .left
    }

    static func look(in defaults: UserDefaults = .standard) -> NotchMascotLook {
        NotchMascotLook(
            texture: NotchMascotTexture(rawValue: defaults.string(forKey: DefaultsKey.notchMascotTexture) ?? "")
                ?? NotchMascotLook.standard.texture,
            palette: NotchMascotPalette(rawValue: defaults.string(forKey: DefaultsKey.notchMascotPalette) ?? "")
                ?? NotchMascotLook.standard.palette,
            item: NotchMascotItem(rawValue: defaults.string(forKey: DefaultsKey.notchMascotItem) ?? "")
                ?? NotchMascotLook.standard.item,
            santa: FestiveOutfits.on)
    }

    /// The closest new look to one picked before the companion was Openbar's:
    /// its shapes become what it is made of, the robot wears the helmet, and
    /// its colors keep their names. Nil for nothing picked, or nothing known.
    static func migratedLook(style: String?, shape: String?) -> (texture: NotchMascotTexture, item: NotchMascotItem)? {
        if style == "robot" { return (.clay, .helmet) }
        switch shape {
        case "ball": return (.plush, .none)
        case "egg": return (.gummy, .none)
        case "squircle": return (.clay, .none)
        case "pill": return (.knit, .none)
        default: return style == "minimal" ? (.plush, .none) : nil
        }
    }

    /// How the Command Bar comes out of the island, or nil when it opens in
    /// its own window as it always has.
    static func commandBarStyle(in defaults: UserDefaults = .standard) -> NotchCommandBarStyle? {
        guard isEnabled(in: defaults), AppFeature.commandBar.isAvailable(in: defaults),
              defaults.bool(forKey: DefaultsKey.notchCommandBar) else { return nil }
        return NotchCommandBarStyle(rawValue: defaults.string(forKey: DefaultsKey.notchCommandBarStyle) ?? "") ?? .droplet
    }

    /// What the bar's face shows for what is typed. Results get a hop of
    /// their own on arrival, and afterward the eyes simply stay open on them.
    static func commandBarMood(query: String, hasResults: Bool, searching: Bool) -> NotchMascotMood {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .idle }
        if searching { return .thinking }
        return hasResults ? .idle : .confused
    }

    /// Whether the face's change is worth a little celebration: results
    /// turning up after a wait, or after nothing matched. The first letters
    /// typed find something every time, so that is no news.
    static func celebrates(from old: NotchMascotMood, to new: NotchMascotMood, query: String,
                           hasResults: Bool) -> Bool {
        (old == .thinking || old == .confused) && new == .idle && hasResults
            && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Where its eyes go while something is typed: along the text beside
    /// it, a little further as the text grows. Nil when the field is empty.
    static func readingGaze(for query: String) -> CGPoint? {
        guard !query.isEmpty else { return nil }
        return CGPoint(x: 0.07 + 0.04 * min(1, CGFloat(query.count) / 28), y: 0.01)
    }

    /// Where its eyes go for a pointer at `pointer`, with its center at
    /// `center`: toward it, more the farther it is, within its face.
    static func pointerGaze(from center: CGPoint, to pointer: CGPoint, size: CGFloat) -> CGPoint {
        guard size > 0 else { return .zero }
        let dx = (pointer.x - center.x) / (size * 3), dy = (pointer.y - center.y) / (size * 2)
        return CGPoint(x: max(-1, min(1, dx)) * 0.08, y: max(-1, min(1, dy)) * 0.05)
    }

    /// Visits come every few minutes, never on a fixed beat.
    static func nextVisitDelay(_ frequency: NotchMascotVisitFrequency = visitFrequency(),
                               random: Double = Double.random(in: 0...1)) -> TimeInterval {
        let range = frequency.delay
        return range.lowerBound + (range.upperBound - range.lowerBound) * min(1, max(0, random))
    }

    static func greeting(random: Double = Double.random(in: 0..<1)) -> NotchMascotMood {
        greetings[min(greetings.count - 1, max(0, Int(random * Double(greetings.count))))]
    }

    /// Where it stands in a closed strip, or nil where it does not fit: in a
    /// wing, its figure in the middle of the flat black between the ear and
    /// rounded corner and the camera; in a capsule, in the middle. As large
    /// as the strip lets it stand, at whole device pixels a cell where it
    /// can, and clear of every edge whatever it does (NotchMascotPixel).
    /// Without an outline the strip's ends count as square.
    static func fitTrack(stripWidth: CGFloat, stripHeight: CGFloat, wing: CGFloat, cameraWidth: CGFloat,
                         floats: Bool, bodyHeight: CGFloat, side: NotchMascotSide = .left,
                         outline: NotchMascotHangingOutline? = nil, capsule: NotchMascotCapsuleOutline? = nil,
                         cameraOverhang: CGFloat = 0, scale: CGFloat = 2, signs: Bool = true) -> NotchMascotTrack? {
        if floats {
            let gap = max(0, (stripHeight - bodyHeight) / 2)
            let body = capsule ?? NotchMascotCapsuleOutline(
                body: CGRect(x: 0, y: gap, width: stripWidth, height: bodyHeight), radius: 0)
            let band = NotchMascotPixel.capsuleBand(body), room = NotchMascotPixel.capsuleRoom(body)
            guard let place = NotchMascotPixel.place(band: band, room: room, scale: scale, signSide: 1,
                                                     center: stripWidth / 2, signs: signs) else { return nil }
            // Where it says hello on a stroll, toward the far end, as far as
            // its rounded end leaves it room.
            let far = NotchMascotPixel.place(band: band, room: room, scale: scale, signSide: 1,
                                             center: stripWidth * 0.72, signs: false, tallest: place.cell
                                                 * CGFloat(NotchMascotPixel.figureRows))
            return NotchMascotTrack(width: stripWidth, height: stripHeight, size: place.size, rest: place.x,
                                    hidden: nil, baseline: place.y, ceiling: body.body.minY, cell: place.cell,
                                    headroom: place.headroom, signSide: place.signSide,
                                    other: far.map { ($0.x, 0) })
        }
        let shape = outline ?? NotchMascotHangingOutline(width: stripWidth, height: stripHeight, shoulder: 0, rise: 0,
                                                         bottom: 0)
        let band = NotchMascotPixel.hangingBand(height: stripHeight)
        func place(_ side: NotchMascotSide, tallest: CGFloat = NotchMascotPixel.maxFigureHeight) -> NotchMascotPlace? {
            NotchMascotPixel.place(band: band, room: NotchMascotPixel.wingRoom(shape, camera: cameraWidth, side: side,
                                                                               overhang: cameraOverhang),
                                   scale: scale, signSide: side == .right ? 1 : -1, signs: signs, tallest: tallest)
        }
        guard let here = place(side) else { return nil }
        // The other wing is the same size, so it stands there at the same size.
        let there = place(side == .left ? .right : .left, tallest: here.cell * CGFloat(NotchMascotPixel.figureRows))
            .flatMap { $0.cell == here.cell ? $0 : nil }
        return NotchMascotTrack(width: stripWidth, height: stripHeight, size: here.size, rest: here.x,
                                hidden: wing...(wing + cameraWidth), baseline: here.y, mirrored: side == .right,
                                cell: here.cell, headroom: here.headroom, signSide: here.signSide,
                                other: there.map { ($0.x, $0.signSide) })
    }

    /// `fitTrack`, or where nothing fits, its smallest self in the middle
    /// of its place, with no sign and no hops.
    static func track(stripWidth: CGFloat, stripHeight: CGFloat, wing: CGFloat, cameraWidth: CGFloat,
                      floats: Bool, bodyHeight: CGFloat, side: NotchMascotSide = .left,
                      outline: NotchMascotHangingOutline? = nil, capsule: NotchMascotCapsuleOutline? = nil,
                      cameraOverhang: CGFloat = 0, scale: CGFloat = 2) -> NotchMascotTrack {
        if let fitted = fitTrack(stripWidth: stripWidth, stripHeight: stripHeight, wing: wing,
                                 cameraWidth: cameraWidth, floats: floats, bodyHeight: bodyHeight, side: side,
                                 outline: outline, capsule: capsule, cameraOverhang: cameraOverhang, scale: scale) {
            return fitted
        }
        let cell = max(0.25, min(bodyHeight, stripHeight) / 2 / CGFloat(NotchMascotPixel.figureRows))
        let mirrored = !floats && side == .right
        let rest = floats ? stripWidth / 2 : mirrored ? wing + cameraWidth + (stripWidth - wing - cameraWidth) / 2 : wing / 2
        return NotchMascotTrack(width: stripWidth, height: stripHeight, size: cell * 18, rest: rest,
                                hidden: floats ? nil : wing...(wing + cameraWidth), baseline: stripHeight / 2,
                                ceiling: floats ? max(0, (stripHeight - bodyHeight) / 2) : 0, mirrored: mirrored,
                                cell: cell)
    }

    /// Where it walks in the closed island at rest: beside the camera in the
    /// wings it opens, or through a capsule `capsuleWidth` wide.
    static func restingTrack(on geometry: NotchGeometry, capsuleWidth: CGFloat? = nil,
                             side: NotchMascotSide = .left) -> NotchMascotTrack {
        if geometry.floats {
            let width = capsuleWidth ?? geometry.restingSize(showsContent: false).width
            return track(stripWidth: width, stripHeight: geometry.stripHeight, wing: 0, cameraWidth: 0, floats: true,
                         bodyHeight: geometry.stripBodyHeight, capsule: geometry.mascotCapsule(width: width),
                         scale: geometry.scale)
        }
        let wing = geometry.restingWingWidth
        let width = geometry.cameraWidth + wing * 2
        return track(stripWidth: width, stripHeight: geometry.stripHeight, wing: wing,
                     cameraWidth: geometry.cameraWidth, floats: false, bodyHeight: geometry.stripBodyHeight, side: side,
                     outline: geometry.mascotOutline(width: width), cameraOverhang: geometry.cameraOverhang,
                     scale: geometry.scale)
    }

    /// The narrowest a wing at rest may be, for a battery's charge or a cover.
    static let minimumRestingWing: CGFloat = 44

    /// The wing the closed island opens beside the camera for the companion
    /// to stand at full size with its sign, on either side, clear of the
    /// ear, the rounded corner and the camera. Asked whenever the island
    /// lays out, so each shape is worked out once.
    static func restingWing(for geometry: NotchGeometry) -> CGFloat {
        let key = RestingWingKey(height: geometry.stripHeight, camera: geometry.cameraWidth, scale: geometry.scale,
                                 overhang: geometry.cameraOverhang, fit: geometry.shapeFit)
        restingWingLock.lock()
        let known = restingWings[key]
        restingWingLock.unlock()
        if let known { return known }
        let band = NotchMascotPixel.hangingBand(height: geometry.stripHeight)
        let full = NotchMascotPixel.tallestCell(in: band, scale: geometry.scale)
        func fits(_ wing: CGFloat) -> Bool {
            let outline = geometry.mascotOutline(width: geometry.cameraWidth + wing * 2)
            return NotchMascotSide.allCases.allSatisfy { side in
                guard let place = NotchMascotPixel.place(
                    band: band, room: NotchMascotPixel.wingRoom(outline, camera: geometry.cameraWidth, side: side,
                                                                overhang: geometry.cameraOverhang),
                    scale: geometry.scale, signSide: side == .right ? 1 : -1) else { return false }
                return place.signSide != 0 && place.cell >= full - 1e-9
            }
        }
        var wing = minimumRestingWing
        // A shape so odd nothing fits by then keeps the widest wing tried.
        while wing < 160, !fits(wing) { wing += 1 }
        restingWingLock.lock()
        if restingWings.count > 64 { restingWings.removeAll() }
        restingWings[key] = wing
        restingWingLock.unlock()
        return wing
    }

    private struct RestingWingKey: Hashable {
        let height: CGFloat
        let camera: CGFloat
        let scale: CGFloat
        let overhang: CGFloat
        let roundness: CGFloat
        let shoulderWidth: CGFloat
        let shoulderHeight: CGFloat

        init(height: CGFloat, camera: CGFloat, scale: CGFloat, overhang: CGFloat, fit: NotchShapeFit) {
            self.height = height
            self.camera = camera
            self.scale = scale
            self.overhang = overhang
            roundness = fit.roundness
            shoulderWidth = fit.shoulderWidth
            shoulderHeight = fit.shoulderHeight
        }
    }

    private static let restingWingLock = NSLock()
    nonisolated(unsafe) private static var restingWings: [RestingWingKey: CGFloat] = [:]

    /// Room a wing keeps beyond the companion for it to come out in, so it
    /// stays clear of the strip's rounded end: narrower than this, no
    /// companion is worked out for it at all.
    static let wingRoom: CGFloat = 10

    /// Its square in a notice, in place of the notice's symbol, at most.
    static let noticeSize: CGFloat = 18

    /// Its square in a slot `slot` points tall, on a display of `scale`
    /// pixels a point: as large as whole pixels a cell allow, a little
    /// smaller than the slot if need be.
    static func faceSize(slot: CGFloat, scale: CGFloat) -> CGFloat {
        NotchMascotPixel.crispCell(max(0, slot) / 18, scale: scale) * 18
    }

    /// The companion on its own in a notice's mark: its square, how far
    /// below the middle of what holds it its square's middle goes, and the
    /// room left over its figure for hops.
    struct Face: Equatable {
        let size: CGFloat
        let offset: CGFloat
        let headroom: CGFloat
    }

    /// It stands in `band` (the rows the outline leaves it, top and bottom,
    /// from the top of what holds it, `height` tall), at most a `slot`
    /// square, its figure in the band's middle.
    static func face(slot: CGFloat, band: (top: CGFloat, bottom: CGFloat), height: CGFloat, scale: CGFloat) -> Face {
        // Nothing beside it to keep from: as wide a room as there is.
        let tallest = faceSize(slot: slot, scale: scale) / 18 * CGFloat(NotchMascotPixel.figureRows)
        guard let place = NotchMascotPixel.place(band: band, room: { _, _ in (-1e6, 1e6) }, scale: scale, signSide: 1,
                                                 center: 0, signs: false, tallest: max(0, tallest)) else {
            return Face(size: 0, offset: 0, headroom: 0)
        }
        return Face(size: place.size, offset: place.y - height / 2, headroom: place.headroom)
    }

    /// In a notice in the closed island hanging from the top, `stripHeight`
    /// tall: its figure stands in the rows the strip leaves it, as where it
    /// rests, so it steps in and out of the notice without a jump.
    static func noticeFace(stripHeight: CGFloat, scale: CGFloat) -> Face {
        face(slot: noticeSize, band: NotchMascotPixel.hangingBand(height: stripHeight), height: stripHeight, scale: scale)
    }

    /// In a closed capsule's notice, at most a `slot` square, clear of the
    /// capsule's top and bottom.
    static func capsuleNoticeFace(slot: CGFloat, geometry: NotchGeometry) -> Face {
        let gap = (geometry.stripHeight - geometry.stripBodyHeight) / 2
        let band = (gap + NotchMascotPixel.outlineClear, geometry.stripHeight - gap - NotchMascotPixel.outlineClear)
        return face(slot: slot, band: band, height: geometry.stripHeight, scale: geometry.scale)
    }

    /// Where it comes out over an activity's closed strip of `size`, drawn
    /// with `strip`: through a capsule, or in the wing on its side of the
    /// camera. Nil when that wing has no room for it, as when the menus
    /// leave none and the activity hangs below the camera instead; a wing
    /// with room for it but not its sign has it react without one.
    static func track(overActivity strip: NotchGeometry, size: CGSize,
                      side: NotchMascotSide = .left) -> NotchMascotTrack? {
        if strip.floats {
            return fitTrack(stripWidth: size.width, stripHeight: strip.stripHeight, wing: 0, cameraWidth: 0,
                            floats: true, bodyHeight: strip.stripBodyHeight,
                            capsule: strip.mascotCapsule(width: size.width), scale: strip.scale)
        }
        guard !strip.compactActivityUsesFooter else { return nil }
        let wing = strip.compactActivityWingWidth
        guard wing >= wingRoom else { return nil }
        let width = strip.compactActivitySize.width
        return fitTrack(stripWidth: width, stripHeight: strip.stripHeight, wing: wing,
                        cameraWidth: strip.compactActivityCameraGap, floats: false, bodyHeight: strip.stripBodyHeight,
                        side: side, outline: strip.mascotOutline(width: width), cameraOverhang: strip.cameraOverhang,
                        scale: strip.scale)
    }
}

extension NotchGeometry {
    /// The closed island's outline hanging from the top, `width` wide at a
    /// strip's height, as the companion sees it: the ears and the rounded
    /// bottom corners `NotchShape` draws.
    func mascotOutline(width: CGFloat) -> NotchMascotHangingOutline {
        let height = stripHeight
        let shoulder = shapeFit.shoulder(height: height, width: width)
        let radius = min(shapeFit.radius(height: height), height / 2, max(0, (width - shoulder * 2) / 2))
        return NotchMascotHangingOutline(width: width, height: height, shoulder: shoulder,
                                         rise: shapeFit.rise(height: height), bottom: radius)
    }

    /// A closed capsule's body `width` wide, as `NotchLayout.capsulePath` draws it.
    func mascotCapsule(width: CGFloat) -> NotchMascotCapsuleOutline? {
        guard let floatingGap else { return nil }
        let body = NotchLayout.capsuleBody(in: CGRect(x: 0, y: 0, width: width, height: stripHeight), gap: floatingGap)
        let radius = min(NotchLayout.capsuleRadius(height: body.height) * shapeFit.roundness, body.height / 2,
                         body.width / 2)
        return NotchMascotCapsuleOutline(body: body, radius: max(0, radius))
    }
}
