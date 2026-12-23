// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Finishing a session's work from the phone (#618): the island's steps as
/// plain messages in the session's thread, each with the buttons of its next
/// step. A button goes once it is used, here or on the Mac, and what it did
/// is told in the same thread. The words and choices; `TelegramBridge` sends
/// them. Kept in step with `finishing.rs` on Windows and Linux.
enum PhoneFinishing {
    /// What a button of a step does.
    enum Take: Equatable {
        case seeChanges
        /// Shows the message and the files first; `true` opens the draft too.
        case commit(Bool)
        case commitNow(Bool)
        /// Pushes, and opens the draft where there is none.
        case openPR
        case showLog
        /// Shows what the agent would get first.
        case fix
        case fixNow
        case cleanUp
        /// `true` with changes nobody committed.
        case cleanUpNow(Bool)
        case keep
        case cancel
    }

    /// GitHub is asked again this often while checks run.
    static let follow: TimeInterval = 31
    static let filesShown = 10

    static func button(_ title: String, _ take: Take) -> PhoneButton { PhoneButton(title: title, action: .finish(take)) }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    static func link(_ pr: SessionFinish.PR) -> String {
        let url = PhoneHTML.escape(pr.url).replacingOccurrences(of: "\"", with: "&quot;")
        return "<a href=\"\(url)\">\(pr.draft ? "Draft PR" : "PR") #\(pr.number)</a>"
    }

    static func picked(_ work: SessionFinish.Status) -> [String] { work.files.filter(\.touched).map(\.path) }

    /// What a step looks like on the phone: the same words are not sent twice.
    static func mark(_ work: SessionFinish.Status) -> String {
        let checks = work.pr.map { "\($0.number):\($0.checks.count):\($0.broken?.name ?? String($0.running))" } ?? ""
        return "\(work.step.rawValue):\(work.head):\(work.fileCount):\(checks)"
    }

    /// The message about a step, with its buttons; nil for one the phone has
    /// nothing to do about.
    static func message(_ work: SessionFinish.Status, agent: String, replies: Bool, hideCode: Bool) -> PhoneMessage? {
        let branch = work.branch.map { "<code>\(PhoneHTML.escape($0))</code>" } ?? "no branch"
        let are = { (n: Int) in n == 1 ? "is" : "are" }
        var rows: [[PhoneButton]] = []
        switch work.step {
        case .checking: return nil
        case .commit:
            if work.merging { return nil }
            var text = "\(count(work.fileCount, "file", "files")) on \(branch) \(are(work.fileCount)) not committed."
            let see = hideCode ? [] : [button("See changes", .seeChanges)]
            guard !picked(work).isEmpty else {
                text += " None of them is known to be this session’s, so pick them on the computer."
                return see.isEmpty ? nil : PhoneMessage(text: text, buttons: [see])
            }
            rows.append(see + [button("Commit", .commit(false))])
            if work.host != .none { rows.append([button(work.pr == nil ? "Commit and open PR" : "Commit and push", .commit(true))]) }
            return PhoneMessage(text: text, buttons: rows)
        case .openPR:
            // Pushed where its pull request can't be followed: done from here.
            if work.unpushed == 0, !work.follows { return nil }
            let idea = work.needsBranch ? work.branchIdea : nil
            let place = idea.map { " It goes on a new branch, <code>\(PhoneHTML.escape($0))</code>." } ?? ""
            return PhoneMessage(text: "\(count(work.ahead, "commit", "commits")) on \(branch) \(are(work.ahead)) not in a PR." + place,
                                buttons: [[button(work.follows ? "Open draft PR" : "Push branch", .openPR)]])
        case .push:
            guard let pr = work.pr else { return nil }
            return PhoneMessage(text: "\(count(work.unpushed, "commit", "commits")) on \(branch) \(are(work.unpushed)) not pushed to \(link(pr)).",
                                buttons: [[button("Push", .openPR)]])
        case .open:
            guard let pr = work.pr else { return nil }
            if let check = pr.broken {
                let name = PhoneHTML.escape(check.name)
                if check.state == .cancelled { return PhoneMessage(text: "\(name) was cancelled on \(link(pr)).") }
                if check.hasLog, !hideCode { rows.append([button("Show log", .showLog)]) }
                if replies { rows.append([button("Let \(agent) fix it", .fix)]) }
                return PhoneMessage(text: "\(name) failed on \(link(pr)).", buttons: rows)
            }
            if pr.running { return PhoneMessage(text: "\(link(pr)) is open. Checks are running.") }
            if work.worktree { rows.append([button("Clean up", .cleanUp)]) }
            return PhoneMessage(text: pr.checks.isEmpty ? "\(link(pr)) is open. It has no checks." : "All checks passed on \(link(pr)).",
                                buttons: rows)
        case .merged:
            guard let pr = work.pr else { return nil }
            return PhoneMessage(text: "\(link(pr)) is merged. Remove the worktree and its branch?",
                                buttons: [[button("Keep", .keep), button("Clean up", .cleanUpNow(false))]])
        }
    }

    /// The message and the files a commit would have, before it is made.
    static func commitQuestion(_ work: SessionFinish.Status, name: String, withPR: Bool, hideCode: Bool) -> String {
        let files = picked(work)
        var first = "Commit \(count(files.count, "file", "files")) with this message?"
        if work.needsBranch, let idea = work.branchIdea { first += " It goes on a new branch, <code>\(PhoneHTML.escape(idea))</code>." }
        if withPR { first += " The branch is pushed after it." }
        var lines = [first, "<pre>\(PhoneHTML.escape(SessionFinish.firstMessage(name)))</pre>"]
        if !hideCode {
            lines += files.prefix(filesShown).map { "• \(PhoneHTML.escape(PhoneDiff.shortened($0)))" }
            if files.count > filesShown { lines.append("… and \(files.count - filesShown) more") }
        }
        let rest = work.fileCount - files.count
        if rest > 0 { lines.append("\(count(rest, "file", "files")) the session didn’t change stay as they are.") }
        return lines.joined(separator: "\n")
    }

    static func committed(_ files: Int) -> String { "Committed \(count(files, "file", "files"))." }

    static func said(_ problem: SessionFinish.Problem) -> String {
        switch problem {
        case .busy: return "That is already being done."
        case .moved: return "The branch changed meanwhile, so nothing was done."
        case .working: return "The agent is working again, so nothing was done."
        case .merging: return "A merge or rebase is under way. Finish it on the computer first."
        case .emptyMessage: return "The commit needs a message."
        case .nothingPicked: return "There is nothing of this session’s to commit."
        case .needsBranch, .badBranch: return "It needs a new branch. Name one on the computer."
        case .branchTaken: return "A branch with that name already exists. Name another on the computer."
        case .identity: return "Git doesn’t know your name and email yet. Set them on the computer first."
        case .hook: return "A git hook refused it. Look at what it says in Openbar on the computer."
        case .rejected: return "The push was rejected: the remote branch has commits this computer doesn’t. Pull them first."
        case .defaultBranch: return "Openbar doesn’t push to the default branch."
        case .noRemote: return "This repository has no remote to push to."
        case .network: return "Couldn’t reach the remote from the computer."
        case .signedOut: return "The computer is signed out of the remote. Sign in there first."
        case .limited: return "GitHub asked for a pause. Try again in a few minutes."
        case .notMerged: return "The PR isn’t merged with everything in this worktree."
        case .unsaved: return "This worktree has unsaved changes."
        case .noLog: return "This check has no log to read here."
        case .failed: return "That didn’t work. Look at it on the computer."
        }
    }

    static func fixPrompt(_ work: SessionFinish.Status, log: String?) -> String {
        guard let pr = work.pr, let check = pr.broken else { return "" }
        // A reply holds 4000 characters.
        return "The check “\(check.name)” failed on the pull request. Fix what it found:\n\n" + (log.map { SessionFinish.endOf($0) } ?? pr.url)
    }

    /// What the agent would get, to read before it goes.
    static func fixQuestion(_ prompt: String, check: String, hideCode: Bool) -> String {
        if hideCode {
            return "Send the agent the name of the failed check, \(PhoneHTML.escape(check)), and the end of its log? The log stays on the computer."
        }
        var shown = prompt
        if prompt.count > 3000, let gap = prompt.range(of: "\n\n") {
            shown = prompt[..<gap.lowerBound] + "\n\n… " + SessionFinish.endOf(String(prompt[gap.upperBound...]), most: 2800)
        }
        return "Send this to the agent?\n<pre>\(PhoneHTML.escape(shown))</pre>"
    }

    static func log(_ text: String) -> String { "<pre>\(PhoneHTML.escape(SessionFinish.endOf(text, most: 3000)))</pre>" }

    static func pushed(_ page: String?) -> String {
        guard let page else { return "The branch is pushed." }
        return "The branch is pushed. <a href=\"\(PhoneHTML.escape(page).replacingOccurrences(of: "\"", with: "&quot;"))\">Open the PR here</a>."
    }
}
