// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

enum NotchSettingsTab: CaseIterable {
    case layout, content, activity, behavior, companion
}

/// Where a search result for one of the Dynamic Island page's sections lands:
/// the tab that holds it and, on the Content tab, the island section whose
/// options it is among. Without this, a result like Telegram opened the page
/// on whichever tab was showing and never reached its section (#488).
struct NotchSettingsLanding: Equatable {
    let tab: NotchSettingsTab
    let module: NotchModule?

    init(tab: NotchSettingsTab, module: NotchModule? = nil) {
        self.tab = tab
        self.module = module
    }

    init?(_ anchor: SettingsSectionAnchor) {
        switch anchor {
        case .notchIslandStyle, .notchShape, .notchCameraFit: self.init(tab: .layout)
        case .notchFeedback, .notchLockScreen: self.init(tab: .activity)
        case .notchDestinations: self.init(tab: .behavior)
        case .notchKeepAwakeActivity: self.init(tab: .content, module: .controls)
        case .notchMusic: self.init(tab: .content, module: .music)
        case .notchCamera: self.init(tab: .content, module: .camera)
        case .notchClipboard: self.init(tab: .content, module: .clipboard)
        case .notchCalendar: self.init(tab: .content, module: .calendar)
        case .notchTimer: self.init(tab: .content, module: .timer)
        case .notchAgents, .notchAgentsTeam: self.init(tab: .content, module: .agents)
        case .notchSessions, .notchSessionHooks, .notchSessionBridge, .notchSessionBuddies,
             .notchSessionAgentWork, .notchSessionLimitResume, .notchSessionDiagnostics,
             .notchAwayNotifications:
            self.init(tab: .content, module: .sessions)
        default: return nil
        }
    }

    /// Where a result for one of the island's own features lands, such as
    /// AI Agents or Timer: their rows open the page without a section.
    init?(feature: AppFeature) {
        switch feature {
        case .notchAgents: self.init(tab: .content, module: .agents)
        case .notchTimer: self.init(tab: .content, module: .timer)
        case .notchCalendar: self.init(tab: .content, module: .calendar)
        case .notchNotifications: self.init(tab: .content, module: .notifications)
        case .notchDownloads: self.init(tab: .content, module: .downloads)
        case .notchWatch: self.init(tab: .content, module: .watch)
        case .notchLyrics, .notchQueue, .notchLiveEqualizer: self.init(tab: .content, module: .music)
        case .notchAccessories: self.init(tab: .activity)
        case .notchGestures: self.init(tab: .behavior)
        default: return nil
        }
    }

    /// The anchor on an island section's own header on the Content tab, so a
    /// result for the section as a whole frames its title.
    static func headerAnchor(for module: NotchModule) -> SettingsSectionAnchor? {
        switch module {
        case .music: return .notchMusic
        case .camera: return .notchCamera
        case .clipboard: return .notchClipboard
        case .calendar: return .notchCalendar
        case .timer: return .notchTimer
        case .agents: return .notchAgents
        case .sessions: return .notchSessions
        default: return nil
        }
    }
}

/// The Dynamic Island page's tabs, with the button that opens the island.
/// Four tab names can need more room than the narrowest window leaves the
/// page in longer languages, and a page wider than its column is centered and
/// cut on both sides, under the sidebar. The segments give way to a menu
/// whenever they don't fit beside the button.
struct NotchSettingsTabRow: View {
    @Binding var tab: NotchSettingsTab
    let language: AppLanguage
    /// The companion's tab, once it is installed.
    var showsCompanion = false
    let canOpen: Bool
    let open: () -> Void

    var body: some View {
        let text = FeatureStrings.notch(language)
        HStack {
            ViewThatFits(in: .horizontal) {
                picker.pickerStyle(.segmented)
                picker.pickerStyle(.menu)
            }
            Button(action: open) { Image(systemName: "arrow.up.forward.app") }
                .buttonStyle(.brandBordered).disabled(!canOpen).help(text.open).accessibilityLabel(text.open)
        }
    }

    private var picker: some View {
        let editor = FeatureStrings.notchEditor(language)
        return Picker(FeatureStrings.notch(language).title, selection: $tab) {
            Text(editor.layout).tag(NotchSettingsTab.layout)
            Text(editor.content).tag(NotchSettingsTab.content)
            Text(editor.activity).tag(NotchSettingsTab.activity)
            Text(editor.behavior).tag(NotchSettingsTab.behavior)
            if showsCompanion {
                Text(FeatureStrings.notchMascot(language).title).tag(NotchSettingsTab.companion)
            }
        }
        .labelsHidden()
    }
}
