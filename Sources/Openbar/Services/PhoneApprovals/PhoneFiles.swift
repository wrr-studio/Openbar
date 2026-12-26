// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Files an agent sends to the phone (#497): a PDF or a text file it links
/// in Markdown by its absolute path (`[report](/abs/report.pdf)`), from its
/// project's folder or a temp folder, never hidden or secret-looking, at
/// most `maxBytes` each and `most` a turn. A path that is only written, not
/// linked, stays a picture's business (PhoneImages). Kept in step with
/// phone::files (phone_cases.json "files" and "fileRules").
enum PhoneFiles {
    static let extensions = ["pdf", "txt", "log", "md", "csv", "json", "diff", "patch"]
    /// What Don't send code keeps on the computer: all but the PDF.
    static let textExtensions = ["txt", "log", "md", "csv", "json", "diff", "patch"]
    static let most = 4
    /// Under what both Telegram (50 MB) and Discord (20 MiB) take from a bot.
    static let maxBytes = 20_000_000
    /// Words in a folder's or file's name that mark it as holding a secret.
    static let secretWords = ["secret", "credential", "password", "passwd", "token", "apikey", "api_key", "api-key",
                              "private_key", "privatekey", "private-key", "id_rsa", "id_dsa", "id_ecdsa", "id_ed25519",
                              "keystore", "keychain", "service-account", "service_account", "serviceaccount", "adminsdk"]
    /// Extensions of files that hold keys or certificates.
    static let secretExtensions = ["p12", "pfx", "keystore", "jks", "pem", "key", "p8", "ppk"]

    /// Whether one part of a path is named like a secret: a word, or a key
    /// file's extension.
    static func secretName(_ part: String) -> Bool {
        let lower = part.lowercased()
        if secretWords.contains(where: { lower.contains($0) }) { return true }
        guard let dot = lower.lastIndex(of: ".") else { return false }
        return secretExtensions.contains(String(lower[lower.index(after: dot)...]))
    }

    /// Why a file doesn't go.
    enum Refusal: String, Equatable {
        case kind, outside, hidden, secret, missing, empty, tooBig, code
    }

    // MARK: Finding them

    /// The files an agent's words link: Markdown links and images whose
    /// address is an absolute path (or a `file://` address) ending in one of
    /// `extensions`, each once, `most` at most. Links shown as code (in
    /// backticks or a fenced block) are examples, not files to send.
    static func paths(in text: String) -> [String] {
        let chars = Array(uncoded(text))
        var found: [String] = []
        var index = 0
        while index < chars.count, found.count < most {
            guard chars[index] == "[", let (address, next) = link(chars, at: index) else {
                index += 1
                continue
            }
            index = next
            var path = address
            if path.prefix(5).lowercased() == "file:" {
                guard let local = PhoneImages.filePath(path) else { continue }
                path = local
            }
            guard !path.contains("://"), isAbsolute(path), kind(of: path) != nil, !found.contains(path) else { continue }
            found.append(path)
        }
        return found
    }

    /// The text with what is shown as code blanked out: blocks fenced in
    /// backticks or tildes, indented blocks, and spans in backticks, each as
    /// many spaces as it was long.
    static func uncoded(_ text: String) -> String {
        let chars = Array(unblocked(text))
        var out = ""
        var index = 0
        while index < chars.count {
            if chars[index] == "`" {
                var run = 0
                while index + run < chars.count, chars[index + run] == "`" { run += 1 }
                // The matching run of as many backticks closes it.
                var close = index + run
                var end: Int?
                while close < chars.count {
                    if chars[close] == "`" {
                        var other = 0
                        while close + other < chars.count, chars[close + other] == "`" { other += 1 }
                        if other == run { end = close + other; break }
                        close += other
                    } else {
                        close += 1
                    }
                }
                guard let end else {
                    // An unpaired run: plain text from here on.
                    out += String(repeating: " ", count: run)
                    index += run
                    continue
                }
                out += String(repeating: " ", count: end - index)
                index = end
                continue
            }
            out.append(chars[index])
            index += 1
        }
        return out
    }

    /// The text with its tilde-fenced and indented code blocks blanked out,
    /// line by line: a `~~~` fence (three or more, up to three spaces in)
    /// until one as long closes it, or to the end; an indented block (four
    /// spaces or a tab) where a blank line or another such line comes before
    /// it, as a paragraph's own indented line isn't code.
    static func unblocked(_ text: String) -> String {
        var out = ""
        var fence: Int?
        var afterBlank = true
        var inBlock = false
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (number, line) in lines.enumerated() {
            if number > 0 { out += "\n" }
            let blank = String(repeating: " ", count: line.count)
            let shallow = line.drop(while: { $0 == " " })
            let opening = line.count - shallow.count <= 3 ? shallow.prefix(while: { $0 == "~" }).count : 0
            if let length = fence {
                if opening >= length, shallow.dropFirst(opening).allSatisfy({ $0.isWhitespace }) { fence = nil }
                out += blank
                continue
            }
            if opening >= 3 {
                fence = opening
                out += blank
                continue
            }
            let isBlank = line.allSatisfy { $0.isWhitespace }
            if !isBlank, line.hasPrefix("    ") || line.hasPrefix("\t"), afterBlank || inBlock {
                inBlock = true
                out += blank
                continue
            }
            if !isBlank { inBlock = false }
            afterBlank = isBlank
            out += line
        }
        return out
    }

    /// A Markdown link starting at its `[` (`[label](address)`, the address
    /// maybe in angle brackets, maybe followed by a title), on one line: its
    /// address, and where the text after it starts.
    private static func link(_ chars: [Character], at open: Int) -> (String, Int)? {
        guard let close = chars[(open + 1)...].firstIndex(where: { $0 == "]" || $0.isNewline }),
              chars[close] == "]", close + 1 < chars.count, chars[close + 1] == "(" else { return nil }
        let start = close + 2
        let address: String
        let after: Int
        if start < chars.count, chars[start] == "<" {
            guard let end = chars[(start + 1)...].firstIndex(where: { $0 == ">" || $0 == "<" || $0.isNewline }),
                  chars[end] == ">" else { return nil }
            address = String(chars[(start + 1)..<end])
            after = end + 1
        } else {
            let end = chars[start...].firstIndex { $0 == ")" || $0.isWhitespace } ?? chars.count
            address = String(chars[start..<end])
            after = end
        }
        guard let end = chars[after...].firstIndex(where: { $0 == ")" || $0.isNewline }), chars[end] == ")" else { return nil }
        return (address.trimmingCharacters(in: .whitespacesAndNewlines), end + 1)
    }

    /// `/…`, `C:\…` or `C:/…`, `\\server\…`.
    static func isAbsolute(_ path: String) -> Bool {
        let bytes = Array(path.utf8)
        let drive = bytes.count > 2 && bytes[1] == UInt8(ascii: ":") && (bytes[2] == UInt8(ascii: "\\") || bytes[2] == UInt8(ascii: "/"))
            && ((bytes[0] >= 65 && bytes[0] <= 90) || (bytes[0] >= 97 && bytes[0] <= 122))
        return path.hasPrefix("/") || path.hasPrefix("\\\\") || drive
    }

    /// The extension a file goes by, lowercased, when it's one that goes.
    static func kind(of path: String) -> String? {
        let name = lastPart(path)
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return nil }
        let ext = name[name.index(after: dot)...].lowercased()
        return extensions.contains(ext) ? ext : nil
    }

    static func mime(of path: String) -> String {
        switch kind(of: path) {
        case "pdf": return "application/pdf"
        case "md": return "text/markdown"
        case "csv": return "text/csv"
        case "json": return "application/json"
        case "diff", "patch": return "text/x-diff"
        default: return "text/plain"
        }
    }

    // MARK: The rules

    /// Whether a file goes, from what is known of it: the path linked, where
    /// it really is (links followed), the folders files may come from (each
    /// with its links followed too), its size (nil: no regular file there),
    /// and whether Don't send code is on. `caseInsensitive`: folders compare
    /// as the Mac's and Windows' disks do.
    static func refusal(requested: String, resolved: String, roots: [String], size: Int?, hideCode: Bool,
                        caseInsensitive: Bool) -> Refusal? {
        guard let kind = kind(of: requested), self.kind(of: resolved) == kind else { return .kind }
        if hideCode, textExtensions.contains(kind) { return .code }
        // Where it is, and the same of the path as written when that is in one of the folders too.
        guard let inside = relative(resolved, roots: roots, caseInsensitive: caseInsensitive) else { return .outside }
        let written = relative(requested, roots: roots, caseInsensitive: caseInsensitive) ?? []
        if (inside + written).contains(where: { $0.hasPrefix(".") }) { return .hidden }
        if (inside + written).contains(where: secretName) { return .secret }
        guard let size else { return .missing }
        guard size > 0 else { return .empty }
        guard size <= maxBytes else { return .tooBig }
        return nil
    }

    /// Whether a path in a checkout is hidden (a part starting with a dot)
    /// or named like a secret: the new files /diff leaves out.
    static func isPrivate(_ path: String) -> Bool {
        let parts = normalized(path).split(separator: "/").map(String.init)
        return parts.contains { $0.hasPrefix(".") || secretName($0) }
    }

    /// Whether a picture is hidden or named like a secret, as written or
    /// where it really is. The folders the project itself is in don't count:
    /// a checkout under `.claude/worktrees` shows its pictures (#659).
    static func pictureIsPrivate(_ path: String, cwd: String, home: String) -> Bool {
        let resolve = { (path: String) in URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
        let hides = { (path: String, roots: [String]) in
            isPrivate(relative(path, roots: roots, caseInsensitive: true)?.joined(separator: "/") ?? path)
        }
        let roots = [cwd, NSTemporaryDirectory(), home]
        return hides(URL(fileURLWithPath: path).standardizedFileURL.path, roots) || hides(resolve(path), roots.map(resolve))
    }

    /// The parts of `path` under the first of `roots` it is in; nil when in none.
    static func relative(_ path: String, roots: [String], caseInsensitive: Bool) -> [String]? {
        let path = normalized(path)
        for root in roots.map(normalized) where !root.isEmpty {
            let prefix = root.hasSuffix("/") ? root : root + "/"
            let matches = caseInsensitive ? path.lowercased().hasPrefix(prefix.lowercased()) : path.hasPrefix(prefix)
            guard matches else { continue }
            let rest = path.dropFirst(prefix.count).split(separator: "/").map(String.init)
            // `..` that would climb out of the folder counts as outside.
            guard !rest.contains(".."), !rest.isEmpty else { continue }
            return rest.filter { $0 != "." }
        }
        return nil
    }

    /// Slashes one way, none doubled.
    private static func normalized(_ path: String) -> String {
        var out = ""
        for character in path.replacingOccurrences(of: "\\", with: "/") {
            if character == "/", out.hasSuffix("/"), out.count > 1 { continue }
            out.append(character)
        }
        return out
    }

    private static func lastPart(_ path: String) -> String {
        String(normalized(path).split(separator: "/").last ?? "")
    }

    /// The folders a session's files may come from: its git checkout's top
    /// (the folder itself when it's in none), unless that is the home folder
    /// or the disk's root, and the temp folders.
    /// A disk's or a share's top, never a folder files come from: `/`,
    /// `C:`, `C:/`, `//server/share`.
    static func isDiskRoot(_ path: String) -> Bool {
        var trimmed = normalized(path)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.isEmpty { return true }
        let characters = Array(trimmed)
        if characters.count == 2, characters[1] == ":", characters[0].isASCII, characters[0].isLetter { return true }
        guard trimmed.hasPrefix("//") else { return false }
        return trimmed.dropFirst(2).split(separator: "/").count <= 2
    }

    static func roots(cwd: String, home: String, temps: [String], exists: (String) -> Bool) -> [String] {
        var roots: [String] = []
        var folder = normalized(cwd)
        if folder.count > 1, folder.hasSuffix("/") { folder.removeLast() }
        var top: String?
        while !folder.isEmpty {
            if exists(folder == "/" ? "/.git" : folder + "/.git") { top = folder; break }
            guard folder != "/", let slash = folder.lastIndex(of: "/") else { break }
            folder = slash == folder.startIndex ? "/" : String(folder[..<slash])
        }
        let project = top ?? normalized(cwd)
        if !project.isEmpty, !isDiskRoot(project), normalized(project) != normalized(home) { roots.append(project) }
        roots += temps.filter { !$0.isEmpty }
        return roots
    }

    // MARK: On this Mac

    /// The file at `path` when it may go to the phone, where it really is.
    /// `temps` and `home` stand in for this Mac's in tests.
    static func check(_ path: String, cwd: String, hideCode: Bool, temps: [String]? = nil, home: String? = nil) -> URL? {
        let manager = FileManager.default
        let resolve = { (path: String) in URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
        let temps = (temps ?? [NSTemporaryDirectory(), "/tmp"]).map(resolve)
        let roots = Self.roots(cwd: resolve(cwd), home: resolve(home ?? NSHomeDirectory()), temps: Array(Set(temps)).sorted(),
                               exists: { manager.fileExists(atPath: $0) })
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let resolved = url.resolvingSymlinksInPath()
        let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        let size = values?.isRegularFile == true ? values?.fileSize : nil
        guard refusal(requested: url.path, resolved: resolved.path, roots: roots, size: size, hideCode: hideCode,
                      caseInsensitive: true) == nil else { return nil }
        return resolved
    }
}

/// /diff (#497): a session's uncommitted work against its last commit,
/// staged, unstaged and new files alike, read through a copy of the index
/// so the real one is never touched. Short, it shows under its summary;
/// longer, it goes as a file. Kept in step with phone::diff
/// (phone_cases.json "diff").
enum PhoneDiff {
    struct File: Equatable {
        /// Nil for a binary file.
        let added: Int?
        let deleted: Int?
        let path: String
    }

    struct Changes: Equatable {
        let project: String
        let files: [File]
        let patch: String
        /// New files kept out for being hidden or named like a secret.
        var leftOut = 0
    }

    enum Problem: Error, Equatable {
        case noGit, notRepo, noChanges, failed
    }

    /// What shows inline at most; more goes as a file.
    static let inlineFiles = 3
    static let inlineCharacters = 3000
    /// The biggest diff sent as a file.
    static let fileLimit = 10_000_000
    /// The files a summary lists by name: the rest are counted, so it stays
    /// one short message well under Telegram's 4096 characters.
    static let listed = 10
    /// The longest path a summary shows; a longer one keeps its end.
    static let pathLimit = 100

    /// A path no longer than `pathLimit`: a long one keeps its end, which
    /// names the file.
    static func shortened(_ path: String) -> String {
        guard path.utf16.count > pathLimit else { return path }
        var kept = ""
        var used = 0
        for character in path.reversed() {
            let size = character.utf16.count
            guard used + size <= pathLimit - 1 else { break }
            used += size
            kept.insert(character, at: kept.startIndex)
        }
        return "…" + kept
    }

    /// The changes in the git checkout `folder` is in.
    static func collect(in folder: String) -> Result<Changes, Problem> {
        guard SessionWorktrees.gitInstalled else { return .failure(.noGit) }
        return collect(in: folder) { arguments, extra in
            SessionWorktrees.git(arguments, in: folder, timeout: 30, extra: extra)
        }
    }

    /// The same, `git` run by `run` (its arguments, more of its environment).
    static func collect(in folder: String, run: ([String], [String: String]) -> ClaudeCLI.Output?) -> Result<Changes, Problem> {
        func text(_ output: ClaudeCLI.Output?) -> String? {
            guard let output, output.status == 0 else { return nil }
            return String(decoding: output.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let top = run(["rev-parse", "--show-toplevel"], [:]) else { return .failure(.failed) }
        guard top.status == 0, let root = text(top), !root.isEmpty else { return .failure(.notRepo) }
        // The whole checkout, wherever in it the session works.
        func git(_ arguments: [String], _ extra: [String: String]) -> ClaudeCLI.Output? { run(["-C", root] + arguments, extra) }
        // A copy of the index, so new files can join it without the real one changing.
        let real = text(git(["rev-parse", "--path-format=absolute", "--git-path", "index"], [:]))
            ?? text(git(["rev-parse", "--git-path", "index"], [:])).map { $0.hasPrefix("/") ? $0 : root + "/" + $0 }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("openbar-diff-\(UUID().uuidString).index")
        defer {
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.removeItem(at: copy.appendingPathExtension("lock"))
        }
        if let real, FileManager.default.fileExists(atPath: real) {
            guard (try? FileManager.default.copyItem(atPath: real, toPath: copy.path)) != nil else { return .failure(.failed) }
        }
        let index = ["GIT_INDEX_FILE": copy.path]
        // Nothing the checkout's settings name runs: no fsmonitor, no external diff, no textconv.
        let safe = ["-c", "core.fsmonitor=false", "-c", "core.quotepath=false"]
        // New files join it, but not hidden or secret-looking ones (a .env
        // nobody ignored, say): those stay on the computer.
        guard let others = git(safe + ["ls-files", "--others", "--exclude-standard", "-z"], [:]), others.status == 0 else {
            return .failure(.failed)
        }
        let untracked = others.out.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        let joining = untracked.filter { !PhoneFiles.isPrivate($0) }
        let leftOut = untracked.count - joining.count
        if !joining.isEmpty {
            let list = copy.appendingPathExtension("paths")
            defer { try? FileManager.default.removeItem(at: list) }
            // Their names as they are: no pathspec magic in a file's name.
            let adding = index.merging(["GIT_LITERAL_PATHSPECS": "1"]) { _, new in new }
            guard (try? Data(joining.joined(separator: "\0").utf8).write(to: list)) != nil else { return .failure(.failed) }
            // `--sparse`, for a sparse checkout's new files outside its cone
            // (refused without it); a git too old for it tries without; and
            // if they still can't join, the rest of the changes show all the same.
            _ = [["add", "-N", "--sparse"], ["add", "-N"]].contains { add in
                git(safe + add + ["--pathspec-from-file=" + list.path, "--pathspec-file-nul"], adding)?.status == 0
            }
        }
        let head = text(git(["rev-parse", "--verify", "-q", "HEAD^{commit}"], [:]))
        // A checkout with no commit yet: everything is new, against the empty tree.
        guard let base = head ?? text(git(["hash-object", "-t", "tree", "--stdin"], [:])), !base.isEmpty else {
            return .failure(.failed)
        }
        let options = ["diff", "-M", "--no-color", "--no-ext-diff", "--no-textconv"]
        guard let numstat = git(safe + options + ["--numstat", "-z", base], index), numstat.status == 0,
              let patch = git(safe + options + [base], index), patch.status == 0 else { return .failure(.failed) }
        let files = parse(numstat: numstat.out)
        guard !files.isEmpty else { return .failure(.noChanges) }
        let project = (root as NSString).lastPathComponent
        return .success(Changes(project: project, files: files, patch: String(decoding: patch.out, as: UTF8.self),
                                leftOut: leftOut))
    }

    /// `git diff --numstat -z`: `added\tdeleted\tpath\0`, or for a rename
    /// `added\tdeleted\t\0old\0new\0`; `-` for each count of a binary file.
    static func parse(numstat: Data) -> [File] {
        let fields = numstat.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        var files: [File] = []
        var index = 0
        while index < fields.count {
            let field = fields[index]
            index += 1
            let parts = field.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3 else { continue }
            var path = parts[2]
            if path.isEmpty, index + 1 < fields.count {
                path = fields[index] + " → " + fields[index + 1]
                index += 2
            }
            guard !path.isEmpty else { continue }
            files.append(File(added: Int(parts[0]), deleted: Int(parts[1]), path: path))
        }
        return files
    }

    // MARK: The message

    /// What /diff answers: the message, and the diff as a file when it
    /// doesn't show in it (nil when it does, or is too big to send).
    static func message(_ changes: Changes) -> (text: String, file: Data?) {
        let summary = self.summary(changes)
        if let inline = inline(changes, summary: summary) { return (inline, nil) }
        let data = Data(changes.patch.utf8)
        guard data.count <= fileLimit else {
            let megabytes = max(1, Int((Double(data.count) / 1_000_000).rounded()))
            return (summary + "\n\n" + tooBig(megabytes), nil)
        }
        return (summary, data)
    }

    /// `project · 2 files · +14 −3`, then a line a file: `+12 −3 path`,
    /// `binary path` for a binary one.
    static func summary(_ changes: Changes) -> String {
        let added = changes.files.compactMap(\.added).reduce(0, +)
        let deleted = changes.files.compactMap(\.deleted).reduce(0, +)
        let count = changes.files.count == 1 ? "1 file" : "\(changes.files.count) files"
        var lines = ["<b>\(PhoneHTML.escape(changes.project))</b> · \(count) · +\(added) −\(deleted)"]
        for file in changes.files.prefix(listed) {
            let counts = file.added.map { added in "+\(added) −\(file.deleted ?? 0)" } ?? "binary"
            lines.append("\(counts) \(PhoneHTML.escape(shortened(file.path)))")
        }
        if changes.files.count > listed { lines.append("… and \(changes.files.count - listed) more") }
        if changes.leftOut > 0 {
            lines.append(changes.leftOut == 1 ? "1 hidden or secret-looking new file left out"
                                              : "\(changes.leftOut) hidden or secret-looking new files left out")
        }
        return lines.joined(separator: "\n")
    }

    /// The summary with each file's diff under it, when the diff is short.
    static func inline(_ changes: Changes, summary: String) -> String? {
        guard changes.files.count <= inlineFiles, changes.patch.utf16.count <= inlineCharacters else { return nil }
        let blocks = sections(changes.patch).map { "<pre><code class=\"language-diff\">\(PhoneHTML.escape($0))</code></pre>" }
        guard !blocks.isEmpty else { return nil }
        let text = summary + "\n\n" + blocks.joined(separator: "\n")
        return text.utf16.count <= PhoneMessages.limit ? text : nil
    }

    /// Each file's part of a diff, without its `diff --git` and `index`
    /// lines: its `---`/`+++` lines name it.
    static func sections(_ patch: String) -> [String] {
        var sections: [[String]] = []
        var header = false
        for line in patch.components(separatedBy: "\n") {
            if line.hasPrefix("diff --git ") {
                sections.append([])
                header = true
                continue
            }
            guard !sections.isEmpty else { continue }
            if header, line.hasPrefix("index ") { continue }
            if line.hasPrefix("@@") { header = false }
            sections[sections.count - 1].append(line)
        }
        return sections.map { $0.joined(separator: "\n").trimmingCharacters(in: .newlines) }.filter { !$0.isEmpty }
    }

    /// The file's name: the project's, with nothing a file name can't hold.
    static func fileName(_ project: String) -> String {
        let kept = project.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || "-_.".unicodeScalars.contains($0) }
        let name = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return (name.isEmpty ? "changes" : name) + ".diff"
    }

    // MARK: What it says

    static let whereTo = "Write /diff in a session’s thread, or reply to one of its messages with it."
    static let hidden = "Diffs from the phone are off while Don’t send code is on."
    static let noGit = "Git isn’t installed on this computer."
    static func remote(_ name: String) -> String { "\(PhoneHTML.escape(name)) runs on another computer. Look at its changes there." }
    static func notRepo(_ name: String) -> String { "\(PhoneHTML.escape(name))’s folder isn’t a git repository." }
    static func noChanges(_ name: String) -> String { "\(PhoneHTML.escape(name)) has no uncommitted changes." }
    static func failed(_ name: String) -> String { "Couldn’t read the changes of \(PhoneHTML.escape(name))." }
    static func tooBig(_ megabytes: Int) -> String { "The diff is too big to send (\(megabytes) MB)." }

    static func said(_ problem: Problem, name: String) -> String {
        switch problem {
        case .noGit: return noGit
        case .notRepo: return notRepo(name)
        case .noChanges: return noChanges(name)
        case .failed: return failed(name)
        }
    }
}
