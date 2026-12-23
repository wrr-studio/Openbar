// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Recent (#332): sessions that ended in the last days, read from the
/// agents' own files, and what brings one back.
///
/// Claude Code keeps a transcript per session in
/// `<config folder>/projects/<folder>/<session id>.jsonl`; Codex a rollout in
/// `$CODEX_HOME/sessions/YYYY/MM/DD/rollout-…-<thread id>.jsonl` and thread
/// names in `$CODEX_HOME/session_index.jsonl`. Grok CLI keeps a folder per
/// session in `~/.grok/sessions/<folder>/<session id>/`, whose `summary.json`
/// says it all (#602). Only the start and the end of
/// each file are read (transcripts reach hundreds of megabytes), and nothing
/// in those folders is ever written: the island only opens them to read.
///
/// Privacy is the island's own: without previews no prompt text, and no
/// title an agent made from one (Claude Code's `ai-title`, Codex's thread
/// names), is even taken from the file. A name the person gave a session
/// (`claude -n`, `/rename`: `custom-title`) shows either way.
/// The same rules as `windows/src-tauri/src/sessions/recent.rs`, checked on
/// the same cases (`recent_cases/`).
enum RecentSessions {
    static let headBytes = 64 * 1024
    static let tailBytes = 256 * 1024
    static let titleLimit = 120
    static let maxDays = 90
    static let defaultDays = 14
    /// What a Codex thread the island ran through Codex's app server says it came from.
    static let islandOriginator = "openbar"
    /// The days Settings offers.
    static let dayChoices = [1, 3, 7, 14, 30, 60, 90]
    /// How many hidden sessions are remembered; the oldest go first.
    static let hiddenLimit = 500

    enum Agent: String, Equatable {
        case claude, codex, grok

        var provider: ClaudeSessionProvider {
            switch self {
            case .claude: return .claude
            case .codex: return .codex
            case .grok: return .grok
            }
        }
    }

    /// How a session ended, as its own file tells it.
    enum Ending: String, Equatable { case finished, stopped, limit, unknown }

    /// Whether the folder it worked in is still there.
    enum Folder: String, Equatable { case ok, worktreeGone, missing }

    /// What one session's file says.
    struct Facts: Equatable {
        var id = ""
        /// Where it worked last: a resumed session moves to the folder it was resumed in.
        var cwd: String?
        var branch: String?
        var started: Date?
        var ended: Date?
        /// A name the person gave it.
        var userTitle: String?
        /// A title the agent made from the conversation (previews only).
        var agentTitle: String?
        /// The first thing the person said (previews only).
        var firstPrompt: String?
        var prompted = false
        var interactive = false
        /// A subagent's or a side conversation's file.
        var side = false
        var ending = Ending.unknown
        var resetsAt: Date?
        var originator: String?
    }

    /// A row of Recent.
    struct Row: Equatable, Identifiable {
        var key: String
        var id: String
        var agent: Agent
        /// The Claude Code config folder, `CODEX_HOME` or `GROK_HOME`.
        var home: String
        var accountLabel: String?
        var cwd: String
        var project: String
        var branch: String?
        var title: String?
        var startedAt: Date
        var endedAt: Date
        var ending: Ending
        var resetsAt: Date?
        var folder: Folder
        var canBackground: Bool
        var canFork: Bool
        var provider: ClaudeSessionProvider { agent.provider }
    }

    // MARK: Reading a file

    /// The file's first `headBytes` and, when it is longer, its last
    /// `tailBytes` (never overlapping the head), each cut to whole lines.
    static func headAndTail(_ url: URL) -> (head: Data, tail: Data)? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let length = try? handle.seekToEnd() else { return nil }
        try? handle.seek(toOffset: 0)
        var head = (try? handle.read(upToCount: headBytes)) ?? Data()
        if length <= UInt64(headBytes) { return (head, Data()) }
        // A line the head cut is read again whole by neither: it is dropped.
        if let end = head.lastIndex(of: 0x0A) { head = head.prefix(through: end) }
        let start = max(length > UInt64(tailBytes) ? length - UInt64(tailBytes) : 0, UInt64(headBytes))
        try? handle.seek(toOffset: start)
        var tail = (try? handle.readToEnd()) ?? Data()
        // The tail starts mid-line unless it starts where the head ended.
        if let first = tail.firstIndex(of: 0x0A) { tail = tail.suffix(from: tail.index(after: first)) } else { tail = Data() }
        return (Data(head), Data(tail))
    }

    /// The JSON objects of whole lines, in order; anything else is skipped.
    static func records(_ data: Data) -> [[String: Any]] {
        data.split(separator: 0x0A, omittingEmptySubsequences: true).compactMap { line in
            var line = Data(line)
            if line.last == 0x0D { line.removeLast() }
            return (try? JSONSerialization.jsonObject(with: line)) as? [String: Any]
        }
    }

    private static func text(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// A prompt as a one-line title.
    static func oneLine(_ text: String) -> String {
        let joined = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard joined.count > titleLimit else { return joined }
        return String(joined.prefix(titleLimit - 1)) + "…"
    }

    /// Words the person typed, not what a tool or Claude Code itself put in
    /// the person's turn: tags, caveats, or the mark of a stopped turn.
    private static func typed(_ text: String) -> Bool {
        let t = text.drop(while: \.isWhitespace)
        return !t.isEmpty && !t.hasPrefix("<") && !t.hasPrefix("Caveat:") && !isInterruption(String(t))
    }

    private static func isInterruption(_ text: String) -> Bool {
        text.drop(while: \.isWhitespace).hasPrefix("[Request interrupted by user")
    }

    private static func date(_ value: Any?) -> Date? {
        if let text = value as? String { return AgentTimestamp.parse(text) }
        if let number = (value as? NSNumber)?.doubleValue, number.isFinite, number > 0 {
            return Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1000 : number)
        }
        return nil
    }

    private static func span(_ facts: inout Facts, _ at: Date?) {
        guard let at else { return }
        facts.started = min(facts.started ?? at, at)
        facts.ended = max(facts.ended ?? at, at)
    }

    // MARK: Claude Code

    /// What a Claude Code transcript's start and end say. `previews` decides
    /// whether prompt text and the agent's own title are taken at all.
    static func claudeFacts(id: String, head: Data, tail: Data, previews: Bool) -> Facts {
        var facts = Facts(id: id)
        var entryPoints = 0, scripted = 0
        var firstTurnSeen = false
        for record in records(head) + records(tail) {
            let at = date(record["timestamp"])
            span(&facts, at)
            if let cwd = text(record["cwd"]) { facts.cwd = cwd }
            if let branch = text(record["gitBranch"]), branch != "HEAD" { facts.branch = branch }
            if let point = text(record["entrypoint"]) {
                entryPoints += 1
                if point.hasPrefix("sdk") { scripted += 1 }
            }
            switch text(record["type"]) ?? "" {
            case "custom-title":
                if let name = text(record["customTitle"]) { facts.userTitle = oneLine(name) }
            case "ai-title":
                if previews, let title = text(record["aiTitle"]) { facts.agentTitle = oneLine(title) }
            case "user":
                if record["isMeta"] as? Bool == true { continue }
                if !firstTurnSeen {
                    firstTurnSeen = true
                    facts.side = record["isSidechain"] as? Bool == true
                }
                claudeUser(record, previews: previews, facts: &facts)
            case "assistant":
                if !firstTurnSeen {
                    firstTurnSeen = true
                    facts.side = record["isSidechain"] as? Bool == true
                }
                if let stop = ClaudeTranscriptReader.limitStop(record, at: at ?? Date(timeIntervalSince1970: 0)) {
                    facts.ending = .limit
                    facts.resetsAt = stop.resetsAt
                } else if record["isApiErrorMessage"] as? Bool == true {
                    facts.ending = .unknown
                } else {
                    switch (record["message"] as? [String: Any])?["stop_reason"] as? String {
                    case "end_turn", "stop_sequence", "max_tokens": facts.ending = .finished
                    default: facts.ending = .unknown
                    }
                }
            default:
                break
            }
        }
        // Files from before entry points were written count as typed in.
        facts.interactive = entryPoints == 0 || scripted < entryPoints
        return facts
    }

    private static func claudeUser(_ record: [String: Any], previews: Bool, facts: inout Facts) {
        let content = (record["message"] as? [String: Any])?["content"]
        var said: [String] = []
        var results = false
        if let text = content as? String {
            said.append(text)
        } else if let items = content as? [[String: Any]] {
            for item in items {
                switch item["type"] as? String {
                case "text": if let text = item["text"] as? String { said.append(text) }
                case "tool_result": results = true
                default: break
                }
            }
        }
        if said.contains(where: isInterruption) {
            facts.ending = .stopped
            return
        }
        // A tool's answer: the turn goes on.
        if results {
            facts.ending = .unknown
            return
        }
        guard let prompt = said.first(where: typed) else { return }
        facts.prompted = true
        facts.ending = .unknown
        facts.resetsAt = nil
        if previews, facts.firstPrompt == nil { facts.firstPrompt = oneLine(prompt) }
    }

    // MARK: Codex

    /// What a Codex rollout's start and end say.
    static func codexFacts(head: Data, tail: Data, previews: Bool) -> Facts {
        var facts = Facts()
        var metaSeen = false
        for record in records(head) + records(tail) {
            span(&facts, date(record["timestamp"]))
            let payload = record["payload"] as? [String: Any]
            switch text(record["type"]) ?? "" {
            case "session_meta" where !metaSeen:
                metaSeen = true
                guard let meta = payload else { continue }
                facts.id = text(meta["id"]) ?? ""
                facts.cwd = text(meta["cwd"])
                facts.branch = text((meta["git"] as? [String: Any])?["branch"])
                facts.originator = text(meta["originator"])
                if let start = date(meta["timestamp"]) { facts.started = start }
                // `codex exec` and subagents' threads are no one's conversation to pick up.
                let scripted: Bool
                switch meta["source"] {
                case let source as String: scripted = source == "exec" || source == "mcp"
                case is [String: Any]: scripted = true
                default: scripted = false
                }
                facts.interactive = !(scripted || facts.originator == "codex_exec")
                let threadSource = text(meta["thread_source"])
                facts.side = (threadSource != nil && threadSource != "user")
                    || (meta["parent_thread_id"] != nil && !(meta["parent_thread_id"] is NSNull))
            case "turn_context":
                if let cwd = text(payload?["cwd"]) { facts.cwd = cwd }
            case "response_item":
                guard let item = payload, text(item["type"]) == "message", text(item["role"]) == "user" else { continue }
                let content = item["content"] as? [[String: Any]] ?? []
                // Pictures alone are a prompt too (#597), one with no words for a title.
                if content.contains(where: { text($0["type"]) == "input_image" }) {
                    facts.prompted = true
                    facts.ending = .unknown
                }
                // The hint about pictures (#497) is Openbar's, never the person's words.
                let prompt = content
                    .compactMap { $0["text"] as? String }
                    .first { typed($0) && !$0.drop(while: \.isWhitespace).hasPrefix("# AGENTS.md") && !PhoneHint.isHint($0) }
                if let prompt {
                    facts.prompted = true
                    facts.ending = .unknown
                    if previews, facts.firstPrompt == nil { facts.firstPrompt = oneLine(prompt) }
                }
            case "event_msg":
                guard let event = payload else { continue }
                switch text(event["type"]) ?? "" {
                // The prompt again, its pictures by path: the line above can be
                // too long to read, with a photo in it.
                case "item_completed" where text((event["item"] as? [String: Any])?["type"]) == "UserMessage":
                    facts.prompted = true
                    facts.ending = .unknown
                case "task_complete":
                    let error = event["error"].flatMap { $0 is NSNull ? nil : $0 as? [String: Any] }
                    if text(error?["codex_error_info"]) == "usage_limit_exceeded" {
                        facts.ending = .limit
                    } else {
                        facts.ending = error == nil ? .finished : .unknown
                    }
                case "turn_aborted": facts.ending = .stopped
                case "task_started": facts.ending = .unknown
                default: break
                }
            default:
                break
            }
        }
        return facts
    }

    /// Codex's thread names by thread id, the last one written winning.
    static func codexNames(_ index: Data) -> [String: String] {
        var names: [String: String] = [:]
        for record in records(index) {
            if let id = text(record["id"]), let name = text(record["thread_name"]) { names[id] = oneLine(name) }
        }
        return names
    }

    /// The thread id at the end of a rollout's file name.
    static func rolloutID(_ file: String) -> String? {
        guard file.hasPrefix("rollout-"), file.hasSuffix(".jsonl") else { return nil }
        let stem = file.dropFirst("rollout-".count).dropLast(".jsonl".count)
        guard stem.count >= 36 else { return nil }
        let id = String(stem.suffix(36))
        return id.filter { $0 == "-" }.count == 4 ? id : nil
    }

    // MARK: Grok CLI

    /// What a Grok CLI session's `summary.json` says (`Summary` in
    /// xai-org/grok-build, `session/persistence.rs`). It keeps no first prompt
    /// and not how the session ended.
    static func grokFacts(id: String, summary: Data, previews: Bool) -> Facts {
        let json = (try? JSONSerialization.jsonObject(with: summary)) as? [String: Any] ?? [:]
        let title = text(json["generated_title"]).map(oneLine)
        let named = json["title_is_manual"] as? Bool == true
        let kind = text(json["session_kind"]) ?? ""
        var facts = Facts(id: id)
        facts.cwd = text((json["info"] as? [String: Any])?["cwd"])
        facts.branch = text(json["head_branch"])
        facts.started = text(json["created_at"]).flatMap { AgentTimestamp.parse($0) }
        // A rename is an update too, but nothing the session did.
        facts.ended = (text(json["last_active_at"]) ?? text(json["updated_at"])).flatMap { AgentTimestamp.parse($0) }
        if named { facts.userTitle = title }
        if previews, !named { facts.agentTitle = title ?? text(json["session_summary"]).map(oneLine) }
        // One only opened and closed has messages in its chat, and none here.
        facts.prompted = ((json["num_messages"] as? NSNumber)?.intValue ?? 0) > 0
        // `grok -p` was a script's; what Grok hides from its own list is a
        // subagent's, unless it says otherwise.
        facts.interactive = kind != "headless"
        facts.side = json["hidden"] as? Bool ?? kind.hasPrefix("subagent")
        return facts
    }

    /// Every Grok CLI session in this folder that changed since `since`.
    private static func scanGrok(_ home: URL, since: Date, previews: Bool, cache: Cache, seen: inout Set<String>,
                                 exists: (String) -> Bool) -> [Row] {
        func folders(_ url: URL) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        }
        var rows: [Row] = []
        // sessions/<folder>/<id>/summary.json
        for session in folders(home.appending(path: "sessions")).flatMap(folders) {
            let summary = session.appending(path: "summary.json")
            guard let changed = try? summary.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  changed >= since else { continue }
            seen.insert(summary.path)
            guard let (facts, modified) = cache.facts(summary, previews: previews, read: { head, tail in
                // Small enough to be the head whole; a longer one is not read.
                tail.isEmpty ? grokFacts(id: session.lastPathComponent, summary: head, previews: previews) : Facts()
            }) else { continue }
            if let row = row(.grok, facts: facts, home: home.path, modified: modified, agentTitle: nil, exists: exists) {
                rows.append(row)
            }
        }
        return rows
    }

    // MARK: Rows

    /// Whether a session's folder is still there, or a worktree that can be made again.
    static func folderState(_ cwd: String, exists: (String) -> Bool) -> Folder {
        if exists(cwd) { return .ok }
        if SessionWorktrees.worktreeName(cwd) != nil {
            let root = SessionWorktrees.repository(of: cwd)
            if !root.isEmpty, exists(root) { return .worktreeGone }
        }
        return .missing
    }

    /// The row a file's facts make, or nil when Recent leaves it out.
    static func row(_ agent: Agent, facts: Facts, home: String, modified: Date, agentTitle: String?,
                    exists: (String) -> Bool) -> Row? {
        guard !facts.id.isEmpty, facts.prompted, facts.interactive, !facts.side, let cwd = facts.cwd else { return nil }
        let ended = facts.ended ?? modified
        let started = min(facts.started ?? ended, ended)
        return Row(
            key: "\(agent.rawValue):\(facts.id)", id: facts.id, agent: agent, home: home, accountLabel: nil,
            cwd: cwd, project: AgentLogParser.projectName(cwd), branch: facts.branch,
            title: facts.userTitle ?? facts.agentTitle ?? agentTitle ?? facts.firstPrompt,
            startedAt: started, endedAt: ended, ending: facts.ending,
            resetsAt: facts.ending == .limit ? facts.resetsAt : nil,
            folder: folderState(cwd, exists: exists),
            // Grok goes on in a terminal only.
            canBackground: agent == .claude || (agent == .codex && facts.originator == islandOriginator),
            canFork: true)
    }

    /// Rows newest first; a session in two folders (an account's copy) once, the newer.
    static func settle(_ rows: [Row], live: Set<String>) -> [Row] {
        var best: [String: Row] = [:]
        // A hook agent's session is listed by its agent and id together.
        for row in rows where !live.contains(row.id) && !live.contains(row.key) {
            if let kept = best[row.key], kept.endedAt >= row.endedAt { continue }
            best[row.key] = row
        }
        return best.values.sorted { $0.endedAt != $1.endedAt ? $0.endedAt > $1.endedAt : $0.key < $1.key }
    }

    static func clampDays(_ days: Int) -> Int { min(maxDays, max(1, days)) }

    // MARK: Scanning

    /// The facts of files already read, by path, while they don't change.
    final class Cache: @unchecked Sendable {
        private struct Entry { let length: UInt64, modified: Date, previews: Bool, facts: Facts }
        private var files: [String: Entry] = [:]
        private let lock = NSLock()

        func facts(_ url: URL, previews: Bool, read: (Data, Data) -> Facts) -> (Facts, Date)? {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let modified = values.contentModificationDate else { return nil }
            let length = UInt64(values.fileSize ?? 0)
            if let cached = lock.withLock({ files[url.path] }), cached.length == length, cached.modified == modified,
               cached.previews == previews {
                return (cached.facts, modified)
            }
            guard let (head, tail) = headAndTail(url) else { return nil }
            let facts = read(head, tail)
            lock.withLock { files[url.path] = Entry(length: length, modified: modified, previews: previews, facts: facts) }
            return (facts, modified)
        }

        /// Forgets files no longer in the window, so the cache stays small.
        func keepOnly(_ seen: Set<String>) {
            lock.withLock { files = files.filter { seen.contains($0.key) } }
        }
    }

    /// Files `depth` folders under `folder` whose names end in `.jsonl` and
    /// that changed since `since`.
    private static func recentFiles(in folder: URL, depth: Int, since: Date) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else {
            return []
        }
        var found: [URL] = []
        for entry in entries {
            let values = try? entry.resourceValues(forKeys: Set(keys))
            if depth > 0 {
                if values?.isDirectory == true { found += recentFiles(in: entry, depth: depth - 1, since: since) }
                continue
            }
            guard entry.pathExtension == "jsonl", let changed = values?.contentModificationDate, changed >= since else { continue }
            found.append(entry)
        }
        return found
    }

    private static func isDirectory(_ path: String) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
    }

    /// Everything Recent lists: sessions of these folders that ended in the
    /// last `days` days and aren't running now (`live`).
    static func scan(claudeHomes: [URL], codexHomes: [URL], grokHome: URL? = nil, days: Int, previews: Bool, live: Set<String>,
                     cache: Cache, now: Date = Date(), exists: (String) -> Bool = isDirectory) -> [Row] {
        let since = now.addingTimeInterval(-Double(clampDays(days)) * 86_400)
        var seen = Set<String>()
        var rows: [Row] = []
        for home in claudeHomes {
            // projects/<folder>/<id>.jsonl; subagents sit a level deeper and are left out.
            for url in recentFiles(in: home.appending(path: "projects"), depth: 1, since: since) {
                seen.insert(url.path)
                let id = url.deletingPathExtension().lastPathComponent
                guard let (facts, modified) = cache.facts(url, previews: previews, read: {
                    claudeFacts(id: id, head: $0, tail: $1, previews: previews)
                }) else { continue }
                if let row = row(.claude, facts: facts, home: home.path, modified: modified, agentTitle: nil, exists: exists) {
                    rows.append(row)
                }
            }
        }
        for home in codexHomes {
            let names = previews
                ? (try? Data(contentsOf: home.appending(path: "session_index.jsonl"))).map(codexNames) ?? [:]
                : [:]
            // sessions/YYYY/MM/DD/rollout-*.jsonl; a resumed thread's old file changes too.
            for url in recentFiles(in: home.appending(path: "sessions"), depth: 3, since: since) {
                seen.insert(url.path)
                guard let (read, modified) = cache.facts(url, previews: previews, read: {
                    codexFacts(head: $0, tail: $1, previews: previews)
                }) else { continue }
                var facts = read
                if facts.id.isEmpty, let id = rolloutID(url.lastPathComponent) { facts.id = id }
                if let row = row(.codex, facts: facts, home: home.path, modified: modified,
                                 agentTitle: names[facts.id], exists: exists) {
                    rows.append(row)
                }
            }
        }
        if let grokHome {
            rows += scanGrok(grokHome, since: since, previews: previews, cache: cache, seen: &seen, exists: exists)
        }
        cache.keepOnly(seen)
        return settle(rows.filter { $0.endedAt >= since }, live: live)
    }

    // MARK: Bringing one back

    enum Mode: String { case terminal, background, fork }

    /// The agent's arguments for a mode. `forkWorktree` names the new
    /// worktree a Claude Code fork gets when the session had one of its own.
    static func arguments(_ agent: Agent, id: String, mode: Mode, forkWorktree: String? = nil,
                          prompt: String? = nil) -> [String] {
        switch (agent, mode) {
        case (.claude, .terminal): return ["--resume", id]
        // No other flag: a session that ran in the background before keeps
        // its saved options, and any flag makes Claude Code start a copy.
        case (.claude, .background):
            let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return ["--bg", "--resume", id] + (prompt.isEmpty ? [] : ["--", prompt])
        case (.claude, .fork):
            return ["--resume", id, "--fork-session"] + (forkWorktree.map { ["--worktree", $0] } ?? [])
        case (.codex, .terminal): return ["resume", id]
        case (.codex, .fork): return ["fork", id]
        // Codex's background goes through its app server, not a command line.
        case (.codex, .background): return []
        case (.grok, .terminal): return ["--resume=\(id)"]
        case (.grok, .fork): return ["--resume=\(id)", "--fork-session"]
        case (.grok, .background): return []
        }
    }

    /// Text quoted for a POSIX shell, bare when it needs nothing.
    static func quoted(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./:=@%+,")
        if !text.isEmpty, text.unicodeScalars.allSatisfy(plain.contains) { return text }
        return ClaudeCLI.quoted(text)
    }

    /// What a person types to bring it back by hand: into the folder, the
    /// account's folder when it isn't the usual one, then the agent.
    static func commandLine(_ agent: Agent, id: String, folder: String, variable: (String, String)?) -> String {
        var line = "cd \(quoted(folder)) && "
        if let (name, value) = variable { line += "\(name)=\(quoted(value)) " }
        line += agent.rawValue
        for argument in arguments(agent, id: id, mode: .terminal) { line += " " + quoted(argument) }
        return line
    }

    /// The `CODEX_HOME` a Codex home needs; nil for the usual `~/.codex`.
    static func codexVariable(_ home: String, user: URL = FileManager.default.homeDirectoryForCurrentUser) -> (String, String)? {
        let usual = user.appending(path: ".codex").standardizedFileURL.resolvingSymlinksInPath().path
        let this = URL(fileURLWithPath: home).standardizedFileURL.resolvingSymlinksInPath().path
        return usual == this ? nil : ("CODEX_HOME", home)
    }

    // MARK: What the person hid

    /// Hidden keys as stored, one per line, the newest last.
    static func hiddenKeys(_ raw: String) -> [String] {
        raw.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    static func hiding(_ key: String, in raw: String) -> String {
        (hiddenKeys(raw).filter { $0 != key } + [key]).suffix(hiddenLimit).joined(separator: "\n")
    }

    static func showing(_ keys: [String], in raw: String) -> String {
        hiddenKeys(raw).filter { !keys.contains($0) }.joined(separator: "\n")
    }

    /// What Recent lists: not hidden, not cleared.
    static func visible(_ rows: [Row], hidden: String, clearedAt: Double) -> [Row] {
        let hidden = Set(hiddenKeys(hidden))
        return rows.filter { !hidden.contains($0.key) && $0.endedAt.timeIntervalSince1970 > clearedAt }
    }

    // MARK: Showing

    /// The name the island was given for a row's session while it ran. A
    /// session known by its hooks goes there by its agent and id (#602).
    static func customName(_ row: Row, in names: [String: String]) -> String? { names[row.id] ?? names[row.key] }

    /// The row's name: the island's own name for it, the agent's title, or the agent and when it ran.
    static func name(_ row: Row, custom: String?, now: Date, locale: Locale = .current) -> String {
        if let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty { return custom }
        if let title = row.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { return title }
        return "\(row.provider.displayName) · \(clock(row.startedAt, now: now, locale: locale))"
    }

    /// A clock time, "3:20 PM", or a weekday with it past today.
    static func clock(_ date: Date, now: Date, locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale).hour().minute()
        if Calendar.current.isDate(date, inSameDayAs: now) { return date.formatted(style) }
        return date.formatted(style.weekday(.abbreviated))
    }

    /// "5m", "2h", "3d", "2w": how long ago, as short as it gets.
    static func ago(_ date: Date, now: Date, locale: Locale = .current) -> String {
        let seconds = max(60, now.timeIntervalSince(date))
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = [.minute, .hour, .day, .weekOfMonth]
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        // Whole units, never rounded up: 1h 50m is "1h".
        let unit: Double = seconds < 3600 ? 60 : seconds < 86_400 ? 3600 : seconds < 7 * 86_400 ? 86_400 : 7 * 86_400
        return formatter.string(from: (seconds / unit).rounded(.down) * unit) ?? ""
    }

    /// Groups in the order of their newest session; each keeps newest first.
    static func groups(_ rows: [Row], by grouping: NotchSessionGrouping) -> [(key: String, title: String, agent: Agent?, rows: [Row])] {
        guard grouping != .none else { return [] }
        var order: [String] = []
        var byKey: [String: (key: String, title: String, agent: Agent?, rows: [Row])] = [:]
        for row in rows {
            let key = grouping == .agent ? "recent:agent:\(row.agent.rawValue)" : "recent:project:\(row.project)"
            if byKey[key] == nil {
                order.append(key)
                byKey[key] = (key, grouping == .agent ? row.provider.displayName : row.project,
                              grouping == .agent ? row.agent : nil, [])
            }
            byKey[key]?.rows.append(row)
        }
        return order.compactMap { byKey[$0] }
    }

    /// What a search finds: only what the row shows (project, branch, its
    /// name), so with previews off no word of a prompt can match.
    static func search(_ rows: [Row], _ query: String, name: (Row) -> String) -> [Row] {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return rows }
        return rows.filter { row in
            let haystack = fold([row.project, row.branch ?? "", name(row)].joined(separator: " "))
            return words.allSatisfy(haystack.contains)
        }
    }
}
