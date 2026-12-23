// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The colors and motion of a team's teammates on the island (#311).
extension NotchClaudeTeam {
    /// The teammate's own color, as Claude Code paints its name.
    static func tint(_ mate: ClaudeTeammate) -> Color {
        guard let shell = mate.color.flatMap(ClawdShell.init(agentColor:)) else {
            return ClaudeSessionProvider.claude.tint
        }
        let rgb = shell.rgb
        return Color(red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
    }

    /// The state's color; resting and gone stay gray, so only what matters lights up.
    static func tint(_ state: ClaudeTeammate.State) -> Color {
        switch state {
        case .waiting: Color(red: 1.0, green: 0.78, blue: 0.28)
        case .failed: Color(red: 1.0, green: 0.46, blue: 0.42)
        case .working: ClaudeSessionProvider.claude.tint
        case .idle: .white.opacity(0.5)
        case .shutDown: .white.opacity(0.3)
        }
    }

    /// The color of a teammate's state mark: its own while working, the state's otherwise.
    static func tint(_ state: ClaudeTeammate.State, of mate: ClaudeTeammate) -> Color {
        markWearsOwnColor(state) ? tint(mate) : tint(state)
    }

    static func motion(_ state: ClaudeTeammate.State) -> NotchClawdMotion {
        switch state {
        case .working: .work
        case .idle: .rest
        case .waiting: .alert
        case .failed: .slow
        case .shutDown: .done
        }
    }
}

/// The teammate's own Clawd, in the color Claude Code gave it.
struct NotchTeammateAvatar: View {
    let mate: ClaudeTeammate
    let session: ClaudeSession
    var size = CGSize(width: 18, height: 14)
    @AppStorage(DefaultsKey.notchSessionsBuddies) private var buddies = true

    var body: some View {
        if buddies {
            let key = session.id + "/team:" + mate.name
            NotchClawd(costume: ClawdCostume.seeded(key, agentColor: mate.color), character: session.provider.character,
                       motion: NotchClaudeTeam.motion(mate.state), seed: ClawdCostume.seed(key), since: mate.since, size: size)
                .opacity(mate.state == .shutDown ? 0.5 : 1)
                .accessibilityHidden(true)
        } else {
            Circle().fill(NotchClaudeTeam.tint(mate)).frame(width: 7, height: 7)
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)
        }
    }
}

/// The state as a mark and a word, never color alone. Working breathes,
/// waiting sends out a slow ring, a failure shakes once.
struct NotchTeamStateMark: View {
    let state: ClaudeTeammate.State
    let tint: Color
    let text: NotchClaudeSessionStrings
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            glyph.frame(width: 12, height: 12)
            if !compact {
                Text(NotchClaudeTeam.label(state, text: text))
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(tint)
        .id(state)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
        .keyframeAnimator(initialValue: CGFloat(0), trigger: state) { content, x in
            content.offset(x: state == .failed && !reduceMotion ? x : 0)
        } keyframes: { _ in
            KeyframeTrack {
                LinearKeyframe(-2.5, duration: 0.06)
                LinearKeyframe(2.5, duration: 0.08)
                LinearKeyframe(-1.5, duration: 0.08)
                LinearKeyframe(0, duration: 0.1)
            }
        }
    }

    @ViewBuilder private var glyph: some View {
        switch state {
        case .working:
            Circle().frame(width: 6, height: 6)
                .phaseAnimator(reduceMotion ? [false] : [false, true]) { dot, low in
                    dot.opacity(low ? 0.4 : 1).scaleEffect(low ? 0.8 : 1)
                } animation: { _ in .easeInOut(duration: 0.8) }
        case .idle:
            Circle().strokeBorder(lineWidth: 1.5).frame(width: 6, height: 6)
        case .waiting:
            ZStack {
                if !reduceMotion {
                    Circle().stroke(lineWidth: 1)
                        .phaseAnimator([false, true]) { ring, out in
                            ring.scaleEffect(out ? 2 : 0.7).opacity(out ? 0 : 0.7)
                        } animation: { out in out ? .easeOut(duration: 1.8) : nil }
                }
                Image(systemName: "hand.raised.fill").font(.system(size: 8, weight: .bold))
            }
        case .failed:
            Image(systemName: "exclamationmark.circle").font(.system(size: 10, weight: .bold))
        case .shutDown:
            Image(systemName: "rectangle.portrait.and.arrow.right").font(.system(size: 8.5, weight: .semibold))
        }
    }
}

/// The teammates under their lead's row, on a rail drawn down from the
/// lead's Clawd. Waiting and failed ones come first.
struct NotchTeamRows: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    /// Where the rail runs: under the middle of the lead's Clawd.
    var railX: CGFloat = 26.5
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        if let team = NotchClaudeTeam.team(session) {
            let members = NotchClaudeTeam.ordered(team)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(members) { mate in
                    row(mate)
                        .transition(reduceMotion ? .opacity
                            : .asymmetric(insertion: .opacity.combined(with: .offset(x: -6)), removal: .opacity))
                }
            }
            .padding(.leading, railX + 0.5)
            // The rail runs down from under the lead's Clawd to the last teammate.
            .background(alignment: .topLeading) {
                Rectangle().fill(.white.opacity(0.14)).frame(width: 1)
                    .padding(.top, -3).padding(.bottom, 14)
                    .offset(x: railX)
                    .scaleEffect(x: 1, y: drawn || reduceMotion ? 1 : 0, anchor: .top)
            }
            .padding(.top, 3)
            .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85),
                       value: members.map { "\($0.name):\($0.state)" })
            .onAppear {
                guard !drawn else { return }
                withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.32)) { drawn = true }
            }
        }
    }

    private func row(_ mate: ClaudeTeammate) -> some View {
        NotchTeammateRow(mate: mate, session: session, text: text, open: open)
    }
}

private struct NotchTeammateRow: View {
    let mate: ClaudeTeammate
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    let open: () -> Void
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        let waiting = mate.state == .waiting
        HStack(spacing: 7) {
            NotchTeammateAvatar(mate: mate, session: session)
            Text(mate.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(mate.state == .shutDown ? .white.opacity(0.45) : NotchClaudeTeam.tint(mate))
                .lineLimit(1)
                .frame(maxWidth: 110, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            if let type = NotchClaudeTeam.shownType(mate) {
                Text(type)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(.white.opacity(0.07), in: Capsule())
            }
            Text(NotchClaudeTeam.detail(mate, text: text))
                .font(.system(size: 10.5))
                .foregroundStyle(waiting ? Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.9) : .white.opacity(0.55))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            NotchTeamStateMark(state: mate.state, tint: NotchClaudeTeam.tint(mate.state, of: mate), text: text)
        }
        .padding(.leading, 12).padding(.trailing, 10)
        .frame(height: 28)
        .background(alignment: .leading) {
            // The elbow from the rail to the teammate's Clawd.
            Rectangle().fill(.white.opacity(0.14)).frame(width: 9, height: 1).offset(x: -0.5)
        }
        .background(background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            if waiting {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.4), lineWidth: 1)
            }
        }
        .opacity(mate.state == .shutDown ? 0.55 : 1)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture(perform: open)
        .focusable()
        .focused($focused)
        .onKeyPress(.return) { open(); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NotchClaudeTeam.accessibilityLabel(mate, text: text))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { open() }
    }

    private var background: Color {
        switch mate.state {
        case .waiting: Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.06)
        case .failed: Color(red: 1.0, green: 0.46, blue: 0.42).opacity(0.05)
        default: hovered || focused ? .white.opacity(0.06) : .clear
        }
    }
}

/// "researcher asks", above a permission card's title, with its Clawd.
struct NotchTeamAsker: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings

    var body: some View {
        if let mate = NotchClaudeTeam.asker(session) {
            HStack(spacing: 6) {
                NotchTeammateAvatar(mate: mate, session: session)
                (Text(mate.name).fontWeight(.semibold).foregroundColor(NotchClaudeTeam.tint(mate))
                    + Text(text.teamAskerAfter).foregroundColor(.white.opacity(0.6)))
                    .font(.system(size: 10.5))
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The team on its lead's page: every teammate with its state and what it
/// is on, then the team's task list with who took each task.
struct NotchTeamSection: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    let now: Date
    var large = false

    var body: some View {
        if let team = NotchClaudeTeam.team(session) {
            let members = NotchClaudeTeam.ordered(team)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    title(text.teamTitle, count: "\(members.count)")
                    ForEach(members) { mate in
                        NotchTeamMember(mate: mate, session: session, text: text, now: now, large: large)
                    }
                    if members.contains(where: { $0.pane == nil && $0.state != .shutDown }) {
                        Text(text.teamReplyLeadOnly).font(.system(size: 10)).foregroundStyle(.white.opacity(0.32))
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: members.map { "\($0.name):\($0.state)" })
                if let tasks = session.tasks, tasks.total > 0, !tasks.items.isEmpty {
                    NotchTeamTasks(tasks: tasks, team: team, text: text, title: title(text.teamTasksTitle, count: "\(tasks.done)/\(tasks.total)"))
                }
            }
        }
    }

    private func title(_ words: String, count: String) -> some View {
        HStack(spacing: 4) {
            Text(words.uppercased()).font(.system(size: 9, weight: .semibold)).kerning(0.6)
                .foregroundStyle(.white.opacity(0.45))
            Text(count).font(.system(size: 9, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.35))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct NotchTeamMember: View {
    let mate: ClaudeTeammate
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    let now: Date
    let large: Bool
    @ObservedObject private var service = ClaudeSessionService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var replying = false
    @State private var draft = ""
    @State private var sent: Bool?

    private var own: Bool { mate.pane != nil && mate.state != .shutDown }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                NotchTeammateAvatar(mate: mate, session: session,
                                    size: large ? CGSize(width: 22, height: 17) : CGSize(width: 18, height: 14))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(mate.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(NotchClaudeTeam.tint(mate))
                        if let type = NotchClaudeTeam.shownType(mate) {
                            Text(type).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(.white.opacity(0.07), in: Capsule())
                        }
                        if let pane = mate.pane {
                            Text(pane.rawValue).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.45))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.14), lineWidth: 1))
                        }
                        Spacer(minLength: 4)
                        NotchTeamStateMark(state: mate.state, tint: NotchClaudeTeam.tint(mate.state, of: mate), text: text)
                        Text(AgentFormat.clock(max(0, now.timeIntervalSince(mate.since))))
                            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Text(NotchClaudeTeam.detail(mate, text: text))
                        .font(.system(size: 10.5))
                        .foregroundStyle(mate.state == .waiting ? Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.9) : .white.opacity(0.55))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(NotchClaudeTeam.accessibilityLabel(mate, text: text))
                if own {
                    HStack(spacing: 2) {
                        action("text.bubble", label: text.teamReplyTo(mate.name), on: replying) {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86)) { replying.toggle() }
                        }
                        action("arrow.up.forward.square", label: text.teamOpenPane(mate.name), on: false) {
                            service.openTeammate(mate.name, of: session) { _ in }
                        }
                    }
                }
            }
            if replying, own {
                reply.transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            if mate.state == .waiting {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.4), lineWidth: 1)
            }
        }
        .opacity(mate.state == .shutDown ? 0.55 : 1)
    }

    private var background: Color {
        switch mate.state {
        case .waiting: Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.06)
        case .failed: Color(red: 1.0, green: 0.46, blue: 0.42).opacity(0.06)
        default: .white.opacity(0.04)
        }
    }

    private func action(_ symbol: String, label: String, on: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(.white.opacity(on ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(on ? 0.95 : 0.55))
        .accessibilityLabel(label)
        .help(label)
    }

    /// A line to type into the teammate's own pane.
    private var reply: some View {
        HStack(spacing: 6) {
            TextField(text.teamReplyTo(mate.name), text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .onSubmit(send)
                .onChange(of: draft) { _, _ in if sent == false { sent = nil } }
            if sent == false {
                Text(text.teamReplyFailed).font(.system(size: 10)).foregroundStyle(Color(red: 1.0, green: 0.46, blue: 0.42))
            }
            Button(action: send) {
                Image(systemName: sent == true ? "checkmark" : "arrow.up")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .foregroundStyle(Color(red: 0.07, green: 0.07, blue: 0.07))
                    .background(sent == true ? Color(red: 0.36, green: 0.84, blue: 0.52) : Color(white: 0.95), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                    .notchHitMargin(NotchHitArea(width: 22, height: 22))
            }
            .buttonStyle(.plain)
            .notchHitMarginGivenBack(NotchHitArea(width: 22, height: 22))
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty && sent != true)
            .opacity(draft.trimmingCharacters(in: .whitespaces).isEmpty && sent != true ? 0.35 : 1)
            .accessibilityLabel(text.teamSend)
        }
        .padding(.leading, 10).padding(.trailing, 3).padding(.vertical, 3)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.leading, 31)
    }

    private func send() {
        let words = draft
        guard !words.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        service.sendTeammate(words, to: mate.name, of: session) { failure in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { sent = failure == nil }
            guard failure == nil else { return }
            draft = ""
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86)) { replying = false }
                sent = nil
            }
        }
    }
}

/// The team's task list, with who took each task; a task done draws its
/// check and strikes its subject through.
private struct NotchTeamTasks<Title: View>: View {
    let tasks: ClaudeTaskProgress
    let team: ClaudeTeam
    let text: NotchClaudeSessionStrings
    let title: Title
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            title
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().fill(ClaudeSessionProvider.claude.tint)
                        .frame(width: max(2, proxy.size.width * tasks.fraction))
                }
            }
            .frame(height: 3)
            .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.9), value: tasks.done)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(tasks.items.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 8) {
                        mark(item.state)
                        Text(item.title)
                            .font(.system(size: 11))
                            .foregroundStyle(item.state == .done ? .white.opacity(0.4) : item.state == .pending ? .white.opacity(0.6) : .white.opacity(0.85))
                            .lineLimit(1)
                            .overlay(alignment: .leading) {
                                // The strike sweeps across once a task is done.
                                Rectangle().fill(.white.opacity(0.4)).frame(height: 1)
                                    .scaleEffect(x: item.state == .done ? 1 : 0, anchor: .leading)
                                    .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: item.state)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        owner(item.owner)
                    }
                    .frame(height: 22)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private func mark(_ state: ClaudeTaskItem.State) -> some View {
        ZStack {
            Circle().strokeBorder(state == .done ? .clear : .white.opacity(state == .current ? 0 : 0.22), lineWidth: 1.5)
            if state == .done {
                Circle().fill(Color(red: 0.36, green: 0.84, blue: 0.52))
                NotchTeamCheck(reduceMotion: reduceMotion)
            } else if state == .current {
                ProgressView().controlSize(.mini).tint(ClaudeSessionProvider.claude.tint)
            }
        }
        .frame(width: 14, height: 14)
    }

    @ViewBuilder private func owner(_ name: String?) -> some View {
        if let name {
            let mate = team.members.first { $0.name == name }
            HStack(spacing: 4) {
                Circle().frame(width: 5, height: 5)
                Text(name).lineLimit(1)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(mate.map(NotchClaudeTeam.tint) ?? ClaudeSessionProvider.claude.tint)
            .frame(maxWidth: 110, alignment: .trailing)
            .fixedSize(horizontal: true, vertical: false)
        } else {
            Text(text.teamUnowned).font(.system(size: 10)).foregroundStyle(.white.opacity(0.3))
        }
    }
}

/// A check that draws itself.
private struct NotchTeamCheck: View {
    let reduceMotion: Bool
    @State private var drawn = false

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 3.5, y: 7.3))
            path.addLine(to: CGPoint(x: 6, y: 9.6))
            path.addLine(to: CGPoint(x: 10.6, y: 4.6))
        }
        .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
        .stroke(Color(red: 0.07, green: 0.07, blue: 0.07), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        .frame(width: 14, height: 14)
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { drawn = true } }
    }
}
