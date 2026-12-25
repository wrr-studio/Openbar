// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Darwin
import Foundation

/// A Codex chat of Orca's (#630). Orca runs an app-server of its own for it,
/// which only Orca talks to, so Codex's shared server doesn't list its thread.
/// The server's environment names the chat, and the rollout it has open is the
/// thread: its row is read from there, and replies go through Orca.
struct CodexOrcaChat: Equatable {
    let pid: Int32
    let chat: ClaudeOrcaChat
    let started: Date
    /// The rollout, and how long it was when `reading` was made.
    let path: String
    let size: UInt64
    let thread: Thread
    let reading: Reading

    /// What a rollout's first line says, which never changes once written.
    struct Thread: Equatable {
        let id: String
        let cwd: String
    }

    /// What the end of a rollout says of the thread.
    struct Reading: Equatable {
        var chat: [ClaudeChatMessage] = []
        /// When the turn under way began.
        var workingSince: Date?
        /// When the last turn ended.
        var ended: Date?
        var lastActive: Date?
        /// The newest turn's model and reasoning level (#215).
        var model: String?
        var effort: String?
    }

    // MARK: Finding

    private static let firstLine = 64 << 10
    private static let tail: UInt64 = 2 << 20

    /// The chats running now; `known` spares reading a rollout that hasn't grown.
    static func running(known: [CodexOrcaChat]) -> [CodexOrcaChat] {
        ClaudeSessionHosts.codexProcesses().compactMap { pid in
            guard let chat = ClaudeOrcaChat(environment: ClaudeSessionHosts.environment(of: pid, keys: Set(ClaudeOrcaChat.keys))),
                  ClaudeOrca.holdsChat(pid: pid) else { return nil }
            return found(pid: pid, chat: chat, rollouts: rollouts(openIn: pid), known: known.first { $0.pid == pid })
        }
    }

    /// The chat's newest thread among the rollouts its server has open. The
    /// file's name starts with when the thread began.
    static func found(pid: Int32, chat: ClaudeOrcaChat, rollouts: [String], known: CodexOrcaChat?) -> CodexOrcaChat? {
        let newest = rollouts.sorted { ($0 as NSString).lastPathComponent > ($1 as NSString).lastPathComponent }
        for path in newest {
            guard let file = FileHandle(forReadingAtPath: path) else { continue }
            defer { try? file.close() }
            let same = known.flatMap { $0.path == path && $0.chat == chat ? $0 : nil }
            guard let thread = same?.thread ?? thread((try? file.read(upToCount: firstLine)) ?? Data()),
                  let size = try? file.seekToEnd() else { continue }
            if let same, same.size == size { return same }
            let start = size > tail ? size - tail : 0
            guard (try? file.seek(toOffset: start)) != nil, let data = try? file.readToEnd() else { continue }
            return CodexOrcaChat(pid: pid, chat: chat, started: same?.started ?? self.started(pid) ?? Date(), path: path, size: size,
                                 thread: thread, reading: reading(data, cut: start > 0))
        }
        return nil
    }

    /// The thread a rollout's first line names; nil for a subagent's, whose
    /// source is no plain word.
    static func thread(_ head: Data) -> Thread? {
        guard let line = head.split(separator: 0x0A, maxSplits: 1).first,
              let record = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
              record["type"] as? String == "session_meta", let meta = record["payload"] as? [String: Any],
              meta["source"] is String, let id = meta["id"] as? String, let cwd = meta["cwd"] as? String else { return nil }
        return Thread(id: id, cwd: cwd)
    }

    /// The rollouts a process has open.
    static func rollouts(openIn pid: Int32) -> [String] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        // Room for a few opened between the two calls.
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 16)
        let filled = files.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        guard filled > 0 else { return [] }
        let paths: [String] = files.prefix(Int(filled) / MemoryLayout<proc_fdinfo>.stride).compactMap { file in
            guard file.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) else { return nil }
            var info = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { return nil }
            return withUnsafeBytes(of: &info.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        return Array(Set(paths.filter { RecentSessions.rolloutID(($0 as NSString).lastPathComponent) != nil }))
    }

    private static func started(_ pid: Int32) -> Date? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
    }

    // MARK: Reading

    /// Reads a rollout, or with `cut` its end, whose first line is part of one.
    static func reading(_ data: Data, cut: Bool) -> Reading {
        var reading = Reading()
        // A long turn can begin before the part read here: with no start or end
        // in it, that turn is still under way.
        var boundary = false
        var first: Date?
        for line in data.split(separator: 0x0A).dropFirst(cut ? 1 : 0) {
            guard let record = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
            let at = (record["timestamp"] as? String).flatMap(AgentTimestamp.parse)
            if let at {
                reading.lastActive = at
                first = first ?? at
            }
            let payload = record["payload"] as? [String: Any] ?? [:]
            func text(_ key: String) -> String? { (payload[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            switch record["type"] as? String {
            case "turn_context":
                reading.model = text("model") ?? reading.model
                reading.effort = text("effort") ?? reading.effort
            case "event_msg":
                switch text("type") {
                case "task_started":
                    (reading.workingSince, reading.ended, boundary) = (at ?? Date(), nil, true)
                case "task_complete", "turn_aborted":
                    (reading.workingSince, reading.ended, boundary) = (nil, at, true)
                default: break
                }
            case "response_item":
                guard text("type") == "message", let role = text("role"), role == "user" || role == "assistant" else { continue }
                let said = (payload["content"] as? [[String: Any]] ?? [])
                    .filter { ["input_text", "output_text"].contains($0["type"] as? String) }
                    .compactMap { $0["text"] as? String }
                    // The hint a prompt from the phone carried is for Codex alone (#497).
                    .filter { !PhoneHint.isHint($0) && !codexWrote($0) }
                    .joined(separator: "\n")
                guard !said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                reading.chat.append(ClaudeChatMessage(id: (reading.chat.last?.id ?? 0) + 1, role: role == "user" ? .user : .assistant,
                                                      text: String(said.prefix(16_000)), at: at ?? Date(timeIntervalSince1970: 0),
                                                      endsTurn: text("phase") == "final_answer"))
                if reading.chat.count > 100 { reading.chat.removeFirst() }
            default: break
            }
        }
        if cut, !boundary { reading.workingSince = first ?? Date(timeIntervalSince1970: 0) }
        return reading
    }

    /// What Codex itself puts in the person's turn: the folder and shell it
    /// runs in, the project's instructions, the mark of a stopped turn.
    private static func codexWrote(_ text: String) -> Bool {
        let text = text.drop(while: \.isWhitespace)
        return ["<environment_context>", "<user_instructions>", "<turn_aborted>", "<skill>", "<subagent_notification>",
                "# AGENTS.md instructions"].contains { text.hasPrefix($0) }
    }

    // MARK: The row

    /// The chat's row. Whether a turn waits on an approval isn't in the
    /// rollout, so it shows as working, and Orca asks.
    func session(previews: Bool) -> ClaudeSession {
        let project = AgentLogParser.projectName(thread.cwd)
        let since = reading.workingSince ?? reading.ended ?? started
        var session = ClaudeSession(
            id: thread.id, pid: pid, cwd: thread.cwd, project: project, name: project, branch: nil,
            model: reading.model, effort: reading.effort, host: .orcaChat(chat),
            phase: reading.workingSince == nil ? .idle : .generating, phaseSince: since, turnStarted: reading.workingSince,
            lastActive: reading.lastActive ?? started, waitingFor: nil, currentTool: nil, permission: nil,
            timeline: [], subagents: [], tasks: nil, startedAt: started, tokens: AgentTokens(), cost: 0,
            title: nil, lastText: nil, hooked: false, provider: .codex)
        if previews {
            session.chat = reading.chat
            session.title = reading.chat.first { $0.role == .user }?.text.split(separator: "\n").first.map { String($0.prefix(100)) }
            session.lastText = reading.chat.last { $0.role == .assistant }?.text
        }
        return session
    }
}
