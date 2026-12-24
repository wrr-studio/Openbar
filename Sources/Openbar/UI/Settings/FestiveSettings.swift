// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import SwiftUI

/// Settings › Holidays: the snow, the lights and the rest of the holiday look,
/// with a small open island to try them in (settings/FestiveSettings.tsx).
struct FestiveSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchEnabled) private var islandEnabled = false
    @AppStorage(DefaultsKey.notchFestive) private var mode = FestiveMode.season.rawValue
    @AppStorage(DefaultsKey.notchFestiveSnow) private var snow = true
    @AppStorage(DefaultsKey.notchFestiveLights) private var lights = true
    @AppStorage(DefaultsKey.notchFestiveOutfits) private var outfits = true
    @AppStorage(DefaultsKey.notchFestiveVisits) private var visits = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var text: FestiveStrings { .localized(l10n.language) }
    private var on: Bool { mode != FestiveMode.never.rawValue }

    /// What the small island shows: everything switched on, in season or not.
    private var parts: FestiveParts {
        FestiveParts(on: on, snow: on && snow, lights: on && lights, outfits: on && outfits, visits: on && snow && visits)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(text.title).font(.title2.bold())
                    Text(text.intro).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !islandEnabled { islandCard }
                VStack(alignment: .leading, spacing: 10) {
                    FestiveStage(parts: parts, text: text)
                    if reduceMotion {
                        Text(text.stillNote).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                SettingsCard {
                    SettingsRow(symbol: "calendar", title: text.look, caption: text.lookCaption) {
                        Picker(text.look, selection: $mode) {
                            Text(text.inSeason).tag(FestiveMode.season.rawValue)
                            Text(text.always).tag(FestiveMode.always.rawValue)
                            Text(text.never).tag(FestiveMode.never.rawValue)
                        }
                        .pickerStyle(.menu).labelsHidden().fixedSize()
                    }
                }
                SettingsCard {
                    row("cloud.snow", text.snow, text.snowCaption, $snow)
                    row("lightbulb", text.lights, text.lightsCaption, $lights)
                    row("tshirt", text.outfits, text.outfitsCaption, $outfits)
                    row("party.popper", text.visits, text.visitsCaption, $visits, usable: snow)
                }
            }
            .padding(22)
        }
        .onChange(of: mode) { sync() }
        .onChange(of: [islandEnabled, snow, lights, outfits, visits]) { sync() }
    }

    private func sync() { NotchService.shared.syncWithPreferences() }

    /// With the island off there is nothing to decorate.
    private var islandCard: some View {
        let notch = FeatureStrings.notch(l10n.language)
        return SettingsCard {
            SettingsRow(symbol: AppFeature.notch.symbolName, title: notch.enable, caption: notch.description) {
                Toggle(notch.enable, isOn: $islandEnabled).labelsHidden().toggleStyle(.switch)
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ caption: String, _ isOn: Binding<Bool>,
                     usable: Bool = true) -> some View {
        SettingsRow(symbol: symbol, title: title, caption: caption) {
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
        .disabled(!on || !usable)
        .opacity(on && usable ? 1 : 0.45)
    }
}

// MARK: - Stage

/// A small open island over a winter night, with exactly what is switched on.
private struct FestiveStage: View {
    let parts: FestiveParts
    let text: FestiveStrings
    @State private var memory = FestiveScene.Memory()
    @State private var shows = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 244
    private static let island: CGFloat = 152
    private static let widest: CGFloat = 560
    /// Under this width the words make way for the snowman.
    private static let narrow: CGFloat = 340
    private static let inset: CGFloat = 30
    private static let row = (top: CGFloat(20), height: CGFloat(36))
    private static let gap: CGFloat = 14
    /// Enough finished turns for the tree and every present.
    private static let dressedFor = 12

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width.rounded(.down), narrow = width < Self.narrow
            ZStack(alignment: .top) {
                FestiveNight(width: Int(width), height: Int(Self.height))
                if width > 120 {
                    island(CGSize(width: min(Self.widest, width - (narrow ? 16 : 40)), height: Self.island), narrow: narrow)
                }
            }
        }
        .frame(height: Self.height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.07)))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        // Switched on, the sleigh comes at once.
        .onChange(of: parts.visits) { if parts.visits { shows += 1 } }
    }

    /// Nothing falls and the lights are steady, as in the island itself.
    private var calm: Bool { reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled }

    /// The outline of this Mac's island at the top of a screen.
    private var geometry: NotchGeometry {
        let live = NotchService.shared.geometry
        return NotchService.shared.running && live.edge == .top && live.stripHeight >= 16 ? live : NotchMascotStageModel.template
    }

    private func island(_ size: CGSize, narrow: Bool) -> some View {
        let geometry = geometry, shape = NotchShape.island(height: size.height, geometry: geometry)
        return ZStack {
            shape.fill(.black)
            if parts.lights {
                FestiveLightsPicture(size: size, shapeFit: geometry.shapeFit, floatingGap: geometry.floatingGap, calm: calm)
                    .padding(-FestiveLightsPicture.room)
                    .transition(.opacity)
            }
            page(narrow: narrow)
                .frame(width: size.width, height: size.height, alignment: .top)
                .environment(\.festiveSnow, parts.snow)
                .backgroundPreferenceValue(FestivePlacesKey.self) { places in
                    if parts.snow {
                        GeometryReader { proxy in
                            FestiveSceneStage(layout: layout(of: places, in: proxy, geometry), state: state, memory: memory)
                        }
                        .transition(.opacity)
                    }
                }
                .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: parts)
    }

    private var state: FestiveSceneState {
        FestiveSceneState(finished: Self.dressedFor, visits: parts.visits, still: reduceMotion, calm: calm, shows: shows)
    }

    private func layout(of places: [FestivePlace], in proxy: GeometryProxy, _ geometry: NotchGeometry) -> FestiveScene.Layout {
        let size = proxy.size
        var layout = FestiveScene.Layout()
        layout.size = size
        layout.floor = FestiveScene.floor(size: size, edge: .top, shapeFit: geometry.shapeFit, floatingGap: geometry.floatingGap)
        for place in places {
            switch place.role {
            case .card(let radius): layout.cards.append(.init(key: place.key, frame: proxy[place.bounds], radius: radius))
            case .leading:
                layout.clear = FestiveScene.clear(in: Self.inset...(size.width - Self.inset), leading: proxy[place.bounds].maxX,
                                                  trailing: nil, besideCamera: nil, leadingTaken: false)
            case .trailing: break
            }
        }
        layout.ground = Self.row.top + Self.row.height + Self.gap
        return layout
    }

    private func page(narrow: Bool) -> some View {
        VStack(spacing: Self.gap) {
            HStack(spacing: 12) {
                NotchMascotView(look: look, size: 24).frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(text.tryIt).font(.system(size: 13, weight: .semibold))
                    if parts.snow, !narrow {
                        Text(text.tryItCaption).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62))
                    }
                }
                .lineLimit(1)
            }
            .festiveRow(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.row.height)
            .padding(.horizontal, Self.inset)
            FestivePosing(dressed: parts.outfits)
                .padding(.horizontal, 26)
        }
        .padding(.top, Self.row.top)
        .allowsHitTesting(false)
    }

    private var look: NotchMascotLook {
        var look = NotchMascotLook.standard
        look.santa = parts.outfits
        return look
    }
}

/// Who poses for the picture, dressed when the winter outfits are on.
private struct FestivePosing: View {
    let dressed: Bool

    private static let figures: [(winter: ClawdCostume, motion: NotchClawdMotion)] = [
        (.init(shell: .clay, hat: .santaHat, eyewear: .none, extra: .candyCane), .content),
        (.init(shell: .moss, hat: .elfHat, eyewear: .none, extra: .giftBox), .rest),
        (.init(shell: .sky, hat: .earmuffs, eyewear: .none, extra: .cocoa), .work),
        (.init(shell: .amber, hat: .antlers, eyewear: .redNose, extra: .none), .content),
        (.init(shell: .rose, hat: .beanie, eyewear: .none, extra: .scarf), .rest),
        (.init(shell: .teal, hat: .santaHat, eyewear: .whiteBeard, extra: .none), .think),
    ]
    private static let size = CGSize(width: 48, height: 42)
    private static let room: CGFloat = 66

    var body: some View {
        GeometryReader { proxy in
            let count = max(1, min(Self.figures.count, Int((proxy.size.width - 8) / Self.room)))
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    let figure = Self.figures[index], shell = figure.winter.shell
                    NotchClawd(costume: dressed ? figure.winter : .init(shell: shell, hat: .none, eyewear: .none, extra: .none),
                               motion: figure.motion, seed: ClawdCostume.seed(shell.rawValue), bubbles: false, size: Self.size)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: proxy.size.height - 6, alignment: .bottom)
        }
        .frame(height: 58)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .festiveCard(cornerRadius: 12)
    }
}

/// The winter night behind it.
private struct FestiveNight: View {
    let width: Int
    let height: Int
    @State private var night: CGImage?

    var body: some View {
        ZStack {
            Color(FestiveColor(13, 22, 41))
            if let night { Image(decorative: night, scale: 1).interpolation(.none) }
        }
        .frame(width: CGFloat(width), height: CGFloat(height))
        .onChange(of: width, initial: true) { night = FestiveLandscape.picture(width: width, height: height).image }
        .accessibilityHidden(true)
    }
}
