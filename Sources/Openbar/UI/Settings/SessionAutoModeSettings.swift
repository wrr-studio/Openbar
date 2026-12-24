// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Sessions in their agent's no-ask mode, per agent (#234), on the Approvals
/// page.
struct SessionAutoModeSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsAutoRunClaude) private var autoClaude = true
    @AppStorage(DefaultsKey.notchSessionsAutoRunCodex) private var autoCodex = true
    @AppStorage(DefaultsKey.notchSessionsAutoRunGrok) private var autoGrok = true

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    var body: some View {
        SettingsFoldingCard(symbol: "forward", title: text.autoModeSetting,
                            state: AgentPagesSummary.agents(SessionAutoMode.modeAgents.filter { autoRun($0).wrappedValue },
                                                            language: l10n.language),
                            anchor: .approvalsAutoMode) {
            SettingsSubCaption(text.autoModeSettingHint).padding(.leading, settingsRowTextInset)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(SessionAutoMode.modeAgents, id: \.self) { provider in
                    Toggle(provider.displayName, isOn: autoRun(provider))
                }
            }
            .toggleStyle(.checkbox)
            .padding(.leading, settingsRowTextInset)
        }
    }

    private func autoRun(_ provider: ClaudeSessionProvider) -> Binding<Bool> {
        switch provider {
        case .codex: return $autoCodex
        case .grok: return $autoGrok
        default: return $autoClaude
        }
    }
}

/// The opt-in to let every request of an agent through (#234). Turning it on
/// asks first and says what it means; the page keeps saying which it is on
/// for while the card is folded.
struct SessionAlwaysProceedSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsAlwaysProceedClaude) private var alwaysClaude = false
    @AppStorage(DefaultsKey.notchSessionsAlwaysProceedCodex) private var alwaysCodex = false
    @AppStorage(DefaultsKey.notchSessionsAlwaysProceedOpenCode) private var alwaysOpenCode = false
    @AppStorage(DefaultsKey.notchSessionsAlwaysProceedVibe) private var alwaysVibe = false
    @AppStorage(DefaultsKey.notchSessionsAlwaysProceedGrok) private var alwaysGrok = false
    /// The agent whose Always proceed waits on the person's yes.
    @State private var confirming: ClaudeSessionProvider?

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    var body: some View {
        let on = SessionAutoMode.proceedAgents.filter { always($0).wrappedValue }
        SettingsFoldingCard(symbol: "exclamationmark.shield", title: text.alwaysProceedSetting,
                            state: AgentPagesSummary.agents(on, language: l10n.language), warns: !on.isEmpty,
                            anchor: .approvalsAlwaysProceed) {
            SettingsSubCaption(text.alwaysProceedSettingHint).padding(.leading, settingsRowTextInset)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(SessionAutoMode.proceedAgents, id: \.self) { provider in
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle(provider.displayName, isOn: alwaysProceed(provider))
                        if always(provider).wrappedValue {
                            Label(text.alwaysProceedOnWarning, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .padding(.leading, 20)
                        }
                    }
                }
            }
            .toggleStyle(.checkbox)
            .padding(.leading, settingsRowTextInset)
        }
        .alert(text.alwaysProceedConfirmTitle(confirming?.displayName ?? ""), isPresented: Binding(
            get: { confirming != nil }, set: { if !$0 { confirming = nil } }
        )) {
            Button(text.alwaysProceedConfirm, role: .destructive) {
                if let provider = confirming { always(provider).wrappedValue = true }
                confirming = nil
            }
            Button(text.cancel, role: .cancel) { confirming = nil }
        } message: {
            Text(text.alwaysProceedConfirmMessage(confirming?.displayName ?? ""))
        }
    }

    private func always(_ provider: ClaudeSessionProvider) -> Binding<Bool> {
        switch provider {
        case .codex: return $alwaysCodex
        case .opencode: return $alwaysOpenCode
        case .vibe: return $alwaysVibe
        case .grok: return $alwaysGrok
        default: return $alwaysClaude
        }
    }

    /// Off at once; on only after the person confirms.
    private func alwaysProceed(_ provider: ClaudeSessionProvider) -> Binding<Bool> {
        Binding(get: { always(provider).wrappedValue }, set: { on in
            if on { confirming = provider } else { always(provider).wrappedValue = false }
        })
    }
}
