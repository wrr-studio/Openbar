// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The request for a last line (#658), for every agent but Claude Code and
/// Codex: which hook takes words for the model, in what form each agent reads
/// them, and whether a person sits at the agent. Copilot CLI and Cursor take
/// them only as a session starts. A plugin of the island's own asks for the
/// line itself, with a `line` event. Kept in step with sentence_ask.rs;
/// Tests/Fixtures/session-sentence-agents.json is read by both.
enum SessionSentenceAgents {
    /// How an agent takes words for its model from a hook.
    fileprivate enum Form {
        /// Claude Code's `hookSpecificOutput`, naming this hook.
        case claude(String)
        /// Vibe's, the same in snake case.
        case vibe
        /// What the hook prints, as it is.
        case plain
        /// One field holding the words.
        case field(String)
        /// A step of Google Antigravity's conversation.
        case step
    }

    /// A prompt that takes the request, if a person sits at the agent.
    struct Ask {
        let provider: ClaudeSessionProvider
        /// The process the envelope names, when the hook's own can't be found.
        let pid: Int32
        /// The session's id as the agent gives it, to leave a hidden one be.
        let session: String?
        private let form: Form
        /// The agent's arguments as its plugin gave them, when it runs inside it.
        private let args: [String]?
        /// The agent said itself that a person sits there: Hermes, whose
        /// terminal UI and app run their hooks in a gateway of their own.
        private let sits: Bool

        fileprivate init(provider: ClaudeSessionProvider, pid: Int32, session: String?, form: Form, args: [String]?, sits: Bool) {
            self.provider = provider
            self.pid = pid
            self.session = session
            self.form = form
            self.args = args
            self.sits = sits
        }

        /// What the hook prints, or the plugin gets back: the request in the
        /// agent's own form, unless a person may not sit there. `arguments`
        /// reads the agent process's arguments.
        func answer(arguments: () -> [String]) -> Data? {
            // Codex's `-p` picks a profile.
            if !sits, SessionSentenceAgents.headless(args ?? arguments(), profiles: provider == .codex) { return nil }
            let words = SessionSentence.request
            let body: [String: Any]
            switch form {
            case .plain: return Data(words.utf8)
            case .claude(let hook): body = ["hookSpecificOutput": ["hookEventName": hook, "additionalContext": words]]
            case .vibe: body = ["hook_specific_output": ["additional_context": words]]
            case .field(let name): body = [name: words]
            case .step: body = ["injectSteps": [["systemMessage": ["systemMessage": words]]]]
            }
            return try? JSONSerialization.data(withJSONObject: body)
        }
    }

    /// What an envelope asks the island for, when it is one that takes the request.
    static func read(_ payload: Data) -> Ask? {
        guard AgentHookMessage.isEnvelope(payload),
              let json = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let name = json[AgentHookMessage.key] as? String, let provider = ClaudeSessionProvider(rawValue: name),
              let event = json["event"] as? [String: Any] else { return nil }
        let hook = json["hook"] as? String ?? ""
        func text(_ key: String) -> String? { event[key] as? String }
        var sits = false
        let form: Form
        let prompt: String?
        switch (provider, hook) {
        case (.gemini, "BeforeAgent"): (form, prompt) = (.claude(hook), text("prompt"))
        case (.qwen, "UserPromptSubmit"), (.kimi, "UserPromptSubmit"), (.droid, "UserPromptSubmit"),
             (.devin, "UserPromptSubmit"), (.qoder, "UserPromptSubmit"), (.codebuddy, "UserPromptSubmit"),
             (.zcode, "UserPromptSubmit"), (.minimax, "UserPromptSubmit"), (.traecli, "UserPromptSubmit"),
             (.codex, "UserPromptSubmit"):
            (form, prompt) = (.claude(hook), words(event["prompt"]))
        case (.kiro, "UserPromptSubmit"): (form, prompt) = (.plain, text("prompt"))
        case (.vibe, "pre_agent"): (form, prompt) = (.vibe, text("prompt"))
        case (.hermes, "pre_llm_call"):
            let extra = event["extra"] as? [String: Any]
            switch extra?["platform"] as? String {
            case "tui", "desktop": sits = true
            case "cli": break
            // A chat it answers, an editor's session or a scheduled run.
            default: return nil
            }
            (form, prompt) = (.field("context"), extra?["user_message"] as? String)
        // The first call of a turn: the rest go on with the same words.
        case (.antigravity, "PreInvocation") where (event["invocationNum"] as? NSNumber)?.intValue == 0:
            (form, prompt) = (.step, text("lastUserInput"))
        case (.copilot, "sessionStart"): (form, prompt) = (.field("additionalContext"), text("initialPrompt"))
        case (.cursor, "sessionStart") where event["is_background_agent"] as? Bool != true:
            (form, prompt) = (.field("additional_context"), nil)
        case (.pi, ""), (.ohmypi, ""), (.opencode, ""), (.kilo, ""), (.mimo, ""), (.amp, ""), (.openclaw, ""),
             (.deepseek, ""), (.commandcode, ""):
            guard text("kind") == "line" else { return nil }
            (form, prompt) = (.field("line"), text("text"))
        default: return nil
        }
        // Only the main session's own reply is shown: Kimi names its agent,
        // and a Vibe subagent its session's.
        if let agent = text("agent_id"), !agent.isEmpty, agent != "main" { return nil }
        if text("parent_session_id") != nil { return nil }
        if let prompt, !SessionSentence.takesRequest(prompt) { return nil }
        return Ask(provider: provider, pid: (json["pid"] as? NSNumber)?.int32Value ?? 0,
                   session: text("session") ?? text("session_id") ?? text("sessionId") ?? text("conversationId"),
                   form: form, args: (event["args"] as? [Any])?.map { $0 as? String ?? "" }, sits: sits)
    }

    /// A prompt's words: as they are, or the first of the parts Kimi gives.
    private static func words(_ prompt: Any?) -> String? {
        prompt as? String ?? (prompt as? [[String: Any]])?.lazy.compactMap { $0["text"] as? String }.first
    }

    /// A process's arguments. A program that renames itself, as Kimi Code
    /// does, writes over them and leaves blanks: these go when it is at a
    /// terminal, where only a person reads it.
    static func arguments(of pid: Int32) -> [String] {
        let args = AgentAider.arguments(of: pid)
        return args.contains("") && ClaudeSessionHosts.atTerminal(pid) ? args.filter { !$0.isEmpty } : args
    }

    private static let flags: Set<String> = [
        "--print", "--prompt", "--execute", "--query", "--oneshot", "--no-interactive", "--non-interactive", "--headless",
        "--output-format", "--input-format", "--stream-json", "--json", "--mode", "--acp",
    ]
    private static let commands: Set<String> = [
        "exec", "e", "run", "serve", "server", "acp", "sdk", "mcp", "review", "daemon", "headless",
    ]

    /// Whether an agent may run with nobody at it: told to answer one prompt
    /// and quit, to serve a program, or by a command line that can't be read
    /// (a program that renames itself leaves blanks where its arguments were,
    /// which `arguments(of:)` leaves out at a terminal). An extra line would
    /// break whatever reads its output, so a doubt counts.
    static func headless(_ args: [String], profiles: Bool = false) -> Bool {
        guard !args.isEmpty, !args.contains("") else { return true }
        let told = args.dropFirst()
        let flagged = told.contains { arg in
            if flags.contains(String(arg.prefix { $0 != "=" })) { return true }
            // `-p`, `-x`, `-q` and `-z`, alone or among other letters.
            guard arg.hasPrefix("-") else { return false }
            let letters = arg.utf8.dropFirst()
            return (1...3).contains(letters.count)
                && letters.allSatisfy { (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) }
                && letters.contains { "xqz".utf8.contains($0) || ($0 == UInt8(ascii: "p") && !profiles) }
        }
        // The command comes first, after the script an interpreter runs and
        // maybe one option's value.
        return flagged || told.filter { !$0.hasPrefix("-") }.prefix(3).contains(where: commands.contains)
    }
}
