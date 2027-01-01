// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What one turn left behind (#404): the files it changed, the checks its
/// shell commands ran and what is still open. Built on the Mac from tool
/// names, paths, commands and exit codes; no AI service is asked anything.
/// Paths, labels, open items' words and diffs appear only with previews on.
struct SessionHandoff: Equatable {
    /// What kind of check a shell command ran.
    enum CheckKind: String, Equatable, CaseIterable {
        case test, build, lint, typecheck, format
    }

    enum Outcome: String, Equatable {
        case passed, failed, unknown, running
    }

    struct File: Equatable {
        /// Relative to the session's folder; only with previews on.
        var path: String?
        var added = 0
        var removed = 0
    }

    struct Check: Equatable {
        var kind: CheckKind
        /// The command's first line; only with previews on.
        var label: String?
        var outcome: Outcome
        var exitCode: Int?
    }

    struct Open: Equatable {
        enum Source: String, Equatable { case task, check, reply }
        var source: Source
        /// What is open, in the agent's words; only with previews on.
        var text: String?
    }

    var changed: [File] = []
    /// Distinct files edited, previews on or off.
    var changedCount = 0
    /// The files' keys, which tell what the session changed without their
    /// paths (#618).
    var changedKeys: [UInt64] = []
    var added = 0
    var removed = 0
    var checks: [Check] = []
    var open: [Open] = []
    var openCount: Int { open.count }
    /// False with previews off: the last reply was not read for open items.
    var replyRead = false
    /// The turn's changes as diffs, with previews on.
    var diffs: [ClaudeFileDiff] = []

    var failedChecks: Int { checks.filter { $0.outcome == .failed }.count }
}

/// What a tool call adds to its turn's handoff, read from its input as it
/// starts: the check a shell command runs, or the file an edit writes. The
/// command itself is never kept.
struct SessionHandoffMark: Equatable {
    var check: SessionHandoff.CheckKind?
    /// Tells runs of the same command apart without keeping it.
    var key: UInt64 = 0
    /// The command's first line, only with previews on.
    var label: String?
    /// A file the tool writes, for agents that tell no lines: its key, and
    /// its path only with previews on.
    var file: UInt64?
    var path: String?
    /// The lines that edit adds and takes out, read from its input alone.
    var added = 0
    var removed = 0
    /// What that edit changes, from its input alone; only with previews on.
    var diff: ClaudeFileDiff?
    /// The agent never tells how the command went: a command sent to the
    /// background, or an agent like Aider that reports no failure.
    var unknownOutcome = false

    static let shells: Set<String> = ["Bash", "PowerShell"]
    static let editors: Set<String> = ["Edit", "Write", "MultiEdit", "NotebookEdit"]

    /// The mark for a tool by the name Claude Code gives it. `files` marks
    /// the files edits write, for agents whose own facts don't count them.
    static func of(tool name: String, input: [String: Any], previews: Bool, files: Bool = true) -> SessionHandoffMark? {
        if shells.contains(name), let command = input["command"] as? String {
            var mark = check(command, previews: previews)
            if input["run_in_background"] as? Bool == true { mark?.unknownOutcome = true }
            return mark
        }
        guard files, editors.contains(name) else { return nil }
        for key in ["file_path", "notebook_path", "filePath", "absolute_path", "path"] {
            guard let path = input[key] as? String, !path.isEmpty else { continue }
            let edit = lines(name, input: input, path: path)
            return SessionHandoffMark(file: SessionHandoffLedger.key(path), path: previews ? path : nil,
                                      added: edit.added, removed: edit.removed,
                                      diff: previews ? edit.diff.map { ClaudeFileDiffs.limited([$0]) }?.first : nil)
        }
        return nil
    }

    /// The lines an edit's own input changes, matched line by line; no file
    /// is read. A whole file written counts every line it holds.
    static func lines(_ name: String, input: [String: Any], path: String) -> (added: Int, removed: Int, diff: ClaudeFileDiff?) {
        var edits: [(old: String, new: String, all: Bool)] = []
        if let old = input["old_string"] as? String, let new = input["new_string"] as? String {
            edits.append((old, new, input["replace_all"] as? Bool == true))
        }
        for case let edit as [String: Any] in input["edits"] as? [Any] ?? [] {
            if let old = edit["old_string"] as? String, let new = edit["new_string"] as? String {
                edits.append((old, new, edit["replace_all"] as? Bool == true))
            }
        }
        if !edits.isEmpty {
            let diff = ClaudeFileDiffs.edits(path: path, edits, file: nil)
            return (diff.added, diff.removed, diff)
        }
        if let content = input["content"] as? String, !content.isEmpty {
            let added = content.split(separator: "\n", omittingEmptySubsequences: false).count - (content.hasSuffix("\n") ? 1 : 0)
            return (added, 0, ClaudeFileDiffs.write(path: path, content: content, exists: false, file: nil))
        }
        return (0, 0, nil)
    }

    /// The mark for a shell command, or nil when it runs no check. A command
    /// a shell is handed (`bash -lc '…'`) is named and told apart by itself.
    static func check(_ command: String, previews: Bool) -> SessionHandoffMark? {
        var masked = false
        guard let kind = SessionHandoffCommands.classify(command, masked: &masked) else { return nil }
        let inner = SessionHandoffCommands.inner(command)
        return SessionHandoffMark(check: kind, key: SessionHandoffCommands.key(inner),
                                  label: previews ? SessionHandoffCommands.label(inner) : nil,
                                  unknownOutcome: masked)
    }

    /// Without previews only the kind and the keys stay.
    func stripped() -> SessionHandoffMark {
        var mark = self
        mark.label = nil
        mark.path = nil
        mark.diff = nil
        return mark
    }
}

// MARK: Ledger

/// One turn's, or one session's, edits and checks as they happen. A turn's
/// ledger begins anew with each turn; a session's keeps every file and the
/// latest run of each check. Facts read again, as when previews are turned
/// on and transcripts are read from the start, count once: by their tool
/// call when they name one, else by their line. A fact that names its call
/// belongs to the turn that call began in, or else to the turn its date
/// falls in, with no room for the clocks: a turn before's edit read again
/// never lands in the turn under way.
struct SessionHandoffLedger: Equatable {
    struct FileEntry: Equatable {
        var key: UInt64
        var path: String?
        var added = 0
        var removed = 0
    }

    struct CheckEntry: Equatable {
        var tool: String
        var key: UInt64
        var kind: SessionHandoff.CheckKind
        var label: String?
        var outcome: SessionHandoff.Outcome = .running
        var exitCode: Int?
        var unknownOutcome = false
    }

    private struct PendingFile {
        var key: UInt64
        var path: String?
        var added: Int
        var removed: Int
        var diff: ClaudeFileDiff?
    }

    static let diffLimit = 30
    static let checkLimit = 40
    static let fileLimit = 400
    /// Clocks of hooks and transcripts differ a little; a fact that names
    /// no tool call is dated with this much room.
    static let slack: TimeInterval = 5
    /// Tool calls remembered as counted, as on Windows and Linux.
    static let seenLimit = 10_000

    /// When the turn began; facts dated before it belong to the turns before.
    var since: Date?
    private(set) var files: [FileEntry] = []
    private(set) var checks: [CheckEntry] = []
    private(set) var diffs: [ClaudeFileDiff] = []
    /// Files past the first 400: not listed, still counted with their lines.
    private var moreFiles: Set<UInt64> = []
    private var moreAdded = 0
    private var moreRemoved = 0
    /// Files of tools still running, written once they succeed.
    private var pendingFiles: [String: PendingFile] = [:]
    /// The tool calls this turn began, whatever their clock says later.
    private var begun: Set<String> = []
    /// Edits and checks already counted, by their call, so a transcript
    /// read again counts none of them twice.
    private var seen: Set<String> = []
    /// Diffs already kept, by their call; forgotten with previews, so the
    /// turn's diffs come back when they are turned on again.
    private var seenDiffs: Set<String> = []
    private var edits: Set<Int> = []

    init(since: Date? = nil) { self.since = since }

    static func == (a: SessionHandoffLedger, b: SessionHandoffLedger) -> Bool {
        a.since == b.since && a.files == b.files && a.checks == b.checks && a.diffs == b.diffs
            && a.moreFiles == b.moreFiles && a.moreAdded == b.moreAdded && a.moreRemoved == b.moreRemoved
            && a.pendingFiles.mapValues(\.key) == b.pendingFiles.mapValues(\.key)
    }

    var isEmpty: Bool { files.isEmpty && checks.isEmpty }
    /// Distinct files edited, listed or not.
    var changedCount: Int { files.count + moreFiles.count }
    var changedKeys: [UInt64] { files.map(\.key) + moreFiles.sorted() }
    var added: Int { files.reduce(moreAdded) { $0 + $1.added } }
    var removed: Int { files.reduce(moreRemoved) { $0 + $1.removed } }

    /// A new turn begins at `date`, its ledger empty. A transcript read
    /// again from its start begins each turn anew this way, and fills it
    /// once more.
    mutating func begin(at date: Date?) {
        self = SessionHandoffLedger(since: date)
    }

    /// A fact without a call: dated with room for the clocks.
    private func belongs(_ date: Date?) -> Bool {
        guard let since, let date else { return true }
        return date >= since.addingTimeInterval(-Self.slack)
    }

    /// A fact of the call `tool`: one this turn began, or one dated in it.
    private func belongs(_ date: Date?, tool: String) -> Bool {
        guard let since, let date, !begun.contains(tool) else { return true }
        return date >= since
    }

    /// First time only for `id`.
    private mutating func first(_ id: String) -> Bool {
        if seen.count >= Self.seenLimit { seen.removeAll() }
        return seen.insert(id).inserted
    }

    /// A file written, with the lines it added and took out; `tool` is the
    /// call that wrote it, when the agent names it.
    mutating func edited(path: String, added: Int, removed: Int, at date: Date? = nil, tool: String? = nil, previews: Bool) {
        if let tool {
            guard belongs(date, tool: tool), first("edit:" + tool) else { return }
        } else {
            guard belongs(date) else { return }
            var hasher = Hasher()
            hasher.combine(path)
            hasher.combine(added)
            hasher.combine(removed)
            hasher.combine(date)
            // The same line read twice is one edit.
            if date != nil, !edits.insert(hasher.finalize()).inserted { return }
        }
        edited(key: Self.key(path), path: previews ? path : nil, added: added, removed: removed)
    }

    mutating func edited(key: UInt64, path: String?, added: Int, removed: Int) {
        if let index = files.firstIndex(where: { $0.key == key }) {
            files[index].added += max(0, added)
            files[index].removed += max(0, removed)
            if let path { files[index].path = path }
        } else if files.count < Self.fileLimit {
            files.append(FileEntry(key: key, path: path, added: max(0, added), removed: max(0, removed)))
        } else {
            // Past the list's end a file still counts, with its lines.
            moreFiles.insert(key)
            moreAdded += max(0, added)
            moreRemoved += max(0, removed)
        }
    }

    /// Diffs of the turn's changes, with previews on; the latest ones stay.
    /// `tool` is the call that made them, when the agent names it.
    mutating func add(diffs new: [ClaudeFileDiff], at date: Date? = nil, tool: String? = nil) {
        guard !new.isEmpty else { return }
        if let tool {
            guard belongs(date, tool: tool), seenDiffs.insert(tool).inserted else { return }
        } else {
            guard belongs(date) else { return }
        }
        diffs += new
        if diffs.count > Self.diffLimit { diffs.removeFirst(diffs.count - Self.diffLimit) }
    }

    /// A tool began: a check runs, or a file is about to be written.
    mutating func started(tool id: String, _ mark: SessionHandoffMark?, at date: Date? = nil) {
        guard belongs(date, tool: id) else { return }
        begun.insert(id)
        guard let mark, first("check:" + id) else { return }
        if let file = mark.file {
            pendingFiles[id] = PendingFile(key: file, path: mark.path, added: mark.added, removed: mark.removed,
                                           diff: mark.diff)
        }
        guard let kind = mark.check else { return }
        // The latest run of a command stands, in its own place.
        checks.removeAll { $0.key == mark.key }
        checks.append(CheckEntry(tool: id, key: mark.key, kind: kind, label: mark.label,
                                 unknownOutcome: mark.unknownOutcome))
        if checks.count > Self.checkLimit { checks.removeFirst(checks.count - Self.checkLimit) }
    }

    /// A tool ended, failed or not; a Codex command tells its exit code.
    /// `unknown`: it ended without saying how, as a command declined, one
    /// the person turned down or one cut short.
    mutating func finished(tool id: String, failed: Bool, exitCode: Int? = nil, unknown: Bool = false) {
        if let file = pendingFiles.removeValue(forKey: id), !failed, !unknown, first("edit:" + id) {
            edited(key: file.key, path: file.path, added: file.added, removed: file.removed)
            if let diff = file.diff { add(diffs: [diff], tool: id) }
        }
        guard let index = checks.firstIndex(where: { $0.tool == id }) else { return }
        checks[index].exitCode = exitCode ?? checks[index].exitCode
        checks[index].outcome = unknown ? .unknown : failed ? .failed : checks[index].unknownOutcome ? .unknown : .passed
    }

    /// Previews went off: paths, labels and diffs go.
    mutating func purge() {
        for index in files.indices { files[index].path = nil }
        for index in checks.indices { checks[index].label = nil }
        pendingFiles = pendingFiles.mapValues { var file = $0; file.path = nil; file.diff = nil; return file }
        diffs = []
        seenDiffs = []
    }

    /// FNV-1a, 64 bits, of the text with its runs of whitespace made one
    /// space: the same on every system Openbar runs on.
    static func key(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

extension SessionHandoff {
    /// The handoff of a turn that ended, and of the whole session, or nil
    /// for each where nothing was changed, checked or left open. `tasks` and
    /// `lastText` come as the session shows them: without previews, counts
    /// only and no reply.
    static func build(turn: SessionHandoffLedger, session: SessionHandoffLedger?, tasks: ClaudeTaskProgress?,
                      lastText: String?, previews: Bool, cwd: String) -> (turn: SessionHandoff?, session: SessionHandoff?) {
        let open = openItems(tasks: tasks, checks: turn.checks, lastText: lastText, previews: previews)
        // The diffs stay with the turn's handoff, which pages through them.
        return (handoff(turn, open: open, previews: previews, cwd: cwd),
                session.flatMap { handoff($0, open: open, previews: previews, cwd: cwd, diffs: false) })
    }

    private static func handoff(_ ledger: SessionHandoffLedger, open: [Open], previews: Bool, cwd: String,
                                diffs: Bool = true) -> SessionHandoff? {
        guard !ledger.isEmpty || !open.isEmpty else { return nil }
        var handoff = SessionHandoff()
        handoff.changed = ledger.files.map { File(path: previews ? $0.path.map { relative($0, to: cwd) } : nil,
                                                  added: $0.added, removed: $0.removed) }
        handoff.changedCount = ledger.changedCount
        handoff.changedKeys = ledger.changedKeys
        handoff.added = ledger.added
        handoff.removed = ledger.removed
        // The turn ended: a check nobody told the end of went unknown.
        handoff.checks = ledger.checks.map {
            Check(kind: $0.kind, label: previews ? $0.label : nil, outcome: $0.outcome == .running ? .unknown : $0.outcome,
                  exitCode: $0.exitCode)
        }
        handoff.open = open
        handoff.replyRead = previews
        if previews, diffs {
            handoff.diffs = ledger.diffs.map { diff in
                var diff = diff
                diff.path = relative(diff.path, to: cwd)
                return diff
            }
        }
        return handoff
    }

    /// A failed tool's words that say the person turned it down, or that it
    /// was cut short: how a check it ran would have gone is not known.
    static func isRefusal(_ text: String) -> Bool {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !words.isEmpty else { return false }
        if words.hasPrefix("the user doesn't want to proceed") || words.hasPrefix("the user doesn’t want to proceed")
            || words.contains("tool use was rejected") || words.contains("interrupted by user") {
            return true
        }
        guard let permission = words.range(of: "permission to use") else { return false }
        return words[permission.upperBound...].contains("denied")
    }

    /// Unfinished tasks, then failed checks, then what the reply says is
    /// left, without the tasks it names again.
    static func openItems(tasks: ClaudeTaskProgress?, checks: [SessionHandoffLedger.CheckEntry], lastText: String?,
                          previews: Bool) -> [Open] {
        var open: [Open] = []
        var titles: Set<String> = []
        if let tasks, tasks.total > 0 {
            if previews, !tasks.items.isEmpty {
                for item in tasks.items where item.state != .done {
                    open.append(Open(source: .task, text: item.title))
                    titles.insert(item.title.lowercased())
                }
                for item in tasks.items { titles.insert(item.title.lowercased()) }
            } else {
                open += Array(repeating: Open(source: .task), count: max(0, tasks.total - tasks.done))
            }
        }
        for check in checks where check.outcome == .failed {
            open.append(Open(source: .check, text: previews ? check.label : nil))
        }
        if previews, let lastText {
            for item in SessionHandoffReplies.openItems(lastText) where !titles.contains(item.lowercased()) {
                open.append(Open(source: .reply, text: item))
            }
        }
        return open
    }

    /// A path inside the session's folder, from that folder. A Windows
    /// path, with a drive or backslashes, matches its folder in any case and
    /// with either slash; what is left stays as written.
    static func relative(_ path: String, to cwd: String) -> String {
        let windows = isWindowsPath(path) || isWindowsPath(cwd)
        let separators: Set<Character> = windows ? ["/", "\\"] : ["/"]
        var folder = Substring(cwd)
        while let last = folder.last, separators.contains(last) { folder = folder.dropLast() }
        guard !folder.isEmpty else { return path }
        var rest = Substring(path)
        for character in folder {
            guard let next = rest.first else { return path }
            let same = windows
                ? (separators.contains(character) && separators.contains(next))
                    || String(character).lowercased() == String(next).lowercased()
                : character == next
            guard same else { return path }
            rest = rest.dropFirst()
        }
        guard let next = rest.first, separators.contains(next), rest.count > 1 else { return path }
        return String(rest.dropFirst())
    }

    /// `C:` at its start, or a backslash anywhere.
    static func isWindowsPath(_ path: String) -> Bool {
        let scalars = Array(path.unicodeScalars.prefix(2))
        if scalars.count == 2, scalars[1] == ":", scalars[0].isASCII, CharacterSet.letters.contains(scalars[0]) { return true }
        return path.contains("\\")
    }

    /// Claude Code's structured patch for one file, as a diff to show.
    static func claudeDiff(_ outcome: [String: Any]) -> [ClaudeFileDiff] {
        guard let path = outcome["filePath"] as? String, !path.isEmpty else { return [] }
        if let hunks = outcome["structuredPatch"] as? [[String: Any]], !hunks.isEmpty {
            var text = ""
            for hunk in hunks {
                func number(_ key: String) -> Int { (hunk[key] as? NSNumber)?.intValue ?? 0 }
                text += "@@ -\(number("oldStart")),\(number("oldLines")) +\(number("newStart")),\(number("newLines")) @@\n"
                for line in hunk["lines"] as? [String] ?? [] { text += line + "\n" }
            }
            return ClaudeFileDiffs.limited(ClaudeFileDiffs.patch(path: path, text))
        }
        if outcome["type"] as? String == "create", let content = outcome["content"] as? String {
            return ClaudeFileDiffs.limited([ClaudeFileDiffs.write(path: path, content: content, exists: false, file: nil)])
        }
        return []
    }
}

// MARK: Commands

/// Which check a shell command runs, from its words alone: test, build,
/// lint, typecheck or format, or none. Shared with Windows and Linux
/// through Tests/Fixtures/handoff-commands.json.
enum SessionHandoffCommands {
    static let labelLimit = 80

    /// What tells runs of one command apart: its words, spaced alike.
    static func key(_ command: String) -> UInt64 {
        SessionHandoffLedger.key(command.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    }

    /// The command's first line, clipped.
    static func label(_ command: String) -> String? {
        let line = command.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !line.isEmpty else { return nil }
        return line.count > labelLimit ? String(line.prefix(labelLimit - 1)) + "…" : line
    }

    static func classify(_ command: String) -> SessionHandoff.CheckKind? {
        var masked = false
        return classify(command, masked: &masked)
    }

    /// Shells nested in shells are followed this deep.
    private static let depthLimit = 4

    static func classify(_ command: String, depth: Int = 0, masked: inout Bool) -> SessionHandoff.CheckKind? {
        let parts = split(command)
        for (i, part) in parts.enumerated() {
            guard let kind = kind(of: part.text, depth: depth, masked: &masked) else { continue }
            // A fallback may never run. After a check only && preserves a failure
            // all the way to the exit status reported by the shell.
            if part.before == "||" || parts.dropFirst(i + 1).contains(where: { $0.before != "&&" }) {
                masked = true
            }
            return kind
        }
        return nil
    }

    /// The command's parts between `&&`, `||`, `;`, `|` and line ends.
    /// Quoted words never split, so `git commit -m "a && b"` is one part.
    static func segments(_ command: String) -> [String] {
        split(command).map { $0.text }
    }

    private static func split(_ command: String) -> [(text: String, before: String)] {
        var parts: [(String, String)] = []
        var before = ""
        var current = String.UnicodeScalarView()
        var quote: Unicode.Scalar?
        let scalars = Array(command.unicodeScalars)
        var index = 0
        func close(_ separator: String = "") {
            let part = String(current).trimmingCharacters(in: .whitespaces)
            if !part.isEmpty {
                parts.append((part, before))
                before = separator
            }
            current = String.UnicodeScalarView()
        }
        while index < scalars.count {
            let scalar = scalars[index]
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            if let open = quote {
                current.append(scalar)
                if open == "\"", scalar == "\\", let next {
                    current.append(next)
                    index += 2
                    continue
                }
                if scalar == open { quote = nil }
                index += 1
                continue
            }
            switch scalar {
            case "'", "\"":
                quote = scalar
                current.append(scalar)
            case "&" where next == "&", "|" where next == "|":
                close(scalar == "&" ? "&&" : "||")
                index += 1
            case ";", "|", "\n", "\r":
                close(String(scalar))
            default:
                current.append(scalar)
            }
            index += 1
        }
        close()
        return parts
    }

    /// A part's words as a shell reads them: split at spaces outside
    /// quotes, the quotes taken off. A backslash outside quotes stays, as in
    /// `C:\tools\npm.cmd`; inside double quotes it escapes `"` and `\`.
    static func tokens(_ segment: String) -> [String] {
        var tokens: [String] = []
        var current = String.UnicodeScalarView()
        var started = false
        var quote: Unicode.Scalar?
        let scalars = Array(segment.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if let open = quote {
                if scalar == open {
                    quote = nil
                } else if open == "\"", scalar == "\\", index + 1 < scalars.count,
                          scalars[index + 1] == "\"" || scalars[index + 1] == "\\" {
                    current.append(scalars[index + 1])
                    index += 1
                } else {
                    current.append(scalar)
                }
            } else if scalar == "'" || scalar == "\"" {
                quote = scalar
                started = true
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if started { tokens.append(String(current)) }
                current = String.UnicodeScalarView()
                started = false
            } else {
                current.append(scalar)
                started = true
            }
            index += 1
        }
        if started { tokens.append(String(current)) }
        return tokens
    }

    private static let redirections: Set<String> = [">", ">>", "<", "<<", "2>", "2>>", "&>", "1>", "&>>"]
    private static let wrappers: Set<String> = ["sudo", "time", "nice", "env", "timeout", "npx", "bunx", "pnpx", "xvfb-run"]
    /// Two words that only run the next: `bundle exec`, `uv run`.
    private static let pairs: [String: Set<String>] = [
        "bundle": ["exec"], "pnpm": ["exec"], "yarn": ["exec"], "bun": ["x"],
        "uv": ["run"], "poetry": ["run"], "pipenv": ["run"], "pdm": ["run"],
    ]
    /// Shells handed a command with `-c`: the command is what runs.
    static let shells: Set<String> = ["bash", "sh", "zsh", "dash", "fish"]
    /// Flags a wrapper takes a value with.
    private static let wrapperValues: [String: Set<String>] = [
        "sudo": ["-u", "-g", "--user", "--group"],
        "env": ["-u", "--unset", "-C", "--chdir"],
        "timeout": ["-s", "--signal", "-k", "--kill-after"],
        "nice": ["-n", "--adjustment"],
    ]
    /// Global flags of npm, yarn, pnpm and bun that take a value.
    private static let packageValues: Set<String> = ["--filter", "-F", "--prefix", "-C", "--cwd", "--dir", "-w", "--workspace"]

    static func words(_ segment: String) -> [String] {
        var words: [String] = []
        var skipNext = false
        for word in tokens(segment) {
            if skipNext { skipNext = false; continue }
            if redirections.contains(word) { skipNext = true; continue }
            if word.hasPrefix(">") || word.hasPrefix("<") || word.hasPrefix("&>") { continue }
            if let first = word.first, first.isNumber, word.dropFirst().hasPrefix(">") { continue }
            words.append(word)
        }
        return words
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        let name = word[..<equals]
        return name.allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber } && !(name.first?.isNumber ?? true)
    }

    /// `python`, `python3`, `python3.11` and the like, and `py`.
    private static func isPython(_ tool: String) -> Bool {
        tool == "py" || (tool.hasPrefix("python") && tool.dropFirst("python".count).allSatisfy { $0.isNumber || $0 == "." })
    }

    /// A shell's flag that hands it a command: `-c`, `-lc`, `-ic` and the like.
    private static func isCommandFlag(_ word: String) -> Bool {
        word.count > 1 && word.hasPrefix("-") && !word.hasPrefix("--")
            && word.dropFirst().allSatisfy { $0.isLetter } && word.contains("c")
    }

    /// The command a shell is handed, as in `bash -lc '…'`, or nil.
    private static func shellCommand(_ words: [String]) -> String? {
        guard let first = words.first, shells.contains(base(first)) else { return nil }
        var index = 1
        while index < words.count, words[index].hasPrefix("-") {
            if isCommandFlag(words[index]) { return index + 1 < words.count ? words[index + 1] : nil }
            index += 1
        }
        return nil
    }

    /// The command a shell is handed when that is all the command does, as
    /// Codex runs its commands (`/bin/zsh -lc '…'`); else the command itself.
    /// Labels and keys are made of it.
    static func inner(_ command: String) -> String {
        var current = command.trimmingCharacters(in: .whitespacesAndNewlines)
        for _ in 0..<depthLimit {
            let parts = segments(current)
            guard parts.count == 1, let inner = shellCommand(words(parts[0])) else { break }
            current = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return current
    }

    // Only exec and compose run/exec have a named container or service before
    // the command. A detached invocation reports startup, not a check result.
    private static func dockerCommand(_ words: [String]) -> [String]? {
        var rest = words.dropFirst()
        let compose = rest.first == "compose"
        if compose {
            rest = rest.dropFirst()
            let values: Set<String> = ["-f", "--file", "-p", "--project-name", "--profile", "--project-directory", "--env-file"]
            while let arg = rest.first, arg.hasPrefix("-") {
                if arg == "--dry-run" || arg == "--help" { return nil }
                rest = rest.dropFirst(values.contains(arg) ? 2 : 1)
            }
        }
        guard rest.first == "exec" || (compose && rest.first == "run") else { return nil }
        rest = rest.dropFirst()
        let values: Set<String> = ["-e", "--env", "--env-file", "-u", "--user", "-w", "--workdir", "--index",
                                   "--name", "-v", "--volume", "-p", "--publish", "-l", "--label", "--pull"]
        while let arg = rest.first, arg.hasPrefix("-") {
            if ["-d", "--detach", "--detach=true", "--help", "--dry-run", "--entrypoint"].contains(arg)
                || arg.hasPrefix("--entrypoint=") { return nil }
            rest = rest.dropFirst(values.contains(arg) ? 2 : 1)
        }
        return rest.count >= 2 ? Array(rest.dropFirst()) : nil
    }

    static func kind(of segment: String) -> SessionHandoff.CheckKind? {
        var masked = false
        return kind(of: segment, depth: 0, masked: &masked)
    }

    private static func kind(of segment: String, depth: Int, masked: inout Bool) -> SessionHandoff.CheckKind? {
        var words = words(segment)
        while let first = words.first, isAssignment(first) { words.removeFirst() }
        // Wrappers that only run the command after them.
        var unwrapped = true
        while unwrapped, let first = words.first {
            unwrapped = false
            let tool = base(first)
            if tool == "docker" {
                guard let command = dockerCommand(words) else { return nil }
                words = command
                unwrapped = true
            } else if wrappers.contains(tool) {
                words.removeFirst()
                let values = wrapperValues[tool] ?? []
                while let next = words.first, next.hasPrefix("-") || (tool == "env" && isAssignment(next)) {
                    words.removeFirst()
                    if values.contains(next), !words.isEmpty { words.removeFirst() }
                }
                // `timeout 600 cargo test`: the time comes first.
                if tool == "timeout", let next = words.first, next.first?.isNumber == true { words.removeFirst() }
                while let next = words.first, isAssignment(next) { words.removeFirst() }
                unwrapped = true
            } else if let seconds = pairs[tool], words.count > 1, seconds.contains(words[1]) {
                words.removeFirst(2)
                unwrapped = true
            } else if isPython(tool) {
                // Its own flags, `-X dev` and `-W error` with their values, until `-m <module>`.
                var index = 1
                while index < words.count, words[index].hasPrefix("-") {
                    let flag = words[index]
                    if flag == "-m" {
                        if index + 1 < words.count {
                            words = Array(words[(index + 1)...])
                            unwrapped = true
                        }
                        break
                    }
                    index += flag == "-X" || flag == "-W" ? 2 : 1
                }
            }
        }
        // A shell handed a command runs that command.
        if let command = shellCommand(words) {
            return depth < depthLimit ? classify(command, depth: depth + 1, masked: &masked) : nil
        }
        guard let first = words.first else { return nil }
        let tool = base(first)
        let args = Array(words.dropFirst())
        let plain = args.filter { !$0.hasPrefix("-") && !$0.hasPrefix("+") }
        let sub = plain.first
        // Discovery, compilation without execution and explicit watch modes
        // do not report a completed test run. Bare vitest can run once in CI.
        if args.contains("--help") { return nil }
        if tool == "cargo", args.contains("--no-run") { return nil }
        if ["pytest", "py.test"].contains(tool), args.contains("--collect-only") || args.contains("--collectonly") || args.contains("--co") { return nil }
        if ["jest", "vitest", "npm", "yarn", "pnpm", "bun"].contains(tool) {
            // Jest and Vitest accept both --watch=true and --watch false.
            for (i, arg) in args.enumerated() {
                switch arg {
                case "--listTests=true", "--watch=true", "--watchAll=true": return nil
                case "--listTests", "--watch", "--watchAll":
                    if i + 1 == args.count || args[i + 1] != "false" { return nil }
                default: continue
                }
            }
            if tool == "vitest", sub == "watch" { return nil }
        }
        switch tool {
        case "npm", "yarn", "pnpm", "bun":
            return packageScript(tool, args)
        case "tsc", "vue-tsc", "mypy", "pyright": return .typecheck
        case "vitest", "jest", "mocha", "ava", "karma", "pytest", "py.test", "tox", "nox", "unittest",
             "rspec", "phpunit", "pest", "ctest", "test.sh":
            return .test
        case "playwright": return args.contains("test") ? .test : nil
        case "cypress": return args.contains("run") ? .test : nil
        case "eslint", "oxlint", "stylelint", "swiftlint", "flake8", "pylint", "rubocop", "golangci-lint": return .lint
        case "ruff":
            if sub == "format" { return args.contains("--check") ? .format : nil }
            return sub == nil || sub == "check" ? .lint : nil
        case "biome": return sub == "lint" || sub == "check" ? .lint : nil
        case "prettier":
            return args.contains { ["--check", "-c", "-l", "--list-different"].contains($0) } ? .format : nil
        case "black": return args.contains("--check") ? .format : nil
        case "gofmt": return args.contains("-l") ? .format : nil
        case "swift":
            return sub == "test" ? .test : sub == "build" ? .build : nil
        case "xcodebuild":
            return args.contains("test") || args.contains("test-without-building") ? .test : .build
        case "cargo":
            switch sub {
            case "test", "t", "nextest": return .test
            case "build", "b": return .build
            case "check", "c": return .typecheck
            case "clippy": return .lint
            case "fmt": return args.contains("--check") ? .format : nil
            default: return nil
            }
        case "go":
            return sub == "test" ? .test : sub == "build" ? .build : sub == "vet" ? .lint : nil
        case "make", "just", "task":
            switch makeTarget(args) {
            case nil, "build", "all": return .build
            case "test", "tests", "check": return .test
            case "lint": return .lint
            case "typecheck": return .typecheck
            default: return nil
            }
        case "gradle", "gradlew":
            // The first task that runs a check decides: `clean build` builds.
            return plain.lazy.compactMap { word -> SessionHandoff.CheckKind? in
                let task = String(word.split(separator: ":").last ?? "")
                if task == "test" || task == "check" { return .test }
                if task == "build" || task.hasPrefix("assemble") { return .build }
                return task == "lint" ? .lint : nil
            }.first
        case "mvn", "mvnw":
            return plain.lazy.compactMap { goal -> SessionHandoff.CheckKind? in
                switch goal {
                case "test", "verify": return .test
                case "package", "compile", "install": return .build
                default: return nil
                }
            }.first
        case "dotnet":
            return sub == "test" ? .test : sub == "build" ? .build : nil
        case "rake", "rails", "mix":
            return sub == "test" ? .test : nil
        case "deno":
            return sub == "test" ? .test : sub == "lint" ? .lint : sub == "check" ? .typecheck : nil
        case "cmake": return args.contains("--build") ? .build : nil
        case "bazel", "bazelisk":
            return sub == "test" ? .test : sub == "build" ? .build : nil
        case "build.sh", "build.ps1", "build":
            return args.contains { $0.lowercased().contains("test") } ? .test : .build
        default: return nil
        }
    }

    /// The script npm, yarn, pnpm or bun runs, past their global flags
    /// (`--filter web`, `--prefix app`, `-r`) and `yarn workspace <name>`.
    private static func packageScript(_ tool: String, _ args: [String]) -> SessionHandoff.CheckKind? {
        var plain: [String] = []
        var index = 0
        while index < args.count {
            let word = args[index]
            if packageValues.contains(word) {
                index += 2
                continue
            }
            if !word.hasPrefix("-") { plain.append(word) }
            index += 1
        }
        var rest = plain[...]
        if tool == "yarn", rest.first == "workspace" { rest = rest.dropFirst(2) }
        let runs = rest.first == "run" || rest.first == "run-script"
        if runs { rest = rest.dropFirst() }
        guard var script = rest.first else { return nil }
        if tool == "npm", script == "t" || script == "tst" { script = "test" }
        // `npm ci` installs; `yarn ci` and `npm run ci` run a script.
        if script == "ci", !runs, tool != "yarn" { return nil }
        return scriptKind(script)
    }

    /// The first target make, just or task is given, past their flags:
    /// `-C dir`, `-f file`, `-j 8` and the like.
    private static func makeTarget(_ args: [String]) -> String? {
        let valued: Set<String> = ["-C", "-f", "-o", "-W", "-I", "--directory", "--file", "--makefile", "--justfile",
                                   "--working-directory", "--include-dir"]
        var index = 0
        while index < args.count {
            let word = args[index]
            if valued.contains(word) {
                index += 2
                continue
            }
            // `-j` and `-l` take a number when one follows: `make -j test` builds `test`.
            if ["-j", "-l", "--jobs", "--load-average"].contains(word) {
                index += 1
                if index < args.count, Double(args[index]) != nil { index += 1 }
                continue
            }
            if !word.hasPrefix("-"), !isAssignment(word) { return word }
            index += 1
        }
        return nil
    }

    /// An npm script by its name, the part before its first colon deciding.
    static func scriptKind(_ script: String) -> SessionHandoff.CheckKind? {
        let name = script.lowercased()
        let head = name.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? name
        switch head {
        case "test", "tests", "e2e", "spec", "check", "verify", "ci": return .test
        case "typecheck", "type-check", "types", "check-types", "tsc": return .typecheck
        case "lint", "eslint": return .lint
        case "build", "compile": return .build
        case "format", "fmt", "prettier": return name.contains("check") ? .format : nil
        default: return nil
        }
    }

    /// The program's own name, lowercased, without its folder or a
    /// Windows `.exe`, `.cmd` or `.bat` (`C:\tools\npm.cmd` is npm).
    static func base(_ word: String) -> String {
        let trimmed = word.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        let name = (trimmed.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? trimmed).lowercased()
        for end in [".exe", ".cmd", ".bat"] where name.hasSuffix(end) && name.count > end.count {
            return String(name.dropLast(end.count))
        }
        return name
    }
}

// MARK: Replies

/// What a reply says is still to do: the items under a heading like "Next
/// steps", unchecked task items anywhere, and sentences that say something
/// still needs doing. In fifteen languages; shared with Windows and Linux
/// through Tests/Fixtures/handoff-replies.json.
enum SessionHandoffReplies {
    static let itemLimit = 20
    static let sentenceLimit = 200
    static let headingLimit = 60

    static let phrases: [String] = [
        // en
        "next steps", "next step", "still to do", "to do", "todo", "remaining", "remaining work", "remaining tasks",
        "follow-ups", "follow ups", "follow-up", "followups", "what's left", "what is left", "open items", "outstanding",
        "left to do", "not done yet", "pending",
        // pt-BR
        "próximos passos", "ainda falta", "pendências", "pendente", "a fazer", "o que falta", "tarefas restantes",
        // es
        "próximos pasos", "siguientes pasos", "pendiente", "pendientes", "por hacer", "queda por hacer", "lo que falta",
        "tareas pendientes",
        // fr
        "prochaines étapes", "étapes suivantes", "reste à faire", "à faire", "ce qui reste", "points restants", "en attente",
        // de
        "nächste schritte", "noch zu tun", "offen", "offene punkte", "ausstehend", "was noch fehlt", "verbleibend",
        // it
        "prossimi passi", "passi successivi", "da fare", "ancora da fare", "cosa manca", "in sospeso",
        // ru
        "следующие шаги", "дальнейшие шаги", "осталось сделать", "что осталось", "нужно сделать",
        // uk
        "наступні кроки", "подальші кроки", "залишилось зробити", "що залишилось", "потрібно зробити",
        // sk
        "ďalšie kroky", "zostáva urobiť", "čo zostáva", "treba urobiť",
        // tr
        "sonraki adımlar", "yapılacaklar", "kalan işler", "eksikler",
        // pl
        "następne kroki", "kolejne kroki", "do zrobienia", "zostało do zrobienia", "pozostało", "co zostało",
    ]

    /// Phrases matched without a word's end after them.
    static let cjkPhrases: [String] = [
        "次のステップ", "次の手順", "残タスク", "残作業", "未対応", "今後の作業", "やること",
        "다음 단계", "남은 작업", "할 일", "후속 작업",
        "下一步", "后续步骤", "待办", "待办事项", "剩余工作", "未完成",
        "後續步驟", "待辦", "待辦事項", "剩餘工作",
    ]

    static let cues: [NSRegularExpression] = [
        #"still needs? to"#, #"still ha(ve|s) to"#, #"not yet (deployed|tested|verified|run|pushed|merged|released|checked)"#,
        #"remains? to be (done|deployed|tested)"#, #"(is|are) still (pending|missing|required|open)"#,
        #"muss noch"#, #"müssen noch"#, #"noch nicht (deployt|getestet|geprüft|veröffentlicht)"#,
        #"il reste à"#, #"il faut encore"#, #"pas encore (déployé|testé|vérifié)"#,
        #"todavía hay que"#, #"aún falta"#, #"falta (desplegar|probar)"#,
        #"ainda falta"#, #"ainda precisa"#,
        #"bisogna ancora"#, #"resta da"#, #"non ancora (testato|distribuito|verificato)"#,
        #"ещё нужно"#, #"еще нужно"#, #"ещё не"#, #"еще не"#, #"ще потрібно"#, #"ще не"#,
        #"ešte treba"#, #"ešte nie je"#, #"hâlâ gerek"#, #"henüz (test|dağıtıl)"#,
        #"まだ.*必要"#, #"未(テスト|デプロイ)"#, #"아직.*필요"#, #"还需要"#, #"還需要"#, #"尚未"#,
        #"trzeba jeszcze"#, #"jeszcze nie (wdrożon|przetestowan|sprawdzon)"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static let listItem = try! NSRegularExpression(pattern: #"^([ \t]*)(?:[-*+•]|\d+[.)])[ \t]+(.*)$"#)
    /// A task box needs a space or the line's end after it: `[ ]no` is no box.
    private static let checkbox = try! NSRegularExpression(pattern: #"^\[([ xX])\](?:[ \t]+(.*))?$"#)
    private static let boxStart = try! NSRegularExpression(pattern: #"^\[[ xX]\]"#)
    /// `***`, `- - -`, `___`: a line across, not an item.
    private static let thematicBreak = try! NSRegularExpression(pattern: #"^[ ]{0,3}(?:(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|(?:_[ \t]*){3,})$"#)
    private static let hashHeading = try! NSRegularExpression(pattern: #"^[ \t]{0,3}#{1,6}[ \t]+(.+?)[ \t#]*$"#)
    private static let boldHeading = try! NSRegularExpression(pattern: #"^[ \t]*(\*\*|__)(.+?)\1[ \t]*[:：]?[ \t]*$"#)

    private static func groups(_ regex: NSRegularExpression, _ text: String) -> [String]? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        return (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }

    /// The heading a line is, normalized, or nil.
    static func heading(_ line: String) -> String? {
        if let found = groups(hashHeading, line) { return normalized(found[0]) }
        if let found = groups(boldHeading, line) { return normalized(found[1]) }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix(":") || trimmed.hasSuffix("："), trimmed.count <= headingLimit, groups(listItem, line) == nil, !trimmed.isEmpty {
            return normalized(trimmed)
        }
        return nil
    }

    static func normalized(_ text: String) -> String {
        var words = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
        words = words.trimmingCharacters(in: CharacterSet(charactersIn: "*_` \t"))
        while let last = words.unicodeScalars.last,
              CharacterSet.punctuationCharacters.union(.whitespaces).union(CharacterSet(charactersIn: "*_")).contains(last),
              !"'’)".unicodeScalars.contains(last) {
            words.unicodeScalars.removeLast()
        }
        return words.lowercased()
    }

    static func opensTodo(_ heading: String) -> Bool {
        if cjkPhrases.contains(where: { heading.hasPrefix($0) }) { return true }
        return phrases.contains { phrase in
            guard heading.hasPrefix(phrase) else { return false }
            guard let next = heading.dropFirst(phrase.count).unicodeScalars.first else { return true }
            return CharacterSet.whitespaces.union(.punctuationCharacters).contains(next)
        }
    }

    /// The last replies read, since every snapshot asks again.
    private static let cache: NSCache<NSString, NSArray> = {
        let cache = NSCache<NSString, NSArray>()
        cache.countLimit = 64
        return cache
    }()

    static func openItems(_ reply: String) -> [String] {
        if let known = cache.object(forKey: reply as NSString) as? [String] { return known }
        let items = read(reply)
        cache.setObject(items as NSArray, forKey: reply as NSString)
        return items
    }

    private static func read(_ reply: String) -> [String] {
        var items: [String] = []
        var seen: Set<String> = []
        func add(_ raw: String) {
            let text = raw.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
                .trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, items.count < itemLimit, seen.insert(text.lowercased()).inserted else { return }
            items.append(text)
        }
        // Code shows what to type, never what is left.
        var lines: [String] = []
        var fence: String?
        for line in reply.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if trimmed.hasPrefix(open) { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(3))
                continue
            }
            lines.append(line)
        }
        var inTodo = false
        var itemIndent: Int?
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            // A line across says nothing and leaves the section open, as in
            // the Windows parser (handoff.rs `is_break`).
            if groups(thematicBreak, line) != nil { continue }
            let item = groups(listItem, line)
            if item == nil, let heading = heading(line) {
                inTodo = opensTodo(heading)
                itemIndent = nil
                continue
            }
            if let item {
                let indent = item[0].replacingOccurrences(of: "\t", with: "    ").count
                var body = item[1]
                var checked: Bool?
                if let box = groups(checkbox, body) {
                    checked = box[0] != " "
                    body = box[1]
                    // An empty box is no item.
                    if body.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                } else if groups(boxStart, body) != nil {
                    // `[ ]words`, with no space after the box, is no item either.
                    continue
                }
                if inTodo {
                    if itemIndent == nil { itemIndent = indent }
                    if indent <= itemIndent!, checked != true { add(body) }
                } else if checked == false {
                    add(body)
                }
                continue
            }
            // Words carried on under an item stay with it.
            if inTodo, line.first == " " || line.first == "\t" { continue }
            inTodo = false
            itemIndent = nil
            for sentence in sentences(trimmed) where cues.contains(where: { regex in
                regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)) != nil
            }) {
                add(sentence.count > sentenceLimit ? String(sentence.prefix(sentenceLimit - 1)) + "…" : sentence)
            }
        }
        return items
    }

    /// A line's sentences, each with its stop.
    static func sentences(_ line: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        let characters = Array(line)
        for (index, character) in characters.enumerated() {
            current.append(character)
            let ends = ".!?".contains(character) ? index + 1 == characters.count || characters[index + 1].isWhitespace
                : "。！？".contains(character)
            if ends {
                let sentence = current.trimmingCharacters(in: .whitespaces)
                if !sentence.isEmpty { sentences.append(sentence) }
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { sentences.append(rest) }
        return sentences
    }
}

extension SessionHandoff {
    /// The words of an open item split at backticks: plain, code, plain, ...;
    /// nil when there is no pair of them, so the words stay as written.
    static func codeSpans(_ words: String) -> [(text: String, code: Bool)]? {
        let parts = words.components(separatedBy: "`")
        guard parts.count > 1, parts.count % 2 == 1 else { return nil }
        return parts.enumerated().filter { !$0.element.isEmpty }.map { ($0.element, !$0.offset.isMultiple(of: 2)) }
    }

    /// The kind of the failed check an open item stands for: by its command
    /// with previews, else by its place among the open checks.
    func failedKind(of item: Open, at index: Int) -> CheckKind? {
        guard item.source == .check else { return nil }
        let failed = checks.filter { $0.outcome == .failed }
        return item.text.flatMap { words in failed.last { $0.label == words }?.kind }
            ?? failed.dropFirst(open.prefix(index).filter { $0.source == .check }.count).first?.kind
    }
}
