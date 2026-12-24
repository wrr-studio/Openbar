// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Every ask waiting on the person, on top of the Sessions list (#269):
/// how many, Allow all for the ones that look safe, and each ask on its own
/// row with its own buttons. A new ask joins at the foot.
struct NotchPermissionQueueView: View {
    let queue: NotchPermissionQueue
    let now: Date
    let text: NotchClaudeSessionStrings
    @ObservedObject private var service = ClaudeSessionService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let tint = ClaudeSessionPhase.waitingPermission.tint

    var body: some View {
        let allowAll = queue.allowAll
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: NotchClaudeSessionsSupport.symbol(.waitingPermission))
                    .font(.system(size: 11, weight: .semibold))
                Text(text.queueTitle(queue.count))
                    .font(.system(size: 12, weight: .semibold))
                    .contentTransition(.numericText())
                Spacer(minLength: 4)
                if !allowAll.isEmpty {
                    Button {
                        service.allowAll(queue)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                            Text(text.allowAll).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                            Text("\(allowAll.count)")
                                .font(.system(size: 10.5, weight: .bold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .padding(.horizontal, 5)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(.black.opacity(0.14), in: Capsule())
                        }
                        .foregroundStyle(Color.black.opacity(0.85))
                        .padding(.leading, 10)
                        .padding(.trailing, 6)
                        .frame(height: 28)
                        .background(NotchClaudeDecisionButton.allowColor, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(NotchButtonStyle(cornerRadius: 14))
                    .help(text.allowAllHelp)
                    .accessibilityLabel("\(text.allowAll), \(allowAll.count)")
                    .transition(.opacity)
                }
            }
            .foregroundStyle(Self.tint)
            VStack(spacing: 4) {
                ForEach(queue.rows) { row in
                    VStack(alignment: .leading, spacing: 0) {
                        NotchPermissionQueueRow(row: row, name: service.displayName(row.session), now: now, text: text)
                        // Its agent team stays in sight, under its first ask (#616).
                        if queue.leads(row) {
                            NotchTeamRows(session: row.session, text: text, railX: 18.5) { service.focus(row.session.id) }
                        }
                    }
                    .transition(reduceMotion ? .opacity
                                : .asymmetric(insertion: .opacity.combined(with: .move(edge: .bottom)),
                                              removal: .opacity.combined(with: .scale(scale: 0.97))))
                }
            }
            if queue.heldBack > 0, !allowAll.isEmpty {
                Text(text.queueHeldBack(queue.heldBack))
                    .font(.system(size: 10))
                    .foregroundStyle(NotchQuietText.color)
                    .padding(.leading, 2)
            }
        }
        .padding(8)
        .background(Self.tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .festiveCard(cornerRadius: 14)
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Self.tint.opacity(0.4), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: queue.rows.map(\.id))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: allowAll.count)
    }
}

/// One ask of the queue: whose, which tool, what it would run or touch, and
/// why Allow all leaves it out. Its buttons wait a moment after it appears,
/// so a click meant for the row that was there cannot answer it.
struct NotchPermissionQueueRow: View {
    let row: NotchPermissionQueue.Row
    let name: String
    let now: Date
    let text: NotchClaudeSessionStrings
    @ObservedObject private var service = ClaudeSessionService.shared
    @State private var settling = true
    @State private var hovered = false
    @FocusState private var menuFocused: Bool

    private var session: ClaudeSession { row.session }
    private var ask: ClaudePermission { row.ask }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                service.focus(session.id, request: ask.requestID)
            } label: {
                HStack(spacing: 8) {
                    NotchClaudeSessionAvatar(session: session, size: CGSize(width: 24, height: 22), badge: 20, agentMark: true)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        // The wait in words where all of the line fits, else as a clock.
                        // Then the tool goes, then the project and the risk take a
                        // line of their own, so the row never grows wider than the
                        // island and still says whose it is.
                        ViewThatFits(in: .horizontal) {
                            headline(waited)
                            headline(clock, toolFrom: 28)
                            headline(clock, tool: false, nameFrom: 60)
                            stacked
                        }
                        if !row.line.isEmpty {
                            Text(verbatim: row.line)
                                .font(.system(size: 10.5, design: ask.tool == ClaudeToolSummary.planTool || ask.asksQuestions ? .default : .monospaced))
                                .foregroundStyle(.white.opacity(0.8))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 6)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 10, lifts: false))
            .help([branch, text.queueOpenHelp].compactMap { $0 }.joined(separator: "\n"))
            .accessibilityLabel([name, session.project, branch, title, risk, row.line, waited]
                .compactMap { $0 }.joined(separator: ", "))
            // The ⋯ takes the clock's place under the pointer or the keyboard.
            .overlay(alignment: .topTrailing) {
                NotchSessionQuietMenuButton(session: session, text: text, compact: true)
                    .focused($menuFocused)
                    .opacity(showsMenu ? 1 : 0)
                    .padding(.top, 3)
            }
            buttons.disabled(settling)
        }
        .padding(.trailing, 6)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        // Mute or hide it or its folder, as on a row of the list (#616).
        .contextMenu { NotchSessionQuietMenuItems(session: session, text: text) }
        .task(id: row.id) {
            settling = true
            try? await Task.sleep(for: .seconds(NotchClaudeSessionsSupport.settleDelay))
            settling = false
        }
    }

    private var showsMenu: Bool { hovered || menuFocused }
    private var branch: String? { NotchSessionGroups.branchLabel(session)?.full }

    /// How long this ask has waited, worded as the list's clock.
    private var waited: String {
        row.waitedMinutes(now: now).map { text.waitingFor(minutes: $0) } ?? AgentFormat.clock(row.waited(now: now))
    }

    private var clock: String { AgentFormat.clock(row.waited(now: now)) }

    /// Whose ask it is, of which project, the tool, the risk and the wait. In
    /// a narrow island the tool gives way first, then the project, then the
    /// name; the risk and the clock are never cut. `toolFrom` and `nameFrom`
    /// are the least room this form of the line still takes for them, cut.
    private func headline(_ clock: String, tool: Bool = true,
                          toolFrom: CGFloat = .infinity, nameFrom: CGFloat = .infinity) -> some View {
        HStack(spacing: 5) {
            NotchFitsFrom(width: nameFrom) { nameLabel }
                .layoutPriority(2)
            if let quiet = session.quiet { NotchSessionQuietMark(quiet: quiet, text: text) }
            projectTag(from: tool ? .infinity : leastTag)
                .layoutPriority(1)
            if tool {
                NotchFitsFrom(width: toolFrom) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            if let risk { NotchPermissionRiskTag(title: risk) }
            Spacer(minLength: 0)
            clockLabel(clock)
        }
    }

    /// The narrowest islands: the name and the wait, then the project and the
    /// risk. The risk stays whole, on two lines if need be; the project goes
    /// if both don't fit.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                nameLabel
                if let quiet = session.quiet { NotchSessionQuietMark(quiet: quiet, text: text) }
                Spacer(minLength: 0)
                clockLabel(clock)
            }
            if let risk {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        projectTag(from: leastTag)
                        NotchPermissionRiskTag(title: risk)
                    }
                    NotchPermissionRiskTag(title: risk)
                    NotchPermissionRiskTag(title: risk, wraps: true)
                }
            } else {
                projectTag(from: leastTag)
            }
        }
        .padding(.vertical, 3)
    }

    private var leastTag: CGFloat { NotchClaudeProjectTag.leastWidth(session.project, size: 10) }

    private func projectTag(from width: CGFloat) -> some View {
        NotchFitsFrom(width: width) {
            NotchClaudeProjectTag(project: session.project, size: 10, shrinks: true)
        }
    }

    private var nameLabel: some View {
        Text(name)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.95))
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func clockLabel(_ clock: String) -> some View {
        Text(clock)
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(session.tint)
            .fixedSize()
            .opacity(showsMenu ? 0 : 1)
    }

    /// A question does nothing until it is answered.
    private var risk: String? { ask.asksQuestions ? nil : text.risk(ask.risk) }

    private var title: String {
        if ask.asksQuestions { return text.question(for: session.provider) }
        if ask.tool == ClaudeToolSummary.planTool { return text.plan }
        return ask.tool
    }

    /// An answered row leaves and the next one moves up at once, so the second
    /// click of a double click would answer whichever ask took its place.
    private var secondClick: Bool {
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type) else { return false }
        return event.clickCount > 1
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 5) {
            if row.answersHere {
                NotchClaudeDecisionButton(title: text.deny, symbol: "xmark", role: .deny, compact: true) {
                    guard !secondClick else { return }
                    service.decide(session.id, request: ask.requestID, .deny)
                }
                if row.offersAlways {
                    NotchClaudeDecisionButton(title: text.alwaysAllow, symbol: "checkmark.seal", role: .secondary, compact: true) {
                        guard !secondClick else { return }
                        // Codex's Always lasts its turn, as on its card.
                        if session.codexServer {
                            service.decide(session.id, request: ask.requestID, .allow, autoAllowTurn: true)
                        } else {
                            service.decide(session.id, request: ask.requestID, .allowAlways)
                        }
                    }
                }
                NotchClaudeDecisionButton(title: text.allow, symbol: "checkmark", role: .allow, compact: true) {
                    guard !secondClick else { return }
                    service.decide(session.id, request: ask.requestID, .allow)
                }
            } else {
                // A question, a plan or a command to read whole: on its card.
                NotchClaudeDecisionButton(title: text.queueReview, symbol: "arrow.right", role: .secondary) {
                    service.focus(session.id, request: ask.requestID)
                }
            }
        }
    }
}

/// Tells `ViewThatFits` its view fits from this width on, where the view would
/// be cut, rather than only at its full width.
private struct NotchFitsFrom: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let size = view.sizeThatFits(proposal)
        return proposal.width == nil ? CGSize(width: min(width, size.width), height: size.height) : size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Why Allow all leaves an ask out, in a word or three.
struct NotchPermissionRiskTag: View {
    let title: String
    /// Onto more lines where one is too short for it, rather than wider.
    var wraps = false

    var body: some View {
        Text(title)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(Color.orange)
            .lineLimit(wraps ? nil : 1)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .fixedSize(horizontal: !wraps, vertical: true)
    }
}
