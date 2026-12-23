// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// What a turn left behind (#404), as one line of chips under its title:
/// the files it changed, a chip per check with how it went, and how much
/// is still open, which folds out the open items. The same, without the
/// open part, sums up the whole session on the enlarged page.
struct NotchSessionHandoffBlock: View {
    let session: ClaudeSession
    let handoff: SessionHandoff
    let text: NotchClaudeSessionStrings
    var title: String? = nil
    /// The enlarged page's sizes.
    var large = false
    /// The open count and its list; the whole session's leaves them to the turn's.
    var showsOpen = true
    /// Opens the turn's changes, when there are diffs to show.
    var onDiff: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openShown: Bool
    @State private var appeared = false

    init(session: ClaudeSession, handoff: SessionHandoff, text: NotchClaudeSessionStrings, title: String? = nil,
         large: Bool = false, showsOpen: Bool = true, onDiff: (() -> Void)? = nil, startsOpen: Bool = false) {
        self.session = session
        self.handoff = handoff
        self.text = text
        self.title = title
        self.large = large
        self.showsOpen = showsOpen
        self.onDiff = onDiff
        _openShown = State(initialValue: startsOpen || Self.probeOpen)
    }

    /// The handoff probe draws the open list shown.
    #if OPENBAR_DEVELOPMENT
    static var probeOpen = false
    #else
    static let probeOpen = false
    #endif

    static let passed = Color(red: 0.36, green: 0.84, blue: 0.52)
    static let failed = Color(red: 1.0, green: 0.27, blue: 0.23)
    static var amber: Color { ClaudeSessionPhase.waitingPermission.tint }

    private var font: CGFloat { large ? 12 : 10.5 }
    private var chipHeight: CGFloat { large ? 26 : 22 }
    /// Every open item; without previews they say only what kind they are.
    private var openTexts: [SessionHandoff.Open] { handoff.open }

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 7 : 4) {
            Text((title ?? text.handoff).uppercased())
                .font(.system(size: large ? 11 : 9, weight: .semibold))
                .tracking(large ? 0.8 : 0.6)
                .foregroundStyle(.white.opacity(0.45))
                .accessibilityAddTraits(.isHeader)
            FlowLayoutLite(spacing: 5) {
                ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                    chip.view
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared || reduceMotion ? 0 : 6)
                        .animation(reduceMotion ? .easeOut(duration: 0.12)
                                   : .spring(response: 0.38, dampingFraction: 0.78).delay(0.04 + Double(index) * 0.05),
                                   value: appeared)
                }
            }
            if showsOpen {
                // Without previews the page's own note below asks to turn them on.
                if openShown, !openTexts.isEmpty {
                    openList
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -4)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { appeared = true }
    }

    // MARK: Chips

    private struct Chip: Identifiable {
        let id: String
        let view: AnyView
    }

    private var chips: [Chip] {
        var chips: [Chip] = []
        if handoff.changedCount > 0 { chips.append(Chip(id: "files", view: AnyView(filesChip))) }
        // "Nothing checked" is the turn's to say, not the whole session's.
        if showsOpen, handoff.checks.isEmpty {
            chips.append(Chip(id: "none", view: AnyView(
                chip(background: .white.opacity(0.04)) {
                    Text(text.handoffNothingChecked).foregroundStyle(.white.opacity(0.4))
                })))
        }
        for (index, check) in handoff.checks.enumerated() {
            chips.append(Chip(id: "check.\(index).\(check.kind.rawValue)", view: AnyView(checkChip(check))))
        }
        if showsOpen, handoff.openCount > 0 { chips.append(Chip(id: "open", view: AnyView(openChip))) }
        return chips
    }

    private func chip<Label: View>(background: Color = .white.opacity(0.06), @ViewBuilder label: () -> Label) -> some View {
        HStack(spacing: 4) { label() }
            .font(.system(size: font, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, large ? 9 : 8)
            .frame(height: chipHeight)
            .background(background, in: Capsule())
            .contentShape(Capsule())
    }

    @ViewBuilder private var filesChip: some View {
        let label = chip {
            Image(systemName: "doc.text")
                .font(.system(size: font - 1.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Text(text.handoffFiles(handoff.changedCount)).foregroundStyle(.white.opacity(0.85))
            if handoff.added > 0 { Text("+\(handoff.added)").foregroundStyle(NotchClaudeFileDiffView.added).monospacedDigit() }
            if handoff.removed > 0 { Text("−\(handoff.removed)").foregroundStyle(NotchClaudeFileDiffView.removed).monospacedDigit() }
            if onDiff != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: font - 3, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        let words = [text.handoffFiles(handoff.changedCount), text.diffCounts(added: handoff.added, removed: handoff.removed)]
            .joined(separator: ", ")
        if let onDiff, !handoff.diffs.isEmpty {
            Button(action: onDiff) { label }
                .buttonStyle(NotchButtonStyle(cornerRadius: chipHeight / 2))
                .help(text.handoffTurnChanges)
                .accessibilityLabel(words)
                .accessibilityHint(text.handoffTurnChanges)
        } else {
            label
                .help(handoff.changed.compactMap(\.path).prefix(12).joined(separator: "\n"))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words)
        }
    }

    private func checkChip(_ check: SessionHandoff.Check) -> some View {
        chip {
            NotchHandoffCheckIcon(outcome: check.outcome, size: font - 1.5)
            Text(text.handoffKind(check.kind)).foregroundStyle(.white.opacity(0.85))
        }
        .help(check.label ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([text.handoffKind(check.kind) + " " + text.handoffOutcome(check.outcome), check.label]
            .compactMap { $0 }.joined(separator: ", "))
    }

    @ViewBuilder private var openChip: some View {
        let label = chip(background: Self.amber.opacity(0.14)) {
            Circle()
                .strokeBorder(Self.amber, lineWidth: 1.5)
                .frame(width: font * 0.6, height: font * 0.6)
            Text(text.handoffOpen(handoff.openCount))
                .fontWeight(.semibold)
                .foregroundStyle(Self.amber)
                .monospacedDigit()
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: handoff.openCount)
            if !openTexts.isEmpty {
                Image(systemName: "chevron.down")
                    .font(.system(size: font - 3, weight: .bold))
                    .foregroundStyle(Self.amber.opacity(0.8))
                    .rotationEffect(.degrees(openShown ? 180 : 0))
            }
        }
        if openTexts.isEmpty {
            label.accessibilityElement(children: .ignore).accessibilityLabel(text.handoffOpen(handoff.openCount))
        } else {
            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18)) { openShown.toggle() }
            } label: { label }
                .buttonStyle(NotchButtonStyle(cornerRadius: chipHeight / 2))
                .accessibilityLabel(text.handoffOpen(handoff.openCount))
                .accessibilityValue(openShown ? text.groupOpen : text.groupFolded)
        }
    }

    // MARK: Open items

    private var openFont: CGFloat { large ? 12.5 : 11 }

    /// A failed check reads "Lint failed" and its command; the rest as written.
    /// Without previews an item has no words: a check keeps its kind, in the
    /// open list's order, and a task reads as one not done yet.
    private func openText(_ item: SessionHandoff.Open, at index: Int) -> Text {
        guard item.source == .check else {
            guard let words = item.text else { return Text(text.handoffOpenTask).font(.system(size: openFont)) }
            return Self.inlineCode(words, size: openFont)
        }
        let kind = handoff.failedKind(of: item, at: index)
        guard let words = item.text else {
            return Text(text.handoffCheckFailed(kind ?? .test)).font(.system(size: openFont))
        }
        let command = Text(words).font(.system(size: openFont - 0.5, design: .monospaced))
        guard let kind else { return command }
        return Text(text.handoffCheckFailed(kind) + "  ").font(.system(size: openFont)) + command.foregroundColor(.white.opacity(0.6))
    }

    /// The agent's words with its `code` spans set in mono, as the reply shows
    /// them; an odd backtick leaves the words as written.
    static func inlineCode(_ words: String, size: CGFloat) -> Text {
        guard let spans = SessionHandoff.codeSpans(words) else { return Text(words).font(.system(size: size)) }
        var line = Text("")
        for span in spans {
            line = line + (span.code
                ? Text(span.text).font(.system(size: size - 0.5, design: .monospaced)).foregroundColor(.white.opacity(0.7))
                : Text(span.text).font(.system(size: size)))
        }
        return line
    }

    private var openList: some View {
        VStack(alignment: .leading, spacing: large ? 4 : 3) {
            ForEach(Array(openTexts.enumerated()), id: \.offset) { index, item in
                let dot: CGFloat = large ? 7 : 6
                let line = NSFont.systemFont(ofSize: openFont).boundingRectForFont.height
                HStack(alignment: .top, spacing: 7) {
                    // Hollow: still to do; red for a check that failed.
                    Circle()
                        .strokeBorder(item.source == .check ? Self.failed : Self.amber, lineWidth: 1.5)
                        .frame(width: dot, height: dot)
                        .padding(.top, max(0, (min(line, openFont * 1.25) - dot) / 2))
                    openText(item, at: index)
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 2)
    }
}

/// How a check went: a green tick, a red cross, a turning ring while it
/// runs, a question mark when the agent never said. Pops in when it changes.
struct NotchHandoffCheckIcon: View {
    let outcome: SessionHandoff.Outcome
    var size: CGFloat = 9
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        icon
            .font(.system(size: size, weight: .bold))
            .id(outcome)
            .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 0.55), value: outcome)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var icon: some View {
        switch outcome {
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(NotchSessionHandoffBlock.passed)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(NotchSessionHandoffBlock.failed)
        case .unknown: Image(systemName: "questionmark.circle").foregroundStyle(.white.opacity(0.45))
        case .running:
            Image(systemName: "circle.dotted")
                .foregroundStyle(.white.opacity(0.7))
                .rotationEffect(.degrees(turning ? 360 : 0))
                .animation(reduceMotion ? nil : .linear(duration: 1.4).repeatForever(autoreverses: false), value: turning)
                .onAppear { turning = true }
        }
    }
}

/// The turn's changes, file by file, over the session's page; the back
/// button returns to it.
struct NotchSessionTurnDiffPage: View {
    let handoff: SessionHandoff
    let text: NotchClaudeSessionStrings
    var large = false
    /// Its heading, when it isn't the turn's own changes.
    var title: String? = nil
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: large ? 12 : 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(title ?? text.handoffTurnChanges)
                            .font(.system(size: large ? 14 : 12.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 28)
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(NotchButtonStyle(cornerRadius: 9))
                .padding(.leading, -7)
                .accessibilityLabel(text.handoffBack + ", " + (title ?? text.handoffTurnChanges))
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    Text(text.handoffFiles(handoff.changedCount)).foregroundStyle(.white.opacity(0.6))
                    if handoff.added > 0 { Text("+\(handoff.added)").foregroundStyle(NotchClaudeFileDiffView.added) }
                    if handoff.removed > 0 { Text("−\(handoff.removed)").foregroundStyle(NotchClaudeFileDiffView.removed) }
                }
                .font(.system(size: large ? 12 : 11, weight: .medium))
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
            GeometryReader { space in
                NotchClaudeFileDiffView(diffs: handoff.diffs, text: text, maxHeight: max(80, space.size.height))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// " · 2 open" after a finished session's "Done", in amber, rolling when the
/// count changes (#404).
struct NotchHandoffOpenMark: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    var size: CGFloat = 12
    /// The spacing of the row it sits in, taken back so it reads "Done · 2 open".
    var gap: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if session.phase == .finished, let n = session.handoff?.openCount, n > 0 {
            HStack(spacing: 0) {
                Text(" · ").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(text.handoffOpen(n))
                    .foregroundStyle(NotchSessionHandoffBlock.amber)
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: n)
            }
            .font(.system(size: size, weight: .semibold))
            .padding(.leading, -gap)
            .transition(.opacity)
        }
    }
}
