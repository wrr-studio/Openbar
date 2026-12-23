// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The first run about agent sessions (#168): its setup and the sample
/// request Try it puts in the island.
enum OnboardingAgentTests {
    static func run(_ suite: TestSuite) {
        suite.run("onboarding agents setup") { setup(suite) }
        suite.run("onboarding sample request") { sample(suite) }
        suite.run("onboarding agent tiles") { tiles(suite) }
        suite.run("onboarding strings") { strings(suite) }
    }

    static func setup(_ suite: TestSuite) {
        suite.expect(FeaturePreset.allCases.first == .agents && FeaturePreset.recommended == .agents,
                     "the AI agents setup leads and is the one picked for a new install")
        suite.expect(FeaturePreset.agents.features == [.notch, .notchAgents],
                     "the AI agents setup installs the island and its agents feature, nothing else")
        suite.expect(Set(FeaturePreset.agents.enableKeys)
                        == [DefaultsKey.notchEnabled, DefaultsKey.notchSessionsEnabled, DefaultsKey.notchAgentsEnabled],
                     "the AI agents setup switches the island and its Sessions page on")
        let name = "com.openbar.tests.onboarding-agents.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { return suite.expect(false, "defaults suite") }
        defer { defaults.removePersistentDomain(forName: name) }
        for feature in AppFeature.allCases { defaults.set(FeaturePreset.agents.features.contains(feature),
                                                          forKey: feature.availabilityKey) }
        for key in FeaturePreset.agents.enableKeys { defaults.set(true, forKey: key) }
        suite.expect(NotchClaudeSessionsSupport.isEnabled(in: defaults),
                     "after the AI agents setup, sessions run with no visit to Settings")
    }

    static func sample(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_792_600_000)
        let home = URL(fileURLWithPath: "/Users/someone")
        let waiting = ClaudeSessionSample.waiting(round: 3, home: home, now: now)
        suite.expect(waiting.id == ClaudeSessionSample.id && waiting.phase == .waitingPermission,
                     "the sample waits for permission, under its own id")
        suite.expect(waiting.permission?.requestID == "openbar-sample-3" && waiting.permission?.detail == "npm test",
                     "each showing gets its own request, with the command in full")
        suite.expect(waiting.hooked && waiting.pid == 0 && waiting.host == .unknown,
                     "the sample is answerable in the island but has no process or terminal")
        suite.expect(waiting.cwd == "/Users/someone/Projects/sample-app", "the sample lives in a made-up project")

        let allowed = ClaudeSessionSample.answered(waiting, allowed: true, now: now.addingTimeInterval(2))
        suite.expect(allowed.permission == nil && allowed.phase == .runningTool
                        && allowed.currentTool?.summary == "npm test",
                     "an allowed sample runs its command")
        let denied = ClaudeSessionSample.answered(waiting, allowed: false, now: now.addingTimeInterval(2))
        suite.expect(denied.permission == nil && denied.phase == .finished && denied.currentTool == nil,
                     "a denied sample stops")
        let finished = ClaudeSessionSample.finished(allowed, now: now.addingTimeInterval(4))
        suite.expect(finished.phase == .finished && finished.currentTool == nil
                        && finished.timeline.count == 1 && finished.timeline.first?.finished != nil,
                     "the command finishes into the timeline")
    }

    static func tiles(_ suite: TestSuite) {
        typealias Tiles = OnboardingAgentTiles
        let agents = ClaudeSessionProvider.agents
        /// Every agent's state with these ones here and their hooks in.
        func states(_ here: Set<ClaudeSessionProvider>) -> [ClaudeSessionProvider: Tiles.State] {
            let answers = Dictionary(uniqueKeysWithValues: ClaudeSessionProvider.installedAgents.map { provider in
                (provider, (state: here.contains(provider) ? AgentHookInstaller.State.installed : .missing,
                            present: here.contains(provider)))
            })
            return Dictionary(uniqueKeysWithValues: agents.map { provider in
                if provider == .claude || provider == .codex {
                    return (provider, here.contains(provider) ? .connected : .missing)
                }
                return (provider, provider.installsHooks
                    ? Tiles.hooked(provider, answers: answers, failed: false)
                    : Tiles.hookless(provider, present: here))
            })
        }
        let total = agents.count - 1

        suite.expect(Tiles.found(before: [], states: states([.kiro])) == [.kiro]
                        && Tiles.more(found: [.kiro]).count == total - 1,
                     "with only Kiro CLI here, it is the one tile and the rest are counted")
        suite.expect(Tiles.settled(states([])) && Tiles.found(before: [], states: states([])).isEmpty
                        && Tiles.more(found: []).count == total,
                     "with nothing here there are no tiles and every agent is listed, Trae once")
        suite.expect(Tiles.found(before: [], states: states(Set(agents))) == agents && Tiles.more(found: agents).isEmpty,
                     "with everything here nothing is left to count")
        suite.expect(Tiles.found(before: [.kiro, .qwen], states: states([.gemini, .kiro, .qwen])) == [.kiro, .qwen, .gemini],
                     "an agent found later goes last and the others keep their places")
        suite.expect(!Tiles.more(found: [.traecli]).contains(.trae) && !Tiles.more(found: []).contains(.traecli),
                     "Trae and Trae CLI count as one agent")
        for provider in [ClaudeSessionProvider.cline, .goose, .aider] {
            suite.expect(states([provider])[provider] == .ready && states([])[provider] == .missing
                            && Tiles.hookless(provider, present: nil) == .checking,
                         "\(provider.displayName) is ready when it is here, and never left checking")
        }
        suite.expect(Tiles.hooked(.gemini, answers: nil, failed: false) == .checking
                        && Tiles.hooked(.gemini, answers: [:], failed: false) == .missing
                        && Tiles.hooked(.gemini, answers: [.gemini: (.missing, true)], failed: false) == .connecting
                        && Tiles.hooked(.gemini, answers: [.gemini: (.missing, true)], failed: true) == .failed
                        && Tiles.hooked(.gemini, answers: [.gemini: (.unreadable, true)], failed: false) == .failed
                        && Tiles.hooked(.gemini, answers: [.gemini: (.unreadable, false)], failed: false) == .missing,
                     "a hook agent's tile follows its hooks, and one that isn't here gets none")
        suite.expect(Tiles.hooked(.gemini, answers: [.gemini: (.missing, true)], failed: false, leftAlone: true) == .off
                        && Tiles.hooked(.gemini, answers: [.gemini: (.installed, true)], failed: false, leftAlone: true) == .connected,
                     "an agent the person turned off doesn't stay connecting")
        suite.expect(Tiles.hooked(.gemini, answers: [.gemini: (.installed, false)], failed: false) == .missing,
                     "an agent uninstalled with its hooks left behind loses its tile")
        suite.expect(Set(agents) == Set([.claude, .codex] + ClaudeSessionProvider.hookAgents)
                        && Tiles.more(found: [], agents: [.kiro]) == [.kiro],
                     "the step takes its agents from the list the rest of the app reads")
    }

    static func strings(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let text = FeatureStrings.onboarding(language)
            let all = [text.welcomeTitle, text.welcomeBody, text.welcomeToolkit, text.setupTitle, text.setupAgentsName,
                       text.setupAgentsDesc, text.agentsTitle, text.agentsBody, text.agentsNone,
                       text.agentsSupported, text.permissionsTitle, text.tryTitle,
                       text.tryBody, text.tryButton, text.doneTitle, text.doneBody, text.skip]
            suite.expect(all.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                         "onboarding speaks \(language.rawValue)")
            suite.expect(text.agentsMoreFormat.components(separatedBy: "%d").count == 2,
                         "the count of other agents has its place (\(language.rawValue))")
            suite.expect(!all.contains { $0.localizedCaseInsensitiveContains("black hole") },
                         "no onboarding text names the old icon (\(language.rawValue))")
            if language != .enUS {
                suite.expect(text.welcomeTitle != OnboardingStrings.enUS.welcomeTitle,
                             "the welcome is translated (\(language.rawValue))")
            }
        }
    }
}
