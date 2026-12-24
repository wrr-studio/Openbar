// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

/// Sounds, on the Sessions page: the packs, a sound per event and the volume.
struct SessionSoundsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(SessionSoundPreferences.volumeKey) private var volume = 100.0
    @AppStorage(SessionSoundPreferences.muteKey) private var until = 0.0
    /// The mute this page saw end, so that its line and its row go by themselves.
    @State private var ended = 0.0
    @State private var packs: [SessionSoundPacks.Pack] = []
    @State private var pendingPack: SessionSoundPacks.Pack?
    @State private var importing = false
    @State private var packError: String?
    private var text: SessionSoundStrings { .forLanguage(l10n.language) }
    var body: some View {
        card(muted: until != ended && until > Date().timeIntervalSince1970)
            .task(id: until) {
                // An hour at most at a time, in case the clock is set meanwhile.
                while until > Date().timeIntervalSince1970 {
                    let left = min(until - Date().timeIntervalSince1970, 3600)
                    guard (try? await Task.sleep(for: .seconds(left))) != nil else { return }
                }
                ended = until
            }
    }

    private func card(muted: Bool) -> some View {
        SettingsFoldingCard(symbol: "speaker.wave.2", title: text.title,
                            state: muted ? text.muted + " " + Date(timeIntervalSince1970: until).formatted()
                                : AgentPagesSummary.sounds(volume: SessionSoundPreferences.volume(), language: l10n.language),
                            anchor: .sessionsSounds) {
            SettingsSubCaption(text.caption)
                .padding(.leading, settingsRowTextInset)
                .onAppear { packs = SessionSoundPacks.list() }
            packRows
            ForEach(SessionSoundKind.allCases, id: \.self) { SessionSoundRow($0, packs: packs) }
            Button(text.restoreDefaults) {
                for event in SessionSoundKind.allCases {
                    UserDefaults.standard.set(SessionSoundPreferences.defaultChoice(event), forKey: event.preferenceKey)
                }
            }
            .padding(.leading, settingsRowTextInset)
            SettingsSubRow(text.volume) {
                HStack(spacing: 8) {
                    Text("\(Int(SessionSoundPreferences.volume()))%")
                        .monospacedDigit().fixedSize().frame(minWidth: 36, alignment: .trailing)
                    Slider(value: $volume, in: 0...100, step: 1).frame(width: 160).accessibilityLabel(text.volume)
                }
            }
            .onChange(of: volume) { _, value in if value <= 0 { SessionSoundPlayer.stop() } }
            if muted {
                SettingsSubRow(text.muted + " " + Date(timeIntervalSince1970: until).formatted()) {
                    Button(text.unmute) { until = 0 }
                }
            }
        }
    }

    /// The sound packs on this Mac, adding one, and what to do with the one
    /// just added.
    @ViewBuilder private var packRows: some View {
        SettingsSubRow(text.packs) {
            Button(text.importPack, action: importPack).disabled(importing)
        }
        if let pendingPack {
            SettingsSubRow(text.applyPrompt(pendingPack.name)) {
                HStack(spacing: 8) {
                    Button(text.keepChoices) { self.pendingPack = nil }
                    Button(text.applyPack) {
                        for event in pendingPack.events {
                            UserDefaults.standard.set(pendingPack.choice(for: event), forKey: event.preferenceKey)
                        }
                        self.pendingPack = nil
                    }
                }
            }
        }
        ForEach(packs) { pack in
            SettingsSubRow(pack.name) {
                Button(text.removePack) { remove(pack) }.disabled(importing)
            }
        }
        if let packError {
            SettingsSubCaption(packError).textSelection(.enabled).padding(.leading, settingsRowTextInset)
        }
    }

    private func importPack() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.resolvesAliases = false
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importing = true
        packError = nil
        Task { @MainActor in
            defer { importing = false }
            do {
                let pack = try await Task.detached { try SessionSoundPacks.install(url) }.value
                packs = SessionSoundPacks.list()
                pendingPack = pack
            } catch {
                packError = error.localizedDescription
            }
        }
    }

    private func remove(_ pack: SessionSoundPacks.Pack) {
        packError = nil
        do {
            if SessionSoundKind.allCases.contains(where: {
                SessionSoundPreferences.choice($0).hasPrefix("pack:\(pack.id)/")
            }) {
                SessionSoundPlayer.stop()
            }
            try SessionSoundPacks.remove(pack.id)
            packs = SessionSoundPacks.list()
            if pendingPack?.id == pack.id { pendingPack = nil }
        } catch {
            packError = error.localizedDescription
        }
    }
}

private struct SessionSoundRow: View {
    let kind: SessionSoundKind
    let packs: [SessionSoundPacks.Pack]
    @ObservedObject private var l10n = L10n.shared
    @AppStorage private var choice: String
    @AppStorage(SessionSoundPreferences.volumeKey) private var volume = 100.0
    @State private var failed = false
    init(_ kind: SessionSoundKind, packs: [SessionSoundPacks.Pack]) {
        self.kind = kind
        self.packs = packs.filter { $0.events.contains(kind) }
        _choice = AppStorage(wrappedValue: SessionSoundPreferences.choice(kind), kind.preferenceKey)
    }
    private var text: SessionSoundStrings { .forLanguage(l10n.language) }
    var body: some View {
        SettingsSubRow(text.event(kind), caption: failed ? text.failed : nil) {
            HStack(spacing: 8) {
                Picker(text.event(kind), selection: $choice) {
                    Text(text.none).tag("none")
                    Text(text.chime).tag("")
                    Text(text.soft).tag("openbar:soft")
                    Text(text.alert).tag("openbar:alert")
                    if !packs.isEmpty { Divider() }
                    ForEach(packs) { pack in
                        Text(pack.name).tag(pack.choice(for: kind))
                    }
                    Divider()
                    ForEach(TextSnippetSupport.alertSoundNames, id: \.self) { Text($0).tag($0) }
                    if !["none", "", "openbar:soft", "openbar:alert"].contains(choice),
                       !TextSnippetSupport.alertSoundNames.contains(choice),
                       !packs.contains(where: { $0.choice(for: kind) == choice }) {
                        Text(choice + " — " + text.unavailable).tag(choice)
                    }
                }.labelsHidden().frame(maxWidth: 180)
                Button {
                    failed = !SessionSoundPlayer.play(choice, volume: SessionSoundPreferences.volume())
                } label: { Image(systemName: "play.fill") }
                .accessibilityLabel(text.preview(kind)).help(text.preview(kind))
                .disabled(choice == "none" || volume <= 0)
            }
        }
    }
}

struct SessionSoundMuteMenu: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(SessionSoundPreferences.muteKey) private var until = 0.0
    private var text: SessionSoundStrings { .forLanguage(l10n.language) }
    var body: some View {
        if until > Date().timeIntervalSince1970 {
            Text(text.muted + " " + Date(timeIntervalSince1970: until).formatted())
            Button(text.unmute) { until = 0 }
        }
        Button(text.hour) {
            until = Date().addingTimeInterval(3600).timeIntervalSince1970
            SessionSoundPlayer.stop()
        }
        Button(text.tomorrow) {
            until = SessionSoundPreferences.muteUntilTomorrow().timeIntervalSince1970
            SessionSoundPlayer.stop()
        }
    }
}
