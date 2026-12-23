// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Scrolls the page until the view with this id shows whole.
private struct FinishRevealKey: EnvironmentKey {
    static let defaultValue: (String) -> Void = { _ in }
}

extension EnvironmentValues {
    var finishReveal: (String) -> Void {
        get { self[FinishRevealKey.self] }
        set { self[FinishRevealKey.self] = newValue }
    }
}

// MARK: State

/// What the strip shows and does: the step read from the repository, what
/// the person opened, and one action at a time.
@MainActor
final class NotchSessionFinishModel: ObservableObject {
    enum Panel: String { case form, branch, send, log, fix, unsaved }
    enum Busy { case commit, commitPR, pr, send, clean, keep }
    enum Goodbye: String { case committed, allDone }

    /// What was typed and picked, kept while the island is closed.
    struct Draft {
        var message: String?
        var branch: String?
        var picked: [String: Bool] = [:]
    }
    private static var drafts: [String: Draft] = [:]

    @Published private(set) var status: SessionFinish.Status?
    @Published private(set) var panel: Panel?
    @Published private(set) var busy: Busy?
    @Published private(set) var problem: SessionFinish.Problem?
    @Published private(set) var goodbye: Goodbye?
    /// The failed check's log, once read: nil inside when there is none.
    @Published private(set) var log: (check: String, text: String?)?
    /// Pushed, with its pull request left to the browser.
    @Published private(set) var pushedHead: String?
    /// The commit of "Commit and open PR" is in, the pull request on its way.
    @Published private(set) var committed = false
    @Published var draft: Draft { didSet { Self.drafts[key] = draft } }
    /// The list of files is open.
    @Published var listing = false
    /// The step bar keeps its four steps while "All done" shows.
    private(set) var made = false
    private(set) var hookOutput = ""

    private let key: String
    private var latest = 0
    private var askedAt = Date.distantPast
    /// When "Remove anyway?" came up.
    private var warnedAt = Date.distantPast
    /// Drawn at once, with no change to see.
    var still = false

    init(session: ClaudeSession) {
        key = "\(session.id):\(session.turnEndedAt?.timeIntervalSince1970 ?? 0)"
        draft = Self.drafts[key] ?? Draft()
    }

    #if OPENBAR_DEVELOPMENT
    /// The drawing probe's: a step with something opened on it.
    func pose(_ status: SessionFinish.Status?, panel: Panel? = nil, problem: SessionFinish.Problem? = nil, listing: Bool = false,
              goodbye: Goodbye? = nil, log: String? = nil) {
        self.status = status
        self.panel = panel
        self.problem = problem
        self.listing = listing
        self.goodbye = goodbye
        made = status?.worktree ?? true
        if let check = status?.pr?.broken, let log { self.log = (check.name, log) }
    }
    #endif

    var view: SessionFinish.View? { SessionFinish.view(status, pushedHead: pushedHead) }
    var page: String? { goodbye?.rawValue ?? view.map { panel?.rawValue ?? $0.rawValue } }
    var running: Bool { status?.step == .open && status?.pr?.running == true }

    func picks(_ file: SessionFinish.File) -> Bool { draft.picked[file.path] ?? file.touched }
    var picked: [SessionFinish.File] { status?.files.filter(picks) ?? [] }
    func message(_ name: String) -> String { draft.message ?? SessionFinish.firstMessage(name) }
    var branch: String? {
        guard let status, status.needsBranch else { return nil }
        return draft.branch ?? status.branchIdea ?? ""
    }

    // MARK: Looking

    /// Reads the step again; an answer older than the latest question is dropped.
    @discardableResult
    func look(_ session: ClaudeSession, _ name: String, _ look: SessionFinish.Look) async -> (read: Bool, found: SessionFinish.Status?) {
        latest += 1
        let mine = latest
        if look != .here { askedAt = Date() }
        let found = await SessionFinishCalls.shared.status(session, name, look)
        guard mine == latest else { return (false, nil) }
        // Unknown until GitHub answers: what shows stays.
        if found?.step != .checking { show { self.status = found } }
        if let found { made = found.worktree }
        return (true, found)
    }

    /// Looks for as long as the strip is on screen. The person may commit in
    /// a terminal meanwhile, so the checkout is read now and then; GitHub is
    /// asked again only while a check runs.
    func watch(_ session: ClaudeSession, _ name: String) async {
        let first = await look(session, name, .here)
        if first.found != nil { await look(session, name, .online) }
        // Asked a moment before the strip opened, GitHub isn't asked then:
        // once more when it may be, as the pull request may be merged by now.
        var owed = first.found != nil
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(15.5))
            guard !Task.isCancelled, busy == nil else { continue }
            let ask = (running || owed) && Date().timeIntervalSince(askedAt) >= 30
            if ask { owed = false }
            await look(session, name, ask ? .online : .here)
        }
    }

    /// The agent went back to work.
    func leave() {
        latest += 1
        show {
            self.status = nil
            self.panel = nil
            self.problem = nil
        }
    }

    private func show(_ change: () -> Void) {
        if still { return change() }
        withAnimation(NotchSessionFinishStrip.settle) { change() }
    }

    // MARK: Acting

    func open(_ next: Panel?) {
        guard busy == nil else { return }
        show {
            self.problem = nil
            self.panel = next
        }
    }

    /// One action at a time, and the step read again after it.
    private func act(_ what: Busy, _ session: ClaudeSession, _ name: String, bye: Goodbye? = nil,
                     _ run: @escaping (SessionFinish.Status) async -> SessionFinish.Problem?) {
        guard busy == nil, let at = status else { return }
        latest += 1
        busy = what
        show { self.problem = nil }
        Task {
            let failure = await run(at)
            busy = nil
            let after = await look(session, name, .online)
            show {
                self.committed = false
                if failure == .unsaved {
                    self.warnedAt = Date()
                    self.panel = .unsaved
                } else if let failure {
                    if case .hook(_, let output) = failure { self.hookOutput = output }
                    self.problem = failure
                    // The commit went in before the push failed: its form is behind us.
                    if self.panel == .form, let found = after.found, found.step != .commit { self.panel = nil }
                } else {
                    self.panel = nil
                    self.draft = Draft()
                    Self.drafts[self.key] = nil
                    if bye == .allDone || (bye != nil && after.read && after.found == nil) { self.goodbye = bye }
                }
            }
            guard goodbye != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            show { self.goodbye = nil }
        }
    }

    private func openPR(_ session: ClaudeSession, _ head: String, _ branch: String?) async -> SessionFinish.Problem? {
        switch await SessionFinishCalls.shared.openPR(session, head, branch) {
        case .failure(let problem): return problem
        case .success(.pr): return nil
        case .success(.pushed(let page)):
            pushedHead = head
            if let url = page.flatMap(URL.init(string:)) { NSWorkspace.shared.open(url) }
            return nil
        }
    }

    func commit(_ session: ClaudeSession, _ name: String, withPR: Bool) {
        let files = picked.map(\.path), message = message(name), branch = branch
        act(withPR ? .commitPR : .commit, session, name, bye: .committed) { [self] at in
            switch await SessionFinishCalls.shared.commit(session, at.head, files, message, branch) {
            case .failure(let problem): return problem
            case .success(let head):
                guard withPR else { return nil }
                show { self.committed = true }
                // The new branch is checked out by now.
                return await openPR(session, head, nil)
            }
        }
    }

    func pullRequest(_ session: ClaudeSession, _ name: String) {
        if status?.needsBranch == true, panel != .branch { return open(.branch) }
        let branch = branch
        act(.pr, session, name) { [self] in await openPR(session, $0.head, branch) }
    }

    func cleanUp(_ session: ClaudeSession, _ name: String, anyway: Bool) {
        // "Remove anyway" comes where "Clean up" was: a second click on that one isn't a yes.
        if anyway, Date().timeIntervalSince(warnedAt) < 0.7 { return }
        act(.clean, session, name, bye: .allDone) { await SessionFinishCalls.shared.cleanUp(session, $0.head, anyway) }
    }

    func keep(_ session: ClaudeSession, _ name: String) {
        act(.keep, session, name) { await SessionFinishCalls.shared.keep(session, $0.head) }
    }

    func send(_ text: String, _ session: ClaudeSession, _ name: String, failed: String) {
        act(.send, session, name) { _ in
            await withCheckedContinuation { done in
                ClaudeSessionService.shared.send(text, to: session, images: []) { done.resume(returning: $0 == nil ? nil : .failed(failed)) }
            }
        }
    }

    /// The log is read when it is asked for.
    func readLog(_ session: ClaudeSession) async {
        guard panel == .log || panel == .fix, let check = status?.pr?.broken, check.hasLog, log?.check != check.name else { return }
        let text = try? await SessionFinishCalls.shared.log(session, check.name).get()
        guard !Task.isCancelled else { return }
        show { self.log = (check.name, text) }
    }

    /// The broken check's log is read, or it has none.
    var logReady: Bool {
        guard let check = status?.pr?.broken else { return true }
        return !check.hasLog || log?.check == check.name
    }
}

// MARK: The strip

/// One strip under the Handoff chips that takes a finished session from its
/// changes to a merged pull request (#618): one next step at a time, over
/// the steps that stay where they are. `FinishStrip.tsx` on Windows and Linux.
struct NotchSessionFinishStrip: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    /// The room it leaves under itself while it shows.
    var gap: CGFloat = 10
    var onChanges: (() -> Void)? = nil

    #if OPENBAR_DEVELOPMENT
    /// The drawing probe's own state in place of a session's.
    @MainActor static var probe: NotchSessionFinishModel?
    #endif

    static var reduce: Bool { PanelMotion.reduceMotion }
    static var settle: Animation { reduce ? fade : .interpolatingSpring(stiffness: 380, damping: 32) }
    static var pop: Animation { reduce ? fade : .interpolatingSpring(stiffness: 520, damping: 22) }
    static let fade = Animation.easeOut(duration: 0.12)
    /// A fade, with a move or a scale where motion isn't reduced.
    static func fading(_ reduced: Bool, with more: AnyTransition) -> AnyTransition {
        reduced ? AnyTransition.opacity : AnyTransition.opacity.combined(with: more)
    }

    var body: some View {
        let model: NotchSessionFinishModel? = {
            #if OPENBAR_DEVELOPMENT
            return Self.probe
            #else
            return nil
            #endif
        }()
        // Each turn's end starts a strip of its own.
        NotchSessionFinishCard(model: model ?? NotchSessionFinishModel(session: session), session: session, text: text,
                               gap: gap, onChanges: onChanges)
            .id("finish.\(session.id).\(session.turnEndedAt?.timeIntervalSince1970 ?? 0)")
    }
}

private struct NotchSessionFinishCard: View {
    @StateObject private var model: NotchSessionFinishModel
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    let gap: CGFloat
    let onChanges: (() -> Void)?
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ClaudeSessionService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.finishReveal) private var reveal
    @State private var height: CGFloat?
    @State private var leftOutTall: CGFloat = 22
    @FocusState private var writing: Field?

    private enum Field { case message, branch }

    init(model: @autoclosure @escaping () -> NotchSessionFinishModel, session: ClaudeSession, text: NotchClaudeSessionStrings,
         gap: CGFloat, onChanges: (() -> Void)?) {
        _model = StateObject(wrappedValue: model())
        self.session = session
        self.text = text
        self.gap = gap
        self.onChanges = onChanges
    }

    private var words: NotchSessionFinishStrings { .forLanguage(l10n.language) }
    private var name: String { service.displayName(session) }
    private var agent: String { session.provider.displayName }
    private var rests: Bool { SessionFinishCalls.rests(session) }
    private var takesReplies: Bool { NotchClaudeSessionsSupport.canReply(session) }
    private var place: String { "finish-strip.\(session.id)" }
    private var pr: SessionFinish.PR? { model.status?.pr }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if rests, let page = model.page {
                card(page)
                    .id(place)
                    .padding(.bottom, gap)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Folds over what leaves, so the reply below never slides across it.
        .clipped()
        .task(id: rests) {
            guard !model.still else { return }
            guard rests else { return model.leave() }
            await model.watch(session, name)
        }
        .onReceive(NotificationCenter.default.publisher(for: SessionFinishCalls.changed)) { _ in
            guard rests, model.busy == nil, !model.still else { return }
            Task { await model.look(session, name, .here) }
        }
        .task(id: "\(model.panel?.rawValue ?? "")\(pr?.broken?.name ?? "")") { await model.readLog(session) }
        // What the person opened, or an answer to it, is never left under the page's edge.
        .task(id: "\(model.panel?.rawValue ?? "")\(model.problem != nil)\(model.listing)") {
            guard model.panel != nil || model.problem != nil, !model.still else { return }
            for wait in [60, 380] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled else { return }
                reveal(place)
            }
        }
        .sessionPageStep(rests && model.panel != nil) { model.open(nil) }
        .onChange(of: model.panel) { _, panel in
            writing = panel == .form ? .message : panel == .branch ? .branch : nil
        }
    }

    private func card(_ page: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    content(page)
                    if let problem = model.problem { failure(problem, page) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall in
                    guard page == model.page, tall != height else { return }
                    if height == nil || model.still || reduceMotion { height = tall } else { withAnimation(NotchSessionFinishStrip.settle) { height = tall } }
                }
                .id(page)
                // The old content is gone before the new one comes.
                .transition(.asymmetric(
                    insertion: NotchSessionFinishStrip.fading(reduceMotion, with: .offset(x: 14))
                        .animation(NotchSessionFinishStrip.settle.delay(0.12)),
                    removal: NotchSessionFinishStrip.fading(reduceMotion, with: .offset(x: -14)).animation(NotchSessionFinishStrip.fade)))
            }
            .frame(height: height, alignment: .top)
            // What leaves doesn't show under the steps while the strip folds;
            // the room around it is for the focus rings.
            .mask { Rectangle().padding(.horizontal, -12).padding(.top, -12).padding(.bottom, -5) }
            NotchFinishSteps(done: done, current: current, failed: model.view == .failed && model.goodbye == nil,
                             cleanUp: model.made, words: words)
                // Moves as one: a step's name doesn't leave its bar.
                .geometryGroup()
        }
        .padding(12)
        .background(.white.opacity(0.06))
        // Clipped at the card's own edge, outside every focus ring.
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(words.steps)
    }

    private var done: Int {
        if model.goodbye == .allDone { return 4 }
        if model.goodbye != nil || model.committed { return 1 }
        return model.view.map { SessionFinish.stepsDone($0, pr: pr) } ?? 0
    }

    private var current: Int? {
        if model.goodbye != nil || (model.view == .open && !model.running) { return nil }
        return model.view == .push ? 1 : done
    }

    // MARK: Pages

    @ViewBuilder private func content(_ page: String) -> some View {
        switch page {
        case "merging":
            row("arrow.triangle.merge", words.merging, note: words.mergingNote) { see }
        case "commit":
            row("arrow.triangle.branch", words.files(model.status?.fileCount ?? 0), under: { branchName }) {
                see
                Button(words.commit) {
                    // Nothing the session is known to have changed: the person picks.
                    model.listing = model.picked.isEmpty
                    model.open(.form)
                }
                .buttonStyle(NotchFinishButtonStyle(kind: .primary))
            }
        case "form": form
        case "branch":
            VStack(alignment: .leading, spacing: 8) {
                branchField
                actions {
                    cancel
                } trailing: {
                    button(words.openDraft, .primary, busy: .pr) { model.pullRequest(session, name) }
                }
            }
        case "openPR":
            row("arrow.triangle.pull", words.commits(model.status?.ahead ?? 0), under: { branchName }) {
                button(words.openDraft, .primary, busy: .pr) { model.pullRequest(session, name) }
            }
        case "pushed":
            row("arrow.triangle.branch", words.pushed, note: words.pushedNote) {
                if model.status?.hasPage == true {
                    button(words.viewPr, .plain, busy: .pr, trailing: "arrow.up.right") { model.pullRequest(session, name) }
                }
            }
        case "push":
            row("arrow.triangle.pull", words.unpushed(model.status?.unpushed ?? 0), under: { branchName }) {
                visit
                button(words.push, .primary, busy: .pr) { model.pullRequest(session, name) }
            }
        case "open":
            if let pr {
                row("arrow.triangle.pull", pr.allPassed ? words.checksPassed : words.opened(pr),
                    under: { NotchFinishChecks(pr: pr, words: words) }) { visit }
            }
        case "failed": failed
        case "merged":
            row("checkmark", words.merged(pr?.number ?? 0), note: words.mergedNote, tint: NotchFinishColor.done) {
                button(words.keep, .plain, busy: .keep) { model.keep(session, name) }
                button(words.stepCleanUp, .primary, busy: .clean, leading: "trash") { model.cleanUp(session, name, anyway: false) }
            }
        case "unsaved":
            row("exclamationmark.circle", words.merged(pr?.number ?? 0), note: text.worktreeUnsaved) {
                Button(words.cancel) { model.open(nil) }
                    .buttonStyle(NotchFinishButtonStyle())
                    .disabled(model.busy != nil)
                button(text.removeAnyway, .primary, busy: .clean) { model.cleanUp(session, name, anyway: true) }
            }
        case "log":
            VStack(alignment: .leading, spacing: 8) {
                label(words.logOf(pr?.broken?.name ?? ""))
                NotchFinishWords(text: model.logReady ? model.log?.text ?? words.problemNoLog : words.readingLog, limit: 140, atEnd: true)
                actions {
                    Button(text.handoffBack) { model.open(nil) }.buttonStyle(NotchFinishButtonStyle(kind: .quiet))
                } trailing: {
                    visit
                    if takesReplies {
                        button(words.fix(agent), .primary, leading: "wrench.adjustable") { model.open(.fix) }.disabled(!model.logReady)
                    }
                }
            }
        case "send", "fix":
            let ready = page == "send" || model.logReady
            VStack(alignment: .leading, spacing: 8) {
                label(words.sendTo(agent))
                NotchFinishWords(text: ready ? handover(page) : words.readingLog, limit: 110)
                actions {
                    cancel
                } trailing: {
                    button(words.send, .primary, busy: .send) {
                        model.send(handover(page), session, name, failed: words.notSent)
                    }
                    .disabled(!ready)
                }
            }
        case "committed":
            row("checkmark.circle", words.committed, note: name) {}
        case "allDone":
            row("checkmark", words.allDone, note: name, tint: NotchFinishColor.done) {}
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var failed: some View {
        if let pr, let broken = pr.broken {
            let more = pr.checks.filter { $0.state == .failed }.count - 1
            let cancelled = broken.state == .cancelled
            let fix = takesReplies && !cancelled
            row("xmark.circle", words.checkEnded(broken), tint: NotchFinishColor.failed, under: {
                if more > 0 { Text(words.moreFailed(more)) } else { branchName }
            }) {
                if broken.hasLog, !cancelled {
                    Button(words.showLog) { model.open(.log) }.buttonStyle(NotchFinishButtonStyle())
                }
                if !broken.hasLog || !fix { visit }
                if fix { button(words.fix(agent), .primary, leading: "wrench.adjustable") { model.open(.fix) } }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.status?.needsBranch == true { branchField }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    label(words.message)
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(NotchSessionFinishStrip.settle) { model.listing.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(words.picked(model.picked.count, of: model.status?.fileCount ?? 0)).lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .rotationEffect(.degrees(model.listing ? 180 : 0))
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 4)
                        .frame(minHeight: 18)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle(cornerRadius: 6, lifts: false))
                }
                TextField("", text: Binding(get: { model.message(name) }, set: { model.draft.message = $0 }), axis: .vertical)
                    .lineLimit(1...5)
                    .font(.system(size: 12.5))
                    .modifier(NotchFinishField(focused: writing == .message))
                    .focused($writing, equals: .message)
                    .disabled(model.busy != nil)
                    .accessibilityLabel(words.message)
            }
            if model.listing { files }
            actions {
                cancel
            } trailing: {
                if model.status?.host == SessionFinish.Host.none {
                    button(words.commit, .primary, busy: .commit) { model.commit(session, name, withPR: false) }
                } else {
                    button(words.commitOnly, .plain, busy: .commit) { model.commit(session, name, withPR: false) }
                    button(pr == nil ? words.commitAndPr : words.commitAndPush, .primary, busy: .commitPR) {
                        model.commit(session, name, withPR: true)
                    }
                }
            }
        }
    }

    /// The files that can go in, with those the session changed picked.
    private var files: some View {
        let status = model.status
        let left = status?.leftOut ?? 0
        let rows = (status?.files.count ?? 0) + (left > 0 ? 1 : 0)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(status?.files ?? [], id: \.path) { file in
                    let on = model.picks(file)
                    Button {
                        model.draft.picked[file.path] = !on
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: on ? "checkmark.square.fill" : "square")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(on ? 0.95 : 0.6))
                            Text(file.path)
                                .font(.system(size: 10.5, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(.white.opacity(0.85))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 3)
                        .frame(height: 22)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle(cornerRadius: 5, lifts: false))
                    .help(file.path)
                    .accessibilityLabel(file.path)
                    .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
                }
                if let left = status?.leftOut, left > 0 {
                    Text(words.leftOut(left))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.62))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(3)
                        // Two lines in a narrow island.
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { leftOutTall = max(22, $0) }
                }
            }
        }
        // Whole rows, with the next one's top to say there are more.
        .frame(height: rows <= 5 ? CGFloat(rows) * 22 + (left > 0 ? leftOutTall - 22 : 0) : 99)
        .disabled(model.busy != nil)
    }

    private var branchField: some View {
        HStack(spacing: 10) {
            label(words.newBranch)
            TextField("", text: Binding(get: { model.branch ?? "" }, set: { model.draft.branch = $0 }))
                .font(.system(size: 11.5, design: .monospaced))
                .modifier(NotchFinishField(focused: writing == .branch))
                .focused($writing, equals: .branch)
                .disabled(model.busy != nil)
                .accessibilityLabel(words.newBranch)
        }
    }

    // MARK: Parts

    private func handover(_ page: String) -> String {
        guard page == "fix", let broken = pr?.broken else { return words.hookMessage(SessionFinish.endOf(model.hookOutput)) }
        let log = model.log.flatMap { $0.check == broken.name ? $0.text : nil }
        return words.checkPrompt(broken.name, SessionFinish.endOf(log ?? pr?.url ?? ""))
    }

    private func label(_ words: String) -> some View {
        Text(words).font(.system(size: 11)).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
    }

    private var branchName: some View {
        let branch = model.status?.branch
        return Text(branch ?? words.noBranch)
            .font(.system(size: 10.5, design: branch == nil ? .default : .monospaced))
            .lineLimit(1)
            .truncationMode(.middle)
            .help(branch ?? "")
    }

    @ViewBuilder private var see: some View {
        if let onChanges { Button(words.seeChanges, action: onChanges).buttonStyle(NotchFinishButtonStyle()) }
    }

    private var visit: some View {
        button(words.viewPr, .plain, trailing: "arrow.up.right") {
            if let url = pr.flatMap({ URL(string: $0.url) }) { NSWorkspace.shared.open(url) }
        }
    }

    private var cancel: some View {
        Button(words.cancel) { model.open(nil) }
            .buttonStyle(NotchFinishButtonStyle(kind: .quiet))
            .disabled(model.busy != nil)
    }

    private func button(_ title: String, _ kind: NotchFinishButtonStyle.Kind, busy: NotchSessionFinishModel.Busy? = nil,
                        leading: String? = nil, trailing: String? = nil, _ action: @escaping () -> Void) -> some View {
        let mine = busy != nil && model.busy == busy
        return Button {
            if !mine { action() }
        } label: {
            HStack(spacing: 4) {
                if let leading { Image(systemName: leading).font(.system(size: 10.5, weight: .semibold)) }
                Text(title)
                if let trailing { Image(systemName: trailing).font(.system(size: 9.5, weight: .bold)) }
            }
        }
        .buttonStyle(NotchFinishButtonStyle(kind: kind, busy: mine))
        .disabled(busy != nil && model.busy != nil && !mine)
    }

    private func actions<Lead: View, Trail: View>(@ViewBuilder _ leading: () -> Lead, @ViewBuilder trailing: () -> Trail) -> some View {
        let lead = leading(), trail = trailing()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                lead
                Spacer(minLength: 6)
                trail
            }
            FlowLayoutLite(spacing: 6) {
                trail
                lead
            }
        }
    }

    private func row<Buttons: View>(_ icon: String, _ title: String, note: String, tint: Color? = nil,
                                    @ViewBuilder buttons: () -> Buttons) -> some View {
        row(icon, title, tint: tint, under: { Text(note) }, buttons: buttons)
    }

    /// The step, with its buttons beside it, or under it in a narrow island.
    private func row<Under: View, Buttons: View>(_ icon: String, _ title: String, tint: Color? = nil, @ViewBuilder under: () -> Under,
                                                 @ViewBuilder buttons: () -> Buttons) -> some View {
        let buttons = buttons()
        let said = HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(tint ?? .white.opacity(0.85))
                .frame(width: 28, height: 28)
                .background((tint ?? .white).opacity(tint == nil ? 0.1 : 0.2), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                ZStack(alignment: .topLeading) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                        .id(title)
                        .transition(.asymmetric(insertion: .opacity.animation(NotchSessionFinishStrip.fade.delay(0.12)),
                                                removal: .opacity.animation(NotchSessionFinishStrip.fade)))
                }
                under()
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            // What it needs at least: beside the buttons while there is that much.
            .frame(minWidth: 150, idealWidth: 150, maxWidth: .infinity, alignment: .leading)
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                said
                HStack(spacing: 6) { buttons }.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                said
                FlowLayoutLite(spacing: 6) { buttons }
            }
        }
    }

    private func failure(_ problem: SessionFinish.Problem, _ page: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.circle").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
            Text(words.problem(problem, unsaved: text.worktreeUnsaved))
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if case .hook = problem, takesReplies, page != "send" {
                Button(words.sendTo(agent)) { model.open(.send) }.buttonStyle(NotchFinishButtonStyle())
            }
        }
        .foregroundStyle(NotchFinishColor.failed)
        .transition(.opacity)
    }
}

// MARK: Pieces

private enum NotchFinishColor {
    static let done = NotchSessionHandoffBlock.passed
    /// Light enough to read on the card, as text and as a mark.
    static let failed = Color(red: 1, green: 0.55, blue: 0.5)
    static let failedBar = Color(red: 1, green: 0.36, blue: 0.31)
    static let running = Color(red: 1, green: 0.79, blue: 0.3)
}

private struct NotchFinishButtonStyle: ButtonStyle {
    enum Kind { case primary, plain, quiet }
    var kind = Kind.plain
    var busy = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, kind: kind, busy: busy) }

    private struct Face: View {
        let configuration: Configuration
        let kind: Kind
        let busy: Bool
        @State private var hovered = false
        /// Work that takes over 300 ms shows a spinner.
        @State private var slow = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private var fill: Color {
            let over = hovered && enabled && !busy
            switch kind {
            case .primary: return .white.opacity(over ? 0.88 : 1)
            case .plain: return .white.opacity(over ? 0.2 : 0.12)
            case .quiet: return .white.opacity(over ? 0.08 : 0)
            }
        }

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .opacity(slow ? 0 : 1)
                // The spinner takes the words' place, and the button keeps their width.
                .overlay { if slow { NotchFinishRing(period: 0.9, dash: [18, 9]).frame(width: 12, height: 12) } }
                .foregroundStyle(kind == .primary ? .black : .white.opacity(kind == .quiet && !hovered ? 0.7 : 1))
                .padding(.horizontal, kind == .quiet ? 6 : 11)
                .frame(height: 28)
                .background(fill, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(.white.opacity(0.6), lineWidth: 2).padding(-3).opacity(focused ? 1 : 0)
                }
                .focusEffectDisabled()
                .contentShape(Capsule())
                .opacity(enabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.14), value: hovered)
                .onHover {
                    hovered = $0
                    if enabled { ($0 ? NSCursor.pointingHand : NSCursor.arrow).set() }
                }
                .task(id: busy) {
                    slow = false
                    guard busy, (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
                    slow = true
                }
        }
    }
}

/// A dashed ring that turns; still with reduced motion.
private struct NotchFinishRing: View {
    let period: Double
    var dash: [CGFloat] = [3.3, 1.94]
    @State private var turned = false

    var body: some View {
        Circle()
            .inset(by: 0.8)
            .stroke(style: StrokeStyle(lineWidth: 1.6, dash: dash))
            .rotationEffect(.degrees(turned ? 360 : 0))
            .onAppear {
                guard !PanelMotion.reduceMotion else { return }
                withAnimation(.linear(duration: period).repeatForever(autoreverses: false)) { turned = true }
            }
    }
}

/// A check's ring, which becomes its mark where it is.
private struct NotchFinishMark: View {
    let state: SessionFinish.CheckState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Group {
                switch state {
                case .running: NotchFinishRing(period: 1.4).foregroundStyle(NotchFinishColor.running)
                case .passed: Image(systemName: "checkmark.circle").foregroundStyle(NotchFinishColor.done)
                case .failed: Image(systemName: "xmark.circle").foregroundStyle(NotchFinishColor.failed)
                case .cancelled, .skipped: Image(systemName: "slash.circle").foregroundStyle(.white.opacity(0.62))
                }
            }
            .id(state)
            .transition(.asymmetric(insertion: NotchSessionFinishStrip.fading(reduceMotion, with: .scale(scale: 0.4))
                                        .animation(NotchSessionFinishStrip.pop),
                                    removal: .opacity.animation(NotchSessionFinishStrip.fade)))
        }
        .font(.system(size: 11, weight: .semibold))
        .frame(width: 12, height: 12)
        .accessibilityHidden(true)
    }
}

private struct NotchFinishChecks: View {
    let pr: SessionFinish.PR
    let words: NotchSessionFinishStrings
    /// More checks than this show as one count.
    static let shown = 3

    var body: some View {
        if pr.checks.isEmpty {
            if pr.waiting { check(.running, words.waiting) } else { Text(words.noChecks) }
        } else if pr.checks.count > Self.shown {
            check(pr.running ? .running : .passed,
                  words.checksOf(pr.checks.filter { $0.state == .passed || $0.state == .skipped }.count, pr.checks.count))
                .help(pr.checks.map { "\($0.name): \(words.state($0.state))" }.joined(separator: "\n"))
        } else {
            FlowLayoutLite(spacing: 8) {
                ForEach(Array(pr.checks.enumerated()), id: \.offset) { _, item in
                    check(item.state, Self.short(item.name))
                        .help(item.name)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(item.name): \(words.state(item.state))")
                }
            }
        }
    }

    private func check(_ state: SessionFinish.CheckState, _ words: String) -> some View {
        HStack(spacing: 4) {
            NotchFinishMark(state: state)
            Text(words).lineLimit(1)
        }
    }

    /// A long name with its middle left out.
    static func short(_ name: String) -> String { name.count > 26 ? "\(name.prefix(14))…\(name.suffix(10))" : name }
}

/// The four steps, in the same place in every state; three outside a worktree.
private struct NotchFinishSteps: View {
    let done: Int
    let current: Int?
    let failed: Bool
    let cleanUp: Bool
    let words: NotchSessionFinishStrings
    /// How many were done before the latest change: the second of two done
    /// at once starts a little later.
    @State private var before: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let names = [words.commit, words.stepPr, words.stepChecks] + (cleanUp ? [words.stepCleanUp] : [])
        HStack(alignment: .top, spacing: 5) {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                step(index, name)
            }
        }
        .onAppear { before = done }
        .onChange(of: done) { _, now in
            // Read by this change's own animations first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { before = now }
        }
    }

    private func step(_ index: Int, _ name: String) -> some View {
        let isDone = index < done
        let isCurrent = index == current && !isDone
        let isFailed = isCurrent && failed
        let delay = isDone ? Double(max(0, index - (before ?? done))) * 0.07 : 0
        return VStack(alignment: .leading, spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(isFailed ? NotchFinishColor.failedBar : .white.opacity(isCurrent ? 1 : 0.14))
                .animation(.easeOut(duration: 0.2), value: isFailed)
                .animation(.easeOut(duration: 0.2), value: isCurrent)
                .overlay {
                    Rectangle()
                        .fill(NotchFinishColor.done)
                        .scaleEffect(x: isDone ? 1 : 0, anchor: .leading)
                        .animation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 0.32).delay(delay), value: isDone)
                }
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .frame(height: 3)
            HStack(spacing: 3) {
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .transition(NotchSessionFinishStrip.fading(reduceMotion, with: .scale(scale: 0.4))
                            .animation(NotchSessionFinishStrip.pop.delay(reduceMotion ? 0 : delay + 0.32)))
                }
                Text(name)
                    .font(.system(size: 10.5, weight: isCurrent ? .semibold : .regular))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isDone ? NotchFinishColor.done : isFailed ? NotchFinishColor.failed : .white.opacity(isCurrent ? 1 : 0.58))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDone ? words.stepDone(name) : isFailed ? "\(name): \(words.stateFailed)" : name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct NotchFinishField: ViewModifier {
    let focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(focused ? 0.6 : 0.2), lineWidth: 1)
            }
    }
}

/// A log, or the words the agent gets, to read before they go.
private struct NotchFinishWords: View {
    let text: String
    let limit: CGFloat
    /// A log opens at its end, where what went wrong is.
    var atEnd = false
    @State private var tall: CGFloat = 32

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.95))
                .contentTransition(.identity)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .defaultScrollAnchor(atEnd ? .bottom : .top)
        .frame(height: min(max(tall, 32), limit))
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1) }
    }
}

// MARK: See changes

/// Everything uncommitted in the session's checkout, over its page.
struct NotchSessionCheckoutPage: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    var large = false
    let onBack: () -> Void
    @ObservedObject private var l10n = L10n.shared
    @State private var diffs: [ClaudeFileDiff]?
    @State private var read = false

    var body: some View {
        let words = NotchSessionFinishStrings.forLanguage(l10n.language)
        var changes = SessionHandoff()
        changes.diffs = diffs ?? []
        changes.changedCount = changes.diffs.count
        changes.added = changes.diffs.reduce(0) { $0 + $1.added }
        changes.removed = changes.diffs.reduce(0) { $0 + $1.removed }
        return NotchSessionTurnDiffPage(handoff: changes, text: text, large: large, title: words.changes, onBack: onBack)
            .overlay {
                if read, changes.diffs.isEmpty {
                    Text(words.noChanges).font(.system(size: 12)).foregroundStyle(NotchQuietText.color)
                }
            }
            .sessionPageStep(true, close: onBack)
            .task(id: session.id) {
                diffs = await SessionFinishCalls.shared.changes(session)
                read = true
            }
    }
}
