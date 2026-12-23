// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the first run says about each agent, and in what order (#614): the
/// ones found get a tile, the rest are counted and listed below them. The
/// Windows app decides the same in onboarding/model.ts.
enum OnboardingAgentTiles {
    typealias Provider = ClaudeSessionProvider

    enum State: Equatable {
        case checking, connecting, connected, ready, off, missing, failed
    }

    /// An agent that gets hooks or a plugin. `answers` is nil until the
    /// service looked; one it says nothing about isn't here, and one that is
    /// gone may have left its hooks behind. `leftAlone`: the service won't
    /// connect it, as the person asked.
    static func hooked(_ provider: Provider,
                       answers: [Provider: (state: AgentHookInstaller.State, present: Bool)]?,
                       failed: Bool, leftAlone: Bool = false) -> State {
        guard let answers else { return .checking }
        guard let hooks = answers[provider], hooks.present else { return .missing }
        if failed || hooks.state == .unreadable { return .failed }
        if hooks.state == .installed { return .connected }
        return leftAlone ? .off : .connecting
    }

    /// Cline, Goose and Aider get nothing put in, and neither does a Codex
    /// that never ran: here or not is all there is to say.
    static func hookless(_ provider: Provider, present: Set<Provider>?) -> State {
        guard let present else { return .checking }
        return present.contains(provider) ? .ready : .missing
    }

    static func settled(_ states: [Provider: State]) -> Bool { !states.values.contains(.checking) }

    /// The agents found, in the order they were: one found later goes last,
    /// so the others keep their places.
    static func found(before: [Provider], states: [Provider: State],
                      agents: [Provider] = Provider.agents) -> [Provider] {
        let here = agents.filter { ![.missing, .checking].contains(states[$0] ?? .missing) }
        return before.filter(here.contains) + here.filter { !before.contains($0) }
    }

    /// The other agents Openbar works with, each once.
    static func more(found: [Provider], agents: [Provider] = Provider.agents) -> [Provider] {
        var seen = Set(found.map(counted))
        return agents.map(counted).filter { seen.insert($0).inserted }
    }

    /// Trae and Trae CLI are one agent, as openbar.run counts them.
    private static func counted(_ provider: Provider) -> Provider { provider == .traecli ? .trae : provider }
}
