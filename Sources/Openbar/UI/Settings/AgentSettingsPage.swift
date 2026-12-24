// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import SwiftUI

/// The frame of the Sessions, Approvals and Phone pages (#615): the title, a
/// line on what the page is for, then its cards. The Hooks page, the group's
/// fourth, has the same measures.
struct AgentSettingsPage<Content: View>: View {
    private let title: String
    private let lead: Text
    private let content: Content

    init(title: String, lead: Text, @ViewBuilder content: () -> Content) {
        self.title = title
        self.lead = lead
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.title2.bold())
                    lead
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SessionsOffNotice()
                content
            }
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
    }
}

/// Cards that belong together, close to one another, under one heading.
struct SettingsCardStack<Content: View>: View {
    private let title: String?
    private let content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.headline)
                    .padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
    }
}

/// What to turn on first, and where, while sessions show nowhere; nothing
/// otherwise. Their switch stayed with their place in the island, on the
/// Dynamic Island page, so these pages say so instead of offering options
/// that change nothing.
private struct SessionsOffNotice: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @AppStorage(DefaultsKey.notchEnabled) private var island = false
    @AppStorage(DefaultsKey.notchHiddenModules) private var hidden = ""
    @AppStorage(DefaultsKey.notchSessionsEnabled) private var sessions = false
    @AppStorage(DefaultsKey.notchSessionsPlacement) private var placement = NotchSessionsPlacement.island.rawValue

    var body: some View {
        if let notice {
            SettingsRow(symbol: "exclamationmark.circle", title: notice.text) {
                Button(notice.button, action: notice.open)
                    .controlSize(.small)
                    .fixedSize()
            }
            .modifier(SettingsStackedCard())
        }
    }

    private struct Notice {
        let text: String
        let button: String
        let open: () -> Void
    }

    private var notice: Notice? {
        // Read here, so a change to any of them draws the notice again.
        _ = (island, hidden, sessions, placement)
        let editor = FeatureStrings.notchEditor(l10n.language)
        guard features.isAvailable(.notch) else {
            return Notice(text: AppFeature.notch.enableReason(l10n), button: editor.openFeatures) {
                AppFeature.notch.showInFeatures()
            }
        }
        let title = FeatureStrings.notch(l10n.language).title
        if !NotchClaudeSessionsSupport.isSwitchedOn() {
            return Notice(text: editor.showPage(NotchModule.sessions.title(l10n.language)), button: title) {
                SettingsRouter.shared.request(FeatureSettingsDestination(.notch, sectionAnchor: .notchSessions))
            }
        }
        guard !NotchClaudeSessionsSupport.isEnabled() else { return nil }
        return Notice(text: editor.enableSetting(title), button: title) {
            SettingsRouter.shared.request(FeatureSettingsDestination(.notch))
        }
    }
}
