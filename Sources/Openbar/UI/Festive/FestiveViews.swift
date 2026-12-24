// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import SwiftUI

/// A Santa hat on what stands still: the app's mark, an empty page's glyph
/// (festive/SantaHat.tsx). The figures that move wear their own.
private struct FestiveHatWorn: ViewModifier {
    /// The hat's width in widths of the view, and where in it the hat's middle goes.
    let width: CGFloat
    let middle: UnitPoint
    let tilt: Double
    @ObservedObject private var festive = FestiveService.shared

    /// Large, so it stays sharp on the badge and smooth in the smallest mark.
    private static let hat = FestiveHat.picture.enlarged(by: 8).image

    func body(content: Content) -> some View {
        content.overlay {
            if festive.parts.outfits, let hat = Self.hat {
                GeometryReader { proxy in
                    let wide = proxy.size.width * width
                    Image(decorative: hat, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .frame(width: wide, height: wide * CGFloat(hat.height) / CGFloat(hat.width))
                        .rotationEffect(.degrees(tilt))
                        .position(x: proxy.size.width * middle.x, y: proxy.size.height * middle.y)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
    }
}

/// Snow on a round button beside the open island. It lies inside the circle,
/// so the button's shape stays the same, slides off when the pointer comes
/// and is back a while later (festive/SnowCap.tsx).
private struct FestiveSnowCapWorn: ViewModifier {
    let size: CGFloat
    let seed: Int
    let slidesLeft: Bool
    @ObservedObject private var festive = FestiveService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    @State private var bare = false

    /// How long a button stays bare after the pointer left.
    private static let backAfter = Duration.seconds(20)

    func body(content: Content) -> some View {
        content
            .overlay {
                if festive.parts.snow {
                    snow
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .onHover {
                hovered = $0
                if $0 { bare = true }
            }
            .task(id: hovered) {
                guard bare, !hovered, (try? await Task.sleep(for: Self.backAfter)) != nil else { return }
                bare = false
            }
    }

    private var snow: some View {
        let turn = slidesLeft ? -1.0 : 1, slides = bare && !reduceMotion
        return Canvas { context, _ in
            for cell in FestiveSnowCap.cells(size: size, seed: seed) {
                context.fill(Path(CGRect(x: cell.x, y: cell.y, width: FestiveSnow.cell, height: FestiveSnow.cell)),
                             with: .color(cell.shade.color), style: FillStyle(antialiased: false))
            }
        }
        .opacity(bare ? 0 : 1)
        .animation(reduceMotion ? .easeInOut(duration: 0.2)
                   : bare ? .easeIn(duration: 0.2).delay(0.22) : .easeOut(duration: 0.5), value: bare)
        .rotationEffect(.degrees(slides ? 14 * turn : 0), anchor: slidesLeft ? .topTrailing : .topLeading)
        .offset(x: slides ? 9 * turn : 0, y: slides ? 26 : 0)
        .animation(reduceMotion ? nil : bare ? .timingCurve(0.5, 0, 0.9, 0.6, duration: 0.42)
                   : .timingCurve(0.22, 0.74, 0.28, 1, duration: 0.7), value: bare)
    }
}

private extension FestiveSnowCap.Shade {
    var color: Color {
        switch self {
        case .top: Color(FestivePixels.snow)
        case .middle: Color(FestivePixels.snowMiddle)
        case .low: Color(FestivePixels.snowLow)
        }
    }
}

extension Color {
    init(_ color: FestiveColor) {
        self.init(.sRGB, red: color.red / 255, green: color.green / 255, blue: color.blue / 255)
    }
}

extension View {
    /// Wears a Santa hat while the winter outfits are on.
    func festiveHat(width: CGFloat, middle: UnitPoint, tilt: Double) -> some View {
        modifier(FestiveHatWorn(width: width, middle: middle, tilt: tilt))
    }

    /// The hat on an empty page's glyph.
    func festiveGlyphHat() -> some View {
        festiveHat(width: 0.375, middle: UnitPoint(x: 0.22, y: 0.1), tilt: -16)
    }

    /// Wears snow while the snow is on.
    func festiveSnowCap(size: CGFloat, seed: Int, slidesLeft: Bool) -> some View {
        modifier(FestiveSnowCapWorn(size: size, seed: seed, slidesLeft: slidesLeft))
    }
}
