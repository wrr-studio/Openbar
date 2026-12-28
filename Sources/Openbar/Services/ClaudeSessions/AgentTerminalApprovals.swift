// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Gemini CLI's and Copilot CLI's permission dialogs, answered from the
/// island (#417).
///
/// Gemini CLI runs `BeforeTool` before its policy check, and an `allow`
/// there only lets the call go on to the check, which still asks (checked in
/// 0.72.1's scheduler: only `deny` and `ask` change anything). Copilot CLI's
/// `preToolUse` and `permissionRequest` can allow, but run before its own
/// rules, its approvals for a folder and its read-only commands, so a hook
/// held there would ask for calls Copilot allows by itself, and its own
/// dialog would not show until the island let go. So the island waits for the dialog itself: Gemini's
/// `Notification` (`ToolPermission`) and Copilot's `notification`
/// (`permission_prompt`) come as it opens, and the island answers it the way
/// the person would, with the dialog's keys in the session's terminal, while
/// the dialog stays usable there. Whichever answers first wins: the call
/// running (`AfterTool`, `postToolUse`) or the session's log saying the
/// dialog was turned down closes the island's card.
///
/// Both dialogs pick a choice by its number at once and turn the call down
/// with Escape: 1 allows once, 2 allows the same again (Gemini: for the
/// session; Copilot: the command in this folder, kept in its
/// permissions-config.json), Escape says no and ends the turn. The second
/// choice isn't always there, so Always is offered only where it is.
enum AgentTerminalApprovals {
    /// The oldest releases whose dialog was checked to take these keys and
    /// whose hooks tell of it; an older one, or one whose version isn't
    /// known, keeps its prompts in its terminal, as before.
    static let geminiMinimum = "0.66.0"
    static let copilotMinimum = "1.0.105"

    static func minimum(_ provider: ClaudeSessionProvider) -> String? {
        switch provider {
        case .gemini: return geminiMinimum
        case .copilot: return copilotMinimum
        default: return nil
        }
    }

    /// Whether the island answers this release's dialog.
    static func supports(_ provider: ClaudeSessionProvider, version: String?) -> Bool {
        guard let minimum = minimum(provider), let version else { return false }
        return atLeast(version, minimum)
    }

    /// Compares the dotted numbers a version starts with: `1.0.122-3` reads
    /// as 1.0.122. A version with no number at its start is never enough.
    static func atLeast(_ version: String, _ minimum: String) -> Bool {
        guard let have = numbers(version), let need = numbers(minimum) else { return false }
        for index in 0..<max(have.count, need.count) {
            let a = index < have.count ? have[index] : 0, b = index < need.count ? need[index] : 0
            if a != b { return a > b }
        }
        return true
    }

    static func numbers(_ version: String) -> [Int]? {
        var trimmed = Substring(version.trimmingCharacters(in: .whitespacesAndNewlines))
        if trimmed.hasPrefix("v") { trimmed = trimmed.dropFirst() }
        let core = trimmed.prefix { $0.isNumber || $0 == "." }
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 4 else { return nil }
        var values: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.count <= 9, let value = Int(part) else { return nil }
            values.append(value)
        }
        return values
    }

    /// The keys that answer the dialog: its first choice, its second where
    /// it offers one that allows again, or Escape.
    static func keys(_ decision: ClaudeHookMessage.Decision, _ asked: ClaudePermission) -> [ClaudeTypingStep]? {
        guard !asked.asksQuestions else { return nil }
        switch decision {
        case .allow: return [.keys([.digit(1)])]
        case .allowAlways where asked.offersAlways: return [.keys([.digit(2)])]
        case .deny: return [.keys([.escape])]
        default: return nil
        }
    }

    /// Whether the dialog the keys answer is on the terminal's screen, read
    /// just before they are pressed, and for Always whether its second
    /// choice allows again: a dialog answered meanwhile, in the terminal,
    /// never gets keys meant for it (Escape would cancel Gemini's running
    /// turn, a digit would land in its prompt).
    /// Nil when the text read shows nothing of the agent at all, as a
    /// console's main buffer while a full-screen program draws on another
    /// (Copilot CLI on Windows): then the session's log is the check.
    /// `subject` is what the card asks about: the dialog must name it too,
    /// whole, so a card never answers another call's dialog that opened
    /// meanwhile (#671). `folder` is the session's, which Gemini names files
    /// from.
    static func dialogShows(_ provider: ClaudeSessionProvider, always: Bool, lines: [String], subject: String,
                            folder: String) -> Bool? {
        let rows = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let bottom = rows.suffix(30)
        func has(_ choice: String) -> Bool { bottom.contains { $0.contains(choice) } }
        // A card with nothing to compare, as for a tool without arguments, names none.
        let asked = !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch provider {
        case .gemini:
            let named = asked && TerminalDialog(rows, choice: "1. Allow once")?.geminiNames(subject, folder: folder) == true
            let shown = named && has("1. Allow once") && (!always || has("2. Allow"))
            return shown || ["1. Allow once", "Type your message", "workspace (/directory)", "? for shortcuts", "esc to cancel"].contains(where: has)
                ? shown : nil
        case .copilot:
            let named = asked && TerminalDialog(rows, choice: "1. Yes")?.copilotNames(subject) == true
            let shown = named && has("1. Yes") && (!always || has("2. Yes, and"))
            return shown || ["1. Yes", "Do you want", "esc to cancel", "/ commands", "ctrl+e", "Copilot"].contains(where: has) ? shown : nil
        default: return false
        }
    }

    // MARK: Gemini CLI

    /// Whether Gemini's dialog for these details has "Allow for this
    /// session" second (its ToolConfirmationMessage): a shell command, a
    /// file edit or a fetch, but not an edit of a build file, which Gemini
    /// won't let be allowed for good. Its hooks don't say which commands
    /// carry flags Gemini doesn't trust: where the terminal's screen can be
    /// read, the island checks the second choice before pressing it
    /// (`dialogShows`); elsewhere "2" there answers no, which runs nothing.
    static func geminiOffersAlways(_ details: [String: Any]) -> Bool {
        let type = details["type"] as? String
        guard type == "exec" || type == "edit" || type == "info" else { return false }
        if details["isModifying"] as? Bool == true || details["isBuildFile"] as? Bool == true { return false }
        for flag in ["untrustedFlags", "modifiedBuildFiles"] {
            if let list = details[flag] as? [Any], !list.isEmpty { return false }
        }
        if type == "edit", let path = (details["filePath"] as? String) ?? (details["fileName"] as? String),
           isGeminiBuildFile(path) { return false }
        return true
    }

    /// Gemini's build files (`isBuildFile` in its core): an edit of one
    /// is never allowed for the session.
    static let geminiBuildFiles: Set<String> = [
        "BUILD", "BUILD.bazel", "WORKSPACE", "WORKSPACE.bazel", "MODULE.bazel", ".bazelrc", ".blazerc",
        "Makefile", "makefile", "GNUmakefile", "CMakeLists.txt", "package.json", "package-lock.json",
        "pnpm-lock.yaml", "yarn.lock", "bun.lockb", "setup.py", "setup.cfg", "pyproject.toml", "go.mod", "go.sum",
        "Cargo.toml", "Cargo.lock", "pom.xml", "build.gradle", "build.gradle.kts", "settings.gradle",
        "settings.gradle.kts", "Dockerfile", "Containerfile",
    ]

    static func isGeminiBuildFile(_ path: String) -> Bool {
        let name = String(path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? Substring(path))
        if geminiBuildFiles.contains(name) || name.hasPrefix("Dockerfile.") || name.hasPrefix("Containerfile.") { return true }
        let ext = (name as NSString).pathExtension.lowercased()
        return ["bzl", "bazel", "bzlmod", "mk", "cmake"].contains(ext)
    }

    /// Gemini's settings.json for a session, from its transcript path
    /// (`<home>/.gemini/tmp/<project>/chats/session-….jsonl`).
    static func geminiSettings(transcript: String) -> URL? {
        let url = URL(fileURLWithPath: transcript)
        let chats = url.deletingLastPathComponent()
        guard chats.lastPathComponent == "chats" else { return nil }
        let tmp = chats.deletingLastPathComponent().deletingLastPathComponent()
        guard tmp.lastPathComponent == "tmp" else { return nil }
        return tmp.deletingLastPathComponent().appending(path: "settings.json")
    }

    /// Whether Gemini offers "Allow for this session" in `folder` at all:
    /// not with `security.disableAlwaysAllow` or `admin.secureModeEnabled`
    /// on, and with folder trust on (Gemini's default) only in a folder its
    /// `trustedFolders.json` trusts. Settings it can't read offer nothing.
    static func geminiAllowsAlways(settings: URL, folder: String) -> Bool {
        var json: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: settings.path) {
            guard let data = try? Data(contentsOf: settings),
                  let read = (try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed])) as? [String: Any]
            else { return false }
            json = read
        }
        let security = json["security"] as? [String: Any]
        if security?["disableAlwaysAllow"] as? Bool == true { return false }
        if (json["admin"] as? [String: Any])?["secureModeEnabled"] as? Bool == true { return false }
        let trust = (security?["folderTrust"] as? [String: Any])?["enabled"] as? Bool ?? true
        guard trust else { return true }
        let file = settings.deletingLastPathComponent().appending(path: "trustedFolders.json")
        guard let data = try? Data(contentsOf: file),
              let rules = (try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed])) as? [String: String]
        else { return false }
        return geminiTrusts(rules, folder: folder)
    }

    /// Gemini's `isPathTrusted`: the longest rule whose folder holds this
    /// one decides; `TRUST_PARENT` trusts the folder above its path.
    static func geminiTrusts(_ rules: [String: String], folder: String) -> Bool {
        func clean(_ path: String) -> String {
            let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            return real.count > 1 && real.hasSuffix("/") ? String(real.dropLast()) : real
        }
        let target = clean(folder)
        var best: (length: Int, level: String)?
        for (path, level) in rules {
            let effective = clean(level == "TRUST_PARENT" ? (path as NSString).deletingLastPathComponent : path)
            guard target == effective || target.hasPrefix(effective == "/" ? "/" : effective + "/") else { continue }
            if best.map({ path.count > $0.length }) ?? true { best = (path.count, level) }
        }
        return best?.level == "TRUST_FOLDER" || best?.level == "TRUST_PARENT"
    }

    /// The version of the Gemini CLI a process runs, read from the
    /// package.json above its script (`node …/@google/gemini-cli/…`).
    static func geminiVersion(arguments: [String]) -> String? {
        for argument in arguments.dropFirst() where argument.hasPrefix("/") && argument.contains("gemini") {
            if let version = packageVersion(above: argument, name: geminiPackage) { return version }
        }
        return nil
    }

    static let geminiPackage = "@google/gemini-cli"

    /// The version in the nearest package.json named `name` above `path`,
    /// links followed: npm's and Homebrew's `gemini` are links into it.
    static func packageVersion(above path: String, name: String) -> String? {
        var url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        for _ in 0..<8 {
            url = url.deletingLastPathComponent()
            guard url.path != "/" else { return nil }
            let manifest = url.appending(path: "package.json")
            guard let data = try? Data(contentsOf: manifest),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            if json["name"] as? String == name { return json["version"] as? String }
        }
        return nil
    }

    // MARK: Copilot CLI

    /// The session's log, which tells of its permission prompts.
    static func copilotEvents(folder: URL, session: String) -> URL? {
        guard !session.isEmpty, !session.contains("/"), !session.contains(".."), session.count <= 128 else { return nil }
        return folder.appending(path: "session-state/\(session)/events.jsonl")
    }

    /// What Copilot's last `permission.requested` says of the dialog it
    /// opens: its id and whether its second choice approves the command for
    /// this folder (a shell command's prompt that can offer it).
    struct CopilotAsk: Equatable {
        let request: String
        let offersAlways: Bool
    }

    /// Copilot may write the line a moment after its notification ran, so
    /// one from before the card (`since`) is another prompt's.
    static func copilotAsk(lines: [Substring], since: Date? = nil) -> CopilotAsk? {
        for line in lines.reversed() where line.contains("\"permission.requested\"") {
            guard let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  json["type"] as? String == "permission.requested", let data = json["data"] as? [String: Any],
                  let request = data["requestId"] as? String else { continue }
            if let since {
                guard let stamp = (json["timestamp"] as? String).flatMap(date), stamp >= since.addingTimeInterval(-1) else { return nil }
            }
            let prompt = data["promptRequest"] as? [String: Any]
            let always = prompt?["kind"] as? String == "commands" && prompt?["canOfferSessionApproval"] as? Bool == true
            return CopilotAsk(request: request, offersAlways: always)
        }
        return nil
    }

    // MARK: Answered in the agent

    /// How the agent's own dialog was answered, as its log tells.
    enum Settled: Equatable {
        case allowed
        case denied
    }

    /// Whether the session's log says the dialog shown since `since` was
    /// answered there: Gemini writes "Request cancelled." when it's turned
    /// down (no hook runs then); Copilot writes `permission.completed`.
    static func settled(_ provider: ClaudeSessionProvider, lines: [Substring], since: Date, request: String? = nil) -> Settled? {
        let earliest = since.addingTimeInterval(-1)
        for line in lines.reversed() {
            switch provider {
            case .gemini:
                guard line.contains("Request cancelled.") || line.contains("\"cancelled\""),
                      let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                      let stamp = (json["timestamp"] as? String).flatMap(date), stamp >= earliest else { continue }
                if json["type"] as? String == "info", json["content"] as? String == "Request cancelled." { return .denied }
            case .copilot:
                guard line.contains("\"permission.completed\""),
                      let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                      json["type"] as? String == "permission.completed",
                      let stamp = (json["timestamp"] as? String).flatMap(date), stamp >= earliest,
                      let data = json["data"] as? [String: Any] else { continue }
                if let request, let id = data["requestId"] as? String, id != request { continue }
                let kind = (data["result"] as? [String: Any])?["kind"] as? String ?? ""
                return kind.hasPrefix("denied") || kind == "cancelled" || kind == "reject" ? .denied : .allowed
            default: return nil
            }
        }
        return nil
    }

    /// The last lines of a log, at most `limit` bytes of it.
    static func tail(_ url: URL, limit: Int = 256 * 1024) -> [Substring] {
        // The path comes from a hook: only a plain file is read, and only its end.
        guard let kind = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType,
              kind == .typeRegular, let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return [] }
        let start = size > UInt64(limit) ? size - UInt64(limit) : 0
        try? handle.seek(toOffset: start)
        guard let data = try? handle.read(upToCount: limit), let text = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1) else { return [] }
        var lines = text.split(separator: "\n")
        // A cut first line is no whole record.
        if start > 0, !lines.isEmpty { lines.removeFirst() }
        return lines
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}

extension ClaudePermission {
    /// This request with the marks another one carries: its call, input
    /// and diffs (Copilot's PowerShell, read as Bash).
    func renewing(from other: ClaudePermission) -> ClaudePermission {
        var copy = self
        copy.toolID = other.toolID
        copy.inputKey = other.inputKey
        copy.diffs = other.diffs
        return copy
    }

    /// The same request, offering Always or not.
    func offering(always: Bool) -> ClaudePermission {
        var copy = ClaudePermission(requestID: requestID, tool: tool, summary: summary, detail: detail, content: content,
                                    offersAlways: always, since: since)
        copy.toolID = toolID
        copy.inputKey = inputKey
        copy.questions = questions
        copy.diffs = diffs
        copy.planModes = planModes
        copy.inAgentDialog = inAgentDialog
        copy.risk = risk
        return copy
    }
}

/// What a dialog on the screen says above its choices: the text in its
/// frame, a row at a time, and how many columns that text has. The same as
/// `Dialog` in terminal_approvals.rs; both run `terminal_dialog_cases.json`.
struct TerminalDialog {
    let rows: [String]
    let width: Int

    /// The dialog whose first choice is the last one on the screen. Nil when
    /// its frame isn't there whole, as when its top is scrolled away.
    init?(_ screen: [String], choice: String) {
        guard let end = screen.lastIndex(where: { $0.contains(choice) }) else { return nil }
        self.init(frame: screen[..<end])
    }

    /// The frame these rows end in, its last row still inside.
    private init?(frame rows: ArraySlice<String>) {
        guard let top = rows.lastIndex(where: { !$0.hasPrefix("│") }), let width = Self.width(rows[top]) else { return nil }
        var texts: [String] = []
        for row in rows[(top + 1)...] {
            guard let text = Self.framed(row) else { return nil }
            texts.append(text)
        }
        self.rows = texts
        self.width = width
    }

    /// The text of the last frame inside the dialog above `end`: a command,
    /// a path or an address. A row that isn't framed, or a frame cut before
    /// it closes ("↓ 27 more lines below"), makes it nil.
    private func inner(_ end: Int) -> TerminalDialog? {
        guard let bottom = rows[..<end].lastIndex(where: { !$0.isEmpty }),
              rows[bottom].hasPrefix("╰"), rows[bottom].hasSuffix("╯") else { return nil }
        return TerminalDialog(frame: rows[..<bottom])
    }

    /// Where the paragraph that ends just before `end` starts.
    private func paragraph(_ end: Int) -> Int {
        rows[..<end].lastIndex(where: \.isEmpty).map { $0 + 1 } ?? 0
    }

    /// Gemini frames a command. It names a file in its first row, from the
    /// session's folder, and lists what it fetches.
    func geminiNames(_ subject: String, folder: String) -> Bool {
        func asks(_ question: String) -> Int? { rows.lastIndex { $0.hasPrefix(question) } }
        if let at = asks("Allow execution of [") {
            // Gemini wraps a command two columns before its frame ends.
            return inner(at).map { Self.shows($0.rows[...], width: $0.width - 2, subject) } ?? false
        }
        if asks("Apply this change?") != nil {
            return rows.first.map { Self.geminiHeader($0, width: width, names: Self.relative(subject, to: folder)) } ?? false
        }
        guard let at = asks("Do you want to proceed?") else { return false }
        let listed = rows[paragraph(at)..<at].map { $0.trimmingCharacters(in: .whitespaces) }
        guard listed.first == "URLs to fetch:" else { return Self.shows(listed[...], width: width, subject) }
        let list = Self.lines(subject.trimmingCharacters(in: .whitespacesAndNewlines)).map { "- " + $0 }.joined(separator: "\n")
        return Self.shows(listed[1...], width: width, list)
    }

    /// Copilot frames a command, a path or an address, and names a file it
    /// writes in its question.
    func copilotNames(_ subject: String) -> Bool {
        guard let last = rows.lastIndex(where: { !$0.isEmpty }) else { return false }
        let start = paragraph(last + 1)
        if rows[start].hasPrefix("Do you want to run this ") || rows[start].hasPrefix("Do you want to allow this") {
            return inner(start).map { Self.shows($0.rows[...], width: $0.width, subject) } ?? false
        }
        return ["create", "edit"].contains {
            Self.shows(rows[start...last], width: width, "Do you want to \($0) \(subject)?")
        }
    }

    /// The columns a frame leaves for its text, from its top row.
    private static func width(_ top: String) -> Int? {
        guard top.hasPrefix("╭"), top.hasSuffix("╮"), top.count >= 4,
              top.dropFirst().dropLast().allSatisfy({ $0 == "─" }) else { return nil }
        return top.count - 4
    }

    /// The text of a row in a frame, without the frame and its padding.
    private static func framed(_ row: String) -> String? {
        guard row.count >= 2, row.hasPrefix("│"), row.hasSuffix("│") else { return nil }
        var text = Array(row.unicodeScalars.dropFirst().dropLast())
        if text.first == " " { text.removeFirst() }
        return string(trimmedEnd(text[...]))
    }

    // MARK: Comparing

    private typealias Scalars = ArraySlice<Unicode.Scalar>

    private static func string(_ scalars: Scalars) -> String {
        var text = String.UnicodeScalarView()
        text.append(contentsOf: scalars)
        return String(text)
    }

    private static func blank(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\t" }
    private static func trimmedStart(_ text: Scalars) -> Scalars { text.drop(while: blank) }
    private static func trimmedEnd(_ text: Scalars) -> Scalars {
        text[..<(text.lastIndex { !blank($0) }.map { $0 + 1 } ?? text.startIndex)]
    }

    private static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }

    /// Whether `rows`, `width` columns wide, show `text` from its first
    /// character to its last and nothing else, but for empty rows and spaces
    /// around it. A long line may go on in the next row, but only where its
    /// next word had no room left, and inside a word only in a full row or
    /// where Copilot breaks one: rows that break elsewhere are another
    /// command, over several lines or with a space more. A row's end hides
    /// the spaces there: one is what a wrap takes, more can't be told, so
    /// they don't match. A line break just where a wrap would come looks the
    /// same as the wrap on any screen.
    static func shows(_ rows: ArraySlice<String>, width: Int, _ text: String) -> Bool {
        // Copilot breaks a word after these, and between wide letters.
        func breaks(_ scalar: Unicode.Scalar) -> Bool { scalar == "-" || scalar == "/" || scalar == "!" || isWide(scalar) }
        guard let top = rows.firstIndex(where: { !$0.isEmpty }), let bottom = rows.lastIndex(where: { !$0.isEmpty }) else { return false }
        // Copilot draws the return of a Windows line break.
        let returns = text.range(of: "\r\n", options: .literal) != nil
        var drawn = rows[top...bottom].map { row -> Scalars in
            var scalars = Array(row.unicodeScalars)[...]
            if returns, scalars.last == "\u{240D}" { scalars.removeLast() }
            return trimmedEnd(scalars)
        }[...]
        for (index, line) in lines(text.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n"))).enumerated() {
            guard var shown = drawn.popFirst() else { return false }
            if index == 0 { shown = trimmedStart(shown) }
            guard var rest = after(trimmedEnd(Array(line.unicodeScalars)[...]), shown) else { return false }
            while !rest.isEmpty {
                let next = trimmedStart(rest)
                let gap = rest.count - next.count, used = cells(shown)
                let word = next.prefix { !blank($0) }
                let full = used + (next.first.map(isWide) == true ? 1 : 0) >= width
                if gap > 1 || (gap == 0 && !full && shown.last.map(breaks) != true) || used + gap + cells(word) <= width {
                    return false
                }
                guard let row = drawn.popFirst(), !row.isEmpty, let left = after(next, row) else { return false }
                rest = left
                shown = row
            }
        }
        return drawn.isEmpty
    }

    /// What of `text` is left after `row`, nil where they differ. Spaces
    /// count one by one; a tab is drawn as any number of them.
    private static func after(_ text: Scalars, _ row: Scalars) -> Scalars? {
        var text = text, row = row
        while let scalar = row.first {
            if blank(scalar) {
                let run = text.prefix(while: blank), drawn = row.prefix(while: blank)
                guard !run.isEmpty, run.contains("\t") || run.count == drawn.count else { return nil }
                text = text.dropFirst(run.count)
                row = row.dropFirst(drawn.count)
            } else {
                guard text.first == scalar else { return nil }
                text = text.dropFirst()
                row = row.dropFirst()
            }
        }
        return text
    }

    /// The columns a text takes.
    private static func cells(_ text: Scalars) -> Int { text.reduce(0) { $0 + (isWide($1) ? 2 : 1) } }

    /// Whether a letter takes two columns, as Chinese, Japanese and Korean
    /// ones and emoji do.
    private static func isWide(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F, 0xFF00...0xFF60,
             0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x3FFFD,
             0x231A...0x231B, 0x23E9...0x23EC, 0x23F0, 0x23F3, 0x25FD...0x25FE, 0x2614...0x2615, 0x2648...0x2653,
             0x267F, 0x2693, 0x26A1, 0x26AA...0x26AB, 0x26BD...0x26BE, 0x26C4...0x26C5, 0x26CE, 0x26D4, 0x26EA,
             0x26F2...0x26F3, 0x26F5, 0x26FA, 0x26FD, 0x2705, 0x270A...0x270B, 0x2728, 0x274C, 0x274E,
             0x2753...0x2755, 0x2757, 0x2795...0x2797, 0x27B0, 0x27BF, 0x2B1B...0x2B1C, 0x2B50, 0x2B55: return true
        default: return false
        }
    }

    // MARK: Gemini's files

    /// Whether the first row of Gemini's dialog for an edit, in a dialog
    /// `width` columns wide, names this file, and whole: it cuts a path over 35 characters
    /// ("src/.../src/sessions/service.rs"), which could then be another file's.
    static func geminiHeader(_ header: String, width: Int, names file: String) -> Bool {
        guard header.hasPrefix("?") else { return false }
        var text = header.dropFirst().trimmingCharacters(in: .whitespaces)
        // "1 of 2" stands at the row's very end while more calls wait.
        if cells(Array(header.unicodeScalars)[...]) == width, let count = text.range(of: #" {2}\d+ of \d+$"#, options: .regularExpression) {
            text = text[..<count.lowerBound].trimmingCharacters(in: .whitespaces)
        }
        if let label = ["WriteFile", "Edit"].first(where: { text.hasPrefix($0) }) { text = String(text.dropFirst(label.count)) }
        text = text.trimmingCharacters(in: .whitespaces)
        return text == "Writing to \(file)" || text == "Create \(file)" || text.hasPrefix("\(file): ")
    }

    /// A file's path from the session's folder, as Gemini writes it.
    static func relative(_ path: String, to folder: String) -> String {
        let file = path.split(separator: "/"), home = folder.split(separator: "/")
        guard path.hasPrefix("/"), !home.isEmpty else { return file.joined(separator: "/") }
        let shared = zip(file, home).prefix { $0 == $1 }.count
        return (Array(repeating: "..", count: home.count - shared) + file[shared...]).joined(separator: "/")
    }
}
