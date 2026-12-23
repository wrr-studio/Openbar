// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import Combine
import CoreGraphics
import os
import SystemConfiguration

/// Phone approvals through a Telegram bot (#214), and through a Discord bot
/// the same way (#497): one bridge each, Discord's talking to a transport
/// that answers Telegram's calls. While the person is away from the Mac,
/// each request a session waits on goes to their phone with the island's
/// buttons; a tap or a typed reply comes back into the session the way the
/// island's does, marked as coming from the phone. Only the one account
/// linked in Settings, in its chat with the bot, is listened to. The bot's
/// token is kept in the keychain.
@MainActor
final class TelegramBridge: ObservableObject {
    static let shared = TelegramBridge(channel: .telegram)
    static let discord = TelegramBridge(channel: .discord)
    let channel: PhoneChannel
    private let log: Logger

    struct Linking: Equatable {
        let code: String
        let expires: Date
        var tries = 0
    }

    /// The bot's @name, once its token checked out.
    @Published private(set) var bot: String?
    @Published private(set) var link: PhoneLink?
    @Published private(set) var linking: Linking?
    /// What went wrong last, for Settings.
    @Published private(set) var problem: String?
    @Published private(set) var checking = false
    /// The bot has threads on (BotFather's Threaded Mode, or a Discord
    /// server's channel): each session gets its own thread in the chat.
    @Published private(set) var threads = false
    /// Discord: the bot's application, for the link that adds it to a server.
    @Published private(set) var app: String?
    /// Discord: how many people are on the linked channel's server, the bot left out.
    @Published private(set) var members: Int?

    /// A request's message on the phone.
    private struct Sent {
        /// Tells this message from a later one for the same request.
        let serial: Int
        let session: String
        let request: String
        let revision: String?
        var message: Int64?
        var text: String
        var picked: [Int: Set<Int>] = [:]
        var typed: [Int: String] = [:]
        var numbers: [Int] = []
        /// A tap went to the session and its answer isn't back yet.
        var answering = false
        /// The message already tells how the request ended.
        var settled = false
    }

    private var token: String?
    private var api: PhoneTransport?
    private var running = false
    private var settings: PhoneSettings
    private var poll: Task<Void, Never>?
    private var pollGeneration = 0
    private var serial = 0
    /// How requests ended before their messages were sent, by the entry's serial.
    private var owed: [Int: PhoneOutcome] = [:]
    private var offset: Int64 = 0
    private let run = PhoneCallback.newRun()
    private var startedAt = Date()
    /// "Link a phone" was pressed before the keychain gave the token back.
    private var linkWhenReady = false
    private var subscriptions: Set<AnyCancellable> = []
    private var timer: Timer?
    private var resync: DispatchWorkItem?
    private var sent: [String: Sent] = [:]
    private var actions: [Int: (key: String, action: PhoneAction)] = [:]
    private var nextNumber = 0
    /// Which session each message tells of, so a reply to it goes there.
    private var messageSessions: [Int64: String] = [:]
    private var messageOrder: [Int64] = []
    private var ends = PhoneEnds()
    private var outbox: [() async -> Void] = []
    private var pumping = false

    /// A session's card while the person is away: one message a turn,
    /// edited as the session goes on.
    private struct Card {
        let serial: Int
        let turn: String
        var message: Int64?
        /// What it says but for its footer's time; an edit goes only when this changes.
        var content = ""
        var editedAt = Date.distantPast
        /// An edit waiting for the card's message, or for its turn.
        var owed: PhoneMessage?
        var numbers: [Int] = []
        var paused = false
        /// No more edits: the turn ended, or the session went quiet or away.
        var done = false
        /// The card gave way to the message about its turn's end.
        var retired = false
    }
    private var cards: [String: Card] = [:]

    /// Where finishing each session's work is on the phone (#618).
    private struct Finishing {
        /// Which look or tap it is from: one that ends later than a newer is dropped.
        var serial: Int
        var work: SessionFinish.Status
        var message: Int64?
        var numbers: [Int] = []
        /// A button was tapped and is at work.
        var busy = false
        /// When GitHub is asked again, while its checks run.
        var lookAt: Date?
        /// What "Send" gives the agent, as it was shown.
        var prompt = ""
    }
    private var finishing: [String: Finishing] = [:]
    private var cardFlush: DispatchWorkItem?
    /// At most one edit of a card this often.
    static let cardInterval: TimeInterval = 4
    /// Where messages go after Write was tapped, until another session is picked.
    private var writeTarget: String?
    /// Messages typed while it wasn't clear where they go, by number.
    private var waitingTexts: [Int: String] = [:]
    /// Photos that wait with their caption for the person to pick a session.
    private var waitingPictures: [Int: [URL]] = [:]
    /// Photos on their way, as Telegram's file ids, with where they go.
    private struct Photos {
        var files: [String]
        var caption = ""
        let replyTo: Int64?
        let thread: Int64?
        var ids: [Int64] = []
        var isBare: Bool { caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    /// An album the phone is still sending: its photos arrive one update each.
    private var albums: [String: Photos] = [:]
    private var albumFlush: [String: DispatchWorkItem] = [:]
    /// Threads made this run, and when: one gone right after it was made
    /// means the bot can't keep threads, so no more are made this run.
    private var madeAt: [String: Date] = [:]
    /// When the bot was last asked whether it has threads on.
    private var threadsCheckedAt: Date?
    private var nextText = 0
    /// A session being started from the phone: its folder, then its agent, then its prompt.
    private struct Starting {
        let folder: ClaudeRecentFolder
        var provider: ClaudeSessionProvider?
        var prompt: Int64?
        /// The thread the prompt was asked for in: a plain message there is the prompt.
        var thread: Int64?
        var since = Date()
        /// The model and effort were offered (#497): they start it. An agent
        /// that offers none starts as New session last did.
        var picked = false
    }
    private var starting: Starting?
    /// New session's model and effort steps (#497), kept across /new so an
    /// older message's buttons never pick from a newer list.
    private var newSteps = PhonePickSteps()
    /// /model (#497): the session whose model is being picked, and how it
    /// takes one; `modelSteps` holds what was offered and picked.
    private struct Choosing {
        let session: String
        let change: ClaudeSessionService.ModelChange
    }
    private var choosing: Choosing?
    private var modelSteps = PhonePickSteps()
    /// /mode (#497): the latest buttons' step and the session they're for.
    private var modeStep = 0
    private var modeSession: String?
    /// /resume (#497): the rows offered, the one picked, how it comes back,
    /// and the prompt asked for when it needs one.
    private struct Resuming {
        let rows: [RecentSessions.Row]
        var step: Int
        var row: RecentSessions.Row?
        var background = false
        var prompt: Int64?
        var thread: Int64?
        var since = Date()
    }
    private var resuming: Resuming?
    private var resumeStep = 0

    private var startFolders: [ClaudeRecentFolder] = []
    private var commandsSet = false
    /// Each session's place in the chat: its thread, and whether its figure was shown.
    private var topics: [String: PhoneTopicRecord]
    /// The thread the message or tap being handled came from; answers go back there.
    private var hereThread: Int64?

    /// What of a session's chat went to its thread: the newest entry looked
    /// at, and the last one sent with its message, which the turn's end
    /// takes the place of when it carries the same words.
    private struct Spoken {
        var last: Int
        var sentEntry: Int?
        var sentMessage: Int64?
        /// The newest entry while it may still grow (Codex streams into it).
        var watching: Int?
        var watchedText = ""
        var watchedSince = Date()
        /// When the last turn's end went: words written before it that the
        /// transcript gives only now came with the end, or not at all.
        var closedAt: Date?
    }
    private var spoken: [String: Spoken] = [:]
    /// What each session runs on the way, in its thread, by session.
    private var steps: [String: PhoneSteps] = [:]
    /// The next look an edit of the steps waits for, and when.
    private var stepsCheck: DispatchWorkItem?
    private var stepsCheckAt: Date?
    /// The pictures each session's turn sent already, by session.
    private var pictured: [String: PhoneTurnPictures] = [:]
    private var spokenCheck: DispatchWorkItem?
    /// Ends seen before the transcript caught up with their last words, and since when.
    private var endsWaiting: [String: Date] = [:]
    /// Sessions working in their own thread while the person is away: the
    /// thread shows "typing…" meanwhile.
    private var typing: Set<String> = []
    private var typingTimer: Timer?
    /// Threads asked for already for sessions that work while the person is away.
    private var placing: Set<String> = []
    /// A photo sent without words waits a moment for the words that come after it.
    private struct Held {
        let mark: UUID
        let photos: Photos
    }
    private var held: Held?
    /// Photos being fetched: what came after them waits, in order, so
    /// nothing overtakes them.
    private struct Fetching {
        let mark: UUID
        var queued: [() -> Void] = []
    }
    private var fetching: Fetching?
    /// A voice note being fetched and heard: what came after it waits, in
    /// order, so nothing overtakes its words. Commands don't wait: they
    /// carry nothing for a session.
    private struct Hearing {
        let mark: UUID
        var queued: [[String: Any]] = []
    }
    private var hearing: Hearing?
    /// Until when the read loop's current wait may take; past it the loop is
    /// stuck (a request lost across sleep) and starts again.
    private var pollDeadline: Date?

    private init(channel: PhoneChannel) {
        self.channel = channel
        log = Logger(subsystem: "com.openbar.app", category: channel.kind == .telegram ? "phone-approvals" : "phone-discord")
        settings = PhoneSettings.load(keys: channel.keys)
        topics = PhoneTopicRecord.load(keys: channel.keys)
    }

    /// What Settings and the phone are told on this channel.
    private var texts: PhoneChannelText { channel.text }

    /// The keychain had no token for a bot kept from before.
    private var tokenMissing = false

    /// The bot can't send at all: its token is gone from the keychain or
    /// refused, or the chat won't take its messages (blocked, a permission
    /// missing). Discord's webhook speaks again meanwhile; with Message
    /// Content Intent off the bot still sends.
    var cannotSend: Bool {
        tokenMissing || problem == texts.revoked || problem == texts.blocked
            || problem == texts.problem(PhoneProblem.missingAccess)
    }

    /// The person can be reached: switched on, a token, a linked chat.
    private var active: Bool { running && settings.enabled && token != nil && link != nil }
    /// Updates are read while linked, and while a code waits to be sent.
    private var listens: Bool { running && token != nil && (active || linking != nil) }

    // MARK: Lifecycle

    /// Starts with the Sessions section.
    func start() {
        guard !running else { return }
        running = true
        startedAt = Date()
        ends = PhoneEnds(since: startedAt)
        settings = PhoneSettings.load(keys: channel.keys)
        link = PhoneLink.load(keys: channel.keys)
        bot = UserDefaults.standard.string(forKey: channel.keys.bot)
        // A bot kept from before counts too: its token was accepted, and "Link a phone" needs it.
        if token == nil, link != nil || settings.enabled || bot != nil { loadToken() }
        ClaudeSessionService.shared.$sessions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.settingsChanged() } }
            .store(in: &subscriptions)
        // A step taken on the Mac, or through the other bot (#618).
        NotificationCenter.default.publisher(for: SessionFinishCalls.changed)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    for (id, entry) in self.finishing where !entry.busy { self.finishLook(id, .elsewhere) }
                }
            }
            .store(in: &subscriptions)
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().publisher(for: Notification.Name(name))
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }
                .store(in: &subscriptions)
        }
        // Away comes without an event: input just stops. A look now and then
        // sends what waits once the minutes have passed.
        // Settings written from outside the app (an import) are read then too.
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.settingsChanged()
                self?.sync()
                self?.checkPoll()
            }
        }
        // A request open when the Mac went to sleep can stay open for good
        // after it wakes: reading starts again at once.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.restartPoll("the Mac woke") } }
            .store(in: &subscriptions)
        log.notice("phone approvals started: enabled \(self.settings.enabled, privacy: .public), linked \(self.link != nil, privacy: .public)")
        listen()
        sync()
    }

    /// Reads the bot's token off the main thread: the keychain may ask the
    /// person first (an app whose signature changed), and the island must
    /// not freeze while it does.
    private func loadToken() {
        #if OPENBAR_DEVELOPMENT
        // Development builds only: a stand-in bot's token for tests against
        // a stand-in Bot API, which never reaches the keychain.
        if let test = ProcessInfo.processInfo.environment[channel.testTokenVariable], channel.validToken(test) {
            return tokenLoaded(test)
        }
        #endif
        let name = channel.tokenName
        Task.detached(priority: .utility) { [weak self] in
            let token = KeychainSecret.read(name)
            await self?.tokenLoaded(token)
        }
    }

    private func tokenLoaded(_ token: String?) {
        guard let token else {
            tokenMissing = self.token == nil
            // Asked for by "Link a phone" and not in the keychain: say so instead of doing nothing.
            if linkWhenReady { linkWhenReady = false; problem = PhoneApprovalStrings.tokenUnreadable }
            return
        }
        guard self.token == nil else { return }
        tokenMissing = false
        self.token = token
        api = channel.transport(token: token)
        log.notice("phone approvals: the bot's token is ready")
        checkThreads()
        if link != nil { setCommands() }
        if linkWhenReady {
            linkWhenReady = false
            startLinking()
        }
        listen()
        sync()
    }

    /// Stops with the Sessions section; messages already sent stay as they are.
    func stop() {
        guard running else { return }
        running = false
        subscriptions.removeAll()
        timer?.invalidate()
        timer = nil
        poll?.cancel()
        poll = nil
        pollDeadline = nil
        typingTimer?.invalidate()
        typingTimer = nil
        ends.reset()
    }

    private func settingsChanged() {
        let next = PhoneSettings.load(keys: channel.keys)
        guard next != settings else { return }
        let wasActive = active
        settings = next
        if !active, wasActive { ends.reset() }
        listen()
        sync()
    }

    // MARK: Settings actions

    /// Checks a token BotFather (or Discord's Developer Portal) gave and
    /// keeps it in the keychain.
    func useToken(_ raw: String) async {
        let token = channel.cleanToken(raw)
        guard channel.validToken(token) else {
            problem = texts.invalidToken
            return
        }
        checking = true
        defer { checking = false }
        let api = channel.transport(token: token)
        do {
            let me = try await api.call("getMe") as? [String: Any]
            guard let name = me?["username"] as? String, !name.isEmpty else { throw TelegramAPI.Failure.unauthorized }
            let item = channel.tokenName
            let label = texts.keychainLabel
            let saved = await Task.detached(priority: .userInitiated) {
                KeychainSecret.write(token, item, label: label)
            }.value
            guard saved else {
                problem = PhoneApprovalStrings.keychainFailed
                return
            }
            self.api?.close()
            self.api = api
            self.token = token
            tokenMissing = false
            if bot != name {
                // Another bot: the old one's threads aren't in this chat.
                topics = [:]
                PhoneTopicRecord.save(topics, keys: channel.keys)
            }
            bot = name
            threads = me?["has_topics_enabled"] as? Bool ?? false
            if let me { learn(me) }
            UserDefaults.standard.set(name, forKey: channel.keys.bot)
            problem = nil
            startLinking()
        } catch {
            api.close()
            problem = (error as? TelegramAPI.Failure) == .network ? texts.offline : texts.invalidToken
        }
    }

    /// A new one-time code; the bot links the chat that sends it.
    func startLinking() {
        guard link == nil else { return }
        // The token may still be on its way from the keychain.
        guard token != nil else {
            linkWhenReady = true
            loadToken()
            return
        }
        linking = Linking(code: PhoneLinkCode.make(), expires: Date().addingTimeInterval(PhoneLinkCode.validFor))
        problem = nil
        listen()
    }

    func cancelLinking() {
        linking = nil
        listen()
    }

    var linkURL: String? {
        guard let bot, let linking else { return nil }
        return channel.link(bot: bot, code: linking.code)
    }

    /// Discord: the link that adds the bot to a server.
    var inviteURL: URL? {
        app.flatMap(PhoneChannel.discordInvite(app:)).flatMap(URL.init(string:))
    }

    /// Unlinks the phone and forgets the bot: nothing more is sent or read.
    func unlink() {
        poll?.cancel()
        poll = nil
        outbox.removeAll()
        owed = [:]
        api?.close()
        api = nil
        token = nil
        let name = channel.tokenName
        Task.detached(priority: .userInitiated) { KeychainSecret.delete(name) }
        PhoneLink.clear(keys: channel.keys)
        UserDefaults.standard.set(false, forKey: channel.keys.enabled)
        link = nil
        bot = nil
        app = nil
        members = nil
        linking = nil
        problem = nil
        sent = [:]
        actions = [:]
        messageSessions = [:]
        messageOrder = []
        ends.reset()
        cards = [:]
        finishing = [:]
        writeTarget = nil
        waitingTexts = [:]
        starting = nil
        resuming = nil
        newSteps.reset()
        choosing = nil
        modelSteps.reset()
        commandsSet = false
        topics = [:]
        threads = false
        waitingPictures = [:]
        albums = [:]
        albumFlush.values.forEach { $0.cancel() }
        albumFlush = [:]
        madeAt = [:]
        threadsCheckedAt = nil
        spoken = [:]
        steps = [:]
        stepsCheck?.cancel()
        stepsCheck = nil
        stepsCheckAt = nil
        pictured = [:]
        typing = []
        typingTimer?.invalidate()
        typingTimer = nil
        placing = []
        held = nil
        fetching = nil
        hearing = nil
    }

    func sendTest() {
        guard let link else { return }
        let keyboard = numbered(PhoneMessages.testButtons, key: "test").keyboard
        enqueue { [self] in
            _ = try? await call("sendMessage", message(chat: link.chat, text: PhoneMessages.test, buttons: keyboard))
        }
    }

    // MARK: Reading updates

    private func listen(resuming: Bool = false) {
        if !listens {
            poll?.cancel()
            poll = nil
            pollDeadline = nil
            return
        }
        guard poll == nil, let api else { return }
        pollGeneration += 1
        let generation = pollGeneration
        poll = Task { [weak self] in
            var backoff: TimeInterval = 2
            // Taps and messages sent while nothing listened (Openbar closed,
            // or phone approvals switched off) are dropped, never acted on later.
            // Started again after a stall, what came meanwhile is still for us.
            var drained = resuming
            while !Task.isCancelled {
                // Threads, and Discord's linked chat, asked again until the
                // bot answers once: a start before the network was up couldn't.
                if let self, self.threadsCheckedAt == nil, self.token != nil { await self.refreshThreads() }
                if !drained {
                    guard let self, self.listens else { break }
                    do {
                        self.pollDeadline = Date().addingTimeInterval(50)
                        let last = try await api.call("getUpdates", ["offset": -1, "timeout": 0])
                        if let id = (last as? [[String: Any]])?.last.flatMap({ Self.int($0["update_id"]) }) {
                            self.offset = max(self.offset, id + 1)
                        }
                        drained = true
                    } catch TelegramAPI.Failure.unauthorized {
                        self.problem = self.texts.revoked
                        break
                    } catch TelegramAPI.Failure.problem(let code) {
                        // Set up wrong on the channel's side: said now, tried again in a while.
                        self.problem = self.texts.problem(code)
                        guard !Task.isCancelled else { break }
                        self.pollDeadline = Date().addingTimeInterval(60)
                        try? await Task.sleep(for: .seconds(30))
                        continue
                    } catch {
                        guard !Task.isCancelled else { break }
                        self.pollDeadline = Date().addingTimeInterval(backoff + 30)
                        try? await Task.sleep(for: .seconds(backoff))
                        backoff = min(backoff * 2, 60)
                        continue
                    }
                }
                guard let self, self.listens else { break }
                do {
                    self.pollDeadline = Date().addingTimeInterval(95)
                    let result = try await api.call("getUpdates", ["offset": self.offset, "timeout": 50,
                                                                   "allowed_updates": ["message", "callback_query"]], timeout: 65)
                    guard !Task.isCancelled else { break }
                    backoff = 2
                    if self.problem == self.texts.offline || self.problem == self.texts.conflict
                        || self.problem == self.texts.problem(PhoneProblem.intentOff) { self.problem = nil }
                    for update in result as? [[String: Any]] ?? [] {
                        if let id = Self.int(update["update_id"]) { self.offset = max(self.offset, id + 1) }
                        self.handle(update)
                    }
                } catch TelegramAPI.Failure.unauthorized {
                    self.log.error("the bot's token was refused")
                    self.problem = self.texts.revoked
                    break
                } catch TelegramAPI.Failure.conflict {
                    self.problem = self.texts.conflict
                    self.pollDeadline = Date().addingTimeInterval(60)
                    try? await Task.sleep(for: .seconds(30))
                } catch TelegramAPI.Failure.problem(let code) {
                    // Set up wrong on the channel's side (Discord's Message
                    // Content Intent off, say): Settings tells how to fix it.
                    self.log.error("the channel reports a problem: \(code, privacy: .public)")
                    self.problem = self.texts.problem(code)
                    self.pollDeadline = Date().addingTimeInterval(60)
                    try? await Task.sleep(for: .seconds(30))
                } catch TelegramAPI.Failure.tooMany(let wait) {
                    self.pollDeadline = Date().addingTimeInterval(wait + 30)
                    try? await Task.sleep(for: .seconds(wait))
                } catch {
                    guard !Task.isCancelled else { break }
                    self.log.error("reading updates failed: \(String(describing: error), privacy: .public)")
                    if (error as? TelegramAPI.Failure) == .network { self.problem = self.texts.offline }
                    self.pollDeadline = Date().addingTimeInterval(backoff + 30)
                    try? await Task.sleep(for: .seconds(backoff))
                    backoff = min(backoff * 2, 60)
                }
            }
            if let self, self.pollGeneration == generation {
                self.poll = nil
                self.pollDeadline = nil
            }
        }
    }

    /// The read loop missed its deadline: it's stuck, and starts again.
    private func checkPoll() {
        guard poll != nil, let pollDeadline, Date() > pollDeadline else { return }
        restartPoll("reading updates stalled")
    }

    private func restartPoll(_ why: String) {
        guard listens, poll != nil else { return }
        log.notice("phone approvals: \(why, privacy: .public); reading updates again")
        poll?.cancel()
        poll = nil
        pollDeadline = nil
        listen(resuming: true)
    }

    private func handle(_ update: [String: Any]) {
        if let message = update["message"] as? [String: Any] {
            handleMessage(message)
        } else if let query = update["callback_query"] as? [String: Any] {
            handleTap(query)
        }
    }

    private func handleMessage(_ message: [String: Any]) {
        guard let chat = message["chat"] as? [String: Any], chat["type"] as? String == "private",
              let chatID = Self.int(chat["id"]), let from = message["from"] as? [String: Any],
              let userID = Self.int(from["id"]), from["is_bot"] as? Bool != true else { return }
        let text = message["text"] as? String ?? ""
        if var linking, link == nil {
            guard let code = PhoneLinkCode.code(in: text) else { return }
            // A server channel's message not to the bot (Discord marks it): the
            // right code still links, any other word that looks like a code is
            // someone else's and no try at all.
            guard PhoneLinkCode.counts(code, expected: linking.code, addressed: message["addressed"] as? Bool) else { return }
            if Date() > linking.expires {
                self.linking = nil
                problem = PhoneApprovalStrings.codeExpired
                listen()
            } else if code == linking.code {
                linked(PhoneLink(chat: chatID, user: userID, name: Self.name(from)))
            } else {
                linking.tries += 1
                if linking.tries >= PhoneLinkCode.tries {
                    self.linking = nil
                    problem = PhoneApprovalStrings.tooManyTries
                    listen()
                } else {
                    self.linking = linking
                }
                say(PhoneMessages.wrongCode, to: chatID)
            }
            return
        }
        // Anyone but the linked person, or a group, is not answered at all.
        guard active, let link, chatID == link.chat, userID == link.user else { return }
        // The linked person wrote (pressed Start, say): the bot isn't blocked any more.
        if problem == texts.blocked { problem = nil }
        // Nothing typed while Openbar was not running reaches a session later.
        let date = Date(timeIntervalSince1970: (message["date"] as? Double) ?? 0)
        guard date >= startedAt.addingTimeInterval(-120) else { return }
        // In a thread every message answers the thread's first one, the service
        // message that made it (its id isn't the thread's): that's the thread, not a reply.
        let reply = message["reply_to_message"] as? [String: Any]
        let replyTo = reply?["forum_topic_created"] == nil ? reply.flatMap { Self.int($0["message_id"]) } : nil
        let thread = message["is_topic_message"] as? Bool == true ? Self.int(message["message_thread_id"]) : nil
        let id = Self.int(message["message_id"])
        hereThread = thread
        defer { hereThread = nil }
        let picture = Self.picture(in: message)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if hearing != nil, PhoneVoice.waits(text, picture: picture != nil) {
            hearing?.queued.append(message)
            return
        }
        if fetching != nil {
            fetching?.queued.append { [weak self] in self?.handleMessage(message) }
            return
        }
        // Only words on their own: a file's caption is about the file.
        let typedWords = picture == nil && message["text"] is String && !trimmed.isEmpty && !trimmed.hasPrefix("/")
        let note = picture == nil ? message["voice"] as? [String: Any] : nil
        let album = message["media_group_id"] as? String
        // Photos waiting for their words: these are them, or they go alone first.
        var photos: Photos?
        if picture == nil || album.map({ albums[$0] == nil }) ?? true {
            for waiting in waitingPhotos() {
                if photos == nil, waiting.isBare, waiting.thread == thread, typedWords || note != nil {
                    photos = waiting
                } else {
                    send(waiting)
                }
            }
        }
        if fetching != nil {
            // Those first: this waits behind them, about the photos before it or on its own.
            return handle(message, after: photos)
        }
        if typedWords, var photos {
            photos.caption = text
            if let id { photos.ids.append(id) }
            return send(photos)
        }
        if let picture {
            let caption = message["caption"] as? String ?? ""
            let photo = Photos(files: [picture], caption: caption, replyTo: replyTo, thread: thread, ids: id.map { [$0] } ?? [])
            if let album { return collect(photo, album: album) }
            return photo.isBare && id != nil ? hold(photo) : send(photo)
        }
        if let note {
            return heard(note, replyTo: replyTo, thread: thread, id: id, photos: photos)
        }
        if ["document", "video", "animation", "audio", "voice", "video_note"].contains(where: { message[$0] != nil }) {
            return say(PhoneMessages.notPicture, to: link.chat)
        }
        typed(text, replyTo: replyTo == thread ? nil : replyTo, thread: thread, ids: id.map { [$0] } ?? [])
    }

    private func linked(_ link: PhoneLink) {
        link.save(keys: channel.keys)
        self.link = link
        linking = nil
        problem = nil
        UserDefaults.standard.set(true, forKey: channel.keys.enabled)
        settings = PhoneSettings.load(keys: channel.keys)
        ends.reset()
        say(PhoneMessages.linked(computer: Self.computerName), to: link.chat)
        // Discord learns the linked chat when asked about itself: whether it
        // can have threads, and who to add to them.
        if channel.kind == .discord { checkThreads() }
        setCommands()
        listen()
        sync()
    }

    /// The commands Telegram lists under the message field, once a run.
    private func setCommands() {
        guard !commandsSet, api != nil else { return }
        commandsSet = true
        enqueue { [self] in
            _ = try? await call("setMyCommands", ["commands": PhoneMessages.commands,
                                                 "scope": ["type": "all_private_chats"]])
        }
    }

    /// A voice note: fetched, heard on this Mac, its words shown back where
    /// it was sent and on their way as if typed there.
    private func heard(_ note: [String: Any], replyTo: Int64?, thread: Int64?, id: Int64?, photos: Photos?) {
        guard let link, let api else { return }
        // With no words to come, the photos before it go without.
        func refuse(_ why: String) {
            say(why, to: link.chat, thread: thread)
            if let photos { send(photos) }
        }
        switch PhoneVoice.gate(note) {
        case .tooLong: return refuse(PhoneMessages.voiceTooLong)
        case .notOgg: return refuse(PhoneMessages.voiceUnreadable)
        case .fetch: break
        }
        guard let fileID = note["file_id"] as? String else { return refuse(PhoneMessages.voiceUnreadable) }
        let language = PhoneVoiceHearing.localeIdentifier()
        let mark = UUID()
        hearing = Hearing(mark: mark)
        // Should fetching hang past the recognizer's own limit, what waits behind it goes anyway.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hearingLimit) { [weak self] in
            MainActor.assumeIsolated {
                self?.finishHearing(mark) { refuse(PhoneMessages.voiceFailed) }
            }
        }
        Task { [weak self] in
            var words = ""
            var said: String?
            if let file = try? await api.call("getFile", ["file_id": fileID]) as? [String: Any],
               let path = file["file_path"] as? String, let data = try? await api.download(path) {
                do {
                    words = try await PhoneVoiceHearing.words(in: data, locale: language)
                } catch let failure as PhoneVoiceHearing.Failure {
                    said = Self.saying(failure)
                } catch {
                    said = PhoneMessages.voiceFailed
                }
            } else {
                said = PhoneMessages.voiceUnreadable
            }
            guard let self else { return }
            self.finishHearing(mark) {
                // Unlinked, or linked elsewhere, meanwhile: nothing goes.
                guard self.active, let now = self.link, now.chat == link.chat else { return }
                if let said { return refuse(said) }
                let (text, cut) = PhoneVoice.spoken(words)
                guard !text.isEmpty else { return refuse(PhoneMessages.voiceEmpty) }
                self.say(PhoneVoice.echo(text, cut: cut), to: link.chat, thread: thread)
                if var photos {
                    // Said about the photos sent just before it: one message.
                    photos.caption = text
                    if let id { photos.ids.append(id) }
                    return self.send(photos, spoken: true)
                }
                self.hereThread = thread
                defer { self.hereThread = nil }
                self.typed(text, replyTo: replyTo == thread ? nil : replyTo, thread: thread, ids: id.map { [$0] } ?? [],
                           spoken: true)
            }
        }
    }

    /// How long a voice note may hold what came after it: the recognizer's
    /// own limit, and a minute to fetch it.
    private static let hearingLimit: TimeInterval = 240

    /// The voice note `mark` is done: its words (or why none) go, then what
    /// waited behind it, in order. Nothing when another took its place.
    private func finishHearing(_ mark: UUID, _ deliver: () -> Void) {
        guard let done = hearing, done.mark == mark else { return }
        hearing = nil
        deliver()
        done.queued.forEach { handleMessage($0) }
    }

    private static func saying(_ failure: PhoneVoiceHearing.Failure) -> String {
        switch failure {
        case .unreadable: return PhoneMessages.voiceUnreadable
        case .tooLong: return PhoneMessages.voiceTooLong
        case .notAllowed: return PhoneMessages.voiceNotAllowed
        case .dictationOff: return PhoneMessages.voiceDictationOff
        case .language(let name): return PhoneMessages.voiceLanguage(name)
        case .failed: return PhoneMessages.voiceFailed
        }
    }

    /// Text the linked person typed: their own answer to a question, or a
    /// reply into a session. A voice note's words (`spoken`) and a photo's
    /// (`caption`) are never a command.
    private func typed(_ raw: String, replyTo: Int64?, thread: Int64? = nil, pictures: [URL] = [], ids: [Int64] = [],
                       spoken: Bool = false, caption: Bool = false) {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(spoken ? PhoneVoice.spokenLimit : 4000))
        guard !text.isEmpty || !pictures.isEmpty, let link else { return }
        if pictures.isEmpty, !spoken, !caption, text.hasPrefix("/") {
            let command = text.dropFirst().prefix { !$0.isWhitespace && $0 != "@" }.lowercased()
            switch command {
            case "start": say(PhoneMessages.linked(computer: Self.computerName), to: link.chat)
            case "help": say(PhoneMessages.help, to: link.chat)
            case "sessions": listSessions()
            case "new": startNew()
            case "screen": screen()
            case "stop":
                let owner = thread.flatMap { thread in topics.first(where: { $0.value.thread == thread })?.key }
                guard let session = ClaudeSessionService.shared.sessions.first(where: { $0.id == owner }) else {
                    return say(PhoneMessages.stopWhere, to: link.chat)
                }
                stopTurn(session)
            case "model":
                // In a session's thread, or replying to one of its messages.
                let owner = thread.flatMap { thread in topics.first(where: { $0.value.thread == thread })?.key }
                    ?? replyTo.flatMap { messageSessions[$0] }
                guard let session = ClaudeSessionService.shared.sessions.first(where: { $0.id == owner }) else {
                    return say(PhoneMessages.modelWhere, to: link.chat)
                }
                chooseModel(session)
            case "diff":
                // In a session's thread, or replying to one of its messages.
                let owner = thread.flatMap { thread in topics.first(where: { $0.value.thread == thread })?.key }
                    ?? replyTo.flatMap { messageSessions[$0] }
                guard let session = ClaudeSessionService.shared.sessions.first(where: { $0.id == owner }) else {
                    return say(PhoneDiff.whereTo, to: link.chat)
                }
                showDiff(session)
            case "mode":
                guard let session = owned(thread: thread, replyTo: replyTo) else {
                    return say(PhoneMessages.modeWhere, to: link.chat)
                }
                chooseMode(session)
            case "compact":
                guard let session = owned(thread: thread, replyTo: replyTo) else {
                    return say(PhoneMessages.compactWhere, to: link.chat)
                }
                compactSession(session)
            case "usage": usage()
            case "resume": listRecent()
            default: say(PhoneMessages.help, to: link.chat)
            }
            return
        }
        let service = ClaudeSessionService.shared
        // The prompt of a session being started from the phone: words,
        // pictures, or both (#597).
        if var starting, starting.provider != nil, let prompt = starting.prompt,
           replyTo == prompt || (replyTo == nil && thread == starting.thread && Date().timeIntervalSince(starting.since) < 600) {
            starting.prompt = nil
            self.starting = nil
            return start(starting, prompt: text, pictures: pictures)
        }
        // The prompt a session resumed from the phone goes on with (#497).
        if let resuming, let row = resuming.row, let prompt = resuming.prompt,
           replyTo == prompt || (replyTo == nil && thread == resuming.thread && Date().timeIntervalSince(resuming.since) < 600) {
            self.resuming = nil
            return resume(row, background: resuming.background, prompt: text, pictures: pictures)
        }
        if pictures.isEmpty, let replyTo, let key = sent.first(where: { $0.value.message == replyTo })?.key, var entry = sent[key],
           !entry.settled, !entry.answering,
           let ask = service.sessions.first(where: { $0.id == entry.session })?.ask(entry.request), ask.asksQuestions {
            return answerTyped(text, key: key, entry: entry, ask: ask)
        }
        let target: String?
        let owner = thread.flatMap { thread in topics.first(where: { $0.value.thread == thread })?.key }
        if pictures.isEmpty, replyTo == nil, let owner,
           let (key, entry) = Self.openFirst(sent, of: owner, in: service.sessions),
           let ask = service.sessions.first(where: { $0.id == owner })?.ask(entry.request) {
            // Written in the thread of a session that waits on the person: an
            // answer to its question, or not yet, while it asks to be allowed.
            guard ask.asksQuestions else { return say(PhoneMessages.answerAbove, to: link.chat) }
            return answerTyped(text, key: key, entry: entry, ask: ask)
        }
        if let replyTo, let session = messageSessions[replyTo] {
            // A reply to a session's message goes there, whatever thread it's in.
            target = PhoneReplyTarget.session(replyingTo: session, sessions: service.sessions)
        } else if let owner {
            // Written in a session's thread: it goes to that session, or nowhere once it's gone.
            guard service.sessions.contains(where: { $0.id == owner }) else { return say(PhoneMessages.noSession, to: link.chat) }
            target = PhoneReplyTarget.session(replyingTo: owner, sessions: service.sessions)
        } else if replyTo != nil {
            // A reply to a message about no session, such as a prompt no longer waited for.
            return say(PhoneMessages.unknownReply, to: link.chat)
        } else if let writeTarget, service.sessions.contains(where: { $0.id == writeTarget }) {
            target = writeTarget
        } else {
            target = PhoneReplyTarget.session(replyingTo: nil, sessions: service.sessions)
        }
        guard let target, let session = service.sessions.first(where: { $0.id == target }) else {
            // Several could take it: the person picks, and the text waits.
            let open = Self.reachable(service.sessions)
            guard replyTo == nil, !open.isEmpty else { return say(PhoneMessages.noSession, to: link.chat) }
            return askWhich(text, among: open, pictures: pictures)
        }
        deliver(text, to: session, pictures: pictures, ids: ids)
    }

    /// What a session waits on, for words written in its thread: a question
    /// before a request to be allowed, then the oldest.
    private static func openFirst(_ sent: [String: Sent], of owner: String,
                                  in sessions: [ClaudeSession]) -> (key: String, value: Sent)? {
        let session = sessions.first { $0.id == owner }
        let open = sent.filter { $0.value.session == owner && !$0.value.settled && !$0.value.answering }
        return open.min { a, b in
            let qa = session?.ask(a.value.request)?.asksQuestions == true
            let qb = session?.ask(b.value.request)?.asksQuestions == true
            return qa != qb ? qa : a.value.serial < b.value.serial
        }.map { ($0.key, $0.value) }
    }

    /// Typed words as the answer to the first question still open.
    private func answerTyped(_ text: String, key: String, entry: Sent, ask: ClaudePermission) {
        guard let link else { return }
        var entry = entry
        let open = ask.questions.indices.first { entry.picked[$0]?.isEmpty != false && entry.typed[$0] == nil } ?? 0
        entry.typed[open] = text
        sent[key] = entry
        if let answers = PhoneMessages.answers(ask, picked: entry.picked, typed: entry.typed) {
            answer(key, .answer(answers), outcome: .answered(Self.labels(answers, ask)))
        } else {
            say(PhoneApprovalStrings.pickTheRest, to: link.chat)
        }
    }

    /// Stops a session's turn and says how it went, where it was asked.
    private func stopTurn(_ session: ClaudeSession) {
        guard let link else { return }
        let name = ClaudeSessionService.shared.displayName(session)
        let thread = hereThread
        ClaudeSessionService.shared.stop(session.id) { [weak self] refusal in
            MainActor.assumeIsolated {
                self?.say(refusal.map { PhoneMessages.stopRefused($0, name: name) } ?? PhoneMessages.stopped(name), to: link.chat,
                          thread: thread)
            }
        }
    }

    private func deliver(_ text: String, to session: ClaudeSession, pictures: [URL] = [], ids: [Int64] = []) {
        guard let link else { return }
        let service = ClaudeSessionService.shared
        let name = service.displayName(session)
        let thread = hereThread
        var text = text
        var images: [URL]?
        if !pictures.isEmpty {
            if session.host.remoteAlias != nil {
                // The pictures are on this computer; a session on another can't open them.
                return say(PhoneMessages.replyFailed(.unreachable, name: name), to: link.chat)
            }
            if Self.takesPictures(session) {
                images = Array(pictures.prefix(ClaudeImageAttachments.limit))
            } else {
                // Agents that take text only get the pictures' paths, to open themselves.
                let paths = pictures.map(\.path).joined(separator: "\n")
                text = text.isEmpty ? paths : text + "\n\n" + paths
                images = []
            }
        }
        // Written in the session's own thread: a 👍 on the person's message
        // says it arrived, as in any chat.
        let own = thread != nil && topics[session.id]?.thread == thread && !ids.isEmpty
        // The agent hears that the phone gets the pictures it names only while it does.
        let hinted = PhoneHint.goes(hideCode: settings.hideCode,
                                    previews: UserDefaults.standard.bool(forKey: DefaultsKey.notchSessionsContentPreview),
                                    remote: session.host.remoteAlias != nil)
        service.send(text, to: session, images: images, hinted: hinted) { [weak self] failure in
            MainActor.assumeIsolated {
                let said = failure.map { PhoneMessages.replyFailed($0, name: name) }
                    ?? (pictures.isEmpty ? PhoneMessages.sent(to: name) : PhoneMessages.sentWithPictures(to: name, count: pictures.count))
                if failure == nil, own {
                    self?.react(ids, otherwise: said, thread: thread)
                } else {
                    self?.say(said, to: link.chat, thread: thread)
                }
            }
        }
    }

    /// A 👍 on the person's messages; the words instead when Telegram refuses it.
    private func react(_ ids: [Int64], otherwise text: String, thread: Int64?) {
        guard let link else { return }
        enqueue { [self] in
            var reacted = true
            for id in ids {
                do {
                    _ = try await call("setMessageReaction", ["chat_id": link.chat, "message_id": id,
                                                              "reaction": [["type": "emoji", "emoji": "👍"]]])
                } catch {
                    reacted = false
                }
            }
            if !reacted { _ = try? await call("sendMessage", message(chat: link.chat, text: text, buttons: [], thread: thread)) }
        }
    }

    /// Whether a reply can carry pictures: Claude Code and Codex on this
    /// computer read them; agents heard through hooks or plugins, and Cline,
    /// take text only.
    private static func takesPictures(_ session: ClaudeSession) -> Bool {
        !session.heardThroughHooks && !session.provider.reportsThroughPlugin && session.provider != .kimi
            && session.provider != .cline
    }

    /// The sessions a typed message could reach, as the list shows them.
    private static func reachable(_ sessions: [ClaudeSession]) -> [ClaudeSession] {
        sessions.filter { $0.id != ClaudeSessionSample.id && !$0.isHidden && NotchClaudeSessionsSupport.repliesReach($0) }
    }

    /// Asks where a message goes, one button a session; the text waits.
    private func askWhich(_ text: String, among sessions: [ClaudeSession], pictures: [URL] = []) {
        guard let link else { return }
        nextText += 1
        let number = nextText
        waitingTexts[number] = text
        waitingPictures[number] = pictures.isEmpty ? nil : pictures
        if waitingTexts.count > 20, let oldest = waitingTexts.keys.min() { waitingTexts[oldest] = nil }
        waitingPictures = waitingPictures.filter { waitingTexts[$0.key] != nil }
        let service = ClaudeSessionService.shared
        let thread = hereThread
        var keyboard: [[[String: Any]]] = []
        for session in sessions.prefix(8) {
            let title = "\(session.provider.displayName) · \(service.displayName(session))"
            keyboard += numbered([[PhoneButton(title: title, action: .deliver(number))]], key: Self.sessionKey(session.id)).keyboard
        }
        enqueue { [self] in
            _ = try? await call("sendMessage", message(chat: link.chat, text: PhoneMessages.whichOne, buttons: keyboard, thread: thread))
        }
    }

    // MARK: Commands

    /// /sessions: what each one does, with Write and Stop.
    private func listSessions() {
        guard let link else { return }
        let service = ClaudeSessionService.shared
        let shown = service.sessions.filter { $0.id != ClaudeSessionSample.id && !$0.isHidden && $0.ended == nil }.prefix(12)
        let named = shown.map { ($0, service.displayName($0)) }
        let text = PhoneMessages.sessionList(Array(named), computer: Self.computerName, hideCode: settings.hideCode)
        var keyboard: [[[String: Any]]] = []
        for (index, session) in shown.enumerated() {
            var row: [PhoneButton] = []
            if NotchClaudeSessionsSupport.repliesReach(session) {
                row.append(PhoneButton(title: "\(index + 1). Write", action: .write))
            }
            if session.canStop, session.phase.isWorking {
                row.append(PhoneButton(title: "\(index + 1). Stop", action: .stop))
            }
            if !row.isEmpty { keyboard += numbered([row], key: Self.sessionKey(session.id)).keyboard }
        }
        let thread = hereThread
        enqueue { [self] in
            if let result = try? await call("sendMessage", message(chat: link.chat, text: text, buttons: keyboard, thread: thread)) as? [String: Any],
               let id = Self.int(result["message_id"]), shown.count == 1, let only = shown.first {
                remember(id, session: only.id)
            }
        }
    }

    /// /new: a folder the island has started sessions in, then the agent, then the prompt.
    private func startNew() {
        guard let link else { return }
        let thread = hereThread
        ClaudeSessionService.shared.recentFolders { [weak self] found in
            MainActor.assumeIsolated {
                guard let self else { return }
                let folders = Array(found.sorted { ($0.used ?? .distantPast) > ($1.used ?? .distantPast) }.prefix(8))
                self.startFolders = folders
                self.starting = nil
                self.resuming = nil
                guard !folders.isEmpty else { return self.say(PhoneMessages.newNoFolders, to: link.chat, thread: thread) }
                let rows = folders.enumerated().map { [PhoneButton(title: $0.element.name, action: .newIn($0.offset))] }
                let keyboard = self.numbered(rows, key: "new").keyboard
                self.enqueue { [self] in
                    _ = try? await self.call("sendMessage", self.message(chat: link.chat, text: PhoneMessages.newWhere,
                                                                          buttons: keyboard, thread: thread))
                }
            }
        }
    }

    /// The agents New session can start here, the folder's last one first.
    private func startableAgents(for folder: ClaudeRecentFolder) -> [ClaudeSessionProvider] {
        let service = ClaudeSessionService.shared
        var agents: [ClaudeSessionProvider] = []
        if service.canStartSessions { agents.append(.claude) }
        if service.canStartCodex { agents.append(.codex) }
        agents += ClaudeSessionProvider.allCases.filter { $0 != .claude && $0 != .codex && service.startableAgents.contains($0) }
        if let last = NewSessionChoiceStore.load(folder.path)?.agent.flatMap(ClaudeSessionProvider.init(rawValue:)),
           let at = agents.firstIndex(of: last) {
            agents.insert(agents.remove(at: at), at: 0)
        }
        return agents
    }

    private func pickedFolder(_ index: Int) {
        guard let link, startFolders.indices.contains(index) else { return }
        let folder = startFolders[index]
        let agents = startableAgents(for: folder)
        guard !agents.isEmpty else { return say(PhoneMessages.newNoAgents, to: link.chat) }
        starting = Starting(folder: folder)
        // An earlier /resume's prompt isn't waited for any more.
        resuming = nil
        newSteps.reset()
        let rows = stride(from: 0, to: agents.count, by: 2).map { at in
            agents[at..<min(at + 2, agents.count)].map { PhoneButton(title: $0.displayName, action: .newWith($0)) }
        }
        let keyboard = numbered(rows, key: "new").keyboard
        let thread = hereThread
        enqueue { [self] in
            _ = try? await call("sendMessage", message(chat: link.chat, text: PhoneMessages.newWhich(folder: folder.name),
                                                       buttons: keyboard, thread: thread))
        }
    }

    /// New session: the agent picked, so its model is asked for, when it
    /// offers a choice of models (#497), else the prompt.
    private func pickedAgent(_ provider: ClaudeSessionProvider) {
        guard var starting else { return }
        starting.provider = provider
        starting.thread = hereThread
        starting.picked = false
        self.starting = starting
        // The buttons of the agent picked before stop answering.
        newSteps.reset()
        let asked = newSteps.step
        let thread = hereThread
        let folder = starting.folder
        let configHome = provider == .claude ? (NewSessionChoiceStore.load(folder.path)?.account ?? folder.configHome) : nil
        ClaudeSessionService.shared.phoneModels(provider, configHome: configHome) { [weak self] models in
            MainActor.assumeIsolated {
                guard let self, self.starting?.provider == provider, self.newSteps.step == asked else { return }
                self.hereThread = thread
                defer { self.hereThread = nil }
                guard models.count > 1 else { return self.askPrompt() }
                self.starting?.picked = true
                let step = self.newSteps.offer(models)
                let last = NewSessionChoiceStore.lastModel(agent: provider.rawValue, path: folder.path)
                let buttons = PhonePicks.models(models, last: last).map {
                    PhoneButton(title: $0.title, action: .newModel(step: step, index: $0.index))
                }
                self.ask(PhoneMessages.whichModel(for: provider.displayName), buttons: buttons, key: "new")
            }
        }
    }

    /// New session: the model picked, so its effort is asked for, when it
    /// takes one, else the prompt. False for a tap on an older step's button.
    private func pickedModel(_ index: Int, step: Int) -> Bool {
        guard let starting, let provider = starting.provider, starting.picked,
              let model = newSteps.pickModel(index, step: step) else { return false }
        guard !model.efforts.isEmpty else {
            askPrompt()
            return true
        }
        let last = NewSessionChoiceStore.lastEffort(agent: provider.rawValue, model: model.key, path: starting.folder.path)
        let efforts = PhonePicks.efforts(model, last: last)
        let next = newSteps.offerEfforts(efforts.map(\.id))
        ask(PhoneMessages.whichEffort(for: PhonePicks.title(model)),
            buttons: efforts.map { PhoneButton(title: $0.title, action: .newEffort(step: next, effort: $0.id)) }, key: "new")
        return true
    }

    /// False for a tap on an older step's button.
    private func pickedEffort(_ effort: String, step: Int) -> Bool {
        guard starting?.picked == true, newSteps.pickEffort(effort, step: step) else { return false }
        askPrompt()
        return true
    }

    /// New session's last step: the prompt, as a reply.
    private func askPrompt() {
        guard let link, let starting, let provider = starting.provider else { return }
        let model = starting.picked ? newSteps.model : nil
        let agent = ([provider.displayName] + [model.map { PhonePicks.summary($0, effort: newSteps.effort) }].compactMap { $0 })
            .joined(separator: " · ")
        let text = PhoneMessages.newPrompt(agent: agent, folder: starting.folder.name)
        let thread = hereThread
        enqueue { [self] in
            var body = message(chat: link.chat, text: text, buttons: [], thread: thread)
            body["reply_markup"] = ["force_reply": true, "input_field_placeholder": "Prompt"]
            guard let result = try? await call("sendMessage", body) as? [String: Any], let id = Self.int(result["message_id"]),
                  var current = self.starting, current.provider == provider else { return }
            current.prompt = id
            self.starting = current
        }
    }

    /// A question with buttons, two a row, where the message or tap being
    /// handled came from.
    private func ask(_ text: String, buttons: [PhoneButton], key: String) {
        guard let link else { return }
        let rows = stride(from: 0, to: buttons.count, by: 2).map { Array(buttons[$0..<min($0 + 2, buttons.count)]) }
        let keyboard = numbered(rows, key: key).keyboard
        let thread = hereThread
        enqueue { [self] in
            _ = try? await call("sendMessage", message(chat: link.chat, text: text, buttons: keyboard, thread: thread))
        }
    }

    /// Starts the session the way the island's New session would in that
    /// folder: its last account, model, effort and background choice, or
    /// the model and effort picked on the phone, kept as the folder's last,
    /// and with the pictures sent with its prompt (#597).
    private func start(_ starting: Starting, prompt: String, pictures: [URL] = []) {
        guard let link, let provider = starting.provider else { return }
        let service = ClaudeSessionService.shared
        let folder = starting.folder
        let choices = NewSessionChoiceStore.load(folder.path)
        let pickedModel = starting.picked ? newSteps.model : nil
        let pickedEffort = newSteps.effort
        let modelKey = pickedModel?.key ?? choices?.models?[provider.rawValue] ?? ""
        let model = modelKey.isEmpty ? nil : modelKey
        let effortKey = NewSessionChoices.effortKey(agent: provider.rawValue, model: modelKey)
        let effortPicked = pickedModel == nil ? choices?.efforts?[effortKey] : pickedEffort
        let effort = effortPicked.flatMap { $0.isEmpty ? nil : $0 }
        let background = (choices?.background ?? false)
            && (provider == .codex || (provider == .claude && service.backgroundAvailable))
        let configHome = provider == .claude ? (choices?.account ?? folder.configHome) : folder.configHome
        let thread = hereThread
        let picked = pickedModel.map { model in (key: model.key, effort: model.efforts.isEmpty ? nil : pickedEffort ?? "") }
        service.startSession(in: folder.path, configHome: configHome, prompt: prompt,
                             images: Array(pictures.prefix(ClaudeImageAttachments.limit)), background: background,
                             provider: provider, model: model, effort: effort) { [weak self] problem in
            MainActor.assumeIsolated {
                if problem == nil, let picked {
                    NewSessionChoiceStore.remember(agent: provider.rawValue, model: picked.key, effort: picked.effort, for: folder.path)
                }
                self?.say(problem.map(PhoneMessages.newFailed)
                          ?? PhoneMessages.newStarted(agent: provider.displayName, folder: folder.name), to: link.chat,
                          thread: thread)
            }
        }
    }

    // MARK: /model (#497)

    /// /model in a session's thread, or replying to one of its messages:
    /// its models, then their efforts, for its next turns. A Claude Code
    /// session at work says so at once: it takes a model between turns.
    private func chooseModel(_ session: ClaudeSession) {
        guard let link else { return }
        let service = ClaudeSessionService.shared
        let name = service.displayName(session)
        let thread = hereThread
        // A /model shown before stops answering.
        modelSteps.reset()
        choosing = nil
        let asked = modelSteps.step
        service.modelChange(of: session) { [weak self] change in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let change else { return self.say(PhoneMessages.modelCant(name), to: link.chat, thread: thread) }
                service.modelRefusal(of: session) { [weak self] refusal in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if let refusal { return self.say(PhoneMessages.modelRefused(refusal, name: name), to: link.chat, thread: thread) }
                        let configHome = session.provider == .claude ? session.account : nil
                        service.phoneModels(session.provider, configHome: configHome) { [weak self] models in
                            MainActor.assumeIsolated {
                                guard let self, self.modelSteps.step == asked else { return }
                                self.hereThread = thread
                                defer { self.hereThread = nil }
                                // Codex's thread settings keep a model and a level, never "the default".
                                let withDefault = change == .claude
                                let current = PhonePicks.current(models, running: session.model,
                                                                 named: session.model.map { NewSessionModels.claudeName($0) })
                                let picks = PhonePicks.models(models, last: current, withDefault: withDefault)
                                guard !picks.isEmpty else { return self.say(PhoneMessages.modelsNone, to: link.chat, thread: thread) }
                                self.choosing = Choosing(session: session.id, change: change)
                                let step = self.modelSteps.offer(models)
                                self.ask(PhoneMessages.whichModel(for: name),
                                         buttons: picks.map { PhoneButton(title: $0.title, action: .model(step: step, index: $0.index)) },
                                         key: Self.sessionKey(session.id))
                            }
                        }
                    }
                }
            }
        }
    }

    /// /model: the model picked; its effort next, when it takes one. False
    /// for a tap on an older message.
    private func choseModel(_ index: Int, step: Int, session: ClaudeSession) -> Bool {
        guard let choosing, choosing.session == session.id,
              let model = modelSteps.pickModel(index, step: step) else { return false }
        let withDefault = choosing.change == .claude
        let efforts = PhonePicks.efforts(model, last: session.effort, withDefault: withDefault)
        // A model that takes no effort has nothing to pick.
        guard !model.efforts.isEmpty, !efforts.isEmpty else {
            changeModel(session, model: model, effort: nil)
            return true
        }
        let next = modelSteps.offerEfforts(efforts.map(\.id))
        ask(PhoneMessages.whichEffort(for: PhonePicks.title(model)),
            buttons: efforts.map { PhoneButton(title: $0.title, action: .effort(step: next, effort: $0.id)) },
            key: Self.sessionKey(session.id))
        return true
    }

    /// /model: the effort picked, so the session switches. False for a tap
    /// on an older message.
    private func choseEffort(_ effort: String, step: Int, session: ClaudeSession) -> Bool {
        guard choosing?.session == session.id, modelSteps.pickEffort(effort, step: step),
              let model = modelSteps.model else { return false }
        changeModel(session, model: model, effort: effort)
        return true
    }

    /// Switches the session, and says how it went where it was asked: a
    /// Claude Code session counts as switched once its transcript says so.
    private func changeModel(_ session: ClaudeSession, model: NewSessionModel, effort: String?) {
        guard let link else { return }
        choosing = nil
        modelSteps.reset()
        let thread = hereThread
        let name = ClaudeSessionService.shared.displayName(session)
        ClaudeSessionService.shared.changeModel(session, model: model.id, effort: effort,
                                                expected: PhonePicks.name(model)) { [weak self] result in
            MainActor.assumeIsolated {
                let said: String
                switch result {
                case .switched: said = PhoneMessages.modelSet(name, to: PhonePicks.summary(model, effort: effort))
                case .modelOnly: said = PhoneMessages.modelOnly(name, to: PhonePicks.title(model))
                case .unchanged: said = PhoneMessages.modelUnchanged(name)
                case .refused(let refusal): said = PhoneMessages.modelRefused(refusal, name: name)
                }
                self?.say(said, to: link.chat, thread: thread)
            }
        }
    }

    // MARK: /mode, /compact, /usage and /resume (#497)

    /// The session a command is for: the thread it was written in, or the
    /// message it replies to.
    private func owned(thread: Int64?, replyTo: Int64?) -> ClaudeSession? {
        let owner = thread.flatMap { thread in topics.first(where: { $0.value.thread == thread })?.key }
            ?? replyTo.flatMap { messageSessions[$0] }
        return ClaudeSessionService.shared.sessions.first { $0.id == owner }
    }

    /// /mode: the modes the session can take from here, as buttons. A
    /// Claude Code session at work says so at once: it takes one between turns.
    private func chooseMode(_ session: ClaudeSession) {
        guard let link else { return }
        let service = ClaudeSessionService.shared
        let name = service.displayName(session)
        let thread = hereThread
        modeStep += 1
        modeSession = nil
        let step = modeStep
        service.modeChange(of: session) { [weak self] change in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let change else { return self.say(PhoneMessages.modeCant(name), to: link.chat, thread: thread) }
                service.modelRefusal(of: session) { [weak self] refusal in
                    MainActor.assumeIsolated {
                        guard let self, self.modeStep == step else { return }
                        if let refusal { return self.say(PhoneMessages.modeRefused(refusal, name: name), to: link.chat, thread: thread) }
                        var cycles: Bool?
                        if case .claude(let value) = change { cycles = value }
                        let modes = PhoneModeSwitch.offered(claudeCycles: cycles, codex: change == .codex)
                        guard !modes.isEmpty else { return self.say(PhoneMessages.modeCant(name), to: link.chat, thread: thread) }
                        self.modeSession = session.id
                        self.hereThread = thread
                        defer { self.hereThread = nil }
                        self.ask(PhoneMessages.whichMode(for: name),
                                 buttons: modes.map { PhoneButton(title: $0.title(codex: change == .codex), action: .mode(step: step, mode: $0)) },
                                 key: Self.sessionKey(session.id))
                    }
                }
            }
        }
    }

    /// /mode: the mode picked, so the session switches. False for a tap on
    /// an older message.
    private func choseMode(_ mode: PhoneMode, step: Int, session: ClaudeSession) -> Bool {
        guard let link, step == modeStep, modeSession == session.id else { return false }
        modeStep += 1
        modeSession = nil
        let thread = hereThread
        let name = ClaudeSessionService.shared.displayName(session)
        let codex = session.provider == .codex
        ClaudeSessionService.shared.changeMode(session, to: mode) { [weak self] result in
            MainActor.assumeIsolated {
                let said: String
                switch result {
                case .switched: said = PhoneMessages.modeSet(name, to: mode, nextTurn: codex)
                case .already: said = PhoneMessages.modeAlready(name, mode)
                case .unchanged: said = PhoneMessages.modeUnchanged(name)
                case .refused(let refusal): said = PhoneMessages.modeRefused(refusal, name: name)
                case .stopped(let footer): said = PhoneMessages.modeStopped(name, at: footer, target: mode)
                case .lost: said = PhoneMessages.modeLost(name)
                }
                self?.say(said, to: link.chat, thread: thread)
            }
        }
        return true
    }

    /// /compact: the island's Compact, from the phone.
    private func compactSession(_ session: ClaudeSession) {
        guard let link else { return }
        let service = ClaudeSessionService.shared
        let name = service.displayName(session)
        let thread = hereThread
        service.modelChange(of: session) { [weak self] change in
            MainActor.assumeIsolated {
                guard change != nil else { self?.say(PhoneMessages.compactCant(name), to: link.chat, thread: thread); return }
                service.phoneCompact(session) { [weak self] refusal in
                    MainActor.assumeIsolated {
                        self?.say(refusal.map { PhoneMessages.compactRefused($0, name: name) } ?? PhoneMessages.compacting(name),
                                  to: link.chat, thread: thread)
                    }
                }
            }
        }
    }

    /// /usage: the plan limits the island read last, as used or as left as
    /// the island shows them. Nothing is asked of the agents.
    private func usage() {
        guard let link else { return }
        let reading = AgentUsageService.shared
        let snapshot = reading.snapshot
        let accounts = ClaudeSessionService.shared.accounts
        let user = FileManager.default.homeDirectoryForCurrentUser
        func name(of account: String) -> String {
            accounts.first { $0.id == account }?.name ?? ClaudeAccounts.name(for: account, home: user)
        }
        func windows(_ limits: AgentLimits) -> [PhoneUsageWindow] {
            limits.windows.map {
                PhoneUsageWindow(kind: PhoneUsageWindow.Kind(rawValue: $0.kind.rawValue) ?? .other, minutes: $0.minutes,
                                 scope: $0.scope, usedPercent: $0.usedPercent, resetsAt: $0.resetsAt ?? $0.estimatedResetsAt,
                                 name: PhoneUsageWindow.name($0))
            }
        }
        var entries: [PhoneUsageEntry] = []
        let several = !reading.claudeAccounts.isEmpty
        for (provider, agent) in [(AgentProvider.claude, "Claude"), (.codex, "Codex"), (.grok, "Grok")] {
            guard let limits = snapshot.limits[provider] else { continue }
            let account = provider == .claude && several ? reading.claudeAccountID.map(name(of:)) : nil
            entries.append(PhoneUsageEntry(agent: agent, account: account, plan: snapshot.plans[provider]?.name,
                                           observedAt: limits.observedAt, windows: windows(limits)))
        }
        for (id, state) in reading.claudeAccounts.sorted(by: { name(of: $0.key) < name(of: $1.key) }) {
            guard let limits = state.limits else { continue }
            entries.append(PhoneUsageEntry(agent: "Claude", account: name(of: id), plan: state.plan?.name,
                                           observedAt: limits.observedAt, windows: windows(limits)))
        }
        for state in CodexProfileLimitsService.shared.states {
            guard let limits = state.limits else { continue }
            entries.append(PhoneUsageEntry(agent: "Codex", account: state.profile.name, plan: state.plan,
                                           observedAt: limits.observedAt, windows: windows(limits)))
        }
        // The rule the reading runs by: the AI section, or Sessions' plan limits, is on.
        let reads = NotchAgentSupport.isEnabled() || NotchSessionLimitsSupport.isEnabled()
        say(PhoneUsage.message(entries, now: Date(), used: NotchAgentSupport.limitDisplay() == .used, reads: reads),
            to: link.chat)
    }

    /// /resume: what Recent lists, newest first, as the island shows it,
    /// read again first: the island may not have looked since sessions ended.
    private func listRecent() {
        let thread = hereThread
        ClaudeSessionService.shared.refreshRecent { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hereThread = thread
                defer { self.hereThread = nil }
                self.offerRecent()
            }
        }
    }

    private func offerRecent() {
        guard let link else { return }
        let service = ClaudeSessionService.shared
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: DefaultsKey.notchSessionsRecentEnabled) as? Bool ?? true
        let rows = enabled
            ? Array(RecentSessions.visible(service.recent, hidden: defaults.string(forKey: DefaultsKey.notchSessionsRecentHidden) ?? "",
                                           clearedAt: defaults.double(forKey: DefaultsKey.notchSessionsRecentClearedAt))
                .prefix(PhoneResume.limit))
            : []
        resumeStep += 1
        starting = nil
        guard !rows.isEmpty else {
            resuming = nil
            return say(PhoneMessages.resumeNone, to: link.chat)
        }
        resuming = Resuming(rows: rows, step: resumeStep)
        let now = Date()
        let names = rows.map { RecentSessions.name($0, custom: nil, now: now) }
        let lines = rows.indices.map { PhoneResume.line($0, agent: rows[$0].provider.displayName, name: names[$0], project: rows[$0].project) }
        let step = resumeStep
        let buttons = rows.indices.map { [PhoneButton(title: PhoneResume.button($0, name: names[$0]), action: .resume(step: step, index: $0))] }
        let keyboard = numbered(buttons, key: "resume").keyboard
        let text = ([PhoneMessages.resumeWhich] + lines).joined(separator: "\n")
        let thread = hereThread
        enqueue { [self] in
            _ = try? await call("sendMessage", message(chat: link.chat, text: text, buttons: keyboard, thread: thread))
        }
    }

    /// /resume: the row picked; how it comes back next. False for a tap on
    /// an older message.
    private func pickedResume(_ index: Int, step: Int) -> Bool {
        guard var resuming, resuming.step == step, resuming.row == nil, resuming.rows.indices.contains(index) else { return false }
        let row = resuming.rows[index]
        resumeStep += 1
        resuming.step = resumeStep
        resuming.row = row
        self.resuming = resuming
        let background = row.agent == .claude ? ClaudeSessionService.shared.backgroundAvailable : row.canBackground
        var buttons: [PhoneButton] = []
        if background { buttons.append(PhoneButton(title: PhoneMessages.resumeBackground, action: .resumeHow(step: resumeStep, background: true))) }
        buttons.append(PhoneButton(title: PhoneMessages.resumeTerminal, action: .resumeHow(step: resumeStep, background: false)))
        ask(PhoneMessages.resumeHow(RecentSessions.name(row, custom: nil, now: Date())), buttons: buttons, key: "resume")
        return true
    }

    /// /resume: how it comes back picked; the prompt next when it needs one.
    private func pickedResumeHow(_ background: Bool, step: Int) -> Bool {
        guard let link, var resuming, resuming.step == step, let row = resuming.row, resuming.prompt == nil else { return false }
        resumeStep += 1
        resuming.step = resumeStep
        resuming.background = background
        guard PhoneResume.needsPrompt(codex: row.agent == .codex, background: background) else {
            self.resuming = nil
            resume(row, background: background, prompt: nil)
            return true
        }
        resuming.thread = hereThread
        resuming.since = Date()
        self.resuming = resuming
        let text = PhoneMessages.resumePrompt(RecentSessions.name(row, custom: nil, now: Date()))
        let thread = hereThread
        let asked = resumeStep
        enqueue { [self] in
            var body = message(chat: link.chat, text: text, buttons: [], thread: thread)
            body["reply_markup"] = ["force_reply": true, "input_field_placeholder": "Prompt"]
            guard let result = try? await call("sendMessage", body) as? [String: Any], let id = Self.int(result["message_id"]),
                  var current = self.resuming, current.step == asked else { return }
            current.prompt = id
            self.resuming = current
        }
        return true
    }

    private func resume(_ row: RecentSessions.Row, background: Bool, prompt: String?, pictures: [URL] = []) {
        guard let link else { return }
        let thread = hereThread
        let name = RecentSessions.name(row, custom: nil, now: Date())
        ClaudeSessionService.shared.resumeRecent(row, mode: background ? .background : .terminal, place: .keep,
                                                 prompt: prompt, images: Array(pictures.prefix(ClaudeImageAttachments.limit))) { [weak self] problem in
            MainActor.assumeIsolated {
                self?.say(problem.map(PhoneMessages.resumeFailed) ?? PhoneMessages.resumed(name, background: background),
                          to: link.chat, thread: thread)
            }
        }
    }

    private func handleTap(_ query: [String: Any]) {
        guard let id = query["id"] as? String, let link,
              let from = query["from"] as? [String: Any], Self.int(from["id"]) == link.user,
              let message = query["message"] as? [String: Any],
              let chat = message["chat"] as? [String: Any], Self.int(chat["id"]) == link.chat else { return }
        guard let data = query["data"] as? String, let tap = PhoneCallback.parse(data) else { return reply(to: id) }
        guard tap.run == run else { return reply(to: id, PhoneMessages.earlierRun) }
        hereThread = message["is_topic_message"] as? Bool == true ? Self.int(message["message_thread_id"]) : nil
        defer { hereThread = nil }
        if active, let found = actions[tap.number], command(found.action, key: found.key, query: id) { return }
        guard active, let found = actions[tap.number], var entry = sent[found.key], !entry.settled, !entry.answering,
              let session = ClaudeSessionService.shared.sessions.first(where: { $0.id == entry.session }),
              let ask = session.ask(entry.request) else { return reply(to: id, PhoneMessages.settled) }
        reply(to: id)
        let key = found.key
        switch found.action {
        case .allow:
            answer(key, .allow, outcome: PhoneMessages.isPlan(ask) ? .planApproved(nil) : .allowed)
        case .always:
            if session.codexServer {
                answer(key, .allow, autoAllowTurn: true, outcome: .always)
            } else {
                answer(key, .allowAlways, outcome: .always)
            }
        case .deny:
            answer(key, .deny, outcome: .denied)
        case .keepPlanning:
            answer(key, .deny, outcome: .keptPlanning)
        case .skip:
            answer(key, .deny, outcome: .skipped)
        case .approvePlan(let mode):
            answer(key, mode.map { .approvePlan($0) } ?? .allow, outcome: .planApproved(mode.map(PhoneMessages.planLabel)))
        case .pick(let q, let o):
            guard ask.questions.indices.contains(q) else { return }
            if PhoneMessages.answersOnTap(ask) {
                guard let answers = PhoneMessages.answers(ask, picked: [q: [o]]) else { return }
                answer(key, .answer(answers), outcome: .answered(Self.labels(answers, ask)))
                return
            }
            var chosen = entry.picked[q] ?? []
            if ask.questions[q].multiSelect {
                if chosen.contains(o) { chosen.remove(o) } else { chosen.insert(o) }
            } else {
                chosen = [o]
                entry.typed[q] = nil
            }
            entry.picked[q] = chosen
            sent[key] = entry
            redraw(key, ask: ask, session: session)
        case .send:
            guard let answers = PhoneMessages.answers(ask, picked: entry.picked, typed: entry.typed) else { return }
            answer(key, .answer(answers), outcome: .answered(Self.labels(answers, ask)))
        case .write, .stop, .deliver, .newIn, .newWith, .newModel, .newEffort, .model, .effort, .mode, .resume,
             .resumeHow, .finish, .test:
            // Not a request's: `command` took it.
            return
        }
    }

    /// A button that isn't a request's: a card's, a list's, New session's or
    /// the test's. False for a request's button.
    private func command(_ action: PhoneAction, key: String, query: String) -> Bool {
        guard let link else { return false }
        let service = ClaudeSessionService.shared
        let session = Self.session(of: key).flatMap { id in service.sessions.first { $0.id == id } }
        switch action {
        case .write:
            guard let session, NotchClaudeSessionsSupport.repliesReach(session) else {
                reply(to: query, PhoneMessages.cantWrite)
                return true
            }
            reply(to: query)
            writeTarget = session.id
            let id = session.id
            let text = PhoneMessages.writing(to: service.displayName(session))
            let thread = hereThread
            enqueue { [self] in
                var body = message(chat: link.chat, text: text, buttons: [], thread: thread)
                body["reply_markup"] = ["force_reply": true, "input_field_placeholder": "Message"]
                if let result = try? await call("sendMessage", body) as? [String: Any], let message = Self.int(result["message_id"]) {
                    remember(message, session: id)
                }
            }
        case .stop:
            guard let session else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
            stopTurn(session)
        case .deliver(let number):
            guard let session, let text = waitingTexts.removeValue(forKey: number) else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
            writeTarget = session.id
            deliver(text, to: session, pictures: waitingPictures.removeValue(forKey: number) ?? [])
        case .newIn(let index):
            reply(to: query)
            pickedFolder(index)
        case .newWith(let provider):
            reply(to: query)
            pickedAgent(provider)
        case .newModel(let step, let index):
            guard pickedModel(index, step: step) else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
        case .newEffort(let step, let effort):
            guard pickedEffort(effort, step: step) else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
        case .model(let step, let index):
            guard let session, choseModel(index, step: step, session: session) else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
        case .effort(let step, let effort):
            guard let session, choseEffort(effort, step: step, session: session) else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
        case .mode(let step, let mode):
            guard let session, choseMode(mode, step: step, session: session) else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
        case .resume(let step, let index):
            guard pickedResume(index, step: step) else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
        case .resumeHow(let step, let background):
            guard pickedResumeHow(background, step: step) else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
        case .finish(let take):
            guard let session, finishing[session.id]?.busy == false else {
                reply(to: query, PhoneMessages.settled)
                return true
            }
            reply(to: query)
            finishTap(take, session)
        case .test(let allow):
            reply(to: query, PhoneMessages.testAnswered(allow: allow))
        default:
            return false
        }
        return true
    }

    /// Answers the request as the island would, and tells on the phone how it went.
    private func answer(_ key: String, _ decision: ClaudeHookMessage.Decision, autoAllowTurn: Bool = false, outcome: PhoneOutcome) {
        guard var entry = sent[key] else { return }
        entry.answering = true
        sent[key] = entry
        ClaudeSessionService.shared.decide(entry.session, request: entry.request, decision, revision: entry.revision,
                                           autoAllowTurn: autoAllowTurn, origin: .phone) { [weak self] answered in
            MainActor.assumeIsolated {
                guard let self, var entry = self.sent[key] else { return }
                entry.answering = false
                self.sent[key] = entry
                if answered {
                    self.log.info("answered a request from the phone")
                    self.settle(key, outcome)
                } else {
                    let changed = ClaudeSessionService.shared.sessions.first { $0.id == entry.session }?.ask(entry.request)
                        .map { Self.revision($0) != entry.revision } ?? false
                    self.settle(key, changed ? .changed : .failed)
                }
            }
        }
    }

    // MARK: Sending

    /// Looks at what waits and sends, updates or settles messages.
    func sync() {
        guard active else { return }
        // The first look since listening began again marks when: nothing
        // from before then goes, however late it shows (#497).
        ends.look(at: Date())
        let service = ClaudeSessionService.shared
        // A session kept as ended (#440) is gone here: its thread closes as before.
        let sessions = service.sessions.filter { $0.id != ClaudeSessionSample.id && $0.ended == nil }
        var live: [String: (session: ClaudeSession, ask: ClaudePermission)] = [:]
        for session in sessions where !service.autoAllowed.contains(session.id) {
            for ask in session.asks { live[Self.key(session.id, ask.requestID)] = (session, ask) }
        }
        for (key, entry) in sent where !entry.answering {
            if let now = live[key] {
                if !entry.settled, Self.revision(now.ask) != entry.revision {
                    // The same request now says something else: the old
                    // message stops, and a new one goes out below.
                    settle(key, .changed)
                    sent[key] = nil
                }
            } else {
                if !entry.settled { settle(key, .ended(entry.request, in: sessions.first { $0.id == entry.session })) }
                sent[key] = nil
            }
        }
        let away = PhoneAway.sends(settings, locked: Self.locked(), idle: Self.idle())
        var fresh = false
        if away {
            for (key, item) in live where sent[key] == nil {
                let event = AwayEvent.of(item.ask)
                guard settings.events.contains(event) else { continue }
                let delivery = PhoneAway.delivery(item.session, event: event)
                guard delivery != .skip else { continue }
                // A moment first, for what the island answers by itself.
                if Date().timeIntervalSince(item.ask.since) < 1.5 { fresh = true; continue }
                // What it said before asking comes first, as in a chat.
                speakPending(item.session, except: nil)
                send(item.ask, of: item.session, key: key, silent: delivery == .silent)
            }
        }
        if fresh { scheduleResync() }
        // Ends seen when the bridge starts, or while the person was here,
        // are never sent later, nor any from before it started.
        var current: Set<String> = []
        for session in sessions {
            guard let ending = NotchSessionWaitingSound.terminal(session) else { continue }
            let id = Self.endKey(session, ending)
            let final = Self.finalWords(session)
            let news = ends.isNew(id, endedAt: ending.at)
            if news, away, mirrors(session), final != nil, final?.entry == nil {
                // The Stop hook told the last words before the transcript did: up
                // to 2 s for it, so what the agent wrote on the way comes first.
                let since = endsWaiting[id] ?? Date()
                endsWaiting[id] = since
                if Date().timeIntervalSince(since) < 2 {
                    scheduleResync(after: 0.5)
                    continue
                }
            }
            endsWaiting[id] = nil
            current.insert(id)
            guard news, away, let event = AwayEvent.of(ending.kind) else { continue }
            // Those last words may have gone already, while the session still worked.
            let finalSent = final?.entry != nil && spoken[session.id]?.sentEntry == final?.entry
            // What it wrote on the way and wasn't sent yet goes first, quietly.
            speakPending(session, except: final?.entry)
            // The words the turn ended on are the end's to carry: mirroring stops short of them.
            if var record = spoken[session.id] {
                record.last = max(record.last, final?.entry ?? 0, session.chat.last?.id ?? 0)
                record.closedAt = Date()
                record.watching = nil
                spoken[session.id] = record
            }
            guard settings.events.contains(event), PhoneAway.delivery(session, event: event) != .skip else {
                // Ends not wanted: in the session's thread its last words
                // still come, quietly, and the turn's pictures after them.
                if mirrors(session) {
                    let words = finalSent ? nil : final
                    speak(words?.text ?? "", of: session.id, entry: words?.entry, silent: true, pictures: PictureSource(session))
                }
                continue
            }
            let delivery = PhoneAway.delivery(session, event: event)
            let message = PhoneMessages.ended(ending.kind, of: session, name: service.displayName(session), hideCode: settings.hideCode)
            let chat = PhoneMessages.chatEnded(ending.kind, last: final?.text, hideCode: settings.hideCode)
            // The turn's card gives way to the message about its end.
            if let card = cards[session.id], card.turn == Self.turn(of: session) { retire(session.id) }
            post(message, chat: chat, about: session.id, silent: delivery == .silent,
                 // Don't send code keeps the pictures home, and every file but a PDF.
                 pictures: PictureSource(session, hideCode: settings.hideCode), final: final?.entry)
            // Then where its work is, and the next step's buttons (#618).
            if event == .finished, session.host.remoteAlias == nil { finishLook(session.id, .turnEnded) }
        }
        // Continued after the limit (#511): once per reply, like an end.
        for session in sessions where session.id != ClaudeSessionSample.id {
            guard let resume = session.autoContinue, let key = resume.continuedKey else { continue }
            let id = "\(session.id)\u{2}\(key)"
            current.insert(id)
            guard ends.isNew(id, endedAt: nil), away, settings.events.contains(.continued) else { continue }
            let delivery = PhoneAway.delivery(session, event: .continued)
            guard delivery != .skip else { continue }
            let late = resume.late
            post(PhoneMessages.continued(session, name: service.displayName(session), late: late),
                 chat: PhoneMessage(text: PhoneMessages.continuedSummary(late: late)), about: session.id,
                 silent: delivery == .silent)
        }
        ends.looked(current)
        syncFinishing(sessions)
        syncCards(sessions, away: away)
        mirror(sessions, away: away)
        syncTyping(sessions, away: away)
    }

    // MARK: A session's thread as a chat

    /// A turn's end, as `ends` and `endsWaiting` keep it: one message a turn,
    /// as the turn's end time can still move a moment while the hooks and the
    /// transcript catch up.
    private static func endKey(_ session: ClaudeSession, _ ending: NotchSessionWaitingSound.Event) -> String {
        let turn = session.turnStarted.map { String($0.timeIntervalSince1970) } ?? ending.id
        return "\(session.id)\u{1}\(turn)"
    }

    /// The words a session's turn ended on. The Stop hook tells them before
    /// the transcript is read, so the last text leads; its chat entry is
    /// named when the chat has caught up. None for a Claude Code turn that
    /// said nothing of its own: the turn before's words aren't its answer.
    private static func finalWords(_ session: ClaudeSession) -> (text: String, entry: Int?)? {
        let last = session.chat.last(where: { $0.role == .assistant })
        let ownLast = last.flatMap { $0.at >= session.turnStarted ?? .distantPast ? $0 : nil }
        guard let text = session.turnText ?? ownLast?.text else { return nil }
        // Only this turn's entry: the same words in the turn before's aren't it.
        return (text, ownLast?.text == text ? ownLast?.id : nil)
    }

    /// Whether what a session writes goes to its thread now.
    private func mirrors(_ session: ClaudeSession) -> Bool {
        threads && settings.feed && !settings.hideCode && session.quiet == nil
    }

    /// Sends what each session wrote while the person is away, each reply as
    /// a message of its own in the session's thread, once it stopped growing.
    /// The reply a turn ends on is left to the end's message.
    private func mirror(_ sessions: [ClaudeSession], away: Bool) {
        let now = Date()
        var check: TimeInterval?
        for session in sessions {
            let newest = session.chat.last?.id ?? 0
            if away, mirrors(session), spoken[session.id] == nil {
                // First seen while away: what it wrote before listening began never comes.
                spoken[session.id] = Spoken(last: session.chat.last(where: { $0.at < ends.since })?.id ?? 0)
            }
            guard away, mirrors(session), var record = spoken[session.id] else {
                // Not now: what's there already never comes later, nor do
                // the steps it ran meanwhile.
                var record = spoken[session.id] ?? Spoken(last: newest)
                record.last = max(record.last, newest)
                record.watching = nil
                spoken[session.id] = record
                steps[session.id, default: PhoneSteps()].skip(session.timeline)
                flushSteps(session.id)
                continue
            }
            let going = session.phase.isActive || session.phase.isWaiting
            var said: [(text: String, entry: Int, at: Date)] = []
            for (index, entry) in session.chat.enumerated() where entry.role == .assistant && entry.id > record.last {
                let later = index < session.chat.count - 1
                // A turn's last words are its end's to carry, and so is what
                // came before an end already sent; what came before listening
                // began (a transcript read late) never goes.
                if !PhoneFeed.goes(entry, since: ends.since, closedAt: record.closedAt) {
                    record.last = entry.id
                    continue
                }
                // The turn just ended: its end comes with these words. A turn
                // stopped with Escape or /stop has no end message, so they go now.
                if !later && !going && NotchSessionWaitingSound.terminal(session) != nil { break }
                // Written: another follows it, or a tool started after it;
                // else once it stayed the same a while.
                var settled = later || session.timeline.contains { $0.started > entry.at }
                if !settled {
                    if record.watching == entry.id, record.watchedText == entry.text {
                        let waited = now.timeIntervalSince(record.watchedSince)
                        settled = waited >= 4
                        if !settled { check = min(check ?? .infinity, 4 - waited) }
                    } else {
                        record.watching = entry.id
                        record.watchedText = entry.text
                        record.watchedSince = now
                        check = min(check ?? .infinity, 4)
                    }
                }
                guard settled else { break }
                record.last = entry.id
                record.watching = nil
                record.sentEntry = entry.id
                record.sentMessage = nil
                said.append((entry.text, entry.id, entry.at))
            }
            spoken[session.id] = record
            tell(session, said)
        }
        // A session that goes and comes back (a remote host reconnecting) keeps
        // its record, so what was sent isn't sent again; the oldest go past 500.
        if spoken.count > 500 {
            let listed = Set(sessions.map(\.id))
            for key in spoken.keys where !listed.contains(key) {
                spoken[key] = nil
                if spoken.count <= 500 { break }
            }
        }
        // A session's pictures and steps go with its place.
        if pictured.count > spoken.count { pictured = pictured.filter { spoken[$0.key] != nil } }
        if steps.count > spoken.count { steps = steps.filter { spoken[$0.key] != nil } }
        if let check {
            spokenCheck?.cancel()
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.sync() } }
            spokenCheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.3, check + 0.1), execute: work)
        }
    }

    /// Sends at once what the session wrote and wasn't sent yet, before
    /// something that comes after it (a request, the turn's end).
    private func speakPending(_ session: ClaudeSession, except final: Int?) {
        guard mirrors(session), var record = spoken[session.id] else { return }
        var said: [(text: String, entry: Int, at: Date)] = []
        for entry in session.chat where entry.role == .assistant && entry.id > record.last {
            record.last = entry.id
            guard entry.id != final, PhoneFeed.goes(entry, since: ends.since, closedAt: record.closedAt) else { continue }
            record.sentEntry = entry.id
            record.sentMessage = nil
            said.append((entry.text, entry.id, entry.at))
        }
        record.watching = nil
        spoken[session.id] = record
        // The steps around those words go with them, all of them by now.
        tell(session, said)
    }

    /// What a session wrote on the way (`said`: each reply, its entry and
    /// when it was written) and the steps it ran around it, into its thread
    /// in the order they happened: the steps before each reply, the reply,
    /// then the steps since. Once its turn ended they stay as they are.
    private func tell(_ session: ClaudeSession, _ said: [(text: String, entry: Int, at: Date)]) {
        let id = session.id
        // Nothing from before listening began, an end that went, or this turn.
        let since = [ends.since, spoken[id]?.closedAt, session.turnStarted].compactMap { $0 }.max() ?? ends.since
        steps[id, default: PhoneSteps()].turn(session.turnStarted)
        for words in said {
            // The steps before the words, closed so they go now, above
            // them; those after them wait to go below them.
            steps[id]?.list(session.timeline, since: since, until: words.at)
            steps[id]?.close(at: words.at)
            flushSteps(id, openToo: false)
            speak(words.text, of: id, entry: words.entry, silent: true, pictures: PictureSource(session, words: words.text))
        }
        steps[id]?.list(session.timeline, since: since)
        // An end that waits for words the transcript owes sends the last
        // steps itself, once those words are there to go above them.
        let endWaits = NotchSessionWaitingSound.terminal(session).map { endsWaiting[Self.endKey(session, $0)] != nil } ?? false
        if !(session.phase.isActive || session.phase.isWaiting), !endWaits { steps[id]?.finish() }
        flushSteps(id)
    }

    /// Sends, edits and deletes what a session's steps owe its thread, and
    /// looks again when an edit waits.
    private func flushSteps(_ id: String, openToo: Bool = true) {
        guard let link, var record = steps[id] else { return }
        let (actions, due) = openToo ? record.flush(now: Date()) : record.flushAbove(now: Date())
        steps[id] = record
        for action in actions {
            switch action {
            case .send(let serial, let text):
                enqueue { [self] in
                    var sentID: Int64?
                    // Without its thread the one chat stays for what needs the person.
                    if let thread = await place(id) {
                        var body = message(chat: link.chat, text: text, buttons: [], thread: thread)
                        body["disable_notification"] = true
                        do {
                            if let result = try await call("sendMessage", body) as? [String: Any] {
                                sentID = Self.int(result["message_id"])
                            }
                        } catch TelegramAPI.Failure.refused(_, let reason) where Self.threadGone(reason) {
                            lostThread(id)
                        } catch {}
                    }
                    if let sentID { remember(sentID, session: id) }
                    steps[id]?.sent(serial, message: sentID)
                    // An edit owed meanwhile goes now, or once due.
                    flushSteps(id)
                }
            case .edit(let messageID, let text):
                enqueue { [self] in
                    var body = message(chat: link.chat, text: text, buttons: [])
                    body["message_id"] = messageID
                    _ = try? await call("editMessageText", body)
                }
            case .delete(let messageID):
                enqueue { [self] in await delete(messageID) }
            }
        }
        if let due { scheduleStepsCheck(at: due) }
    }

    /// Looks again by `due`, unless a look comes sooner anyway.
    private func scheduleStepsCheck(at due: Date) {
        if stepsCheck != nil, let at = stepsCheckAt, at <= due { return }
        stepsCheck?.cancel()
        stepsCheckAt = due
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.stepsCheck = nil
                self.stepsCheckAt = nil
                self.sync()
            }
        }
        stepsCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.2, due.timeIntervalSinceNow + 0.05), execute: work)
    }

    /// One of the agent's replies, into its session's thread, and the
    /// pictures it names right after it; nowhere when the session has no
    /// thread (the one chat stays for what needs the person).
    private func speak(_ text: String, of session: String, entry: Int?, silent: Bool, pictures: PictureSource? = nil) {
        guard let link else { return }
        let pictures = pictures?.namesAny == true ? pictures : nil
        let words = PhoneMessages.words(text)
        // A lone code fence renders to nothing, and Telegram refuses an empty
        // message: only its pictures go.
        let said = !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard said || pictures != nil else { return }
        enqueue { [self] in
            guard let thread = await place(session) else { return }
            if said {
                var body = message(chat: link.chat, text: words, buttons: [], thread: thread)
                body["disable_notification"] = silent
                do {
                    if let result = try await call("sendMessage", body) as? [String: Any], let id = Self.int(result["message_id"]) {
                        remember(id, session: session)
                        if let entry, spoken[session]?.sentEntry == entry { spoken[session]?.sentMessage = id }
                    }
                } catch TelegramAPI.Failure.refused(_, let reason) where Self.threadGone(reason) {
                    // Not sent: its pictures wait for the turn's end.
                    return lostThread(session)
                } catch {
                    return
                }
            }
            if let pictures { await sendPictures(of: pictures, session: session, chat: link.chat, thread: thread, silent: silent) }
        }
    }

    /// "typing…" in the threads of sessions at work while the person is away,
    /// renewed before Telegram lets it lapse.
    private func syncTyping(_ sessions: [ClaudeSession], away: Bool) {
        var working: Set<String> = []
        for session in sessions where away && threads && settings.feed && session.quiet == nil && session.phase.isWorking {
            if topics[session.id]?.thread != nil {
                working.insert(session.id)
            } else if !placing.contains(session.id) {
                // At work with no thread yet: its thread and figure come now.
                placing.insert(session.id)
                let id = session.id
                enqueue { [self] in _ = await place(id) }
            }
        }
        placing = placing.filter { id in topics[id]?.thread == nil && sessions.contains { $0.id == id } }
        let started = working.subtracting(typing)
        typing = working
        guard !typing.isEmpty else {
            typingTimer?.invalidate()
            typingTimer = nil
            return
        }
        if !started.isEmpty { sendTyping(started) }
        guard typingTimer == nil else { return }
        typingTimer = Timer.scheduledTimer(withTimeInterval: 4.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sendTyping(self.typing)
            }
        }
    }

    private func sendTyping(_ ids: Set<String>) {
        guard active, let api, let link else { return }
        for id in ids {
            guard let thread = topics[id]?.thread else { continue }
            Task { _ = try? await api.call("sendChatAction", ["chat_id": link.chat, "message_thread_id": thread, "action": "typing"]) }
        }
    }

    // MARK: Cards

    /// A turn's mark: when it started, or the session's own while none says.
    private static func turn(of session: ClaudeSession) -> String {
        session.turnStarted.map { String($0.timeIntervalSince1970) } ?? "session"
    }

    /// Starts, edits, pauses and closes the sessions' cards.
    private func syncCards(_ sessions: [ClaudeSession], away: Bool) {
        // With threads the session's own words and "typing…" tell what it's doing.
        guard settings.feed, !threads else {
            for id in cards.keys { cards[id]?.done = true }
            return
        }
        let now = Date()
        var listed: Set<String> = []
        for session in sessions {
            listed.insert(session.id)
            let turn = Self.turn(of: session)
            let inTurn = session.phase.isActive || session.phase.isWaiting
            if session.quiet != nil {
                // Muted or hidden: its card stays as it was.
                cards[session.id]?.done = true
                continue
            }
            if let card = cards[session.id], card.turn == turn {
                guard !card.done else { continue }
                if !away {
                    if !card.paused { updateCard(session, footer: .paused(now)) }
                } else if inTurn {
                    updateCard(session, footer: .live(now))
                } else {
                    updateCard(session, footer: .ended(session.turnEndedAt ?? now))
                }
            } else if away, inTurn {
                startCard(session, turn: turn)
            }
        }
        for (id, card) in cards where !listed.contains(id) {
            if !card.done, !card.retired { closeCard(id, at: now) }
            cards[id] = nil
        }
    }

    private func startCard(_ session: ClaudeSession, turn: String) {
        guard let link else { return }
        serial += 1
        let serial = serial
        let name = ClaudeSessionService.shared.displayName(session)
        let message = PhoneCard.message(session, name: name, hideCode: settings.hideCode, footer: .live(Date()))
        var card = Card(serial: serial, turn: turn)
        card.content = cardContent(session, footer: .live(Date()))
        card.editedAt = Date()
        if let old = cards[session.id] { forget(old.numbers) }
        let issued = numbered(message.buttons, key: Self.sessionKey(session.id))
        card.numbers = issued.numbers
        cards[session.id] = card
        let id = session.id
        enqueue { [self] in
            var body = self.message(chat: link.chat, text: message.text, buttons: issued.keyboard, thread: await place(id))
            body["disable_notification"] = true
            let answer: Result<Any?, Error>
            do { answer = .success(try await call("sendMessage", body)) } catch { answer = .failure(error) }
            guard case .success(let reply) = answer, let result = reply as? [String: Any],
                  let messageID = Self.int(result["message_id"]) else {
                if case .failure(TelegramAPI.Failure.refused(_, let reason)) = answer, Self.threadGone(reason) {
                    lostThread(id)
                    if cards[id]?.serial == serial { cards[id] = nil }
                } else if Self.refusedForGood(answer) {
                    // Refused for good (the bot blocked, or a permission missing
                    // on Discord): no card this turn, rather than one started
                    // again at every look.
                    if var card = cards[id], card.serial == serial {
                        forget(card.numbers)
                        card.numbers = []
                        card.owed = nil
                        card.done = true
                        cards[id] = card
                    }
                    if case .failure(TelegramAPI.Failure.refused(_, let reason)) = answer, Self.blocked(reason), self.link != nil {
                        problem = texts.blocked
                    }
                } else if cards[id]?.serial == serial {
                    // Not sent: the next look starts it again.
                    cards[id] = nil
                }
                return
            }
            if problem == texts.blocked { problem = nil }
            remember(messageID, session: id)
            guard var card = cards[id], card.serial == serial else { return }
            card.message = messageID
            cards[id] = card
            if card.retired {
                await delete(messageID)
            } else {
                flushCard(id)
            }
        }
    }

    /// The card's words without the time its footer gives, and its kind of footer.
    private func cardContent(_ session: ClaudeSession, footer: PhoneCard.Footer) -> String {
        let name = ClaudeSessionService.shared.displayName(session)
        let kind: PhoneCard.Footer
        switch footer {
        case .live: kind = .live(.distantPast)
        case .paused: kind = .paused(.distantPast)
        case .ended: kind = .ended(.distantPast)
        case .closed: kind = .closed(.distantPast)
        }
        let message = PhoneCard.message(session, name: name, hideCode: settings.hideCode, footer: kind)
        return message.text + "\u{1}" + message.buttons.flatMap { $0.map(\.title) }.joined(separator: "\u{1}")
    }

    private func updateCard(_ session: ClaudeSession, footer: PhoneCard.Footer) {
        guard var card = cards[session.id], !card.done, !card.retired else { return }
        let content = cardContent(session, footer: footer)
        guard content != card.content else { return }
        card.content = content
        switch footer {
        case .paused: card.paused = true
        case .ended, .closed: card.done = true
        case .live: card.paused = false
        }
        let name = ClaudeSessionService.shared.displayName(session)
        card.owed = PhoneCard.message(session, name: name, hideCode: settings.hideCode, footer: footer)
        cards[session.id] = card
        flushCard(session.id)
    }

    /// The session is gone: the card says so and stops.
    private func closeCard(_ id: String, at now: Date) {
        guard var card = cards[id], let messageID = card.message, let link else { return }
        card.done = true
        forget(card.numbers)
        cards[id] = card
        let text = card.content.components(separatedBy: "\u{1}").first ?? ""
        // The footer is the last line; the session's own lines stay.
        let body = text.components(separatedBy: "\n\n").dropLast().joined(separator: "\n\n")
            + "\n\n<i>\(PhoneCard.footer(.closed(now)))</i>"
        enqueue { [self] in
            var edit = message(chat: link.chat, text: body, buttons: [])
            edit["message_id"] = messageID
            _ = try? await call("editMessageText", edit)
        }
    }

    /// Edits the card with what it owes, at most once every few seconds;
    /// a last edit (paused, ended) goes at once.
    private func flushCard(_ id: String) {
        guard var card = cards[id], let owed = card.owed, let messageID = card.message, let link else { return }
        let wait = card.editedAt.addingTimeInterval(Self.cardInterval).timeIntervalSinceNow
        if wait > 0, !card.done, !card.paused {
            scheduleCardFlush(after: wait)
            return
        }
        forget(card.numbers)
        let issued = numbered(owed.buttons, key: Self.sessionKey(id))
        card.numbers = issued.numbers
        card.owed = nil
        card.editedAt = Date()
        cards[id] = card
        enqueue { [self] in
            var body = message(chat: link.chat, text: owed.text, buttons: issued.keyboard)
            body["message_id"] = messageID
            _ = try? await call("editMessageText", body)
        }
    }

    private func scheduleCardFlush(after wait: TimeInterval) {
        guard cardFlush == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cardFlush = nil
                for id in self.cards.keys where self.cards[id]?.owed != nil { self.flushCard(id) }
            }
        }
        cardFlush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.2, wait), execute: work)
    }

    /// The turn's end has its own message, so the card goes.
    private func retire(_ id: String) {
        guard var card = cards[id], !card.retired else { return }
        card.retired = true
        card.done = true
        card.owed = nil
        forget(card.numbers)
        cards[id] = card
        guard let messageID = card.message else { return }
        enqueue { [self] in await delete(messageID) }
    }

    private func delete(_ messageID: Int64) async {
        guard let link else { return }
        _ = try? await call("deleteMessage", ["chat_id": link.chat, "message_id": messageID])
    }

    private func forget(_ numbers: [Int]) {
        for number in numbers { actions[number] = nil }
    }

    /// Telegram's word that the person stopped or blocked the bot.
    static func blocked(_ reason: String) -> Bool { PhoneRefusal.blocked(reason) }

    /// A message the channel won't take however often it's sent: refused, or
    /// stopped by a problem in the bot's setup (which `call` shows).
    private static func refusedForGood(_ answer: Result<Any?, Error>) -> Bool {
        switch answer {
        case .failure(TelegramAPI.Failure.refused), .failure(TelegramAPI.Failure.problem): return true
        default: return false
        }
    }

    private func scheduleResync(after wait: TimeInterval = 1.6) {
        resync?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.sync() } }
        resync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    private func send(_ ask: ClaudePermission, of session: ClaudeSession, key: String, silent: Bool) {
        guard let link else { return }
        let message = PhoneMessages.ask(ask, of: session, name: ClaudeSessionService.shared.displayName(session),
                                        hideCode: settings.hideCode)
        let chat = PhoneMessages.chatAsk(ask, of: session, hideCode: settings.hideCode)
        serial += 1
        let serial = serial
        var entry = Sent(serial: serial, session: session.id, request: ask.requestID, revision: Self.revision(ask), text: message.text)
        let keyboard = issue(message.buttons, key: key, entry: &entry)
        sent[key] = entry
        let owner = session.id
        enqueue { [self] in
            // In the session's own thread it asks as the agent would; in the one chat it says whose it is.
            let thread = await place(owner)
            let text = thread != nil ? chat.text : message.text
            if sent[key]?.serial == serial { sent[key]?.text = text }
            var body = self.message(chat: link.chat, text: text, buttons: keyboard, thread: thread)
            body["disable_notification"] = silent
            let answer: Result<Any?, Error>
            do { answer = .success(try await call("sendMessage", body)) } catch { answer = .failure(error) }
            guard case .success(let reply) = answer, let result = reply as? [String: Any], let id = Self.int(result["message_id"]) else {
                owed[serial] = nil
                guard sent[key]?.serial == serial, sent[key]?.settled == false else { return }
                if case .failure(TelegramAPI.Failure.refused(_, let reason)) = answer, Self.threadGone(reason) {
                    // The person deleted the session's thread: a new one, next look.
                    lostThread(owner)
                    sent[key] = nil
                } else if Self.refusedForGood(answer) {
                    // Refused for good (the bot blocked, or a permission missing
                    // on Discord): kept as sent, so it isn't sent again at every look.
                    sent[key]?.settled = true
                    if case .failure(TelegramAPI.Failure.refused(_, let reason)) = answer, Self.blocked(reason), self.link != nil {
                        problem = texts.blocked
                    }
                } else {
                    // Not sent: the next look tries again.
                    sent[key] = nil
                }
                return
            }
            if problem == texts.blocked { problem = nil }
            remember(id, session: session.id)
            if var entry = sent[key], entry.serial == serial {
                entry.message = id
                sent[key] = entry
            }
            if let outcome = owed.removeValue(forKey: serial) {
                await editSettled(id, text: text + "\n\n" + PhoneMessages.outcome(outcome))
            }
        }
    }

    /// A message that isn't a request, as a session's end.
    private func post(_ message: PhoneMessage, chat: PhoneMessage? = nil, about session: String, silent: Bool,
                      pictures source: PictureSource? = nil, final: Int? = nil) {
        guard let link else { return }
        enqueue { [self] in
            var thread = await place(session)
            if thread != nil, let final, spoken[session]?.sentEntry == final, let old = spoken[session]?.sentMessage {
                // Those words went already, quietly, before the turn was seen to end: the end takes their place.
                spoken[session]?.sentEntry = nil
                await delete(old)
            }
            var body = self.message(chat: link.chat, text: (thread != nil ? chat?.text : nil) ?? message.text, buttons: [], thread: thread)
            body["disable_notification"] = silent
            do {
                if let result = try await call("sendMessage", body) as? [String: Any], let id = Self.int(result["message_id"]) {
                    remember(id, session: session)
                }
            } catch TelegramAPI.Failure.refused(_, let reason) where Self.threadGone(reason) {
                // The thread was deleted: once more, in a new one, so the end isn't lost.
                lostThread(session)
                thread = await place(session)
                body = self.message(chat: link.chat, text: (thread != nil ? chat?.text : nil) ?? message.text, buttons: [], thread: thread)
                body["disable_notification"] = silent
                if let result = try? await call("sendMessage", body) as? [String: Any], let id = Self.int(result["message_id"]) {
                    remember(id, session: session)
                }
            } catch {}
            guard let source else { return }
            await sendPictures(of: source, session: session, chat: link.chat, thread: thread, silent: silent)
        }
    }

    /// Ends a request's message with how it went, and takes its buttons away.
    private func settle(_ key: String, _ outcome: PhoneOutcome) {
        guard var entry = sent[key], !entry.settled else { return }
        entry.settled = true
        for number in entry.numbers { actions[number] = nil }
        entry.numbers = []
        sent[key] = entry
        if let id = entry.message {
            let text = entry.text + "\n\n" + PhoneMessages.outcome(outcome)
            enqueue { [self] in await editSettled(id, text: text) }
        } else {
            owed[entry.serial] = outcome
        }
    }

    /// New buttons for a question whose picks changed.
    private func redraw(_ key: String, ask: ClaudePermission, session: ClaudeSession) {
        guard var entry = sent[key], let id = entry.message, let link else { return }
        for number in entry.numbers { actions[number] = nil }
        entry.numbers = []
        let buttons = PhoneMessages.buttons(ask, of: session, hideCode: settings.hideCode, picked: entry.picked)
        let keyboard = issue(buttons, key: key, entry: &entry)
        sent[key] = entry
        enqueue { [self] in
            _ = try? await call("editMessageReplyMarkup", ["chat_id": link.chat, "message_id": id,
                                                          "reply_markup": ["inline_keyboard": keyboard]])
        }
    }

    /// A settled request's message, ended with how it went and its buttons
    /// gone. A failure that may pass (the network, a wait the channel asked
    /// for) is tried again a little later, three times at most, so the
    /// message doesn't keep offering buttons that do nothing. Kept in step
    /// with the bridge's `Job::Settle`.
    private func editSettled(_ id: Int64, text: String, chat: Int64? = nil, tries: Int = 0) async {
        guard let link, chat == nil || chat == link.chat else { return }
        var body = message(chat: link.chat, text: text, buttons: [])
        body["message_id"] = id
        do {
            _ = try await call("editMessageText", body)
        } catch TelegramAPI.Failure.network, TelegramAPI.Failure.tooMany(_) {
            guard tries < Self.settleTries else { return }
            let chat = link.chat
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.settleRetry * Double(tries + 1)))
                self?.enqueue { [weak self] in await self?.editSettled(id, text: text, chat: chat, tries: tries + 1) }
            }
        } catch {}
    }

    /// Tries again of a settled request's edit, and the wait before the first.
    private static let settleTries = 3
    private static let settleRetry: TimeInterval = 5

    /// A plain answer, into the thread being answered unless told otherwise.
    private func say(_ text: String, to chat: Int64, thread: Int64? = nil) {
        let thread = thread ?? hereThread
        enqueue { [self] in _ = try? await call("sendMessage", message(chat: chat, text: text, buttons: [], thread: thread)) }
    }

    private func reply(to query: String, _ text: String? = nil) {
        guard let api else { return }
        var body: [String: Any] = ["callback_query_id": query]
        if let text { body["text"] = text }
        Task { _ = try? await api.call("answerCallbackQuery", body) }
    }

    private func message(chat: Int64, text: String, buttons: [[[String: Any]]], thread: Int64? = nil) -> [String: Any] {
        var body: [String: Any] = ["chat_id": chat, "text": text, "parse_mode": "HTML",
                                   "link_preview_options": ["is_disabled": true],
                                   "reply_markup": ["inline_keyboard": buttons]]
        if let thread { body["message_thread_id"] = thread }
        return body
    }

    /// Numbers the buttons of a request's message for this run.
    private func issue(_ rows: [[PhoneButton]], key: String, entry: inout Sent) -> [[[String: Any]]] {
        let issued = numbered(rows, key: key)
        entry.numbers += issued.numbers
        return issued.keyboard
    }

    /// Numbers buttons for this run, each standing for its action on `key`.
    private func numbered(_ rows: [[PhoneButton]], key: String) -> (keyboard: [[[String: Any]]], numbers: [Int]) {
        var numbers: [Int] = []
        // Old buttons of lists and New session are let go after a while.
        if actions.count > 4000 {
            let live = Set(sent.values.flatMap(\.numbers) + cards.values.flatMap(\.numbers)
                + finishing.values.flatMap(\.numbers))
            actions = actions.filter { live.contains($0.key) || $0.key > nextNumber - 400 }
        }
        let keyboard = rows.map { row in
            row.map { button -> [String: Any] in
                nextNumber += 1
                actions[nextNumber] = (key, button.action)
                numbers.append(nextNumber)
                return ["text": button.title, "callback_data": PhoneCallback.data(run: run, number: nextNumber)]
            }
        }
        return (keyboard, numbers)
    }

    private func remember(_ message: Int64, session: String) {
        messageSessions[message] = session
        messageOrder.append(message)
        if messageOrder.count > 500 { messageSessions[messageOrder.removeFirst()] = nil }
    }

    /// One call at a time, a moment apart, as Telegram asks of bots.
    private func enqueue(_ job: @escaping () async -> Void) {
        outbox.append(job)
        guard !pumping else { return }
        pumping = true
        Task { [self] in
            while !outbox.isEmpty {
                let next = outbox.removeFirst()
                await next()
                try? await Task.sleep(for: .milliseconds(350))
            }
            pumping = false
        }
    }

    /// A call that waits out Telegram's "too many requests" once.
    private func call(_ method: String, _ body: [String: Any]) async throws -> Any {
        guard let api else { throw TelegramAPI.Failure.unauthorized }
        do {
            let result: Any
            do {
                result = try await api.call(method, body)
            } catch TelegramAPI.Failure.tooMany(let wait) {
                try? await Task.sleep(for: .seconds(wait))
                result = try await api.call(method, body)
            }
            // A message went: whatever kept them from going is fixed.
            if method == "sendMessage", problem == texts.problem(PhoneProblem.missingAccess) { problem = nil }
            return result
        } catch TelegramAPI.Failure.unauthorized {
            problem = texts.revoked
            throw TelegramAPI.Failure.unauthorized
        } catch TelegramAPI.Failure.problem(let code) {
            // Shown while linked: reading says a problem while linking too.
            if link != nil { problem = texts.problem(code) }
            throw TelegramAPI.Failure.problem(code)
        }
    }

    // MARK: Threads and pictures

    /// Whether the bot has threads on (BotFather's Threaded Mode).
    private func checkThreads() {
        enqueue { [self] in
            await refreshThreads()
        }
    }

    /// Asks the bot whether it has threads on; a "no" answer is asked again a
    /// minute later before a new session's first message, so turning Threaded
    /// Mode on in BotFather works without a restart.
    private func refreshThreads() async {
        // Discord's transport learns the linked chat this way: whether it's a
        // server's channel (threads) or the bot's DM, and who to add to threads.
        // Telegram is asked as it always was.
        var body: [String: Any] = [:]
        if channel.kind == .discord, let link { body = ["chat_id": link.chat, "user_id": link.user] }
        guard let me = try? await call("getMe", body) as? [String: Any], token != nil else { return }
        threads = me["has_topics_enabled"] as? Bool ?? false
        threadsCheckedAt = Date()
        learn(me)
    }

    /// What Discord's transport tells of the bot beside Telegram's fields.
    private func learn(_ me: [String: Any]) {
        guard channel.kind == .discord else { return }
        if let id = me["application_id"] as? String, !id.isEmpty { app = id }
        members = (me["member_count"] as? NSNumber)?.intValue
    }

    /// Where a session's messages go: its own thread when the bot has them,
    /// made the first time with the session's figure at its top; else the
    /// chat, where the figure goes once before its first message.
    private func place(_ id: String) async -> Int64? {
        guard let link else { return nil }
        let service = ClaudeSessionService.shared
        guard let session = service.sessions.first(where: { $0.id == id }) else { return threads ? topics[id]?.thread : nil }
        var name = PhoneTopic.name(project: session.project, name: service.displayName(session))
        if name.isEmpty { name = session.provider.displayName }
        var record = topics[id] ?? PhoneTopicRecord(thread: nil, name: name)
        record.used = Date()
        if !threads, record.thread == nil, Date().timeIntervalSince(threadsCheckedAt ?? .distantPast) > 60 {
            await refreshThreads()
        }
        if threads, let thread = record.thread {
            if record.name != name {
                record.name = name
                _ = try? await call("editForumTopic", ["chat_id": link.chat, "message_thread_id": thread, "name": name])
            }
        } else if threads {
            do {
                let made = try await call("createForumTopic", ["chat_id": link.chat, "name": name,
                                                              "icon_color": PhoneTopic.color(id)]) as? [String: Any]
                if let thread = Self.int(made?["message_thread_id"]) {
                    guard self.link == link else { return nil }
                    record.thread = thread
                    record.name = name
                    record.intro = false
                    madeAt[id] = Date()
                    // Kept at once, so a failed figure can't leave a thread Openbar forgot.
                    topics[id] = record
                    PhoneTopicRecord.save(topics, keys: channel.keys)
                }
            } catch TelegramAPI.Failure.refused(_, let reason) where !Self.blocked(reason) {
                // Threads turned off in BotFather since: the chat, until a check says otherwise.
                log.notice("phone approvals: no thread for a session (\(reason, privacy: .public)), using the chat")
                threads = false
                threadsCheckedAt = Date()
            } catch {
                // Offline for now: the message goes to the chat, the thread comes later.
                return nil
            }
        }
        // A thread from before threads were turned off isn't there to post in.
        let thread = threads ? record.thread : nil
        if !record.intro { record.intro = await introduce(session, thread: thread) }
        // Unlinked meanwhile: nothing is kept for a chat that's gone.
        guard self.link == link else { return nil }
        topics[id] = record
        if topics.count > PhoneTopicRecord.most {
            for (old, _) in topics.sorted(by: { $0.value.used < $1.value.used }).prefix(topics.count - PhoneTopicRecord.most) { topics[old] = nil }
        }
        PhoneTopicRecord.save(topics, keys: channel.keys)
        return thread
    }

    /// The session's figure with its name: what its thread starts with, or
    /// what comes before its first message in the chat. False when it should
    /// be tried again.
    private func introduce(_ session: ClaudeSession, thread: Int64?) async -> Bool {
        guard let link, let api else { return false }
        guard let png = Self.figure(session) else { return true }
        var fields: [String: Any] = ["chat_id": link.chat, "parse_mode": "HTML", "disable_notification": true,
                                     "caption": PhoneMessages.figureCaption(session, name: PhoneHTML.clip(ClaudeSessionService.shared.displayName(session), utf16: 300).text,
                                                                            thread: thread != nil)]
        if let thread { fields["message_thread_id"] = thread }
        do {
            let sent = try await api.upload("sendPhoto", fields, files: [.init(field: "photo", name: "figure.png", mime: "image/png", data: png)])
            if let id = Self.int((sent as? [String: Any])?["message_id"]) { remember(id, session: session.id) }
            return true
        } catch TelegramAPI.Failure.refused {
            return true
        } catch {
            return false
        }
    }

    private func lostThread(_ id: String) {
        guard topics[id]?.thread != nil else { return }
        topics[id]?.thread = nil
        topics[id]?.intro = false
        PhoneTopicRecord.save(topics, keys: channel.keys)
        // Gone right after it was made: the bot can't keep threads (as when
        // Telegram wants something the account lacks); the chat this run.
        if let made = madeAt.removeValue(forKey: id), Date().timeIntervalSince(made) < 30 {
            log.notice("phone approvals: a new thread was gone at once, using the chat")
            threads = false
            threadsCheckedAt = Date()
        }
    }

    /// Telegram's word that a thread is gone (the person deleted it).
    static func threadGone(_ reason: String) -> Bool { PhoneRefusal.threadGone(reason) }

    /// The figure the island shows for the session, in the costume it wears
    /// there, standing still on a dark plate: Telegram makes photos JPEG, so
    /// a see-through background would come out black anyway.
    private static func figure(_ session: ClaudeSession) -> Data? {
        let service = ClaudeSessionService.shared
        let costume = NotchClaudeSessionsSupport.costume(for: session, kept: service.costumes)
        guard let sprite = NotchClawdSprite.image(costume, NotchClawdPose(), character: session.provider.character) else { return nil }
        let (width, height, scale) = (360, 330, 12)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .none
        let w = sprite.width * scale, h = sprite.height * scale
        context.draw(sprite, in: CGRect(x: (width - w) / 2, y: (height - h) / 2, width: w, height: h))
        return context.makeImage().flatMap { ScreenshotRenderer.pngData(from: $0, scale: 1) }
    }

    /// What a turn's pictures are looked for in: its replies (the last one
    /// first), and the commands its shell tools ran (Bash, Codex's Command,
    /// PowerShell); or one reply alone, for the pictures that follow it.
    struct PictureSource: Sendable {
        let cwd: String
        let texts: [String]
        let commands: [String]
        /// When the turn began: a command's pictures must be newer, and it
        /// tells this turn's pictures from the last one's.
        let since: Date?
        /// Don't send code is on: no pictures, and of the files only a PDF.
        var hideCode = false

        init?(_ session: ClaudeSession, hideCode: Bool = false) {
            // A session on another host made its files there, not here.
            guard session.host.remoteAlias == nil else { return nil }
            cwd = session.cwd
            // The turn before's words name its own pictures, sent with it.
            texts = PhoneImages.turnTexts(lastText: session.turnText, chat: session.chat, since: session.turnStarted)
            since = session.turnStarted
            let shells: Set<String> = ["Bash", "Command", "PowerShell"]
            commands = hideCode ? [] : session.turnStarted.map { started in
                session.timeline.filter { shells.contains($0.name) && $0.started >= started }.compactMap(\.summary)
            } ?? []
            self.hideCode = hideCode
        }

        init?(_ session: ClaudeSession, words: String) {
            guard session.host.remoteAlias == nil else { return nil }
            cwd = session.cwd
            texts = [words]
            commands = []
            since = session.turnStarted
        }

        /// Whether it names a picture or links a file at all, before any
        /// file is looked at.
        var namesAny: Bool {
            texts.contains { !PhoneFiles.paths(in: $0).isEmpty }
                || (!hideCode && (texts + commands).contains { !PhoneImages.paths(in: $0, cwd: cwd, home: "~").isEmpty })
        }
    }

    /// The files the turn's replies link that may go (#497), those in `sent`
    /// left out, `most` at most.
    nonisolated static func documents(_ source: PictureSource, except sent: [String] = [],
                                      most: Int = PhoneFiles.most) -> [URL] {
        var found: [URL] = []
        for text in source.texts {
            for path in PhoneFiles.paths(in: text) where found.count < most {
                guard let url = PhoneFiles.check(path, cwd: source.cwd, hideCode: source.hideCode),
                      !found.contains(url), !sent.contains(url.path) else { continue }
                found.append(url)
            }
        }
        return found
    }

    /// The turn's pictures: files its replies name, whatever their age, and
    /// files a shell command of this turn names and made, those in `sent`
    /// left out, `most` at most.
    nonisolated static func pictures(_ source: PictureSource, except sent: [String] = [],
                                     most: Int = PhoneImages.most) -> [URL] {
        // A picture can show code: with Don't send code on, none goes.
        guard !source.hideCode else { return [] }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var found: [URL] = []
        func add(_ paths: [String], since: Date?) {
            for path in paths where found.count < most {
                let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
                guard !found.contains(url), !sent.contains(url.path),
                      let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
                      values.isRegularFile == true, let size = values.fileSize, size > 0, size <= PhoneImages.maxBytes else { continue }
                if let since, let modified = values.contentModificationDate, modified < since { continue }
                found.append(url)
            }
        }
        for text in source.texts { add(PhoneImages.paths(in: text, cwd: source.cwd, home: home), since: nil) }
        if let started = source.since {
            for command in source.commands {
                add(PhoneImages.paths(in: command, cwd: source.cwd, home: home), since: started.addingTimeInterval(-5))
            }
        }
        return found
    }

    /// The pictures `source` points at that this turn didn't send yet, four
    /// a turn in all, then the files it links (#497), four a turn too.
    private func sendPictures(of source: PictureSource, session: String, chat: Int64, thread: Int64?, silent: Bool) async {
        let record = pictured[session] ?? PhoneTurnPictures()
        let left = source.hideCode ? 0 : record.left(in: source.since)
        let filesLeft = record.filesLeft(in: source.since)
        guard left > 0 || filesLeft > 0 else { return }
        let sent = record.sent(in: source.since)
        // Files are checked off the main thread: a session's folder may be on a slow disk.
        let (files, documents) = await Task.detached(priority: .utility) {
            (left > 0 ? Self.pictures(source, except: sent, most: left) : [],
             filesLeft > 0 ? Self.documents(source, except: sent, most: filesLeft) : [])
        }.value
        guard !files.isEmpty || !documents.isEmpty else { return }
        pictured[session, default: PhoneTurnPictures()].add((files + documents).map(\.path), in: source.since)
        if !files.isEmpty { await sendPictures(files, chat: chat, thread: thread, silent: silent, session: session) }
        for url in documents {
            guard let data = try? Data(contentsOf: url) else { continue }
            await sendDocument(data, name: url.lastPathComponent, mime: PhoneFiles.mime(of: url.path), chat: chat,
                               thread: thread, silent: silent, session: session)
        }
    }

    /// A file as a document, never as a photo.
    private func sendDocument(_ data: Data, name: String, mime: String, chat: Int64, thread: Int64?, silent: Bool,
                              session: String? = nil) async {
        guard let api else { return }
        var fields: [String: Any] = ["chat_id": chat, "disable_notification": silent]
        if let thread { fields["message_thread_id"] = thread }
        let sent = try? await api.upload("sendDocument", fields, files: [.init(field: "document", name: name, mime: mime, data: data)])
        if let session, let id = Self.int((sent as? [String: Any])?["message_id"]) { remember(id, session: session) }
    }

    /// One picture as a photo, several as an album; a file Telegram won't
    /// take as a photo goes as a document.
    private func sendPictures(_ files: [URL], chat: Int64, thread: Int64?, silent: Bool, session: String? = nil) async {
        guard let api else { return }
        let loaded = files.compactMap { url in (try? Data(contentsOf: url)).map { (url, $0) } }
        if loaded.count > 1 {
            var fields: [String: Any] = ["chat_id": chat, "disable_notification": silent]
            if let thread { fields["message_thread_id"] = thread }
            fields["media"] = loaded.indices.map { ["type": "photo", "media": "attach://f\($0)"] }
            let parts = loaded.enumerated().map { index, item in
                TelegramAPI.Upload(field: "f\(index)", name: item.0.lastPathComponent, mime: Self.mime(item.0), data: item.1)
            }
            if let sent = try? await api.upload("sendMediaGroup", fields, files: parts) {
                for message in sent as? [[String: Any]] ?? [] {
                    if let session, let id = Self.int(message["message_id"]) { remember(id, session: session) }
                }
                return
            }
        }
        for (url, data) in loaded {
            await sendFile(data, name: url.lastPathComponent, mime: Self.mime(url), caption: nil, chat: chat, thread: thread,
                           silent: silent, session: session)
        }
    }

    private func sendFile(_ data: Data, name: String, mime: String, caption: String?, chat: Int64, thread: Int64?, silent: Bool,
                          session: String? = nil) async {
        guard let api else { return }
        var fields: [String: Any] = ["chat_id": chat, "disable_notification": silent]
        if let thread { fields["message_thread_id"] = thread }
        if let caption { fields["caption"] = caption; fields["parse_mode"] = "HTML" }
        var sent: Any?
        if data.count <= PhoneImages.maxBytes {
            sent = try? await api.upload("sendPhoto", fields, files: [.init(field: "photo", name: name, mime: mime, data: data)])
        }
        if sent == nil {
            sent = try? await api.upload("sendDocument", fields, files: [.init(field: "document", name: name, mime: mime, data: data)])
        }
        if let session, let id = Self.int((sent as? [String: Any])?["message_id"]) { remember(id, session: session) }
    }

    private static func mime(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        default: return "image/jpeg"
        }
    }

    /// /diff (#497): a session's uncommitted changes, into the thread it was
    /// asked in: a summary with the diff under it when it's short, else
    /// with the diff as a file after it.
    private func showDiff(_ session: ClaudeSession) {
        guard let link else { return }
        let name = ClaudeSessionService.shared.displayName(session)
        // A diff is code: with Don't send code on, none leaves.
        guard !settings.hideCode else { return say(PhoneDiff.hidden, to: link.chat) }
        // A session on another host changed files there, not here.
        guard session.host.remoteAlias == nil else { return say(PhoneDiff.remote(name), to: link.chat) }
        let thread = hereThread
        let cwd = session.cwd
        Task { [weak self] in
            // git can take a while on a big checkout: not on the main thread.
            let result = await Task.detached(priority: .userInitiated) { PhoneDiff.collect(in: cwd) }.value
            guard let self else { return }
            // Don't send code turned on while git ran: nothing goes.
            guard !self.settings.hideCode else { return self.say(PhoneDiff.hidden, to: link.chat, thread: thread) }
            switch result {
            case .failure(let problem):
                self.say(PhoneDiff.said(problem, name: name), to: link.chat, thread: thread)
            case .success(let changes):
                let (text, file) = PhoneDiff.message(changes)
                self.enqueue { [self] in
                    // And again as it goes, for one turned on while it waited its turn.
                    guard !self.settings.hideCode else { return }
                    _ = try? await self.call("sendMessage", self.message(chat: link.chat, text: text, buttons: [], thread: thread))
                    guard let file, !self.settings.hideCode else { return }
                    await self.sendDocument(file, name: PhoneDiff.fileName(changes.project), mime: "text/x-diff",
                                            chat: link.chat, thread: thread, silent: false)
                }
            }
        }
    }

    // MARK: Finishing the work (#618)

    /// Why a session's step is read.
    private enum FinishWhy {
        case turnEnded, checks
        /// A button here did something.
        case acted
        /// A step was taken on the Mac or through the other bot.
        case elsewhere
    }

    private func finishLook(_ id: String, _ why: FinishWhy) {
        Task { [weak self] in await self?.finishRead(id, why) }
    }

    /// Reads where a session's work is and tells it.
    private func finishRead(_ id: String, _ why: FinishWhy) async {
        let service = ClaudeSessionService.shared
        guard active, let session = service.sessions.first(where: { $0.id == id }) else { return }
        if finishing[id]?.busy == true, why != .acted { return }
        serial += 1
        let mine = serial
        finishing[id]?.serial = mine
        let had = finishing[id] != nil
        let work = await SessionFinishCalls.shared.status(session, service.displayName(session), why == .elsewhere ? .here : .online)
        guard active, finishing[id].map({ $0.serial == mine }) ?? !had else { return }
        let running = work?.step == .open && work?.pr?.running == true
        if why != .acted, let known = finishing[id], let work, PhoneFinishing.mark(known.work) == PhoneFinishing.mark(work) {
            if why == .checks, running { finishing[id]?.lookAt = Date().addingTimeInterval(PhoneFinishing.follow) }
            return
        }
        finishRetire(id)
        // Done at the Mac, the person is there: no news for the phone.
        guard why != .elsewhere, let work,
              let message = PhoneFinishing.message(work, agent: session.provider.displayName,
                                                   replies: NotchClaudeSessionsSupport.canReply(session), hideCode: settings.hideCode)
        else { return }
        finishing[id] = Finishing(serial: mine, work: work, lookAt: running ? Date().addingTimeInterval(PhoneFinishing.follow) : nil)
        finishSend(id, message)
    }

    /// Sends a step's message with its buttons, in the session's place.
    private func finishSend(_ id: String, _ message: PhoneMessage) {
        guard let link, let serial = finishing[id]?.serial else { return }
        forget(finishing[id]?.numbers ?? [])
        let (keyboard, numbers) = numbered(message.buttons, key: Self.sessionKey(id))
        finishing[id]?.numbers = numbers
        finishing[id]?.message = nil
        finishing[id]?.busy = false
        let name = ClaudeSessionService.shared.sessions.first { $0.id == id }.map(ClaudeSessionService.shared.displayName) ?? ""
        enqueue { [self] in
            let thread = await place(id)
            // Its own thread names the session already.
            let text = thread == nil ? "<b>\(PhoneHTML.escape(name))</b>\n\(message.text)" : message.text
            guard let result = try? await call("sendMessage", self.message(chat: link.chat, text: text, buttons: keyboard, thread: thread))
                    as? [String: Any], let sent = Self.int(result["message_id"]) else {
                // Not sent: the next look says it again.
                if finishing[id]?.serial == serial { finishRetire(id) }
                return
            }
            remember(sent, session: id)
            if let entry = finishing[id], entry.serial == serial, !entry.busy, entry.numbers == numbers {
                finishing[id]?.message = sent
            } else if !numbers.isEmpty {
                // Over while it was on its way.
                finishBare(sent)
            }
        }
    }

    /// Takes the buttons off a message.
    private func finishBare(_ message: Int64) {
        guard let link else { return }
        enqueue { [self] in
            _ = try? await call("editMessageReplyMarkup", ["chat_id": link.chat, "message_id": message,
                                                          "reply_markup": ["inline_keyboard": [[String: Any]]()]])
        }
    }

    /// The buttons a session's step has out, gone from its message.
    private func finishButtonsOff(_ id: String) {
        guard let entry = finishing[id] else { return }
        forget(entry.numbers)
        finishing[id]?.numbers = []
        finishing[id]?.message = nil
        if let message = entry.message, !entry.numbers.isEmpty { finishBare(message) }
    }

    private func finishRetire(_ id: String) {
        finishButtonsOff(id)
        finishing[id] = nil
    }

    /// At each look at the sessions: a step whose agent works again goes,
    /// and running checks are asked about once due.
    private func syncFinishing(_ sessions: [ClaudeSession]) {
        for (id, entry) in finishing where !entry.busy {
            guard let session = sessions.first(where: { $0.id == id }), SessionFinishCalls.rests(session) else {
                finishRetire(id)
                continue
            }
            if let at = entry.lookAt, at <= Date() {
                finishing[id]?.lookAt = nil
                finishLook(id, .checks)
            }
        }
    }

    /// A tap on a step's button. One tapped before has no number left, so it
    /// never gets here twice.
    private func finishTap(_ take: PhoneFinishing.Take, _ session: ClaudeSession) {
        switch take {
        case .seeChanges: return showDiff(session)
        case .showLog: break
        default:
            finishButtonsOff(session.id)
            serial += 1
            finishing[session.id]?.serial = serial
            finishing[session.id]?.busy = true
            finishing[session.id]?.lookAt = nil
        }
        let thread = hereThread
        Task { [weak self] in await self?.finishWork(take, session, thread: thread) }
    }

    private func finishWork(_ take: PhoneFinishing.Take, _ session: ClaudeSession, thread: Int64?) async {
        guard let link, let entry = finishing[session.id] else { return }
        let id = session.id, work = entry.work, calls = SessionFinishCalls.shared
        let service = ClaudeSessionService.shared
        let name = service.displayName(session)
        let tell = { [self] (words: String) in say(words, to: link.chat, thread: thread) }
        let ask = { [self] (text: String, yes: PhoneButton) in
            finishSend(id, PhoneMessage(text: text, buttons: [[PhoneFinishing.button("Cancel", .cancel), yes]]))
        }
        let branch = work.needsBranch ? work.branchIdea : nil
        switch take {
        case .seeChanges: return
        case .commit(let withPR):
            let title = !withPR ? "Commit" : work.pr == nil ? "Commit and open PR" : "Commit and push"
            return ask(PhoneFinishing.commitQuestion(work, name: name, withPR: withPR, hideCode: settings.hideCode),
                       PhoneFinishing.button(title, .commitNow(withPR)))
        case .commitNow(let withPR):
            let files = PhoneFinishing.picked(work)
            switch await calls.commit(session, work.head, files, SessionFinish.firstMessage(name), branch) {
            case .failure(let problem): tell(PhoneFinishing.said(problem))
            case .success(let head):
                tell(PhoneFinishing.committed(files.count))
                if withPR { finishOpened(await calls.openPR(session, head, nil), tell) }
            }
        case .openPR:
            finishOpened(await calls.openPR(session, work.head, branch), tell)
        case .showLog:
            guard let check = work.pr?.broken else { return }
            if settings.hideCode { return tell(PhoneDiff.hidden) }
            switch await calls.log(session, check.name) {
            // Don't send code may have come on while it was read.
            case .success(let log): return tell(settings.hideCode ? PhoneDiff.hidden : PhoneFinishing.log(log))
            case .failure(let problem): return tell(PhoneFinishing.said(problem))
            }
        case .fix:
            guard let check = work.pr?.broken else { return }
            let log = check.hasLog ? try? await calls.log(session, check.name).get() : nil
            let prompt = PhoneFinishing.fixPrompt(work, log: log)
            finishing[id]?.prompt = prompt
            return ask(PhoneFinishing.fixQuestion(prompt, check: check.name, hideCode: settings.hideCode),
                       PhoneFinishing.button("Send", .fixNow))
        case .fixNow:
            let now = service.sessions.first { $0.id == id } ?? session
            let failure = await withCheckedContinuation { done in
                service.send(entry.prompt, to: now, images: []) { done.resume(returning: $0) }
            }
            guard let failure else {
                // The agent works on it: its next end says where things are.
                finishRetire(id)
                return tell(PhoneMessages.sent(to: name))
            }
            tell(PhoneMessages.replyFailed(failure, name: name))
        case .cleanUp:
            let now = await calls.status(session, name, .fresh)
            if now?.step != .merged, let pr = work.pr {
                return finishSend(id, PhoneMessage(text: "\(PhoneFinishing.link(pr)) isn’t merged yet. Merge it on GitHub, then clean up.",
                                                   buttons: [[PhoneFinishing.button("Clean up", .cleanUp)]]))
            }
        case .cleanUpNow(let anyway):
            switch await calls.cleanUp(session, work.head, anyway) {
            case nil:
                finishRetire(id)
                return tell("All done. The worktree and its branch are gone.")
            case .unsaved?:
                return ask("This worktree has unsaved changes. Remove it anyway?", PhoneFinishing.button("Remove anyway", .cleanUpNow(true)))
            case let problem?: tell(PhoneFinishing.said(problem))
            }
        case .keep:
            guard let problem = await calls.keep(session, work.head) else {
                finishRetire(id)
                return tell("Kept. Openbar won’t ask about this worktree again.")
            }
            tell(PhoneFinishing.said(problem))
        case .cancel: break
        }
        await finishRead(id, .acted)
    }

    private func finishOpened(_ opened: Result<SessionFinish.Opened, SessionFinish.Problem>, _ tell: (String) -> Void) {
        switch opened {
        // The next step's message says it is open.
        case .success(.pr): break
        case .success(.pushed(let page)): tell(PhoneFinishing.pushed(page))
        case .failure(let problem): tell(PhoneFinishing.said(problem))
        }
    }

    /// /screen: this Mac's main display as it is now, Openbar's own windows
    /// left out, into the thread it was asked in.
    private func screen() {
        guard let link else { return }
        let thread = hereThread
        guard settings.screenshots else { return say(PhoneMessages.screenOff, to: link.chat) }
        // A screen can show code; with Don't send code on, nothing like that leaves.
        guard !settings.hideCode else { return say(PhoneMessages.screenHidden, to: link.chat) }
        guard CGPreflightScreenCaptureAccess() else { return say(PhoneMessages.screenNoPermission, to: link.chat) }
        Task { [weak self] in
            let image = await ScreenshotCaptureEngine.captureDisplay(CGMainDisplayID(), includePointer: true,
                                                                     hideOpenbarWindows: true, protectedWindowIDs: [])
            guard let self else { return }
            guard let image, let data = Self.screenData(image) else {
                return self.say(PhoneMessages.screenFailed, to: link.chat, thread: thread)
            }
            let caption = PhoneMessages.screenCaption(computer: Self.computerName, at: Date())
            self.enqueue { [self] in
                await self.sendFile(data, name: "screen.jpg", mime: "image/jpeg", caption: caption, chat: link.chat, thread: thread, silent: false)
            }
        }
    }

    /// A screen made small enough for a phone (the long side at most 2560
    /// pixels) and a photo's size.
    private static func screenData(_ image: CGImage) -> Data? {
        let scale = min(1, 2560 / Double(max(image.width, image.height)))
        let width = Int(Double(image.width) * scale), height = Int(Double(image.height) * scale)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.82])
    }

    /// The photo in a message, as Telegram's file id: the largest size of a
    /// photo, or an image sent as a file.
    private static func picture(in message: [String: Any]) -> String? {
        if let sizes = message["photo"] as? [[String: Any]], let largest = sizes.last { return largest["file_id"] as? String }
        if let document = message["document"] as? [String: Any], (document["mime_type"] as? String)?.hasPrefix("image/") == true {
            return document["file_id"] as? String
        }
        return nil
    }

    /// Handles a message once nothing is being fetched, `photos` still
    /// waiting for its words.
    private func handle(_ message: [String: Any], after photos: Photos?) {
        guard fetching == nil else {
            fetching?.queued.append { [weak self] in self?.handle(message, after: photos) }
            return
        }
        if let photos { hold(photos) }
        handleMessage(message)
    }

    /// The photos that wait, for more of them or for their words, taken.
    private func waitingPhotos() -> [Photos] {
        albumFlush.values.forEach { $0.cancel() }
        albumFlush = [:]
        // An album with a caption has its words: it goes before what came after it.
        let waiting = albums.values.filter { !$0.isBare } + (held.map { [$0.photos] } ?? []) + albums.values.filter(\.isBare)
        albums = [:]
        held = nil
        return waiting
    }

    /// Photos sent without words wait 4 s for words, typed or spoken, that follow them.
    private func hold(_ photos: Photos) {
        let mark = UUID()
        held = Held(mark: mark, photos: photos)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let held = self.held, held.mark == mark else { return }
                self.held = nil
                self.send(held.photos)
            }
        }
    }

    /// An album's photos come one update each: they go together, a moment
    /// after the last one, where the first one would go. With no caption, the
    /// words may come next, as for a single photo.
    private func collect(_ photo: Photos, album: String) {
        var gathered = albums[album] ?? Photos(files: [], replyTo: photo.replyTo, thread: photo.thread)
        if gathered.files.count < ClaudeImageAttachments.limit { gathered.files += photo.files }
        gathered.ids += photo.ids
        if gathered.isBare { gathered.caption = photo.caption }
        albums[album] = gathered
        albumFlush[album]?.cancel()
        let flush = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let done = self.albums.removeValue(forKey: album) else { return }
                self.albumFlush[album] = nil
                self.send(done)
            }
        }
        albumFlush[album] = flush
        DispatchQueue.main.asyncAfter(deadline: .now() + (gathered.isBare ? 4 : 1.5), execute: flush)
    }

    /// Photos the person sent: fetched, kept as private files and given to
    /// the session the text would go to, with the caption as the message.
    /// One that can't be fetched stays out, and the person hears so; when
    /// none could, the caption still goes, alone.
    private func send(_ photos: Photos, spoken: Bool = false) {
        guard let link, let api else { return }
        if fetching != nil {
            fetching?.queued.append { [weak self] in self?.send(photos, spoken: spoken) }
            return
        }
        let mark = UUID()
        fetching = Fetching(mark: mark)
        Task { [weak self] in
            var pictures: [URL] = []
            for fileID in photos.files {
                if let file = try? await api.call("getFile", ["file_id": fileID]) as? [String: Any],
                   let path = file["file_path"] as? String, let data = try? await api.download(path),
                   let url = ClaudeImageAttachments.save(data: data) {
                    pictures.append(url)
                }
            }
            // Unlinked meanwhile: nothing goes.
            guard let self, let done = self.fetching, done.mark == mark else { return }
            self.fetching = nil
            if pictures.isEmpty {
                self.say(PhoneMessages.pictureFailed, to: link.chat, thread: photos.thread)
                // Another try at the picture is the prompt asked for.
                if photos.isBare {
                    self.starting?.since = Date()
                    self.resuming?.since = Date()
                }
            } else if pictures.count < photos.files.count {
                self.say(PhoneMessages.picturesMissing, to: link.chat, thread: photos.thread)
            }
            self.hereThread = photos.thread
            self.typed(photos.caption, replyTo: photos.replyTo == photos.thread ? nil : photos.replyTo, thread: photos.thread,
                       pictures: pictures, ids: photos.ids, spoken: spoken, caption: true)
            self.hereThread = nil
            done.queued.forEach { $0() }
        }
    }

    // MARK: Helpers

    private static func key(_ session: String, _ request: String) -> String { session + "\u{1}" + request }

    /// A button's key that names a session, not a request.
    private static func sessionKey(_ session: String) -> String { "session\u{2}" + session }

    private static func session(of key: String) -> String? {
        key.hasPrefix("session\u{2}") ? String(key.dropFirst("session\u{2}".count)) : nil
    }

    private static func revision(_ ask: ClaudePermission) -> String? { ask.content.map { $0.revision(ask) } }

    private static func int(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        return nil
    }

    private static func name(_ user: [String: Any]) -> String {
        if let username = user["username"] as? String, !username.isEmpty { return "@" + username }
        let name = [user["first_name"] as? String, user["last_name"] as? String].compactMap { $0 }.joined(separator: " ")
        return name.isEmpty ? "Telegram" : name
    }

    private static func labels(_ answers: [String: [String]], _ ask: ClaudePermission) -> [String] {
        ask.questions.flatMap { answers[$0.question] ?? [] }
    }

    private static var computerName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "this Mac"
    }

    private static func locked() -> Bool {
        KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: CGSessionCopyCurrentDictionary() as? [String: Any])
    }

    private static func idle() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}
