// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// One destination of the section gallery, in either section tile style, with or
/// without its name and shortcut. The island and the style previews in
/// Settings draw the same face (windows/src/island/views/SectionTileFace.tsx).
///
/// Everything a tile shows stays inside the shape that is seen: Glass, named
/// Edge Light in Settings, draws its rim a little inside the cell, keeps six points above the icon and
/// below the shortcut, and lets a long name take two lines or shrink before
/// it would reach the rounded edge. Classic marks the open section with a
/// check in its corner, Glass with a short bar on the rim's bottom edge.
struct NotchSectionTileFace: View {
    let module: NotchModule
    let title: String
    let shortcut: String
    let style: NotchIslandStyle
    let showsLabels: Bool
    var highlighted = false
    var current = false
    /// Whether a Glass tile wears its rim at rest. Off while macOS 26's
    /// Liquid Glass draws the island: the tile then sits on the same quiet
    /// plate as every card there, and still lights up under the pointer.
    var lit = true
    /// Where the pointer is over a Glass tile, in its rim's own points.
    @State private var pointer = CGPoint.zero
    @State private var pointed = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        switch style {
        case .classic: classic
        case .glass: glass
        }
    }

    // MARK: Classic, the island's original flat card

    private var classic: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Group {
            if showsLabels {
                VStack(spacing: 6) {
                    icon(size: 22).frame(width: 25, height: 25)
                    titleText.frame(height: 27)
                    shortcutText
                }
            } else {
                icon(size: 28).frame(width: 32, height: 32)
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(highlighted ? 0.12 : 0.045), in: shape)
        .festiveCard(cornerRadius: 16)
        .overlay {
            shape.strokeBorder(.white.opacity(highlighted ? 0.55 : contrast == .increased ? 0.4 : 0.04), lineWidth: 1)
        }
        .overlay(alignment: .topTrailing) { check.padding(7) }
        .contentShape(shape)
    }

    // MARK: Glass, the Edge Light tile shared with Windows and Linux

    private var glassShape: NotchTileShape {
        showsLabels ? NotchTileShape(roundness: nil, radius: NotchGlass.labeledTileRadius) : NotchTileShape()
    }

    private var glass: some View {
        let shape = glassShape
        let inset = showsLabels ? NotchGlass.labeledTileInset : NotchGlass.tileInset
        return Group {
            if showsLabels {
                VStack(spacing: 0) {
                    // Tall glyphs, such as the clipboard's, reach well past
                    // their line; at 20 pt they still clear the top by six.
                    icon(size: 20).frame(width: 28, height: 26)
                    titleText.frame(height: 27).padding(.top, 3)
                    shortcutText.padding(.top, 1)
                }
            } else {
                icon(size: 28).frame(width: 32, height: 32)
            }
        }
        // Six points clear of the rim on every side, nine under a
        // shortcut so the open section's bar has room below it.
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, showsLabels ? 9 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                if !lit {
                    // NotchControlSurface's plate on a Liquid Glass island.
                    shape.fill(.white.opacity(0.045))
                    shape.strokeBorder(.white.opacity(0.065), lineWidth: 0.5)
                }
                NotchEdgeLight(shape: shape, pointer: pointer, pointed: pointed, highlighted: highlighted, resting: lit)
            }
        }
        .festiveCard(cornerRadius: NotchGlass.labeledTileRadius)
        // The open section's mark sits on the rim's bottom edge, under the
        // icon or the shortcut: the corners curve away, and a badge at the
        // icon's corner runs into strokes such as Agents' sparkles.
        .overlay(alignment: .bottom) { currentBar.padding(.bottom, 5) }
        // Names take the cell's full height, so the icon keeps its distance
        // from the top edge; the tiles still read apart across the gaps.
        .padding(inset)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                pointer = CGPoint(x: point.x - inset.leading, y: point.y - inset.top)
                pointed = true
            case .ended:
                pointed = false
            }
        }
    }

    // MARK: Parts

    private func icon(size: CGFloat) -> some View {
        SymbolImage(module.symbol)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(style == .glass ? glassIconColor : Self.tint(for: module))
            .animation(style == .glass ? NotchGlass.fade : nil, value: glassIconColor)
            .accessibilityHidden(true)
    }

    /// The icon brightens with the rim, and stays bright on the open section.
    private var glassIconColor: Color {
        pointed || highlighted || current ? .white : NotchGlass.light.opacity(NotchGlass.restingIcon)
    }

    @ViewBuilder private var titleText: some View {
        if showsLabels {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(style == .glass ? NotchGlass.light : .white)
                .lineLimit(2)
                // Classic keeps its own measure; a Glass tile has less room.
                .minimumScaleFactor(style == .glass ? 0.75 : 0.85)
                .allowsTightening(true)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    private var shortcutText: some View {
        Text(shortcut)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.6))
            .lineLimit(1)
    }

    @ViewBuilder private var check: some View {
        if current {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
        }
    }

    /// Glass's mark of the open section, as on Windows and Linux
    /// (`.n-tile-mark`): a short bar, 85 % white, solid with more contrast.
    @ViewBuilder private var currentBar: some View {
        if current {
            RoundedRectangle(cornerRadius: 1)
                .fill(.white.opacity(contrast == .increased ? 1 : 0.85))
                .frame(width: 14, height: 3)
                .accessibilityHidden(true)
        }
    }

    /// Classic keeps a few sections in their own colours; Glass draws every
    /// icon in one light.
    static func tint(for module: NotchModule) -> Color {
        switch module {
        case .music: return .pink
        case .calendar: return .red
        case .timer: return .orange
        default: return .white.opacity(0.85)
        }
    }
}

/// Classic tiles keep the island's wash under the pointer; Glass tiles light
/// their rim and dip when pressed instead.
struct NotchSectionTileButton: ViewModifier {
    let style: NotchIslandStyle

    func body(content: Content) -> some View {
        switch style {
        case .classic: content.buttonStyle(NotchButtonStyle(cornerRadius: 16, lifts: false))
        case .glass: content.buttonStyle(NotchGlassTileButtonStyle())
        }
    }
}
