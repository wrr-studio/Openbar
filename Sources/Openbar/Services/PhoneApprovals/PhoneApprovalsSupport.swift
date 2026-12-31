// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

// Phone approvals through a Telegram bot (#214). What needs no network and no
// window lives here: the settings, when a message may go out, what it says
// and which buttons it carries, the linking code, and the record of what was
// answered from the phone. Windows follows the same cases in
// `windows/src-tauri/src/phone/messages.rs`, both checked against
// `windows/src-tauri/src/phone/phone_cases.json`.

/// What a channel away from the computer can be told of (#214).
enum AwayEvent: String, CaseIterable, Codable, Hashable {
    /// A request that needs a yes or no: a tool, a change, a plan.
    case permission
    case question
    case finished
    case error
    /// Stopped at a plan's usage limit.
    case limit
    /// Openbar continued it once its limit reset (#511).
    case continued

    static let all = Set(allCases)
    /// What a channel added in Settings starts with.
    static let requests: Set<AwayEvent> = [.permission, .question]

    /// Events written as `permission,question`; unknown words are skipped.
    static func parse(_ text: String?) -> Set<AwayEvent>? {
        guard let text else { return nil }
        return Set(text.split(separator: ",").compactMap { AwayEvent(rawValue: $0.trimmingCharacters(in: .whitespaces)) })
    }

    static func text(_ events: Set<AwayEvent>) -> String {
        allCases.filter(events.contains).map(\.rawValue).joined(separator: ",")
    }

    /// The event a request is: a question, or anything else that waits for a yes.
    static func of(_ ask: ClaudePermission) -> AwayEvent { ask.asksQuestions ? .question : .permission }

    /// The event a turn's end is, for the session as it stands: one that ended
    /// on a question the agent can't go on without is a question (#658), as
    /// its sound is.
    static func of(_ kind: SessionSoundKind, _ session: ClaudeSession) -> AwayEvent? {
        kind == .finished && session.endsAsking && session.needsAnswer ? .question : of(kind)
    }

    /// The event a session's end is, as the island's sounds tell them apart.
    static func of(_ kind: SessionSoundKind) -> AwayEvent? {
        switch kind {
        case .finished: return .finished
        case .error: return .error
        case .limit: return .limit
        default: return nil
        }
    }
}

/// What the person set for one bot channel (Telegram or Discord, #497), and
/// for when anything goes out at all, which every channel shares.
struct PhoneSettings: Equatable {
    var enabled = false
    /// Minutes without keyboard or mouse input before messages go out, on every channel.
    var awayMinutes = 5
    /// Messages go out even while the person sits at the computer, on every channel.
    var sendAlways = false
    /// Messages carry only the agent, the project and the kind of request.
    var hideCode = false
    /// What the channel is told of.
    var events = AwayEvent.all
    /// A card per session, kept up to date with what it does.
    var feed = true
    /// /screen sends a screenshot of this Mac's screen.
    var screenshots = true

    static let awayChoices = [1, 2, 5, 10, 15, 30]

    static func load(_ defaults: UserDefaults = .standard, keys: PhoneKeys = .telegram) -> PhoneSettings {
        var settings = PhoneSettings()
        settings.enabled = defaults.object(forKey: keys.enabled) as? Bool ?? false
        settings.awayMinutes = max(1, defaults.object(forKey: DefaultsKey.notchSessionsPhoneAwayMinutes) as? Int ?? 5)
        settings.sendAlways = defaults.object(forKey: DefaultsKey.notchSessionsPhoneSendAlways) as? Bool ?? false
        settings.hideCode = defaults.object(forKey: keys.hideCode) as? Bool ?? false
        settings.events = AwayEvent.parse(defaults.string(forKey: keys.events)) ?? AwayEvent.all
        settings.feed = defaults.object(forKey: keys.feed) as? Bool ?? true
        settings.screenshots = defaults.object(forKey: keys.screenshots) as? Bool ?? true
        return settings
    }
}

/// A session's place in the chat with the bot: its own thread (when the bot
/// has threads on), and whether its figure was shown yet.
struct PhoneTopicRecord: Codable, Equatable {
    var thread: Int64?
    var name: String
    var intro = false
    /// When it was last used, so the oldest go first past the limit.
    var used = Date()

    static let most = 200

    static func load(_ defaults: UserDefaults = .standard, keys: PhoneKeys = .telegram) -> [String: PhoneTopicRecord] {
        guard let text = defaults.string(forKey: keys.topics) else { return [:] }
        return (try? JSONDecoder().decode([String: PhoneTopicRecord].self, from: Data(text.utf8))) ?? [:]
    }

    static func save(_ records: [String: PhoneTopicRecord], _ defaults: UserDefaults = .standard, keys: PhoneKeys = .telegram) {
        var records = records
        if records.count > most {
            for (id, _) in records.sorted(by: { $0.value.used < $1.value.used }).prefix(records.count - most) { records[id] = nil }
        }
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: keys.topics)
    }
}

/// The chat linked to this computer: in Telegram the private chat with the
/// bot, in Discord a server's channel or the bot's DM (#497). Only its
/// person, there, is listened to.
struct PhoneLink: Codable, Equatable {
    let chat: Int64
    let user: Int64
    /// How the person goes by on the channel, to show in Settings.
    let name: String

    static func load(_ defaults: UserDefaults = .standard, keys: PhoneKeys = .telegram) -> PhoneLink? {
        guard let text = defaults.string(forKey: keys.link) else { return nil }
        return try? JSONDecoder().decode(PhoneLink.self, from: Data(text.utf8))
    }

    func save(_ defaults: UserDefaults = .standard, keys: PhoneKeys = .telegram) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: keys.link)
    }

    static func clear(_ defaults: UserDefaults = .standard, keys: PhoneKeys = .telegram) {
        defaults.removeObject(forKey: keys.link)
        defaults.removeObject(forKey: keys.bot)
        defaults.removeObject(forKey: keys.topics)
    }
}

/// When a message may go out, and whether it sounds.
enum PhoneAway {
    /// Away: the screen is locked, or nobody touched the keyboard or mouse for
    /// the minutes set; or the person asked for messages all the time.
    static func sends(_ settings: PhoneSettings, locked: Bool, idle: TimeInterval) -> Bool {
        settings.sendAlways || locked || idle >= Double(max(1, settings.awayMinutes)) * 60
    }

    /// How a message about a session goes out: never for a session or folder
    /// the person muted or hid; without a sound in the island's quiet hours,
    /// where a permission ask may still sound as the island lets it.
    enum Delivery: String, Equatable {
        case skip
        case ring
        case silent
    }

    static func delivery(_ session: ClaudeSession, event: AwayEvent, hours: SessionQuiet.Hours, at now: Date,
                         focusOn: Bool?, calendar: Calendar = .current) -> Delivery {
        guard session.quiet == nil else { return .skip }
        return hours.allows(event == .permission, at: now, focusOn: focusOn, calendar: calendar) ? .ring : .silent
    }

    /// The island's quiet hours as they stand, with Focus where they ask for it.
    static func delivery(_ session: ClaudeSession, event: AwayEvent, now: Date = Date()) -> Delivery {
        let hours = SessionQuiet.Hours.load()
        return delivery(session, event: event, hours: hours, at: now, focusOn: SessionQuiet.FocusReading.shared.current(hours))
    }

    static func minute(of date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// The one-time code that links a Telegram chat: sent to the bot as is, or by
/// the `t.me/<bot>?start=<code>` link, which sends `/start <code>`.
enum PhoneLinkCode {
    /// Letters and digits that can't be mistaken for one another.
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    static let length = 8
    static let validFor: TimeInterval = 10 * 60
    /// Wrong codes allowed before the code stops working.
    static let tries = 5

    static func make() -> String {
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &generator)! })
    }

    /// The code a message carries, in capitals without spaces or dashes.
    static func code(in text: String) -> String? {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.lowercased().hasPrefix("/start") {
            body = String(body.dropFirst("/start".count))
            // "/start@bot CODE" in a group; private chats send "/start CODE".
            if body.hasPrefix("@") { body = String(body.drop { !$0.isWhitespace }) }
        }
        let code = body.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard code.count == length, code.allSatisfy({ alphabet.contains($0) }) else { return nil }
        return code
    }

    /// The link that opens the bot in Telegram with the code filled in.
    static func link(bot: String, code: String) -> String { "https://t.me/\(bot)?start=\(code)" }

    /// Whether a code someone sent is a try: always, but for a Discord
    /// server channel's message not to the bot (#497), whose right code still
    /// links while a wrong one is someone else's word.
    static func counts(_ code: String, expected: String, addressed: Bool?) -> Bool {
        code == expected || addressed != false
    }
}

/// A button's data in Telegram (at most 64 bytes): which run of Openbar made
/// it and its number in that run, so a tap on a message an earlier run sent
/// can never answer a request of this one.
enum PhoneCallback {
    static func newRun() -> String {
        let letters = Array("abcdefghijkmnopqrstuvwxyz23456789")
        var generator = SystemRandomNumberGenerator()
        return String((0..<6).map { _ in letters.randomElement(using: &generator)! })
    }

    static func data(run: String, number: Int) -> String { "\(run):\(number)" }

    static func parse(_ data: String) -> (run: String, number: Int)? {
        let parts = data.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, let number = Int(parts[1]), number >= 0 else { return nil }
        return (String(parts[0]), number)
    }
}

/// What a button does.
enum PhoneAction: Equatable {
    case allow
    /// Claude Code's rules for next time; for Codex, every request of the turn under way.
    case always
    case deny
    /// A plan approved into this mode, or plainly when it offers none.
    case approvePlan(ClaudePlanMode?)
    case keepPlanning
    /// Picks (or for several, toggles) one option of one question.
    case pick(question: Int, option: Int)
    /// Sends the options picked so far.
    case send
    case skip
    /// The next message goes to the card's session.
    case write
    /// Stops the card's session's turn, as the island's Stop does.
    case stop
    /// Sends a typed message that waited for its session to be picked.
    case deliver(Int)
    /// New session: the folder picked from the list the message offered.
    case newIn(Int)
    /// New session: the agent.
    case newWith(ClaudeSessionProvider)
    /// New session: the model, by its place in the list the step offered
    /// (#497). A step's buttons answer only while it is the latest.
    case newModel(step: Int, index: Int)
    /// New session: the effort ("" for the model's default).
    case newEffort(step: Int, effort: String)
    /// /model: the session's next model, by its place in the list offered.
    case model(step: Int, index: Int)
    /// /model: the session's next effort ("" for the model's default).
    case effort(step: Int, effort: String)
    /// /mode: the session's mode (#497), from the step's buttons only.
    case mode(step: Int, mode: PhoneMode)
    /// /resume: a row of the list the step offered.
    case resume(step: Int, index: Int)
    /// /resume: how the row picked comes back.
    case resumeHow(step: Int, background: Bool)
    /// A step of finishing the session's work (#618).
    case finish(PhoneFinishing.Take)
    /// The test message's buttons, which answer nothing.
    case test(allow: Bool)
}

struct PhoneButton: Equatable {
    let title: String
    let action: PhoneAction
}

/// A message to the phone: HTML text Telegram renders, and rows of buttons.
struct PhoneMessage: Equatable {
    var text: String
    var buttons: [[PhoneButton]] = []
}

/// How a request ended, told at the foot of its message.
enum PhoneOutcome: Equatable {
    case allowed
    case always
    case denied
    case planApproved(String?)
    case keptPlanning
    case answered([String])
    case skipped
    case answeredElsewhere
    case gone
    case changed
    case failed
}

extension PhoneOutcome {
    /// How a request answered from the phone, through any channel, ended.
    init(_ verdict: ClaudePhoneAnswer.Verdict) {
        switch verdict {
        case .allowed: self = .allowed
        case .always: self = .always
        case .denied: self = .denied
        case .planApproved: self = .planApproved(nil)
        case .keptPlanning: self = .keptPlanning
        case .answered: self = .answered([])
        case .skipped: self = .skipped
        }
    }

    /// A request that is no longer waiting: answered from the phone through
    /// another channel, on the computer, or gone with its session.
    static func ended(_ request: String, in session: ClaudeSession?) -> PhoneOutcome {
        guard let session else { return .gone }
        return session.phoneAnswers.last { $0.id == request }.map { PhoneOutcome($0.verdict) } ?? .answeredElsewhere
    }
}

/// Escapes text for Telegram's HTML: only &, < and > mean anything there.
enum PhoneHTML {
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// An agent's Markdown in Telegram's HTML: **bold**, *italic*, `code`,
    /// ~~struck~~, [links](https://…), a link to a file as its label,
    /// headings in bold, list items as •, quoted lines as plain lines and
    /// fenced code as monospace lines. A mark
    /// without its pair stays as typed, so every tag closes (Telegram refuses
    /// one that doesn't). Kept in step with messages::markdown on Windows and
    /// Linux (phone_cases.json "markdown"); it counts Unicode scalars as Rust
    /// counts chars.
    static func markdown(_ text: String) -> String {
        var lines: [String] = []
        var fenced = false
        for line in text.components(separatedBy: "\n") {
            if trimmedStart(line).hasPrefix("```") {
                fenced.toggle()
                continue
            }
            if fenced {
                lines.append(line.unicodeScalars.allSatisfy(\.properties.isWhitespace) ? "" : "<code>\(escape(line))</code>")
                continue
            }
            lines.append(markdownLine(line))
        }
        return lines.joined(separator: "\n")
    }

    private static func string(_ scalars: some Sequence<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    private static func trimmedStart(_ text: String) -> String {
        string(text.unicodeScalars.drop { $0.properties.isWhitespace })
    }

    private static func markdownLine(_ line: String) -> String {
        let rest = trimmedStart(line)
        let indent = string(line.unicodeScalars.prefix(line.unicodeScalars.count - rest.unicodeScalars.count))
        let scalars = Array(rest.unicodeScalars)
        let hashes = scalars.prefix { $0 == "#" }.count
        if (1...6).contains(hashes), hashes < scalars.count, scalars[hashes] == " " {
            let title = string(scalars[hashes...]).trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? "" : "<b>\(inline(title))</b>"
        }
        for bullet in ["- ", "* ", "+ "] where rest.hasPrefix(bullet) {
            return indent + "• " + inline(string(rest.unicodeScalars.dropFirst(2)))
        }
        if rest.hasPrefix(">") {
            let quoted = string(rest.unicodeScalars.dropFirst())
            return inline(quoted.hasPrefix(" ") ? string(quoted.unicodeScalars.dropFirst()) : quoted)
        }
        return inline(line)
    }

    private static func escapeScalar(_ scalar: Unicode.Scalar, into out: inout String) {
        switch scalar {
        case "&": out += "&amp;"
        case "<": out += "&lt;"
        case ">": out += "&gt;"
        default: out.unicodeScalars.append(scalar)
        }
    }

    /// Letters and numbers, as Rust's char::is_alphanumeric reads them.
    private static func isWord(_ scalar: Unicode.Scalar?) -> Bool {
        guard let scalar else { return false }
        let p = scalar.properties
        return p.isAlphabetic || [.decimalNumber, .letterNumber, .otherNumber].contains(p.generalCategory)
    }

    /// Text between two marks: not empty, and not starting or ending in a space.
    private static func markable(_ inner: ArraySlice<Unicode.Scalar>) -> Bool {
        guard let first = inner.first, let last = inner.last else { return false }
        return !first.properties.isWhitespace && !last.properties.isWhitespace
    }

    /// Code written in prose (`handlers[name](args)`): a bracket right
    /// after a letter, a digit or `_` opens no link.
    private static func glued(_ before: Unicode.Scalar?) -> Bool {
        isWord(before) || before == "_"
    }

    /// A label with something to show: not only spaces.
    private static func worded(_ label: ArraySlice<Unicode.Scalar>) -> Bool {
        label.contains { !$0.properties.isWhitespace }
    }

    /// The `)` that closes a link to a file on the computer, its target
    /// starting at `start`: `<…>` up to its `>`, or a target with no spaces,
    /// its own brackets balanced (`app/(group)/page.tsx`). Nil for anything
    /// else, which then stays as typed.
    private static func localLink(_ c: [Unicode.Scalar], from start: Int) -> Int? {
        guard start < c.count else { return nil }
        if c[start] == "<" {
            guard let close = (start + 1..<c.count).first(where: { c[$0] == ">" || c[$0] == "<" }), c[close] == ">",
                  close + 1 < c.count, c[close + 1] == ")" else { return nil }
            return localTarget(string(c[start...close])) ? close + 1 : nil
        }
        var depth = 0
        var j = start
        while j < c.count {
            let ch = c[j]
            if ch.properties.isWhitespace { return nil }
            if ch == "(" { depth += 1 }
            if ch == ")" {
                if depth == 0 { break }
                depth -= 1
            }
            j += 1
        }
        guard j < c.count, j > start else { return nil }
        return localTarget(string(c[start..<j])) ? j : nil
    }

    /// A link's target that is a file on the computer: a path (absolute,
    /// from home, relative with a folder, or a name with an extension), bare
    /// or in <angle brackets>, a file:// address or a Windows drive. Not a
    /// scheme (mailto:, javascript:, ftp:), a web address written without
    /// one (www.…, example.com/…, //cdn…), an #anchor, a bare word or a
    /// number such as v1.2. The same as
    /// messages::local_target on Windows and Linux.
    static func localTarget(_ url: String) -> Bool {
        var s = Array(url.unicodeScalars)
        while s.first == " " { s.removeFirst() }
        while s.last == " " { s.removeLast() }
        if s.count >= 2, s.first == "<", s.last == ">" { s = Array(s[1..<(s.count - 1)]) }
        guard let first = s.first else { return false }
        let lower = Array(string(s).lowercased().unicodeScalars)
        func letter(_ c: Unicode.Scalar) -> Bool { c.isASCII && c.properties.isAlphabetic }
        if lower.starts(with: "file://".unicodeScalars) { return true }
        // An anchor, a query, or a web address without its scheme (//cdn…).
        if first == "#" || first == "?" || s.starts(with: "//".unicodeScalars) { return false }
        if s.count >= 3, letter(first), s[1] == ":", s[2] == "\\" || s[2] == "/" { return true }
        if lower.starts(with: "www.".unicodeScalars) { return false }
        // A scheme is a letter, then letters, digits, + . or -, then a colon.
        if letter(first), let colon = s.firstIndex(of: ":"),
           s[1..<colon].allSatisfy({ letter($0) || ("0"..."9").contains($0) || $0 == "+" || $0 == "." || $0 == "-" }) {
            return false
        }
        let folder = s.firstIndex { $0 == "/" || $0 == "\\" } ?? s.count
        // example.com/page: a first part with a dot is a site, not a folder.
        if folder < s.count, first != ".", s[..<folder].contains(".") { return false }
        if first == "/" || first == "\\" || first == "~" || first == "." || folder < s.count { return true }
        // A name with an extension that has a letter: not v1.2 or 0.5.
        guard let dot = s.lastIndex(of: "."), dot > 0 else { return false }
        return s[(dot + 1)...].contains(where: letter)
    }

    private static func inline(_ text: String) -> String {
        let c = Array(text.unicodeScalars)
        var out = ""
        var i = 0
        func at(_ k: Int) -> Unicode.Scalar? { k >= 0 && k < c.count ? c[k] : nil }
        while i < c.count {
            let ch = c[i]
            let next = at(i + 1)
            if ch == "`", let end = (i + 1..<c.count).first(where: { c[$0] == "`" }), end > i + 1 {
                out += "<code>"
                c[(i + 1)..<end].forEach { escapeScalar($0, into: &out) }
                out += "</code>"
                i = end + 1
                continue
            }
            var pair: (tag: String, mark: Unicode.Scalar)?
            if ch == "*", next == "*" { pair = ("b", "*") }
            if ch == "_", next == "_" { pair = ("b", "_") }
            if ch == "~", next == "~" { pair = ("s", "~") }
            if let (tag, mark) = pair {
                var closing: Int?
                var j = i + 2
                while j + 1 < c.count {
                    if c[j] == mark, c[j + 1] == mark { closing = j; break }
                    j += 1
                }
                if let end = closing, markable(c[(i + 2)..<end]),
                   mark != "_" || (!isWord(at(i - 1)) && !isWord(at(end + 2))) {
                    out += "<\(tag)>\(inline(string(c[(i + 2)..<end])))</\(tag)>"
                    i = end + 2
                    continue
                }
            }
            if ch == "*" || ch == "_", next != ch,
               let end = (i + 1..<c.count).first(where: { c[$0] == ch && at($0 + 1) != ch }),
               markable(c[(i + 1)..<end]),
               ch != "_" || (!isWord(at(i - 1)) && !isWord(at(end + 1))) {
                out += "<i>\(inline(string(c[(i + 1)..<end])))</i>"
                i = end + 1
                continue
            }
            // An image of a file on the computer shows its words, as a link
            // to one does below; the picture itself follows the reply.
            if ch == "!", next == "[", !glued(at(i - 1)), let close = (i + 2..<c.count).first(where: { c[$0] == "]" }),
               at(close + 1) == "(", worded(c[(i + 2)..<close]), let end = localLink(c, from: close + 2) {
                out += inline(string(c[(i + 2)..<close]))
                i = end + 1
                continue
            }
            if ch == "[", let close = (i + 1..<c.count).first(where: { c[$0] == "]" }), at(close + 1) == "(" {
                let label = string(c[(i + 1)..<close])
                if let end = (close + 2..<c.count).first(where: { c[$0] == ")" }) {
                    let url = string(c[(close + 2)..<end])
                    if !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       url.hasPrefix("https://") || url.hasPrefix("http://"),
                       !url.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0 == "\"" }) {
                        out += "<a href=\"\(escape(url))\">\(inline(label))</a>"
                        i = end + 1
                        continue
                    }
                }
                // A link to a file on the computer can't be opened on the
                // phone: its label stays, as Claude Code shows it.
                // After a `!` it is an image the rule above left as typed.
                if !glued(at(i - 1)), at(i - 1) != "!", worded(c[(i + 1)..<close]),
                   let end = localLink(c, from: close + 2) {
                    out += inline(label)
                    i = end + 1
                    continue
                }
            }
            escapeScalar(ch, into: &out)
            i += 1
        }
        return out
    }

    /// The text cut to whole characters within a count of UTF-16 units, the
    /// length Telegram measures, with how many characters (Unicode scalars, as
    /// the island counts them) were left out.
    static func clip(_ text: String, utf16 limit: Int) -> (text: String, left: Int) {
        guard text.utf16.count > limit else { return (text, 0) }
        var used = 0
        var end = text.startIndex
        for index in text.indices {
            let size = text[index].utf16.count
            guard used + size <= limit else { break }
            used += size
            end = text.index(after: index)
        }
        let shown = String(text[..<end])
        return (shown, text.unicodeScalars.count - shown.unicodeScalars.count)
    }
}

/// A session's own thread (forum topic) in the chat with the bot: its name and
/// icon color. Kept in step with messages::topic_name / topic_color
/// (phone_cases.json "topics").
enum PhoneTopic {
    /// The colors Telegram allows for a topic's icon.
    static let palette = [7322096, 16766590, 13338331, 9367192, 16749490, 16478047]

    static func name(project: String, name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = name.isEmpty || name == project ? project : "\(project) · \(name)"
        return PhoneHTML.clip(full, utf16: 128).text
    }

    static func color(_ session: String) -> Int {
        palette[session.utf8.reduce(0) { $0 + Int($1) } % palette.count]
    }
}

/// The pictures an agent's words point at: file paths ending in an image
/// extension, resolved against the session's folder. What is between
/// backticks is one piece, spaces and all, and so is a Markdown image's
/// address (`![alt](path)`, `![alt](<path>)`) and a picture's path in angle
/// brackets. A `file://` address counts as the file it names; any other
/// address (http, https…) is no file here. Kept in step with
/// messages::image_paths (phone_cases.json "images").
enum PhoneImages {
    static let extensions = [".png", ".jpg", ".jpeg", ".gif", ".webp"]
    static let most = 4
    /// Telegram's limit for a photo.
    static let maxBytes = 10_000_000

    static func paths(in text: String, cwd: String, home: String) -> [String] {
        let chars = Array(text)
        var pieces: [String] = []
        var rest = ""
        var index = 0
        while index < chars.count {
            let character = chars[index]
            if character == "`" {
                if let close = chars[(index + 1)...].firstIndex(of: "`") {
                    pieces.append(String(chars[(index + 1)..<close]).trimmingCharacters(in: .whitespacesAndNewlines))
                    index = close + 1
                } else {
                    // An unpaired backtick: what follows it is ordinary text.
                    index += 1
                }
                rest.append(" ")
                continue
            }
            if character == "!", let (address, next) = markdownImage(chars, at: index) {
                // The address alone: the alt text describes the picture.
                pieces.append(address)
                rest.append(" ")
                index = next
                continue
            }
            if character == "<", let close = bracketed(chars, at: index) {
                let inside = String(chars[(index + 1)..<close]).trimmingCharacters(in: .whitespacesAndNewlines)
                if isImage(inside), !inside.contains("\"") {
                    pieces.append(inside)
                    rest.append(" ")
                    index = close + 1
                    continue
                }
            }
            rest.append(character)
            index += 1
        }
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "`\"'()[]<>"))
        pieces += rest.components(separatedBy: separators)
        var found: [String] = []
        for raw in pieces {
            var piece = raw
            while let last = piece.last, ".,;:!?".contains(last) { piece.removeLast() }
            if piece.prefix(5).lowercased() == "file:" {
                guard let path = filePath(piece) else { continue }
                piece = path
            }
            guard !piece.isEmpty, !piece.contains("://"), isImage(piece) else { continue }
            let path = resolve(piece, cwd: cwd, home: home)
            if !found.contains(path) { found.append(path) }
            if found.count == most { break }
        }
        return found
    }

    /// What a turn's pictures are looked for in, besides its commands: its
    /// last reply first, then every reply of the turn (from `since`, when it
    /// began) in order, since a picture named on the way counts too.
    static func turnTexts(lastText: String?, chat: [ClaudeChatMessage], since: Date?) -> [String] {
        var texts = lastText.map { [$0] } ?? []
        if let since {
            texts += chat.filter { $0.role == .assistant && $0.at >= since }.map(\.text)
        }
        return texts
    }

    /// The tools whose commands can make a picture: Bash, Codex's Command, PowerShell.
    static let shells: Set<String> = ["Bash", "Command", "PowerShell"]

    /// The commands a turn that began at `since` ran.
    static func turnCommands(_ timeline: [ClaudeToolUse], since: Date?) -> [String] {
        guard let since else { return [] }
        return timeline.filter { shells.contains($0.name) && $0.started >= since }.compactMap(\.summary)
    }

    /// The files a turn may have pictures in, in order: those its replies
    /// name, whatever their age, and those its commands name, which must be
    /// newer than the turn to be its own (a few seconds for the clocks).
    static func turnFiles(texts: [String], commands: [String], since: Date?, cwd: String,
                          home: String) -> [(path: String, since: Date?)] {
        let named = texts.flatMap { paths(in: $0, cwd: cwd, home: home) }.map { (path: $0, since: Date?.none) }
        guard let since else { return named }
        let made = commands.flatMap { paths(in: $0, cwd: cwd, home: home) }
        return named + made.map { (path: $0, since: since.addingTimeInterval(-5)) }
    }

    /// The same, for a session's last turn: what its page shows (#659).
    static func turnFiles(of session: ClaudeSession, home: String) -> [(path: String, since: Date?)] {
        turnFiles(texts: turnTexts(lastText: session.turnText, chat: session.chat, since: session.turnStarted),
                  commands: turnCommands(session.timeline, since: session.turnStarted), since: session.turnStarted,
                  cwd: session.cwd, home: home)
    }

    static func isImage(_ path: String) -> Bool {
        let lower = path.lowercased()
        return extensions.contains { lower.hasSuffix($0) }
    }

    /// A path as written, from the home folder, or from the session's
    /// folder. A Windows path (`C:\…`, `\\server\…`) is whole already.
    private static func resolve(_ piece: String, cwd: String, home: String) -> String {
        let bytes = Array(piece.utf8)
        let drive = bytes.count > 2 && bytes[1] == UInt8(ascii: ":") && (bytes[2] == UInt8(ascii: "\\") || bytes[2] == UInt8(ascii: "/"))
        if piece.hasPrefix("/") || piece.hasPrefix("\\\\") || drive { return piece }
        if piece.hasPrefix("~/") || piece.hasPrefix("~\\") { return home + "/" + piece.dropFirst(2) }
        let relative = piece.hasPrefix("./") || piece.hasPrefix(".\\") ? String(piece.dropFirst(2)) : piece
        return cwd + "/" + relative
    }

    /// The closing `>` of the angle bracket at `open`, on the same line,
    /// with no other `<` before it.
    private static func bracketed(_ chars: [Character], at open: Int) -> Int? {
        guard let at = chars[(open + 1)...].firstIndex(where: { $0 == ">" || $0 == "<" || $0.isNewline }),
              chars[at] == ">" else { return nil }
        return at
    }

    /// A Markdown image starting at `bang` (`![alt](address)`, the address
    /// maybe in angle brackets, maybe followed by a title), on one line: its
    /// address, and where the text after it starts.
    private static func markdownImage(_ chars: [Character], at bang: Int) -> (String, Int)? {
        guard bang + 1 < chars.count, chars[bang + 1] == "[",
              let close = chars[(bang + 2)...].firstIndex(where: { $0 == "]" || $0.isNewline }),
              chars[close] == "]", close + 1 < chars.count, chars[close + 1] == "(" else { return nil }
        let start = close + 2
        let address: String
        let after: Int
        if start < chars.count, chars[start] == "<" {
            guard let end = bracketed(chars, at: start) else { return nil }
            address = String(chars[(start + 1)..<end])
            after = end + 1
        } else {
            let end = chars[start...].firstIndex { $0 == ")" || $0.isWhitespace } ?? chars.count
            address = String(chars[start..<end])
            after = end
        }
        // A title may follow the address; the image ends at its `)`.
        guard let end = chars[after...].firstIndex(where: { $0 == ")" || $0.isNewline }), chars[end] == ")" else { return nil }
        return (address.trimmingCharacters(in: .whitespacesAndNewlines), end + 1)
    }

    /// The file a `file://` address names on this computer: `file:///…` or
    /// `file://localhost/…`, its `%xx` escapes decoded, a Windows drive's
    /// (`file:///C:/x`) as `C:\x`. Nil for a file on another computer or an
    /// address that doesn't decode.
    static func filePath(_ url: String) -> String? {
        let rest = url.dropFirst(5)
        guard rest.hasPrefix("//") else { return nil }
        let afterSlashes = rest.dropFirst(2)
        guard let slash = afterSlashes.firstIndex(of: "/") else { return nil }
        let host = afterSlashes[..<slash]
        guard host.isEmpty || host.lowercased() == "localhost",
              let path = percentDecoded(String(afterSlashes[slash...])) else { return nil }
        let bytes = Array(path.utf8)
        let letter = bytes.count > 1 && ((bytes[1] >= 65 && bytes[1] <= 90) || (bytes[1] >= 97 && bytes[1] <= 122))
        let drive = bytes.count >= 3 && letter && bytes[2] == UInt8(ascii: ":") && (bytes.count == 3 || bytes[3] == UInt8(ascii: "/"))
        return drive ? String(path.dropFirst()).replacingOccurrences(of: "/", with: "\\") : path
    }

    /// `%xx` escapes as the bytes they stand for; a `%` without two hex
    /// digits after it stays as it is. Nil when the bytes aren't UTF-8.
    private static func percentDecoded(_ text: String) -> String? {
        let bytes = Array(text.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        func hex(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 48...57: return byte - 48
            case 65...70: return byte - 55
            case 97...102: return byte - 87
            default: return nil
            }
        }
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%"), index + 2 < bytes.count,
               let high = hex(bytes[index + 1]), let low = hex(bytes[index + 2]) {
                out.append(high * 16 + low)
                index += 3
            } else {
                out.append(bytes[index])
                index += 1
            }
        }
        return String(bytes: out, encoding: .utf8)
    }
}

/// Which ends of turns went to the phone already, or never will: those seen
/// on the first look after the bridge began listening, or while the person
/// was at the computer, and any turn that ended before listening began,
/// however many looks later its session is listed or its transcript read
/// (right after a restart, say). Kept in step with the bridge's `ends` and
/// `ready_at`.
struct PhoneEnds {
    private(set) var seen: Set<String> = []
    private(set) var ready = false
    /// When listening began: at the start, or when switched on, linked or
    /// given a token later. Nothing that ended or was written before goes.
    private(set) var since: Date
    /// Listening stopped since: it begins again at the next look.
    private var stopped = false

    init(since: Date = Date()) { self.since = since }

    /// A look begins: the first one after listening stopped marks when it
    /// began again. A clock set back moves it back too, or nothing that
    /// comes from here on would be news.
    mutating func look(at now: Date) {
        if !ready, stopped {
            since = now
            stopped = false
        }
        since = min(since, now)
    }

    /// Whether the end `id`, of a turn that ended `at`, is news.
    func isNew(_ id: String, endedAt at: Date?) -> Bool {
        ready && !seen.contains(id) && at.map { $0 >= since } != false
    }

    /// The look is over: the ends it saw are known from now on.
    mutating func looked(_ current: Set<String>) {
        seen.formUnion(current)
        if seen.count > 2048 { seen = current }
        ready = true
    }

    /// Listening stopped: the next look starts afresh.
    mutating func reset() {
        ready = false
        stopped = true
    }
}

/// Which of the agent's replies may still go to its session's thread.
enum PhoneFeed {
    /// Written since the bridge began listening (a transcript read late,
    /// right after a restart, holds older words), not the words a turn ended
    /// on (the end's message carries them), and not from before an end that
    /// went already.
    static func goes(_ entry: ClaudeChatMessage, since: Date, closedAt: Date?) -> Bool {
        entry.role == .assistant && !entry.endsTurn && entry.at >= since && closedAt.map { entry.at > $0 } != false
    }
}

/// What a session does on the way, in its own thread on the phone: the
/// tools it runs between its words, a line each, in a quiet message that is
/// edited as they go. Words the agent writes close the message, and the
/// steps after them start one below the words, so the thread reads in the
/// order things happened. Kept in step with phone/steps.rs; both follow the
/// "steps" cases of phone_cases.json.
struct PhoneSteps {
    /// The most steps one message lists; the next go in a message of their own.
    static let perMessage = 10
    /// The message that takes the next steps is edited at most this often,
    /// and goes no sooner than this after its first step started: a
    /// session's words come from its transcript, which can lag the hook that
    /// told of the tool, and words written before the step belong above it.
    static let every: TimeInterval = 3

    /// A call the steps owe the phone.
    enum Action: Equatable {
        /// A new message in the session's thread; `sent` gets its number.
        case send(serial: Int, text: String)
        case edit(message: Int64, text: String)
        case delete(message: Int64)
    }

    private struct Step {
        let id: String
        let started: Date
        var line: String
    }

    private struct Message {
        let serial: Int
        var steps: [Step]
        /// It takes the next steps.
        var open = true
        /// Its message, once sent; `asked`: its sending is on its way.
        var message: Int64?
        var asked = false
        /// What the phone shows of it, the steps that shows, and when that
        /// last changed.
        var shown = ""
        var shownSteps: [String] = []
        var editedAt = Date.distantPast
        /// It stays as it is from here on, after one last edit.
        var done = false
        /// Words written before all its steps came after it: it goes.
        var gone = false

        var text: String { steps.map(\.line).joined(separator: "\n") }
        var ids: [String] { steps.map(\.id) }
    }

    /// The turn they're of: a new one leaves the last one's messages as they are.
    private var turnStarted: Date?
    /// The tools listed already, or let go (they ran while nothing was sent).
    private var listed: Set<String> = []
    /// The messages that may still change, oldest first; the last one takes
    /// the next steps while it's open.
    private var messages: [Message] = []
    private var next = 0

    /// A tool's line.
    static func line(_ tool: ClaudeToolUse) -> String {
        PhoneMessages.step(tool.name, summary: tool.summary, running: tool.isRunning, failed: tool.failed)
    }

    /// The turn under way: one that isn't the last one's leaves its messages as they are.
    mutating func turn(_ turn: Date?) {
        guard turnStarted != turn else { return }
        finish()
        turnStarted = turn
    }

    /// Redraws what the messages list, and lists the tools of `timeline` not
    /// listed yet that started at or after `since` (and by `until`), oldest first.
    mutating func list(_ timeline: [ClaudeToolUse], since: Date, until: Date? = nil) {
        for m in messages.indices where !messages[m].done {
            for s in messages[m].steps.indices {
                if let tool = timeline.first(where: { $0.id == messages[m].steps[s].id }) {
                    messages[m].steps[s].line = Self.line(tool)
                }
            }
        }
        let new = timeline.enumerated()
            .filter { item in
                !listed.contains(item.element.id) && item.element.started >= since
                    && until.map { item.element.started <= $0 } != false
            }
            .sorted { ($0.element.started, $0.offset) < ($1.element.started, $1.offset) }
            .map(\.element)
        for tool in new {
            listed.insert(tool.id)
            add(Step(id: tool.id, started: tool.started, line: Self.line(tool)))
        }
        // A tool off the timeline never comes back to it.
        listed.formIntersection(timeline.map(\.id))
    }

    private mutating func add(_ step: Step) {
        if let last = messages.indices.last, messages[last].open, messages[last].steps.count < Self.perMessage {
            messages[last].steps.append(step)
            return
        }
        if let last = messages.indices.last { messages[last].open = false }
        next += 1
        messages.append(Message(serial: next, steps: [step]))
    }

    /// The agent's words, written at `at`, go next: the open message takes
    /// no more, and its steps that started after them go below them.
    mutating func close(at: Date) {
        guard let last = messages.indices.last, messages[last].open else { return }
        messages[last].open = false
        let after = messages[last].steps.filter { $0.started > at }
        messages[last].steps.removeAll { $0.started > at }
        if messages[last].steps.isEmpty {
            messages[last].gone = true
            messages[last].done = true
        }
        for step in after { add(step) }
    }

    /// The turn ended, or the person is back: the messages stay as they
    /// are after one last edit, and the next steps start a new one.
    mutating func finish() {
        for m in messages.indices {
            messages[m].open = false
            messages[m].done = true
        }
    }

    /// Nothing goes now: the tools on the timeline never come, nor do the
    /// steps the phone doesn't show yet. A message that went keeps the steps
    /// it shows, and says once how they ended.
    mutating func skip(_ timeline: [ClaudeToolUse]) {
        list(timeline, since: .distantFuture)
        messages.removeAll { !$0.asked }
        for m in messages.indices {
            let shown = Set(messages[m].shownSteps)
            messages[m].steps.removeAll { !shown.contains($0.id) }
            if messages[m].steps.isEmpty { messages[m].gone = true }
        }
        finish()
        listed.formUnion(timeline.map(\.id))
    }

    /// What the phone is owed now: new messages sent (the open one once its
    /// first step is `every` old), changed ones edited (the open one at most
    /// once every `every`, the others at once), emptied ones deleted. Then
    /// when the next is due, if one waits.
    mutating func flush(now: Date) -> (actions: [Action], due: Date?) {
        flush(now: now, openToo: true)
    }

    /// What goes above words about to go: as `flush`, but the open message,
    /// which takes the steps after the words, waits to go below them.
    mutating func flushAbove(now: Date) -> (actions: [Action], due: Date?) {
        flush(now: now, openToo: false)
    }

    private mutating func flush(now: Date, openToo: Bool) -> (actions: [Action], due: Date?) {
        var actions: [Action] = []
        var due: Date?
        var kept: [Message] = []
        for var m in messages {
            if m.open, !m.done, !openToo {
                kept.append(m)
                continue
            }
            let text = m.text
            guard let message = m.message else {
                if m.gone || m.steps.isEmpty {
                    // On its way: deleted once it's there.
                    if m.asked { kept.append(m) }
                    continue
                }
                if !m.asked {
                    let first = min(m.steps.map(\.started).min() ?? now, now)
                    let at = first.addingTimeInterval(Self.every)
                    if m.open && !m.done && at > now {
                        due = due.map { min($0, at) } ?? at
                        kept.append(m)
                        continue
                    }
                    m.asked = true
                    m.shown = text
                    m.shownSteps = m.ids
                    m.editedAt = now
                    actions.append(.send(serial: m.serial, text: text))
                }
                kept.append(m)
                continue
            }
            if m.gone {
                actions.append(.delete(message: message))
                continue
            }
            if text != m.shown {
                let at = m.editedAt.addingTimeInterval(Self.every)
                if m.open, !m.done, at > now {
                    due = min(due ?? at, at)
                    kept.append(m)
                    continue
                }
                m.shown = text
                m.shownSteps = m.ids
                m.editedAt = now
                actions.append(.edit(message: message, text: text))
            }
            if !m.done { kept.append(m) }
        }
        messages = kept
        return (actions, due)
    }

    /// A message's sending answered: its message, or none when it didn't
    /// go (its steps stay listed; the next go in a new message).
    mutating func sent(_ serial: Int, message: Int64?) {
        guard let index = messages.firstIndex(where: { $0.serial == serial }) else { return }
        if let message {
            messages[index].message = message
        } else {
            messages.remove(at: index)
        }
    }

    /// Nothing more to send or edit.
    var isIdle: Bool { messages.isEmpty }
}

/// The pictures and files a session's turn sent already: those its words
/// named on the way went right after them, and its end sends only the
/// rest, four pictures and four files (#497) a turn in all. Kept in step
/// with the bridge's TurnPictures.
struct PhoneTurnPictures: Equatable {
    /// When the turn began, which tells one turn from the next.
    private(set) var turn: Date?
    private(set) var paths: [String] = []

    /// What went in turn `turn`; nothing for another turn, or for a turn
    /// whose start isn't known, which can't be told from the next.
    func sent(in turn: Date?) -> [String] { turn != nil && self.turn == turn ? paths : [] }

    /// How many more pictures may go in turn `turn`.
    func left(in turn: Date?) -> Int {
        max(0, PhoneImages.most - sent(in: turn).filter { PhoneFiles.kind(of: $0) == nil }.count)
    }

    /// How many more files may go in turn `turn`.
    func filesLeft(in turn: Date?) -> Int {
        max(0, PhoneFiles.most - sent(in: turn).filter { PhoneFiles.kind(of: $0) != nil }.count)
    }

    mutating func add(_ sent: [String], in turn: Date?) {
        guard turn != nil else { return }
        if self.turn != turn {
            self.turn = turn
            paths = []
        }
        for path in sent where !paths.contains(path) { paths.append(path) }
    }
}

private extension String {
    func leftPadded(to width: Int) -> String { String(repeating: "0", count: max(0, width - count)) + self }
}

/// What the messages say.
enum PhoneMessages {
    /// Telegram takes 4096 characters; the rest is room for the outcome line.
    static let limit = 3600
    /// The most diff lines a message shows.
    static let diffLines = 40
    /// The most of a plan, or of a session's last words, a message shows.
    static let proseLimit = 1500

    static func header(_ session: ClaudeSession, name: String) -> String {
        var line = "<b>\(PhoneHTML.escape(session.provider.displayName))</b> · \(PhoneHTML.escape(session.project))"
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != session.project { line += "\n<i>\(PhoneHTML.escape(name))</i>" }
        return line
    }

    static func isPlan(_ ask: ClaudePermission) -> Bool { ask.tool == ClaudeToolSummary.planTool }

    /// What the request is, in a line that holds no code.
    static func kind(_ ask: ClaudePermission) -> String {
        if ask.asksQuestions { return ask.questions.count == 1 ? "Asks you a question." : "Asks you \(ask.questions.count) questions." }
        if isPlan(ask) { return "Has a plan for you to review." }
        if !ask.diffs.isEmpty {
            return ask.diffs.count == 1 ? "Wants to change a file." : "Wants to change \(ask.diffs.count) files."
        }
        switch ask.tool {
        case "Bash", "Command", "PowerShell": return "Wants to run a command."
        default: return "Wants to use \(ask.tool)."
        }
    }

    /// Whether one tap on an option answers: one question, one choice.
    static func answersOnTap(_ ask: ClaudePermission) -> Bool {
        ask.questions.count == 1 && !ask.questions[0].multiSelect
    }

    /// The message for one request. `picked` holds the options toggled so
    /// far for a question answered in more than one tap.
    static func ask(_ ask: ClaudePermission, of session: ClaudeSession, name: String, hideCode: Bool,
                    picked: [Int: Set<Int>] = [:]) -> PhoneMessage {
        var parts = [header(session, name: name), kind(ask)]
        if hideCode {
            parts.append(ask.asksQuestions ? "<i>Don’t send code is on, so answer this one on the computer.</i>"
                         : "<i>Hidden because Don’t send code is on.</i>")
        } else {
            let used = parts.joined(separator: "\n").utf16.count + 2
            parts.append(body(ask, room: max(200, limit - used)))
        }
        return PhoneMessage(text: parts.filter { !$0.isEmpty }.joined(separator: "\n\n"),
                            buttons: buttons(ask, of: session, hideCode: hideCode, picked: picked))
    }

    /// The request itself, cut to the room left.
    static func body(_ ask: ClaudePermission, room: Int) -> String {
        if ask.asksQuestions { return questions(ask.questions, room: room) }
        if isPlan(ask) {
            let (text, left) = PhoneHTML.clip(ask.detail.trimmingCharacters(in: .whitespacesAndNewlines), utf16: min(room, proseLimit))
            return PhoneHTML.markdown(text) + (left > 0 ? "\n" + more(left, what: "plan") : "")
        }
        if !ask.diffs.isEmpty { return diff(ask.diffs, room: room) }
        let detail = ask.detail.trimmingCharacters(in: .newlines)
        guard !detail.isEmpty else { return "" }
        // The island's preview already marks what it left out; the phone
        // counts both.
        let (text, cut) = PhoneHTML.clip(detail, utf16: room - 80)
        let left = cut + (cut > 0 ? (ask.content?.remaining ?? 0) : 0)
        return "<pre>\(PhoneHTML.escape(text))</pre>" + (left > 0 ? "\n" + more(left, what: "request") : "")
    }

    static func more(_ left: Int, what: String) -> String {
        "<i>… \(left) more character\(left == 1 ? "" : "s"). The full \(what) is on the computer.</i>"
    }

    static func questions(_ questions: [ClaudeQuestion], room: Int) -> String {
        var lines: [String] = []
        for (index, question) in questions.enumerated() {
            let number = questions.count > 1 ? "\(index + 1). " : ""
            lines.append("<b>\(number)\(PhoneHTML.escape(question.question))</b>")
            for option in question.options {
                var line = "• \(PhoneHTML.escape(option.label))"
                if let description = option.description { line += " — \(PhoneHTML.escape(description))" }
                lines.append(line)
            }
            if question.multiSelect { lines.append("<i>Pick any, then Send.</i>") }
        }
        lines.append("<i>Or reply to this message with your own answer.</i>")
        let text = lines.joined(separator: "\n")
        guard text.utf16.count > room else { return text }
        // Escaped text can't be cut in the middle of an entity or a tag, so the
        // plain questions are shown instead.
        let plain = questions.map(\.question).joined(separator: "\n")
        let (cut, left) = PhoneHTML.clip(plain, utf16: room - 80)
        return PhoneHTML.escape(cut) + (left > 0 ? "\n" + more(left, what: "question") : "")
    }

    static func diff(_ diffs: [ClaudeFileDiff], room: Int) -> String {
        var lines: [String] = []
        var shown = 0
        var hidden = 0
        for file in diffs {
            lines.append("\(file.change == .delete ? "deleted" : file.change == .add ? "new" : "edit") \(file.path)")
            for line in file.lines {
                guard shown < diffLines else { hidden += 1; continue }
                shown += 1
                switch line.kind {
                case .added: lines.append("+ " + line.text)
                case .removed: lines.append("- " + line.text)
                case .context: lines.append("  " + line.text)
                case .gap: lines.append("  ⋯")
                }
            }
        }
        let (text, left) = PhoneHTML.clip(lines.joined(separator: "\n"), utf16: room - 80)
        let note = hidden > 0 || left > 0 ? "\n<i>The rest of the change is on the computer.</i>" : ""
        return "<pre>\(PhoneHTML.escape(text))</pre>" + note
    }

    static func planLabel(_ mode: ClaudePlanMode) -> String {
        switch mode {
        case .auto: return "Auto mode"
        case .acceptEdits: return "Accept edits"
        case .bypass: return "Bypass"
        case .manual: return "Manual"
        }
    }

    /// The buttons the island offers for the same request.
    static func buttons(_ ask: ClaudePermission, of session: ClaudeSession, hideCode: Bool,
                        picked: [Int: Set<Int>] = [:]) -> [[PhoneButton]] {
        if ask.asksQuestions {
            let skip = PhoneButton(title: "Skip", action: .skip)
            guard !hideCode else { return [[skip]] }
            var rows: [[PhoneButton]] = []
            let several = ask.questions.count > 1
            for (q, question) in ask.questions.enumerated() {
                for (o, option) in question.options.enumerated() {
                    let mark = picked[q]?.contains(o) == true ? "✓ " : ""
                    rows.append([PhoneButton(title: mark + (several ? "\(q + 1). " : "") + option.label,
                                             action: .pick(question: q, option: o))])
                }
            }
            if answersOnTap(ask) { return rows + [[skip]] }
            let complete = ask.questions.indices.allSatisfy { picked[$0]?.isEmpty == false }
            return rows + [complete ? [skip, PhoneButton(title: "Send", action: .send)] : [skip]]
        }
        if isPlan(ask) {
            var rows = [[PhoneButton(title: "Keep planning", action: .keepPlanning)]]
            if let first = ask.planModes.first {
                rows.append([PhoneButton(title: "Approve · " + planLabel(first), action: .approvePlan(first))])
                let others = ask.planModes.dropFirst().map { PhoneButton(title: planLabel($0), action: .approvePlan($0)) }
                if !others.isEmpty { rows.append(Array(others)) }
            } else {
                rows[0].append(PhoneButton(title: "Approve", action: .approvePlan(nil)))
            }
            return rows
        }
        var row = [PhoneButton(title: "Deny", action: .deny)]
        if session.codexServer || ask.offersAlways { row.append(PhoneButton(title: "Always", action: .always)) }
        row.append(PhoneButton(title: "Allow", action: .allow))
        return [row]
    }

    /// The answers picked and typed, keyed by question text, as the island sends them.
    static func answers(_ ask: ClaudePermission, picked: [Int: Set<Int>], typed: [Int: String] = [:]) -> [String: [String]]? {
        var byLabel: [Int: Set<String>] = [:]
        for (q, options) in picked where ask.questions.indices.contains(q) {
            let question = ask.questions[q]
            byLabel[q] = Set(options.compactMap { question.options.indices.contains($0) ? question.options[$0].label : nil })
        }
        return NotchClaudeSessionsSupport.answers(ask.questions, picked: byLabel, typed: typed)
    }

    /// The line a request's message ends with once it is settled.
    static func outcome(_ outcome: PhoneOutcome) -> String {
        let text: String
        switch outcome {
        case .allowed: text = "✓ Allowed"
        case .always: text = "✓ Always allowed"
        case .denied: text = "✕ Denied"
        case .planApproved(let mode): text = "✓ Plan approved" + (mode.map { " · " + PhoneHTML.escape($0) } ?? "")
        case .keptPlanning: text = "Kept planning"
        case .answered(let answers):
            let joined = answers.joined(separator: ", ")
            text = joined.isEmpty ? "✓ Answered" : "✓ " + PhoneHTML.escape(PhoneHTML.clip(joined, utf16: 200).text)
        case .skipped: text = "Skipped"
        case .answeredElsewhere: text = "Answered on the computer"
        case .gone: text = "No longer waiting"
        case .changed: text = "Changed on the computer. Look at it there."
        case .failed: text = "Didn’t reach the session. Look at it on the computer."
        }
        return "<i>\(text)</i>"
    }

    // MARK: A session's own thread, read as a chat

    /// The most of the agent's words one message carries.
    static let wordsLimit = 3500

    /// What the agent wrote, as a message of its own.
    static func words(_ text: String) -> String {
        let (cut, left) = PhoneHTML.clip(text.trimmingCharacters(in: .whitespacesAndNewlines), utf16: wordsLimit)
        return PhoneHTML.markdown(cut) + (left > 0 ? "…" : "")
    }

    /// The longest a step's tool name runs, in UTF-16 units.
    static let stepNameLimit = 40
    /// The longest what a step works on runs, in UTF-16 units.
    static let stepLimit = 120

    /// One step on the way in a session's own thread: marked as the island
    /// marks its tools (◌ running, ✓ done, ✗ failed), the tool, and what it
    /// works on (with Show previews on), all on one line.
    static func step(_ name: String, summary: String?, running: Bool, failed: Bool) -> String {
        let mark = running ? "◌" : failed ? "✗" : "✓"
        let name = PhoneHTML.escape(PhoneCard.clipped(oneLine(name), stepNameLimit))
        guard let summary = summary.map(oneLine), !summary.isEmpty else { return "\(mark) \(name)" }
        return "\(mark) \(name) <code>\(PhoneHTML.escape(PhoneCard.clipped(summary, stepLimit)))</code>"
    }

    /// The text on one line: each run of white space, line breaks too, one space.
    private static func oneLine(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// What a request asks, in the agent's voice: no header, no label.
    static func chatKind(_ ask: ClaudePermission) -> String {
        if ask.asksQuestions { return "" }
        if isPlan(ask) { return "<b>Here’s my plan.</b>" }
        if !ask.diffs.isEmpty {
            return ask.diffs.count == 1 ? "<b>Can I make this change?</b>" : "<b>Can I change these \(ask.diffs.count) files?</b>"
        }
        switch ask.tool {
        case "Bash", "Command", "PowerShell": return "<b>Can I run this?</b>"
        default: return "<b>Can I use \(PhoneHTML.escape(ask.tool))?</b>"
        }
    }

    /// A request in a session's own thread.
    static func chatAsk(_ ask: ClaudePermission, of session: ClaudeSession, hideCode: Bool,
                        picked: [Int: Set<Int>] = [:]) -> PhoneMessage {
        var parts = [chatKind(ask)]
        if hideCode {
            parts.append(ask.asksQuestions ? "<i>Answer this one on the computer: Don’t send code is on.</i>"
                         : "<i>Hidden because Don’t send code is on.</i>")
        } else {
            let used = parts.joined(separator: "\n").utf16.count + 2
            let room = max(200, limit - used)
            parts.append(ask.asksQuestions ? chatQuestions(ask.questions, room: room) : body(ask, room: room))
        }
        return PhoneMessage(text: parts.filter { !$0.isEmpty }.joined(separator: "\n\n"),
                            buttons: buttons(ask, of: session, hideCode: hideCode, picked: picked))
    }

    /// Questions as the agent asks them: the buttons name the options, so
    /// only an option's description gets a line.
    static func chatQuestions(_ questions: [ClaudeQuestion], room: Int) -> String {
        var lines: [String] = []
        for (index, question) in questions.enumerated() {
            let number = questions.count > 1 ? "\(index + 1). " : ""
            lines.append("<b>\(number)\(PhoneHTML.escape(question.question))</b>")
            for option in question.options {
                guard let description = option.description, !description.isEmpty else { continue }
                lines.append("\(PhoneHTML.escape(option.label)): \(PhoneHTML.escape(description))")
            }
            if question.multiSelect { lines.append("<i>Pick any, then Send.</i>") }
        }
        let text = lines.joined(separator: "\n")
        guard text.utf16.count > room else { return text }
        let plain = questions.map(\.question).joined(separator: "\n")
        let (cut, left) = PhoneHTML.clip(plain, utf16: room - 80)
        return PhoneHTML.escape(cut) + (left > 0 ? "\n" + more(left, what: "question") : "")
    }

    /// The end of a turn in a session's own thread: its last words, as the
    /// agent's next message.
    static func chatEnded(_ kind: SessionSoundKind, last: String?, hideCode: Bool) -> PhoneMessage {
        let words = hideCode ? nil : last.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        switch kind {
        case .error:
            let rendered = words.map(Self.words).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            return PhoneMessage(text: "Stopped on an error." + (rendered.map { "\n\n" + $0 } ?? ""))
        case .limit:
            return PhoneMessage(text: "Stopped at its usage limit.")
        default:
            // Words that render to nothing (a lone code fence) end as "Done.".
            let rendered = words.map(Self.words).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            return PhoneMessage(text: rendered ?? "Done.")
        }
    }

    /// Under a session's figure: who it is, and without threads how to write to it.
    static func figureCaption(_ session: ClaudeSession, name: String, thread: Bool) -> String {
        let header = header(session, name: name)
        return thread ? header : header + "\n\n<i>Reply to its messages to write to it.</i>"
    }

    static let answerAbove = "Answer the request above first."
    static let stopWhere = "Write /stop in a session’s thread."

    /// What the phone is told when Openbar continued a session (#511).
    static func continuedSummary(late: Bool) -> String {
        late ? "Continued after the limit, late: the computer was asleep at the reset." : "Continued after the limit."
    }

    /// Openbar continued the session after its limit reset (#511).
    static func continued(_ session: ClaudeSession, name: String, late: Bool) -> PhoneMessage {
        PhoneMessage(text: [header(session, name: name), continuedSummary(late: late)].joined(separator: "\n\n"))
    }

    /// A session finished its turn, stopped on an error or hit a usage limit.
    static func ended(_ kind: SessionSoundKind, of session: ClaudeSession, name: String, hideCode: Bool) -> PhoneMessage {
        let what: String
        switch kind {
        case .error: what = "Stopped on an error."
        case .limit: what = "Stopped at its usage limit."
        default: what = "Finished."
        }
        var parts = [header(session, name: name), what]
        if !hideCode, kind == .finished, let last = session.turnText?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty {
            let (text, left) = PhoneHTML.clip(last, utf16: proseLimit)
            parts.append("<blockquote>\(PhoneHTML.markdown(text))\(left > 0 ? "…" : "")</blockquote>")
        }
        parts.append("<i>Reply to this message to send it your next prompt.</i>")
        return PhoneMessage(text: parts.joined(separator: "\n\n"))
    }

    static func linked(computer: String) -> String {
        "<b>Connected to \(PhoneHTML.escape(computer)).</b>\n\n" + help
    }

    /// What the bot does, for /help and right after linking.
    static let help = """
        While you’re away from the computer, your sessions write to you here, and ask when they need you. Tap a button to answer.

        To write to a session, write in its thread, or reply to one of its messages. A photo or a voice note you send goes to the session too.
        /sessions lists what’s running.
        /new starts a session in a folder you used before.
        /stop stops a session’s turn, in its thread.
        /model picks a session’s model and effort, in its thread or replying to it.
        /diff shows a session’s uncommitted changes, in its thread or replying to it.
        /mode switches a session between Default, Accept edits and Plan, in its thread or replying to it.
        /compact compacts a session’s conversation, in its thread or replying to it.
        /usage shows your plan limits.
        /resume brings back a session that ended.
        /screen sends a screenshot of the computer’s screen.
        """

    /// The test message from Settings, with buttons that answer nothing.
    static let test = "<b>Test from Openbar.</b>\n\nThis is how a request looks. The buttons below answer nothing; requests from your sessions come here while you’re away from the computer."
    static let testButtons = [[PhoneButton(title: "Deny", action: .test(allow: false)),
                               PhoneButton(title: "Allow", action: .test(allow: true))]]
    static func testAnswered(allow: Bool) -> String { allow ? "Test: Allow works." : "Test: Deny works." }

    /// The commands Telegram lists under the message field.
    static let commands: [[String: String]] = [
        ["command": "sessions", "description": "What each session is doing"],
        ["command": "new", "description": "Start a session"],
        ["command": "stop", "description": "Stop the session's turn (in its thread)"],
        ["command": "model", "description": "The session's model and effort (in its thread)"],
        ["command": "diff", "description": "The session's uncommitted changes (in its thread)"],
        ["command": "mode", "description": "The session's mode: default, accept edits, plan (in its thread)"],
        ["command": "compact", "description": "Compact the session's conversation (in its thread)"],
        ["command": "usage", "description": "Your plan limits"],
        ["command": "resume", "description": "Bring back a session that ended"],
        ["command": "screen", "description": "A screenshot of the computer's screen"],
        ["command": "help", "description": "What this bot can do"],
    ]

    static func writing(to name: String) -> String {
        "Writing to <b>\(PhoneHTML.escape(name))</b>. Send your message; the next ones go there too until you pick another session."
    }
    static let whichOne = "Which session is this for?"
    static let cantWrite = "That session can’t take a message right now."
    static func stopped(_ name: String) -> String { "Stopped \(PhoneHTML.escape(name))’s turn." }
    static func stopRefused(_ refusal: ClaudeSessionStop.Refusal, name: String) -> String {
        switch refusal {
        case .waiting: return "\(PhoneHTML.escape(name)) is waiting on a request. Answer that instead."
        case .idle: return "\(PhoneHTML.escape(name)) isn’t working on anything."
        case .working, .unreachable: return "Openbar can’t stop \(PhoneHTML.escape(name)) from here. Look at it on the computer."
        }
    }

    /// /sessions: every session with what it does.
    static func sessionList(_ sessions: [(ClaudeSession, String)], computer: String, hideCode: Bool) -> String {
        guard !sessions.isEmpty else { return "No sessions are running on \(PhoneHTML.escape(computer))." }
        var lines = ["<b>Sessions on \(PhoneHTML.escape(computer))</b>"]
        for (index, item) in sessions.enumerated() {
            let (session, name) = item
            var line = "\(index + 1). <b>\(PhoneHTML.escape(session.provider.displayName))</b> · \(PhoneHTML.escape(name))"
            line += " — " + PhoneCard.phase(session)
            if !hideCode, let doing = PhoneCard.doing(session, name: name) {
                line += " · " + PhoneHTML.escape(PhoneCard.clipped(doing, 120))
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    static let newWhere = "Start a session in which folder?"
    static let newNoFolders = "There are no folders to start in yet. Start a session on the computer once, and its folder shows up here."
    static func newWhich(folder: String) -> String { "Which agent, in <b>\(PhoneHTML.escape(folder))</b>?" }
    static let newNoAgents = "No agent Openbar can start is installed on this computer."
    static func newPrompt(agent: String, folder: String) -> String {
        "Send the prompt for <b>\(PhoneHTML.escape(agent))</b> in <b>\(PhoneHTML.escape(folder))</b>."
    }
    static func newStarted(agent: String, folder: String) -> String {
        "Started <b>\(PhoneHTML.escape(agent))</b> in <b>\(PhoneHTML.escape(folder))</b>. Its card shows up here once it’s running."
    }
    static func newFailed(_ problem: String) -> String { "Couldn’t start it: \(PhoneHTML.escape(problem))" }
    /// New session's and /model's steps (#497): the model, then the effort.
    static func whichModel(for name: String) -> String { "Which model for <b>\(PhoneHTML.escape(name))</b>?" }
    static func whichEffort(for model: String) -> String { "Which effort for <b>\(PhoneHTML.escape(model))</b>?" }
    static let modelWhere = "Write /model in a session’s thread, or reply to one of its messages with it."
    static func modelCant(_ name: String) -> String {
        "The model of \(PhoneHTML.escape(name)) can’t be changed from the phone."
    }
    static func modelUnchanged(_ name: String) -> String {
        "\(PhoneHTML.escape(name)) didn’t switch. Check it on the computer."
    }
    static func modelOnly(_ name: String, to model: String) -> String {
        "\(PhoneHTML.escape(name)) goes on with <b>\(PhoneHTML.escape(model))</b>, but its effort didn’t change. Check it on the computer."
    }
    static func modelSet(_ name: String, to choice: String) -> String {
        "\(PhoneHTML.escape(name)) goes on with <b>\(PhoneHTML.escape(choice))</b> from its next turn."
    }
    static let modelsNone = "Openbar couldn’t find the models this agent takes."
    static func modelRefused(_ refusal: ClaudeSessionStop.Refusal, name: String) -> String {
        switch refusal {
        case .working: return "\(PhoneHTML.escape(name)) is working. Change its model once its turn ends."
        case .waiting: return "\(PhoneHTML.escape(name)) is waiting on a request. Answer that first."
        case .idle, .unreachable: return "Couldn’t reach \(PhoneHTML.escape(name)). Look at it on the computer."
        }
    }
    static let wrongCode = "That code doesn’t match. Check the code Openbar shows in Settings."
    static let earlierRun = "This button is from before Openbar restarted. Look at the request on the computer."
    static let settled = "Already settled."
    /// A reply to a message about no session Openbar knows: a question of its
    /// own that is over (a prompt it no longer waits for), or one from an earlier run.
    static let unknownReply = "Openbar can’t tell which session that message is about. Write in a session’s thread, reply to one of its messages, or send /new to start one."
    static let noSession = "No session can take a reply right now."

    static func sent(to name: String) -> String { "Sent to \(PhoneHTML.escape(name))." }
    static func sentWithPictures(to name: String, count: Int) -> String {
        count == 1 ? "Sent to \(PhoneHTML.escape(name)) with a picture." : "Sent to \(PhoneHTML.escape(name)) with \(count) pictures."
    }
    static let notPicture = "Only photos and voice notes reach a session from here. That file stayed in Telegram."
    /// A voice note becomes words on this Mac (PhoneVoice), up to five minutes of it.
    static let voiceTooLong = "Voice notes up to 5 minutes reach a session. Send a shorter one, or type it."
    /// It couldn't be fetched, isn't Ogg/Opus or wouldn't decode.
    static let voiceUnreadable = "Couldn’t read that voice note."
    static let voiceEmpty = "Couldn’t make out any words."
    /// Under a voice note's words when only the first 4000 characters went.
    static let voiceCut = "Only the first 4,000 characters went to the session."
    static let voiceFailed = "Couldn’t turn that voice note into words."
    /// Before macOS 26 the recognizer has to have been allowed, and no one is there to allow it.
    static let voiceNotAllowed = "Voice notes need speech recognition allowed on this Mac: use a voice reply on the island once to allow it."
    static let voiceDictationOff = "Voice notes need Dictation on this Mac: turn it on in Keyboard settings."
    static func voiceLanguage(_ name: String) -> String {
        "Voice notes in \(PhoneHTML.escape(name)) can’t be heard on this Mac. Pick another language for voice replies in Settings."
    }
    static let screenHidden = "Screenshots from the phone are off while Don’t send code is on."
    /// Some of the pictures sent together didn't come; the others go.
    static let picturesMissing = "Couldn’t get all of those pictures. The rest are on their way."
    static let pictureFailed = "Couldn’t get that picture from Telegram."
    static let screenOff = "Screenshots from the phone are off. Turn on Screenshots on request in Settings on the computer."
    static let screenNoPermission = "Openbar needs Screen Recording permission on the computer to take a screenshot."
    static let screenFailed = "Couldn’t take a screenshot."
    static func screenCaption(computer: String, at date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let two = { (value: Int?) in String(String(value ?? 0).suffix(2)).leftPadded(to: 2) }
        return "Screen of <b>\(PhoneHTML.escape(computer))</b> · \(two(parts.hour)):\(two(parts.minute))"
    }

    static func replyFailed(_ failure: ClaudeReplyFailure, name: String) -> String {
        switch failure {
        case .waiting: return "\(PhoneHTML.escape(name)) is waiting on a request. Answer that first."
        case .askedFirst:
            return "\(PhoneHTML.escape(name)) started asking something before your words were sent. "
                + "Answer that first; they may still be typed in its prompt."
        case .notReturned:
            return "Couldn’t press Return for \(PhoneHTML.escape(name)). Your words may be typed in its prompt; look at it on the computer."
        case .unreachable: return "Couldn’t reach \(PhoneHTML.escape(name)). Look at it on the computer."
        case .unsure: return "Couldn’t tell which tab is \(PhoneHTML.escape(name)), so nothing was typed. Look at it on the computer."
        }
    }
}

/// The models and efforts New session and /model offer on the phone (#497),
/// in the order their buttons go: the one picked last first, marked. Kept
/// in step with messages::model_picks on Windows and Linux
/// (phone_cases.json "picks").
enum PhonePicks {
    static let mark = "✓ "

    /// A model as its button names it: the agent's default says what it is.
    static func title(_ model: NewSessionModel) -> String {
        guard model.id == nil else { return model.name }
        return model.detail.map { "Default (\($0))" } ?? "Default"
    }

    /// Each model's place in `models` with its button's title, `last` (a
    /// model's key, "" the default) first. Without `withDefault` the agent's
    /// default isn't offered.
    static func models(_ models: [NewSessionModel], last: String?, withDefault: Bool = true) -> [(index: Int, title: String)] {
        var shown = models.indices.filter { withDefault || models[$0].id != nil }
        if let last, let at = shown.firstIndex(where: { models[$0].key == last }) {
            shown.insert(shown.remove(at: at), at: 0)
        }
        return shown.map { index in (index, (models[index].key == last ? mark : "") + title(models[index])) }
    }

    /// A model's efforts with their buttons' titles: the model's default
    /// ("", unless left out) and then its levels, `last` first.
    static func efforts(_ model: NewSessionModel, last: String?, withDefault: Bool = true) -> [(id: String, title: String)] {
        var shown: [(id: String, title: String)] = []
        if withDefault {
            let fallback = model.defaultEffort.flatMap { level in model.efforts.first { $0.id == level }?.name }
            shown.append(("", fallback.map { "Default (\($0))" } ?? "Default"))
        }
        shown += model.efforts.map { ($0.id, $0.name) }
        if let last, let at = shown.firstIndex(where: { $0.id == last }) {
            let picked = shown.remove(at: at)
            shown.insert((picked.id, mark + picked.title), at: 0)
        }
        return shown
    }

    /// What was picked, as the phone tells it: "Opus 5.5 · High".
    static func summary(_ model: NewSessionModel, effort: String?) -> String {
        let level = effort.flatMap { id in model.efforts.first { $0.id == id }?.name }
        return [title(model), level].compactMap { $0 }.joined(separator: " · ")
    }

    /// The name Claude Code gives a model when it switches to it: the
    /// listed name, or what the agent's default is.
    static func name(_ model: NewSessionModel) -> String? {
        model.id == nil ? model.detail : model.name
    }

    /// The listed model a session runs, for its mark on /model: the id it
    /// reports, or the name that id reads as.
    static func current(_ models: [NewSessionModel], running: String?, named: String?) -> String? {
        guard let running, !running.isEmpty else { return nil }
        return models.first { $0.id != nil && ($0.id == running || $0.name == named) }?.key
    }
}

/// The model and effort steps of New session and /model on the phone
/// (#497). Each step's buttons carry its number, so a tap on an older
/// message (another agent's list, an earlier /new) answers nothing rather
/// than pick from the list shown now.
struct PhonePickSteps: Equatable {
    private(set) var step = 0
    private(set) var models: [NewSessionModel] = []
    private(set) var model: NewSessionModel?
    private(set) var efforts: [String] = []
    private(set) var effort: String?

    /// Every button shown so far stops answering.
    mutating func reset() {
        step += 1
        models = []
        model = nil
        efforts = []
        effort = nil
    }

    /// Offers these models as a new step; its number goes on their buttons.
    mutating func offer(_ models: [NewSessionModel]) -> Int {
        reset()
        self.models = models
        return step
    }

    /// The model a tap on the latest model step picks; nil for any other.
    mutating func pickModel(_ index: Int, step tapped: Int) -> NewSessionModel? {
        guard tapped == step, model == nil, models.indices.contains(index) else { return nil }
        model = models[index]
        return model
    }

    /// Offers the picked model's efforts (their ids) as a new step.
    mutating func offerEfforts(_ ids: [String]) -> Int {
        step += 1
        efforts = ids
        return step
    }

    /// Whether a tap on the latest effort step picks this effort.
    mutating func pickEffort(_ id: String, step tapped: Int) -> Bool {
        guard tapped == step, model != nil, effort == nil, efforts.contains(id) else { return false }
        effort = id
        return true
    }
}

/// The card a session keeps in the chat while the person is away (#214):
/// one message a turn, edited as the session goes on, saying what the
/// island's row says.
enum PhoneCard {
    /// How the card's last line reads.
    enum Footer: Equatable {
        /// Kept up to date; the time of the last change.
        case live(Date)
        /// The person came back to the computer, so it stopped changing.
        case paused(Date)
        /// The turn ended and no message about the end went out instead.
        case ended(Date)
        /// The session is gone.
        case closed(Date)
    }

    /// The longest the card quotes of what the session last said.
    static let quoteLimit = 600
    /// The longest the line of what it does now runs.
    static let doingLimit = 300

    /// The phase in words, as the island says it in English.
    static func phase(_ session: ClaudeSession) -> String {
        switch session.phase {
        case .generating: return "Working"
        case .runningTool: return "Running"
        case .waitingPermission: return "Needs permission"
        case .waitingInput: return "Needs you"
        case .background: return "In background"
        case .limited: return "Limit reached"
        case .finished: return "Done"
        case .idle: return "Idle"
        }
    }

    /// What it does now, after its phase, as the island's row has it; the
    /// title only where the session isn't already called by it.
    static func doing(_ session: ClaudeSession, name: String) -> String? {
        let title = session.title.flatMap { $0 == name ? nil : $0 }
        let parts: [String?]
        switch session.phase {
        case .runningTool:
            parts = [session.currentTool.map { tool in tool.summary.map { "\(tool.name): \($0)" } ?? tool.name }]
        case .waitingPermission:
            let ask = session.permission
            parts = [ask?.tool ?? session.currentTool?.name, ask.map { $0.fitsOnALine ? $0.detail : ($0.summary ?? "") }]
        case .waitingInput:
            parts = [session.permission?.asksQuestions == true ? session.permission?.summary : title]
        case .generating, .limited:
            parts = [title]
        case .background:
            parts = [session.backgroundLabel ?? title]
        case .finished, .idle:
            parts = [session.stoppedAt != nil ? "Stopped by you" : nil, title]
        }
        let line = parts.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    static func time(_ date: Date, calendar: Calendar = .current) -> String {
        let minute = PhoneAway.minute(of: date, calendar: calendar)
        return String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    static func footer(_ footer: Footer, calendar: Calendar = .current) -> String {
        switch footer {
        case .live(let at): return "Live · updated \(time(at, calendar: calendar))"
        case .paused(let at): return "Paused while you’re at the computer · \(time(at, calendar: calendar))"
        case .ended(let at): return "Turn ended · \(time(at, calendar: calendar))"
        case .closed(let at): return "Session closed · \(time(at, calendar: calendar))"
        }
    }

    /// The card's text and buttons.
    static func message(_ session: ClaudeSession, name: String, hideCode: Bool, footer: Footer,
                        calendar: Calendar = .current) -> PhoneMessage {
        var parts = [PhoneMessages.header(session, name: name)]
        var state = "<b>\(phase(session))</b>"
        if session.phase.isActive || session.phase.isWaiting {
            let since = session.phase.isWorking ? (session.turnStarted ?? session.phaseSince) : session.phaseSince
            state += " · since \(time(since, calendar: calendar))"
        }
        var lines = [state]
        if !hideCode, let doing = doing(session, name: name) {
            lines.append(PhoneHTML.escape(clipped(doing, doingLimit)))
        }
        if let tasks = session.tasks, tasks.total > 0 {
            var line = "Tasks \(tasks.done)/\(tasks.total)"
            if !hideCode, let current = tasks.current?.trimmingCharacters(in: .whitespacesAndNewlines), !current.isEmpty {
                line += " · " + PhoneHTML.escape(clipped(current, doingLimit))
            }
            lines.append(line)
        }
        parts.append(lines.joined(separator: "\n"))
        if !hideCode, let last = session.lastText?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty {
            parts.append("<blockquote>\(PhoneHTML.markdown(clipped(last, quoteLimit)))</blockquote>")
        }
        parts.append("<i>\(PhoneCard.footer(footer, calendar: calendar))</i>")
        return PhoneMessage(text: parts.joined(separator: "\n\n"), buttons: buttons(session, footer: footer))
    }

    /// Write while the card is up; Stop while a turn the island can stop runs.
    static func buttons(_ session: ClaudeSession, footer: Footer) -> [[PhoneButton]] {
        if case .closed = footer { return [] }
        var row: [PhoneButton] = []
        if NotchClaudeSessionsSupport.repliesReach(session) {
            row.append(PhoneButton(title: "Write to this session", action: .write))
        }
        if case .live = footer, session.canStop, session.phase.isWorking {
            row.append(PhoneButton(title: "Stop", action: .stop))
        }
        return row.isEmpty ? [] : [row]
    }

    /// The text cut to a count of UTF-16 units, with an ellipsis where it was cut.
    static func clipped(_ text: String, _ limit: Int) -> String {
        let (shown, left) = PhoneHTML.clip(text, utf16: limit)
        guard left > 0 else { return shown }
        var end = shown.endIndex
        while end > shown.startIndex, shown[shown.index(before: end)].isWhitespace { end = shown.index(before: end) }
        return String(shown[..<end]) + "…"
    }
}

/// Where a typed message goes: the session whose message it replies to, else
/// the only session that can take a reply.
enum PhoneReplyTarget {
    static func session(replyingTo session: String?, sessions: [ClaudeSession]) -> String? {
        if let session { return sessions.contains { $0.id == session } ? session : nil }
        let open = sessions.filter { $0.id != ClaudeSessionSample.id && NotchClaudeSessionsSupport.canReply($0) }
        return open.count == 1 ? open[0].id : nil
    }
}

/// A request answered from the phone, listed on its session's page.
struct ClaudePhoneAnswer: Equatable, Identifiable {
    enum Verdict: Equatable {
        case allowed, always, denied, planApproved, keptPlanning, answered, skipped

        /// The request did not go ahead as asked.
        var refused: Bool { self == .denied || self == .keptPlanning || self == .skipped }
    }

    let id: String
    let tool: String
    let summary: String?
    let at: Date
    let verdict: Verdict

    init(id: String, tool: String, summary: String?, at: Date, verdict: Verdict) {
        self.id = id
        self.tool = tool
        self.summary = summary
        self.at = at
        self.verdict = verdict
    }

    init(_ permission: ClaudePermission?, request: String, decision: ClaudeHookMessage.Decision, at: Date) {
        let plan = permission?.tool == ClaudeToolSummary.planTool
        let question = permission?.asksQuestions == true
        let verdict: Verdict
        switch decision {
        case .allow: verdict = plan ? .planApproved : .allowed
        case .allowAlways: verdict = .always
        case .approvePlan: verdict = .planApproved
        case .deny: verdict = question ? .skipped : plan ? .keptPlanning : .denied
        case .answer: verdict = .answered
        }
        self.init(id: request, tool: permission?.tool ?? "Request", summary: permission?.summary, at: at, verdict: verdict)
    }
}

/// What was answered from the phone, by session, newest last; written from
/// the hook queue and Codex's connections alike, like `SessionAutoMode.Log`.
final class PhoneAnswerLog: @unchecked Sendable {
    static let shared = PhoneAnswerLog()
    static let kept = 30
    private let lock = NSLock()
    private var entries: [String: [ClaudePhoneAnswer]] = [:]

    func add(_ entry: ClaudePhoneAnswer, to session: String) {
        lock.withLock {
            var list = entries[session] ?? []
            list.append(entry)
            if list.count > Self.kept { list.removeFirst(list.count - Self.kept) }
            entries[session] = list
        }
    }

    func decorate(_ sessions: [ClaudeSession]) -> [ClaudeSession] {
        lock.withLock {
            sessions.map { session in
                guard let list = entries[session.id], list != session.phoneAnswers else { return session }
                var session = session
                session.phoneAnswers = list
                return session
            }
        }
    }

    func prune(listed ids: Set<String>, now: Date) {
        lock.withLock {
            entries = entries.filter { id, list in
                ids.contains(id) || (list.last.map { now.timeIntervalSince($0.at) < 600 } ?? false)
            }
        }
    }

    func clear() { lock.withLock { entries = [:] } }
}

/// Settings › Phone's Threaded Mode hint (#688): while it shows, the bot is
/// asked again every few seconds and once when the window gets the focus back
/// from BotFather. Never once threads are on, never off the hint, never while
/// an ask still waits for its answer (asks share the messages' queue, so on a
/// bad network they would pile up in front of them), and timer and focus
/// landing close together count as one ask.
enum PhoneThreadsCheck {
    static let every: TimeInterval = 5
    static let minGap: TimeInterval = 3

    static func shouldAsk(linked: Bool, threads: Bool, asking: Bool, lastAskedAt: Date?, now: Date) -> Bool {
        guard linked, !threads, !asking else { return false }
        guard let lastAskedAt else { return true }
        let since = now.timeIntervalSince(lastAskedAt)
        return since >= minGap
    }
}
