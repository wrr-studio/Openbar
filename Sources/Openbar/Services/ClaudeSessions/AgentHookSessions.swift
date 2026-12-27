// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// The sessions of Gemini CLI, Copilot CLI, Cursor and OpenCode, kept from
/// the events their hooks and plugin send. None of these agents keeps a
/// registry the island could read, so a session is listed from its first
/// event until it ends, its process quits, or (for Cursor's app, whose
/// process outlives its conversations) it has been quiet a while.
/// Not thread-safe: the service uses it on its queue.
final class AgentHookSessions {
    /// How long an unread finished turn stays marked, as for Claude Code.
    static let finishedFor = ClaudeSessionEngine.finishedFor
    /// A Cursor or Antigravity conversation nothing was heard from for this
    /// long leaves the list.
    static let quietFor: TimeInterval = 30 * 60
    /// The agents whose process outlives its conversations: Cursor's app, and
    /// the language server under Antigravity's app, IDE window or `agy`.
    static let outlived: Set<ClaudeSessionProvider> = [.cursor, .antigravity]
    static let timelineLength = 12
    static let chatLength = 40

    struct Entry {
        let provider: ClaudeSessionProvider
        let sessionID: String
        var pid: Int32
        var cwd: String
        let firstSeen: Date
        var heard: Date
        var turnOpen = false
        var turnStarted: Date?
        var turnEnded: Date?
        var completed = true
        var acknowledged: Date?
        var tools: [ClaudeToolUse] = []
        var permission: ClaudePermission?
        /// What the tool about to run would ask, for an agent that names it
        /// only before it asks (Grok CLI).
        var nextAsk: ClaudePermission?
        /// Whether the island can answer `permission`.
        var answerable = false
        var asking = false
        var model: String?
        var title: String?
        var lastText: String?
        var chat: [ClaudeChatMessage] = []
        var usage: [String: (tokens: AgentTokens, cost: Double)] = [:]
        /// Where the person sees a Hermes session: `cli`, `tui` or `desktop`.
        var client: String?
        /// When its last turn ended on an error; none once another began.
        var failedAt: Date?
        /// That error was a rate limit: the plan's, once its reading says so.
        var rateLimited = false
        /// The plan's limit that stopped its last turn (Grok CLI, #602).
        var limit: ClaudeLimitStop?
        /// The plan was looked at since that turn, and has room.
        var planHasRoom = false
        /// It runs in its agent's no-ask mode (Grok CLI, #602).
        var noAsk = false
        var effort: String?
        var tasks: ClaudeTaskProgress?
        /// What the turn, and the whole session, changed and checked (#404).
        var turnLedger = SessionHandoffLedger()
        var sessionLedger = SessionHandoffLedger()

        var openTool: ClaudeToolUse? { tools.last { $0.finished == nil } }

        /// An OpenCode 2 session, which lives in OpenCode's background server:
        /// the server's pid outlives it and says nothing of where it shows (#424).
        var inOpenCodeServer: Bool { provider == .opencode && client == AgentOpenCodePlugin.serverClient }

        /// The config folder's tag or tool id of a Codex session or tool
        /// heard through hooks the Hooks page wrote (#236).
        var via: String? {
            guard provider == .codex || provider == .custom, let colon = sessionID.firstIndex(of: ":") else { return nil }
            return String(sessionID[..<colon])
        }
    }

    private(set) var entries: [String: Entry] = [:]
    private var phases: [String: (phase: ClaudeSessionPhase, since: Date)] = [:]
    private var messageID = 0

    var isEmpty: Bool { entries.isEmpty }

    func owns(_ id: String) -> Bool { entries[id] != nil }

    func entry(_ id: String) -> Entry? { entries[id] }

    // MARK: Input

    func ingest(_ event: AgentHookEvent, now: Date) {
        let id = event.id
        if case .ended = event.kind {
            entries[id] = nil
            phases[id] = nil
            return
        }
        var entry = entries[id] ?? Entry(provider: event.provider, sessionID: event.sessionID, pid: event.pid,
                                         cwd: event.cwd ?? "", firstSeen: now, heard: now)
        if event.pid > 0 { entry.pid = event.pid }
        if let cwd = event.cwd, !cwd.isEmpty { entry.cwd = cwd }
        entry.heard = now
        let date = min(event.date, now)
        switch event.kind {
        case .started, .ended:
            break
        case .prompt(let text):
            // The handoff counts this turn's work alone (#404).
            entry.turnLedger.begin(at: date)
            entry.turnOpen = true
            entry.turnStarted = date
            entry.turnEnded = nil
            entry.completed = false
            entry.clearFailure()
            entry.clearWait()
            // A list run to its end belongs to the turns before (#215).
            if entry.tasks?.finished == true { entry.tasks = nil }
            if let text { entry.append(.user, text, at: date, id: &messageID) }
        case .working:
            if !entry.turnOpen {
                entry.turnLedger.begin(at: date)
                entry.turnOpen = true
                entry.turnStarted = date
                entry.turnEnded = nil
                entry.completed = false
                entry.clearFailure()
            }
        case .toolStarted(let use):
            guard !entry.tools.contains(where: { $0.id == use.id }) else { break }
            entry.openTurn(at: date)
            // A tool that runs was allowed, wherever.
            if !entry.answerable { entry.clearWait() }
            entry.tools.append(use)
            entry.tools = Array(entry.tools.suffix(Self.timelineLength))
            // Aider never tells a command failed: how it went stays unknown.
            var mark = use.handoff
            if event.provider == .aider { mark?.unknownOutcome = true }
            entry.turnLedger.started(tool: use.id, mark)
            entry.sessionLedger.started(tool: use.id, mark)
        case .toolFinished(let toolID, let name, let key, let failed, let started):
            entry.openTurn(at: date)
            entry.nextAsk = nil
            // TRAE CLI's request once let go is answered in its dialog: its tool running says yes (#317).
            if !entry.answerable || (event.provider == .traecli && entry.permission?.inAgentDialog == true) { entry.clearWait() }
            let index = toolID.flatMap { id in entry.tools.lastIndex { $0.id == id } }
                ?? entry.tools.firstIndex { $0.finished == nil && $0.name == name && (key == nil || $0.inputKey == key) }
                ?? entry.tools.firstIndex { $0.finished == nil && $0.name == name }
            if let index {
                entry.tools[index].finished = max(date, entry.tools[index].started)
                entry.tools[index].failed = failed
                entry.turnLedger.finished(tool: entry.tools[index].id, failed: failed)
                entry.sessionLedger.finished(tool: entry.tools[index].id, failed: failed)
            } else {
                // Cursor tells of a tool only once it ran.
                var use = ClaudeToolUse(id: toolID ?? UUID().uuidString, name: name.isEmpty ? "Tool" : name, summary: nil,
                                        started: started ?? date)
                use.finished = date
                use.failed = failed
                use.inputKey = key
                entry.tools.append(use)
                entry.tools = Array(entry.tools.suffix(Self.timelineLength))
            }
        case .permission(var permission):
            entry.openTurn(at: date)
            // Hermes asks a question the island can't answer with a key: in Hermes.
            // So does Droid one it couldn't read, which made the session wait already.
            if permission.tool.isEmpty, entry.nextAsk == nil,
               event.provider == .hermes || (event.provider == .droid && entry.asking) {
                entry.asking = true
                break
            }
            // Grok's, Droid's and Copilot's prompts name no tool: the one their last PreToolUse named waits.
            if permission.tool.isEmpty {
                let asked = permission
                // A prompt's own message (Copilot's) is only a summary of it: Deny answers it, never Allow.
                let message = asked.detail.isEmpty ? nil : PermissionContent(full: asked.detail, complete: false, originalLength: nil)
                permission = entry.nextAsk ?? ClaudePermission(requestID: asked.requestID, tool: "Tool", summary: asked.summary,
                                                               detail: message?.preview ?? asked.detail, content: message,
                                                               offersAlways: false, since: asked.since)
                permission = permission.renewed(requestID: asked.requestID, since: asked.since)
                // What the prompt itself says it offers (Copilot's second choice, #417).
                if asked.offersAlways { permission = permission.offering(always: true) }
            }
            entry.permission = permission
            // Codex through hooks only hears of a request: Codex asks in its terminal.
            entry.answerable = event.provider.answersPermissions && entry.via == nil
            entry.asking = false
        case .heldPermission(let permission):
            entry.openTurn(at: date)
            entry.permission = permission
            entry.answerable = true
            entry.asking = false
        case .permissionSettled(let request):
            if request == nil || entry.permission?.requestID == request { entry.clearWait() }
        // The notice that follows Grok's question names the one its card shows.
        case .question where event.provider == .grok && entry.permission?.asksQuestions == true:
            break
        case .question:
            entry.openTurn(at: date)
            entry.asking = true
        case .reply(let text):
            entry.lastText = text
            entry.append(.assistant, text, at: date, id: &messageID)
        case .stopped(let text, let failed):
            guard entry.turnOpen || entry.permission != nil || entry.asking else { break }
            entry.turnOpen = false
            entry.turnEnded = date
            entry.completed = !failed
            entry.nextAsk = nil
            entry.clearWait()
            for index in entry.tools.indices where entry.tools[index].finished == nil {
                entry.tools[index].finished = max(date, entry.tools[index].started)
            }
            if let text {
                entry.lastText = text
                if entry.chat.last?.role != .assistant || entry.chat.last?.text != text {
                    entry.append(.assistant, text, at: date, id: &messageID)
                }
                if let last = entry.chat.indices.last, entry.chat[last].role == .assistant { entry.chat[last].endsTurn = true }
            } else if let last = entry.chat.indices.last, entry.chat[last].role == .assistant {
                entry.chat[last].endsTurn = true
            }
        case .failed(let rateLimited):
            guard !entry.turnOpen else { break }
            entry.failedAt = date
            entry.rateLimited = rateLimited
        case .model(let model):
            entry.model = model
        case .mayAsk(let permission):
            entry.nextAsk = permission
        case .title(let title):
            entry.title = title
        case .usage(let key, let tokens, let cost):
            entry.usage[key] = (tokens, cost)
        case .client(let name):
            entry.client = name
        case .noAsk(let noAsk):
            entry.noAsk = noAsk
        case .effort(let effort):
            entry.effort = effort
        case .tasks(let tasks):
            entry.tasks = tasks.total > 0 ? tasks : nil
        }
        entries[id] = entry
    }

    /// How long after a rate limit ended a Grok turn its plan can still tell
    /// why. The plan is read right after; a window spent long after that turn
    /// is not what stopped it.
    static let grokLimitLookup: TimeInterval = 900
    /// How long the end of such a turn waits for that reading before it is told.
    static let grokLimitHold: TimeInterval = 20

    /// Whether a Grok session's last turn ended, a moment ago, on a rate limit
    /// not known yet to be its plan's.
    func awaitsGrokLimit(now: Date) -> Bool {
        entries.values.contains { Self.awaitsGrokLimit($0, now: now) }
    }

    private static func awaitsGrokLimit(_ entry: Entry, now: Date) -> Bool {
        guard entry.provider == .grok, entry.rateLimited, entry.limit == nil, let failed = entry.failedAt else { return false }
        return now.timeIntervalSince(failed) <= grokLimitLookup
    }

    /// Its turn just ended on a rate limit, and whether the plan's was it is
    /// being asked: the turn counts as open meanwhile, so its end is told
    /// once, as what it was (#602).
    private static func settles(_ entry: Entry, now: Date) -> Bool {
        guard awaitsGrokLimit(entry, now: now), !entry.planHasRoom, let failed = entry.failedAt else { return false }
        return now.timeIntervalSince(failed) < grokLimitHold
    }

    /// What Grok's plan says of a turn its rate limit ended: while it is
    /// spent, its reset, which that turn waits for. Grok says `rate_limit` for
    /// a busy server too, so with room left in the plan the turn only failed;
    /// that is known once the plan was asked after it, or when nothing asks (#602).
    func grokPlanRead(_ plan: AgentGrokPlanState, now: Date) {
        for (id, entry) in entries where Self.awaitsGrokLimit(entry, now: now) {
            guard let failed = entry.failedAt else { continue }
            if let reset = plan.spentUntil, failed < reset {
                entries[id]?.limit = ClaudeLimitStop(at: failed, resetsAt: reset, kind: nil)
            } else if !plan.asks || plan.askedAt.map({ $0 > failed }) == true {
                entries[id]?.planHasRoom = true
            }
        }
    }

    /// The person answered the request here; the agent tells when it moves on.
    func resolve(_ id: String, request: String) {
        guard entries[id]?.permission?.requestID == request else { return }
        entries[id]?.clearWait()
    }

    /// The agent's release is too old for the island to answer its dialog,
    /// or the island can't tell: the request is answered in the agent (#417).
    func keepInAgent(_ id: String, request: String) {
        guard entries[id]?.permission?.requestID == request else { return }
        entries[id]?.answerable = false
    }

    /// The agent's dialog turned out to offer Always, as its log told a
    /// moment after it asked (Copilot CLI, #417).
    func offerAlways(_ id: String, request: String) {
        guard let permission = entries[id]?.permission, permission.requestID == request, !permission.offersAlways else { return }
        entries[id]?.permission = permission.offering(always: true)
    }

    /// The agent shows its own dialog for the request now: the island
    /// answers it there, with keys (Qwen Code, #239).
    func moveToDialog(_ id: String, request: String) {
        guard entries[id]?.permission?.requestID == request else { return }
        entries[id]?.permission?.inAgentDialog = true
    }

    func acknowledge(_ id: String, now: Date) {
        entries[id]?.acknowledged = now
    }

    /// Forgets every text and title read so far.
    func purgeContent() {
        for id in entries.keys {
            entries[id]?.title = nil
            entries[id]?.lastText = nil
            entries[id]?.chat = []
            if let tools = entries[id]?.tools {
                entries[id]?.tools = tools.map { var tool = $0; tool.summary = nil; tool.handoff = tool.handoff?.stripped(); return tool }
            }
            if let tasks = entries[id]?.tasks { entries[id]?.tasks = tasks.stripped() }
            entries[id]?.turnLedger.purge()
            entries[id]?.sessionLedger.purge()
        }
    }

    /// Drops sessions whose process is gone, and Cursor and Antigravity
    /// conversations long quiet.
    func prune(now: Date, alive: (Int32) -> Bool = AgentHookSessions.isAlive) {
        for (id, entry) in entries {
            let gone = entry.pid > 0 && !alive(entry.pid)
            // A Hermes session whose client wasn't found lives in its gateway:
            // it goes when its client closes, or once long quiet.
            // So does a session Kimi Code's server holds: the server outlives it.
            // So does the CodeBuddy IDE's process, which outlives its agent's conversations (#319).
            let outlived = Self.outlived.contains(entry.provider) || (entry.provider == .hermes && entry.pid <= 0)
                || (entry.provider == .codebuddy && entry.client != nil && entry.client != AgentCodeBuddy.cliClient)
                // So does the Qoder IDE's language server (#318).
                || (entry.provider == .qoder && entry.client == AgentQoder.ideClient)
                // So does the engine Kilo Code's VS Code and JetBrains extensions run (#315), and Kilo Desktop's (#640).
                || (entry.provider == .kilo && AgentKilo.outlived(entry.client))
                // So does the TRAE IDE's helper process, which runs every task's hooks (#317).
                || entry.provider == .trae
                || (entry.provider == .kimi && (entry.client == AgentKimi.kapClient || entry.client == AgentKimi.vscodeClient))
                // So does OpenCode 2's background server, which runs every session (#424).
                || entry.inOpenCodeServer
            let quiet = outlived && !entry.turnOpen && entry.permission == nil
                && now.timeIntervalSince(entry.heard) > Self.quietFor
            if gone || quiet {
                entries[id] = nil
                phases[id] = nil
            }
        }
    }

    static func isAlive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 || errno == EPERM }

    /// Whether a Hermes session's prompts take the island's keys: its
    /// classic terminal UI's do; its Ink UI and its app are answered there.
    static func hermesTakesKeys(_ client: String?) -> Bool { client == nil || client == "cli" }

    // MARK: Output

    static func phase(_ entry: Entry, now: Date) -> ClaudeSessionPhase {
        if entry.permission != nil { return .waitingPermission }
        if entry.asking { return .waitingInput }
        if entry.turnOpen || settles(entry, now: now) { return entry.openTool != nil ? .runningTool : .generating }
        if let ended = entry.turnEnded, entry.completed, now.timeIntervalSince(ended) < finishedFor,
           (entry.acknowledged ?? .distantPast) < ended {
            return .finished
        }
        if entry.limit?.holds(at: now) == true { return .limited }
        return .idle
    }

    /// The sessions as the island shows them, with the changes worth a notice.
    /// `host` finds the terminal or app of a process.
    func snapshot(now: Date, previews: Bool, host: (Int32) -> ClaudeSessionHost,
                  branch: (String) -> String?) -> (sessions: [ClaudeSession], events: [ClaudeSessionEvent]) {
        var sessions: [ClaudeSession] = []
        var events: [ClaudeSessionEvent] = []
        for (id, entry) in entries {
            let phase = Self.phase(entry, now: now)
            let previous = phases[id]
            let since = previous?.phase == phase ? previous?.since ?? now : now
            phases[id] = (phase, since)
            if let previous, previous.phase != phase {
                switch phase {
                case .waitingPermission:
                    events.append(.needsPermission(id: id, tool: entry.permission?.tool ?? ""))
                case .waitingInput:
                    events.append(.needsInput(id: id))
                case .finished where previous.phase.isActive || previous.phase.isWaiting:
                    let duration = entry.turnStarted.flatMap { start in entry.turnEnded.map { $0.timeIntervalSince(start) } }
                    events.append(.finished(id: id, duration: duration))
                default: break
                }
            }
            sessions.append(session(id: id, entry, phase: phase, since: since, settles: Self.settles(entry, now: now), previews: previews,
                                    host: host(entry.inOpenCodeServer ? 0 : entry.pid), branch: branch(entry.cwd)))
        }
        return (sessions, events)
    }

    private func session(id: String, _ entry: Entry, phase: ClaudeSessionPhase, since: Date, settles: Bool, previews: Bool,
                         host: ClaudeSessionHost, branch: String?) -> ClaudeSession {
        var timeline = entry.tools
        if !previews { for index in timeline.indices { timeline[index].summary = nil } }
        // The ledger holds what the marks tell (#404).
        for index in timeline.indices { timeline[index].handoff = nil }
        let project = switch entry.provider {
        case .zcode: AgentHookMessage.zcodeProject(entry.cwd)
        case .kilo: AgentKilo.project(entry.cwd)
        default: AgentLogParser.projectName(entry.cwd)
        }
        let tokens = entry.usage.values.reduce(AgentTokens()) { total, part in
            AgentTokens(input: total.input + part.tokens.input, cacheWrite: total.cacheWrite + part.tokens.cacheWrite,
                        cacheRead: total.cacheRead + part.tokens.cacheRead, output: total.output + part.tokens.output,
                        reasoning: total.reasoning + part.tokens.reasoning)
        }
        let cost = entry.usage.values.reduce(0) { $0 + $1.cost }
        let tasks = previews ? entry.tasks : entry.tasks?.stripped()
        // A request only the agent can answer is shown as waiting there.
        // Grok's and Factory Droid's are answered with keys, where their terminal takes them.
        // Hermes's with keys in its classic terminal UI, through its gateway
        // anywhere else. Qwen Code's question or plan with keys, in its own
        // dialog; its tools' through the hook the island holds.
        let qwenKeys = entry.provider == .qwen && entry.permission.map(AgentQwen.answeredByKeys) == true
        // Kiro CLI's tools through the hook the island holds; once let go, by keys in its dialog (#238).
        let kiroKeys = entry.provider == .kiro && entry.permission?.inAgentDialog == true
        // CodeBuddy Code's tools through the hook the island holds; its
        // questions, plans and tools once let go by keys in its dialog. The
        // IDE's agent asks in its own window (#319).
        let codebuddyKeys = entry.provider == .codebuddy && entry.permission.map(AgentCodeBuddy.answeredByKeys) == true
        let codebuddyIDE = entry.provider == .codebuddy && entry.client != nil && entry.client != AgentCodeBuddy.cliClient
        // The Qoder IDE's agent asks in its own window, whatever its hook answers (#318).
        let qoderIDE = entry.provider == .qoder && entry.client == AgentQoder.ideClient
        // The TRAE IDE asks in its own window; TRAE CLI's questions and plans,
        // and a tool's request once let go, in its terminal (#317).
        let traeIDE = entry.provider == .trae
        let traecliDialog = entry.provider == .traecli && entry.permission?.inAgentDialog == true
        // Command Code's through the mod that holds them; once let go, in its own dialog (#324).
        let commandcodeDialog = entry.provider == .commandcode && entry.permission?.inAgentDialog == true
        // MiniMax's tools through the hook the island holds for a few
        // seconds; its questions, plans and tools once let go by keys in its dialog (#320).
        let minimaxKeys = entry.provider == .minimax && entry.permission.map(AgentMiniMax.answeredByKeys) == true
        // Gemini CLI's and Copilot CLI's dialogs take keys too (#417).
        let keyed = entry.provider == .grok || entry.provider == .droid || entry.provider == .gemini || entry.provider == .copilot
            || qwenKeys || kiroKeys || codebuddyKeys || minimaxKeys
        // Cline's CLI takes keys where its terminal does, and an approval
        // through Cline's hub anywhere; its extension asks in its own panel.
        let clineAnswers = entry.provider == .cline && entry.client != AgentCline.extensionClient
            && (ClaudeTyping.takesKeys(host) || (entry.client == AgentCline.hubClient && entry.permission?.asksQuestions == false))
        // Kimi Code's terminal UI takes keys where its terminal does; its
        // server answers for `kimi web` and its app; its VS Code extension
        // asks in its own panel (#240).
        let kimiServed = entry.provider == .kimi && entry.client == AgentKimi.kapClient
        let kimiAnswers = entry.provider == .kimi && entry.client != AgentKimi.vscodeClient
            && (kimiServed || ClaudeTyping.takesKeys(host))
        // Goose's CLI takes keys where its terminal does; its app and
        // editors ask in their own windows (#313).
        let gooseAnswers = entry.provider == .goose && entry.client == AgentGoose.cliClient && ClaudeTyping.takesKeys(host)
        // Aider's questions take keys where the island reads its terminal's screen (#314).
        let aiderAnswers = entry.provider == .aider && ClaudeTyping.takesKeys(host) && AgentAider.readsScreen(host)
        let inAgent = entry.permission != nil
            && (!entry.answerable || (keyed && !ClaudeTyping.takesKeys(host))
                || (entry.provider == .grok && entry.permission.map { !AgentGrok.keyable($0, oneBurst: AgentQwen.oneBurst(host)) } == true)
                || (entry.provider == .goose && !gooseAnswers)
                || (entry.provider == .aider && !aiderAnswers)
                || (entry.provider == .kimi && !kimiAnswers)
                || (qwenKeys && entry.permission.map { !AgentQwen.keyable($0, oneBurst: AgentQwen.oneBurst(host)) } == true)
                || (codebuddyKeys && entry.permission.map { !AgentCodeBuddy.keyable($0, oneBurst: AgentQwen.oneBurst(host)) } == true)
                || codebuddyIDE || qoderIDE || commandcodeDialog || traeIDE || traecliDialog
                || (minimaxKeys && entry.permission.map { !AgentMiniMax.keyable($0, oneBurst: AgentQwen.oneBurst(host)) } == true)
                || (entry.provider == .cline && !clineAnswers))
        var session = ClaudeSession(
            id: id, pid: entry.pid, cwd: entry.cwd, project: project, name: project, branch: branch, model: entry.model,
            effort: entry.effort, host: host, phase: phase, phaseSince: since, turnStarted: entry.turnStarted,
            lastActive: [entry.heard, entry.turnEnded].compactMap { $0 }.max(), lookedAt: entry.acknowledged,
            waitingFor: inAgent ? CodexSessionState.answerInTerminal : (entry.asking ? CodexSessionState.answerInTerminal : nil),
            currentTool: phase == .runningTool || phase == .waitingPermission ? entry.openTool.map { var tool = $0; tool.handoff = nil; return tool } : nil,
            permission: inAgent ? nil : entry.permission.map { permission in
                var permission = permission
                permission.inputKey = permission.inputKey ?? entry.openTool?.inputKey
                return permission
            },
            timeline: timeline, subagents: [], tasks: tasks,
            // The same turn facts as Windows' hook_agents.rs, for the session sounds (#232).
            failedAt: settles ? nil : entry.failedAt, turnEndedAt: settles ? nil : entry.turnEnded,
            turnCompleted: phase == .finished,
            tokens: tokens, cost: cost,
            title: previews ? entry.title : nil, lastText: previews ? entry.lastText : nil,
            hooked: true, provider: entry.provider, limitStop: phase == .limited ? entry.limit : nil, autoMode: entry.noAsk)
        session.turnDone = entry.completed
        if previews { session.chat = entry.chat }
        session.via = entry.via
        if entry.provider == .cline, entry.client == AgentCline.extensionClient { session.editor = AgentCline.editorName(host) }
        if entry.provider == .kimi, entry.client == AgentKimi.vscodeClient { session.editor = AgentCline.editorName(host) }
        if entry.provider == .goose, entry.client == AgentGoose.editorClient { session.editor = AgentCline.editorName(host) }
        if codebuddyIDE { session.editor = AgentCodeBuddy.editorName(host) }
        if qoderIDE { session.editor = AgentQoder.editorName(host) }
        if entry.provider == .kilo { session.editor = AgentKilo.shownIn(entry.client, host: host) }
        if traeIDE { session.editor = AgentTrae.editorName(host) }
        session.served = kimiServed
        if entry.provider == .deepseek { session.page = AgentDeepSeek.page(client: entry.client) }
        if inAgent { session.waitingDiffs = entry.permission?.diffs ?? [] }
        // What the turn left behind, once it ended (#404).
        if !entry.turnOpen, !settles, entry.turnEnded != nil {
            let built = SessionHandoff.build(turn: entry.turnLedger, session: entry.sessionLedger, tasks: tasks,
                                             lastText: previews ? entry.lastText : nil, previews: previews, cwd: entry.cwd)
            session.handoff = built.turn
            session.sessionHandoff = built.session
        }
        return session
    }
}

private extension AgentHookSessions.Entry {
    /// A new turn leaves the last one's failure behind.
    mutating func clearFailure() {
        failedAt = nil
        rateLimited = false
        limit = nil
        planHasRoom = false
    }

    mutating func clearWait() {
        permission = nil
        answerable = false
        asking = false
    }

    /// An event of a turn the island did not see begin opens it.
    mutating func openTurn(at date: Date) {
        guard !turnOpen else { return }
        turnLedger.begin(at: date)
        turnOpen = true
        turnStarted = turnStarted.flatMap { started in turnEnded == nil ? started : nil } ?? date
        turnEnded = nil
        completed = false
        clearFailure()
    }

    mutating func append(_ role: ClaudeChatMessage.Role, _ text: String, at date: Date, id: inout Int) {
        id += 1
        chat.append(ClaudeChatMessage(id: id, role: role, text: text, at: date))
        if chat.count > AgentHookSessions.chatLength { chat.removeFirst(chat.count - AgentHookSessions.chatLength) }
    }
}

/// The agent process a hook came from: above the socket's peer, the `nc`
/// the hook runs, and the shells the agent started it in, the first process
/// that is none of these. It outlives the hook, so the island can tell when
/// the agent quits and find its terminal.
enum AgentHookProcess {
    /// TRAE's sandbox runs the IDE's hooks for the moment they take: its
    /// helper process above it is the agent's (#317).
    static let shells: Set<String> = ["nc", "sh", "bash", "zsh", "dash", "fish", "ksh", "tcsh", "csh", "env", "cat",
                                      "timeout", "script", "login", "trae-sandbox"]

    static func agent(fromHook peer: Int32, hint: Int32) -> Int32 {
        var pid = peer
        for _ in 0..<8 {
            guard pid > 1 else { break }
            guard let name = name(of: pid) else { break }
            if !shells.contains(name) { return pid }
            guard let parent = parent(of: pid) else { break }
            pid = parent
        }
        return hint
    }

    /// The agent in a chain of processes read while the hook still ran,
    /// from the hook up: the first one still running that is no shell.
    static func agent(inChain chain: [Int32], name: (Int32) -> String? = name(of:)) -> Int32? {
        chain.first { pid in
            guard pid > 1, let name = name(pid) else { return false }
            return !shells.contains(name)
        }
    }

    static func name(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    static func parent(of pid: Int32) -> Int32? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_ppid > 1 else { return nil }
        return Int32(info.pbi_ppid)
    }
}

/// The branch a folder's repository is on, read from its HEAD: for the
/// agents that do not say, and for every session on this Mac so a checkout
/// inside it shows on its row (#233). Cached a little, since every tick asks.
final class AgentGitBranch {
    /// What a checkout is on.
    enum Head: Equatable {
        case branch(String)
        /// HEAD names a commit, not a branch.
        case detached
        /// No repository found, or its HEAD couldn't be read.
        case unknown

        var branch: String? { if case .branch(let name) = self { return name } else { return nil } }
    }

    private var cache: [String: (head: Head, at: Date)] = [:]
    static let freshFor: TimeInterval = 3

    func head(of folder: String, now: Date = Date()) -> Head {
        guard !folder.isEmpty else { return .unknown }
        if let known = cache[folder], now.timeIntervalSince(known.at) < Self.freshFor { return known.head }
        let head = Self.head(folder)
        cache[folder] = (head, now)
        if cache.count > 64 { cache = cache.filter { now.timeIntervalSince($0.value.at) < Self.freshFor } }
        return head
    }

    func branch(of folder: String, now: Date = Date()) -> String? {
        head(of: folder, now: now).branch
    }

    static func read(_ folder: String) -> String? { head(folder).branch }

    /// A session's branch as its checkout has it now: a detached HEAD shows
    /// none, and a folder this Mac can't read keeps what the agent said.
    static func live(reported: String?, head: Head) -> String? {
        switch head {
        case .branch(let name): return name
        case .detached: return nil
        case .unknown: return reported
        }
    }

    static func head(_ folder: String) -> Head {
        guard !folder.isEmpty else { return .unknown }
        var url = URL(fileURLWithPath: folder, isDirectory: true)
        for _ in 0..<32 {
            let git = url.appending(path: ".git")
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: git.path, isDirectory: &isFolder) {
                var head = git.appending(path: "HEAD")
                if !isFolder.boolValue {
                    // A worktree's .git file names its own folder.
                    guard let text = try? String(contentsOf: git, encoding: .utf8),
                          let line = text.split(whereSeparator: \.isNewline).first, line.hasPrefix("gitdir:") else { return .unknown }
                    let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                    let gitdir = path.hasPrefix("/") ? URL(fileURLWithPath: path) : url.appending(path: path)
                    head = gitdir.appending(path: "HEAD")
                }
                guard let text = try? String(contentsOf: head, encoding: .utf8) else { return .unknown }
                let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.hasPrefix("ref: refs/heads/") {
                    let name = String(line.dropFirst("ref: refs/heads/".count))
                    return name.isEmpty ? .unknown : .branch(name)
                }
                // An odd ref still isn't a commit: say nothing new.
                return line.hasPrefix("ref:") ? .unknown : .detached
            }
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path { return .unknown }
            url = parent
        }
        return .unknown
    }
}
