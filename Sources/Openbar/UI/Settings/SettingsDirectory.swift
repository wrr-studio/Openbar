// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One Settings page as the sidebar and the command bar present it.
struct SettingsDirectoryItem: Identifiable {
    let page: SettingsPage
    let title: String
    let icon: String
    /// Labels of options living inside the page, so a search finds a page by
    /// what it contains, in the user's language.
    var keywords: [String] = []
    /// Feature ownership for keyword rows on shared pages. `nil` means the
    /// setting belongs to the page itself and remains searchable whenever the
    /// page is visible.
    var keywordFeatures: [AppFeature?] = []
    /// The section of the page each keyword lands on, parallel to `keywords`.
    /// `nil` lands on the page itself, or on the keyword's feature.
    var keywordAnchors: [SettingsSectionAnchor?] = []
    var id: SettingsPage { page }

    init(page: SettingsPage, title: String, icon: String,
         keywords: [String] = [],
         anchoredKeywords: [(anchor: SettingsSectionAnchor, titles: [String])] = [],
         featureKeywords: [(feature: AppFeature, titles: [String])] = []) {
        self.page = page
        self.title = title
        self.icon = icon
        self.keywords = keywords + anchoredKeywords.flatMap(\.titles) + featureKeywords.flatMap(\.titles)
        let pageLevel = keywords.count + anchoredKeywords.reduce(0) { $0 + $1.titles.count }
        keywordFeatures = Array(repeating: nil, count: pageLevel)
            + featureKeywords.flatMap { entry in
                Array(repeating: Optional(entry.feature), count: entry.titles.count)
            }
        keywordAnchors = Array(repeating: nil, count: keywords.count)
            + anchoredKeywords.flatMap { entry in
                Array(repeating: Optional(entry.anchor), count: entry.titles.count)
            }
            + Array(repeating: nil, count: featureKeywords.reduce(0) { $0 + $1.titles.count })
    }
}

/// The single map of the Settings window: sections, pages, icons and search
/// keywords. The sidebar draws its tool list from these pages; the command bar
/// searches them. One list, so a page added here is findable everywhere.
enum SettingsDirectory {
    /// Shared pages whose tools cover the page without a separate overview row.
    private static let toolOnlyPages: Set<SettingsPage> = [
        .energy, .mouse, .switcher, .dock, .clipboard, .cutPaste, .quickTools, .screenshot,
    ]

    /// Keep the directory's destinations, but show the most useful groups
    /// first and separate everyday controls from the longer tool list.
    static func sidebarSections(_ s: Strings,
                                language: AppLanguage,
                                superKeySource: SuperKeySource = SuperKeyService.shared.source,
                                isAvailable: (AppFeature) -> Bool) -> [SettingsSidebarSection] {
        let hub = FeatureStrings.hub(language)
        let grouped: [SettingsSidebarSection] = sections(
            s, language: language, superKeySource: superKeySource
        ).enumerated().compactMap { index, section -> SettingsSidebarSection? in
                let items = section.items.flatMap { pageItem -> [SettingsSidebarItem] in
                    var rows = SettingsSidebarSupport.items(
                        page: pageItem.page, title: pageItem.title, icon: pageItem.icon,
                        preferredFeatures: pageItem.keywordFeatures.compactMap { $0 },
                        includePage: !toolOnlyPages.contains(pageItem.page),
                        isAvailable: isAvailable) { feature in
                            if feature == .clipboardHistory {
                                return FeatureStrings.commandBar(language).sourceClipboard
                            }
                            return feature.hubTitle(s, hub: hub)
                        }
                    if pageItem.page == .general {
                        rows.insert(SettingsSidebarItem(
                            id: .setting(.panelConfiguration),
                            destination: FeatureSettingsDestination(
                                .general, sectionAnchor: .panelConfiguration),
                            title: s.menuBarSection, icon: "menubar.rectangle"), at: 1)
                    }
                    if pageItem.page == .shortcuts, isAvailable(.brightness),
                       BrightnessService.keyboardLightIsSupported {
                        let destination = FeatureSettingsDestination(
                            .shortcuts, sectionAnchor: .keyboardBrightnessShortcuts)
                        rows.append(SettingsSidebarItem(
                            id: .setting(.keyboardBrightnessShortcuts), destination: destination,
                            title: FeatureStrings.brightness(language).keyboardLight,
                            icon: "keyboard"))
                    }
                    return rows
                }
                guard !items.isEmpty else { return nil }
                return SettingsSidebarSection(id: index, title: section.title, items: items)
            }
        guard let essentials = grouped.first(where: { $0.id == 0 }) else { return grouped }
        let categories = FeatureStrings.settingsCategories(language)
        // Monitor keeps its tool rows, such as Fan Control, beside it.
        let core = essentials.items.filter { item in
            switch item.id {
            case .page(.general), .page(.features),
                 .setting(.panelConfiguration): return true
            default: return item.destination.page == .monitor
            }
        }
        // The companion lives in the island, and its settings in a tab of the
        // island's page rather than a row of their own.
        let islandPages: Set<SettingsSidebarItem.ID> = [.page(.notch), .page(.festive)]
        let island = grouped.first(where: { $0.id == 4 })?.items.filter {
            islandPages.contains($0.id)
        } ?? []
        let sound: [SettingsSidebarItem] = essentials.items.filter { item in
            item.destination.page == .general
                && item.destination.sectionAnchor != nil
                && item.destination.sectionAnchor != .panelConfiguration
        }
        let energy: [SettingsSidebarItem] = essentials.items.filter {
            $0.destination.page == .energy
        }
        func rows(_ id: Int) -> [SettingsSidebarItem] {
            grouped.first(where: { $0.id == id })?.items ?? []
        }
        let byGroup = SettingsSidebarSupport.featureGroupRows(
            windowsControls: rows(1), utilities: rows(4).filter {
                !islandPages.contains($0.id) && $0.id != .page(.notchMascot)
            })
        let featured = [
            SettingsSidebarSection(id: 0, title: categories.essentials,
                                   items: Array(core.prefix(3)) + island + Array(core.dropFirst(3))),
            // Coding agents, right under the island they show in (#615).
            SettingsSidebarSection(id: 9, title: FeatureStrings.agentPages(language).agents, items: rows(6)),
            SettingsSidebarSection(id: 4, title: categories.utilities, items: byGroup.utilities),
            SettingsSidebarSection(id: 6, title: hub.groupSound, items: sound + byGroup.sound),
            SettingsSidebarSection(id: 7, title: hub.groupEnergyDisplay, items: energy),
            SettingsSidebarSection(id: 1, title: hub.groupWindowsDock, items: byGroup.windowsDock),
            SettingsSidebarSection(id: 8, title: hub.groupMouseKeyboard, items: byGroup.mouseKeyboard),
            SettingsSidebarSection(id: 2, title: categories.files, items: rows(2) + byGroup.files),
        ]
        let remaining = grouped.filter { ![0, 1, 2, 4, 6].contains($0.id) }
        return [featured[0]] + featured.dropFirst().filter { !$0.items.isEmpty } + remaining
    }

    static func sidebarItems(_ s: Strings,
                             language: AppLanguage,
                             superKeySource: SuperKeySource = SuperKeyService.shared.source,
                             isAvailable: (AppFeature) -> Bool) -> [SettingsSidebarItem] {
        sidebarSections(s, language: language, superKeySource: superKeySource,
                        isAvailable: isAvailable).flatMap(\.items)
    }

    /// Destination-aware rows for focused Settings and Command Bar search.
    static func searchItems(_ s: Strings,
                            language: AppLanguage,
                            superKeySource: SuperKeySource = SuperKeyService.shared.source) -> [SettingsSearchItem] {
        let pageItems = sections(s, language: language, superKeySource: superKeySource)
            .flatMap(\.items).map { item in
                SettingsSearchItem(id: .page(item.page),
                                   destination: FeatureSettingsDestination(item.page),
                                   title: item.title,
                                   icon: item.icon,
                                   keywords: item.keywords,
                                   keywordFeatures: item.keywordFeatures,
                                   keywordAnchors: item.keywordAnchors)
            }
        let hub = FeatureStrings.hub(language)
        let featureItems = SettingsSearchSupport.featureItems(language: language) { feature in
            feature.hubTitle(s, hub: hub)
        }
        var items = SettingsSearchSupport.combinedItems(pageItems: pageItems,
                                                        featureItems: featureItems)
        items.append(SettingsSearchItem(
            id: .setting(.panelConfiguration),
            destination: FeatureSettingsDestination(
                .general, sectionAnchor: .panelConfiguration),
            title: s.menuBarSection, icon: "menubar.rectangle",
            keywords: [s.showMenuBarIcon, FeatureStrings.generalSettings(language).menuBarIconTitle, "SF Symbols"]))
        if BrightnessService.keyboardLightIsSupported {
            items.append(SettingsSearchSupport.keyboardBrightnessShortcutItem(language: language))
        }
        return items
    }

    static func sections(_ s: Strings,
                         language: AppLanguage,
                         superKeySource: SuperKeySource = SuperKeyService.shared.source)
        -> [(title: String, items: [SettingsDirectoryItem])] {
        let categories = FeatureStrings.settingsCategories(language)
        let quitProtection = FeatureStrings.quitProtection(language)
        return [
            (categories.essentials, [
                SettingsDirectoryItem(page: .general, title: s.tabGeneral, icon: "gearshape",
                                       keywords: [s.launchAtLogin, s.languageLabel,
                                                  FeatureStrings.appearance(language).label,
                                                  FeatureStrings.appearance(language).dark],
                                       featureKeywords: [
                                        (.musicBlock, [s.musicBlockTitle, s.musicBlockSection]),
                                       ]),
                // Searching any feature name lands here even when the feature
                // is hidden, so the hub is always the way back.
                SettingsDirectoryItem(page: .features, title: FeatureStrings.hub(language).pageTitle,
                                       icon: "square.grid.2x2",
                                       featureKeywords: AppFeature.allCases.map {
                                        ($0, [$0.hubTitle(s, hub: FeatureStrings.hub(language))])
                                       }),
                SettingsDirectoryItem(page: .energy, title: s.tabEnergy, icon: "bolt.fill",
                                       featureKeywords: [
                                        (.keepAwake, [s.keepAwakeTitle, s.clamshellTitle,
                                                      s.defaultDurationLabel, s.showCountdown,
                                                      s.keepAwakeActiveIconLabel,
                                                      s.keepAwakeActiveIconCoffee,
                                                      s.keepAwakeActiveIconEye,
                                                      FeatureStrings.keepAwakeAutomation(language)
                                                        .externalDisplayToggle,
                                                      FeatureStrings.keepAwakeAutomation(language)
                                                        .powerToggle,
                                                      FeatureStrings.keepAwakeAutomation(language)
                                                        .pauseWhenLockedToggle,
                                                      FeatureStrings.keepAwakeAutomation(language)
                                                        .agentWorkToggle,
                                                      FeatureStrings.keepAwakeDisplaySleep(language)
                                                        .allowDisplaySleep]),
                                        (.brightness, [FeatureStrings.brightness(language).pageTitle,
                                                       FeatureStrings.brightness(language).osdToggle,
                                                       FeatureStrings.brightness(language).keyStep,
                                                       FeatureStrings.brightness(language).keyStepHalf,
                                                       FeatureStrings.brightness(language).keyStepQuarter]),
                                        (.extraBrightness, [s.extraBrightnessName]),
                                        (.bluetoothSleep, [FeatureStrings.bluetoothSleep(language).pageTitle,
                                                           FeatureStrings.bluetoothSleep(language).enable]),
                                       ]),
                SettingsDirectoryItem(page: .monitor, title: s.tabMonitor, icon: "chart.line.uptrend.xyaxis",
                                       keywords: [s.menuBarSpacingLabel, s.menuBarHideIconToggle],
                                       featureKeywords: [
                                        (.monitorMemory, [s.monitorMemoryPressureDot]),
                                        (.monitorNetwork, [FeatureStrings.monitorLayout(language).networkSpeedUnit]),
                                        (.fanControl, [FeatureStrings.fanControl(language).menuBarTitle]),
                                       ]),
            ]),
            (categories.windowsControls, [
                SettingsDirectoryItem(page: .mouse, title: s.tabMouse, icon: "computermouse",
                                       featureKeywords: [
                                        (.scrollInverter, [s.invertMouseScroll, s.invertVerticalScroll,
                                                           s.invertHorizontalScroll]),
                                        (.scrollHorizontal, [s.scrollHorizontalName,
                                                            s.scrollHorizontalModifierLabel]),
                                        (.middleClick, [s.middleClickTapPicker]),
                                        (.focusFollowsMouse, [s.focusFollowsMouseName,
                                                              s.focusFollowsMouseDelay,
                                                              s.focusFollowsMouseRaise,
                                                              s.focusFollowsMouseWaitForStop]),
                                        (.smoothScroll, [s.smoothScrollName]),
                                        (.linearScroll, [s.linearScrollName, s.linearScrollLinesLabel]),
                                        (.mouseAcceleration, [s.mouseAccelerationName]),
                                        (.mouseNavigation, [s.mouseNavigationEnable]),
                                        (.mouseButtonShortcuts,
                                         [FeatureStrings.mouseButtons(language).pageTitle,
                                          FeatureStrings.mouseButtons(language).sideWheelLeftName,
                                          FeatureStrings.mouseButtons(language).sideWheelRightName,
                                          FeatureStrings.mouseExceptions(language).listTitle]),
                                        (.mouseClickDebounce,
                                         [FeatureStrings.mouseClickDebounce(language).title,
                                          FeatureStrings.mouseClickDebounce(language).windowLabel,
                                          "debounce"]),
                                       ]),
                SettingsDirectoryItem(page: .switcher, title: s.tabSwitcher, icon: "rectangle.on.rectangle",
                                       featureKeywords: [
                                        (.switcher, [s.switcherEnable, s.switcherInstantSelection,
                                                     s.switcherWindowlessApps,
                                                     s.switcherShowShortcutHints, s.switcherMaxColumns,
                                                     FeatureStrings.switcherAppRules(language).listTitle,
                                                     FeatureStrings.switcherAppRules(language)
                                                        .showWithoutWindows,
                                                     FeatureStrings.switcherAppRules(language).windowsOnly,
                                                     FeatureStrings.switcherAppRules(language).hidden,
                                                     FeatureStrings.windowPreviewExclusions(language).listTitle]),
                                       ]),
                SettingsDirectoryItem(page: .dock, title: FeatureStrings.settingsPages(language).dockTitle,
                                       icon: "dock.rectangle",
                                       featureKeywords: [
                                        (.dockPreview, [s.dockPreviewName, s.dockPreviewEnable,
                                                        s.dockPreviewOpenDelay,
                                                        s.dockPreviewBackgroundOpacity,
                                                        s.dockPreviewQuitAppOnClose,
                                                        s.dockPreviewKeepDockVisible,
                                                        s.dockPreviewOrderByCreation,
                                                        FeatureStrings.windowPreviewExclusions(language).listTitle]),
                                        (.dockClick, [FeatureStrings.hub(language).titleDockClick,
                                                      s.dockClickMinimize, s.dockClickHide,
                                                      s.dockClickCycleWindows]),
                                        (.spacesOrder, [s.spacesOrderName]),
                                       ]),
                SettingsDirectoryItem(page: .windowLayout,
                                      title: FeatureStrings.windowLayout(language).title,
                                      icon: "rectangle.3.group",
                                      featureKeywords: [
                                        (.windowLayout, [s.dockClickCycleWindows,
                                                         FeatureStrings.windowLayout(language).edgeSnapEnable,
                                                         FeatureStrings.windowLayout(language).gestureEnable,
                                                         FeatureStrings.windowLayout(language).gestureResize,
                                                         FeatureStrings.windowLayoutIgnoredApps(language).listTitle]),
                                        (.windowMaximizer,
                                         [s.windowMaximizeName,
                                          FeatureStrings.windowMaximizerExclusions(language).listTitle]),
                                      ]),
                SettingsDirectoryItem(page: .autoQuit, title: s.autoQuitName, icon: "xmark.rectangle",
                                      keywords: [s.autoQuitEnable]),
                SettingsDirectoryItem(page: .quitProtection,
                                      title: quitProtection.name,
                                      icon: "shield.lefthalf.filled",
                                      keywords: [quitProtection.description, "⌘Q", "⌘W",
                                                 quitProtection.hold, quitProtection.doublePress,
                                                 quitProtection.extraModifier]),
            ]),
            (categories.files, [
                SettingsDirectoryItem(page: .clipboard, title: FeatureStrings.clipboard(language).title,
                                       icon: "doc.on.clipboard",
                                       featureKeywords: [
                                        (.clipboardHistory, [FeatureStrings.clipboard(language).limit,
                                                             FeatureStrings.clipboardRetention(language).title,
                                                             FeatureStrings.clipboard(language).historyLayout,
                                                             FeatureStrings.clipboard(language).skipSensitive,
                                                             FeatureStrings.clipboard(language).pasteImageAsFile,
                                                             FeatureStrings.clipboard(language).autoClearEnable,
                                                             FeatureStrings.clipboard(language).autoClearOnSleep,
                                                             FeatureStrings.clipboard(language)
                                                                .autoClearOnDisplaySleep,
                                                             FeatureStrings.clipboard(language)
                                                                .autoClearOnScreenLock,
                                                             FeatureStrings.clipboardIgnoredApps(language)
                                                                .listTitle]),
                                        (.pastePlain, [s.pastePlainName]),
                                       ]),
                SettingsDirectoryItem(page: .cutPaste,
                                       title: FeatureStrings.finderRename(language).pageTitle,
                                       icon: "filemenu.and.selection",
                                       featureKeywords: [
                                        (.finderCutPaste, [s.cutPasteEnable]),
                                        (.finderRename,
                                         [FeatureStrings.finderRename(language).enableLabel]),
                                       ]),
                SettingsDirectoryItem(page: .shelf, title: s.shelfName, icon: "tray.full",
                                      keywords: [s.shelfEnable, s.shelfDropZoneToggle, s.shelfEdgeToggle,
                                                 s.shelfClearOnClose, s.shelfShortcutFinderSelection,
                                                 FeatureStrings.notch(language).title,
                                                 FeatureStrings.notchEditor(language).separate]),
                SettingsDirectoryItem(page: .media, title: s.mediaName, icon: "photo.on.rectangle.angled",
                                      keywords: ["PDF", "GIF", "PNG", "JPEG", "convert", "resize", "watermark",
                                                 "rename", "profile", "fit", "fill", "crop",
                                                 s.mediaStartConvertPDF, s.ocrName]),
            ]),
            // Everything about the apps installed on the Mac lives together:
            // what is out of date, what is junk and what should go.
            (categories.appManagement, [
                SettingsDirectoryItem(page: .appUpdates,
                                      title: FeatureStrings.appUpdates(language).pageTitle,
                                      icon: "arrow.down.app",
                                      keywords: [FeatureStrings.appUpdates(language).checkNow,
                                                 FeatureStrings.appUpdates(language).frequencyLabel,
                                                 FeatureStrings.appUpdates(language).appStoreBadge,
                                                 s.homebrewName]),
                SettingsDirectoryItem(page: .cleaner, title: s.cleanerName, icon: "sparkles",
                                      keywords: [s.cleanerScheduleTitle],
                                      anchoredKeywords: [
                                        (.whatsAppDownloads, [FeatureStrings.whatsAppDownloads(language).title,
                                                              FeatureStrings.whatsAppDownloads(language).automatic,
                                                              FeatureStrings.whatsAppDownloads(language).fileTypes]),
                                      ]),
                SettingsDirectoryItem(page: .homebrew, title: s.homebrewName, icon: "shippingbox"),
                SettingsDirectoryItem(page: .uninstaller, title: s.uninstallerName, icon: "trash"),
                SettingsDirectoryItem(page: .killProcess,
                                      title: FeatureStrings.killProcess(language).pageTitle,
                                      icon: "xmark.octagon",
                                      keywords: ["force quit", "process", "cpu", "memory", "kill"]),
                SettingsDirectoryItem(page: .portManager,
                                      title: FeatureStrings.portManager(language).title,
                                      icon: "network",
                                      keywords: ["port", "ports", "listening", "socket", "PID", "kill port"]),
            ]),
            (categories.utilities, [
                // Every setting found here lands on its own tab and section of
                // the page, not wherever the page last was (#488).
                SettingsDirectoryItem(page: .notch,
                                      title: FeatureStrings.notch(language).title,
                                      icon: "macbook",
                                      // The side edges' choices live in the Position card, which has no anchor.
                                      keywords: [FeatureStrings.notch(language).description, "notch",
                                                 FeatureStrings.notchSide(language).figures,
                                                 FeatureStrings.notchSide(language).notices],
                                      anchoredKeywords: [
                                        (.notchDestinations, [FeatureStrings.notchEditor(language).hideMenuBarIcon]),
                                        (.notchKeepAwakeActivity,
                                         [FeatureStrings.notchActivities(language).keepAwakeActivity]),
                                        // Discord's own mute and deafen, shown on the island.
                                        (.notchFeedback, [FeatureStrings.notchVoice(language).title, "Discord", "mute", "deafen"]),
                                        (.notchTimer, [FeatureStrings.notchActivities(language).hideTimerCountdown]),
                                        (.notchCalendar, [FeatureStrings.notchCalendar(language).weekNumbers]),
                                        (.notchCamera, ["camera"]),
                                        (.notchMusic, ["music"]),
                                        (.notchClipboard, ["clipboard"]),
                                        (.notchAgents, [FeatureStrings.notchAgents(language).title, "Claude", "Codex", "OpenCode",
                                                        "GitHub Copilot", "Grok", "AI", "tokens",
                                                        FeatureStrings.notchAgents(language).resetsCard]),
                                        // An xAI API team's credit, found by what its key and the money are called too (#602).
                                        (.notchAgentsTeam, [FeatureStrings.grokAccount(language).teamCredit, "Grok API", "xAI",
                                                            "management key", "prepaid", "balance", "billing"]),
                                        // Its place in the island and its switch; its options are pages (#615).
                                        (.notchSessions, [FeatureStrings.notchClaudeSessions(language).title]),
                                        (.notchLockScreen, [FeatureStrings.notchLockScreen(language).title,
                                                            FeatureStrings.notchLockScreen(language).sounds]),
                                        (.notchIslandStyle, [FeatureStrings.notchIslandStyle(language).sectionTileStyle,
                                                             FeatureStrings.notchIslandStyle(language).classic,
                                                             FeatureStrings.notchIslandStyle(language).edgeLight,
                                                             // Edge Light's earlier name, still found by search.
                                                             "glass",
                                                             FeatureStrings.notchIslandStyle(language).showSectionLabels]),
                                      ]
                                      // The fit card only appears with a camera housing to fit.
                                      + (NotchSupport.hasNotchedDisplay
                                         ? [(.notchCameraFit, [FeatureStrings.notch(language).cameraFit])] : [])
                                      + (NotchSupport.hasDisplayWithoutNotch
                                         ? [(.notchShape, [FeatureStrings.notch(language).withoutNotch,
                                                           FeatureStrings.notch(language).capsuleFit])] : [])),
                SettingsDirectoryItem(page: .notchMascot,
                                      title: FeatureStrings.notchMascot(language).title,
                                      icon: AppFeature.notchMascot.symbolName,
                                      keywords: FeatureStrings.notchMascot(language).searchKeywords),
                SettingsDirectoryItem(page: .festive,
                                      title: FestiveStrings.localized(language).title,
                                      icon: "snowflake",
                                      keywords: FestiveStrings.localized(language).searchKeywords),
                SettingsDirectoryItem(page: .commandBar,
                                      title: FeatureStrings.commandBar(language).pageTitle,
                                      icon: "command",
                                      keywords: [FeatureStrings.commandBar(language).openButton,
                                                 FeatureStrings.commandBar(language).searchPlaceholder,
                                                 FeatureStrings.commandBar(language).appCenterTitle,
                                                 FeatureStrings.commandBar(language).appAliasLabel]),
                SettingsDirectoryItem(page: .quickTools, title: s.quickToolsTab, icon: "wand.and.rays",
                                       featureKeywords: [
                                        (.quickLauncher, [s.launcherName]),
                                        (.micMute, [s.micMuteName, s.micMuteMenuBarToggle]),
                                        (.quickToggles, [FeatureStrings.quickToggles(language).pageTitle,
                                                         FeatureStrings.quickToggles(language)
                                                            .darkModeToDark,
                                                         FeatureStrings.quickToggles(language)
                                                            .emptyTrashTitle,
                                                         FeatureStrings.brightness(language)
                                                            .keyboardLight]),
                                        (.cameraPreview,
                                         [FeatureStrings.cameraPreview(language).pageTitle]),
                                        (.wallpaper,
                                         [FeatureStrings.wallpaper(language).pageTitle]),
                                        (.scratchpad, [FeatureStrings.scratchpad(language).pageTitle]),
                                        (.cleaningMode, [s.cleaningMenuItem, s.cleaningKeepScreenVisibleToggle]),
                                       ]),
                SettingsDirectoryItem(page: .screenshot,
                                       title: FeatureStrings.screenshot(language).screenCaptureTitle,
                                       icon: "camera.viewfinder",
                                       featureKeywords: SettingsSearchSupport
                                        .screenCaptureFeatureKeywords(s, language: language)),
                SettingsDirectoryItem(page: .urlCleaner, title: s.urlCleanerName, icon: "link"),
                SettingsDirectoryItem(page: .keyDebounce, title: s.keyDebounceName, icon: "keyboard"),
                SettingsDirectoryItem(page: .superKey,
                                      title: FeatureStrings.superKey(language).pageTitle,
                                      icon: superKeySource.systemImage,
                                      keywords: SuperKeySource.allCases.map {
                                          FeatureStrings.superKey(language).sourceLabel($0)
                                      }),
                SettingsDirectoryItem(page: .textSnippets,
                                      title: FeatureStrings.snippets(language).pageTitle,
                                      icon: "text.append",
                                      keywords: [FeatureStrings.snippets(language).triggerLabel,
                                                 FeatureStrings.snippets(language).addButton,
                                                 FeatureStrings.snippets(language).soundPickerLabel,
                                                 FeatureStrings.snippets(language).soundToggle]),
                SettingsDirectoryItem(page: .radialMenu,
                                      title: FeatureStrings.radialMenu(language).pageTitle,
                                      icon: "circle.grid.cross",
                                      keywords: [FeatureStrings.radialMenu(language).addButton,
                                                 FeatureStrings.radialMenu(language).kindApp,
                                                 FeatureStrings.radialMenu(language).kindMedia,
                                                 FeatureStrings.radialMenu(language).kindSubmenu,
                                                 FeatureStrings.radialMenu(language).mouseTriggerRequirement]),
            ]),
            (categories.app, [
                SettingsDirectoryItem(page: .shortcuts, title: s.shortcutsPageTitle, icon: "command",
                                      keywords: [s.hotkeyToggle]),
                SettingsDirectoryItem(page: .advanced, title: s.tabAdvanced, icon: "wrench.and.screwdriver"),
                SettingsDirectoryItem(page: .about, title: s.tabAbout, icon: "info.circle",
                                      keywords: [s.reviewIntro, s.reviewHighlights],
                                      anchoredKeywords: [
                                        (.notchSessionDiagnostics, [FeatureStrings.diagnostics(language).windowTitle,
                                                                    FeatureStrings.diagnostics(language).settingsTitle,
                                                                    "diagnostics", "logs", "bug report"]),
                                      ]),
                SettingsDirectoryItem(page: .releaseNotes, title: s.tabReleaseNotes, icon: "sparkles"),
                SettingsDirectoryItem(page: .support, title: s.tabSupport, icon: "heart.fill",
                                      keywords: [s.donateButton, s.supportIntroStarButton,
                                                 s.discordIntroJoinButton,
                                                 s.communityIntroFollowButton]),
            ]),
            (FeatureStrings.agentPages(language).agents, agentItems(language)),
        ]
    }

    /// The Agents group (#615): what was under Sessions on the Dynamic Island
    /// page, each option by its old words and in the group it is in now, and
    /// the Hooks page. The same words as search.ts on Windows and Linux.
    /// Claude Desktop's card is on the page only where the app is, a webhook's
    /// only once one was set up: the Discord bot took its place.
    private static func agentItems(_ language: AppLanguage,
                                   claudeDesktop: Bool = ClaudeDesktop.isInstalled(),
                                   webhook: Bool = !AwayChannelSettings.load().isEmpty) -> [SettingsDirectoryItem] {
        let pages = FeatureStrings.agentPages(language)
        let text = FeatureStrings.notchClaudeSessions(language)
        let sounds = SessionSoundStrings.forLanguage(language)
        let voice = NotchVoiceReplyStrings.forLanguage(language)
        let sessions: [(anchor: SettingsSectionAnchor, titles: [String])] = [
            (.sessionsPlacement, [pages.whereTitle, text.placementSetting, text.menuBarOpens, text.liveActivity, text.autoExpand]),
            (.sessionsList, [pages.listTitle, text.groupingSetting, text.recentSetting, text.progressStyle, text.contextUse,
                             text.limitsSetting, text.contentPreview, text.awayCard,
                             // One sentence for a finished turn (#658): found by "summary" and "TL;DR" too.
                             text.shortSummary, text.shortSummaryCaption, "summary", "recap", "TL;DR"]),
            (.notchSessionBuddies, [text.buddies, "Clawd", "outfit", "costume"]),
            // Session sounds and their packs (#409): found by "ZIP" and "WAV" too.
            (.sessionsSounds, [sounds.title, sounds.packs, sounds.volume, sounds.restoreDefaults, "ZIP", "WAV"]),
            (.sessionsReminders, [text.remindersSetting]),
            (.sessionsFolders, [text.quietFolders]),
            (.sessionsQuietHours, [text.quietHours]),
            (.sessionsKeepGoing, [pages.keepGoing]),
            // Keep the Mac awake while an agent works (#443).
            (.notchSessionAgentWork, [FeatureStrings.keepAwakeAutomation(language).agentWorkToggle]),
            // Continue after the limit resets (#511).
            (.notchSessionLimitResume, [text.continueAfterLimitSetting, "limit", "continue", "resume"]),
            (.sessionsVoice, [voice.settingTitle, voice.shortcut, voice.sendOnStop]),
            (.notchSessionHooks, [text.hooksTitle, "hooks"]),
            (.sessionsAccounts, [ClaudeAccountStrings.title]),
            (.sessionsCodex, ["Codex"]),
            // Replies typed into an editor's terminal go through its extension.
            (.notchSessionBridge, [text.bridgeTitle, "Antigravity", "VS Code", "Cursor", "Windsurf"]),
            // Each agent by its name, as its switch is one of thirty in the group.
            (.sessionsAgents, [text.agentsTitle] + ClaudeSessionProvider.hookAgents.map(\.displayName)),
            (.sessionsJetBrains, [text.jetbrainsTitle]),
            (.sessionsRemote, [RemoteHostStrings.title, "SSH"]),
            (.sessionsContainers, [ContainerStrings.title, "Docker"]),
            (.sessionsCommandLine, [text.cliTitle]),
        ]
        let desktop: [(anchor: SettingsSectionAnchor, titles: [String])] = claudeDesktop
            ? [(.sessionsDesktop, [text.claudeDesktopTitle, text.claudeDesktopCodeTab, text.claudeDesktopCowork])] : []
        let approvals: [(anchor: SettingsSectionAnchor, titles: [String])] = [
            (.approvalsRules, [text.rulesTitle, text.ruleNew, "permission"]),
            (.approvalsAutoMode, [text.autoModeSetting]),
            (.approvalsAlwaysProceed, [text.alwaysProceedSetting]),
            (.approvalsBatch, [text.batchApprovals]),
        ]
        // Notifications away from the computer (#214), by the channels' and
        // the bot makers' names too. The Discord here is the bot (#497), apart
        // from the island's own mark for Discord's mute.
        let phone: [(anchor: SettingsSectionAnchor, titles: [String])] = [
            (.notchAwayNotifications, [PhoneApprovalStrings.title, pages.whatLeaves]),
            (.phoneWhen, [PhoneApprovalStrings.whenTitle, PhoneApprovalStrings.sendAlways]),
            (.phoneTelegram, [PhoneApprovalStrings.telegramTitle, "BotFather", PhoneApprovalStrings.screenshots, "screenshot",
                              "/screen", "thread", "Threaded Mode", "voice note", "/diff", "/mode", "/usage"]),
            (.phoneDiscord, [PhoneApprovalStrings.discordTitle, "Discord bot", "Developer Portal", "Message Content Intent"]),
        ]
        let webhookCard: SettingsSectionAnchor = webhook ? .phoneWebhook : .phoneDiscord
        return [
            SettingsDirectoryItem(page: .sessions, title: text.title, icon: "terminal",
                                  keywords: ["Claude Code", "Terminal", "iTerm2", "Ghostty", "tmux", "zellij", "Herdr", "cmux",
                                             "Warp", "Orca", "WezTerm", "kitty"],
                                  anchoredKeywords: sessions + desktop),
            SettingsDirectoryItem(page: .approvals, title: pages.approvals, icon: "checkmark.shield",
                                  anchoredKeywords: approvals),
            SettingsDirectoryItem(page: .phone, title: pages.phone, icon: "iphone.gen3",
                                  keywords: ["phone"],
                                  anchoredKeywords: phone + [(webhookCard, [PhoneApprovalStrings.channelsTitle])]),
            SettingsDirectoryItem(page: .hooks, title: HooksPageStrings.title, icon: "point.3.connected.trianglepath.dotted",
                                  keywords: ["hooks", "Claude Code", "Codex", "Gemini", "Copilot", "OpenCode", "Cursor",
                                             "settings.json", HooksPageStrings.repairTitle, HooksPageStrings.otherTools,
                                             HooksPageStrings.removeEverything]),
        ]
    }
}
