// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import SwiftUI

/// Where Grok's plan limits stand, and the management key of an xAI API team,
/// added here and never shown again (#602).
struct GrokAccountSettings: View {
    /// The page of xAI's console that makes management keys.
    static let keysPage = URL(string: "https://console.x.ai/team/default/management-keys")!

    let status: AgentGrokStatus
    /// Grok is on, so its CLI is asked for the plan.
    var showsPlan = true
    /// A key was added, whether or not the AI section is on to use it.
    let teamAdded: Bool
    @ObservedObject private var l10n = L10n.shared
    @State private var draft = ""
    @State private var adding = false
    @State private var removing = false
    @State private var problem: AgentXAITeam.Failure?
    /// The button just pressed leaves with its row: focus, VoiceOver's too,
    /// goes on to the next control.
    private enum Control { case key, check }
    @FocusState private var focus: Control?
    @AccessibilityFocusState private var spoken: Control?

    private var text: GrokAccountStrings { FeatureStrings.grokAccount(l10n.language) }
    private var locale: Locale { l10n.language.formattingLocale() }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 14) {
                if showsPlan { plan(now: context.date) }
                VStack(alignment: .leading, spacing: 14) {
                    Text(text.teamCredit).font(.subheadline.weight(.medium))
                    if teamAdded { team(now: context.date) } else { newKey }
                    caption(text.keyPrivacy)
                }
                .settingsSectionAnchor(.notchAgentsTeam)
            }
        }
    }

    @ViewBuilder private func plan(now: Date) -> some View {
        Text(text.limitsTitle).font(.subheadline.weight(.medium))
        check(at: status.checkedAt, now: now,
              failure: status.failure.map { NotchAgentSupport.grokFailure($0, language: l10n.language) })
        HStack(spacing: 8) {
            Button(text.checkNow) { AgentUsageService.shared.checkGrokPlan() }.disabled(status.checking)
            if status.checking { ProgressView().controlSize(.small) }
        }
        .controlSize(.small)
        caption(text.limitsPrivacy)
    }

    @ViewBuilder private func team(now: Date) -> some View {
        check(at: status.team.checkedAt, now: now,
              failure: status.team.failure.map { NotchAgentSupport.grokTeamFailure($0, language: l10n.language) })
        HStack(spacing: 8) {
            // Nothing asks while the AI section is off.
            if status.team.added {
                Button(text.checkNow) { AgentUsageService.shared.checkGrokTeam() }
                    .disabled(status.team.checking)
                    .focused($focus, equals: .check)
                    .accessibilityFocused($spoken, equals: .check)
            }
            Button(text.removeKey, action: remove).disabled(removing)
            if status.team.checking || removing { ProgressView().controlSize(.small) }
        }
        .controlSize(.small)
        trouble
    }

    @ViewBuilder private var trouble: some View {
        if let problem { warning(NotchAgentSupport.grokTeamFailure(problem, language: l10n.language), beneath: nil) }
    }

    @ViewBuilder private var newKey: some View {
        VStack(alignment: .leading, spacing: 6) {
            caption(text.teamExplanation)
            Link(text.getKey, destination: Self.keysPage).buttonStyle(.link).font(.callout)
        }
        HStack(spacing: 6) {
            SecureField(text.key, text: $draft)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .disabled(adding)
                .focused($focus, equals: .key)
                .accessibilityFocused($spoken, equals: .key)
                .onSubmit(add)
                .onChange(of: draft) { _, _ in problem = nil }
            if adding {
                ProgressView().controlSize(.small)
            } else {
                Button(text.addKey, action: add)
                    .controlSize(.small)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        trouble
    }

    private func add() {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !adding else { return }
        adding = true
        problem = nil
        AgentUsageService.shared.addGrokTeamKey(key) { failure in
            adding = false
            problem = failure
            guard failure == nil else { return }
            // The key leaves the field once it is kept.
            draft = ""
            move(to: .check)
        }
    }

    private func remove() {
        guard !removing else { return }
        removing = true
        problem = nil
        AgentUsageService.shared.removeGrokTeamKey { failure in
            removing = false
            problem = failure
            if failure == nil { move(to: .key) }
        }
    }

    /// Once the row it is on has come up.
    private func move(to control: Control) {
        DispatchQueue.main.async {
            focus = control
            spoken = control
        }
    }

    /// What the last check said, and when; nothing before the first one.
    @ViewBuilder private func check(at checked: Date?, now: Date, failure: String?) -> some View {
        let updated = checked.map { date in
            FeatureStrings.notchAgents(l10n.language)
                .updated(min(date, now).formatted(.relative(presentation: .named).locale(locale)))
        }
        if let failure {
            warning(failure, beneath: updated)
        } else if let updated {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(updated)
            }
            .font(.callout)
        }
    }

    private func warning(_ words: String, beneath: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(words)
                if let beneath { Text(beneath).foregroundStyle(.secondary) }
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func caption(_ words: String) -> some View {
        Text(words).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
