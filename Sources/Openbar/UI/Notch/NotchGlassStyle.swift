// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The section tile style a preview asks for, ahead of the saved one.
/// Settings draws the Classic and the Edge Light gallery side by side
/// whatever is chosen.
private struct NotchIslandStyleOverrideKey: EnvironmentKey {
    static let defaultValue: NotchIslandStyle? = nil
}

extension EnvironmentValues {
    var notchIslandStyleOverride: NotchIslandStyle? {
        get { self[NotchIslandStyleOverrideKey.self] }
        set { self[NotchIslandStyleOverrideKey.self] = newValue }
    }
}

/// The section tile style in force for a view: a preview's own, else the saved one.
struct NotchIslandLook: DynamicProperty {
    @AppStorage(DefaultsKey.notchIslandStyle) private var stored = NotchIslandStyle.standard.rawValue
    @AppStorage(DefaultsKey.notchLiquidGlassEnabled) private var liquidGlass = false
    @Environment(\.notchIslandStyleOverride) private var override
    @Environment(\.notchGlassSurface) private var glassSurface
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var style: NotchIslandStyle { override ?? NotchIslandStyle(stored: stored) }

    /// macOS 26's Liquid Glass draws the island and its cards. Edge Light
    /// tiles then rest on the cards' own quiet plate, which already has an
    /// edge, and light up only under the pointer or the keyboard.
    var liquidGlassIsland: Bool {
        if glassSurface { return true }
#if compiler(>=6.2)
        if #available(macOS 26, *), liquidGlass, !reduceTransparency { return true }
#endif
        return false
    }
}

/// The Edge Light tile recipe (stored as "glass"), shared with Windows and
/// Linux (windows/src/island/views/section-tiles.css): a bare icon under a
/// thin rim lit from above, which lights up near the pointer. It dresses the
/// section gallery's tiles only; the rest of the island keeps its own cards.
enum NotchGlass {
    /// #f8f5f5, the colour of an Edge Light tile's icon and name.
    static let light = Color(.sRGB, red: 0.973, green: 0.961, blue: 0.961, opacity: 1)
    /// An icon at rest; under the pointer, the keyboard or open it is white.
    static let restingIcon = 0.78
    /// The rim at rest: this white, faded out downwards, at half strength.
    static let rimStroke = 0.42
    static let rimOpacity = 0.5
    /// The rim near the pointer, and all of it under the keyboard.
    static let lightStroke = 0.75
    static let contrastStroke = 0.85
    /// How far from the pointer the rim still catches its light.
    static let lightRadius: CGFloat = 70
    static let lightReach = 0.75
    static let fade = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)
    /// The visible tile sits this far inside its cell, so neighbours read apart.
    static let tileInset = EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4)
    static let labeledTileInset = EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
    /// A tile without names rounds by this share of its shorter side.
    static let tileRoundness: CGFloat = 0.36
    /// A tile with names and shortcuts keeps more of its corners for text.
    static let labeledTileRadius: CGFloat = 22
    static let pressScale: CGFloat = 0.959
}

/// A rounded rectangle whose corner is a share of its shorter side, or a
/// fixed radius. CSS's `border-radius: 36%` is per axis and would make an
/// ellipse of a wide tile; Windows and Linux round by 36 % of the shorter
/// side too, so both draw the same squircle.
struct NotchTileShape: InsettableShape {
    var roundness: CGFloat? = NotchGlass.tileRoundness
    var radius: CGFloat = NotchGlass.labeledTileRadius
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let frame = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard frame.width > 0, frame.height > 0 else { return Path() }
        let corner = roundness.map { min(frame.width, frame.height) * $0 } ?? radius
        return RoundedRectangle(cornerRadius: min(corner, min(frame.width, frame.height) / 2), style: .continuous)
            .path(in: frame)
    }

    func inset(by amount: CGFloat) -> NotchTileShape {
        var shape = self
        shape.insetAmount += amount
        return shape
    }
}

/// The rim of an Edge Light tile. At rest it is brightest along the top and
/// gone two thirds of the way down. The pointer lights only the part near it,
/// and that light follows it; the keyboard has no pointer to follow, so it
/// lights the whole rim. Increase Contrast draws the resting rim all round
/// and the keyboard's thicker.
struct NotchEdgeLight<S: InsettableShape>: View {
    let shape: S
    /// The pointer in the rim's own points. It stays where it left, so the
    /// light fades out there instead of jumping.
    let pointer: CGPoint
    let pointed: Bool
    let highlighted: Bool
    /// Off on a Liquid Glass island, whose plate has an edge of its own.
    let resting: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if resting { rim }
            GeometryReader { proxy in
                shape.strokeBorder(.white.opacity(NotchGlass.lightStroke), lineWidth: 1)
                    .mask(Self.light(at: pointer, in: proxy.size))
            }
            // The fade is the opacity's alone: the light itself keeps up with
            // the pointer and never glides over from where it last was.
            .animation(NotchGlass.fade) { $0.opacity(pointed && !highlighted ? 1 : 0) }
            shape.strokeBorder(.white.opacity(contrast == .increased ? NotchGlass.contrastStroke : NotchGlass.lightStroke),
                               lineWidth: contrast == .increased ? 2 : 1)
                .animation(NotchGlass.fade) { $0.opacity(highlighted ? 1 : 0) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var rim: some View {
        if contrast == .increased {
            shape.strokeBorder(.white.opacity(0.5), lineWidth: 1)
        } else {
            shape.strokeBorder(.white.opacity(NotchGlass.rimStroke), lineWidth: 1)
                .mask(LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black.opacity(0.35), location: 0.3),
                    .init(color: .black.opacity(0.08), location: 0.52),
                    .init(color: .clear, location: 0.66),
                ], startPoint: .top, endPoint: .bottom))
                .opacity(NotchGlass.rimOpacity)
        }
    }

    private static func light(at point: CGPoint, in size: CGSize) -> RadialGradient {
        RadialGradient(stops: [.init(color: .black, location: 0), .init(color: .clear, location: NotchGlass.lightReach)],
                       center: UnitPoint(x: point.x / max(size.width, 1), y: point.y / max(size.height, 1)),
                       startRadius: 0, endRadius: NotchGlass.lightRadius)
    }
}

/// An Edge Light tile keeps its size under the pointer, where its rim lights
/// up instead, and dips when pressed, without the lift and wash of the
/// island's other buttons.
struct NotchGlassTileButtonStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? NotchGlass.pressScale : 1)
            .opacity(enabled ? 1 : 0.4)
            .animation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: configuration.isPressed ? 0.15 : 0.26),
                       value: configuration.isPressed)
            .onHover {
                hovered = $0
                if enabled { ($0 ? NSCursor.pointingHand : NSCursor.arrow).set() }
            }
            .onDisappear { if hovered { NSCursor.arrow.set() } }
    }
}
