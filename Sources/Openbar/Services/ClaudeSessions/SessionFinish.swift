// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Finishing a session's work from its page (#618): which step the checkout
/// it works in is at, the commit, and the draft pull request. Every step is
/// read from the repository each time, so a restart in the middle changes
/// nothing. Then the pull request's checks, and once it is merged, the
/// worktree and its branch are cleaned up. It never forces a push, merges,
/// skips a hook, writes git's settings or pushes to the default branch.
/// Kept in step with `finish.rs` on Windows and Linux.
enum SessionFinish {
    static let quick: TimeInterval = 20
    /// Hooks run the repository's own tests, and signing may ask for a PIN.
    static let commitTime: TimeInterval = 15 * 60
    static let networkTime: TimeInterval = 60
    static let pushTime: TimeInterval = 10 * 60
    /// Files the page lists; the rest are counted.
    static let filesListed = 500
    /// Lines of a hook's output kept for the agent.
    static let hookLines = 60
    /// Lines of a failed check's log kept for the agent, and how long they may be.
    static let logLines = 60
    static let logCharacters = 3500
    /// GitHub lists a push's checks a moment after it.
    static let checksCome: TimeInterval = 90

    /// `gh` with these arguments in this folder; nil when it couldn't run.
    typealias GH = ([String], String) -> ClaudeCLI.Output?

    // MARK: What the page reads

    enum Step: String, Equatable {
        /// Changes that aren't committed.
        case commit
        /// Commits that aren't in a pull request.
        case openPR
        /// A pull request is open, and has commits it doesn't know of yet.
        case push
        /// A pull request is open with everything in it.
        case open
        /// The pull request with this work was merged.
        case merged
        /// Whether there is a pull request isn't known yet.
        case checking
    }

    struct File: Equatable {
        var path: String
        /// Where a moved file was.
        var from: String?
        var change: ClaudeFileDiff.Change = .update
        /// The session changed it, so it starts out picked.
        var touched = false
        var untracked = false
    }

    enum CheckState: String, Equatable {
        case running, passed, failed, cancelled, skipped
    }

    struct Check: Equatable {
        var name: String
        var state: CheckState
        /// The GitHub Actions job that ran it, whose log can be read.
        var job: Int?
        var hasLog: Bool { job != nil }
    }

    struct PR: Equatable {
        var number: Int
        var url: String
        var draft: Bool
        /// What GitHub runs on its last commit.
        var checks: [Check] = []
        /// Pushed just now: its checks aren't listed yet.
        var waiting = false
        var merged = false
        var head = ""
        /// The repository it is in, as `gh -R` takes it.
        var repository = ""

        var running: Bool { waiting || checks.contains { $0.state == .running } }
        /// The first check that went wrong, a failed one before a cancelled one.
        var broken: Check? {
            checks.first { $0.state == .failed } ?? checks.first { $0.state == .cancelled }
        }
        var allPassed: Bool { !checks.isEmpty && !running && broken == nil }
    }

    enum Host: Equatable { case none, github, other }

    struct Status: Equatable {
        var step: Step
        var branch: String?
        /// On the default branch or a detached HEAD: a branch comes first.
        var needsBranch = false
        var branchIdea: String?
        /// The commit it was read at: an action on another one is out of date.
        var head: String
        var files: [File] = []
        var fileCount = 0
        /// New files kept out for being hidden or named like a secret.
        var leftOut = 0
        /// Commits the default branch doesn't have.
        var ahead = 0
        var unpushed = 0
        var host = Host.github
        /// `gh` is here and the remote is GitHub, so the pull request can be followed.
        var follows = true
        /// The host has a page to open a pull request on, once the branch is pushed.
        var hasPage = true
        /// A merge, rebase or the like is under way, or files are in conflict.
        var merging = false
        /// In a worktree Claude Code or the island made, which has a fourth step.
        var worktree = false
        var pr: PR?
    }

    enum Opened: Equatable {
        case pr(PR)
        /// Pushed; the host's page for a new one, where it has one.
        case pushed(String?)
    }

    /// Why an action didn't happen, as the page words it.
    enum Problem: Error, Equatable {
        /// Another click, or the phone, is already at it.
        case busy
        /// The checkout isn't where the page last saw it.
        case moved
        /// The agent went back to work, or the session is gone.
        case working
        case merging, emptyMessage, nothingPicked, needsBranch, badBranch, branchTaken
        /// git doesn't know who commits.
        case identity
        /// A hook said no: its last line, and its output for the agent.
        case hook(message: String, output: String)
        /// The remote has commits this branch doesn't.
        case rejected
        /// It would go to the default branch.
        case defaultBranch
        case noRemote, network, signedOut
        /// GitHub limits how often it is asked.
        case limited
        /// The pull request isn't merged, or not with everything in the worktree.
        case notMerged
        /// The worktree has changes that would be lost.
        case unsaved
        /// The check keeps no log that can be read.
        case noLog
        case failed(String)
    }

    // MARK: Reading the checkout

    static func git(_ arguments: [String], _ root: String, timeout: TimeInterval = quick,
                    extra: [String: String] = [:]) -> ClaudeCLI.Output? {
        SessionWorktrees.git(arguments, in: root, timeout: timeout, extra: extra)
    }

    private static func said(_ output: ClaudeCLI.Output?) -> String? {
        guard let output, output.status == 0 else { return nil }
        let text = String(decoding: output.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func ok(_ output: ClaudeCLI.Output?) -> Bool { output?.status == 0 }

    private static func lines(_ text: String) -> [String] {
        // "\r\n" is one Character, so the split goes by scalars.
        text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            var line = String(line)
            if line.unicodeScalars.last == "\r" { line.unicodeScalars.removeLast() }
            return line
        }
    }

    static func exists(_ root: String, _ reference: String) -> Bool {
        ok(git(["rev-parse", "--verify", "-q", reference], root))
    }

    private static func count(_ root: String, _ arguments: [String]) -> Int {
        said(git(["rev-list", "--count"] + arguments, root)).flatMap(Int.init) ?? 0
    }

    /// The top of the checkout `folder` is in.
    static func rootOf(_ folder: String) -> String? {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &directory), directory.boolValue else { return nil }
        return said(git(["rev-parse", "--show-toplevel"], folder))
    }

    struct Checkout {
        var root: String
        var head: String
        var branch: String?
        var remote: String?
        var defaultBranch: String?

        /// Nil outside a repository, and in one with no commit yet.
        init?(_ folder: String) {
            guard let root = rootOf(folder), let head = said(git(["rev-parse", "--verify", "-q", "HEAD"], root)) else { return nil }
            self.root = root
            self.head = head
            let branch = SessionWorktrees.branch(root)
            self.branch = branch
            let remotes = said(git(["remote"], root)).map { SessionFinish.lines($0) } ?? []
            // Where `git push` would send it, before where it is pulled from.
            let setting = { (name: String) -> String? in
                said(git(["config", "--get", name], root)).flatMap { remotes.contains($0) ? $0 : nil }
            }
            let own = { (what: String) -> String? in branch.flatMap { setting("branch.\($0).\(what)") } }
            let chosen = own("pushRemote") ?? setting("remote.pushDefault") ?? own("remote")
            let remote = chosen ?? remotes.first { $0 == "origin" } ?? remotes.first
            self.remote = remote
            defaultBranch = remote.flatMap { remote in
                let name = said(git(["symbolic-ref", "--quiet", "--short", "refs/remotes/\(remote)/HEAD"], root))
                if let name, name.hasPrefix(remote + "/") { return String(name.dropFirst(remote.count + 1)) }
                return ["main", "master"].first { exists(root, "refs/remotes/\(remote)/\($0)") }
            }
        }

        var onDefault: Bool { branch.map { isDefaultName($0) || defaultBranch == $0 } ?? false }
        var needsBranch: Bool { branch == nil || onDefault }

        func remoteRef(_ branch: String) -> String? {
            guard let remote else { return nil }
            let name = "refs/remotes/\(remote)/\(branch)"
            return exists(root, name) ? name : nil
        }

        /// What the default branch doesn't have, as `rev-list` and `log` take it.
        var range: [String] {
            if let base = defaultBranch.flatMap(remoteRef) { return ["HEAD", "^\(base)"] }
            return ["HEAD", "--not", "--remotes"]
        }

        var ahead: Int { remote == nil ? 0 : SessionFinish.count(root, range) }

        var merging: Bool {
            guard let folder = said(git(["rev-parse", "--absolute-git-dir"], root)) else { return false }
            return ["MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply"]
                .contains { FileManager.default.fileExists(atPath: folder + "/" + $0) }
        }

        var address: Address? {
            guard let remote, let url = said(git(["remote", "get-url", "--push", remote], root)) else { return nil }
            return Address(url)
        }
    }

    /// The branch the remote merges into, for the checkout at `root`.
    static func defaultBranch(_ root: String) -> String? { Checkout(root)?.defaultBranch }

    /// Names no push goes to, whatever the remote says its default is.
    static func isDefaultName(_ branch: String) -> Bool { branch == "main" || branch == "master" }

    /// `git status --porcelain=v1 -z`: the files, how many new ones stay out,
    /// and whether any is in conflict.
    static func parseStatus(_ raw: Data) -> (files: [File], leftOut: Int, conflict: Bool) {
        let fields = raw.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        var files: [File] = []
        var leftOut = 0
        var conflict = false
        var index = 0
        while index < fields.count {
            let field = fields[index]
            index += 1
            guard field.count > 3 else { continue }
            let code = String(field.prefix(2))
            let path = String(field.dropFirst(3))
            var from: String?
            if code.contains("R") || code.contains("C"), index < fields.count {
                from = fields[index]
                index += 1
            }
            if code.contains("U") || code == "AA" || code == "DD" { conflict = true }
            // A repository inside this one is its own.
            if path.hasSuffix("/") { continue }
            // " A" is a new file `git add -N` told the index of.
            let new = code == "??" || code.hasPrefix("A") || code == " A"
            let hidden = from.map { !PhoneFiles.isPrivate($0) } ?? false
            if new || hidden, PhoneFiles.isPrivate(path) { leftOut += 1; continue }
            // A copy leaves its source as it was.
            files.append(File(path: path, from: code.contains("R") ? from : nil,
                              change: new ? .add : code.contains("D") ? .delete : .update, untracked: code == "??"))
        }
        return (files, leftOut, conflict)
    }

    /// Marks what the session changed. Its edits are kept as keys of the
    /// paths its agent named, so each file is tried in every way one names it.
    static func markTouched(_ files: inout [File], folder: String, root: String, keys: Set<UInt64>) {
        guard !keys.isEmpty else { return }
        let prefix = said(git(["rev-parse", "--show-prefix"], folder)) ?? ""
        let own = (folder.hasSuffix("/") ? folder : folder + "/")
        var bases = [root + "/"]
        // The root as the session's own folder spells it, a link in it included.
        if own.hasSuffix(prefix) { bases.append(String(own.dropLast(prefix.count))) }
        let known = { (path: String) -> Bool in
            var names = bases.map { $0 + path } + [path]
            if path.hasPrefix(prefix) {
                let inside = String(path.dropFirst(prefix.count))
                names += [inside, "./" + inside]
            }
            return names.contains { keys.contains(SessionHandoffLedger.key($0)) }
        }
        for index in files.indices {
            files[index].touched = known(files[index].path) || files[index].from.map(known) ?? false
        }
    }

    private static func changedFiles(_ root: String, folder: String,
                                     keys: Set<UInt64>) -> (files: [File], leftOut: Int, conflict: Bool)? {
        guard let output = git(["-c", "core.fsmonitor=false", "status", "--porcelain=v1", "-z", "--untracked-files=all",
                                "--ignore-submodules=dirty"], root), output.status == 0 else { return nil }
        var found = parseStatus(output.out)
        markTouched(&found.files, folder: folder, root: root, keys: keys)
        found.files = found.files.filter(\.touched) + found.files.filter { !$0.touched }
        return found
    }

    /// The first of `work`, a session's folder in the checkout at `root` and
    /// the keys of the files it changed, with some of those still uncommitted (#686).
    static func leftUncommitted(_ root: String, _ work: [(folder: String, keys: Set<UInt64>)]) -> Int? {
        guard !work.isEmpty, let found = changedFiles(root, folder: root, keys: []) else { return nil }
        return work.firstIndex { one in
            var files = found.files
            markTouched(&files, folder: one.folder, root: root, keys: one.keys)
            return files.contains(where: \.touched)
        }
    }

    /// The step a checkout is at. Files the session never touched don't hold
    /// up commits that are ready for a pull request.
    static func step(files: [File], ahead: Int, unpushed: Int, pr: PR?, known: Bool, made: Bool) -> Step? {
        if files.contains(where: \.touched) { return .commit }
        if !known { return .checking }
        guard let pr else { return ahead > 0 ? .openPR : files.isEmpty ? nil : .commit }
        if pr.merged { return made ? .merged : files.isEmpty ? nil : .commit }
        return unpushed > 0 ? .push : .open
    }

    /// Made by Claude Code or the island, so it may be cleaned up.
    static func isMade(_ folder: String) -> Bool {
        SessionWorktrees.worktreeFolder(folder) != nil
            && (folder.contains("/.claude/worktrees/") || SessionWorktrees.isOwn(folder))
    }

    /// The same, and it is this checkout. One inside another of theirs is
    /// left alone: its path names the outer one, which would go.
    private static func isMade(_ folder: String, _ root: String) -> Bool {
        isMade(folder) && SessionWorktrees.worktreeFolder(folder).flatMap(rootOf) == root
    }

    // MARK: What is kept between looks

    /// Everything shared by the looks and the actions, under one lock.
    private final class Memory: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Kept()
        func with<T>(_ body: (inout Kept) -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body(&value)
        }
    }

    private struct Kept {
        /// Pull requests found, for the page to open with; an entry of none for a branch without.
        var prs: [String: PR?] = [:]
        /// Checkouts an action is at.
        var atWork: Set<String> = []
        /// When each checkout was last pushed from here.
        var pushed: [String: Date] = [:]
        /// When GitHub was last asked about each checkout.
        var asked: [String: Date] = [:]
        /// Until when GitHub isn't asked, and how many pauses it asked for in a row.
        var pause: (until: Date, times: Int)?
        /// The repository a remote's pull requests go to.
        var targets: [String: String] = [:]
        /// Branches whose merged worktree stays, and the file they are in.
        var stays: [String] = []
        var staysFile: URL?
        var onAction: (@Sendable () -> Void)?
        var askAgain: TimeInterval = 30
    }

    private static let memory = Memory()

    /// Tests ask as often as they like, and each repository anew.
    static func forTests() { memory.with { $0 = Kept(); $0.askAgain = 0 } }

    private static func name(_ root: String, _ branch: String) -> String { root + "\u{1}" + branch }

    private static func knownPR(_ root: String, _ branch: String) -> PR?? { memory.with { $0.prs[name(root, branch)] } }
    private static func keepPR(_ root: String, _ branch: String, _ pr: PR?) {
        memory.with { _ = $0.prs.updateValue(pr, forKey: name(root, branch)) }
    }

    /// How much a look at the steps asks.
    enum Look {
        /// The checkout alone.
        case here
        /// GitHub too, unless it was asked a moment ago.
        case online
        /// GitHub in any case: the person asked.
        case fresh
    }

    /// Whether GitHub may be asked about this checkout now, and notes that it is.
    private static func due(_ root: String) -> Bool {
        memory.with { kept in
            if let at = kept.asked[root], Date().timeIntervalSince(at) < kept.askAgain { return false }
            kept.asked[root] = Date()
            return true
        }
    }

    /// A minute, then twice as long each time it says so again, half an hour at most.
    static func pauseLength(_ times: Int) -> TimeInterval { min(60 * pow(2, Double(min(times, 5))), 30 * 60) }

    private static func pause() {
        memory.with { kept in
            let times = kept.pause.map { $0.times + 1 } ?? 0
            kept.pause = (Date().addingTimeInterval(pauseLength(times)), times)
        }
    }

    private static var isLimited: Bool { memory.with { $0.pause.map { Date() < $0.until } ?? false } }

    /// Told once an action at a checkout is over.
    static func onAction(_ tell: @escaping @Sendable () -> Void) { memory.with { $0.onAction = tell } }

    // MARK: The step

    /// Where the work in `folder` stands; nil when there is nothing left to
    /// do. Unless it looks here alone, GitHub is asked for the branch's pull
    /// request; without it, what was last heard is used.
    static func status(_ folder: String, keys: Set<UInt64> = [], name: String, look: Look = .online, gh: GH?) -> Status? {
        guard let checkout = Checkout(folder), let found = changedFiles(checkout.root, folder: folder, keys: keys) else { return nil }
        let ahead = checkout.ahead
        let address = checkout.address
        let host: Host = checkout.remote == nil ? .none : address?.isGitHub == true ? .github : .other
        let made = isMade(folder, checkout.root)
        if look == .fresh { memory.with { _ = $0.asked.removeValue(forKey: checkout.root) } }
        var known = true
        var pr: PR?
        // Merged and fetched, a branch may have nothing of its own left.
        if let branch = checkout.branch, let address, let gh, host == .github, ahead > 0 || made, !checkout.onDefault {
            if look != .here, !isLimited, due(checkout.root) {
                // A look that failed leaves what was known; the button says why.
                switch follow(gh, checkout, address, branch) {
                case .success(let found):
                    keepPR(checkout.root, branch, found)
                    pr = found
                case .failure:
                    pr = knownPR(checkout.root, branch) ?? nil
                }
            } else if let found = knownPR(checkout.root, branch) {
                pr = found
            } else {
                known = false
            }
        }
        // Work done after the merge isn't in it.
        if let merged = pr, merged.merged, !contained(checkout, merged) { pr = nil }
        let unpushed = checkout.branch.flatMap(checkout.remoteRef).map { count(checkout.root, ["HEAD", "^\($0)"]) } ?? ahead
        guard let step = step(files: found.files, ahead: ahead, unpushed: unpushed, pr: pr, known: known, made: made) else { return nil }
        if step == .merged, memory.with({ $0.stays.contains(keptName(checkout)) }) { return nil }
        let needsBranch = checkout.needsBranch
        return Status(step: step, branch: checkout.branch, needsBranch: needsBranch,
                      branchIdea: needsBranch ? branchIdea(checkout.root, name) : nil, head: checkout.head,
                      files: Array(found.files.prefix(filesListed)), fileCount: found.files.count, leftOut: found.leftOut,
                      ahead: ahead, unpushed: unpushed, host: host, follows: host == .github && gh != nil,
                      hasPage: checkout.branch.flatMap { address?.newPR($0, base: nil) } != nil,
                      merging: found.conflict || checkout.merging, worktree: made, pr: pr)
    }

    /// A branch name from the session's, not taken yet.
    private static func branchIdea(_ root: String, _ name: String) -> String {
        let taken = said(git(["for-each-ref", "--format=%(refname:short)", "refs/heads"], root)).map(lines) ?? []
        let slug = SessionWorktrees.slug(name)
        return SessionWorktrees.unique(slug.isEmpty || isDefaultName(slug) ? "session" : slug, taken: Set(taken))
    }

    /// Everything uncommitted in the checkout, file by file.
    static func changes(_ folder: String) -> [ClaudeFileDiff]? {
        guard let checkout = Checkout(folder), let files = changedFiles(checkout.root, folder: folder, keys: [])?.files,
              case .success(let read) = PhoneDiff.collect(in: folder) else { return nil }
        var diffs = ClaudeFileDiffs.patch(path: "", read.patch)
        for file in files {
            if let index = diffs.firstIndex(where: { $0.path == file.path || $0.movedTo == file.path }) {
                diffs[index].change = file.change
            } else {
                // Binary, empty, or only moved: named, with no lines to show.
                diffs.append(ClaudeFileDiff(path: file.path, change: file.change))
            }
            if let from = file.from, let index = diffs.firstIndex(where: { $0.path == file.path }) {
                diffs[index].path = from
                diffs[index].movedTo = file.path
            }
        }
        return ClaudeFileDiffs.limited(diffs)
    }

    // MARK: One action at a time

    /// Runs `action` on the checkout, held, and still at the commit the page
    /// saw: a second click, or the same button on the phone, finds it taken.
    private static func acting<T>(_ folder: String, _ head: String,
                                  _ action: (inout Checkout) -> Result<T, Problem>) -> Result<T, Problem> {
        guard let root = rootOf(folder) else { return .failure(.moved) }
        guard memory.with({ $0.atWork.insert(root).inserted }) else { return .failure(.busy) }
        defer {
            // What it changed is asked about at once, and the other places
            // that show this checkout look again.
            let tell = memory.with { kept in
                kept.atWork.remove(root)
                kept.asked[root] = nil
                return kept.onAction
            }
            tell?()
        }
        guard var checkout = Checkout(folder), checkout.head == head else { return .failure(.moved) }
        return action(&checkout)
    }

    /// Starts the branch the person named, when the checkout needs one.
    private static func startBranch(_ checkout: inout Checkout, _ name: String?) -> Problem? {
        guard checkout.needsBranch else { return nil }
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return .needsBranch }
        guard !name.hasPrefix("-"), ok(git(["check-ref-format", "--branch", name], checkout.root)),
              !isDefaultName(name), checkout.defaultBranch != name else { return .badBranch }
        if exists(checkout.root, "refs/heads/\(name)") || checkout.remoteRef(name) != nil { return .branchTaken }
        guard let output = git(["switch", "--no-track", "-c", name], checkout.root) else { return .failed("") }
        guard output.status == 0 else { return .failed(SessionWorktrees.lastLine(output.error)) }
        checkout.branch = name
        return nil
    }

    // MARK: Commit

    /// A list of paths for git to read, as they are: said here and not in
    /// the environment, which the repository's hooks would inherit.
    private static func list(_ paths: [String]) -> URL? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("openbar-commit-\(UUID().uuidString).paths")
        let text = paths.map { ":(top,literal)\($0)" }.joined(separator: "\0")
        return (try? Data(text.utf8).write(to: file)) == nil ? nil : file
    }

    /// Commits the picked files, whole, and nothing else: what is staged
    /// beside them stays staged. The new commit.
    static func commit(_ folder: String, head: String, picked: [String], message: String,
                       branch: String?) -> Result<String, Problem> {
        let message = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return .failure(.emptyMessage) }
        return acting(folder, head) { checkout in
            guard let found = changedFiles(checkout.root, folder: folder, keys: []) else { return .failure(.failed("")) }
            if found.conflict || checkout.merging { return .failure(.merging) }
            // Only what git lists as changed now: a file that went back to how it
            // was drops out, and one kept out for its name can't be asked for.
            let wanted = Set(picked)
            let files = found.files.filter { wanted.contains($0.path) }
            guard !files.isEmpty else { return .failure(.nothingPicked) }
            guard ok(git(["var", "GIT_COMMITTER_IDENT"], checkout.root)) else { return .failure(.identity) }
            if let problem = startBranch(&checkout, branch) { return .failure(problem) }
            let root = checkout.root
            let new = files.filter(\.untracked).map(\.path)
            guard let all = list(files.flatMap { [$0.path] + ($0.from.map { [$0] } ?? []) }) else { return .failure(.failed("")) }
            defer { try? FileManager.default.removeItem(at: all) }
            guard let newList = list(new) else { return .failure(.failed("")) }
            defer { try? FileManager.default.removeItem(at: newList) }
            let from = { (file: URL) in ["--pathspec-from-file=\(file.path)", "--pathspec-file-nul"] }
            if !new.isEmpty {
                // `commit` takes only files git knows of.
                let added = git(["add", "-N"] + from(newList), root)
                if let added, added.status != 0 { return .failure(.failed(SessionWorktrees.lastLine(added.error))) }
            }
            let output = git(["commit", "--only", "-m", message] + from(all), root, timeout: commitTime)
            if ok(output) { settleIndex(root) }
            if ok(output) { return said(git(["rev-parse", "HEAD"], root)).map { .success($0) } ?? .failure(.failed("")) }
            if !new.isEmpty { _ = git(["reset", "-q"] + from(newList), root) }
            return .failure(output.map { refusal(root, $0, hooks: ["pre-commit", "prepare-commit-msg", "commit-msg"]) } ?? .failed(""))
        }
    }

    /// `commit --only` leaves the index with the files as they were before a
    /// hook formatted them or added its own, so they would still read as
    /// uncommitted. The index takes what was committed; what is staged beside
    /// it stays.
    private static func settleIndex(_ root: String) {
        guard let changed = git(["diff-tree", "--no-commit-id", "--name-only", "--no-renames", "-r", "-z", "HEAD"], root),
              changed.status == 0 else { return }
        let paths = changed.out.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        guard !paths.isEmpty, let file = list(paths) else { return }
        defer { try? FileManager.default.removeItem(at: file) }
        _ = git(["reset", "-q", "--pathspec-from-file=\(file.path)", "--pathspec-file-nul"], root)
    }

    /// Why git stopped: one of `hooks` said no, or git did.
    private static func refusal(_ root: String, _ output: ClaudeCLI.Output, hooks: [String]) -> Problem {
        let text = plain(String(decoding: output.out, as: UTF8.self) + "\n" + output.error)
        let all = lines(text).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let last = all.last?.trimmingCharacters(in: .whitespaces) ?? ""
        let hooked = hooks.contains { hook in
            guard let path = said(git(["rev-parse", "--git-path", "hooks/\(hook)"], root)) else { return false }
            return FileManager.default.isExecutableFile(atPath: path.hasPrefix("/") ? path : root + "/" + path)
        }
        if !hooked || all.contains(where: { $0.hasPrefix("fatal: ") }) { return .failed(last) }
        // git's own closing words on a push say nothing of why.
        let why = all.filter { !$0.hasPrefix("error: failed to push") }
        return .hook(message: why.last?.trimmingCharacters(in: .whitespaces) ?? last,
                     output: why.suffix(hookLines).joined(separator: "\n"))
    }

    /// Text without a terminal's colors and cursor moves.
    static func plain(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        let scalars = Array(text.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            index += 1
            switch scalar {
            case "\u{1b}":
                guard index < scalars.count, scalars[index] == "[" else { continue }
                index += 1
                while index < scalars.count, !("@"..."~").contains(scalars[index]) { index += 1 }
                index += 1
            case "\r":
                if index >= scalars.count || scalars[index] != "\n" { out.append("\n") }
            case "\n", "\t":
                out.append(scalar)
            default:
                if scalar.properties.generalCategory != .control { out.append(scalar) }
            }
        }
        return String(out)
    }

    // MARK: Pull request

    /// Where a remote is: its host and the repository's path there.
    struct Address: Equatable {
        var host: String
        var path: String

        /// `https://host/owner/repo.git`, `ssh://git@host:22/owner/repo` and
        /// `git@host:owner/repo.git`; nil for a folder on this Mac.
        init?(_ url: String) {
            var host: Substring, path: Substring
            if let scheme = url.range(of: "://") {
                let rest = url[scheme.upperBound...]
                guard url[..<scheme.lowerBound] != "file", let slash = rest.firstIndex(of: "/") else { return nil }
                host = rest[..<slash]
                path = rest[rest.index(after: slash)...]
                if let at = host.lastIndex(of: "@") { host = host[host.index(after: at)...] }
                host = host.prefix { $0 != ":" }
            } else {
                guard let colon = url.firstIndex(of: ":") else { return nil }
                host = url[..<colon]
                path = url[url.index(after: colon)...]
                guard host.count > 1, !host.contains("/") else { return nil }
                if let at = host.lastIndex(of: "@") { host = host[host.index(after: at)...] }
            }
            var trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if trimmed.hasSuffix(".git") { trimmed.removeLast(4) }
            guard !host.isEmpty, trimmed.contains("/") else { return nil }
            let name = host.lowercased()
            // An SSH alias for a second account, such as `github-work`.
            // Or `github.com-work`, as GitHub's own guides name one.
            let rest = name.hasPrefix("github.com") ? name.dropFirst("github.com".count) : ""
            let alias = !name.contains(".") && name.hasPrefix("github")
                || (rest.hasPrefix("-") || rest.hasPrefix("_")) && !rest.contains(".")
            self.host = alias || name == "ssh.github.com" ? "github.com" : name
            self.path = trimmed
        }

        var isGitHub: Bool {
            (host == "github.com" || host.hasPrefix("github.")) && path.split(separator: "/", omittingEmptySubsequences: false).count == 2
        }
        var owner: String { path.split(separator: "/").first.map(String.init) ?? "" }
        var name: String { host + "/" + path }

        private static func encoded(_ text: String, slash: Bool) -> String {
            var plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~")
            if slash { plain.insert("/") }
            return text.addingPercentEncoding(withAllowedCharacters: plain) ?? text
        }

        /// The host's page for a new pull request, where it is known.
        func newPR(_ branch: String, base: String?) -> String? {
            let site = "https://\(host)/\(Self.encoded(path, slash: true))"
            if isGitHub {
                let from = Self.encoded(branch, slash: true)
                return "\(site)/compare/\(base.map { Self.encoded($0, slash: true) + "..." } ?? "")\(from)?expand=1"
            }
            if host.contains("gitlab") {
                return "\(site)/-/merge_requests/new?merge_request%5Bsource_branch%5D=\(Self.encoded(branch, slash: false))"
            }
            if host == "bitbucket.org" { return "\(site)/pull-requests/new?source=\(Self.encoded(branch, slash: false))" }
            return nil
        }
    }

    private static func json(_ data: Data) -> Any? { try? JSONSerialization.jsonObject(with: data) }

    /// The repository a pull request goes to: the one a fork came from.
    /// Asked once a run.
    private static func target(_ gh: GH, _ root: String, _ address: Address) -> Result<String, Problem> {
        if let known = memory.with({ $0.askAgain > 0 ? $0.targets[address.name] : nil }) { return .success(known) }
        guard let output = gh(["repo", "view", address.name, "--json", "isFork,parent"], root) else { return .failure(.failed("")) }
        guard output.status == 0 else { return .failure(networkProblem(output)) }
        let value = json(output.out) as? [String: Any]
        let parent = value?["parent"] as? [String: Any]
        var found = address.name
        if value?["isFork"] as? Bool == true, let owner = (parent?["owner"] as? [String: Any])?["login"] as? String,
           let name = parent?["name"] as? String {
            found = "\(address.host)/\(owner)/\(name)"
        }
        memory.with { $0.targets[address.name] = found }
        return .success(found)
    }

    /// The branch's pull request, whoever opened it: an open one, else the
    /// latest merged one.
    private static func findPR(_ gh: GH, _ root: String, _ address: Address, _ branch: String) -> Result<PR?, Problem> {
        target(gh, root, address).flatMap { repository in
            guard let output = gh(["pr", "list", "-R", repository, "--head", branch, "--state", "all", "--limit", "30",
                                   "--json", "number,url,state,isDraft,headRefOid,headRepositoryOwner"], root)
            else { return .failure(.failed("")) }
            guard output.status == 0 else { return .failure(networkProblem(output)) }
            return .success(pickPR(output.out, owner: address.owner, repository: repository))
        }
    }

    static func pickPR(_ list: Data, owner: String, repository: String) -> PR? {
        let list = json(list) as? [[String: Any]] ?? []
        let read = { (state: String) -> PR? in
            list.filter { item in
                // Someone else's fork can have a branch of the same name.
                let login = (item["headRepositoryOwner"] as? [String: Any])?["login"] as? String
                return item["state"] as? String == state && (login.map { $0.lowercased() == owner.lowercased() } ?? true)
            }
            .compactMap { item in
                guard let number = item["number"] as? Int, let url = item["url"] as? String else { return nil }
                return PR(number: number, url: url, draft: item["isDraft"] as? Bool ?? false, merged: state == "MERGED",
                          head: item["headRefOid"] as? String ?? "", repository: repository)
            }
            .max { $0.number < $1.number }
        }
        return read("OPEN") ?? read("MERGED")
    }

    /// What git or `gh` said about reaching the host.
    private static func networkProblem(_ output: ClaudeCLI.Output) -> Problem {
        let text = plain(output.error)
        let lower = text.lowercased()
        let says = { (words: [String]) in words.contains { lower.contains($0) } }
        if says(["rate limit", "http 429", "abuse detection"]) {
            pause()
            return .limited
        }
        if says(["gh auth login", "authentication failed", "could not read username", "could not read password",
                 "permission denied (publickey", "terminal prompts disabled", "bad credentials"]) { return .signedOut }
        if says(["could not resolve host", "couldn't connect", "failed to connect", "error connecting to",
                 "connection timed out", "connection refused", "network is unreachable", "no such host",
                 "operation timed out"]) { return .network }
        return .failed(SessionWorktrees.lastLine(text))
    }

    /// The one push there is: this branch to its own name, nothing forced,
    /// no tags or submodules with it, no settings written.
    static func pushArguments(remote: String, branch: String) -> [String] {
        ["push", "--no-follow-tags", "--recurse-submodules=no", remote, "refs/heads/\(branch):refs/heads/\(branch)"]
    }

    private static func push(_ checkout: Checkout) -> Problem? {
        guard let remote = checkout.remote else { return .noRemote }
        guard let branch = checkout.branch else { return .needsBranch }
        if checkout.onDefault { return .defaultBranch }
        // git's words are read below, so they are asked for in English.
        let english = ["LC_ALL": "en_US.UTF-8", "LANGUAGE": "en"]
        // What the remote itself calls its default, not what was last fetched.
        // Where it is pushed to, when that isn't where it is fetched from.
        let fetched = said(git(["remote", "get-url", remote], checkout.root))
        let pushed = said(git(["remote", "get-url", "--push", remote], checkout.root))
        guard let asked = git(["ls-remote", "--symref", pushed == fetched ? remote : pushed ?? remote, "HEAD"], checkout.root, timeout: networkTime, extra: english)
        else { return .network }
        guard asked.status == 0 else { return networkProblem(asked) }
        let answer = String(decoding: asked.out, as: UTF8.self)
        let mark = "ref: refs/heads/"
        let said = lines(answer).first { $0.hasPrefix(mark) }?.dropFirst(mark.count).prefix { $0 != "\t" }
        // An empty repository makes the first branch it gets its default.
        if answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || said.map(String.init) == branch { return .defaultBranch }
        guard let output = git(pushArguments(remote: remote, branch: branch), checkout.root, timeout: pushTime, extra: english)
        else { return .network }
        if output.status == 0 {
            memory.with { $0.pushed[checkout.root] = Date() }
            return nil
        }
        if output.error.contains("[rejected]") { return .rejected }
        if let why = lines(output.error).last(where: { $0.contains("[remote rejected]") }) {
            return .failed(why.trimmingCharacters(in: CharacterSet(charactersIn: " !")))
        }
        let problem = networkProblem(output)
        if case .failed = problem { return refusal(checkout.root, output, hooks: ["pre-push"]) }
        return problem
    }

    /// A title and body from the commits: one commit's own message, or the
    /// first one's subject over a list of all of them.
    private static func describe(_ checkout: Checkout) -> (title: String, body: String) {
        let text = said(git(["log", "--no-show-signature", "--reverse", "--no-merges", "--format=%s%x1f%b%x1e"] + checkout.range, checkout.root)) ?? ""
        let commits = text.split(separator: "\u{1e}").compactMap { commit -> (String, String)? in
            let parts = commit.split(separator: "\u{1f}", maxSplits: 1, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }
        guard let first = commits.first else { return (checkout.branch ?? "", "") }
        return commits.count == 1 ? first : (first.0, commits.map { "- \($0.0)" }.joined(separator: "\n"))
    }

    /// Pushes the branch and opens a draft for it, or picks up the pull
    /// request it has. Without a `gh` that can, the host's own page takes over.
    static func openPR(_ folder: String, head: String, branch: String?, gh: GH?) -> Result<Opened, Problem> {
        acting(folder, head) { checkout in
            guard checkout.remote != nil else { return .failure(.noRemote) }
            guard checkout.ahead > 0 else { return .failure(.moved) }
            if let problem = startBranch(&checkout, branch) ?? push(checkout) { return .failure(problem) }
            let branch = checkout.branch ?? ""
            let address = checkout.address
            if let address, let gh, address.isGitHub { return finishPR(checkout, branch, address, gh) }
            return .success(.pushed(address?.newPR(branch, base: checkout.defaultBranch)))
        }
    }

    /// The pull request of a branch already pushed to GitHub.
    private static func finishPR(_ checkout: Checkout, _ branch: String, _ address: Address, _ gh: GH) -> Result<Opened, Problem> {
        let root = checkout.root
        let page = Result<Opened, Problem>.success(.pushed(address.newPR(branch, base: checkout.defaultBranch)))
        let opened = { (pr: PR) -> Result<Opened, Problem> in
            keepPR(root, branch, pr)
            return .success(.pr(pr))
        }
        switch findPR(gh, root, address, branch) {
        case .success(let pr?) where !pr.merged: return opened(pr)
        case .success: break
        // Signed out of `gh`, though git could push: the browser may be signed in.
        case .failure(.signedOut): return page
        case .failure(let problem): return .failure(problem)
        }
        let repository: String
        switch target(gh, root, address) {
        case .success(let found): repository = found
        case .failure(let problem): return .failure(problem)
        }
        let (title, body) = describe(checkout)
        guard let output = gh(["pr", "create", "-R", repository, "--head",
                               repository == address.name ? branch : "\(address.owner):\(branch)", "--draft",
                               "--title", title, "--body", body], root) else { return .failure(.network) }
        guard output.status == 0 else {
            let lower = output.error.lowercased()
            if lower.contains("already exists"), case .success(let pr?) = findPR(gh, root, address, branch) { return opened(pr) }
            // Not every plan has drafts, and one that isn't asks people to review.
            if lower.contains("draft pull requests are not supported") { return page }
            return .failure(networkProblem(output))
        }
        let url = lines(String(decoding: output.out, as: UTF8.self)).map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix("https://") } ?? ""
        if let number = url.split(separator: "/").last.flatMap({ Int($0) }) {
            return opened(PR(number: number, url: url, draft: true, waiting: true, head: checkout.head, repository: repository))
        }
        switch findPR(gh, root, address, branch) {
        case .success(let pr?): return opened(pr)
        case .success: return .failure(.failed(""))
        case .failure(let problem): return .failure(problem)
        }
    }

    // MARK: Checks

    /// The branch's pull request with its checks.
    private static func follow(_ gh: GH, _ checkout: Checkout, _ address: Address, _ branch: String) -> Result<PR?, Problem> {
        var pr: PR
        switch findPR(gh, checkout.root, address, branch) {
        case .success(let found?): pr = found
        case .success: return .success(nil)
        case .failure(let problem): return .failure(problem)
        }
        if pr.merged {
            // As far as this checkout goes, it is all in there.
            if !contained(checkout, pr), gitHubContains(gh, checkout, pr) { pr.head = checkout.head }
        } else {
            guard let output = gh(["pr", "view", String(pr.number), "-R", pr.repository, "--json",
                                   "headRefOid,statusCheckRollup"], checkout.root) else { return .failure(.failed("")) }
            guard output.status == 0 else { return .failure(networkProblem(output)) }
            let value = json(output.out) as? [String: Any]
            let head = value?["headRefOid"] as? String ?? pr.head
            let checks = parseChecks(value?["statusCheckRollup"])
            let pushed = memory.with { $0.pushed[checkout.root] }.map { Date().timeIntervalSince($0) < checksCome } ?? false
            // Those of the commit before the one just pushed say nothing of it.
            let old = head != checkout.head && pushed && ancestor(checkout.root, head, "HEAD")
            pr.waiting = pushed && (old || checks.isEmpty)
            pr.checks = old ? [] : checks
            pr.head = head
        }
        memory.with { $0.pause = nil }
        return .success(pr)
    }

    /// The latest run of each check, in the order GitHub lists them. A check
    /// run has a status and a conclusion; an older kind of status has one state.
    static func parseChecks(_ list: Any?) -> [Check] {
        var found: [(key: String, started: String, check: Check)] = []
        for item in list as? [[String: Any]] ?? [] {
            let text = { (key: String) in item[key] as? String ?? "" }
            let run = !text("name").isEmpty
            let name = run ? text("name") : text("context")
            guard !name.isEmpty else { continue }
            let state: CheckState
            if run {
                switch (text("status"), text("conclusion")) {
                case ("COMPLETED", "SUCCESS"): state = .passed
                case ("COMPLETED", "NEUTRAL"), ("COMPLETED", "SKIPPED"): state = .skipped
                case ("COMPLETED", "CANCELLED"), ("COMPLETED", "STALE"): state = .cancelled
                case ("COMPLETED", _): state = .failed
                default: state = .running
                }
            } else {
                switch text("state") {
                case "SUCCESS": state = .passed
                case "FAILURE", "ERROR": state = .failed
                default: state = .running
                }
            }
            var job: Int?
            let page = text("detailsUrl")
            if let mark = page.range(of: "/job/"), page[..<mark.lowerBound].contains("/actions/runs/") {
                job = Int(page[mark.upperBound...].prefix { !"?#/".contains($0) })
            }
            let entry = (key: text("workflowName") + "\u{1}" + name, started: text("startedAt"),
                         check: Check(name: name, state: state, job: job))
            if let index = found.firstIndex(where: { $0.key == entry.key }) {
                if found[index].started <= entry.started { found[index] = entry }
            } else {
                found.append(entry)
            }
        }
        return found.map(\.check)
    }

    /// The end of a check's log, up to what went wrong in it.
    static func log(_ folder: String, check name: String, gh: GH?) -> Result<String, Problem> {
        guard let checkout = Checkout(folder), let branch = checkout.branch,
              let pr = knownPR(checkout.root, branch) ?? nil else { return .failure(.moved) }
        let check = pr.checks.first { $0.name == name && $0.state == .failed } ?? pr.checks.first { $0.name == name }
        let parts = pr.repository.split(separator: "/", maxSplits: 1).map(String.init)
        guard let job = check?.job, let gh, parts.count == 2 else { return .failure(.noLog) }
        // Not `gh run view`, which waits for the whole run to end.
        let ask = ["api", "--hostname", parts[0], "repos/\(parts[1])/actions/jobs/\(job)/logs"]
        guard var output = gh(ask, checkout.root) else { return .failure(.network) }
        // gh 2.97 and later keeps a log with colors in it back until it is told
        // to; an older one doesn't know the option. `logEnd` takes them out.
        let colorsToo = "--allow-escape-sequences"
        if output.status != 0, output.error.contains(colorsToo) {
            guard let again = gh(ask + [colorsToo], checkout.root) else { return .failure(.network) }
            output = again
        }
        guard output.status == 0 else {
            let problem = networkProblem(output)
            if case .failed = problem { return .failure(.noLog) }
            return .failure(problem)
        }
        let text = logEnd(String(decoding: output.out, as: UTF8.self))
        return text.isEmpty ? .failure(.noLog) : .success(text)
    }

    /// The last lines up to the last error: what comes after it only tidies up.
    static func logEnd(_ raw: String) -> String {
        let all = lines(plain(raw.hasPrefix("\u{feff}") ? String(raw.dropFirst()) : raw)).map { line -> String in
            // Each line starts with its time.
            let time = line.prefix { $0 != " " }
            guard time.hasSuffix("Z"), time.contains("T") else { return line }
            return String(line.dropFirst(time.count + 1))
        }
        .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let end = all.lastIndex { $0.hasPrefix("##[error]") }.map { $0 + 1 } ?? all.count
        let kept = all[max(0, end - logLines)..<end].filter { !$0.hasPrefix("##[endgroup]") }.map { line -> String in
            let mark = ["##[error]", "##[group]", "##[warning]", "##[command]"].first { line.hasPrefix($0) }
            return String(line.dropFirst(mark?.count ?? 0))
        }
        return String(kept.joined(separator: "\n").suffix(logCharacters))
    }

    // MARK: Clean up

    private static func ancestor(_ root: String, _ older: String, _ newer: String) -> Bool {
        ok(git(["merge-base", "--is-ancestor", older, newer], root))
    }

    /// Whether the pull request has the checkout's last commit in it. A
    /// squash or a rebase leaves the branch's own commits out of the default
    /// branch, so the pull request's own are what counts.
    private static func contained(_ checkout: Checkout, _ pr: PR) -> Bool {
        !pr.head.isEmpty && (pr.head == checkout.head || ancestor(checkout.root, "HEAD", pr.head))
    }

    /// The same asked of GitHub, for a pull request someone else added to.
    private static func gitHubContains(_ gh: GH, _ checkout: Checkout, _ pr: PR) -> Bool {
        let parts = pr.repository.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return false }
        let answer = said(gh(["api", "--hostname", parts[0], "repos/\(parts[1])/compare/\(checkout.head)...\(pr.head)",
                              "--jq", ".status"], checkout.root))
        return answer == "ahead" || answer == "identical"
    }

    /// Removes the worktree of a merged pull request through `remove`, then
    /// its local branch. GitHub is asked once more first, and changes nobody
    /// committed stay unless `anyway` says to lose them.
    static func cleanUp(_ folder: String, head: String, anyway: Bool, gh: GH?,
                        remove: (Bool) -> WorktreeRemoval) -> Problem? {
        let result: Result<Bool, Problem> = acting(folder, head) { checkout in
            guard isMade(folder, checkout.root), !checkout.onDefault, let branch = checkout.branch, let address = checkout.address, let gh
            else { return .failure(.notMerged) }
            switch follow(gh, checkout, address, branch) {
            case .failure(let problem): return .failure(problem)
            case .success(let pr):
                guard let pr, pr.merged, contained(checkout, pr) else { return .failure(.notMerged) }
            }
            let status = git(["status", "--porcelain", "--untracked-files=normal"], checkout.root)
            if !anyway, !ok(status) || status?.out.isEmpty == false { return .failure(.unsaved) }
            switch remove(anyway) {
            case .done: break
            case .unsaved: return .failure(.unsaved)
            case .failed(let message): return .failure(.failed(message))
            }
            deleteBranch(SessionWorktrees.repository(of: folder), branch, at: head)
            memory.with { _ = $0.prs.removeValue(forKey: name(checkout.root, branch)) }
            return .success(true)
        }
        if case .failure(let problem) = result { return problem }
        return nil
    }

    /// Removes a worktree Claude Code or the island made, for a session that
    /// is no background job.
    static func removeMade(_ path: String, force: Bool) -> WorktreeRemoval {
        guard isMade(path), let folder = SessionWorktrees.worktreeFolder(path) else { return .failed("") }
        let root = SessionWorktrees.repository(of: folder)
        let output = git(["worktree", "remove"] + (force ? ["--force"] : []) + [folder], root, timeout: 60)
        _ = git(["worktree", "prune"], root)
        return ok(output) ? .done : .failed(output.map { SessionWorktrees.lastLine($0.error) } ?? "")
    }

    /// Deletes the local branch, only while it is still at the merged commit
    /// and no other checkout is on it. One that stays does no harm.
    private static func deleteBranch(_ repository: String, _ branch: String, at head: String) {
        let name = "refs/heads/\(branch)"
        guard let list = said(git(["worktree", "list", "--porcelain"], repository)),
              !lines(list).contains("branch \(name)") else { return }
        _ = git(["update-ref", "-d", name, head], repository)
    }

    // MARK: Keep

    private static func keptName(_ checkout: Checkout) -> String { name(checkout.root, checkout.branch ?? "") }

    static func loadKept(_ file: URL) {
        let list = (try? Data(contentsOf: file)).flatMap { json($0) as? [String] } ?? []
        memory.with { $0.staysFile = file; $0.stays = list }
    }

    /// Keep: the merged branch's worktree stays and isn't asked about again.
    static func keep(_ folder: String, head: String) -> Problem? {
        let result: Result<Bool, Problem> = acting(folder, head) { checkout in
            let name = keptName(checkout)
            memory.with { kept in
                kept.stays.removeAll { $0 == name }
                kept.stays = (kept.stays + [name]).suffix(500)
                guard let file = kept.staysFile, let data = try? JSONSerialization.data(withJSONObject: kept.stays) else { return }
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
            return .success(true)
        }
        if case .failure(let problem) = result { return problem }
        return nil
    }

    // MARK: gh

    /// The `gh` on this Mac, with nothing to ask; nil without one.
    static func gh() -> GH? {
        let shell = ClaudeCLI.shell()
        let places = (shell.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/gh" }
            + ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]
        guard let path = places.first(where: FileManager.default.isExecutableFile(atPath:)) else { return nil }
        var environment = shell.environment
        environment["GH_PROMPT_DISABLED"] = "1"
        environment["GH_NO_UPDATE_NOTIFIER"] = "1"
        environment["NO_COLOR"] = "1"
        return { ClaudeCLI.run(path, $0, environment: environment, folder: $1, timeout: networkTime) }
    }

    // MARK: What the strip and the phone make of it

    enum View: String, Equatable { case merging, commit, openPR, pushed, push, open, failed, merged }

    static func view(_ status: Status?, pushedHead: String? = nil) -> View? {
        guard let status else { return nil }
        switch status.step {
        case .commit: return status.merging ? .merging : .commit
        case .openPR:
            // Pushed where the pull request can't be followed: opened, or not, over there.
            return status.unpushed == 0 && (!status.follows || pushedHead == status.head) ? .pushed : .openPR
        case .push: return .push
        case .open: return status.pr?.broken != nil ? .failed : .open
        case .merged: return .merged
        // Until GitHub answers, nothing is claimed.
        case .checking: return nil
        }
    }

    /// How many of the steps at the bottom are done.
    static func stepsDone(_ view: View, pr: PR?) -> Int {
        switch view {
        case .merged: return 3
        case .open: return pr?.allPassed == true ? 3 : 2
        case .failed, .push: return 2
        case .openPR, .pushed: return 1
        case .merging, .commit: return 0
        }
    }

    /// The first commit message: the session's name on one line.
    static func firstMessage(_ name: String) -> String {
        let line = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > 72 else { return line }
        return line.prefix(71).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// A reply holds 4000 characters, and what went wrong is at the end of an output.
    static func endOf(_ output: String, most: Int = 3500) -> String { String(output.suffix(most)) }
}
