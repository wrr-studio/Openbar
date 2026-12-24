// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import AppKit
import QuartzCore

/// The string of lights as layers: the cord, then each bulb with its glow,
/// which also falls on the island's black (festive/lightsPainter.ts). Every
/// colour's bulb is drawn once, and a frame only moves and fades those
/// pictures. Points run down from the island's top left.
final class FestiveLightsLayer: CALayer {
    private let glows = CALayer()
    private let cord = CAShapeLayer()
    private let glass = CALayer()
    private var bulbs: [Int: Bulb] = [:]
    private var points: [CGPoint] = []

    override init() {
        super.init()
        cord.fillColor = nil
        cord.strokeColor = CGColor(srgbRed: 38 / 255, green: 66 / 255, blue: 50 / 255, alpha: 1)
        cord.lineWidth = 1.1
        cord.lineJoin = .round
        cord.lineCap = .round
        [glows, cord, glass].forEach(addSublayer)
    }

    /// Core Animation copies a layer for its presentation this way.
    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// One bulb: its glow, and its glass unlit with the lit one over it. The
    /// second of each pair is the colour that says something, laid over its own.
    private final class Bulb {
        let glows = [CALayer(), CALayer()]
        let glass = CALayer()
        let parts = (0..<4).map { _ in CALayer() }
        var shown: [Int] = []

        init() {
            for layer in glows { layer.bounds.size = CGSize(width: Pictures.glowBox, height: Pictures.glowBox) }
            glass.bounds.size = Pictures.glassBox
            glass.anchorPoint = CGPoint(x: Pictures.hook.x / Pictures.glassBox.width, y: Pictures.hook.y / Pictures.glassBox.height)
            for part in parts {
                part.frame = CGRect(origin: .zero, size: Pictures.glassBox)
                glass.addSublayer(part)
            }
        }
    }

    /// Draws `string` as it looks at `moment`, for a display of `scale`.
    func show(_ string: FestiveLights.LightString, at moment: FestiveLights.Moment, scale: CGFloat) {
        let pictures = Pictures.at(scale: scale)
        CATransaction.still {
            if points != string.cord {
                points = string.cord
                let path = CGMutablePath()
                path.addLines(between: points)
                cord.path = path
            }
            let gone = Set(bulbs.keys).subtracting(string.bulbs.map(\.index))
            for index in gone {
                bulbs[index]?.glows.forEach { $0.removeFromSuperlayer() }
                bulbs[index]?.glass.removeFromSuperlayer()
                bulbs[index] = nil
            }
            for bulb in string.bulbs { show(bulb, FestiveLights.look(bulb, half: string.half, at: moment), pictures) }
        }
    }

    private func show(_ bulb: FestiveLights.Bulb, _ look: FestiveLights.Look, _ pictures: Pictures) {
        let node = bulbs[bulb.index] ?? {
            let node = Bulb()
            node.glows.forEach(glows.addSublayer)
            glass.addSublayer(node.glass)
            bulbs[bulb.index] = node
            return node
        }()
        let count = FestiveLights.colors.count
        let over = look.over == nil || look.share <= 0.01 ? nil : look.over == FestiveLights.amber ? count : count + 1
        let share = over == nil ? 0 : look.share
        let shown = [look.own, over ?? -1, pictures.id]
        if node.shown != shown {
            node.shown = shown
            for (place, color) in [look.own, over].enumerated() {
                node.glows[place].contents = color.flatMap { pictures.glow[$0] }
                node.parts[place].contents = color.flatMap { pictures.unlit[$0] }
                node.parts[place + 2].contents = color.flatMap { pictures.lit[$0] }
            }
        }
        let size = (0.68 + 0.32 * look.level) * bulb.scale
        for (glow, level) in zip(node.glows, [look.level * (1 - share), look.level * share]) {
            glow.opacity = Float(level)
            glow.position = CGPoint(x: bulb.middle.x + bulb.direction.dx * 1.2, y: bulb.middle.y + bulb.direction.dy * 1.2)
            glow.setAffineTransform(CGAffineTransform(scaleX: size, y: size))
        }
        for (part, level) in zip(node.parts, [1, share, look.level * (1 - share), look.level * share]) {
            part.opacity = Float(level)
        }
        // Down the bulb's own axis: +y is where it points.
        let (dx, dy) = (bulb.direction.dx * bulb.scale, bulb.direction.dy * bulb.scale)
        node.glass.position = bulb.hook
        node.glass.setAffineTransform(CGAffineTransform(a: dy, b: -dx, c: dx, d: dy, tx: 0, ty: 0))
    }
}

/// A picture of each colour's glow, and of its bulb unlit and lit.
private struct Pictures {
    static let glowBox = (FestiveLights.glow * 2.2).rounded(.up) + 2
    static let glassBox = CGSize(width: 8, height: 10)
    /// Where in its box a bulb hangs from.
    static let hook = CGPoint(x: 4, y: 1.5)
    private static var made: [Int: Pictures] = [:]

    let id: Int
    let glow, unlit, lit: [CGImage?]

    /// Drawn larger than shown, so bulbs stay sharp however they lean.
    static func at(scale: CGFloat) -> Pictures {
        let finer = max(1, scale) * 2, id = Int((finer * 100).rounded())
        if let pictures = made[id] { return pictures }
        let colors = FestiveLights.colors + [FestiveLights.amber, FestiveLights.finished]
        let glow = CGSize(width: glowBox, height: glowBox)
        let pictures = Pictures(
            id: id,
            glow: colors.map { color in
                picture(glow, finer) { drawGlow($0, color, middle: CGPoint(x: glowBox / 2, y: glowBox / 2)) }
            },
            unlit: colors.map { color in picture(glassBox, finer) { drawGlass($0, color, on: false) } },
            lit: colors.map { color in picture(glassBox, finer) { drawGlass($0, color, on: true) } })
        made[id] = pictures
        return pictures
    }

    /// Draws with points running down from the top left.
    private static func picture(_ size: CGSize, _ scale: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        draw(context)
        return context.makeImage()
    }

    private static func drawGlow(_ context: CGContext, _ color: FestiveColor, middle: CGPoint) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let light = CGGradient(colorsSpace: space, colors: [color.cgColor(0.5), color.cgColor(0.2), color.cgColor(0)] as CFArray,
                                     locations: [0, 0.35, 1]) else { return }
        context.drawRadialGradient(light, startCenter: middle, startRadius: 0, endCenter: middle,
                                   endRadius: FestiveLights.glow * 1.1, options: [])
    }

    /// Unlit glass keeps its colour, deep; lit, its heart is nearly white.
    private static func drawGlass(_ context: CGContext, _ color: FestiveColor, on: Bool) {
        let white = FestiveColor(255, 255, 255)
        let top: CGFloat = 1.1, half = FestiveLights.bulbSize.width / 2, length = FestiveLights.bulbSize.height
        context.translateBy(x: hook.x, y: hook.y)
        if !on {
            context.setFillColor(FestiveColor(24, 44, 33).cgColor())
            context.fill(CGRect(x: -1.15, y: -0.5, width: 2.3, height: 1.9))
        }
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * half, y: top + y) }
        let path = CGMutablePath()
        path.move(to: point(0, -0.2))
        path.addCurve(to: point(0.98, length * 0.62), control1: point(0.8, -0.2), control2: point(1.12, length * 0.38))
        path.addCurve(to: point(0, length), control1: point(0.8, length * 0.92), control2: point(0.34, length))
        path.addCurve(to: point(-0.98, length * 0.62), control1: point(-0.34, length), control2: point(-0.8, length * 0.92))
        path.addCurve(to: point(0, -0.2), control1: point(-1.12, length * 0.38), control2: point(-0.8, -0.2))
        context.addPath(path)
        context.setFillColor((on ? color : FestiveColor(0, 0, 0).mixed(with: color, 0.34)).cgColor())
        context.fillPath()
        func dot(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, turn: CGFloat, _ paint: CGColor) {
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.rotate(by: turn)
            context.setFillColor(paint)
            context.fillEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
            context.restoreGState()
        }
        if on { dot(0, top + length * 0.58, half * 0.5, length * 0.24, turn: 0, color.mixed(with: white, 0.72).cgColor(0.72)) }
        dot(-half * 0.42, top + length * 0.34, 0.42, 0.85, turn: 0.3, white.cgColor(on ? 0.65 : 0.3))
    }
}
