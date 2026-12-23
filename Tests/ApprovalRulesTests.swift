// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Approval rules for every agent (#513), against the case list the Windows
/// and Linux build tests too.
enum ApprovalRulesTests {
    static let casesPath = "windows/src-tauri/src/sessions/approval_rule_cases.json"

    static func permission(_ item: [String: Any]) -> ClaudePermission {
        let tool = item["tool"] as? String ?? ""
        let text = item["text"] as? String ?? ""
        let content = PermissionContent(full: text, complete: item["complete"] as? Bool ?? true,
                                        originalLength: text.unicodeScalars.count)
        let diffs = (item["paths"] as? [String] ?? []).map { ClaudeFileDiff(path: $0, change: .update) }
        return ClaudePermission(requestID: UUID().uuidString, tool: tool, summary: nil, detail: content.preview,
                                content: content, offersAlways: true, since: Date(), diffs: diffs)
    }

    static func decode(_ value: Any?) -> [ApprovalRules.Rule]? {
        guard let value, let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode([ApprovalRules.Rule].self, from: data)
    }

    static func run(_ suite: TestSuite) {
        suite.run("approval rules: a rule keeps its agents") {
            let choices = ["claude", "codex", "grok"]
            suite.expect(ApprovalRules.agentOrder(["grok", "claude"], choices: choices) == ["claude", "grok"], "in the picker's order")
            suite.expect(ApprovalRules.agentOrder(["qwen", "codex"], choices: choices) == ["codex", "qwen"],
                         "one the picker doesn't list stays, or the rule would hold for all")
            suite.expect(ApprovalRules.agentOrder([], choices: choices).isEmpty, "none means every agent")
        }
        suite.run("approval rules: shared cases") {
            guard let data = FileManager.default.contents(atPath: casesPath),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let cases = json["cases"] as? [[String: Any]], let rules = decode(json["rules"]) else {
                suite.expect(false, "approval rule cases readable at \(casesPath)")
                return
            }
            for item in cases {
                let name = item["name"] as? String ?? "?"
                let agent = ClaudeSessionProvider(rawValue: item["agent"] as? String ?? "claude") ?? .claude
                let got = ApprovalRules.decide(rules, agent: agent, cwd: item["cwd"] as? String ?? "/w/app",
                                               home: "/home/me", permission: permission(item), resolveLinks: false)
                let action = got?.action.rawValue ?? "none"
                suite.expect(action == item["expect"] as? String, "\(name): \(item["expect"] ?? "?"), got \(action)")
                if let rule = item["rule"] as? String {
                    suite.expect(got?.rule.id == rule, "\(name): by \(rule), got \(got?.rule.id ?? "none")")
                }
            }
        }

        suite.run("approval rules: suggested ones match the shared list and start off") {
            guard let data = FileManager.default.contents(atPath: casesPath),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let suggested = decode(json["suggested"]) else {
                suite.expect(false, "suggested rules readable at \(casesPath)")
                return
            }
            suite.expect(ApprovalRules.suggested == suggested, "the Mac suggests what Windows and Linux suggest")
            suite.expect(ApprovalRules.suggested.allSatisfy { !$0.on && $0.id.hasPrefix("suggested.") }, "all off")
            suite.expect(ApprovalRules.rules(from: nil) == ApprovalRules.suggested, "nothing stored: the suggestions")
            suite.expect(ApprovalRules.rules(from: ApprovalRules.json(suggested)) == suggested, "kept as JSON and read back")
        }

        suite.run("approval rules: malformed entries are left out") {
            let stored = #"[{"action":"deny","target":"command","pattern":"sudo"},{"action":"maybe","target":"command","pattern":"x"},{"action":"allow","target":"tool","pattern":"  "},3]"#
            let rules = ApprovalRules.rules(from: stored)
            suite.expect(rules.count == 1 && rules.first?.pattern == "sudo" && rules.first?.on == true,
                         "only the readable rule, on by default")
            suite.expect(ApprovalRules.rules(from: "[]").isEmpty, "an empty list stays empty")
        }

        suite.run("approval rules: flags in any form") {
            let words = { (s: String) in s.split(separator: " ").map(String.init) }
            suite.expect(ApprovalRules.startsWith(words("rm -fr build"), ["rm", "-rf"]), "-fr is -rf")
            suite.expect(ApprovalRules.startsWith(words("rm -r -f build"), ["rm", "-rf"]), "-r -f is -rf")
            suite.expect(!ApprovalRules.startsWith(words("rm -r build"), ["rm", "-rf"]), "-r alone isn't")
            suite.expect(ApprovalRules.startsWith(words("git push origin main --force"), ["git", "push", "--force"]),
                         "a long flag anywhere")
            suite.expect(ApprovalRules.startsWith(words("git push --force=true"), ["git", "push", "--force"]),
                         "a long flag with a value")
            suite.expect(!ApprovalRules.startsWith(words("git push --force-with-lease"), ["git", "push", "--force"]),
                         "another long flag isn't")
            suite.expect(ApprovalRules.startsWith(words("/usr/bin/RM.exe -rf x"), ["rm", "-rf"]), "the program's own name")
        }

        suite.run("approval rules: outside the project") {
            let root = PermissionRisk.Paths(cwd: "/w/app", home: "/home/me", resolveLinks: false)
            suite.expect(!ApprovalRules.commandHits("rm -rf build", pattern: "rm -rf", outside: root), "inside")
            suite.expect(!ApprovalRules.commandHits("rm -rf ./dist", pattern: "rm -rf", outside: root), "inside, dotted")
            suite.expect(ApprovalRules.commandHits("rm -rf ../other", pattern: "rm -rf", outside: root), "a sibling")
            suite.expect(ApprovalRules.commandHits("rm -rf ~", pattern: "rm -rf", outside: root), "home")
            suite.expect(ApprovalRules.commandHits("cd x && rm -rf /", pattern: "rm -rf", outside: root), "in a chain")
            suite.expect(ApprovalRules.commandHits("rm -rf build", pattern: "rm -rf", outside: nil), "anywhere")
        }

        suite.run("approval rules: made from a request") {
            let bash = permission(["tool": "Bash", "text": "npm test -- --watch"])
            let rule = ApprovalRules.rule(from: bash, agent: .codex, cwd: "/w/app")
            suite.expect(rule.action == .allow && rule.target == .command && rule.pattern == "npm test",
                         "Allow, the command's first words")
            suite.expect(rule.folder == "/w/app" && rule.agents == ["codex"], "this project, this agent")
            let ls = ApprovalRules.rule(from: permission(["tool": "Bash", "text": "ls -la src"]), agent: .claude, cwd: "/w/app")
            suite.expect(ls.pattern == "ls", "one word for most programs")
            let edit = ApprovalRules.rule(from: permission(["tool": "Edit", "text": "", "paths": ["/w/app/src/a/b.ts"]]),
                                          agent: .claude, cwd: "/w/app")
            suite.expect(edit.target == .edit && edit.pattern == "src/a", "an edit: its folder in the project")
            let fetch = ApprovalRules.rule(from: permission(["tool": "WebFetch", "text": "https://x"]), agent: .claude, cwd: "")
            suite.expect(fetch.target == .tool && fetch.pattern == "WebFetch" && fetch.folder == nil, "a tool: its name")
        }

        suite.run("approval rules: an answered ask leaves the snapshot, a failed one comes back") {
            let ask = permission(["tool": "Bash", "text": "npm test"])
            let session = NotchPermissionQueueTests.session("s1", [ask])
            let allow = ApprovalRules.Outcome(action: .allow, rule: ApprovalRules.Rule(id: "a", action: .allow,
                                                                                       target: .command, pattern: "npm test"))
            var ruled: [String: ApprovalRules.RuledAsk] = [:]
            let first = ApprovalRules.ruleAsks([session], ruled: &ruled, now: Date()) { _, _ in .rule(allow) }
            suite.expect(first.answers.count == 1 && first.sessions[0].asks.isEmpty, "answered, and gone from the card")
            suite.expect(first.sessions[0].phase == .runningTool && first.cleared == ["s1"], "nothing rings for it")
            let again = ApprovalRules.ruleAsks([session], ruled: &ruled, now: Date()) { _, _ in .rule(allow) }
            suite.expect(again.answers.isEmpty && again.sessions[0].asks.isEmpty, "answered once only")
            ruled[ask.requestID]?.failed = true
            let failed = ApprovalRules.ruleAsks([session], ruled: &ruled, now: Date()) { _, _ in .rule(allow) }
            suite.expect(failed.answers.isEmpty && failed.sessions[0].asks.count == 1, "a failed answer shows its card again")
        }

        suite.run("approval rules: a Grok session that goes on without asking") {
            typealias Own = ApprovalRules.OwnAnswer
            let ask = permission(["tool": "Bash", "text": "npm test"])
            var grok = NotchPermissionQueueTests.session("s1", [ask])
            grok.provider = .grok
            grok.autoMode = true
            func outcome(_ action: ApprovalRules.Action) -> ApprovalRules.Outcome {
                .init(action: action, rule: ApprovalRules.Rule(id: "a", action: action, target: .command, pattern: "npm test"))
            }
            let usual = SessionAutoMode.Settings()
            suite.expect(Own.of(grok, ask, ruling: nil, settings: usual) == .proceed(.autoMode)
                         && Own.of(grok, ask, ruling: nil, settings: .init(autoRun: [], alwaysProceed: [])) == nil,
                         "its no-ask mode answers yes, while the switch is on")
            suite.expect(Own.of(grok, ask, ruling: outcome(.ask), settings: usual) == nil
                         && Own.of(grok, ask, ruling: outcome(.deny), settings: usual) == .rule(outcome(.deny)),
                         "the rules come first, and one that says Ask keeps the card")
            grok.autoMode = false
            suite.expect(Own.of(grok, ask, ruling: nil, settings: usual) == nil
                         && Own.of(grok, ask, ruling: nil, settings: .init(alwaysProceed: [.grok])) == .proceed(.alwaysProceed),
                         "Always proceed covers any of its sessions")
            var question = ask
            question.questions = [ClaudeQuestion(question: "Which?", options: [.init(label: "A"), .init(label: "B")], multiSelect: false)]
            suite.expect(Own.of(grok, question, ruling: nil, settings: .init(alwaysProceed: [.grok])) == nil, "a question never")
            let claude = NotchPermissionQueueTests.session("s2", [ask])
            suite.expect(Own.of(claude, ask, ruling: nil, settings: .init(alwaysProceed: [.claude])) == nil,
                         "the agents whose hooks wait were answered as they came")
            suite.expect(Own.rule(outcome(.deny)).decision == .deny && Own.proceed(.autoMode).decision == .allow
                         && Own.proceed(.alwaysProceed).entry(ask, at: Date()).reason == .alwaysProceed
                         && Own.rule(outcome(.deny)).entry(ask, at: Date()).denied, "and each is told on the session's page")
        }
    }
}
