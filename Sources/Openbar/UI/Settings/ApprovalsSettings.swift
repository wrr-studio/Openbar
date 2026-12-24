// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import SwiftUI

/// Settings › Approvals (#615): the rules, open, then what runs without the
/// island, what always proceeds and what Allow all let through, each folded
/// with a line that says how it stands. The same as ApprovalsSettings.tsx on
/// Windows and Linux.
struct ApprovalsSettings: View {
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let pages = FeatureStrings.agentPages(l10n.language)
        AgentSettingsPage(title: pages.approvals, lead: Text(pages.approvalsLead)) {
            SettingsCardStack {
                SessionRulesSettings()
                SessionAutoModeSettings()
                SessionAlwaysProceedSettings()
                SessionBatchApprovalsSettings()
            }
        }
    }
}
