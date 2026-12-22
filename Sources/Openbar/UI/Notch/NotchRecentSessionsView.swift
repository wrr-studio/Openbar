// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// Recent's state on the island (#332): whether it shows in place of the
/// running sessions, the open row, the search, a row's action in flight, the
/// row just hidden, and the row asking what Codex should go on with.
/// `windows/src/sessions/recentStore.ts` on Windows and Linux.
final class NotchRecentModel: ObservableObject {
    static let shared = NotchRecentModel()

    enum Action: String, CaseIterable { case resume, background, fork, folder, copy, hide }
    enum Phase: Equatable { case working, done, failed }
    struct Busy: Equatable {
        let key: String
        let action: Action
        var phase: Phase
        var problem: String?
    }

    @Published var open = false {
        didSet {
            guard !open else { return }
            expanded = nil
            asking = nil
            query = ""
        }
    }
    @Published var expanded: String?
    @Published var query = ""
    @Published private(set) var busy: Busy?
    @Published var undo: [String]?
    @Published var asking: String?

    private var watch: AnyCancellable?
    private var running: Set<String> = []
    private var undoWork: DispatchWorkItem?

    private init() {
        // A session that ends shows here a moment later, once its file is written.
        watch = ClaudeSessionService.shared.$sessions.receive(on: DispatchQueue.main).sink { [weak self] sessions in
            guard let self else { return }
            let ids = Set(sessions.map(\.id))
            let ended = !running.subtracting(ids).isEmpty
            running = ids
            if ended {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { ClaudeSessionService.shared.refreshRecent() }
            }
        }
    }

    func toggle(_ key: String) {
        expanded = expanded == key ? nil : key
        asking = nil
    }

    func busy(_ key: String, _ action: Action) -> Phase? {
        busy?.key == key && busy?.action == action ? busy?.phase : nil
    }

    // MARK: Hiding

    /// Hidden in Openbar only; the agent's own files stay as they are.
    func hide(_ key: String) {
        let defaults = UserDefaults.standard
        defaults.set(RecentSessions.hiding(key, in: defaults.string(forKey: DefaultsKey.notchSessionsRecentHidden) ?? ""),
                     forKey: DefaultsKey.notchSessionsRecentHidden)
        if expanded == key { expanded = nil }
        undo = [key]
        undoWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.undo = nil }
        undoWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    func undoHide() {
        guard let keys = undo else { return }
        let defaults = UserDefaults.standard
        defaults.set(RecentSessions.showing(keys, in: defaults.string(forKey: DefaultsKey.notchSessionsRecentHidden) ?? ""),
                     forKey: DefaultsKey.notchSessionsRecentHidden)
        undo = nil
    }

    /// Everything listed now leaves Recent; sessions that end later show again.
    func clear() {
        let defaults = UserDefaults.standard
        defaults.set(Date().timeIntervalSince1970, forKey: DefaultsKey.notchSessionsRecentClearedAt)
        defaults.removeObject(forKey: DefaultsKey.notchSessionsRecentHidden)
        expanded = nil
        undo = nil
        asking = nil
    }

    // MARK: Acting

    func act(_ row: RecentSessions.Row, _ action: Action, place: ClaudeSessionService.RecentPlace = .keep,
             prompt: String? = nil) {
        let service = ClaudeSessionService.shared
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        switch action {
        case .hide:
            return hide(row.key)
        case .background where row.agent == .codex && (prompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            // Codex goes on in the background only with something to do: the tray asks first.
            asking = row.key
            return
        case .folder:
            finish(row, action, problem: service.openRecentFolder(row) ? nil : text.commandFailed)
            return
        case .copy:
            let board = NSPasteboard.general
            board.clearContents()
            finish(row, action, problem: board.setString(service.recentCommand(row), forType: .string) ? nil : text.commandFailed)
            return
        case .resume, .background, .fork:
            break
        }
        busy = Busy(key: row.key, action: action, phase: .working)
        let mode: RecentSessions.Mode = action == .background ? .background : action == .fork ? .fork : .terminal
        service.resumeRecent(row, mode: mode, place: place, prompt: prompt) { [weak self] problem in
            self?.finish(row, action, problem: problem)
        }
    }

    private func finish(_ row: RecentSessions.Row, _ action: Action, problem: String?) {
        busy = Busy(key: row.key, action: action, phase: problem == nil ? .done : .failed, problem: problem)
        if problem == nil, action == .background {
            asking = nil
            // Running again in the background: the live list shows it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.open = false }
        }
        let wait: TimeInterval = problem == nil ? (action == .copy ? 1.4 : 0.7) : 4
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, busy?.key == row.key, busy?.action == action else { return }
            busy = nil
        }
    }
}

private let trayMotion = Animation.spring(response: 0.3, dampingFraction: 0.82)
private let listMotion = Animation.spring(response: 0.35, dampingFraction: 0.85)

/// The rows Recent lists, after what the person hid or cleared.
private func visibleRows(_ rows: [RecentSessions.Row], hidden: String, clearedAt: Double, enabled: Bool) -> [RecentSessions.Row] {
    enabled ? RecentSessions.visible(rows, hidden: hidden, clearedAt: clearedAt) : []
}

// MARK: Band

/// The band's clock: Recent in place of the running sessions, and back.
struct NotchRecentToggle: View {
    let text: NotchClaudeSessionStrings
    @ObservedObject private var model = NotchRecentModel.shared
    @ObservedObject private var service = ClaudeSessionService.shared
    @AppStorage(DefaultsKey.notchSessionsRecentEnabled) private var enabled = true
    @AppStorage(DefaultsKey.notchSessionsRecentHidden) private var hidden = ""
    @AppStorage(DefaultsKey.notchSessionsRecentClearedAt) private var clearedAt = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var count: Int { visibleRows(service.recent, hidden: hidden, clearedAt: clearedAt, enabled: enabled).count }

    var body: some View {
        if enabled, count > 0 || model.open {
            let label = model.open ? text.recentBack : text.recentShow
            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.86)) {
                    model.open.toggle()
                }
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(model.open ? 1 : 0.5))
                    .frame(width: 24, height: 22)
                    .background(.white.opacity(model.open ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .animation(PanelMotion.tab, value: model.open)
                    .padding(2)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(label)
            .accessibilityLabel(label)
            .accessibilityAddTraits(model.open ? [.isSelected] : [])
            .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
        }
    }
}

/// Clear, in two presses: the bin, then "Clear 8" to be sure.
struct NotchRecentClearButton: View {
    let text: NotchClaudeSessionStrings
    @ObservedObject private var model = NotchRecentModel.shared
    @ObservedObject private var service = ClaudeSessionService.shared
    @AppStorage(DefaultsKey.notchSessionsRecentHidden) private var hidden = ""
    @AppStorage(DefaultsKey.notchSessionsRecentClearedAt) private var clearedAt = 0.0
    @State private var asking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = RecentSessions.visible(service.recent, hidden: hidden, clearedAt: clearedAt).count
        if count > 0 {
            Button {
                if asking {
                    withAnimation(listMotion) { model.clear() }
                    asking = false
                } else {
                    withAnimation(trayMotion) { asking = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { withAnimation(trayMotion) { asking = false } }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "trash").font(.system(size: 11, weight: .semibold))
                    if asking { Text(text.recentClearConfirm(count)).font(.system(size: 12, weight: .medium)).lineLimit(1) }
                }
                .foregroundStyle(asking ? ClaudeSessionPhase.limited.tint : .white.opacity(0.8))
                .padding(.horizontal, asking ? 9 : 7)
                .frame(height: 28)
                .background(asking ? ClaudeSessionPhase.limited.tint.opacity(0.16) : .clear,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 9))
            .help(text.recentClear)
            .accessibilityLabel(asking ? text.recentClearConfirm(count) : text.recentClear)
            .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
        }
    }
}

// MARK: Page

/// Recent in place of the running sessions: the newest session large on
/// top, the rest under their projects (or agents, or one list).
struct NotchRecentPage: View {
    let text: NotchClaudeSessionStrings
    @ObservedObject private var model = NotchRecentModel.shared
    @ObservedObject private var service = ClaudeSessionService.shared
    @AppStorage(DefaultsKey.notchSessionsRecentHidden) private var hidden = ""
    @AppStorage(DefaultsKey.notchSessionsRecentClearedAt) private var clearedAt = 0.0
    @AppStorage(DefaultsKey.notchSessionsGrouping) private var groupingRaw = NotchSessionGrouping.none.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var folded: Set<String> = []

    private var grouping: NotchSessionGrouping { NotchSessionGrouping(rawValue: groupingRaw) ?? .none }

    var body: some View {
        let all = RecentSessions.visible(service.recent, hidden: hidden, clearedAt: clearedAt)
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let name = { (row: RecentSessions.Row) in RecentSessions.name(row, custom: RecentSessions.customName(row, in: service.names), now: now) }
            let found = RecentSessions.search(all, model.query, name: name)
            if all.isEmpty {
                NotchEmptyView(symbol: "clock.arrow.circlepath", message: text.recentEmptyTitle + "\n" + text.recentEmptyDetail)
                    .transition(.opacity)
            } else {
                VStack(spacing: 8) {
                    NotchRecentSearch(text: text)
                    ScrollView {
                        VStack(alignment: .leading, spacing: grouping == .none ? 6 : 10) {
                            if found.isEmpty {
                                VStack(spacing: 6) {
                                    Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .light))
                                    Text(text.recentNoMatches).font(.system(size: 11))
                                }
                                .foregroundStyle(.white.opacity(0.4))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                            } else {
                                let hero = model.query.isEmpty ? found.first : nil
                                if let hero {
                                    NotchRecentHero(row: hero, name: name(hero), now: now, text: text)
                                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                                }
                                rows(hero == nil ? found : Array(found.dropFirst()), now: now, name: name)
                            }
                        }
                        .padding(.bottom, 40)
                        .animation(reduceMotion ? nil : listMotion, value: found.map(\.key))
                    }
                    .scrollIndicators(.never)
                    .notchScrollEdgeFade()
                }
                .overlay(alignment: .bottom) { NotchRecentUndo(text: text) }
            }
        }
        .onAppear { service.refreshRecent() }
    }

    @ViewBuilder
    private func rows(_ rows: [RecentSessions.Row], now: Date, name: @escaping (RecentSessions.Row) -> String) -> some View {
        if grouping == .none {
            ForEach(rows) { row in
                NotchRecentRow(row: row, name: name(row), now: now, text: text, inProject: false)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .move(edge: .bottom)),
                                                                      removal: .opacity.combined(with: .scale(scale: 0.96))))
            }
        } else {
            ForEach(RecentSessions.groups(rows, by: grouping), id: \.key) { group in
                let closed = folded.contains(group.key)
                VStack(spacing: 4) {
                    NotchRecentGroupHeader(title: group.title, agent: group.agent, count: group.rows.count, collapsed: closed) {
                        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.34, dampingFraction: 0.86)) {
                            if closed { folded.remove(group.key) } else { folded.insert(group.key) }
                        }
                    }
                    if !closed {
                        VStack(spacing: 6) {
                            ForEach(group.rows) { row in
                                NotchRecentRow(row: row, name: name(row), now: now, text: text, inProject: grouping == .project)
                                    .transition(reduceMotion ? .opacity
                                                : .asymmetric(insertion: .opacity.combined(with: .move(edge: .bottom)),
                                                              removal: .opacity.combined(with: .scale(scale: 0.96))))
                            }
                        }
                        .transition(reduceMotion ? .opacity
                                    : .asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
                    }
                }
                .clipped()
            }
        }
    }
}

/// A group's header in Recent: the project's letter or the agent's mark, the name, how many.
private struct NotchRecentGroupHeader: View {
    let title: String
    let agent: RecentSessions.Agent?
    let count: Int
    let collapsed: Bool
    let toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color {
        agent?.provider.tint ?? NotchClaudeProjectTag.color(title)
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.62), value: collapsed)
                Group {
                    if let agent {
                        NotchSessionAgentGlyph(provider: agent == .claude ? .claude : .codex, size: 11, working: false)
                    } else {
                        Text(title.first.map { String($0).uppercased() } ?? "?").font(.system(size: 9.5, weight: .bold))
                    }
                }
                .foregroundStyle(tint)
                .frame(width: 16, height: 16)
                .background(tint.opacity(agent == nil ? 0.22 : 0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.horizontal, 5)
                    .frame(minWidth: 16, minHeight: 15)
                    .background(.white.opacity(0.1), in: Capsule())
                Spacer(minLength: 4)
            }
            .padding(.leading, 4)
            .padding(.trailing, 6)
            .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 10, lifts: false))
        .accessibilityLabel("\(title), \(count)")
        .accessibilityValue(collapsed ? "collapsed" : "expanded")
    }
}

// MARK: Pieces

/// The agent's mark on a dim disc, with how the session ended at its foot.
private struct NotchRecentFace: View {
    let row: RecentSessions.Row
    var size: CGFloat = 30

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Circle().fill(.white.opacity(0.07)).frame(width: size, height: size)
                .overlay { NotchSessionAgentGlyph(provider: row.provider, size: size * 0.46, working: false) }
            NotchRecentEndingBadge(ending: row.ending).offset(x: 3, y: 2)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct NotchRecentEndingBadge: View {
    let ending: RecentSessions.Ending

    var body: some View {
        switch ending {
        case .finished: badge { Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(ClaudeSessionPhase.finished.tint) }
        case .stopped: badge { RoundedRectangle(cornerRadius: 1.5).fill(.white.opacity(0.45)).frame(width: 6, height: 6) }
        case .limit:
            badge {
                Image(systemName: NotchClaudeSessionsSupport.symbol(.limited)).font(.system(size: 8, weight: .bold))
                    .foregroundStyle(ClaudeSessionPhase.limited.tint)
            }
        case .unknown: EmptyView()
        }
    }

    private func badge(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(width: 14, height: 14)
            .background(Circle().fill(.black))
            .overlay(Circle().strokeBorder(Color(white: 0.055), lineWidth: 1.5))
    }
}

private func endingLabel(_ row: RecentSessions.Row, now: Date, text: NotchClaudeSessionStrings) -> String? {
    switch row.ending {
    case .finished: return text.recentFinished
    case .stopped: return text.recentStopped
    case .limit:
        if let resets = row.resetsAt, resets > now { return text.recentLimitResets(RecentSessions.clock(resets, now: now)) }
        return text.recentLimit
    case .unknown: return nil
    }
}

/// ▶: quiet until the pointer comes, then the brand's light disc; a press
/// turns it into a spinner, then a check, and the row leaves.
private struct NotchRecentResumeButton: View {
    let row: RecentSessions.Row
    let text: NotchClaudeSessionStrings
    var big = false
    @ObservedObject private var model = NotchRecentModel.shared
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let phase = model.busy(row.key, .resume)
        let blocked = row.folder == .missing
        let failure = phase == .failed ? model.busy?.problem : nil
        Button {
            if row.folder == .worktreeGone {
                withAnimation(trayMotion) { model.expanded = row.key }
            } else {
                model.act(row, .resume)
            }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    switch phase {
                    case .working?: ProgressView().controlSize(.mini).tint(hovered ? .black : .white)
                    case .done?: Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy))
                    case .failed?: Image(systemName: "xmark").font(.system(size: 10, weight: .heavy))
                    case nil: Image(systemName: "play.fill").font(.system(size: big ? 10 : 9.5)).offset(x: 1)
                    }
                }
                .frame(width: 12, height: 12)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                .id(String(describing: phase))
                if big { Text(text.recentResume).font(.system(size: 11.5, weight: .semibold)) }
            }
            .foregroundStyle(phase == .failed ? ClaudeSessionPhase.limited.tint
                             : phase == .done ? Color(white: 0.06) : (hovered || big) ? Color(white: 0.07) : .white)
            .padding(.horizontal, big ? 12 : 0)
            .frame(width: big ? nil : 26, height: big ? 28 : 26)
            .background(Capsule().fill(phase == .done ? ClaudeSessionPhase.finished.tint
                                       : phase == .failed ? ClaudeSessionPhase.limited.tint.opacity(0.2)
                                       : (hovered || big) ? Color(white: 0.95) : .white.opacity(0.1)))
            .scaleEffect(hovered && !reduceMotion && !blocked ? (big ? 1.04 : 1.08) : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: hovered)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: phase)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(blocked || phase == .working || phase == .done)
        .opacity(blocked ? 0.6 : 1)
        .onHover { hovered = $0 }
        .help(blocked ? text.recentFolderGone : failure ?? text.recentResume)
        .accessibilityLabel(text.recentResume)
    }
}

private struct TrayAction: Identifiable {
    let action: NotchRecentModel.Action
    let symbol: String
    let title: String
    var id: String { action.rawValue }
}

private func trayActions(_ row: RecentSessions.Row, text: NotchClaudeSessionStrings) -> [TrayAction] {
    var list: [TrayAction] = []
    if row.canBackground { list.append(TrayAction(action: .background, symbol: OpenbarSymbol.agentFace, title: text.recentBackground)) }
    if row.canFork { list.append(TrayAction(action: .fork, symbol: "arrow.triangle.branch", title: text.recentFork)) }
    list.append(TrayAction(action: .folder, symbol: "folder", title: text.recentFolder))
    list.append(TrayAction(action: .copy, symbol: "doc.on.doc", title: text.recentCopy))
    list.append(TrayAction(action: .hide, symbol: "eye.slash", title: text.recentHide))
    return list
}

/// One icon in the tray, springing in after the one before it.
private struct NotchRecentTrayButton: View {
    let row: RecentSessions.Row
    let item: TrayAction
    let index: Int
    @Binding var hovered: NotchRecentModel.Action?
    @ObservedObject private var model = NotchRecentModel.shared
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let phase = model.busy(row.key, item.action)
        Button { model.act(row, item.action) } label: {
            ZStack {
                switch phase {
                case .working?: ProgressView().controlSize(.mini)
                case .done?: Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(ClaudeSessionPhase.finished.tint)
                case .failed?: Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(ClaudeSessionPhase.limited.tint)
                case nil: SymbolImage(item.symbol).font(.system(size: 11.5, weight: .medium))
                }
            }
            .foregroundStyle(.white.opacity(item.action == .hide ? 0.5 : 0.85))
            .frame(width: 32, height: 28)
            .background(.white.opacity(hovered == item.action ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(NotchPressStyle())
        .disabled(phase == .working)
        .onHover { hovered = $0 ? item.action : (hovered == item.action ? nil : hovered) }
        .help(item.title)
        .accessibilityLabel(item.title)
        .opacity(shown ? 1 : 0)
        .offset(y: shown || reduceMotion ? 0 : 6)
        .scaleEffect(shown || reduceMotion ? 1 : 0.8)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : trayMotion.delay(0.03 * Double(index))) { shown = true }
        }
    }
}

/// A press that gives a little.
private struct NotchPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.88 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// The row's tray: one icon per action, its name shown for the one under the pointer.
private struct NotchRecentTray: View {
    let row: RecentSessions.Row
    let now: Date
    let text: NotchClaudeSessionStrings
    @ObservedObject private var model = NotchRecentModel.shared
    @State private var hovered: NotchRecentModel.Action?

    var body: some View {
        Group {
            if row.folder == .worktreeGone {
                worktreeGone
            } else if model.asking == row.key {
                NotchRecentAsk(row: row, text: text)
            } else {
                buttons
            }
        }
        .padding(.leading, 51)
        .padding(.trailing, 10)
        .padding(.bottom, 10)
    }

    private var caption: (String, Color) {
        if let busy = model.busy, busy.key == row.key {
            if busy.phase == .failed { return (busy.problem ?? text.recentFailed, ClaudeSessionPhase.limited.tint) }
            if busy.phase == .done, busy.action == .copy { return (text.recentCopied, ClaudeSessionPhase.finished.tint) }
        }
        if let hovered, let item = trayActions(row, text: text).first(where: { $0.action == hovered }) {
            return (item.title, .white.opacity(0.5))
        }
        return (endingLabel(row, now: now, text: text) ?? row.provider.displayName, .white.opacity(0.5))
    }

    private var buttons: some View {
        let (label, tint) = caption
        return HStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(Array(trayActions(row, text: text).enumerated()), id: \.element.id) { index, item in
                    NotchRecentTrayButton(row: row, item: item, index: index, hovered: $hovered)
                }
            }
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(tint)
                .lineLimit(2)
                .id(label)
                .transition(.opacity.combined(with: .offset(y: 4)))
                .animation(.easeOut(duration: 0.14), value: label)
                .accessibilityAddTraits(tint == ClaudeSessionPhase.limited.tint ? .isStaticText : [])
            Spacer(minLength: 0)
        }
    }

    private var worktreeGone: some View {
        let busy = model.busy?.key == row.key ? model.busy : nil
        return HStack(spacing: 6) {
            if busy?.phase == .failed {
                Text(busy?.problem ?? text.recentFailed).font(.system(size: 10.5)).foregroundStyle(ClaudeSessionPhase.limited.tint)
                    .lineLimit(2)
            } else {
                HStack(spacing: 5) {
                    if busy?.phase == .working { ProgressView().controlSize(.mini) } else { Image(systemName: "exclamationmark.triangle.fill") }
                    Text(text.recentWorktreeGone)
                }
                .font(.system(size: 10.5))
                .foregroundStyle(ClaudeSessionPhase.waitingPermission.tint)
            }
            Spacer(minLength: 4)
            pill(text.recentRecreate, symbol: "arrow.counterclockwise", disabled: busy?.phase == .working) {
                model.act(row, .resume, place: .recreate)
            }
            pill(text.recentMainFolder, symbol: "house", disabled: busy?.phase == .working) {
                model.act(row, .resume, place: .root)
            }
        }
    }

    private func pill(_ title: String, symbol: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(.white.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(NotchPressStyle())
        .disabled(disabled)
    }
}

/// Codex goes on in the background only with something to do: one line for it, sent with Return.
private struct NotchRecentAsk: View {
    let row: RecentSessions.Row
    let text: NotchClaudeSessionStrings
    @ObservedObject private var model = NotchRecentModel.shared
    @State private var prompt = ""
    @FocusState private var focused: Bool

    var body: some View {
        let ready = !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let working = model.busy(row.key, .background) == .working
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                SymbolImage(OpenbarSymbol.agentFace).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                TextField(text.recentAskPlaceholder, text: $prompt)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .focused($focused)
                    .onSubmit { if ready { model.act(row, .background, prompt: prompt) } }
                    .onExitCommand { model.asking = nil }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Button { model.act(row, .background, prompt: prompt) } label: {
                Group {
                    if working { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold)) }
                }
                .foregroundStyle(ready ? Color(white: 0.07) : .white.opacity(0.5))
                .frame(width: 26, height: 26)
                .background(Circle().fill(ready ? Color(white: 0.95) : .white.opacity(0.1)))
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: ready)
            }
            .buttonStyle(NotchPressStyle())
            .disabled(!ready || working)
            .help(model.busy?.problem ?? text.recentBackground)
            .accessibilityLabel(text.recentBackground)
        }
        .onAppear { focused = true }
    }
}

// MARK: Rows

/// One ended session: its agent's mark, its name and where it worked, ▶, and
/// a tray with the rest that opens under it.
private struct NotchRecentRow: View {
    let row: RecentSessions.Row
    let name: String
    let now: Date
    let text: NotchClaudeSessionStrings
    let inProject: Bool
    @ObservedObject private var model = NotchRecentModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = model.expanded == row.key
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.12) : trayMotion) { model.toggle(row.key) }
                } label: {
                    HStack(spacing: 10) {
                        NotchRecentFace(row: row)
                        summary
                    }
                    .padding(.leading, 11)
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NotchButtonStyle(cornerRadius: 14, lifts: false, highlights: false))
                .accessibilityLabel([name, row.provider.displayName, row.project, row.branch,
                                     endingLabel(row, now: now, text: text), RecentSessions.ago(row.endedAt, now: now)]
                    .compactMap { $0 }.joined(separator: ", "))
                .accessibilityValue(open ? "expanded" : "collapsed")
                NotchRecentResumeButton(row: row, text: text).padding(.trailing, 9)
            }
            if open {
                NotchRecentTray(row: row, now: now, text: text)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .modifier(NotchControlSurface(cornerRadius: 14, selected: open))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contextMenu {
            Button(text.recentResume) { model.act(row, .resume) }.disabled(row.folder != .ok)
            ForEach(trayActions(row, text: text)) { item in
                Button(item.title) { model.act(row, item.action) }
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(RecentSessions.ago(row.endedAt, now: now))
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.42))
                    .help(row.endedAt.formatted(date: .abbreviated, time: .shortened))
            }
            HStack(spacing: 6) {
                if !inProject { NotchClaudeProjectTag(project: row.project).layoutPriority(3) }
                NotchSessionBranchChip(branch: row.branch, cwd: row.cwd).layoutPriority(2)
                if let account = row.accountLabel { NotchClaudeAccountBadge(name: account) }
                if row.folder == .worktreeGone {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(ClaudeSessionPhase.waitingPermission.tint)
                        .help(text.recentWorktreeGone)
                }
            }
            .font(.system(size: 10.5))
        }
    }
}

/// The last session, large, with Resume first.
private struct NotchRecentHero: View {
    let row: RecentSessions.Row
    let name: String
    let now: Date
    let text: NotchClaudeSessionStrings
    @ObservedObject private var model = NotchRecentModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                NotchRecentFace(row: row, size: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    HStack(spacing: 6) {
                        NotchClaudeProjectTag(project: row.project).layoutPriority(3)
                        NotchSessionBranchChip(branch: row.branch, cwd: row.cwd).layoutPriority(2)
                        Text([endingLabel(row, now: now, text: text), RecentSessions.ago(row.endedAt, now: now)]
                            .compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.white.opacity(0.42))
                            .lineLimit(1)
                    }
                    .font(.system(size: 10.5))
                }
                Spacer(minLength: 0)
            }
            if row.folder == .worktreeGone || model.asking == row.key {
                NotchRecentTray(row: row, now: now, text: text).padding(.leading, -51).padding(.trailing, -10).padding(.bottom, -10)
            } else {
                HStack(spacing: 6) {
                    NotchRecentResumeButton(row: row, text: text, big: true)
                    ForEach(trayActions(row, text: text).filter { $0.action == .background || $0.action == .fork }) { item in
                        heroButton(item)
                    }
                    Menu {
                        ForEach(trayActions(row, text: text).filter { $0.action != .background && $0.action != .fork }) { item in
                            Button(item.title) { model.act(row, item.action) }
                        }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 32, height: 28)
                            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(text.recentMore)
                    .accessibilityLabel(text.recentMore)
                    if let busy = model.busy, busy.key == row.key, busy.phase != .working {
                        Text(busy.phase == .failed ? busy.problem ?? text.recentFailed : busy.action == .copy ? text.recentCopied : "")
                            .font(.system(size: 10.5))
                            .foregroundStyle(busy.phase == .failed ? ClaudeSessionPhase.limited.tint : ClaudeSessionPhase.finished.tint)
                            .lineLimit(2)
                            .transition(.opacity)
                    }
                }
            }
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.white.opacity(0.075))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(RadialGradient(colors: [row.provider.tint.opacity(0.16), .clear], center: .topLeading,
                                             startRadius: 0, endRadius: 220))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.06), lineWidth: 1)
                }
        }
        .contextMenu {
            ForEach(trayActions(row, text: text)) { item in Button(item.title) { model.act(row, item.action) } }
        }
    }

    private func heroButton(_ item: TrayAction) -> some View {
        let phase = model.busy(row.key, item.action)
        return Button { model.act(row, item.action) } label: {
            Group {
                switch phase {
                case .working?: ProgressView().controlSize(.mini)
                case .done?: Image(systemName: "checkmark").foregroundStyle(ClaudeSessionPhase.finished.tint)
                case .failed?: Image(systemName: "xmark").foregroundStyle(ClaudeSessionPhase.limited.tint)
                case nil: SymbolImage(item.symbol)
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            .frame(width: 32, height: 28)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(NotchPressStyle())
        .disabled(phase == .working)
        .help(item.title)
        .accessibilityLabel(item.title)
    }
}

// MARK: Search, undo

private struct NotchRecentSearch: View {
    let text: NotchClaudeSessionStrings
    @ObservedObject private var model = NotchRecentModel.shared
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(focused ? 0.7 : 0.42))
            TextField(text.recentSearch, text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .focused($focused)
                .onExitCommand { model.query = "" }
                .accessibilityLabel(text.recentSearch)
            if !model.query.isEmpty {
                Button { model.query = "" } label: {
                    Image(systemName: "xmark").font(.system(size: 7.5, weight: .heavy))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(.white.opacity(0.16)))
                        .notchHitMargin(NotchHitArea(width: 16, height: 16))
                }
                .buttonStyle(.plain)
                .notchHitMarginGivenBack(NotchHitArea(width: 16, height: 16))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
                .accessibilityLabel(text.recentSearch)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 28)
        .background(.white.opacity(focused ? 0.09 : 0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(focused ? 0.16 : 0), lineWidth: 1)
        }
        .animation(.easeOut(duration: 0.15), value: focused)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: model.query.isEmpty)
    }
}

private struct NotchRecentUndo: View {
    let text: NotchClaudeSessionStrings
    @ObservedObject private var model = NotchRecentModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if model.undo != nil {
                HStack(spacing: 7) {
                    Image(systemName: "eye.slash").font(.system(size: 10.5, weight: .semibold))
                    Text(text.recentHidden).font(.system(size: 11))
                    Button { withAnimation(listMotion) { model.undoHide() } } label: {
                        Text(text.recentUndo).font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 22)
                            .background(Capsule().fill(.white.opacity(0.14)))
                    }
                    .buttonStyle(NotchPressStyle())
                }
                .foregroundStyle(.white.opacity(0.75))
                .padding(.leading, 11)
                .padding(.trailing, 4)
                .frame(height: 30)
                .background(Capsule().fill(Color(white: 0.13)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1))
                .shadow(color: .black.opacity(0.55), radius: 12, y: 8)
                .padding(.bottom, 6)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : trayMotion, value: model.undo)
    }
}
