// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// Approval rules that hold for every agent (#513): Allow, Ask or Deny for a
/// command, a file edit or a tool, in every project or one folder, for every
/// agent or chosen ones. A request that matches Deny is denied at once with a
/// reason the agent can read; Allow is answered at once with no card; Ask,
/// and anything that matches nothing, shows the card as before. Deny beats
/// Ask, and Ask beats Allow. A chained or redirected command never matches
/// Allow: Allow reads a command as safe commands do (#270), Deny and Ask read
/// every part of it. The rules live in Openbar's defaults and change no
/// agent's config. The Windows and Linux app does the same in rules.rs; both
/// run `approval_rule_cases.json`.
enum ApprovalRules {
    enum Action: String, Codable, CaseIterable, Equatable {
        case allow, ask, deny
    }

    /// What a rule looks at.
    enum Target: String, Codable, CaseIterable, Equatable {
        /// A shell command, by its first words.
        case command
        /// A file change, by path or folder.
        case edit
        /// A tool, by its name (`WebFetch`, `mcp__github*`).
        case tool
    }

    /// One rule as `notchSessionApprovalRules` keeps it, the same JSON the
    /// Windows and Linux settings keep under `sessions.approvalRules`.
    struct Rule: Codable, Equatable, Identifiable {
        var id: String
        var action: Action
        var target: Target
        /// The command's first words, the path or folder, or the tool's name.
        var pattern: String
        /// For a command: only when it names a path outside the project.
        var outside: Bool
        /// The folder it holds in; nil for every project.
        var folder: String?
        /// The agents it holds for, by provider key; empty for all.
        var agents: [String]
        var on: Bool

        init(id: String, action: Action, target: Target, pattern: String, outside: Bool = false,
             folder: String? = nil, agents: [String] = [], on: Bool = true) {
            self.id = id
            self.action = action
            self.target = target
            self.pattern = pattern
            self.outside = outside
            self.folder = folder
            self.agents = agents
            self.on = on
        }

        enum CodingKeys: String, CodingKey {
            case id, action, target, pattern, outside, folder, agents, on
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
            action = try c.decode(Action.self, forKey: .action)
            target = try c.decode(Target.self, forKey: .target)
            pattern = try c.decode(String.self, forKey: .pattern)
            outside = try c.decodeIfPresent(Bool.self, forKey: .outside) ?? false
            folder = try c.decodeIfPresent(String.self, forKey: .folder)
            agents = try c.decodeIfPresent([String].self, forKey: .agents) ?? []
            on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? true
        }
    }

    /// What a rule did to a request.
    struct Outcome: Equatable {
        let action: Action
        let rule: Rule

        /// What the notice and the session's page call the rule: its pattern.
        var label: String { rule.pattern }

        /// The reason the agent reads when a rule denies it.
        var message: String {
            "Denied by an Openbar rule (\(rule.pattern)). Don't try this again; ask the user if it's needed."
        }
    }

    // MARK: Deciding

    /// The rule a request falls under, Deny first, then Ask, then Allow; nil
    /// when no rule holds, and the card shows as before. Questions and plans
    /// are never ruled on: only the person answers them.
    static func decide(_ rules: [Rule], agent: ClaudeSessionProvider, cwd: String, home: String,
                       permission: ClaudePermission, resolveLinks: Bool = true) -> Outcome? {
        guard permission.questions.isEmpty, permission.tool != ClaudeToolSummary.planTool else { return nil }
        let held = rules.filter { $0.on && applies($0, agent: agent, cwd: cwd, home: home) }
        for action in [Action.deny, .ask, .allow] {
            if let rule = held.first(where: {
                $0.action == action && matches($0, permission: permission, cwd: cwd, home: home, resolveLinks: resolveLinks)
            }) {
                return Outcome(action: action, rule: rule)
            }
        }
        return nil
    }

    /// Whether the rule holds for this agent and folder.
    static func applies(_ rule: Rule, agent: ClaudeSessionProvider, cwd: String, home: String) -> Bool {
        if !rule.agents.isEmpty, !rule.agents.contains(agent.rawValue) { return false }
        guard let folder = rule.folder?.trimmingCharacters(in: .whitespaces), !folder.isEmpty else { return true }
        return within(folder, cwd, home: home)
    }

    /// Whether `path` is the folder or inside it, `~` read as home.
    static func within(_ folder: String, _ path: String, home: String) -> Bool {
        guard !path.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let paths = PermissionRisk.Paths(cwd: "/", home: home, resolveLinks: false)
        var folder = paths.absolute(folder)
        let path = paths.absolute(path)
        while folder.count > 1, folder.hasSuffix("/") { folder.removeLast() }
        return path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    /// The whole text of the request: what the card would show in full.
    static func fullText(_ permission: ClaudePermission) -> String {
        permission.content?.full ?? permission.detail
    }

    /// Whether the island read the request whole: Allow never answers what
    /// nobody could read in full (#224).
    static func complete(_ permission: ClaudePermission) -> Bool {
        permission.content?.complete ?? true
    }

    static func matches(_ rule: Rule, permission: ClaudePermission, cwd: String, home: String,
                        resolveLinks: Bool) -> Bool {
        let kind = PermissionRisk.Kind(tool: permission.tool)
        switch rule.target {
        case .command:
            guard kind == .command, let pattern = SafeCommands.cleaned(rule.pattern) else { return false }
            let text = fullText(permission)
            if rule.action == .allow {
                return complete(permission) && !rule.outside && SafeCommands.matches(text, allowed: [pattern])
            }
            let root = PermissionRisk.Paths(cwd: cwd, home: home, resolveLinks: resolveLinks)
            return commandHits(text, pattern: pattern, outside: rule.outside ? root : nil)
        case .edit:
            guard kind == .write || kind == .delete else { return false }
            let paths = editPaths(permission)
            guard !paths.isEmpty else { return false }
            let root = PermissionRisk.Paths(cwd: cwd, home: home, resolveLinks: false)
            let hit = { (path: String) in pathHits(rule.pattern, path: path, root: root) }
            return rule.action == .allow ? complete(permission) && paths.allSatisfy(hit) : paths.contains(where: hit)
        case .tool:
            let pattern = rule.pattern.trimmingCharacters(in: .whitespaces)
            return !pattern.isEmpty && (rule.action != .allow || complete(permission))
                && PermissionRules.glob(pattern, permission.tool, slash: true)
        }
    }

    /// The files a change touches: its diffs, or the paths its text names.
    static func editPaths(_ permission: ClaudePermission) -> [String] {
        let fromDiffs = permission.diffs.flatMap { [$0.path] + [$0.movedTo].compactMap { $0 } }.filter { !$0.isEmpty }
        return fromDiffs.isEmpty ? PermissionRisk.paths(in: fullText(permission)) : fromDiffs
    }

    /// Whether a path is the rule's file, inside its folder, or matches its
    /// glob. A relative pattern is read from the project's folder.
    static func pathHits(_ pattern: String, path: String, root: PermissionRisk.Paths) -> Bool {
        let pattern = pattern.trimmingCharacters(in: .whitespaces)
        guard !pattern.isEmpty else { return false }
        let target = root.absolute(path)
        if pattern.contains("*") || pattern.contains("?") {
            let wanted = pattern.hasPrefix("/") || pattern.hasPrefix("~")
                ? root.absolute(pattern)
                // `*.env` and `**/secrets/*` hold anywhere in the project.
                : root.absolute(".") + "/" + pattern
            let name = (target as NSString).lastPathComponent
            return PermissionRules.glob(wanted, target, slash: true)
                || (!pattern.contains("/") && PermissionRules.glob(pattern, name, slash: false))
        }
        return within(root.absolute(pattern), target, home: root.home)
    }

    // MARK: Commands

    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "ksh", "pwsh", "powershell", "cmd"]

    /// Whether any part of a command starts with the pattern's words: a part
    /// is what `;`, `&&`, `|`, a newline, `$( )` or backticks split off, past
    /// wrappers like `env` and `nohup`, and a shell's own `-c` script is read
    /// the same way. The pattern's flags may come in any order and form
    /// (`-rf` holds for `-fr` and `-r -f`). With `outside`, only when the part
    /// names a path outside the project.
    static func commandHits(_ command: String, pattern: String, outside: PermissionRisk.Paths?) -> Bool {
        hits(command, wanted: pattern.split(separator: " ").map(String.init), outside: outside, depth: 0)
    }

    private static func hits(_ command: String, wanted: [String], outside: PermissionRisk.Paths?, depth: Int) -> Bool {
        guard depth <= 4 else { return false }
        for segment in ShellScript.parse(command) {
            let words = ShellScript.command(segment.words)
            guard let first = words.first else { continue }
            let name = ShellScript.name(first)
            if shells.contains(name), let at = words.firstIndex(where: { word in
                let w = word.lowercased()
                return w == "/c" || w == "-command" || w == "-c"
                    || (w.hasPrefix("-") && !w.hasPrefix("--") && w.hasSuffix("c") && w.count <= 4)
            }) {
                let script = words[(at + 1)...].joined(separator: " ")
                if hits(script, wanted: wanted, outside: outside, depth: depth + 1) { return true }
                continue
            }
            // `sudo rm -rf /` is `rm -rf /` too, unless the pattern is `sudo`.
            var start = 0
            if name == "sudo", wanted.first.map(ShellScript.name) != "sudo" {
                start = 1
                while start < words.count, words[start].hasPrefix("-") { start += 1 }
            }
            let rest = Array(words[min(start, words.count)...])
            guard startsWith(rest, wanted) else { continue }
            guard let root = outside else { return true }
            let arguments = rest.dropFirst().filter { !$0.hasPrefix("-") }
            if arguments.contains(where: { !root.inside($0) }) || segment.redirects.contains(where: { !root.inside($0) }) {
                return true
            }
        }
        return false
    }

    /// The command's name, then the pattern's other words in order among its
    /// arguments, and every flag of the pattern among its flags.
    static func startsWith(_ words: [String], _ wanted: [String]) -> Bool {
        guard let first = words.first, let name = wanted.first, ShellScript.name(first) == ShellScript.name(name)
        else { return false }
        let rest = words.dropFirst()
        let arguments = rest.filter { !$0.hasPrefix("-") }
        let plain = wanted.dropFirst().filter { !$0.hasPrefix("-") }
        guard arguments.count >= plain.count, zip(arguments, plain).allSatisfy({ $0 == $1 }) else { return false }
        let short = rest.filter { $0.hasPrefix("-") && !$0.hasPrefix("--") }.flatMap { $0.dropFirst() }
        return wanted.dropFirst().filter { $0.hasPrefix("-") }.allSatisfy { flag in
            if flag.hasPrefix("--") {
                let long = String(flag.dropFirst(2))
                return rest.contains { word in
                    guard word.hasPrefix("--") else { return false }
                    let given = word.dropFirst(2)
                    return given == long || given.hasPrefix(long + "=")
                }
            }
            return flag.dropFirst().allSatisfy { short.contains($0) }
        }
    }

    // MARK: Settings

    /// The rules as the defaults keep them, as JSON; a malformed one is left
    /// out. Nothing stored means the suggested rules, all off.
    static func rules(from json: String?) -> [Rule] {
        guard let json, let data = json.data(using: .utf8),
              let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return suggested }
        var seen: Set<String> = []
        return list.enumerated().compactMap { index, item -> Rule? in
            guard item is [String: Any], JSONSerialization.isValidJSONObject(item),
                  let one = try? JSONSerialization.data(withJSONObject: item),
                  var rule = try? JSONDecoder().decode(Rule.self, from: one),
                  !rule.pattern.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            // Every rule has its own id, which the settings' list goes by.
            if rule.id.isEmpty || seen.contains(rule.id) { rule.id = "rule.at.\(index)" }
            seen.insert(rule.id)
            return rule
        }
    }

    static func rules(defaults: UserDefaults) -> [Rule] {
        rules(from: defaults.string(forKey: DefaultsKey.notchSessionsApprovalRules))
    }

    static func save(_ rules: [Rule], defaults: UserDefaults = .standard) {
        defaults.set(json(rules), forKey: DefaultsKey.notchSessionsApprovalRules)
    }

    static func json(_ rules: [Rule]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(rules)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// Whether a rule may be saved; for a command, plain words as safe
    /// commands take (#270).
    static func cleanedPattern(_ target: Target, _ text: String) -> String? {
        if target == .command { return SafeCommands.cleaned(text) }
        let pattern = text.trimmingCharacters(in: .whitespaces)
        guard !pattern.isEmpty, pattern.count <= 260, !pattern.contains(where: \.isNewline) else { return nil }
        return pattern
    }

    /// Suggested rules, all off until turned on; the same list as
    /// `suggested` in approval_rule_cases.json, which the tests compare.
    static let suggested: [Rule] = [
        Rule(id: "suggested.rm-outside", action: .deny, target: .command, pattern: "rm -rf", outside: true, on: false),
        Rule(id: "suggested.push-force", action: .deny, target: .command, pattern: "git push --force", on: false),
        Rule(id: "suggested.sudo", action: .deny, target: .command, pattern: "sudo", on: false),
        Rule(id: "suggested.ls", action: .allow, target: .command, pattern: "ls", on: false),
        Rule(id: "suggested.cat", action: .allow, target: .command, pattern: "cat", on: false),
        Rule(id: "suggested.git-status", action: .allow, target: .command, pattern: "git status", on: false),
        Rule(id: "suggested.git-diff", action: .allow, target: .command, pattern: "git diff", on: false),
        Rule(id: "suggested.git-log", action: .allow, target: .command, pattern: "git log", on: false),
    ]

    /// The rules as last read from the defaults, for the queues that answer requests.
    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var value: [Rule] = []

        var rules: [Rule] {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    static let shared = Box()

    /// The rule the current settings put this request under.
    static func ruling(agent: ClaudeSessionProvider, cwd: String, permission: ClaudePermission,
                       local: Bool = true) -> Outcome? {
        let rules = shared.rules
        guard !rules.isEmpty else { return nil }
        return decide(rules, agent: agent, cwd: cwd, home: NSHomeDirectory(), permission: permission,
                      resolveLinks: local)
    }

    // MARK: Asks already shown

    /// An ask an approval rule answers after it was published (#513).
    struct RuledAsk: Equatable {
        var failed = false
        let at: Date
    }

    /// How the island answers an ask by itself: an approval rule's word, or
    /// yes to all of a session's (#513, #602).
    enum OwnAnswer: Equatable {
        case rule(Outcome)
        case proceed(ClaudeLetThrough.Reason)

        var decision: ClaudeHookMessage.Decision {
            if case .rule(let outcome) = self, outcome.action == .deny { return .deny }
            return .allow
        }

        /// As the session's page lists it.
        func entry(_ permission: ClaudePermission, at date: Date) -> ClaudeLetThrough {
            switch self {
            case .rule(let outcome): return ClaudeLetThrough(permission, at: date, outcome: outcome)
            case .proceed(let reason): return ClaudeLetThrough(permission, at: date, reason: reason)
            }
        }

        /// The rules come first, and one that says Ask keeps the card. Then
        /// the no-ask mode and Always proceed, for an agent asked with keys:
        /// the hooks the others hold were answered as they came.
        static func of(_ session: ClaudeSession, _ ask: ClaudePermission, ruling: Outcome?,
                       settings: SessionAutoMode.Settings) -> OwnAnswer? {
            if let ruling { return ruling.action == .ask ? nil : .rule(ruling) }
            guard session.provider == .grok, !ask.asksQuestions else { return nil }
            return settings.passes(session.provider, autoMode: session.autoMode).map { .proceed($0) }
        }
    }

    /// What the island answers itself among published asks, and the sessions without them.
    struct RuledOut {
        var sessions: [ClaudeSession]
        var answers: [(session: String, permission: ClaudePermission, answer: OwnAnswer)]
        /// Sessions left with no ask: their "needs permission" rings for nothing.
        var cleared: Set<String>
    }

    /// Takes out of the sessions each ask the island answers itself,
    /// before anything shows it, sounds for it or sends it to the phone,
    /// and lists its answer: the agents answered with keys (Gemini CLI,
    /// Copilot CLI, Grok CLI), and a card already shown when the rule was made. An ask
    /// whose answer didn't go (a terminal that takes no keys) keeps its card,
    /// which says to answer there.
    static func ruleAsks(_ sessions: [ClaudeSession], ruled: inout [String: RuledAsk], now: Date,
                         decide: (ClaudeSession, ClaudePermission) -> OwnAnswer?) -> RuledOut {
        var out = RuledOut(sessions: [], answers: [], cleared: [])
        var present: Set<String> = []
        for var session in sessions {
            let asks = session.asks
            var kept: [ClaudePermission] = []
            for ask in asks {
                present.insert(ask.requestID)
                if let known = ruled[ask.requestID] {
                    if known.failed { kept.append(ask) }
                    continue
                }
                if let answer = decide(session, ask) {
                    ruled[ask.requestID] = RuledAsk(at: now)
                    out.answers.append((session.id, ask, answer))
                } else {
                    kept.append(ask)
                }
            }
            if kept.count < asks.count {
                session.permission = kept.first
                session.laterAsks = Array(kept.dropFirst())
                if kept.isEmpty {
                    if session.phase == .waitingPermission { session.phase = .runningTool }
                    out.cleared.insert(session.id)
                }
            }
            out.sessions.append(session)
        }
        ruled = ruled.filter { present.contains($0.key) || now.timeIntervalSince($0.value.at) < 60 }
        return out
    }

    // MARK: Making a rule

    /// The rule "Make a rule…" filled in, waiting for the settings' form to
    /// take it. Main thread.
    final class Draft: ObservableObject {
        @Published var rule: Rule?
    }

    static let draft = Draft()

    /// Programs whose second word says what runs: `git status`, `npm test`.
    static let twoWords: Set<String> = ["git", "npm", "pnpm", "yarn", "bun", "npx", "cargo", "go", "swift", "make",
                                        "docker", "kubectl", "gh", "pip", "uv", "dotnet", "gradle", "mvn"]

    /// A new rule filled in from a waiting request ("Make a rule…"): Allow,
    /// this agent, this project, and the command's first words, the changed
    /// file's folder, or the tool. The same as ruleFrom in approvalRules.ts.
    static func rule(from permission: ClaudePermission, agent: ClaudeSessionProvider, cwd: String) -> Rule {
        let kind = PermissionRisk.Kind(tool: permission.tool)
        var target = Target.tool
        var pattern = permission.tool
        if kind == .command {
            target = .command
            let text = fullText(permission)
            let script = CodexSessionState.approvalScript(text) ?? text
            let first = script.split(whereSeparator: { ";&|<>`$(\n\r".contains($0) }).first.map(String.init) ?? ""
            let words = first.split(whereSeparator: \.isWhitespace).map(String.init)
            // The program's own name, without its folder or `.exe`.
            var name = words.first.flatMap { $0.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last }
                .map(String.init) ?? ""
            if name.lowercased().hasSuffix(".exe") { name = String(name.dropLast(4)) }
            let second = words.count > 1 ? words[1] : nil
            if twoWords.contains(name.lowercased()), let second, !second.hasPrefix("-"),
               second.range(of: #"^[\w:.@/-]+$"#, options: .regularExpression) != nil {
                pattern = SafeCommands.cleaned("\(name) \(second)") ?? ""
            } else {
                pattern = SafeCommands.cleaned(name) ?? ""
            }
        } else if kind == .write || kind == .delete {
            target = .edit
            let path = editPaths(permission).first ?? ""
            pattern = path.isEmpty ? "" : folder(of: path, cwd: cwd)
        }
        return Rule(id: "rule.\(UUID().uuidString)", action: .allow, target: target, pattern: pattern,
                    folder: cwd.isEmpty ? nil : cwd, agents: [agent.rawValue])
    }

    /// The agents a rule keeps, in the picker's order. One the picker doesn't
    /// list stays too: without it, a rule made from that agent's own card
    /// would hold for every agent.
    static func agentOrder(_ picked: Set<String>, choices: [String]) -> [String] {
        choices.filter(picked.contains) + picked.subtracting(choices).sorted()
    }

    /// A path's folder, from the project when it lies in it; a file at the
    /// project's top is a rule for itself.
    static func folder(of path: String, cwd: String) -> String {
        let root = cwd.hasSuffix("/") ? String(cwd.dropLast()) : cwd
        let parent = (path as NSString).deletingLastPathComponent
        let inside = !root.isEmpty && (parent == root || parent.hasPrefix(root + "/"))
        if inside {
            return parent == root ? String(path.dropFirst(root.count + 1)) : String(parent.dropFirst(root.count + 1))
        }
        return parent.isEmpty ? path : parent
    }
}
