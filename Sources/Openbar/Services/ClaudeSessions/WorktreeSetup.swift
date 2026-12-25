// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Makes a new worktree ready for its session (#639): copies the ignored
/// files a repository lists, such as `.env`, from the checkout it was made
/// from, and runs one command (`npm ci`, `uv sync`…) before the agent starts.
///
/// The files come from the repository's `.worktreeinclude`, the file Claude
/// Code, Conductor and Orca read too, and from the person's own list for that
/// repository. Git itself matches the patterns, and only files it ignores are
/// copied: never linked, so a session can't change the originals. The command
/// is only ever one the person picked or typed; a setup script found in the
/// repository is offered, never run by itself. The Windows and Linux app does
/// the same in worktree_setup.rs; both run `worktree_setup_cases.json`.
enum WorktreeSetup {
    /// The list a repository shares, at its root.
    static let includeFile = ".worktreeinclude"
    static let longestInclude = 256 * 1024
    /// A worktree gets at most this much: more is a dependency folder, which
    /// the setup command should make instead.
    static let mostFiles = 20_000
    static let mostBytes: UInt64 = 2 * 1024 * 1024 * 1024
    static let mostPatterns = 50
    static let longestPattern = 200
    static let longestCommand = 1000
    /// How much of what the command printed is kept.
    static let longestOutput = 4000

    // MARK: Settings

    /// What the person set for one repository.
    struct Settings: Codable, Equatable {
        /// Files or `.gitignore` patterns, on top of `.worktreeinclude`.
        var copy: [String] = []
        /// Run in the new worktree before the agent; empty for none.
        var command = ""
        /// When it was last changed: the oldest go first.
        var used: Date?
    }

    /// Each repository's settings, by its path, in one defaults entry.
    enum Store {
        static let limit = 100

        static func all(_ defaults: UserDefaults = .standard) -> [String: Settings] {
            guard let data = defaults.data(forKey: DefaultsKey.notchWorktreeSetup),
                  let decoded = try? JSONDecoder().decode([String: Settings].self, from: data) else { return [:] }
            return decoded
        }

        static func load(_ root: String, _ defaults: UserDefaults = .standard) -> Settings {
            all(defaults)[root] ?? Settings()
        }

        static func save(_ root: String, copy: [String], command: String, now: Date = Date(),
                         _ defaults: UserDefaults = .standard) {
            var entries = all(defaults)
            var kept: [String] = []
            for pattern in copy.compactMap(cleanedPattern) where !kept.contains(pattern) && kept.count < mostPatterns {
                kept.append(pattern)
            }
            let command = cleanedCommand(command)
            entries[root] = kept.isEmpty && command.isEmpty ? nil : Settings(copy: kept, command: command, used: now)
            if entries.count > limit {
                let oldest = entries.sorted { ($0.value.used ?? .distantPast) < ($1.value.used ?? .distantPast) }
                for (key, _) in oldest.prefix(entries.count - limit) { entries[key] = nil }
            }
            if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: DefaultsKey.notchWorktreeSetup) }
        }
    }

    /// A file or pattern a person may list: one inside the repository,
    /// written with `/`. Nil for anything that points out of it.
    static func cleanedPattern(_ text: String) -> String? {
        var pattern = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\", with: "/")
        while pattern.hasPrefix("./") { pattern.removeFirst(2) }
        let path = pattern.hasPrefix("!") ? String(pattern.dropFirst()) : pattern
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.contains(where: { !$0.isEmpty }), !pattern.hasPrefix("#"), pattern.count <= longestPattern,
              !pattern.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !parts.contains(".."), !parts.contains(".git"), !path.hasPrefix("~"), path.dropFirst().first != ":"
        else { return nil }
        return pattern
    }

    /// The command on one line, no longer than is kept.
    static func cleanedCommand(_ text: String) -> String {
        String(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ").prefix(longestCommand))
    }

    // MARK: Files to copy

    /// Text as people save it: PowerShell's `>` writes UTF-16 with a mark in front.
    private static func decoded(_ data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16) ?? ""
        }
        return String(decoding: data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data, as: UTF8.self)
    }

    /// A plain file at the repository's root, when it isn't too long to be one.
    private static func read(_ name: String, in root: String) -> String? {
        let path = root + "/" + name
        guard let about = try? FileManager.default.attributesOfItem(atPath: path), about[.type] as? FileAttributeType == .typeRegular,
              (about[.size] as? Int ?? .max) <= longestInclude, let data = FileManager.default.contents(atPath: path)
        else { return nil }
        return decoded(data)
    }

    /// The patterns of the repository's `.worktreeinclude`; nil without one.
    static func sharedPatterns(_ root: String) -> [String]? {
        read(includeFile, in: root)?.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    /// Whether `text` fits a pattern's one name: `*`, `?` and plain letters.
    private static func fits(_ pattern: Substring, _ text: Substring) -> Bool {
        guard let first = pattern.first else { return text.isEmpty }
        if first == "*" { return fits(pattern.dropFirst(), text) || (!text.isEmpty && fits(pattern, text.dropFirst())) }
        guard let letter = text.first, first == "?" || first == letter else { return false }
        return fits(pattern.dropFirst(), text.dropFirst())
    }

    /// Whether a pattern asks for what is in `folder`, one git ignores whole.
    /// As Claude Code does: its first name must be one of the folder's, so
    /// `.env` doesn't bring every `.env` out of `node_modules`.
    private static func reaches(_ patterns: [String], _ folder: String) -> Bool {
        patterns.contains { pattern in
            guard !pattern.hasPrefix("!") else { return false }
            var rest = pattern.drop { $0 == "/" }
            while rest.hasPrefix("**/") { rest = rest.dropFirst(3) }
            let first = rest.prefix { $0 != "/" }
            return first.contains { $0 != "*" && $0 != "?" } && folder.split(separator: "/").contains { fits(first, $0) }
        }
    }

    private static func betweenNulls(_ data: Data) -> [String] {
        data.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    }

    /// The folders a file is in, outermost first.
    private static func folders(of file: String) -> [String] {
        file.indices.filter { file[$0] == "/" }.map { String(file[..<$0]) }
    }

    /// The files of the checkout at `root` that `patterns` name and git
    /// ignores, sorted.
    static func matching(_ root: String, _ patterns: [String]) -> [String] {
        guard patterns.contains(where: { !$0.hasPrefix("!") }) else { return [] }
        let list = FileManager.default.temporaryDirectory.appending(path: "openbar-include-\(UUID().uuidString)")
        guard (try? Data((patterns.joined(separator: "\n") + "\n").utf8).write(to: list)) != nil else { return [] }
        defer { try? FileManager.default.removeItem(at: list) }
        guard let listed = SessionWorktrees.git(["ls-files", "-z", "--others", "--ignored", "--exclude-from=\(list.path)"],
                                                in: root, timeout: 20), listed.status == 0 else { return [] }
        // Another worktree or repository inside this one is listed as a folder.
        let files = betweenNulls(listed.out).filter { !$0.hasSuffix("/") && SessionWorktrees.worktreeName("/" + $0) == nil }
        guard !files.isEmpty else { return [] }
        let asked = files + Set(files.flatMap(folders(of:)))
        let answer = SessionWorktrees.git(["check-ignore", "-z", "--stdin"], in: root, timeout: 20,
                                          input: Data(asked.joined(separator: "\0").utf8))
        let ignored = Set(answer.map { betweenNulls($0.out) } ?? [])
        return files.filter { file in
            guard ignored.contains(file) else { return false }
            guard let folder = folders(of: file).first(where: ignored.contains) else { return true }
            return reaches(patterns, folder)
        }.sorted()
    }

    /// Everything a new worktree of the repository gets: `.worktreeinclude`
    /// first, then the person's own list, which may take some of it back.
    static func toCopy(_ root: String, own: [String]) -> [String] {
        matching(root, (sharedPatterns(root) ?? []) + own)
    }

    /// How copying went.
    struct Copied: Equatable {
        var copied: [String] = []
        /// Files that were there and couldn't be copied.
        var missed: [String] = []
    }

    /// Copies files from the checkout at `root` into `worktree`, each with
    /// its contents: never a link, and never over a file already there.
    static func copy(_ files: [String], from root: String, to worktree: String) -> Copied {
        var result = Copied()
        var bytes: UInt64 = 0
        for file in files {
            guard result.copied.count < mostFiles else { result.missed.append(file); continue }
            switch copyOne(file, from: root, to: worktree, bytes: &bytes) {
            case true?: result.copied.append(file)
            case false?: result.missed.append(file)
            case nil: break
            }
        }
        return result
    }

    /// Nil when there was nothing to do.
    private static func copyOne(_ file: String, from root: String, to worktree: String, bytes: inout UInt64) -> Bool? {
        let manager = FileManager.default
        // A link is read through: the worktree gets a file of its own.
        let from = URL(fileURLWithPath: root + "/" + file).resolvingSymlinksInPath().path
        guard let about = try? manager.attributesOfItem(atPath: from), about[.type] as? FileAttributeType == .typeRegular
        else { return nil }
        let size = about[.size] as? UInt64 ?? 0
        guard bytes + size <= mostBytes else { return false }
        var to = worktree
        for folder in file.split(separator: "/").dropLast() {
            to += "/" + folder
            if let there = try? manager.attributesOfItem(atPath: to) {
                // A folder the branch keeps as a link may lead out of the worktree.
                guard there[.type] as? FileAttributeType == .typeDirectory else { return false }
            } else if (try? manager.createDirectory(atPath: to, withIntermediateDirectories: false)) == nil {
                return false
            }
        }
        to = worktree + "/" + file
        // `attributesOfItem` doesn't follow a link, so a broken one counts as there.
        guard (try? manager.attributesOfItem(atPath: to)) == nil else { return nil }
        guard (try? manager.copyItem(atPath: from, toPath: to)) != nil else { return false }
        bytes += size
        return true
    }

    // MARK: The New session page

    /// A command the repository suggests, and the file it comes from.
    struct Suggestion: Equatable, Identifiable {
        let command: String
        let source: String
        var id: String { command }
    }

    /// What New session shows for a repository.
    struct Overview: Equatable {
        let root: String
        /// The patterns in `.worktreeinclude`.
        var shared: [String] = []
        /// The person's own.
        var copy: [String] = []
        /// Ignored `.env` files found here that nothing brings yet.
        var suggested: [String] = []
        /// What a worktree made now would get.
        var files: [String] = []
        var command = ""
        var commands: [Suggestion] = []
        /// A `WorktreeCreate` hook makes Claude Code's worktrees here, so the
        /// person's list and command don't apply to it.
        var claudeHook = false
    }

    static func overview(_ root: String, configHome: String?, _ defaults: UserDefaults = .standard) -> Overview {
        let set = Store.load(root, defaults)
        let shared = sharedPatterns(root) ?? []
        let files = toCopy(root, own: set.copy)
        var suggested: [String] = []
        for file in matching(root, [".env", ".env.*", ".envrc"]) where !files.contains(file) {
            let name = file.split(separator: "/").last.map(String.init) ?? file
            if !suggested.contains(name), suggested.count < 6 { suggested.append(name) }
        }
        return Overview(root: root, shared: shared, copy: set.copy, suggested: suggested,
                        files: files, command: set.command,
                        commands: suggestions(root), claudeHook: claudeWorktrees(configHome: configHome, root: root).hook)
    }

    /// Setup commands for a repository: the script another tool already runs
    /// there, then its package manager's install, by lockfile.
    static func suggestions(_ root: String) -> [Suggestion] {
        var found: [Suggestion] = []
        func add(_ command: String?, _ source: String) {
            guard let command, !found.contains(where: { $0.command == command }) else { return }
            found.append(Suggestion(command: command, source: source))
        }
        add(read("orca.yaml", in: root).flatMap(orcaSetup).flatMap(oneLine), "orca.yaml")
        if let text = read("conductor.json", in: root),
           let json = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
           let setup = (json["scripts"] as? [String: Any])?["setup"] as? String {
            add(oneLine(setup), "conductor.json")
        }
        for (file, command) in [("bun.lock", "bun install"), ("bun.lockb", "bun install"), ("pnpm-lock.yaml", "pnpm install"),
                                ("yarn.lock", "yarn install"), ("package-lock.json", "npm ci"), ("uv.lock", "uv sync"),
                                ("poetry.lock", "poetry install"), ("Gemfile.lock", "bundle install"),
                                ("composer.lock", "composer install")]
        where FileManager.default.fileExists(atPath: root + "/" + file) {
            add(command, file)
        }
        return found
    }

    /// `scripts.setup` of an `orca.yaml`, on its line or as a `|` block.
    static func orcaSetup(_ text: String) -> String? {
        func indent(_ line: Substring) -> Int { line.prefix { $0 == " " || $0 == "\t" }.count }
        func bare(_ line: Substring) -> String { line.trimmingCharacters(in: .whitespaces) }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let scripts = lines.firstIndex(where: {
            indent($0) == 0 && (bare($0) == "scripts:" || $0.hasPrefix("scripts: #"))
        }) else { return nil }
        var level: Int?
        var index = scripts + 1
        while index < lines.count {
            let line = lines[index]
            index += 1
            let words = bare(line)
            if words.isEmpty || words.hasPrefix("#") { continue }
            let depth = indent(line)
            if depth == 0 { return nil }
            if level == nil { level = depth }
            guard depth == level, words.hasPrefix("setup:") else { continue }
            let value = words.dropFirst("setup:".count).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("|") {
                var block = lines[index...].prefix { bare($0).isEmpty || indent($0) > depth }
                while let last = block.last, bare(last).isEmpty { block.removeLast() }
                return block.joined(separator: "\n")
            }
            if value.hasPrefix(">") { return nil }
            for quote in ["\"", "'"] where value.count > 1 && value.hasPrefix(quote) && value.hasSuffix(quote) {
                let inner = String(value.dropFirst().dropLast())
                return inner.contains("\\") || inner.contains(quote) ? nil : inner
            }
            let plain = (value.range(of: " #").map { String(value[..<$0.lowerBound]) } ?? value).trimmingCharacters(in: .whitespaces)
            return plain.isEmpty ? nil : plain
        }
        return nil
    }

    /// A script as one command: its lines joined with `&&`. Nil for one that
    /// can't be, such as one with an `if`.
    static func oneLine(_ script: String) -> String? {
        let lines = script.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        let words: Set<String> = ["if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac", "function"]
        let joins = lines.allSatisfy { line in
            let first = String(line.prefix { !" ;\t".contains($0) })
            guard let start = line.first, let end = line.last else { return false }
            return !words.contains(first) && !"\\{(&|;".contains(end) && !"})&|".contains(start) && !line.contains("<<")
        }
        let command = lines.joined(separator: " && ")
        return joins && !command.isEmpty && command.count <= longestCommand ? command : nil
    }

    // MARK: The setup command

    /// How the command ended.
    enum Ending: Equatable {
        /// Its exit code; nil when a signal ended it.
        case exited(Int?)
        /// It couldn't be started.
        case notRun
        case stopped
    }

    /// Says to a command under way that it should end.
    final class Stop: @unchecked Sendable {
        private let lock = NSLock()
        private var asked = false
        func ask() { lock.withLock { asked = true } }
        var isAsked: Bool { lock.withLock { asked } }
    }

    /// The last of what a command printed, as a person reads it: no colors,
    /// and of a line drawn over itself, the last drawing.
    static func readable(_ data: Data) -> String {
        var plain = String.UnicodeScalarView()
        var scalars = String(decoding: data, as: UTF8.self).unicodeScalars.makeIterator()
        while let scalar = scalars.next() {
            switch scalar {
            case "\u{1B}":
                switch scalars.next() {
                case "[": while let next = scalars.next(), !("@"..."~").contains(next) {}
                case "]":
                    while let next = scalars.next() {
                        if next == "\u{7}" { break }
                        if next == "\u{1B}" { _ = scalars.next(); break }
                    }
                default: break
                }
            case "\n", "\r", "\t": plain.append(scalar)
            case _ where CharacterSet.controlCharacters.contains(scalar): break
            default: plain.append(scalar)
            }
        }
        // By scalars: "\r\n" is one character in Swift.
        let lines = plain.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var line = line
            while line.last == "\r" { line.removeLast() }
            let last = line.split(separator: "\r", omittingEmptySubsequences: false).last ?? line
            var text = String(String.UnicodeScalarView(last))
            while let end = text.last, end.isWhitespace { text.removeLast() }
            return text
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
        guard text.count > longestOutput else { return text }
        let kept = text.suffix(longestOutput)
        // Cut at a line's start, unless there is only one.
        return kept.firstIndex(of: "\n").map { String(kept[kept.index(after: $0)...]) } ?? String(kept)
    }

    /// Setup commands running now, ended with the app: their rows say they
    /// were interrupted at the next launch.
    private final class Running: @unchecked Sendable {
        static let shared = Running()
        private let lock = NSLock()
        private var processes: Set<pid_t> = []
        func add(_ pid: pid_t) { lock.withLock { _ = processes.insert(pid) } }
        func remove(_ pid: pid_t) { lock.withLock { _ = processes.remove(pid) } }
        /// False once `endAll` took it.
        func has(_ pid: pid_t) -> Bool { lock.withLock { processes.contains(pid) } }
        func take() -> Set<pid_t> { lock.withLock { let all = processes; processes = []; return all } }
    }

    static func endAll() {
        for pid in Running.shared.take() { signal(pid, SIGKILL) }
    }

    /// To a command and all it started: `Process` gives it a group of its own.
    private static func signal(_ pid: pid_t, _ number: Int32) {
        if getpgid(pid) == pid { kill(-pid, number) } else { kill(pid, number) }
    }

    /// What the command printed, filled from its pipes' threads.
    private final class Printed: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var news = false
        func add(_ part: Data) {
            lock.withLock {
                data.append(part)
                // Several times what is kept, for the colors that come out of it.
                let most = longestOutput * 16
                if data.count > most * 2 { data = Data(data.suffix(most)) }
                news = true
            }
        }
        /// What there is, once something new came.
        func take() -> Data? { lock.withLock { defer { news = false }; return news ? data : nil } }
    }

    /// Runs the setup command in `worktree` until it ends or `stop` is asked
    /// for, and hands what it printed so far to `said` as it goes. There is
    /// no time limit: an install may take minutes, and the row has Cancel.
    static func run(_ line: String, root: String, worktree: String, environment: [String: String] = ClaudeCLI.shell().environment,
                    stop: Stop, said: (String) -> Void) -> Ending {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", line]
        process.currentDirectoryURL = URL(fileURLWithPath: worktree, isDirectory: true)
        let name = SessionWorktrees.worktreeName(worktree) ?? ""
        // The names setup scripts written for Orca and Conductor look for too.
        process.environment = environment.merging([
            "OPENBAR_ROOT_PATH": root, "OPENBAR_WORKTREE_PATH": worktree, "OPENBAR_WORKTREE_NAME": name,
            "ORCA_ROOT_PATH": root, "ORCA_WORKTREE_PATH": worktree, "ORCA_WORKSPACE_NAME": name,
            "CONDUCTOR_ROOT_PATH": root, "CONDUCTOR_WORKSPACE_PATH": worktree, "CONDUCTOR_WORKSPACE_NAME": name,
            "NO_COLOR": "1", "PWD": worktree,
        ]) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        let printed = Printed()
        let reading = DispatchGroup()
        let pipes = [Pipe(), Pipe()]
        process.standardOutput = pipes[0]
        process.standardError = pipes[1]
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        guard (try? process.run()) != nil else { return .notRun }
        let pid = process.processIdentifier
        Running.shared.add(pid)
        defer { Running.shared.remove(pid) }
        for pipe in pipes {
            reading.enter()
            DispatchQueue.global(qos: .utility).async {
                while true {
                    let part = pipe.fileHandleForReading.availableData
                    if part.isEmpty { break }
                    printed.add(part)
                }
                reading.leave()
            }
        }
        while ended.wait(timeout: .now() + 0.4) == .timedOut {
            if stop.isAsked {
                signal(pid, SIGTERM)
                _ = ended.wait(timeout: .now() + 3)
                // What it started may go on without it.
                kill(-pid, SIGKILL)
                return .stopped
            }
            if let data = printed.take() { said(readable(data)) }
        }
        // What is still in the pipes, which a service it left running may hold open.
        _ = reading.wait(timeout: .now() + 0.5)
        if let data = printed.take() { said(readable(data)) }
        // Ended with the app, so it was stopped and didn't fail.
        guard Running.shared.has(pid) else { return .stopped }
        return .exited(process.terminationReason == .exit ? Int(process.terminationStatus) : nil)
    }

    // MARK: Claude Code's own worktrees

    /// What Claude Code's settings say about the worktrees it makes. It makes
    /// its own and copies `.worktreeinclude` itself, but knows nothing of the
    /// person's own list or the command: with either, the island makes the
    /// worktree Claude Code would have, readies it, and has
    /// `claude --worktree <name>` open it.
    struct ClaudeWorktrees: Equatable {
        /// `worktree.baseRef` is `head`: from the checkout's own last commit.
        var fromHead = false
        /// A `WorktreeCreate` hook makes them instead, and does its own setup.
        var hook = false
    }

    static func claudeWorktrees(configHome: String?, root: String) -> ClaudeWorktrees {
        let home = configHome ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude").path
        var said = ClaudeWorktrees()
        // The later file wins, as in Claude Code.
        for file in [home + "/settings.json", root + "/.claude/settings.json", root + "/.claude/settings.local.json"] {
            guard let data = FileManager.default.contents(atPath: file),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            if let base = (json["worktree"] as? [String: Any])?["baseRef"] as? String { said.fromHead = base == "head" }
            if let hooks = (json["hooks"] as? [String: Any])?["WorktreeCreate"] as? [Any], !hooks.isEmpty { said.hook = true }
        }
        return said
    }

    /// The commit Claude Code would start a worktree from: the remote's
    /// default branch, fetched when it is a day old, or `HEAD`.
    static func claudeBase(_ root: String, fromHead: Bool) -> String {
        func text(_ arguments: [String]) -> String? {
            guard let output = SessionWorktrees.git(arguments, in: root, timeout: 10), output.status == 0 else { return nil }
            let text = String(decoding: output.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        guard !fromHead, let branch = text(["symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD"]) else { return "HEAD" }
        let fetched = text(["rev-parse", "--path-format=absolute", "--git-path", "FETCH_HEAD"])
            .flatMap { try? FileManager.default.attributesOfItem(atPath: $0)[.modificationDate] as? Date }
        if Date().timeIntervalSince(fetched ?? .distantPast) > 24 * 60 * 60, branch.hasPrefix("origin/") {
            _ = SessionWorktrees.git(["fetch", "--quiet", "origin", String(branch.dropFirst("origin/".count))], in: root, timeout: 5,
                                     extra: ["GIT_SSH_COMMAND": "ssh -o BatchMode=yes"])
        }
        let ref = "refs/remotes/\(branch)"
        return text(["rev-parse", "--verify", "--quiet", ref + "^{commit}"]) == nil ? "HEAD" : ref
    }
}
