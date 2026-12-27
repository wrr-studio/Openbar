// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Settings › Sessions › Short summary (#658).
enum SessionSummaryMode: String, CaseIterable {
    case off
    /// What is there already: Claude Code's recap and the reply itself.
    case found
    /// Each prompt also asks the agent for the line.
    case ask

    init(stored: String?) { self = stored.flatMap(Self.init(rawValue:)) ?? .found }

    static func current(_ defaults: UserDefaults = .standard) -> SessionSummaryMode {
        SessionSummaryMode(stored: defaults.string(forKey: DefaultsKey.notchSessionsShortSummary))
    }
}

/// One sentence for a turn that ended (#658): what the session did, and what
/// it wants from the person. The best source wins: the line the agent wrote
/// for the island (`TL;DR: …`), Claude Code's own recap, else what the reply
/// itself says first, or asks last. Read on this Mac, with no AI call. The
/// rules are shared with Windows and Linux (sessions/sentence.rs); both run
/// `Tests/Fixtures/session-sentences.json`.
struct SessionSentence: Equatable {
    enum Source: Equatable {
        /// The line the agent wrote for the island.
        case agent
        /// Claude Code's own recap.
        case recap
        /// Worked out from the reply.
        case reply
    }

    /// What was done, and what the session wants from the person.
    var said: String?
    var ask: String?
    var source: Source
    /// It says all the reply does: the reply isn't shown again below it.
    var whole = false
    /// The agent's lines for the island as they stand in the reply, left out
    /// of it where the sentence shows above.
    var lines: [String] = []

    /// The whole of it, for a tooltip and for VoiceOver.
    var text: String { [said, ask].compactMap { $0 }.joined(separator: " ") }

    /// What Ask the agent adds to a prompt, out of the person's sight. The
    /// agent's `?` marks a question it can't go on without: only those ring.
    static let request = "The user follows many sessions at once in Openbar, which shows only the last line of your final "
        + "reply. End every final reply with one line that starts with 'TL;DR:' followed by at most 140 "
        + "characters, in the language the user writes in: the result, and an open question only if your "
        + "reply already asks it; when there is none, don't say so and don't make one up. Only when you "
        + "can't go on without their answer, start it with 'TL;DR?:' instead and ask for what you need; an "
        + "offer or an optional next step doesn't count. Leave the line out only when the user wants the "
        + "reply to be exactly one thing, such as only JSON or a single word."

    /// A reply up to this long is shown as it is.
    static let shortReply = 140
    /// Characters kept of a sentence.
    static let longest = 400
    /// An opener narrower than this ("Done.") brings the next sentence along.
    static let opener = 20
    /// How long a question nobody looked at keeps its session marked.
    static let askedFor: TimeInterval = 24 * 3600

    /// What a reply says of itself.
    struct Reading: Equatable {
        var said: String?
        var ask: String?
        /// The reply ends on a question to the person.
        var asks = false
        /// The agent marked it as one it can't go on without.
        var needs = false
        var whole = false
        /// The sentence is the agent's own line for the island.
        var own = false
        var lines: [String] = []
    }

    // MARK: Sessions

    /// Gives each session whose turn ended well its sentence, and says
    /// whether that turn ended on a question.
    /// `stopped`: the ones the person stopped from the island.
    static func decorate(_ sessions: [ClaudeSession], mode: SessionSummaryMode, now: Date,
                         stopped: Set<String> = []) -> [ClaudeSession] {
        sessions.map { session in
            var session = session
            session.sentence = nil
            session.endsAsking = false
            session.needsAnswer = false
            guard endedWell(session), !stopped.contains(session.id) else { return session }
            let reading = spoke(session) ? session.turnText.map(cached) ?? Reading() : Reading()
            session.endsAsking = reading.asks
            session.needsAnswer = reading.needs
            // A question still waits once a finished turn would read as idle.
            if reading.asks, session.phase == .idle, let ended = session.turnEndedAt,
               now.timeIntervalSince(ended) < askedFor, session.lookedAt.map({ $0 < ended }) ?? true {
                session.phase = .finished
                session.phaseSince = ended
            }
            if mode != .off { session.sentence = best(reading, recap: session.recap) }
            return session
        }
    }

    /// The turn said something of its own. An agent that doesn't tell when its
    /// words were said keeps those of the turn before through one that only
    /// ran tools: its chat then ends on the person's prompt.
    static func spoke(_ session: ClaudeSession) -> Bool {
        session.lastTextAt != nil || session.chat.last?.role != .user
    }

    /// The turn ended by itself: not stopped, not on an error or a limit, and
    /// nothing of it still runs.
    static func endedWell(_ session: ClaudeSession) -> Bool {
        let began = session.turnStarted ?? .distantPast
        guard [.finished, .idle, .background].contains(session.phase), session.ended == nil, session.turnDone,
              let ended = session.turnEndedAt, ended >= began else { return false }
        return session.failedAt.map { $0 < began } ?? true
    }

    /// A recap is of the turn it came after: one that arrives once the next
    /// prompt was written is nobody's.
    static func recapHolds(at: Date, started: Date?, ended: Date?) -> Bool {
        (started.map { $0 <= at } ?? true) && (ended.map { $0 <= at } ?? false)
    }

    /// The best sentence there is: the agent's line, the recap, the reply.
    static func best(_ reading: Reading, recap: String?) -> SessionSentence? {
        if !reading.own, let recap {
            let (said, ask) = split(scalars(recap), asks: asks(scalars(recap)))
            if said != nil || ask != nil {
                // The question itself, when the recap doesn't put one.
                return SessionSentence(said: said, ask: ask ?? (reading.asks ? reading.ask : nil), source: .recap, lines: reading.lines)
            }
        }
        guard reading.said != nil || reading.ask != nil else { return nil }
        return SessionSentence(said: reading.said, ask: reading.ask, source: reading.own ? .agent : .reply,
                               whole: reading.whole, lines: reading.lines)
    }

    /// Replies whose reading is kept, as every snapshot asks again.
    private static let known = SentenceCache()

    private static func cached(_ reply: String) -> Reading { known.reading(of: reply) }

    // MARK: Asking the agent

    /// Whether a person sits at the Claude Code session, by how it was
    /// started: `claude -p` and the SDK say `sdk-…`, and an extra line would
    /// break whatever reads their output. One that doesn't say is left alone.
    static func attended(entrypoint: String?) -> Bool {
        guard let entrypoint else { return false }
        return entrypoint == "cli" || entrypoint == "claude-vscode" || ClaudeDesktop.isCodeTab(entrypoint: entrypoint)
    }

    /// Whether a prompt takes the request: a slash command such as `/compact`
    /// doesn't, a path at its start does.
    static func takesRequest(_ prompt: String) -> Bool {
        let prompt = trimmed(scalars(prompt)[...])
        guard prompt.first == "/" else { return !prompt.isEmpty }
        let name = prompt.dropFirst().prefix { !isSpace($0) }
        guard let first = name.first, isWord(first) else { return true }
        return !name.allSatisfy { isWord($0) || $0 == "-" || $0 == "_" || $0 == ":" || $0 == "." }
    }

    /// The prompt a Claude Code hook tells of, when it takes the request: the
    /// main session's own, never a subagent's.
    static func asksFor(_ payload: Data) -> Bool {
        guard let json = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              json["hook_event_name"] as? String == "UserPromptSubmit",
              (json["agent_id"] as? String ?? "").isEmpty, let prompt = json["prompt"] as? String else { return false }
        return takesRequest(prompt)
    }

    // MARK: Recap

    /// Claude Code's recap without the hint it ends on ("(turn off recaps in
    /// /config)"), or nil when nothing is left.
    static func recapText(_ content: String) -> String? {
        var text = plain(scalars(content))
        if text.last == ")", let open = text.lastIndex(of: "("), string(text[open...]).contains("/config") {
            text = Array(text[..<open])
        }
        let kept = clip(trimmed(text[...]))
        return kept.isEmpty ? nil : string(kept[...])
    }

    // MARK: Replies

    /// A reply's blocks, in the agent's Markdown.
    private enum Block: Equatable {
        case text(Words)
        case item(Words)
        case heading(Words)
        /// Code, a quote or a table: nothing the agent says to the person.
        case gap
    }

    /// What a reply says: the agent's own line for the island if it wrote
    /// one, a short reply as it is, else the question it ends on or its first
    /// sentence.
    static func read(_ reply: String) -> Reading {
        var rows = scalars(reply).split(separator: "\n", omittingEmptySubsequences: false).map(Array.init)
        var lines: [String] = []
        var line: (words: Words, needs: Bool)?
        // The last line counts; an earlier one is left out of the reply too.
        while let found = ownLine(rows) {
            lines.insert(rows[found.rows].map { string($0[...]) }.joined(separator: "\n"), at: 0)
            if !found.words.isEmpty, line == nil { line = (found.words, found.needs) }
            rows.removeSubrange(found.rows)
        }
        let blocks = blocks(rows)
        let question = question(blocks)
        if let (words, needs) = line {
            var (said, ask) = split(words, asks: asks(words))
            if ask == nil {
                // Marked, and it doesn't end on the question: what it needs
                // starts at its last question, else at its last sentence.
                if needs { (said, ask) = wanted(words) } else { ask = question }
            }
            return Reading(said: said, ask: ask, asks: ask != nil, needs: needs,
                           whole: !blocks.contains { $0 != .gap }, own: true, lines: lines)
        }
        if let (text, bare) = short(blocks, rows) {
            let (said, ask) = split(text, asks: question != nil)
            return Reading(said: said, ask: ask, asks: question != nil, whole: bare, lines: lines)
        }
        let said = question == nil ? opening(blocks).map { string(clip($0)[...]) } : nil
        return Reading(said: said, ask: question, asks: question != nil, lines: lines)
    }

    /// A reply of a few words, in plain text, and whether that is all it is.
    private static func short(_ blocks: [Block], _ rows: [Words]) -> (Words, Bool)? {
        var words: [Words] = []
        for block in blocks {
            guard case .text(let text) = block else { return nil }
            words.append(plain(text))
        }
        let text = Words(words.joined(separator: [" "]))
        let bare = text == squeeze(Words(rows.joined(separator: [" "])))
        let kept = undecorated(text[...])
        return kept.isEmpty || kept.count > shortReply ? nil : (kept, bare)
    }

    /// The question the reply ends on: its last paragraph's last sentence, or
    /// the one a closing list of choices answers.
    private static func question(_ blocks: [Block]) -> String? {
        let said = Array(blocks.reversed().filter { $0 != .gap })
        guard let last = said.first else { return nil }
        let asked: Words
        switch last {
        case .item(let text) where !asks(text):
            let before = said.dropFirst().first { if case .item = $0 { false } else { true } }
            switch before {
            case .text(let text)?, .heading(let text)?: asked = text
            default: return nil
            }
        case .text(let text), .item(let text), .heading(let text): asked = text
        case .gap: return nil
        }
        guard asks(asked) else { return nil }
        let text = undecorated(plain(asked)[...])
        let parts = sentences(text)
        // "OK?" says little without the sentence before it.
        guard var from = parts.last?.lowerBound else { return nil }
        for part in parts.reversed().dropFirst() {
            if width(text[from...]) >= opener { break }
            from = part.lowerBound
        }
        return string(clip(trimmed(text[from...]))[...])
    }

    /// What a longer reply says first.
    private static func opening(_ blocks: [Block]) -> Words? {
        let texts = blocks.compactMap { block -> Words? in
            switch block {
            case .text(let text), .item(let text):
                let words = undecorated(plain(text)[...])
                return words.isEmpty ? nil : words
            default: return nil
            }
        }
        guard let text = texts.first else {
            for case .heading(let text) in blocks {
                var words = undecorated(plain(text)[...])
                while let last = words.last, last == ":" || last == "：" { words.removeLast() }
                words = trimmed(words[...])
                if !words.isEmpty { return words }
            }
            return nil
        }
        let parts = sentences(text)
        guard var to = parts.first?.upperBound else { return nil }
        for part in parts.dropFirst() {
            if width(text[..<to]) >= opener { break }
            to = part.upperBound
        }
        var out = trimmed(text[..<to])
        let introduces = out.last == ":" || out.last == "："
        if introduces || width(out[...]) < opener {
            if texts.count > 1 {
                let next = texts[1]
                let end = sentences(next).first?.upperBound ?? next.count
                out += [" "] + trimmed(next[..<end])
            } else if introduces {
                out.removeLast()
            }
        }
        out = trimmed(out[...])
        return out.isEmpty ? nil : out
    }

    /// Words as what was done and, for ones that ask, their last sentence.
    private static func split(_ words: Words, asks: Bool) -> (String?, String?) {
        let text = undecorated(words[...])
        guard asks else { return (some(text[...]), nil) }
        let from = sentences(text).last?.lowerBound ?? 0
        return (some(text[..<from]), some(text[from...]))
    }

    /// A marked line's words, from its last question on.
    private static func wanted(_ words: Words) -> (String?, String?) {
        let text = undecorated(words[...])
        let parts = sentences(text)
        let from = (parts.last { asks(Words(text[$0])) } ?? parts.last)?.lowerBound ?? 0
        return (some(text[..<from]), some(text[from...]))
    }

    private static func some(_ text: ArraySlice<Unicode.Scalar>) -> String? {
        let words = clip(trimmed(text))
        return words.isEmpty ? nil : string(words[...])
    }

    /// Whether Markdown words end on a question to the person: not one inside
    /// code, a link, an address or quotation marks.
    private static func asks(_ words: Words) -> Bool {
        var text = inline(words, hidden: true)[...]
        while let last = text.last, isSpace(last) || "*_~)）!！".unicodeScalars.contains(last) || decor(last) { text.removeLast() }
        guard let mark = text.last, mark == "?" || mark == "？" else { return false }
        let before = text.dropLast()
        let word = string(before.split(whereSeparator: isSpace).last ?? [])
        let address = word.contains("://") || word.hasPrefix("www.")
        if address, let last = before.last, last == "/" || last == "=" || last == "&" { return false }
        return before.contains(where: isWord)
    }

    // MARK: The agent's line

    /// The last line the agent wrote for the island: its rows, its words, and
    /// whether it is marked as one it can't go on without.
    private static func ownLine(_ rows: [Words]) -> (rows: Range<Int>, words: Words, needs: Bool)? {
        guard let last = rows.lastIndex(where: { !trimmed($0[...]).isEmpty }) else { return nil }
        var fence: (open: Int, mark: Words)?
        var found: (rows: Range<Int>, words: Words, needs: Bool)?
        for (at, row) in rows.enumerated() {
            let line = trimmed(row[...])
            if let (open, mark) = fence {
                if line.starts(with: mark) {
                    fence = nil
                    // A block that holds the line alone; code that shows one is code.
                    let inside = rows[(open + 1)..<at].filter { !trimmed($0[...]).isEmpty }
                    if inside.count == 1, let (words, needs) = labelled(inside[0], last: false), !words.isEmpty {
                        found = (open..<(at + 1), words, needs)
                    }
                }
                continue
            }
            if let mark = fenceMark(line) {
                fence = (at, mark)
                continue
            }
            guard let (words, needs) = labelled(row, last: at == last) else { continue }
            if !words.isEmpty {
                found = (at..<(at + 1), words, needs)
            } else if let next = rows.indices.dropFirst(at + 1).first(where: { !trimmed(rows[$0][...]).isEmpty }),
                      fenceMark(trimmed(rows[next][...])) == nil {
                // The label stands on a line of its own.
                found = (at..<(next + 1), plain(item(rows[next]) ?? rows[next]), needs)
            } else {
                // Nothing after it: it goes, and says nothing.
                found = (at..<(at + 1), words, needs)
            }
        }
        return found
    }

    /// The label as agents write it when they keep it, and, for a reply's
    /// last line alone, as they translate it.
    private static let labels = ["tl;dr", "tl; dr", "tldr", "tl:dr", "tl/dr", "tl,dr"].map(scalars)
    private static let translated = [
        "in short", "summary", "em resumo", "resumo", "en resumen", "resumen", "en bref", "en résumé", "résumé",
        "kurz gesagt", "kurzfassung", "zusammenfassung", "in breve", "in sintesi", "riassunto", "кратко", "вкратце",
        "коротко", "итог", "підсумок", "стисло", "v skratke", "skrátka", "zhrnutie", "kısaca", "özet", "w skrócie",
        "podsumowanie", "要約", "まとめ", "요약", "总结", "摘要", "简而言之", "總結", "簡而言之",
    ].map(scalars)

    /// The words after the label, for a row that starts with one: bold, in a
    /// list, quoted or as a heading. A `?` after the label is the agent's mark.
    private static func labelled(_ row: Words, last: Bool) -> (Words, Bool)? {
        func marks(_ c: Unicode.Scalar) -> Bool { isSpace(c) || c == "*" || c == "_" || c == "`" }
        let whole = trimmed(row[...])
        let start = whole.firstIndex { !(marks($0) || ">#-+•".unicodeScalars.contains($0) || decor($0)) } ?? whole.count
        let line = whole[start...]
        // Marks that stand before the label may close right after its colon.
        let opened = whole[..<start].contains { $0 == "*" || $0 == "_" || $0 == "`" }
        let kept: Bool
        var rest: ArraySlice<Unicode.Scalar>
        if let found = labels.lazy.compactMap({ after(line, label: $0) }).first {
            (rest, kept) = (found, true)
        } else if last, let found = translated.lazy.compactMap({ after(line, label: $0) }).first {
            (rest, kept) = (found, false)
        } else {
            return nil
        }
        rest = rest.drop(while: marks)
        var needs = false
        for mark in ["(?)", "[?]", "?", "？"].map(scalars) where rest.starts(with: mark) {
            rest = rest.dropFirst(mark.count)
            needs = true
            break
        }
        rest = rest.drop(while: marks)
        if let colon = rest.first, ":：-–—".unicodeScalars.contains(colon) {
            rest = rest.dropFirst()
        } else if !(rest.isEmpty && kept) {
            // `## TL;DR` alone names the line below.
            return nil
        }
        if !kept, trimmed(rest).isEmpty { return nil }
        if opened { rest = rest.drop { $0 == "*" || $0 == "_" || $0 == "`" } }
        var words = trimmed(rest)
        // What closes around the whole line opened before the label.
        for mark in ["**", "__", "`", "*", "_"].map(scalars) where count(of: mark, in: words) % 2 == 1 && ends(words[...], with: mark) {
            words.removeLast(mark.count)
            while let last = words.last, isSpace(last) { words.removeLast() }
        }
        return (plain(words), needs)
    }

    /// What follows `label` at the start of `row`, whatever the case.
    private static func after(_ row: ArraySlice<Unicode.Scalar>, label: Words) -> ArraySlice<Unicode.Scalar>? {
        guard row.count >= label.count else { return nil }
        for (c, wanted) in zip(row, label) where c != wanted && c.properties.lowercaseMapping != String(wanted) { return nil }
        return row.dropFirst(label.count)
    }

    private static func ends(_ words: ArraySlice<Unicode.Scalar>, with mark: Words) -> Bool {
        words.suffix(mark.count).elementsEqual(mark)
    }

    private static func count(of mark: Words, in words: Words) -> Int {
        var (at, found) = (0, 0)
        while at + mark.count <= words.count {
            if words[at...].starts(with: mark) {
                found += 1
                at += mark.count
            } else {
                at += 1
            }
        }
        return found
    }

    // MARK: Markdown

    private static func fenceMark(_ row: Words) -> Words? {
        ["```", "~~~"].map(scalars).first { row.starts(with: $0) }
    }

    /// A list item's words, its box left out.
    private static func item(_ row: Words) -> Words? {
        // Its end stays: "- " is an item with no words yet, not a dash.
        let row = Words(row.drop(while: isSpace))
        var rest = row[...]
        if let mark = row.first, "-*+•".unicodeScalars.contains(mark) {
            rest = rest.dropFirst()
        } else {
            let digits = row.prefix { ("0"..."9").contains($0) }.count
            guard digits > 0, row.count > digits, row[digits] == "." || row[digits] == ")" else { return nil }
            rest = rest.dropFirst(digits + 1)
        }
        guard rest.first == " " || rest.first == "\t" else { return nil }
        let words = trimmed(rest)
        for box in ["[ ]", "[x]", "[X]"].map(scalars) where words.starts(with: box) { return trimmed(words[box.count...]) }
        return words
    }

    /// A heading's words: `## Done`, or a line all in bold that ends no sentence.
    private static func heading(_ row: Words) -> Words? {
        let hashes = row.prefix { $0 == "#" }.count
        if (1...6).contains(hashes), row.count > hashes, isSpace(row[hashes]) {
            var words = trimmed(row[hashes...])
            while words.last == "#" { words.removeLast() }
            return trimmed(words[...])
        }
        let bold = scalars("**")
        var inner = row[...]
        if inner.last == ":" || inner.last == "：" { inner = inner.dropLast() }
        guard inner.count >= 4, inner.starts(with: bold), ends(inner, with: bold) else { return nil }
        let words = trimmed(inner.dropFirst(2).dropLast(2))
        guard let last = words.last, count(of: bold, in: words) == 0, !".!?。！？…".unicodeScalars.contains(last) else { return nil }
        return words
    }

    private static func isBreak(_ row: Words) -> Bool {
        let marks = row.filter { !isSpace($0) }
        guard marks.count >= 3, let first = marks.first, "*-_".unicodeScalars.contains(first) else { return false }
        return marks.allSatisfy { $0 == first }
    }

    private static func blocks(_ rows: [Words]) -> [Block] {
        var out: [Block] = []
        var fence: Words?
        // A blank row ends a paragraph or an item.
        var open = false
        for row in rows {
            let line = trimmed(row[...])
            if let mark = fence {
                if line.starts(with: mark) { fence = nil }
                continue
            }
            if let mark = fenceMark(line) {
                fence = mark
                out.append(.gap)
                open = false
                continue
            }
            if line.isEmpty || isBreak(line) {
                open = false
                continue
            }
            var inItem = false
            if case .item? = out.last { inItem = true }
            let code = (row.starts(with: scalars("    ")) || row.first == "\t") && !open && !inItem
            if line.first == ">" || line.first == "|" || code {
                if out.last != .gap { out.append(.gap) }
                open = false
            } else if let words = item(row) {
                out.append(.item(words))
                open = true
            } else if let words = heading(line) {
                out.append(.heading(words))
                open = false
            } else if open, case .text(let text)? = out.last {
                out[out.count - 1] = .text(text + [" "] + line)
            } else if open, case .item(let text)? = out.last {
                out[out.count - 1] = .item(text + [" "] + line)
            } else {
                out.append(.text(line))
                open = true
            }
        }
        return out
    }

    /// Markdown words as they read: no emphasis, code marks or addresses
    /// behind words, on one line.
    static func plain(_ text: String) -> String { string(plain(scalars(text))[...]) }

    private static func plain(_ words: Words) -> Words { squeeze(inline(words, hidden: false)) }

    /// Stands for code and links where only the words around them matter.
    private static let object: Unicode.Scalar = "\u{FFFC}"

    private static func inline(_ chars: Words, hidden: Bool) -> Words {
        func at(_ i: Int) -> Unicode.Scalar? { chars.indices.contains(i) ? chars[i] : nil }
        func find(_ from: Int, _ wanted: Unicode.Scalar) -> Int? {
            from < chars.count ? chars[from...].firstIndex(of: wanted) : nil
        }
        func ticks(_ from: Int) -> Int { chars[from...].prefix { $0 == "`" }.count }
        func word(_ c: Unicode.Scalar?) -> Bool { c.map(isWord) ?? false }
        func space(_ c: Unicode.Scalar?) -> Bool { c.map(isSpace) ?? true }
        var out: Words = []
        // Where a lone `*` or `_` that may open emphasis stands in `out`.
        var opened: [(mark: Unicode.Scalar, place: Int)] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            let next = at(i + 1)
            if c == "`" {
                let run = ticks(i)
                if let close = (i + run..<chars.count).first(where: { chars[$0] == "`" && chars[$0 - 1] != "`" && ticks($0) == run }) {
                    if hidden { out.append(object) } else { out += chars[(i + run)..<close] }
                    i = close + run
                    continue
                }
            }
            let image = c == "!" && next == "["
            if c == "[" || image {
                let from = image ? i + 2 : i + 1
                if let close = find(from, "]"), at(close + 1) == "(", let end = find(close + 2, ")") {
                    if hidden { out.append(object) } else if !image { out += inline(Words(chars[from..<close]), hidden: false) }
                    i = end + 1
                    continue
                }
            }
            if c == "*" || c == "_" || c == "~", next == c {
                // Two underscores inside a name (`__init__`) are its own.
                let named = c == "_" && word(at(i + 2)) && i > 0 && word(at(i - 1))
                if !named {
                    i += 2
                    continue
                }
            }
            if c == "*" || c == "_" {
                let before = at(i - 1)
                if let open = opened.lastIndex(where: { $0.mark == c }), !space(before), !word(next) {
                    out.remove(at: opened[open].place)
                    opened.removeSubrange(open...)
                    i += 1
                    continue
                }
                if !word(before), !space(next) { opened.append((c, out.count)) }
            }
            out.append(c)
            i += 1
        }
        return out
    }

    /// Words with every run of spaces and line breaks as one space.
    private static func squeeze(_ words: Words) -> Words {
        Words(words.split(whereSeparator: isSpace).joined(separator: [" "]))
    }

    // MARK: Words

    /// Text as the rules read it: by Unicode scalar, as Rust's `char`, so
    /// both sides count and cut alike.
    typealias Words = [Unicode.Scalar]

    private static func scalars(_ text: String) -> Words { Array(text.unicodeScalars) }

    private static func string(_ words: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: words)
        return String(view)
    }

    private static func isSpace(_ c: Unicode.Scalar) -> Bool { c.properties.isWhitespace }
    private static func isWord(_ c: Unicode.Scalar) -> Bool { c.properties.isAlphabetic || c.properties.numericType != nil }

    private static func trimmed(_ words: ArraySlice<Unicode.Scalar>) -> Words { trimmed(words, where: isSpace) }

    private static func trimmed(_ words: ArraySlice<Unicode.Scalar>, where drops: (Unicode.Scalar) -> Bool) -> Words {
        var words = words.drop(while: drops)
        while let last = words.last, drops(last) { words.removeLast() }
        return Words(words)
    }

    /// Emoji, arrows and the like: they carry no words.
    private static func decor(_ c: Unicode.Scalar) -> Bool {
        guard c != object else { return false }
        switch c.value {
        case 0x200D, 0x2190...0x2BFF, 0xFE00...0xFE0F, 0x1F000...0x1FFFF: return true
        default: return false
        }
    }

    /// Without the emoji it starts or ends with.
    private static func undecorated(_ words: ArraySlice<Unicode.Scalar>) -> Words {
        trimmed(words) { isSpace($0) || decor($0) }
    }

    /// How wide words are: a CJK character says about as much as two letters.
    private static func width(_ words: ArraySlice<Unicode.Scalar>) -> Int {
        trimmed(words).reduce(0) { $0 + ($1.value >= 0x2E80 ? 2 : 1) }
    }

    /// Shortened words whose dot ends no sentence.
    private static let abbreviations: Set<String> = [
        "e.g", "i.e", "vs", "cf", "approx", "mr", "mrs", "dr", "np", "tzn", "tj", "m.in", "nr", "ca", "z.b", "d.h",
        "u.a", "bzw", "ggf", "inkl", "p.ex", "c.-à-d", "p.ej", "aprox", "ej", "т.е", "напр", "тобто", "napr", "tzv",
        "t.j", "örn",
    ]

    /// Where each sentence starts and ends in plain words.
    private static func sentences(_ chars: Words) -> [Range<Int>] {
        func at(_ i: Int, in set: String) -> Bool { chars.indices.contains(i) && set.unicodeScalars.contains(chars[i]) }
        func space(_ i: Int) -> Bool { !chars.indices.contains(i) || isSpace(chars[i]) }
        var parts: [Range<Int>] = []
        var start = 0
        var i = 0
        while i < chars.count {
            let wide = at(i, in: "。！？")
            guard wide || at(i, in: ".!?…") else {
                i += 1
                continue
            }
            let first = i
            while at(i, in: "。！？.!?…") { i += 1 }
            let dots = (first..<i).allSatisfy { at($0, in: ".…") }
            var end = i
            while at(end, in: ")\"”»’'」』）") { end += 1 }
            if wide || (space(end) && !(dots && carriesOn(chars, start: start, dot: first, dotsEnd: i, end: end))) {
                parts.append(start..<end)
                start = end
                while start < chars.count, space(start) { start += 1 }
                i = start
            }
        }
        if start < chars.count {
            // An emoji after the last sentence belongs to it.
            if let last = parts.last, undecorated(chars[start...]).isEmpty {
                parts[parts.count - 1] = last.lowerBound..<chars.count
            } else {
                parts.append(start..<chars.count)
            }
        }
        return parts
    }

    /// Whether the dot at `dot` ends no sentence: a small letter follows, or
    /// it closes an abbreviation, an initial or a number ("am 3. Mai").
    private static func carriesOn(_ chars: Words, start: Int, dot: Int, dotsEnd: Int, end: Int) -> Bool {
        guard let next = chars[end...].first(where: { !isSpace($0) }) else { return false }
        if next.properties.isLowercase { return true }
        guard dotsEnd - dot == 1 else { return false }
        let from = chars[start..<dot].lastIndex(where: isSpace).map { $0 + 1 } ?? start
        let word = scalars(string(chars[from..<dot].drop { !isWord($0) }).lowercased())
        let name = string(word[...])
        func digit(_ c: Unicode.Scalar) -> Bool { ("0"..."9").contains(c) }
        // Polish "ok. 5" is "about 5"; any other "ok." ends what it says.
        return (name == "ok" && digit(next)) || abbreviations.contains(name)
            || (word.count == 1 && word[0].properties.isAlphabetic)
            || ((1...2).contains(word.count) && word.allSatisfy(digit))
    }

    /// Cut at a word, with an ellipsis.
    private static func clip(_ words: Words) -> Words {
        guard words.count > longest else { return words }
        var cut = words[..<(longest - 1)]
        if !isSpace(words[longest - 1]), let space = cut.lastIndex(where: isSpace), cut.count - space <= 40 { cut = cut[..<space] }
        while let last = cut.last, isSpace(last) || ",;:–—-".unicodeScalars.contains(last) { cut.removeLast() }
        return Words(cut) + ["…"]
    }
}

/// The request for one last line (#658), for the prompts that take it: Claude
/// Code's through its prompt hook, Codex's as a part of the prompt the island
/// sends. Safe from any thread, as hooks are answered on their own.
final class SessionSentenceRequest: @unchecked Sendable {
    static let shared = SessionSentenceRequest()

    private let lock = NSLock()
    /// Whether a person sits at each running Claude Code session, on this Mac
    /// and on the hosts it reaches.
    private var attended: [String: Bool] = [:]
    /// The sessions the person hid (#310), whose sentence nobody would see.
    private var hidden: Set<String> = []
    /// The connections to other hosts, whose processes can't be read here.
    private var relays: Set<pid_t> = []
    private var shown = Set(ClaudeSessionProvider.allCases)

    /// The setting asks for the line, and previews would show it.
    static func wanted(_ defaults: UserDefaults = .standard) -> Bool {
        SessionSummaryMode.current(defaults) == .ask && defaults.bool(forKey: DefaultsKey.notchSessionsContentPreview)
    }

    /// What a prompt the island hands to an agent itself asks for on top.
    static func hint(for prompt: String, _ defaults: UserDefaults = .standard) -> String? {
        wanted(defaults) && SessionSentence.takesRequest(prompt) ? SessionSentence.request : nil
    }

    static func sits(_ record: ClaudeSessionRecord) -> Bool {
        record.job == nil && SessionSentence.attended(entrypoint: record.entrypoint)
    }

    func note(_ records: [ClaudeSessionRecord]) {
        let known = Dictionary(records.map { ($0.sessionID, Self.sits($0)) }, uniquingKeysWith: { first, _ in first })
        lock.withLock { attended = known }
    }

    /// What Claude Code's hook hears for a prompt: the request, never in
    /// `claude -p` nor a job in the background. The first prompt can come
    /// before its session was listed, whose record is read then.
    func answer(to payload: Data, _ defaults: UserDefaults = .standard,
                read: () -> [ClaudeSessionRecord] = { ClaudeSessionRegistryReader.read(ClaudeSessionRegistryReader.folders()) }) -> String? {
        guard Self.wanted(defaults), SessionSentence.asksFor(payload),
              let json = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let session = json["session_id"] as? String else { return nil }
        if lock.withLock({ hidden.contains(session) }) { return nil }
        let sits = lock.withLock { attended[session] } ?? read().first { $0.sessionID == session }.map(Self.sits) ?? false
        return sits ? SessionSentence.request : nil
    }

    func note(hidden: Set<String>, relays: Set<pid_t>, shown: Set<ClaudeSessionProvider>) {
        lock.withLock { (self.hidden, self.relays, self.shown) = (hidden, relays, shown) }
    }

    /// What another agent's hook, or the island's own plugin inside one, hears
    /// for a prompt: the request in the agent's own form, never where nobody
    /// may sit nor from another host, whose agent's process isn't read.
    func answer(agent payload: Data, from peer: pid_t, _ defaults: UserDefaults = .standard,
                arguments: (Int32) -> [String] = SessionSentenceAgents.arguments(of:)) -> Data? {
        guard Self.wanted(defaults), let ask = SessionSentenceAgents.read(payload) else { return nil }
        let id = ask.session.map { AgentHookEvent.id(ask.provider, $0) } ?? ""
        guard lock.withLock({ shown.contains(ask.provider) && !relays.contains(peer) && !hidden.contains(id) }) else { return nil }
        return ask.answer { arguments(Self.process(ask, peer: peer)) }
    }

    /// The process whose arguments tell how the agent was started.
    private static func process(_ ask: SessionSentenceAgents.Ask, peer: pid_t) -> Int32 {
        // Amp runs its plugins in a process of their own, which names Amp's.
        if ask.provider == .amp { return ask.pid }
        let agent = AgentHookProcess.agent(fromHook: peer, hint: ask.pid)
        // Kiro CLI's hooks run in its agent server, below its terminal UI (#238).
        return ask.provider == .kiro ? AgentKiro.terminalProcess(of: agent) : agent
    }
}

/// The last replies read, by their words. Safe from any thread.
private final class SentenceCache: @unchecked Sendable {
    static let most = 128
    private let lock = NSLock()
    private var readings: [String: SessionSentence.Reading] = [:]

    func reading(of reply: String) -> SessionSentence.Reading {
        if let known = lock.withLock({ readings[reply] }) { return known }
        let reading = SessionSentence.read(reply)
        lock.withLock {
            if readings.count >= Self.most { readings.removeAll() }
            readings[reply] = reading
        }
        return reading
    }
}
