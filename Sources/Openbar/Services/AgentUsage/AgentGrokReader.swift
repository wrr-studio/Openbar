// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Reads Grok CLI usage by asking the CLI for it: `grok usage <session-id>`
/// prints what a session used, turn by turn, and is what xAI tells clients
/// to read. Grok keeps each session in its own folder,
/// `~/.grok/sessions/<folder>/<session-id>/` (`GROK_HOME` moves `~/.grok`),
/// which is the "log" a cursor follows here. Nothing in a session's own files
/// is read; only their times, to know when the CLI has more to say.
enum AgentGrokReader {
    /// What changes while a session is written to.
    static let watched: Set<String> = ["summary.json", "updates.jsonl"]
    /// A session being written to changes every moment; the CLI is asked at
    /// most this often about one, and the poll that follows catches the rest.
    static let minimumInterval: TimeInterval = 10
    /// Far above how long the CLI takes, a fraction of a second.
    static let timeout: TimeInterval = 20
    /// A session's usage is a few kilobytes, a turn each.
    static let maximumOutput = 4 << 20

    /// Where Grok keeps its sessions.
    static func sessionsFolder(home: URL, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let base = environment["GROK_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
            ?? home.appending(path: ".grok", directoryHint: .isDirectory)
        return base.appending(path: "sessions", directoryHint: .isDirectory)
    }

    /// The session folder a changed file belongs to, when it is one of the
    /// two a session writes as it goes.
    static func session(ofChanged path: String, under root: URL) -> String? {
        let url = URL(fileURLWithPath: path)
        guard watched.contains(url.lastPathComponent) else { return nil }
        let folder = url.deletingLastPathComponent().path
        return isSession(folder, under: root) ? folder : nil
    }

    /// A session folder sits two levels down: the folder Grok ran in, then
    /// the session. Anything else in there, as the search index beside them,
    /// is not one.
    static func isSession(_ path: String, under root: URL) -> Bool {
        let prefix = root.path + "/"
        guard path.hasPrefix(prefix) else { return false }
        let parts = path.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") }
    }

    /// The session folders written since `horizon`.
    static func discover(_ root: URL, since horizon: Date) -> [(path: String, modified: Date)] {
        let manager = FileManager.default
        let options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles]
        var found: [(path: String, modified: Date)] = []
        for folder in (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                       options: options)) ?? [] {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            for session in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                            options: options)) ?? [] {
                guard let modified = modified(session.path), modified >= horizon else { continue }
                found.append((session.path, modified))
            }
        }
        return found
    }

    /// When a session last changed; nil when its folder holds neither file.
    static func modified(_ path: String) -> Date? {
        var latest: Date?
        for name in watched {
            var info = stat()
            guard stat(path + "/" + name, &info) == 0 else { continue }
            let time = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                            + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)
            latest = max(latest ?? time, time)
        }
        return latest
    }

    /// The folder Grok ran in, which it names the session's parent folder
    /// after, percent-encoded. A path too long for that gets a
    /// `<slug>-<hash>` folder with the path in a `.cwd` file inside
    /// (`decode_cwd_from_dirname` in `xai-grok-config/src/paths.rs`).
    static func project(of session: String) -> String {
        let parent = URL(fileURLWithPath: session).deletingLastPathComponent()
        let folder = parent.lastPathComponent
        var path = folder.removingPercentEncoding ?? folder
        if !path.hasPrefix("/") {
            path = ((try? String(contentsOf: parent.appending(path: ".cwd"), encoding: .utf8)) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return path.hasPrefix("/") ? AgentLogParser.projectName(path) : ""
    }

    /// The `grok` command, from the usual places its installer puts it: a GUI
    /// app has no shell, so no `PATH` of the person's. Nil when it is not
    /// installed.
    static func executable(home: URL, path: String? = ProcessInfo.processInfo.environment["PATH"]) -> String? {
        AgentCLI.locate(.grok, path: path, home: home)
    }

    /// The environment the CLI needs to find its folder, and nothing else.
    /// The folder `grok` is in comes first on the PATH, as for the other CLIs.
    static func environment(home: URL, executable: String? = nil,
                            base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        let system = "/usr/bin:/bin:/usr/sbin:/sbin"
        let folder = executable.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
        var environment = ["HOME": home.path, "PATH": folder.map { "\($0):\(system)" } ?? system]
        if let grokHome = base["GROK_HOME"], !grokHome.isEmpty { environment["GROK_HOME"] = grokHome }
        return environment
    }

    /// The JSON a successful `grok usage` printed, cut from anything the CLI
    /// wrote around it.
    static func json(from output: Data) -> Data? {
        guard let start = output.firstIndex(of: 0x7B), let end = output.lastIndex(of: 0x7D), start < end else { return nil }
        return output.subdata(in: start..<(end + 1))
    }

    /// Asks the CLI about the session `cursor` follows, when it changed since
    /// the last look, and hands over what it printed when that is news.
    ///
    /// The result is kept by session and the `updatedAt` it reports, in
    /// `cursor.offset` as milliseconds: a session touched again with nothing
    /// new to report costs one run of the CLI and no reading. A session the
    /// CLI knows nothing of yet, which exits with an error, is left alone
    /// until its files change again. The CLI missing is not an error.
    static func readAppended(_ cursor: AgentLogCursor, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                             shouldContinue: () -> Bool = { true },
                             locate: (URL) -> String? = { executable(home: $0) },
                             run: (String, [String]) -> BoundedProcessRunner.Result = defaultRun,
                             now: Date = Date(), line: (Data) -> Void) {
        guard shouldContinue(), let modified = modified(cursor.path), modified > cursor.modified else { return }
        guard now.timeIntervalSince(cursor.lastRun) >= minimumInterval else { return }
        guard let executable = locate(home) else {
            cursor.modified = modified
            return
        }
        cursor.lastRun = now
        var info = stat()
        if stat(cursor.path, &info) == 0 { cursor.identity = UInt64(info.st_ino) }
        let session = URL(fileURLWithPath: cursor.path).lastPathComponent
        let result = run(executable, ["usage", session])
        // A CLI that did not answer in time is asked again.
        guard !result.timedOut, result.status >= 0 else { return }
        cursor.modified = modified
        guard result.status == 0, let output = json(from: result.output),
              let object = AgentLogParser.object(output) else { return }
        let updated = (AgentLogParser.timestamp(object["updatedAt"])?.timeIntervalSince1970).map { UInt64(max(0, $0 * 1000)) } ?? 0
        guard updated == 0 || updated != cursor.offset else { return }
        cursor.offset = updated
        cursor.state.session = AgentLogParser.native(session)
        cursor.state.project = project(of: cursor.path)
        line(output)
    }

    /// What a session used so far, all its turns together, and its cost when
    /// Grok reported all of it, else 0. For the Sessions page (#602).
    static func sessionTotal(_ session: String, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                             locate: (URL) -> String? = { executable(home: $0) },
                             run: (String, [String]) -> BoundedProcessRunner.Result = defaultRun) -> (tokens: AgentTokens, cost: Double)? {
        // An id goes on a command line: nothing in it may read as an option.
        guard !session.isEmpty, !session.hasPrefix("-"),
              session.unicodeScalars.allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "-" || $0 == "_") }),
              let executable = locate(home) else { return nil }
        let result = run(executable, ["usage", session])
        guard !result.timedOut, result.status == 0, let output = json(from: result.output) else { return nil }
        return total(output)
    }

    static func total(_ output: Data) -> (tokens: AgentTokens, cost: Double)? {
        var state = AgentLogState()
        var tokens = AgentTokens()
        var cost: Double? = 0
        var turns = 0
        for case .usage(_, let record, _) in GrokReader().parse(output, state: &state, now: Date(timeIntervalSince1970: 0)) {
            turns += 1
            tokens += record.tokens
            cost = record.cost.flatMap { one in cost.map { $0 + one } }
        }
        return turns > 0 ? (tokens, cost ?? 0) : nil
    }

    static func defaultRun(_ executable: String, _ arguments: [String]) -> BoundedProcessRunner.Result {
        // Only stdout is the JSON: a warning on stderr is left out of it.
        BoundedProcessRunner.run(executable, arguments, timeout: timeout, maxOutputBytes: maximumOutput,
                                 environment: environment(home: FileManager.default.homeDirectoryForCurrentUser,
                                                          executable: executable),
                                 discardingErrors: true)
    }
}
