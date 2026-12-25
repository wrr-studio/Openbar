// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Kilo Code in the Sessions list (#315): what the island's plugin in Kilo
/// sends (OpenCode's events, as Kilo is a fork of it; payloads as Kilo CLI
/// 7.8.40 sent them), its permissions, questions and plans held for the
/// island, the answers it gets back, its editors' sessions, the file Install
/// writes into Kilo's plugins folder and Remove takes away, how Kilo is
/// found, and its name.
enum KiloAgentTests {
    static func run(_ suite: TestSuite) {
        suite.run("kilo: plugin events") { events(suite) }
        suite.run("kilo: permissions, questions and plans") { asks(suite) }
        suite.run("kilo: editors") { editors(suite) }
        suite.run("kilo: Kilo Desktop") { desktop(suite) }
        suite.run("kilo: installer") { installer(suite) }
        suite.run("kilo: named in its settings") { settings(suite) }
        suite.run("kilo: presence and names") { names(suite) }
    }

    typealias T = AgentHookSessionTests
    static var now: Date { T.now }
    static let session = "ses_dbcf7c787ffeTO60pBf6BPlgY4"

    static func envelope(_ event: [String: Any], pid: Int = 94421) -> Data {
        var event = event
        event["session"] = event["session"] ?? session
        event["directory"] = "/Users/someone/code/relay-worker"
        return T.envelope("kilo", pid: pid, event)
    }

    static func send(_ tracker: AgentHookSessions, _ event: [String: Any], policy: ClaudeContentPolicy = T.on,
                     at date: Date = now, pid: Int = 94421) {
        T.feed(tracker, envelope(event, pid: pid), policy: policy, at: date)
    }

    static func events(_ suite: TestSuite) {
        let tracker = AgentHookSessions()
        send(tracker, ["kind": "created"])
        send(tracker, ["kind": "client", "client": "cli"])
        send(tracker, ["kind": "prompt", "text": "run echo hello-kilo"])
        send(tracker, ["kind": "status", "status": "busy"])
        send(tracker, ["kind": "message", "id": "msg_1", "model": "mock-model",
                       "tokens": ["input": 1200, "output": 40, "reasoning": 0, "cache": ["read": 0, "write": 0]]])
        var listed = T.snapshot(tracker).sessions
        suite.expect(listed.count == 1 && listed[0].id == "kilo:\(session)" && listed[0].provider == .kilo
                     && listed[0].project == "relay-worker" && listed[0].pid == 94421 && listed[0].model == "mock-model"
                     && listed[0].chat.map(\.text) == ["run echo hello-kilo"] && listed[0].phase.isActive
                     && listed[0].editor == nil,
                     "a turn lists the session in its folder with its prompt and model: \(listed)")
        send(tracker, ["kind": "tool", "call": "call_1", "tool": "bash", "status": "running",
                       "input": ["command": "echo hello-kilo", "description": "Run the command"]])
        listed = T.snapshot(tracker).sessions
        suite.expect(listed[0].phase == .runningTool && listed[0].currentTool?.name == "Bash"
                     && listed[0].currentTool?.summary == "echo hello-kilo",
                     "its shell runs as Bash with its command: \(String(describing: listed[0].currentTool))")
        send(tracker, ["kind": "tool", "call": "call_1", "tool": "bash", "status": "completed"])
        send(tracker, ["kind": "tool", "call": "call_2", "tool": "apply_patch", "status": "running", "input": ["filePath": "/x/a.ts"]])
        suite.expect(T.snapshot(tracker).sessions[0].currentTool?.name == "Edit", "apply_patch reads as Edit")
        send(tracker, ["kind": "tool", "call": "call_2", "tool": "apply_patch", "status": "error"])
        send(tracker, ["kind": "reply", "text": "Done. Tool said: hello-kilo"])
        send(tracker, ["kind": "title", "title": "Retry failed webhooks"])
        send(tracker, ["kind": "status", "status": "idle"])
        listed = T.snapshot(tracker).sessions
        suite.expect(listed[0].phase == .finished && listed[0].lastText == "Done. Tool said: hello-kilo"
                     && listed[0].title == "Retry failed webhooks",
                     "the turn's end finishes it with its reply and title: \(listed[0].phase)")
        let hidden = AgentHookSessions()
        send(hidden, ["kind": "created"], policy: T.off)
        send(hidden, ["kind": "prompt", "text": "secret plan"], policy: T.off)
        send(hidden, ["kind": "reply", "text": "secret answer"], policy: T.off)
        send(hidden, ["kind": "title", "title": "Secret title"], policy: T.off)
        let quiet = T.snapshot(hidden, previews: true).sessions.first
        suite.expect(quiet?.chat.isEmpty == true && quiet?.lastText == nil && quiet?.title != "Secret title",
                     "without previews neither the prompt, the reply nor the title is kept")
        send(tracker, ["kind": "error"])
        suite.expect(!T.snapshot(tracker).sessions[0].phase.isActive, "a failed turn ends it")
        // A terminal shows one session: the plugin takes the others, done, off the island.
        send(tracker, ["kind": "deleted"])
        suite.expect(T.snapshot(tracker).sessions.isEmpty, "the session leaving takes the row away")
        send(tracker, ["kind": "created"])
        send(tracker, ["kind": "client", "client": "cli"])
        send(tracker, ["kind": "status", "status": "busy"])
        suite.expect(T.snapshot(tracker).sessions.first?.phase.isActive == true, "and it comes back once it works again")
        tracker.prune(now: now) { _ in false }
        suite.expect(T.snapshot(tracker).sessions.isEmpty, "a kilo that quit leaves no row")
        let listen = T.envelope("kilo", pid: 94421, ["kind": "listen"])
        suite.expect(AgentHookMessage.waits(listen) && AgentHookMessage.decode(listen, now: now, policy: T.on)?.listens == true,
                     "the plugin's listening connection is held for replies")
    }

    static func asks(_ suite: TestSuite) {
        let tracker = AgentHookSessions()
        send(tracker, ["kind": "created"])
        send(tracker, ["kind": "status", "status": "busy"])
        let ask = envelope(["kind": "permission", "id": "per_2430838f4001mrP3bvK1VAeQ6y", "permission": "bash",
                            "permissionContentComplete": true, "permissionDetailLength": 15,
                            "patterns": ["echo hello-kilo"], "always": ["echo *"],
                            "metadata": ["command": "echo hello-kilo", "commandComplete": true, "commandLength": 15]])
        suite.expect(AgentHookMessage.waits(ask), "a permission is held for the island's answer")
        let decoded = AgentHookMessage.decode(ask, now: now, policy: T.off)
        suite.expect(decoded?.permission?.session == session && decoded?.permission?.request == "per_2430838f4001mrP3bvK1VAeQ6y",
                     "it names its session and request")
        T.feed(tracker, ask, policy: T.off, at: now)
        var waiting = T.snapshot(tracker).sessions[0]
        suite.expect(waiting.phase == .waitingPermission && waiting.permission?.tool == "Bash"
                     && waiting.permission?.content?.full == "echo hello-kilo" && waiting.permission?.content?.complete == true
                     && waiting.permission?.offersAlways == true && waiting.waitingFor == nil,
                     "the card shows the command and answers here, Always included: \(String(describing: waiting.permission))")
        send(tracker, ["kind": "permissionReplied", "id": "per_2430838f4001mrP3bvK1VAeQ6y"])
        suite.expect(T.snapshot(tracker).sessions[0].permission == nil, "answered in Kilo first, the card goes")
        // A folder outside the project: Kilo asks for it by its pattern.
        T.feed(tracker, envelope(["kind": "permission", "id": "per_2", "permission": "external_directory",
                                  "permissionContentComplete": true, "permissionDetailLength": 32,
                                  "patterns": ["/private/tmp/ob315/.kilo/plans/*"], "always": ["/private/tmp/ob315/.kilo/plans/*"],
                                  "metadata": ["filepath": "/private/tmp/ob315/.kilo/plans/retry-webhooks.md"]]), at: now)
        waiting = T.snapshot(tracker).sessions[0]
        suite.expect(waiting.permission?.tool == "Folder" && waiting.permission?.content?.full == "/private/tmp/ob315/.kilo/plans/*"
                     && waiting.permission?.content?.complete == true,
                     "a folder outside the project shows its pattern: \(String(describing: waiting.permission))")
        send(tracker, ["kind": "permissionReplied", "id": "per_2"])
        let question = envelope(["kind": "ask", "id": "que_243089dd6001n6PQRNL2ac4Y7J", "questions": [
            ["question": "Which color should the button be?", "header": "Color", "multiSelect": false,
             "options": [["label": "Blue", "description": "Calm"], ["label": "Green", "description": "Fresh"]]],
            ["question": "Which size?", "header": "Size", "multiSelect": false,
             "options": [["label": "Small", "description": "S"], ["label": "Large", "description": "L"]]],
        ]])
        suite.expect(AgentHookMessage.waits(question), "a question is held too")
        T.feed(tracker, question, policy: T.off, at: now)
        waiting = T.snapshot(tracker).sessions[0]
        suite.expect(waiting.permission?.asksQuestions == true && waiting.permission?.questions.count == 2
                     && waiting.permission?.questions.first?.options.map(\.label) == ["Blue", "Green"]
                     && waiting.permission?.questions.first?.header == "Color",
                     "its questions show with their options: \(String(describing: waiting.permission?.questions))")
        func reply(_ decision: ClaudeHookMessage.Decision, _ questions: [ClaudeQuestion] = []) -> String? {
            AgentKilo.reply(decision, questions: questions).map { String(decoding: $0, as: UTF8.self) }
        }
        let asked = waiting.permission?.questions ?? []
        suite.expect(reply(.allow) == #"{"reply":"once"}"# && reply(.allowAlways) == #"{"reply":"always"}"#
                     && reply(.deny) == #"{"reply":"reject"}"#,
                     "a permission gets once, always or reject, as OpenCode's")
        suite.expect(reply(.answer(["Which color should the button be?": ["Blue"], "Which size?": ["Large"]]), asked)
                        == #"{"answers":{"Which color should the button be?":["Blue"],"Which size?":["Large"]}}"#
                     && reply(.answer(["Which color should the button be?": ["Blue"]]), asked) == nil
                     && reply(.deny, asked) == #"{"reply":"reject"}"# && reply(.allow, asked) == nil,
                     "questions get the picked labels by question, every one answered, or reject; never an allow")
        send(tracker, ["kind": "permissionReplied", "id": "que_243089dd6001n6PQRNL2ac4Y7J"])
        suite.expect(T.snapshot(tracker).sessions[0].permission == nil, "questions answered in Kilo first go too")
        // Kilo's question once a plan is written comes as the plan's card, its text read from the plan file.
        let plan = "# Retry failed webhooks\n\n1. Add a backoff helper\n2. Retry failed deliveries\n3. Test it\n"
        let card = envelope(["kind": "permission", "id": "que_2431141400017J0ADzEbeqB5kq", "permission": "plan",
                             "permissionContentComplete": true, "permissionDetailLength": plan.unicodeScalars.count,
                             "patterns": [plan], "metadata": [String: Any](), "always": [String]()])
        suite.expect(AgentHookMessage.waits(card), "the plan's card is held for the island")
        T.feed(tracker, card, policy: T.off, at: now)
        waiting = T.snapshot(tracker).sessions[0]
        suite.expect(waiting.permission?.tool == ClaudeToolSummary.planTool && waiting.permission?.asksQuestions == false
                     && waiting.permission?.content?.full == plan && waiting.permission?.content?.complete == true
                     && waiting.permission?.summary == "Retry failed webhooks" && waiting.permission?.offersAlways == false,
                     "the plan shows whole, titled by its heading: \(String(describing: waiting.permission))")
        suite.expect(reply(.approvePlan(.acceptEdits)) == #"{"reply":"once"}"# && reply(.deny) == #"{"reply":"reject"}"#,
                     "approved it goes on (Kilo's Continue here), turned down it keeps refining")
        suite.expect(ClaudeSessionProvider.kilo.answersPermissions && ClaudeSessionProvider.kilo.pluginWaitsForAnswers
                     && ClaudeSessionProvider.kilo.pluginAsksQuestions
                     && ClaudeSessionProvider.kilo.reportsThroughPlugin && ClaudeSessionProvider.kilo.takesRepliesDirectly,
                     "answered and replied to through its plugin")
        let other = T.envelope("kilo", pid: 1, ["kind": "status", "status": "busy", "session": "s2"])
        suite.expect(!AgentHookMessage.waits(other), "only what waits for an answer is held")
    }

    static func editors(_ suite: TestSuite) {
        // Kilo Code in VS Code runs `kilo serve`, which says so (KILO_CLIENT=vscode).
        let tracker = AgentHookSessions()
        send(tracker, ["kind": "created"], pid: 7001)
        send(tracker, ["kind": "client", "client": "vscode"], pid: 7001)
        send(tracker, ["kind": "prompt", "text": "add a retry"], pid: 7001)
        send(tracker, ["kind": "status", "status": "busy"], pid: 7001)
        var listed = T.snapshot(tracker, host: .app("com.microsoft.VSCode")).sessions
        suite.expect(listed.count == 1 && listed[0].editor == "VS Code" && listed[0].phase.isActive,
                     "a session of the extension names its editor: \(String(describing: listed.first?.editor))")
        T.feed(tracker, envelope(["kind": "permission", "id": "per_9", "permission": "bash", "permissionContentComplete": true,
                                  "patterns": ["npm test"], "always": ["npm *"],
                                  "metadata": ["command": "npm test", "commandComplete": true, "commandLength": 8]], pid: 7001), at: now)
        listed = T.snapshot(tracker, host: .app("com.microsoft.VSCode")).sessions
        suite.expect(listed[0].permission?.content?.full == "npm test" && listed[0].waitingFor == nil,
                     "its requests are answered on the island too, as the engine is the same")
        send(tracker, ["kind": "permissionReplied", "id": "per_9"], pid: 7001)
        send(tracker, ["kind": "status", "status": "idle"], pid: 7001)
        tracker.prune(now: now.addingTimeInterval(60)) { _ in true }
        suite.expect(T.snapshot(tracker).sessions.count == 1, "the editor's engine keeps it while it is fresh")
        tracker.prune(now: now.addingTimeInterval(AgentHookSessions.quietFor * 2)) { _ in true }
        suite.expect(T.snapshot(tracker).sessions.isEmpty, "and lets it go once long quiet, as the engine outlives it")
        suite.expect(AgentKilo.inEditor("vscode") && AgentKilo.inEditor("jetbrains") && !AgentKilo.inEditor("cli")
                     && !AgentKilo.inEditor(nil), "only the extensions' clients are editors")
        // A terminal's session that is quiet stays while its kilo runs.
        let cli = AgentHookSessions()
        send(cli, ["kind": "created"])
        send(cli, ["kind": "client", "client": "cli"])
        send(cli, ["kind": "status", "status": "idle"])
        cli.prune(now: now.addingTimeInterval(AgentHookSessions.quietFor * 2)) { _ in true }
        suite.expect(T.snapshot(cli).sessions.count == 1, "a terminal's session stays as long as its kilo runs")
    }

    /// Kilo Desktop (#640): one `kilo serve` for all its sessions, under the app.
    static func desktop(_ suite: TestSuite) {
        let tracker = AgentHookSessions()
        for id in ["ses_a", "ses_b"] {
            send(tracker, ["kind": "created", "session": id], pid: 7002)
            send(tracker, ["kind": "client", "client": "desktop", "session": id], pid: 7002)
            send(tracker, ["kind": "status", "status": "busy", "session": id], pid: 7002)
            send(tracker, ["kind": "status", "status": "idle", "session": id], pid: 7002)
        }
        let listed = T.snapshot(tracker, host: .app(ClaudeSessionHosts.kiloDesktop)).sessions
        suite.expect(listed.count == 2 && listed.allSatisfy { $0.editor == "Kilo Desktop" && $0.host.displayName == "Kilo Desktop" },
                     "its sessions are listed side by side, in Kilo Desktop: \(listed.map(\.host))")
        tracker.prune(now: now.addingTimeInterval(60)) { _ in true }
        suite.expect(T.snapshot(tracker).sessions.count == 2, "both stay while fresh")
        tracker.prune(now: now.addingTimeInterval(AgentHookSessions.quietFor * 2)) { _ in true }
        suite.expect(T.snapshot(tracker).sessions.isEmpty, "and go once long quiet, as the app's engine outlives them")
        suite.expect(AgentKilo.outlived(AgentKilo.desktopClient) && !AgentKilo.inEditor(AgentKilo.desktopClient)
                     && AgentKilo.outlived("vscode") && !AgentKilo.outlived("cli") && !AgentKilo.outlived(nil)
                     && AgentKilo.source.contains(#"KILO_APP_NAME === "kilo-desktop" ? "desktop""#),
                     "the plugin tells the app by the name its engine carries")
        suite.expect(AgentKilo.project("/Users/a/Library/Application Support/Kilo Desktop/plugins/kilo.core/agent/runtime") == "Kilo task"
                     && AgentKilo.project("/Users/a/Library/Application Support/Kilo Desktop/plugins/kilo.core/chats/session-MqjI97") == "Kilo task"
                     && AgentKilo.project("/Users/a/chats/session-one") == "session-one"
                     && AgentKilo.project("/Users/a/code/runtime") == "runtime" && AgentKilo.project("/Users/a/code/rocket") == "rocket",
                     "a session without a workspace runs in the app's own folder and reads as a Kilo task")
        let tree: [Int32: Int32] = [900: 700, 700: 1, 500: 400, 400: 1]
        let apps: [Int32: String] = [700: "ai.kilo.desktop", 400: "com.apple.Terminal"]
        suite.expect(ClaudeSessionHosts.agentApp(of: 900, bundle: { apps[$0] }, parent: { tree[$0] }) == ClaudeSessionHosts.kiloDesktop
                     && ClaudeSessionHosts.agentApp(of: 500, bundle: { apps[$0] }, parent: { tree[$0] }) == nil,
                     "its engine is told by the app above it, a terminal's kilo isn't")
        suite.expect(AgentHookInstaller.isPresent(.kilo, home: URL(fileURLWithPath: "/Users/someone"), path: nil,
                                                  isExecutable: { _ in false }, exists: { $0 == "/Applications/Kilo.app" }),
                     "the app says Kilo is here before its first run, as it reads its plugins when it starts")
    }

    static func installer(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory.appending(path: "ob-kilo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home")
        let bundle = "com.openbar.test", socket = "/tmp/ob.sock"
        suite.expect(AgentKilo.folder(home: home, environment: [:]).path.hasSuffix("home/.config/kilo")
                     && AgentKilo.folder(home: home, environment: ["XDG_CONFIG_HOME": "/x/cfg"]).path == "/x/cfg/kilo"
                     && AgentKilo.folder(home: home, environment: ["XDG_CONFIG_HOME": ""]).path.hasSuffix("home/.config/kilo"),
                     "Kilo's config is $XDG_CONFIG_HOME/kilo, else ~/.config/kilo")
        let folder = AgentKilo.folder(home: home, environment: [:])
        let plugin = AgentKilo.plugin(folder: folder, bundle: bundle)
        suite.expect(plugin.path == folder.path + "/plugins/\(AgentHookInstaller.ownName(bundle)).js",
                     "the plugin is a file of the island's own in its plugins folder")
        func state() -> AgentHookInstaller.State {
            AgentHookInstaller.state(.kilo, home: home, socket: socket, bundle: bundle, folder: folder)
        }
        suite.expect(state() == .missing, "nothing before Install")
        let mine = folder.appending(path: "plugins/mine.js")
        try? FileManager.default.createDirectory(at: mine.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data("export const Mine = async () => ({})\n".utf8).write(to: mine)
        do { try AgentHookInstaller.install(.kilo, home: home, socket: socket, bundle: bundle, folder: folder) } catch {
            suite.expect(false, "install failed: \(error)")
        }
        suite.expect(state() == .installed, "installed after Install")
        let code = (try? String(contentsOf: plugin, encoding: .utf8)) ?? ""
        suite.expect(code.contains(#"const SOCKET = "/tmp/ob.sock""#) && code.contains(AgentHookInstaller.marker(bundle: bundle))
                     && !code.contains("__OPENBAR") && code.contains(#"openbar: "kilo""#) && !code.contains(#"openbar: "opencode""#)
                     && code.contains("\"question.asked\"") && code.contains("/question/{requestID}/reply")
                     && code.contains("/permission/{requestID}/reply") && code.contains("interactive: true")
                     && code.contains(#""plan.followup.question""#) && code.contains(#""Continue here""#)
                     && code.contains(#""Keep refining""#) && code.contains("promptAsync") && !code.contains("console."),
                     "the plugin carries the socket, the island's marker and Kilo's name, answers as a person, and never prints")
        suite.expect(AgentHookInstaller.state(.kilo, home: home, socket: "/tmp/other.sock", bundle: bundle, folder: folder) == .outdated,
                     "another socket makes it outdated")
        do { try AgentHookInstaller.remove(.kilo, home: home, bundle: bundle, folder: folder) } catch {
            suite.expect(false, "remove failed: \(error)")
        }
        suite.expect(state() == .missing && !FileManager.default.fileExists(atPath: plugin.path)
                     && FileManager.default.fileExists(atPath: mine.path),
                     "Remove takes the plugin away and leaves the person's own")
        try? Data("export const X = 1\n".utf8).write(to: plugin)
        suite.expect((try? AgentHookInstaller.install(.kilo, home: home, socket: socket, bundle: bundle, folder: folder)) == nil
                     && (try? String(contentsOf: plugin, encoding: .utf8)) == "export const X = 1\n",
                     "a file of that name that isn't the island's is left alone")
        let byHand = URL(fileURLWithPath: "/x/kilo-config")
        suite.expect(AgentHookInstaller.hookFile(.kilo, home: home, bundle: bundle)?.wholeFile == true
                     && AgentHookInstaller.foldersByHand.contains(.kilo)
                     && AgentHookInstaller.file(.kilo, folder: byHand, bundle: bundle)?.path
                        == "/x/kilo-config/plugins/\(AgentHookInstaller.ownName(bundle)).js",
                     "the Hooks page shows the plugin as a file of the island's own, and takes a KILO_CONFIG_DIR")
        suite.expect(AgentKilo.file(socket: socket, bundle: bundle) != AgentMiMo.file(socket: socket, bundle: bundle)
                     && AgentKilo.file(socket: socket, bundle: bundle) != AgentHookInstaller.opencodeFile(socket: socket, bundle: bundle),
                     "Kilo's plugin is its own, not OpenCode's or MiMo's")
    }

    /// Kilo's settings with the island's plugin named in them (#640); the same as `kilo_config.rs`.
    static func settings(_ suite: TestSuite) {
        let ours = "./openbar/openbar-app.js"
        let cases: [(text: String, with: String, without: String?)] = [
            ("// {\n//   \"model\": \"a/b\"\n// }",
             "// {\n//   \"model\": \"a/b\"\n// }\n{\n  \"plugin\": [\"./openbar/openbar-app.js\"]\n}\n",
             "// {\n//   \"model\": \"a/b\"\n// }\n{\n}\n"),
            ("",
             "{\n  \"plugin\": [\"./openbar/openbar-app.js\"]\n}\n",
             "{\n}\n"),
            ("{}",
             "{\n  \"plugin\": [\"./openbar/openbar-app.js\"]\n}",
             "{\n}"),
            ("{\n  \"model\": \"a/b\"\n}\n",
             "{\n  \"plugin\": [\"./openbar/openbar-app.js\"],\n  \"model\": \"a/b\"\n}\n",
             nil),
            ("{\"model\": \"a/b\"}",
             "{\"plugin\": [\"./openbar/openbar-app.js\"], \"model\": \"a/b\"}",
             nil),
            ("{\r\n\t\"model\": \"a/b\",\r\n}\r\n",
             "{\r\n\t\"plugin\": [\"./openbar/openbar-app.js\"],\r\n\t\"model\": \"a/b\",\r\n}\r\n",
             nil),
            ("// mine\n{\n  // the \"plugin\": [] I use\n  \"plugin\": [\n    \"x\", // keep, it's good\n    \"y\"\n  ]\n}\n",
             "// mine\n{\n  // the \"plugin\": [] I use\n  \"plugin\": [\n    \"x\", // keep, it's good\n    \"y\",\n    \"./openbar/openbar-app.js\"\n  ]\n}\n",
             nil),
            ("{\"plugin\": [\"x\", [\"y\", {\"a\": [1, 2]}]], \"b\": \"]}\"}",
             "{\"plugin\": [\"x\", [\"y\", {\"a\": [1, 2]}], \"./openbar/openbar-app.js\"], \"b\": \"]}\"}",
             nil),
            ("{\"plugin\": [\"x\",], /* } */ }",
             "{\"plugin\": [\"x\", \"./openbar/openbar-app.js\",], /* } */ }",
             "{\"plugin\": [\"x\", ], /* } */ }"),
            ("{\n  \"plugin\": [],\n  \"b\": 1\n}",
             "{\n  \"plugin\": [\"./openbar/openbar-app.js\"],\n  \"b\": 1\n}",
             "{\n  \"b\": 1\n}"),
            ("{\"a\": {\"plugin\": [\"x\"]}}",
             "{\"plugin\": [\"./openbar/openbar-app.js\"], \"a\": {\"plugin\": [\"x\"]}}",
             nil),
            ("{\"b\": \"\\\"plugin\\\": [\\\\\"}",
             "{\"plugin\": [\"./openbar/openbar-app.js\"], \"b\": \"\\\"plugin\\\": [\\\\\"}",
             nil),
            ("\u{feff}{\n  \"ż\": \"ół\" // ąę\n}",
             "\u{feff}{\n  \"plugin\": [\"./openbar/openbar-app.js\"],\n  \"ż\": \"ół\" // ąę\n}",
             nil),
            ("{ // here\n  \"b\": 1 }",
             "{\n  \"plugin\": [\"./openbar/openbar-app.js\"], // here\n  \"b\": 1 }",
             "{\n  // here\n  \"b\": 1 }"),
        ]
        for (text, with, without) in cases {
            let added = AgentKiloConfig.adding(text, entry: ours), out = AgentKiloConfig.removing(with, entry: ours)
            suite.expect(added == with, "the entry goes in: \(text.debugDescription) gave \(added.debugDescription)")
            suite.expect(AgentKiloConfig.adding(with, entry: ours) == with, "once only: \(with.debugDescription)")
            suite.expect(out == without ?? text, "and out again: \(with.debugDescription) gave \(out.debugDescription)")
        }
        for text in ["[]", "{", "{\"a\": }", "{\"plugin\": \"x\"}", "{\"plugin\": {\"x\": 1}}", "{} {}", "{ /* open }",
                     "{\"a\": \"open}", "{'a': 1}", "\"a\"", "{\"a\" 1}", "{\"a\": 1 \"b\": 2}"] {
            suite.expect(AgentKiloConfig.adding(text, entry: ours) == nil, "settings that can't be read are left alone: \(text)")
        }
        suite.expect(AgentKiloConfig.removing("{\"a\": 1, \"plugin\": [\"\(ours)\"]}", entry: ours) == "{\"a\": 1}"
                     && AgentKiloConfig.removing("{\"plugin\": [\"\(ours)\", \"x\"]}", entry: ours) == "{\"plugin\": [\"x\"]}"
                     && AgentKiloConfig.removing("{\"plugin\": [\"\(ours)\"]}", entry: ours, keepList: true) == "{\"plugin\": []}"
                     && AgentKiloConfig.removing("{\"a\": 1, \"plugin\": [[\"\(ours)\", {\"b\": 2}]]}", entry: ours) == "{\"a\": 1}"
                     && AgentKiloConfig.removing("{\"plugin\": [\"\(ours)\", \"x\", \"\(ours)\"]}", entry: ours) == "{\"plugin\": [\"x\"]}"
                     && AgentKiloConfig.removing("{\"plugin\": [\"x\"]}", entry: ours) == nil,
                     "an entry the person moved goes from where it is")

        let root = FileManager.default.temporaryDirectory.appending(path: "ob-kilo-named-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let bundle = "com.openbar.test", socket = "/tmp/ob.sock", own = AgentHookInstaller.ownName("com.openbar.test")
        let folder = AgentKilo.folder(home: root)
        let named = folder.appending(path: "openbar/\(own).js"), loaded = folder.appending(path: "plugins/\(own).js")
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        func read(_ name: String) -> String { (try? String(contentsOf: folder.appending(path: name), encoding: .utf8)) ?? "" }
        func write(_ name: String, _ text: String) { try? Data(text.utf8).write(to: folder.appending(path: name)) }
        func state() -> AgentHookInstaller.State { AgentHookInstaller.state(.kilo, home: root, socket: socket, bundle: bundle) }
        func install() { try? AgentHookInstaller.install(.kilo, home: root, socket: socket, bundle: bundle) }
        func remove() { try? AgentHookInstaller.remove(.kilo, home: root, bundle: bundle) }
        // The folder follows XDG_CONFIG_HOME; with it set this would write there.
        guard folder.path.hasPrefix(root.path) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        install()
        suite.expect(state() == .installed && exists(named) && !exists(loaded)
                     && read("kilo.jsonc") == "{\n  \"plugin\": [\"./openbar/\(own).js\"]\n}\n"
                     && AgentHookInstaller.hookFile(.kilo, home: root, bundle: bundle)?.url.path == named.path,
                     "with no package of Kilo's there, its settings name the plugin: \(read("kilo.jsonc"))")
        remove()
        suite.expect(state() == .missing && !exists(named) && !exists(folder.appending(path: "kilo.jsonc")),
                     "a settings file of the island's goes with it")

        let mine = "{\n  // my model\n  \"model\": \"a/b\",\n  \"plugin\": [\"x\"], // mine\n}\n"
        write("kilo.jsonc", mine)
        install()
        suite.expect(state() == .installed
                     && read("kilo.jsonc") == mine.replacingOccurrences(of: "[\"x\"]", with: "[\"x\", \"./openbar/\(own).js\"]"),
                     "the person's settings keep all they had: \(read("kilo.jsonc"))")
        write("opencode.json", "{\"plugin\": []}")
        suite.expect(state() == .missing, "hidden behind a later file's list it is off")
        install()
        suite.expect(state() == .installed, "and Install names it there")
        remove()
        suite.expect(read("kilo.jsonc") == mine && read("opencode.json") == "{\"plugin\": []}", "Remove leaves both as they were")
        try? FileManager.default.removeItem(at: folder.appending(path: "opencode.json"))

        write("kilo.jsonc", "{ broken")
        install()
        suite.expect(state() == .unreadable && !exists(loaded) && !exists(named) && read("kilo.jsonc") == "{ broken",
                     "it waits for settings that can't be read")
        let list = "{\n  \"plugin\": [ // mine\n  ]\n}\n"
        write("kilo.jsonc", list)
        suite.expect(state() == .missing, "put right, it goes in by itself")
        for one in [bundle, bundle + ".dev"] { try? AgentHookInstaller.install(.kilo, home: root, socket: socket, bundle: one) }
        for one in [bundle, bundle + ".dev"] { try? AgentHookInstaller.remove(.kilo, home: root, bundle: one) }
        suite.expect(read("kilo.jsonc") == list, "the person's list outlasts two builds of the island: \(read("kilo.jsonc"))")
        write("kilo.jsonc", "{}")
        install()
        suite.expect(!exists(loaded) && exists(named), "and they name it")
        write("kilo.jsonc", "{\"plugin\": [")
        install()
        remove()
        suite.expect(state() == .unreadable && exists(named) && !exists(loaded) && read("kilo.jsonc") == "{\"plugin\": [",
                     "broken in the middle of an edit, nothing moves: \(state())")
        write("kilo.jsonc", "{}")
        try? FileManager.default.createDirectory(at: loaded.deletingLastPathComponent(), withIntermediateDirectories: true)
        let dev = folder.appending(path: "plugins/openbar-dev.js")
        try? FileManager.default.copyItem(at: named, to: dev)
        install()
        suite.expect(state() == .installed && exists(named) && !exists(loaded), "another build's plugin is no plugin of the person's")
        try? FileManager.default.removeItem(at: dev)
        try? FileManager.default.createDirectory(at: folder.appending(path: "node_modules/@kilocode/plugin"), withIntermediateDirectories: true)
        install()
        suite.expect(state() == .installed && exists(loaded) && !exists(named) && read("kilo.jsonc") == "{}",
                     "once Kilo has the package, its folder will do: \(read("kilo.jsonc"))")
    }

    static func names(_ suite: TestSuite) {
        let home = URL(fileURLWithPath: "/Users/someone")
        let own = "/Users/someone/.kilo/bin/kilo"
        suite.expect(AgentHookInstaller.isPresent(.kilo, home: home, path: nil, isExecutable: { $0 == own }, exists: { _ in false })
                     && !AgentHookInstaller.isPresent(.kilo, home: home, path: "/usr/bin",
                                                      isExecutable: { $0 == "/usr/bin/kilo" }, exists: { _ in false })
                     && AgentHookInstaller.isPresent(.kilo, home: home, path: "/usr/bin",
                                                     isExecutable: { $0 == "/usr/bin/kilo" },
                                                     exists: { $0 == "/Users/someone/.config/kilo" })
                     && AgentHookInstaller.isPresent(.kilo, home: home, path: nil, isExecutable: { _ in false },
                                                     exists: { $0 == "/Users/someone/.config/kilo" })
                     && !AgentHookInstaller.isPresent(.kilo, home: home, path: nil, isExecutable: { _ in false }, exists: { _ in false }),
                     "found by Kilo's own kilo, or by the config folder kilo and its extensions make; another kilo is not it")
        suite.expect(AgentCLI.locate(.kilo, path: "/usr/bin", home: home,
                                     isExecutable: { $0 == "/usr/bin/kilo" || $0 == own }) == own,
                     "Kilo's own kilo is started before another of that name")
        suite.expect(AgentKilo.isKilo("/opt/homebrew/Cellar/kilo/7.8.40/bin/kilo", home: home)
                     && AgentKilo.isKilo("/usr/local/lib/node_modules/@kilocode/cli/bin/kilo", home: home)
                     && AgentKilo.isKilo("/Users/someone/.kilo/bin/kilo", home: home)
                     && !AgentKilo.isKilo("/opt/editors/bin/kilo", home: home),
                     "npm's, Homebrew's and the install script's Kilo are known by where they live")
        suite.expect(ClaudeSessionProvider.kilo.displayName == "Kilo Code" && ClaudeSessionProvider.kilo.shortName == "Kilo"
                     && ClaudeSessionProvider.hookAgents.contains(.kilo)
                     && ClaudeSessionProvider.installedAgents.contains(.kilo)
                     && AgentCLI.command(.kilo) == "kilo" && AgentCLI.startsWithPrompt(.kilo)
                     && AgentCLI.startArguments(.kilo, prompt: "go") == ["--prompt", "go"]
                     && ClaudeSessionProvider.kilo.character == .kilo && ClaudeSessionProvider.kilo.agent == nil
                     && ClawdCharacter.kilo.favouredShell == .amber
                     && AgentHookTools.name(.kilo, "bash") == "Bash" && AgentHookTools.name(.kilo, "apply_patch") == "Edit"
                     && AgentHookTools.name(.kilo, "question") == "AskUserQuestion"
                     && AgentHookTools.name(.kilo, "plan") == "ExitPlanMode"
                     && AgentHookTools.name(.kilo, "external_directory") == "Folder",
                     "named, listed, started from New session with its prompt, drawn as itself, its tools named as Claude Code's")
        suite.expect(NotchClaudeSessionsSupport.agentKey(.kilo) == DefaultsKey.notchSessionsAgentKilo,
                     "it has its own switch")
        let text = FeatureStrings.notchClaudeSessions(.enUS)
        suite.expect(text.agentHint(.kilo).contains("~/.config/kilo") && text.agentHint(.kilo).contains("restart")
                     && text.answerIn(.kilo) == "Answer this one in Kilo Code.",
                     "Settings says where its plugin goes and that Kilo needs a restart, and a card names it")
        suite.expect(NotchHookAgentMarkPaths.mark(.kilo) != nil, "it has its mark")
    }
}
