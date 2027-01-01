// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation
#if canImport(IslandProtocol)
import IslandProtocol
#endif

/// Follows every Claude Code session running on this Mac while the Sessions
/// section is on. It reads Claude Code's process registry and the new lines
/// of each running session's transcript, takes in the hook events the
/// sessions send, and publishes what the island shows. Nothing is written or
/// sent until the person acts on a session; what sessions say stays unread
/// unless previews are on, and then only in memory. It also asks Claude Code's
/// Agent View now and then which sessions run in the background.
///
/// Reading happens on a private queue; the main thread and that queue hand
/// work to each other asynchronously.
final class ClaudeSessionService: ObservableObject {
    static let shared = ClaudeSessionService()

    @Published private(set) var sessions: [ClaudeSession] = []
    @Published private(set) var counts = ClaudeSessionCounts()
    /// Questions from `openbar ask` and scripts waiting on the person, not
    /// muted (#410): the closed island counts them with the sessions waiting.
    var externalWaiting = 0 {
        didSet {
            guard externalWaiting != oldValue, running else { return }
            counts = ClaudeSessionCounts(sessions, external: externalWaiting, scheduled: SessionSchedule.count(scheduled))
        }
    }
    /// Sessions to start later, and prompts queued for when a turn ends
    /// (#512), as the schedule last saved them. Main thread.
    @Published private(set) var scheduled: [SessionSchedule.ScheduledStart] = []
    @Published private(set) var queuedPrompts: [SessionSchedule.QueuedPrompt] = []
    /// Closes Start at…'s picker while New session shows it, so Escape
    /// closes the picker before the page (#512). Main thread.
    var closeLaterPicker: (() -> Void)?
    /// The session whose page is open.
    @Published var focusedID: String?
    /// What the person is writing to each session, kept while the island closes.
    @Published var drafts: [String: String] = [:]
    /// Images added to each draft, as files Claude Code reads.
    @Published private(set) var attachments: [String: [URL]] = [:]
    /// Names the person gave sessions in the island, by session. Kept in the
    /// app's own preferences, never in Claude Code's files.
    @Published private(set) var names: [String: String] =
        UserDefaults.standard.dictionary(forKey: DefaultsKey.notchSessionsNames) as? [String: String] ?? [:]
    /// Costumes the person dressed sessions' Clawds in, by session, as
    /// `ClawdCostume.code`; a session missing here wears its own lot.
    @Published private(set) var costumes: [String: String] =
        (UserDefaults.standard.dictionary(forKey: DefaultsKey.notchSessionsCostumes) ?? [:]).compactMapValues { $0 as? String }
    /// The session whose Clawd is being dressed. Its page stays focused
    /// under the wardrobe, so an enlarged island keeps its size.
    @Published private(set) var dressingID: String?
    /// When each ask a session holds was first published, keyed by
    /// session and request: each settles on its own (#269). Main thread.
    private var shownRequests: [String: Date] = [:]
    /// What each ask looks like it does, for Allow all (#269). Queue.
    private let risks = PermissionRiskCache()
    /// Codex sessions whose requests Always allows until their turn ends.
    @Published private(set) var autoAllowed: Set<String> = []
    let events = PassthroughSubject<ClaudeSessionEvent, Never>()
    /// Whether Claude Code's settings hold this app's hooks, in every account
    /// shown; nil until checked.
    @Published private(set) var hooksInstalled: Bool?
    @Published private(set) var hookFailure: String?
    /// The Claude Code accounts on this Mac, hidden ones too (issue #216).
    @Published private(set) var accounts: [ClaudeAccount] = []
    /// Whether each account's settings hold this app's hooks, by account id.
    @Published private(set) var accountHooks: [String: ClaudeAccountHooks] = [:]
    /// The account each session runs under, by session id, only while
    /// sessions of more than one account are listed.
    @Published private(set) var accountLabels: [String: String] = [:]
    /// The editors on this Mac and whether each has the extension replies
    /// are typed through; nil until checked.
    @Published private(set) var bridges: [ClaudeBridgeStatus]?
    /// Why the last install into an editor failed, by its bundle identifier.
    @Published private(set) var bridgeFailures: [String: String] = [:]
    /// The JetBrains IDEs on this Mac and the bridge plugin in each (#329); nil until checked.
    @Published private(set) var jetbrains: [ClaudeJetBrainsStatus]?
    /// What the last change in an IDE needs or why it failed, by the IDE's id.
    @Published private(set) var jetbrainsNotes: [String: ClaudeJetBrainsNote] = [:]
    /// Whether the island hears Codex, for its row in Settings.
    @Published private(set) var codexStatus: CodexStatus?
    /// Whether Gemini CLI, Copilot CLI, OpenCode and Cursor hold the island's
    /// hooks or plugin, and whether each seems installed; nil until checked.
    @Published private(set) var agentHooks: [ClaudeSessionProvider: (state: AgentHookInstaller.State, present: Bool)]?
    /// The agents on this Mac the island puts nothing into (Codex, Cline, Goose, Aider), for the first run (#614).
    @Published private(set) var hooklessAgents: Set<ClaudeSessionProvider>?
    /// The agents here that keeping hooks in step leaves without them, as the person asked (#614).
    @Published private(set) var agentsLeftAlone: Set<ClaudeSessionProvider> = []
    private var checkingAgentHooks = false
    private var checkAgentHooksAgain = false
    /// Whether Hermes was told to run the island's hooks (#244); nil until
    /// they are installed.
    @Published private(set) var hermesApproval: AgentHermes.Approval?
    /// Why the last install into an agent failed.
    @Published private(set) var agentHookFailures: [ClaudeSessionProvider: String] = [:]
    /// Every config file the island writes hooks into, for the Hooks page
    /// (#236); nil until checked.
    @Published private(set) var hookTargets: [HookTarget]?
    /// Why the last Reinstall or Remove of a row failed, by row id.
    @Published private(set) var hookTargetFailures: [String: String] = [:]
    /// Rows being changed right now.
    @Published private(set) var hookTargetsBusy: Set<String> = []
    /// Watches the folders of the hook files, so hooks lost while the app
    /// runs are seen (and put back) at once.
    private var hookWatcher: AgentLogWatcher?
    private var watchedHookFiles: Set<String> = []
    private var hookCheckDue = false
    /// How often each row was put back this run; a file something keeps
    /// emptying is left alone after a few. Actions queue.
    private var repairedThisRun: [String: Int] = [:]
    /// Claude Code is installed, so the island can start sessions in a terminal.
    @Published private(set) var canStartSessions = false
    /// Its Agent View is on, so it can run them in the background too.
    @Published private(set) var backgroundAvailable = false
    /// Codex is installed, so New session can start it too.
    @Published private(set) var canStartCodex = false
    /// Gemini CLI, Copilot CLI, OpenCode and `cursor-agent` found on this Mac,
    /// which New session can start in a terminal.
    @Published private(set) var startableAgents: Set<ClaudeSessionProvider> = []
    /// How each remote host stands, by alias (docs/remote-hosts.md).
    @Published private(set) var remoteStates: [String: RemoteHostState] = [:]
    /// Hosts being set up or cleaned up right now.
    @Published private(set) var remoteBusy: Set<String> = []
    @Published private(set) var remoteFailures: [String: String] = [:]
    /// The agents shown when the settings were last read. Main thread.
    private var lastShownAgents: Set<ClaudeSessionProvider>?
    /// The agents' hook states as last logged. Main thread.
    private var agentHookSummary: String?
    /// The page that starts a new session is open.
    @Published var composingSession = false {
        didSet { if !composingSession, newStart != nil { newStart = nil } }
    }
    /// What New session begins with when a screenshot started it (#659).
    struct NewStart {
        let pictures: [URL]
        let thumbs: [NSImage]
        let words: String
    }
    @Published private(set) var newStart: NewStart?
    /// Hidden sessions (#310) show in the list for now.
    @Published var showHidden = false

    /// The sessions the list shows: hidden ones only while asked for (#310).
    var listedSessions: [ClaudeSession] { showHidden ? sessions : sessions.filter { !$0.isHidden } }
    /// How the person answered the sample request onboarding showed, once
    /// they have (#168); nil while it waits or none was shown.
    @Published private(set) var sampleAnswer: ClaudeHookMessage.Decision?

    enum CodexStatus: Equatable {
        case connected
        /// Codex's folder is there but no app-server runs.
        case notRunning
        case notFound
    }

    /// While a session works or waits, its files are read this often;
    /// otherwise the registry alone is checked a little less often.
    private static let activeTick: TimeInterval = 1
    private static let quietTick: TimeInterval = 3
    /// Subagents and task lists are looked for less often than transcripts.
    private static let sideFilesEvery = 3

    let queue = DispatchQueue(label: "com.openbar.claude-sessions", qos: .utility, autoreleaseFrequency: .workItem)
    /// AppleScript and window lookups block until the other app answers.
    private let actions = DispatchQueue(label: "com.openbar.claude-actions", qos: .userInitiated)
    /// A model switch from the phone, which waits on Claude Code for seconds (#497).
    private let switches = DispatchQueue(label: "com.openbar.claude-model-switch", qos: .userInitiated)
    private let hookQueue = DispatchQueue(label: "com.openbar.claude-hooks", qos: .userInitiated)
    private let home = FileManager.default.homeDirectoryForCurrentUser

    // Main thread.
    private(set) var running = false
    private var permissionWatch: AnyCancellable?

    // Queue.
    private let engine = ClaudeSessionEngine()
    private var timer: DispatchSourceTimer?
    private var interval: TimeInterval = 0
    private var ticks = 0
    private var transcripts: [String: String] = [:]
    private var readers: [String: (cursor: AgentLogCursor, reader: ClaudeTranscriptReader)] = [:]
    private var subagentMeta: Set<String> = []
    private var taskStamps: [String: Date] = [:]
    /// Each lead's team config file as last read: nil once it is gone (#311).
    private var teamStamps: [String: Date?] = [:]
    /// Hook sessions that are teammates in panes of their own, by their process (#311).
    private var paneLinks: [String: ClaudePaneLink] = [:]
    /// Hook sessions looked at this tick that are not, until the next tick.
    private var notPanes: Set<String> = []
    private var hosts: [Int32: ClaudeSessionHost] = [:]
    private var published: [ClaudeSession] = []
    private var lastRecords: [Int32: ClaudeSessionRecord] = [:]
    private let agentColors = ClaudeAgentColors()
    private var server: ClaudeHookServer?
    /// The sessions as they came, before Always hid the waits it answers.
    private var latest: [ClaudeSession] = []
    /// Sessions whose turn the person stopped from the island, and when (#309). Queue.
    private var stopped: [String: Date] = [:]
    private var inspection = PermissionInspectionGate()
    /// The sample request onboarding shows, which no agent asked, and what
    /// it has to tell the island next. Queue.
    private var sample: ClaudeSession?
    private var sampleEvents: [ClaudeSessionEvent] = []
    private var sampleRound = 0
    /// Codex sessions given Always, and the answers it has on their way.
    private var autoAllow = NotchSessionAutoAllow()
    private var autoAllowWork: [String: DispatchWorkItem] = [:]
    /// Sessions the person muted or hid one by one, and the folder rules
    /// Settings holds (#310). Queue.
    private var quietMarks = SessionQuiet.Marks()
    /// Continue after the limit resets (#511). Queue.
    private var resumer = SessionLimitResume()
    /// Starts for later and queued prompts (#512), read from their file at
    /// first use. Queue.
    private lazy var later = SessionSchedule(data: Self.scheduleURL.flatMap { try? Data(contentsOf: $0) })
    /// The schedule's revision last saved and shown; -1 before the first. Queue.
    private var shownScheduleRevision = -1
    private var quietRules: [SessionQuiet.Rule] = []
    /// Asks approval rules answer after they were published, by request (#513).
    private var ruled: [String: ApprovalRules.RuledAsk] = [:]
    /// Denials already brought up as a notice, by request. Main thread.
    private var noticedDenials: Set<String> = []
    private var publishedAutoAllow: Set<String> = []
    /// Codex's sessions, from the app-server its terminal UIs share. They join
    /// the same list as Claude Code's (docs/codex-sessions.md).
    private var codex: CodexSessionClient?

    /// This Mac's Codex and every host's. Queue.
    private var codexClients: [CodexSessionClient] {
        (codex.map { [$0] } ?? []) + remoteCodex.keys.sorted().compactMap { remoteCodex[$0] }
    }

    /// The Codex client a session's thread belongs to. Queue.
    private func codexOwner(_ id: String) -> CodexSessionClient? {
        codexClients.first { $0.owns(id) }
    }
    /// Codex's terminal UIs by working folder, refreshed each tick, so Open
    /// and the host of a Codex session find its terminal.
    private var codexTerminals: [(pid: Int32, cwd: String)] = []
    /// Orca's Codex chats, whose threads Codex's server doesn't list (#630).
    private var codexChats: [CodexOrcaChat] = []
    /// OpenClaw's terminal UIs, looked for every few ticks while its gateway reports (#316).
    private var openclawTerminals: [Int32] = []
    /// Gemini CLI's, Copilot CLI's, OpenCode's and Cursor's sessions, from
    /// their hooks and plugin. Queue.
    private let hookAgents = AgentHookSessions()
    /// Cowork's sessions in the Claude app, read from its files while their
    /// switch is on (#246). Queue.
    private let cowork = ClaudeCoworkSessions()
    private var coworkRows: (sessions: [ClaudeSession], events: [ClaudeSessionEvent]) = ([], [])
    /// The Claude app's switches: its Code tab's sessions shown, Cowork's read. Queue.
    private var desktopShown = true
    private var coworkRead = false
    private let branches = AgentGitBranch()
    /// OpenCode permission requests whose plugin waits for the island's
    /// answer, and ZCode's whose hook does.
    private var agentPending: [String: (connection: ClaudeHookServer.Connection, session: String, since: Date)] = [:]
    /// The input of each ZCode question waiting, handed back with the answers.
    private var agentInputs: [String: [String: Any]] = [:]
    /// The rules each Qoder request waiting suggests, which Always adds (#318).
    private var agentSuggestions: [String: Any] = [:]
    /// Where each Hermes session runs: its hooks name only its gateway (#244).
    private let hermesPlaces = AgentHermesPlaces()
    /// Which of Qwen Code's events end or carry on its turns (#239). Queue.
    private var qwenTurns = AgentQwen.Turns()
    /// Each CodeBuddy session's transcript, as its hooks name it (#319). Queue.
    private var codebuddyTranscripts: [String: String] = [:]
    /// The question or plan review each MiniMax session waits on, by
    /// MiniMax's id, and the data folder its hooks came from (#320). Queue.
    private var minimaxWaits: [String: (request: String, folder: URL)] = [:]
    /// Each Gemini CLI or Copilot CLI dialog the island shows a card for,
    /// with the log that tells when it was answered in the agent (#417). Queue.
    private var terminalAsks: [String: (request: String, log: URL, since: Date, copilot: String?)] = [:]
    /// The Gemini CLI release each agent process runs, once read (#417). Queue.
    private var geminiVersions: [Int32: String?] = [:]
    /// Gemini CLI and Copilot CLI requests whose keys are being pressed, so
    /// a second click can't press them again (#417). Queue.
    private var pressing: Set<String> = []
    /// Cline's sessions, read from its own store (#241). Queue.
    private let clineWatcher = AgentClineWatcher()
    /// When Cline's store last changed, so it is read again only then.
    private var clineStamp: [Date] = []
    /// The CLI that shows each session Cline's hub runs, as the hub last said.
    private var clineShown: [String: Int32] = [:]
    private var clineAsking = false
    /// Cline's events since the last publish, with each session's state
    /// before them, for the diagnostics journal.
    private var clineHeard: [(event: AgentHookEvent, before: ClaudeSessionPhase?)] = []
    /// Goose's sessions, read from its own store (#313). Queue.
    private let gooseWatcher = AgentGooseWatcher()
    /// When Goose's store last changed, so it is read again only then.
    private var gooseStamp: [Date] = []
    /// Aider's sessions, read from its processes, terminals and chat
    /// histories (#314). Queue.
    private let aiderWatcher = AgentAiderWatcher()
    /// Each OpenCode's plugin listening for replies, by its process.
    private var listeners: [Int32: ClaudeHookServer.Connection] = [:]
    /// The Mistral Vibe sessions a New session runs through the island's
    /// app-server proxy, by the proxy's process. Those approvals and questions
    /// are answered here; Vibe's hooks only hear of them, so theirs are dropped. Queue.
    private var proxied: [String: pid_t] = [:]
    /// The agents whose sessions the list shows. Queue.
    private var shownAgents = Set(ClaudeSessionProvider.allCases)
    /// What Agent View last listed, by config folder's order. Queue.
    private var backgroundJobs: [ClaudeBackgroundJob] = []
    private var backgroundEndings: [String: Date] = [:]
    private var backgroundBranches: [String: String] = [:]
    private var listingJobs = false
    private var jobsListed: Date?
    /// `claude` runs take a moment and must not hold up the reading.
    private let commands = DispatchQueue(label: "com.openbar.claude-commands", qos: .utility)
    /// Reads for New session's worktree setup, which a start needn't wait for.
    private let setupLooks = DispatchQueue(label: "com.openbar.worktree-setup", qos: .userInitiated)
    /// What stops each setup command running now, by its start's id (#639). Queue.
    private var setups: [String: WorktreeSetup.Stop] = [:]
    /// How often Agent View is asked: more often while it has sessions.
    private static let jobsEvery: TimeInterval = 10
    private static let jobsEveryQuietly: TimeInterval = 60
    /// The SSH connections to remote hosts, by alias, and what each last
    /// saw there. Queue.
    private var remoteLinks: [String: RemoteHostLink] = [:]
    private var remoteSnapshots: [String: RemoteSnapshot] = [:]
    /// Each host's Codex, through the socket its connection forwards. Queue.
    private var remoteCodex: [String: CodexSessionClient] = [:]
    /// Remote transcripts being read, by alias and path on the host.
    private var remoteTails: [String: (tail: RemoteTranscriptTail, reader: ClaudeTranscriptReader)] = [:]
    /// Permission requests whose hook waits for the island's answer.
    private var pending: [String: (connection: ClaudeHookServer.Connection, session: String, suggestions: Any?,
                                   question: [String: Any]?, approved: [String: Any]?, planModes: [ClaudePlanMode],
                                   since: Date)] = [:]
    /// Claude Code gives up on a hook after its timeout; the island lets go first.
    private static let permissionDeadline: TimeInterval = TimeInterval(ClaudeHookInstaller.permissionTimeout - 10)

    static var bundleID: String { Bundle.main.bundleIdentifier ?? "com.openbar.app" }

    /// Where the hooks write. The app's own folder, unless its path is too
    /// long for a socket.
    static func socketPath(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        let preferred = PrivateFileStore.containerURL?.appending(path: "claude-hooks.sock").path
        if let preferred, ClaudeHookServer.fits(preferred) { return preferred }
        return home.appending(path: ".openbar/\(bundleID).sock").path
    }

    func syncWithPreferences() {
        SessionAutoMode.shared.settings = SessionAutoMode.Settings(defaults: .standard)
        ApprovalRules.shared.rules = ApprovalRules.rules(defaults: .standard)
        let rules = SessionQuiet.rules()
        queue.async { [self] in
            guard quietRules != rules else { return }
            quietRules = rules
            guard running else { return }
            publish(now: Date())
            handBackHidden()
        }
        let policy = NotchClaudeSessionsSupport.policy()
        let agents = NotchClaudeSessionsSupport.shownAgents()
        let desktop = NotchClaudeSessionsSupport.showsClaudeDesktop()
        let coworkOn = NotchClaudeSessionsSupport.readsCowork()
        guard NotchClaudeSessionsSupport.isEnabled() else { stop(); return }
        queue.async { [self] in
            if shownAgents != agents || desktopShown != desktop || coworkRead != coworkOn {
                shownAgents = agents
                desktopShown = desktop
                coworkRead = coworkOn
                if !coworkOn || !desktop { coworkRows = ([], []); _ = cowork.scan([], now: Date(), previews: false, running: false) }
                publish(now: Date())
            }
            if engine.policy != policy {
                engine.policy = policy
                // Reading again with previews on fills in what was skipped.
                if policy.previews {
                    readers = [:]; subagentMeta = []; taskStamps = [:]
                    remoteTails = [:]
                    remoteLinks.values.forEach { $0.rereadTranscripts() }
                } else {
                    ClaudeChatImage.forget()
                    hookAgents.purgeContent()
                    clineWatcher.forgetContent()
                    gooseWatcher.forgetContent()
                    cowork.purgeContent()
                }
                for key in readers.keys { readers[key]?.reader.policy = policy }
                for key in remoteTails.keys { remoteTails[key]?.reader.policy = policy }
                // What was cleared leaves the island now, not at the next read.
                publish(now: Date())
            }
        }
        // A switch turned on or off puts its agent's hooks in or takes them out.
        if running, agents != lastShownAgents { syncAgentHooks() }
        let remote = RemoteHostPrefs.active()
        let containers = ContainerPrefs.active()
        if running { queue.async { [self] in syncRemote(remote); syncContainers(containers) } }
        lastShownAgents = agents
        guard !running else { return }
        running = true
        // Agents defined inside folders macOS guards are read only with Full
        // Disk Access, which spares the person a prompt out of nowhere.
        permissionWatch = Permissions.shared.$fullDiskAccess.removeDuplicates().sink { [weak self] granted in
            self?.queue.async { self?.agentColors.readsProtected = granted }
        }
        let socket = Self.socketPath(home: home)
        queue.async { [self] in
            startServer(at: socket)
            let client = CodexSessionClient()
            codex = client
            client.start { [weak self] in self?.queue.async { self?.publish(now: Date()) } }
            schedule(Self.activeTick)
            refresh()
            syncRemote(remote)
            syncContainers(containers)
        }
        let home = home
        actions.async {
            ClaudeImageAttachments.sweep()
            // An extension the person once added is kept current by the app,
            // so a newer one never waits on a click in Settings.
            for ide in ClaudeBridgeInstaller.editors()
            where ClaudeBridgeInstaller.isInstalled(ide, home: home) && ClaudeBridgeInstaller.isOutdated(ide, home: home) {
                _ = ClaudeBridgeInstaller.install(ide, home: home)
            }
            // The JetBrains plugin too; each IDE loads the new one when it restarts (#329).
            for ide in ClaudeJetBrains.installed(home: home) where ClaudeJetBrains.state(ide, home: home) == .outdated {
                _ = ClaudeJetBrains.install(ide, home: home)
            }
        }
        checkHooks()
        syncAgentHooks()
        // Hooks lost while the app was closed come back now, if the person allows it (#236).
        checkHookTargets(repair: true)
    }

    func stop() {
        guard running else { return }
        running = false
        focusedID = nil
        dressingID = nil
        permissionWatch = nil
        hookWatcher?.stop()
        hookWatcher = nil
        watchedHookFiles = []
        sessions = []
        accountLabels = [:]
        remoteStates = [:]
        counts = ClaudeSessionCounts()
        autoAllowed = []
        composingSession = false
        // Questions from scripts go back unanswered, as no island listens now (#410).
        IslandNoticeService.shared.stop()
        queue.async { [self] in
            backgroundJobs = []
            backgroundEndings = [:]
            backgroundBranches = [:]
            jobsListed = nil
            timer?.cancel()
            timer = nil
            interval = 0
            // Always holds for one run of the section, like the turn it covers.
            latest = []
            autoAllow = NotchSessionAutoAllow()
            autoAllowWork.values.forEach { $0.cancel() }
            autoAllowWork = [:]
            publishedAutoAllow = []
            SessionAutoMode.log.clear()
            PhoneAnswerLog.shared.clear()
            readers = [:]
            transcripts = [:]
            subagentMeta = []
            taskStamps = [:]
            hosts = [:]
            published = []
            // Hooks waiting for an answer go back to the terminal's prompt.
            pending.values.forEach { $0.connection.finish() }
            pending = [:]
            agentPending.values.forEach { $0.connection.finish() }
            agentPending = [:]
            agentInputs = [:]
            agentSuggestions = [:]
            listeners.values.forEach { $0.finish() }
            listeners = [:]
            hookAgents.prune(now: Date()) { _ in false }
            syncRemote([])
            syncContainers([])
            server?.stop()
            server = nil
            codex?.stop()
            codex = nil
            codexTerminals = []
            codexChats = []
            agentColors.reset()
            engine.ingest(records: [], now: Date.distantFuture)
        }
    }

    // MARK: Actions

    /// Adds the pasteboard's images to a session's draft; false when it holds
    /// none, so the paste goes to the text instead.
    @discardableResult
    func attachImages(from pasteboard: NSPasteboard, to id: String) -> Bool {
        guard ClaudeImageAttachments.holdsImages(pasteboard), !isRemote(id) else { return false }
        attach(ClaudeImageAttachments.images(from: pasteboard), to: id)
        return true
    }

    func attach(_ images: [URL], to id: String) {
        guard !images.isEmpty, !isRemote(id) else { return }
        var list = attachments[id] ?? []
        for image in images where !list.contains(image) { list.append(image) }
        attachments[id] = Array(list.prefix(ClaudeImageAttachments.limit))
    }

    /// A picture in the draft, drawn on, in the place it had (#659).
    func replace(_ image: URL, with marked: URL, in id: String) {
        guard let at = attachments[id]?.firstIndex(of: image) else { return attach([marked], to: id) }
        attachments[id]?[at] = marked
    }

    /// The session whose reply field takes the keyboard next: a picture was just put there (#659).
    @Published var replyFocus: String?
    func focusReply(_ id: String) { replyFocus = id }

    /// Opens New session on its last step with a screenshot's pictures and words (#659).
    func composeNew(pictures: [URL], thumbs: [NSImage], words: String) {
        focus(nil)
        newStart = NewStart(pictures: pictures, thumbs: thumbs, words: words)
        composingSession = true
    }

    /// A host's session takes text only: it can't open this Mac's files.
    private func isRemote(_ id: String) -> Bool {
        sessions.first { $0.id == id }?.host.remoteAlias != nil
    }

    func detach(_ image: URL, from id: String) {
        attachments[id]?.removeAll { $0 == image }
        if attachments[id]?.isEmpty == true { attachments[id] = nil }
    }

    /// What the island calls a session.
    func displayName(_ session: ClaudeSession) -> String {
        NotchClaudeSessionsSupport.name(session, custom: names[session.id])
    }

    /// Mutes or hides one session, or with nil lets it be heard again (#310).
    func setQuiet(_ id: String, _ mode: SessionQuiet.Mode?) {
        queue.async { [self] in
            quietMarks.set(id, mode)
            publish(now: Date())
            handBackHidden()
        }
    }

    /// Lets go the asks the island still holds for sessions just hidden, one
    /// by one or by folder, so none sits out of sight: each agent's own
    /// prompt asks (#310). Queue.
    private func handBackHidden() {
        let hidden = Set(published.filter(\.isHidden).map(\.id))
        guard !hidden.isEmpty else { return }
        let held = pending.filter { hidden.contains($0.value.session) }.map(\.key)
        let agentHeld = agentPending.filter { hidden.contains($0.value.session) }.map(\.key)
        guard !held.isEmpty || !agentHeld.isEmpty else { return }
        for key in held { pending.removeValue(forKey: key)?.connection.finish() }
        for key in agentHeld {
            agentPending.removeValue(forKey: key)?.connection.finish()
            agentInputs[key] = nil
            agentSuggestions[key] = nil
        }
        // The session still waits, now in its terminal's own prompt.
        DiagnosticsLog.info("sessions", "hidden session: \(held.count + agentHeld.count) held ask(s) handed back")
    }

    /// Whether the person hid this session, one by one or by folder, so the
    /// island must not hold its permission (#310). A session not listed yet
    /// goes by its id and, on this Mac, its folder. Queue.
    private func hiddenSession(_ id: String, cwd: String?, remote: Bool) -> Bool {
        if let listed = published.first(where: { $0.id == id }) { return listed.isHidden }
        if quietMarks.mode(of: id) == .hide { return true }
        guard !remote, let cwd = cwd ?? engine.record(id)?.cwd else { return false }
        return SessionQuiet.folderMode(quietRules, cwd: cwd, remote: nil) == .hide
    }

    /// Names a session, or with an empty name goes back to its own.
    func rename(_ id: String, to name: String) {
        names = NotchClaudeSessionsSupport.renamed(names, id: id, to: name, live: Set(sessions.map(\.id)))
        UserDefaults.standard.set(names, forKey: DefaultsKey.notchSessionsNames)
    }

    /// The ask the open page shows, when the queue opened it on one that
    /// waits behind another (#269); nil shows the session's first.
    @Published private(set) var focusedRequest: String?

    /// The session whose page is open, as the page shows it.
    var focusedSession: ClaudeSession? {
        focusedID.flatMap { id in sessions.first { $0.id == id } }?.showing(focusedRequest)
    }

    func focus(_ id: String?, request: String? = nil) {
        focusedID = id
        focusedRequest = id == nil ? nil : request
        dressingID = nil
        if let id { acknowledge(id) }
        SessionRunning.focus(id)
        // An open Codex page keeps its thread joined, so its replies and
        // approvals reach the island while it is shown.
        queue.async { [self] in codexClients.forEach { $0.focus(id.map { [$0] } ?? []) } }
    }

    /// What a subagent's Clawd wears: its own lot, in the color its
    /// definition gives it.
    func costume(for agent: ClaudeSubagent, in session: ClaudeSession) -> ClawdCostume {
        ClawdCostume.own(NotchClaudeSessionsSupport.costumeKey(agent, in: session), agentColor: agent.color)
    }

    /// Dresses a session's Clawd, or with nil gives it its own costume back.
    func setCostume(_ costume: ClawdCostume?, for id: String) {
        // Compared with the lot of whoever wears it: Clawd's or Codex's robot's.
        let character = sessions.first { $0.id == id }?.provider.character ?? .clawd
        costumes = NotchClaudeSessionsSupport.kept(costumes, id: id,
                                                   value: ClawdCostume.kept(costume, key: id, character: character),
                                                   live: Set(sessions.map(\.id)))
        UserDefaults.standard.set(costumes, forKey: DefaultsKey.notchSessionsCostumes)
    }

    /// Opens the wardrobe of the session whose page is open, or with nil
    /// goes back to the page.
    func dress(_ id: String?) {
        guard id == nil || id == focusedID else { return }
        dressingID = id
    }

    func acknowledge(_ id: String) {
        queue.async { [self] in
            hookAgents.acknowledge(id, now: Date())
            cowork.acknowledge(id, now: Date())
            codexClients.forEach { $0.acknowledge(id, now: Date()) }
            engine.acknowledge(id, now: Date())
            publish(now: Date())
        }
    }


    /// Answers the permission the session waits on, if its hook still waits.
    /// Answers the request the person saw, and only that one: a newer request
    /// for the same session, or one already settled, is left alone.
    /// `batch` is what Allow all showed of the ask; it is listed once the
    /// agent took the allow (#281). `origin` says where the answer came from,
    /// and `completion`, on the main thread, whether the agent took it: the
    /// phone (#214) waits for it to say so in its message.
    func decide(_ id: String, request: String, _ decision: ClaudeHookMessage.Decision, revision: String? = nil, inspectionToken: String? = nil,
                autoAllowTurn: Bool = false, batch: BatchApproval? = nil, origin: DecisionOrigin = .island,
                byRule: Bool = false, completion: ((Bool) -> Void)? = nil) {
        // Says no on its own once nothing holds it any more, whichever way
        // the answer went nowhere.
        let reply = DecisionReply(completion)
        // Deny waits the same moment, so a ⌘N meant for the request before
        // cannot deny this one. An approval rule's answer (#513) was never a
        // click, and its ask was never shown.
        guard byRule || settled(id, request: request) else { return }
        let revision = revision ?? sessions.first(where: { $0.id == id })?.ask(request)
            .flatMap { p in p.content.map { $0.revision(p) } }
        queue.async { [self] in
            if id == ClaudeSessionSample.id {
                answerSample(request: request, decision)
                return reply.answer(true)
            }
            // Called where the agent took the answer, whatever the answer.
            let took = { (asked: ClaudePermission?) in
                if let batch, case .allow = decision { BatchApprovalLog.shared.record(batch) }
                if origin == .phone { self.phoneAnswered(id, request: request, decision, tool: asked) }
                reply.answer(true)
            }
            // Codex takes its answer through its own server; the first answer wins there.
            if let codex = codexOwner(id) {
                if codex.answer(id, requestID: request, answer: CodexAnswer(decision), revision: revision,
                                inspectionToken: inspectionToken, origin: origin) {
                    took(nil)
                    codex.acknowledge(id, now: Date())
                    if autoAllowTurn, case .allow = decision {
                        _ = autoAllow.set(id, on: true, session: latest.first { $0.id == id }, now: Date())
                    }
                }
                publish(now: Date())
                return
            }
            // Any ask the session holds, not only the first: the queue
            // answers them in any order (#269).
            let current = hookAgents.owns(id) ? hookAgents.entry(id)?.permission : engine.permission(request, of: id)
            guard let current, current.requestID == request else { return }
            let landed = { took(current) }
            switch decision {
            case .deny, .answer: break
            default:
                guard byRule || inspection.allows(id, current, revision: revision, token: inspectionToken, origin: origin) else { return }
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .aider {
                // Aider's question takes its letter and Return in its terminal,
                // once its screen, read again just before, still shows it: one
                // answered there meanwhile, or another, is never answered blind (#314).
                guard let shown = latest.first(where: { $0.id == id }), ClaudeTyping.takesKeys(shown.host),
                      AgentAider.readsScreen(shown.host), let keys = AgentAider.keys(decision, current),
                      let asked = aiderWatcher.asked(entry.sessionID), asked.id == request else { return }
                let session = entry.sessionID
                actions.async { [self] in
                    let lines = AgentAider.screen(shown.host, pid: shown.pid, ask: true)
                    guard let onScreen = lines.flatMap(AgentAider.question(onScreen:)),
                          AgentAider.same(onScreen, asked.question) else {
                        DiagnosticsLog.info("sessions", "aider: the question on screen isn't the card's")
                        queue.async { [self] in
                            aiderWatcher.lookAgain(session)
                            readAider(now: Date())
                            publish(now: Date())
                        }
                        return
                    }
                    guard ClaudeTerminalReply.press(keys, to: shown) == nil else { return }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        aiderWatcher.lookAgain(session)
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .hermes {
                // Hermes's classic prompt takes Return for the Allow once it
                // has picked, arrows down to Deny and a question's number;
                // anywhere else (its Ink UI, its app, a terminal that takes no
                // keys) the answer goes through Hermes's gateway (#244).
                let shown = latest.first(where: { $0.id == id })
                if AgentHookSessions.hermesTakesKeys(entry.client), let shown, ClaudeTyping.takesKeys(shown.host),
                   let keys = AgentHookKeys.hermes(decision, current) {
                    actions.async { [self] in
                        guard ClaudeTerminalReply.press(keys, to: shown) == nil else { return }
                        queue.async { [self] in
                            hookAgents.resolve(id, request: request)
                            landed()
                            hookAgents.acknowledge(id, now: Date())
                            publish(now: Date())
                        }
                    }
                    return
                }
                guard let answer = AgentHermesGateway.answer(decision, current) else { return }
                let home = home, session = entry.sessionID
                actions.async { [self] in
                    let shell = ClaudeCLI.shell(home: home)
                    guard let hermes = AgentCLI.locate(.hermes, path: shell.environment["PATH"], home: home),
                          AgentHermesGateway.send(answer, session: session, hermes: hermes, environment: shell.environment)
                    else {
                        DiagnosticsLog.info("sessions", "hermes: the gateway took no answer")
                        return
                    }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .qwen, AgentQwen.answeredByKeys(current) {
                // Qwen Code's own dialog takes a question's or a plan's answer,
                // as keys where its terminal takes them (#239).
                guard let session = latest.first(where: { $0.id == id }), ClaudeTyping.takesKeys(session.host),
                      let keys = AgentQwen.keys(decision, current, oneBurst: AgentQwen.oneBurst(session.host)) else { return }
                actions.async { [self] in
                    guard ClaudeTerminalReply.press(keys, to: session) == nil else { return }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .codebuddy, AgentCodeBuddy.answeredByKeys(current) {
                // CodeBuddy Code's own dialog: a question's or a plan's, or a
                // tool's the island let go, answered by keys where its
                // terminal takes them (#319).
                guard let session = latest.first(where: { $0.id == id }), ClaudeTyping.takesKeys(session.host),
                      let keys = AgentCodeBuddy.keys(decision, current, oneBurst: AgentQwen.oneBurst(session.host)) else { return }
                let entrySession = entry.sessionID, pid = entry.pid, cwd = entry.cwd
                actions.async { [self] in
                    guard ClaudeTerminalReply.press(keys, to: session) == nil else { return }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        // A no in its dialog ends the turn, and CodeBuddy runs no hook for that.
                        if case .deny = decision {
                            hookAgents.ingest(AgentHookEvent(provider: .codebuddy, sessionID: entrySession, pid: pid, cwd: cwd,
                                                             date: Date(), kind: .stopped(lastText: nil, failed: false)), now: Date())
                        }
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .minimax, AgentMiniMax.answeredByKeys(current) {
                // MiniMax's own dialog: a question's or a plan's, or a tool's
                // the island let go, answered by keys where its terminal takes them (#320).
                guard let session = latest.first(where: { $0.id == id }), ClaudeTyping.takesKeys(session.host),
                      let keys = AgentMiniMax.keys(decision, current, oneBurst: AgentQwen.oneBurst(session.host)) else { return }
                let entrySession = entry.sessionID, pid = entry.pid, cwd = entry.cwd
                let dialog = AgentMiniMax.waitsAfterStop(current)
                actions.async { [self] in
                    guard ClaudeTerminalReply.press(keys, to: session) == nil else { return }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        // A question or plan closed unanswered runs no hook: its turn ended with the `Stop` before.
                        if case .deny = decision, dialog {
                            minimaxWaits[id] = nil
                            hookAgents.ingest(AgentHookEvent(provider: .minimax, sessionID: entrySession, pid: pid, cwd: cwd,
                                                             date: Date(), kind: .stopped(lastText: nil, failed: false)), now: Date())
                        }
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .kiro, current.inAgentDialog {
                // Kiro CLI's own dialog, once the island let its hook go:
                // Return allows, Down and Return deny (#238).
                guard let session = latest.first(where: { $0.id == id }), ClaudeTyping.takesKeys(session.host),
                      let keys = AgentKiro.keys(decision) else { return }
                actions.async { [self] in
                    guard ClaudeTerminalReply.press(keys, to: session) == nil else { return }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .droid {
                // Droid's prompts take keys: Return for its yes, arrows to its no,
                // numbers for questions and specs; its hooks tell when it moves on (#242).
                guard let session = latest.first(where: { $0.id == id }), ClaudeTyping.takesKeys(session.host),
                      let keys = AgentDroid.keys(decision, current, oneBurst: AgentQwen.oneBurst(session.host)) else { return }
                actions.async { [self] in
                    guard ClaudeTerminalReply.press(keys, to: session) == nil else { return }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .kimi {
                // Kimi Code's server takes the answer for `kimi web` and its
                // app; its terminal UI takes a choice's number; its VS Code
                // extension asks in its own panel. Its hooks tell when it moves on (#240).
                guard entry.client != AgentKimi.vscodeClient else { return }
                let folder = AgentKimi.folder(home: home)
                if let server = AgentKimiServer.server(for: entry.pid, client: entry.client, folder: folder) {
                    let session = entry.sessionID
                    actions.async { [self] in
                        guard let token = AgentKimiServer.token(folder: folder),
                              AgentKimiServer.answer(decision, asked: current, session: session, server: server, token: token) else {
                            DiagnosticsLog.info("sessions", "kimi: the server took no answer")
                            return
                        }
                        queue.async { [self] in
                            hookAgents.resolve(id, request: request)
                            landed()
                            hookAgents.acknowledge(id, now: Date())
                            publish(now: Date())
                        }
                    }
                    return
                }
                guard entry.client != AgentKimi.kapClient, let session = latest.first(where: { $0.id == id }),
                      ClaudeTyping.takesKeys(session.host), let keys = AgentKimi.keys(decision, current) else { return }
                actions.async { [self] in
                    guard ClaudeTerminalReply.press(keys, to: session) == nil else { return }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .cline {
                // Cline's CLI takes keys in its terminal: Return for Approve,
                // `n` for Deny, a question's number. Where they can't be typed,
                // an approval goes through Cline's hub. Its store tells when it
                // moves on; its extension asks only in its own panel (#241).
                // Its store tells when it moved on: a card whose keys didn't take stays.
                guard entry.client != AgentCline.extensionClient else { return }
                let shown = latest.first(where: { $0.id == id })
                if let shown, ClaudeTyping.takesKeys(shown.host),
                   let keys = AgentCline.keys(decision, current, oneBurst: AgentQwen.oneBurst(shown.host)) {
                    actions.async { [self] in
                        guard ClaudeTerminalReply.press(keys, to: shown) == nil else { return }
                        queue.async { [self] in
                                landed()
                                hookAgents.acknowledge(id, now: Date())
                            publish(now: Date())
                        }
                    }
                    return
                }
                guard entry.client == AgentCline.hubClient, !current.asksQuestions,
                      let hub = AgentCline.hub(home: home) else { return }
                let approved: Bool
                switch decision {
                case .allow: approved = true
                case .deny: approved = false
                default: return
                }
                let session = entry.sessionID
                actions.async { [self] in
                    guard AgentClineHub.approve(approved, session: session, call: request, hub: hub) else {
                        DiagnosticsLog.info("sessions", "cline: the hub took no answer")
                        return
                    }
                    queue.async { [self] in
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .goose {
                // Goose's CLI dialog takes Return for Allow, picked first, and
                // arrows down to Always Allow and Deny; its store tells when it
                // moved on, so a card whose keys didn't take stays. Its app
                // and editors ask in their own windows (#313).
                guard entry.client == AgentGoose.cliClient, let shown = latest.first(where: { $0.id == id }),
                      ClaudeTyping.takesKeys(shown.host), let keys = AgentGoose.keys(decision, current) else { return }
                actions.async { [self] in
                    guard ClaudeTerminalReply.press(keys, to: shown) == nil else { return }
                    queue.async { [self] in
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .gemini || entry.provider == .copilot {
                // Gemini CLI's and Copilot CLI's dialogs take a choice's
                // number and Escape; whichever of the island and the terminal
                // answers first wins: the tool running, or the session's
                // log, tells the island it moved on (#417).
                guard entry.answerable, !pressing.contains(request), let keys = AgentTerminalApprovals.keys(decision, current),
                      let session = latest.first(where: { $0.id == id }), ClaudeTyping.takesKeys(session.host) else {
                    DiagnosticsLog.info("sessions", "\(entry.provider.rawValue): its dialog can't take this answer here")
                    return
                }
                // The terminal may have answered meanwhile: its log says so
                // before any key goes to a dialog that is gone.
                if let ask = terminalAsks[id], ask.request == request, entry.provider == .gemini || ask.copilot != nil,
                   AgentTerminalApprovals.settled(entry.provider, lines: AgentTerminalApprovals.tail(ask.log, limit: 64 * 1024),
                                                  since: ask.since, request: ask.copilot) != nil {
                    settleTerminalAsks(now: Date())
                    publish(now: Date())
                    return
                }
                let entrySession = entry.sessionID, pid = entry.pid, cwd = entry.cwd, provider = entry.provider
                let always = decision == .allowAlways
                let subject = current.content?.full ?? current.detail
                pressing.insert(request)
                actions.async { [self] in
                    // Where its screen can be read, the dialog must still be up, with Always where pressed.
                    // A screen the Mac reads is the one shown: one with nothing of the agent on it says no.
                    let shown = AgentAider.readsScreen(session.host)
                        ? AgentAider.screen(session.host, pid: session.pid).map {
                            AgentTerminalApprovals.dialogShows(provider, always: always, lines: $0, subject: subject, folder: cwd) ?? false
                        } : nil
                    guard AgentHookSessions.isAlive(pid), shown != false,
                          ClaudeTerminalReply.press(keys, to: session) == nil else {
                        DiagnosticsLog.info("sessions", "\(provider.rawValue): its dialog took no keys (on screen: \(String(describing: shown)))")
                        queue.async { [self] in pressing.remove(request) }
                        return
                    }
                    queue.async { [self] in
                        pressing.remove(request)
                        // A newer request that came meanwhile keeps its card.
                        guard hookAgents.entry(id)?.permission?.requestID == request else { return }
                        hookAgents.resolve(id, request: request)
                        if terminalAsks[id]?.request == request { terminalAsks[id] = nil }
                        // Escape there ends the turn, and no hook says so.
                        if case .deny = decision {
                            hookAgents.ingest(AgentHookEvent(provider: provider, sessionID: entrySession, pid: pid, cwd: cwd,
                                                             date: Date(), kind: .stopped(lastText: nil, failed: false)), now: Date())
                        }
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id), let entry = hookAgents.entry(id), entry.provider == .grok {
                // Grok's prompt takes Return for the yes it has picked and
                // Ctrl-C for no, its question card a choice's number (#602);
                // its hooks tell when it moves on (#243).
                guard let session = latest.first(where: { $0.id == id }), ClaudeTyping.takesKeys(session.host),
                      let keys = AgentGrok.keys(decision, current, oneBurst: AgentQwen.oneBurst(session.host)) else { return }
                actions.async { [self] in
                    guard ClaudeTerminalReply.press(keys, to: session) == nil else { return }
                    queue.async { [self] in
                        hookAgents.resolve(id, request: request)
                        landed()
                        hookAgents.acknowledge(id, now: Date())
                        publish(now: Date())
                    }
                }
                return
            }
            if hookAgents.owns(id) {
                // OpenCode's plugin and ZCode's, Qwen Code's, Kiro CLI's and
                // CodeBuddy's hooks wait for the answer; the other agents ask in their own terminal.
                let provider = hookAgents.entry(id)?.provider
                let vibe = provider == .vibe, zcode = provider == .zcode || provider == .qoder
                let qwen = provider == .qwen || provider == .kiro || provider == .codebuddy || provider == .minimax || provider == .traecli
                let deepseek = provider == .deepseek || provider == .commandcode || provider == .ohmypi
                let mimo = provider == .mimo || provider == .kilo
                if vibe || zcode || qwen || deepseek || mimo {
                    // A question is answered or skipped, never allowed; answers go only to a question.
                    switch decision {
                    case .allow, .allowAlways, .approvePlan: if current.asksQuestions { return }
                    case .answer: if !current.asksQuestions { return }
                    case .deny: break
                    }
                }
                guard let asked = agentPending[request], asked.session == id,
                      let reply = vibe ? AgentHookMessage.vibeReply(decision, questions: current.questions)
                        : provider == .ohmypi ? AgentOhMyPi.reply(decision, questions: current.questions)
                        : deepseek ? AgentDeepSeek.reply(decision, questions: current.questions)
                        : provider == .kilo ? AgentKilo.reply(decision, questions: current.questions)
                        : mimo ? AgentMiMo.reply(decision, questions: current.questions)
                        : provider == .qoder ? AgentQoder.reply(decision, input: agentInputs[request],
                                                                suggestions: agentSuggestions[request],
                                                                plan: current.tool == AgentQoder.planTool)
                        : zcode ? AgentHookMessage.zcodeReply(decision, input: agentInputs[request])
                        : provider == .kiro ? AgentKiro.reply(decision)
                        : provider == .codebuddy ? AgentCodeBuddy.reply(decision)
                        : provider == .minimax ? AgentMiniMax.reply(decision)
                        : provider == .traecli ? AgentTrae.reply(decision)
                        : qwen ? AgentQwen.reply(decision)
                        : AgentHookMessage.opencodeReply(decision) else { return }
                if case .deny = decision {} else {
                    // ZCode stops the hook once the person answered in it, Qwen Code once it was cancelled.
                    guard !asked.connection.isClosed, !((zcode || qwen) && asked.connection.peerIsGone),
                          Date().timeIntervalSince(asked.since) <= Self.permissionDeadline else { return }
                }
                agentPending[request] = nil
                agentInputs[request] = nil
                agentSuggestions[request] = nil
                asked.connection.finish(reply)
                hookAgents.resolve(id, request: request)
                landed()
                hookAgents.acknowledge(id, now: Date())
                publish(now: Date())
                return
            }
            guard engine.holds(request, for: id), let asked = pending[request] else { return }
            if case .deny = decision {} else {
                guard !asked.connection.peerIsGone, Date().timeIntervalSince(asked.since) <= Self.permissionDeadline else { return }
            }
            // A question is answered or skipped, never allowed as it stands;
            // answers go only to a question, and a mode only to a plan.
            var decision = decision
            switch decision {
            case .allow, .allowAlways:
                guard asked.question == nil else { return }
                // A plain approval of a plan, from a shortcut or the list,
                // picks the mode the card puts first.
                if asked.approved != nil, let first = asked.planModes.first { decision = .approvePlan(first) }
            case .approvePlan(let mode): guard asked.approved != nil, asked.planModes.contains(mode) else { return }
            case .answer: guard asked.question != nil else { return }
            case .deny: break
            }
            pending[request] = nil
            asked.connection.finish(ClaudeHookMessage.reply(decision, suggestions: asked.suggestions, input: asked.question,
                                                                   approved: asked.approved, origin: origin))
            engine.resolvePermission(requestID: request)
            landed()
            engine.acknowledge(id, now: Date())
            publish(now: Date())
        }
    }

    /// Lists a request answered from the phone on its session's page (#214).
    /// On the service's queue.
    private func phoneAnswered(_ id: String, request: String, _ decision: ClaudeHookMessage.Decision, tool: ClaudePermission? = nil) {
        let permission = tool ?? latest.first { $0.id == id }?.ask(request)
        PhoneAnswerLog.shared.add(ClaudePhoneAnswer(permission, request: request, decision: decision, at: Date()), to: id)
    }

    /// Allows every ask of the queue that looks safe and has been on screen
    /// a moment (#269); each goes through `decide` like a click on its row,
    /// so one that changed, or came since, is left for the person.
    /// What each one showed is listed under the click's id once its agent
    /// took the allow (#281).
    func allowAll(_ queue: NotchPermissionQueue) {
        let batch = UUID().uuidString
        let now = Date()
        for row in queue.allowAll where settled(row.session.id, request: row.ask.requestID) {
            var entry = BatchApproval(batch: batch, session: row.session, ask: row.ask, at: now)
            // The name the row showed, the person's own if they renamed it.
            entry.session = displayName(row.session)
            decide(row.session.id, request: row.ask.requestID, .allow, batch: entry)
        }
    }

    func inspectCommand(_ id: String, request: String, revision: String, completion: @escaping (PermissionInspection?) -> Void) {
        queue.async { [self] in
            let result: PermissionInspection?
            if let codex = codexOwner(id) {
                result = codex.inspect(id, request: request, revision: revision)
            } else if let p = hookAgents.owns(id) ? hookAgents.entry(id)?.permission : engine.permission(request, of: id), p.requestID == request {
                result = inspection.open(id, p, revision: revision)
            } else { result = nil }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func closeInspection(_ token: String) {
        queue.async { [self] in
            inspection.close(token)
            codexClients.forEach { $0.closeInspection(token) }
        }
    }

    /// A request is answerable once it has been on screen a moment, so a
    /// click or ⌘Y meant for the one before it cannot answer it.
    func settled(_ id: String, request: String) -> Bool {
        guard let shown = shownRequests[Self.shownKey(id, request)] else { return false }
        return Date().timeIntervalSince(shown) >= NotchClaudeSessionsSupport.settleDelay
    }

    private static func shownKey(_ session: String, _ request: String) -> String { session + "\u{1}" + request
    }

    /// Answers a key's request the way its buttons do (⌘Y, ⌘N, ⌘T), in the
    /// island or in the menu bar's panel. Codex's Always waits the same
    /// moment as the buttons, so a key meant for the request before cannot
    /// turn it on.
    func answerKey(_ decision: ClaudeHookMessage.Decision,
                   target: (id: String, request: String, provider: ClaudeSessionProvider)) {
        if decision == .allowAlways, target.provider == .codex {
            if settled(target.id, request: target.request) { setAutoAllow(target.id) }
        } else {
            decide(target.id, request: target.request, decision)
        }
    }

    /// Always on a Codex session: every request of the turn under way is
    /// allowed as it comes, the one waiting now too, until the turn ends.
    /// With nil it turns over.
    func setAutoAllow(_ id: String, _ on: Bool? = nil) {
        queue.async { [self] in
            guard autoAllow.set(id, on: on, session: latest.first { $0.id == id }, now: Date()) else { return }
            publish(now: Date())
        }
    }

    typealias SendFailure = ClaudeReplyFailure

    /// Types a reply into the session's terminal, as if the person typed it
    /// there. Calls back on the main thread.
    /// Pictures given here (from the phone) go instead of the island's own
    /// attachments, and the island's draft is left as it is.
    /// `hinted`: the person wrote it on the phone, which gets the pictures
    /// the agent names (#497); Claude Code, and Codex in a thread the island
    /// runs with no terminal, are told so out of sight.
    func send(_ text: String, to session: ClaudeSession, images given: [URL]? = nil, hinted: Bool = false,
              completion: @escaping (SendFailure?) -> Void) {
        if session.id == ClaudeSessionSample.id { return completion(nil) }
        let keep = given != nil
        var images = given ?? attachments[session.id] ?? []
        var reply = NotchClaudeSessionsSupport.reply(text) ?? ""
        // A host can't open this Mac's files: said, never left behind.
        let strands = !images.isEmpty && session.host.remoteAlias != nil && session.provider != .codex
        guard !reply.isEmpty || !images.isEmpty, !strands, NotchClaudeSessionsSupport.canReply(session) else {
            let failure: SendFailure = session.phase.isWaiting || session.waitingFor != nil ? .waiting : .unreachable
            DiagnosticsLog.info("sessions", ClaudeReplyFailure.logLine(host: session.host, failure: failure) + " (before typing)")
            return completion(failure)
        }
        if !images.isEmpty, !session.takesPictures {
            // Agents that take only words open the pictures by their paths (#655).
            ClaudeImageAttachments.keepLonger(images)
            reply = AgentCLI.reply(reply, images: images.map(\.path))
            images = []
        }
        if let alias = session.host.remoteAlias, session.provider != .codex {
            // Typed into its tmux pane on the host, through the host's connection.
            let steps = ClaudeTyping.steps(reply)
            queue.async { [self] in
                let asking = engine.permission(of: session.id) != nil || pending.values.contains { $0.session == session.id }
                guard !reply.isEmpty, !asking, let link = remoteLinks[alias] else {
                    return finishSend(asking ? .waiting : .unreachable, session: session, keep: keep, completion: completion)
                }
                link.perform { [self] link in
                    finishSend(link.type(steps, pid: session.pid, session: session.id), session: session, keep: keep, completion: completion)
                }
            }
            return
        }
        if session.provider.reportsThroughPlugin {
            // OpenCode's plugin and Pi's extension send the reply from inside the agent.
            queue.async { [self] in
                let id = hookAgents.entry(session.id)?.sessionID
                let listener = hookAgents.entry(session.id).flatMap { listeners[$0.pid] }
                var sent = false
                if let id, let listener, !listener.isClosed, let prompt = AgentHookMessage.opencodePrompt(session: id, text: reply) {
                    listeners[session.pid] = nil
                    listener.finish(prompt)
                    sent = true
                    hookAgents.acknowledge(session.id, now: Date())
                }
                finishSend(sent ? nil : .unreachable, session: session, keep: keep, completion: completion)
            }
            return
        }
        if session.provider == .kimi {
            // Kimi Code's server takes the reply for `kimi web` and its app,
            // queued after the turn under way; its terminal UI takes it typed (#240).
            queue.async { [self] in
                let entry = hookAgents.entry(session.id)
                let folder = AgentKimi.folder(home: home)
                guard let entry, entry.client != AgentKimi.vscodeClient, !reply.isEmpty else {
                    return finishSend(.unreachable, session: session, keep: keep, completion: completion)
                }
                if let server = AgentKimiServer.server(for: entry.pid, client: entry.client, folder: folder) {
                    let id = entry.sessionID
                    return actions.async { [self] in
                        let sent = AgentKimiServer.token(folder: folder).map {
                            AgentKimiServer.send(reply, session: id, server: server, token: $0)
                        } ?? false
                        if sent { queue.async { [self] in hookAgents.acknowledge(session.id, now: Date()) } }
                        finishSend(sent ? nil : .unreachable, session: session, keep: keep, completion: completion)
                    }
                }
                guard entry.client != AgentKimi.kapClient else { return finishSend(.unreachable, session: session, keep: keep, completion: completion) }
                let bridge = ClaudeTerminalBridge.folder(home: home)
                actions.async { [self] in
                    finishSend(ClaudeTerminalReply.send(reply, to: session, bridge: bridge), session: session, keep: keep, completion: completion)
                }
            }
            return
        }
        if session.provider == .cline {
            // A session Cline's hub runs takes the reply there, queued after
            // the turn under way; the CLI's own shows it as typed (#241).
            queue.async { [self] in
                let entry = hookAgents.entry(session.id)
                guard entry?.client == AgentCline.hubClient, let id = entry?.sessionID, !reply.isEmpty,
                      let hub = AgentCline.hub(home: home) else {
                    let bridge = ClaudeTerminalBridge.folder(home: home)
                    return actions.async { [self] in
                        let failure = reply.isEmpty ? .unreachable : ClaudeTerminalReply.send(reply, to: session, bridge: bridge)
                        finishSend(failure, session: session, keep: keep, completion: completion)
                    }
                }
                actions.async { [self] in
                    let sent = AgentClineHub.send(reply, session: id, hub: hub)
                    finishSend(sent ? nil : .unreachable, session: session, keep: keep, completion: completion)
                }
            }
            return
        }
        if session.heardThroughHooks {
            // Typed into the agent's terminal, as for Claude Code.
            let bridge = ClaudeTerminalBridge.folder(home: home)
            actions.async { [self] in
                let failure = reply.isEmpty ? .unreachable : ClaudeTerminalReply.send(reply, to: session, bridge: bridge)
                finishSend(failure, session: session, keep: keep, completion: completion)
            }
            return
        }
        if session.provider == .codex, case .orcaChat = session.host {
            // A chat of Orca's, whose server only Orca talks to (#630).
            let bridge = ClaudeTerminalBridge.folder(home: home)
            actions.async { [self] in
                finishSend(ClaudeTerminalReply.send(reply, images: images, to: session, bridge: bridge),
                           session: session, keep: keep, completion: completion)
            }
            return
        }
        if session.provider == .codex {
            // Codex takes replies through its server: nothing is typed into
            // the terminal, and images go as the files they are.
            let texts = [hinted ? PhoneHint.text : nil, SessionSentenceRequest.hint(for: reply)].compactMap { $0 }
            let hint = texts.isEmpty ? nil : texts.joined(separator: "\n\n")
            queue.async { [self] in
                let owner = codexOwner(session.id)
                let sent = owner?.reply(session.id, text: reply, images: images, hint: hint) ?? false
                if sent { owner?.acknowledge(session.id, now: Date()) }
                // Refused while it waits on a prompt, one Always answers too;
                // otherwise Codex couldn't be reached.
                let waiting = latest.first { $0.id == session.id }.map { $0.phase.isWaiting || $0.waitingFor != nil } ?? false
                finishSend(sent ? nil : (waiting ? .waiting : .unreachable), session: session, keep: keep, completion: completion)
            }
            return
        }
        let folders = ClaudeSessionRegistryReader.folders(home)
        let bridge = ClaudeTerminalBridge.folder(home: home)
        // Its prompt hook tells Claude Code it came from the phone; not
        // typed, no hook comes for it.
        let noted = hinted && session.provider == .claude
        if noted { PhoneOrigins.shared.note(session: session.id, text: reply) }
        let typed: (SendFailure?) -> Void = { failure in
            if noted, failure != nil { PhoneOrigins.shared.forget(session: session.id, text: reply) }
            completion(failure)
        }
        // A permission the hooks already hold opens a dialog the registry may
        // not show yet; the keys would land in it.
        queue.async { [self] in
            let asking = engine.permission(of: session.id) != nil || pending.values.contains { $0.session == session.id }
            let transcript = transcripts[session.id]
            actions.async { [self] in
                // The session may have opened a dialog since the island last looked.
                let now = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
                let failure: SendFailure?
                if now?.sessionID != session.id { failure = .unreachable }
                else if asking || now?.status == .waiting { failure = .waiting }
                else {
                    // Copies where Claude reads without asking, for a reply that
                    // has to name its images instead of attaching them.
                    let folder = transcript.flatMap { ClaudeImageAttachments.sessionFolder(transcript: $0, session: session.id) }
                    let named = images.isEmpty ? [] : ClaudeImageAttachments.copies(images, in: folder)
                    // A dialog can open while the words go in: looked at again
                    // right before the return, which would answer it (#497).
                    failure = ClaudeTerminalReply.send(reply, images: images, named: named, to: session, bridge: bridge,
                                                       beforeReturn: { [self] in returnRefusal(session, folders: folders) })
                }
                finishSend(failure, session: session, keep: keep, completion: typed)
            }
        }
    }

    /// Why a reply's return mustn't go now, nil when it may: a request the
    /// hooks hold for the session, or its registry saying it waits or that
    /// another session took its terminal. Read fresh, off `queue`, which this
    /// waits on: nothing on `queue` waits on `actions`.
    private func returnRefusal(_ session: ClaudeSession, folders: [URL]) -> SendFailure? {
        let asking = queue.sync { engine.permission(of: session.id) != nil || pending.values.contains { $0.session == session.id } }
        let now = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
        return ClaudeTyping.returnRefusal(asking: asking, registry: now.map { ($0.sessionID, $0.status == .waiting) },
                                          session: session.id)
    }

    // MARK: Stop and Compact (#309)

    /// Interrupts the session's turn with Escape, the way Claude Code's own
    /// key does: the session stays alive and waits for the next prompt.
    /// Calls back on the main thread with nil once Escape went.
    func stop(_ id: String, completion: @escaping (ClaudeSessionStop.Refusal?) -> Void) {
        let done = { (refusal: ClaudeSessionStop.Refusal?) in DispatchQueue.main.async { completion(refusal) } }
        let folders = ClaudeSessionRegistryReader.folders(home)
        queue.async { [self] in
            guard let session = latest.first(where: { $0.id == id }) else { return done(.unreachable) }
            if let refusal = ClaudeSessionStop.refusal(session, asking: asking(id),
                                                       takesEscape: ClaudeSessionStop.stops(session.host)) {
                return done(refusal)
            }
            let restored = engine.unansweredPrompt(of: id)
            // Where its transcript ends now: what Claude Code writes after the stop tells how it took it.
            let transcript = transcripts[id]
            let written = transcript.flatMap { try? FileManager.default.attributesOfItem(atPath: $0)[.size] as? UInt64 }
            actions.async { [self] in
                // A dialog may have opened since the island last looked: Escape would answer it.
                let now = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
                if now?.sessionID != session.id { return done(.unreachable) }
                if now?.status == .waiting { return done(.waiting) }
                // A chat of Orca's has no terminal: Orca stops its turn, and
                // nothing is put back in a prompt (#630).
                let inChat: Bool
                if case .orcaChat(let chat) = session.host {
                    guard ClaudeOrca.stop(chat, pid: session.pid) else { return done(.unreachable) }
                    inChat = true
                } else {
                    guard ClaudeTerminalReply.press([.keys([.escape])], to: session) == nil else { return done(.unreachable) }
                    inChat = false
                }
                // Stopped before the model answered, the prompt goes back to the
                // input: cleared once Claude Code rests, before anything else is
                // typed there (#309).
                if !inChat, let restored, Self.rests(session, folders: folders),
                   !ClaudeSessionStop.interrupted(Self.written(transcript, since: written)) {
                    _ = ClaudeTerminalReply.press([.wait(0.3), .keys(ClaudeSessionStop.clearRestored(restored))], to: session)
                }
                queue.async { [self] in
                    stopped[id] = Date()
                    publish(now: Date())
                    done(nil)
                }
            }
        }
    }

    /// Waits up to 3 s for the registry to show the session at rest after a
    /// stop, its input free. Actions queue.
    private static func rests(_ session: ClaudeSession, folders: [URL]) -> Bool {
        for _ in 0..<20 {
            let now = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
            if let rests = ClaudeSessionStop.rests(found: now != nil, sameSession: now?.sessionID == session.id,
                                                   status: now?.status) {
                return rests
            }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return false
    }

    /// What a transcript gained since it was `since` bytes long, at most 64 KB;
    /// nothing when its length before wasn't known.
    private static func written(_ path: String?, since: UInt64?) -> String {
        guard let path, let since, let file = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? file.close() }
        guard (try? file.seek(toOffset: since)) != nil, let data = try? file.read(upToCount: 64 * 1024) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Ends a command the session left running, and what it started (#440).
    /// Nil when done, else why not.
    func stopRunning(_ id: String, task: String, completion: @escaping (SessionRunning.Refusal?) -> Void) {
        actions.async { [self] in
            let refusal = SessionRunning.stop(session: id, task: task)
            DispatchQueue.main.async { completion(refusal) }
            // The list loses it at once, and again once what lingered is gone.
            queue.async { [self] in publish(now: Date()) }
            queue.asyncAfter(deadline: .now() + 3.3) { [self] in publish(now: Date()) }
        }
    }

    /// Types `/compact`, with the person's note after it, into a Claude
    /// Code session that isn't working: a reply, by the same rules, which
    /// leaves the reply being written alone.
    func compact(_ id: String, note: String, completion: @escaping (ClaudeSessionStop.Refusal?) -> Void) {
        let done = { (refusal: ClaudeSessionStop.Refusal?) in DispatchQueue.main.async { completion(refusal) } }
        let folders = ClaudeSessionRegistryReader.folders(home)
        let bridge = ClaudeTerminalBridge.folder(home: home)
        let command = ClaudeSessionStop.command(note)
        queue.async { [self] in
            guard let session = latest.first(where: { $0.id == id }) else { return done(.unreachable) }
            if let refusal = ClaudeSessionStop.compactRefusal(session, asking: asking(id)) { return done(refusal) }
            actions.async { [self] in
                if session.background == nil {
                    let now = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
                    if now?.sessionID != session.id { return done(.unreachable) }
                    if now?.status == .waiting { return done(.waiting) }
                    if now?.status == .busy { return done(.working) }
                }
                guard ClaudeTerminalReply.send(command, to: session, bridge: bridge) == nil else { return done(.unreachable) }
                DispatchQueue.main.async { self.acknowledge(id) }
                done(nil)
            }
        }
    }

    /// A permission the hooks hold opens a dialog the registry may not show yet. Queue.
    private func asking(_ id: String) -> Bool {
        engine.permission(of: id) != nil || pending.values.contains { $0.session == id }
    }

    /// Each session says whether the island can stop or compact it, and
    /// when the person stopped it. Queue.
    private func withStopAndCompact(_ sessions: [ClaudeSession]) -> [ClaudeSession] {
        stopped = ClaudeSessionStop.stillStopped(stopped, in: sessions)
        return sessions.map { session in
            guard session.provider == .claude else { return session }
            var session = session
            let asking = asking(session.id)
            session.canStop = ClaudeSessionStop.refusal(session, asking: asking,
                                                        takesEscape: ClaudeSessionStop.stops(session.host)) == nil
            session.canCompact = ClaudeSessionStop.compactRefusal(session, asking: asking) == nil
            session.stoppedAt = stopped[session.id]
            return session
        }
    }

    private func finishSend(_ failure: SendFailure?, session: ClaudeSession, keep: Bool = false,
                            completion: @escaping (SendFailure?) -> Void) {
        // Where a reply went and how it ended, never its words: a reply that
        // never arrives leaves a trace to follow.
        DiagnosticsLog.info("sessions", ClaudeReplyFailure.logLine(host: session.host, failure: failure))
        DispatchQueue.main.async {
            // Words left typed in its prompt (#497) leave the reply field too:
            // sent again, they would go in twice.
            if failure == nil || failure?.leftTyped == true, !keep {
                // A reply from the phone leaves what waits in the island's reply field.
                self.drafts[session.id] = nil
                self.attachments[session.id] = nil
            }
            if failure == nil { self.acknowledge(session.id) }
            completion(failure)
        }
    }

    // MARK: Background sessions

    /// Asks Agent View for its sessions, when it is time to or `force`d after
    /// an action. On the queue.
    private func listBackgroundJobs(now: Date, force: Bool = false) {
        guard !listingJobs else { return }
        if !force, let listed = jobsListed,
           now.timeIntervalSince(listed) < (backgroundJobs.isEmpty ? Self.jobsEveryQuietly : Self.jobsEvery) { return }
        listingJobs = true
        jobsListed = now
        let homes = ClaudeSessionRegistryReader.homes(home)
        let home = home
        commands.async { [weak self] in
            let shell = ClaudeCLI.shell()
            var jobs: [ClaudeBackgroundJob] = []
            var listed = false
            let turnedOff = ClaudeBackgroundJobs.isOn(shell.environment[ClaudeCLI.disableVariable])
                || homes.contains { folder in
                    FileManager.default.contents(atPath: folder.appending(path: "settings.json").path)
                        .map(ClaudeBackgroundJobs.settingsDisable) ?? false
                }
            if !turnedOff {
                for folder in homes where FileManager.default.fileExists(atPath: folder.appending(path: "sessions").path) {
                    let path = folder.standardizedFileURL.path
                    guard let output = ClaudeCLI.claude(["agents", "--json", "--all"], configHome: path, in: home.path),
                          output.status == 0, let found = ClaudeBackgroundJobs.decode(output.out, configHome: path) else { continue }
                    listed = true
                    jobs += found
                }
            }
            self?.queue.async { [weak self] in
                guard let self else { return }
                self.listingJobs = false
                guard self.timer != nil else { return }
                self.apply(jobs, available: listed)
                let canStart = shell.executable != nil
                let canCodex = CodexCLI.locate(path: shell.environment["PATH"], home: home) != nil
                let startable = Set(ClaudeSessionProvider.hookAgents.filter {
                    AgentCLI.startsWithPrompt($0) && AgentCLI.locate($0, path: shell.environment["PATH"], home: home) != nil
                })
                DispatchQueue.main.async {
                    if self.canStartSessions != canStart { self.canStartSessions = canStart }
                    if self.canStartCodex != canCodex { self.canStartCodex = canCodex }
                    if self.startableAgents != startable { self.startableAgents = startable }
                    // An agent installed since is picked up as it is found.
                    if self.running { self.syncAgentHooks() }
                    if self.backgroundAvailable != listed { self.backgroundAvailable = listed }
                }
            }
        }
    }

    private func apply(_ jobs: [ClaudeBackgroundJob], available: Bool) {
        let now = Date()
        let alive = Set(backgroundJobs.filter { !$0.ended }.map(\.id))
        backgroundEndings = ClaudeBackgroundJobs.endings(jobs, known: backgroundEndings, alive: alive, now: now)
        backgroundJobs = jobs
        publish(now: now)
    }

    /// The sessions with what Agent View adds: each one's state, and rows for
    /// those whose process has ended.
    private func withBackground(_ sessions: [ClaudeSession], now: Date) -> [ClaudeSession] {
        guard !backgroundJobs.isEmpty || sessions.contains(where: { $0.background != nil }) else { return sessions }
        var listed = sessions
        for index in listed.indices where listed[index].background != nil {
            let id = listed[index].id
            SessionsApart.remember(listed[index])
            guard let job = backgroundJobs.first(where: { $0.sessionID == id }) else { continue }
            listed[index].background?.state = job.state
            if let branch = listed[index].branch { backgroundBranches[id] = branch }
        }
        let live = Set(listed.map(\.id))
        let ended = ClaudeBackgroundJobs.kept(backgroundJobs.filter { !live.contains($0.sessionID) },
                                              endings: backgroundEndings, now: now)
        return listed + ended.map {
            ClaudeBackgroundJobs.session($0, ended: backgroundEndings[$0.id] ?? now, branch: backgroundBranches[$0.sessionID])
        }
    }

    /// What a `claude` command answered, as the failure to show; nil when it worked.
    private func failure(of output: ClaudeCLI.Output?) -> String? {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        guard let output else { return text.commandFailed }
        if output.status == 0 { return nil }
        return output.error.isEmpty ? text.commandFailed : output.error
    }

    /// Runs one of `claude stop`, `claude rm`. Calls back on the main thread
    /// with what went wrong.
    private func backgroundCommand(_ verb: String, _ session: ClaudeSession, completion: @escaping (String?) -> Void) {
        guard let details = session.background else { return completion(nil) }
        commands.async { [self] in
            let problem = failure(of: ClaudeCLI.claude([verb, details.job], configHome: details.configHome))
            queue.async { [self] in listBackgroundJobs(now: Date(), force: true) }
            DispatchQueue.main.async { completion(problem) }
        }
    }

    /// Stops a background session. Its conversation is kept.
    func stopBackground(_ session: ClaudeSession, completion: @escaping (String?) -> Void) {
        backgroundCommand("stop", session, completion: completion)
    }

    /// Deletes a background session for good, and the worktree Claude Code
    /// made for it. A worktree with changes found nowhere else is kept, and
    /// the session with it, unless `anyway` says to lose them.
    func removeBackground(_ session: ClaudeSession, anyway: Bool = false,
                          completion: @escaping (WorktreeRemoval) -> Void) {
        guard let details = session.background else { return completion(.done) }
        commands.async { [self] in
            var outcome = SessionWorktrees.removeClaudeJob(details.job, configHome: details.configHome,
                                                           cwd: session.cwd, anyway: anyway)
            if outcome == .failed("") { outcome = .failed(FeatureStrings.notchClaudeSessions(L10n.shared.language).commandFailed) }
            queue.async { [self] in listBackgroundJobs(now: Date(), force: true) }
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    /// Lists the background sessions anew, after one was removed elsewhere.
    func readBackgroundJobs() {
        queue.async { [self] in listBackgroundJobs(now: Date(), force: true) }
    }

    /// Removes the worktree the island made for a session, keeping its
    /// branch. One with changes stays unless `anyway` says to lose them.
    func removeWorktree(_ session: ClaudeSession, anyway: Bool = false,
                        completion: @escaping (WorktreeRemoval) -> Void) {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        let cwd = session.cwd
        commands.async {
            let outcome: WorktreeRemoval
            switch SessionWorktrees.remove(cwd, force: anyway) {
            case .removed: outcome = .done
            case .unsaved: outcome = .unsaved
            case .failed(let said): outcome = .failed(said.isEmpty ? text.commandFailed : said)
            }
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    /// The branch a session's worktree is on, for Copy branch.
    func worktreeBranch(_ session: ClaudeSession, completion: @escaping (String?) -> Void) {
        guard let folder = SessionWorktrees.worktreeFolder(session.cwd) else { return completion(nil) }
        commands.async {
            let branch = FileManager.default.fileExists(atPath: folder) ? SessionWorktrees.branch(folder) : nil
            DispatchQueue.main.async { completion(branch) }
        }
    }

    /// Its recent output, read off the screen `claude logs` prints. With a
    /// nil text, there is none to read: a stopped session keeps no screen.
    func backgroundLogs(_ session: ClaudeSession, completion: @escaping (String?) -> Void) {
        guard let details = session.background else { return completion(nil) }
        commands.async {
            let output = ClaudeCLI.claude(["logs", details.job], configHome: details.configHome)
            var screen = output.flatMap { $0.status == 0 ? ClaudeTerminalScreen.text($0.out) : nil }
            // Its last output may be nothing but a spinner; the screen itself still reads.
            if !details.ended, !ClaudeTerminalScreen.isReadable(screen ?? "") {
                screen = ClaudeBackgroundReply.screen(job: details.job, configHome: details.configHome) ?? screen
            }
            DispatchQueue.main.async { completion(screen) }
        }
    }

    /// Folders to start a session in, the latest worked in first.
    func recentFolders(completion: @escaping ([ClaudeRecentFolder]) -> Void) {
        let homes = ClaudeSessionRegistryReader.homes(home)
        commands.async {
            let folders = ClaudeRecentFolders.read(homes: homes)
            DispatchQueue.main.async { completion(folders) }
        }
    }

    /// The models each agent can start with, for the New session page.
    func newSessionModels(configHome: String?, completion: @escaping (_ claude: [NewSessionModel], _ codex: [NewSessionModel]) -> Void) {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        commands.async {
            let claude = NewSessionModels.readClaude(configHome: configHome, defaultName: text.defaultModel)
            let codex = NewSessionModels.readCodex(home: CodexSessionClient.home(), defaultName: text.defaultModel)
            DispatchQueue.main.async { completion(claude, codex) }
        }
    }

    /// The models Grok CLI can start with, as it lists them itself; empty
    /// while it isn't here or doesn't say (#602). Main thread.
    func grokModels(completion: @escaping ([NewSessionModel]) -> Void) {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        AgentUsageService.shared.grokModelState { state in
            completion(state.map { NewSessionModels.grok($0, defaultName: text.defaultModel) } ?? [])
        }
    }

    /// The models one agent can start with, for the phone (#497): New
    /// session's list, its default named in English as the phone speaks.
    /// Empty for an agent the island offers no models for.
    func phoneModels(_ provider: ClaudeSessionProvider, configHome: String?,
                     completion: @escaping ([NewSessionModel]) -> Void) {
        if provider == .grok {
            return AgentUsageService.shared.grokModelState { state in
                completion(state.map { NewSessionModels.grok($0, defaultName: "Default") } ?? [])
            }
        }
        guard provider == .claude || provider == .codex else { return completion([]) }
        commands.async {
            let models = provider == .claude
                ? NewSessionModels.readClaude(configHome: configHome, defaultName: "Default")
                : NewSessionModels.readCodex(home: CodexSessionClient.home(), defaultName: "Default")
            DispatchQueue.main.async { completion(models) }
        }
    }

    /// How a session takes another model from the phone (#497).
    enum ModelChange: Equatable {
        /// Claude Code on this Mac: its own /model and /effort, typed.
        case claude
        /// A Codex thread the island runs with no terminal: its settings.
        case codex
    }

    /// Whether, and how, the session's model can change from the phone:
    /// nil for a terminal's Codex, a host's session and the other agents.
    /// Calls back on the main thread.
    func modelChange(of session: ClaudeSession, completion: @escaping (ModelChange?) -> Void) {
        let done = { (change: ModelChange?) in DispatchQueue.main.async { completion(change) } }
        if session.id == ClaudeSessionSample.id || session.host.remoteAlias != nil || session.origin != nil {
            return done(nil)
        }
        switch session.provider {
        case .claude:
            done(session.heardThroughHooks || !NotchClaudeSessionsSupport.repliesReach(session) ? nil : .claude)
        case .codex:
            queue.async { [self] in done(codexOwner(session.id)?.runsAlone(session.id) == true ? .codex : nil) }
        default:
            done(nil)
        }
    }

    /// How a switch from the phone went (#497).
    enum ModelSwitch: Equatable {
        case switched
        /// The model changed; its effort didn't.
        case modelOnly
        /// Claude Code kept what it had, or said nothing in time.
        case unchanged
        case refused(ClaudeSessionStop.Refusal)
    }

    /// Why Claude Code can't take a model now: it takes one between turns,
    /// as `/compact` goes (#309). Nil for any other agent. Main thread.
    func modelRefusal(of session: ClaudeSession, completion: @escaping (ClaudeSessionStop.Refusal?) -> Void) {
        guard session.provider == .claude else { return completion(nil) }
        queue.async { [self] in
            let current = latest.first { $0.id == session.id }
            let refusal = current.map { ClaudeSessionStop.phoneRefusal($0, asking: asking($0.id)) } ?? .unreachable
            DispatchQueue.main.async { completion(refusal) }
        }
    }

    /// Switches a session to another model and effort from its next turn
    /// (#497). Claude Code gets its own `/model` and `/effort` typed, as
    /// the person would type them (never a prompt: no hint, no title), and
    /// counts as switched only once its transcript says so; a Codex thread
    /// the island runs takes them as its settings. `model` nil is the
    /// agent's default; `effort` nil leaves it, "" is the model's own.
    /// `expected` is the model's name, as Claude Code says it.
    func changeModel(_ session: ClaudeSession, model: String?, effort: String?, expected: String?,
                     completion: @escaping (ModelSwitch) -> Void) {
        let done = { (result: ModelSwitch) in DispatchQueue.main.async { completion(result) } }
        modelChange(of: session) { [self] change in
            switch change {
            case .codex:
                queue.async { [self] in
                    let sent = codexOwner(session.id)?.changeSettings(session.id, model: model, effort: effort) ?? false
                    done(sent ? .switched : .refused(.unreachable))
                }
            case .claude:
                guard let commands = ClaudeModelCommands.typed(model: model, effort: effort) else {
                    return done(.refused(.unreachable))
                }
                typeModelCommands(commands, expected: expected, into: session.id, done: done)
            case nil:
                done(.refused(.unreachable))
            }
        }
    }

    /// Types `/model`, then `/effort`, into a Claude Code session between
    /// its turns, as `/compact` goes (#309). Each counts once Claude Code's
    /// transcript says it switched; the next goes only after.
    private func typeModelCommands(_ commands: [String], expected: String?, into id: String,
                                   done: @escaping (ModelSwitch) -> Void) {
        let folders = ClaudeSessionRegistryReader.folders(home)
        let bridge = ClaudeTerminalBridge.folder(home: home)
        let home = home
        queue.async { [self] in
            guard let session = latest.first(where: { $0.id == id }) else { return done(.refused(.unreachable)) }
            if let refusal = ClaudeSessionStop.compactRefusal(session, asking: asking(id)) { return done(.refused(refusal)) }
            let transcript = transcripts[id].map { URL(fileURLWithPath: $0) }
            let settings = ClaudeModelSwitch.settingsFiles(configHome: session.account ?? session.background?.configHome,
                                                           cwd: session.cwd, home: home)
            // The waits run on a queue of their own: what the session's
            // terminal is sent still goes through `actions`, one at a time,
            // and the island's other replies, stops and answers never wait
            // on a switch.
            switches.async { [self] in
                let hookAsks = ClaudeModelSwitch.hookAsks(settings.compactMap { try? Data(contentsOf: $0) })
                for (index, command) in commands.enumerated() {
                    let failed: ModelSwitch = index == 0 ? .unchanged : .modelOnly
                    if index > 0 {
                        // The dialog the command before asked closes a moment after Return.
                        let settled = ClaudeModelSwitch.waitUntil {
                            guard alive(id) else { return true }
                            guard session.background == nil else { return true }
                            let now = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
                            let shown = queue.sync { latest.first { $0.id == session.id }?.waitingFor }
                            return now?.status != .waiting && now?.status != .busy && shown == nil
                        }
                        if !settled || !alive(id) { return done(failed) }
                        if session.background != nil { Thread.sleep(forTimeInterval: 0.8) }
                    }
                    if session.background == nil {
                        let now = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
                        if now?.sessionID != session.id { return done(index == 0 ? .refused(.unreachable) : failed) }
                        if now?.status == .waiting { return done(index == 0 ? .refused(.waiting) : failed) }
                        if now?.status == .busy { return done(index == 0 ? .refused(.working) : failed) }
                    }
                    let offset = transcript.flatMap(Self.size) ?? 0
                    guard actions.sync(execute: { ClaudeTerminalReply.send(command, to: session, bridge: bridge) }) == nil else {
                        return done(index == 0 ? .refused(.unreachable) : failed)
                    }
                    let name = command.hasPrefix("/model") ? "model" : "effort"
                    let outcome = awaitSwitch(name, expected: expected, session: session, transcript: transcript,
                                              offset: offset, hookAsks: hookAsks, folders: folders, bridge: bridge)
                    guard outcome == .switched else { return done(failed) }
                }
                DispatchQueue.main.async { self.acknowledge(id) }
                done(.switched)
            }
        }
    }

    /// Waits for Claude Code's answer to a typed `/model` or `/effort` in
    /// the session's transcript. Claude Code asks first ("Switch model?",
    /// "Change effort level?", its Yes picked) while its prompt cache is
    /// warm; Return takes that Yes only for its own dialog, never a
    /// permission, a request Openbar holds or a PreModelSwitch hook's
    /// question. A consent it asks with No picked is declined by Return,
    /// and the transcript then says it kept the model. Nil when nothing
    /// says in time, when the session ended, or there is no transcript to
    /// tell. Switches.
    private func awaitSwitch(_ command: String, expected: String?, session: ClaudeSession, transcript: URL?,
                             offset: UInt64, hookAsks: Bool, folders: [URL], bridge: URL) -> ClaudeModelSwitch.Outcome? {
        guard let transcript else { return nil }
        let enter = { [self] in
            actions.sync {
                _ = ClaudeTyping.takesKeys(session.host) ? ClaudeTerminalReply.press([.enter], to: session)
                                                         : ClaudeTerminalReply.send("", to: session, bridge: bridge)
            }
        }
        var confirmed = false
        var looked = 0
        let started = Date()
        while Date().timeIntervalSince(started) < 8 {
            Thread.sleep(forTimeInterval: 0.25)
            guard alive(session.id) else { return nil }
            if let outcome = ClaudeModelSwitch.outcome(Self.tail(transcript, from: offset), command: command,
                                                       expected: command == "model" ? expected : nil) {
                return outcome
            }
            guard !confirmed else { continue }
            if let job = session.background?.job {
                // A background job's dialog isn't in the registry: its screen says.
                let elapsed = Date().timeIntervalSince(started)
                guard (looked == 0 && elapsed > 1) || (looked == 1 && elapsed > 3.5) else { continue }
                looked += 1
                let configHome = session.background?.configHome
                if !hookAsks, let screen = actions.sync(execute: { ClaudeBackgroundReply.screen(job: job, configHome: configHome) }),
                   ClaudeModelSwitch.asksToSwitch(screen: screen) {
                    _ = actions.sync { ClaudeBackgroundReply.send("", images: [], job: job, configHome: configHome) }
                    confirmed = true
                }
                continue
            }
            let record = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
            let (shown, openAsk) = queue.sync { () -> (String?, Bool) in
                let now = latest.first { $0.id == session.id }
                return (now?.waitingFor, asking(session.id) || now?.permission != nil)
            }
            let waitingFor = record?.status == .waiting ? record?.waitingFor : shown
            if ClaudeModelSwitch.confirms(waitingFor: waitingFor, openAsk: openAsk, hookAsks: hookAsks) {
                enter()
                confirmed = true
            }
        }
        return nil
    }

    // MARK: /mode and /compact from the phone (#497)

    /// How a session's mode changes from the phone.
    enum ModeChange: Equatable {
        /// Claude Code on this Mac: `/plan` typed, and with `cycles` the
        /// other modes by Shift+Tab, its footer read after every press.
        case claude(cycles: Bool)
        /// A Codex thread the island runs with no terminal: its settings.
        case codex
    }

    /// Whether, and how, the session's mode can change from the phone: the
    /// sessions whose model can (`modelChange`). Main thread.
    func modeChange(of session: ClaudeSession, completion: @escaping (ModeChange?) -> Void) {
        // Claude Code takes /plan in a terminal alone, and an Orca chat has
        // none to press Shift+Tab in either (#630).
        if session.host.chatApp != nil { return completion(nil) }
        modelChange(of: session) { change in
            switch change {
            case .claude: completion(.claude(cycles: PhoneModeSwitch.cycles(session.host)))
            case .codex: completion(.codex)
            case nil: completion(nil)
            }
        }
    }

    /// How a mode change from the phone went.
    typealias ModeSwitch = PhoneModeResult

    /// Puts a session in a mode from the phone. Claude Code takes Plan as
    /// `/plan` typed between turns; Default and Accept edits by Shift+Tab,
    /// only where its screen can be read after every press, never at a
    /// dialog (Shift+Tab at the plan's dialog approves the plan) and never
    /// left in bypass or auto. A Codex thread the island runs takes them
    /// as its approval and sandbox from its next turn. Main thread.
    func changeMode(_ session: ClaudeSession, to mode: PhoneMode, completion: @escaping (ModeSwitch) -> Void) {
        let done = { (result: ModeSwitch) in DispatchQueue.main.async { completion(result) } }
        modeChange(of: session) { [self] change in
            switch change {
            case .codex:
                guard let params = PhoneModeSwitch.codexSettings(thread: session.id, mode: mode) else {
                    return done(.refused(.unreachable))
                }
                // Codex says within 8 s, as on Windows and Linux, or it didn't switch.
                let answer = PhoneOnce.within(8, otherwise: ModeSwitch.unchanged, done)
                queue.async { [self] in
                    let asked = codexOwner(session.id)?.applySettings(session.id, params) { error in
                        answer(error == nil ? .switched : .unchanged)
                    } ?? false
                    if !asked { answer(.refused(.unreachable)) }
                }
            case .claude(let cycles):
                if mode == .plan {
                    typePlan(session.id, cycles: cycles, done: done)
                } else if cycles {
                    cycleMode(session.id, to: mode, done: done)
                } else {
                    done(.refused(.unreachable))
                }
            case nil:
                done(.refused(.unreachable))
            }
        }
    }

    /// The session's screen where the island reads it: a background job's
    /// as it paints it for whoever attaches, a terminal's as the terminal
    /// shows it. Not on `queue`.
    private func screen(of session: ClaudeSession) -> [String]? {
        if let job = session.background?.job {
            let configHome = session.background?.configHome
            return actions.sync { ClaudeBackgroundReply.screen(job: job, configHome: configHome) }?
                .components(separatedBy: .newlines)
        }
        return actions.sync { AgentAider.screen(session.host, pid: session.pid) }
    }

    /// Why nothing may be typed or pressed in the session right now: as the
    /// island last looked (a turn, a request it holds) and as its registry
    /// says this moment (a dialog open). Not on `queue`.
    private func modeRefusal(_ id: String, session: ClaudeSession, folders: [URL]) -> ClaudeSessionStop.Refusal? {
        let looked = queue.sync { () -> ClaudeSessionStop.Refusal? in
            guard let now = latest.first(where: { $0.id == id }) else { return .unreachable }
            return ClaudeSessionStop.phoneRefusal(now, asking: asking(id))
        }
        if let looked { return looked }
        guard session.background == nil else { return nil }
        let now = ClaudeSessionRegistryReader.read(folders).first { $0.pid == session.pid }
        if now?.sessionID != session.id { return .unreachable }
        if now?.status == .waiting { return .waiting }
        if now?.status == .busy { return .working }
        return nil
    }

    /// Types `/plan` (never with words after it, which would send them as a
    /// prompt) and waits for Claude Code to say plan mode is on: its
    /// transcript, or its footer where the screen can be read.
    private func typePlan(_ id: String, cycles: Bool, done: @escaping (ModeSwitch) -> Void) {
        let folders = ClaudeSessionRegistryReader.folders(home)
        let bridge = ClaudeTerminalBridge.folder(home: home)
        queue.async { [self] in
            guard let session = latest.first(where: { $0.id == id }) else { return done(.refused(.unreachable)) }
            let transcript = transcripts[id].map { URL(fileURLWithPath: $0) }
            switches.async { [self] in
                if let refusal = modeRefusal(id, session: session, folders: folders) { return done(.refused(refusal)) }
                if cycles, PhoneModeSwitch.claudeMode(screen(of: session) ?? []) == .plan { return done(.already) }
                let offset = transcript.flatMap(Self.size) ?? 0
                guard actions.sync(execute: { ClaudeTerminalReply.send("/plan", to: session, bridge: bridge) }) == nil else {
                    return done(.refused(.unreachable))
                }
                DispatchQueue.main.async { self.acknowledge(id) }
                let started = Date()
                while Date().timeIntervalSince(started) < 6 {
                    Thread.sleep(forTimeInterval: 0.3)
                    guard alive(id) else { return done(.unchanged) }
                    if let transcript, let on = PhoneModeSwitch.planOutcome(Self.tail(transcript, from: offset)) {
                        return done(on ? .switched : .unchanged)
                    }
                    if cycles, PhoneModeSwitch.claudeMode(screen(of: session) ?? []) == .plan { return done(.switched) }
                }
                done(.unchanged)
            }
        }
    }

    /// Shift+Tab until Claude Code's footer shows the mode, as
    /// `PhoneModeSwitch.drive` goes: the screen read before every press, and
    /// the session checked again right before it.
    private func cycleMode(_ id: String, to mode: PhoneMode, done: @escaping (ModeSwitch) -> Void) {
        let folders = ClaudeSessionRegistryReader.folders(home)
        queue.async { [self] in
            guard let session = latest.first(where: { $0.id == id }) else { return done(.refused(.unreachable)) }
            switches.async { [self] in
                var pressed = false
                let result = PhoneModeSwitch.drive(target: mode, read: {
                    PhoneModeSwitch.claudeMode(screen(of: session) ?? [])
                }, refusal: {
                    alive(id) ? modeRefusal(id, session: session, folders: folders) : .unreachable
                }, press: {
                    let went: Bool
                    if let job = session.background?.job {
                        let configHome = session.background?.configHome
                        went = actions.sync { ClaudeBackgroundReply.press(.shiftTab, job: job, configHome: configHome) }
                    } else {
                        went = actions.sync { ClaudeTerminalReply.press([.keys([.shiftTab])], to: session) } == nil
                    }
                    pressed = pressed || went
                    return went
                }, wait: {
                    Thread.sleep(forTimeInterval: 0.35)
                })
                if pressed { DispatchQueue.main.async { self.acknowledge(id) } }
                done(result)
            }
        }
    }

    /// /compact from the phone (#497): Claude Code gets `/compact` typed as
    /// the island's Compact types it; a Codex thread the island runs with no
    /// terminal compacts through its app server. Nil once it began, else
    /// why not. Main thread.
    func phoneCompact(_ session: ClaudeSession, completion: @escaping (ClaudeSessionStop.Refusal?) -> Void) {
        switch session.provider {
        case .claude:
            // A session waiting on the person says so; the rest as Compact goes.
            queue.async { [self] in
                let refusal = latest.first { $0.id == session.id }.map { ClaudeSessionStop.phoneRefusal($0, asking: asking($0.id)) }
                DispatchQueue.main.async { [self] in
                    if refusal == .waiting { return completion(.waiting) }
                    compact(session.id, note: "", completion: completion)
                }
            }
        case .codex:
            let done = { (refusal: ClaudeSessionStop.Refusal?) in DispatchQueue.main.async { completion(refusal) } }
            if session.phase.isActive { return done(.working) }
            if session.phase.isWaiting || session.permission != nil { return done(.waiting) }
            // Codex says within 8 s, as on Windows and Linux, or it can't be reached.
            let answer = PhoneOnce.within(8, otherwise: ClaudeSessionStop.Refusal?.some(.unreachable), done)
            queue.async { [self] in
                // Gone since the island last looked: nothing to compact.
                guard latest.contains(where: { $0.id == session.id && $0.ended == nil }),
                      let owner = codexOwner(session.id), owner.runsAlone(session.id) else { return answer(.unreachable) }
                let asked = owner.compact(session.id) { error in answer(error == nil ? nil : .unreachable) }
                if !asked { answer(.unreachable) }
            }
        default:
            completion(.unreachable)
        }
    }

    /// Whether the session is still on the list. Not on `queue`.
    private func alive(_ id: String) -> Bool {
        queue.sync { latest.contains { $0.id == id && $0.ended == nil } }
    }

    private static func size(_ url: URL) -> UInt64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? UInt64
    }

    /// What a file gained past `offset`, as text.
    private static func tail(_ url: URL, from offset: UInt64) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.readToEnd() else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Starts Claude Code, Codex or another agent in a folder, in the
    /// background or in the person's terminal, with a model or the agent's
    /// default, and an effort or the model's default (Claude Code, Codex and
    /// Grok CLI only). While another agent uses the folder's checkout, the
    /// session gets a worktree of its own (#686) unless `sameFolder` says to
    /// share. A setup command the person set for the repository runs in it
    /// first, on a row of the Scheduled list (#639). Calls back on the main
    /// thread with what went wrong. `images` are pictures the phone sent with
    /// the prompt (#597).
    func startSession(in folder: String, configHome: String?, prompt: String, images: [URL] = [], background: Bool,
                      provider: ClaudeSessionProvider = .claude, model: String? = nil, effort: String? = nil,
                      sameFolder: Bool = false, safeCommands: [String] = [], fromPhone: Bool = false,
                      completion: @escaping (String?) -> Void) {
        let request = SessionSchedule.StartRequest(
            folder: folder, configHome: configHome, prompt: prompt, background: background, agent: provider.rawValue,
            model: model, effort: effort, sameFolder: sameFolder, safeCommands: safeCommands, fromPhone: fromPhone)
        begin(request, images: images) { begun in
            if case .failed(let problem) = begun { completion(problem) } else { completion(nil) }
        }
    }

    /// How starting a session went.
    private enum Begun {
        case started
        /// Its worktree is made and the setup command runs, or needs a look,
        /// first: its row in the Scheduled list has the rest.
        case settingUp
        case failed(String)
    }

    /// Starts a session as New session asked, now or at its scheduled time
    /// (#512, `row`): in the worktree `made` names, else in the folder
    /// picked, or, while another agent uses that checkout, in a worktree made
    /// for it first (#686), with the ignored files copied and the setup
    /// command run (#639). From the main thread, and calls back there.
    private func begin(_ request: SessionSchedule.StartRequest, images: [URL] = [], row: String? = nil,
                       made: SessionSchedule.Setup? = nil, completion: @escaping (Begun) -> Void) {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        let provider = request.provider, background = request.background, configHome = request.configHome
        let model = request.model, effort = request.effort, safeCommands = request.safeCommands
        let trimmed = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let terminal = ClaudeTerminalLauncher.preferred(from: sessions)
        // A background session has nobody to type to it.
        let inBackground = background && (provider == .claude || provider == .codex)
        if inBackground, trimmed.isEmpty, images.isEmpty { completion(.failed(text.backgroundNeedsPrompt)); return }
        commands.async { [self] in
            var folder = request.folder
            var claudeWorktree: String?
            /// A worktree made just now, taken back if the agent doesn't start.
            var unused: SessionSchedule.Setup?
            /// The folder is held for this start, and let go if it fails.
            var hold: Int?
            let answer: (String?) -> Void = { problem in
                DispatchQueue.main.async { completion(problem.map(Begun.failed) ?? .started) }
            }
            if let made, FileManager.default.fileExists(atPath: made.folder) {
                if made.claude { claudeWorktree = made.name } else { folder = made.folder }
            } else {
                let place = SessionsApart.place(folder, for: provider, share: request.sameFolder,
                                                seats: { queue.sync { latest.compactMap(SessionsApart.Seat.init) } })
                switch place {
                case .folder(let id): hold = id
                case .worktree(let root):
                    let name = SessionWorktrees.reserveName(custom: nil, prompt: trimmed, root: root)
                    switch prepareWorktree(root: root, name: name, request: request, images: images) {
                    case .claudes: claudeWorktree = name
                    case .failure(let said):
                        return answer(said.isEmpty ? text.worktreeFailed : "\(text.worktreeFailed): \(said)")
                    case .made(let setup):
                        guard setup.command.isEmpty, setup.missed.isEmpty || request.fromPhone else {
                            showSetup(setup, of: request, row: row)
                            return DispatchQueue.main.async { completion(.settingUp) }
                        }
                        unused = setup
                        if setup.claude { claudeWorktree = setup.name } else { folder = setup.folder }
                    }
                }
            }
            let finish: (String?) -> Void = { [unused, hold] problem in
                if problem != nil, let unused { SessionWorktrees.takeBack(unused.worktree, base: unused.base) }
                if problem != nil, let hold { SessionsApart.release(hold) }
                answer(problem)
            }
            if provider.reportsThroughHooks {
                // They take text only: the pictures' paths, to open themselves.
                let trimmed = AgentCLI.prompt(trimmed, images: images.map(\.path))
                // In a terminal, where the agent's own UI runs and its hooks report it.
                let shell = ClaudeCLI.shell()
                guard let executable = AgentCLI.locate(provider, path: shell.environment["PATH"],
                                                       home: FileManager.default.homeDirectoryForCurrentUser) else {
                    return finish(text.commandFailed)
                }
                let arguments = provider == .grok
                    ? AgentCLI.grokArguments(prompt: trimmed, model: model, effort: effort, safeCommands: safeCommands)
                    : AgentCLI.startArguments(provider, prompt: trimmed)
                var line = CodexCLI.line(executable: executable, arguments: arguments, folder: folder)
                // Vibe's server runs through the island's proxy, which answers its approvals and questions.
                if provider == .vibe, let proxy = Bundle.main.executablePath,
                   let install = VibeLauncher.install(vibe: executable),
                   let proxied = VibeLauncher.line(install: install, proxy: proxy, socket: Self.socketPath(),
                                                   prompt: trimmed, folder: folder) {
                    line = proxied
                }
                return finish(ClaudeTerminalLauncher.open(line, terminal: terminal) ? nil : text.commandFailed)
            }
            if provider == .codex {
                if background {
                    return startCodexThread(in: folder, prompt: trimmed, images: images, model: model, effort: effort,
                                            safeCommands: safeCommands, text: text) { [self] problem in
                        commands.async { finish(problem) }
                    }
                }
                guard let executable = CodexCLI.executable() else { return finish(text.codexFailed) }
                // The terminal's thread is named only once it starts, in this folder.
                if !safeCommands.isEmpty { queue.sync { codex }?.expectSafeCommands(cwd: folder, commands: safeCommands) }
                let line = CodexCLI.line(executable: executable,
                                         arguments: CodexCLI.startArguments(prompt: trimmed, images: images.map(\.path), model: model, effort: effort),
                                         folder: folder)
                return finish(ClaudeTerminalLauncher.open(line, terminal: terminal) ? nil : text.codexFailed)
            }
            let arguments = ClaudeCLI.startArguments(prompt: ClaudeCLI.prompt(trimmed, images: images.map(\.path)),
                                                     background: background, model: model, effort: effort,
                                                     worktree: claudeWorktree, allowed: SafeCommands.claudeRules(safeCommands))
            var problem: String?
            if background {
                let output = ClaudeCLI.claude(arguments, configHome: configHome, in: folder, timeout: 30)
                problem = failure(of: output)
                // Claude Code asks only in a terminal whether a folder can be trusted.
                if let error = output?.error, output?.status != 0, error.contains("not trusted") { problem = text.folderNotTrusted }
            } else if let executable = ClaudeCLI.shell().executable {
                let line = ClaudeCLI.line(executable: executable, arguments: arguments, configHome: configHome, folder: folder)
                if !ClaudeTerminalLauncher.open(line, terminal: terminal) { problem = text.commandFailed }
            } else {
                problem = text.commandFailed
            }
            queue.async { [self] in listBackgroundJobs(now: Date(), force: true) }
            finish(problem)
        }
    }

    // MARK: A new worktree's setup (#639)

    private enum PreparedWorktree {
        /// Claude Code makes its own, and copies `.worktreeinclude` into it.
        case claudes
        case made(SessionSchedule.Setup)
        /// What git said.
        case failure(String)
    }

    /// Makes the session's worktree and copies the repository's ignored
    /// files into it. On `commands`.
    private func prepareWorktree(root: String, name: String, request: SessionSchedule.StartRequest,
                                 images: [URL]) -> PreparedWorktree {
        let set = WorktreeSetup.Store.load(root)
        let claude = request.provider == .claude
        let made: Result<String, SessionWorktrees.CreateFailure>
        if claude {
            let own = WorktreeSetup.claudeWorktrees(configHome: request.configHome, root: root)
            if own.hook || (own.shaped && set.copy.isEmpty && set.command.isEmpty) {
                SessionWorktrees.excludeWorktrees(root: root)
                return .claudes
            }
            made = SessionWorktrees.createForClaude(root: root, name: name)
        } else {
            made = SessionWorktrees.create(root: root, name: name)
        }
        switch made {
        case .failure(let failure): return .failure(failure.message)
        case .success(let path):
            // Not every folder picked is in the commit the worktree starts from.
            let inside = SessionWorktrees.inside(path, for: request.folder, root: root)
            let setup = SessionSchedule.Setup(
                worktree: path, name: URL(fileURLWithPath: path).lastPathComponent,
                folder: FileManager.default.fileExists(atPath: inside) ? inside : path,
                base: SessionWorktrees.head(path) ?? "", claude: claude, command: set.command,
                images: images.map(\.path), began: Date().timeIntervalSince1970)
            return .made(Self.withFiles(setup, root: root, own: set.copy))
        }
    }

    /// Copies the repository's ignored files into a worktree, and notes what
    /// came along.
    private static func withFiles(_ setup: SessionSchedule.Setup, root: String, own: [String]) -> SessionSchedule.Setup {
        /// How many names the row keeps: enough to read.
        let names = 20
        var setup = setup
        let files = WorktreeSetup.toCopy(root, own: own)
        let went = WorktreeSetup.copy(files, from: root, to: setup.worktree)
        if !files.isEmpty {
            DiagnosticsLog.info("sessions", "worktree files: \(went.copied.count) copied, \(went.missed.count) not")
        }
        // A second try finds the first one's files there already.
        setup.copiedCount += went.copied.count
        setup.copied = Array((setup.copied + went.copied).prefix(names))
        setup.missed = Array(went.missed.prefix(names))
        return setup
    }

    /// Puts a worktree just made on its row, `row` or a new one, and runs its
    /// setup command, unless a file couldn't be copied: that asks first, but
    /// from the phone there is nobody at the row to ask.
    private func showSetup(_ setup: SessionSchedule.Setup, of request: SessionSchedule.StartRequest, row: String?) {
        queue.async { [self] in
            // Cancelled while its files were copied again.
            if let row, later.start(row) == nil {
                commands.async { SessionWorktrees.takeBack(setup.worktree, base: setup.base) }
                return
            }
            let problem: SessionSchedule.SetupProblem? = setup.missed.isEmpty || request.fromPhone ? nil : .copy
            let id = later.setUp(row, request, setup, problem: problem, now: Date().timeIntervalSince1970)
            saveSchedule()
            guard problem == nil else { return }
            let stop = WorktreeSetup.Stop()
            setups[id] = stop
            DispatchQueue.global(qos: .utility).async { [self] in runSetup(id, setup, of: request, stop: stop) }
        }
    }

    /// Runs the setup command of the start `id`, its output on the row, then
    /// starts the session or leaves the row asking.
    private func runSetup(_ id: String, _ setup: SessionSchedule.Setup, of request: SessionSchedule.StartRequest,
                          stop: WorktreeSetup.Stop) {
        let root = SessionWorktrees.repository(of: setup.worktree)
        let ending = setup.command.isEmpty ? .exited(0)
            : WorktreeSetup.run(setup.command, root: root, worktree: setup.worktree, stop: stop) { output in
                queue.async { [self] in
                    later.setupSaid(id, output)
                    let starts = later.starts
                    DispatchQueue.main.async { [self] in if scheduled != starts { scheduled = starts } }
                }
            }
        DiagnosticsLog.info("sessions", "worktree setup: \(ending)")
        queue.async { [self] in
            setups[id] = nil
            let listed: Bool
            switch ending {
            case .exited(let code): listed = later.setupEnded(id, code: code)
            case .notRun: listed = later.setupEnded(id, code: nil, problem: .notRun)
            case .stopped: listed = later.setupEnded(id, code: nil, problem: .interrupted)
            }
            saveSchedule()
            if !listed {
                // Cancelled: nothing began in it.
                commands.async { SessionWorktrees.takeBack(setup.worktree, base: setup.base) }
            } else if ending == .exited(0) {
                launch(request, scheduled: id, completion: nil)
            } else if request.fromPhone, ending != .stopped, let request = later.takeNow(id) {
                // The person is away from the row that would ask: the agent
                // starts in its worktree and can finish the setup itself.
                saveSchedule()
                launch(request, scheduled: id, completion: nil)
            }
        }
    }

    /// Try again: copies the files and runs the setup command once more for
    /// a start whose setup failed, as they are set now.
    func setUpAgain(_ id: String) {
        queue.async { [self] in
            guard let start = later.setUpAgain(id, now: Date().timeIntervalSince1970), var setup = start.setup else { return }
            saveSchedule()
            commands.async { [self] in
                let root = SessionWorktrees.repository(of: setup.worktree)
                let set = WorktreeSetup.Store.load(root)
                setup.command = set.command
                showSetup(Self.withFiles(setup, root: root, own: set.copy), of: start.request, row: id)
            }
        }
    }

    /// What new worktrees of a folder's repository get: the files copied and
    /// the setup command, with what the repository suggests. Nil outside one.
    func worktreeSetup(of folder: String, configHome: String?, completion: @escaping (WorktreeSetup.Overview?) -> Void) {
        setupLooks.async {
            let overview = SessionFinish.rootOf(folder).map { WorktreeSetup.overview($0, configHome: configHome) }
            DispatchQueue.main.async { completion(overview) }
        }
    }

    /// Sets both for the repository at `root`, at once, and calls back with
    /// what its new worktrees get now.
    func saveWorktreeSetup(_ root: String, copy: [String], command: String, configHome: String?,
                           completion: @escaping (WorktreeSetup.Overview) -> Void) {
        WorktreeSetup.Store.save(root, copy: copy, command: command)
        setupLooks.async {
            let overview = WorktreeSetup.overview(root, configHome: configHome)
            DispatchQueue.main.async { completion(overview) }
        }
    }

    // MARK: Recent (#332)

    /// Sessions that ended in the last days, newest first, read from the
    /// agents' own files when Recent is wanted.
    @Published private(set) var recent: [RecentSessions.Row] = []
    private let recentCache = RecentSessions.Cache()
    private let recentQueue = DispatchQueue(label: "com.openbar.recent", qos: .utility)

    /// Where a session Recent brings back runs.
    enum RecentPlace { case keep, recreate, root }

    /// Reads the agents' files again; the cache keeps what didn't change.
    /// `then` runs on the main thread once `recent` holds the new reading
    /// (/resume from the phone, where the island may not have looked lately).
    func refreshRecent(then: (() -> Void)? = nil) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: DefaultsKey.notchSessionsRecentEnabled) as? Bool ?? true else {
            if !recent.isEmpty { recent = [] }
            then?()
            return
        }
        let stored = defaults.integer(forKey: DefaultsKey.notchSessionsRecentDays)
        let days = RecentSessions.clampDays(stored == 0 ? RecentSessions.defaultDays : stored)
        let previews = defaults.bool(forKey: DefaultsKey.notchSessionsContentPreview)
        let live = Set(sessions.map(\.id))
        let profiles = CodexAccountProfile.decode(defaults.string(forKey: DefaultsKey.notchAgentsCodexProfiles) ?? "")
        let accounts = accounts
        recentQueue.async { [self] in
            let user = FileManager.default.homeDirectoryForCurrentUser
            var codexHomes = [CodexSessionClient.home()].compactMap { $0 } + profiles.map { URL(fileURLWithPath: $0.directory) }
            var seen = Set<String>()
            codexHomes = codexHomes.filter { seen.insert($0.standardizedFileURL.resolvingSymlinksInPath().path).inserted }
            var rows = RecentSessions.scan(claudeHomes: ClaudeSessionRegistryReader.homes(), codexHomes: codexHomes,
                                           grokHome: AgentHookInstaller.grokFolder(home: user), days: days,
                                           previews: previews, live: live, cache: recentCache)
            // An account's name beside the row, only when more than one shows (#216).
            let homes = Set(rows.filter { $0.agent == .claude }.map { URL(fileURLWithPath: $0.home).standardizedFileURL.path })
            if homes.count > 1 {
                for index in rows.indices where rows[index].agent == .claude {
                    let home = rows[index].home
                    rows[index].accountLabel = ClaudeAccounts.account(for: home, in: accounts)?.name
                        ?? ClaudeAccounts.name(for: home, home: user)
                }
            }
            DispatchQueue.main.async { [self] in
                // Sessions that started again meanwhile stay out.
                let running = Set(sessions.map(\.id))
                let shown = rows.filter { !running.contains($0.id) && !running.contains($0.key) }
                if recent != shown { recent = shown }
                then?()
            }
        }
    }

    /// Brings back a session Recent lists: in the person's terminal, in the
    /// background, or as a fork. Calls back on the main thread with what
    /// went wrong.
    func resumeRecent(_ row: RecentSessions.Row, mode: RecentSessions.Mode, place: RecentPlace = .keep,
                      prompt: String? = nil, images: [URL] = [], completion: @escaping (String?) -> Void) {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        let terminal = ClaudeTerminalLauncher.preferred(from: sessions)
        commands.async { [self] in
            let finish: (String?) -> Void = { problem in
                DispatchQueue.main.async { [self] in
                    if problem == nil, mode != .fork { recent.removeAll { $0.key == row.key } }
                    completion(problem)
                }
            }
            var folder = row.cwd
            switch place {
            case .keep: break
            case .root: folder = SessionWorktrees.repository(of: row.cwd)
            case .recreate:
                if case .failure(let failure) = SessionWorktrees.recreate(cwd: row.cwd, branch: row.branch) {
                    return finish(failure.message.isEmpty ? text.worktreeFailed : "\(text.worktreeFailed): \(failure.message)")
                }
                // It lost its ignored files too (#639).
                let root = SessionWorktrees.repository(of: row.cwd)
                if let worktree = SessionWorktrees.worktreeFolder(row.cwd) {
                    let files = WorktreeSetup.toCopy(root, own: WorktreeSetup.Store.load(root).copy)
                    _ = WorktreeSetup.copy(files, from: root, to: worktree)
                }
            }
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
                return finish(text.recentFolderGone)
            }
            switch (row.agent, mode) {
            case (.claude, .background):
                let arguments = RecentSessions.arguments(.claude, id: row.id, mode: .background,
                                                         prompt: ClaudeCLI.prompt(prompt ?? "", images: images.map(\.path)))
                let output = ClaudeCLI.claude(arguments, configHome: row.home, in: folder, timeout: 30)
                var problem = failure(of: output)
                // Claude Code asks only in a terminal whether a folder can be trusted.
                if let error = output?.error, output?.status != 0, error.contains("not trusted") { problem = text.folderNotTrusted }
                queue.async { [self] in listBackgroundJobs(now: Date(), force: true) }
                finish(problem)
            case (.codex, .background):
                let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard row.canBackground else { return finish(text.commandFailed) }
                guard !prompt.isEmpty || !images.isEmpty else { return finish(text.backgroundNeedsPrompt) }
                reviveCodexThread(row.id, prompt: prompt, images: images, text: text, completion: finish)
            case (.claude, let mode):
                // A fork of a session in its own worktree gets one of its
                // own, and so does one of a folder another agent uses (#686).
                let root = SessionWorktrees.repository(of: row.cwd)
                let own = SessionWorktrees.worktreeName(row.cwd)
                var forkWorktree: String?
                if mode == .fork, FileManager.default.fileExists(atPath: root),
                   own != nil || SessionsApart.use(of: folder, queue.sync { latest.compactMap(SessionsApart.Seat.init) }).agent != nil {
                    SessionWorktrees.excludeWorktrees(root: root)
                    forkWorktree = SessionWorktrees.reserveName(custom: "\(own ?? "session")-fork", prompt: "", root: root)
                    if own != nil { folder = root }
                }
                guard let executable = ClaudeCLI.shell().executable else { return finish(text.commandFailed) }
                let arguments = RecentSessions.arguments(.claude, id: row.id, mode: mode, forkWorktree: forkWorktree)
                let line = ClaudeCLI.line(executable: executable, arguments: arguments, configHome: row.home, folder: folder)
                finish(ClaudeTerminalLauncher.open(line, terminal: terminal) ? nil : text.commandFailed)
            case (.codex, let mode):
                guard let executable = CodexCLI.executable() else { return finish(text.codexFailed) }
                var parts = ["cd \(ClaudeCLI.quoted(folder)) &&"]
                if let (name, value) = RecentSessions.codexVariable(row.home) { parts.append("\(name)=\(ClaudeCLI.quoted(value))") }
                parts.append(ClaudeCLI.quoted(executable))
                parts += RecentSessions.arguments(.codex, id: row.id, mode: mode).map(ClaudeCLI.quoted)
                finish(ClaudeTerminalLauncher.open(parts.joined(separator: " "), terminal: terminal) ? nil : text.codexFailed)
            // Grok goes on in a terminal only.
            case (.grok, .background): finish(text.commandFailed)
            case (.grok, let mode):
                guard let executable = AgentCLI.locate(.grok, path: ClaudeCLI.shell().environment["PATH"],
                                                       home: FileManager.default.homeDirectoryForCurrentUser) else {
                    return finish(text.commandFailed)
                }
                let line = CodexCLI.line(executable: executable, arguments: RecentSessions.arguments(.grok, id: row.id, mode: mode),
                                         folder: folder)
                finish(ClaudeTerminalLauncher.open(line, terminal: terminal) ? nil : text.commandFailed)
            }
        }
    }

    /// A Codex thread the island ran, loaded back into Codex's shared
    /// app-server with a prompt, the server started first when it isn't
    /// running. On `commands`.
    private func reviveCodexThread(_ thread: String, prompt: String, images: [URL], text: NotchClaudeSessionStrings,
                                   completion: @escaping (String?) -> Void) {
        guard let client = queue.sync(execute: { codex }) else { return completion(text.codexFailed) }
        if !client.connected {
            guard let output = CodexCLI.run(CodexCLI.daemonStart), output.status == 0 else { return completion(text.codexNotStarted) }
            // The client looks for the daemon's socket every few seconds.
            let deadline = Date().addingTimeInterval(CodexSessionClient.retry * 3)
            while !client.connected, Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        }
        let asked = client.reviveThread(thread, prompt: prompt, images: images, hint: SessionSentenceRequest.hint(for: prompt)) { error in
            completion(error.map { $0.isEmpty ? text.codexFailed : $0 })
        }
        if !asked { completion(text.codexNotStarted) }
    }

    /// Opens the folder a session Recent lists worked in, or its
    /// repository's when its worktree is gone.
    func openRecentFolder(_ row: RecentSessions.Row) -> Bool {
        for folder in [row.cwd, SessionWorktrees.repository(of: row.cwd)] {
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue {
                return NSWorkspace.shared.open(URL(fileURLWithPath: folder))
            }
        }
        return false
    }

    /// The command that brings a session back by hand, for Copy.
    func recentCommand(_ row: RecentSessions.Row) -> String {
        let variable: (String, String)?
        switch row.agent {
        case .claude:
            variable = ClaudeCLI.configVariable(row.home, home: FileManager.default.homeDirectoryForCurrentUser)
                .map { (ClaudeConfigHomes.variable, $0) }
        case .codex:
            variable = RecentSessions.codexVariable(row.home)
        case .grok:
            variable = nil
        }
        return RecentSessions.commandLine(row.agent, id: row.id, folder: row.cwd, variable: variable)
    }

    /// Whether an agent already uses a folder, for the New session page: a
    /// session started there now gets a worktree of its own (#686).
    func folderUse(_ folder: String, completion: @escaping (SessionsApart.FolderUse) -> Void) {
        setupLooks.async { [self] in
            let use = SessionsApart.use(of: folder, queue.sync { latest.compactMap(SessionsApart.Seat.init) })
            DispatchQueue.main.async { completion(use) }
        }
    }

    /// A Codex thread with no terminal, run by Codex's shared app-server,
    /// which is started first when it isn't running. On `commands`.
    private func startCodexThread(in folder: String, prompt: String, images: [URL], model: String?, effort: String?,
                                  safeCommands: [String] = [],
                                  text: NotchClaudeSessionStrings,
                                  completion: @escaping (String?) -> Void) {
        let finish: (String?) -> Void = { problem in DispatchQueue.main.async { completion(problem) } }
        guard !prompt.isEmpty || !images.isEmpty else { finish(text.backgroundNeedsPrompt); return }
        guard let client = queue.sync(execute: { codex }) else { finish(text.codexFailed); return }
        if !client.connected {
            guard let output = CodexCLI.run(CodexCLI.daemonStart), output.status == 0 else { finish(text.codexNotStarted); return }
            // The client looks for the daemon's socket every few seconds.
            let deadline = Date().addingTimeInterval(CodexSessionClient.retry * 3)
            while !client.connected, Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        }
        let asked = client.startThread(cwd: folder, model: model, effort: effort, prompt: prompt, images: images,
                                       safeCommands: safeCommands, hint: SessionSentenceRequest.hint(for: prompt)) { error in
            finish(error.map { $0.isEmpty ? text.codexFailed : $0 })
        }
        if !asked { finish(text.codexNotStarted) }
    }

    func checkCodex() {
        queue.async { [self] in
            let status: CodexStatus
            if codex?.connected == true { status = .connected }
            else if let home = CodexSessionClient.home(), FileManager.default.fileExists(atPath: home.path) { status = .notRunning }
            else { status = .notFound }
            DispatchQueue.main.async {
                if self.codexStatus != status { DiagnosticsLog.info("codex", "codex \(status)") }
                self.codexStatus = status
            }
        }
    }

    /// Asked for again while one runs, it runs once more after it: the first
    /// run asks every second or two, and with no Claude Code found each check
    /// starts a login shell for the `PATH`, which can take longer than that.
    func checkAgentHooks() {
        guard !checkingAgentHooks else { checkAgentHooksAgain = true; return }
        checkingAgentHooks = true
        let home = home
        let socket = Self.socketPath(home: home)
        let bundle = Self.bundleID
        let shown = NotchClaudeSessionsSupport.shownAgents()
        actions.async {
            var states: [ClaudeSessionProvider: (state: AgentHookInstaller.State, present: Bool)] = [:]
            let path = ClaudeCLI.shell(home: home).environment["PATH"]
            for provider in ClaudeSessionProvider.installedAgents {
                let state = AgentHookInstaller.state(provider, home: home, socket: socket, bundle: bundle)
                states[provider] = (state, AgentHookInstaller.isPresent(provider, home: home, path: path))
            }
            var hookless = Set(ClaudeSessionProvider.hookAgents.filter {
                !$0.installsHooks && AgentHookInstaller.isPresent($0, home: home, path: path)
            })
            // By its command: the folder `checkCodex` goes by is made on Codex's first run.
            if CodexCLI.locate(path: path, home: home) != nil { hookless.insert(.codex) }
            let summary = ClaudeSessionProvider.installedAgents.map { provider in
                let entry = states[provider]
                return "\(provider.rawValue)=\(entry.map { "\($0.state)" } ?? "?")\(entry?.present == true ? "" : "(absent)")"
            }.joined(separator: " ")
            let records = HookRecords.all()
            let present = Set(states.filter(\.value.present).keys)
            let leftAlone = AgentHookInstaller.leftAlone(
                found: present, shown: shown,
                states: Dictionary(uniqueKeysWithValues: present.map {
                    ($0, AgentHookInstaller.diagnosticsState($0, home: home, socket: socket, bundle: bundle, records: records))
                }),
                optedOut: HookMaintenance.optedOutAgents(), repair: HookMaintenance.autoRepair())
            // Hermes runs a new hook only once the person allowed it there.
            let hermes = states[.hermes]?.state == .installed
                ? AgentHermes.approval(home: home, socket: socket, bundle: bundle) : nil
            DispatchQueue.main.async {
                if self.agentHookSummary != summary { DiagnosticsLog.info("hooks", "agent hooks: \(summary)") }
                self.agentHookSummary = summary
                self.agentHooks = states
                if self.hooklessAgents != hookless { self.hooklessAgents = hookless }
                if self.agentsLeftAlone != leftAlone { self.agentsLeftAlone = leftAlone }
                if self.hermesApproval != hermes { self.hermesApproval = hermes }
                self.checkingAgentHooks = false
                if self.checkAgentHooksAgain {
                    self.checkAgentHooksAgain = false
                    self.checkAgentHooks()
                }
            }
        }
    }

    /// Puts the island's hooks or plugin into one agent, or takes them out,
    /// as Try again asks after a change that failed.
    func installAgentHooks(_ provider: ClaudeSessionProvider, _ install: Bool) {
        let home = home
        let socket = Self.socketPath(home: home)
        let bundle = Self.bundleID
        actions.async {
            let failure = Self.changeAgentHooks(provider, install: install, home: home, socket: socket, bundle: bundle)
            DispatchQueue.main.async {
                self.agentHookFailures[provider] = failure
                self.checkAgentHooks()
            }
        }
    }

    /// Keeps every agent's hooks in step, with no button to press: an agent
    /// found on this Mac whose switch is on gets the island's hooks or
    /// plugin, with a backup first, and an update when they point elsewhere;
    /// an agent whose switch is off has them taken out. Runs when the
    /// section starts, when its settings change, and as the agents are
    /// looked for, so one installed later is picked up.
    func syncAgentHooks() {
        let home = home
        let socket = Self.socketPath(home: home)
        let bundle = Self.bundleID
        let shown = NotchClaudeSessionsSupport.shownAgents()
        actions.async {
            let path = ClaudeCLI.shell(home: home).environment["PATH"]
            let found = Set(ClaudeSessionProvider.installedAgents.filter { AgentHookInstaller.isPresent($0, home: home, path: path) })
            let records = HookRecords.all()
            var states: [ClaudeSessionProvider: HookRecords.State] = [:]
            for provider in ClaudeSessionProvider.installedAgents {
                states[provider] = AgentHookInstaller.diagnosticsState(provider, home: home, socket: socket, bundle: bundle,
                                                                       records: records)
            }
            let plan = AgentHookInstaller.plan(found: found, shown: shown, states: states,
                                               optedOut: HookMaintenance.optedOutAgents(),
                                               repair: HookMaintenance.autoRepair())
            guard !plan.install.isEmpty || !plan.remove.isEmpty else { return }
            // Hooks the island put in that someone took out: put back, and said once (#236).
            let putBack = plan.install.filter { states[$0] == .removedByHand && self.noteRepair(HookRecords.agentID($0)) }
            var failures: [ClaudeSessionProvider: String?] = [:]
            for provider in plan.install {
                failures[provider] = Self.changeAgentHooks(provider, install: true, home: home, socket: socket, bundle: bundle)
            }
            for provider in plan.remove {
                failures[provider] = Self.changeAgentHooks(provider, install: false, home: home, socket: socket, bundle: bundle)
            }
            DispatchQueue.main.async {
                for (provider, failure) in failures { self.agentHookFailures[provider] = failure }
                self.checkAgentHooks()
                self.announceRepair(putBack.filter { failures[$0] == .some(nil) }.map(\.displayName))
                self.checkHookTargets()
            }
        }
    }

    // MARK: Hooks page (#236)

    private var hookEnvironment: HookMaintenance.Environment {
        HookMaintenance.Environment(home: home, socket: Self.socketPath(home: home), bundle: Self.bundleID)
    }

    /// Everything the rows are read from; off the main thread.
    private static func hookContext(_ env: HookMaintenance.Environment) -> HookTargets.Context {
        let environment = ClaudeCLI.shell(home: env.home).environment
        let path = environment["PATH"]
        // OpenCode 2 keeps OpenCode's command; its row says which one it is (#424).
        let openCode = OpenCodeEdition.name(command: AgentCLI.locate(.opencode, path: path, home: env.home)) {
            OpenCodeEdition.versionOutput($0, environment: environment)
        }
        return HookTargets.Context(home: env.home, socket: env.socket, bundle: env.bundle, path: path,
                                   accounts: ClaudeAccounts.all(home: env.home),
                                   shown: NotchClaudeSessionsSupport.shownAgents(), folders: AgentFolders.all(),
                                   tools: CustomHookTools.all(), optOut: HookMaintenance.optOut(),
                                   records: HookRecords.all(), codexPresent: CodexCLI.locate(path: path, home: env.home) != nil,
                                   names: [.opencode: openCode])
    }

    /// Reads every row again; with `repair`, puts back the hooks that were
    /// lost first, as the person allows (#236).
    func checkHookTargets(repair: Bool = false) {
        let env = hookEnvironment
        actions.async { [self] in
            var context = Self.hookContext(env)
            var targets = HookTargets.list(context)
            var putBack: [String] = []
            if repair {
                let due = HookMaintenance.repairs(targets, records: context.records, autoRepair: HookMaintenance.autoRepair())
                for target in due where noteRepair(target.id) {
                    do {
                        try HookMaintenance.install(target, env: env)
                        DiagnosticsLog.info("hooks", "put back the hooks in \(target.file?.path ?? target.id)")
                        putBack.append(target.provider == .claude ? "Claude Code (\(target.name))" : target.name)
                    } catch {
                        DiagnosticsLog.error("hooks", "could not put back the hooks in \(target.file?.path ?? target.id): \(error)")
                    }
                }
                if !due.isEmpty {
                    context = Self.hookContext(env)
                    targets = HookTargets.list(context)
                }
            }
            DispatchQueue.main.async {
                if self.hookTargets != targets { self.hookTargets = targets }
                self.watchHookFiles(targets)
                self.announceRepair(putBack)
                if !putBack.isEmpty { self.checkHooks() }
            }
        }
    }

    /// Counts one putting back of a row; false once a row came back often
    /// enough this run that something must keep taking it out. Actions queue.
    private func noteRepair(_ id: String) -> Bool {
        let count = repairedThisRun[id, default: 0]
        guard count < 3 else { return false }
        repairedThisRun[id] = count + 1
        return true
    }

    /// Says once that lost hooks were put back.
    private func announceRepair(_ names: [String]) {
        guard !names.isEmpty else { return }
        DiagnosticsLog.info("hooks", "told the person the hooks came back in \(names.joined(separator: ", "))")
        Notifier.post(title: HooksPageStrings.repairedTitle, body: HooksPageStrings.repairedBody(names))
    }

    /// Watches the folders the hook files are in; a change to one of the
    /// files reads the rows again, and puts lost hooks back.
    private func watchHookFiles(_ targets: [HookTarget]) {
        guard running else { return }
        let files = Set(targets.flatMap { target -> [String] in
            guard let file = target.file?.resolvingSymlinksInPath() else { return [] }
            // Factory Droid's hooks.json beside its settings decides where its entries go (#242).
            let folder = file.deletingLastPathComponent()
            // Kilo's settings decide whether its plugin loads (#640).
            if target.provider == .kilo {
                let settings = AgentKiloConfig.files.map { folder.deletingLastPathComponent().appending(path: $0) }
                return [file.path] + settings.map { $0.resolvingSymlinksInPath().path }
            }
            guard target.provider == .droid else { return [file.path] }
            return [file.path, folder.appending(path: "hooks.json").path, folder.appending(path: "hooks/hooks.json").path]
        })
        guard files != watchedHookFiles else { return }
        watchedHookFiles = files
        let folders = Set(files.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
            .filter { ClaudeAccounts.isFolder($0) })
        let watcher = hookWatcher ?? AgentLogWatcher(queue: .main) { [weak self] paths, rescan in
            guard let self else { return }
            let watched = self.watchedHookFiles
            guard rescan || paths.contains(where: { watched.contains(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) })
            else { return }
            self.hookFilesChanged()
        }
        hookWatcher = watcher
        watcher.start(folders.sorted())
    }

    /// A hook file changed on disk: read again once things settle.
    private func hookFilesChanged() {
        guard !hookCheckDue else { return }
        hookCheckDue = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            self.hookCheckDue = false
            self.checkHooks()
            self.checkAgentHooks()
            self.syncAgentHooks()
            self.checkHookTargets(repair: true)
        }
    }

    /// Reinstall or Remove on one row, a copy of the file kept first.
    func changeHookTarget(_ target: HookTarget, install: Bool) {
        let env = hookEnvironment
        hookTargetsBusy.insert(target.id)
        actions.async {
            let failure: String?
            do {
                if install { try HookMaintenance.reinstall(target, env: env) } else { try HookMaintenance.takeOut(target, env: env) }
                failure = nil
                DiagnosticsLog.info("hooks", "\(install ? "reinstalled" : "removed") the hooks in \(target.file?.path ?? target.id)")
            } catch {
                failure = Self.failureText(error)
                DiagnosticsLog.error("hooks", "could not \(install ? "reinstall" : "remove") the hooks in \(target.file?.path ?? target.id): \(failure ?? "")")
            }
            DispatchQueue.main.async {
                self.hookTargetsBusy.remove(target.id)
                self.hookTargetFailures[target.id] = failure
                self.refreshAfterHookChange()
            }
        }
    }

    /// Takes the island out of every file it wrote into (#236); calls back
    /// with how many rows failed.
    func removeAllHooks(completion: @escaping (Int) -> Void = { _ in }) {
        let env = hookEnvironment
        let targets = hookTargets ?? []
        hookTargetsBusy.formUnion(targets.map(\.id))
        actions.async {
            let current = HookTargets.list(Self.hookContext(env))
            let failures = HookMaintenance.removeEverything(current, env: env)
            DiagnosticsLog.info("hooks", "removed every hook, \(failures.count) failed")
            DispatchQueue.main.async {
                self.hookTargetsBusy = []
                self.hookTargetFailures = failures.mapValues { Self.failureText($0) }
                self.refreshAfterHookChange()
                completion(failures.count)
            }
        }
    }

    /// Adds a config folder for an agent and puts its hooks in; why it
    /// could not be added, if it could not.
    func addHookFolder(_ provider: ClaudeSessionProvider, picked: URL) -> String? {
        let own = AgentHookInstaller.agentFolder(provider, home: home)
        switch AgentFolders.add(provider, picked: picked, defaultFolder: own) {
        case .failure(let failure): return HooksPageStrings.folderNotAdded(failure)
        case .success(let setting):
            let env = hookEnvironment
            actions.async {
                let target = HookTargets.list(Self.hookContext(env)).first { $0.id == setting.targetID }
                var failure: String?
                if let target {
                    do { try HookMaintenance.reinstall(target, env: env) } catch { failure = Self.failureText(error) }
                }
                DispatchQueue.main.async {
                    self.hookTargetFailures[setting.targetID] = failure
                    self.refreshAfterHookChange()
                }
            }
            return nil
        }
    }

    /// Adds a tool with Claude Code style hooks and puts its hooks in.
    func addCustomHookTool(name: String, file: URL) -> String? {
        switch CustomHookTools.add(name: name, file: file, accounts: accounts) {
        case .failure(let failure): return HooksPageStrings.toolNotAdded(failure)
        case .success(let tool):
            let env = hookEnvironment
            actions.async {
                let target = HookTargets.list(Self.hookContext(env)).first { $0.id == tool.targetID }
                var failure: String?
                if let target {
                    do { try HookMaintenance.reinstall(target, env: env) } catch { failure = Self.failureText(error) }
                }
                DispatchQueue.main.async {
                    self.hookTargetFailures[tool.targetID] = failure
                    self.refreshAfterHookChange()
                }
            }
            return nil
        }
    }

    /// Takes a folder or tool added by hand off the page, its hooks out first.
    func forgetHookTarget(_ target: HookTarget) {
        let env = hookEnvironment
        hookTargetsBusy.insert(target.id)
        actions.async {
            var failure: String?
            do { try HookMaintenance.forget(target, env: env) } catch { failure = Self.failureText(error) }
            if failure == nil {
                HookMaintenance.setOptOut(target.id, false, defaults: env.defaults)
                switch target.place {
                case .agent(let provider, let folder?):
                    AgentFolders.remove(AgentFolderSetting(agent: provider.rawValue, path: folder.path))
                case .custom(let tool):
                    CustomHookTools.remove(tool)
                default: break
                }
            }
            DispatchQueue.main.async {
                self.hookTargetsBusy.remove(target.id)
                self.hookTargetFailures[target.id] = failure
                if case .claude = target.place, failure == nil,
                   let account = self.accounts.first(where: { $0.settingsURL == target.file }) {
                    self.removeAccount(account)
                }
                self.refreshAfterHookChange()
            }
        }
    }

    private func refreshAfterHookChange() {
        checkHooks()
        checkAgentHooks()
        checkHookTargets()
    }

    static func failureText(_ error: Error) -> String {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        guard let failure = error as? ClaudeHookInstaller.Failure else { return error.localizedDescription }
        switch failure {
        case .unreadable: return text.settingsUnreadable
        case .unwritable(let reason): return reason
        case .busy: return text.settingsBusy
        case .noBackup: return text.settingsNoBackup
        }
    }

    /// One agent's hooks put in or taken out; why it failed, if it did.
    private static func changeAgentHooks(_ provider: ClaudeSessionProvider, install: Bool, home: URL, socket: String,
                                         bundle: String) -> String? {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        let failure: String?
        do {
            if install {
                try AgentHookInstaller.install(provider, home: home, socket: socket, bundle: bundle)
                AgentHookInstaller.noteInstalled(provider, home: home, bundle: bundle)
            } else {
                try AgentHookInstaller.remove(provider, home: home, bundle: bundle)
                HookRecords.forget(HookRecords.agentID(provider))
            }
            failure = nil
        } catch let error as ClaudeHookInstaller.Failure {
            switch error {
            case .unreadable: failure = text.settingsUnreadable
            case .unwritable(let reason): failure = reason
            case .busy: failure = text.settingsBusy
            case .noBackup: failure = text.settingsNoBackup
            }
        } catch {
            failure = error.localizedDescription
        }
        let change = install ? "installed" : "removed"
        if let failure {
            DiagnosticsLog.error("hooks", "\(provider.rawValue) hooks could not be \(change): \(failure)")
        } else {
            DiagnosticsLog.info("hooks", "\(provider.rawValue) hooks \(change)")
        }
        return failure
    }

    func checkBridge() {
        let home = home
        actions.async {
            let bridges = ClaudeBridgeInstaller.editors().map { ide in
                let installed = ClaudeBridgeInstaller.isInstalled(ide, home: home)
                return ClaudeBridgeStatus(ide: ide, installed: installed,
                                          outdated: installed && ClaudeBridgeInstaller.isOutdated(ide, home: home))
            }
            DispatchQueue.main.async { self.bridges = bridges }
        }
    }

    func checkJetBrains() {
        let home = home
        let notes = jetbrainsNotes
        actions.async {
            let found = ClaudeJetBrains.installed(home: home).map { ide in
                ClaudeJetBrainsStatus(ide: ide, state: ClaudeJetBrains.state(ide, home: home))
            }
            // An IDE that restarted or quit since the change has loaded or dropped the plugin.
            let done = found.filter { notes[$0.id]?.done(running: ClaudeJetBrains.processes($0.ide)) == true }.map(\.id)
            DispatchQueue.main.async {
                self.jetbrains = found
                for id in done where self.jetbrainsNotes[id] == notes[id] { self.jetbrainsNotes[id] = nil }
            }
        }
    }

    /// Puts the bridge plugin into a JetBrains IDE, or takes it out (#329).
    func changeJetBrains(_ ide: ClaudeJetBrainsIDE, install: Bool) {
        let home = home
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        actions.async {
            let failure = install ? ClaudeJetBrains.install(ide, home: home) : ClaudeJetBrains.remove(ide, home: home)
            let running = ClaudeJetBrains.processes(ide)
            let note: ClaudeJetBrainsNote? = switch failure {
            case nil where !running.isEmpty:
                .restart(install ? text.jetbrainsRestart(ide.name) : text.jetbrainsRestartRemoved(ide.name), until: running)
            case nil: nil
            case .missing?: .failed(text.jetbrainsMissing)
            case .other(let reason)?: .failed(reason)
            }
            DiagnosticsLog.info("hooks", "JetBrains bridge \(install ? "install" : "removal") in \(ide.plugin): \(failure.map { "\($0)" } ?? "done")")
            DispatchQueue.main.async {
                self.jetbrainsNotes[ide.id] = note
                self.checkJetBrains()
            }
        }
    }

    func installBridge(_ ide: ClaudeIDE) {
        let home = home
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        actions.async {
            let failure: String? = switch ClaudeBridgeInstaller.install(ide, home: home) {
            case nil: nil
            case .missing?: text.bridgeMissing
            case .noEditor?: text.editorMissing(ide.name)
            case .packaging?: text.bridgePackageFailed
            case .refused?: text.bridgeRefused(ide.name)
            case .other(let reason)?: reason
            }
            DispatchQueue.main.async {
                self.bridgeFailures[ide.bundle] = failure
                self.checkBridge()
            }
        }
    }

    // MARK: Hooks

    private func startServer(at path: String) {
        guard server == nil else { return }
        // Hooks get their own queue: a long transcript read must not keep a
        // session waiting on its hook.
        let created = ClaudeHookServer(path: path, queue: hookQueue) { [weak self] payload, connection in
            // A notice or question from `openbar` or a script (#410), not an
            // agent's hook. Only from this Mac: one coming through a remote
            // host's or a container's relay is let go unanswered.
            if IslandProtocol.isExternal(payload) {
                guard let self else { return connection.finish() }
                return self.queue.async {
                    if self.isRemotePeer(connection.peer) { return connection.finish() }
                    IslandNoticeService.shared.receive(payload, from: connection)
                }
            }
            // Only a permission waits for an answer; every other hook is let
            // go here, so a long read on the session queue never holds it.
            let delivered = Date()
            // The hook's own process and the shell running it end once let
            // go; the `claude` above them is read later (#311).
            let chain = ClaudePaneLink.ancestry(of: connection.peer)
            let envelope = AgentHookMessage.isEnvelope(payload)
            if envelope ? !AgentHookMessage.waits(payload) : !ClaudeHookMessage.isPermissionRequest(payload) {
                // A prompt: Claude Code reads, out of sight, that the person
                // reads its replies on the phone, for one sent from there
                // (#497), and the request for a last line for the island
                // (#658). Answered here and now, like the bare close it takes
                // the place of.
                if envelope {
                    // Another agent's prompt takes the request in its own form.
                    connection.finish(SessionSentenceRequest.shared.answer(agent: payload, from: connection.peer))
                } else {
                    let texts = [PhoneHint.hint(for: payload, origins: .shared, now: delivered),
                                 SessionSentenceRequest.shared.answer(to: payload)].compactMap { $0 }
                    connection.finish(texts.isEmpty ? nil : PhoneHint.hookReply(texts))
                }
            }
            self?.queue.async { self?.receive(payload, from: connection, at: delivered, chain: chain) }
        }
        server = created.start() ? created : nil
        if server == nil {
            DiagnosticsLog.error("sessions", "the hook socket could not be opened at \(path)")
        } else {
            DiagnosticsLog.info("sessions", "listening for hooks at \(path)")
        }
    }

    /// One hook event, on the queue.
    private func receive(_ payload: Data, from connection: ClaudeHookServer.Connection, at now: Date, chain: [Int32] = []) {
        // A hook that arrived as the section stopped goes back to the terminal.
        guard timer != nil else { return connection.finish() }
        if AgentHookMessage.isEnvelope(payload) { return receiveAgent(payload, from: connection, at: now, chain: chain) }
        // Devin CLI runs the hooks in Claude Code's settings too; its sessions
        // are heard through hooks of their own, so these are let go unanswered.
        if !isRemotePeer(connection.peer), AgentDevinClaudeHooks.isDevin(payload, peer: connection.peer) {
            return connection.finish()
        }
        // Grok CLI runs them too, with its own input; its sessions have hooks of their own.
        if AgentGrokClaudeHooks.isGrok(payload) { return connection.finish() }
        let request = UUID().uuidString
        guard var message = ClaudeHookMessage.decode(payload, requestID: request, now: now, policy: engine.policy) else {
            return connection.finish()
        }
        // A remote session's transcript is on its host, read through its connection.
        let remote = isRemotePeer(connection.peer)
        // With the Claude app's switch off, its Code tab's sessions are left
        // to the app, which asks there as it would without the island (#246).
        if !remote, !desktopShown, ClaudeDesktop.isCodeTab(entrypoint: engine.record(message.fact.sessionID)?.entrypoint) {
            return connection.finish()
        }
        if !remote, let transcript = message.transcript, !transcript.isEmpty { transcripts[message.fact.sessionID] = transcript }
        let session = message.fact.sessionID
        // A teammate in a pane of its own keeps no registry record: its hooks
        // tell its lead's team how it is, and it is never a row (#311).
        if !remote, engine.record(session) == nil, let link = paneLink(session, chain: chain) {
            connection.finish()
            if let transcript = message.transcript, !transcript.isEmpty { paneLinks[session]?.transcript = transcript }
            engine.ingest(paneHook: message.fact.event, lead: link.lead, name: link.name)
            if case .teamTasks = message.fact.event { taskStamps[link.lead] = nil }
            publish(now: now)
            return
        }
        switch message.fact.event {
        case .teamTasks, .teammateIdle: taskStamps[session] = nil
        default: break
        }
        // The person's approval rules come first (#513): Deny answers at once
        // with a reason Claude Code reads, Allow lets it through, and nothing
        // waits on the island or the phone. Ask keeps the card, even for a
        // session that would otherwise run without asking.
        let hookRuling = message.letsThrough.flatMap { permission in
            ApprovalRules.ruling(agent: .claude, cwd: ClaudeHookMessage.cwd(payload) ?? engine.record(session)?.cwd ?? "",
                                 permission: permission, local: !remote)
        }
        if message.isPermissionRequest, hiddenSession(session, cwd: nil, remote: remote) {
            // A hidden session's ask goes back to Claude Code's own prompt:
            // the hook is let go unanswered, and nothing waits on the island (#310).
            connection.finish()
            message = message.settled()
        } else if let permission = message.letsThrough, let outcome = hookRuling, outcome.action != .ask {
            connection.finish(outcome.action == .deny
                ? ClaudeHookMessage.ruleDenyReply(outcome.message)
                : ClaudeHookMessage.reply(.allow, suggestions: nil, approved: message.approvalInput))
            SessionAutoMode.log.add(ClaudeLetThrough(permission, at: now, outcome: outcome), to: session)
            message = message.settled()
        } else if hookRuling?.action != .ask, let permission = message.letsThrough,
           let reason = SessionAutoMode.shared.settings.passes(
               .claude, autoMode: SessionAutoMode.isAuto(claudeMode: message.fact.mode ?? engine.mode(of: session))) {
            // A session that runs without asking is never held (#234): its
            // tool goes ahead now, and its page lists it.
            connection.finish(ClaudeHookMessage.reply(.allow, suggestions: nil, approved: message.approvalInput))
            SessionAutoMode.log.add(ClaudeLetThrough(permission, at: now, reason: reason), to: session)
            message = message.settled()
        } else if message.isPermissionRequest {
            pending[request] = (connection, message.fact.sessionID, message.suggestions, message.questionInput,
                                message.approvalInput, message.planModes, now)
        } else {
            connection.finish()
        }
        // A turn's lines are written before its Stop hook runs; reading them
        // first tells whether it left work in the background, before a notice
        // calls it done.
        if !remote, case .stopped = message.fact.event, let path = transcripts[message.fact.sessionID] {
            read(path, session: message.fact.sessionID, now: now)
        }
        let before = phase(of: message.fact.sessionID)
        engine.ingest(hook: message.fact, now: now)
        publish(now: now)
        DiagnosticsJournal.shared.record(DiagnosticsJournal.make(
            agent: .claude, event: DiagnosticsJournal.label(message.fact.event), session: message.fact.sessionID,
            from: before, to: phase(of: message.fact.sessionID), at: now), at: now)
    }

    /// The state a session was last shown in; nil when it isn't listed. Queue.
    private func phase(of id: String) -> ClaudeSessionPhase? {
        published.first { $0.id == id }?.phase
    }

    /// One event of a hook agent (Gemini CLI, Copilot CLI, Cursor, OpenCode, Pi,
    /// Mistral Vibe, Devin CLI, Google Antigravity), on the queue.
    private func receiveAgent(_ payload: Data, from connection: ClaudeHookServer.Connection, at now: Date,
                              chain: [Int32] = []) {
        guard let decoded = AgentHookMessage.decode(payload, now: now, policy: engine.policy),
              shownAgents.contains(decoded.provider) else { return connection.finish() }
        // Qwen Code's helpers after a turn, and its idle notes inside one, aren't the session's (#239).
        if decoded.provider == .qwen, let session = decoded.events.first?.sessionID {
            if decoded.events.contains(where: { if case .ended = $0.kind { true } else { false } }) {
                qwenTurns.forget(session)
            } else if let fact = decoded.qwen, !qwenTurns.keep(session, turn: decoded.turn, fact: fact, at: now) {
                return connection.finish()
            }
        }
        if decoded.provider == .codebuddy, let session = decoded.events.first?.sessionID,
           let path = decoded.transcript, !path.isEmpty {
            codebuddyTranscripts[AgentHookEvent.id(.codebuddy, session)] = path
        }
        // The agent is the process above the hook's shells; OpenCode's plugin
        // writes from inside it.
        var pid = decoded.fromProxy ? 0 : AgentHookProcess.agent(fromHook: connection.peer, hint: decoded.pid)
        // The TRAE IDE's hook runs in a shell under its sandbox, both gone
        // once the hook is let go: its helper is found in the chain read when
        // the hook came (#317).
        if decoded.provider == .trae, let helper = AgentHookProcess.agent(inChain: chain) { pid = helper }
        // Kiro CLI's hooks run in its agent server, which has no terminal: its terminal UI has (#238).
        if decoded.provider == .kiro, pid > 1 { pid = AgentKiro.terminalProcess(of: pid) }
        if let attached = decoded.attached {
            proxied[AgentHookEvent.id(decoded.provider, attached)] = connection.peer
            return connection.finish()
        }
        if decoded.listens {
            listeners.removeValue(forKey: pid)?.finish()
            listeners[pid] = connection
            return
        }
        // A request the person chose Always proceed for goes ahead now (#234).
        var proceeded: String?
        if let asked = decoded.permission,
           hiddenSession(AgentHookEvent.id(decoded.provider, asked.session),
                         cwd: decoded.events.first?.cwd, remote: isRemotePeer(connection.peer)) {
            // A hidden session's ask goes back to its own prompt (#310).
            agentPending.removeValue(forKey: asked.request)?.connection.finish()
            connection.finish()
            proceeded = asked.request
        } else if let asked = decoded.permission, let permission = Self.allowable(decoded.events, request: asked.request),
           let outcome = ApprovalRules.ruling(agent: decoded.provider, cwd: decoded.events.first?.cwd ?? "",
                                              permission: permission, local: !isRemotePeer(connection.peer)),
           outcome.action != .ask,
           let reply = Self.agentReply(decoded.provider, outcome.action == .deny ? .deny : .allow) {
            // The person's approval rules come first (#513): Deny and Allow
            // answer the held hook at once, and nothing waits on the island.
            let id = AgentHookEvent.id(decoded.provider, asked.session)
            agentPending.removeValue(forKey: asked.request)?.connection.finish()
            connection.finish(reply)
            SessionAutoMode.log.add(ClaudeLetThrough(permission, at: now, outcome: outcome), to: id)
            proceeded = asked.request
        } else if let asked = decoded.permission, let reason = SessionAutoMode.shared.settings.passes(decoded.provider, autoMode: false),
           let permission = Self.allowable(decoded.events, request: asked.request),
           // An Ask rule keeps the card, past Always proceed (#513).
           ApprovalRules.ruling(agent: decoded.provider, cwd: decoded.events.first?.cwd ?? "", permission: permission,
                                local: !isRemotePeer(connection.peer))?.action != .ask,
           let reply = Self.agentReply(decoded.provider, .allow) {
            let id = AgentHookEvent.id(decoded.provider, asked.session)
            agentPending.removeValue(forKey: asked.request)?.connection.finish()
            connection.finish(reply)
            SessionAutoMode.log.add(ClaudeLetThrough(permission, at: now, reason: reason), to: id)
            proceeded = asked.request
        } else if let asked = decoded.permission {
            let id = AgentHookEvent.id(decoded.provider, asked.session)
            inspection.invalidate(id)
            agentPending.removeValue(forKey: asked.request)?.connection.finish()
            agentPending[asked.request] = (connection, id, now)
            agentInputs[asked.request] = decoded.input
            if decoded.provider == .minimax {
                // MiniMax gives its hook ten seconds: the island lets it go in
                // time for MiniMax to ask in its own dialog, whatever the tick (#320).
                queue.asyncAfter(deadline: .now() + AgentMiniMax.holdLimit + 0.05) { [weak self] in
                    guard let self else { return }
                    releaseAgents(now: Date())
                    publish(now: Date())
                }
            }
            agentSuggestions[asked.request] = decoded.suggestions
        } else {
            connection.finish()
        }
        // For the diagnostics journal: each session's state before these events.
        var heard: [AgentHookEvent] = []
        var before: [String: ClaudeSessionPhase?] = [:]
        for event in decoded.events where before[event.id] == nil { before[event.id] = .some(phase(of: event.id)) }
        for event in decoded.events {
            var agent = pid > 0 ? pid : event.pid
            var cwd = event.cwd
            // Hermes's gateway runs its hooks: the session's client and folder
            // come from Hermes's own notes, and a chat it answers isn't listed.
            if event.provider == .hermes {
                let hermes = AgentHermes.home(home: home)
                var fresh = false
                switch event.kind {
                case .prompt, .stopped, .started: fresh = true
                default: break
                }
                if case .ended = event.kind { hermesPlaces.forget(event.sessionID) }
                guard let place = hermesPlaces.place(
                    event.sessionID, hermes: hermes, now: now, fresh: fresh,
                    record: { AgentHermesStore.record($0, hermes: hermes) },
                    notes: { AgentHermesClients.notes(hermes: hermes) }, running: { AgentHermesClients.running() },
                    app: { AgentHermesClients.app() }) else { continue }
                agent = place.pid
                cwd = place.record?.cwd
                // Where the session is shown, as Hermes recorded it when it was made.
                if let client = place.record?.client, AgentHookMessage.hermesClients.contains(client),
                   hookAgents.entry(event.id)?.client != client {
                    hookAgents.ingest(AgentHookEvent(provider: .hermes, sessionID: event.sessionID, pid: agent, cwd: cwd,
                                                     date: event.date, kind: .client(client)), now: now)
                }
                // A title is made from the prompt: only read with previews on.
                if engine.policy.previews, let title = place.record?.title, hookAgents.entry(event.id)?.title != title {
                    hookAgents.ingest(AgentHookEvent(provider: .hermes, sessionID: event.sessionID, pid: agent, cwd: cwd,
                                                     date: event.date, kind: .title(title)), now: now)
                }
            }
            // Devin CLI names no folder: the agent's own is the session's.
            // The root is no folder: a process an app started sits there (the CodeBuddy IDE's agent, #319).
            // OpenCode 2's come from its background server, whose folder is no session's (#424).
            if cwd == nil, agent > 0, (hookAgents.entry(event.id)?.cwd ?? "").isEmpty,
               !(event.provider == .opencode && AgentOpenCodePlugin.servedBy(decoded.version)) {
                cwd = ClaudeSessionHosts.cwd(of: agent).flatMap { $0 == "/" ? nil : $0 }
            }
            var kind = event.kind
            switch kind {
            case .permission(let p) where p.requestID == proceeded, .heldPermission(let p) where p.requestID == proceeded:
                // Let through: nothing waits on the person.
                continue
            case .question where event.provider == .qwen && hookAgents.entry(event.id)?.permission != nil:
                // Qwen Code's dialog for a question or plan the island shows a card for.
                continue
            case .question where event.provider == .codebuddy:
                // CodeBuddy Code's dialog: for a tool the island let go, its card stays;
                // a question or a plan is read from the transcript and shown as one (#319).
                if hookAgents.entry(event.id)?.permission != nil { continue }
                if let tool = decoded.dialogTool, let path = decoded.transcript,
                   let asked = AgentCodeBuddy.asked(tool, transcript: path, cwd: cwd, at: now) {
                    kind = .permission(asked)
                }
            default: break
            }
            // A session run through the proxy is answered there: Vibe's hooks only hear of its requests.
            if event.provider == .vibe, !decoded.fromProxy, proxied[event.id] != nil {
                switch kind {
                case .permission, .question: continue
                default: break
                }
            }
            // Vibe's hooks carry no reply: with previews on, its session's log tells the last one.
            if event.provider == .vibe, engine.policy.previews, case .stopped(nil, let failed) = kind,
               let folder = decoded.transcript {
                kind = .stopped(lastText: AgentVibeLog.lastReply(in: folder), failed: failed)
            }
            // Hermes's hooks carry no reply: with previews on, its state.db tells the last one.
            if event.provider == .hermes, engine.policy.previews, case .stopped(nil, let failed) = kind {
                kind = .stopped(lastText: AgentHermesStore.lastReply(event.sessionID, hermes: AgentHermes.home(home: home)),
                                failed: failed)
            }
            // Antigravity's hooks carry no reply: with previews on, its transcript tells the last one.
            if event.provider == .antigravity, engine.policy.previews, case .stopped(nil, let failed) = kind,
               let path = decoded.transcript {
                kind = .stopped(lastText: AgentAntigravityLog.lastReply(in: path), failed: failed)
            }
            // Grok names its mode with every hook: only a change is news.
            if case .noAsk(let noAsk) = kind, hookAgents.entry(event.id)?.noAsk ?? false == noAsk { continue }
            // Grok's hooks name the model only for xAI's own: its session's summary names any. Its
            // title settles over the first turns, and `/rename` changes it; only with previews on.
            // `/effort` changes how hard it thinks between turns (#602).
            if event.provider == .grok, let path = decoded.transcript {
                switch kind {
                case .prompt, .stopped:
                    guard let summary = AgentGrokLog.summary(transcript: path) else { break }
                    let known = hookAgents.entry(event.id)
                    var told: [AgentHookEvent.Kind] = []
                    if known?.model == nil, let model = AgentGrokLog.model(summary: summary) { told.append(.model(model)) }
                    if engine.policy.previews, let title = AgentGrokLog.title(summary: summary), known?.title != title {
                        told.append(.title(title))
                    }
                    if let effort = AgentGrokLog.effort(summary: summary), known?.effort != effort { told.append(.effort(effort)) }
                    for kind in told {
                        hookAgents.ingest(AgentHookEvent(provider: .grok, sessionID: event.sessionID, pid: agent, cwd: cwd,
                                                         date: event.date, kind: kind), now: now)
                    }
                default: break
                }
            }
            // What the session used so far, once a turn ended; a limit it ran
            // into is looked up in the plan (#602).
            if event.provider == .grok {
                switch kind {
                case .stopped: readGrokUsage(event, pid: agent, cwd: cwd)
                case .failed(rateLimited: true): DispatchQueue.main.async { AgentUsageService.shared.checkGrokPlan() }
                default: break
                }
            }
            // A Qwen Code session heard first after its start: its log names the model.
            if event.provider == .qwen, hookAgents.entry(event.id)?.model == nil, let path = decoded.transcript {
                switch kind {
                case .prompt, .stopped:
                    if let model = AgentQwen.model(transcript: path) {
                        hookAgents.ingest(AgentHookEvent(provider: .qwen, sessionID: event.sessionID, pid: agent, cwd: cwd,
                                                         date: event.date, kind: .model(model)), now: now)
                    }
                default: break
                }
            }
            if event.provider == .codebuddy, case .client(let client) = kind, hookAgents.entry(event.id)?.client == client {
                // CodeBuddy tells its client with every event: only a change is news.
                continue
            }
            if event.provider == .codebuddy, case .model(let model) = kind, hookAgents.entry(event.id)?.model == model { continue }
            if event.provider == .minimax {
                if case .model(let model) = kind, hookAgents.entry(event.id)?.model == model { continue }
                switch kind {
                case .stopped where AgentMiniMax.waitsAfterStop(hookAgents.entry(event.id)?.permission):
                    // MiniMax stops the turn as its question or plan review
                    // opens, and waits there: the session waits on the person (#320).
                    continue
                case .permission(let asked) where AgentMiniMax.waitsAfterStop(asked):
                    minimaxWaits[event.id] = (asked.requestID, minimaxFolder(agent))
                case .prompt, .stopped, .ended:
                    minimaxWaits[event.id] = nil
                default: break
                }
            }
            // Qoder names its model with nearly every event, and the IDE its client: only a change is news (#318).
            if event.provider == .qoder, case .model(let model) = kind, hookAgents.entry(event.id)?.model == model { continue }
            if event.provider == .qoder, case .client(let client) = kind, hookAgents.entry(event.id)?.client == client { continue }
            // TRAE CLI names its model with every event: only a change is news (#317).
            if event.provider == .traecli, case .model(let model) = kind, hookAgents.entry(event.id)?.model == model { continue }
            if event.provider == .kimi, case .client(let client) = kind, hookAgents.entry(event.id)?.client == client {
                // Kimi tells its client with every event: only a change is news.
                continue
            }
            if event.provider == .kimi {
                // A session whose hooks Kimi Code's server runs is held there,
                // and answered there (#240).
                if hookAgents.entry(event.id)?.client == nil,
                   AgentKimiServer.serving(agent, folder: AgentKimi.folder(home: home)) != nil {
                    hookAgents.ingest(AgentHookEvent(provider: .kimi, sessionID: event.sessionID, pid: agent, cwd: cwd,
                                                     date: event.date, kind: .client(AgentKimi.kapClient)), now: now)
                }
                // A turn's end: the model that answered, and with previews on its answer, from the session's log.
                if case .stopped(nil, let failed) = kind, let folder = AgentKimi.sessionFolder(event.sessionID, home: home) {
                    let last = AgentKimi.lastTurn(wire: AgentKimi.wire(sessionFolder: folder), text: engine.policy.previews)
                    if let model = last.model, hookAgents.entry(event.id)?.model != model {
                        hookAgents.ingest(AgentHookEvent(provider: .kimi, sessionID: event.sessionID, pid: agent, cwd: cwd,
                                                         date: event.date, kind: .model(model)), now: now)
                    }
                    if let text = last.text { kind = .stopped(lastText: text, failed: failed) }
                }
            }
            if event.provider == .kiro {
                kind = kiroKind(kind, of: event, pid: agent, cwd: cwd, now: now)
            }
            if event.provider == .droid, let path = decoded.transcript {
                switch kind {
                case .prompt, .stopped, .started:
                    // The model can change at any prompt: the session's own settings name it.
                    if let model = AgentDroid.model(transcript: path, home: home), hookAgents.entry(event.id)?.model != model {
                        hookAgents.ingest(AgentHookEvent(provider: .droid, sessionID: event.sessionID, pid: agent, cwd: cwd,
                                                         date: event.date, kind: .model(model)), now: now)
                    }
                default: break
                }
                // Droid's Stop names its reply: with previews on, its transcript holds the text.
                if engine.policy.previews, case .stopped(nil, let failed) = kind, let message = decoded.replyID {
                    kind = .stopped(lastText: AgentDroid.reply(transcript: path, message: message), failed: failed)
                }
            }
            // Gemini CLI's and Copilot CLI's dialogs: what the second choice
            // offers, and whether this release's dialog takes the island's keys (#417).
            var answeredHere: Bool?
            var askLog: (URL, String?)?
            if event.provider == .gemini || event.provider == .copilot, case .permission(var asked) = kind {
                let version = event.provider == .copilot ? decoded.version : geminiVersion(of: agent)
                answeredHere = AgentTerminalApprovals.supports(event.provider, version: version)
                if event.provider == .gemini, let path = decoded.transcript {
                    // Gemini's settings and trusted folders say whether its dialog offers Always here.
                    if asked.offersAlways, !(AgentTerminalApprovals.geminiSettings(transcript: path).map {
                        AgentTerminalApprovals.geminiAllowsAlways(settings: $0, folder: cwd ?? "")
                    } ?? false) {
                        asked = asked.offering(always: false)
                    }
                    askLog = (URL(fileURLWithPath: path), nil)
                } else if event.provider == .copilot, decoded.via == nil,
                          let log = AgentTerminalApprovals.copilotEvents(folder: AgentHookInstaller.copilotFolder(home: home),
                                                                         session: event.sessionID) {
                    let ask = AgentTerminalApprovals.copilotAsk(lines: AgentTerminalApprovals.tail(log, limit: 64 * 1024),
                                                                since: asked.since)
                    if let ask, ask.offersAlways { asked = asked.offering(always: true) }
                    askLog = (log, ask?.request)
                }
                kind = .permission(asked)
            }
            let placed = AgentHookEvent(provider: event.provider, sessionID: event.sessionID, pid: agent,
                                        cwd: cwd, date: event.date, kind: kind)
            if case .permissionSettled(let request) = event.kind {
                // Answered in OpenCode itself: its plugin stops waiting too.
                for (key, waiting) in agentPending where waiting.session == placed.id && (request == nil || key == request) {
                    agentPending[key] = nil
                    agentInputs[key] = nil
                    agentSuggestions[key] = nil
                    waiting.connection.finish()
                }
            }
            hookAgents.ingest(placed, now: now)
            if let answeredHere, case .permission(let asked) = placed.kind {
                if !answeredHere { hookAgents.keepInAgent(placed.id, request: asked.requestID) }
                if let (log, copilot) = askLog {
                    terminalAsks[placed.id] = (asked.requestID, log, asked.since, copilot)
                }
            }
            heard.append(placed)
        }
        publish(now: now)
        for event in heard {
            DiagnosticsJournal.shared.record(DiagnosticsJournal.make(
                agent: event.provider, event: DiagnosticsJournal.label(event.kind), session: event.id,
                from: before[event.id] ?? nil, to: phase(of: event.id), at: now), at: now)
        }
    }

    /// What a held agent hook gets for a tool request the island answers by
    /// itself (#234, #513), in each agent's own form; the same as a click
    /// sends for a request with no questions.
    static func agentReply(_ provider: ClaudeSessionProvider, _ decision: ClaudeHookMessage.Decision) -> Data? {
        switch provider {
        case .vibe: return AgentHookMessage.vibeReply(decision)
        case .deepseek: return AgentDeepSeek.reply(decision)
        case .commandcode: return AgentCommandCode.reply(decision)
        case .zcode: return AgentHookMessage.zcodeReply(decision)
        case .qoder: return AgentQoder.reply(decision)
        case .qwen: return AgentQwen.reply(decision)
        case .kiro: return AgentKiro.reply(decision)
        case .codebuddy: return AgentCodeBuddy.reply(decision)
        case .minimax: return AgentMiniMax.reply(decision)
        case .traecli: return AgentTrae.reply(decision)
        case .mimo: return AgentMiMo.reply(decision)
        case .kilo: return AgentKilo.reply(decision)
        case .ohmypi: return AgentOhMyPi.reply(decision)
        default: return AgentHookMessage.opencodeReply(decision)
        }
    }

    /// The request among an agent's events that a plain allow answers: a
    /// tool's, never a question.
    static func allowable(_ events: [AgentHookEvent], request: String) -> ClaudePermission? {
        for event in events {
            switch event.kind {
            case .permission(let p) where p.requestID == request && !p.asksQuestions,
                 .heldPermission(let p) where p.requestID == request && !p.asksQuestions:
                return p
            default: continue
            }
        }
        return nil
    }

    /// Asks Grok CLI what a session used, off the queue: `grok usage` reads
    /// the session's own ledger and tells nobody (#602).
    private func readGrokUsage(_ event: AgentHookEvent, pid: Int32, cwd: String?) {
        let home = home
        // The CLI writes the turn into the ledger as it ends.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let used = AgentGrokReader.sessionTotal(event.sessionID, home: home) else { return }
            self?.queue.async {
                // Closed meanwhile: nothing brings it back.
                guard let self, self.hookAgents.entry(event.id) != nil else { return }
                let now = Date()
                self.hookAgents.ingest(AgentHookEvent(provider: .grok, sessionID: event.sessionID, pid: pid, cwd: cwd, date: now,
                                                      kind: .usage(key: "grok", tokens: used.tokens, cost: used.cost)), now: now)
                self.publish(now: now)
            }
        }
    }

    /// What Kiro CLI's session files add to an event (#238): at a start or a
    /// prompt, its title (previews on) and model from `session.json`; at a
    /// turn's end, with previews on, the reply its log holds, which its
    /// `Stop` doesn't carry.
    private func kiroKind(_ kind: AgentHookEvent.Kind, of event: AgentHookEvent, pid: Int32, cwd: String?,
                          now: Date) -> AgentHookEvent.Kind {
        switch kind {
        case .started, .prompt, .stopped: break
        default: return kind
        }
        guard let folder = AgentKiro.sessionFolder(event.sessionID, folder: AgentKiro.folder(home: home)) else { return kind }
        let details = AgentKiro.details(sessionFolder: folder)
        let entry = hookAgents.entry(event.id)
        func tell(_ told: AgentHookEvent.Kind) {
            hookAgents.ingest(AgentHookEvent(provider: .kiro, sessionID: event.sessionID, pid: pid, cwd: cwd,
                                             date: event.date, kind: told), now: now)
        }
        if let model = details.model, entry?.model != model { tell(.model(model)) }
        if engine.policy.previews, let title = details.title, entry?.title != title { tell(.title(title)) }
        if engine.policy.previews, case .stopped(nil, let failed) = kind,
           let reply = AgentKiro.lastTurn(log: folder.appending(path: "messages.jsonl"), text: true).reply {
            return .stopped(lastText: reply, failed: failed)
        }
        return kind
    }

    /// Kiro CLI's turns the person cancelled with Escape while it worked:
    /// Kiro runs no hook for that, its session's log tells (#238).
    private func endCancelledKiroTurns(now: Date) {
        let kiro = AgentKiro.folder(home: home)
        for entry in hookAgents.entries.values where entry.provider == .kiro && entry.permission == nil {
            guard let started = entry.turnStarted, entry.turnEnded.map({ $0 < started }) ?? true,
                  now.timeIntervalSince(entry.heard) > Self.kiroQuiet,
                  let folder = AgentKiro.sessionFolder(entry.sessionID, folder: kiro) else { continue }
            let last = AgentKiro.lastTurn(log: folder.appending(path: "messages.jsonl"), text: engine.policy.previews)
            guard last.ended, last.at.map({ $0 >= started.addingTimeInterval(-2) }) ?? false else { continue }
            hookAgents.ingest(AgentHookEvent(provider: .kiro, sessionID: entry.sessionID, pid: entry.pid, cwd: entry.cwd,
                                             date: now, kind: .stopped(lastText: last.reply, failed: false)), now: now)
        }
    }

    /// How long a Kiro CLI turn is quiet before its log is read for an end.
    private static let kiroQuiet: TimeInterval = 3

    /// CodeBuddy Code's turns the person ended by saying no in its own
    /// dialog, or by cancelling its question or plan there: CodeBuddy runs no
    /// hook for that, its transcript tells (#319).
    private func endDeclinedCodeBuddyTurns(now: Date) {
        for entry in hookAgents.entries.values where entry.provider == .codebuddy && entry.turnOpen {
            let waits = entry.asking || entry.permission?.inAgentDialog == true || entry.permission?.asksQuestions == true
                || entry.permission?.tool == AgentCodeBuddy.planTool
            let id = AgentHookEvent.id(.codebuddy, entry.sessionID)
            guard waits, now.timeIntervalSince(entry.heard) > Self.kiroQuiet,
                  let path = codebuddyTranscripts[id], AgentCodeBuddy.declined(transcript: path) else { continue }
            hookAgents.ingest(AgentHookEvent(provider: .codebuddy, sessionID: entry.sessionID, pid: entry.pid, cwd: entry.cwd,
                                             date: now, kind: .stopped(lastText: nil, failed: false)), now: now)
        }
        for id in codebuddyTranscripts.keys where !hookAgents.owns(id) { codebuddyTranscripts[id] = nil }
    }

    /// MiniMax's questions and plan reviews the person closed in its own
    /// dialog: a dismissed question or a skipped plan runs no hook, its
    /// store says the request no longer waits (#320).
    private func endDismissedMiniMaxWaits(now: Date) {
        for (id, wait) in minimaxWaits {
            guard let entry = hookAgents.entry(id), entry.permission?.requestID == wait.request else {
                minimaxWaits[id] = nil
                continue
            }
            guard AgentMiniMax.closed(wait.request, folder: wait.folder) else { continue }
            minimaxWaits[id] = nil
            hookAgents.ingest(AgentHookEvent(provider: .minimax, sessionID: entry.sessionID, pid: entry.pid, cwd: entry.cwd,
                                             date: now, kind: .stopped(lastText: nil, failed: false)), now: now)
        }
    }

    /// The data folder a MiniMax process keeps: its own `MINIMAX_DATA_DIR`
    /// when it was started with one, else the island's reading of it.
    private func minimaxFolder(_ pid: Int32) -> URL {
        let environment = pid > 1 ? ClaudeSessionHosts.environment(of: pid, keys: ["MINIMAX_DATA_DIR", "MAVIS_DATA_DIR"]) : [:]
        return AgentMiniMax.folder(home: home, environment: environment.isEmpty ? ProcessInfo.processInfo.environment : environment)
    }

    /// Lets Qwen Code's held requests go unanswered, so it asks in its own
    /// dialog: the person went to answer there (#239).
    private func releaseHeld(_ id: String) {
        queue.async { [self] in
            for (request, waiting) in agentPending where waiting.session == id {
                agentPending[request] = nil
                agentInputs[request] = nil
                agentSuggestions[request] = nil
                waiting.connection.finish()
                hookAgents.moveToDialog(id, request: request)
            }
            publish(now: Date())
        }
    }

    /// Lets go of OpenCode and ZCode requests whose session left, whose
    /// hook went away (ZCode stops it once answered there) or that waited
    /// too long, and of listeners whose OpenCode quit.
    private func releaseAgents(now: Date) {
        hookAgents.prune(now: now)
        settleTerminalAsks(now: now)
        hermesPlaces.keep(Set(hookAgents.entries.values.filter { $0.provider == .hermes }.map(\.sessionID)))
        for (request, waiting) in agentPending {
            let entry = hookAgents.entry(waiting.session)
            let current = entry?.permission?.requestID == request
            // Qwen Code stops waiting for its hook after a minute and asks in
            // its own dialog, which the island then answers with keys (#239).
            // Command Code's mod lets its dialog ask once the island lets go (#324).
            let limit = entry?.provider == .codebuddy ? AgentCodeBuddy.holdLimit
                : entry?.provider == .commandcode ? AgentCommandCode.holdLimit
                : entry?.provider == .minimax ? AgentMiniMax.holdLimit
                : entry?.provider == .traecli ? AgentTrae.holdLimit : AgentQwen.holdLimit
            let held = entry?.provider == .qwen || entry?.provider == .codebuddy || entry?.provider == .commandcode
                || entry?.provider == .minimax || entry?.provider == .traecli
            if current, held, !waiting.connection.peerIsGone,
               entry?.provider == .minimax ? now.timeIntervalSince(waiting.since) >= limit : now.timeIntervalSince(waiting.since) > limit {
                agentPending[request] = nil
                waiting.connection.finish()
                hookAgents.moveToDialog(waiting.session, request: request)
                continue
            }
            guard !current || waiting.connection.isClosed || waiting.connection.peerIsGone
                || now.timeIntervalSince(waiting.since) > Self.permissionDeadline
            else { continue }
            agentPending[request] = nil
            agentInputs[request] = nil
            agentSuggestions[request] = nil
            waiting.connection.finish()
            if current { hookAgents.resolve(waiting.session, request: request) }
        }
        for (id, proxy) in proxied where !AgentHookSessions.isAlive(proxy) { proxied[id] = nil }
        for (pid, listener) in listeners where listener.isClosed || !AgentHookSessions.isAlive(pid) {
            listeners[pid] = nil
            listener.finish()
        }
    }

    /// Gemini CLI and Copilot CLI tell no hook when their dialog is turned
    /// down there: their session's log does, and the island's card goes (#417).
    private func settleTerminalAsks(now: Date) {
        for (id, ask) in terminalAsks {
            guard let entry = hookAgents.entry(id), entry.permission?.requestID == ask.request else {
                terminalAsks[id] = nil
                continue
            }
            let lines = AgentTerminalApprovals.tail(ask.log, limit: 64 * 1024)
            // Copilot may log its prompt a moment after telling of it; until
            // then no completion can be told to be this prompt's.
            var copilot = ask.copilot
            if entry.provider == .copilot, copilot == nil {
                guard let found = AgentTerminalApprovals.copilotAsk(lines: lines, since: ask.since) else { continue }
                terminalAsks[id]?.copilot = found.request
                if found.offersAlways { hookAgents.offerAlways(id, request: ask.request) }
                copilot = found.request
            }
            guard let settled = AgentTerminalApprovals.settled(entry.provider, lines: lines, since: ask.since,
                                                               request: copilot) else { continue }
            terminalAsks[id] = nil
            let kind: AgentHookEvent.Kind = .permissionSettled(ask.request)
            hookAgents.ingest(AgentHookEvent(provider: entry.provider, sessionID: entry.sessionID, pid: entry.pid,
                                             cwd: entry.cwd, date: now, kind: kind), now: now)
            // Turning it down there ends the turn, and no hook says so.
            if settled == .denied {
                hookAgents.ingest(AgentHookEvent(provider: entry.provider, sessionID: entry.sessionID, pid: entry.pid,
                                                 cwd: entry.cwd, date: now, kind: .stopped(lastText: nil, failed: false)), now: now)
            }
        }
    }

    /// The Gemini CLI release an agent process runs, from the package its
    /// script belongs to, or the `gemini` command's when that can't be read.
    private func geminiVersion(of pid: Int32) -> String? {
        if pid > 0, let known = geminiVersions[pid] { return known }
        var version = pid > 0 ? AgentTerminalApprovals.geminiVersion(arguments: AgentAider.arguments(of: pid)) : nil
        if version == nil, let command = AgentCLI.locate(.gemini, path: ProcessInfo.processInfo.environment["PATH"], home: home) {
            version = AgentTerminalApprovals.packageVersion(above: command, name: AgentTerminalApprovals.geminiPackage)
        }
        // A version not read yet is looked for again at the next ask.
        if pid > 0, version != nil {
            geminiVersions = geminiVersions.filter { AgentHookSessions.isAlive($0.key) }
            geminiVersions[pid] = .some(version)
        }
        return version
    }

    /// Lets go of hooks whose question was answered in the terminal, whose
    /// hook went away, or that waited as long as Claude Code allows.
    private func releaseSettled(now: Date) {
        for (request, waiting) in pending {
            let current = engine.holds(request, for: waiting.session)
            guard !current || waiting.connection.peerIsGone || now.timeIntervalSince(waiting.since) > Self.permissionDeadline
            else { continue }
            pending[request] = nil
            waiting.connection.finish()
            if current { engine.resolvePermission(requestID: request) }
        }
    }

    /// Reads the accounts again and whether each holds the hooks.
    func checkHooks() {
        let home = home
        let command = ClaudeHookInstaller.command(socket: Self.socketPath(home: home), bundle: Self.bundleID)
        let bundle = Self.bundleID
        actions.async {
            let accounts = ClaudeAccounts.all(home: home)
            var states: [String: ClaudeAccountHooks] = [:]
            for account in accounts {
                states[account.id] = Self.hookState(account.settingsURL, command: command, bundle: bundle)
            }
            DispatchQueue.main.async {
                if self.accounts != accounts {
                    self.accounts = accounts
                    self.updateAccountLabels()
                }
                if self.accountHooks != states {
                    let summary = accounts.map { "\($0.name)=\(states[$0.id].map { "\($0)" } ?? "?")" }.joined(separator: " ")
                    DiagnosticsLog.info("hooks", "claude hooks: \(summary)")
                    self.accountHooks = states
                }
                let shown = accounts.filter { !$0.hidden }
                self.hooksInstalled = shown.isEmpty ? false : shown.allSatisfy { states[$0.id] == .installed }
            }
        }
    }

    static func hookState(_ url: URL, command: String, bundle: String) -> ClaudeAccountHooks {
        guard let settings = try? ClaudeHookInstaller.read(url) else { return .unreadable }
        if ClaudeHookInstaller.isInstalled(in: settings, command: command) { return .installed }
        return ClaudeHookInstaller.hasAny(in: settings, bundle: bundle) ? .outdated : .missing
    }

    /// Puts the hooks into every account shown, or takes them out of every
    /// account, hidden ones too. With `only`, into or out of that one.
    func installHooks(_ install: Bool, only: ClaudeAccount? = nil) {
        let home = home
        let bundle = Self.bundleID
        let command = ClaudeHookInstaller.command(socket: Self.socketPath(home: home), bundle: bundle)
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        actions.async {
            let all = ClaudeAccounts.all(home: home)
            let accounts = only.map { [$0] } ?? (install ? ClaudeAccounts.toInstall(all, home: home) : all)
            var failures: [String: String] = [:]
            // Two folders whose settings are one linked file change it once.
            var done = Set<String>()
            for account in accounts {
                let file = account.settingsURL.resolvingSymlinksInPath().path
                guard done.insert(file).inserted else { continue }
                // Taking out never makes a settings file that was not there.
                if !install, (try? ClaudeHookInstaller.contents(account.settingsURL)) == nil { continue }
                if let failure = Self.changeHooks(account.settingsURL, install: install, command: command,
                                                  bundle: bundle, text: text) {
                    failures[account.id] = failure
                }
            }
            DispatchQueue.main.async {
                let names = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
                self.hookFailure = failures.isEmpty ? nil
                    : failures.count == 1 && accounts.count == 1 ? failures.values.first
                    : failures.sorted { $0.key < $1.key }.map { "\(names[$0.key] ?? $0.key): \($0.value)" }.joined(separator: "; ")
                self.checkHooks()
            }
        }
    }

    private static func changeHooks(_ url: URL, install: Bool, command: String, bundle: String,
                                    text: NotchClaudeSessionStrings) -> String? {
        let failure: String?
        do {
            try ClaudeHookInstaller.update(url) { settings in
                install ? ClaudeHookInstaller.installing(into: settings, command: command, bundle: bundle)
                    : ClaudeHookInstaller.removing(from: settings, bundle: bundle)
            }
            if install {
                HookRecords.noteInstalled(HookRecords.claudeID(url), file: url, marker: ClaudeHookInstaller.marker(bundle: bundle))
            } else {
                HookRecords.forget(HookRecords.claudeID(url))
            }
            failure = nil
        } catch let error as ClaudeHookInstaller.Failure {
            switch error {
            case .unreadable: failure = text.settingsUnreadable
            case .unwritable(let reason): failure = reason
            case .busy: failure = text.settingsBusy
            case .noBackup: failure = text.settingsNoBackup
            }
        } catch {
            failure = error.localizedDescription
        }
        let change = install ? "installed" : "removed"
        if let failure {
            DiagnosticsLog.error("hooks", "claude hooks could not be \(change) in \(url.path): \(failure)")
        } else {
            DiagnosticsLog.info("hooks", "claude hooks \(change) in \(url.path)")
        }
        return failure
    }

    // MARK: Accounts (#216)

    private func updateAccountLabels() {
        var labels = ClaudeAccounts.labels(sessions, accounts: accounts, home: home)
        // A second Codex home and a tool added by hand say which they are (#236).
        labels.merge(HookTargets.labels(sessions)) { current, _ in current }
        if labels != accountLabels { accountLabels = labels }
    }

    func renameAccount(_ account: ClaudeAccount, to name: String) {
        ClaudeAccounts.rename(account, to: name)
        checkHooks()
    }

    func setAccountHidden(_ account: ClaudeAccount, _ hidden: Bool) {
        ClaudeAccounts.setHidden(account, hidden)
        checkHooks()
    }

    @discardableResult
    func addAccount(_ folder: URL) -> Bool {
        defer { checkHooks() }
        return ClaudeAccounts.add(folder, home: home) != nil
    }

    func removeAccount(_ account: ClaudeAccount) {
        ClaudeAccounts.remove(account)
        checkHooks()
    }

    /// Brings the session's terminal forward. Calls back on the main thread
    /// with whether the window was found, or that the session's tmux or
    /// zellij has no terminal attached (#235).
    func openHost(_ session: ClaudeSession, completion: @escaping (ClaudeHostOpen) -> Void = { _ in }) {
        acknowledge(session.id)
        if session.provider == .qwen || session.provider == .kiro || session.provider == .codebuddy || session.provider == .commandcode
            || session.provider == .minimax || session.provider == .traecli {
            releaseHeld(session.id)
        }
        if session.id == ClaudeSessionSample.id { return completion(.missing) }
        if session.provider == .codex, session.host.remoteAlias != nil {
            // A host's Codex runs in a terminal there, which nothing here shows.
            return DispatchQueue.main.async { completion(.missing) }
        }
        if let alias = session.host.remoteAlias {
            // Its pane comes forward in the host's tmux; no window here shows it.
            queue.async { [self] in
                guard let link = remoteLinks[alias] else { return DispatchQueue.main.async { completion(.missing) } }
                let pane = remoteSnapshots[alias]?.panes[session.id]
                link.perform { link in
                    let found = link.focus(pid: session.pid, session: session.id)
                    // A container's session: its devcontainer's VS Code window,
                    // else a terminal attached to its tmux (issue #330).
                    let opened = link.isContainer ? ContainerOpen.open(link: link, pane: found ? pane : nil) : nil
                    DispatchQueue.main.async { completion(opened ?? (found ? .opened : .missing)) }
                }
            }
            return
        }
        if session.origin != nil {
            // The Claude app shows it; no terminal does (#246).
            return actions.async {
                let opened = ClaudeDesktop.open(session)
                DispatchQueue.main.async { completion(opened ? .opened : .missing) }
            }
        }
        if session.provider == .deepseek {
            // `dsh web` shows its sessions on its own page in the browser; the
            // Desktop app and a terminal come forward as any app's (#321).
            queue.async { [self] in
                let page = hookAgents.entry(session.id).flatMap { AgentDeepSeek.page(client: $0.client) }
                DispatchQueue.main.async { [self] in
                    guard let page else { return openHostFocus(session, completion: completion) }
                    completion(NSWorkspace.shared.open(page) ? .opened : .missing)
                }
            }
            return
        }
        if session.provider == .kimi, session.served {
            // `kimi web` shows it in the browser, at its own page; the Kimi
            // Code app in its window, which comes forward as any app's (#240).
            queue.async { [self] in
                let folder = AgentKimi.folder(home: home)
                let entry = hookAgents.entry(session.id)
                let server = entry.flatMap { AgentKimiServer.server(for: $0.pid, client: $0.client, folder: folder) }
                DispatchQueue.main.async { [self] in
                    // The app's window, by its own process: whatever started it.
                    if let server, server.product == AgentKimiServer.appProduct,
                       let app = NSRunningApplication(processIdentifier: server.pid) {
                        return completion(app.activate() ? .opened : .missing)
                    }
                    let page = server.flatMap { server in
                        entry.flatMap { AgentKimiServer.page(server, session: $0.sessionID, token: AgentKimiServer.token(folder: folder)) }
                    }
                    // The list of sessions is read on the main thread.
                    guard let page else { return openHostFocus(session, completion: completion) }
                    completion(NSWorkspace.shared.open(page) ? .opened : .missing)
                }
            }
            return
        }
        openHostFocus(session, completion: completion)
    }

    /// An agent team's teammate in a pane of its own, as a session the hosts
    /// can reach: its lead's row with the teammate's process (#311).
    private func teammateTarget(_ name: String, of lead: ClaudeSession) -> ClaudeSession? {
        guard let link = paneLinks.values.first(where: { $0.lead == lead.id && $0.name == name }),
              kill(link.pid, 0) == 0 else { return nil }
        var target = lead
        target.pid = link.pid
        target.host = ClaudeSessionHosts.host(of: link.pid)
        target.waitingFor = nil
        target.phase = .idle
        return target
    }

    /// Shows a teammate's own pane; one inside its lead shows the lead (#311).
    func openTeammate(_ name: String, of lead: ClaudeSession, completion: @escaping (ClaudeHostOpen) -> Void) {
        queue.async { [self] in
            guard let target = teammateTarget(name, of: lead) else {
                return DispatchQueue.main.async { self.openHost(lead, completion: completion) }
            }
            let homes = ClaudeSessionRegistryReader.homes(home)
            actions.async {
                let result = ClaudeHostFocus.open(target, homes: homes)
                DispatchQueue.main.async { completion(result) }
            }
        }
    }

    /// Types a reply into a teammate's own pane (#311). Its asks wait in the
    /// lead's terminal, never its own, so it takes one at any time.
    func sendTeammate(_ text: String, to name: String, of lead: ClaudeSession,
                      completion: @escaping (SendFailure?) -> Void) {
        let reply = NotchClaudeSessionsSupport.reply(text) ?? ""
        guard !reply.isEmpty else { return completion(.unreachable) }
        queue.async { [self] in
            guard let target = teammateTarget(name, of: lead) else {
                return DispatchQueue.main.async { completion(.unreachable) }
            }
            let bridge = ClaudeTerminalBridge.folder(home: home)
            actions.async {
                let failure = ClaudeTerminalReply.send(reply, to: target, bridge: bridge)
                DispatchQueue.main.async { completion(failure) }
            }
        }
    }

    private func openHostFocus(_ session: ClaudeSession, completion: @escaping (ClaudeHostOpen) -> Void) {
        let homes = ClaudeSessionRegistryReader.homes(home)
        let terminal = ClaudeTerminalLauncher.preferred(from: sessions)
        actions.async {
            let result = session.background != nil
                ? (ClaudeHostFocus.attach(session, terminal: terminal) ? .opened : .missing)
                : ClaudeHostFocus.open(session, homes: homes)
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Attaches a detached tmux or zellij session in a new window of the
    /// person's terminal, with the line `openHost` gave.
    func attachDetached(_ line: String, completion: @escaping (Bool) -> Void = { _ in }) {
        let terminal = ClaudeTerminalLauncher.preferred(from: sessions)
        actions.async {
            let opened = ClaudeTerminalLauncher.open(line, terminal: terminal)
            DispatchQueue.main.async { completion(opened) }
        }
    }

    // MARK: Remote hosts

    /// Starts a connection for each host turned on and ends the others. On the queue.
    private func syncRemote(_ wanted: [RemoteHost]) {
        let aliases = Set(wanted.map(\.alias))
        for (alias, link) in remoteLinks where !link.isContainer && !aliases.contains(alias) { dropLink(alias) }
        // Connections reach the island through its socket, so they wait for it.
        guard let socket = server?.path else { return publishRemoteStates() }
        for host in wanted where remoteLinks[host.alias] == nil {
            let link = RemoteHostLink(alias: host.alias, bundle: Self.bundleID, localSocket: socket)
            attach(link)
            // The host's Codex, joined like this Mac's once its socket is
            // forwarded and its daemon runs (issue #200).
            let client = CodexSessionClient(socket: URL(fileURLWithPath: link.codexSocket), remoteAlias: host.alias,
                                            ready: { [weak link] in link?.codexReady ?? false })
            startRemoteCodex(client, alias: host.alias)
            link.start()
        }
        publishRemoteStates()
    }

    /// Starts a connection for each container picked and ends the others
    /// (issue #330, docs/containers.md). On the queue.
    private func syncContainers(_ wanted: [ContainerTarget]) {
        let aliases = Set(wanted.map(\.alias))
        for (alias, link) in remoteLinks where link.isContainer && !aliases.contains(alias) { dropLink(alias) }
        // The relay hands every hook to the island's server, so it waits for it.
        guard let server else { return publishRemoteStates() }
        let hooks = hookQueue
        for target in wanted where remoteLinks[target.alias] == nil {
            let link = RemoteHostLink(container: target, bundle: Self.bundleID) { [weak server] descriptor, peer in
                hooks.async {
                    guard let server, server.isRunning else { _ = Darwin.close(descriptor); return }
                    server.adopt(descriptor, peer: peer)
                }
            }
            attach(link)
            // Codex in the container, through `docker exec` to its daemon's socket.
            let client = CodexSessionClient(connect: { [weak link] in
                guard let command = link?.containerCommand else { throw CodexSocketError(description: "no container yet") }
                return try ContainerCodex.connect(command)
            }, remoteAlias: target.alias, ready: { [weak link] in link?.codexReady ?? false })
            startRemoteCodex(client, alias: target.alias)
            link.start()
        }
        publishRemoteStates()
    }

    /// Ends a host's or a container's connection and forgets what it showed. On the queue.
    private func dropLink(_ alias: String) {
        remoteLinks[alias]?.stop()
        if let client = remoteCodex.removeValue(forKey: alias) {
            // Waits a moment for its thread, so not on the queue.
            DispatchQueue.global(qos: .utility).async { client.stop() }
            publish(now: Date())
        }
        remoteLinks[alias] = nil
        remoteSnapshots[alias] = nil
        remoteTails = remoteTails.filter { !$0.key.hasPrefix(alias + "\n") }
    }

    private func startRemoteCodex(_ client: CodexSessionClient, alias: String) {
        remoteCodex[alias] = client
        client.start { [weak self] in self?.queue.async { self?.publish(now: Date()) } }
    }

    /// Hands the link's states and looks on to the island. On the queue.
    private func attach(_ link: RemoteHostLink) {
        let alias = link.alias
        link.onState = { [weak self, weak link] state in
            guard let self, let link else { return }
            if !state.isConnected {
                // A host that went away takes its sessions with it, and
                // nothing else waits on it.
                queue.async { [self] in
                    guard self.remoteLinks[alias] === link, self.remoteSnapshots.removeValue(forKey: alias) != nil else { return }
                    self.refresh()
                }
            }
            DispatchQueue.main.async { [self] in
                guard self.running else { return }
                if self.remoteStates[alias].map(Self.remoteKind) != Self.remoteKind(state) {
                    DiagnosticsLog.info("remote", "host \(alias) \(Self.remoteKind(state))")
                }
                self.remoteStates[alias] = state
            }
        }
        link.onSnapshot = { [weak self, weak link] snapshot in
            self?.queue.async { [weak self] in
                guard let self, let link, remoteLinks[alias] === link else { return }
                ingestRemote(alias, snapshot)
            }
        }
        remoteLinks[alias] = link
    }

    /// Settings forgets hosts that are no longer listed.
    /// A host's state in a word or two, for the log; why it is down, too.
    static func remoteKind(_ state: RemoteHostState) -> String {
        switch state {
        case .connecting: return "connecting"
        case .connected: return "connected"
        case .disconnected(let reason, _): return "disconnected: \(reason)"
        }
    }

    private func publishRemoteStates() {
        let aliases = Set(remoteLinks.keys)
        DispatchQueue.main.async { [self] in
            remoteStates = remoteStates.filter { aliases.contains($0.key) }
            remoteFailures = remoteFailures.filter { aliases.contains($0.key) }
        }
    }

    /// What one look at a host found: its sessions for the next reading of
    /// the registry, and the new lines of their transcripts now. On the queue.
    private func ingestRemote(_ alias: String, _ snapshot: RemoteSnapshot) {
        guard timer != nil else { return }
        let now = Date()
        let isNew = remoteSnapshots[alias]?.records.map(\.sessionID) != snapshot.records.map(\.sessionID)
        remoteSnapshots[alias] = snapshot
        let owners = Dictionary(snapshot.transcripts.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        let prefix = alias + "\n"
        for chunk in snapshot.chunks {
            guard let session = owners[chunk.path] else { continue }
            let key = prefix + chunk.path
            var entry = remoteTails[key] ?? (RemoteTranscriptTail(), ClaudeTranscriptReader(policy: engine.policy, path: chunk.path))
            let taken = entry.tail.take(chunk)
            if taken.restarted, chunk.offset == 0 { entry.reader = ClaudeTranscriptReader(policy: engine.policy, path: chunk.path) }
            var facts: [ClaudeTranscriptFact] = []
            for line in taken.lines {
                facts.append(contentsOf: entry.reader.parse(RemoteClock.line(line, by: snapshot.clockOffset), now: now))
            }
            remoteTails[key] = entry
            if !facts.isEmpty { engine.ingest(sessionID: session, facts: facts, now: now) }
        }
        remoteTails = remoteTails.filter { !$0.key.hasPrefix(prefix) || owners[String($0.key.dropFirst(prefix.count))] != nil }
        // A session that came or went shows at once, not at the next tick.
        if isNew { refresh() }
    }

    /// Whether a hook came through a remote host's connection. On the queue.
    private func isRemotePeer(_ pid: pid_t) -> Bool {
        pid > 0 && remoteLinks.values.contains { $0.peer == pid }
    }

    /// Adds the island's hooks to the host's Claude Code settings, or takes
    /// them out again, putting back the file as it was before.
    func changeRemoteHooks(_ alias: String, install: Bool) {
        guard !remoteBusy.contains(alias) else { return }
        remoteBusy.insert(alias)
        remoteFailures[alias] = nil
        let bundle = Self.bundleID
        queue.async { [self] in
            guard let link = remoteLinks[alias] else {
                return DispatchQueue.main.async { [self] in remoteBusy.remove(alias) }
            }
            link.perform { [self] link in
                var info = link.info
                let name = RemoteSSH.socketName(bundle: bundle)
                if info == nil, let probe = link.oneShot(mode: "probe \(name) \(bundle)\(link.isContainer ? " container" : "")").lines {
                    info = RemoteAnswer.probe(probe)
                    if link.isContainer { info?.client = .relay }
                }
                let run: RemoteHostSetup.Runner = { link.oneShot(mode: $0, input: $1) }
                let failure: RemoteHostSetup.Failure?
                if install {
                    failure = info.map { RemoteHostSetup.install(run, info: $0, bundle: bundle) } ?? .unreachable("")
                } else {
                    let marker = link.isContainer ? RemoteHookInstaller.containerMarker(bundle: bundle)
                        : RemoteHookInstaller.marker(bundle: bundle)
                    failure = RemoteHostSetup.remove(run, marker: marker, bundle: bundle)
                }
                if failure == nil {
                    link.markHooks(installed: install)
                    // The hooks write to the socket the connection forwards; a
                    // fresh one is sure to have it. A container's relay runs on.
                    if install, !link.isContainer { link.reconnectNow() }
                }
                let state = link.state
                let setUp = link.container?.id
                DispatchQueue.main.async { [self] in
                    remoteBusy.remove(alias)
                    remoteFailures[alias] = failure.map(RemoteHostStrings.describe)
                    if let state, running { remoteStates[alias] = state }
                    // A rebuilt container is told apart by the one set up.
                    if failure == nil, case .container(let target) = link.transport {
                        ContainerPrefs.markSetUp(target, container: install ? setUp : nil)
                    }
                }
            }
        }
    }

    // MARK: Reading

    private func schedule(_ seconds: TimeInterval) {
        guard seconds != interval else { return }
        interval = seconds
        timer?.cancel()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + seconds, repeating: seconds, leeway: .milliseconds(200))
        source.setEventHandler { [weak self] in self?.refresh() }
        source.resume()
        timer = source
    }

    private func refresh() {
        guard timer != nil else { return }
        let now = Date()
        let scan = ClaudeSessionRegistryReader.scan(ClaudeSessionRegistryReader.folders(home))
        // A record caught while Claude Code rewrites it keeps its last reading,
        // so its page and clock do not reset for a tick.
        var records = scan.records + scan.unreadable.compactMap { lastRecords[$0] }
        lastRecords = Dictionary(records.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let alive = Set(records.map(\.pid))
        // Codex's terminal UIs are looked for every few ticks: it lists every process.
        if codex?.connected != true {
            codexTerminals = []
        } else if ticks % Self.sideFilesEvery == 0 {
            codexTerminals = ClaudeSessionHosts.codexTerminals()
        }
        if ticks % Self.sideFilesEvery == 0 { codexChats = CodexOrcaChat.running(known: codexChats) }
        let codexPids = Set(codexTerminals.map(\.pid))
        releaseAgents(now: now)
        endCancelledKiroTurns(now: now)
        endDeclinedCodeBuddyTurns(now: now)
        endDismissedMiniMaxWaits(now: now)
        let agentPids = Set(hookAgents.entries.values.map(\.pid))
        if !hookAgents.entries.values.contains(where: { $0.provider == .openclaw }) {
            openclawTerminals = []
        } else if ticks % Self.sideFilesEvery == 0 {
            openclawTerminals = AgentOpenClaw.terminals()
        }
        let openclawPids = Set(openclawTerminals)
        hosts = hosts.filter { alive.contains($0.key) || codexPids.contains($0.key) || agentPids.contains($0.key)
            || openclawPids.contains($0.key) }
        for index in records.indices {
            let pid = records[index].pid
            // A background session has no terminal to find.
            if let job = records[index].job {
                records[index].host = .background(job: job)
                continue
            }
            // The Claude app's Code tab runs it: the app shows it, whatever
            // its environment says of a terminal (#246).
            if ClaudeDesktop.isCodeTab(entrypoint: records[index].entrypoint) {
                records[index].host = .app(ClaudeDesktop.bundle)
                continue
            }
            if hosts[pid] == nil { hosts[pid] = ClaudeSessionHosts.host(of: pid) }
            records[index].host = hosts[pid] ?? .unknown
        }
        // Sessions on remote hosts, as their connections last saw them. Their
        // process numbers are the host's, so none of the lookups above apply.
        records += remoteSnapshots.keys.sorted().flatMap { remoteSnapshots[$0]?.records ?? [] }
        engine.ingest(records: records, now: now)
        SessionSentenceRequest.shared.note(records)
        SessionSentenceRequest.shared.note(hidden: Set(published.lazy.filter(\.isHidden).map(\.id)),
                                           relays: Set(remoteLinks.values.compactMap(\.peer)), shown: shownAgents)
        listBackgroundJobs(now: now)
        ticks += 1
        let sideFiles = ticks % Self.sideFilesEvery == 1
        let ids = Set(records.map(\.sessionID))
        readers = readers.filter { ids.contains(sessionID(ofReader: $0.key)) }
        for record in records where record.host.remoteAlias == nil {
            // The team it leads, every tick while it has one (#311).
            if sideFiles || teamStamps[record.sessionID].map({ $0 != nil }) == true { readTeam(record.sessionID, now: now) }
            guard let transcript = transcript(for: record) else { continue }
            read(transcript, session: record.sessionID, now: now)
            if sideFiles {
                readSubagents(of: transcript, session: record.sessionID, now: now)
                readTasks(record.sessionID, now: now)
            }
        }
        readPaneMates(leads: ids)
        transcripts = transcripts.filter { ids.contains($0.key) }
        readCowork(now: now)
        readCline(now: now)
        readGoose(now: now)
        readAider(now: now)
        releaseSettled(now: now)
        publish(now: now)
        for heard in clineHeard {
            DiagnosticsJournal.shared.record(DiagnosticsJournal.make(
                agent: heard.event.provider, event: DiagnosticsJournal.label(heard.event.kind), session: heard.event.id,
                from: heard.before, to: phase(of: heard.event.id), at: now), at: now)
        }
        clineHeard = []
        let active = published.contains { $0.phase.isActive || $0.phase.isWaiting }
        schedule(active ? Self.activeTick : Self.quietTick)
    }

    /// Reads Cline's session store while its switch is on (#241): every tick
    /// while one of its sessions is listed, else when the store changed or
    /// every few ticks. Cline's hub is asked, off the queue, which CLI shows
    /// each session it runs.
    private func readCline(now: Date) {
        guard shownAgents.contains(.cline) else {
            if !clineWatcher.sessions.isEmpty { ingestCline(clineWatcher.scan([], now: now, policy: engine.policy,
                                                                                 pid: { _ in nil }, client: { _ in "" }), now: now) }
            return
        }
        let database = AgentCline.database(home: home)
        let stamp = [database.path, database.path + "-wal"].map {
            (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date ?? .distantPast
        }
        guard !clineWatcher.sessions.isEmpty || stamp != clineStamp || ticks % Self.sideFilesEvery == 0 else { return }
        clineStamp = stamp
        let records = AgentCline.records(database: database)
        let hub = records.isEmpty ? nil : AgentCline.hub(home: home)
        let onHub = Set(records.filter { $0.pid == hub?.pid }.map(\.id))
        // A hub session's CLI is asked for when it is new, so its row shows now
        // (the hub is on this computer and answers at once), then every few
        // ticks, off the queue: it may have quit.
        if let hub, !onHub.isEmpty, !clineAsking {
            if !onHub.isSubset(of: Set(clineShown.keys)) {
                if let shown = AgentClineHub.shown(hub, timeout: 0.5) { clineShown = shown }
            } else if ticks % Self.sideFilesEvery == 0 {
                clineAsking = true
                actions.async { [weak self] in
                    let shown = AgentClineHub.shown(hub)
                    self?.queue.async { [weak self] in
                        guard let self else { return }
                        clineAsking = false
                        if let shown { clineShown = shown }
                    }
                }
            }
        }
        let events = clineWatcher.scan(records, now: now, policy: engine.policy,
                                       pid: { [clineShown] record in onHub.contains(record.id) ? clineShown[record.id] : record.pid },
                                       client: { record in
                                           record.isExtension ? AgentCline.extensionClient
                                               : onHub.contains(record.id) ? AgentCline.hubClient : AgentCline.cliClient
                                       })
        ingestCline(events, now: now)
    }

    /// Reads Goose's session store while its switch is on (#313): every tick
    /// while one of its sessions is listed, else when the store changed or
    /// every few ticks. Its sessions are matched to the `goose` processes
    /// that run them; one whose process is gone leaves the list.
    private func readGoose(now: Date) {
        guard shownAgents.contains(.goose) else {
            if !gooseWatcher.sessions.isEmpty {
                ingestCline(gooseWatcher.scan([], owners: [:], newest: [:], now: now, policy: engine.policy, messages: { _ in [] }), now: now)
            }
            return
        }
        let database = AgentGoose.database(home: home)
        let stamp = [database.path, database.path + "-wal"].map {
            (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date ?? .distantPast
        }
        guard !gooseWatcher.sessions.isEmpty || stamp != gooseStamp || ticks % Self.sideFilesEvery == 0 else { return }
        gooseStamp = stamp
        let processes = stamp.contains { $0 != .distantPast } ? AgentGoose.processes() : []
        let records = processes.isEmpty ? [] : AgentGoose.records(database: database)
        let owners = AgentGoose.owners(processes, records)
        let listed = records.filter { owners[$0.id] != nil }
        let newest = AgentGoose.newest(database: database, sessions: listed.map(\.id))
        let events = gooseWatcher.scan(listed, owners: owners, newest: newest, now: now, policy: engine.policy,
                                       messages: { AgentGoose.messages(database: database, session: $0) })
        ingestCline(events, now: now)
    }

    /// Looks for Aider while its switch is on (#314): its processes, each
    /// one's terminal and chat history, every tick. A terminal's screen is
    /// read only when Aider waits on the person and something changed.
    private func readAider(now: Date) {
        guard shownAgents.contains(.aider) else {
            if !aiderWatcher.sessions.isEmpty {
                ingestCline(aiderWatcher.scan([], now: now, policy: engine.policy, historyFile: { _ in "" },
                                              look: { _ in .init(input: .unknown, runsCommand: false) },
                                              readable: { _ in false }, screen: { _ in nil }), now: now)
            }
            return
        }
        let running = AgentAider.running()
        guard !running.isEmpty || !aiderWatcher.sessions.isEmpty else { return }
        let home = home
        func host(_ pid: Int32) -> ClaudeSessionHost {
            if hosts[pid] == nil { hosts[pid] = ClaudeSessionHosts.host(of: pid) }
            return hosts[pid] ?? .unknown
        }
        let events = aiderWatcher.scan(
            running, now: now, policy: engine.policy,
            historyFile: { process in
                AgentAider.historyFile(arguments: process.arguments, cwd: process.cwd,
                                       environment: ClaudeSessionHosts.environment(of: process.pid, keys: ["AIDER_CHAT_HISTORY_FILE"]),
                                       home: home)
            },
            look: { process in .init(input: AgentAider.input(tty: process.tty), runsCommand: AgentAider.runsCommand(process.pid)) },
            readable: { process in
                let shown = host(process.pid)
                return ClaudeTyping.takesKeys(shown) && AgentAider.readsScreen(shown)
            },
            screen: { process in AgentAider.screen(host(process.pid), pid: process.pid) })
        ingestCline(events, now: now)
    }

    private func ingestCline(_ events: [AgentHookEvent], now: Date) {
        for event in events {
            let before = phase(of: event.id)
            hookAgents.ingest(event, now: now)
            switch event.kind {
            case .model, .title, .client: continue
            default: clineHeard.append((event, before))
            }
        }
    }

    /// Reads Cowork's session files while its switch is on: every tick while
    /// one of its sessions works or waits, otherwise every few (#246).
    private func readCowork(now: Date) {
        guard coworkRead, desktopShown else { return }
        let busy = coworkRows.sessions.contains { $0.phase.isActive || $0.phase.isWaiting }
        guard busy || ticks % Self.sideFilesEvery == 1 else { return }
        let found = cowork.scan(ClaudeDesktop.coworkFolders(home: home), now: now, previews: engine.policy.previews,
                                running: ClaudeDesktop.isRunning())
        coworkRows = (found.sessions, coworkRows.events + found.events)
    }

    private func sessionID(ofReader path: String) -> String {
        let main = AgentLogCursor.parent(of: path) ?? path
        return ((main as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    /// The transcript a hook named, or the one named after the session in
    /// any project folder.
    private func transcript(for record: ClaudeSessionRecord) -> String? {
        if let known = transcripts[record.sessionID], FileManager.default.fileExists(atPath: known) { return known }
        for home in ClaudeSessionRegistryReader.homes(home) {
            let projects = home.appending(path: "projects", directoryHint: .isDirectory)
            guard let folders = try? FileManager.default.contentsOfDirectory(atPath: projects.path) else { continue }
            for folder in folders {
                let path = projects.appending(path: folder).appending(path: record.sessionID + ".jsonl").path
                if FileManager.default.fileExists(atPath: path) {
                    transcripts[record.sessionID] = path
                    return path
                }
            }
        }
        return nil
    }

    private func read(_ path: String, session: String, now: Date) {
        var entry = readers[path] ?? (AgentLogCursor(path: path, provider: .claude),
                                      ClaudeTranscriptReader(policy: engine.policy, path: path))
        var facts: [ClaudeTranscriptFact] = []
        AgentLogReader.readAppended(entry.cursor) { line in
            facts.append(contentsOf: entry.reader.parse(line, now: now))
        }
        readers[path] = entry
        engine.ingest(sessionID: session, facts: facts, now: now)
    }

    private func readSubagents(of transcript: String, session: String, now: Date) {
        let folder = ((transcript as NSString).deletingPathExtension as NSString).appendingPathComponent("subagents")
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return }
        for name in names where name.hasSuffix(".jsonl") {
            let path = (folder as NSString).appendingPathComponent(name)
            read(path, session: session, now: now)
            let meta = (path as NSString).deletingPathExtension + ".meta.json"
            if !subagentMeta.contains(meta), let id = ClaudeTranscriptReader.subagent(of: path),
               let data = FileManager.default.contents(atPath: meta), data.count < 1 << 16,
               let fact = ClaudeTranscriptReader.subagentInfo(data, id: id, policy: engine.policy) {
                subagentMeta.insert(meta)
                engine.ingest(sessionID: session, facts: [fact], now: now)
            }
        }
    }

    /// The agent team a session leads, from its config file; none once the
    /// file is gone (#311).
    private func readTeam(_ session: String, now: Date) {
        let found = ClaudeSessionRegistryReader.homes(home).lazy
            .map { ClaudeTeams.configURL(claude: $0, sessionID: session) }
            .compactMap { url -> (URL, Date)? in
                (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date).map { (url, $0) }
            }
            .first
        let stamp = found?.1
        if let known = teamStamps[session], known == stamp { return }
        teamStamps[session] = stamp
        let config = found.flatMap { url, _ -> ClaudeTeams.Config? in
            guard let data = FileManager.default.contents(atPath: url.path), data.count <= 256 * 1024 else { return nil }
            return ClaudeTeams.config(data, sessionID: session)
        }
        engine.ingest(team: config, for: session, now: now)
    }

    /// Pane teammates' transcripts: one that ended on an API error failed
    /// (#311). Links of leads no longer listed are let go.
    private func readPaneMates(leads: Set<String>) {
        notPanes = []
        teamStamps = teamStamps.filter { leads.contains($0.key) }
        paneLinks = paneLinks.filter { leads.contains($0.value.lead) }
        for link in paneLinks.values {
            guard let transcript = link.transcript else { continue }
            engine.paneFailed(lead: link.lead, name: link.name, failed: ClaudeTeams.endsOnError(URL(fileURLWithPath: transcript)))
        }
    }

    /// The pane teammate a hook comes from, by the `claude` process that ran
    /// it: started with `--parent-session-id` and `--agent-name` (#311).
    private func paneLink(_ session: String, chain: [Int32]) -> ClaudePaneLink? {
        if let known = paneLinks[session] { return known }
        guard !chain.isEmpty, !notPanes.contains(session) else { return nil }
        for pid in chain {
            if let args = ClaudeTeams.paneArgs(AgentAider.arguments(of: pid)) {
                let link = ClaudePaneLink(lead: args.leadSession, name: args.name, pid: pid)
                paneLinks[session] = link
                return link
            }
        }
        notPanes.insert(session)
        return nil
    }

    private func readTasks(_ session: String, now: Date) {
        // With agent teams on, the list sits under the team's name (#311).
        let folders = ClaudeSessionRegistryReader.homes(home).flatMap { home in
            [home.appending(path: "tasks/\(session)", directoryHint: .isDirectory),
             ClaudeTeams.tasksFolder(claude: home, sessionID: session)]
        }
        for url in folders {
            let folder = url.path
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { continue }
            let files = names.filter { $0.hasSuffix(".json") }.map { (folder as NSString).appendingPathComponent($0) }
            let stamp = files.compactMap { try? FileManager.default.attributesOfItem(atPath: $0)[.modificationDate] as? Date }.max()
                ?? .distantPast
            guard taskStamps[session] != stamp else { return }
            taskStamps[session] = stamp
            let datas = files.prefix(500).compactMap { FileManager.default.contents(atPath: $0) }
            let tasks = ClaudeTranscriptReader.tasks(datas, policy: engine.policy) ?? ClaudeTaskProgress()
            engine.ingest(sessionID: session, facts: [.tasks(tasks)], now: now)
            return
        }
        // The list was cleared or removed.
        if taskStamps.removeValue(forKey: session) != nil {
            engine.ingest(sessionID: session, facts: [.tasks(ClaudeTaskProgress())], now: now)
        }
    }

    /// Claude Code's model catalog of each config folder in use, and when it
    /// was last read, for each model's context window (#308).
    private var contextCatalogs: [String: (read: Date, catalog: NewSessionModels.ClaudeCatalog?)] = [:]
    /// How long a catalog read is kept before the folder is read again.
    private static let catalogFresh: TimeInterval = 60

    /// How full a Claude session's context is, against its model's window
    /// from the catalog Claude Code keeps in the config folder it runs under.
    /// A session on a host has no catalog here, so it shows no ring.
    private func withContextWindow(_ session: ClaudeSession, now: Date) -> ClaudeSession {
        guard let context = session.context, session.host.remoteAlias == nil else { return session }
        let key = session.account ?? ""
        if contextCatalogs[key].map({ now.timeIntervalSince($0.read) > Self.catalogFresh || $0.read > now }) ?? true {
            let files = NewSessionModels.claudeCatalogFiles(configHome: session.account)
            contextCatalogs[key] = (now, NewSessionModels.claudeCatalog(files))
        }
        var session = session
        session.context = context.with(window: session.model.flatMap { contextCatalogs[key]?.catalog?.window(of: $0) })
        return session
    }

    private func publish(now: Date) {
        let snapshot = engine.snapshot(now: now)
        // The Code tab's sessions follow the Claude app's switch (#246).
        let claude = snapshot.sessions.filter { desktopShown || $0.origin != .desktop }
            .map { withContextWindow(agentColors.decorate($0, now: now), now: now) }
        let fromCowork = coworkRows
        coworkRows.events = []
        let fromCodex = codex?.snapshot(now: now, previews: engine.policy.previews) ?? (sessions: [], events: [])
        var codexSessions = fromCodex.sessions.map { session in
            placed(session, others: fromCodex.sessions.filter { $0.id != session.id }.map(\.cwd))
        }
        codexSessions += codexChats.filter { chat in !codexSessions.contains { $0.id == chat.thread.id } && !hookAgents.owns(chat.thread.id) }
            .map { $0.session(previews: engine.policy.previews) }
        var codexEvents = fromCodex.events
        // Hosts' threads keep their host: no terminal here shows them.
        for alias in remoteCodex.keys.sorted() {
            guard let remote = remoteCodex[alias]?.snapshot(now: now, previews: engine.policy.previews) else { continue }
            codexSessions += remote.sessions
            codexEvents += remote.events
        }
        // A Grok turn its rate limit ended waits for the plan's reset, once the
        // reading says the plan is what ran out (#602).
        if hookAgents.awaitsGrokLimit(now: now) {
            hookAgents.grokPlanRead(AgentUsageService.shared.grokPlanState(now: now), now: now)
        }
        let gateways = Set(hookAgents.entries.values.filter { $0.provider == .openclaw }.map(\.pid))
        let fromAgents = hookAgents.snapshot(now: now, previews: engine.policy.previews, host: { [self] pid in
            guard pid > 0 else { return .unknown }
            // OpenClaw's sessions run in its gateway; its terminal UI is where they show (#316).
            if gateways.contains(pid) {
                guard let terminal = AgentOpenClaw.terminal(among: openclawTerminals) else { return .unknown }
                if hosts[terminal] == nil { hosts[terminal] = ClaudeSessionHosts.host(of: terminal) }
                return hosts[terminal] ?? .unknown
            }
            if hosts[pid] == nil {
                // ZCode's app and Kilo Desktop run their agent themselves, so their window shows the session.
                hosts[pid] = ClaudeSessionHosts.agentApp(of: pid).map { .app($0) } ?? ClaudeSessionHosts.host(of: pid)
            }
            return hosts[pid] ?? .unknown
        }, branch: { [self] folder in branches.branch(of: folder, now: now) })
        let agentSessions = fromAgents.sessions.filter { shownAgents.contains($0.provider) }
        // Asks the island answers itself leave before anything shows them: an
        // approval rule's (#513), and all of a Grok session's that goes on
        // without asking (#602).
        let auto = SessionAutoMode.shared.settings
        // What each turn that ended did and wants (#658), before the sort: one
        // that ended on a question goes above the other finished ones.
        let gathered = withBackground(claude, now: now) + codexSessions + agentSessions + fromCowork.sessions + (sample.map { [$0] } ?? [])
        stopped = ClaudeSessionStop.stillStopped(stopped, in: gathered)
        let everyone = SessionSentence.decorate(gathered, mode: .current(), now: now, stopped: Set(stopped.keys))
        let byRule = ApprovalRules.ruleAsks(NotchClaudeSessionsSupport.sorted(everyone).map { withLiveBranch($0, now: now) }, ruled: &ruled, now: now) { session, ask in
            // The sample session only shows what a card looks like.
            guard session.id != ClaudeSessionSample.id else { return nil }
            let ruling = ApprovalRules.ruling(agent: session.provider, cwd: session.cwd, permission: ask,
                                              local: session.host.remoteAlias == nil)
            return ApprovalRules.OwnAnswer.of(session, ask, ruling: ruling, settings: auto)
        }
        sendRuled(byRule.answers)
        let sorted = PhoneAnswerLog.shared.decorate(SessionAutoMode.log.decorate(byRule.sessions))
        // What each session left running, with its ports (#440), and the
        // sessions kept as ended while what they left runs: before quiet,
        // so those take the person's mute and hide too.
        // Not named `running`: that is whether the service runs, which the
        // main-queue hop below checks.
        let withRunning = SessionRunning.decorate(withStopAndCompact(risks.assess(sorted, now: now)), now: now)
        // Muted and hidden by the person, one by one or by folder (#310).
        var assessed = SessionQuiet.decorate(withRunning, marks: quietMarks, rules: quietRules)
        continueAfterLimits(&assessed, now: now)
        runSchedule(assessed, now: now)
        inspection.retain(assessed)
        SessionAutoMode.log.prune(listed: Set(assessed.map(\.id)), now: now)
        PhoneAnswerLog.shared.prune(listed: Set(assessed.map(\.id)), now: now)
        let shown = autoAllowing(assessed, now: now)
        let allowed = autoAllow.sessions
        let hidden = Set(assessed.filter { NotchClaudeSessionsSupport.hidesAutoApproval($0, autoAllowed: allowed, now: now) }
            .map(\.id))
        // A muted or hidden session brings no notice up by itself (#310).
        let quiet = Set(assessed.filter { $0.quiet != nil }.map(\.id))
        let hiddenDesktop = desktopShown ? [] : Set(snapshot.sessions.filter { $0.origin == .desktop }.map(\.id))
        let events = (snapshot.events.filter { !hiddenDesktop.contains(Self.eventID($0)) }
                      + codexEvents + fromAgents.events + fromCowork.events)
            .filter { NotchClaudeSessionsSupport.shows($0, hidden: hidden) && !quiet.contains(Self.eventID($0)) }
            // Nothing rings for an ask a rule answered (#513).
            .filter { event in
                if case .needsPermission(let id, _) = event { return !byRule.cleared.contains(id) }
                return true
            }
            + sampleEvents
        sampleEvents = []
        let changed = shown != published || allowed != publishedAutoAllow
        if changed {
            journalCodex(shown, now: now)
            UsageStatsService.shared.note(sessions: shown)
        }
        published = shown
        publishedAutoAllow = allowed
        guard changed || !events.isEmpty else { return }
        DispatchQueue.main.async { [self] in
            guard running else { return }
            if changed {
                sessions = shown
                // The pictures of a turn that just ended (#659).
                SessionPictures.follow(shown, previews: UserDefaults.standard.bool(forKey: DefaultsKey.notchSessionsContentPreview))
                // The AI page shows Grok's turns as its hooks tell them: its own
                // files say only what a turn that ended used (#602).
                AgentUsageService.shared.followTurns(shown)
                // A session in a folder not listed yet brings its account in.
                let known = Set(accounts.map(\.id))
                if ClaudeAccounts.inUse(shown).contains(where: { !known.contains($0) }) { checkHooks() }
                updateAccountLabels()
                counts = ClaudeSessionCounts(shown, external: externalWaiting, scheduled: SessionSchedule.count(scheduled))
                if autoAllowed != allowed { autoAllowed = allowed }
                // An answered ask, or a session that left, forgets its
                // request: one coming back (Codex numbers requests afresh
                // after a restart) waits its settle delay again.
                let held = Set(shown.flatMap { session in session.asks.map { Self.shownKey(session.id, $0.requestID) } })
                shownRequests = shownRequests.filter { held.contains($0.key) }
                for key in held where shownRequests[key] == nil { shownRequests[key] = Date() }
                noticeDenials(shown, now: Date())
                let listed = Set(shown.map(\.id))
                if let focusedID, !listed.contains(focusedID) {
                    self.focusedID = nil
                    dressingID = nil
                    // Its Codex thread is let go too, so it can unload.
                    queue.async { [self] in codexClients.forEach { $0.focus([]) } }
                }
            }
            events.forEach(self.events.send)
        }
    }

    /// A short notice for each request an approval rule just denied (#513),
    /// once. Main thread.
    private func noticeDenials(_ shown: [ClaudeSession], now: Date) {
        var listed: Set<String> = []
        for session in shown {
            for entry in session.letThrough where entry.denied {
                listed.insert(entry.id)
                guard !noticedDenials.contains(entry.id), now.timeIntervalSince(entry.at) < 15 else { continue }
                IslandNoticeService.shared.ruleDenied(session: session, rule: entry.rule ?? entry.tool, now: now)
            }
        }
        noticedDenials = listed
    }

    /// Sends the island's own answers to published asks (#513), as a
    /// click would, and lists each on its session's page. One that didn't go
    /// shows its card again. Queue.
    private func sendRuled(_ answers: [(session: String, permission: ClaudePermission, answer: ApprovalRules.OwnAnswer)]) {
        for (id, p, answer) in answers {
            let revision = p.content.map { $0.revision(p) }
            DispatchQueue.main.async { [self] in
                decide(id, request: p.requestID, answer.decision,
                       revision: revision, byRule: true) { [self] took in
                    queue.async { [self] in
                        if took {
                            SessionAutoMode.log.add(answer.entry(p, at: Date()), to: id)
                        } else {
                            ruled[p.requestID]?.failed = true
                        }
                        publish(now: Date())
                    }
                }
            }
        }
    }

    /// Plans each continue after a limit and sends the ones due (#511), on
    /// the main thread as any reply; the answer comes back here. Queue.
    private func continueAfterLimits(_ sessions: inout [ClaudeSession], now: Date) {
        let (mode, text) = SessionLimitResume.settings()
        let due = resumer.step(&sessions, mode: mode, now: now)
        for item in due {
            guard let session = sessions.first(where: { $0.id == item.session }) else { continue }
            DispatchQueue.main.async { [self] in
                send(text, to: session, images: []) { [weak self] failure in
                    guard let self else { return }
                    DiagnosticsLog.info("sessions", "continued after the limit\(item.late ? ", late" : ""): "
                                        + (failure.map(SessionLimitResume.reason) ?? "sent"))
                    queue.async { [self] in
                        resumer.finished(item.session, refusal: failure.map(SessionLimitResume.reason))
                        publish(now: Date())
                    }
                }
            }
        }
    }

    /// The switch on a session the limit stopped: continue it when the
    /// limit resets, or not (#511).
    func setAutoContinue(_ id: String, on: Bool) {
        queue.async { [self] in
            if resumer.setOn(id, on) { publish(now: Date()) }
        }
    }

    // MARK: Later (#512)

    /// Where the starts for later and the queued prompts are kept.
    static var scheduleURL: URL? {
        PrivateFileStore.containerURL?
            .appendingPathComponent("sessions", isDirectory: true)
            .appendingPathComponent(SessionSchedule.fileName, isDirectory: false)
    }

    /// Steps the schedule (#512): starts what is due through the same path
    /// as Start, and sends what is due through the reply path, on the main
    /// thread as any reply; the answers come back here. Queue.
    private func runSchedule(_ sessions: [ClaudeSession], now: Date) {
        let due = later.step(sessions, now: now.timeIntervalSince1970)
        for id in due.starts {
            guard let request = later.start(id)?.request else { continue }
            launch(request, scheduled: id, completion: nil)
        }
        for item in due.prompts {
            guard let session = sessions.first(where: { $0.id == item.session }) else { continue }
            DispatchQueue.main.async { [self] in
                send(item.text, to: session, images: []) { [weak self] failure in
                    guard let self else { return }
                    let refusal = failure.map(SessionLimitResume.reason)
                    DiagnosticsLog.info("sessions", "queued prompt: " + (refusal ?? "sent"))
                    queue.async { [self] in
                        later.sent(item.id, refusal: refusal, now: Date().timeIntervalSince1970)
                        saveSchedule()
                        publish(now: Date())
                    }
                }
            }
        }
        saveSchedule()
    }

    /// Starts a scheduled session as Start would have then, in its worktree
    /// when a setup already made one (#639). Queue.
    private func launch(_ request: SessionSchedule.StartRequest, scheduled id: String,
                        completion: ((String?) -> Void)?) {
        let made = later.start(id)?.setup
        DispatchQueue.main.async { [self] in
            // The pictures New session was given, which waited for the setup.
            let images = (made?.images ?? []).map { URL(fileURLWithPath: $0) }
            ClaudeImageAttachments.keepLonger(images)
            begin(request, images: images, row: id, made: made) { [weak self] begun in
                let failure: String?
                switch begun {
                case .started: failure = nil
                case .failed(let problem): failure = problem
                case .settingUp:
                    completion?(nil)
                    return
                }
                DiagnosticsLog.info("sessions", "scheduled start: " + (failure == nil ? "started" : "failed"))
                completion?(failure)
                guard let self else { return }
                queue.async { [self] in
                    later.started(id, failure: failure)
                    saveSchedule()
                    publish(now: Date())
                }
            }
        }
    }

    /// Saves the schedule and shows it, once it changed. Queue.
    private func saveSchedule() {
        guard later.revision != shownScheduleRevision else { return }
        let first = shownScheduleRevision < 0
        shownScheduleRevision = later.revision
        let starts = later.starts
        let prompts = later.prompts
        // Nothing to write while the lists are what the file held; a change
        // made by the first step after launch is written like any other.
        if !first || later.revision > 0, let url = Self.scheduleURL, let data = later.encoded(),
           PrivateFileStore.createDirectory(at: url.deletingLastPathComponent()) {
            PrivateFileStore.write(data, to: url)
        }
        DispatchQueue.main.async { [self] in
            if scheduled != starts { scheduled = starts }
            if queuedPrompts != prompts { queuedPrompts = prompts }
            let count = SessionSchedule.count(starts)
            if counts.scheduled != count { counts.scheduled = count }
        }
    }

    /// Start at…: keeps New session's choices to start them at `at`. Calls
    /// back on the main thread with the start's id, or nil for a time that
    /// passed or a full list.
    func scheduleStart(_ request: SessionSchedule.StartRequest, at: Date, limitReset: Bool,
                       completion: @escaping (String?) -> Void) {
        queue.async { [self] in
            let now = Date()
            let id = at > now ? later.add(request, at: at.timeIntervalSince1970, limitReset: limitReset,
                                             now: now.timeIntervalSince1970) : nil
            saveSchedule()
            DispatchQueue.main.async { completion(id) }
        }
    }

    /// Edit on a scheduled start: its time and first prompt.
    func updateScheduledStart(_ id: String, at: Date, limitReset: Bool, prompt: String) {
        queue.async { [self] in
            later.update(id, at: at.timeIntervalSince1970, limitReset: limitReset, prompt: prompt)
            saveSchedule()
        }
    }

    /// Cancel, or Skip on a missed start. A setup command under way is
    /// stopped, and a worktree made for the start goes with it, unless it
    /// has changes (#639).
    func cancelScheduledStart(_ id: String) {
        queue.async { [self] in
            let setup = later.start(id)?.setup
            guard later.cancel(id) else { return }
            if let stop = setups.removeValue(forKey: id) {
                // Its thread takes the worktree back once the command has ended.
                stop.ask()
            } else if let setup {
                commands.async { SessionWorktrees.takeBack(setup.worktree, base: setup.base) }
            }
            saveSchedule()
        }
    }

    /// Start now on a scheduled start; calls back on the main thread with
    /// what went wrong.
    func startScheduledNow(_ id: String, completion: @escaping (String?) -> Void) {
        queue.async { [self] in
            guard let request = later.takeNow(id) else {
                return DispatchQueue.main.async { completion(nil) }
            }
            saveSchedule()
            launch(request, scheduled: id, completion: completion)
        }
    }

    /// Send when done: the words wait under the reply field and go in once
    /// the session's turn ends. False for empty words or a full queue.
    func queuePrompt(_ text: String, for session: ClaudeSession, completion: ((Bool) -> Void)? = nil) {
        queue.async { [self] in
            let id = later.queue(session, text: text, now: Date().timeIntervalSince1970)
            saveSchedule()
            publish(now: Date())
            DispatchQueue.main.async { completion?(id != nil) }
        }
    }

    func editQueuedPrompt(_ id: String, text: String) {
        queue.async { [self] in
            later.edit(id, text: text)
            saveSchedule()
        }
    }

    func removeQueuedPrompt(_ id: String) {
        queue.async { [self] in
            later.remove(id)
            saveSchedule()
        }
    }

    static func eventID(_ event: ClaudeSessionEvent) -> String {
        switch event {
        case .needsPermission(let id, _), .needsInput(let id), .finished(let id, _): return id
        }
    }

    /// Codex is heard through its app-server, not hooks: what the journal
    /// keeps of it is each thread's change of state. Queue.
    private func journalCodex(_ shown: [ClaudeSession], now: Date) {
        for session in shown where session.codexServer {
            let before = published.first { $0.id == session.id }?.phase
            guard before != session.phase else { continue }
            DiagnosticsJournal.shared.record(DiagnosticsJournal.make(
                agent: .codex, event: (before == nil ? "listed" : "update", nil), session: session.id,
                from: before, to: session.phase, at: now), at: now)
        }
    }

    /// The branch as the session's checkout has it now, so a checkout inside
    /// it shows on its row (#233). A host's sessions keep what it said.
    private func withLiveBranch(_ session: ClaudeSession, now: Date) -> ClaudeSession {
        guard session.host.remoteAlias == nil, !session.cwd.isEmpty else { return session }
        var session = session
        session.branch = AgentGitBranch.live(reported: session.branch, head: branches.head(of: session.cwd, now: now))
        return session
    }

    /// Keeps Always to the turn it was given in, sends each answer it
    /// plans, and gives the sessions as the island shows them. On the queue.
    private func autoAllowing(_ sessions: [ClaudeSession], now: Date) -> [ClaudeSession] {
        latest = sessions
        let plan = autoAllow.update(sessions, now: now)
        for id in plan.cancel { autoAllowWork.removeValue(forKey: id)?.cancel() }
        for answer in plan.schedule {
            let work = DispatchWorkItem { [weak self] in self?.autoAllowNow(answer.id, request: answer.request) }
            autoAllowWork[answer.id] = work
            queue.asyncAfter(deadline: .now() + answer.after, execute: work)
        }
        return NotchClaudeSessionsSupport.presented(sessions, autoAllowed: autoAllow.sessions, now: now)
    }

    /// Allows a request Always covers, if it still waits and Always still holds.
    private func autoAllowNow(_ id: String, request: String) {
        autoAllowWork[id] = nil
        guard timer != nil, let codex = codexOwner(id), autoAllow.fire(id, request: request, in: latest, now: Date())
        else { return }
        // One answered in the terminal meanwhile is no failure; one Codex refused ends Always.
        if !codex.answer(id, requestID: request, answer: .allow), codex.waits(id, requestID: request) {
            autoAllow.failed(id)
        }
        publish(now: Date())
    }

    /// A Codex session with the terminal UI that shows it: the one codex
    /// running in its folder gives it a pid and a host, so Open brings its tab
    /// forward like a Claude Code session's.
    private func placed(_ session: ClaudeSession, others: [String]) -> ClaudeSession {
        guard let pid = ClaudeSessionHosts.codexTerminal(cwd: session.cwd, among: codexTerminals, others: others) else {
            return session
        }
        if hosts[pid] == nil { hosts[pid] = ClaudeSessionHosts.host(of: pid) }
        var placed = session
        placed.pid = pid
        placed.host = hosts[pid] ?? session.host
        return placed
    }
}

extension ClaudeSessionHosts {
    static func host(of pid: Int32) -> ClaudeSessionHost {
        var environment = self.environment(of: pid)
        let device = tty(of: pid)
        let bundle = environment["__CFBundleIdentifier"]
        // Only asked for when the environment leaves the app open.
        let owner = bundle == nil || environment["TERM_PROGRAM"] == "vscode"
            || environment["TERMINAL_EMULATOR"] == ClaudeJetBrains.terminalEmulator
            ? ResponsibleProcess.regularAppOwner(of: pid)?.bundleIdentifier : nil
        let port = environment["CLAUDE_CODE_SSE_PORT"].flatMap(Int.init)
        var host = classify(bundle: bundle, tty: device, port: port, environment: environment, owner: owner)
        // The IDE process, which the bridge plugin listens in and Claude
        // Code's lock files name (#329).
        if case .jetbrains(let app, nil) = host {
            return .jetbrains(bundle: app, ide: ClaudeJetBrains.process(above: pid, bundle: app))
        }
        // Herdr's variables reach everything started in its panes, a tmux or
        // zellij run in one among them; only a process Herdr's server runs
        // under, with no other multiplexer's server between, is in its pane
        // (#328).
        if case .herdr(var target) = host {
            if let server = ClaudeHerdr.server(of: pid) {
                target.server = server
                // The terminal showing it, for its name; Open looks again.
                if let client = ClaudeHerdr.client(of: target), let outer = Self.host(of: client.pid).bundle {
                    target.outer = outer
                }
                return .herdr(target)
            }
            for key in ["HERDR_ENV", "HERDR_PANE_ID", "HERDR_SOCKET_PATH", "HERDR_SESSION"] { environment[key] = nil }
            host = classify(bundle: bundle, tty: device, port: port, environment: environment, owner: owner)
        }
        // zellij's variables reach everything started in its panes too, a
        // tmux run in one among them; only a process zellij's server runs
        // under is in its pane.
        if case .zellij(var target) = host {
            if let server = ClaudeZellij.server(of: pid) {
                target.server = server
                // The terminal showing it, for its name; Open looks again.
                if let client = ClaudeZellij.client(of: target), let outer = Self.host(of: client.pid).bundle {
                    target.outer = outer
                }
                return .zellij(target)
            }
            for key in ["ZELLIJ", "ZELLIJ_SESSION_NAME", "ZELLIJ_PANE_ID"] { environment[key] = nil }
            host = classify(bundle: bundle, tty: device, port: port, environment: environment, owner: owner)
        }
        // tmux names its pane in the environment of everything started in
        // it, an editor opened from it too: the pane has to be the session's.
        if case .tmux(var target) = host {
            if ClaudeTmux.holds(target, tty: device) {
                // The terminal showing it, for its name; Open looks again.
                if let client = ClaudeTmux.client(of: target), let outer = Self.host(of: client.pid).bundle {
                    target.outer = outer
                    host = .tmux(target)
                }
            } else {
                // Told by the rest, which is checked below like any other: a
                // pane Orca runs Claude Agent Teams in names a tmux of Orca's
                // own that isn't one (#630).
                environment["TMUX"] = nil
                environment["TMUX_PANE"] = nil
                host = classify(bundle: bundle, tty: device, port: port, environment: environment, owner: owner)
            }
        }
        // Warp's variables reach whatever is started from its tabs, an editor
        // or an IDE among them; only a session whose nearest app is Warp is in
        // its pane (#325). The others are the nearer app's, as before.
        if case .warp = host, ClaudeWarp.app(above: pid) == nil {
            for key in ["TERM_PROGRAM", ClaudeWarp.focusVariable, ClaudeWarp.sessionVariable] { environment[key] = nil }
            if let inherited = environment["__CFBundleIdentifier"], ClaudeWarp.isWarp(inherited) { environment["__CFBundleIdentifier"] = nil }
            let owner = ResponsibleProcess.regularAppOwner(of: pid)?.bundleIdentifier
            host = classify(bundle: environment["__CFBundleIdentifier"], tty: device, port: port, environment: environment, owner: owner)
            // An IDE started from a Warp tab: its process, as at the top of `host(of:)`.
            if case .jetbrains(let app, nil) = host {
                host = .jetbrains(bundle: app, ide: ClaudeJetBrains.process(above: pid, bundle: app))
            }
        }
        host = cmuxChecked(host, pid: pid, environment: environment, bundle: bundle, device: device, port: port, owner: owner)
        // Orca's variables reach whatever is started from its tabs, an editor
        // or another terminal among them; only a session with nothing but
        // Orca above it is in its terminal (#570). The others are the nearer
        // app's, as before.
        // A chat of Orca's is told apart from what its agent started the same
        // way, by what is above the session (#630).
        let strayed: Bool
        switch host {
        case .orca: strayed = !ClaudeOrca.holds(pid: pid)
        case .orcaChat: strayed = !ClaudeOrca.holdsChat(pid: pid)
        default: strayed = false
        }
        if strayed {
            for key in ClaudeOrcaTerminal.keys + ClaudeOrcaChat.keys { environment[key] = nil }
            if let inherited = environment["__CFBundleIdentifier"], ClaudeOrca.isBundle(inherited) { environment["__CFBundleIdentifier"] = nil }
            let owner = ResponsibleProcess.regularAppOwner(of: pid)?.bundleIdentifier
            host = classify(bundle: environment["__CFBundleIdentifier"], tty: device, port: port, environment: environment, owner: owner)
            if case .jetbrains(let app, nil) = host {
                host = .jetbrains(bundle: app, ide: ClaudeJetBrains.process(above: pid, bundle: app))
            }
        }
        // Alacritty on the Mac rarely has its own TERM (its terminfo isn't
        // installed with it), and one started from another terminal or an
        // editor's keeps that one's TERM_PROGRAM, bundle identifier and pane
        // variables: its own variable and the nearest app above the session
        // tell (#326). A multiplexer inside it stays the inner terminal.
        if environment[ClaudeAlacritty.windowVariable] != nil, let device {
            switch host {
            case .tmux, .zellij, .herdr, .cmux, .orca, .orcaChat, .background, .remote, .alacritty:
                break
            default:
                if ClaudeAlacritty.app(above: pid) != nil { return .alacritty(tty: device) }
            }
        }
        return host
    }
}

extension ClaudeSessionHosts {
    /// cmux's variables reach everything started in its terminals, an editor
    /// or another terminal opened from one among them: only a session cmux
    /// is the nearest app above, with no multiplexer's server between, is in
    /// its terminal (#327). Otherwise the session is told by the rest.
    fileprivate static func cmuxChecked(_ host: ClaudeSessionHost, pid: Int32, environment: [String: String],
                                        bundle: String?, device: String?, port: Int?, owner: String?) -> ClaudeSessionHost {
        guard case .cmux(var target) = host else { return host }
        if let app = ClaudeCmux.app(above: pid) {
            target.app = app
            // The app found says which cmux it is, a nightly or a debug build too.
            if let found = NSRunningApplication(processIdentifier: app)?.bundleIdentifier, ClaudeCmux.isBundle(found) {
                target.bundle = found
            }
            return .cmux(target)
        }
        var environment = environment
        for key in ClaudeCmuxSurface.keys { environment[key] = nil }
        let rest = classify(bundle: bundle, tty: device, port: port, environment: environment, owner: owner)
        // An IDE started from a cmux terminal: its process, as at the top of `host(of:)`.
        if case .jetbrains(let app, nil) = rest {
            return .jetbrains(bundle: app, ide: ClaudeJetBrains.process(above: pid, bundle: app))
        }
        return rest
    }
}

extension ClaudeTerminalFocus {
    /// Whether the session's own tab or pane is in front (#210).
    static func state(of session: ClaudeSession) -> State {
        guard session.pid > 1 else { return .unknown }
        return state(session.host, pid: session.pid, hostOf: ClaudeSessionHosts.host(of:))
    }
}

/// Brings a session's terminal forward: its own tab, pane or window in a
/// terminal that can be asked for one, the window holding its folder in an
/// editor, or just the app elsewhere.
enum ClaudeHostFocus {
    static func focus(_ session: ClaudeSession, homes: [URL]) -> Bool {
        focus(session.host, pid: session.pid, cwd: session.cwd, homes: homes)
    }

    static func open(_ session: ClaudeSession, homes: [URL]) -> ClaudeHostOpen {
        reach(session.host, pid: session.pid, cwd: session.cwd, homes: homes)
    }

    /// Like `focus`, telling a tmux, zellij or Herdr with no terminal attached,
    /// however deep in other multiplexers it sits, from one not found.
    static func reach(_ host: ClaudeSessionHost, pid: Int32, cwd: String, homes: [URL], depth: Int = 0) -> ClaudeHostOpen {
        // The terminal showing a multiplexer comes forward the way a session
        // in that terminal would, a multiplexer showing it in turn included.
        func outer(_ client: Int32) -> ClaudeHostOpen {
            guard depth < 3 else { return .opened }
            let shown = reach(ClaudeSessionHosts.host(of: client), pid: client, cwd: cwd, homes: homes, depth: depth + 1)
            if case .detached = shown { return shown }
            return .opened
        }
        switch host {
        case .tmux(let target):
            let tty = ClaudeSessionHosts.tty(of: pid)
            guard let client = ClaudeTmux.focus(target, tty: tty) else {
                return ClaudeTmux.attachLine(target, tty: tty).map { .detached(attach: $0) } ?? .missing
            }
            return outer(client.pid)
        case .zellij(let target):
            switch ClaudeZellij.focus(target, pid: pid) {
            case .missing: return .missing
            case .detached: return ClaudeZellij.attachLine(target).map { .detached(attach: $0) } ?? .missing
            // Selected in zellij, though which terminal shows it isn't known.
            case .client(nil): return .opened
            case .client(let client?): return outer(client.pid)
            }
        case .herdr(let target):
            switch ClaudeHerdr.focus(target, pid: pid) {
            case .missing: return .missing
            case .detached: return ClaudeHerdr.attachLine(target).map { .detached(attach: $0) } ?? .missing
            // Focused in Herdr, though which terminal shows it isn't known.
            case .client(nil): return .opened
            case .client(let client?): return outer(client.pid)
            }
        default:
            return focus(host, pid: pid, cwd: cwd, homes: homes, depth: depth) ? .opened : .missing
        }
    }

    /// `depth` stops a tmux shown in a tmux shown in … from going on forever.
    static func focus(_ host: ClaudeSessionHost, pid: Int32, cwd: String, homes: [URL], depth: Int = 0) -> Bool {
        switch host {
        case .terminal(let tty):
            return script(ClaudeSessionHosts.terminal, ClaudeTerminalScripts.focus(tty: tty))
        case .iterm(let tty):
            return script(ClaudeTerminalApps.iterm, ClaudeTTYTerminalScripts.itermFocus(tty: tty))
        case .ghostty(let tty):
            return script(ClaudeTerminalApps.ghostty, ClaudeTTYTerminalScripts.ghosttyFocus(tty: tty))
        case .tmux, .zellij, .herdr:
            // The multiplexer selects the pane; the terminal showing it comes
            // forward the way a session in that terminal would.
            return reach(host, pid: pid, cwd: cwd, homes: homes, depth: depth) == .opened
        case .cmux(let target):
            // Its window, workspace and pane; else cmux as a whole.
            if ClaudeCmux.focus(target, pid: pid) { return true }
            return activate(target.bundle, window: nil)
        case .orca(let target):
            // Its window, worktree, tab and pane (#570).
            return ClaudeOrca.focus(target, pid: pid)
        case .orcaChat(let chat):
            // Its workspace and the chat's tab; else Orca as a whole (#630).
            if ClaudeOrca.focus(chat, pid: pid) { return true }
            return activate(ClaudeOrca.bundle, window: nil)
        case .wezterm(let pane, let socket):
            guard let found = ClaudeWezTerm.focus(pane: pane, socket: socket, tty: ClaudeSessionHosts.tty(of: pid)) else {
                return activate(ClaudeTerminalApps.wezterm, window: nil)
            }
            return activate(ClaudeTerminalApps.wezterm, window: found.windowTitle)
        case .kitty(let window, let socket):
            // Without remote control kitty can only come forward as a whole.
            if let socket { _ = ClaudeKitty.focus(window: window, pid: pid, socket: socket) }
            return activate(ClaudeTerminalApps.kitty, window: nil)
        case .alacritty(let tty):
            // Its own window; without Accessibility, or when the window can't
            // be told apart, the app as a whole.
            if ClaudeAlacritty.focus(pid: pid, tty: tty) { return true }
            guard let app = ClaudeAlacritty.app(above: pid).flatMap(NSRunningApplication.init(processIdentifier:)) else {
                return activate(ClaudeTerminalApps.alacritty, window: nil)
            }
            return DispatchQueue.main.sync { app.activate() }
        case .warp(let pane):
            // Warp brings the pane's window forward with its tab selected;
            // when it can't be reached that way, the app as a whole.
            return ClaudeWarp.focus(pane, pid: pid) || activate(pane.bundle, window: nil)
        case .ide(let bundle, let port):
            let ide = ClaudeIDE.find(bundle) ?? ClaudeIDE(bundle: bundle, name: bundle)
            let folders = port.map { ClaudeIDELock.folders(port: $0, homes: homes) } ?? []
            // The editor brings forward the window that already has the
            // session's folder open when asked to open that folder, with no
            // permission needed. Only a folder that is open is asked for, so
            // no new window ever opens.
            let folder = ClaudeIDELock.openFolder(cwd: cwd, folders: folders)
            // The app comes forward first: asked from its command line while
            // another app is in front, the editor only reorders its own
            // windows and stays behind. A window is looked up by its title
            // only when the command line has no folder to ask for.
            let activated = activate(bundle, window: folder == nil ? ClaudeIDELock.windowHint(cwd: cwd, folders: folders) : nil)
            let raised = folder.map { open($0, in: ide) } ?? false
            // The extension then shows the session's own terminal in it.
            if let shell = ClaudeTerminalBridge.shell(of: pid) {
                _ = ClaudeTerminalBridge.focus(shell: shell, folder: ClaudeTerminalBridge.folder())
            }
            return activated || raised
        case .jetbrains(let bundle, let ide):
            return focusJetBrains(bundle, ide: ide, pid: pid, cwd: cwd, homes: homes)
        case .app(let bundle):
            return activate(bundle, window: nil)
        case .background, .remote:
            // The service's openHost attaches these, or reaches them over SSH.
            return false
        case .unknown:
            return false
        }
    }

    /// A JetBrains IDE (#329): the IDE comes forward, then the bridge plugin
    /// raises the tab's project window and selects the tab in it. Without
    /// the plugin, the project window holding the session's folder: the one
    /// Claude Code's JetBrains plugin says is open, which the IDE brings
    /// forward when asked to open it (an open project is never opened
    /// twice), else the window whose title names that folder.
    private static func focusJetBrains(_ bundle: String, ide: Int32?, pid: Int32, cwd: String, homes: [URL]) -> Bool {
        let app = ide.flatMap { NSRunningApplication(processIdentifier: $0) }
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
        guard let app else { return false }
        let activated = DispatchQueue.main.sync { app.activate() }
        if let shell = ClaudeTerminalBridge.shell(of: pid),
           ClaudeTerminalBridge.focus(shell: shell, folder: ClaudeTerminalBridge.folder()) {
            return true
        }
        if let ide, let project = ClaudeJetBrains.openProject(cwd: cwd, ide: ide, homes: homes),
           let launcher = app.executableURL, showProject(project, launcher: launcher) {
            return true
        }
        return raiseWindow(of: app) { ClaudeJetBrains.window(for: cwd, titles: $0) } || activated
    }

    /// Asks the IDE to open a project it already has open, which brings that
    /// project's window forward and opens nothing new. The IDE's launcher hands
    /// the folder to the running IDE and exits; `open -a` doesn't raise an
    /// open project's window. A launcher that doesn't find the running IDE
    /// (one started with other settings) starts a second one instead, so a
    /// launcher still running after a few seconds is stopped.
    private static func showProject(_ folder: String, launcher: URL) -> Bool {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &directory), directory.boolValue else { return false }
        let process = Process()
        process.executableURL = launcher
        process.arguments = [folder]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning, Date() < deadline { usleep(50_000) }
        guard !process.isRunning else {
            process.terminate()
            return false
        }
        return process.terminationStatus == 0
    }

    /// Raises the app's window `pick` chooses among their titles, when
    /// Accessibility allows.
    private static func raiseWindow(of app: NSRunningApplication, pick: ([String]) -> Int?) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else {
            AppAccess.report(pid: app.processIdentifier)
            return false
        }
        let titles = windows.map { window -> String in
            var title: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
            return title as? String ?? ""
        }
        guard let index = pick(titles) else { return false }
        let match = windows[index]
        AXUIElementSetAttributeValue(match, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(match, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(match, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element, kAXFocusedWindowAttribute as CFString, match)
        return true
    }

    /// Runs a script that finds the session's own tab; without Automation,
    /// or when the tab is gone, the app still comes forward.
    private static func script(_ bundle: String, _ source: String) -> Bool {
        guard AppleScriptRunner.consentToAutomate(bundleID: bundle) else { return activate(bundle, window: nil) }
        let result = AppleScriptRunner.run(source)
        return result.ok && result.output == "found" ? true : activate(bundle, window: nil)
    }

    /// Opens the person's terminal with `claude attach` running in it, which
    /// also brings back a session that has stopped.
    static func attach(_ session: ClaudeSession, terminal: String?) -> Bool {
        guard let details = session.background, let executable = ClaudeCLI.shell().executable else { return false }
        let line = ClaudeCLI.line(executable: executable, arguments: ["attach", details.job],
                                  configHome: details.configHome, folder: nil)
        return ClaudeTerminalLauncher.open(line, terminal: terminal)
    }

    private static func open(_ folder: String, in ide: ClaudeIDE) -> Bool {
        guard let cli = ide.places(home: FileManager.default.homeDirectoryForCurrentUser)?.cli else { return false }
        let process = Process()
        process.executableURL = cli
        process.arguments = [folder]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Activates the app and, when Accessibility allows, raises its window
    /// whose title names `window`. The app comes forward first: activating it
    /// afterwards would bring back the window that was in front.
    private static func activate(_ bundle: String, window hint: String?) -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return false }
        let activated = DispatchQueue.main.sync { app.activate() }
        if let hint, !hint.isEmpty, AXIsProcessTrusted() {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.5)
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
               let windows = value as? [AXUIElement] {
                let match = windows.first { window in
                    var title: CFTypeRef?
                    AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
                    return (title as? String)?.localizedCaseInsensitiveContains(hint) == true
                }
                if let match {
                    AXUIElementSetAttributeValue(match, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                    AXUIElementSetAttributeValue(match, kAXMainAttribute as CFString, kCFBooleanTrue)
                    AXUIElementPerformAction(match, kAXRaiseAction as CFString)
                    AXUIElementSetAttributeValue(element, kAXFocusedWindowAttribute as CFString, match)
                }
            } else {
                AppAccess.report(pid: app.processIdentifier)
            }
        }
        return activated
    }
}

enum ClaudeTerminalReply {
    typealias Failure = ClaudeReplyFailure

    /// `beforeReturn`: asked right before the return, in terminals where the
    /// words and the return go apart; a failure it gives stops the return,
    /// as a dialog that opened meanwhile would take it for a Yes (#497).
    /// Terminal.app sends the return with the words, the IDE bridge and
    /// background jobs take the reply whole: there it isn't asked.
    static func send(_ text: String, images: [URL] = [], named: [URL] = [], to session: ClaudeSession, bridge: URL,
                     beforeReturn: (() -> Failure?)? = nil) -> Failure? {
        let paths = images.map(\.path)
        let delay = ClaudeTyping.enterDelay(session.provider)
        let steps = delay.map { ClaudeTyping.steps(text, images: paths, enterAfter: $0) } ?? ClaudeTyping.steps(text, images: paths)
        if let beforeReturn, ClaudeTyping.typesSteps(session.host), let typing = ClaudeTyping.beforeReturn(steps) {
            // Each pass makes sure of the window again (Alacritty, Warp), so
            // that look sits right before the return, after the session's.
            return ClaudeTyping.split(typing, type: { typed($0, to: session, bridge: bridge) },
                                      beforeReturn: beforeReturn)
        }
        switch session.host {
        case .orcaChat(let chat):
            // The chat takes the reply whole, so the look goes before all of
            // it: a refusal there leaves nothing typed (#630).
            if let refusal = beforeReturn?() { return refusal == .askedFirst ? .waiting : refusal }
            return ClaudeOrca.send(text, images: paths, to: chat, pid: session.pid)
        case .terminal(let tty):
            // Kimi Code sends on the return that comes with the paste there; a
            // second one would answer the dialog it may open next (#240).
            let delay = session.provider == .kimi ? nil : delay
            let script = !paths.isEmpty ? ClaudeTerminalScripts.type(text, images: paths, tty: tty)
                : delay.map { ClaudeTerminalScripts.type(text, tty: tty, enterAfter: $0) } ?? ClaudeTerminalScripts.type(text, tty: tty)
            return run(script, in: ClaudeSessionHosts.terminal)
        case .iterm(let tty):
            return run(ClaudeTTYTerminalScripts.itermType(steps, tty: tty), in: ClaudeTerminalApps.iterm)
        case .ghostty(let tty):
            return run(ClaudeTTYTerminalScripts.ghosttyType(steps, tty: tty), in: ClaudeTerminalApps.ghostty)
        case .tmux(let target):
            return ClaudeTmux.send(steps, to: target, tty: ClaudeSessionHosts.tty(of: session.pid))
        case .zellij(let target):
            return ClaudeZellij.send(steps, to: target, pid: session.pid)
        case .herdr(let target):
            return ClaudeHerdr.send(steps, to: target, pid: session.pid)
        case .cmux(let target):
            return ClaudeCmux.send(steps, to: target, pid: session.pid)
        case .orca(let target):
            return ClaudeOrca.send(steps, to: target, pid: session.pid)
        case .wezterm(let pane, let socket):
            return ClaudeWezTerm.send(steps, pane: pane, socket: socket, tty: ClaudeSessionHosts.tty(of: session.pid))
        case .kitty(let window, let socket?):
            return ClaudeKitty.send(steps, window: window, pid: session.pid, socket: socket)
        case .alacritty(let tty):
            return ClaudeAlacritty.send(steps, pid: session.pid, tty: tty)
        case .warp(let pane):
            return ClaudeWarp.send(steps, to: pane, pid: session.pid)
        case .jetbrains:
            // The plugin types the steps as they are, a hook agent's later return included.
            guard let shell = ClaudeTerminalBridge.shell(of: session.pid) else { return .unreachable }
            return ClaudeTerminalBridge.steps(steps, shell: shell, folder: bridge) ? nil : .unreachable
        case .ide:
            guard let shell = ClaudeTerminalBridge.shell(of: session.pid) else { return .unreachable }
            if paths.isEmpty { return ClaudeTerminalBridge.send(text, shell: shell, folder: bridge) ? nil : .unreachable }
            return ClaudeTerminalBridge.send(text, images: paths, named: named.isEmpty ? paths : named.map(\.path),
                                             shell: shell, folder: bridge)
        case .background(let job):
            return ClaudeBackgroundReply.send(text, images: paths, job: job, configHome: session.background?.configHome)
        case .kitty, .app, .remote, .unknown:
            return .unreachable
        }
    }

    /// Types steps into a terminal `ClaudeTyping.typesSteps` takes.
    private static func typed(_ steps: [ClaudeTypingStep], to session: ClaudeSession, bridge: URL) -> Failure? {
        switch session.host {
        case .iterm(let tty):
            return run(ClaudeTTYTerminalScripts.itermType(steps, tty: tty), in: ClaudeTerminalApps.iterm)
        case .ghostty(let tty):
            return run(ClaudeTTYTerminalScripts.ghosttyType(steps, tty: tty), in: ClaudeTerminalApps.ghostty)
        case .tmux(let target):
            return ClaudeTmux.send(steps, to: target, tty: ClaudeSessionHosts.tty(of: session.pid))
        case .zellij(let target):
            return ClaudeZellij.send(steps, to: target, pid: session.pid)
        case .herdr(let target):
            return ClaudeHerdr.send(steps, to: target, pid: session.pid)
        case .cmux(let target):
            return ClaudeCmux.send(steps, to: target, pid: session.pid)
        case .orca(let target):
            return ClaudeOrca.send(steps, to: target, pid: session.pid)
        case .wezterm(let pane, let socket):
            return ClaudeWezTerm.send(steps, pane: pane, socket: socket, tty: ClaudeSessionHosts.tty(of: session.pid))
        case .kitty(let window, let socket?):
            return ClaudeKitty.send(steps, window: window, pid: session.pid, socket: socket)
        case .alacritty(let tty):
            return ClaudeAlacritty.send(steps, pid: session.pid, tty: tty)
        case .warp(let pane):
            return ClaudeWarp.send(steps, to: pane, pid: session.pid)
        case .jetbrains:
            guard let shell = ClaudeTerminalBridge.shell(of: session.pid) else { return .unreachable }
            return ClaudeTerminalBridge.steps(steps, shell: shell, folder: bridge) ? nil : .unreachable
        default:
            return .unreachable
        }
    }

    /// Presses keys in the session's terminal, nothing pasted.
    static func press(_ steps: [ClaudeTypingStep], to session: ClaudeSession) -> Failure? {
        guard ClaudeTyping.takesKeys(session.host) else { return .unreachable }
        switch session.host {
        case .terminal(let tty):
            return run(ClaudeTerminalScripts.press(steps, tty: tty), in: ClaudeSessionHosts.terminal)
        case .iterm(let tty):
            return run(ClaudeTTYTerminalScripts.itermType(steps, tty: tty), in: ClaudeTerminalApps.iterm)
        case .tmux(let target):
            return ClaudeTmux.send(steps, to: target, tty: ClaudeSessionHosts.tty(of: session.pid))
        case .zellij(let target):
            return ClaudeZellij.send(steps, to: target, pid: session.pid)
        case .herdr(let target):
            return ClaudeHerdr.send(steps, to: target, pid: session.pid)
        case .cmux(let target):
            return ClaudeCmux.send(steps, to: target, pid: session.pid)
        case .orca(let target):
            return ClaudeOrca.send(steps, to: target, pid: session.pid)
        case .wezterm(let pane, let socket):
            return ClaudeWezTerm.send(steps, pane: pane, socket: socket, tty: ClaudeSessionHosts.tty(of: session.pid))
        case .kitty(let window, let socket?):
            return ClaudeKitty.send(steps, window: window, pid: session.pid, socket: socket)
        case .alacritty(let tty):
            return ClaudeAlacritty.send(steps, pid: session.pid, tty: tty)
        case .warp(let pane):
            return ClaudeWarp.send(steps, to: pane, pid: session.pid)
        case .jetbrains:
            guard let shell = ClaudeTerminalBridge.shell(of: session.pid) else { return .unreachable }
            return ClaudeTerminalBridge.steps(steps, shell: shell, folder: ClaudeTerminalBridge.folder()) ? nil : .unreachable
        default:
            return .unreachable
        }
    }

    /// Runs a script that types into the session's own tab, with the app's
    /// Automation consent; it answers "sent" only when it found the tab.
    private static func run(_ script: String, in bundle: String) -> Failure? {
        guard AppleScriptRunner.consentToAutomate(bundleID: bundle) else { return .unreachable }
        let result = AppleScriptRunner.run(script)
        return result.ok && result.output == "sent" ? nil : .unreachable
    }
}

/// A JetBrains IDE on this Mac and the bridge plugin in it (#329).
struct ClaudeJetBrainsStatus: Equatable, Identifiable {
    let ide: ClaudeJetBrainsIDE
    let state: ClaudeJetBrains.State
    var id: String { ide.id }
}

/// An editor on this Mac and the state of the extension in it.
struct ClaudeBridgeStatus: Equatable, Identifiable {
    let ide: ClaudeIDE
    let installed: Bool
    let outdated: Bool
    var id: String { ide.bundle }
}

/// Puts the bridge extension that ships inside the app into an editor built
/// on VS Code (Antigravity, VS Code, Cursor, Windsurf), through the editor's
/// own command line. The same extension serves them all.
enum ClaudeBridgeInstaller {
    static let identifier = "openbar.openbar-terminal-bridge"

    static func installedVersions(_ ide: ClaudeIDE, home: URL) -> [String] {
        guard let folder = ide.places(home: home)?.extensions.path else { return [] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { $0.hasPrefix(identifier + "-") }.map { String($0.dropFirst(identifier.count + 1)) }
    }

    static func isInstalled(_ ide: ClaudeIDE, home: URL) -> Bool { !installedVersions(ide, home: home).isEmpty }

    /// The editors on this Mac, the ones the island can reach.
    static func editors() -> [ClaudeIDE] { ClaudeIDE.all.filter { $0.app != nil } }

    /// The version the app carries, from the extension's own manifest.
    static var bundledVersion: String? {
        guard let manifest = Bundle.main.url(forResource: "AntigravityBridge", withExtension: nil)?
                .appending(path: "extension/package.json"),
              let data = FileManager.default.contents(atPath: manifest.path),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return json["version"] as? String
    }

    static func isOutdated(_ ide: ClaudeIDE, home: URL) -> Bool {
        guard let bundled = bundledVersion else { return false }
        return !installedVersions(ide, home: home).contains { $0 == bundled || $0.hasPrefix(bundled + "-") }
    }

    /// The extension as it was named before Openbar had its own name.
    static let legacyIdentifier = "vorssaint.vorssaint-terminal-bridge"

    /// Takes the extension out of every editor that has it.
    static func uninstall(home: URL, identifier: String = identifier) {
        for ide in editors() {
            guard let folder = ide.places(home: home)?.extensions.path,
                  ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).contains(where: { $0.hasPrefix(identifier + "-") }),
                  let cli = ide.places(home: home)?.cli else { continue }
            _ = try? run(cli.path, ["--uninstall-extension", identifier], in: home)
        }
    }

    /// The editors that still hold the extension under its old name.
    static func editorsWithLegacy(home: URL) -> [ClaudeIDE] {
        editors().filter { ide in
            guard let folder = ide.places(home: home)?.extensions.path else { return false }
            return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).contains { $0.hasPrefix(legacyIdentifier + "-") }
        }
    }

    enum Failure: Equatable {
        case missing, noEditor, packaging, refused
        case other(String)
    }

    /// Installs the extension, or the newer one the app carries. Nil when it worked.
    static func install(_ ide: ClaudeIDE, home: URL) -> Failure? {
        guard let source = Bundle.main.url(forResource: "AntigravityBridge", withExtension: nil) else { return .missing }
        guard let cli = ide.places(home: home)?.cli else { return .noEditor }
        let work = FileManager.default.temporaryDirectory.appending(path: "openbar-bridge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        let package = work.appending(path: "openbar-terminal-bridge.vsix")
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = try run("/usr/bin/zip", ["-q", "-r", "-X", package.path, "."], in: source)
            guard zip == 0 else { return .packaging }
            let installed = try run(cli.path, ["--install-extension", package.path, "--force"], in: work)
            return installed == 0 ? nil : .refused
        } catch {
            return .other(error.localizedDescription)
        }
    }

    private static func run(_ tool: String, _ arguments: [String], in folder: URL) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}

/// What the Sessions section leaves outside the app's own folders, taken
/// away when the app is uninstalled: its hooks in Claude Code's settings,
/// the Antigravity extension and the `~/.openbar` folder they talk through.
enum ClaudeSessionCleanup {
    /// The official build and the Developer build share the extension and
    /// its folder; each takes away only its own hooks and socket, and the
    /// shared parts go with the last of them.
    static func siblings(of bundle: String) -> [String] {
        let official = "com.openbar.app"
        return bundle == official ? [official + ".dev"] : [official]
    }

    /// What was taken away, for the uninstaller to report.
    @discardableResult
    static func removeForUninstall(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                   bundle: String = ClaudeSessionService.bundleID,
                                   siblingInstalled: (String) -> Bool = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
        -> (hooks: Bool, shared: Bool) {
        let settings = ClaudeHookInstaller.settingsURL(home: home)
        var hooks = false
        // Every account's settings, each file once (#216).
        var files: [URL] = []
        for url in [settings] + ClaudeAccounts.all(home: home).map(\.settingsURL)
        where !files.contains(where: { $0.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() }) {
            files.append(url)
        }
        for file in files {
            guard let current = try? ClaudeHookInstaller.read(file), ClaudeHookInstaller.hasAny(in: current, bundle: bundle)
            else { continue }
            if (try? ClaudeHookInstaller.update(file) { ClaudeHookInstaller.removing(from: $0, bundle: bundle) }) != nil {
                hooks = true
            }
        }
        // Gemini CLI's, Copilot CLI's, Cursor's and OpenCode's go with them.
        AgentHookInstaller.removeAll(home: home, bundle: bundle)
        // And those in folders and tools added on the Hooks page (#236).
        for setting in AgentFolders.all() {
            guard let provider = setting.provider else { continue }
            try? AgentHookInstaller.remove(provider, home: home, bundle: bundle, folder: setting.url)
        }
        for tool in CustomHookTools.all() {
            try? AgentHookInstaller.removeCustom(tool.file, bundle: bundle)
        }
        let folder = home.appending(path: ".openbar", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder.appending(path: "\(bundle).sock"))
        let others = siblings(of: bundle).filter { sibling in
            siblingInstalled(sibling)
                || ((try? ClaudeHookInstaller.read(settings)).map { ClaudeHookInstaller.hasAny(in: $0, bundle: sibling) } ?? false)
        }
        guard others.isEmpty else { return (hooks, false) }
        ClaudeBridgeInstaller.uninstall(home: home)
        ClaudeJetBrains.removeAll(home: home)
        try? FileManager.default.removeItem(at: folder)
        return (hooks, true)
    }
}

// MARK: - Sample request (#168)

extension ClaudeSessionService {
    /// Shows a made-up permission request in the island, the way a real one
    /// arrives, so onboarding can show what will happen before any agent
    /// asks. Answering it goes nowhere. False when sessions are off.
    @discardableResult
    func showSample(at now: Date = Date()) -> Bool {
        guard NotchClaudeSessionsSupport.isEnabled() else { return false }
        sampleAnswer = nil
        queue.async { [self] in
            sampleRound += 1
            let session = ClaudeSessionSample.waiting(round: sampleRound, home: home, now: now)
            sample = session
            sampleEvents.append(.needsPermission(id: session.id, tool: session.permission?.tool ?? ""))
            publish(now: now)
        }
        return true
    }

    /// Takes the sample out, as when onboarding closes before it was answered.
    func dismissSample() {
        queue.async { [self] in
            guard sample != nil else { return }
            sampleRound += 1
            sample = nil
            publish(now: Date())
        }
    }

    /// Queue. The sample plays out the answer: an allowed command runs a
    /// moment and finishes, a denied one stops, then the sample leaves.
    fileprivate func answerSample(request: String, _ decision: ClaudeHookMessage.Decision) {
        guard var session = sample, session.permission?.requestID == request else { return }
        let round = sampleRound
        let now = Date()
        let allowed: Bool
        switch decision {
        case .deny: allowed = false
        default: allowed = true
        }
        session = ClaudeSessionSample.answered(session, allowed: allowed, now: now)
        sample = session
        publish(now: now)
        DispatchQueue.main.async { self.sampleAnswer = decision }
        let after = { (delay: TimeInterval, change: @escaping () -> Void) in
            self.queue.asyncAfter(deadline: .now() + delay) { [self] in
                guard sampleRound == round, sample != nil else { return }
                change()
                publish(now: Date())
            }
        }
        if allowed {
            after(1.6) { [self] in
                guard let running = sample else { return }
                let finished = ClaudeSessionSample.finished(running, now: Date())
                sample = finished
                sampleEvents.append(.finished(id: finished.id, duration: 2))
            }
        }
        after(allowed ? 7 : 2.5) { [self] in sample = nil }
    }
}


/// A hook session that is a teammate in a pane of its own (#311).
struct ClaudePaneLink: Equatable {
    var lead: String
    var name: String
    /// Its `claude` process, which Open and Reply reach.
    var pid: Int32
    var transcript: String?

    /// A hook's process and the ones above it, read while it still waits.
    static func ancestry(of peer: pid_t) -> [Int32] {
        var chain: [Int32] = []
        var pid: Int32? = peer > 0 ? peer : nil
        while let current = pid, chain.count < 5 {
            chain.append(current)
            pid = AgentHookProcess.parent(of: current)
        }
        return chain
    }
}
