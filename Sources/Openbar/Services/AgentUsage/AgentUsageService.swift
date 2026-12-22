// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation
import Network

/// Reads Claude Code, Codex and GitHub Copilot usage from local session logs, and
/// OpenCode usage from its database, while the AI section is on, along with
/// the plan limits the Claude app saves. The files are read where they are,
/// incrementally, and nothing is copied or sent: only counters are kept, in
/// memory and in the app's private folder so the next launch reads only what
/// the agents wrote meanwhile. OpenCode's stay in memory only, and its
/// database is read again at each launch. Claude Code checks account-wide
/// limits through its own CLI, including use on other machines, and Grok CLI
/// its plan's. An xAI API team is asked about only with a management key the
/// person added. The public price list is fetched only when the person keeps
/// prices up to date.
///
/// Reading happens on a private queue; the main thread and that queue hand
/// work to each other asynchronously, except that a stop waits for progress
/// to be saved. The queue never waits for the main thread.
final class AgentUsageService: ObservableObject {
    static let shared = AgentUsageService()

    @Published private(set) var snapshot = AgentUsageSnapshot()
    /// When the Claude app last saved the plan's limits; nil when it never has.
    @Published private(set) var claudeAppChecked: Date?
    @Published private(set) var claudeAccountChecking = false
    @Published private(set) var claudeAccountFailure: AgentClaudeServer.Failure?
    /// The Claude account `snapshot`'s Claude limits belong to, by account id
    /// (`ClaudeAccounts.canonical`).
    @Published private(set) var claudeAccountID: String?
    /// The limits of every other Claude account in use while sessions of more
    /// than one run, by account id (issue #216). Empty with one account.
    @Published private(set) var claudeAccounts: [String: ClaudeAccountLimits] = [:]
    /// Grok's plan and the xAI API team (#602).
    @Published private(set) var grokStatus = AgentGrokStatus()
    /// The day of the price list in use.
    @Published private(set) var pricesUpdated: Date?
    let events = PassthroughSubject<AgentUsageEvent, Never>()

    /// The history the island can show: thirteen weeks for the activity map.
    static let horizon = TimeInterval(AgentUsageSnapshot.dayCount) * 86_400
    private static let tick: TimeInterval = 30
    /// File events report a written file only once it closes, and some
    /// agents keep their log open for the whole session: logs written in the
    /// last half hour, or holding a turn, are checked this often instead.
    private static let poll: TimeInterval = 2
    private static let pollWindow: TimeInterval = 30 * 60
    /// Coalesce a live log's bursts into one history and display update.
    private static let publishDelay: TimeInterval = 1
    /// How often progress is saved while agents write, besides on quit and
    /// pause; a launch after a crash reads again only what came after.
    private static let saveInterval: TimeInterval = 5 * 60

    private let queue = DispatchQueue(label: "com.openbar.agent-usage", qos: .utility, autoreleaseFrequency: .workItem)
    private let home = FileManager.default.homeDirectoryForCurrentUser

    /// Lets a stop end a first read that is still going on the queue.
    private final class Cancellation {
        private let lock = NSLock()
        private var cancelled = false
        var isCancelled: Bool { lock.withLock { cancelled } }
        func cancel() { lock.withLock { cancelled = true } }
    }

    // Main thread.
    private var running = false
    /// Reading waits while the island is away; what was read stays.
    private var paused = false
    private var session = 0
    private var cancellation = Cancellation()
    private var timer: Timer?
    private var providers: [AgentProvider] = []
    private var pricesInFlight = false
    private var pricesAttempted = Date.distantPast
    private var pricesFailed = false
    /// When the list on disk was downloaded; nil until the queue has looked.
    private var pricesSaved: Date?
    private let claudeAccountQueue = DispatchQueue(label: "com.openbar.claude-limits", qos: .utility)
    private var claudeAccountRequest: AgentClaudeServer.Request?
    private var claudeAccountAttempted = Date.distantPast
    /// The other accounts' check under way, one at a time.
    private var otherClaudeRequest: (id: String, request: AgentClaudeServer.Request)?
    /// Checks in a row that Claude Code did not answer, counted again from
    /// zero once the Mac is back online.
    private var claudeAccountUnreachable = 0
    private let grokQueue = DispatchQueue(label: "com.openbar.grok-limits", qos: .utility)
    /// Grok's plan-limit check: the one under way, by number, so an answer
    /// to one given up on is set aside.
    private var grokRequest = 0
    private var grokChecking = false
    private var grokAttempted = Date.distantPast
    private var grokFailure: AgentGrokServer.Failure?
    private var grokUnreachable = 0
    private var grokReading: AgentGrokServer.Reading?
    /// The plan was told, or that there is none, since the start: until then
    /// the limits saved of it stay.
    private var grokAnswered = false
    /// When the last check that is done began.
    private var grokAsked: Date?
    /// Asked for again while a check was under way, which may have looked too early.
    private var grokAgain = false
    /// The models Grok CLI listed at its last check, and when, kept for New session.
    private var grokModels: (at: Date, state: [String: Any])?
    /// The xAI API team whose management key was added (`AgentXAITeam`, #602).
    private let teamQueue = DispatchQueue(label: "com.openbar.xai-team", qos: .utility)
    private var teamKey: String?
    /// Counts the keys, so a check made with one that was since replaced or
    /// removed is set aside.
    private var teamTurn = 0
    private var teamChecking = false
    /// Check now was pressed while the key was still being read quietly.
    private var teamAgain = false
    private var teamAttempted = Date.distantPast
    private var teamFailure: AgentXAITeam.Failure?
    private var teamUnreachable = 0
    private var teamReading: AgentXAITeam.Reading?
    /// As `grokAnswered`, of the team.
    private var teamAnswered = false
    private var grokTurns = AgentGrokTurns()
    /// Whether the Mac has a network, as the reading queue last heard.
    private var online = true
    /// The AI page is on the island, which asks Claude Code more often.
    private var pageVisible = false
    /// Reading only for the Sessions section's plan limits, with the AI
    /// section off: only limits are handed over, and only their alerts.
    private(set) var limitsOnly = false

    // Confined to `queue`.
    private var readerSession = -1
    private var readerCancellation: Cancellation?
    private var enabled: Set<AgentProvider> = []
    private var publishesLimitsOnly = false
    private var store = AgentUsageStore()
    private var cursors: [String: AgentLogCursor] = [:]
    private var watcher: AgentLogWatcher?
    private var watchedRoots: [AgentLogRoot] = []
    private var poller: DispatchSourceTimer?
    private var polling = false
    private var network: NWPathMonitor?
    /// When the Mac lost its network, and the uptime then, which leaves out
    /// sleep; nil while it has one.
    private var offlineSince: (date: Date, uptime: TimeInterval)?
    private var publishScheduled = false
    /// The last snapshot handed over, to tell when time alone changes it.
    private var published = AgentUsageSnapshot()
    private var claudePlan: AgentPlan?
    /// The organization Claude Code signs in to, when its profile says.
    private var claudeOrganization: String?
    private var claudeProfileModified: Date?
    /// The Claude Code config folder whose account the limits are read for;
    /// nil for `~/.claude`. Written on `queue`, read by the account check.
    private var claudeConfig: URL? {
        get { claudeConfigLock.withLock { claudeConfigValue } }
        set { claudeConfigLock.withLock { claudeConfigValue = newValue } }
    }
    private var claudeConfigValue: URL?
    private let claudeConfigLock = NSLock()
    private var claudeAppModified: Date?
    private var claudeAppSamples: [AgentClaudeAppUsage.Sample] = []
    private var claudeAccountLimits: AgentLimits?
    /// What Grok's plan and its API team last answered, and its turns at work.
    private var grokPlanReading: AgentGrokServer.Reading?
    private var grokTeamReading: AgentXAITeam.Reading?
    private var grokLive: [AgentLiveSession] = []
    /// Grok's plan, for Sessions' own queue to tell why a turn failed.
    private let grokPlanLock = NSLock()
    private var grokPlan: (asks: Bool, askedAt: Date?, reading: AgentGrokServer.Reading?) = (false, nil, nil)
    private var shippedPrices: AgentPriceList?
    private var previousLimits: [AgentProvider: AgentLimits] = [:]
    /// Warned windows, each waiting for its renewal.
    private var warned: [String: (provider: AgentProvider, window: AgentLimitWindow)] = [:]
    private var budgetDay: Date?
    private var lastRootCheck = Date.distantPast
    /// Tells whether reading moved on since progress was last saved.
    /// Nil until this reading saved or resumed progress: the first save
    /// always replaces what is on disk, which may hold agents now off.
    private var savedMark: Int?
    private var lastSave = Date.distantPast

    private init() {}

    func syncWithPreferences() {
        CodexProfileLimitsService.shared.synchronize()
        // With the AI section off, Sessions may still show the plan limits:
        // then only the agents it follows are read, and only limits leave.
        let full = NotchAgentSupport.isEnabled()
        guard full || NotchSessionLimitsSupport.isEnabled() else { stop(); return }
        let wanted = full ? NotchAgentSupport.providers() : NotchSessionLimitsSupport.readProviders()
        // Sessions alone reads none of Grok's sessions (`readRoots`), so going
        // to or from it with Grok on takes a fresh reading too.
        let flipped = limitsOnly != !full
        if flipped {
            limitsOnly = !full
            let only = limitsOnly
            queue.async { [self] in
                publishesLimitsOnly = only
                schedulePublish()
            }
        }
        // An agent turned off is no longer read at all, and one turned on is
        // read from its start: both take a fresh reading, which would not
        // resume progress saved for the old set, so it goes at once. Codex
        // accounts keep their checks: they read no log.
        if running, wanted != providers || (flipped && wanted.contains(.grok)) {
            stop(keepingProgress: false, pausingAccounts: false)
        }
        if !running {
            running = true
            session += 1
            cancellation = Cancellation()
            providers = wanted
            start(session: session, providers: Set(wanted), cancellation: cancellation)
        } else if paused {
            resume()
        }
        followTurns(ClaudeSessionService.shared.sessions)
        syncPrices()
        refreshClaudeLimits()
        refreshGrokLimits()
        refreshGrokTeam()
    }

    /// Stops reading while the island is away, as with the display asleep or
    /// the Mac locked, and keeps what was read: reading every log again on the
    /// way back costs far more than the pause saves.
    func pause() {
        CodexProfileLimitsService.shared.pause()
        // A page torn down with the island never reports leaving, so the
        // minute cadence would outlive it.
        pageVisible = false
        guard running, !paused else { return }
        paused = true
        cancelClaudeLimits()
        cancelGrokLimits()
        cancelGrokTeam()
        timer?.invalidate()
        timer = nil
        queue.async { [self] in
            poller?.cancel()
            poller = nil
            watcher?.stop()
            saveProgress()
        }
    }

    /// Reads what the agents wrote meanwhile, from where each log stopped.
    private func resume() {
        paused = false
        startTimer()
        queue.async { [self] in
            guard readerSession >= 0 else { return }
            watch(readRoots(enabled))
            filesChanged([], rescan: true)
            startPolling()
            // Time went by meanwhile: a window or the day may have moved on.
            schedulePublish()
        }
    }

    func stop(keepingProgress keeps: Bool = true, pausingAccounts: Bool = true) {
        if pausingAccounts { CodexProfileLimitsService.shared.pause() }
        pageVisible = false
        // A first read still going stops at its next chunk, so the wait
        // below is short.
        if running { cancellation.cancel() }
        settleArchive(keeping: keeps && NotchSessionLimitsSupport.usageWanted())
        guard running else { return }
        running = false
        cancelClaudeLimits()
        cancelGrokLimits()
        grokAttempted = .distantPast
        grokFailure = nil
        grokUnreachable = 0
        grokReading = nil
        grokAnswered = false
        grokAsked = nil
        grokAgain = false
        resetGrokTeam()
        grokTurns = AgentGrokTurns()
        syncGrokStatus()
        claudeAccountAttempted = .distantPast
        claudeAccountFailure = nil
        claudeAccountUnreachable = 0
        claudeAccounts = [:]
        claudeAccountID = nil
        online = true
        paused = false
        session += 1
        timer?.invalidate()
        timer = nil
        providers = []
        pricesInFlight = false
        pricesSaved = nil
        snapshot = AgentUsageSnapshot()
        claudeAppChecked = nil
        queue.async { [self] in
            readerSession = -1
            readerCancellation = nil
            poller?.cancel()
            poller = nil
            watcher?.stop()
            watcher = nil
            watchedRoots = []
            network?.cancel()
            network = nil
            offlineSince = nil
            store = AgentUsageStore()
            cursors.removeAll()
            published = AgentUsageSnapshot()
            previousLimits.removeAll()
            warned.removeAll()
            budgetDay = nil
            claudePlan = nil
            claudeOrganization = nil
            claudeProfileModified = nil
            claudeAppModified = nil
            claudeAppSamples = []
            claudeAccountLimits = nil
            grokPlanReading = nil
            grokTeamReading = nil
            grokLive = []
            savedMark = nil
            lastSave = .distantPast
        }
    }

    /// Limits an agent read from the account on request, newer than its
    /// logs until it writes again: after a banked reset, right away.
    func noteLimits(_ reading: AgentLimits) {
        guard running else { return }
        queue.async { [self] in
            guard readerSession >= 0, enabled.contains(reading.provider) else { return }
            store.updateLimits(reading)
            checkLimits()
            schedulePublish()
        }
    }

    /// Reads local fallbacks immediately and asks Claude for fresh account
    /// limits. A Settings preview reads too, without counting as the page.
    func pageDidAppear(preview: Bool = false) {
        if !preview { pageVisible = true }
        guard running else { return }
        refreshClaudeLimits(pageShows: true)
        refreshGrokLimits(pageShows: true)
        refreshGrokTeam(pageShows: true)
        queue.async { [self] in
            guard readerSession >= 0 else { return }
            readClaudePlan()
            readClaudeApp(now: Date())
            checkLimits()
            publish()
        }
    }

    func pageDidDisappear() {
        pageVisible = false
    }

    // MARK: Reading

    private func startTimer() {
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in self?.tickTimer() }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func start(session: Int, providers: Set<AgentProvider>, cancellation: Cancellation) {
        startTimer()
        queue.async { [self] in
            readerSession = session
            readerCancellation = cancellation
            enabled = providers
            store = AgentUsageStore()
            cursors.removeAll()
            // Prices first, so the first read is already priced.
            loadPrices()
            // Keep the loading state until all initial history has been read.
            let horizon = Date().addingTimeInterval(-Self.horizon)
            let roots = readRoots(providers)
            let files = AgentLogReader.discover(roots, since: horizon)
            // Resumes where the last launch stopped, among the logs there now.
            if let saved = AgentUsageArchive.load(), saved.providers == providers {
                let resumed = AgentUsageArchive.resume(saved, logs: Set(files.map(\.path)), since: horizon)
                (store, cursors) = (resumed.store, resumed.cursors)
                // What the resume took back leaves the disk at the next save.
                if resumed.unchanged { savedMark = progressMark }
            }
            for file in files {
                // A stop while reading leaves the rest for the next start.
                guard !cancellation.isCancelled else { return }
                read(file.path, provider: file.provider)
            }
            guard !cancellation.isCancelled else { return }
            let now = Date()
            // A turn left open by a crash would otherwise stay working.
            store.closeIdleTurns(now: now, after: NotchAgentSupport.idleTurn)
            closeEndedTurns(roots, atLaunch: true)
            // The account Claude Code uses picks the Claude app's readings.
            readClaudePlan()
            readClaudeApp(now: now)
            store.reportsTransitions = true
            previousLimits = store.limits
            // A budget already passed before launch is history, not news.
            let today = Calendar.autoupdatingCurrent.startOfDay(for: now)
            if let budget = NotchAgentSupport.dailyBudget(),
               store.records.lazy.filter({ $0.date >= today }).reduce(0.0, { $0 + ($1.cost ?? 0) }) >= budget {
                budgetDay = today
            }
            watch(roots)
            startPolling()
            watchNetwork()
            publish()
            saveProgress()
        }
    }

    /// Saves progress, or removes it once the section is off, even what an
    /// earlier launch saved. Quitting stops the service too and ends the
    /// process right after, so this returns only once the file is settled.
    /// Main thread.
    private func settleArchive(keeping keeps: Bool) {
        queue.sync {
            if keeps { saveProgress() } else { AgentUsageArchive.remove() }
        }
    }

    /// Saves what was read, when reading moved on since the last save. Runs
    /// on `queue`.
    private func saveProgress() {
        guard readerSession >= 0 else { return }
        let mark = progressMark
        lastSave = Date()
        guard mark != savedMark else { return }
        // A log that started over while running still counts what its old
        // contents gave. Left out, the next launch reads it as rewritten.
        // Nothing from OpenCode's database is saved. Its open replies and
        // sessions live only in memory, so each launch reads it again.
        let kept = cursors.values.filter { !$0.restarted && $0.provider != .opencode }
        let contents = AgentUsageArchive.Contents(providers: enabled, store: store.saved, cursors: kept.map(\.saved))
        if AgentUsageArchive.save(contents) { savedMark = mark }
    }

    /// Changes whenever a log is read further, replaced or let go. OpenCode,
    /// which is never saved, leaves it alone.
    private var progressMark: Int {
        let records = store.records.reduce(0) { $1.provider == .opencode ? $0 : $0 + 1 }
        return cursors.values.reduce(records) { mark, cursor in
            guard cursor.provider != .opencode else { return mark }
            var hasher = Hasher()
            hasher.combine(cursor.path)
            hasher.combine(cursor.offset)
            hasher.combine(cursor.identity)
            return mark &+ hasher.finalize()
        }
    }

    /// Runs on `queue`.
    private func startPolling() {
        poller?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .distantFuture)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            defer { self.syncPolling() }
            let read = self.pollOpenLogs(within: Self.pollWindow)
            var stopped = self.store.closeSettledTurns(now: Date())
            // After the logs too, which can hold a reply or a command's
            // result written meanwhile.
            if let offline = self.offlineSince,
               self.store.closeOfflineTurns(since: offline.date,
                                            lasting: ProcessInfo.processInfo.systemUptime - offline.uptime,
                                            keeping: self.runningCommands) {
                stopped = true
            }
            // After the logs, so a turn its last lines ended ends as usual.
            guard self.closeEndedTurns(self.watchedRoots) || read || stopped else { return }
            self.checkLimits()
            self.schedulePublish()
        }
        poller = timer
        polling = false
        syncPolling()
        timer.resume()
    }

    /// The fast timer has no work once recent logs and active turns are gone.
    /// File events and the existing thirty-second sweep can arm it again.
    /// Never create a timer here: late work after pause or stop must stay idle.
    private func syncPolling(now: Date = Date()) {
        guard let poller else { return }
        let wanted = !store.turns.isEmpty || !store.waiting.isEmpty
            || cursors.values.contains { now.timeIntervalSince($0.modified) < Self.pollWindow }
        guard wanted != polling else { return }
        polling = wanted
        if wanted {
            poller.schedule(deadline: .now() + Self.poll, repeating: Self.poll, leeway: .milliseconds(500))
        } else {
            poller.schedule(deadline: .distantFuture)
        }
    }

    /// Reads the logs that grew, were replaced or disappeared since the last
    /// look, among those an agent may still be writing. True when that
    /// changed what is stored.
    private func pollOpenLogs(within window: TimeInterval) -> Bool {
        guard readerSession >= 0 else { return false }
        let now = Date()
        // A turn gone quiet, as while it waits for an approval, is noticed
        // as soon as its work resumes.
        var working = Set(store.turns.keys).union(store.waiting.keys)
        // An OpenCode turn is kept by database and session.
        for key in working {
            if let mark = key.firstIndex(of: "#") { working.insert(String(key[..<mark])) }
        }
        var changed = false
        for (path, cursor) in cursors
        where working.contains(path) || now.timeIntervalSince(cursor.modified) < window
            // A Grok session whose CLI did not answer in time is asked again
            // while the session itself changed lately.
            || (cursor.provider == .grok && cursor.lastRun > cursor.modified
                && AgentGrokReader.modified(path).map { now.timeIntervalSince($0) < window } == true) {
            if cursor.provider == .opencode {
                // A database changes in place: its write-ahead log grows instead.
                if let modified = AgentOpenCodeReader.modified(path), modified <= cursor.modified { continue }
                if read(path, provider: cursor.provider) { changed = true }
                continue
            }
            if cursor.provider == .grok {
                // A session folder changes in place: its files' times tell.
                if let modified = AgentGrokReader.modified(path), modified <= cursor.modified { continue }
                if read(path, provider: cursor.provider) { changed = true }
                continue
            }
            var info = stat()
            let exists = stat(path, &info) == 0
            guard !exists || UInt64(max(0, info.st_size)) != cursor.offset
                    || UInt64(info.st_ino) != cursor.identity else { continue }
            if read(path, provider: cursor.provider) { changed = true }
        }
        return changed
    }

    /// Claude Code retries for minutes without a word while the Mac is
    /// offline, then gives up; until it does, its turn would count on.
    /// Only notes when the network went: the poller, which reads the logs
    /// first and waits while the island is away, ends the turns once the
    /// Mac stays offline. The main thread hears it too, and starts no limits
    /// check meanwhile. Runs on `queue`.
    private func watchNetwork() {
        guard network == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self, self.readerSession >= 0 else { return }
            let online = path.status == .satisfied
            if online {
                self.offlineSince = nil
            } else if self.offlineSince == nil {
                self.offlineSince = (Date(), ProcessInfo.processInfo.systemUptime)
            }
            let session = self.readerSession
            DispatchQueue.main.async {
                guard self.running, self.session == session else { return }
                self.networkChanged(online: online)
            }
        }
        monitor.start(queue: queue)
        network = monitor
    }

    /// The logs whose turn waits on a shell command of its own; a subagent's
    /// commands are not counted. Runs on `queue`.
    private var runningCommands: Set<String> {
        Set(cursors.filter { !$0.value.state.runningCommands.isEmpty }.keys)
    }

    /// Ends the Claude turns whose process is gone. True when one was showing.
    @discardableResult
    private func closeEndedTurns(_ roots: [AgentLogRoot], atLaunch: Bool = false) -> Bool {
        guard store.showsClaudeTurn else { return false }
        let folders = roots.filter { $0.provider == .claude }
            .map { $0.url.deletingLastPathComponent().appending(path: "sessions", directoryHint: .isDirectory) }
        return store.closeEndedTurns(AgentSessionRegistry.read(folders), atLaunch: atLaunch)
    }

    /// True when the log had entries to apply, or was gone and took a
    /// working turn with it.
    @discardableResult
    private func read(_ path: String, provider: AgentProvider) -> Bool {
        guard let cancellation = readerCancellation, !cancellation.isCancelled else { return false }
        guard FileManager.default.fileExists(atPath: path) else {
            cursors[path] = nil
            return store.forget(file: path)
        }
        let cursor = cursors[path] ?? AgentLogCursor(path: path, provider: provider)
        cursors[path] = cursor
        var changed = false
        let now = Date()
        let consume: (Data) -> Void = { [self] line in
            // Apply in log order while the chunk is alive instead of retaining
            // every parsed entry until a potentially multi-gigabyte file ends.
            let entries = provider.reader.parse(line, state: &cursor.state, now: now)
            guard !entries.isEmpty else { return }
            changed = true
            let isSubagent = provider == .opencode && !cursor.state.parentSession.isEmpty
            let turnFile = provider == .opencode && !cursor.state.session.isEmpty ? "\(path)#\(cursor.state.session)" : path
            let tracksTurns = isSubagent ? false : cursor.tracksTurns
            let parent = isSubagent ? "\(path)#\(cursor.state.parentSession)"
                : cursor.parent ?? cursor.codexParent(among: cursors)
            let finished = store.apply(entries, file: turnFile, provider: provider, tracksTurns: tracksTurns,
                                       parent: parent, modified: cursor.modified, now: now)
            finished.forEach(report)
        }
        if provider.reader.readsFullHistoryFirst && cursor.offset == 0 {
            AgentLogReader.readCopilotHistory(cursor, shouldContinue: { !cancellation.isCancelled }, line: consume)
        } else {
            AgentLogReader.readAppended(cursor, since: now.addingTimeInterval(-Self.horizon),
                                        shouldContinue: { !cancellation.isCancelled }, line: consume)
        }
        return changed
    }

    private func watch(_ roots: [AgentLogRoot]) {
        let existing = roots.filter(\.exists)
        watchedRoots = existing
        lastRootCheck = Date()
        if watcher == nil {
            watcher = AgentLogWatcher(queue: queue) { [weak self] paths, rescan in
                self?.filesChanged(paths, rescan: rescan)
            }
        }
        if existing.isEmpty { watcher?.stop() } else { watcher?.start(existing.map(\.url.path)) }
    }

    private func filesChanged(_ paths: [String], rescan: Bool) {
        guard readerSession >= 0, !watchedRoots.isEmpty else { return }
        defer { syncPolling() }
        var changed = false
        if rescan {
            for file in AgentLogReader.discover(watchedRoots, since: Date().addingTimeInterval(-Self.horizon)) {
                if read(file.path, provider: file.provider) { changed = true }
            }
        } else {
            for path in Set(paths) {
                // A Grok session is read as a folder, whichever of its files changed.
                if let root = watchedRoots.first(where: { $0.provider == .grok && path.hasPrefix($0.url.path + "/") }) {
                    if let session = AgentGrokReader.session(ofChanged: path, under: root.url),
                       read(session, provider: .grok) { changed = true }
                    continue
                }
                guard AgentLogReader.isLog(path) else { continue }
                let actualPath = path.hasSuffix("-wal") ? String(path.dropLast(4)) : path
                guard let root = watchedRoots.first(where: { $0.accepts(actualPath) }) else { continue }
                if read(actualPath, provider: root.provider) { changed = true }
            }
        }
        // Saved tool output and lines with nothing to keep do not change the
        // summary or require a display update.
        guard changed else { return }
        checkLimits()
        schedulePublish()
    }

    /// Bursts of writes publish once.
    private func schedulePublish() {
        guard !publishScheduled else { return }
        publishScheduled = true
        queue.asyncAfter(deadline: .now() + Self.publishDelay) { [self] in
            publishScheduled = false
            publish()
        }
    }

    private func tickTimer() {
        guard running else { return }
        syncPrices()
        refreshClaudeLimits()
        refreshGrokLimits()
        refreshGrokTeam()
        queue.async { [self] in
            guard readerSession >= 0 else { return }
            let now = Date()
            defer { syncPolling(now: now) }
            let before = inputs
            store.closeIdleTurns(now: now, after: NotchAgentSupport.idleTurn)
            store.dropRecords(before: now.addingTimeInterval(-Self.horizon))
            // A log kept open through a long pause reports nothing when work
            // resumes; the day's logs are looked at less often than recent ones.
            var changed = pollOpenLogs(within: 86_400)
            // A folder that appears later, like a first Codex session, is
            // picked up without a restart.
            if now.timeIntervalSince(lastRootCheck) > 300 {
                let roots = readRoots(enabled)
                if roots.filter(\.exists) != watchedRoots {
                    for file in AgentLogReader.discover(roots, since: now.addingTimeInterval(-Self.horizon)) {
                        if read(file.path, provider: file.provider) { changed = true }
                    }
                    watch(roots)
                }
                lastRootCheck = now
            }
            readClaudePlan()
            readClaudeApp(now: now)
            checkLimits()
            reportRenewals(now: now)
            if now.timeIntervalSince(lastSave) >= Self.saveInterval { saveProgress() }
            // Publish only when stored values or sliding time windows change.
            if changed || inputs != before || AgentUsageSummary.movesWithClock(published, now: now) {
                schedulePublish()
            }
        }
    }

    /// The stored state a snapshot is made from, compared across a tick.
    private struct Inputs: Equatable {
        let records: Int
        let turns: [String: AgentLiveSession]
        let limits: [AgentProvider: AgentLimits]
        let codexPlan: String?
        let claudePlan: AgentPlan?
        let claudeOrganization: String?
        let claudeApp: [AgentClaudeAppUsage.Sample]
    }

    /// Runs on `queue`.
    private var inputs: Inputs {
        Inputs(records: store.records.count, turns: store.turns, limits: store.limits, codexPlan: store.codexPlan,
               claudePlan: claudePlan, claudeOrganization: claudeOrganization, claudeApp: claudeAppSamples)
    }

    /// Runs on `queue` and hands the finished snapshot to the main thread.
    private func publish() {
        let session = readerSession
        guard session >= 0 else { return }
        var plans: [AgentProvider: AgentPlan] = [:]
        if let claudePlan { plans[.claude] = claudePlan }
        if let codex = AgentPlans.codex(planType: store.codexPlan) { plans[.codex] = codex }
        if let plan = grokPlanReading?.plan { plans[.grok] = AgentPlan(name: plan, monthlyPrice: nil) }
        var next = store.snapshot(plans: plans, providers: enabled, turns: grokLive, now: Date())
        // For Sessions alone, nothing but the limits: no turn at work, spend
        // or history reaches the island while the AI section is off.
        if publishesLimitsOnly {
            next = AgentUsageSnapshot(loaded: next.loaded, now: next.now, limits: next.limits)
        } else if enabled.contains(.grok) {
            next.balances = AgentGrokServer.balances(plan: grokPlanReading, team: grokTeamReading)
            // Credit or a key is something of Grok's to show, without a session or a limit.
            if !next.balances.isEmpty || AgentXAITeam.isAdded() { next.seen.insert(.grok) }
        }
        published = next
        checkBudget(next)
        let checked = enabled.contains(.claude) ? claudeAppSamples.last(where: {
            claudeOrganization == nil || $0.organization == nil || $0.organization == claudeOrganization
        })?.date : nil
        let listed = AgentPricing.list.updated
        let prices = listed == AgentPriceList.empty.updated ? nil : listed
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, self.session == session else { return }
            if self.claudeAppChecked != checked { self.claudeAppChecked = checked }
            if self.pricesUpdated != prices { self.pricesUpdated = prices }
            if self.snapshot != next { self.snapshot = next }
        }
    }

    // MARK: Alerts

    /// Filters by the person's choices on the main thread, where they live.
    private func report(_ event: AgentUsageEvent) {
        let session = readerSession
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, self.session == session else { return }
            self.tell(event)
        }
    }

    /// Main thread.
    private func tell(_ event: AgentUsageEvent) {
        switch event {
        case .finished(let provider, let duration, _, _, _):
            guard !limitsOnly, providers.contains(provider), let minimum = NotchAgentSupport.finishMinimum(),
                  duration >= minimum else { return }
        case .limitWarning(let provider, _), .limitReset(let provider, _):
            guard providers.contains(provider), NotchAgentSupport.limitThreshold() != nil else { return }
        case .budgetReached:
            guard !limitsOnly, NotchAgentSupport.dailyBudget() != nil else { return }
        }
        events.send(event)
    }

    /// Runs on `queue` whenever limits may have changed.
    private func checkLimits() {
        guard store.reportsTransitions else { return }
        let threshold = NotchAgentSupport.limitThreshold() ?? NotchAgentSupport.defaultLimitThreshold
        for (provider, limits) in store.limits {
            for window in AgentLimitSupport.crossings(previous: previousLimits[provider], current: limits,
                                                      threshold: threshold) {
                warned[window.id] = (provider, window)
                report(.limitWarning(provider: provider, window: window))
            }
        }
        // A banked reset renews a warned window before its time, which is
        // news now rather than at the renewal it replaced or, as a Claude
        // week keeps its renewal, at that one.
        for (id, entry) in warned {
            guard let reading = store.limits[entry.provider],
                  let window = reading.windows.first(where: { $0.id == id }), window.usedPercent < threshold,
                  AgentLimitSupport.renewed(entry.window, to: window, observedAt: reading.observedAt) else { continue }
            warned[id] = nil
            report(.limitReset(provider: entry.provider, window: window))
        }
        previousLimits = store.limits
    }

    /// A warned window that renews brings its agent back: worth a word.
    private func reportRenewals(now: Date) {
        for (id, entry) in warned {
            guard let resets = entry.window.resetsAt, resets <= now else { continue }
            warned[id] = nil
            report(.limitReset(provider: entry.provider, window: entry.window))
        }
    }

    private func checkBudget(_ snapshot: AgentUsageSnapshot) {
        guard store.reportsTransitions, let budget = NotchAgentSupport.dailyBudget() else { return }
        let today = Calendar.autoupdatingCurrent.startOfDay(for: snapshot.now)
        let spent = snapshot.usage(.today).total.cost
        guard spent >= budget, budgetDay != today else { return }
        budgetDay = today
        report(.budgetReached(spent: spent, budget: budget))
    }

    // MARK: Plans and limits

    /// The plan comes from the account profile Claude Code caches; nothing
    /// else in that file is kept.
    private func readClaudePlan() {
        guard enabled.contains(.claude) else { return }
        // Claude Code started with CLAUDE_CONFIG_DIR signs in to the account
        // kept in that folder, so the limits follow the sessions in use.
        let records = ClaudeSessionRegistryReader.read(ClaudeSessionRegistryReader.folders(home))
        // Before any is chosen the reading is ~/.claude's, which then stays
        // while it runs a session.
        let standard = home.appending(path: ".claude", directoryHint: .isDirectory)
        let config = AgentClaudeServer.accountFolder(records, previous: claudeConfig ?? standard)
        if (config ?? standard).standardizedFileURL.path != (claudeConfig ?? standard).standardizedFileURL.path {
            claudeConfig = config
            claudeProfileModified = nil
            claudeAccountLimits = nil
            store.clearLimits(.claude)
            DispatchQueue.main.async { [weak self] in self?.claudeAccountAttempted = .distantPast }
        }
        let id = ClaudeAccounts.canonical((config ?? home.appending(path: ".claude")).path)
        DispatchQueue.main.async { [weak self] in
            if self?.claudeAccountID != id { self?.claudeAccountID = id }
        }
        let url = AgentClaudeServer.profileFile(home: home, config: config)
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard modified != claudeProfileModified else { return }
        claudeProfileModified = modified
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let account = json["oauthAccount"] as? [String: Any] else {
            claudePlan = nil
            claudeOrganization = nil
            claudeAccountLimits = nil
            store.clearLimits(.claude)
            return
        }
        let organization = account["organizationUuid"] as? String
        if organization != claudeOrganization {
            claudeAccountLimits = nil
            store.clearLimits(.claude)
        }
        claudeOrganization = organization
        claudePlan = AgentPlans.claude(organizationType: account["organizationType"] as? String,
                                       rateLimitTier: account["organizationRateLimitTier"] as? String
                                        ?? account["userRateLimitTier"] as? String)
    }

    /// Reads the limits the Claude app saved when the file changes, and
    /// places them at `now` on every call, since a session ages out between
    /// saves. Runs on `queue`.
    private func readClaudeApp(now: Date) {
        guard enabled.contains(.claude) else {
            store.clearLimits(.claude)
            claudeAccountLimits = nil
            claudeAppModified = nil
            claudeAppSamples = []
            return
        }
        let url = AgentClaudeAppUsage.historyURL(home: home)
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if modified != claudeAppModified {
            claudeAppModified = modified
            claudeAppSamples = modified == nil ? []
                : (try? Data(contentsOf: url)).flatMap(AgentClaudeAppUsage.samples) ?? []
        }
        // Claude Code's own first request can place the session's start.
        let start = AgentClaudeAppUsage.sessionStart(store.records, samples: claudeAppSamples,
                                                     organization: claudeOrganization)
        let desktop = AgentClaudeAppUsage.limits(from: claudeAppSamples, now: now, sessionStart: start,
                                                 organization: claudeOrganization)
        let account = AgentClaudeServer.current(claudeAccountLimits, now: now)
        // One source while the account answers. The app's session renewal is
        // the latest the session can end, so trading places with the exact
        // one at each save the app makes would read as a new window and warn
        // again; newer wins once the account reading is old.
        let recent = account.flatMap { now.timeIntervalSince($0.observedAt) < AgentClaudeAppUsage.freshness ? $0 : nil }
        if let latest = recent ?? [desktop, account].compactMap({ $0 }).max(by: { $0.observedAt < $1.observedAt }) {
            store.setLimits(latest)
        } else {
            store.clearLimits(.claude)
        }
    }

    // Main thread. Every minute only while the page shows; failures back
    // off, and looking at the page does not bypass that.
    func refreshClaudeLimits(now: Date = Date(), pageShows: Bool = false) {
        refreshOtherClaudeAccounts(now: now, pageShows: pageShows)
        guard claudeLimitsDue(at: now, pageShows: pageShows) else { return }
        claudeAccountAttempted = now
        claudeAccountChecking = true
        let request = AgentClaudeServer.Request()
        claudeAccountRequest = request
        let session = self.session
        let home = self.home
        let config = claudeConfig
        claudeAccountQueue.async { [weak self] in
            let result: Result<AgentClaudeServer.Summary, AgentClaudeServer.Failure>
            if let executable = AgentClaudeServer.executable(home: home, searchPath: ProcessInfo.processInfo.environment["PATH"]) {
                var environment = AgentCodexServer.environment(for: executable, searchPath: nil)
                environment["PATH"] = AgentClaudeServer.searchPath(after: environment["PATH"] ?? "", home: home)
                result = request.run(executable, home: home, config: config, environment: environment)
            } else { result = .failure(.missing) }
            DispatchQueue.main.async {
                guard let self, self.running, !self.paused, self.session == session,
                      self.claudeAccountRequest === request else { return }
                self.claudeAccountRequest = nil
                self.claudeAccountChecking = false
                switch result {
                case .failure(let failure): self.noteClaudeCheck(failure)
                case .success(let summary):
                    self.noteClaudeCheck(nil)
                    self.queue.async {
                        guard self.readerSession == session, self.enabled.contains(.claude) else { return }
                        self.readClaudePlan()
                        guard self.claudeOrganization == summary.organization else { return }
                        self.claudeAccountLimits = summary.limits
                        self.readClaudeApp(now: Date())
                        self.checkLimits()
                        self.schedulePublish()
                    }
                }
            }
        }
    }

    private func cancelClaudeLimits() {
        cancelOtherClaudeAccounts()
        guard let request = claudeAccountRequest else { return }
        request.cancel()
        claudeAccountRequest = nil
        claudeAccountChecking = false
        // Resume asks again instead of waiting out a cancelled check; with
        // none in flight, the wait after a failure still holds.
        claudeAccountAttempted = .distantPast
    }

    /// Never while the feature is off, asleep, offline or already checking,
    /// nor while nothing shows or alerts on the limits. Main thread.
    private func claudeLimitsDue(at now: Date, pageShows: Bool) -> Bool {
        guard running, !paused, online, providers.contains(.claude), claudeAccountRequest == nil,
              NotchAgentSupport.limitsInUse(pageShown: pageVisible || pageShows) else { return false }
        return now.timeIntervalSince(claudeAccountAttempted) >= AgentClaudeServer.interval(
            after: claudeAccountFailure, repeated: claudeAccountUnreachable, pageVisible: pageVisible)
    }

    /// The logs read for `providers`. Grok's plan limit comes from its CLI,
    /// so for Sessions alone none of its sessions is read. Runs on `queue`.
    private func readRoots(_ providers: Set<AgentProvider>) -> [AgentLogRoot] {
        AgentLogRoot.all(home: home).filter {
            providers.contains($0.provider) && !(publishesLimitsOnly && $0.provider == .grok)
        }
    }

    // MARK: Grok's plan limit

    /// Asks Grok CLI for its plan's limit, as often as Claude's: every
    /// minute while the page shows, and failures back off. The Spend card
    /// tells its credit. `asked` is Settings' own check, or a session its
    /// limit stopped: that one doesn't wait. Main thread.
    private func refreshGrokLimits(now: Date = Date(), pageShows: Bool = false, asked: Bool = false) {
        let shown = pageVisible || pageShows
        guard running, !paused, online, providers.contains(.grok), !grokChecking,
              asked || NotchAgentSupport.limitsInUse(pageShown: shown) || (shown && NotchAgentSupport.showsSpend()),
              asked || now.timeIntervalSince(grokAttempted) >= AgentGrokServer.interval(
                after: grokFailure, repeated: grokUnreachable, pageVisible: pageVisible) else { return }
        grokAttempted = now
        grokChecking = true
        syncGrokStatus()
        grokRequest += 1
        let request = grokRequest
        let session = self.session
        let home = self.home
        grokQueue.async { [weak self] in
            let result: Result<AgentGrokServer.Reading, AgentGrokServer.Failure>
            var models: [String: Any]?
            if let path = AgentGrokReader.executable(home: home) {
                let executable = URL(fileURLWithPath: path)
                result = AgentGrokServer.check(executable,
                                               environment: AgentCodexServer.environment(for: executable, searchPath: nil),
                                               models: { models = $0 })
            } else { result = .failure(.missing) }
            let listed = models
            DispatchQueue.main.async {
                guard let self else { return }
                if let listed { self.grokModels = (Date(), listed) }
                guard self.grokRequest == request else { return }
                self.grokChecking = false
                guard self.running, !self.paused, self.session == session else { return }
                self.grokAsked = now
                switch result {
                case .success(let reading):
                    self.grokFailure = nil
                    self.grokUnreachable = 0
                    self.grokReading = reading
                    self.grokAnswered = true
                case .failure(let failure):
                    let passing = failure == .unreachable || failure == .refused
                    self.grokUnreachable = passing ? self.grokUnreachable + 1 : 0
                    self.grokFailure = failure
                    if !passing { self.grokAnswered = true }
                    // Signed out, or no plan any more: the last reading is
                    // not this account's. One that did not answer keeps it
                    // until its windows renew, as Claude's, and its credit
                    // for a day.
                    if let reading = self.grokReading, !passing || !AgentGrokServer.stands(reading, at: Date()) {
                        self.grokReading = nil
                    }
                }
                self.followGrok()
                if self.grokAgain {
                    self.grokAgain = false
                    self.refreshGrokLimits(asked: true)
                }
            }
        }
    }

    /// Sets aside the check under way; resume asks again at once.
    private func cancelGrokLimits() {
        guard grokChecking else { return }
        grokRequest += 1
        grokChecking = false
        grokAgain = false
        grokAttempted = .distantPast
        syncGrokStatus()
    }

    /// Asks for Grok's plan now: Settings' Check now, or a session whose rate
    /// limit may be the plan's. Main thread.
    func checkGrokPlan() {
        if grokChecking { grokAgain = true } else { refreshGrokLimits(asked: true) }
    }

    /// Settings' Check now for the API team. Main thread.
    func checkGrokTeam() { refreshGrokTeam(asked: true) }

    /// The models Grok CLI lists, from its last check or, when that was long
    /// ago, asked for now; nil while it isn't here or doesn't say. Answers on the main thread, where
    /// it is called.
    func grokModelState(_ done: @escaping ([String: Any]?) -> Void) {
        if let grokModels, Date().timeIntervalSince(grokModels.at) < 6 * 3600 { return done(grokModels.state) }
        let home = self.home
        grokQueue.async {
            let state = AgentGrokReader.executable(home: home).flatMap { path -> [String: Any]? in
                let executable = URL(fileURLWithPath: path)
                return AgentGrokServer.models(executable, environment: AgentCodexServer.environment(for: executable, searchPath: nil))
            }
            DispatchQueue.main.async { [weak self] in
                if let state { self?.grokModels = (Date(), state) }
                done(state ?? self?.grokModels?.state)
            }
        }
    }

    // MARK: The xAI API team (#602)

    /// The team is asked about only for the AI section, with Grok on and a
    /// key added: never otherwise.
    private var checksGrokTeam: Bool {
        running && !limitsOnly && providers.contains(.grok) && AgentXAITeam.isAdded()
    }

    /// Its key first, from the keychain, then its money, while the page or
    /// an alert uses it. Main thread.
    private func refreshGrokTeam(now: Date = Date(), pageShows: Bool = false, asked: Bool = false) {
        guard checksGrokTeam else {
            // Turned off, or its key removed: nothing of it stays.
            if teamKey != nil || teamReading != nil || teamFailure != nil {
                resetGrokTeam()
                followGrok()
            } else {
                syncGrokStatus()
            }
            return
        }
        defer { syncGrokStatus() }
        if teamChecking, asked, teamKey == nil { teamAgain = true }
        guard !paused, online, !teamChecking, asked || pageVisible || pageShows || NotchAgentSupport.limitThreshold() != nil,
              asked || now.timeIntervalSince(teamAttempted) >= AgentXAITeam.interval(
                after: teamFailure, repeated: teamUnreachable, pageVisible: pageVisible) else { return }
        teamAttempted = now
        teamChecking = true
        let turn = teamTurn
        let known = teamKey
        // The first time, or when the person presses Check now: a keychain
        // left locked is not asked about again and again.
        let mayAsk = asked || teamFailure == nil
        teamQueue.async { [weak self] in
            // The keychain may ask the person first, so it is read here.
            let stored: Result<String, AgentXAITeam.Failure> = known.map { .success($0) } ?? AgentXAITeam.storedKey(asking: mayAsk)
            let key = try? stored.get()
            let result = stored.flatMap { AgentXAITeam.check(key: $0) }
            DispatchQueue.main.async {
                // The key was replaced or removed meanwhile: not its answer.
                guard let self, self.teamTurn == turn else { return }
                self.teamChecking = false
                self.teamKey = key
                self.noteGrokTeam(result, now: Date())
                let again = self.teamAgain && key == nil
                self.teamAgain = false
                if again { self.refreshGrokTeam(asked: true) }
            }
        }
    }

    private func noteGrokTeam(_ result: Result<AgentXAITeam.Reading, AgentXAITeam.Failure>, now: Date) {
        switch result {
        case .success(let reading):
            teamFailure = nil
            teamUnreachable = 0
            teamReading = reading
            teamAnswered = true
        case .failure(let failure):
            if !failure.passing { teamAnswered = true }
            teamUnreachable = failure.passing ? teamUnreachable + 1 : 0
            teamFailure = failure
            // A key that no longer opens the team's billing takes its reading
            // along; one that got no answer keeps it a day.
            if let reading = teamReading, !failure.passing || now.timeIntervalSince(reading.observedAt) >= 86_400 {
                teamReading = nil
            }
        }
        followGrok()
    }

    /// Forgets the key and all it brought; an answer on its way is set aside.
    private func resetGrokTeam() {
        teamTurn += 1
        teamKey = nil
        teamChecking = false
        teamAgain = false
        teamAttempted = .distantPast
        teamFailure = nil
        teamUnreachable = 0
        teamReading = nil
        teamAnswered = false
    }

    /// Sets aside the check under way; resume asks again at once.
    private func cancelGrokTeam() {
        guard teamChecking else { return }
        teamTurn += 1
        teamChecking = false
        teamAgain = false
        teamAttempted = .distantPast
        syncGrokStatus()
    }

    /// Keeps a management key the person pasted, once xAI answered it: in the
    /// keychain, with only the fact that there is one in the preferences.
    /// Hands back why it could not, or nil. Main thread.
    func addGrokTeamKey(_ pasted: String, _ done: @escaping (AgentXAITeam.Failure?) -> Void) {
        guard let key = AgentXAITeam.cleanKey(pasted) else { return done(.invalidKey) }
        DispatchQueue.global(qos: .userInitiated).async {
            var result = AgentXAITeam.check(key: key)
            if case .success = result, !AgentXAITeam.store(key) { result = .failure(.notStored) }
            DispatchQueue.main.async { [weak self, result] in
                guard let self else { return }
                switch result {
                case .failure(let failure): done(failure)
                case .success(let reading):
                    UserDefaults.standard.set(true, forKey: DefaultsKey.notchAgentsGrokTeam)
                    self.resetGrokTeam()
                    if self.checksGrokTeam {
                        self.teamKey = key
                        self.teamAttempted = Date()
                        self.teamReading = reading
                        self.teamAnswered = true
                    }
                    self.followGrok()
                    done(nil)
                }
            }
        }
    }

    /// Forgets the xAI management key and all it brought. One the keychain
    /// would not let go of stays listed, and why is handed back. Main thread.
    func removeGrokTeamKey(_ done: @escaping (AgentXAITeam.Failure?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let removed = AgentXAITeam.forgetKey()
            DispatchQueue.main.async { [weak self] in
                guard let self, removed else { return done(.notRemoved) }
                UserDefaults.standard.removeObject(forKey: DefaultsKey.notchAgentsGrokTeam)
                self.resetGrokTeam()
                self.followGrok()
                done(nil)
            }
        }
    }

    // MARK: Grok on the page

    /// Main thread.
    private func syncGrokStatus() {
        var status = AgentGrokStatus()
        if running, providers.contains(.grok) {
            status.checking = grokChecking
            status.checkedAt = grokReading?.observedAt
            status.failure = grokFailure
            status.team = AgentGrokStatus.Team(added: checksGrokTeam, checking: teamChecking,
                                               checkedAt: teamReading?.observedAt, failure: teamFailure)
        }
        if grokStatus != status { grokStatus = status }
        let plan = (running && providers.contains(.grok), grokAsked, grokReading)
        grokPlanLock.withLock { grokPlan = plan }
    }

    /// Hands what Grok's plan and team last answered to the reading queue,
    /// which makes its limits and balances of them. Main thread.
    private func followGrok() {
        syncGrokStatus()
        let session = self.session
        let plan = grokReading
        let team = teamReading
        let planAnswered = grokAnswered
        // Nobody asks about a team without a key, or for Sessions alone.
        let teamAnswered = teamAnswered || !checksGrokTeam
        queue.async { [self] in
            guard readerSession == session, enabled.contains(.grok) else { return }
            grokPlanReading = plan
            grokTeamReading = team
            let limits = AgentGrokServer.limits(plan: plan, team: team, saved: store.limits[.grok],
                                                planAnswered: planAnswered, teamAnswered: teamAnswered, now: Date())
            if let limits {
                store.setLimits(limits)
                checkLimits()
            } else {
                store.clearLimits(.grok)
            }
            schedulePublish()
        }
    }

    /// What Grok's plan said last, for a turn its rate limit ended. Any thread.
    func grokPlanState(now: Date) -> AgentGrokPlanState {
        let plan = grokPlanLock.withLock { grokPlan }
        return AgentGrokPlanState(asks: plan.asks, askedAt: plan.askedAt,
                                  spentUntil: AgentGrokServer.spentUntil(plan.reading, now: now))
    }

    /// Follows Grok's turns through the sessions its hooks tell of, and says
    /// when one is done. Main thread.
    func followTurns(_ sessions: [ClaudeSession]) {
        guard running, !limitsOnly, providers.contains(.grok) else { return }
        let before = grokTurns
        let finished = grokTurns.follow(sessions)
        finished.forEach(tell)
        guard grokTurns != before else { return }
        let live = grokTurns.live
        let session = self.session
        queue.async { [self] in
            guard readerSession == session else { return }
            grokLive = live
            schedulePublish()
        }
    }

    // MARK: Other accounts (#216)

    /// Checks the other Claude accounts in use, one at a time, as often as
    /// the one the limits follow, and only while sessions of more than one
    /// account are listed. Main thread.
    private func refreshOtherClaudeAccounts(now: Date, pageShows: Bool) {
        let sessions = ClaudeSessionService.shared.sessions
        let hidden = Set(ClaudeSessionService.shared.accounts.filter(\.hidden).map(\.id))
        // The folder each account is started with, as its sessions name it.
        var folders: [String: String] = [:]
        for session in sessions where session.provider == .claude && session.host.remoteAlias == nil {
            guard let path = session.account else { continue }
            let id = ClaudeAccounts.canonical(path)
            if !hidden.contains(id), folders[id] == nil { folders[id] = path }
        }
        // Before the reading names its account, it reads the one in ~/.claude.
        let primary = claudeAccountID ?? ClaudeAccounts.canonical(home.appending(path: ".claude").path)
        let others: Set<String> = folders.count > 1 ? Set(folders.keys).subtracting([primary]) : []
        if Set(claudeAccounts.keys) != others {
            claudeAccounts = claudeAccounts.filter { others.contains($0.key) }
            for id in others where claudeAccounts[id] == nil { claudeAccounts[id] = ClaudeAccountLimits() }
        }
        if let running = otherClaudeRequest, !others.contains(running.id) { cancelOtherClaudeAccounts() }
        guard running, !paused, online, providers.contains(.claude), otherClaudeRequest == nil,
              NotchAgentSupport.limitsInUse(pageShown: pageVisible || pageShows) else { return }
        let due = others.sorted().first { id in
            guard let state = claudeAccounts[id] else { return false }
            guard let attempted = state.attempted else { return true }
            return now.timeIntervalSince(attempted) >= AgentClaudeServer.interval(
                after: state.failure, repeated: state.unreachable, pageVisible: pageVisible)
        }
        guard let id = due, let folder = folders[id] else { return }
        claudeAccounts[id]?.attempted = now
        claudeAccounts[id]?.checking = true
        let request = AgentClaudeServer.Request()
        otherClaudeRequest = (id, request)
        let session = self.session
        let home = self.home
        let config = URL(fileURLWithPath: folder, isDirectory: true)
        claudeAccountQueue.async { [weak self] in
            let result: Result<AgentClaudeServer.Summary, AgentClaudeServer.Failure>
            if let executable = AgentClaudeServer.executable(home: home, searchPath: ProcessInfo.processInfo.environment["PATH"]) {
                var environment = AgentCodexServer.environment(for: executable, searchPath: nil)
                environment["PATH"] = AgentClaudeServer.searchPath(after: environment["PATH"] ?? "", home: home)
                result = request.run(executable, home: home, config: config, environment: environment)
            } else { result = .failure(.missing) }
            let plan = AgentClaudeServer.plan(home: home, config: config)
            DispatchQueue.main.async {
                guard let self, self.session == session, self.otherClaudeRequest?.request === request else { return }
                self.otherClaudeRequest = nil
                guard var state = self.claudeAccounts[id] else { return }
                state.checking = false
                state.plan = plan
                switch result {
                case .success(let summary):
                    state.limits = summary.limits
                    state.failure = nil
                    state.unreachable = 0
                case .failure(let failure):
                    if failure == .needsSignIn { state.limits = nil }
                    state.failure = failure
                    state.unreachable = failure == .unreachable ? state.unreachable + 1 : 0
                }
                self.claudeAccounts[id] = state
                // The next account due goes now rather than at the next tick.
                self.refreshOtherClaudeAccounts(now: Date(), pageShows: false)
            }
        }
    }

    /// Asks one other account again, as from its card. Main thread.
    func checkClaudeAccount(_ id: String) {
        guard claudeAccounts[id] != nil, otherClaudeRequest?.id != id else { return }
        claudeAccounts[id]?.attempted = nil
        refreshOtherClaudeAccounts(now: Date(), pageShows: pageVisible)
    }

    private func cancelOtherClaudeAccounts() {
        guard let running = otherClaudeRequest else { return }
        running.request.cancel()
        otherClaudeRequest = nil
        // Asked again once checks can run.
        claudeAccounts[running.id]?.checking = false
        claudeAccounts[running.id]?.attempted = nil
    }

    /// Main thread.
    private func noteClaudeCheck(_ failure: AgentClaudeServer.Failure?) {
        claudeAccountFailure = failure
        claudeAccountUnreachable = failure == .unreachable ? claudeAccountUnreachable + 1 : 0
    }

    /// Back online, the checks start over from the shortest wait: those the
    /// network failed say nothing about how Claude Code is set up. Main thread.
    private func networkChanged(online: Bool) {
        guard online != self.online else { return }
        self.online = online
        if online {
            claudeAccountUnreachable = 0
            grokUnreachable = 0
            teamUnreachable = 0
        }
    }

    // MARK: Prices

    /// The newer of the list inside the app and the last one downloaded.
    /// Runs on `queue`.
    private func loadPrices() {
        if shippedPrices == nil { shippedPrices = AgentPriceSource.bundled() }
        let cached = AgentPriceSource.cached()
        AgentPricing.install(AgentPriceList.newer(shippedPrices, cached?.list) ?? .empty)
        let saved = cached?.saved ?? .distantPast
        let session = readerSession
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, self.session == session else { return }
            self.pricesSaved = saved
            self.syncPrices()
        }
    }

    /// Looks for a newer price list at most once a day, and again a few hours
    /// after a failure. The last good list stays in use meanwhile.
    private func syncPrices() {
        guard running, NotchAgentSupport.updatesPrices(), !pricesInFlight, let saved = pricesSaved else { return }
        let now = Date()
        let wait = pricesFailed ? AgentPriceSource.retryInterval : AgentPriceSource.refreshInterval
        guard now.timeIntervalSince(saved) >= AgentPriceSource.refreshInterval,
              now.timeIntervalSince(pricesAttempted) >= wait else { return }
        pricesInFlight = true
        pricesAttempted = now
        let session = self.session
        AgentPriceSource.download { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.session == session else { return }
                self.pricesInFlight = false
                guard let result else {
                    self.pricesFailed = true
                    return
                }
                let (data, list) = result
                self.pricesFailed = false
                self.pricesSaved = Date()
                self.queue.async {
                    AgentPriceSource.save(data)
                    guard self.readerSession == session,
                          AgentPricing.install(AgentPriceList.newer(self.shippedPrices, list) ?? list) else { return }
                    self.store.reprice()
                    self.publish()
                }
            }
        }
    }
}
