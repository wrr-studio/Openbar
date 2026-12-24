// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import SwiftUI

/// Approval rules for every agent (#513), open on the Approvals page: the list,
/// each with its action and an on/off switch, and a form for a new one that
/// "Make a rule…" on a permission card fills in. The same layout and words
/// as the Windows and Linux settings.
struct SessionRulesSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var draft = ApprovalRules.draft
    @State private var rules: [ApprovalRules.Rule] = ApprovalRules.rules(defaults: .standard)
    @State private var target: ApprovalRules.Target = .command
    @State private var action: ApprovalRules.Action = .allow
    @State private var pattern = ""
    @State private var folder = ""
    @State private var agents: Set<String> = []
    @State private var outside = false
    @State private var refused = false
    @FocusState private var patternFocused: Bool

    /// The agents a rule can name; the same list as RULE_AGENTS on Windows.
    static let agentChoices: [ClaudeSessionProvider] = [
        .claude, .codex, .gemini, .copilot, .opencode, .vibe, .goose, .droid, .qwen, .kiro, .grok,
    ]

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    var body: some View {
        SettingsFoldingCard(symbol: "checklist", title: text.rulesTitle,
                            state: AgentPagesSummary.rules(rules, language: l10n.language),
                            anchor: .approvalsRules, startsOpen: true) {
            VStack(alignment: .leading, spacing: 8) {
                SettingsSubCaption(text.rulesCaption)
                ForEach(rules) { rule in row(rule) }
                form
            }
            .padding(.leading, settingsRowTextInset)
        }
        .onAppear { take(draft.rule) }
        .onReceive(draft.$rule.receive(on: DispatchQueue.main)) { take($0) }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)) { _ in
            let stored = ApprovalRules.rules(defaults: .standard)
            if stored != rules { rules = stored }
        }
    }

    // MARK: List

    private func row(_ rule: ApprovalRules.Rule) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(rule.pattern)
                    .font(.system(.callout, design: rule.target == .command ? .monospaced : .default))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(rule.pattern)
                Text(scope(rule))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(scope(rule))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Picker(text.ruleActionLabel, selection: Binding(
                get: { rule.action },
                set: { new in update(rule.id) { $0.action = new; if new == .allow { $0.outside = false } } }
            )) {
                ForEach(ApprovalRules.Action.allCases, id: \.self) { Text(text.ruleAction($0)).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            Toggle(rule.pattern, isOn: Binding(get: { rule.on }, set: { on in update(rule.id) { $0.on = on } }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            Button {
                save(rules.filter { $0.id != rule.id })
            } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(text.ruleRemove)
            .accessibilityLabel(text.ruleRemove)
        }
    }

    /// "Command · ~/w/app · Claude Code, Codex": what, where and for whom.
    private func scope(_ rule: ApprovalRules.Rule) -> String {
        var parts = [text.ruleTarget(rule.target)]
        if rule.outside { parts.append(text.ruleOutside) }
        let folder = rule.folder?.trimmingCharacters(in: .whitespaces) ?? ""
        parts.append(folder.isEmpty ? text.ruleAllProjects : (folder as NSString).abbreviatingWithTildeInPath)
        let names = rule.agents.map { ClaudeSessionProvider(rawValue: $0)?.displayName ?? $0 }
        parts.append(names.isEmpty ? text.ruleAllAgents : names.joined(separator: ", "))
        return parts.joined(separator: " · ")
    }

    // MARK: New rule

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text.ruleNew)
                .font(.callout.weight(.semibold))
                .padding(.top, 6)
            // One under the other in the languages where both don't fit on a
            // line, and a menu where a row is too long by itself, as in French:
            // a row wider than the page moves all of it aside.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { targetChoice; actionChoice }
                    .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 8) { targetChoice; actionChoice }
                    .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 8) {
                    targetChoice.pickerStyle(.menu)
                    actionChoice.pickerStyle(.segmented)
                }
            }
            TextField(text.ruleFolder, text: $folder, prompt: Text(text.ruleAllProjects))
                .textFieldStyle(.roundedBorder)
            VStack(alignment: .leading, spacing: 4) {
                Text(text.ruleAgents).font(.caption).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Self.agentChoices, id: \.self) { provider in
                            Toggle(provider.displayName, isOn: Binding(
                                get: { agents.contains(provider.rawValue) },
                                set: { on in
                                    if on { agents.insert(provider.rawValue) } else { agents.remove(provider.rawValue) }
                                }
                            ))
                            .toggleStyle(.button)
                            .controlSize(.small)
                        }
                    }
                }
            }
            if target == .command, action != .allow {
                Toggle(text.ruleOutside, isOn: $outside).toggleStyle(.checkbox)
            }
            HStack(spacing: 8) {
                TextField(text.rulePattern(target), text: $pattern)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: target == .command ? .monospaced : .default))
                    .focused($patternFocused)
                    .onSubmit(add)
                    .onChange(of: pattern) { _, _ in refused = false }
                Button(text.ruleAdd, action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(pattern.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if refused {
                Label(text.ruleRefused, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// What the new rule is about.
    private var targetChoice: some View {
        Picker(text.ruleWhat, selection: $target) {
            ForEach(ApprovalRules.Target.allCases, id: \.self) { Text(text.ruleTarget($0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
    }

    /// What the new rule does.
    private var actionChoice: some View {
        Picker(text.ruleActionLabel, selection: $action) {
            ForEach(ApprovalRules.Action.allCases, id: \.self) { Text(text.ruleAction($0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
    }

    private func add() {
        guard let cleaned = ApprovalRules.cleanedPattern(target, pattern) else {
            refused = true
            return
        }
        let place = folder.trimmingCharacters(in: .whitespaces)
        let rule = ApprovalRules.Rule(
            id: "rule.\(UUID().uuidString)", action: action, target: target, pattern: cleaned,
            outside: target == .command && action != .allow && outside, folder: place.isEmpty ? nil : place,
            agents: ApprovalRules.agentOrder(agents, choices: Self.agentChoices.map(\.rawValue)))
        save(rules + [rule])
        pattern = ""
        outside = false
        refused = false
    }

    /// Fills the form from "Make a rule…" (#513), and puts the cursor in it.
    private func take(_ rule: ApprovalRules.Rule?) {
        guard let rule else { return }
        draft.rule = nil
        target = rule.target
        action = rule.action
        pattern = rule.pattern
        folder = rule.folder ?? ""
        agents = Set(rule.agents)
        outside = rule.outside
        refused = false
        DispatchQueue.main.async { patternFocused = true }
    }

    private func update(_ id: String, _ change: (inout ApprovalRules.Rule) -> Void) {
        var next = rules
        guard let index = next.firstIndex(where: { $0.id == id }) else { return }
        change(&next[index])
        save(next)
    }

    private func save(_ next: [ApprovalRules.Rule]) {
        rules = next
        ApprovalRules.save(next)
        ClaudeSessionService.shared.syncWithPreferences()
    }
}
