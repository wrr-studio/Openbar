// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

import Foundation

/// A Settings search result for a setting inside a page lands on that
/// setting's section, not on the top of the page or nowhere (#488).
enum SettingsSearchLandingTests {
    static func run(_ suite: TestSuite) {
        searchRows(suite)
        dynamicIslandLandings(suite)
        directoryItems(suite)
        directoryContract(suite)
    }

    /// A directory entry keeps each keyword paired with its section and its
    /// feature, whichever of the three lists the keyword came from.
    private static func directoryItems(_ suite: TestSuite) {
        let island = SettingsDirectoryItem(
            page: .notch, title: "Dynamic Island", icon: "macbook",
            keywords: ["notch", "island"],
            anchoredKeywords: [(.notchCalendar, ["Reminders", "iCal"]),
                               (.notchFeedback, ["mute"])],
            featureKeywords: [(.keepAwake, ["Keep awake"])])
        suite.expect(island.keywords == ["notch", "island", "Reminders", "iCal", "mute", "Keep awake"]
                && island.keywordAnchors == [nil, nil, .notchCalendar, .notchCalendar, .notchFeedback, nil]
                && island.keywordFeatures == [nil, nil, nil, nil, nil, .keepAwake],
               "a directory entry pairs each keyword with its own section and feature")
        let plain = SettingsDirectoryItem(page: .cleaner, title: "Cleaner", icon: "sparkles",
                                          keywords: ["Schedule"])
        suite.expect(plain.keywordAnchors == [nil] && plain.keywordFeatures == [nil],
               "an entry without sections leaves every keyword on its page")
    }

    private static func searchRows(_ suite: TestSuite) {
        let all: (AppFeature) -> Bool = { _ in true }
        let island = SettingsSearchItem(
            id: .page(.notch), destination: FeatureSettingsDestination(.notch),
            title: "Dynamic Island", icon: "macbook",
            keywords: ["notch", "Discord", "mute", "Lock screen", "elsewhere"],
            keywordFeatures: [nil, nil, nil, nil, nil],
            keywordAnchors: [nil, .notchFeedback, .notchFeedback, .notchLockScreen, .whatsAppDownloads],
            feature: .notch)
        let phone = SettingsSearchItem(
            id: .page(.phone), destination: FeatureSettingsDestination(.phone),
            title: "Phone", icon: "iphone.gen3",
            keywords: ["phone", "Telegram", "Discord webhook"], keywordFeatures: [nil, nil, nil],
            keywordAnchors: [nil, .phoneTelegram, .phoneWebhook])
        func destinations(_ query: String, items: [SettingsSearchItem] = [],
                          isAvailable: @escaping (AppFeature) -> Bool = all)
            -> [String: FeatureSettingsDestination] {
            let groups = SettingsSearchSupport.groupedMatchingItems(
                query: query, items: [island, phone] + items, isAvailable: isAvailable)
            var result: [String: FeatureSettingsDestination] = [:]
            for suggestion in groups.flatMap(\.suggestions) {
                result[suggestion.title] = SettingsSearchSupport.route(
                    for: suggestion, isAvailable: isAvailable).destination
            }
            return result
        }

        suite.expect(destinations("lock")["Lock screen"]
                == FeatureSettingsDestination(.notch, sectionAnchor: .notchLockScreen),
               "Lock screen opens the Dynamic Island page on its section")
        suite.expect(destinations("telegram")["Telegram"]
                == FeatureSettingsDestination(.phone, sectionAnchor: .phoneTelegram),
               "Telegram opens the Phone page on Telegram's card (#615)")
        let discord = destinations("discord")
        suite.expect(discord["Discord"] == FeatureSettingsDestination(.notch, sectionAnchor: .notchFeedback)
                && discord["Discord webhook"]
                    == FeatureSettingsDestination(.phone, sectionAnchor: .phoneWebhook),
               "Discord's mute and Discord's webhook are two rows, each landing on its own page and section")
        suite.expect(destinations("notch")["notch"] == FeatureSettingsDestination(.notch),
               "a keyword without a section still opens its page")
        suite.expect(destinations("elsewhere")["elsewhere"] == FeatureSettingsDestination(.notch),
               "a section of another page is never asked for, the row opens its own page")
        let islandFeatures = Set(FeatureVisibilitySupport.features(for: .notch))
        suite.expect(destinations("lock", isAvailable: { !islandFeatures.contains($0) }).isEmpty,
               "with the island removed, its sections are not offered")
        suite.expect(destinations("telegram", isAvailable: { $0 != .notchAgents }).isEmpty,
               "with AI agents removed, what is on the Agents pages is not offered")

        // A page that has both feature keywords and section keywords keeps
        // each kind on its own destination.
        let cleaner = SettingsSearchItem(
            id: .page(.cleaner), destination: FeatureSettingsDestination(.cleaner),
            title: "Cleaner", icon: "sparkles",
            keywords: ["Schedule", "WhatsApp downloads"],
            keywordFeatures: [nil, nil],
            keywordAnchors: [nil, .whatsAppDownloads],
            feature: .cleaner)
        let cleanerRows = destinations("w", items: [cleaner])
        suite.expect(cleanerRows["WhatsApp downloads"]
                == FeatureSettingsDestination(.cleaner, sectionAnchor: .whatsAppDownloads),
               "WhatsApp downloads opens its own tool on the Cleaner page")
        suite.expect(destinations("schedule", items: [cleaner])["Schedule"]
                == FeatureSettingsDestination(.cleaner),
               "the cleaner's schedule stays on the page itself")

        // Keywords and their sections stay paired when the lists are uneven.
        let short = SettingsSearchItem(
            id: .page(.notch), destination: FeatureSettingsDestination(.notch),
            title: "Dynamic Island", icon: "macbook",
            keywords: ["Lock screen", "notification content"], keywordFeatures: [nil, nil],
            keywordAnchors: [.notchLockScreen], feature: .notch)
        let shortGroups = SettingsSearchSupport.groupedMatchingItems(
            query: "content", items: [short], isAvailable: all)
        suite.expect(shortGroups.flatMap(\.suggestions).first.map {
            SettingsSearchSupport.route(for: $0, isAvailable: all).destination
        } == FeatureSettingsDestination(.notch),
               "a keyword past the end of the section list opens the page")
    }

    private static func dynamicIslandLandings(_ suite: TestSuite) {
        let islandAnchors = SettingsSectionAnchor.allCases.filter { $0.page == .notch }
        suite.expect(!islandAnchors.isEmpty && islandAnchors.allSatisfy { NotchSettingsLanding($0) != nil },
               "every section of the Dynamic Island page has a tab to land on")
        suite.expect(SettingsSectionAnchor.allCases.filter { $0.page != .notch }
                .allSatisfy { NotchSettingsLanding($0) == nil },
               "sections of other pages never switch the island's tabs")
        suite.expect(NotchSettingsLanding(.notchSessions) == NotchSettingsLanding(tab: .content, module: .sessions),
               "the island's Sessions row stays under its section of the Content tab (#615)")
        suite.expect(NotchSettingsLanding(.notchFeedback) == NotchSettingsLanding(tab: .activity)
                && NotchSettingsLanding(.notchLockScreen) == NotchSettingsLanding(tab: .activity)
                && NotchSettingsLanding(.notchDestinations) == NotchSettingsLanding(tab: .behavior)
                && NotchSettingsLanding(.notchIslandStyle) == NotchSettingsLanding(tab: .layout)
                && NotchSettingsLanding(.notchKeepAwakeActivity)
                    == NotchSettingsLanding(tab: .content, module: .controls),
               "each section opens the tab that draws it")
        // The island's own features land on their section from a feature row,
        // the Features page or the Command Bar, which name the feature.
        suite.expect(NotchSettingsLanding(feature: .notchAgents) == NotchSettingsLanding(tab: .content, module: .agents)
                && NotchSettingsLanding(feature: .notchTimer) == NotchSettingsLanding(tab: .content, module: .timer)
                && NotchSettingsLanding(feature: .notchLyrics) == NotchSettingsLanding(tab: .content, module: .music)
                && NotchSettingsLanding(feature: .notchGestures) == NotchSettingsLanding(tab: .behavior)
                && NotchSettingsLanding(feature: .notch) == nil
                && NotchSettingsLanding(feature: .notchMascot) == nil,
               "an island feature's row opens its own section, the page and the companion keep their own routes")
        suite.expect(FeatureVisibilitySupport.features(for: .notch)
                .filter { $0 != .notch && $0 != .notchMascot }
                .allSatisfy { NotchSettingsLanding(feature: $0) != nil }
                && AppFeature.allCases.filter { $0.settingsDestination.page != .notch }
                    .allSatisfy { NotchSettingsLanding(feature: $0) == nil },
               "every feature of the island has a section to land on, and no other feature switches its tabs")
        suite.expect(NotchModule.allCases.allSatisfy { module in
            guard let anchor = NotchSettingsLanding.headerAnchor(for: module) else { return true }
            return NotchSettingsLanding(anchor) == NotchSettingsLanding(tab: .content, module: module)
        }, "a section's header anchor opens that section")
        let pages: Set<SettingsPage> = [.notch, .sessions, .approvals, .phone, .about, .cleaner]
        suite.expect(SettingsSectionAnchor.searchSections.allSatisfy {
            FeatureSettingsDestination($0.page, sectionAnchor: $0).hasValidSectionAnchor && pages.contains($0.page)
        } && SettingsSectionAnchor.searchSections.isSuperset(of: SettingsSectionAnchor.allCases.filter {
            [.notch, .sessions, .approvals, .phone].contains($0.page)
        }), "search-only sections belong to the Dynamic Island, Agents, About and Cleaner pages")
    }

    /// The directory itself needs the running app's services, so its island
    /// keywords are checked in the source: each sits in a section group. The
    /// Agents group's entries run as they are, in AgentPagesTests.
    private static func directoryContract(_ suite: TestSuite) {
        let source = (try? String(contentsOfFile: "Sources/Openbar/UI/Settings/SettingsDirectory.swift",
                                  encoding: .utf8)) ?? ""
        guard let start = source.range(of: "SettingsDirectoryItem(page: .notch,"),
              let end = source.range(of: "SettingsDirectoryItem(page: .notchMascot,", range: start.upperBound..<source.endIndex)
        else {
            suite.expect(false, "the Dynamic Island entry is in the settings directory")
            return
        }
        let entry = String(source[start.lowerBound..<end.lowerBound])
        func group(_ anchor: String) -> String {
            guard let open = entry.range(of: "(.\(anchor), [") else { return "" }
            let rest = entry[open.upperBound...]
            return String(rest[..<(rest.range(of: "])")?.lowerBound ?? rest.endIndex)])
        }
        suite.expect(group("notchFeedback").contains("\"Discord\""), "Discord's mute lands on its section")
        suite.expect(["xAI", "management key", "prepaid", "balance", "billing"].allSatisfy { group("notchAgentsTeam").contains("\"\($0)\"") }
                && group("notchAgentsTeam").contains("teamCredit"),
               "an xAI API team's credit is found by its key and its money (#602)")
        let pageLevel = entry.range(of: "keywords: [").map { open -> String in
            let rest = entry[open.upperBound...]
            return String(rest[..<(rest.range(of: "]")?.lowerBound ?? rest.endIndex)])
        } ?? ""
        suite.expect(pageLevel.contains("\"notch\"") && !pageLevel.contains("Telegram")
                && !pageLevel.contains("Discord"),
               "only the page's own description and name are left without a section")
        let named = source.components(separatedBy: "(.").dropFirst().compactMap {
            $0.split(separator: ",", maxSplits: 1).first.map(String.init)
        }
        let agents = agentItems(.enUS, claudeDesktop: true, webhook: true).flatMap(\.keywordAnchors)
            .compactMap { $0?.rawValue }
        suite.expect(Set(SettingsSectionAnchor.searchSections.map(\.rawValue)).isSubset(of: Set(named + agents)),
               "every search-only section is reached by at least one keyword")
        suite.expect(entry.contains("(.notchSessions, [FeatureStrings.notchClaudeSessions(language).title])")
                && !entry.contains("PhoneApprovalStrings") && !entry.contains("VoiceReplyStrings"),
               "of the session words the island's page keeps its row's own, the rest is on the Agents pages (#615)")
        suite.expect(source.contains("keywordAnchors: item.keywordAnchors"),
               "the directory hands each page's keyword sections to its search row")
    }
}
