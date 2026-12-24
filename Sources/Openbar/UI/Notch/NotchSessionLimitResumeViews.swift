// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Continue after the limit resets (#511): the card on the page of a session
/// the plan's limit stopped, and the small mark on its row. The service plans
/// and sends the reply (SessionLimitResume.swift); these only show it and
/// flip the switch. Kept in step with LimitResume.tsx on Windows and Linux.
enum NotchSessionLimitResume {
    /// Time left as a clock: 4:05, or 1:02:09 past an hour.
    static func countdown(_ seconds: TimeInterval) -> String { SessionLimitResume.countdown(seconds) }

    static func time(_ date: Date, now: Date) -> String {
        NotchSessionLimitsSupport.resetText(date, now: now, locale: L10n.shared.language.formattingLocale())
    }

    /// What the card says under its title, by state.
    static func note(_ resume: SessionAutoContinue, now: Date, text: NotchClaudeSessionStrings) -> String? {
        switch resume.state {
        case .scheduled:
            return resume.on ? text.continueIn(SessionLimitResume.minutesLeft(resume.dueAt.timeIntervalSince(now),
                                                                    locale: L10n.shared.language.formattingLocale())) : nil
        case .sending:
            return text.continueSending
        case .continued:
            let at = time(resume.sentAt ?? now, now: now)
            return resume.late ? text.continuedLate(at) : text.continued(at)
        case .gaveUp:
            return text.continueGaveUp
        case .failed:
            return text.continueFailed
        }
    }

    static let tint = ClaudeSessionPhase.limited.tint
    static let symbol = "arrow.clockwise"
}

/// The card on the session's page, in the permission card's padding, radius
/// and tint, with the New session switch.
struct NotchSessionContinueCard: View {
    let session: ClaudeSession
    let resume: SessionAutoContinue
    let now: Date
    let text: NotchClaudeSessionStrings
    var size: CGFloat = 12

    private var reduceMotion: Bool { PanelMotion.reduceMotion }
    private var warns: Bool { resume.state == .gaveUp || resume.state == .failed }
    private var title: String { text.continueAt(NotchSessionLimitResume.time(resume.resetsAt, now: now)) }

    var body: some View {
        let tint = NotchSessionLimitResume.tint
        let note = NotchSessionLimitResume.note(resume, now: now, text: text)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label(resume.state == .scheduled ? title : text.continueTitle, systemImage: NotchSessionLimitResume.symbol)
                    .labelStyle(NotchClaudeSessionInlineLabel())
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if resume.state == .scheduled {
                    Toggle(text.continueSwitch, isOn: Binding(
                        get: { resume.on },
                        set: { on in ClaudeSessionService.shared.setAutoContinue(session.id, on: on) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    .tint(tint)
                    .help(text.continueSwitch)
                    .accessibilityLabel("\(text.continueSwitch), \(title)")
                }
            }
            if let note {
                Text(note)
                    .font(.system(size: size - 1))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(warns ? 0.9 : 0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    // The countdown rolls to its next second; reduced motion just shows it.
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                    .animation(reduceMotion ? nil : PanelMotion.value, value: note)
                    .id(resume.state)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -3)))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .festiveCard(cornerRadius: 12)
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.35), lineWidth: 1)
        }
        .animation(PanelMotion.disclosure, value: resume.state)
        .animation(PanelMotion.selection, value: resume.on)
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// The card growing in under the page's spring, or only fading with
    /// reduced motion (#511).
    func notchContinueCardTransition() -> some View {
        transition(PanelMotion.reduceMotion
                   ? .opacity
                   : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)),
                                 removal: .opacity))
    }
}

/// The mark on the row of a session that will continue by itself, with the
/// time left, in the auto mark's capsule.
struct NotchSessionContinueMark: View {
    let resume: SessionAutoContinue
    let now: Date
    let text: NotchClaudeSessionStrings
    var size: CGFloat = 9.5

    var body: some View {
        let tint = NotchSessionLimitResume.tint
        let help = text.continueAt(NotchSessionLimitResume.time(resume.resetsAt, now: now))
        HStack(spacing: 2) {
            Image(systemName: NotchSessionLimitResume.symbol)
                .font(.system(size: size - 1.5, weight: .bold))
            Text(NotchSessionLimitResume.countdown(resume.dueAt.timeIntervalSince(now)))
                .monospacedDigit()
        }
        .font(.system(size: size, weight: .semibold))
        .foregroundStyle(tint)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(tint.opacity(0.16), in: Capsule())
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help)
    }

    /// Shown only while a continue waits with its switch on.
    static func shows(_ session: ClaudeSession) -> SessionAutoContinue? {
        guard let resume = session.autoContinue, resume.state == .scheduled, resume.on else { return nil }
        return resume
    }
}

/// Settings › Sessions › Continue after the limit resets (#511), as
/// ContinueAfterLimit.tsx on Windows and Linux: Off, Ask on each session or
/// Always, and the reply Openbar types into the session.
struct SessionLimitResumeSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsContinueAfterLimit) private var modeRaw = SessionLimitResume.Mode.off.rawValue
    @AppStorage(DefaultsKey.notchSessionsContinueAfterLimitText) private var reply = SessionLimitResume.defaultText
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }
    private var mode: SessionLimitResume.Mode { SessionLimitResume.Mode(stored: modeRaw) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                SettingsRow(symbol: NotchSessionLimitResume.symbol, title: text.continueAfterLimitSetting) {
                    Picker(text.continueAfterLimitSetting, selection: Binding(get: { mode }, set: { modeRaw = $0.rawValue })) {
                        ForEach(SessionLimitResume.Mode.allCases, id: \.self) { Text(text.continueAfterLimitMode($0)).tag($0) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200)
                }
                caption(text.continueAfterLimitCaption)
            }
            if mode != .off {
                VStack(alignment: .leading, spacing: 4) {
                    SettingsRow(symbol: "text.cursor", title: text.continueAfterLimitText) {
                        TextField(SessionLimitResume.defaultText, text: $draft)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 200)
                            .focused($focused)
                            .onSubmit(save)
                            .accessibilityLabel(text.continueAfterLimitText)
                    }
                    caption(text.continueAfterLimitTextCaption)
                }
            }
        }
        .animation(PanelMotion.disclosure, value: mode)
        .onAppear { draft = reply }
        .onChange(of: reply) { _, stored in if !focused { draft = stored } }
        .onChange(of: focused) { _, isFocused in if !isFocused { save() } }
        .onDisappear(perform: save)
    }

    /// Kept as typed while blank; an empty reply saves as "continue".
    private func save() {
        let saved = SessionLimitResume.replyText(draft)
        draft = saved
        if saved != reply { reply = saved }
    }

    private func caption(_ words: String) -> some View {
        Text(words)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, settingsRowTextInset)
    }
}
