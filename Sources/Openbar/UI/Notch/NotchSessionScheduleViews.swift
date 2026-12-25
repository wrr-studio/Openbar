// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Start a session later, and queue a prompt for when a turn ends (#512):
/// the time picker New session's Start at… opens, the Scheduled list at the
/// top of Sessions, prompts kept unsent, and the queue under a working
/// session's reply field. The service keeps, starts and sends them
/// (SessionSchedule.swift); these only show them. Kept in step with
/// Later.tsx on Windows and Linux.
enum NotchSessionSchedule {
    /// The clock's white, a little dimmer than the counts: it waits, nothing runs.
    static let tint = Color.white.opacity(0.72)
    static let symbol = "clock"
    static let queueSymbol = "text.append"

    static func time(_ date: Date, now: Date) -> String {
        NotchSessionLimitsSupport.resetText(date, now: now, locale: L10n.shared.language.formattingLocale())
    }

    static func countdown(_ seconds: TimeInterval) -> String { SessionLimitResume.countdown(max(0, seconds)) }

    /// What a scheduled row says after its project and time, by state.
    static func note(_ start: SessionSchedule.ScheduledStart, now: Date, text: NotchClaudeSessionStrings) -> String {
        switch start.state {
        case .missed: return text.scheduledMissed(time(start.date, now: now))
        case .failed: return text.scheduledFailed(start.reason ?? text.sendFailed)
        case .starting: return text.scheduledStarting
        case .settingUp, .setupFailed: return setupNote(start, text: text)
        case .waiting:
            let left = text.scheduledIn(countdown(start.at - now.timeIntervalSince1970))
            return start.limitReset ? text.scheduledAtReset(left) : left
        }
    }

    /// When the limit of the agent's account lifts, from the limits the AI
    /// section already reads. Nil for agents with no limits, or before a
    /// reading; a Claude account the reading doesn't follow counts its own.
    static func accountReset(_ agent: ClaudeSessionProvider, accountPath: String?, now: Date) -> Date? {
        guard agent == .claude || agent == .codex || agent == .grok, let provider = agent.agent else { return nil }
        let usage = AgentUsageService.shared
        var windows = usage.snapshot.limits[provider]?.windows ?? []
        if agent == .claude, let accountPath, let followed = usage.claudeAccountID {
            let id = ClaudeAccounts.canonical(accountPath)
            if id != followed {
                guard let other = usage.claudeAccounts[id]?.current(at: now) else { return nil }
                windows = other.windows
            }
        }
        return SessionSchedule.accountReset(windows, now: now, anyWindow: agent == .grok)
    }

    /// Rows growing in under the list's spring, or only fading with reduced motion.
    static var rowTransition: AnyTransition {
        PanelMotion.reduceMotion
            ? .opacity
            : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)), removal: .opacity)
    }
}

// MARK: Picker

/// Today or tomorrow at a time, or when the agent's limit resets, with the
/// button that saves it: in New session's footer, and on a scheduled row's Edit.
struct NotchLaterPicker: View {
    let agent: ClaudeSessionProvider
    /// The Claude account's folder, whose limits count.
    let accountPath: String?
    let text: NotchClaudeSessionStrings
    /// The button's words for a time: "Start at 14:30", or Save on Edit.
    let confirm: (String) -> String
    var busy = false
    var initial: (date: Date, limitReset: Bool)? = nil
    let onPick: (Date, Bool) -> Void
    let onCancel: () -> Void

    private enum Choice: Hashable {
        case day(SessionSchedule.Day)
        case reset
    }

    @State private var choice: Choice = .day(.today)
    @State private var hour = 0
    @State private var minute = 0
    @State private var past = false
    @State private var ready = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
        .onAppear(perform: prepare)
        .onExitCommand(perform: onCancel)
    }

    private func prepare() {
        guard !ready else { return }
        ready = true
        let now = Date()
        if let initial {
            let pick = SessionSchedule.pick(of: initial.date, now: now)
            choice = initial.limitReset ? .reset : .day(pick.day)
            hour = pick.hour
            minute = pick.minute
        } else {
            let pick = SessionSchedule.firstPick(now: now)
            choice = .day(pick.day)
            hour = pick.hour
            minute = pick.minute
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let reset = NotchSessionSchedule.accountReset(agent, accountPath: accountPath, now: now)
        // The reset went away (the reading moved on): back to a time.
        let shown: Choice = choice == .reset && reset == nil ? .day(.today) : choice
        let at = date(for: shown, reset: reset, now: now)
        let time = NotchSessionSchedule.time(at, now: now)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(NotchButtonStyle(cornerRadius: 8))
                .help(text.laterCancel)
                .accessibilityLabel(text.laterCancel)
                HStack(spacing: 2) {
                    chip(.day(.today), label: text.laterToday, shown: shown)
                    chip(.day(.tomorrow), label: text.laterTomorrow, shown: shown)
                    if let reset {
                        chip(.reset, label: NotchSessionSchedule.time(reset, now: now), shown: shown,
                             symbol: "arrow.clockwise", help: text.laterLimitReset)
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .padding(2)
                .background(.white.opacity(0.06), in: Capsule(style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(text.laterStartAt)
                if shown != .reset {
                    HStack(spacing: 2) {
                        NotchLaterClockField(title: text.laterHour, size: 24, big: 1, value: $hour)
                        Text(":").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                        NotchLaterClockField(title: text.laterMinute, size: 60, big: 15, value: $minute)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
                Spacer(minLength: 4)
                Button { pick(at) } label: {
                    ZStack {
                        HStack(spacing: 5) {
                            Image(systemName: NotchSessionSchedule.symbol).font(.system(size: 10, weight: .bold))
                            Text(confirm(time))
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .opacity(busy ? 0 : 1)
                        if busy {
                            ProgressView().controlSize(.small).scaleEffect(0.7).tint(.white)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .frame(height: 28)
                    .background(agent.tint.opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(NotchButtonStyle(cornerRadius: 8))
                .disabled(busy)
                .help(confirm(time))
                .accessibilityLabel(confirm(time))
            }
            if past {
                Text(text.laterPast)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.5))
                    .transition(.opacity.combined(with: .offset(y: 3)))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(PanelMotion.selection, value: shown)
        .animation(PanelMotion.disclosure, value: past)
        .animation(PanelMotion.disclosure, value: reset == nil)
        .onChange(of: hour) { _, _ in past = false }
        .onChange(of: minute) { _, _ in past = false }
        .onChange(of: choice) { _, _ in past = false }
    }

    private func date(for shown: Choice, reset: Date?, now: Date) -> Date {
        switch shown {
        case .reset: return (reset ?? now).addingTimeInterval(SessionSchedule.afterReset)
        case .day(let day): return SessionSchedule.date(day: day, hour: hour, minute: minute, now: now)
        }
    }

    private func pick(_ at: Date) {
        guard !busy else { return }
        guard at > Date() else { past = true; return }
        let shown: Choice = choice == .reset && NotchSessionSchedule.accountReset(agent, accountPath: accountPath, now: Date()) == nil
            ? .day(.today) : choice
        onPick(at, shown == .reset)
    }

    private func chip(_ value: Choice, label: String, shown: Choice, symbol: String? = nil, help: String? = nil) -> some View {
        let selected = shown == value
        return Button { choice = value } label: {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
                Text(label).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
            .foregroundStyle(.white.opacity(selected ? 0.95 : 0.6))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(.white.opacity(selected ? 0.16 : 0), in: Capsule(style: .continuous))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 12))
        .help(help ?? label)
        .accessibilityLabel(help.map { "\($0), \(label)" } ?? label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One two-digit part of the clock: typed digits, the arrow keys (Shift
/// for a quarter hour) and the scroll wheel step it, coming round at the ends.
private struct NotchLaterClockField: View {
    let title: String
    let size: Int
    /// The step with Shift held.
    let big: Int
    @Binding var value: Int
    @FocusState private var focused: Bool
    @State private var typed = ""
    @State private var hovering = false
    @State private var monitor: Any?
    @State private var accumulated: CGFloat = 0

    var body: some View {
        Text(String(format: "%02d", value))
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 28, height: 24)
            .background(.white.opacity(focused ? 0.16 : hovering ? 0.11 : 0.07),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(.white.opacity(focused ? 0.3 : 0), lineWidth: 1)
            }
            .contentShape(Rectangle())
            .focusable()
            .focused($focused)
            .onTapGesture { focused = true }
            .onHover { hovering = $0 }
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                let step = press.modifiers.contains(.shift) ? big : 1
                value = SessionSchedule.wrap(value + (press.key == .upArrow ? step : -step), size: size)
                typed = ""
                return .handled
            }
            .onKeyPress(characters: .decimalDigits) { press in
                typed = String((typed + press.characters).suffix(2))
                if let number = Int(typed) { value = min(number, size - 1) }
                if typed.count == 2 { typed = "" }
                return .handled
            }
            .onChange(of: focused) { _, isFocused in if !isFocused { typed = "" } }
            .animation(PanelMotion.selection, value: focused)
            .onAppear(perform: installMonitor)
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
            .help(title)
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityValue(String(format: "%02d", value))
            .accessibilityAdjustableAction { direction in
                value = SessionSchedule.wrap(value + (direction == .increment ? 1 : -1), size: size)
            }
    }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard hovering || focused else { return event }
            guard event.momentumPhase.isEmpty else { return nil }
            let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 8 : 1
            accumulated += event.scrollingDeltaY
            while abs(accumulated) >= threshold {
                value = SessionSchedule.wrap(value + (accumulated > 0 ? 1 : -1), size: size)
                accumulated += accumulated > 0 ? -threshold : threshold
            }
            return nil
        }
    }
}

// MARK: List

/// Scheduled starts and unsent prompts, at the top of Sessions.
struct NotchScheduledSection: View {
    let now: Date
    let text: NotchClaudeSessionStrings
    @ObservedObject private var service = ClaudeSessionService.shared

    var body: some View {
        let starts = SessionSchedule.ordered(service.scheduled)
        let unsent = SessionSchedule.unsent(service.queuedPrompts)
        VStack(alignment: .leading, spacing: 6) {
            if !starts.isEmpty {
                // A setup of its own isn't scheduled for later (#639).
                let setups = starts.allSatisfy(\.state.inSetup)
                header(setups ? text.worktreeSettingUpTitle : text.scheduledTitle,
                       symbol: setups ? "wrench.adjustable" : NotchSessionSchedule.symbol)
                ForEach(starts) { start in
                    NotchScheduledRow(start: start, now: now, text: text)
                        .transition(NotchSessionSchedule.rowTransition)
                }
            }
            if !unsent.isEmpty {
                header(text.unsentTitle, symbol: "exclamationmark.bubble")
                    .padding(.top, starts.isEmpty ? 0 : 4)
                ForEach(unsent) { prompt in
                    NotchUnsentRow(prompt: prompt, text: text)
                        .transition(NotchSessionSchedule.rowTransition)
                }
            }
        }
        .padding(.bottom, starts.isEmpty && unsent.isEmpty ? 0 : 6)
        .animation(PanelMotion.disclosure, value: starts.map(\.id))
        .animation(PanelMotion.disclosure, value: unsent.map(\.id))
    }

    private func header(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(NotchClaudeSessionInlineLabel())
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
            .textCase(.uppercase)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A session to start later: its agent with a clock, the start of its
/// prompt, the project, the time and how long is left. A missed or failed
/// one asks Start now or Skip; one that waits offers Start now, Edit, Cancel.
struct NotchScheduledRow: View {
    let start: SessionSchedule.ScheduledStart
    let now: Date
    let text: NotchClaudeSessionStrings
    @ObservedObject private var service = ClaudeSessionService.shared
    @State private var editing = false
    @State private var draft = ""
    @State private var busy = false
    @State private var problem: String?

    private var asks: Bool { start.state.asks }
    private var accent: Color { asks ? ClaudeSessionPhase.waitingPermission.tint : NotchSessionSchedule.tint }

    var body: some View {
        let provider = start.request.provider
        let line = SessionSchedule.line(start.request.prompt)
        // A setup shows how long it has run.
        let when = start.state == .settingUp
            ? NotchSessionSchedule.countdown(now.timeIntervalSince1970 - (start.setup?.began ?? now.timeIntervalSince1970))
            : start.state == .setupFailed ? nil : NotchSessionSchedule.time(start.date, now: now)
        let meta = [start.project, when, NotchSessionSchedule.note(start, now: now, text: text)].compactMap { $0 }
            .joined(separator: " · ")
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    NotchSessionAgentGlyph(provider: provider, size: 13, working: false)
                        .frame(width: 20, height: 20)
                    Image(systemName: start.setup == nil ? "clock.fill" : "wrench.adjustable.fill")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(accent)
                        .background(Circle().fill(.black).padding(-1.5))
                        .offset(x: 2, y: 2)
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.isEmpty ? text.scheduledNoPrompt : line)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(line.isEmpty ? 0.5 : 0.92))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(meta)
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(asks ? accent : .white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .contentTransition(PanelMotion.reduceMotion ? .identity : .numericText(countsDown: true))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                actions
            }
            if start.state.inSetup {
                NotchWorktreeSetupPanel(start: start, tint: accent, text: text, startAnyway: startNow)
                    .transition(.opacity)
            }
            if editing {
                editor
                    .transition(NotchSessionSchedule.rowTransition)
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .transition(.opacity)
            }
        }
        .padding(10)
        .background(.white.opacity(asks ? 0.07 : 0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .festiveCard(cornerRadius: 12)
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accent.opacity(asks ? 0.35 : 0), lineWidth: 1)
        }
        .animation(PanelMotion.disclosure, value: editing)
        .animation(PanelMotion.disclosure, value: start.state)
        .help(start.state == .missed ? text.scheduledMissedHelp : start.request.prompt)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(text.scheduledTitle): \(line.isEmpty ? text.scheduledNoPrompt : line), \(meta)")
    }

    @ViewBuilder
    private var actions: some View {
        if start.state == .starting || busy {
            ProgressView().controlSize(.small).scaleEffect(0.7)
        } else if start.state == .settingUp {
            icon("xmark", label: text.laterCancel) { service.cancelScheduledStart(start.id) }
        } else if start.state == .setupFailed {
            // Answered under its output.
            EmptyView()
        } else if asks {
            HStack(spacing: 4) {
                pill(text.laterStartNow, prominent: true, action: startNow)
                pill(start.state == .missed ? text.scheduledSkip : text.laterCancel, prominent: false) {
                    service.cancelScheduledStart(start.id)
                }
            }
        } else {
            HStack(spacing: 2) {
                icon("play.fill", label: text.laterStartNow, action: startNow)
                icon("pencil", label: text.scheduledEdit) {
                    draft = start.request.prompt
                    problem = nil
                    editing.toggle()
                }
                icon("xmark", label: text.laterCancel) { service.cancelScheduledStart(start.id) }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(text.scheduledNoPrompt, text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .lineLimit(1...4)
                .padding(8)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onExitCommand { editing = false }
                .accessibilityLabel(text.scheduledEdit)
            NotchLaterPicker(agent: start.request.provider, accountPath: start.request.configHome, text: text,
                             confirm: { _ in text.scheduledSave },
                             initial: (start.date, start.limitReset),
                             onPick: { at, limitReset in save(at: at, limitReset: limitReset) },
                             onCancel: { editing = false })
        }
    }

    private func save(at: Date, limitReset: Bool) {
        // A background session has nobody to type to it.
        if start.request.background, SessionSchedule.clipped(draft).isEmpty {
            problem = text.backgroundNeedsPrompt
            return
        }
        service.updateScheduledStart(start.id, at: at, limitReset: limitReset, prompt: draft)
        problem = nil
        editing = false
    }

    private func startNow() {
        busy = true
        problem = nil
        editing = false
        service.startScheduledNow(start.id) { failure in
            busy = false
            problem = failure
        }
    }

    private func icon(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 7))
        .help(label)
        .accessibilityLabel(label)
    }

    private func pill(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(prominent ? Color.black.opacity(0.85) : .white.opacity(0.85))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(prominent ? accent : .white.opacity(0.1), in: Capsule(style: .continuous))
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 12))
        .help(start.state == .missed ? text.scheduledMissedHelp : title)
        .accessibilityLabel(title)
    }
}

/// A queued prompt whose session ended or couldn't be reached: kept, never
/// sent by itself, with Copy and Remove.
struct NotchUnsentRow: View {
    let prompt: SessionSchedule.QueuedPrompt
    let text: NotchClaudeSessionStrings
    @ObservedObject private var service = ClaudeSessionService.shared
    @State private var copied = false

    var body: some View {
        let why = prompt.reason == "ended" ? text.unsentEnded : text.unsentFailed
        let provider = ClaudeSessionProvider(rawValue: prompt.provider) ?? .claude
        HStack(spacing: 8) {
            NotchSessionAgentGlyph(provider: provider, size: 13, working: false)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(SessionSchedule.line(prompt.text))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text([prompt.name.isEmpty ? prompt.project : prompt.name, why].joined(separator: " · "))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: copy) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .contentTransition(PanelMotion.reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 7))
            .help(copied ? text.unsentCopied : text.unsentCopy)
            .accessibilityLabel(copied ? text.unsentCopied : text.unsentCopy)
            Button { service.removeQueuedPrompt(prompt.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 7))
            .help(text.queuedRemove)
            .accessibilityLabel(text.queuedRemove)
        }
        .padding(10)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .festiveCard(cornerRadius: 12)
        .help(prompt.text)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt.text, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }
}

// MARK: Reply field

/// Send when done, beside Send while the session works: the words wait
/// under the field and go in once the turn ends. ⌥↩ does the same.
struct NotchSendWhenDoneButton: View {
    let session: ClaudeSession
    let draft: Binding<String>
    let text: NotchClaudeSessionStrings
    var side: CGFloat = 24
    @ObservedObject private var service = ClaudeSessionService.shared

    static func shows(_ session: ClaudeSession, draft: String, images: Bool) -> Bool {
        SessionSchedule.offersSendWhenDone(session, hasText: NotchClaudeSessionsSupport.reply(draft) != nil,
                                           hasImages: images)
    }

    var body: some View {
        Button(action: queue) {
            Image(systemName: NotchSessionSchedule.queueSymbol)
                .font(.system(size: side * 0.42, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: side, height: side)
                .background(.white.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: side / 2))
        .keyboardShortcut(.return, modifiers: .option)
        .help(text.sendWhenDone + " · ⌥↩")
        .accessibilityLabel(text.sendWhenDone)
        .transition(.opacity.combined(with: .scale(scale: 0.6)))
    }

    private func queue() {
        let words = draft.wrappedValue
        guard NotchClaudeSessionsSupport.reply(words) != nil else { return }
        service.queuePrompt(words, for: session) { queued in
            if queued, draft.wrappedValue == words { draft.wrappedValue = "" }
        }
    }
}

/// The prompts queued for a session, under its reply field, numbered in
/// the order they go, each editable and removable until then.
struct NotchQueuedPrompts: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    var size: CGFloat = 11
    @ObservedObject private var service = ClaudeSessionService.shared

    var body: some View {
        let queued = SessionSchedule.queued(service.queuedPrompts, for: session.id)
        VStack(alignment: .leading, spacing: 4) {
            if !queued.isEmpty {
                Label(text.queuedTitle, systemImage: NotchSessionSchedule.queueSymbol)
                    .labelStyle(NotchClaudeSessionInlineLabel())
                    .font(.system(size: size - 0.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.leading, 4)
                    .transition(.opacity)
                ForEach(Array(queued.enumerated()), id: \.element.id) { index, prompt in
                    NotchQueuedRow(prompt: prompt, number: index + 1, text: text, size: size)
                        .transition(NotchSessionSchedule.rowTransition)
                }
            }
        }
        .animation(PanelMotion.disclosure, value: queued.map(\.id))
    }
}

private struct NotchQueuedRow: View {
    let prompt: SessionSchedule.QueuedPrompt
    let number: Int
    let text: NotchClaudeSessionStrings
    let size: CGFloat
    @ObservedObject private var service = ClaudeSessionService.shared
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var sending: Bool { prompt.state == .sending }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(number)")
                .font(.system(size: size - 1, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.5))
                .frame(minWidth: 12)
            if editing {
                TextField(text.sendWhenDone, text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: size))
                    .lineLimit(1...4)
                    .focused($focused)
                    .onSubmit(save)
                    .onExitCommand { editing = false }
                    .accessibilityLabel(text.scheduledEdit)
            } else {
                Text(sending ? text.queuedSending : SessionSchedule.line(prompt.text))
                    .font(.system(size: size))
                    .foregroundStyle(.white.opacity(sending ? 0.55 : 0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(prompt.text)
            }
            if !sending {
                button(editing ? "checkmark" : "pencil", label: editing ? text.scheduledSave : text.scheduledEdit) {
                    if editing { save() } else {
                        draft = prompt.text
                        editing = true
                        focused = true
                    }
                }
                button("xmark", label: text.queuedRemove) { service.removeQueuedPrompt(prompt.id) }
            } else {
                ProgressView().controlSize(.mini)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(PanelMotion.selection, value: editing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(text.queuedTitle) \(number): \(prompt.text)")
    }

    private func save() {
        if SessionSchedule.clipped(draft).isEmpty { return }
        service.editQueuedPrompt(prompt.id, text: draft)
        editing = false
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size - 2, weight: .bold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 6))
        .help(label)
        .accessibilityLabel(label)
    }
}
