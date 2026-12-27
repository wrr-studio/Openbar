// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Settings › Sessions (#615): where sessions show and their list, open, then
/// a folded group per topic with a line that says how it stands, and what
/// Openbar is connected to. The same groups in the same order as
/// SessionsSettings.tsx on Windows and Linux.
struct SessionsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    private let service = ClaudeSessionService.shared

    var body: some View {
        AgentSettingsPage(title: NotchModule.sessions.title(l10n.language),
                          lead: Text(FeatureStrings.notchClaudeSessions(l10n.language).settingsDescription)) {
            SettingsCardStack {
                SessionPlacementSettings()
                SessionListSettings()
                SessionSoundsSettings()
                SessionRemindersSettings()
                SessionFoldersSettings()
                SessionQuietHoursSettings()
                SessionKeepGoingSettings()
                SessionVoiceSettings()
            }
            SettingsCardStack(title: FeatureStrings.agentPages(l10n.language).connections) {
                SessionHooksLink()
                ClaudeAccountsSettings()
                SessionCodexSettings()
                if ClaudeDesktop.isInstalled() { SessionClaudeDesktopSettings() }
                SessionAgentsSettings()
                SessionEditorsSettings()
                SessionJetBrainsSettings()
                RemoteHostsSettings()
                ContainersSettings()
                CommandLineToolSettings()
            }
        }
        .onAppear {
            service.checkHooks()
            service.checkCodex()
            service.checkAgentHooks()
            service.checkHookTargets()
            service.checkBridge()
            service.checkJetBrains()
        }
        // A restarted IDE has loaded the plugin by now; its restart note goes.
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            service.checkJetBrains()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            service.checkJetBrains()
        }
    }
}

// MARK: - Where and what

/// The island, a panel under the sessions' own menu bar item, or both (#331),
/// and what the island does by itself.
private struct SessionPlacementSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsPlacement) private var placementRaw = NotchSessionsPlacement.island.rawValue
    @AppStorage(DefaultsKey.notchSessionsMenuBarOpens) private var menuBarOpens = false
    @AppStorage(DefaultsKey.notchSessionsLiveActivity) private var liveActivity = true
    @AppStorage(DefaultsKey.notchSessionsAutoExpand) private var autoExpand = true

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }
    private var placement: NotchSessionsPlacement { NotchSessionsPlacement(rawValue: placementRaw) ?? .island }

    var body: some View {
        SettingsFoldingCard(symbol: "menubar.arrow.down.rectangle",
                            title: FeatureStrings.agentPages(l10n.language).whereTitle,
                            state: AgentPagesSummary.placement(placement, language: l10n.language),
                            anchor: .sessionsPlacement, startsOpen: true) {
            SettingsSubChoice(text.placementSetting, caption: text.placementSettingHint,
                              selection: Binding(get: { placement }, set: { placementRaw = $0.rawValue })) {
                Text(text.placementIsland).tag(NotchSessionsPlacement.island)
                Text(text.placementMenuBar).tag(NotchSessionsPlacement.menuBar)
                Text(text.placementBoth).tag(NotchSessionsPlacement.both)
            }
            if placement.inMenuBar {
                SettingsSubSwitch(text.menuBarOpens, caption: text.menuBarOpensHint, isOn: $menuBarOpens)
            }
            // The strip and opening by itself are the island's alone.
            if placement.inIsland {
                SettingsSubSwitch(text.liveActivity, isOn: $liveActivity)
                SettingsSubSwitch(text.autoExpand, caption: text.autoExpandHint, isOn: $autoExpand)
            }
        }
    }
}

/// What the list holds and what each row shows.
private struct SessionListSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsGrouping) private var grouping = NotchSessionGrouping.none.rawValue
    @AppStorage(DefaultsKey.notchSessionsRecentEnabled) private var recentEnabled = true
    @AppStorage(DefaultsKey.notchSessionsRecentDays) private var recentDays = RecentSessions.defaultDays
    @AppStorage(DefaultsKey.notchSessionsProgressStyle) private var progressStyle = NotchSessionProgressStyle.ring.rawValue
    @AppStorage(DefaultsKey.notchSessionsContextUse) private var contextUse = true
    @AppStorage(DefaultsKey.notchSessionsLimits) private var limits = true
    @AppStorage(DefaultsKey.notchSessionsBuddies) private var buddies = true
    @AppStorage(DefaultsKey.notchSessionsContentPreview) private var previews = false
    @AppStorage(DefaultsKey.notchSessionsAwayCard) private var awayCard = true
    @AppStorage(DefaultsKey.notchSessionsAwayMinutes) private var awayMinutes = 10

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    var body: some View {
        SettingsFoldingCard(symbol: "list.bullet", title: FeatureStrings.agentPages(l10n.language).listTitle,
                            state: AgentPagesSummary.list(grouping: NotchSessionGrouping(rawValue: grouping) ?? .none,
                                                          recentDays: recentEnabled ? RecentSessions.clampDays(recentDays) : nil,
                                                          language: l10n.language),
                            anchor: .sessionsList, inner: [.notchSessionBuddies], startsOpen: true) {
            // One list, or groups by project or agent (#233).
            SettingsSubChoice(text.groupingSetting, caption: text.groupingSettingHint, selection: $grouping) {
                Text(text.groupNone).tag(NotchSessionGrouping.none.rawValue)
                Text(text.groupByProject).tag(NotchSessionGrouping.project.rawValue)
                Text(text.groupByAgent).tag(NotchSessionGrouping.agent.rawValue)
            }
            SettingsSubSwitch(text.recentSetting, caption: text.recentSettingHelp, isOn: $recentEnabled)
            if recentEnabled { days }
            // How a task list shows on a row (#215).
            SettingsSubChoice(text.progressStyle, caption: text.progressStyleHint, selection: $progressStyle) {
                Text(text.progressRing).tag(NotchSessionProgressStyle.ring.rawValue)
                Text(text.progressDots).tag(NotchSessionProgressStyle.dots.rawValue)
                Text(text.progressBar).tag(NotchSessionProgressStyle.bar.rawValue)
            }
            SettingsSubSwitch(text.contextUse, caption: text.contextUseHint, isOn: $contextUse)
            SettingsSubSwitch(text.limitsSetting, caption: text.limitsSettingHint, isOn: $limits)
            buddiesRow
                .settingsSectionAnchor(.notchSessionBuddies)
            SettingsSubSwitch(text.contentPreview, caption: text.contentPreviewHint, isOn: $previews)
            // One sentence for each finished turn (#658), read from the replies.
            SessionSentenceSettings()
            // The card on return (#215).
            SettingsSubSwitch(text.awayCard, caption: text.awayCardHint, isOn: $awayCard)
            if awayCard { breakAfter }
        }
    }

    private var days: some View {
        SettingsSubRow(text.recentDays) {
            Picker(text.recentDays, selection: $recentDays) {
                // A value set elsewhere stays in the list.
                ForEach(Array(Set(RecentSessions.dayChoices + [RecentSessions.clampDays(recentDays)])).sorted(), id: \.self) {
                    Text(text.recentDaysValue($0)).tag($0)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    private var breakAfter: some View {
        SettingsSubRow(text.awayMinutes) {
            Picker(text.awayMinutes, selection: $awayMinutes) {
                ForEach([5, 10, 15, 30, 60], id: \.self) { Text(text.minutes($0)).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    /// A few Clawds in their costumes beside the words, so the switch shows
    /// what it is about even with no session running.
    private var buddiesRow: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 12) {
                Text(text.buddies).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Toggle(text.buddies, isOn: $buddies).labelsHidden().toggleStyle(.switch)
            }
            HStack(alignment: .center, spacing: 12) {
                SettingsSubCaption(text.buddiesHint)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(Self.samples, id: \.costume) { sample in
                        NotchClawdPicture(costume: sample.costume, character: sample.character,
                                          size: CGSize(width: 30, height: 28))
                    }
                }
                .opacity(buddies ? 1 : 0.35)
                .accessibilityHidden(true)
            }
        }
        .padding(.leading, settingsRowTextInset)
    }

    private static let samples: [(costume: ClawdCostume, character: ClawdCharacter)] = [
        (ClawdCostume.classic, .clawd),
        (ClawdCostume(shell: .iris, hat: .cap, eyewear: .none, extra: .none), .codex),
        (ClawdCostume(shell: .moss, hat: .topHat, eyewear: .shades, extra: .none), .clawd),
    ]
}

// MARK: - Being told, and carrying on

/// Reminders of a session nobody reacted to (#231): what to remind of, then
/// when, once any of it is on.
private struct SessionRemindersSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsRemindPermission) private var remindPermission = false
    @AppStorage(DefaultsKey.notchSessionsRemindQuestion) private var remindQuestion = false
    @AppStorage(DefaultsKey.notchSessionsRemindFinished) private var remindFinished = false
    @AppStorage(DefaultsKey.notchSessionsRemindAfter) private var remindAfter = 5
    @AppStorage(DefaultsKey.notchSessionsRemindEvery) private var remindEvery = 0
    @AppStorage(DefaultsKey.notchSessionsRemindDuringFocus) private var remindDuringFocus = false

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }
    private var anyOn: Bool { remindPermission || remindQuestion || remindFinished }

    var body: some View {
        SettingsFoldingCard(symbol: "bell.badge", title: text.remindersSetting,
                            state: AgentPagesSummary.reminders(on: anyOn, after: remindAfter, every: remindEvery,
                                                               language: l10n.language),
                            anchor: .sessionsReminders) {
            SettingsSubCaption(text.remindersSettingHint).padding(.leading, settingsRowTextInset)
            VStack(alignment: .leading, spacing: 6) {
                Toggle(text.remindPermission, isOn: $remindPermission)
                Toggle(text.remindQuestion, isOn: $remindQuestion)
                Toggle(text.remindFinished, isOn: $remindFinished)
            }
            .toggleStyle(.checkbox)
            .padding(.leading, settingsRowTextInset)
            if anyOn { when }
        }
    }

    @ViewBuilder private var when: some View {
        SettingsSubRow(text.remindAfter) {
            Picker(text.remindAfter, selection: $remindAfter) {
                ForEach(NotchSessionReminders.Settings.afterChoices, id: \.self) { Text(text.minutes($0)).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
        SettingsSubRow(text.remindEvery) {
            Picker(text.remindEvery, selection: $remindEvery) {
                ForEach(NotchSessionReminders.Settings.everyChoices, id: \.self) { minutes in
                    Text(minutes == 0 ? text.remindOnce : text.remindEveryMinutes(minutes)).tag(minutes)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
        SettingsSubSwitch(text.remindDuringFocus, caption: text.remindDuringFocusHint, isOn: $remindDuringFocus)
    }
}

/// Keep the Mac awake while an agent works (#443), and continue after the
/// limit resets (#511).
private struct SessionKeepGoingSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.keepAwakeWhileAgentsWork) private var agentWork = false
    @AppStorage(AppFeature.keepAwake.availabilityKey) private var keepAwakeAvailable = false
    @AppStorage(DefaultsKey.notchSessionsContinueAfterLimit) private var limitMode = SessionLimitResume.Mode.off.rawValue

    var body: some View {
        SettingsFoldingCard(symbol: "arrow.clockwise", title: FeatureStrings.agentPages(l10n.language).keepGoing,
                            state: AgentPagesSummary.keepGoing(keepsAwake: keepAwakeAvailable && agentWork,
                                                               limit: SessionLimitResume.Mode(stored: limitMode),
                                                               language: l10n.language),
                            anchor: .sessionsKeepGoing, inner: [.notchSessionAgentWork, .notchSessionLimitResume]) {
            // Keep Awake holds the Mac; with that feature switched off this
            // switch would do nothing, so it isn't offered (#443).
            if keepAwakeAvailable {
                let awake = FeatureStrings.keepAwakeAutomation(l10n.language)
                SettingsSubSwitch(awake.agentWorkToggle, caption: awake.agentWorkCaptionMac, isOn: $agentWork)
                    .onChange(of: agentWork) { _, _ in KeepAwakeManager.shared.automationPreferencesDidChange() }
                    .settingsSectionAnchor(.notchSessionAgentWork)
            }
            SessionLimitResumeSettings()
                .settingsSectionAnchor(.notchSessionLimitResume)
        }
    }
}

/// Speaking a reply: the switch, then the language, the hold-to-talk
/// shortcut and sending by itself, once it is on.
private struct SessionVoiceSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsVoiceReplies) private var voiceReplies = true
    @AppStorage(DefaultsKey.notchSessionsVoiceLanguage) private var voiceLanguage = ""
    @AppStorage(DefaultsKey.notchSessionsVoiceSendOnStop) private var voiceSendOnStop = false
    @AppStorage(DefaultsKey.notchSessionsVoiceShortcutEnabled) private var voiceShortcut = false
    @State private var voiceLanguages: [VoiceReplyLanguage] = []

    private var strings: NotchVoiceReplyStrings { .forLanguage(l10n.language) }

    /// "Same as the app (Polish)".
    private var followsApp: String {
        let locale = VoiceReplySupport.localeIdentifier(saved: "", app: l10n.language)
        return strings.followApp(Self.name(locale))
    }

    private static func name(_ identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    var body: some View {
        SettingsFoldingCard(symbol: "mic", title: strings.settingTitle,
                            state: voiceReplies ? strings.language + ": "
                                + (voiceLanguage.isEmpty ? followsApp : Self.name(voiceLanguage)) : nil,
                            anchor: .sessionsVoice) {
            Toggle(strings.settingTitle, isOn: $voiceReplies).labelsHidden().toggleStyle(.switch)
        } content: {
            SettingsSubCaption(strings.settingHint).padding(.leading, settingsRowTextInset)
            if voiceReplies {
                SettingsSubRow(strings.language) { languages }
                SettingsSubSwitch(strings.shortcut, caption: strings.shortcutHint, isOn: $voiceShortcut)
                if voiceShortcut {
                    ShortcutPreferenceRow(role: .sessionVoice) {
                        NotchService.shared.syncWithPreferences()
                    }
                    .padding(.leading, settingsRowTextInset)
                }
                SettingsSubSwitch(strings.sendOnStop, caption: strings.sendOnStopHint, isOn: $voiceSendOnStop)
            }
        }
    }

    private var languages: some View {
        Picker(strings.language, selection: $voiceLanguage) {
            Text(followsApp).tag("")
            Divider()
            ForEach(voiceLanguages) { language in
                Text(language.onDevice ? language.name : language.name + " (" + strings.notOnDeviceTag + ")")
                    .tag(language.id)
            }
        }
        .labelsHidden()
        // The longest of the many language names would push the title out.
        .frame(maxWidth: 220)
        // Asking for the languages takes a moment, so only once they show.
        .task {
            guard voiceLanguages.isEmpty else { return }
            voiceLanguages = await Task.detached(priority: .utility) { VoiceReplyLanguage.all() }.value
        }
    }
}

// MARK: - Connections

/// Where each agent's hooks stand, and the page that checks and fixes them
/// (#236).
private struct SessionHooksLink: View {
    @ObservedObject private var service = ClaudeSessionService.shared

    var body: some View {
        let summary = service.hookTargets.map(HookTargets.summary)
        SettingsRow(symbol: "point.3.connected.trianglepath.dotted", title: HooksPageStrings.linkTitle,
                    caption: summary.map { HooksPageStrings.linkCaption(working: $0.working, attention: $0.attention) }) {
            Button(HooksPageStrings.open) { SettingsRouter.shared.request(FeatureSettingsDestination(.hooks)) }
                .controlSize(.small)
                .fixedSize()
        }
        .modifier(SettingsStackedCard())
        .settingsSectionAnchor(.notchSessionHooks, cornerRadius: SettingsStackedCard.cornerRadius)
    }
}

/// Codex needs nothing installed: its card only says whether the island hears it.
private struct SessionCodexSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ClaudeSessionService.shared

    var body: some View {
        let text = FeatureStrings.notchClaudeSessions(l10n.language)
        SettingsFoldingCard(symbol: "terminal.fill", title: "Codex", anchor: .sessionsCodex) {
            switch service.codexStatus {
            case .connected?: SettingsStatus(text: text.codexConnected, tone: .on)
            case .notRunning?: SettingsStatus(text: text.codexNotRunning, tone: .off)
            case .notFound?: SettingsStatus(text: text.codexNotFound, tone: .off)
            case nil: ProgressView().controlSize(.small)
            }
        } content: {
            SettingsSubCaption(text.codexHint).padding(.leading, settingsRowTextInset)
        }
    }
}

/// The Claude app's two switches (#246): its Code tab's sessions, heard
/// through Claude Code's hooks, and Cowork's, read from its files only once
/// turned on.
private struct SessionClaudeDesktopSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsClaudeDesktop) private var codeTab = true
    @AppStorage(DefaultsKey.notchSessionsClaudeCowork) private var cowork = false

    var body: some View {
        let text = FeatureStrings.notchClaudeSessions(l10n.language)
        SettingsFoldingCard(symbol: "macwindow", title: text.claudeDesktopTitle,
                            state: AgentPagesSummary.claudeDesktop(codeTab: codeTab, cowork: cowork, language: l10n.language),
                            anchor: .sessionsDesktop) {
            SettingsSubSwitch(text.claudeDesktopCodeTab, caption: text.claudeDesktopCodeTabHint, isOn: $codeTab)
                .onChange(of: codeTab) { _, _ in ClaudeSessionService.shared.syncWithPreferences() }
            SettingsSubSwitch(text.claudeDesktopCowork, caption: text.claudeDesktopCoworkHint, isOn: $cowork)
                .onChange(of: cowork) { _, _ in ClaudeSessionService.shared.syncWithPreferences() }
                .disabled(!codeTab)
                .opacity(codeTab ? 1 : 0.6)
        }
    }
}

/// Gemini CLI, Copilot CLI, OpenCode, Cursor and the rest: each found on this
/// Mac gets its hooks or plugin by itself, and its switch shows it in the
/// list or takes its hooks out. One row that says how many are on; opened,
/// the ones on this Mac come first (#615).
private struct SessionAgentsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ClaudeSessionService.shared
    @State private var shown = NotchClaudeSessionsSupport.shownAgents()

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    /// Cline, Goose and Aider take no hooks, so the first list leaves them out.
    private var found: Set<ClaudeSessionProvider> {
        Set((service.agentHooks ?? [:]).filter { $0.value.present }.keys).union(service.hooklessAgents ?? [])
    }

    var body: some View {
        let pages = FeatureStrings.agentPages(l10n.language)
        SettingsFoldingCard(symbol: "square.stack.3d.up", title: text.agentsTitle,
                            state: AgentPagesSummary.agentCount(shown: shown, language: l10n.language),
                            anchor: .sessionsAgents) {
            SettingsSubCaption(text.agentsHint).padding(.leading, settingsRowTextInset)
            let agents = AgentPagesSummary.foundFirst(found)
            if !agents.here.isEmpty {
                heading(pages.foundHere)
                rows(agents.here)
                heading(pages.notFoundHere)
            }
            rows(agents.others)
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)) { _ in
            let stored = NotchClaudeSessionsSupport.shownAgents()
            if stored != shown { shown = stored }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, settingsRowTextInset)
            .accessibilityAddTraits(.isHeader)
    }

    private func rows(_ providers: [ClaudeSessionProvider]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(providers, id: \.self) { NotchSessionsAgentSettingsRow(provider: $0, text: text) }
        }
        .padding(.leading, settingsRowTextInset)
    }
}

/// One row per editor built on VS Code on this Mac, each with its own
/// install button, since each keeps its own extensions.
private struct SessionEditorsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ClaudeSessionService.shared

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    var body: some View {
        SettingsFoldingCard(symbol: "puzzlepiece.extension", title: text.bridgeTitle, state: state,
                            anchor: .notchSessionBridge) {
            if service.bridges == nil { ProgressView().controlSize(.small) }
        } content: {
            SettingsSubCaption(text.bridgeHint).padding(.leading, settingsRowTextInset)
            ForEach(service.bridges ?? []) { bridge in row(bridge) }
        }
    }

    private var state: String? {
        service.bridges.map { bridges in
            AgentPagesSummary.bridges(bridges.map { (name: $0.ide.name, state: Self.state($0)) },
                                      empty: text.bridgeNoEditors, update: text.updateBridge, language: l10n.language)
        }
    }

    private static func state(_ bridge: ClaudeBridgeStatus) -> AgentPagesSummary.Bridge {
        guard bridge.installed else { return .missing }
        return bridge.outdated ? .outdated : .current
    }

    private func row(_ bridge: ClaudeBridgeStatus) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(bridge.ide.name)
                Text(bridge.installed ? text.hooksInstalled : text.hooksMissing)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if !bridge.installed || bridge.outdated {
                    Button(bridge.installed ? text.updateBridge : text.installBridge) { service.installBridge(bridge.ide) }
                        .controlSize(.small)
                        .fixedSize()
                }
            }
            if let failure = service.bridgeFailures[bridge.ide.bundle] {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.leading, settingsRowTextInset)
    }
}

/// One row per JetBrains IDE on this Mac, each with its own plugins folder,
/// so the bridge goes into each on its own (#329).
private struct SessionJetBrainsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ClaudeSessionService.shared

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    var body: some View {
        SettingsFoldingCard(symbol: "powerplug", title: text.jetbrainsTitle, state: state, anchor: .sessionsJetBrains) {
            if service.jetbrains == nil { ProgressView().controlSize(.small) }
        } content: {
            SettingsSubCaption(text.jetbrainsHint).padding(.leading, settingsRowTextInset)
            ForEach(service.jetbrains ?? []) { status in row(status) }
        }
    }

    private var state: String? {
        service.jetbrains.map { ides in
            AgentPagesSummary.bridges(ides.map { (name: $0.ide.plugin, state: Self.state($0.state)) },
                                      empty: text.jetbrainsNone, update: text.updatePlugin, language: l10n.language)
        }
    }

    private static func state(_ state: ClaudeJetBrains.State) -> AgentPagesSummary.Bridge {
        switch state {
        case .missing: return .missing
        case .outdated: return .outdated
        case .current: return .current
        }
    }

    private func row(_ status: ClaudeJetBrainsStatus) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                // The name over its state, so neither wraps beside the buttons.
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.ide.plugin)
                        .lineLimit(1)
                    Text(status.state == .missing ? text.hooksMissing : text.hooksInstalled)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                if status.state != .current {
                    Button(status.state == .outdated ? text.updatePlugin : text.installPlugin) {
                        service.changeJetBrains(status.ide, install: true)
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
                if status.state != .missing {
                    Button(text.removeBridge) { service.changeJetBrains(status.ide, install: false) }
                        .controlSize(.small)
                        .fixedSize()
                }
            }
            switch service.jetbrainsNotes[status.id] {
            case .restart(let note, _)?:
                Label(note, systemImage: "arrow.clockwise")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .failed(let reason)?:
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            case nil:
                EmptyView()
            }
        }
        .padding(.leading, settingsRowTextInset)
    }
}

/// One agent's row: its mark and name, and the switch that shows its
/// sessions and keeps its hooks in. Where its hooks stand is on the Hooks page.
struct NotchSessionsAgentSettingsRow: View {
    let provider: ClaudeSessionProvider
    let text: NotchClaudeSessionStrings
    @ObservedObject private var service = ClaudeSessionService.shared
    @AppStorage private var shown: Bool

    init(provider: ClaudeSessionProvider, text: NotchClaudeSessionStrings) {
        self.provider = provider
        self.text = text
        _shown = AppStorage(wrappedValue: true, NotchClaudeSessionsSupport.agentKey(provider) ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                NotchHookAgentMark(provider: provider, size: 14, working: false, ink: .primary)
                    .frame(width: 18, height: 18)
                Text(provider.displayName)
                    .font(.callout)
                    .fixedSize()
                Spacer(minLength: 8)
                Toggle(provider.displayName, isOn: $shown)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: shown) { _, _ in service.syncWithPreferences() }
            }
            .opacity(shown ? 1 : 0.6)
            // Hermes runs a new hook only once the person allowed it in its
            // terminal: what to do, until it has (#244).
            if provider == .hermes {
                Text(hermesCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 26)
                    .textSelection(.enabled)
            }
        }
        .onAppear { if provider == .hermes { service.checkAgentHooks() } }
    }

    private var hermesCaption: String {
        guard shown else { return text.hermesOff }
        switch service.hermesApproval {
        case .waiting(let count)?: return String(format: text.hermesWaitingFormat, count)
        case .approved?: return text.hermesApproved
        case nil: return text.hermesOff
        }
    }
}
