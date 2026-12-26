// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Darwin
import Foundation

/// One command a session left running, such as a dev server (#440).
struct ClaudeRunningTask: Equatable, Identifiable {
    /// The shell's pid and start, which Stop names it by.
    let id: String
    /// The program that runs, shortened: `npm run dev`, `vite --port 5173`.
    let command: String
    /// The TCP ports it or its children listen on, lowest first.
    let ports: [Int]
    let started: Date
    /// Found by the session's folder and start, not under its agent: it left
    /// the agent's tree (`nohup`, `disown`), so it has no Stop.
    var guess = false

    func with(ports: [Int]) -> ClaudeRunningTask {
        ClaudeRunningTask(id: id, command: command, ports: ports, started: started, guess: guess)
    }
}

/// What a session left running (#440): the dev servers, watchers and other
/// commands an agent started that are still alive, with the ports they
/// listen on, read from the agent's own process tree. The same rules as
/// Windows and Linux (`windows/src-tauri/src/sessions/running.rs`).
///
/// An agent runs each command through a shell of its own (`zsh -c`,
/// `bash -c`), a direct child of the agent or of its sandbox. Every such
/// shell still alive is one item; the agent's other children (MCP servers,
/// language servers) are its helpers and are left out. An item shows when it
/// listens on a port, or once the turn that started it is over: a command
/// that is still running then was left running.
///
/// A command stays its session's while it runs, also once it leaves the
/// agent's tree, and a session whose agent exited stays listed, ended, until
/// the last of them ends. A server sent off with `nohup … &` leaves the tree
/// before it is seen: one in the session's folder, started after its agent
/// and listening on a port, is shown as a guess with no Stop.
enum SessionRunning {
    struct Proc: Equatable {
        let pid: Int32
        let parent: Int32
        /// The program's file name, lowercase.
        let name: String
        /// Seconds since the Unix epoch.
        let started: Double
    }

    /// Shells an agent runs its commands in.
    static let shells: Set<String> = ["bash", "sh", "zsh", "dash", "fish", "ksh", "mksh", "nu", "pwsh", "powershell", "cmd"]
    /// Sandboxes an agent puts its shells in: the shell is their child.
    static let wrappers: Set<String> = ["bwrap", "firejail", "sandbox-exec", "codex-linux-sandbox",
                                        "codex-windows-sandbox", "codex-command-runner"]
    /// Interpreters whose script names the program better than they do.
    /// Windows gives a console program's shell a console host of its own,
    /// started before the program: never the command (kept as on Windows).
    static let consoleHosts: Set<String> = ["conhost", "openconsole"]
    static let interpreters = ["node", "bun", "deno", "python", "python3", "ruby", "php", "java"]
    /// A program the agent started directly counts as a command only this
    /// long after the agent itself: its helpers start with it.
    static let late: Double = 10
    /// A command younger than this is not listed: hooks and status lines are
    /// shells too, and end within a second.
    static let minAge: Double = 3

    /// The mark on a session's row while it has something running: the port
    /// when one command serves one, else how many run (as on Windows and Linux).
    enum Mark: Equatable {
        case port(Int)
        case count(Int)
    }

    static func mark(_ tasks: [ClaudeRunningTask]) -> Mark? {
        guard !tasks.isEmpty else { return nil }
        if tasks.count == 1, let port = tasks[0].ports.first { return .port(port) }
        return .count(tasks.count)
    }

    /// The mark's tooltip: each command with its ports, one to a line.
    static func markHelp(_ tasks: [ClaudeRunningTask]) -> String {
        tasks.map { ([$0.command] + $0.ports.map { ":\($0)" }).joined(separator: " ") }.joined(separator: "\n")
    }

    static func baseName(_ name: String) -> String {
        let file = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? name
        let lower = file.lowercased()
        return lower.hasSuffix(".exe") ? String(lower.dropLast(4)) : lower
    }

    /// The agent's own helpers, by what they run: MCP servers, language servers.
    static func isHelper(_ args: [String]) -> Bool {
        // Claude Code keeps the Mac awake through `caffeinate` while it works.
        if args.first.map(baseName) == "caffeinate" { return true }
        let marks = ["mcp", "language-server", "languageserver", "lsp", "tsserver", "rust-analyzer", "gopls",
                     "pyright", "app-server"]
        return args.contains { arg in
            let lower = arg.lowercased()
            return marks.contains { lower.contains($0) }
        }
    }

    /// Whether a shell runs a command it was given (`-c`, `-lc`, `/c`,
    /// `-Command`), not a script or a prompt of its own.
    static func runsCommand(_ args: [String]) -> Bool {
        args.dropFirst().contains(where: isCommandFlag)
    }

    private static func isCommandFlag(_ arg: String) -> Bool {
        let lower = arg.lowercased()
        if lower.hasPrefix("/") {
            let flags = lower.dropFirst()
            return flags == "c" || flags == "k"
        }
        guard lower.hasPrefix("-") else { return false }
        let flags = lower.dropFirst()
        if ["command", "encodedcommand", "ec"].contains(String(flags)) { return true }
        return !flags.hasPrefix("-") && !flags.isEmpty && flags.allSatisfy { $0.isASCII && $0.isLetter } && flags.contains("c")
    }

    /// What a program's words show: its name and arguments, with an
    /// interpreter's script in its place (`node …/.bin/vite` is `vite`).
    static func label(_ args: [String]) -> String? {
        guard let first = args.first else { return nil }
        var name = baseName(first)
        var rest = Array(args.dropFirst())
        let interpreter = interpreters.contains { name == $0 || (name.hasPrefix($0) && [".", "-"].contains(name.dropFirst($0.count).first.map(String.init) ?? "")) }
        if interpreter, let script = rest.first, !script.hasPrefix("-"), script.contains("/") || script.contains("\\") {
            var file = baseName(script)
            for suffix in [".js", ".mjs", ".cjs", ".py"] where file.hasSuffix(suffix) {
                file = String(file.dropLast(suffix.count))
                break
            }
            if file.hasSuffix("-cli") { file = String(file.dropLast(4)) }
            name = file
            rest.removeFirst()
        }
        var text = ([name] + rest).joined(separator: " ")
        let limit = 120
        if text.count > limit { text = String(text.prefix(limit - 1)) + "…" }
        return text
    }

    /// The command a shell was given, for a shell that runs only builtins.
    static func shellCommand(_ args: [String]) -> String? {
        guard let at = args.firstIndex(where: isCommandFlag), at + 1 < args.count else { return nil }
        var text = args[(at + 1)...].joined(separator: " ")
        // Claude Code wraps its command in a snapshot of the shell: the part
        // after `eval` is what it ran.
        if let range = text.range(of: "&& eval '", options: .backwards) {
            let inner = text[range.upperBound...]
            text = inner.components(separatedBy: "' < /dev/null").first ?? String(inner)
        }
        return label([text.trimmingCharacters(in: .whitespacesAndNewlines)])
    }

    /// The process table, by pid, with each process's children.
    struct Table {
        let procs: [Int32: Proc]
        let children: [Int32: [Int32]]

        init(_ list: [Proc]) {
            var children: [Int32: [Int32]] = [:]
            for proc in list { children[proc.parent, default: []].append(proc.pid) }
            self.children = children
            procs = Dictionary(list.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        }

        /// The children of `pid`, oldest first; one that started before its
        /// parent is a stranger that reused a pid, and is left out.
        func children(of pid: Int32) -> [Proc] {
            guard let parent = procs[pid] else { return [] }
            return (children[pid] ?? []).filter { $0 != pid }.compactMap { procs[$0] }
                .filter { $0.started + 0.5 >= parent.started }
                .sorted { $0.started < $1.started }
        }

        /// `pid` and everything under it, parents before their children.
        func tree(_ pid: Int32) -> [Int32] {
            var out = [pid]
            var at = 0
            while at < out.count, out.count < 512 {
                out += children(of: out[at]).map(\.pid)
                at += 1
            }
            return out
        }

        /// The commands `owner` runs, through its sandboxes: each shell it ran
        /// a command in, and a program a shell handed itself over to (`bash
        /// -lc "npm run dev"` becomes `npm`) once it started well after the
        /// agent, unlike its helpers, which start with it.
        func commandRoots(_ owner: Int32, args: (Int32) -> [String]) -> [Int32] {
            guard let agent = procs[owner] else { return [] }
            var roots: [Int32] = []
            var look: [(Int32, Int)] = [(owner, 0)]
            while let (pid, depth) = look.popLast() {
                for child in children(of: pid) {
                    if SessionRunning.shells.contains(child.name) {
                        if SessionRunning.runsCommand(args(child.pid)) { roots.append(child.pid) }
                    } else if SessionRunning.wrappers.contains(child.name) {
                        if depth < 3 { look.append((child.pid, depth + 1)) }
                    } else if SessionRunning.consoleHosts.contains(child.name) {
                        continue
                    } else if child.started - agent.started >= SessionRunning.late, !SessionRunning.isHelper(args(child.pid)) {
                        roots.append(child.pid)
                    }
                }
            }
            return roots
        }
    }

    /// A command shell found for a session, with what it holds.
    struct Found: Equatable {
        let shell: Int32
        let started: Double
        let members: [Int32]
        let task: ClaudeRunningTask
    }

    /// What `owner` left running.
    static func find(_ table: Table, owner: Int32, now: Double, args: (Int32) -> [String],
                     ours: (Int32) -> Bool, ports: ([Int32]) -> [Int]) -> [Found] {
        var out: [Found] = []
        for shell in table.commandRoots(owner, args: args) {
            guard let root = table.procs[shell], now - root.started >= minAge else { continue }
            let members = table.tree(shell)
            // The island's own hook waits in a shell while it asks: not a task.
            if members.contains(where: ours) { continue }
            let program = members.compactMap { table.procs[$0] }
                .first { !shells.contains($0.name) && !wrappers.contains($0.name) && !consoleHosts.contains($0.name) }
                .flatMap { label(args($0.pid)) }
            guard let command = program ?? shellCommand(args(shell)) else { continue }
            let found = Array(Set(ports(members))).sorted()
            out.append(Found(shell: shell, started: root.started, members: members,
                             task: ClaudeRunningTask(id: "\(shell):\(Int(root.started.rounded()))", command: command,
                                                     ports: found, started: Date(timeIntervalSince1970: root.started))))
        }
        return out.sorted { $0.started < $1.started }
    }

    /// Whether a command's folder belongs to a session's: the folder itself
    /// or one inside it (`cd web && npm run dev`).
    static func trimmed(_ path: String) -> String {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    static func within(_ folder: String, _ cwd: String) -> Bool {
        let folder = trimmed(folder), cwd = trimmed(cwd)
        guard !cwd.isEmpty else { return false }
        return folder == cwd || folder.hasPrefix(cwd == "/" ? "/" : cwd + "/")
    }

    /// Of the sessions that share an owner (Codex's app-server runs every
    /// thread), the one a command in `folder` belongs to: the one with the
    /// deepest folder holding it, and none when two share that folder.
    static func owner(of folder: String, among sessions: [(id: String, cwd: String)]) -> String? {
        owner(of: folder, started: 0, among: sessions.map { (id: $0.id, cwd: $0.cwd, calls: []) })
    }

    /// How far a command's shell may start from the tool call that ran it:
    /// just after it, give or take the clocks.
    static let callBefore: Double = 2
    static let callAfter: Double = 5

    /// The same, for a command whose shell started at `started`: when
    /// several threads share the deepest folder (an older thread still
    /// loaded there), the one alone with a tool call that started just
    /// before the shell; else none.
    static func owner(of folder: String, started: Double,
                      among sessions: [(id: String, cwd: String, calls: [Double])]) -> String? {
        let holding = sessions.filter { within(folder, $0.cwd) }
        guard let deepest = holding.map({ trimmed($0.cwd).count }).max() else { return nil }
        let best = holding.filter { trimmed($0.cwd).count == deepest }
        if best.count == 1 { return best[0].id }
        let called = best.filter { thread in
            thread.calls.contains { started >= $0 - callBefore && started <= $0 + callAfter }
        }
        return called.count == 1 ? called[0].id : nil
    }

    // MARK: The tracker

    private struct Item {
        let session: String
        let shell: Int32
        let started: Double
        let task: ClaudeRunningTask
        /// The agent and project Port Manager names it by.
        let origin: Origin
    }

    /// The session behind a process, as Port Manager names it: "from Claude
    /// Code · my-app".
    struct Origin: Equatable {
        let agent: String
        let project: String
    }

    /// The session each of `pids` runs for, where it is known: a process
    /// whose own pid, or a parent's, is the shell of a command a session
    /// left running (same pid, same start). A guess is not known.
    static func origins(of pids: [Int32], table: Table, roots: [(shell: Int32, started: Double, origin: Origin)]) -> [Int32: Origin] {
        var out: [Int32: Origin] = [:]
        for pid in pids {
            var at = pid
            var steps = 0
            while let proc = table.procs[at], steps < 64 {
                if let root = roots.first(where: { $0.shell == at && abs($0.started - proc.started) < 1 }) {
                    out[pid] = root.origin
                    break
                }
                // A parent that started after its child is a stranger that reused a pid.
                guard proc.parent > 1, proc.parent != at,
                      let parent = table.procs[proc.parent], parent.started <= proc.started + 0.5 else { break }
                at = proc.parent
                steps += 1
            }
        }
        return out
    }

    /// The sessions behind processes that listen on ports, for Port Manager.
    static func origins(of pids: [Int32]) -> [Int32: Origin] {
        lock.lock()
        let roots = items.filter { !$0.task.guess }.map { (shell: $0.shell, started: $0.started, origin: $0.origin) }
        lock.unlock()
        guard !roots.isEmpty, !pids.isEmpty else { return [:] }
        return origins(of: pids, table: Platform.table(), roots: roots)
    }

    /// The processes under what each session left running, for the window one
    /// of them opened (#659). A guess is not known.
    static func processes() -> [String: [Int32]] {
        lock.lock()
        let roots = items.filter { !$0.task.guess }.map { (session: $0.session, shell: $0.shell, started: $0.started) }
        lock.unlock()
        guard !roots.isEmpty else { return [:] }
        let table = Platform.table()
        var out: [String: [Int32]] = [:]
        for root in roots where table.procs[root.shell].map({ abs($0.started - root.started) < 1 }) == true {
            out[root.session, default: []] += table.tree(root.shell)
        }
        return out
    }

    private static let lock = NSLock()
    private static var last: Double = 0
    private static var items: [Item] = []
    private static var focused: String?
    /// The last snapshot of each session that had something running, so it
    /// can stay listed, ended, while that still runs after its agent exits.
    private static var seen: [ClaudeSession] = []

    /// The session whose page is open, which is read more often.
    static func focus(_ session: String?) {
        lock.lock(); defer { lock.unlock() }
        focused = session
    }

    /// How often the processes are read: every two seconds while a
    /// session's page is open, else every six.
    private static var interval: Double { focused != nil ? 2 : 6 }

    /// Sets each session's `running`, reading the processes when it is time,
    /// and keeps a session whose agent exited listed, ended, while something
    /// it left still runs.
    static func decorate(_ sessions: [ClaudeSession], now: Date) -> [ClaudeSession] {
        let t = now.timeIntervalSince1970
        var sessions = sessions
        lock.lock()
        var left = false
        for gone in seen where !sessions.contains(where: { $0.id == gone.id }) {
            // Its agent still runs under another id (`/clear`): the new
            // session's scan takes its commands.
            if gone.pid > 0, sessions.contains(where: { $0.pid == gone.pid }) {
                left = true
                continue
            }
            if gone.ended == nil { left = true }
            sessions.append(ended(gone, now: now))
        }
        // A session that just left is read at once, so what it left is
        // checked without waiting for the next round.
        let due = left || t - last >= interval || t < last
        if due { last = t }
        let previous = items
        lock.unlock()
        if due {
            let scanned = scan(sessions, previous: previous, now: t)
            lock.lock()
            items = scanned
            lock.unlock()
        }
        lock.lock(); defer { lock.unlock() }
        let out = sessions.filter { session in session.ended == nil || items.contains { $0.session == session.id } }
            .map { session in
                var session = session
                let working = session.phase.isWorking
                session.running = items.filter { $0.session == session.id && (!working || !$0.task.ports.isEmpty) }.map(\.task)
                return session
            }
        seen = out.filter { session in items.contains { $0.session == session.id && !$0.task.guess } }
        return out
    }

    /// A session whose agent exited, as it stays listed: at rest, with
    /// nothing to answer, stop or reply to.
    static func ended(_ last: ClaudeSession, now: Date) -> ClaudeSession {
        var session = last
        let at = last.ended ?? now
        session.ended = at
        session.pid = 0
        session.phase = .idle
        session.phaseSince = at
        session.waitSeen = nil
        session.canStop = false
        session.canCompact = false
        session.permission = nil
        session.laterAsks = []
        session.waitingDiffs = []
        session.waitingFor = nil
        session.currentTool = nil
        session.backgroundLabel = nil
        session.limitStop = nil
        session.autoContinue = nil
        return session
    }

    /// Reads the next snapshot at once, as after a Stop.
    static func refreshSoon() {
        lock.lock(); defer { lock.unlock() }
        last = 0
    }

    /// Which processes run a session's commands: its own agent, and for
    /// Codex also its app-server, which runs every thread's.
    private static func owners(of session: ClaudeSession, codexServers: [Int32]) -> [Int32] {
        if session.host.remoteAlias != nil || session.origin != nil || session.id == ClaudeSessionSample.id { return [] }
        if session.provider == .codex { return codexServers + (session.pid > 0 ? [session.pid] : []) }
        return session.pid > 0 ? [session.pid] : []
    }

    private static func scan(_ sessions: [ClaudeSession], previous: [Item], now: Double) -> [Item] {
        // A Codex thread has no pid of its own until its terminal is found:
        // its app-server runs its commands.
        let wanted = sessions.filter { $0.ended == nil && !owners(of: $0, codexServers: $0.provider == .codex ? [0] : []).isEmpty }
        // What was kept for a session no longer listed at all is let go.
        let previous = previous.filter { item in sessions.contains { $0.id == item.session } }
        guard !wanted.isEmpty || !previous.isEmpty else { return [] }
        let table = Platform.table()
        let codexServers = wanted.contains { $0.provider == .codex } ? Platform.codexServers(table) : []
        let codex = wanted.filter { $0.provider == .codex }
            .map { (id: $0.id, cwd: $0.cwd, calls: $0.timeline.map(\.started.timeIntervalSince1970)) }
        var listening: [Int32: [Int]] = [:]
        let ports = { (members: [Int32]) -> [Int] in
            members.flatMap { pid in
                if let known = listening[pid] { return known }
                let found = Platform.listening(pid)
                listening[pid] = found
                return found
            }
        }
        var byOwner: [Int32: [Found]] = [:]
        var items: [Item] = []
        var listed = Set<String>()
        for session in wanted {
            for runner in owners(of: session, codexServers: codexServers) {
                let found = byOwner[runner] ?? find(table, owner: runner, now: now, args: Platform.arguments,
                                                    ours: Platform.isOurs, ports: ports)
                byOwner[runner] = found
                for item in found {
                    // A Codex owner may run several threads: each command goes
                    // to the thread of its folder, and to none when two share it.
                    if session.provider == .codex {
                        guard let folder = ClaudeSessionHosts.cwd(of: item.shell),
                              owner(of: folder, started: item.started, among: codex) == session.id else { continue }
                    }
                    guard listed.insert("\(session.id)|\(item.task.id)").inserted else { continue }
                    items.append(Item(session: session.id, shell: item.shell, started: item.started, task: item.task,
                                      origin: Origin(agent: session.provider.displayName, project: session.project)))
                }
            }
        }
        // A command seen under its agent stays its session's while it runs,
        // also once it left the tree: the agent exited, or the shell between
        // them did. A guess stays only beside one of those, with a session
        // whose agent exited: it alone never keeps a session listed, as it
        // may be the person's own. A session whose agent is still here has
        // its guesses looked for afresh; one still listed after its agent is
        // gone keeps them.
        let searched = Set(wanted.filter { $0.pid > 0 && table.procs[$0.pid] != nil }.map(\.id))
        for item in previous.filter({ !$0.task.guess }) + previous.filter({ $0.task.guess && !searched.contains($0.session) }) {
            if items.contains(where: { $0.shell == item.shell }) { continue }
            if item.task.guess, !items.contains(where: { $0.session == item.session && !$0.task.guess }) { continue }
            guard let proc = table.procs[item.shell], abs(proc.started - item.started) < 1 else { continue }
            let task = item.task.with(ports: Array(Set(ports(table.tree(item.shell)))).sorted())
            items.append(Item(session: item.session, shell: item.shell, started: item.started, task: task, origin: item.origin))
        }
        let taken = Set(items.flatMap { table.tree($0.shell) })
        let origin = { (id: String) -> Origin in
            let session = sessions.first { $0.id == id }
            return Origin(agent: session?.provider.displayName ?? "", project: session?.project ?? "")
        }
        let agents = wanted.filter { $0.pid > 0 }.map { (id: $0.id, pid: $0.pid, cwd: $0.cwd) }
        for stray in strays(table, agents: agents, now: now, ours: Platform.isOurs, cwd: ClaudeSessionHosts.cwd(of:))
            where !taken.contains(stray.root) {
            let found = Array(Set(ports(stray.members))).sorted()
            guard !found.isEmpty else { continue }
            let program = stray.members.compactMap { table.procs[$0] }
                .first { !shells.contains($0.name) && !wrappers.contains($0.name) && !consoleHosts.contains($0.name) }
                .flatMap { label(Platform.arguments($0.pid)) }
            guard let command = program ?? shellCommand(Platform.arguments(stray.root)) else { continue }
            items.append(Item(session: stray.session, shell: stray.root, started: stray.started,
                              task: ClaudeRunningTask(id: "\(stray.root):\(Int(stray.started.rounded()))", command: command,
                                                      ports: found, started: Date(timeIntervalSince1970: stray.started),
                                                      guess: true),
                              origin: origin(stray.session)))
        }
        return items.sorted { $0.started < $1.started }
    }

    /// Servers of terminal multiplexers, which detach from whoever started them.
    static let multiplexers: Set<String> = ["tmux", "screen", "zellij", "abduco", "dtach"]

    /// A process tree that left its agent's (`nohup`, `disown`) and may be
    /// one of its session's commands.
    struct Stray: Equatable {
        let session: String
        let root: Int32
        let started: Double
        let members: [Int32]
    }

    /// The processes launchd took in since an agent started, each in its
    /// session's folder and started after its agent: the servers it may have
    /// sent off with `nohup` or `disown`. An agent can be an orphan itself
    /// (started with `nohup`, its terminal closed): its own tree is never one.
    static func strays(_ table: Table, agents: [(id: String, pid: Int32, cwd: String)], now: Double,
                       ours: (Int32) -> Bool, cwd: (Int32) -> String?) -> [Stray] {
        // The home folder is where apps launched from the Dock or Finder keep
        // theirs, each one taken in by launchd: too broad to guess by.
        let home = trimmed(NSHomeDirectory())
        let starts = agents.filter { !$0.cwd.isEmpty && trimmed($0.cwd) != home }.compactMap { agent in
            table.procs[agent.pid].map { (id: agent.id, cwd: agent.cwd, started: $0.started) }
        }
        guard let since = starts.map(\.started).min() else { return [] }
        let pids = Set(agents.map(\.pid))
        var out: [Stray] = []
        for orphan in table.procs.values where orphan.parent == 1 && orphan.started >= since
            && now - orphan.started >= minAge && !pids.contains(orphan.pid)
            // A terminal multiplexer's server detaches by itself, and holds the person's own shells.
            && !multiplexers.contains(orphan.name) {
            guard let folder = cwd(orphan.pid) else { continue }
            // Of two sessions in the folder, the one that started last.
            guard let session = starts.filter({ orphan.started >= $0.started + 1 && trimmed($0.cwd) == trimmed(folder) })
                .max(by: { $0.started < $1.started }) else { continue }
            let members = table.tree(orphan.pid)
            if members.contains(where: { ours($0) || pids.contains($0) }) { continue }
            out.append(Stray(session: session.id, root: orphan.pid, started: orphan.started, members: members))
        }
        return out.sorted { $0.started < $1.started }
    }

    /// Ends a command a session left running, with everything under its
    /// shell: SIGTERM, then SIGKILL three seconds later for what is left.
    /// Nil when done, else why not.
    static func stop(session: String, task: String) -> Refusal? {
        lock.lock()
        let item = items.first { $0.session == session && $0.task.id == task }
        lock.unlock()
        guard let item else { return .missing }
        // A guess is not tied to the session: it may be the person's own.
        if item.task.guess { return .guessed }
        let table = Platform.table()
        // The pid must still be the shell the session started, not a stranger.
        guard let shell = table.procs[item.shell], abs(shell.started - item.started) < 1 else {
            refreshSoon()
            return .missing
        }
        let marks = table.tree(item.shell).compactMap { table.procs[$0] }.map { ($0.pid, $0.started) }
        Platform.terminate(marks, force: false)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) {
            let table = Platform.table()
            let left = marks.filter { pid, started in table.procs[pid].map { abs($0.started - started) < 1 } == true }
            if !left.isEmpty { Platform.terminate(left, force: true) }
            refreshSoon()
        }
        refreshSoon()
        return nil
    }

    enum Refusal: Equatable {
        /// It ended meanwhile, or was never listed.
        case missing
        /// Found by its folder, not under the agent: stopped where it runs.
        case guessed
    }

    // MARK: The Mac's processes

    enum Platform {
        static func table() -> Table {
            let count = proc_listallpids(nil, 0)
            guard count > 0 else { return Table([]) }
            var pids = [Int32](repeating: 0, count: Int(count) + 64)
            let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size))
            guard filled > 0 else { return Table([]) }
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            return Table(pids.prefix(Int(filled)).compactMap { pid in
                var info = proc_bsdinfo()
                guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
                let name = withUnsafeBytes(of: info.pbi_name) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
                let short = withUnsafeBytes(of: info.pbi_comm) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
                return Proc(pid: pid, parent: Int32(info.pbi_ppid), name: baseName(name.isEmpty ? short : name),
                            started: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000)
            })
        }

        static func arguments(_ pid: Int32) -> [String] { AgentAider.arguments(of: pid) }

        static func started(_ pid: Int32) -> Double? {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
        }

        static func codexServers(_ table: Table) -> [Int32] {
            table.procs.values.filter { $0.name == "codex" && arguments($0.pid).contains("app-server") }.map(\.pid)
        }

        /// The island's own hook (`nc -U <socket> # openbar-hook …`), or the island.
        static func isOurs(_ pid: Int32) -> Bool {
            if pid == getpid() { return true }
            return arguments(pid).contains { $0.contains("openbar-hook") || $0.contains("vorssaint-hook") }
        }

        /// The TCP ports a process listens on, from its open sockets.
        static func listening(_ pid: Int32) -> [Int] {
            sockets(pid).compactMap { $0.tcpsi_state == Int32(TSI_S_LISTEN) ? port($0.tcpsi_ini.insi_lport) : nil }
        }

        /// The ports on this Mac a process is connected to (#659).
        static func connected(_ pid: Int32) -> [Int] {
            sockets(pid).compactMap { socket in
                guard socket.tcpsi_state == Int32(TSI_S_ESTABLISHED), isLocal(socket.tcpsi_ini) else { return nil }
                return port(socket.tcpsi_ini.insi_fport)
            }
        }

        private static func port(_ raw: Int32) -> Int? {
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: raw)))
            return port > 0 ? port : nil
        }

        /// Whether the far end is this Mac: 127.x.x.x, ::1, or the first written as the second.
        private static func isLocal(_ info: in_sockinfo) -> Bool {
            if info.insi_vflag & UInt8(INI_IPV4) != 0 {
                return UInt32(bigEndian: info.insi_faddr.ina_46.i46a_addr4.s_addr) >> 24 == 127
            }
            return withUnsafeBytes(of: info.insi_faddr.ina_6) { raw in
                let bytes = Array(raw)
                let one = Array(repeating: UInt8(0), count: 15) + [1]
                return bytes == one || (bytes.prefix(12) == Array(one.prefix(10)) + [0xFF, 0xFF] && bytes[12] == 127)
            }
        }

        private static func sockets(_ pid: Int32) -> [tcp_sockinfo] {
            let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard bytes > 0 else { return [] }
            let stride = MemoryLayout<proc_fdinfo>.stride
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 16)
            let filled = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
            guard filled > 0 else { return [] }
            var found: [tcp_sockinfo] = []
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            for fd in fds.prefix(Int(filled) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                var info = socket_fdinfo()
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
                      info.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
                found.append(info.psi.soi_proto.pri_tcp)
            }
            return found
        }

        /// Asks each process to end (SIGTERM), or ends it (SIGKILL), children
        /// first, each only while its pid is still the process listed.
        static func terminate(_ marks: [(Int32, Double)], force: Bool) {
            for (pid, started) in marks.reversed() {
                guard let now = self.started(pid), abs(now - started) < 1 else { continue }
                kill(pid, force ? SIGKILL : SIGTERM)
            }
        }
    }
}
