// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import Combine
import CoreGraphics
import os

/// Notifications away from the computer through Discord's webhook (#214),
/// next to the Telegram and Discord bots' own bridges. While the person is
/// away, each request and end of turn a channel is set to hear of goes out
/// there. It only tells: answers come from the computer or from a bot. While
/// Discord's bot is linked and on (#497), it takes the webhook's place, so
/// nothing comes twice.
@MainActor
final class AwayNotifier: ObservableObject {
    static let shared = AwayNotifier()
    private static let log = Logger(subsystem: "com.openbar.app", category: "away-notifications")

    /// The channels as Settings has them.
    @Published private(set) var channels: [AwayChannelSettings] = []
    /// Each channel's secret, once read from the keychain.
    @Published private(set) var secrets: [AwayChannelKind: AwayChannelSecret] = [:]
    /// The keychain was read: a secret missing now is missing for good.
    @Published private(set) var secretsRead = false
    /// What went wrong last, by channel, for Settings.
    @Published private(set) var problems: [AwayChannelKind: String] = [:]
    /// A test under way.
    @Published private(set) var busy: Set<AwayChannelKind> = []
    /// Discord's bot reaches the person: the webhook stays quiet, and
    /// Settings says so.
    @Published private(set) var discordBot = false

    /// A request told of, and Discord's message about it, so the message
    /// can say how it ended.
    private struct Open {
        let session: String
        let request: String
        let revision: String?
        var notice: AwayNotice
        var discord: String?
        var settled = false
    }

    private var running = false
    private var subscriptions: Set<AnyCancellable> = []
    private var timer: Timer?
    private var resync: DispatchWorkItem?
    private var settings = PhoneSettings.load()
    private var open: [String: Open] = [:]
    /// Requests whose post failed: the tries so far and when the next may go.
    private var retries: [String: (tries: Int, at: Date)] = [:]
    /// A failed post goes again this long after, times the try, at most this many times.
    private static let retryAfter: TimeInterval = 20
    private static let retryLimit = 3
    private var ends: Set<String> = []
    private var endsReady = false
    /// The Discord webhook held at the last look (its bot speaks, #497).
    private var held = false
    /// Requests that waited while the webhook was held: once it is let go,
    /// they are the bot's, not news for the webhook.
    private var skipped: Set<String> = []
    private lazy var http = AwayHTTP()

    // MARK: Lifecycle

    /// Starts with the Sessions section.
    func start() {
        guard !running else { return }
        running = true
        channels = AwayChannelSettings.load()
        settings = PhoneSettings.load()
        discordBot = discordBotSends()
        loadSecrets()
        ClaudeSessionService.shared.$sessions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.settingsChanged() } }
            .store(in: &subscriptions)
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().publisher(for: Notification.Name(name))
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }
                .store(in: &subscriptions)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.settingsChanged()
                self?.sync()
            }
        }
        sync()
    }

    func stop() {
        guard running else { return }
        running = false
        subscriptions.removeAll()
        timer?.invalidate()
        timer = nil
        endsReady = false
    }

    private func settingsChanged() {
        let next = AwayChannelSettings.load()
        let nextSettings = PhoneSettings.load()
        let bot = discordBotSends()
        guard next != channels || nextSettings != settings || bot != discordBot else { return }
        let wasOn = Set(channels.filter(\.enabled).map(\.kind))
        channels = next
        settings = nextSettings
        discordBot = bot
        // A channel switched on starts from now: nothing seen before goes out later.
        if !Set(next.filter(\.enabled).map(\.kind)).subtracting(wasOn).isEmpty { endsReady = false }
        sync()
    }

    private func loadSecrets() {
        #if OPENBAR_DEVELOPMENT
        // Development builds only: stand-in channels for tests, never the keychain.
        if let text = ProcessInfo.processInfo.environment["OPENBAR_PHONE_TEST_SECRETS"],
           let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
            var found: [AwayChannelKind: AwayChannelSecret] = [:]
            for (key, value) in json {
                guard let kind = AwayChannelKind(rawValue: key),
                      let data = try? JSONSerialization.data(withJSONObject: value),
                      let secret = AwayChannelSecret.decode(String(decoding: data, as: UTF8.self)) else { continue }
                found[kind] = secret
            }
            secrets = found
            secretsRead = true
            return
        }
        #endif
        Task.detached(priority: .utility) {
            var found: [AwayChannelKind: AwayChannelSecret] = [:]
            for kind in AwayChannelKind.allCases {
                if let secret = AwayChannelSecret.decode(KeychainSecret.read(kind.secretName)) { found[kind] = secret }
            }
            await MainActor.run {
                let notifier = AwayNotifier.shared
                notifier.secrets = found
                notifier.secretsRead = true
                notifier.sync()
            }
        }
    }

    // MARK: Settings actions

    /// Takes a channel out: it stops at once and its secret is deleted.
    func remove(_ kind: AwayChannelKind) {
        secrets[kind] = nil
        problems[kind] = nil
        Task.detached(priority: .userInitiated) { KeychainSecret.delete(kind.secretName) }
        AwayChannelSettings.save(AwayChannelSettings.load().filter { $0.kind != kind })
        settingsChanged()
    }

    func update(_ channel: AwayChannelSettings) {
        var list = AwayChannelSettings.load()
        guard let at = list.firstIndex(where: { $0.kind == channel.kind }) else { return }
        list[at] = channel
        AwayChannelSettings.save(list)
        settingsChanged()
    }

    /// A test notification.
    func sendTest(_ kind: AwayChannelKind) {
        guard let secret = secrets[kind] else { return }
        busy.insert(kind)
        let notice = AwayNotices.test()
        Task {
            let result = await post(notice, to: kind, secret: secret)
            busy.remove(kind)
            problems[kind] = result.failed ? PhoneApprovalStrings.channelFailed(kind) : nil
        }
    }

    // MARK: Sending

    /// Looks at what waits and what ended, and tells the channels.
    func sync() {
        guard running else { return }
        let targets = channels.filter {
            $0.enabled && secrets[$0.kind]?.complete($0.kind) == true && !($0.kind == .discord && discordBot)
        }
        // Only held (the bot speaks): what went out before keeps its place,
        // so it still gets its edit and nothing goes twice when the bot can't
        // send for a moment.
        let heldOnly = discordBot && channels.contains {
            $0.kind == .discord && $0.enabled && secrets[$0.kind]?.complete($0.kind) == true
        }
        guard !targets.isEmpty else {
            if !heldOnly { open = [:] }
            if heldOnly { held = true }
            endsReady = false
            return
        }
        let service = ClaudeSessionService.shared
        // A session kept as ended (#440) is gone here, as before.
        let sessions = service.sessions.filter { $0.id != ClaudeSessionSample.id && $0.ended == nil }
        var live: [String: (session: ClaudeSession, ask: ClaudePermission)] = [:]
        for session in sessions where !service.autoAllowed.contains(session.id) {
            for ask in session.asks { live[Self.key(session.id, ask.requestID)] = (session, ask) }
        }
        retries = retries.filter { live[$0.key] != nil }
        // Let go since the last look: it starts from now, as when switched on.
        if held && !discordBot {
            skipped = Set(live.keys)
            endsReady = false
        } else {
            skipped = skipped.filter { live[$0] != nil }
        }
        held = discordBot
        for (key, entry) in open {
            if let now = live[key], !entry.settled, Self.revision(now.ask) == entry.revision { continue }
            if !entry.settled {
                let outcome: PhoneOutcome = live[key] != nil ? .changed
                    : .ended(entry.request, in: sessions.first { $0.id == entry.session })
                settle(key, outcome, targets: targets)
            }
            open[key] = nil
        }
        let away = PhoneAway.sends(settings, locked: Self.locked(), idle: Self.idle())
        if away {
            var fresh = false
            var retry: Date?
            for (key, item) in live where open[key] == nil && !skipped.contains(key) {
                // A post that failed goes again once its wait is over.
                if let due = retries[key]?.at, due > Date() {
                    retry = min(retry ?? due, due)
                    continue
                }
                let event = AwayEvent.of(item.ask)
                let delivery = PhoneAway.delivery(item.session, event: event)
                let wanted = targets.filter { $0.eventSet.contains(event) }
                guard delivery != .skip, !wanted.isEmpty else { continue }
                if Date().timeIntervalSince(item.ask.since) < 1.5 { fresh = true; continue }
                let name = service.displayName(item.session)
                open[key] = Open(session: item.session.id, request: item.ask.requestID, revision: Self.revision(item.ask),
                                 notice: AwayNotices.request(item.ask, of: item.session, name: name, hideCode: false,
                                                             silent: delivery == .silent))
                for channel in wanted {
                    let notice = AwayNotices.request(item.ask, of: item.session, name: name, hideCode: channel.hideCode,
                                                     silent: delivery == .silent)
                    send(notice, to: channel.kind, key: key)
                }
            }
            if fresh { scheduleResync() }
            if let retry, !fresh { scheduleResync(after: retry.timeIntervalSinceNow + 0.1) }
        }
        var current: Set<String> = []
        for session in sessions {
            guard let ending = NotchSessionWaitingSound.terminal(session) else { continue }
            let turn = session.turnStarted.map { String($0.timeIntervalSince1970) } ?? ending.id
            let id = "\(session.id)\u{1}\(turn)"
            current.insert(id)
            guard endsReady, away, !ends.contains(id), let event = AwayEvent.of(ending.kind, session) else { continue }
            let delivery = PhoneAway.delivery(session, event: event)
            guard delivery != .skip else { continue }
            let name = service.displayName(session)
            for channel in targets where channel.eventSet.contains(event) {
                let notice = AwayNotices.ended(ending.kind, of: session, name: name, hideCode: channel.hideCode,
                                               silent: delivery == .silent)
                send(notice, to: channel.kind, key: nil)
            }
        }
        // Continued after the limit (#511): once per reply, like an end.
        for session in sessions where session.id != ClaudeSessionSample.id {
            guard let resume = session.autoContinue, let key = resume.continuedKey else { continue }
            let id = "\(session.id)\u{2}\(key)"
            current.insert(id)
            guard endsReady, away, !ends.contains(id) else { continue }
            let delivery = PhoneAway.delivery(session, event: .continued)
            guard delivery != .skip else { continue }
            let name = service.displayName(session)
            for channel in targets where channel.eventSet.contains(.continued) {
                send(AwayNotices.continued(session, name: name, late: resume.late, silent: delivery == .silent),
                     to: channel.kind, key: nil)
            }
        }
        ends.formUnion(current)
        if ends.count > 2048 { ends = current }
        endsReady = true
    }

    private func scheduleResync(after delay: TimeInterval = 1.6) {
        resync?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.sync() } }
        resync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, delay), execute: work)
    }

    private func send(_ notice: AwayNotice, to kind: AwayChannelKind, key: String?) {
        guard let secret = secrets[kind] else { return }
        Task {
            let result = await post(notice, to: kind, secret: secret)
            if result.failed {
                problems[kind] = PhoneApprovalStrings.channelFailed(kind)
                // Posted again a little later, a few times; the request stays open meanwhile.
                if let key, open[key]?.settled == false {
                    let tries = (retries[key]?.tries ?? 0) + 1
                    if tries <= Self.retryLimit {
                        open[key] = nil
                        let due = Date().addingTimeInterval(Self.retryAfter * Double(tries))
                        retries[key] = (tries, due)
                        scheduleResync(after: due.timeIntervalSinceNow + 0.1)
                    }
                }
            } else {
                if problems[kind] == PhoneApprovalStrings.channelFailed(kind) { problems[kind] = nil }
                if let key { retries[key] = nil }
            }
            if kind == .discord, let key, let message = result.message, var entry = open[key] {
                entry.discord = message
                open[key] = entry
            }
        }
    }

    /// Edits Discord's post about a request to say how it ended.
    private func settle(_ key: String, _ outcome: PhoneOutcome, targets: [AwayChannelSettings]) {
        guard var entry = open[key], !entry.settled else { return }
        entry.settled = true
        open[key] = entry
        var notice = entry.notice
        notice.kind = .settled
        notice.outcome = AwayNotices.outcome(outcome)
        for channel in targets where channel.eventSet.contains(notice.event ?? .permission) {
            switch channel.kind {
            case .discord:
                guard let message = entry.discord, let secret = secrets[.discord],
                      let base = AwayChannelSecret.webURL(secret.url ?? "") else { continue }
                var edited = notice
                edited.detail = channel.hideCode ? nil : entry.notice.detail
                Task { _ = await http.send(AwayPayloads.discord(edited), to: AwayPayloads.discordMessage(base, message), method: "PATCH") }
            }
        }
    }

    /// Posts one notice; the message id Discord gave it.
    private func post(_ notice: AwayNotice, to kind: AwayChannelKind, secret: AwayChannelSecret) async -> AwayHTTP.Result {
        switch kind {
        case .discord:
            guard let url = AwayChannelSecret.webURL(secret.url ?? ""),
                  var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return .init(failed: true) }
            parts.queryItems = (parts.queryItems ?? []).filter { $0.name != "wait" } + [URLQueryItem(name: "wait", value: "true")]
            guard let waiting = parts.url else { return .init(failed: true) }
            return await http.send(AwayPayloads.discord(notice), to: waiting)
        }
    }


    // MARK: Helpers

    /// Discord's bot is linked and switched on (#497).
    static func discordBotOn(_ defaults: UserDefaults = .standard) -> Bool {
        PhoneSettings.load(defaults, keys: .discord).enabled && PhoneLink.load(defaults, keys: .discord) != nil
    }

    /// Discord's bot speaks in the webhook's place: on, and able to send.
    /// Kept in step with the bridge's `sends` on Windows and Linux.
    private func discordBotSends() -> Bool {
        Self.discordBotOn() && !TelegramBridge.discord.cannotSend
    }

    private static func key(_ session: String, _ request: String) -> String { session + "\u{1}" + request }

    private static func revision(_ ask: ClaudePermission) -> String? { ask.content.map { $0.revision(ask) } }

    private static func locked() -> Bool {
        KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: CGSessionCopyCurrentDictionary() as? [String: Any])
    }

    private static func idle() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}

/// HTTPS posts without cookies, cache or redirects.
final class AwayHTTP: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    struct Result {
        var failed = false
        /// The id of the message Discord made.
        var message: String?
    }

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.waitsForConnectivity = false
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private func request(_ url: URL, method: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Openbar/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Posts JSON; fails on anything but a 2xx.
    func send(_ body: [String: Any], to url: URL, method: String = "POST") async -> Result {
        var request = request(url, method: method, timeout: 20)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return Result(failed: true) }
        request.httpBody = data
        guard let (reply, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            return Result(failed: true)
        }
        let json = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any]
        return Result(failed: false, message: json?["id"] as? String)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}
