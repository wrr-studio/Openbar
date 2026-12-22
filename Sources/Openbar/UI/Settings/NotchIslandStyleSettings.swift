// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Section tile style: Classic or Edge Light, each shown as the section
/// gallery it draws with the person's own sections, and whether the
/// gallery's tiles carry their names and shortcuts
/// (windows/src/settings/LayoutSettings.tsx). Only the gallery changes.
struct NotchIslandStyleSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var notch = NotchService.shared
    @AppStorage(DefaultsKey.notchIslandStyle) private var storedStyle = NotchIslandStyle.standard.rawValue
    @AppStorage(DefaultsKey.notchShowSectionTileLabels) private var showsLabels = false
    private var text: NotchIslandStyleStrings { FeatureStrings.notchIslandStyle(l10n.language) }
    private var style: NotchIslandStyle { NotchIslandStyle(stored: storedStyle) }

    var body: some View {
        SettingsCard(title: text.sectionTileStyle) {
            HStack(alignment: .top, spacing: 12) {
                option(.classic, title: text.classic)
                option(.glass, title: text.edgeLight)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(text.sectionTileStyle)
            Text(text.hint).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SettingsRow(symbol: "text.below.photo", title: text.showSectionLabels) {
                Toggle(text.showSectionLabels, isOn: $showsLabels).labelsHidden().toggleStyle(.switch)
            }
        }
    }

    private func option(_ value: NotchIslandStyle, title: String) -> some View {
        let selected = style == value
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { storedStyle = value.rawValue } label: {
            VStack(alignment: .leading, spacing: 10) {
                NotchSectionStylePreview(style: value, showsLabels: showsLabels,
                                         modules: notch.modules.isEmpty ? NotchModule.allCases : notch.modules)
                HStack(spacing: 7) {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(selected ? Color.brandAccent : .secondary)
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(8)
            // A wide window keeps the previews at about the island's own size.
            .frame(maxWidth: 400, alignment: .leading)
            .background(selected ? Color.brandAccent.opacity(0.1) : Color.secondary.opacity(0.06), in: shape)
            .overlay { shape.strokeBorder(selected ? Color.brandAccent.opacity(0.7) : .clear, lineWidth: 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// The open island's gallery, drawn at the island's own measure with five
/// tiles across and three rows, then scaled to whatever width it is given,
/// so it never clips in a narrow window.
struct NotchSectionStylePreview: View {
    let style: NotchIslandStyle
    let showsLabels: Bool
    let modules: [NotchModule]
    @ObservedObject private var l10n = L10n.shared
    /// The previews draw their tiles as the island opens: at rest, none lit.
    private let look = NotchIslandLook()

    private static let columns = 5
    private static let rows = 3
    private static let padding: CGFloat = 16
    private static let headerHeight: CGFloat = 28
    private static let width = CGFloat(columns) * NotchLayout.sectionTileWidth
        + CGFloat(columns - 1) * NotchLayout.sectionSpacing + NotchLayout.sectionIndicatorWidth + padding * 2
    private static let height = padding + headerHeight + 10
        + CGFloat(rows) * NotchLayout.sectionTileHeight + CGFloat(rows - 1) * NotchLayout.sectionSpacing + padding

    var body: some View {
        Color.clear
            .aspectRatio(Self.width / Self.height, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                GeometryReader { proxy in
                    canvas
                        .frame(width: Self.width, height: Self.height)
                        .scaleEffect(proxy.size.width / Self.width, anchor: .topLeading)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }

    private var canvas: some View {
        let shown = Array(modules.prefix(Self.columns * Self.rows))
        let pages = Int(ceil(Double(modules.count) / Double(Self.columns))) - Self.rows + 1
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: "chevron.left")
                Image(systemName: "magnifyingglass")
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
            .frame(height: Self.headerHeight)
            .padding(.leading, 6)
            HStack(spacing: 0) {
                VStack(spacing: NotchLayout.sectionSpacing) {
                    ForEach(0..<Self.rows, id: \.self) { row in
                        HStack(spacing: NotchLayout.sectionSpacing) {
                            ForEach(0..<Self.columns, id: \.self) { column in
                                let index = row * Self.columns + column
                                if index < shown.count {
                                    tile(shown[index])
                                } else {
                                    Color.clear.frame(maxWidth: .infinity)
                                }
                            }
                        }
                        .frame(height: NotchLayout.sectionTileHeight)
                    }
                }
                VStack(spacing: 5) {
                    if pages > 1 {
                        ForEach(0..<pages, id: \.self) { page in
                            Circle().fill(.white.opacity(page == 0 ? 0.9 : 0.28)).frame(width: 6, height: 6)
                        }
                    }
                }
                .frame(width: NotchLayout.sectionIndicatorWidth, alignment: .trailing)
            }
        }
        .padding(Self.padding)
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .background(.black, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .environment(\.notchIslandStyleOverride, style)
        .allowsHitTesting(false)
    }

    private func tile(_ module: NotchModule) -> some View {
        NotchSectionTileFace(module: module, title: module.title(l10n.language),
                             shortcut: "⌥⌘" + module.shortcutKey.uppercased(),
                             style: style, showsLabels: showsLabels,
                             lit: !look.liquidGlassIsland)
            .frame(maxWidth: .infinity)
            .frame(height: NotchLayout.sectionTileHeight)
    }
}
