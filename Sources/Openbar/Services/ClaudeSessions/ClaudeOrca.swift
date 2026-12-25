// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import CryptoKit
import Darwin
import Foundation

/// A terminal of Orca a session runs in (#570): the handle Orca names in the
/// environment of every terminal it starts, and the data folder of the Orca
/// that runs it, whose `orca-runtime.json` names the socket Orca answers on.
struct ClaudeOrcaTerminal: Equatable {
    /// The terminal (`ORCA_TERMINAL_HANDLE`, `term_…`).
    let handle: String
    /// Orca's data folder (`ORCA_USER_DATA_PATH`), Orca's default one when
    /// the terminal names none.
    let userData: String

    /// The variables a session's environment is read for.
    static let keys = ["TERM_PROGRAM", "ORCA_TERMINAL_HANDLE", ClaudeOrca.userDataVariable]

    init?(environment: [String: String], defaultUserData: () -> String? = ClaudeOrca.defaultUserData) {
        guard let handle = environment["ORCA_TERMINAL_HANDLE"]?.trimmingCharacters(in: .whitespaces),
              ClaudeOrca.isHandle(handle) else { return nil }
        let named = ClaudeOrca.userData(in: environment)
        let found: String?
        switch environment["TERM_PROGRAM"] {
        case ClaudeOrca.program?: found = named ?? defaultUserData()
        // Orca takes its name out of a pane it runs Claude Agent Teams in
        // (#630); the handle and the folder it names itself still tell.
        case nil, ""?: found = named
        default: found = nil
        }
        guard let userData = found else { return nil }
        self.handle = handle
        self.userData = userData
    }

    init(handle: String, userData: String) {
        self.handle = handle
        self.userData = userData
    }
}

/// An agent chat or a bot's session of Orca (#630), which runs without a
/// terminal: Orca's id for it, and the data folder of the Orca that runs it.
struct ClaudeOrcaChat: Equatable {
    /// The chat (`ORCA_AGENT_SESSION_ID`).
    let session: String
    let userData: String

    /// The variables a session's environment is read for.
    static let keys = ["ORCA_AGENT_SESSION_ID", "ORCA_STRUCTURED_SESSION", ClaudeOrca.userDataVariable]

    /// Looked at before the terminal: a bot's worker has a handle too, which
    /// is no pane's.
    init?(environment: [String: String]) {
        guard environment["ORCA_STRUCTURED_SESSION"]?.trimmingCharacters(in: .whitespaces) == "1",
              let session = environment["ORCA_AGENT_SESSION_ID"]?.trimmingCharacters(in: .whitespaces),
              ClaudeOrca.isChatID(session), let userData = ClaudeOrca.userData(in: environment) else { return nil }
        self.session = session
        self.userData = userData
    }

    init(session: String, userData: String) {
        self.session = session
        self.userData = userData
    }

    /// Whether Orca takes messages for the chat from outside: a bot's seat in
    /// a group room answers the room, and Orca refuses one sent to it alone.
    var takesMessages: Bool { !session.hasPrefix("bot-group-") }
}

/// Reaches a session in Orca (stablyai/orca), a desktop app that runs coding
/// agents side by side, each in a git worktree of its own, in terminal tabs
/// it splits into panes.
///
/// Orca runs its terminals from a daemon of its own that launchd keeps, so
/// they outlive a restart of the app: the app is no ancestor of the session.
/// The terminal's variables, a process tree with no other app or
/// multiplexer above the session, and Orca's own answer about the handle
/// make the terminal the session's.
///
/// Orca is reached through the API its own `orca` CLI uses: one JSON request
/// per line with the token from `orca-runtime.json`, one answer line per
/// request, keep-alive lines aside. `terminal.send` writes into the terminal
/// as typed without moving the focus; `terminal.focus` switches Orca's
/// window to the terminal's worktree, tab and pane.
///
/// Orca also runs agents without a terminal, in its agent chat and for its
/// bots (#630). The same API takes a message for such a session
/// (`agentSession.send`), stops its turn (`agentSession.cancel`) and selects
/// its tab (`agentSession.reveal`). Its approvals and questions aren't
/// answered there: Orca takes those answers from a person in its own window
/// or phone app only, and the agent's hooks, which run in a chat too, carry
/// the island's.
enum ClaudeOrca {
    static let bundle = "com.stablyai.orca"
    /// Orca's `TERM_PROGRAM`.
    static let program = "Orca"

    static func isBundle(_ id: String?) -> Bool {
        guard let id else { return false }
        return id == bundle || id.hasPrefix(bundle + ".")
    }

    static let userDataVariable = "ORCA_USER_DATA_PATH"

    /// The data folder the environment names, when it is a whole path.
    static func userData(in environment: [String: String]) -> String? {
        guard let named = environment[userDataVariable]?.trimmingCharacters(in: .whitespaces),
              named.hasPrefix("/"), !named.contains("\n") else { return nil }
        return named
    }

    /// Orca's own rule for the id of an agent session.
    static func isChatID(_ id: String) -> Bool {
        (8...128).contains(id.count) && id.unicodeScalars.allSatisfy(isIDScalar)
    }

    private static func isIDScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
    }

    /// `term_` and Orca's id for the terminal (a UUID, or hex).
    static func isHandle(_ handle: String) -> Bool {
        guard handle.hasPrefix("term_") else { return false }
        let id = handle.dropFirst(5)
        return (1...128).contains(id.count) && id.unicodeScalars.allSatisfy(isIDScalar)
    }

    static func defaultUserData() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return home.hasPrefix("/") ? home + "/Library/Application Support/orca" : nil
    }

    // MARK: Which process is in Orca

    /// Whether nothing but Orca holds the session: going up from it, no app
    /// in the Dock (an editor or another terminal started from an Orca tab,
    /// which keeps the tab's variables) other than Orca, no tmux, zellij or
    /// Herdr server, and the session on the terminal device of the topmost
    /// process that has one, the shell Orca started (GNU screen and the like
    /// run it on a device of their own).
    static func holds(pid: Int32,
                      parent: (Int32) -> Int32? = ClaudeCmux.parent(of:),
                      app: (Int32) -> (bundle: String, regular: Bool)? = ClaudeCmux.runningApp,
                      isServer: (Int32) -> Bool = ClaudeCmux.isMultiplexerServer,
                      device: (Int32) -> Int32? = ClaudeCmux.device(of:)) -> Bool {
        guard let own = device(pid) else { return false }
        var top = own
        var current = pid
        for _ in 0..<32 {
            guard let next = parent(current), next > 1 else { break }
            if let found = app(next) {
                if isBundle(found.bundle) { break }
                if found.regular { return false }
            }
            if isServer(next) { return false }
            if let shown = device(next) { top = shown }
            current = next
        }
        return top == own
    }

    /// Whether the session is the chat its variables name (#630): going up
    /// from it there is Orca, and before it no app in the Dock, no tmux,
    /// zellij or Herdr server and no other agent. A `claude` the chat's agent
    /// started keeps the chat's variables, and a reply to it mustn't go to
    /// that agent; one it left in the background has no Orca above it.
    static func holdsChat(pid: Int32,
                          parent: (Int32) -> Int32? = ClaudeCmux.parent(of:),
                          app: (Int32) -> (bundle: String, regular: Bool)? = ClaudeCmux.runningApp,
                          isServer: (Int32) -> Bool = ClaudeCmux.isMultiplexerServer,
                          program: (Int32) -> String? = program(of:)) -> Bool {
        var current = pid
        for _ in 0..<32 {
            guard let next = parent(current), next > 1 else { break }
            if let found = app(next) {
                if isBundle(found.bundle) { return true }
                if found.regular { return false }
            }
            let path = program(next) ?? ""
            // Orca starts its agents through it.
            if (path as NSString).lastPathComponent.hasPrefix("orca-provider") { return true }
            if isServer(next) || isAgent(program: path) { return false }
            current = next
        }
        return false
    }

    /// Claude Code's or Codex's program, by its path: Claude Code's own
    /// installer names it by its version, npm's `claude.exe`, on a Mac too.
    static func isAgent(program: String) -> Bool {
        ["claude", "codex", "claude.exe"].contains((program as NSString).lastPathComponent.lowercased())
            || program.contains("/claude/versions/")
    }

    /// The path of the program a process runs.
    static func program(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    // MARK: The socket

    /// The running Orca, as its `orca-runtime.json` names it.
    struct Runtime: Equatable {
        let socket: String
        let token: String
        /// The app's process, which serves the socket and owns its windows.
        let pid: Int32
    }

    /// Reads `orca-runtime.json`: a unix socket among its transports (or the
    /// single `transport` of an older Orca), with a token.
    static func runtime(json: Data) -> Runtime? {
        guard let metadata = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let token = metadata["authToken"] as? String, !token.isEmpty,
              let pid = (metadata["pid"] as? NSNumber)?.int32Value, pid > 1 else { return nil }
        let transports = metadata["transports"] as? [[String: Any]]
            ?? (metadata["transport"] as? [String: Any]).map { [$0] } ?? []
        guard let socket = transports.first(where: { $0["kind"] as? String == "unix" })?["endpoint"] as? String,
              socket.hasPrefix("/"), !socket.contains("\n"),
              socket.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else { return nil }
        return Runtime(socket: socket, token: token, pid: pid)
    }

    static func runtime(_ target: ClaudeOrcaTerminal) -> Runtime? { runtime(userData: target.userData) }

    /// The Orca that keeps this data folder: its file, a plain one of this user's.
    static func runtime(userData: String) -> Runtime? {
        let path = (userData as NSString).appendingPathComponent("orca-runtime.json")
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_size < 64 << 10, let json = FileManager.default.contents(atPath: path) else { return nil }
        return runtime(json: json)
    }

    /// The Orca app, once the process the file names is Orca.
    static func runningApp(_ runtime: Runtime) -> NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: runtime.pid), !app.isTerminated,
              isBundle(app.bundleIdentifier) else { return nil }
        return app
    }

    /// What one answer line says for request `id`.
    enum Line: Equatable {
        case keepAlive
        case done([String: Any])
        case refused

        static func == (a: Line, b: Line) -> Bool {
            switch (a, b) {
            case (.keepAlive, .keepAlive), (.refused, .refused): return true
            case (.done(let x), .done(let y)): return NSDictionary(dictionary: x).isEqual(to: y)
            default: return false
            }
        }
    }

    static func line(_ data: Data, id: String) -> Line {
        guard let frame = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .refused }
        if frame["_keepalive"] as? Bool == true { return .keepAlive }
        guard frame["id"] as? String == id, frame["ok"] as? Bool == true else { return .refused }
        return .done(frame["result"] as? [String: Any] ?? [:])
    }

    /// The request line, with the token Orca asks of its callers.
    static func requestLine(_ runtime: Runtime, id: String, method: String, params: Any) -> Data? {
        guard let body = try? JSONSerialization.data(withJSONObject: ["id": id, "authToken": runtime.token,
                                                                      "method": method, "params": params]) else { return nil }
        return body + Data([0x0A])
    }

    private static let counter = NSLock()
    private static var next = 0

    private static func requestID() -> String {
        counter.lock()
        defer { counter.unlock() }
        next += 1
        return "openbar-\(getpid())-\(next)"
    }

    /// Sends one request and gives its answer's result, nil when there is none.
    static func request(_ runtime: Runtime, _ method: String, _ params: Any = [String: Any](),
                        timeout: TimeInterval = 3) -> [String: Any]? {
        guard case .done(let result) = exchange(runtime, method, params, timeout: timeout) else { return nil }
        return result
    }

    /// What became of a request.
    enum Exchange {
        case done([String: Any])
        /// It never reached Orca, or Orca said no: nothing was done.
        case refused
        /// It went out and no answer came: Orca may have done it.
        case unanswered
    }

    /// Sends one request and reads its answer's result. Only a socket of
    /// this user's is written to, the token never to anything else.
    static func exchange(_ runtime: Runtime, _ method: String, _ params: Any, timeout: TimeInterval) -> Exchange {
        let id = requestID()
        guard ClaudeHerdr.ownSocket(runtime.socket),
              let request = requestLine(runtime, id: id, method: method, params: params) else { return .refused }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return .refused }
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var wait = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(runtime.socket.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return .refused }
        // A line cut short is no request: Orca does nothing with it.
        let sent = request.withUnsafeBytes { raw -> Int in
            var written = 0
            while written < raw.count {
                let count = Darwin.write(fd, raw.baseAddress! + written, raw.count - written)
                guard count > 0 else { break }
                written += count
            }
            return written
        }
        guard sent == request.count else { return .refused }
        let deadline = Date().addingTimeInterval(timeout)
        var pending = Data()
        var total = 0
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while Date() < deadline, total < 8 << 20 {
            let count = read(fd, &chunk, chunk.count)
            guard count > 0 else { return .unanswered }
            total += count
            pending.append(contentsOf: chunk.prefix(count))
            while let end = pending.firstIndex(of: 0x0A) {
                let line = pending.prefix(upTo: end)
                pending = Data(pending.suffix(from: pending.index(after: end)))
                guard !line.allSatisfy({ $0 == 0x20 || $0 == 0x0D }) else { continue }
                switch Self.line(Data(line), id: id) {
                case .keepAlive: continue
                case .done(let result): return .done(result)
                case .refused: return .refused
                }
            }
        }
        return .unanswered
    }

    /// The Orca running the terminal and its answer about it: the
    /// terminal's worktree, once Orca still has the terminal.
    static func reach(_ target: ClaudeOrcaTerminal) -> (runtime: Runtime, worktree: String?)? {
        guard let runtime = runtime(target),
              let shown = request(runtime, "terminal.show", ["terminal": target.handle]) else { return nil }
        return (runtime, (shown["terminal"] as? [String: Any])?["worktreeId"] as? String)
    }

    // MARK: Reply and keys

    /// A paste as a terminal makes it: bracketed, so line breaks stay text.
    /// Orca writes what it is given as typed.
    static func bracketed(_ text: String) -> String { "\u{1B}[200~\(text)\u{1B}[201~" }

    /// Writes into the terminal; true once Orca says it did.
    static func write(_ runtime: Runtime, handle: String, text: String = "", enter: Bool = false, interrupt: Bool = false) -> Bool {
        var params: [String: Any] = ["terminal": handle]
        if !text.isEmpty { params["text"] = text }
        if enter { params["enter"] = true }
        if interrupt { params["interrupt"] = true }
        let result = request(runtime, "terminal.send", params)
        return (result?["send"] as? [String: Any])?["accepted"] as? Bool == true
    }

    static func send(_ steps: [ClaudeTypingStep], to target: ClaudeOrcaTerminal, pid: Int32) -> ClaudeReplyFailure? {
        guard holds(pid: pid), let runtime = runtime(target) else { return .unreachable }
        for step in steps {
            let done: Bool
            switch step {
            case .wait(let seconds):
                Thread.sleep(forTimeInterval: seconds)
                continue
            case .paste(let text): done = write(runtime, handle: target.handle, text: bracketed(text))
            case .enter: done = write(runtime, handle: target.handle, enter: true)
            case .interrupt: done = write(runtime, handle: target.handle, interrupt: true)
            // As typed: the arrow's escape sequence, digits and letters.
            case .keys(let keys): done = write(runtime, handle: target.handle, text: keys.map(\.bytes).joined())
            }
            guard done else { return .unreachable }
        }
        return nil
    }

    // MARK: Open

    /// Brings Orca forward on the session's terminal: the window, its
    /// worktree, the tab and the pane.
    static func focus(_ target: ClaudeOrcaTerminal, pid: Int32) -> Bool {
        guard holds(pid: pid), let reached = reach(target) else { return false }
        _ = request(reached.runtime, "terminal.focus", ["terminal": target.handle, "navigation": "host"])
        return comeForward(reached.runtime)
    }

    /// Brings Orca's window forward, on whatever it was switched to.
    private static func comeForward(_ runtime: Runtime) -> Bool {
        guard let app = runningApp(runtime) else { return true }
        _ = DispatchQueue.main.sync {
            ActivationHandoff.yield(to: app)
            return app.activate(options: [])
        }
        return true
    }

    // MARK: Which terminal is in front (#210)

    /// Whether Orca's focused window shows the terminal: its worktree is the
    /// terminal's, and the terminal is the selected pane of the selected tab
    /// there. nil when Orca can't say. Asked once Orca is in front.
    static func shown(_ target: ClaudeOrcaTerminal, timeout: TimeInterval = 1) -> Bool? {
        guard let reached = reach(target), let worktree = reached.worktree,
              let windows = request(reached.runtime, "window.list", NSNull(), timeout: timeout),
              let active = focusedWorktree(windows) else { return nil }
        guard active == worktree else { return false }
        guard let listed = request(reached.runtime, "terminal.list",
                                   ["worktree": "id:" + worktree, "includeVisualLayouts": true], timeout: timeout)
        else { return nil }
        return selected(listed, worktree: worktree, handle: target.handle)
    }

    /// The worktree Orca's focused window shows: "" when it shows none or no
    /// window has the focus, nil when the answer doesn't say.
    static func focusedWorktree(_ result: [String: Any]) -> String? {
        guard let windows = result["windows"] as? [[String: Any]] else { return nil }
        guard let window = windows.first(where: { $0["focused"] as? Bool == true && $0["live"] as? Bool != false })
        else { return "" }
        let active = (window["view"] as? [String: Any])?["activeWorkspace"] as? [String: Any]
        return active?["workspaceKey"] as? String ?? ""
    }

    /// Whether the terminal is the selected pane of a selected tab in the
    /// worktree's layout; nil when the answer has no layout for it.
    static func selected(_ listed: [String: Any], worktree: String, handle: String) -> Bool? {
        guard let layout = (listed["visualLayouts"] as? [[String: Any]])?.first(where: { $0["worktreeId"] as? String == worktree }),
              let root = layout["root"] as? [String: Any] else { return nil }
        return selected(in: root, handle: handle)
    }

    private static func selected(in node: [String: Any], handle: String) -> Bool {
        switch node["type"] as? String {
        case "split":
            return [node["first"], node["second"]].contains { ($0 as? [String: Any]).map { selected(in: $0, handle: handle) } ?? false }
        case "group":
            guard let active = node["activeTabId"] as? String else { return false }
            return (node["tabs"] as? [[String: Any]] ?? []).contains { tab in
                tab["tabId"] as? String == active
                    && (tab["panes"] as? [String: Any]).map { pane($0, handle: handle, leaf: tab["activeLeafId"] as? String) } ?? false
            }
        default:
            return false
        }
    }

    private static func pane(_ node: [String: Any], handle: String, leaf: String?) -> Bool {
        switch node["type"] as? String {
        case "terminal":
            guard node["handle"] as? String == handle else { return false }
            if let leaf, node["leafId"] as? String == leaf { return true }
            return node["active"] as? Bool == true
        case "pane-split":
            return [node["first"], node["second"]].contains { ($0 as? [String: Any]).map { pane($0, handle: handle, leaf: leaf) } ?? false }
        default:
            return false
        }
    }

    // MARK: Agent chats (#630)

    /// The parameters of a change to a chat: `fields` with the envelope Orca
    /// checks them by. `fence` names the run of the agent the change is meant
    /// for, where the method asks for one.
    static func change(_ method: String, session: String, fence: Int?, fields: [String: Any], now: Date = Date()) -> [String: Any] {
        let noise = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let envelope: [String: Any] = [
            "sessionId": session,
            "clientOperationId": String(format: "%013lld-", Int64(now.timeIntervalSince1970 * 1000)) + noise,
            "expectedRuntimeFence": fence.map { $0 as Any } ?? NSNull(),
            "payloadFingerprint": fingerprint(method, session: session, fields: fields),
        ]
        return fields.merging(["envelope": envelope]) { $1 }
    }

    /// The SHA-256 of the method, the chat and the fields as JSON with sorted
    /// keys and no spaces.
    static func fingerprint(_ method: String, session: String, fields: [String: Any]) -> String {
        let json = canonical(["method": method, "sessionId": session, "fields": fields])
        return SHA256.hash(data: Data(json.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// JSON as Orca writes it for the fingerprint: sorted keys, no spaces and
    /// only the escapes JavaScript makes. Of what a change holds: objects,
    /// lists and strings.
    static func canonical(_ value: Any) -> String {
        switch value {
        case let object as [String: Any]:
            return "{" + object.keys.sorted().map { quoted($0) + ":" + canonical(object[$0]!) }.joined(separator: ",") + "}"
        case let list as [Any]:
            return "[" + list.map(canonical).joined(separator: ",") + "]"
        default:
            return quoted(value as? String ?? "")
        }
    }

    private static func quoted(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    /// The message a reply makes: each picture by its path, then the words.
    static func message(_ text: String, images: [String]) -> [String: Any] {
        var blocks: [[String: Any]] = images.map { ["type": "image-ref", "path": $0] }
        if !text.isEmpty { blocks.append(["type": "text", "text": text]) }
        return ["body": ["kind": "message", "role": "user", "blocks": blocks] as [String: Any]]
    }

    /// What a chat method did: an answer that came can still say no, in its
    /// own `ok` and `refusal`.
    static func accepted(_ exchange: Exchange) -> Exchange {
        guard case .done(let result) = exchange else { return exchange }
        return result["ok"] as? Bool == true ? .done(result) : .refused
    }

    /// Sends the reply to the chat, as if written in it. The chat takes it
    /// whole, so there is no return to press after it.
    static func send(_ text: String, images: [String], to chat: ClaudeOrcaChat, pid: Int32) -> ClaudeReplyFailure? {
        guard !text.isEmpty || !images.isEmpty else { return nil }
        guard holdsChat(pid: pid), let runtime = runtime(userData: chat.userData) else { return .unreachable }
        return send(message(text, images: images), to: chat.session,
                    exchange: { exchange(runtime, $0, $1, timeout: 8) }) ? nil : .unreachable
    }

    /// `send` with the way to ask Orca given. Whether the message went.
    static func send(_ fields: [String: Any], to session: String, pause: TimeInterval = 0.1,
                     exchange: (String, [String: Any]) -> Exchange) -> Bool {
        // Once more when no answer came: Orca knows a message by its
        // operation, so the second one can't write it twice.
        func message(_ fields: [String: Any]) -> Exchange {
            let params = change("agentSession.send", session: session, fence: nil, fields: fields)
            let first = exchange("agentSession.send", params)
            if case .unanswered = first { return accepted(exchange("agentSession.send", params)) }
            return accepted(first)
        }
        // After the turn under way, as Orca's own composer does: without this
        // the message ends the step that runs. An Orca from before its queue
        // knows no such field and refuses the message whole.
        var sent = message(fields.merging(["delivery": "queue-if-active"]) { $1 })
        if case .refused = sent { sent = message(fields) }
        guard case .done(let result) = sent else { return false }
        // Orca takes a message before its agent has seen it, so the agent's no
        // (`/clear`, a picture it can't read) comes a moment later.
        let submission = (result["value"] as? [String: Any])?["submission"] as? [String: Any]
        guard let id = submission?["clientMessageId"] as? String else { return true }
        var state = submission?["dispatchState"] as? String
        for _ in 0..<20 where state == "pending" {
            Thread.sleep(forTimeInterval: pause)
            guard case .done(let answer) = exchange("agentSession.history", ["sessionId": session, "direction": "tail", "limit": 1]) else { break }
            let submissions = (answer["page"] as? [String: Any])?["submissions"] as? [[String: Any]]
            state = submissions?.first { $0["clientMessageId"] as? String == id }?["dispatchState"] as? String
        }
        return state != "rejected"
    }

    /// Stops the chat's turn, as its own Stop button does.
    static func stop(_ chat: ClaudeOrcaChat, pid: Int32) -> Bool {
        guard holdsChat(pid: pid), let runtime = runtime(userData: chat.userData),
              let page = request(runtime, "agentSession.history",
                                 ["sessionId": chat.session, "direction": "tail", "limit": 1])?["page"] as? [String: Any],
              let fence = (page["fence"] as? NSNumber)?.intValue else { return false }
        let method = "agentSession.cancel"
        let params = change(method, session: chat.session, fence: fence, fields: [:])
        guard case .done(let result) = accepted(exchange(runtime, method, params, timeout: 8)) else { return false }
        return (result["value"] as? [String: Any])?["cancelled"] as? Bool != false
    }

    /// Brings Orca forward on the chat. False when Orca doesn't have it.
    static func focus(_ chat: ClaudeOrcaChat, pid: Int32) -> Bool {
        guard holdsChat(pid: pid), let runtime = runtime(userData: chat.userData) else { return false }
        func reveal() -> [String: Any]? {
            guard let result = request(runtime, "agentSession.reveal", ["sessionId": chat.session]),
                  result["ok"] as? Bool == true else { return nil }
            return result
        }
        guard let revealed = reveal() else { return false }
        guard let workspace = revealed["workspaceId"] as? String else { return comeForward(runtime) }
        // `reveal` selects the chat's tab in its workspace and leaves the
        // window on the one it shows. Switching brings back the tab last used
        // there, so the chat is selected again once the window has switched.
        func onWorkspace() -> Bool {
            request(runtime, "window.list", NSNull()).map { showsWorkspace($0, workspace) } ?? false
        }
        if !onWorkspace() {
            if workspace.hasPrefix("folder:") {
                // A workspace that is a plain folder, where bots live. Orca
                // switches to one only for a chat of a bot's.
                _ = request(runtime, "bots.chats.open",
                            ["callerSessionId": chat.session, "chatId": chat.session, "focus": true] as [String: Any])
            } else {
                _ = request(runtime, "worktree.activate", ["worktree": "id:" + workspace, "navigation": "host"])
            }
            for _ in 0..<20 {
                Thread.sleep(forTimeInterval: 0.1)
                if onWorkspace() { break }
            }
            _ = reveal()
        }
        for look in 1...12 {
            if tabSelected(chat, workspace: workspace, runtime: runtime, timeout: 1) != false { break }
            Thread.sleep(forTimeInterval: 0.1)
            if look % 4 == 0 { _ = reveal() }
        }
        return comeForward(runtime)
    }

    /// Whether a window of Orca's shows the workspace.
    static func showsWorkspace(_ result: [String: Any], _ workspace: String) -> Bool {
        (result["windows"] as? [[String: Any]] ?? []).contains { window in
            let active = (window["view"] as? [String: Any])?["activeWorkspace"] as? [String: Any]
            return active?["workspaceKey"] as? String == workspace
        }
    }

    /// Whether Orca's focused window shows the chat (#210): its tab is a
    /// selected one of the workspace there. nil when Orca can't say. Asked
    /// once Orca is in front.
    static func shown(_ chat: ClaudeOrcaChat, timeout: TimeInterval = 1) -> Bool? {
        guard let runtime = runtime(userData: chat.userData),
              let windows = request(runtime, "window.list", NSNull(), timeout: timeout),
              let active = focusedWorktree(windows) else { return nil }
        guard !active.isEmpty else { return false }
        return tabSelected(chat, workspace: active, runtime: runtime, timeout: timeout)
    }

    private static func tabSelected(_ chat: ClaudeOrcaChat, workspace: String, runtime: Runtime, timeout: TimeInterval) -> Bool? {
        request(runtime, "session.tabs.list", ["worktree": "id:" + workspace], timeout: timeout)
            .flatMap { tabSelected($0, session: chat.session) }
    }

    /// Whether the chat's tab is the selected one of a group; nil when the
    /// answer lists no tabs.
    static func tabSelected(_ listed: [String: Any], session: String) -> Bool? {
        guard let tabs = listed["tabs"] as? [[String: Any]] else { return nil }
        guard let tab = tabs.first(where: { $0["sessionId"] as? String == session })?["id"] as? String else { return false }
        let groups = listed["tabGroups"] as? [[String: Any]] ?? []
        guard !groups.isEmpty else { return listed["activeTabId"] as? String == tab }
        return groups.contains { $0["activeTabId"] as? String == tab }
    }
}
