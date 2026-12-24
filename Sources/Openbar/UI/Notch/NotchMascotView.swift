// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore
import SwiftUI

extension Notification.Name {
    /// A file is being dragged toward the island while it shows where to drop it.
    static let notchMascotDragMoved = Notification.Name("NotchMascotDragMoved")
    /// An activity takes the place of the companion resting in the closed island.
    static let notchMascotRestYields = Notification.Name("NotchMascotRestYields")
}

/// A one-off motion the companion plays over its face.
enum NotchMascotCue: Equatable {
    /// Results turned up: a hop with smiling eyes.
    case celebrate
    /// The eyes dart about, searching.
    case glance
    /// Something was typed: the eyes go to it for a moment, in shares of
    /// its size, then come back. Nil looks ahead again at once.
    case look(CGPoint?)
}

/// The pixel art at one size on one display. Every picture is drawn at the
/// display's own pixels, each cell's edges on whole pixels, so Core
/// Animation shows it as it is and every cell stays sharp. A cell smaller
/// than a pixel is drawn a pixel a cell and smoothed down instead, so none
/// is ever dropped.
struct NotchMascotPixelArt: Equatable {
    /// Points a cell takes.
    let cell: CGFloat
    /// Pixels a point takes on the display it shows on.
    let scale: CGFloat

    /// Whether its cells are a pixel or more, drawn with hard edges.
    var sharp: Bool { NotchMascotPixel.sharpCell(cell, scale: scale) }

    /// Where the edge before column or row `index` falls, in points from the
    /// corner of what it draws: on a whole pixel when its cells are sharp,
    /// as nearest-neighbour scaling would put it.
    func edge(_ index: Int) -> CGFloat {
        let device = CGFloat(index) * cell * scale
        return (sharp ? device.rounded() : device) / max(1, scale)
    }

    /// `cells` whole cells, in points, on whole pixels.
    func offset(cells: CGFloat) -> CGFloat {
        let device = cells * cell * scale
        return (sharp ? device.rounded() : device) / max(1, scale)
    }

    /// `points`, to the nearest whole cell: its eyes move a cell at a time.
    func wholeCells(_ points: CGFloat) -> CGFloat {
        cell > 0 ? offset(cells: (points / cell).rounded()) : 0
    }

    /// The frame of a picture `columns` by `rows` cells whose corner is the
    /// grid's cell (`x`, `y`), in points from the grid's corner.
    func frame(x: Int, y: Int, columns: Int, rows: Int) -> CGRect {
        CGRect(x: edge(x), y: edge(y), width: edge(x + columns) - edge(x), height: edge(y + rows) - edge(y))
    }

    /// `cells` as a picture `columns` by `rows` cells, from its own corner,
    /// which is the grid's cell (`x`, `y`): its cells' edges fall on the
    /// same pixels as the grid's do there, so it matches its `frame`.
    func image(_ cells: [NotchMascotCell], columns: Int, rows: Int, x: Int = 0, y: Int = 0) -> CGImage? {
        let sharp = self.sharp
        let width = sharp ? Int(((edge(x + columns) - edge(x)) * scale).rounded()) : columns
        let height = sharp ? Int(((edge(y + rows) - edge(y)) * scale).rounded()) : rows
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setShouldAntialias(false)
        context.interpolationQuality = .none
        func device(_ index: Int, from origin: Int) -> CGFloat {
            sharp ? ((edge(origin + index) - edge(origin)) * scale).rounded() : CGFloat(index)
        }
        for cell in cells {
            let left = device(cell.x, from: x), right = device(cell.x + 1, from: x)
            let top = device(cell.y, from: y), bottom = device(cell.y + 1, from: y)
            context.setFillColor(NotchMascotColor(hex: cell.color).cgColor)
            // Core Graphics counts rows from the bottom.
            context.fill(CGRect(x: left, y: CGFloat(height) - bottom, width: right - left, height: bottom - top))
        }
        return context.makeImage()
    }

    /// Grid cells as one outline, each cell's edges on whole pixels, in
    /// points from the grid's corner.
    func path(_ cells: [(x: Int, y: Int)]) -> CGPath {
        let path = CGMutablePath()
        for cell in cells {
            path.addRect(CGRect(x: edge(cell.x), y: edge(cell.y), width: edge(cell.x + 1) - edge(cell.x),
                                height: edge(cell.y + 1) - edge(cell.y)))
        }
        return path
    }
}

/// The companion: a pixel-art figure in the Openbar mask (NotchMascotPixel),
/// one picture a pose drawn at the display's pixels, its eyes drawn apart
/// so they blink and change shape, and a sign beside its head for what it
/// reacts to. It stays upright and faces you: poses swap, eyes swap and
/// move a whole cell at a time, nothing tilts or turns.
///
/// Every motion is a Core Animation animation: the app says where it goes
/// once and the render server draws the way there, with no timer or redraw
/// in the app. Even the blinks chain through Core Animation, each one
/// starting from the end of the last. `root` is its square, 18 cells of its
/// grid, and its parent must lay out from the top, as a flipped view does.
/// The grid's corner sits three whole cells up and left of the square, so
/// with that corner on a pixel every cell is.
final class NotchMascotRig: NSObject {
    let root = CALayer()
    private(set) var look = NotchMascotLook.standard
    private(set) var size: CGFloat = 0
    private(set) var mood = NotchMascotMood.idle
    /// Whether it blinks now and then and, after a long rest, grows sleepy.
    private(set) var idles = false
    var reduceMotion = false
    /// Room over its figure for hops and stretches before it would come near
    /// the island's top: what its place leaves, infinity where nothing is above it.
    var headroom: CGFloat = .infinity
    /// Which side of its head a sign shows on: away from the camera.
    var signSide = 1
    /// Only where its place has room beside it: not in a notice's symbol slot.
    var showsSigns = false

    private let hopper = CALayer()
    private let squasher = CALayer()
    /// Sways it from side to side, a cell at a time.
    private let tilter = CALayer()
    /// The figure in the pose it takes.
    private let figure = CALayer()
    /// Where the eyes are drawn to beyond the face it keeps: the text being
    /// typed, or the pointer over the island.
    private let attention = CALayer()
    /// The look its face keeps.
    private let face = CALayer()
    private let leftEye = CAShapeLayer()
    private let rightEye = CAShapeLayer()
    private let leftGlint = CAShapeLayer()
    private let rightGlint = CAShapeLayer()
    /// A sign beside its head for what it reacts to.
    private let sign = CALayer()
    /// The z's drifting up beside its head while it sleeps.
    private let zees = CALayer()
    private var art = NotchMascotPixelArt(cell: 0, scale: 2)
    private var poses: [NotchMascotPose: CGImage] = [:]
    /// Each sign's picture for where it shows, drawn when first shown there.
    private var signs: [String: CGImage] = [:]
    /// Where the eyes look beyond the face it keeps, held until told otherwise.
    private var blinks = 0
    /// It grew sleepy on its own after a long rest, rather than being shown
    /// so, and anything that happens wakes it.
    private var dozed = false
    /// Its z's drift up for as long as it sleeps, as switched off in Settings.
    private var snoring = false
    /// When its eyes last went after something: a pointer, a drag or typing.
    private var attended: CFTimeInterval = -.infinity
    /// When the visit it plays is over, on the media clock.
    private var visitEnds: CFTimeInterval = 0
    private var blinkRelay: NotchMascotAnimationRelay?
    /// Blinks wait until a visit has gone by.
    private var blinksResume: CFTimeInterval = 0
    private var configured = false

    override init() {
        super.init()
        root.addSublayer(hopper)
        hopper.addSublayer(squasher)
        hopper.addSublayer(sign)
        hopper.addSublayer(zees)
        squasher.addSublayer(tilter)
        tilter.addSublayer(figure)
        tilter.addSublayer(attention)
        attention.addSublayer(face)
        for layer in [leftEye, rightEye, leftGlint, rightGlint] { face.addSublayer(layer) }
        for layer in [root, hopper, squasher, tilter, figure, attention, face, leftEye, rightEye, leftGlint, rightGlint,
                      sign, zees] {
            layer.actions = Self.noActions
        }
        for layer in [figure, sign, zees] { layer.contentsGravity = .resize }
        sign.opacity = 0
        zees.opacity = 0
        leftEye.fillColor = NotchMascotColor(hex: NotchMascotPixel.eyeColor).cgColor
        rightEye.fillColor = leftEye.fillColor
        leftGlint.fillColor = NotchMascotColor(hex: NotchMascotPixel.glintColor).cgColor
        rightGlint.fillColor = leftGlint.fillColor
    }

    /// The least a sign shows for, in seconds, so it can be read.
    private static let signLeast: TimeInterval = 1.4

    private static let noActions: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "transform": NSNull(), "path": NSNull(),
        "opacity": NSNull(), "hidden": NSNull(), "contents": NSNull(), "colors": NSNull(),
        "fillColor": NSNull(), "frame": NSNull(), "sublayers": NSNull(), "shadowColor": NSNull(),
        "shadowOpacity": NSNull(),
    ]

    private var cell: CGFloat { art.cell }

    /// How far up and left of its square its grid's corner sits: three whole
    /// cells, on whole pixels.
    var gridInset: CGFloat { art.edge(NotchMascotPixel.frameCells) }

    // MARK: Look

    /// Draws the companion with its square `size` points, 18 of its cells,
    /// on a display of `scale` pixels a point. Nothing moves. `look` is kept
    /// for older preferences: only Santa's hat changes the figure.
    func configure(look: NotchMascotLook, size: CGFloat, contentsScale scale: CGFloat) {
        guard !configured || size != self.size || scale != root.contentsScale || look.santa != self.look.santa else {
            self.look = look
            return
        }
        configured = true
        self.look = look
        self.size = size
        art = NotchMascotPixelArt(cell: size / 18, scale: scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let box = CGRect(x: 0, y: 0, width: size, height: size)
        root.bounds = box
        root.contentsScale = scale
        for layer in [hopper, squasher, tilter, attention, face] {
            layer.frame = box
            layer.contentsScale = scale
        }
        // The grid, whose corner is three whole cells up and left of the square.
        let corner = art.edge(NotchMascotPixel.frameCells)
        let grid = NotchMascotPixel.grid
        let gridFrame = art.frame(x: 0, y: 0, columns: grid, rows: grid).offsetBy(dx: -corner, dy: -corner)
        figure.frame = gridFrame
        for layer in [leftEye, rightEye, leftGlint, rightGlint] {
            layer.frame = gridFrame
            layer.contentsScale = scale
        }
        let filter: CALayerContentsFilter = art.sharp ? .nearest : .linear
        for layer in [figure, sign, zees] {
            layer.contentsScale = scale
            layer.magnificationFilter = filter
            layer.minificationFilter = art.sharp ? .nearest : .trilinear
        }
        poses = Dictionary(uniqueKeysWithValues: NotchMascotPose.allCases.compactMap { pose in
            art.image(NotchMascotPixel.figureCells(pose, santa: look.santa), columns: grid, rows: grid).map { (pose, $0) }
        })
        signs = [:]
        figure.contents = poses[.rest]
        apply(mood.expression)
        // A blink or a doze on its way was drawn at the old size.
        stopBlinking()
        syncBlinking()
        if snoring || dozed { snore() }
    }

    // MARK: Faces

    func setMood(_ mood: NotchMascotMood, animated: Bool) {
        guard mood != self.mood else { return }
        let previous = self.mood
        self.mood = mood
        if dozed, !snoring { stopSnoring() }
        dozed = false
        if mood != .sleepy { blinks = 0 }
        // A blink on its way was drawn for the old eyes.
        stopBlinking()
        apply(mood.expression)
        guard animated, !reduceMotion, size > 0 else { syncBlinking(); return }
        switch mood {
        case .surprised: pop()
        case .confused: wobble()
        case .love: heartbeat()
        case .idle where previous == .sleepy: pop()
        default: break
        }
        syncBlinking()
    }

    private func eyePath(_ eye: NotchMascotEye, right: Bool) -> CGPath {
        art.path(NotchMascotPixel.eyeCells(eye, right: right))
    }

    private func glintPath(_ eye: NotchMascotEye, right: Bool) -> CGPath {
        art.path(NotchMascotPixel.glintCells(eye, right: right))
    }

    /// The eye shut for a blink: its bottom row.
    private func blinkPath(_ eye: NotchMascotEye, right: Bool) -> CGPath {
        art.path(NotchMascotPixel.blinkCells(eye, right: right))
    }

    private func gazeTransform(_ gaze: CGPoint) -> CATransform3D {
        CATransform3DMakeTranslation(art.wholeCells(gaze.x * size), art.wholeCells(gaze.y * size), 0)
    }

    /// The eyes of `expression`, at once: pixel eyes swap, they never morph.
    private func apply(_ expression: NotchMascotExpression) {
        guard size > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leftEye.path = eyePath(expression.left, right: false)
        rightEye.path = eyePath(expression.right, right: true)
        leftGlint.path = glintPath(expression.left, right: false)
        rightGlint.path = glintPath(expression.right, right: true)
        face.transform = gazeTransform(expression.gaze)
        CATransaction.commit()
    }

    /// Eyes, glints and their shapes for both sides: the left eye, then the right.
    private var eyes: [(eye: CAShapeLayer, glint: CAShapeLayer, right: Bool)] {
        [(leftEye, leftGlint, false), (rightEye, rightGlint, true)]
    }

    /// `values` in turn, each from its share of `duration` in `keyTimes`
    /// until the next one's, with nothing in between: pixel art swaps.
    private func discrete(_ keyPath: String, _ values: [Any], _ keyTimes: [Double], duration: CFTimeInterval,
                          beginTime: CFTimeInterval? = nil) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        // A discrete animation takes one key time more than values: where the last one ends.
        animation.keyTimes = (keyTimes + [1]).map { NSNumber(value: $0) }
        animation.calculationMode = .discrete
        animation.duration = duration
        if let beginTime { animation.beginTime = beginTime }
        return animation
    }

    /// Turns to `mood` at `time` on the media clock and keeps it there, for
    /// a face set ahead of a moment, such as a drop landing. The face it
    /// keeps on its own stays as it was.
    func turn(to mood: NotchMascotMood, at time: CFTimeInterval) {
        guard size > 0 else { return }
        let from = self.mood.expression, to = mood.expression
        for (eye, glint, right) in eyes {
            let shapes = right ? (from.right, to.right) : (from.left, to.left)
            for (layer, path) in [(eye, self.eyePath), (glint, self.glintPath)] {
                let swap = discrete("path", [path(shapes.0, right), path(shapes.1, right)], [0, 0.5],
                                    duration: 0.02, beginTime: time - 0.01)
                swap.fillMode = .both
                swap.isRemovedOnCompletion = false
                layer.add(swap, forKey: "turn")
            }
        }
        let move = discrete("transform", [gazeTransform(from.gaze), gazeTransform(to.gaze)].map { NSValue(caTransform3D: $0) },
                            [0, 0.5], duration: 0.02, beginTime: time - 0.01)
        move.fillMode = .both
        move.isRemovedOnCompletion = false
        face.add(move, forKey: "turn")
    }

    /// Back to its own face at rest, with every motion taken off.
    func reset(to mood: NotchMascotMood) {
        stopBlinking()
        for layer in [root, hopper, squasher, tilter, figure, attention, face, leftEye, rightEye, leftGlint, rightGlint,
                      sign, zees] {
            layer.removeAllAnimations()
        }
        attention.transform = CATransform3DIdentity
        self.mood = mood
        blinks = 0
        dozed = false
        snoring = false
        stopSnoring()
        apply(mood.expression)
    }

    // MARK: Attention

    /// Whether a stroll is moving it, with eyes for the way ahead.
    var isVisiting: Bool { root.animation(forKey: "visit") != nil && CACurrentMediaTime() < visitEnds }

    /// Whether a visit under way has it standing at `stand` just now, where
    /// ending the visit leaves it without a jump. `shift` is what the visit
    /// added to put it on the screen's pixels there.
    func stands(at stand: CGPoint, shift: CGPoint = .zero) -> Bool {
        guard let position = root.presentation()?.position else { return false }
        return abs(position.x - shift.x - stand.x) < 0.5 && abs(position.y - shift.y - stand.y) < 0.5
    }

    /// The layers a visit animates.
    private var visitLayers: [CALayer] { [root, squasher, face, figure] }

    /// Ends a visit under way where it stands, and it blinks again.
    func endVisit() {
        for layer in visitLayers { layer.removeAnimation(forKey: "visit") }
        root.removeAnimation(forKey: "visitFade")
        blinksResume = CACurrentMediaTime()
        stopBlinking()
        syncBlinking()
    }

    /// Lets go of the last frame a visit that ended out of sight held, once
    /// the island has nothing more for it.
    func clearFinishedVisit() {
        guard root.animation(forKey: "visit") != nil, CACurrentMediaTime() >= visitEnds else { return }
        for layer in visitLayers { layer.removeAnimation(forKey: "visit") }
        root.removeAnimation(forKey: "visitFade")
    }

    /// It grew sleepy on its own after a long rest.
    var isDozing: Bool { dozed }

    /// Turns its eyes toward `target`, in shares of its size, on top of the
    /// face it keeps, a whole cell at a time. With `hold`, they stay that
    /// long and come back, so keys typed in a row keep them there. Without
    /// it, they stay.
    func attend(to target: CGPoint, hold: TimeInterval? = nil) {
        guard size > 0, !reduceMotion else { return }
        attended = CACurrentMediaTime()
        let to = CATransform3DMakeTranslation(art.wholeCells(target.x * size), art.wholeCells(target.y * size), 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let hold {
            let total = max(0, hold) + 0.34
            attention.transform = CATransform3DIdentity
            attention.add(discrete("transform", [to, CATransform3DIdentity].map { NSValue(caTransform3D: $0) },
                                   [0, max(0, hold) / total], duration: total), forKey: "attention")
        } else {
            attention.removeAnimation(forKey: "attention")
            attention.transform = to
        }
        CATransaction.commit()
    }

    /// Its eyes come back to the face it keeps, after `delay`.
    func lookAhead(after delay: TimeInterval = 0) {
        guard size > 0 else { return }
        let from = attention.presentation()?.transform ?? attention.transform
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        attention.transform = CATransform3DIdentity
        if !reduceMotion, delay > 0, !CATransform3DIsIdentity(from) {
            attention.add(discrete("transform", [from, CATransform3DIdentity].map { NSValue(caTransform3D: $0) },
                                   [0, 0.99], duration: delay / 0.99), forKey: "attention")
        } else {
            attention.removeAnimation(forKey: "attention")
        }
        CATransaction.commit()
    }

    // MARK: Cues

    func play(_ cue: NotchMascotCue) {
        guard size > 0, !reduceMotion else {
            if cue == .celebrate, reduceMotion { flashFace(.happy, duration: 1) }
            return
        }
        switch cue {
        case .celebrate:
            hop(height: size * 0.28)
            flashFace(.happy, duration: 1)
        case .glance:
            let dart = discrete("transform.translation.x",
                                [0, art.wholeCells(size * 0.07), art.wholeCells(-size * 0.06), 0], [0, 0.3, 0.7, 1],
                                duration: 0.42)
            dart.isAdditive = true
            face.add(dart, forKey: "glance")
        case .look(let target):
            if let target { attend(to: target, hold: 0.9) } else { lookAhead() }
        }
    }

    private func hop(height lift: CGFloat) {
        let height = max(0, min(lift, headroom))
        let up = CAKeyframeAnimation(keyPath: "transform.translation.y")
        up.values = [0, -height, 0, -height * 0.3, 0]
        up.keyTimes = [0, 0.32, 0.6, 0.78, 1]
        up.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn),
                              CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn)]
        up.duration = 0.62
        up.isAdditive = true
        hopper.add(up, forKey: "hop")
        squasher.add(squash([0, -0.12, 0, 0.14, 0, 0.06, 0], [0, 0.12, 0.3, 0.62, 0.72, 0.84, 1], lift: height,
                            duration: 0.62), forKey: "squash")
    }

    /// Positive flattens it on the ground, negative stretches it up, and its
    /// feet stay where they were. A stretch reaches no higher than the room
    /// over it, less `lift` where a hop takes some of that room meanwhile.
    private func squashed(_ amount: CGFloat, lift: CGFloat = 0) -> CATransform3D {
        let most = cell > 0 ? max(0, headroom - lift) / (CGFloat(NotchMascotPixel.figureRows) * cell) : 0
        let clamped = amount < 0 ? max(amount, -most) : amount
        let scaleX = 1 + clamped * 0.8, scaleY = 1 - clamped
        let feet = NotchMascotPixel.footLineOffset * cell
        return CATransform3DConcat(CATransform3DMakeScale(scaleX, scaleY, 1),
                                   CATransform3DMakeTranslation(0, feet * (1 - scaleY), 0))
    }

    private func squash(_ amounts: [CGFloat], _ keyTimes: [Double], lift: CGFloat = 0,
                        duration: CFTimeInterval) -> CAKeyframeAnimation {
        let squash = CAKeyframeAnimation(keyPath: "transform")
        squash.values = amounts.map { NSValue(caTransform3D: squashed($0, lift: lift)) }
        squash.keyTimes = keyTimes.map { NSNumber(value: $0) }
        squash.duration = duration
        return squash
    }

    private func pop() {
        squasher.add(squash([0, -0.14, 0.06, 0], [0, 0.35, 0.7, 1], duration: 0.34), forKey: "pop")
    }

    /// A shake from side to side, upright, a cell at a time.
    private func wobble() {
        let shake = discrete("transform.translation.x", [0, art.offset(cells: 1), art.offset(cells: -1), 0],
                             [0, 0.25, 0.5, 0.75], duration: 0.5)
        shake.isAdditive = true
        tilter.add(shake, forKey: "wobble")
    }

    /// Two quick beats of its heart: it puffs up and settles twice.
    private func heartbeat(beginTime: CFTimeInterval? = nil) {
        let beat = squash([0, -0.06, 0, -0.05, 0], [0, 0.2, 0.45, 0.65, 1], duration: 0.7)
        if let beginTime { beat.beginTime = beginTime }
        squasher.add(beat, forKey: "heartbeat")
    }

    /// A slow stretch up and back, as a yawn or waking up.
    private func stretch(beginTime: CFTimeInterval, duration: TimeInterval) {
        let stretch = squash([0, -0.12, -0.12, 0.05, 0], [0, 0.35, 0.6, 0.82, 1], duration: duration)
        stretch.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear),
                                   CAMediaTimingFunction(name: .easeIn), CAMediaTimingFunction(name: .easeOut)]
        stretch.beginTime = beginTime
        squasher.add(stretch, forKey: "stretch")
    }

    private enum EyeShape { case own, shut, wide }

    /// Its eyes through `shapes` in turn, a frame each: its own, shut (their
    /// bottom row) or wide open.
    private func eyes(through shapes: [EyeShape], keyTimes: [Double], duration: CFTimeInterval, key: String) {
        let own = mood.expression
        for (eye, glint, right) in eyes {
            let base = right ? own.right : own.left
            let paths: [CGPath] = shapes.map {
                switch $0 {
                case .own: return eyePath(base, right: right)
                case .shut: return blinkPath(base, right: right)
                case .wide: return eyePath(.wide, right: right)
                }
            }
            let glints: [CGPath] = shapes.map {
                switch $0 {
                case .own: return glintPath(base, right: right)
                case .shut: return CGMutablePath()
                case .wide: return glintPath(.wide, right: right)
                }
            }
            eye.add(discrete("path", paths, keyTimes, duration: duration), forKey: key)
            glint.add(discrete("path", glints, keyTimes, duration: duration), forKey: key)
        }
    }

    // MARK: Reactions

    /// A short reaction to something the island saw happen, over the face it
    /// keeps. `lift` is how high a hop may take it where it stands; `sign`
    /// what it shows beside its head, the reaction's own unless given. With
    /// Reduce Motion it only changes face, pose and sign.
    func react(_ reaction: NotchMascotReaction, lift: CGFloat, sign: NotchMascotSign?? = .none) {
        guard size > 0 else { return }
        // Whatever it is, it wakes up for it, before it shows anything for
        // it. Waking up is the reaction itself, its stretch shown below.
        if dozed { setMood(.idle, animated: reaction != .wakeUp && !reduceMotion) }
        blinks = 0
        let now = CACurrentMediaTime()
        // Long enough to read, however short the reaction.
        if let shown = sign ?? reaction.sign { showSign(shown, duration: max(Self.signLeast, reaction.length + 0.2)) }
        guard !reduceMotion else {
            switch reaction {
            case .celebrate, .wakeUp: flashFace(.happy, duration: 1)
            case .love: flashFace(.love, duration: 1.2)
            case .surprised, .flash: flashFace(.surprised, duration: 0.8)
            case .confused: flashFace(.confused, duration: 1.1)
            case .yawn, .hush: flashFace(.sleepy, duration: 1.1)
            case .perk, .bounce: flashFace(.alert, duration: 1)
            case .ready: flashFace(.determined, duration: 1)
            case .groove: flashFace(.happy, duration: 1.4)
            }
            return
        }
        switch reaction {
        case .celebrate:
            hop(height: lift)
            flashFace(.happy, duration: 1)
        case .love:
            flashFace(.love, duration: 1.4)
            heartbeat(beginTime: now + 0.22)
        case .surprised:
            flashFace(.surprised, duration: 0.9)
            hop(height: lift * 0.7)
        case .flash:
            // Squeezed shut, then wide open, as a camera's flash goes off.
            eyes(through: [.own, .shut, .shut, .wide, .own], keyTimes: [0, 0.18, 0.42, 0.7, 0.95], duration: 0.45,
                 key: "flashBlink")
            pop()
            pauseBlinking(for: 0.5, from: nil)
        case .confused:
            flashFace(.confused, duration: 1.2)
            wobble()
        case .wakeUp:
            // Heavy eyes, a stretch, and a glad face.
            flashFace(.sleepy, duration: 0.7)
            stretch(beginTime: now + 0.35, duration: 0.6)
            flashFace(.happy, duration: 0.9, beginTime: now + 0.7, key: "flashAfter")
        case .yawn:
            flashFace(.sleepy, duration: 1.2)
            stretch(beginTime: now + 0.1, duration: 0.9)
        case .perk:
            flashFace(.alert, duration: 1)
            hop(height: lift * 0.55)
        case .bounce:
            // Time to go: two quick hops, the second lower, and a small
            // rebound, squashing as it lands and stretching to leave again.
            flashFace(.alert, duration: reaction.length)
            let height = max(0, min(lift * 0.6, headroom))
            let bounce = CAKeyframeAnimation(keyPath: "transform.translation.y")
            bounce.values = [0, -height, 0, -height * 0.7, 0, -height * 0.15, 0]
            bounce.keyTimes = [0, 0.14, 0.32, 0.46, 0.63, 0.75, 0.88]
            bounce.timingFunctions = (0..<6).map { CAMediaTimingFunction(name: $0 % 2 == 0 ? .easeOut : .easeIn) }
            bounce.duration = 0.95
            bounce.isAdditive = true
            hopper.add(bounce, forKey: "hop")
            squasher.add(squash([0, -0.12, 0, 0.14, -0.1, 0, 0.12, 0, 0.04, 0],
                                [0, 0.04, 0.14, 0.32, 0.36, 0.46, 0.63, 0.7, 0.8, 0.88], lift: height, duration: 0.95),
                         forKey: "squash")
        case .hush:
            // Eyes shut for a moment as it ducks, then back.
            eyes(through: [.own, .shut, .own], keyTimes: [0, 0.22, 0.78], duration: 0.95, key: "hush")
            squasher.add(squash([0, 0.1, 0.1, -0.03, 0], [0, 0.25, 0.7, 0.88, 1], duration: 0.95), forKey: "duck")
            pauseBlinking(for: 1, from: nil)
        case .ready:
            flashFace(.determined, duration: 1)
            // A nod: down a little, up past where it was, and settled.
            let nod = squash([0, 0.1, -0.06, 0], [0, 0.3, 0.65, 1], duration: 0.5)
            nod.beginTime = now + 0.12
            squasher.add(nod, forKey: "nod")
        case .groove:
            // It hears the music: smiling eyes, a bob on every beat and a
            // step one way and the other, landing a little squashed.
            flashFace(.happy, duration: reaction.length)
            let beats = 4
            let height = max(0, min(lift * 0.45, headroom))
            var heights: [CGFloat] = [], sways: [CGFloat] = [], squashes: [CGFloat] = []
            var times: [Double] = []
            for step in 0...(beats * 2) {
                times.append(Double(step) / Double(beats * 2))
                let up = step % 2 == 1
                heights.append(up ? -height : 0)
                sways.append(up ? art.offset(cells: step % 4 == 1 ? 1 : -1) : 0)
                squashes.append(up ? -0.05 : step == 0 || step == beats * 2 ? 0 : 0.07)
            }
            let bob = CAKeyframeAnimation(keyPath: "transform.translation.y")
            bob.values = heights
            bob.keyTimes = times.map { NSNumber(value: $0) }
            bob.timingFunctions = (0..<(beats * 2)).map {
                CAMediaTimingFunction(name: $0 % 2 == 0 ? .easeOut : .easeIn)
            }
            bob.duration = reaction.length
            bob.isAdditive = true
            hopper.add(bob, forKey: "hop")
            let sway = discrete("transform.translation.x", sways, times, duration: reaction.length)
            sway.isAdditive = true
            tilter.add(sway, forKey: "wobble")
            squasher.add(squash(squashes, times, lift: height, duration: reaction.length), forKey: "squash")
        }
    }

    /// Shows another face for a moment and comes back to its own, without
    /// changing the face it keeps.
    private func flashFace(_ mood: NotchMascotMood, duration: TimeInterval, beginTime: CFTimeInterval? = nil,
                           key: String = "flash") {
        let expression = mood.expression
        let own = self.mood.expression
        for (eye, glint, right) in eyes {
            let shape = right ? expression.right : expression.left
            let base = right ? own.right : own.left
            eye.add(discrete("path", [eyePath(shape, right: right), eyePath(base, right: right)], [0, 0.85],
                             duration: duration, beginTime: beginTime), forKey: key)
            glint.add(discrete("path", [glintPath(shape, right: right), glintPath(base, right: right)], [0, 0.85],
                               duration: duration, beginTime: beginTime), forKey: key)
        }
        pauseBlinking(for: duration, from: beginTime)
    }

    // MARK: Poses and signs

    /// The figure in `pose` for `duration`, in place of the one at rest, and back.
    private func showPose(_ pose: NotchMascotPose, duration: TimeInterval, beginTime: CFTimeInterval? = nil) {
        guard let image = poses[pose], duration > 0 else { return }
        figure.add(discrete("contents", [image], [0], duration: duration, beginTime: beginTime), forKey: "pose")
    }

    /// Takes the pose `sign` asks for, lights its eyes up in its colour and
    /// shows its picture beside its head.
    private func showSign(_ shown: NotchMascotSign, duration: TimeInterval) {
        let look = NotchMascotPixel.look(shown)
        if look.pose != .rest { showPose(look.pose, duration: duration) }
        if let tint = look.tint {
            let base = NotchMascotColor(hex: NotchMascotPixel.eyeColor).cgColor
            let lit = NotchMascotColor(hex: tint).cgColor
            for eye in [leftEye, rightEye] {
                let light = CAKeyframeAnimation(keyPath: "fillColor")
                light.values = [base, lit, lit, base]
                light.keyTimes = [0, 0.08, 0.88, 1]
                light.duration = duration
                eye.add(light, forKey: "tint")
            }
        }
        guard showsSigns, let icon = NotchMascotPixel.icon(shown), place(shown, icon, in: sign) else { return }
        // Its z's, if it sleeps on, give way to the sign and come back after it.
        if zees.animation(forKey: "snore") != nil {
            let away = CABasicAnimation(keyPath: "opacity")
            away.fromValue = 0
            away.toValue = 0
            away.duration = duration
            zees.add(away, forKey: "giveWay")
        }
        // It pops up beside its head from two cells lower, a cell at a time
        // as pixel art moves, stays, and fades where it is: never above the
        // tip of its mask, so never nearer the island's top than the figure.
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = reduceMotion ? [0, 1, 1, 0] : [0, 0, 1, 1, 0]
        fade.keyTimes = reduceMotion ? [0, 0.06, 0.85, 1] : [0, 0.039, 0.04, 0.82, 1]
        fade.duration = duration
        sign.add(fade, forKey: "sign")
        if !reduceMotion {
            let rise = discrete("transform.translation.y", [art.offset(cells: 2), art.offset(cells: 1), 0],
                                [0, 0.08, 0.12], duration: duration)
            rise.isAdditive = true
            sign.add(rise, forKey: "signRise")
        }
    }

    /// Puts `icon` in `layer` beside its head, on the side it shows signs,
    /// whole cells from the grid's corner.
    @discardableResult
    private func place(_ shown: NotchMascotSign, _ icon: NotchMascotSignIcon, in layer: CALayer) -> Bool {
        guard size > 0 else { return false }
        let place = NotchMascotPixel.signPlace(width: icon.width, height: icon.height, side: signSide)
        let key = "\(shown.rawValue) \(place.x) \(place.y)"
        if signs[key] == nil {
            signs[key] = art.image(icon.cells, columns: icon.width, rows: icon.height, x: place.x, y: place.y)
        }
        guard let image = signs[key] else { return false }
        let corner = art.edge(NotchMascotPixel.frameCells)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = art.frame(x: place.x, y: place.y, columns: icon.width, rows: icon.height)
            .offsetBy(dx: -corner, dy: -corner)
        layer.contents = image
        CATransaction.commit()
        return true
    }

    /// Asleep, z's drift up beside its head, a cell at a time, and fade, for
    /// as long as it sleeps: dozing off on its own, or switched off in the
    /// Settings preview.
    private func snore() {
        guard showsSigns, !reduceMotion || snoring, let icon = NotchMascotPixel.icon(.zzz),
              place(.zzz, icon, in: zees) else { return }
        let period: CFTimeInterval = 2.6
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = reduceMotion ? [0.9, 0.9] : [0, 0, 0.9, 0.9, 0]
        fade.keyTimes = reduceMotion ? [0, 1] : [0, 0.079, 0.08, 0.8, 1]
        fade.duration = period
        fade.repeatCount = .infinity
        zees.add(fade, forKey: "snore")
        zees.removeAnimation(forKey: "snoreRise")
        guard !reduceMotion else { return }
        let rise = discrete("transform.translation.y",
                            [3, 2, 1, 0].map { art.offset(cells: $0) }, [0, 0.32, 0.56, 0.8], duration: period)
        rise.isAdditive = true
        rise.repeatCount = .infinity
        zees.add(rise, forKey: "snoreRise")
    }

    private func stopSnoring() {
        for key in ["snore", "snoreRise", "giveWay"] { zees.removeAnimation(forKey: key) }
    }

    /// Sleeping where it can be seen, as the Settings preview shows it
    /// switched off: its z's drift up until it wakes.
    func setSnoring(_ snoring: Bool) {
        guard snoring != self.snoring else { return }
        self.snoring = snoring
        if snoring { snore() } else if !dozed { stopSnoring() }
    }

    #if OPENBAR_DEVELOPMENT
    /// Holds it still in one frame of what it does, for the offscreen probe:
    /// in `pose`, its eyes lit for `shown` and that sign at its place,
    /// `signDrop` cells lower as it pops in, lifted `lift` points (no higher
    /// than its headroom), squashed by `squash` and swayed `sway` cells.
    /// Without `shadow`, its shadow on the ground is left out, which may
    /// reach into the room kept around it.
    func hold(pose: NotchMascotPose, sign shown: NotchMascotSign?, signDrop: Int = 0, lift: CGFloat = 0,
              squash amount: CGFloat = 0, sway: Int = 0, shadow: Bool = true) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let cells = NotchMascotPixel.figureCells(pose, santa: look.santa)
            .filter { shadow || $0.color != NotchMascotPixel.shadow }
        figure.contents = shadow ? poses[pose]
            : art.image(cells, columns: NotchMascotPixel.grid, rows: NotchMascotPixel.grid)
        let tint = shown.flatMap { NotchMascotPixel.look($0).tint } ?? NotchMascotPixel.eyeColor
        leftEye.fillColor = NotchMascotColor(hex: tint).cgColor
        rightEye.fillColor = leftEye.fillColor
        sign.opacity = 0
        if showsSigns, let shown, let icon = NotchMascotPixel.icon(shown), place(shown, icon, in: sign) {
            sign.opacity = 1
            sign.transform = CATransform3DMakeTranslation(0, art.offset(cells: CGFloat(signDrop)), 0)
        }
        let height = max(0, min(lift, headroom))
        hopper.transform = CATransform3DMakeTranslation(0, -height, 0)
        squasher.transform = squashed(amount, lift: height)
        tilter.transform = CATransform3DMakeTranslation(art.offset(cells: CGFloat(sway)), 0, 0)
        CATransaction.commit()
    }
    #endif

    // MARK: Visits

    /// Plays a stroll that began at `start` on the media clock, from where it
    /// should be now. `baseline` is the height of its square's center in its
    /// parent. With Reduce Motion it does not walk, and greets at `stand`
    /// instead. `holdsEnd` keeps it where the visit ends, out of sight, until
    /// what comes next takes over: the timer that ends a visit can fire a
    /// frame late, and it stood in its place for that frame. `shift`, added
    /// everywhere, puts its cells on the screen's pixels where it stands still.
    func playVisit(_ path: NotchMascotPath, greeting: NotchMascotMood, baseline: CGFloat, stand: CGPoint,
                   start: CFTimeInterval, holdsEnd: Bool = false, shift: CGPoint = .zero) {
        guard size > 0, path.duration > 0, path.x.count == path.keyTimes.count else { return }
        let now = CACurrentMediaTime()
        // One that already ended out of sight still holds its last frame
        // for a strip drawn after it, until the island moves on.
        guard now < start + path.duration || (holdsEnd && !reduceMotion) else { return }
        visitEnds = start + path.duration
        let standing = CGPoint(x: stand.x + shift.x, y: stand.y + shift.y)
        let greet = path.greeting.upperBound - path.greeting.lowerBound
        if reduceMotion {
            // No stroll: it fades in where it would greet, says hello and fades out.
            let still = CAKeyframeAnimation(keyPath: "position")
            still.values = [NSValue(point: standing), NSValue(point: standing)]
            still.duration = path.duration
            still.beginTime = start
            root.add(still, forKey: "visit")
            if root.position != standing {
                // Staying on from where it stood, as to react over an
                // activity, it only fades out at the end.
                let inPlace = abs((path.x.first ?? .infinity) - stand.x) < 0.5
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [inPlace ? 1 : 0, 1, 1, 0]
                fade.keyTimes = [0, 0.12, 0.88, 1]
                fade.duration = path.duration
                fade.beginTime = start
                root.add(fade, forKey: "visitFade")
            }
            if greet > 0 {
                flashFace(greeting, duration: greet, beginTime: start + path.greeting.lowerBound)
                showPose(.wave, duration: greet, beginTime: start + path.greeting.lowerBound)
            }
            return
        }
        let walk = CAKeyframeAnimation(keyPath: "position")
        walk.values = zip(path.x, path.lift).map { NSValue(point: CGPoint(x: $0 + shift.x, y: baseline - $1 + shift.y)) }
        walk.keyTimes = path.keyTimes.map { NSNumber(value: $0) }
        walk.duration = path.duration
        walk.beginTime = start
        walk.calculationMode = .linear
        if holdsEnd {
            walk.fillMode = .forwards
            walk.isRemovedOnCompletion = false
        }
        root.add(walk, forKey: "visit")
        let squash = CAKeyframeAnimation(keyPath: "transform")
        squash.values = zip(path.squash, path.lift).map { NSValue(caTransform3D: squashed($0, lift: $1)) }
        squash.keyTimes = walk.keyTimes
        squash.duration = path.duration
        squash.beginTime = start
        squasher.add(squash, forKey: "visit")
        steps(path, start: start)
        // Its eyes are for the way ahead while it walks, a whole cell over.
        let look = discrete("transform.translation.x", path.gaze.map { art.wholeCells($0 * size) }, path.keyTimes,
                            duration: path.duration, beginTime: start)
        look.isAdditive = true
        face.add(look, forKey: "visit")
        lookAhead()
        if greet > 0 {
            flashFace(greeting, duration: greet, beginTime: start + path.greeting.lowerBound)
            showPose(.wave, duration: greet, beginTime: start + path.greeting.lowerBound)
        }
        // No blink while it walks, as the face it shows is the greeting's.
        pauseBlinking(for: start + path.duration - now, from: nil)
    }

    /// Its legs walk while a stroll moves it along the ground: a foot up,
    /// then the other, a step every 0.14 seconds, standing still in between
    /// and while it hops through the air or says hello.
    private func steps(_ path: NotchMascotPath, start: CFTimeInterval) {
        let step: TimeInterval = 0.14
        let count = path.keyTimes.count
        guard count >= 2, let rest = poses[.rest] else { return }
        var states: [NotchMascotPose?] = []
        for index in 0..<count {
            let time = path.keyTimes[index] * path.duration
            let before = max(0, index - 1), after = min(count - 1, index + 1)
            let span = (path.keyTimes[after] - path.keyTimes[before]) * path.duration
            let speed = span > 0 ? abs(path.x[after] - path.x[before]) / CGFloat(span) : 0
            let greeting = path.greeting.upperBound > path.greeting.lowerBound && path.greeting.contains(time)
            let aloft = path.lift[index] > max(1, cell)
            let walking = speed > size * 0.5 && !greeting && !aloft
            states.append(walking ? NotchMascotPose.walk[Int(time / step) % 2] : nil)
        }
        guard states.contains(where: { $0 != nil }) else { return }
        var values: [Any] = [], times: [Double] = []
        var last: NotchMascotPose?? = .none
        for (index, state) in states.enumerated() where last != .some(state) {
            last = .some(state)
            values.append(state.flatMap { poses[$0] } ?? rest)
            times.append(index == 0 ? 0 : path.keyTimes[index])
        }
        figure.add(discrete("contents", values, times, duration: path.duration, beginTime: start), forKey: "visit")
    }

    // MARK: Blinking

    /// Blinks wait while the layer is out of sight, and `visible` resumes them.
    func setIdles(_ idles: Bool, visible: Bool) {
        let wanted = idles && visible
        guard wanted != self.idles else { return }
        self.idles = wanted
        if !wanted {
            stopBlinking()
            if dozed, !idles { setMood(.idle, animated: false) }
        } else { syncBlinking() }
    }

    /// Wakes it from a long rest. A face shown sleepy on purpose stays.
    func wake(animated: Bool) {
        blinks = 0
        if dozed { setMood(.idle, animated: animated) }
    }

    private func syncBlinking() {
        guard idles, mood.expression.blinks, size > 0 else { stopBlinking(); return }
        guard leftEye.animation(forKey: "blink") == nil else { return }
        scheduleBlink()
    }

    private func stopBlinking() {
        blinkRelay?.target = nil
        blinkRelay = nil
        for layer in [leftEye, rightEye, leftGlint, rightGlint] { layer.removeAnimation(forKey: "blink") }
        // A glance on its way goes with the blink it led to; one under way
        // finishes, so the eyes never jump.
        if let glance = attention.animation(forKey: "idleGlance"), glance.beginTime > CACurrentMediaTime() {
            attention.removeAnimation(forKey: "idleGlance")
        }
    }

    private func pauseBlinking(for duration: TimeInterval, from begin: CFTimeInterval?) {
        let end = (begin ?? CACurrentMediaTime()) + max(0, duration)
        blinksResume = max(blinksResume, end)
        guard idles else { return }
        stopBlinking()
        syncBlinking()
    }

    /// One blink, a few seconds from now. It starts the next one when it ends,
    /// so blinking costs a short animation every few seconds and nothing in
    /// between. Pixel eyes don't squash shut: they drop to their bottom row
    /// for a frame or two and open again.
    private func scheduleBlink() {
        let now = CACurrentMediaTime()
        let interval = NotchMascotSupport.blinkInterval(lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        let delay = max(0, blinksResume - now) + Double.random(in: interval)
        let twice = Double.random(in: 0...1) < 0.18
        let shapes: [EyeShape] = twice ? [.own, .shut, .own, .own, .shut, .own] : [.own, .shut, .own]
        let keyTimes: [Double] = twice ? [0, 0.16, 0.38, 0.56, 0.72, 0.94] : [0, 0.2, 0.75]
        let duration: CFTimeInterval = twice ? 0.48 : 0.2
        let begin = now + delay
        // Now and then its eyes wander to one side, and the blink comes as
        // they find their way back, as eyes do. Not while they follow
        // something, which would pull them apart.
        if !twice, !reduceMotion, now - attended > 3, Double.random(in: 0...1) < NotchMascotSupport.glanceChance {
            let away = (Bool.random() ? 1 : -1) * art.wholeCells(size * 0.12)
            let glance = discrete("transform.translation.x", [0, away, 0], [0, 0.2, 0.8], duration: 1.3,
                                  beginTime: begin - 1.1)
            // On top of wherever the eyes look, so nothing else is undone.
            glance.isAdditive = true
            attention.add(glance, forKey: "idleGlance")
        }
        let own = mood.expression
        let relay = NotchMascotAnimationRelay(target: self)
        blinkRelay = relay
        for (eye, glint, right) in eyes {
            let base = right ? own.right : own.left
            let blink = discrete("path", shapes.map { $0 == .shut ? blinkPath(base, right: right) : eyePath(base, right: right) },
                                 keyTimes, duration: duration, beginTime: begin)
            if !right { blink.delegate = relay }
            eye.add(blink, forKey: "blink")
            let light = discrete("path", shapes.map { $0 == .shut ? CGMutablePath() : glintPath(base, right: right) },
                                 keyTimes, duration: duration, beginTime: begin)
            glint.add(light, forKey: "blink")
        }
    }

    fileprivate func blinkDidStop(finished: Bool, relay: NotchMascotAnimationRelay) {
        guard finished, relay === blinkRelay, idles else { return }
        blinkRelay = nil
        blinks += 1
        // A long rest makes its eyes heavy, and it stops blinking then.
        if mood == .idle, blinks >= NotchMascotSupport.blinksBeforeSleep(hour: Calendar.current.component(.hour, from: Date())) {
            setMood(.sleepy, animated: true)
            dozed = true
            snore()
            return
        }
        syncBlinking()
    }
}

/// Core Animation keeps its delegate alive. This one keeps only a weak
/// reference, so a companion taken off screen is let go even with a blink pending.
private final class NotchMascotAnimationRelay: NSObject, CAAnimationDelegate {
    weak var target: NotchMascotRig?

    init(target: NotchMascotRig) { self.target = target }

    func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        target?.blinkDidStop(finished: flag, relay: self)
    }
}

/// Holds the companion in a view. It draws only through its layers and never
/// takes a click: what it stands on decides what a click does.
final class NotchMascotHostView: NSView {
    let mascot = NotchMascotRig()
    private let stage = CALayer()
    private let visibilityMask = CAShapeLayer()
    private var visibilityObserver: NSObjectProtocol?
    private var idlesWhenVisible = false
    private var playedVisit: UUID?
    private var lastCueID = 0
    /// The height of the slot it stands in on its own, as a notice's mark or
    /// the Command Bar's face, kept to size it again on another display.
    private var faceSlot: CGFloat?
    /// The face last asked for. Asked again, it changes nothing: a companion
    /// grown sleepy on its own stays so until something new happens.
    private var requestedMood: NotchMascotMood?
    /// Where it stands, its square's center, or nil for the middle of the
    /// view, and where it can be seen, nil everywhere. Kept for when the view
    /// is resized.
    private var placement: (center: CGPoint?, visible: [CGRect]?) = (nil, nil)
    /// A resting companion's eyes follow the pointer over the island, and
    /// the pointer wakes it from a long rest.
    var followsPointer = false {
        didSet {
            guard followsPointer != oldValue else { return }
            updateTrackingAreas()
            if !followsPointer { mascot.lookAhead() }
        }
    }
    private var pointerArea: NSTrackingArea?
    private var playedReaction: UUID?
    /// A fresh reaction for a strip not yet in its window.
    private var waitingReaction: (event: NotchMascotReactionEvent, lift: CGFloat)?
    /// The pointer resting on it for a moment is a pat on the head.
    private var pettingWork: DispatchWorkItem?
    private var lastPetting: CFTimeInterval = 0
    /// A cameo's reaction, waiting for it to land.
    private var cameoWork: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let root = CALayer()
        root.isGeometryFlipped = true
        root.masksToBounds = false
        layer = root
        wantsLayer = true
        stage.actions = ["position": NSNull(), "bounds": NSNull(), "mask": NSNull()]
        root.addSublayer(stage)
        stage.addSublayer(mascot.root)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let visibilityObserver { NotificationCenter.default.removeObserver(visibilityObserver) }
        if let dragObserver { NotificationCenter.default.removeObserver(dragObserver) }
        if let yieldObserver { NotificationCenter.default.removeObserver(yieldObserver) }
        cameoWork?.cancel()
    }

    /// In the island's drop hint, its eyes follow a file dragged anywhere on screen.
    var followsDrag = false {
        didSet {
            guard followsDrag != oldValue else { return }
            if let dragObserver { NotificationCenter.default.removeObserver(dragObserver) }
            dragObserver = followsDrag
                ? NotificationCenter.default.addObserver(forName: .notchMascotDragMoved, object: nil, queue: .main) {
                    [weak self] _ in self?.followDrag()
                }
                : nil
        }
    }
    private var dragObserver: NSObjectProtocol?

    private func followDrag() {
        guard let window else { return }
        let point = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        mascot.attend(to: NotchMascotSupport.pointerGaze(from: mascot.root.position, to: point, size: mascot.size))
    }

    /// Resting in the closed island, it fades out in the first half of the
    /// crossfade an arriving activity brings, and the strip comes in over the
    /// second. SwiftUI fades a hosted view out over the whole crossfade
    /// whatever its transition says, which left it half seen over the text.
    var yieldsToActivities = false {
        didSet {
            guard yieldsToActivities != oldValue else { return }
            if let yieldObserver { NotificationCenter.default.removeObserver(yieldObserver) }
            yieldObserver = yieldsToActivities
                ? NotificationCenter.default.addObserver(forName: .notchMascotRestYields, object: nil, queue: .main) {
                    [weak self] _ in self?.yieldToActivity()
                }
                : nil
        }
    }
    private var yieldObserver: NSObjectProtocol?

    private func yieldToActivity() {
        guard window != nil, let root = layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = NotchMascotMotion.restCrossfade / 2
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        root.add(fade, forKey: "yield")
        // The view is gone once the crossfade is over. One still on screen
        // after it comes back.
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchMascotMotion.restCrossfade * 2) { [weak self] in
            self?.layer?.removeAnimation(forKey: "yield")
        }
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let visibilityObserver { NotificationCenter.default.removeObserver(visibilityObserver) }
        visibilityObserver = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                   object: window, queue: .main) { [weak self] _ in
                self?.syncIdling()
            }
        }
        syncIdling()
        if window != nil, let waiting = waitingReaction {
            waitingReaction = nil
            playReaction(waiting.event, lift: waiting.lift)
        }
    }

    override func viewDidHide() { super.viewDidHide(); syncIdling() }
    override func viewDidUnhide() { super.viewDidUnhide(); syncIdling() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        pointerArea = nil
        guard followsPointer else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard followsPointer else { return }
        greetPointer()
        follow(event)
    }

    /// The pointer coming back wakes it, with a stretch from a doze.
    private func greetPointer() {
        if mascot.isDozing, !mascot.isVisiting { mascot.react(.wakeUp, lift: 0) } else { mascot.wake(animated: true) }
    }

    override func mouseMoved(with event: NSEvent) {
        guard followsPointer else { return }
        follow(event)
        notePetting(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        guard followsPointer else { return }
        pettingWork?.cancel(); pettingWork = nil
        mascot.lookAhead(after: 0.25)
    }

    /// A second of the pointer resting on it brings out the hearts, at most
    /// once in a while. One work item waits per pat, nothing ticks.
    private func notePetting(at point: CGPoint) {
        let center = mascot.root.position
        let reach = mascot.size / 2 + 3
        guard abs(point.x - center.x) <= reach, abs(point.y - center.y) <= reach, !mascot.isVisiting else {
            pettingWork?.cancel(); pettingWork = nil
            return
        }
        guard pettingWork == nil,
              CACurrentMediaTime() - lastPetting > NotchMascotReactionGate.repeatInterval else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pettingWork = nil
            self.lastPetting = CACurrentMediaTime()
            self.mascot.react(.love, lift: 0)
            // A soft tick under a finger on the trackpad, as the hearts come.
            if NotchSupport.usesHapticFeedback() {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        }
        pettingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// Plays a reaction the island published, once, and only while it is
    /// fresh: a strip drawn after its moment, as the island closes, keeps still.
    func react(_ event: NotchMascotReactionEvent?, lift: CGFloat) {
        guard let event, event.id != playedReaction else { return }
        playedReaction = event.id
        guard window != nil else { waitingReaction = (event, lift); return }
        playReaction(event, lift: lift)
    }

    private func playReaction(_ event: NotchMascotReactionEvent, lift: CGFloat) {
        guard CACurrentMediaTime() - event.start < 1.5, !mascot.isVisiting else { return }
        mascot.react(event.reaction, lift: lift, sign: .some(event.sign))
    }

    /// Moves come only while the pointer moves over it: nothing runs while
    /// it rests, and each look is one short animation from where the eyes are.
    private func follow(_ event: NSEvent) {
        guard !mascot.isVisiting else { return }
        let point = convert(event.locationInWindow, from: nil)
        mascot.attend(to: NotchMascotSupport.pointerGaze(from: mascot.root.position, to: point, size: mascot.size))
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let size = faceSlot.map { NotchMascotSupport.faceSize(slot: $0, scale: backingScale) } ?? mascot.size
        mascot.configure(look: mascot.look, size: size, contentsScale: backingScale)
        applyPlacement()
    }

    /// Pixels a point takes on the display it shows on.
    var backingScale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    private var isOnScreen: Bool {
        !isHiddenOrHasHiddenAncestor && window?.isVisible == true
            && window?.occlusionState.contains(.visible) == true
    }

    private func syncIdling() {
        mascot.setIdles(idlesWhenVisible, visible: isOnScreen)
    }

    /// Draws it with its square `size` points.
    func configure(look: NotchMascotLook, size: CGFloat, mood: NotchMascotMood, idles: Bool,
                   reduceMotion: Bool, animated: Bool) {
        mascot.reduceMotion = reduceMotion
        let drawn = mascot.size
        mascot.configure(look: look, size: size, contentsScale: backingScale)
        if mascot.size != drawn { applyPlacement() }
        if mood != requestedMood {
            requestedMood = mood
            mascot.setMood(mood, animated: animated && window != nil)
        }
        idlesWhenVisible = idles
        syncIdling()
    }

    /// Draws it on its own in a slot `slot` points tall: its square as large
    /// as whole pixels a cell allow, its cells on whole pixels.
    func configure(look: NotchMascotLook, slot: CGFloat, mood: NotchMascotMood, idles: Bool,
                   reduceMotion: Bool, animated: Bool) {
        faceSlot = slot
        configure(look: look, size: NotchMascotSupport.faceSize(slot: slot, scale: backingScale), mood: mood,
                  idles: idles, reduceMotion: reduceMotion, animated: animated)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        applyPlacement()
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        applyPlacement()
    }

    /// Grows or shrinks it about the middle of this view, as from one size
    /// of it to another.
    func scale(from start: CGFloat, to end: CGFloat, duration: CFTimeInterval,
               timing: CAMediaTimingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.removeAnimation(forKey: "scale")
        stage.transform = CATransform3DMakeScale(end, end, 1)
        if duration > 0, start != end, !mascot.reduceMotion {
            let grow = CABasicAnimation(keyPath: "transform")
            grow.fromValue = NSValue(caTransform3D: CATransform3DMakeScale(start, start, 1))
            grow.toValue = NSValue(caTransform3D: CATransform3DMakeScale(end, end, 1))
            grow.duration = duration
            grow.timingFunction = timing
            stage.add(grow, forKey: "scale")
        }
        CATransaction.commit()
    }

    /// Where it stands, its square's center in this view or nil for the
    /// middle, and where it can be seen: nil everywhere, or only inside `visible`.
    func place(at center: CGPoint?, visible: [CGRect]?) {
        placement = (center, visible)
        applyPlacement()
    }

    /// What to add to where it stands so the corner of its grid, and so every
    /// cell, lands on the display's own pixels wherever the island has put
    /// this view: less than a pixel either way.
    private func pixelShift(for center: CGPoint) -> CGPoint {
        guard window != nil, mascot.size > 0 else { return .zero }
        let corner = mascot.gridInset + mascot.size / 2
        let grid = CGRect(x: center.x - corner, y: center.y - corner, width: 1, height: 1)
        let aligned = backingAlignedRect(grid, options: [.alignMinXNearest, .alignMinYNearest,
                                                         .alignWidthNearest, .alignHeightNearest])
        let shift = CGPoint(x: aligned.minX - grid.minX, y: aligned.minY - grid.minY)
        // A view out of step with the display, mid-animation, is nudged no further.
        return abs(shift.x) <= 1 && abs(shift.y) <= 1 ? shift : .zero
    }

    private func applyPlacement() {
        let placed = placement.center ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let shift = pixelShift(for: placed)
        let center = CGPoint(x: placed.x + shift.x, y: placed.y + shift.y)
        let visible = placement.visible
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Bounds and position rather than a frame, which a scaled stage has none of.
        stage.bounds = CGRect(origin: .zero, size: bounds.size)
        stage.position = CGPoint(x: bounds.midX, y: bounds.midY)
        if mascot.root.position != center { mascot.root.position = center }
        if let visible {
            let path = CGMutablePath()
            visible.forEach { path.addRect($0) }
            visibilityMask.path = path
            if stage.mask !== visibilityMask { stage.mask = visibilityMask }
        } else if stage.mask != nil {
            stage.mask = nil
        }
        CATransaction.commit()
    }

    func play(_ cue: NotchMascotCue, id: Int) {
        guard id != lastCueID else { return }
        lastCueID = id
        guard window != nil else { return }
        mascot.play(cue)
    }

    /// Plays `visit` once. A cameo's reaction plays as it lands, `lift`
    /// being how high a hop may take it there.
    func playVisit(_ visit: NotchMascotVisit?, path: @autoclosure () -> NotchMascotPath, baseline: CGFloat,
                   stand: CGPoint, lift: CGFloat) {
        // Where it stands still on the way, its cells land on the screen's pixels too.
        let shift = pixelShift(for: stand)
        guard let visit else {
            // Ended early while it stands in its place, as when what it
            // reacted over went away: it stays there rather than leave.
            if mascot.isVisiting, mascot.stands(at: stand, shift: shift) { mascot.endVisit() }
            else if !mascot.isVisiting { mascot.clearFinishedVisit() }
            return
        }
        guard visit.id != playedVisit else { return }
        playedVisit = visit.id
        cameoWork?.cancel(); cameoWork = nil
        mascot.wake(animated: false)
        mascot.playVisit(path(), greeting: visit.greeting, baseline: baseline, stand: stand, start: visit.start,
                         holdsEnd: visit.kind.endsOutOfSight, shift: shift)
        guard let reaction = visit.kind.reaction else { return }
        // A strip drawn again after it landed picks the visit up there, and
        // does not play the reaction late. Lingering, it is already there.
        let arrival = visit.kind.lingers ? 0 : NotchMascotMotion.cameoArrival
        let wait = visit.start + arrival - CACurrentMediaTime()
        guard wait > -0.2 else { return }
        let sign = visit.kind.sign
        let work = DispatchWorkItem { [weak self] in
            self?.cameoWork = nil
            self?.mascot.react(reaction, lift: lift, sign: .some(sign))
        }
        cameoWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, wait), execute: work)
    }
}

/// The companion on its own, its square centred in its frame: a notice's
/// mark, the Command Bar's face and the pictures in Settings. `size` is the
/// square it may take; it draws as large as whole pixels a cell allow.
struct NotchMascotView: NSViewRepresentable {
    var look: NotchMascotLook
    var mood: NotchMascotMood = .idle
    var size: CGFloat
    var idles = true
    /// A one-off motion, played whenever `cueID` changes.
    var cue: NotchMascotCue? = nil
    var cueID = 0
    /// Its eyes follow a file being dragged toward the island.
    var followsDrag = false
    /// A reaction it plays once, as it first shows: a notice's.
    var reaction: NotchMascotReaction? = nil
    /// Room over its figure in what holds it, for its hops: nil where
    /// nothing is above it.
    var headroom: CGFloat? = nil

    func makeNSView(context: Context) -> NotchMascotHostView {
        let view = NotchMascotHostView(frame: CGRect(x: 0, y: 0, width: size, height: size))
        view.followsDrag = followsDrag
        view.configure(look: look, slot: size, mood: mood, idles: idles,
                       reduceMotion: context.environment.accessibilityReduceMotion, animated: false)
        view.mascot.headroom = headroom ?? .infinity
        if let reaction {
            // Small in a notice, it hops a little higher for its size to read.
            view.react(NotchMascotReactionEvent(id: UUID(), reaction: reaction, start: CACurrentMediaTime()),
                       lift: size * 0.32)
        }
        return view
    }

    func updateNSView(_ view: NotchMascotHostView, context: Context) {
        view.configure(look: look, slot: size, mood: mood, idles: idles,
                       reduceMotion: context.environment.accessibilityReduceMotion, animated: true)
        view.mascot.headroom = headroom ?? .infinity
        view.place(at: nil, visible: nil)
        if let cue { view.play(cue, id: cueID) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NotchMascotHostView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? size, height: proposal.height ?? size)
    }
}

/// The companion in a closed strip: resting beside the camera, or strolling
/// through on a visit. It is hidden behind the camera as it passes.
struct NotchMascotTrackView: NSViewRepresentable {
    var look: NotchMascotLook
    var track: NotchMascotTrack
    /// Whether it stands at its resting place, or only comes for the visit.
    var rests: Bool
    var visit: NotchMascotVisit?
    /// The face it keeps at rest: wide awake while Keep Awake holds the Mac up.
    var mood: NotchMascotMood = .idle
    var reaction: NotchMascotReactionEvent?
    /// Switched off, the Settings preview shows it asleep: eyes shut, no
    /// blinking, and no eyes for the pointer.
    var awake = true
    /// It rests in the closed island and fades out early as an activity takes its place.
    var yieldsToActivities = false

    func makeNSView(context: Context) -> NotchMascotHostView {
        NotchMascotHostView(frame: CGRect(x: 0, y: 0, width: track.width, height: track.height))
    }

    func updateNSView(_ view: NotchMascotHostView, context: Context) {
        view.mascot.headroom = track.headroom
        // Signs show beside its head away from the camera, where its place has room for them.
        view.mascot.showsSigns = track.signSide != 0
        view.mascot.signSide = track.signSide == 0 ? 1 : track.signSide
        view.configure(look: look, size: track.size, mood: awake ? mood : .sleepy, idles: rests && awake,
                       reduceMotion: context.environment.accessibilityReduceMotion, animated: true)
        // Switched off in the Settings preview, it sleeps with its z's drifting up.
        view.mascot.setSnoring(!awake && rests)
        // Off stage at the far end once a visit is over, so nothing jumps
        // when its last frame hands back to where it stands.
        let x = rests ? track.rest : track.mirrored ? -track.size * 2 : track.width + track.size * 2
        var visible: [CGRect]?
        if let hidden = track.hidden {
            visible = [CGRect(x: -track.size * 3, y: -track.height, width: hidden.lowerBound + track.size * 3,
                              height: track.height * 3),
                       CGRect(x: hidden.upperBound, y: -track.height, width: track.width - hidden.upperBound + track.size * 3,
                              height: track.height * 3)]
        }
        view.place(at: CGPoint(x: x, y: track.baseline), visible: visible)
        view.followsPointer = rests && awake
        view.yieldsToActivities = yieldsToActivities
        // A countdown is watched from the camera's left whatever the side.
        let stand = visit?.kind.watchesTimer == true ? track.leftSide.rest : track.rest
        view.playVisit(visit, path: NotchMascotMotion.path(for: visit?.kind ?? .pass, on: track),
                       baseline: track.baseline, stand: CGPoint(x: stand, y: track.baseline),
                       lift: track.hop(0.22))
        if rests { view.react(reaction, lift: track.hop(0.22)) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NotchMascotHostView, context: Context) -> CGSize? {
        CGSize(width: track.width, height: track.height)
    }
}

/// The companion over an activity's closed strip, which steps aside while
/// it visits or comes out to react. `track` is nil when the strip has no
/// room for it.
struct NotchMascotActivityVisit: ViewModifier {
    @ObservedObject var service: NotchService
    let track: NotchMascotTrack?
    /// The island's own strip, the only one that names its song.
    var ownStrip = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // A lap or a homecoming ends where it rests, which an activity's
        // strip has no place for, so only what ends out of sight comes over it.
        // A countdown is watched from beside a camera; a capsule copy has
        // none, and stepping its timer aside there would only blank it.
        let visit = track == nil ? nil : service.mascotVisit.flatMap {
            $0.kind.endsOutOfSight && !($0.kind.watchesTimer && track?.hidden == nil) ? $0 : nil
        }
        // Reacting or watching a countdown beside a camera, it covers only
        // the wing it stands in, as the black of the closed island, and the
        // other side stays in view. A capsule has no wings, so what it shows
        // steps aside instead.
        let hidden = track?.hidden
        let ownWing = visit?.kind.takesOnlyItsWing == true && hidden != nil
        let stepsAside = visit != nil && service.mascotStepsAside && !ownWing
        // A countdown is watched from the camera's left whatever the side.
        let rightWing = track?.mirrored == true && visit?.kind.watchesTimer == false
        // Beside a strip naming its song, the black starts where the words
        // end, which the cover's inset leaves less room before than spacing.
        let clearance = ownStrip && !rightWing && service.namedMusicWings != nil
            ? max(0, NotchMusicStripLayout.coverInset(service.compactActivityGeometry) - NotchMusicStripLayout.spacing) : 0
        content
            .opacity(stepsAside ? 0 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: stepsAside)
            .overlay(alignment: .top) {
                // Handed back with the strip, halfway home, so what it covered
                // returns as it goes behind the camera. Laid out on the
                // companion's own track, which stays on the camera however far
                // a strip reaches to one side.
                if ownWing, service.mascotStepsAside, let track, let hidden {
                    Color.black
                        .frame(width: rightWing ? track.width - hidden.upperBound : max(0, hidden.lowerBound - clearance),
                               height: track.height)
                        .offset(x: rightWing ? hidden.upperBound : clearance)
                        .frame(width: track.width, alignment: .leading)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: ownWing && service.mascotStepsAside)
            .overlay(alignment: .top) {
                if let track, let visit {
                    NotchMascotTrackView(look: NotchMascotSupport.look(), track: track, rests: false, visit: visit,
                                         mood: service.mascotRestingMood)
                        .frame(width: track.width, height: track.height)
                        .allowsHitTesting(false)
                }
            }
    }
}
