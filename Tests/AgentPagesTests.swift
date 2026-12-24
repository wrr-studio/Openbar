// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// The Sessions, Approvals and Phone pages in Settings (#615): where each
/// option that sat under Sessions on the Dynamic Island page is found now,
/// what a folded group says, and that what 3.18.0 stored reads back the same.
/// Windows and Linux check the same cases in search.test.ts,
/// agentPages.test.ts and savedSettings.test.ts.
enum AgentPagesTests {
    static func run(_ suite: TestSuite) {
        pages(suite)
        oldWords(suite)
        everyLanguage(suite)
        drawnGroups(suite)
        linksFromTheIsland(suite)
        foldedGroups(suite)
        moreAgents(suite)
        connections(suite)
        rules(suite)
        channels(suite)
        savedBy3180(suite)
        defaultsOf3180(suite)
    }

    private static let everything: (AppFeature) -> Bool = { _ in true }

    private static func entries(_ language: AppLanguage, claudeDesktop: Bool = true, webhook: Bool = true)
        -> [SettingsSearchLandingTests.SettingsDirectoryItem] {
        SettingsSearchLandingTests.agentItems(language, claudeDesktop: claudeDesktop, webhook: webhook)
    }

    /// What typing `query` in the sidebar lists, by title, and where each row
    /// goes.
    private static func found(_ query: String, in entries: [SettingsSearchLandingTests.SettingsDirectoryItem])
        -> [(title: String, destination: FeatureSettingsDestination)] {
        let items = entries.map {
            SettingsSearchItem(id: .page($0.page), destination: FeatureSettingsDestination($0.page), title: $0.title,
                               icon: $0.icon, keywords: $0.keywords, keywordFeatures: $0.keywordFeatures,
                               keywordAnchors: $0.keywordAnchors)
        }
        return SettingsSearchSupport.groupedMatchingItems(query: query, items: items, isAvailable: everything)
            .flatMap(\.suggestions)
            .map { ($0.title, SettingsSearchSupport.route(for: $0, isAvailable: everything).destination) }
    }

    /// Settings of their own, set as on a fresh install.
    private static func freshInstall(_ body: (UserDefaults) -> Void) {
        let name = "com.openbar.tests.agent-pages"
        guard let defaults = UserDefaults(suiteName: name) else { return }
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notchSessions") || saved[key] != nil {
            defaults.set(value, forKey: key)
        }
        body(defaults)
    }

    // MARK: The pages

    private static func pages(_ suite: TestSuite) {
        let english = entries(.enUS)
        suite.expect(english.map(\.page) == [.sessions, .approvals, .phone, .hooks]
                     && english.map(\.title) == ["Sessions", "Approvals", "Phone", "Hooks"],
                     "the Agents group lists Sessions, Approvals, Phone and Hooks, as on Windows and Linux")
        suite.expect(entries(.pl).map(\.title) == ["Sesje", "Zgody", "Telefon", "Hooks"],
                     "their names follow the app's language, like the pages themselves")
        for page in [SettingsPage.sessions, .approvals, .phone] {
            suite.expect(FeatureVisibilitySupport.isPageVisible(page) { $0 == .notchAgents }
                         && !FeatureVisibilitySupport.isPageVisible(page) { $0 != .notchAgents },
                         "\(page) comes and goes with AI agents, as the Sessions section does")
        }
        suite.expect(FeatureVisibilitySupport.isPageVisible(.hooks) { _ in false },
                     "Hooks stays with everything else removed, so hooks can still be taken out")
    }

    // MARK: Search

    /// Each option by the words it had in 3.18.0, whether search knew them or
    /// only the page showed them, and the group they open now.
    private static func oldWords(_ suite: TestSuite) {
        let moved: [(anchor: SettingsSectionAnchor, words: [String])] = [
            (.sessionsPlacement, ["Show sessions in", "Open the panel when a session needs you",
                                  "Show sessions beside the camera", "Open the island when a session needs you"]),
            (.sessionsList, ["Group the list", "Recent sessions", "Task progress", "Show context use", "Show plan limits",
                             "Show previews", "While you were away"]),
            (.notchSessionBuddies, ["A buddy for every session", "Clawd", "outfit", "costume"]),
            (.sessionsSounds, ["Sounds", "Sound packs", "Session sound volume", "Restore default sounds"]),
            (.sessionsReminders, ["Remind me"]),
            (.sessionsFolders, ["Muted and hidden folders"]),
            (.sessionsQuietHours, ["Quiet hours"]),
            (.notchSessionAgentWork, ["While an agent works"]),
            (.notchSessionLimitResume, ["Continue after the limit resets", "limit", "continue", "resume"]),
            (.sessionsVoice, ["Voice replies", "Hold to talk", "Send when I stop talking"]),
            (.notchSessionHooks, ["Claude Code hooks", "hooks"]),
            (.sessionsAccounts, ["Claude accounts"]),
            (.sessionsCodex, ["Codex"]),
            (.sessionsDesktop, ["Claude Desktop", "Code tab sessions", "Read Cowork sessions"]),
            (.sessionsAgents, ["More agents", "Gemini CLI", "Qwen Code", "Trae CLI", "Hermes"]),
            (.notchSessionBridge, ["Editor extension", "Antigravity", "VS Code", "Cursor", "Windsurf"]),
            (.sessionsJetBrains, ["JetBrains bridge"]),
            (.sessionsRemote, ["Remote hosts"]),
            (.sessionsContainers, ["Containers"]),
            (.sessionsCommandLine, ["Command line tool"]),
            (.approvalsRules, ["Rules", "New rule", "permission"]),
            (.approvalsAutoMode, ["Let auto-mode sessions run without the island"]),
            (.approvalsAlwaysProceed, ["Always proceed"]),
            (.approvalsBatch, ["Recent batch approvals"]),
            (.notchAwayNotifications, ["Notifications away from the computer"]),
            (.phoneWhen, ["When to send", "Send even while I’m at the computer"]),
            (.phoneTelegram, ["Telegram", "BotFather", "Screenshots on request (/screen)", "screenshot", "/screen", "thread",
                              "Threaded Mode", "voice note", "/diff", "/mode", "/usage"]),
            (.phoneDiscord, ["Discord", "Discord bot", "Developer Portal", "Message Content Intent"]),
            (.phoneWebhook, ["Discord webhook"]),
        ]
        let english = entries(.enUS)
        for (anchor, words) in moved {
            for word in words {
                let rows = found(word, in: english).filter { $0.title == word && $0.destination.page != .hooks }
                suite.expect(rows.map(\.destination) == [FeatureSettingsDestination(anchor.page, sectionAnchor: anchor)],
                             "\(word) is found once and opens \(anchor.rawValue), got \(rows.map(\.destination))")
            }
        }
        for word in ["Claude Code", "Terminal", "iTerm2", "Ghostty", "tmux", "zellij", "Herdr", "cmux", "Warp", "Orca",
                     "WezTerm", "kitty"] {
            suite.expect(found(word, in: english).contains { $0.title == word && $0.destination.page == .sessions },
                         "\(word) opens the Sessions page")
        }
        // A query the way people type it, not the option's whole name.
        for (query, anchor) in [("telegram", SettingsSectionAnchor.phoneTelegram), ("ssh", .sessionsRemote),
                                ("docker", .sessionsContainers), ("zip", .sessionsSounds), ("voice rep", .sessionsVoice),
                                ("plan lim", .sessionsList), ("quiet", .sessionsQuietHours), ("new ru", .approvalsRules)] {
            suite.expect(found(query, in: english).first?.destination
                         == FeatureSettingsDestination(anchor.page, sectionAnchor: anchor),
                         "typing \(query) leads to \(anchor.rawValue)")
        }
        // Neither has a card on its page then, so nothing leads to one.
        let bare = entries(.enUS, claudeDesktop: false, webhook: false)
        suite.expect(!bare.flatMap(\.keywordAnchors).contains { $0 == .sessionsDesktop || $0 == .phoneWebhook },
                     "without the Claude app or a webhook, no result asks for their cards")
        suite.expect(found("Discord webhook", in: bare).map(\.destination)
                     == [FeatureSettingsDestination(.phone, sectionAnchor: .phoneDiscord)],
                     "Discord webhook then leads to the Discord bot, which took its place")
    }

    private static func everyLanguage(_ suite: TestSuite) {
        let anchors = Set(SettingsSectionAnchor.allCases.filter { [.sessions, .approvals, .phone].contains($0.page) })
        for language in AppLanguage.allCases {
            let items = entries(language)
            suite.expect(items.allSatisfy { item in
                !item.title.isEmpty && item.keywords.allSatisfy { !$0.isEmpty }
                    && item.keywordAnchors.allSatisfy { $0 == nil || $0?.page == item.page }
            }, "\(language.rawValue): every word on the Agents pages names a section of its own page")
            suite.expect(Set(items.flatMap(\.keywordAnchors).compactMap { $0 }) == anchors,
                         "\(language.rawValue): search reaches every group of the Agents pages")
        }
        let polish = entries(.pl)
        for (word, anchor) in [("Godziny ciszy", SettingsSectionAnchor.sessionsQuietHours), ("Reguły", .approvalsRules),
                               ("Zawsze kontynuuj", .approvalsAlwaysProceed), ("Więcej agentów", .sessionsAgents),
                               ("Pokazuj limity planu", .sessionsList), ("Telegram", .phoneTelegram)] {
            suite.expect(found(word, in: polish).first { $0.title == word }?.destination
                         == FeatureSettingsDestination(anchor.page, sectionAnchor: anchor),
                         "in Polish \(word) opens \(anchor.rawValue)")
        }
    }

    // MARK: Groups and links

    private static func source(_ path: String) -> String {
        (try? String(contentsOfFile: "Sources/Openbar/" + path, encoding: .utf8)) ?? ""
    }

    /// The views need the running app, so that each section a result can ask
    /// for is drawn on its page is read from them.
    private static func drawnGroups(_ suite: TestSuite) {
        let views = ["SessionsSettings", "ApprovalsSettings", "SessionSoundsSettings", "SessionQuietSettings",
                     "SessionAutoModeSettings", "SessionRulesSettings", "SessionBatchApprovalsSettings",
                     "ClaudeAccountsSettings", "RemoteHostsSettings", "ContainersSettings", "CommandLineToolSettings",
                     "PhoneApprovalsSettings", "AwayChannelsSettings"]
            .map { source("UI/Settings/\($0).swift") }.joined()
            + source("UI/Notch/NotchSessionLimitResumeViews.swift")
        for anchor in SettingsSectionAnchor.allCases where [.sessions, .approvals, .phone].contains(anchor.page) {
            suite.expect(views.range(of: "[ (]\\.\(anchor.rawValue)\\b", options: .regularExpression) != nil,
                         "\(anchor.rawValue) marks a section of its page")
        }
        suite.expect(source("UI/Settings/SettingsView.swift").contains(".settingsSectionAnchor(.notchSessionDiagnostics)"),
                     "exporting diagnostics is marked on About, its one place now")
    }

    private static func linksFromTheIsland(_ suite: TestSuite) {
        for (path, anchor) in [("UI/Notch/NotchClaudeSessionDetailView.swift", "approvalsRules"),
                               ("UI/Notch/NotchClaudeSessionLargeView.swift", "sessionsJetBrains"),
                               ("Services/Notch/SessionsMenuBar.swift", "sessionsPlacement")] {
            suite.expect(source(path).contains("openSettings(at: .\(anchor))"),
                         "\(path.split(separator: "/").last ?? "") leads to \(anchor)")
        }
    }

    // MARK: What a folded group says

    private static func foldedGroups(_ suite: TestSuite) {
        typealias Summary = AgentPagesSummary
        suite.expect(NotchSessionsPlacement.allCases.map { Summary.placement($0, language: .enUS) }
                     == ["Island", "Menu bar", "Both"], "where sessions show")
        suite.expect(Summary.list(grouping: .none, recentDays: 14, language: .enUS) == "One list · Recent sessions: 14 days"
                     && Summary.list(grouping: .project, recentDays: nil, language: .enUS) == "By project · Recent sessions: Off"
                     && Summary.list(grouping: .agent, recentDays: 1, language: .enUS) == "By agent · Recent sessions: 1 day",
                     "how the list is grouped and how long it remembers")
        suite.expect(Summary.sounds(volume: 100, language: .enUS) == "Session sound volume: 100%"
                     && Summary.sounds(volume: 39.6, language: .enUS) == "Session sound volume: 40%", "how loud sounds are")
        suite.expect(Summary.reminders(on: false, after: 5, every: 0, language: .enUS) == "Off"
                     && Summary.reminders(on: true, after: 5, every: 0, language: .enUS) == "Remind after: 5 min · Once"
                     && Summary.reminders(on: true, after: 10, every: 15, language: .enUS)
                        == "Remind after: 10 min · Every 15 min", "when a reminder comes")
        suite.expect(Summary.folders([], language: .enUS) == "None"
                     && Summary.folders(["/Users/ada/api", "/Users/ada/web/"], language: .enUS) == "api, web"
                     && Summary.folders(["/a/api", "/a/web", "/a/docs", "/a/old", "/a/older"], language: .enUS)
                        == "api, web, docs +2", "folders go by their own names, then how many more")
        suite.expect(Summary.quietHours(from: "22:00", to: "8:00", language: .enUS) == "22:00 to 08:00"
                     && Summary.quietHours(from: "21:30", to: "07:15", language: .pl) == "Od 21:30 do 07:15"
                     && Summary.quietHours(from: "noon", to: "", language: .enUS) == "22:00 to 08:00",
                     "quiet hours say from when to when, and unreadable times are the usual ones")
        suite.expect(Summary.keepGoing(keepsAwake: false, limit: .off, language: .enUS)
                        == "Continue after the limit resets: Off"
                     && Summary.keepGoing(keepsAwake: true, limit: .always, language: .enUS)
                        .hasPrefix("While an agent works · Continue after the limit resets: "), "what keeps agents going")
    }

    private static func moreAgents(_ suite: TestSuite) {
        let agents = ClaudeSessionProvider.hookAgents
        suite.expect(agents.count == 30 && Set(agents).count == 30
                     && agents.allSatisfy { NotchClaudeSessionsSupport.agentKey($0) != nil },
                     "each agent under More agents has its own switch")
        var lines: [String] = []
        freshInstall { defaults in
            func line() -> String {
                AgentPagesSummary.agentCount(shown: NotchClaudeSessionsSupport.shownAgents(in: defaults), language: .enUS)
            }
            lines.append(line())
            defaults.set(false, forKey: "notchSessionsAgentGemini")
            defaults.set(false, forKey: "notchSessionsAgentCursor")
            lines.append(line())
        }
        suite.expect(lines == ["29 of 30 on", "27 of 30 on"],
                     "all but Hermes show on a fresh install, and the count follows the switches, got \(lines)")
        suite.expect(AgentPagesSummary.agentCount(shown: Set(agents), language: .pl) == "Włączone: 30 z 30",
                     "Claude Code and Codex are not counted, they have groups of their own")
        let split = AgentPagesSummary.foundFirst([.trae, .cursor, .gemini, .claude])
        suite.expect(split.here == [.gemini, .cursor, .trae] && split.others == agents.filter { !split.here.contains($0) },
                     "agents found on this Mac come first, in the usual order, and none is lost")
        suite.expect(AgentPagesSummary.foundFirst([]).others == agents, "with none found, all are listed as before")
    }

    private static func connections(_ suite: TestSuite) {
        func desktop(_ codeTab: Bool, _ cowork: Bool) -> String {
            AgentPagesSummary.claudeDesktop(codeTab: codeTab, cowork: cowork, language: .enUS)
        }
        suite.expect(desktop(true, false) == "Code tab sessions" && desktop(true, true) == "Code tab sessions, Read Cowork sessions"
                     && desktop(false, true) == "Off", "Claude Desktop names the sessions it shows; Cowork's need the Code tab's")
        func bridges(_ found: [(name: String, state: AgentPagesSummary.Bridge)]) -> String {
            AgentPagesSummary.bridges(found, empty: "No editor", update: "Update", language: .enUS)
        }
        suite.expect(bridges([]) == "No editor" && bridges([(name: "Cursor", state: .missing)]) == "Not installed"
                     && bridges([(name: "Cursor", state: .current), (name: "VS Code", state: .missing)]) == "Installed: Cursor"
                     && bridges([(name: "Cursor", state: .current), (name: "VS Code", state: .outdated)]) == "Update: VS Code",
                     "an extension says where it is, and first of all where it wants an update")
    }

    // MARK: Approvals

    private static func rules(_ suite: TestSuite) {
        func rule(_ action: ApprovalRules.Action, on: Bool = true) -> ApprovalRules.Rule {
            ApprovalRules.Rule(id: UUID().uuidString, action: action, target: .command, pattern: "git status", on: on)
        }
        func line(_ rules: [ApprovalRules.Rule]) -> String { AgentPagesSummary.rules(rules, language: .enUS) }
        suite.expect(line([]) == "No rules yet." && line(ApprovalRules.suggested) == "Off",
                     "the suggested rules are off until turned on")
        suite.expect(line([rule(.deny), rule(.allow), rule(.allow), rule(.ask, on: false)]) == "Allow 2 · Deny 1",
                     "rules that are on are counted by what they do")
        suite.expect(AgentPagesSummary.agents([], language: .enUS) == "Off"
                     && AgentPagesSummary.agents([.claude, .codex], language: .enUS) == "Claude Code, Codex",
                     "auto mode and Always proceed name the agents they are on for")
    }

    // MARK: Phone

    private static func channels(_ suite: TestSuite) {
        typealias Summary = AgentPagesSummary
        suite.expect(Summary.channel(linked: false, linking: false, enabled: true) == .off
                     && Summary.channel(linked: false, linking: true, enabled: false) == .waiting
                     && Summary.channel(linked: true, linking: false, enabled: true) == .connected
                     && Summary.channel(linked: true, linking: true, enabled: true) == .connected,
                     "a bot is off, waits for its code or is connected")
        suite.expect(Summary.channel(linked: true, linking: false, enabled: false) == .off,
                     "a linked bot whose switch is off sends nothing, so it reads Off")
        suite.expect([Summary.Channel.off, .waiting, .connected].map { Summary.channel($0, language: .enUS) }
                     == ["Off", "Waiting for the code", "Connected"], "its state is in words")
    }

    // MARK: Stored settings

    /// Every option of the old Sessions section as 3.18.0 stores it, by the
    /// key it stores it under, each set to something other than its default.
    private static let saved: [String: Any] = [
        "notchSessionsPlacement": "both", "notchSessionsMenuBarOpens": true, "notchSessionsLiveActivity": false,
        "notchSessionsAutoExpand": false, "notchSessionsGrouping": "project", "notchSessionsRecentEnabled": false,
        "notchSessionsRecentDays": 30, "notchSessionsProgressStyle": "bar", "notchSessionsContextUse": false,
        "notchSessionsLimits": false, "notchSessionsBuddies": false, "notchSessionsContentPreview": true,
        "notchSessionsAwayCard": false, "notchSessionsAwayMinutes": 30,
        "notchSessionsSoundPermission": "openbar:alert", "notchSessionsSoundFinished": "Glass",
        "notchSessionsSoundVolume": 40.0,
        "notchSessionsRemindPermission": true, "notchSessionsRemindQuestion": true, "notchSessionsRemindFinished": true,
        "notchSessionsRemindAfter": 10, "notchSessionsRemindEvery": 15, "notchSessionsRemindDuringFocus": true,
        "notchSessionsQuietFolders": [["path": "/Users/ada/old", "mode": "hide"]],
        "notchSessionsQuietHours": true, "notchSessionsQuietFrom": "21:30", "notchSessionsQuietTo": "07:15",
        "notchSessionsQuietDays": [1, 2, 3], "notchSessionsQuietAsksThrough": false, "notchSessionsQuietFocus": true,
        "keepAwakeWhileAgentsWork": true, "notchSessionsContinueAfterLimit": "ask",
        "notchSessionsContinueAfterLimitText": "go on",
        "notchSessionsVoiceReplies": false, "notchSessionsVoiceLanguage": "pl-PL", "notchSessionsVoiceSendOnStop": true,
        "notchSessionsVoiceShortcutEnabled": true, "notchSessionsVoiceShortcut": "control+option:11",
        "notchSessionsClaudeDesktop": false, "notchSessionsClaudeCowork": true,
        "notchSessionsAgentGemini": false, "notchSessionsAgentHermes": true, "notchSessionsAgentTraeCli": false,
        "notchSessionsAutoRunClaude": false, "notchSessionsAutoRunCodex": false,
        "notchSessionsAlwaysProceedClaude": true, "notchSessionsAlwaysProceedVibe": true,
        "notchSessionsApprovalRules":
            #"[{"action":"deny","agents":["codex"],"id":"r1","on":true,"outside":true,"pattern":"rm -rf","target":"command"}]"#,
        "notchSessionsPhoneAwayMinutes": 15, "notchSessionsPhoneSendAlways": true,
        "notchSessionsPhoneEnabled": true, "notchSessionsPhoneHideCode": true, "notchSessionsPhoneFeed": false,
        "notchSessionsPhoneScreenshots": false, "notchSessionsPhoneEvents": "permission,error",
        "notchSessionsDiscordEnabled": true, "notchSessionsDiscordHideCode": true, "notchSessionsDiscordFeed": false,
        "notchSessionsDiscordScreenshots": false, "notchSessionsDiscordEvents": "question",
        "notchSessionsAwayChannels": #"[{"enabled":false,"events":["permission"],"hideCode":true,"kind":"discord"}]"#,
    ]

    private static func savedBy3180(_ suite: TestSuite) {
        var read = false
        freshInstall { defaults in
            for (key, value) in saved { defaults.set(value, forKey: key) }
            readBack(suite, defaults)
            read = true
        }
        suite.expect(read, "the stored settings were read")
    }

    private static func readBack(_ suite: TestSuite, _ defaults: UserDefaults) {
        // The switches and pickers the pages bind by their keys.
        let switches: [(String, Bool)] = [
            (DefaultsKey.notchSessionsMenuBarOpens, true), (DefaultsKey.notchSessionsLiveActivity, false),
            (DefaultsKey.notchSessionsAutoExpand, false), (DefaultsKey.notchSessionsRecentEnabled, false),
            (DefaultsKey.notchSessionsContextUse, false), (DefaultsKey.notchSessionsLimits, false),
            (DefaultsKey.notchSessionsBuddies, false), (DefaultsKey.notchSessionsContentPreview, true),
            (DefaultsKey.notchSessionsAwayCard, false), (DefaultsKey.keepAwakeWhileAgentsWork, true),
            (DefaultsKey.notchSessionsVoiceReplies, false), (DefaultsKey.notchSessionsVoiceSendOnStop, true),
            (DefaultsKey.notchSessionsVoiceShortcutEnabled, true), (DefaultsKey.notchSessionsClaudeDesktop, false),
            (DefaultsKey.notchSessionsClaudeCowork, true),
        ]
        for (key, value) in switches {
            suite.expect(defaults.bool(forKey: key) == value, "\(key) saved by 3.18.0 reads back")
        }
        suite.expect(defaults.string(forKey: DefaultsKey.notchSessionsPlacement) == NotchSessionsPlacement.both.rawValue
                     && defaults.string(forKey: DefaultsKey.notchSessionsGrouping) == NotchSessionGrouping.project.rawValue
                     && defaults.integer(forKey: DefaultsKey.notchSessionsRecentDays) == 30
                     && defaults.string(forKey: DefaultsKey.notchSessionsProgressStyle) == "bar"
                     && defaults.integer(forKey: DefaultsKey.notchSessionsAwayMinutes) == 30
                     && defaults.string(forKey: DefaultsKey.notchSessionsVoiceLanguage) == "pl-PL"
                     && defaults.string(forKey: DefaultsKey.notchSessionsVoiceShortcut) == "control+option:11",
                     "where sessions show, the list and voice replies read back")

        suite.expect(SessionSoundPreferences.choice(.permission, in: defaults) == "openbar:alert"
                     && SessionSoundPreferences.choice(.finished, in: defaults) == "Glass"
                     && SessionSoundPreferences.volume(in: defaults) == 40, "sounds read back")
        suite.expect(NotchSessionReminders.Settings.load(defaults)
                     == .init(permission: true, question: true, finished: true, after: 600, every: 900, duringFocus: true),
                     "reminders read back")
        suite.expect(SessionQuiet.storedFolders(defaults) == [["path": "/Users/ada/old", "mode": "hide"]]
                     && SessionQuiet.Hours.load(defaults)
                        == .init(on: true, from: 21 * 60 + 30, to: 7 * 60 + 15, days: [1, 2, 3], asksThrough: false, focus: true),
                     "folders and quiet hours read back")
        let limit = SessionLimitResume.settings(defaults)
        suite.expect(limit.mode == .ask && limit.text == "go on", "continue after the limit resets reads back")
        let shown = NotchClaudeSessionsSupport.shownAgents(in: defaults)
        suite.expect(!shown.contains(.gemini) && !shown.contains(.traecli) && shown.contains(.hermes) && shown.contains(.cursor),
                     "which agents show reads back")

        let auto = SessionAutoMode.Settings(defaults: defaults)
        suite.expect(!auto.autoRun.contains(.claude) && !auto.autoRun.contains(.codex)
                     && auto.alwaysProceed == [.claude, .vibe], "auto mode and Always proceed read back")
        suite.expect(ApprovalRules.rules(defaults: defaults)
                     == [ApprovalRules.Rule(id: "r1", action: .deny, target: .command, pattern: "rm -rf", outside: true,
                                            agents: ["codex"])], "rules read back")

        let telegram = PhoneSettings.load(defaults), discord = PhoneSettings.load(defaults, keys: .discord)
        suite.expect(telegram.enabled && telegram.hideCode && !telegram.feed && !telegram.screenshots
                     && telegram.events == [.permission, .error] && telegram.awayMinutes == 15 && telegram.sendAlways,
                     "Telegram and when to send read back")
        suite.expect(discord.enabled && discord.hideCode && !discord.feed && !discord.screenshots
                     && discord.events == [.question] && discord.awayMinutes == 15, "Discord reads back")
        let webhook = AwayChannelSettings.load(defaults)
        suite.expect(webhook.map(\.kind) == [.discord] && webhook.first?.enabled == false && webhook.first?.hideCode == true
                     && webhook.first?.eventSet == [.permission], "a webhook reads back")
    }

    /// What 3.18.0 starts with, for each of them: moving an option must not
    /// turn it on or off for somebody who never touched it.
    private static func defaultsOf3180(_ suite: TestSuite) {
        var expected: [String: Any] = [
            "notchSessionsPlacement": "island", "notchSessionsMenuBarOpens": false, "notchSessionsLiveActivity": true,
            "notchSessionsAutoExpand": true, "notchSessionsGrouping": "none", "notchSessionsRecentEnabled": true,
            "notchSessionsRecentDays": 14, "notchSessionsProgressStyle": "ring", "notchSessionsContextUse": true,
            "notchSessionsLimits": true, "notchSessionsBuddies": true, "notchSessionsContentPreview": false,
            "notchSessionsAwayCard": true, "notchSessionsAwayMinutes": 10,
            "notchSessionsRemindPermission": false, "notchSessionsRemindQuestion": false, "notchSessionsRemindFinished": false,
            "notchSessionsRemindAfter": 5, "notchSessionsRemindEvery": 0, "notchSessionsRemindDuringFocus": false,
            "notchSessionsQuietHours": false, "notchSessionsQuietFrom": "22:00", "notchSessionsQuietTo": "08:00",
            "notchSessionsQuietDays": [0, 1, 2, 3, 4, 5, 6], "notchSessionsQuietAsksThrough": true,
            "notchSessionsQuietFocus": false, "keepAwakeWhileAgentsWork": false, "notchSessionsContinueAfterLimit": "off",
            "notchSessionsContinueAfterLimitText": "continue", "notchSessionsVoiceReplies": true,
            "notchSessionsVoiceLanguage": "", "notchSessionsVoiceSendOnStop": false,
            "notchSessionsVoiceShortcutEnabled": false, "notchSessionsClaudeDesktop": true, "notchSessionsClaudeCowork": false,
            "notchSessionsAutoRunClaude": true, "notchSessionsAutoRunCodex": true,
            "notchSessionsAlwaysProceedClaude": false, "notchSessionsAlwaysProceedCodex": false,
            "notchSessionsAlwaysProceedOpenCode": false, "notchSessionsAlwaysProceedVibe": false,
            "notchSessionsPhoneEnabled": false, "notchSessionsPhoneAwayMinutes": 5, "notchSessionsPhoneSendAlways": false,
            "notchSessionsPhoneHideCode": false, "notchSessionsPhoneFeed": true, "notchSessionsPhoneScreenshots": true,
            "notchSessionsPhoneEvents": "permission,question,finished,error,limit,continued",
            "notchSessionsDiscordEnabled": false, "notchSessionsDiscordHideCode": false, "notchSessionsDiscordFeed": true,
            "notchSessionsDiscordScreenshots": true,
            "notchSessionsDiscordEvents": "permission,question,finished,error,limit,continued",
            "notchSessionsAwayChannels": "[]",
        ]
        for agent in ["Gemini", "Copilot", "OpenCode", "Pi", "Vibe", "Devin", "Cursor", "Antigravity", "Grok", "ZCode", "Qwen",
                      "Droid", "Cline", "Kimi", "Kiro", "OpenClaw", "Goose", "Aider", "Amp", "DeepSeek", "CodeBuddy",
                      "CommandCode", "MiniMax", "MiMo", "OhMyPi", "Qoder", "Kilo", "Trae", "TraeCli", "Hermes"] {
            expected["notchSessionsAgent" + agent] = agent != "Hermes"
        }
        let changed = expected.filter { key, value in
            !((Defaults.registeredDefaults[key] as? NSObject)?.isEqual(value) ?? false)
        }.keys.sorted()
        suite.expect(changed.isEmpty, "options that moved start as in 3.18.0, changed: \(changed.joined(separator: ", "))")
    }
}
