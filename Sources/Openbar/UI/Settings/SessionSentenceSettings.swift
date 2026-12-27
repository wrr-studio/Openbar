// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Settings › Sessions › Short summary (#658): Off, When there is one, or Ask
/// the agent, which adds a request for a last line to each prompt. With
/// previews off there is nothing to read.
struct SessionSentenceSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsShortSummary) private var stored = SessionSummaryMode.found.rawValue
    @AppStorage(DefaultsKey.notchSessionsContentPreview) private var previews = false

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }
    private var mode: SessionSummaryMode { SessionSummaryMode(stored: stored) }

    var body: some View {
        SettingsSubChoice(text.shortSummary,
                          caption: !previews ? text.shortSummaryPreviews
                              : mode == .ask ? text.shortSummaryAskCaption : text.shortSummaryCaption,
                          selection: Binding(get: { mode }, set: { stored = $0.rawValue })) {
            Text(text.continueAfterLimitOff).tag(SessionSummaryMode.off)
            Text(text.shortSummaryFound).tag(SessionSummaryMode.found)
            Text(text.shortSummaryAsk).tag(SessionSummaryMode.ask)
        }
        .disabled(!previews)
        .onChange(of: stored) { _, _ in ClaudeSessionService.shared.syncWithPreferences() }
    }
}
