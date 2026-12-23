// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import CoreFoundation

/// One event from Gemini CLI, Copilot CLI, Cursor, OpenCode, Pi, Mistral
/// Vibe or Devin CLI, as the island reads it. The hook the island installs wraps what the agent hands it in
/// an envelope naming the agent, the hook and the agent's process:
///
///     {"openbar": "gemini", "hook": "BeforeTool", "pid": 4242, "event": {…}}
///
/// OpenCode's plugin and Pi's extension write the same envelope with an
/// event of their own making (docs/more-session-agents.md). Prompts, replies and tool arguments
/// are kept only as the content policy allows, like Claude Code's.
struct AgentHookEvent: Equatable {
    enum Kind: Equatable {
        case started
        case ended
        /// The person sent a prompt and a turn began; its text with previews.
        case prompt(String?)
        /// The agent is at work, as OpenCode's busy status or Cursor's thoughts say.
        case working
        case toolStarted(ClaudeToolUse)
        /// A tool ended. Tools the agent gives no id are matched by name and input.
        case toolFinished(id: String?, name: String, inputKey: Int?, failed: Bool, started: Date?)
        /// A tool waits for the person's permission. Answerable only where the
        /// island can answer that agent.
        case permission(ClaudePermission)
        /// A permission or question the island answers itself, over the
        /// connection that holds it (Vibe's app-server proxy).
        case heldPermission(ClaudePermission)
        /// The request was answered, in the agent or here.
        case permissionSettled(String?)
        /// A question or other dialog of the agent's waits on the person.
        case question
        /// The agent wrote a reply; with previews.
        case reply(String)
        /// The turn ended; `lastText` is the reply it ended on, with previews.
        case stopped(lastText: String?, failed: Bool)
        /// The turn that just stopped ended on an error, not on the person
        /// (Grok CLI's `StopFailure`); `rateLimited` when a limit was why.
        case failed(rateLimited: Bool)
        case model(String)
        /// What a permission would ask of the tool about to run, kept until
        /// the agent tells it asks (Grok CLI names the tool only before).
        case mayAsk(ClaudePermission)
        case title(String)
        case usage(key: String, tokens: AgentTokens, cost: Double)
        /// Where the person sees the session: Hermes's classic terminal UI
        /// (`cli`), its Ink UI (`tui`) or its app (`desktop`).
        case client(String)
        /// Whether the session runs in its agent's no-ask mode (Grok CLI's
        /// always-approve, #602).
        case noAsk(Bool)
        /// How hard the model thinks, as its session keeps it (Grok CLI).
        case effort(String)
        /// The agent's to-do list as it stands now (Grok CLI).
        case tasks(ClaudeTaskProgress)
    }

    let provider: ClaudeSessionProvider
    /// The agent's own id for the session.
    let sessionID: String
    /// The agent's process, which the hook was started by.
    let pid: Int32
    let cwd: String?
    let date: Date
    let kind: Kind

    /// The id the island lists the session by, apart from every other agent's.
    var id: String { AgentHookEvent.id(provider, sessionID) }

    static func id(_ provider: ClaudeSessionProvider, _ session: String) -> String { "\(provider.rawValue):\(session)" }
}

enum AgentHookMessage {
    /// The envelope's key, which no agent's own payload carries.
    static let key = "openbar"
    /// The config folder's tag or tool id a hook was written for (#236).
    static let viaKey = "via"

    /// What one envelope holds: the events in it, and for a connection that
    /// waits on the island, what it waits for.
    struct Decoded {
        var events: [AgentHookEvent] = []
        /// An OpenCode permission request, answered on the same connection.
        var permission: (session: String, request: String)? = nil
        /// OpenCode's plugin or Pi's extension listening for replies the person types here.
        var listens = false
        /// The folder of the session's own log, where the agent names one (Vibe).
        var transcript: String? = nil
        /// A session Vibe's app-server proxy runs, which then answers its approvals.
        var attached: String? = nil
        /// The events come from the proxy, not from Vibe's hooks.
        var fromProxy = false
        /// The config folder's tag (Codex) or tool id the hook names (#236).
        var via: String? = nil
        /// The input of a question the hook holds, handed back whole with
        /// the answers (ZCode).
        var input: [String: Any]? = nil
        /// Qwen Code's prompt id, which its tools and its stop carry, and
        /// what the event says of the turn (#239).
        var turn: String? = nil
        var qwen: AgentQwen.Turns.Fact? = nil
        /// The reply a Factory Droid `Stop` names, read from its transcript
        /// with previews on (#242).
        var replyID: String? = nil
        /// The question or plan a CodeBuddy note says its dialog asks, read
        /// from the session's transcript by the service (#319).
        var dialogTool: String? = nil
        /// The question or plan review MiniMax waits on, by its own id (#320).
        var waitID: String? = nil
        /// The rules a Qoder permission request suggests, which Always adds (#318).
        var suggestions: Any? = nil
        /// The agent's version, where its hook names it (Copilot CLI's
        /// `COPILOT_CLI_BINARY_VERSION`, #417; OpenCode 2's plugin, #424).
        var version: String? = nil
        let provider: ClaudeSessionProvider
        let pid: Int32
    }

    /// Whether the input is an envelope from another agent, told cheaply.
    static func isEnvelope(_ data: Data) -> Bool {
        AgentLogParser.contains(data, #""openbar":"#)
    }

    /// Whether the hook waits for the island's answer: an OpenCode, ZCode or
    /// Qwen Code permission, or OpenCode's plugin or Pi's extension
    /// listening. Every other hook is let go at once.
    static func waits(_ data: Data) -> Bool {
        guard isEnvelope(data), AgentLogParser.contains(data, "\"opencode\"") || AgentLogParser.contains(data, "\"pi\"")
            || AgentLogParser.contains(data, "\"openclaw\"") || AgentLogParser.contains(data, "\"amp\"")
            || AgentLogParser.contains(data, "\"deepseek\"") || AgentLogParser.contains(data, "\"mimo\"")
            || AgentLogParser.contains(data, "\"proxy\"") || AgentLogParser.contains(data, "\"zcode\"")
            || AgentLogParser.contains(data, "\"qwen\"") || AgentLogParser.contains(data, "\"kiro\"")
            || AgentLogParser.contains(data, "\"codebuddy\"") || AgentLogParser.contains(data, "\"commandcode\"") || AgentLogParser.contains(data, "\"minimax\"")
            || AgentLogParser.contains(data, "\"ohmypi\"")
            || AgentLogParser.contains(data, "\"qoder\"") || AgentLogParser.contains(data, "\"kilo\"") || AgentLogParser.contains(data, "\"traecli\"")
        else { return false }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let name = json[key] as? String, let provider = ClaudeSessionProvider(rawValue: name),
              let event = json["event"] as? [String: Any] else { return false }
        let kind = event["kind"] as? String
        // Vibe's proxy holds the connection of an approval or a question, which the island answers.
        if provider == .vibe { return json["hook"] as? String == "proxy" && (kind == "approval" || kind == "question") }
        // ZCode's permission hook prints the island's answer.
        if provider == .zcode { return json["hook"] as? String == "PermissionRequest" }
        // So does Qwen Code's, but for a question or a plan, which only its own dialog takes.
        if provider == .qwen {
            return json["hook"] as? String == "PermissionRequest"
                && !AgentQwen.askedInQwen.contains(event["tool_name"] as? String ?? "")
        }
        // So does Kiro CLI's: Kiro shows its dialog only once the hook answered nothing.
        if provider == .kiro { return json["hook"] as? String == "PermissionRequest" }
        // So does CodeBuddy Code's: it asks in its dialog only once the hook answered nothing (#319).
        if provider == .codebuddy { return json["hook"] as? String == "PermissionRequest" }
        // So does MiniMax's, which it gives ten seconds (#320).
        if provider == .minimax { return json["hook"] as? String == "PermissionRequest" }
        // So does Qoder's, whose dialog is up meanwhile, as ZCode's (#318).
        if provider == .qoder { return json["hook"] as? String == "PermissionRequest" }
        // So does TRAE CLI's: it asks in its dialog only once the hook answered nothing (#317).
        if provider == .traecli { return json["hook"] as? String == "PermissionRequest" }
        guard provider.reportsThroughPlugin else { return false }
        // DeepSeek Harness's, MiMo Code's and Kilo Code's plugins and Command Code's mod hold their questions open too (#321, #322, #324, #315).
        return kind == "listen" || (provider.pluginWaitsForAnswers && kind == "permission")
            || (provider.pluginAsksQuestions && kind == "ask")
    }

    static func decode(_ data: Data, now: Date, policy: ClaudeContentPolicy) -> Decoded? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let name = json[key] as? String, let provider = ClaudeSessionProvider(rawValue: name),
              let event = json["event"] as? [String: Any] else { return nil }
        let via = (json[viaKey] as? String).flatMap { AgentHookInstaller.isTag($0) ? $0 : nil }
        // Codex and the tools added by hand are heard only through hooks naming their folder or tool.
        guard provider.reportsThroughHooks || ((provider == .codex || provider == .custom) && via != nil) else { return nil }
        let pid = Int32(clamping: (json["pid"] as? NSNumber)?.int64Value ?? 0)
        let hook = json["hook"] as? String ?? event["hook_event_name"] as? String ?? ""
        var decoded = Decoded(provider: provider, pid: pid)
        decoded.via = via
        decoded.version = (json["version"] as? String).flatMap { $0.isEmpty || $0.count > 40 ? nil : $0 }
        switch provider {
        case .gemini:
            decoded.events = gemini(hook, event, pid: pid, now: now, policy: policy)
            // Its log tells when a dialog was turned down, which no hook does (#417).
            decoded.transcript = text(event, "transcript_path")
        case .copilot: decoded.events = copilot(hook, event, pid: pid, now: now, policy: policy)
        case .cursor: decoded.events = cursor(hook, event, pid: pid, now: now, policy: policy)
        case .opencode, .pi, .openclaw, .amp, .deepseek, .commandcode, .mimo, .ohmypi, .kilo:
            plugin(provider, event, pid: pid, now: now, policy: policy, into: &decoded)
            // OpenCode 2's sessions live in its background server (#424).
            if provider == .opencode, AgentOpenCodePlugin.servedBy(decoded.version) {
                decoded.events = decoded.events.flatMap { event -> [AgentHookEvent] in
                    if case .ended = event.kind { return [event] }
                    let served = AgentHookEvent(provider: event.provider, sessionID: event.sessionID, pid: event.pid,
                                                cwd: event.cwd, date: event.date,
                                                kind: .client(AgentOpenCodePlugin.serverClient))
                    return [served, event]
                }
            }
        case .vibe:
            if hook == "proxy" {
                vibeProxy(event, pid: pid, now: now, policy: policy, into: &decoded)
            } else {
                decoded.events = vibe(hook, event, pid: pid, now: now, policy: policy)
                decoded.transcript = text(event, "transcript_path")
            }
        case .devin: decoded.events = claudeStyle(.devin, hook, event, pid: pid, now: now, policy: policy)
        case .codex, .custom:
            guard let via else { return nil }
            decoded.events = claudeStyle(provider, hook, event, pid: pid, now: now, policy: policy, via: via)
        case .antigravity:
            decoded.events = antigravity(hook, event, pid: pid, now: now, policy: policy)
            decoded.transcript = text(event, "transcriptPath")
        case .grok:
            decoded.events = grok(hook, event, pid: pid, now: now, policy: policy)
            decoded.transcript = text(event, "transcriptPath")
        case .zcode: zcode(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        case .hermes: decoded.events = hermes(hook, event, pid: pid, now: now, policy: policy)
        case .qwen: qwen(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        case .droid: droid(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        case .kimi: kimi(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        case .kiro: kiro(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        case .codebuddy: codebuddy(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        case .minimax: minimax(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        case .qoder: qoder(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        case .trae: decoded.events = trae(hook, event, pid: pid, now: now, policy: policy)
        case .traecli: traecli(hook, event, pid: pid, now: now, policy: policy, into: &decoded)
        // Cline is read from its own store, never through a hook (#241).
        case .claude, .cline, .goose, .aider: return nil
        }
        return decoded
    }

    // MARK: Gemini CLI

    /// Gemini CLI's hooks (docs/hooks/reference.md in its package). Its
    /// `Notification` comes as its permission dialog opens; the island
    /// answers that dialog with its keys (AgentTerminalApprovals, #417).
    private static func gemini(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                               policy: ClaudeContentPolicy) -> [AgentHookEvent] {
        guard let session = text(json, "session_id") else { return [] }
        let cwd = text(json, "cwd")
        let date = timestamp(json["timestamp"]) ?? now
        func event(_ kind: AgentHookEvent.Kind) -> [AgentHookEvent] {
            [AgentHookEvent(provider: .gemini, sessionID: session, pid: pid, cwd: cwd, date: date, kind: kind)]
        }
        let tool = AgentHookTools.name(.gemini, json["tool_name"] as? String ?? "")
        let input = arguments(json["tool_input"])
        switch hook {
        case "SessionStart": return event(.started)
        case "SessionEnd": return event(.ended)
        case "BeforeAgent": return event(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "AfterAgent":
            // Gemini CLI writes this when the turn ended with no text, as on an error.
            let reply = preview(json["prompt_response"]).flatMap { $0 == "[no response text]" ? nil : $0 }
            return event(.stopped(lastText: policy.previews ? reply : nil, failed: false))
        case "BeforeTool":
            return event(.toolStarted(toolUse(tool, input: input, at: date, policy: policy)))
        case "AfterTool":
            let response = json["tool_response"] as? [String: Any]
            let failed = response.map { $0["error"] != nil && !($0["error"] is NSNull) } ?? false
            // The tool ran: its dialog, if any, was answered, here or in Gemini (#417).
            return event(.permissionSettled(nil)) + event(.toolFinished(id: nil, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                                       failed: failed, started: nil))
        case "Notification" where json["notification_type"] as? String == "ToolPermission":
            let details = json["details"] as? [String: Any] ?? [:]
            let asked = AgentHookTools.name(.gemini, (details["toolName"] as? String) ?? (details["type"] as? String) ?? "")
            // The command, file or address the dialog names is what the
            // person allows, whole, so the card can allow it (#417); its
            // message alone is only a summary, which only Deny answers.
            let urls = (details["urls"] as? [String])?.filter { !$0.isEmpty }.joined(separator: "\n")
            let subject = [details["command"], details["filePath"], details["fileName"], details["url"], urls]
                .compactMap { ($0 as? String).flatMap { $0.isEmpty ? nil : $0 } }.first
            let detail = subject ?? (json["message"] as? String) ?? ""
            let content = PermissionContent(full: detail, complete: subject != nil, originalLength: detail.unicodeScalars.count)
            return event(.permission(ClaudePermission(
                requestID: UUID().uuidString, tool: asked.isEmpty ? "Tool" : asked,
                summary: ClaudeToolSummary.clip(detail.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""),
                detail: content.preview, content: content, offersAlways: AgentTerminalApprovals.geminiOffersAlways(details),
                since: date, diffs: ClaudeFileDiffs.gemini(details))))
        default: return []
        }
    }

    // MARK: Copilot CLI

    /// Copilot CLI's camelCase hooks (docs.github.com, CLI hooks reference).
    /// A permission is told in two steps, as Grok CLI's: the tool's
    /// `preToolUse`, then a `permission_prompt` notification as its dialog
    /// opens, which names no tool; the island answers that dialog with its
    /// keys (AgentTerminalApprovals, #417).
    private static func copilot(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                                policy: ClaudeContentPolicy) -> [AgentHookEvent] {
        guard let session = text(json, "sessionId") ?? text(json, "session_id") else { return [] }
        let cwd = text(json, "cwd")
        let date = timestamp(json["timestamp"]) ?? now
        func event(_ kind: AgentHookEvent.Kind) -> [AgentHookEvent] {
            [AgentHookEvent(provider: .copilot, sessionID: session, pid: pid, cwd: cwd, date: date, kind: kind)]
        }
        let tool = AgentHookTools.name(.copilot, json["toolName"] as? String ?? "")
        let input = arguments(json["toolArgs"])
        switch hook {
        case "sessionStart": return event(.started)
        case "sessionEnd": return event(.ended)
        case "userPromptSubmitted": return event(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "preToolUse":
            // Its PowerShell (on Windows) reads as a shell command, as Bash does.
            var asked = grokAsk(tool == "PowerShell" ? "Bash" : tool, input: copilotArguments(input), cwd: cwd, at: date)
            if tool == "PowerShell" {
                asked = ClaudePermission(requestID: asked.requestID, tool: tool, summary: asked.summary, detail: asked.detail,
                                         content: asked.content, offersAlways: false, since: asked.since)
                    .renewing(from: asked)
            }
            // The key its tool's own run is matched by.
            asked.inputKey = ClaudeToolSummary.inputKey(name: tool, input: input)
            return event(.toolStarted(toolUse(tool, input: input, at: date, policy: policy))) + event(.mayAsk(asked))
        case "postToolUse", "postToolUseFailure":
            let result = (json["toolResult"] as? [String: Any])?["resultType"] as? String
            // The tool ran or failed: its dialog, if any, was answered, here or in Copilot (#417).
            return event(.permissionSettled(nil)) + event(.toolFinished(id: nil, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                                       failed: hook == "postToolUseFailure" || (result != nil && result != "success"),
                                       started: nil))
        case "agentStop": return event(.stopped(lastText: nil, failed: false))
        case "errorOccurred" where json["recoverable"] as? Bool == false:
            return event(.stopped(lastText: nil, failed: true))
        case "notification":
            switch json["notification_type"] as? String {
            case "permission_prompt":
                // Filled in from the tool the session's last preToolUse named; its message where none did.
                let message = [json["message"], json["title"]].compactMap { ($0 as? String).flatMap { $0.isEmpty ? nil : $0 } }
                    .first ?? ""
                return event(.permission(ClaudePermission(
                    requestID: UUID().uuidString, tool: "", summary: ClaudeToolSummary.clip(message),
                    detail: message, offersAlways: false, since: date)))
            case "elicitation_dialog": return event(.question)
            default: return []
            }
        default: return []
        }
    }

    /// Copilot's file tools under Claude Code's argument names, so a
    /// request and its diff read as Claude Code's: `path`, `old_str`,
    /// `new_str`, `file_text`.
    static func copilotArguments(_ input: [String: Any]) -> [String: Any] {
        var claude = input
        for (theirs, ours) in [("path", "file_path"), ("old_str", "old_string"), ("new_str", "new_string"), ("file_text", "content")]
        where claude[ours] == nil {
            if let value = input[theirs] { claude[ours] = value }
        }
        return claude
    }

    // MARK: Cursor

    /// Cursor's hooks, in the app and in `cursor-agent` (cursor.com/docs/agent/hooks).
    /// Only hooks that ask nothing of their answer are installed, so Cursor's
    /// approvals stay in Cursor and none is ever held up by the island.
    private static func cursor(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                               policy: ClaudeContentPolicy) -> [AgentHookEvent] {
        guard let session = text(json, "conversation_id") ?? text(json, "session_id") else { return [] }
        let cwd = (json["workspace_roots"] as? [String])?.first(where: { !$0.isEmpty }) ?? text(json, "cwd")
        let date = now
        var events: [AgentHookEvent] = []
        func add(_ kind: AgentHookEvent.Kind) {
            events.append(AgentHookEvent(provider: .cursor, sessionID: session, pid: pid, cwd: cwd, date: date, kind: kind))
        }
        if let model = text(json, "model") { add(.model(model)) }
        let tool = AgentHookTools.name(.cursor, json["tool_name"] as? String ?? "")
        switch hook {
        case "sessionStart": add(.started)
        case "sessionEnd": add(.ended)
        case "beforeSubmitPrompt": add(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "afterAgentThought": add(.working)
        case "afterAgentResponse":
            if policy.previews, let text = preview(json["text"]) { add(.reply(text)) } else { add(.working) }
        case "postToolUse", "postToolUseFailure":
            let input = arguments(json["tool_input"])
            let seconds = (json["duration"] as? NSNumber).map { $0.doubleValue / 1000 }
            var use = toolUse(tool, input: input, at: seconds.map { date.addingTimeInterval(-$0) } ?? date, policy: policy)
            use.finished = date
            use.failed = hook == "postToolUseFailure"
            add(.toolFinished(id: text(json, "tool_use_id"), name: tool, inputKey: use.inputKey,
                              failed: use.failed, started: use.started))
        case "stop": add(.stopped(lastText: nil, failed: (json["status"] as? String).map { $0 != "completed" } ?? false))
        default: break
        }
        return events
    }

    // MARK: Mistral Vibe

    /// Mistral Vibe's hooks.toml hooks (its bundled `vibe` skill, "Hooks").
    /// A notification only tells of an approval or a question, answered in
    /// Vibe; the end of the person's turn is heard from it too.
    private static func vibe(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                             policy: ClaudeContentPolicy) -> [AgentHookEvent] {
        guard let session = text(json, "session_id") else { return [] }
        // A subagent's hooks name the session it works for; its tools are the parent's.
        if text(json, "parent_session_id") != nil { return [] }
        let cwd = text(json, "cwd")
        var events: [AgentHookEvent] = []
        func add(_ kind: AgentHookEvent.Kind) {
            events.append(AgentHookEvent(provider: .vibe, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        let raw = json["tool_name"] as? String ?? ""
        let tool = AgentHookTools.name(.vibe, raw)
        let input = arguments(json["tool_input"])
        switch hook {
        case "session_start":
            add(.started)
            if let model = text(json, "model") { add(.model(model)) }
        case "session_end": add(.ended)
        case "pre_agent": add(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "pre_tool":
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let id = text(json, "tool_call_id") {
                use = use.with(id: id, started: now)
            }
            add(.toolStarted(use))
        case "post_tool":
            add(.toolFinished(id: text(json, "tool_call_id"), name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: json["tool_status"] as? String == "failure", started: nil))
        case "notification":
            switch json["notification_type"] as? String {
            case "approval_requested":
                let asked = AgentHookTools.name(.vibe, json["tool_name"] as? String ?? "")
                let message = text(json, "message") ?? ""
                add(.permission(ClaudePermission(
                    requestID: UUID().uuidString, tool: asked.isEmpty ? "Tool" : asked,
                    summary: ClaudeToolSummary.clip(message), detail: message, offersAlways: false, since: now)))
            case "question_asked": add(.question)
            case "turn_completed": add(.stopped(lastText: nil, failed: false))
            case "turn_failed": add(.stopped(lastText: nil, failed: true))
            default: break
            }
        default: break
        }
        return events
    }

    // MARK: Mistral Vibe's app-server proxy

    /// What the proxy a New session runs Vibe's server through tells the
    /// island (`VibeProxy`): a session it serves, an approval or question the
    /// island can answer, and one answered elsewhere.
    private static func vibeProxy(_ json: [String: Any], pid: Int32, now: Date, policy: ClaudeContentPolicy,
                                  into decoded: inout Decoded) {
        decoded.fromProxy = true
        guard let session = text(json, "session"), let request = text(json, "request") ?? (json["kind"] as? String == "attach" ? "" : nil)
        else { return }
        let cwd = text(json, "cwd")
        // The proxy's pid is not the agent's: the hooks name that.
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .vibe, sessionID: session, pid: 0, cwd: cwd, date: now, kind: kind))
        }
        switch json["kind"] as? String {
        case "attach":
            decoded.attached = session
        case "settled":
            add(.permissionSettled(request))
        case "approval":
            let raw = json["tool"] as? String ?? ""
            let tool = AgentHookTools.name(.vibe, raw)
            let input = (json["input"] as? [String: Any]) ?? [:]
            let detail = [input["command"], input["file_path"], input["path"], input["url"]]
                .compactMap { ($0 as? String).flatMap { $0.isEmpty ? nil : $0 } }.first
                ?? (input.isEmpty ? "" : ClaudeToolSummary.arguments(input))
            decoded.permission = (session, request)
            let content = PermissionContent(full: detail, complete: true, originalLength: detail.unicodeScalars.count)
            add(.heldPermission(ClaudePermission(
                requestID: request, tool: tool.isEmpty ? "Tool" : tool,
                summary: ClaudeToolSummary.clip(detail.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""),
                detail: content.preview, content: content, offersAlways: json["always"] as? Bool ?? false, since: now)))
        case "question":
            let questions = (json["questions"] as? [[String: Any]] ?? []).compactMap { item -> ClaudeQuestion? in
                guard let asked = item["question"] as? String, !asked.isEmpty else { return nil }
                let options = (item["options"] as? [[String: Any]] ?? []).compactMap { option -> ClaudeQuestion.Option? in
                    guard let label = option["label"] as? String, !label.isEmpty else { return nil }
                    return ClaudeQuestion.Option(label: label, description: (option["description"] as? String).flatMap { $0.isEmpty ? nil : $0 })
                }
                return ClaudeQuestion(question: asked, header: (item["header"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                      options: options, multiSelect: item["multiSelect"] as? Bool ?? false)
            }
            guard !questions.isEmpty else { return }
            decoded.permission = (session, request)
            add(.heldPermission(ClaudePermission(
                requestID: request, tool: ClaudeQuestion.tool, summary: ClaudeToolSummary.clip(questions[0].question),
                offersAlways: false, since: now, questions: questions)))
        default: break
        }
    }

    /// What the proxy passes on to Vibe for the person's decision on a request.
    static func vibeReply(_ decision: ClaudeHookMessage.Decision, questions: [ClaudeQuestion] = []) -> Data? {
        let reply: [String: Any]
        switch decision {
        case .allow, .approvePlan: reply = ["decision": "approve"]
        case .allowAlways: reply = ["decision": "approve_for_session"]
        case .deny:
            reply = questions.isEmpty ? ["decision": "deny", "feedback": ClaudeHookMessage.denyMessage] : ["cancelled": true]
        case .answer(let answers):
            let given = questions.compactMap { question -> [String: Any]? in
                guard let picked = answers[question.question], !picked.isEmpty else { return nil }
                let text = picked.joined(separator: ", ")
                let listed = Set(question.options.map(\.label))
                return ["question": question.question, "answer": text, "isOther": !picked.allSatisfy(listed.contains)]
            }
            guard !given.isEmpty, given.count == questions.count else { return nil }
            reply = ["answers": given]
        }
        return try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys])
    }

    // MARK: Devin CLI

    /// Hooks in Claude Code's format: Devin CLI's (docs.devin.ai, "Lifecycle
    /// Hooks"), whose payloads carry no folder (the island reads the
    /// agent's), and those the Hooks page writes for a second Codex home or a
    /// tool added by hand (#236), whose session ids carry `via` so they stay
    /// apart from Codex's server and from each other. A permission is heard
    /// and answered in the agent.
    private static func claudeStyle(_ provider: ClaudeSessionProvider, _ hook: String, _ json: [String: Any], pid: Int32,
                                    now: Date, policy: ClaudeContentPolicy, via: String? = nil) -> [AgentHookEvent] {
        guard let own = text(json, "session_id") else { return [] }
        let session = via.map { "\($0):\(own)" } ?? own
        let cwd = text(json, "cwd")
        var events: [AgentHookEvent] = []
        func add(_ kind: AgentHookEvent.Kind) {
            events.append(AgentHookEvent(provider: provider, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        let raw = json["tool_name"] as? String ?? ""
        let tool = AgentHookTools.name(provider, raw)
        let input = arguments(json["tool_input"])
        switch hook {
        case "SessionStart": add(.started)
        case "SessionEnd": add(.ended)
        case "UserPromptSubmit": add(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "PreToolUse":
            // Devin's question to the person is a tool of its own.
            if raw == "ask_user_question" { add(.question) } else { add(.toolStarted(toolUse(tool, input: input, at: now, policy: policy))) }
        case "PostToolUse":
            if raw == "ask_user_question" { add(.permissionSettled(nil)); break }
            let response = json["tool_response"] as? [String: Any]
            add(.toolFinished(id: nil, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: response?["success"] as? Bool == false, started: nil))
        case "PermissionRequest":
            let detail = [input["command"], input["file_path"], input["path"], input["url"]]
                .compactMap { ($0 as? String).flatMap { $0.isEmpty ? nil : $0 } }.first
                ?? (input.isEmpty ? "" : ClaudeToolSummary.arguments(input))
            add(.permission(ClaudePermission(
                requestID: UUID().uuidString, tool: tool.isEmpty ? "Tool" : tool,
                summary: ClaudeToolSummary.clip(detail.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""),
                detail: detail, offersAlways: false, since: now)))
        case "PostToolUseFailure":
            add(.toolFinished(id: nil, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: true, started: nil))
        case "Stop":
            let last = policy.previews ? preview(json["last_assistant_message"]) : nil
            add(.stopped(lastText: last, failed: false))
        default: break
        }
        if provider != .devin, let model = text(json, "model") { add(.model(model)) }
        return events
    }

    // MARK: ZCode

    /// ZCode's hooks (zcode.z.ai/en/docs/hooks), in Claude Code's format
    /// with camelCase copies beside. Its permission hook runs while ZCode's
    /// own prompt is up: the island's answer, printed by the hook, wins if it
    /// comes first, and ZCode stops the hook when the person answers there.
    /// A question is a permission for `AskUserQuestion`, answered with the
    /// question's input and the answers in it. It has no hook at its end:
    /// a session goes when its process does.
    private static func zcode(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                              policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") ?? text(json, "sessionId") else { return }
        let cwd = text(json, "cwd")
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .zcode, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        let tool = AgentHookTools.name(.zcode, json["tool_name"] as? String ?? json["toolName"] as? String ?? "")
        let input = arguments(json["tool_input"] ?? json["toolInput"])
        let call = text(json, "tool_use_id") ?? text(json, "toolCallId")
        let asks = tool == ClaudeQuestion.tool
        let event = text(json, "hook_event_name") ?? text(json, "hookEventName") ?? hook
        switch event {
        case "SessionStart":
            add(.started)
            if let model = zcodeModel(text(json, "model")) { add(.model(model)) }
        case "UserPromptSubmit": add(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "PreToolUse":
            // A question is told by its permission request.
            if asks { break }
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "PermissionRequest":
            let request = call ?? text(json, "requestId") ?? UUID().uuidString
            let questions = asks ? ClaudeQuestion.questions(in: input) ?? [] : []
            // A question the island can't show is answered in ZCode.
            if asks && questions.isEmpty { add(.question); break }
            decoded.permission = (session, request)
            if !questions.isEmpty { decoded.input = input }
            // ZCode's tools take Claude Code's names and arguments, so the
            // request reads as Claude Code's, whatever the previews.
            let full = ClaudeToolSummary.permissionDetail(name: tool, input: input)
            let content = PermissionContent(full: full, complete: tool != "Bash" || (input["command"] as? String).map { !$0.isEmpty } == true,
                                            originalLength: full.unicodeScalars.count)
            add(.heldPermission(ClaudePermission(
                requestID: request, tool: tool.isEmpty ? "Tool" : tool,
                summary: questions.first.map { ClaudeToolSummary.clip($0.question) } ?? ClaudeToolSummary.summary(name: tool, input: input),
                detail: content.preview, content: content, offersAlways: false, since: now,
                inputKey: ClaudeToolSummary.inputKey(name: tool, input: input), questions: questions,
                diffs: ClaudeFileDiffs.diffs(tool: tool, input: input, cwd: cwd))))
        case "PostToolUse", "PostToolUseFailure":
            // The tool ran or failed: its request, if any, was answered, here or in ZCode.
            add(.permissionSettled(call))
            if asks { break }
            add(.toolFinished(id: call, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: event == "PostToolUseFailure", started: nil))
        case "Stop":
            add(.stopped(lastText: policy.previews ? preview(json["last_assistant_message"] ?? json["responseText"]) : nil,
                         failed: false))
        default: break
        }
    }

    /// What a ZCode session's folder is called. A task started in ZCode's
    /// app without a project runs in a folder of the app's own,
    /// `~/.zcode/workspace/default` or `draft-<id>`, named for nobody.
    static func zcodeProject(_ cwd: String) -> String {
        let parts = cwd.split(separator: "/")
        if parts.count >= 3, parts[parts.count - 3] == ".zcode", parts[parts.count - 2] == "workspace" { return zcodeTask }
        return AgentLogParser.projectName(cwd)
    }
    static let zcodeTask = "ZCode task"

    /// The model ZCode names as `provider/model`, without the provider.
    static func zcodeModel(_ named: String?) -> String? {
        guard let named, !named.isEmpty else { return nil }
        guard let slash = named.firstIndex(of: "/") else { return named }
        let model = named[named.index(after: slash)...]
        return model.isEmpty ? nil : String(model)
    }

    /// What ZCode's permission hook prints for the person's decision, as
    /// Claude Code's does. Answers go back in the question's own input, each
    /// as one text, as ZCode keeps them; a skipped question is a deny.
    static func zcodeReply(_ decision: ClaudeHookMessage.Decision, input: [String: Any]? = nil) -> Data? {
        let body: [String: Any]
        switch decision {
        case .allow, .allowAlways, .approvePlan: body = ["behavior": "allow"]
        case .deny: body = ["behavior": "deny", "message": input != nil ? ClaudeHookMessage.skipMessage : ClaudeHookMessage.denyMessage]
        case .answer(let answers):
            guard var updated = input else { return nil }
            updated["answers"] = answers.mapValues { $0.joined(separator: ", ") }
            body = ["behavior": "allow", "updatedInput": updated]
        }
        let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": body]]
        return try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])
    }

    // MARK: Qwen Code

    /// Qwen Code's hooks (docs/users/features/hooks.md in its repository),
    /// in Claude Code's format. Its permission hook runs before its dialog
    /// shows: a tool's request is held for the island, a question's or a
    /// plan's is let go and answered in its dialog, by keys where the
    /// terminal takes them. A turn the person cancels with Escape ends with
    /// `idle_prompt` and no `Stop`; `AgentQwen.Turns` tells which
    /// `idle_prompt` ends one.
    private static func qwen(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                             policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") else { return }
        let cwd = text(json, "cwd")
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .qwen, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        decoded.turn = text(json, "prompt_id")
        decoded.transcript = text(json, "transcript_path")
        let raw = json["tool_name"] as? String ?? ""
        let tool = AgentHookTools.name(.qwen, raw)
        let input = arguments(json["tool_input"])
        let call = text(json, "tool_use_id") ?? text(json, "tool_call_id")
        let inQwen = AgentQwen.askedInQwen.contains(raw)
        switch text(json, "hook_event_name") ?? hook {
        case "SessionStart":
            add(.started)
            if let model = text(json, "model") { add(.model(model)) }
        case "SessionEnd":
            add(.ended)
        case "UserPromptSubmit":
            // The same prompt goes on after each tool, with no text of its own.
            guard let prompt = json["prompt"] as? String, !prompt.isEmpty else { return }
            decoded.qwen = .prompt
            add(.prompt(policy.previews ? preview(prompt) : nil))
        case "PreToolUse":
            decoded.qwen = .tool
            // A question or a plan is told by its permission request.
            if inQwen { break }
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "PermissionRequest":
            decoded.qwen = .asked
            let questions = raw == AgentQwen.questionTool ? ClaudeQuestion.questions(in: input) ?? [] : []
            // A question the island can't show is answered in Qwen Code.
            if raw == AgentQwen.questionTool && questions.isEmpty { add(.question); break }
            let request = UUID().uuidString
            // Qwen Code's tools take Claude Code's arguments, so the request
            // reads as Claude Code's, whatever the previews.
            let full = ClaudeToolSummary.permissionDetail(name: tool, input: input)
            let content = PermissionContent(full: full, complete: tool != "Bash" || (input["command"] as? String).map { !$0.isEmpty } == true,
                                            originalLength: full.unicodeScalars.count)
            var permission = ClaudePermission(
                requestID: request, tool: tool.isEmpty ? "Tool" : tool,
                summary: questions.first.map { ClaudeToolSummary.clip($0.question) } ?? ClaudeToolSummary.summary(name: tool, input: input),
                detail: content.preview, content: content, offersAlways: false, since: now,
                inputKey: ClaudeToolSummary.inputKey(name: tool, input: input), questions: questions,
                diffs: ClaudeFileDiffs.diffs(tool: tool, input: input, cwd: cwd))
            if raw == AgentQwen.planTool { permission.planModes = AgentQwen.planModes }
            if inQwen {
                add(.permission(permission))
            } else {
                decoded.permission = (session, request)
                add(.heldPermission(permission))
            }
        case "PostToolUse", "PostToolUseFailure":
            decoded.qwen = .tool
            // The tool ran or failed: its request, if any, was answered, here or in Qwen Code.
            add(.permissionSettled(nil))
            if inQwen { break }
            add(.toolFinished(id: call, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: text(json, "hook_event_name") == "PostToolUseFailure", started: nil))
        case "Notification":
            switch text(json, "notification_type") {
            case "idle_prompt":
                decoded.qwen = .idle
                add(.stopped(lastText: nil, failed: false))
            case "permission_prompt":
                // Qwen Code's own dialog is up: one the island let go, or one it shows a card for.
                decoded.qwen = .asked
                add(.question)
            default: break
            }
        case "Stop", "StopFailure":
            decoded.qwen = .stopped
            let failed = (text(json, "hook_event_name") ?? hook) == "StopFailure"
            add(.stopped(lastText: policy.previews ? preview(json["last_assistant_message"]) : nil, failed: failed))
        default: break
        }
    }

    // MARK: CodeBuddy

    /// CodeBuddy's hooks, in Claude Code's format with Claude Code's tools,
    /// from CodeBuddy Code and its agent in an editor alike (the CodeBuddy
    /// IDE, or CodeBuddy's VS Code and JetBrains plugins), which `client`
    /// tells apart: `CLI`, or the editor's kind. A tool's permission hook runs before CodeBuddy Code's dialog
    /// shows and is held for the island; a question or a plan is only told
    /// by a `permission_prompt` note, and read from the transcript
    /// (`AgentCodeBuddy`). Its own tools' hooks come once they were answered.
    private static func codebuddy(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                                  policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") else { return }
        // The IDE's tool hooks name its extension host's folder, the root: no folder at all.
        let cwd = text(json, "cwd").flatMap { $0 == "/" ? nil : $0 }
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .codebuddy, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        decoded.transcript = text(json, "transcript_path")
        let client = text(json, "client")
        if let client { add(.client(client)) }
        let raw = json["tool_name"] as? String ?? ""
        let input = arguments(json["tool_input"])
        let call = text(json, "tool_use_id") ?? text(json, "call_id")
        let inDialog = AgentCodeBuddy.askedInDialog.contains(raw)
        let editor = client != nil && client != AgentCodeBuddy.cliClient
        let event = text(json, "hook_event_name") ?? hook
        // The IDE's question: shown and returned at once, then answered in the IDE as the next prompt.
        if editor, AgentCodeBuddy.ideQuestionTools.contains(raw), event == "PreToolUse" || event == "PostToolUse" {
            add(.question)
            return
        }
        switch event {
        case "SessionStart":
            add(.started)
            if let model = text(json, "model") { add(.model(AgentCodeBuddy.modelName(model))) }
        case "SessionEnd":
            add(.ended)
        case "UserPromptSubmit":
            guard let prompt = json["prompt"] as? String, !prompt.isEmpty else { return }
            add(.prompt(policy.previews ? preview(prompt) : nil))
            if let model = text(json, "model") { add(.model(AgentCodeBuddy.modelName(model))) }
        case "PreToolUse":
            // A question or a plan was answered already: its card went with it.
            if inDialog { break }
            var use = toolUse(raw, input: input, at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "PermissionRequest":
            guard !inDialog else { break }
            let request = UUID().uuidString
            // Claude Code's tools: the request reads as Claude Code's, whatever the previews.
            let full = ClaudeToolSummary.permissionDetail(name: raw, input: input)
            let content = PermissionContent(full: full, complete: raw != "Bash" || (input["command"] as? String).map { !$0.isEmpty } == true,
                                            originalLength: full.unicodeScalars.count)
            let permission = ClaudePermission(
                requestID: request, tool: raw.isEmpty ? "Tool" : raw,
                summary: ClaudeToolSummary.summary(name: raw, input: input),
                detail: content.preview, content: content, offersAlways: false, since: now,
                inputKey: ClaudeToolSummary.inputKey(name: raw, input: input),
                diffs: ClaudeFileDiffs.diffs(tool: raw, input: input, cwd: cwd))
            decoded.permission = (session, request)
            add(.heldPermission(permission))
        case "PostToolUse", "PostToolUseFailure":
            // The tool ran or failed: its request, if any, was answered, here or in CodeBuddy.
            add(.permissionSettled(nil))
            if inDialog { break }
            add(.toolFinished(id: call, name: raw, inputKey: ClaudeToolSummary.inputKey(name: raw, input: input),
                              failed: event == "PostToolUseFailure", started: nil))
        case "Notification":
            guard text(json, "notification_type") == "permission_prompt" else { break }
            // CodeBuddy Code's own dialog is up: a question or plan the
            // island reads from the transcript, or a tool's the island let
            // go. The IDE's is answered in the IDE.
            if let tool = AgentCodeBuddy.notedTool(text(json, "message")), AgentCodeBuddy.askedInDialog.contains(tool),
               client == nil || client == AgentCodeBuddy.cliClient {
                decoded.dialogTool = tool
            }
            add(.question)
        case "Stop", "StopFailure":
            add(.stopped(lastText: policy.previews ? preview(json["last_assistant_message"]) : nil, failed: event == "StopFailure"))
        default: break
        }
    }

    // MARK: MiniMax Code CLI

    /// MiniMax Code CLI's hooks, in Claude Code's format with MiniMax's own
    /// tools. A tool's permission hook runs before MiniMax's dialog shows and
    /// is held for the island. A question (`ask_user`) and a plan review
    /// (`ExitPlanMode`) run no permission hook: both their tool hooks come at
    /// once, the result saying MiniMax waits on the person and naming the
    /// request, and `Stop` follows while its dialog is up. With programmatic
    /// tool calls on, `run_code` runs the tools a program calls, and each of
    /// those has hooks of its own: only those are listed.
    private static func minimax(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                                policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") else { return }
        let cwd = text(json, "cwd")
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .minimax, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        let raw = json["tool_name"] as? String ?? ""
        let tool = AgentHookTools.name(.minimax, raw)
        let input = AgentMiniMax.claudeInput(raw, arguments(json["tool_input"]))
        let call = text(json, "tool_use_id")
        let event = text(json, "hook_event_name") ?? hook
        let dialog = raw == AgentMiniMax.questionTool || raw == AgentMiniMax.planTool
        switch event {
        case "SessionStart":
            add(.started)
            if let model = text(json, "model") { add(.model(model)) }
        case "SessionEnd":
            add(.ended)
        case "UserPromptSubmit":
            guard let prompt = json["prompt"] as? String, !prompt.isEmpty else { return }
            add(.prompt(policy.previews ? preview(prompt) : nil))
            if let model = text(json, "model") { add(.model(model)) }
        case "PreToolUse":
            if dialog || raw == AgentMiniMax.programTool { break }
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "PermissionRequest":
            guard !dialog else { break }
            let request = UUID().uuidString
            // Read as Claude Code's, whatever the previews: the person decides on it.
            let full = ClaudeToolSummary.permissionDetail(name: tool, input: input)
            let content = PermissionContent(full: full, complete: tool != "Bash" || (input["command"] as? String).map { !$0.isEmpty } == true,
                                            originalLength: full.unicodeScalars.count)
            let permission = ClaudePermission(
                requestID: request, tool: tool.isEmpty ? "Tool" : tool,
                summary: ClaudeToolSummary.summary(name: tool, input: input),
                detail: content.preview, content: content, offersAlways: false, since: now,
                inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                diffs: ClaudeFileDiffs.diffs(tool: tool, input: input, cwd: cwd))
            decoded.permission = (session, request)
            add(.heldPermission(permission))
        case "PostToolUse":
            if dialog {
                guard let request = AgentMiniMax.waitID(json["tool_response"]) else { break }
                let details = (json["tool_response"] as? [String: Any])?["details"] as? [String: Any]
                let asked = raw == AgentMiniMax.questionTool
                    ? AgentMiniMax.asked(questions: arguments(json["tool_input"]), request: request, at: now)
                    : AgentMiniMax.asked(plan: details?["planPath"] as? String, request: request, cwd: cwd, at: now)
                decoded.waitID = request
                if let asked { add(.permission(asked)) } else { add(.question) }
                break
            }
            // The tool ran: its request, if any, was answered, here or in MiniMax.
            add(.permissionSettled(nil))
            if raw == AgentMiniMax.programTool { break }
            add(.toolFinished(id: call, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: AgentMiniMax.failed(json["tool_response"]), started: nil))
        case "Stop":
            add(.stopped(lastText: policy.previews ? preview(json["last_assistant_message"]) : nil, failed: false))
        default: break
        }
    }

    // MARK: Qoder

    /// Qoder's hooks (docs.qoder.com/cli/hooks-reference), in Claude Code's
    /// format with Claude Code's tools, from Qoder CLI and the Qoder IDE's
    /// agent alike. Its permission hook runs while its own dialog is up and
    /// is held for the island; Qoder stops it when the person answers there.
    /// A question is a permission for `AskUserQuestion`, answered with its
    /// input and the answers in it; a plan's, for `ExitPlanMode`, carries
    /// nothing, so its text comes from the plan file Qoder wrote. A request
    /// the person turns down or cancels in Qoder brings no tool hook, only
    /// the turn's `Stop`.
    private static func qoder(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                              policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") else { return }
        let cwd = text(json, "cwd")
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .qoder, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        decoded.transcript = text(json, "transcript_path")
        let ide = AgentQoder.fromIDE(json)
        if ide { add(.client(AgentQoder.ideClient)) }
        let tool = AgentHookTools.name(.qoder, json["tool_name"] as? String ?? "")
        let input = arguments(json["tool_input"])
        let call = text(json, "tool_use_id")
        let asks = tool == AgentQoder.questionTool
        let plan = tool == AgentQoder.planTool
        let event = text(json, "hook_event_name") ?? hook
        switch event {
        case "SessionStart":
            add(.started)
        case "SessionEnd":
            add(.ended)
        case "UserPromptSubmit":
            guard let prompt = json["prompt"] as? String, !prompt.isEmpty else { return }
            add(.prompt(policy.previews ? preview(prompt) : nil))
        case "PreToolUse":
            // A question or a plan is told by its permission request.
            if asks || plan { break }
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "PermissionRequest":
            // The IDE takes no decision from its hook and shows its dialog once
            // the hook is done: let it go at once and wait on the person there.
            if ide { add(.question); break }
            let request = UUID().uuidString
            let questions = asks ? ClaudeQuestion.questions(in: input) ?? [] : []
            // A question the island can't show is answered in Qoder.
            if asks && questions.isEmpty { add(.question); break }
            decoded.permission = (session, request)
            if asks { decoded.input = input }
            var shown = input
            if plan, (shown["plan"] as? String)?.isEmpty ?? true,
               let text = AgentQoder.planText(transcript: decoded.transcript, now: now) {
                shown["plan"] = text
            }
            let suggestions = json["permission_suggestions"] as? [Any] ?? []
            if !asks, !plan, !suggestions.isEmpty { decoded.suggestions = suggestions }
            // Claude Code's tools: the request reads as Claude Code's, whatever the previews.
            let full = ClaudeToolSummary.permissionDetail(name: tool, input: shown)
            let content = PermissionContent(full: full, complete: tool != "Bash" || (input["command"] as? String).map { !$0.isEmpty } == true,
                                            originalLength: full.unicodeScalars.count)
            add(.heldPermission(ClaudePermission(
                requestID: request, tool: tool.isEmpty ? "Tool" : tool,
                summary: questions.first.map { ClaudeToolSummary.clip($0.question) } ?? ClaudeToolSummary.summary(name: tool, input: shown),
                detail: content.preview, content: content, offersAlways: decoded.suggestions != nil, since: now,
                inputKey: ClaudeToolSummary.inputKey(name: tool, input: shown), questions: questions,
                diffs: ClaudeFileDiffs.diffs(tool: tool, input: shown, cwd: cwd))))
        case "PostToolUse", "PostToolUseFailure":
            // Its request, if any, was answered already: by the island, or in
            // Qoder, which then stopped the hook. Another tool running beside
            // it says nothing of a request still held.
            if asks || plan { break }
            add(.toolFinished(id: call, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: event == "PostToolUseFailure", started: nil))
        case "Stop", "StopFailure":
            add(.stopped(lastText: policy.previews ? preview(json["last_assistant_message"]) : nil, failed: event == "StopFailure"))
        default: break
        }
        if let model = text(json, "model") { add(.model(AgentQoder.modelName(model))) }
    }

    // MARK: Trae

    /// The TRAE IDE's hooks (#317), Claude Code's events with Trae's own tool
    /// names, from its editor panel, SOLO and its Agent window alike. They
    /// carry no model and no transcript; Trae asks in its own window and a
    /// `Notification` only says it waits (`permission_prompt`,
    /// `ask_user_question`), so the session waits there.
    private static func trae(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                             policy: ClaudeContentPolicy) -> [AgentHookEvent] {
        guard let session = text(json, "session_id") else { return [] }
        let cwd = text(json, "cwd") ?? (json["workspace_roots"] as? [String])?.first
        var events: [AgentHookEvent] = []
        func add(_ kind: AgentHookEvent.Kind) {
            events.append(AgentHookEvent(provider: .trae, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        let tool = AgentHookTools.name(.trae, json["tool_name"] as? String ?? "")
        let input = arguments(json["tool_input"])
        let call = text(json, "tool_use_id")
        switch text(json, "hook_event_name") ?? hook {
        case "SessionStart":
            add(.started)
        case "UserPromptSubmit":
            guard let prompt = json["prompt"] as? String, !prompt.isEmpty else { return events }
            add(.prompt(policy.previews ? preview(prompt) : nil))
        case "PreToolUse":
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "PostToolUse", "PostToolUseFailure":
            add(.toolFinished(id: call, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: hook == "PostToolUseFailure", started: nil))
        case "Stop":
            add(.stopped(lastText: policy.previews ? preview(json["last_assistant_message"]) : nil, failed: false))
        case "Notification":
            // Trae waits on the person in its own window; its idle note follows `Stop`.
            switch json["notification_type"] as? String {
            case "permission_prompt", "ask_user_question": add(.question)
            default: break
            }
        default: break
        }
        return events
    }

    /// TRAE CLI's hooks (#317): Claude Code's events and tools, every event
    /// with its model and transcript. Its permission hook is held before its
    /// own dialog shows; a question or a plan reaches only `PreToolUse`, then
    /// waits in its terminal, so it is shown from the tool's input and answered
    /// there. `Interrupt` ends a turn the person stopped with Escape.
    private static func traecli(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                                policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") else { return }
        let cwd = text(json, "cwd")
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .traecli, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        decoded.transcript = text(json, "transcript_path")
        let tool = AgentHookTools.name(.traecli, json["tool_name"] as? String ?? "")
        let input = arguments(json["tool_input"])
        let call = text(json, "tool_use_id")
        let dialog = tool == AgentTrae.questionTool || tool == AgentTrae.planTool
        let event = text(json, "hook_event_name") ?? hook
        switch event {
        case "SessionStart":
            add(.started)
        case "SessionEnd":
            // Its model with it would list the session again.
            return add(.ended)
        case "UserPromptSubmit":
            guard let prompt = json["prompt"] as? String, !prompt.isEmpty else { return }
            add(.prompt(policy.previews ? preview(prompt) : nil))
        case "PreToolUse":
            if dialog {
                // Its dialog takes no answer from a hook: shown here, answered in TRAE CLI.
                if let asked = AgentTrae.dialog(tool, input: input, call: call, cwd: cwd, at: now) {
                    add(.permission(asked))
                } else {
                    add(.question)
                }
                break
            }
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "PermissionRequest":
            let request = UUID().uuidString
            decoded.permission = (session, request)
            // Claude Code's tools: the request reads as Claude Code's, whatever the previews.
            let full = ClaudeToolSummary.permissionDetail(name: tool, input: input)
            let content = PermissionContent(full: full, complete: tool != "Bash" || (input["command"] as? String).map { !$0.isEmpty } == true,
                                            originalLength: full.unicodeScalars.count)
            add(.heldPermission(ClaudePermission(
                requestID: request, tool: tool.isEmpty ? "Tool" : tool, summary: ClaudeToolSummary.summary(name: tool, input: input),
                detail: content.preview, content: content, offersAlways: false, since: now,
                inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                diffs: ClaudeFileDiffs.diffs(tool: tool, input: input, cwd: cwd))))
        case "PostToolUse", "PostToolUseFailure":
            if dialog {
                // Answered in its terminal.
                add(.permissionSettled(call))
                break
            }
            add(.toolFinished(id: call, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: event == "PostToolUseFailure", started: nil))
        case "Stop":
            add(.stopped(lastText: policy.previews ? preview(json["last_assistant_message"]) : nil, failed: false))
        case "Interrupt":
            add(.stopped(lastText: nil, failed: false))
        default: break
        }
        if let model = text(json, "model") { add(.model(model)) }
    }

    // MARK: Kiro CLI

    /// Kiro CLI's hooks (kiro.dev/docs/hooks/types): Claude Code's fields,
    /// with the session's id, folder and event, its tools under Kiro's own
    /// names and arguments, which are read as Claude Code's (`AgentKiro`).
    /// No event names a tool call, so a tool ends the one of its kind that
    /// started last. Its permission hook runs before its dialog shows and is
    /// held for the island. Escape at its dialog cancels the turn with no
    /// `Stop`: the tool's result says so, and ends the turn.
    private static func kiro(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                             policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") else { return }
        let cwd = text(json, "cwd")
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .kiro, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        let raw = json["tool_name"] as? String ?? ""
        let tool = AgentHookTools.name(.kiro, raw)
        let input = AgentKiro.claudeInput(raw, arguments(json["tool_input"]))
        switch text(json, "hook_event_name") ?? hook {
        case "SessionStart":
            add(.started)
        case "SessionEnd":
            add(.ended)
        case "UserPromptSubmit":
            add(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "PreToolUse":
            add(.toolStarted(toolUse(tool, input: input, at: now, policy: policy)))
        case "PermissionRequest":
            let request = UUID().uuidString
            // Read as Claude Code's, whatever the previews: the person decides on it.
            let full = ClaudeToolSummary.permissionDetail(name: tool, input: input)
            let content = PermissionContent(full: full, complete: tool != "Bash" || (input["command"] as? String).map { !$0.isEmpty } == true,
                                            originalLength: full.unicodeScalars.count)
            let permission = ClaudePermission(
                requestID: request, tool: tool.isEmpty ? "Tool" : tool,
                summary: ClaudeToolSummary.summary(name: tool, input: input),
                detail: content.preview, content: content, offersAlways: false, since: now,
                inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                diffs: ClaudeFileDiffs.diffs(tool: tool, input: input, cwd: cwd))
            decoded.permission = (session, request)
            add(.heldPermission(permission))
        case "PostToolUse":
            // The tool ran, or its dialog was answered: here or in Kiro.
            add(.permissionSettled(nil))
            let cancelled = AgentKiro.cancelled(json["tool_response"])
            add(.toolFinished(id: nil, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: cancelled, started: nil))
            if cancelled { add(.stopped(lastText: nil, failed: false)) }
        case "Stop":
            // Kiro's Stop carries no reply: its session's log holds it (ClaudeSessionService).
            add(.stopped(lastText: nil, failed: false))
        default: break
        }
    }

    // MARK: Kimi Code

    /// Kimi Code's hooks (docs/en/customization/hooks.md in
    /// MoonshotAI/kimi-code): snake_case input with the session's id,
    /// folder and the client it runs in. A request is told by
    /// `PermissionRequest`, its tool and input in it, and answered where
    /// Kimi shows it or by the island (`AgentKimi`); `PermissionResult`
    /// tells it was. A question is told only by its tool's `PreToolUse`.
    private static func kimi(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                             policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") else { return }
        let cwd = text(json, "cwd")
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .kimi, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        let raw = json["tool_name"] as? String ?? ""
        let tool = AgentHookTools.name(.kimi, raw)
        let input = arguments(json["tool_input"])
        let call = text(json, "tool_call_id")
        let event = text(json, "hook_event_name") ?? hook
        switch text(json, "client_type") {
        case "kimi_code_vscode": add(.client(AgentKimi.vscodeClient))
        case "kimi_code_desktop": add(.client(AgentKimi.kapClient))
        default: break
        }
        if policy.previews, let title = text(json, "session_title") { add(.title(title)) }
        switch event {
        case "SessionStart":
            add(.started)
            if let model = text(json, "model") { add(.model(AgentKimi.modelName(model))) }
        case "SessionEnd":
            add(.ended)
        case "UserPromptSubmit":
            let parts = json["prompt"] as? [[String: Any]] ?? []
            let prompt = parts.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n")
            add(.prompt(policy.previews ? preview(prompt) : nil))
        case "TurnStarted":
            // A turn a finished background task or a schedule began.
            add(.working)
        case "PreToolUse":
            if raw == AgentKimi.questionTool {
                if let call, let question = AgentKimi.question(call: call, input: input, at: now) {
                    add(.permission(question))
                } else {
                    add(.question)
                }
                break
            }
            // A plan is told by its permission request.
            if raw == AgentKimi.planTool { break }
            var use = toolUse(tool, input: AgentKimi.claudeInput(input), at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "PermissionRequest":
            guard let request = text(json, "id") ?? call else { return }
            add(.permission(AgentKimi.ask(tool, raw: raw, request: request, input: input,
                                          display: json["display"] as? [String: Any], cwd: cwd, at: now)))
        case "PermissionResult":
            add(.permissionSettled(text(json, "id") ?? call))
        case "PostToolUse", "PostToolUseFailure":
            if raw == AgentKimi.questionTool { add(.permissionSettled(call)); break }
            if raw == AgentKimi.planTool { break }
            add(.toolFinished(id: call, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: AgentKimi.claudeInput(input)),
                              failed: event == "PostToolUseFailure", started: nil))
        case "Stop":
            add(.stopped(lastText: nil, failed: false))
        case "StopFailure", "Interrupt":
            add(.stopped(lastText: nil, failed: true))
        default: break
        }
    }

    // MARK: Factory Droid

    /// Factory Droid's hooks (docs.factory.ai, "Hooks"), in Claude Code's
    /// format. A call it asks about is told in two steps, the tool's
    /// `PreToolUse` and then a `permission_prompt` notification with no tool
    /// in it; a question (`AskUser`) the same way with `elicitation_dialog`.
    /// The island answers both with keys (`AgentDroid.keys`). A turn the
    /// person stops ends with `idle_prompt` and no `Stop`.
    private static func droid(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                              policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        guard let session = text(json, "session_id") else { return }
        let cwd = text(json, "cwd")
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: .droid, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        decoded.transcript = text(json, "transcript_path")
        let raw = json["tool_name"] as? String ?? ""
        let tool = AgentHookTools.name(.droid, raw)
        let input = arguments(json["tool_input"])
        let dialog = raw == AgentDroid.questionTool || raw == AgentDroid.planTool
        switch text(json, "hook_event_name") ?? hook {
        case "SessionStart": add(.started)
        case "SessionEnd": add(.ended)
        case "UserPromptSubmit": add(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "PreToolUse":
            if !dialog { add(.toolStarted(toolUse(tool, input: input, at: now, policy: policy))) }
            if let ask = AgentDroid.ask(tool, raw: raw, input: input, cwd: cwd, at: now) {
                add(.mayAsk(ask))
            } else {
                // A question the island can't show is answered in Droid.
                add(.question)
            }
        case "PostToolUse":
            // A tool that ran was let through, here or in Droid.
            add(.permissionSettled(nil))
            if dialog { break }
            add(.toolFinished(id: nil, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: droidFailed(json["tool_response"]), started: nil))
        case "Notification":
            switch text(json, "notification_type") {
            case "permission_prompt", "elicitation_dialog":
                // Filled in from what the session's last PreToolUse named.
                add(.permission(ClaudePermission(requestID: UUID().uuidString, tool: "", summary: nil,
                                                 offersAlways: false, since: now)))
            case "idle_prompt":
                // The person stopped the turn: nothing more comes for it.
                add(.stopped(lastText: nil, failed: true))
            default: break
            }
        case "Stop":
            decoded.replyID = text(json, "message_id")
            add(.stopped(lastText: nil, failed: false))
        default: break
        }
    }

    /// Whether a tool's response says it failed: a command that exited
    /// with a code other than 0, or an error.
    static func droidFailed(_ response: Any?) -> Bool {
        if let object = response as? [String: Any] { return object["error"] != nil && !(object["error"] is NSNull) }
        guard let text = response as? String, let range = text.range(of: "[Process exited with code ", options: .backwards)
        else { return false }
        let code = text[range.upperBound...].prefix { $0.isNumber || $0 == "-" }
        return Int(code).map { $0 != 0 } ?? false
    }

    // MARK: Hermes

    /// Hermes Agent's shell hooks (website/docs/user-guide/features/hooks.md
    /// in its repository): snake_case events, each event's own fields under
    /// `extra`. Its gateway runs them for every session, so their `cwd` is
    /// the gateway's and is left out: the service reads the session's folder
    /// from Hermes's state.db. A dangerous command and a question are told by
    /// `on_human_input_request`, a turn's end by `on_session_end` and the
    /// client closing by `on_session_finalize`.
    private static func hermes(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                               policy: ClaudeContentPolicy) -> [AgentHookEvent] {
        guard let session = text(json, "session_id") else { return [] }
        let extra = json["extra"] as? [String: Any] ?? [:]
        var events: [AgentHookEvent] = []
        func add(_ kind: AgentHookEvent.Kind) {
            events.append(AgentHookEvent(provider: .hermes, sessionID: session, pid: pid, cwd: nil, date: now, kind: kind))
        }
        // A session the island joins to answer through the gateway opens again
        // (`reason: resume`) under no client of its own.
        if let platform = text(extra, "platform"), hermesClients.contains(platform), text(extra, "reason") != "resume" {
            add(.client(platform))
        }
        let raw = text(json, "tool_name") ?? ""
        let tool = AgentHookTools.name(.hermes, raw)
        let input = hermesInput(raw, arguments(json["tool_input"]))
        let call = text(extra, "tool_call_id")
        switch text(json, "hook_event_name") ?? hook {
        case "on_session_open": add(.started)
        case "pre_llm_call":
            add(.prompt(policy.previews ? preview(extra["user_message"]) : nil))
            if let model = text(extra, "model") { add(.model(model)) }
        case "pre_tool_call":
            // A question waits once Hermes asks; its choices are kept till then.
            if raw == "clarify" {
                if let ask = hermesQuestion(input, at: now) { add(.mayAsk(ask)) }
                break
            }
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let call { use = use.with(id: call, started: now) }
            add(.toolStarted(use))
        case "post_tool_call":
            if raw == "clarify" { add(.permissionSettled(nil)); break }
            let status = text(extra, "status")
            add(.toolFinished(id: call, name: tool, inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: status != nil && status != "ok", started: nil))
        case "on_human_input_request":
            let request = text(extra, "request_id") ?? UUID().uuidString
            switch text(extra, "kind") {
            case "approval": add(.permission(hermesApproval(text(extra, "prompt") ?? "", request: request, at: now)))
            case "clarify":
                // Filled in from the questions its clarify tool named.
                add(.permission(ClaudePermission(requestID: request, tool: "", summary: nil, offersAlways: false, since: now)))
            default:
                // A sudo or vault password is only ever typed in Hermes.
                add(.question)
            }
        case "on_human_input_resolved":
            // Hermes asks one thing at a time in a session.
            add(.permissionSettled(nil))
        case "on_session_end":
            // Each turn's end: done only when it completed.
            let done = flag(extra["completed"]) && !flag(extra["failed"]) && !flag(extra["interrupted"])
            add(.stopped(lastText: nil, failed: !done))
            if let model = text(extra, "model") { add(.model(model)) }
        case "on_session_finalize": add(.ended)
        default: break
        }
        return events
    }

    /// The clients a session can be shown in.
    static let hermesClients: Set<String> = ["cli", "tui", "desktop", "acp"]

    /// A flag Hermes sends as a boolean, or as text where it was stringified.
    static func flag(_ value: Any?) -> Bool {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String { return ["true", "1", "yes"].contains(text.lowercased()) }
        return false
    }

    /// Hermes's tool arguments under the names Claude Code gives them: its
    /// file tools name the file `path`.
    static func hermesInput(_ tool: String, _ args: [String: Any]) -> [String: Any] {
        var input = args
        if ["read_file", "write_file", "patch"].contains(tool), input["file_path"] == nil, let path = args["path"] {
            input["file_path"] = path
        }
        return input
    }

    /// The card for a dangerous command Hermes asks about: the command, as
    /// its prompt shows it with secrets masked. Its prompt takes Return for
    /// the Allow once it has picked, and arrow keys down to Deny.
    static func hermesApproval(_ command: String, request: String, at date: Date) -> ClaudePermission {
        let input: [String: Any] = ["command": command]
        let full = ClaudeToolSummary.permissionDetail(name: "Bash", input: input)
        let content = PermissionContent(full: full, complete: !command.isEmpty, originalLength: full.unicodeScalars.count)
        var permission = ClaudePermission(
            requestID: request, tool: "Bash",
            summary: ClaudeToolSummary.clip(command.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""),
            detail: content.preview, content: content, offersAlways: false, since: date)
        permission.inputKey = ClaudeToolSummary.inputKey(name: "Bash", input: input)
        return permission
    }

    /// The questions a clarify call asks (one to five, each with up to four
    /// choices, one pick or several, or none for a free answer), answered
    /// through Hermes's gateway.
    static func hermesQuestion(_ input: [String: Any], at date: Date) -> ClaudePermission? {
        guard let list = input["questions"] as? [[String: Any]], !list.isEmpty else { return nil }
        var questions: [ClaudeQuestion] = []
        for item in list {
            guard let text = (item["question"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
            else { return nil }
            let choices = (item["choices"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            questions.append(ClaudeQuestion(question: text, options: choices.map { ClaudeQuestion.Option(label: $0) },
                                            multiSelect: flag(item["multi_select"]) && !choices.isEmpty))
        }
        var permission = ClaudePermission(requestID: UUID().uuidString, tool: ClaudeQuestion.tool,
                                          summary: ClaudeToolSummary.clip(questions[0].question), offersAlways: false, since: date)
        permission.questions = questions
        return permission
    }

    // MARK: Grok CLI

    /// Grok CLI's hooks (xAI's Grok Build, user guide "Hooks"): camelCase
    /// input with snake_case event names. A permission is told in two steps,
    /// the tool's `PreToolUse` and then a `permission_prompt` notification
    /// with no tool in it; the island answers it with the keys of Grok's
    /// prompt. A question is a tool of its own, answered with the keys of its
    /// card, or in Grok when the island can't read it. A turn ends with
    /// `Stop`, or without a done with `StopFailure` or `StopCancelled`; the
    /// `Stop` Grok runs as it shuts down ends nothing.
    private static func grok(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                             policy: ClaudeContentPolicy) -> [AgentHookEvent] {
        guard let session = text(json, "sessionId") else { return [] }
        let cwd = text(json, "cwd") ?? text(json, "workspaceRoot")
        var events: [AgentHookEvent] = []
        func add(_ kind: AgentHookEvent.Kind) {
            events.append(AgentHookEvent(provider: .grok, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        let raw = json["toolName"] as? String ?? ""
        let tool = AgentHookTools.name(.grok, raw)
        let input = arguments(json["toolInput"])
        let event = text(json, "hookEventName") ?? hook
        // Before the event itself, so an ask is judged by the mode it came in.
        // Grok's last hooks close the session: they bring nothing back.
        if event != "session_end", event != "SessionEnd", let mode = text(json, "permissionMode") {
            add(.noAsk(AgentGrok.isAuto(mode: mode)))
        }
        switch event {
        case "session_start", "SessionStart":
            add(.started)
            if let model = text(json, "modelId") { add(.model(model)) }
        case "session_end", "SessionEnd": add(.ended)
        case "user_prompt_submit", "UserPromptSubmit": add(.prompt(policy.previews ? preview(json["prompt"]) : nil))
        case "pre_tool_use", "PreToolUse":
            if raw == AgentGrok.questionTool {
                let call = text(json, "toolUseId") ?? UUID().uuidString
                add(AgentGrok.question(call: call, input: input, at: now).map { .permission($0) } ?? .question)
                break
            }
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let id = text(json, "toolUseId") {
                use = use.with(id: id, started: now)
            }
            add(.toolStarted(use))
            add(.mayAsk(grokAsk(tool, input: input, cwd: cwd, truncated: json["toolInputTruncated"] as? Bool == true, at: now)))
        case "post_tool_use", "PostToolUse", "post_tool_use_failure", "PostToolUseFailure":
            // A tool that ran or failed was let through, here or in Grok.
            add(.permissionSettled(nil))
            if raw == AgentGrok.questionTool { break }
            if raw == AgentGrok.todoTool, let tasks = AgentGrok.tasks(json["toolResult"], previews: policy.previews) {
                add(.tasks(tasks))
            }
            add(.toolFinished(id: text(json, "toolUseId"), name: tool,
                              inputKey: ClaudeToolSummary.inputKey(name: tool, input: input),
                              failed: event == "post_tool_use_failure" || event == "PostToolUseFailure"
                                  || AgentGrok.commandFailed(json["toolResult"]), started: nil))
        case "permission_denied", "PermissionDenied":
            add(.permissionSettled(nil))
        case "notification", "Notification":
            switch text(json, "notificationType") {
            case "permission_prompt":
                // Filled in from the tool the session's last PreToolUse named.
                add(.permission(ClaudePermission(requestID: UUID().uuidString, tool: "", summary: nil,
                                                 offersAlways: false, since: now)))
            case "elicitation_dialog": add(.question)
            default: break
            }
        case "stop", "Stop":
            if text(json, "reason") == "shutdown" { break }
            add(.stopped(lastText: policy.previews ? preview(json["lastAssistantMessage"]) : nil, failed: false))
        case "stop_failure", "StopFailure":
            add(.stopped(lastText: nil, failed: true))
            add(.failed(rateLimited: text(json, "error") == "rate_limit"))
        case "stop_cancelled", "StopCancelled":
            // Interrupted or refused: the turn ends, but nothing was done.
            add(.stopped(lastText: nil, failed: true))
        default: break
        }
        return events
    }

    /// What Grok's prompt would ask about the tool: its command, or the
    /// file it changes. Shown on the card like Claude Code's, whatever the
    /// previews, since the person decides on it.
    static func grokAsk(_ tool: String, input: [String: Any], cwd: String?, truncated: Bool = false,
                        at date: Date) -> ClaudePermission {
        // Grok's shell, write and search_replace take Claude Code's arguments
        // under Claude Code's names, so the request reads as Claude Code's.
        let full = ClaudeToolSummary.permissionDetail(name: tool, input: input)
        let complete = !truncated && (tool != "Bash" || (input["command"] as? String).map { !$0.isEmpty } == true)
        let content = PermissionContent(full: full, complete: complete, originalLength: complete ? full.unicodeScalars.count : nil)
        var permission = ClaudePermission(
            requestID: UUID().uuidString, tool: tool.isEmpty ? "Tool" : tool,
            summary: ClaudeToolSummary.clip(full.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""),
            detail: content.preview, content: content, offersAlways: false, since: date)
        permission.inputKey = ClaudeToolSummary.inputKey(name: tool, input: input)
        permission.diffs = ClaudeFileDiffs.diffs(tool: tool, input: input, cwd: cwd)
        return permission
    }

    // MARK: Google Antigravity

    /// Google Antigravity's lifecycle hooks (the hooks.json guide its
    /// language server carries), the same in its app, its IDE and `agy`. The
    /// input is camelCase, a session is a conversation, and there is no hook
    /// for a prompt or for a permission: a turn's first model invocation
    /// (`invocationNum` 0, with the prompt as `lastUserInput`) opens it,
    /// `Stop` ends it, and approvals are asked and answered in Antigravity.
    /// A tool Antigravity refused never reports back; `Stop` closes it.
    private static func antigravity(_ hook: String, _ json: [String: Any], pid: Int32, now: Date,
                                    policy: ClaudeContentPolicy) -> [AgentHookEvent] {
        guard let session = text(json, "conversationId") else { return [] }
        let cwd = (json["workspacePaths"] as? [String])?.first(where: { !$0.isEmpty }) ?? text(json, "cwd")
        var events: [AgentHookEvent] = []
        func add(_ kind: AgentHookEvent.Kind) {
            events.append(AgentHookEvent(provider: .antigravity, sessionID: session, pid: pid, cwd: cwd, date: now, kind: kind))
        }
        if let model = text(json, "modelName"), model.lowercased() != "auto" { add(.model(model)) }
        // A tool's hooks share the step it runs as, which ties the two together.
        let step = (json["stepIdx"] as? NSNumber).map { "step-\($0.intValue)" }
        switch hook {
        case "PreInvocation":
            if (json["invocationNum"] as? NSNumber)?.intValue == 0 {
                add(.prompt(policy.previews ? preview(json["lastUserInput"]) : nil))
            } else {
                add(.working)
            }
        case "PreToolUse":
            let call = json["toolCall"] as? [String: Any] ?? [:]
            let tool = AgentHookTools.name(.antigravity, call["name"] as? String ?? "")
            let input = AgentHookTools.antigravityInput(arguments(call["args"]))
            var use = toolUse(tool, input: input, at: now, policy: policy)
            if let step { use = use.with(id: step, started: now) }
            add(.toolStarted(use))
        case "PostToolUse":
            // It names the tool too, for a call whose start the island missed.
            let call = json["toolCall"] as? [String: Any] ?? [:]
            let tool = AgentHookTools.name(.antigravity, call["name"] as? String ?? "")
            add(.toolFinished(id: step, name: tool, inputKey: nil, failed: text(json, "error") != nil, started: nil))
        case "Stop":
            // As "NO_TOOL_CALL" for a turn that ended well; a failed one says so.
            let reason = (text(json, "terminationReason") ?? "").lowercased()
            add(.stopped(lastText: nil, failed: reason.contains("error") || text(json, "error") != nil))
        default: break
        }
        return events
    }

    // MARK: OpenCode, Pi, OpenClaw, Amp, DeepSeek Harness, Command Code, MiMo Code, Oh My Pi and Kilo Code

    /// What the island's OpenCode plugin (AgentOpenCodePlugin.swift), Pi
    /// extension (AgentPiExtension.swift), OpenClaw plugin
    /// (AgentOpenClawPlugin.swift), Amp plugin (AgentAmp.swift), DeepSeek
    /// Harness plugin (AgentDeepSeek.swift), Command Code mod
    /// (AgentCommandCode.swift), MiMo Code plugin (AgentMiMo.swift), Oh My
    /// Pi extension (AgentOhMyPi.swift) and Kilo Code plugin (AgentKilo.swift) write.
    private static func plugin(_ provider: ClaudeSessionProvider, _ json: [String: Any], pid: Int32, now: Date,
                               policy: ClaudeContentPolicy, into decoded: inout Decoded) {
        let kind = json["kind"] as? String ?? ""
        if kind == "listen" { decoded.listens = true; return }
        guard let session = text(json, "session") else { return }
        let cwd = text(json, "directory")
        let date = timestamp(json["at"]) ?? now
        func add(_ kind: AgentHookEvent.Kind) {
            decoded.events.append(AgentHookEvent(provider: provider, sessionID: session, pid: pid, cwd: cwd, date: date, kind: kind))
        }
        switch kind {
        case "created": add(.started)
        case "deleted": add(.ended)
        case "prompt": add(.prompt(policy.previews ? preview(json["text"]) : nil))
        case "status":
            switch json["status"] as? String {
            case "busy", "retry": add(.working)
            case "idle": add(.stopped(lastText: nil, failed: false))
            default: break
            }
        case "error": add(.stopped(lastText: nil, failed: true))
        case "tool":
            let tool = AgentHookTools.name(provider, json["tool"] as? String ?? "")
            let input = arguments(json["input"])
            let id = text(json, "call") ?? UUID().uuidString
            switch json["status"] as? String {
            case "running", "pending":
                var use = toolUse(tool, input: input, at: date, policy: policy)
                use = use.with(id: id, started: date)
                add(.toolStarted(use))
            case "completed", "error":
                add(.toolFinished(id: id, name: tool, inputKey: nil, failed: json["status"] as? String == "error",
                                  started: nil))
            default: break
            }
        case "permission" where provider.pluginWaitsForAnswers:
            guard let request = text(json, "id") else { return }
            let tool = AgentHookTools.name(provider, json["permission"] as? String ?? "")
            let metadata = json["metadata"] as? [String: Any] ?? [:]
            let patterns = json["patterns"] as? [String] ?? []
            let detail = (metadata["command"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (patterns.isEmpty ? ClaudeToolSummary.arguments(metadata) : patterns.joined(separator: "\n"))
            let always = (json["always"] as? [String] ?? []).contains { !$0.isEmpty }
            decoded.permission = (session, request)
            let command = metadata["command"] as? String
            // JSONSerialization bridges both booleans and numbers through NSNumber.
            // A numeric 1 is not an explicit completeness acknowledgement.
            let lengthNumber = metadata["commandLength"] as? NSNumber
            let length = lengthNumber.flatMap { number -> Int? in
                guard CFGetTypeID(number) != CFBooleanGetTypeID(),
                      let value = metadata["commandLength"] as? Int, value >= 0 else { return nil }
                return value
            }
            let completeFlag = (metadata["commandComplete"] as? NSNumber).map {
                CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue
            } ?? false
            let shell = tool == "Bash" || metadata["command"] != nil
            let detailFlag = (json["permissionContentComplete"] as? NSNumber).map {
                CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue
            } ?? false
            let completeDetail = detailFlag && (json["metadata"] == nil || json["metadata"] is [String: Any])
                && (json["patterns"] == nil || json["patterns"] is [String])
            let detailLength = (json["permissionDetailLength"] as? NSNumber).flatMap { n -> Int? in
                guard CFGetTypeID(n) != CFBooleanGetTypeID(), let value = json["permissionDetailLength"] as? Int, value >= 0 else { return nil }
                return value
            }
            let complete = shell ? (completeFlag && command.map { !$0.isEmpty && length == $0.unicodeScalars.count } == true)
                : (completeDetail && (json["permissionDetailLength"] == nil || detailLength == detail.unicodeScalars.count))
            let content = PermissionContent(full: detail, complete: complete,
                                            originalLength: shell ? length : (detailLength ?? (complete ? detail.unicodeScalars.count : nil)))
            // Command Code's mod sends a write's or an edit's arguments under Claude Code's names (#324).
            let change = json["input"] as? [String: Any]
            let diffs = shell ? [] : provider == .commandcode || provider == .ohmypi
                ? change.map { ClaudeFileDiffs.diffs(tool: tool, input: $0, cwd: cwd) } ?? []
                : tool == "Edit" ? ClaudeFileDiffs.opencode(metadata) : []
            // A plan's first line is its title, without the heading marks.
            let summary = tool == ClaudeToolSummary.planTool
                ? ClaudeToolSummary.summary(name: tool, input: ["plan": detail]) ?? ""
                : ClaudeToolSummary.clip(detail.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
            add(.permission(ClaudePermission(
                requestID: request, tool: tool.isEmpty ? "Tool" : tool,
                summary: summary,
                detail: content.preview, content: content, offersAlways: always, since: date,
                diffs: diffs)))
        case "permissionReplied": add(.permissionSettled(text(json, "id")))
        // DeepSeek Harness's questions, held open by its plugin until the island or its Web UI answers;
        // Command Code's, held by its mod until the island answers or lets them go to its dialog (#324);
        // MiMo Code's, held by its plugin until the island or MiMo answers (#322);
        // Kilo Code's, held by its plugin until the island or Kilo answers (#315);
        // Oh My Pi's, the form the extension read for the island, answered as the person's message (#323).
        case "ask" where provider.pluginAsksQuestions:
            guard let request = text(json, "id") else { return }
            let questions = (json["questions"] as? [[String: Any]] ?? []).compactMap { item -> ClaudeQuestion? in
                guard let asked = item["question"] as? String, !asked.isEmpty else { return nil }
                let options = (item["options"] as? [[String: Any]] ?? []).compactMap { option -> ClaudeQuestion.Option? in
                    guard let label = option["label"] as? String, !label.isEmpty else { return nil }
                    return ClaudeQuestion.Option(label: label, description: (option["description"] as? String).flatMap { $0.isEmpty ? nil : $0 })
                }
                return ClaudeQuestion(question: asked, header: (item["header"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                      options: options, multiSelect: item["multiSelect"] as? Bool ?? false)
            }
            guard !questions.isEmpty else { return }
            decoded.permission = (session, request)
            add(.permission(ClaudePermission(
                requestID: request, tool: ClaudeQuestion.tool, summary: ClaudeToolSummary.clip(questions[0].question),
                offersAlways: false, since: date, questions: questions)))
        // Where the person sees a DeepSeek Harness session: its Web UI's page, its Desktop app or a terminal;
        // a Kilo Code one: its terminal, or its VS Code or JetBrains extension (#315).
        case "client" where provider == .deepseek || provider == .kilo:
            if let client = text(json, "client") { add(.client(client)) }
        case "question": add(.question)
        case "reply":
            if policy.previews, let text = preview(json["text"]) { add(.reply(text)) }
        case "message":
            if let model = text(json, "model") { add(.model(model)) }
            if let tokens = json["tokens"] as? [String: Any], let message = text(json, "id") {
                let cache = tokens["cache"] as? [String: Any] ?? [:]
                let usage = AgentTokens(input: int(tokens["input"]), cacheWrite: int(cache["write"]), cacheRead: int(cache["read"]),
                                        output: int(tokens["output"]) + int(tokens["reasoning"]), reasoning: int(tokens["reasoning"]))
                add(.usage(key: message, tokens: usage, cost: (json["cost"] as? NSNumber)?.doubleValue ?? 0))
            }
        case "title":
            if policy.previews, let title = preview(json["title"]) { add(.title(title)) }
        case "model":
            if let model = text(json, "model") { add(.model(model)) }
        default: break
        }
    }

    // MARK: Answers

    /// What OpenCode's plugin passes on for a decision: once, always, or reject.
    static func opencodeReply(_ decision: ClaudeHookMessage.Decision) -> Data? {
        let reply: String
        switch decision {
        case .allow, .approvePlan: reply = "once"
        case .allowAlways: reply = "always"
        case .deny: reply = "reject"
        case .answer: return nil
        }
        return try? JSONSerialization.data(withJSONObject: ["reply": reply], options: [.sortedKeys])
    }

    /// A prompt for OpenCode's listening plugin or Pi's extension to send to one of its sessions.
    static func opencodePrompt(session: String, text: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["prompt": ["session": session, "text": text]], options: [.sortedKeys])
    }

    // MARK: Reading

    static func toolUse(_ tool: String, input: [String: Any], at date: Date, policy: ClaudeContentPolicy) -> ClaudeToolUse {
        var use = ClaudeToolUse(id: UUID().uuidString, name: tool.isEmpty ? "Tool" : tool,
                                summary: policy.previews ? AgentHookTools.summary(tool, input: input) : nil, started: date,
                                inputKey: ClaudeToolSummary.inputKey(name: tool, input: input))
        // The check its command runs, or the file it writes, for the turn's handoff (#404).
        use.handoff = SessionHandoffMark.of(tool: tool, input: input, previews: policy.previews)
        return use
    }

    /// Tool arguments, given as an object or as JSON text.
    static func arguments(_ value: Any?) -> [String: Any] {
        if let object = value as? [String: Any] { return object }
        if let text = value as? String, let data = text.data(using: .utf8),
           let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { return object }
        return [:]
    }

    private static func text(_ json: [String: Any], _ key: String) -> String? {
        (json[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func int(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }

    /// An ISO 8601 time, or milliseconds since 1970.
    static func timestamp(_ value: Any?) -> Date? {
        if let number = value as? NSNumber, number.doubleValue > 1_000_000_000_000 {
            return Date(timeIntervalSince1970: number.doubleValue / 1000)
        }
        guard let text = value as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    static func preview(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let limit = ClaudeTranscriptReader.replyLimit
        return text.count > limit ? String(text.prefix(limit - 1)) + "…" : text
    }
}

/// The agents' tools by the names Claude Code gives the same ones, so they
/// read and are summed up alike in the island.
enum AgentHookTools {
    private static let names: [ClaudeSessionProvider: [String: String]] = [
        .gemini: ["run_shell_command": "Bash", "read_file": "Read", "read_many_files": "Read", "write_file": "Write",
                  "replace": "Edit", "edit": "Edit", "glob": "Glob", "search_file_content": "Grep", "grep_search": "Grep",
                  "list_directory": "LS", "web_fetch": "WebFetch", "google_web_search": "WebSearch",
                  "save_memory": "Memory", "write_todos": "TodoWrite", "exec": "Bash", "info": "Tool"],
        .copilot: ["bash": "Bash", "powershell": "PowerShell", "view": "Read", "create": "Write", "edit": "Edit",
                   "glob": "Glob", "grep": "Grep", "web_fetch": "WebFetch", "task": "Task", "ask_user": "AskUserQuestion"],
        .opencode: ["bash": "Bash", "read": "Read", "write": "Write", "edit": "Edit", "patch": "Edit", "glob": "Glob",
                    "grep": "Grep", "list": "LS", "webfetch": "WebFetch", "websearch": "WebSearch", "task": "Task",
                    "todowrite": "TodoWrite", "todoread": "TodoRead", "external_directory": "Folder",
                    // OpenCode 2's names (#424).
                    "shell": "Bash", "subagent": "Task", "question": "AskUserQuestion", "skill": "Skill"],
        // MiMo Code is a fork of OpenCode, with a few tools of its own (#322).
        .mimo: ["bash": "Bash", "bash_delete": "Bash", "read": "Read", "write": "Write", "edit": "Edit", "multiedit": "Edit", "patch": "Edit",
                "apply_patch": "Edit", "notebook_edit": "NotebookEdit", "glob": "Glob", "grep": "Grep", "list": "LS",
                "webfetch": "WebFetch", "websearch": "WebSearch", "codesearch": "WebSearch", "task": "Task",
                "todowrite": "TodoWrite", "todoread": "TodoRead", "view_image": "Read", "question": "AskUserQuestion",
                "plan_exit": "ExitPlanMode", "external_directory": "Folder"],
        // Kilo Code is a fork of OpenCode too; "plan" is its plan's card, which the plugin asks with (#315).
        .kilo: ["bash": "Bash", "read": "Read", "write": "Write", "edit": "Edit", "multiedit": "Edit", "patch": "Edit",
                "apply_patch": "Edit", "glob": "Glob", "grep": "Grep", "list": "LS", "webfetch": "WebFetch",
                "websearch": "WebSearch", "codesearch": "WebSearch", "task": "Task", "todowrite": "TodoWrite",
                "todoread": "TodoRead", "question": "AskUserQuestion", "plan_exit": "ExitPlanMode", "plan": "ExitPlanMode",
                "background_process": "Bash", "external_directory": "Folder"],
        .cursor: ["Shell": "Bash", "Read": "Read", "Write": "Write", "Edit": "Edit", "Grep": "Grep", "Glob": "Glob",
                  "Task": "Task", "Delete": "Delete"],
        .pi: ["bash": "Bash", "read": "Read", "write": "Write", "edit": "Edit", "grep": "Grep", "find": "Glob", "ls": "LS"],
        // Amp's shell is `Bash` or `shell_command`; its edits `edit_file` and `apply_patch`.
        .amp: ["shell_command": "Bash", "async_shell_command": "Bash", "shell_command_status": "BashOutput",
               "shell_command_kill": "KillShell", "create_file": "Write", "edit_file": "Edit", "apply_patch": "Edit",
               "delete_file": "Delete", "glob": "Glob", "read_web_page": "WebFetch", "web_search": "WebSearch",
               "todo_write": "TodoWrite", "view_media": "Read"],
        // DeepSeek Harness's tools (docs/tool-catalog.md): its shell is `bash`, or `pwsh` on Windows.
        .deepseek: ["bash": "Bash", "pwsh": "PowerShell", "read": "Read", "read_image": "Read", "write": "Write", "edit": "Edit",
                    "apply_patch": "Edit", "str_replace_editor": "Edit", "glob": "Glob", "grep": "Grep", "web_fetch": "WebFetch",
                    "web_search": "WebSearch", "subagent": "Task", "subagent_fork": "Task", "todo_write": "TodoWrite",
                    "job_output": "BashOutput", "job_kill": "KillShell", "ask_user_question": "AskUserQuestion",
                    "exit_plan_mode": "ExitPlanMode"],
        // Command Code's tools (its harness's catalog): `powershell` on Windows (#324).
        .commandcode: ["shell_command": "Bash", "monitor_command": "Bash", "powershell": "PowerShell",
                       "shell_output": "BashOutput", "bash_output": "BashOutput", "kill_shell": "KillShell", "task_stop": "KillShell",
                       "read_file": "Read", "read_multiple_files": "Read", "read_directory": "LS", "write_file": "Write",
                       "edit_file": "Edit", "glob": "Glob", "grep": "Grep", "web_fetch": "WebFetch", "web_search": "WebSearch",
                       "agent": "Task", "explore": "Task", "todo_write": "TodoWrite", "ask_user_question": "AskUserQuestion",
                       "exit_plan_mode": "ExitPlanMode", "plan_review": "ExitPlanMode", "enter_plan_mode": "EnterPlanMode"],
        // Oh My Pi's tools (#323); `plan` is the review of a plan its extension sends.
        .ohmypi: ["bash": "Bash", "read": "Read", "write": "Write", "edit": "Edit", "ast_edit": "Edit", "grep": "Grep",
                  "ast_grep": "Grep", "glob": "Glob", "find": "Glob", "web_search": "WebSearch", "task": "Task",
                  "todo": "TodoWrite", "ask": "AskUserQuestion", "wait": "BashOutput", "plan": "ExitPlanMode"],
        .openclaw: ["exec": "Bash", "process": "Bash", "read": "Read", "write": "Write", "edit": "Edit", "apply_patch": "Edit",
                    "ls": "LS", "web_fetch": "WebFetch", "web_search": "WebSearch", "subagents": "Task"],
        // Vibe names a tool with its group, as `file_system.bash`; the last part is matched.
        .vibe: ["bash": "Bash", "process_start": "Bash", "read_file": "Read", "write_file": "Write", "search_replace": "Edit",
                "edit_file": "Edit", "grep": "Grep", "glob": "Glob", "list_dir": "LS", "web_fetch": "WebFetch",
                "web_search": "WebSearch", "todo": "TodoWrite", "agents_spawn": "Task", "ask_user_question": "AskUserQuestion"],
        .antigravity: ["run_command": "Bash", "view_file": "Read", "view_file_outline": "Read", "view_code_item": "Read",
                       "write_to_file": "Write", "replace_file_content": "Edit", "multi_replace_file_content": "Edit",
                       "grep_search": "Grep", "find_by_name": "Glob", "list_dir": "LS", "read_url_content": "WebFetch",
                       "search_web": "WebSearch", "command_status": "BashOutput", "send_command_input": "Bash",
                       "manage_task": "BashOutput",
                       // Since app 2.39 / IDE 2.10 / agy 1.5.27 its file tools have these names (antigravity.google/docs/hooks).
                       "read_file": "Read", "write_file": "Write", "edit_file": "Edit"],
        .grok: ["run_terminal_command": "Bash", "read_file": "Read", "write": "Write", "search_replace": "Edit",
                "list_dir": "LS", "grep": "Grep", "todo_write": "TodoWrite", "spawn_subagent": "Task",
                "get_command_or_subagent_output": "BashOutput", "kill_command_or_subagent": "KillShell",
                "web_fetch": "WebFetch", "web_search": "WebSearch", "ask_user_question": "AskUserQuestion",
                "enter_plan_mode": "EnterPlanMode", "exit_plan_mode": "ExitPlanMode"],
        .hermes: ["terminal": "Bash", "read_file": "Read", "write_file": "Write", "patch": "Edit", "search_files": "Grep",
                  "web_search": "WebSearch", "web_extract": "WebFetch", "todo": "TodoWrite", "delegate_task": "Task",
                  "clarify": "AskUserQuestion", "process": "BashOutput"],
        .qwen: ["run_shell_command": "Bash", "read_file": "Read", "write_file": "Write", "edit": "Edit",
                "grep_search": "Grep", "glob": "Glob", "list_directory": "LS", "web_fetch": "WebFetch",
                "web_search": "WebSearch", "todo_write": "TodoWrite", "agent": "Task", "monitor": "BashOutput",
                "notebook_edit": "NotebookEdit", "ask_user_question": "AskUserQuestion",
                "enter_plan_mode": "EnterPlanMode", "exit_plan_mode": "ExitPlanMode"],
        // Kiro's hooks name its tools as below, its shell `execute_pwsh` on Windows.
        .kiro: ["execute_bash": "Bash", "execute_pwsh": "Bash", "execute_shell": "Bash", "read_file": "Read",
                "fs_read": "Read", "read_code": "Read", "fs_write": "Write", "write_file": "Write", "str_replace": "Edit",
                "replace_text": "Edit", "append_lines": "Edit", "edit_code": "Edit", "grep_search": "Grep",
                "file_search": "Glob", "find_files": "Glob", "web_fetch": "WebFetch", "web_search": "WebSearch",
                "invoke_sub_agent": "Task", "task_update": "TodoWrite"],
        // Goose's own tools come bare; an extension's as `<extension>__<tool>`.
        .goose: ["shell": "Bash", "developer__shell": "Bash", "write": "Write", "edit": "Edit", "tree": "LS",
                 "read_image": "Read", "delegate": "Task", "load_skill": "Skill", "todo__todo_write": "TodoWrite"],
        .kimi: ["FetchURL": "WebFetch", "TodoList": "TodoWrite", "Agent": "Task", "ReadMediaFile": "Read",
                "TaskOutput": "BashOutput", "TaskStop": "KillShell"],
        .droid: ["Execute": "Bash", "Create": "Write", "ApplyPatch": "Edit", "FetchUrl": "WebFetch",
                 "AskUser": "AskUserQuestion", "ExitSpecMode": "ExitPlanMode"],
        // ZCode's tools take Claude Code's names; its patch tool is an edit, its subagent a task.
        .zcode: ["ApplyPatch": "Edit", "Agent": "Task"],
        // MiniMax Code CLI's tools, its shell `bash` on Windows too.
        .minimax: ["bash": "Bash", "powershell": "PowerShell", "read": "Read", "write": "Write", "edit": "Edit", "grep": "Grep",
                   "glob": "Glob", "web_fetch": "WebFetch", "web_search": "WebSearch", "task": "Task", "todowrite": "TodoWrite",
                   "skill": "Skill", "task_output": "BashOutput", "task_stop": "KillShell", "ask_user": "AskUserQuestion"],
        // Qoder's tools take Claude Code's names; its subagent is a task (#318).
        .qoder: ["Agent": "Task"],
        // The TRAE IDE's own tools (#317): its shell, its edit, its subagent.
        .trae: ["RunCommand": "Bash", "SearchReplace": "Edit", "LS": "LS", "Task": "Task"],
        // TRAE CLI's take Claude Code's names; its subagent is a task.
        .traecli: ["Agent": "Task"],
        .devin: ["exec": "Bash", "read": "Read", "write": "Write", "edit": "Edit", "apply_patch": "Edit", "grep": "Grep",
                 "glob": "Glob", "webfetch": "WebFetch", "todo_write": "TodoWrite", "run_subagent": "Task",
                 "notebook_read": "Read", "notebook_edit": "Edit", "exit_plan_mode": "ExitPlanMode"],
        // Codex's hooks name its shell `Bash` already; its patch tool is an edit.
        .codex: ["apply_patch": "Edit", "shell": "Bash", "local_shell": "Bash", "exec_command": "Bash",
                 "update_plan": "TodoWrite", "view_image": "Read", "web_search": "WebSearch"],
    ]

    static func name(_ provider: ClaudeSessionProvider, _ tool: String) -> String {
        if let known = names[provider]?[tool] { return known }
        if provider == .vibe, let dot = tool.lastIndex(of: "."), !tool.hasPrefix("mcp_") {
            return name(provider, String(tool[tool.index(after: dot)...]))
        }
        if tool.hasPrefix("mcp__") { return String(tool.dropFirst(5)) }
        if tool.hasPrefix("MCP:") { return String(tool.dropFirst(4)) }
        guard let first = tool.first else { return tool }
        return first.uppercased() + tool.dropFirst()
    }

    /// Antigravity's tool arguments under the names Claude Code gives them,
    /// so they are summed up alike; its own one-line summary, when it wrote
    /// one, comes last.
    static func antigravityInput(_ args: [String: Any]) -> [String: Any] {
        var input = args
        // In order, as the Windows and Linux app: when two name one field, the first wins.
        let renames: [(String, String)] = [
            ("CommandLine", "command"), ("AbsolutePath", "file_path"), ("TargetFile", "file_path"), ("Path", "file_path"),
            ("Query", "pattern"), ("Pattern", "pattern"), ("SearchPath", "path"), ("DirectoryPath", "path"),
            ("SearchDirectory", "path"), ("Url", "url"), ("toolSummary", "description"),
        ]
        for (from, to) in renames where input[to] == nil {
            if let value = args[from] { input[to] = value }
        }
        return input
    }

    /// One line on what a tool works on, from the first field that says.
    static func summary(_ tool: String, input: [String: Any]) -> String? {
        if let claude = ClaudeToolSummary.summary(name: tool, input: input) { return claude }
        for key in ["command", "file_path", "filePath", "absolute_path", "path", "pattern", "url", "query", "description"] {
            guard let value = input[key] as? String else { continue }
            let line = value.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard !line.isEmpty else { continue }
            let path = key.lowercased().contains("path")
            return ClaudeToolSummary.clip(path ? (line as NSString).lastPathComponent : line)
        }
        return nil
    }
}
