// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

// Notifications away from the computer through channels other than
// Telegram (#214): Discord, which only tells and edits its post once a
// request ends. What needs no network lives here: the settings, the
// secrets' shape and what each channel is sent. Windows follows the same
// cases in `windows/src-tauri/src/phone/`, both checked against
// `phone_cases.json`.

enum AwayChannelKind: String, CaseIterable, Codable, Hashable {
    case discord

    var title: String {
        switch self {
        case .discord: return "Discord"
        }
    }

    /// The keychain item that holds its secret.
    var secretName: String { "away-" + rawValue }
}

/// One channel as Settings keeps it; what reaches it is in the keychain.
struct AwayChannelSettings: Codable, Equatable, Identifiable {
    var kind: AwayChannelKind
    var enabled = true
    var events: [String] = AwayEvent.allCases.filter(AwayEvent.requests.contains).map(\.rawValue)
    /// Messages carry only the agent, the project and the kind of request.
    var hideCode = false

    var id: String { kind.rawValue }
    var eventSet: Set<AwayEvent> { Set(events.compactMap(AwayEvent.init(rawValue:))) }

    init(kind: AwayChannelKind) { self.kind = kind }

    /// The channels in Settings, one of each kind at most, in the order added.
    /// A kind this build doesn't have is passed over, not the whole list.
    static func load(_ defaults: UserDefaults = .standard) -> [AwayChannelSettings] {
        guard let text = defaults.string(forKey: DefaultsKey.notchSessionsAwayChannels),
              let list = try? JSONDecoder().decode([Known].self, from: Data(text.utf8)) else { return [] }
        var seen: Set<AwayChannelKind> = []
        return list.compactMap(\.channel).filter { seen.insert($0.kind).inserted }
    }

    /// One entry of the stored list, nil when it doesn't read.
    private struct Known: Decodable {
        let channel: AwayChannelSettings?
        init(from decoder: Decoder) throws { channel = try? AwayChannelSettings(from: decoder) }
    }

    static func save(_ channels: [AwayChannelSettings], _ defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(channels) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: DefaultsKey.notchSessionsAwayChannels)
    }
}

/// What a channel needs to reach the person, kept in the keychain as JSON.
struct AwayChannelSecret: Codable, Equatable {
    /// Discord: the webhook address to post to.
    var url: String?

    static func decode(_ text: String?) -> AwayChannelSecret? {
        guard let text else { return nil }
        return try? JSONDecoder().decode(AwayChannelSecret.self, from: Data(text.utf8))
    }

    var text: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }

    /// Everything the kind needs is there and reads.
    func complete(_ kind: AwayChannelKind) -> Bool {
        switch kind {
        case .discord: return AwayChannelSecret.webURL(url ?? "") != nil
        }
    }

    /// An http or https address with a host; nothing else is posted to.
    static func webURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

/// What every channel but Telegram is told about one thing, in plain words.
struct AwayNotice: Equatable {
    enum Kind: String {
        /// A session waits on the person.
        case request
        /// A request ended; Discord edits its post to say how.
        case settled
        /// A turn ended: finished, an error or a plan's limit.
        case ended
        /// Send a test message, from Settings.
        case test
    }

    var kind: Kind
    var event: AwayEvent?
    var agent: String
    var project: String
    var session: String
    /// "Wants to run a command.", "Finished.", …
    var summary: String
    /// The command, the change, the question or the last reply, cut short;
    /// nil with Don't send code on.
    var detail: String?
    /// How a request ended, for `settled`.
    var outcome: String?
    /// In quiet hours: delivered without a sound.
    var silent = false

    var title: String { session.isEmpty || session == project ? "\(agent) · \(project)" : "\(agent) · \(project) · \(session)" }
}

/// What the notices say, built from a session and its request.
enum AwayNotices {
    /// The longest detail a notice carries; the rest is on the computer.
    static let detailLimit = 500
    static let more = "The full request is on the computer."

    static func plain(_ ask: ClaudePermission) -> String {
        if ask.asksQuestions {
            return ask.questions.map { question in
                ([question.question] + question.options.map { "• " + $0.label }).joined(separator: "\n")
            }.joined(separator: "\n\n")
        }
        if PhoneMessages.isPlan(ask) { return ask.detail.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !ask.diffs.isEmpty {
            return ask.diffs.map { "\($0.change == .delete ? "deleted" : $0.change == .add ? "new" : "edit") \($0.path)" }
                .joined(separator: "\n")
        }
        return ask.detail.trimmingCharacters(in: .newlines)
    }

    /// The text cut to the limit, saying so where it was cut.
    static func cut(_ text: String, more note: String = more) -> String {
        let (shown, left) = PhoneHTML.clip(text, utf16: detailLimit)
        return left > 0 ? shown.trimmingCharacters(in: .whitespaces) + "…\n" + note : shown
    }

    static func request(_ ask: ClaudePermission, of session: ClaudeSession, name: String, hideCode: Bool,
                        silent: Bool) -> AwayNotice {
        let detail = plain(ask)
        return AwayNotice(kind: .request, event: AwayEvent.of(ask), agent: session.provider.displayName,
                          project: session.project, session: name, summary: PhoneMessages.kind(ask),
                          detail: hideCode || detail.isEmpty ? nil : cut(detail), silent: silent)
    }

    static func ended(_ kind: SessionSoundKind, of session: ClaudeSession, name: String, hideCode: Bool,
                      silent: Bool) -> AwayNotice {
        let summary: String
        switch kind {
        case .error: summary = "Stopped on an error."
        case .limit: summary = "Stopped at its usage limit."
        default: summary = "Finished."
        }
        let last = session.turnText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let detail = !hideCode && kind == .finished && !last.isEmpty ? cut(last, more: "The rest is on the computer.") : nil
        return AwayNotice(kind: .ended, event: AwayEvent.of(kind, session), agent: session.provider.displayName,
                          project: session.project, session: name, summary: summary, detail: detail, silent: silent)
    }

    /// Openbar continued the session after its limit reset (#511).
    static func continued(_ session: ClaudeSession, name: String, late: Bool, silent: Bool) -> AwayNotice {
        AwayNotice(kind: .ended, event: .continued, agent: session.provider.displayName, project: session.project,
                   session: name, summary: PhoneMessages.continuedSummary(late: late), detail: nil, silent: silent)
    }

    static func test() -> AwayNotice {
        AwayNotice(kind: .test, event: nil, agent: "Openbar", project: "Test", session: "",
                   summary: "Test from Openbar. Requests from your sessions come here while you’re away from the computer.",
                   detail: nil)
    }

    /// How a request ended, in Discord's own words (Telegram ends with a short mark).
    static func outcome(_ outcome: PhoneOutcome) -> String {
        switch outcome {
        case .allowed: return "Allowed from your phone"
        case .always: return "Always allowed from your phone"
        case .denied: return "Denied from your phone"
        case .planApproved: return "Plan approved from your phone"
        case .keptPlanning: return "Kept planning, from your phone"
        case .answered: return "Answered from your phone"
        case .skipped: return "Skipped from your phone"
        case .answeredElsewhere: return "Answered on the computer"
        case .gone: return "No longer waiting"
        case .changed: return "The request changed"
        case .failed: return "That didn’t reach the session"
        }
    }
}

/// The body each channel is sent.
enum AwayPayloads {
    /// Where a post is edited: the webhook's messages, keeping its thread_id,
    /// since Discord finds a post in a thread or forum only with it.
    static func discordMessage(_ webhook: URL, _ message: String) -> URL {
        guard var parts = URLComponents(url: webhook, resolvingAgainstBaseURL: false) else { return webhook }
        let thread = (parts.queryItems ?? []).filter { $0.name == "thread_id" }
        parts.path += "/messages/" + message
        parts.queryItems = thread.isEmpty ? nil : thread
        return parts.url ?? webhook
    }

    /// Discord's markdown, at most 2,000 characters, never pinging anyone.
    static func discord(_ notice: AwayNotice) -> [String: Any] {
        var lines = ["**\(discordEscape(notice.title))**", discordEscape(notice.summary)]
        if let detail = notice.detail {
            lines.append("```\n\(detail.replacingOccurrences(of: "```", with: "`\u{200B}``"))\n```")
        }
        if let outcome = notice.outcome { lines.append("*\(discordEscape(outcome))*") }
        var body: [String: Any] = ["content": PhoneHTML.clip(lines.joined(separator: "\n"), utf16: 1990).text,
                                   "allowed_mentions": ["parse": [String]()]]
        // Discord's @silent: delivered without a push.
        if notice.silent { body["flags"] = 4096 }
        return body
    }

    static func discordEscape(_ text: String) -> String {
        var out = ""
        for character in text {
            if "\\*_~`|>[]".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }
}
