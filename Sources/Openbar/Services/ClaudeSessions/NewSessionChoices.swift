// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What New session last started with in one project (#270): its agent,
/// account, model, effort, worktree, safe commands and where it ran. Every
/// field is optional, so a later field reads as unset in an older entry.
struct NewSessionChoices: Codable, Equatable {
    var agent: String?
    /// The Claude account's config folder.
    var account: String?
    /// The model key per agent (its raw value).
    var models: [String: String]?
    /// The effort per agent and model (#289), by `effortKey`; "" is the
    /// model's default.
    var efforts: [String: String]?
    var worktree: Bool?
    var background: Bool?
    var safe: Bool?
    /// Suggested commands turned off.
    var safeOff: [String]?
    /// Commands the person added, kept on until removed.
    var safeCustom: [String]?
    var used: Date?

    /// Where an effort is kept: the agent's raw value and the model's key
    /// ("" for the agent's default model).
    static func effortKey(agent: String, model: String) -> String { "\(agent)|\(model)" }

    /// What a session starts with. Grok CLI takes a moment to say which
    /// models it has: until then, what it last started with goes along, and
    /// Grok itself falls back to its default if it no longer has it (#602).
    static func starts(agent: ClaudeSessionProvider, model: NewSessionModel?, effort: NewSessionEffort?,
                       last: (model: String, effort: String?)) -> (model: String?, effort: String?) {
        guard model == nil, agent == .grok else { return (model?.id, effort?.id) }
        return (last.model.isEmpty ? nil : last.model, last.effort.flatMap { $0.isEmpty ? nil : $0 })
    }
}

/// The choices of each project, kept by its path in one defaults entry.
enum NewSessionChoiceStore {
    /// How many projects are kept; the least recently used go first.
    static let limit = 50

    static func all(_ defaults: UserDefaults = .standard) -> [String: NewSessionChoices] {
        guard let data = defaults.data(forKey: DefaultsKey.notchNewSessionByProject),
              let decoded = try? JSONDecoder().decode([String: NewSessionChoices].self, from: data) else { return [:] }
        return decoded
    }

    static func load(_ path: String, _ defaults: UserDefaults = .standard) -> NewSessionChoices? {
        all(defaults)[path]
    }

    static func save(_ choices: NewSessionChoices, for path: String, now: Date = Date(), _ defaults: UserDefaults = .standard) {
        var entries = all(defaults)
        var choices = choices
        choices.used = now
        entries[path] = choices
        if entries.count > limit {
            let oldest = entries.sorted { ($0.value.used ?? .distantPast) < ($1.value.used ?? .distantPast) }
            for (key, _) in oldest.prefix(entries.count - limit) { entries[key] = nil }
        }
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: DefaultsKey.notchNewSessionByProject)
        }
    }

    /// The efforts all projects last started with, for a project with none
    /// of its own.
    static func lastEfforts(_ defaults: UserDefaults = .standard) -> [String: String] {
        defaults.dictionary(forKey: DefaultsKey.notchNewSessionEfforts) as? [String: String] ?? [:]
    }

    static func rememberEffort(_ effort: String, for key: String, _ defaults: UserDefaults = .standard) {
        var efforts = lastEfforts(defaults)
        efforts[key] = effort
        defaults.set(efforts, forKey: DefaultsKey.notchNewSessionEfforts)
    }

    /// The model key an agent last started with in a project, else in any,
    /// as New session picks it first (#497: the phone offers it first).
    static func lastModel(agent: String, path: String, _ defaults: UserDefaults = .standard) -> String? {
        if let model = load(path, defaults)?.models?[agent] { return model }
        switch agent {
        case ClaudeSessionProvider.claude.rawValue: return defaults.string(forKey: DefaultsKey.notchNewSessionClaudeModel)
        case ClaudeSessionProvider.codex.rawValue: return defaults.string(forKey: DefaultsKey.notchNewSessionCodexModel)
        case ClaudeSessionProvider.grok.rawValue: return defaults.string(forKey: DefaultsKey.notchNewSessionGrokModel)
        default: return nil
        }
    }

    /// The effort an agent's model last started with in a project, else in any.
    static func lastEffort(agent: String, model: String, path: String, _ defaults: UserDefaults = .standard) -> String? {
        let key = NewSessionChoices.effortKey(agent: agent, model: model)
        return load(path, defaults)?.efforts?[key] ?? lastEfforts(defaults)[key]
    }

    /// What a session started from the phone was started with (#497),
    /// kept as New session keeps its own: for the project, and as the last
    /// of all projects. `effort` nil when the model takes none.
    static func remember(agent: String, model: String, effort: String?, for path: String, now: Date = Date(),
                         _ defaults: UserDefaults = .standard) {
        var choices = load(path, defaults) ?? NewSessionChoices()
        choices.agent = agent
        choices.models = (choices.models ?? [:]).merging([agent: model]) { _, new in new }
        if let effort {
            let key = NewSessionChoices.effortKey(agent: agent, model: model)
            choices.efforts = (choices.efforts ?? [:]).merging([key: effort]) { _, new in new }
            rememberEffort(effort, for: key, defaults)
        }
        save(choices, for: path, now: now, defaults)
        defaults.set(agent, forKey: DefaultsKey.notchNewSessionAgent)
        if agent == ClaudeSessionProvider.claude.rawValue { defaults.set(model, forKey: DefaultsKey.notchNewSessionClaudeModel) }
        if agent == ClaudeSessionProvider.codex.rawValue { defaults.set(model, forKey: DefaultsKey.notchNewSessionCodexModel) }
        if agent == ClaudeSessionProvider.grok.rawValue { defaults.set(model, forKey: DefaultsKey.notchNewSessionGrokModel) }
    }
}
