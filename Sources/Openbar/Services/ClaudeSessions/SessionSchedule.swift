// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Start a session later, and queue a prompt for when a turn ends (#512).
/// Kept in step with `windows/src-tauri/src/sessions/scheduled.rs`: the same
/// rules, and the same file.
///
/// A scheduled start keeps everything New session would have started with
/// and goes through the same start path at its time. One whose time passed
/// while Openbar was closed or the Mac slept is never started by surprise:
/// it turns `missed`, and the island asks Start now or Skip.
///
/// A queued prompt waits for its session's turn to really end, past any
/// permission or question, and goes in through the normal reply path. Several
/// go one turn apart, in order. One whose session ended stays listed as
/// unsent, so its words are never lost.
///
/// Nothing here reads or writes a file: the service saves `encoded()` each
/// time `revision` moves, and reads it back at launch.
struct SessionSchedule {
    /// How long past its time a start still goes by itself. Later than this,
    /// the island was closed or the Mac asleep: it asks instead.
    static let grace: TimeInterval = 120
    /// How long a queued prompt waits for the turn it was sent into to show,
    /// before the next one may go anyway: an agent that names no turn start.
    static let turnShowsWithin: TimeInterval = 90
    /// How long a session with a prompt queued may be missing from the list
    /// before the prompt counts as unsent: one that ended says so at once.
    static let missingFor: TimeInterval = 30
    /// At most this many waiting, so a stuck loop can't fill the file.
    static let mostStarts = 50
    static let mostPrompts = 100
    /// Longest prompt kept, as the reply field allows.
    static let longestPrompt = 4000
    /// The file, in the sessions folder of the app's container.
    static let fileName = "scheduled-sessions.json"
    /// A start picked as "when my limit resets" goes this long after it, as
    /// Continue after the limit does: the limit has surely lifted.
    static let afterReset: TimeInterval = 60

    // MARK: Model

    /// What New session starts with: the arguments of `startSession`.
    struct StartRequest: Codable, Equatable {
        var folder: String
        var configHome: String?
        var prompt: String
        var background: Bool
        /// The agent's raw value: claude, codex, gemini…
        var agent: String?
        var model: String?
        var effort: String?
        /// In the folder even while another agent uses it (#686).
        var sameFolder: Bool
        var safeCommands: [String]
        /// Asked for from the phone, so nobody is there to answer for its setup.
        var fromPhone: Bool

        init(folder: String, configHome: String? = nil, prompt: String, background: Bool, agent: String? = nil,
             model: String? = nil, effort: String? = nil, sameFolder: Bool = false,
             safeCommands: [String] = [], fromPhone: Bool = false) {
            self.folder = folder
            self.configHome = configHome
            self.prompt = prompt
            self.background = background
            self.agent = agent
            self.model = model
            self.effort = effort
            self.sameFolder = sameFolder
            self.safeCommands = safeCommands
            self.fromPhone = fromPhone
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? ""
            configHome = try c.decodeIfPresent(String.self, forKey: .configHome)
            prompt = try c.decodeIfPresent(String.self, forKey: .prompt) ?? ""
            background = try c.decodeIfPresent(Bool.self, forKey: .background) ?? false
            agent = try c.decodeIfPresent(String.self, forKey: .agent)
            model = try c.decodeIfPresent(String.self, forKey: .model)
            effort = try c.decodeIfPresent(String.self, forKey: .effort)
            sameFolder = try c.decodeIfPresent(Bool.self, forKey: .sameFolder) ?? false
            safeCommands = try c.decodeIfPresent([String].self, forKey: .safeCommands) ?? []
            fromPhone = try c.decodeIfPresent(Bool.self, forKey: .fromPhone) ?? false
        }

        var provider: ClaudeSessionProvider { agent.flatMap(ClaudeSessionProvider.init(rawValue:)) ?? .claude }
    }

    enum StartState: String, Codable, Equatable {
        /// Waiting for its time.
        case waiting
        /// Its time passed while Openbar was closed or the Mac slept.
        case missed
        /// Going through the start path now.
        case starting
        /// The start path said no; `reason` says why, in its words.
        case failed
        /// Its worktree is being made ready by the setup command (#639).
        case settingUp
        /// The setup didn't finish: `reason` is `SetupProblem`'s, or none for
        /// a command that ended with an error.
        case setupFailed

        /// On its way: not to be edited or started again until it answers.
        var underWay: Bool { self == .starting || self == .settingUp }
        /// The setup of its worktree is on its row.
        var inSetup: Bool { self == .settingUp || self == .setupFailed }
        /// It waits for the person to decide.
        var asks: Bool { self == .missed || self == .failed || self == .setupFailed }
    }

    /// Why a setup didn't finish, other than the command's own error.
    enum SetupProblem: String {
        /// A file couldn't be copied.
        case copy
        /// The command couldn't be started.
        case notRun
        /// Openbar quit while it ran.
        case interrupted
    }

    /// A worktree made for a session that hasn't started in it yet (#639).
    struct Setup: Codable, Equatable {
        /// The worktree's folder and name, and the folder in it to start in.
        var worktree = ""
        var name = ""
        var folder = ""
        /// The commit it was made from.
        var base = ""
        /// The one `claude --worktree <name>` opens.
        var claude = false
        var command = ""
        /// The pictures New session was given, sent once it starts (#659).
        var images: [String] = []
        /// The first files copied into it, how many in all, and those that
        /// couldn't be.
        var copied: [String] = []
        var copiedCount = 0
        var missed: [String] = []
        /// When the command started, and the last of what it printed.
        var began: TimeInterval = 0
        var output = ""
        var code: Int?
    }

    /// A session to start later.
    struct ScheduledStart: Codable, Equatable, Identifiable {
        let id: String
        /// When, in seconds since 1970.
        var at: TimeInterval
        /// Picked as "when my limit resets".
        var limitReset: Bool
        var request: StartRequest
        /// The folder's name, as the list shows it.
        let project: String
        let created: TimeInterval
        var state: StartState
        var reason: String?
        /// The worktree it starts in, once made.
        var setup: Setup?

        var date: Date { Date(timeIntervalSince1970: at) }

        init(id: String, at: TimeInterval, limitReset: Bool, request: StartRequest, project: String,
             created: TimeInterval, state: StartState = .waiting, reason: String? = nil, setup: Setup? = nil) {
            self.id = id
            self.at = at
            self.limitReset = limitReset
            self.request = request
            self.project = project
            self.created = created
            self.state = state
            self.reason = reason
            self.setup = setup
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            at = try c.decode(TimeInterval.self, forKey: .at)
            limitReset = try c.decodeIfPresent(Bool.self, forKey: .limitReset) ?? false
            request = try c.decode(StartRequest.self, forKey: .request)
            project = try c.decodeIfPresent(String.self, forKey: .project) ?? ""
            created = try c.decodeIfPresent(TimeInterval.self, forKey: .created) ?? at
            state = try c.decodeIfPresent(StartState.self, forKey: .state) ?? .waiting
            reason = try c.decodeIfPresent(String.self, forKey: .reason)
            setup = try c.decodeIfPresent(Setup.self, forKey: .setup)
        }
    }

    enum PromptState: String, Codable, Equatable {
        /// Waiting for the turn to end.
        case waiting
        /// Being typed into the session.
        case sending
        /// Its session ended, or the reply could not reach it.
        case unsent
    }

    /// A prompt queued for a running session.
    struct QueuedPrompt: Codable, Equatable, Identifiable {
        let id: String
        let session: String
        var text: String
        let created: TimeInterval
        /// The session's agent, project and name as last seen, for when it is gone.
        var provider: String
        var project: String
        var name: String
        var state: PromptState
        var reason: String?

        init(id: String, session: String, text: String, created: TimeInterval, provider: String, project: String,
             name: String, state: PromptState = .waiting, reason: String? = nil) {
            self.id = id
            self.session = session
            self.text = text
            self.created = created
            self.provider = provider
            self.project = project
            self.name = name
            self.state = state
            self.reason = reason
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            session = try c.decode(String.self, forKey: .session)
            text = try c.decode(String.self, forKey: .text)
            created = try c.decodeIfPresent(TimeInterval.self, forKey: .created) ?? 0
            provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? ""
            project = try c.decodeIfPresent(String.self, forKey: .project) ?? ""
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            state = try c.decodeIfPresent(PromptState.self, forKey: .state) ?? .waiting
            reason = try c.decodeIfPresent(String.self, forKey: .reason)
        }
    }

    /// A queued prompt to send now.
    struct Send: Equatable {
        let id: String
        let session: String
        let text: String
    }

    /// What a step hands back to do now, off the queue.
    struct Due: Equatable {
        /// Scheduled starts to start, by id.
        var starts: [String] = []
        var prompts: [Send] = []

        var isEmpty: Bool { starts.isEmpty && prompts.isEmpty }
    }

    private struct Saved: Codable {
        var starts: [ScheduledStart] = []
        var prompts: [QueuedPrompt] = []

        init(starts: [ScheduledStart], prompts: [QueuedPrompt]) {
            self.starts = starts
            self.prompts = prompts
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            starts = try c.decodeIfPresent([ScheduledStart].self, forKey: .starts) ?? []
            prompts = try c.decodeIfPresent([QueuedPrompt].self, forKey: .prompts) ?? []
        }
    }

    /// When a queued prompt went, and the turn start its session named then.
    private struct Sent: Equatable {
        let at: TimeInterval
        let turnBefore: TimeInterval?
    }

    private(set) var starts: [ScheduledStart] = []
    private(set) var prompts: [QueuedPrompt] = []
    /// Moves on every change to the lists: the service saves and shows them.
    private(set) var revision = 0
    /// When each session was last sent a queued prompt, so the next one
    /// waits for the turn that one began to end.
    private var lastSent: [String: Sent] = [:]
    /// When each session with a prompt queued was last listed, and when the
    /// first step ran: a session missing from the list for a moment, as
    /// while Openbar starts and finds them again, isn't ended yet.
    private var seen: [String: TimeInterval] = [:]
    /// When each prompt now sending was handed out, and the turn before it.
    private var dispatched: [String: Sent] = [:]
    private var firstStep: TimeInterval?
    private var counter = 0

    init() {}

    /// Reads what was saved; a start that was going when Openbar quit may
    /// have started, so it asks rather than starting it twice.
    init(data: Data?) {
        guard let data, let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        starts = saved.starts.map { start in
            var start = start
            if start.state == .starting { start.state = .missed }
            // Its command ended with Openbar.
            if start.state == .settingUp {
                start.state = .setupFailed
                start.reason = SetupProblem.interrupted.rawValue
            }
            return start
        }
        prompts = saved.prompts.map { prompt in
            var prompt = prompt
            if prompt.state == .sending {
                prompt.state = .unsent
                prompt.reason = "unknown"
            }
            return prompt
        }
    }

    /// The lists as the file holds them.
    func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(Saved(starts: starts, prompts: prompts))
    }

    func start(_ id: String) -> ScheduledStart? { starts.first { $0.id == id } }

    // MARK: Sessions

    /// The turn is over and nothing waits on the person, whether or not
    /// Openbar can type into the session. A command it left running in the
    /// background is not its turn.
    static func atRest(_ session: ClaudeSession) -> Bool {
        [.finished, .idle, .background].contains(session.phase) && session.permission == nil
            && session.laterAsks.isEmpty && session.waitingFor == nil && session.ended == nil
    }

    /// The session's turn has really ended and it takes a reply.
    static func turnEnded(_ session: ClaudeSession, takesReplies: (ClaudeSession) -> Bool) -> Bool {
        atRest(session) && takesReplies(session)
    }

    /// The folder's last part, as New session lists it.
    static func project(of folder: String) -> String {
        var trimmed = Substring(folder)
        while let last = trimmed.last, last == "/" || last == "\\" { trimmed = trimmed.dropLast() }
        let name = trimmed.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        return name.isEmpty ? folder : name
    }

    static func clipped(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longestPrompt))
    }

    private mutating func nextID(_ now: TimeInterval) -> String {
        counter += 1
        return String(UInt64(max(0, now * 1000)), radix: 16) + "-" + String(counter, radix: 16)
    }

    private mutating func changed() { revision &+= 1 }

    // MARK: Starts

    /// Adds a start; nil when the list is full.
    mutating func add(_ request: StartRequest, at: TimeInterval, limitReset: Bool, now: TimeInterval) -> String? {
        guard starts.filter({ $0.state == .waiting }).count < Self.mostStarts else { return nil }
        var request = request
        request.prompt = Self.clipped(request.prompt)
        let id = nextID(now)
        starts.append(ScheduledStart(id: id, at: at, limitReset: limitReset, request: request,
                                     project: Self.project(of: request.folder), created: now))
        changed()
        return id
    }

    /// Edit: a new time and first prompt. A missed or failed one waits again.
    @discardableResult
    mutating func update(_ id: String, at: TimeInterval, limitReset: Bool, prompt: String) -> Bool {
        guard let index = starts.firstIndex(where: { $0.id == id && !$0.state.underWay && $0.setup == nil }) else { return false }
        starts[index].at = at
        starts[index].limitReset = limitReset
        starts[index].request.prompt = Self.clipped(prompt)
        starts[index].state = .waiting
        starts[index].reason = nil
        changed()
        return true
    }

    /// Cancel, or Skip on a missed one.
    @discardableResult
    mutating func cancel(_ id: String) -> Bool {
        let before = starts.count
        starts.removeAll { $0.id == id && $0.state != .starting }
        guard starts.count != before else { return false }
        changed()
        return true
    }

    /// Start now, or Start anyway after a setup that failed: takes it out of
    /// the wait and hands back what to start.
    mutating func takeNow(_ id: String) -> StartRequest? {
        guard let index = starts.firstIndex(where: { $0.id == id && !$0.state.underWay }) else { return nil }
        starts[index].state = .starting
        starts[index].reason = nil
        changed()
        return starts[index].request
    }

    /// The start path answered: gone from the list once started, else kept with why.
    mutating func started(_ id: String, failure: String?) {
        if let failure {
            guard let index = starts.firstIndex(where: { $0.id == id }) else { return }
            starts[index].state = .failed
            starts[index].reason = failure
        } else {
            starts.removeAll { $0.id == id }
        }
        changed()
    }

    // MARK: Setup (#639)

    /// A start whose worktree is made and whose setup begins, or, with a
    /// problem, didn't: the scheduled one `id` names, else a new row.
    mutating func setUp(_ id: String?, _ request: StartRequest, _ setup: Setup, problem: SetupProblem? = nil,
                        now: TimeInterval) -> String {
        let state: StartState = problem == nil ? .settingUp : .setupFailed
        defer { changed() }
        if let id, let index = starts.firstIndex(where: { $0.id == id }) {
            starts[index].state = state
            starts[index].reason = problem?.rawValue
            starts[index].setup = setup
            return id
        }
        var request = request
        request.prompt = Self.clipped(request.prompt)
        let id = nextID(now)
        starts.append(ScheduledStart(id: id, at: now, limitReset: false, request: request, project: Self.project(of: request.folder),
                                     created: now, state: state, reason: problem?.rawValue, setup: setup))
        return id
    }

    /// What the setup command printed so far. No change to save: it comes often.
    mutating func setupSaid(_ id: String, _ output: String) {
        guard let index = starts.firstIndex(where: { $0.id == id && $0.state == .settingUp }) else { return }
        starts[index].setup?.output = output
    }

    /// The setup command ended: with code 0 and no problem the start is on
    /// its way. False for one no longer listed.
    mutating func setupEnded(_ id: String, code: Int?, problem: SetupProblem? = nil) -> Bool {
        guard let index = starts.firstIndex(where: { $0.id == id && $0.state == .settingUp }) else { return false }
        starts[index].setup?.code = code
        starts[index].state = code == 0 && problem == nil ? .starting : .setupFailed
        starts[index].reason = problem?.rawValue
        changed()
        return true
    }

    /// Try again: the setup of a start whose setup failed runs once more.
    mutating func setUpAgain(_ id: String, now: TimeInterval) -> ScheduledStart? {
        guard let index = starts.firstIndex(where: { $0.id == id && $0.state == .setupFailed && $0.setup != nil }) else { return nil }
        starts[index].setup?.output = ""
        starts[index].setup?.code = nil
        starts[index].setup?.began = now
        starts[index].state = .settingUp
        starts[index].reason = nil
        changed()
        return starts[index]
    }

    // MARK: Prompts

    /// Queues a prompt for a session; nil for an empty one or a full queue.
    mutating func queue(_ session: ClaudeSession, text: String, now: TimeInterval) -> String? {
        let text = Self.clipped(text)
        guard !text.isEmpty, prompts.count < Self.mostPrompts else { return nil }
        let id = nextID(now)
        prompts.append(QueuedPrompt(id: id, session: session.id, text: text, created: now,
                                    provider: session.provider.rawValue, project: session.project, name: session.name))
        changed()
        return id
    }

    /// Edit, while it isn't on its way.
    @discardableResult
    mutating func edit(_ id: String, text: String) -> Bool {
        let text = Self.clipped(text)
        guard !text.isEmpty, let index = prompts.firstIndex(where: { $0.id == id && $0.state != .sending }) else {
            return false
        }
        prompts[index].text = text
        changed()
        return true
    }

    /// Remove, waiting or unsent.
    @discardableResult
    mutating func remove(_ id: String) -> Bool {
        let before = prompts.count
        prompts.removeAll { $0.id == id && $0.state != .sending }
        guard prompts.count != before else { return false }
        changed()
        return true
    }

    /// The reply path answered. A session busy with a question again keeps
    /// it waiting; any other refusal leaves it unsent, never dropped.
    mutating func sent(_ id: String, refusal: String?, now: TimeInterval) {
        guard let index = prompts.firstIndex(where: { $0.id == id }) else { return }
        let went = dispatched.removeValue(forKey: id)
        switch refusal {
        case nil:
            let prompt = prompts.remove(at: index)
            lastSent[prompt.session] = went ?? Sent(at: now, turnBefore: nil)
        case "waiting":
            prompts[index].state = .waiting
        default:
            prompts[index].state = .unsent
            prompts[index].reason = refusal
        }
        changed()
    }

    // MARK: Step

    /// Moves everything along at `now` and hands back what is due. Called
    /// each time the service publishes; nothing here starts or sends.
    mutating func step(_ sessions: [ClaudeSession], now: TimeInterval,
                       takesReplies: (ClaudeSession) -> Bool = SessionLimitResume.takesReplies) -> Due {
        var due = Due()
        var moved = false
        for index in starts.indices where starts[index].state == .waiting && now >= starts[index].at {
            if now - starts[index].at > Self.grace {
                starts[index].state = .missed
            } else {
                starts[index].state = .starting
                due.starts.append(starts[index].id)
            }
            moved = true
        }

        if firstStep == nil { firstStep = now }
        let launched = firstStep ?? now
        let queuedFor = Set(prompts.map(\.session))
        for session in sessions where queuedFor.contains(session.id) {
            // At rest where nothing can be typed in counts as missing: its
            // host may still be found, but a prompt can't wait on it forever.
            if takesReplies(session) || !Self.atRest(session) { seen[session.id] = now }
        }
        // A session with a prompt on its way is taken until the reply returns.
        var taken = Set(prompts.filter { $0.state == .sending }.map(\.session))
        for index in prompts.indices where prompts[index].state == .waiting {
            let id = prompts[index].session
            let listed = sessions.first { $0.id == id }
            let last = seen[id] ?? launched
            guard let session = listed, session.ended == nil else {
                // Ended, or gone from the list for a while: kept, unsent.
                if listed == nil, now - last <= Self.missingFor { continue }
                prompts[index].state = .unsent
                prompts[index].reason = "ended"
                moved = true
                continue
            }
            let reachable = takesReplies(session)
            if Self.atRest(session), !reachable {
                if now - last > Self.missingFor {
                    prompts[index].state = .unsent
                    prompts[index].reason = "unreachable"
                    moved = true
                }
                continue
            }
            if prompts[index].project != session.project || prompts[index].name != session.name {
                prompts[index].project = session.project
                prompts[index].name = session.name
                moved = true
            }
            // One per session per turn, the oldest first.
            guard !taken.contains(id), Self.atRest(session), reachable else {
                taken.insert(id)
                continue
            }
            taken.insert(id)
            // After a queued prompt went, the next waits for the turn it
            // began: one began once the session names a start other than the
            // one it had when the prompt went. An agent starts it within moments.
            let started = session.turnStarted?.timeIntervalSince1970
            if let previous = lastSent[id] {
                let began = started != nil && started != previous.turnBefore && (started ?? 0) >= previous.at - 1
                if !began, now - previous.at < Self.turnShowsWithin { continue }
            }
            prompts[index].state = .sending
            dispatched[prompts[index].id] = Sent(at: now, turnBefore: started)
            due.prompts.append(Send(id: prompts[index].id, session: id, text: prompts[index].text))
            moved = true
        }
        let listed = Set(sessions.map(\.id))
        lastSent = lastSent.filter { listed.contains($0.key) }
        let stillQueued = Set(prompts.map(\.session))
        seen = seen.filter { stillQueued.contains($0.key) }
        if moved { changed() }
        return due
    }

    // MARK: Showing

    /// Missed and failed first, as they ask something; then by time.
    static func ordered(_ starts: [ScheduledStart]) -> [ScheduledStart] {
        starts.sorted { a, b in
            if a.state.asks != b.state.asks { return a.state.asks }
            return a.at < b.at
        }
    }

    /// File names on one line: as many as `most`, then how many more (#639).
    static func namesLine(_ names: [String], total: Int, most: Int = 3) -> String {
        let shown = names.prefix(most).joined(separator: ", ")
        let more = total - min(names.count, most)
        return more > 0 ? "\(shown) +\(more)" : shown
    }

    /// How many the closed island's clock counts: all but the one starting.
    static func count(_ starts: [ScheduledStart]) -> Int {
        starts.filter { $0.state != .starting }.count
    }

    /// The queued prompts of one session, in the order they go.
    static func queued(_ prompts: [QueuedPrompt], for session: String) -> [QueuedPrompt] {
        prompts.filter { $0.session == session && $0.state != .unsent }
    }

    /// Prompts kept after their session ended or couldn't be reached.
    static func unsent(_ prompts: [QueuedPrompt]) -> [QueuedPrompt] {
        prompts.filter { $0.state == .unsent }
    }

    /// The prompt's first line, for a row.
    static func line(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
    }

    /// Send when done shows while the agent works and words are typed, with
    /// no pictures: a queued prompt carries words only.
    static func offersSendWhenDone(_ session: ClaudeSession, hasText: Bool, hasImages: Bool) -> Bool {
        session.phase.isWorking && session.ended == nil && hasText && !hasImages
    }

    // MARK: Picking a time

    enum Day: String, CaseIterable { case today, tomorrow }

    /// The time on `day` at `hour`:`minute`, in the Mac's time zone.
    static func date(day: Day, hour: Int, minute: Int, now: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        let start = calendar.startOfDay(for: now)
        let base = day == .today ? start : (calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400))
        return calendar.date(bySettingHour: min(max(hour, 0), 23), minute: min(max(minute, 0), 59), second: 0, of: base)
            ?? base
    }

    /// What the picker first offers: the next full hour, or tomorrow at
    /// midnight after 23:00.
    static func firstPick(now: Date, calendar: Calendar = .autoupdatingCurrent) -> (day: Day, hour: Int, minute: Int) {
        let hour = calendar.component(.hour, from: now)
        return hour >= 23 ? (.tomorrow, 0, 0) : (.today, hour + 1, 0)
    }

    /// The day, hour and minute of a saved time, for Edit.
    static func pick(of date: Date, now: Date, calendar: Calendar = .autoupdatingCurrent) -> (day: Day, hour: Int, minute: Int) {
        let day: Day = calendar.isDate(date, inSameDayAs: now) ? .today : .tomorrow
        return (day, calendar.component(.hour, from: date), calendar.component(.minute, from: date))
    }

    /// A clock field stepped past its end comes round, as a clock does.
    static func wrap(_ value: Int, size: Int) -> Int { ((value % size) + size) % size }

    /// When the limit of the agent's account lifts: the latest reset among
    /// its spent windows, since the work waits for all of them; with none
    /// spent, the session window's next reset, or the plan's for an agent
    /// without one (`anyWindow`: Grok's week or month). Never a limit in
    /// money: the work waits for the plan (#602). Nil for agents with no
    /// limits, or before a reading. Read from the limits the island already
    /// keeps; nothing is asked of the agent.
    static func accountReset(_ windows: [AgentLimitWindow], now: Date, anyWindow: Bool = false) -> Date? {
        let windows = windows.filter { $0.spend == nil }
        let spent = windows.filter { $0.usedPercent >= NotchSessionLimitsSupport.spentPercent }
            .compactMap { AgentLimitSupport.displayedReset($0, now: now) }.filter { $0 > now }
        if let latest = spent.max() { return latest }
        return windows.filter { $0.kind == .session || anyWindow }
            .compactMap { AgentLimitSupport.displayedReset($0, now: now) }.filter { $0 > now }.min()
    }
}
