// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the phone says and offers at each step of finishing a session's
/// work (#618), in the words of Windows and Linux.
enum PhoneFinishingTests {
    static func work(_ step: SessionFinish.Step, checks: [(String, SessionFinish.CheckState)]? = nil) -> SessionFinish.Status {
        var work = SessionFinish.Status(step: step, branch: "feat/x", head: "a", ahead: 1, unpushed: 1, worktree: true)
        if let checks {
            work.unpushed = 0
            work.pr = SessionFinish.PR(number: 7, url: "https://github.com/sample/app/pull/7", draft: true,
                                       checks: checks.map { SessionFinish.Check(name: $0.0, state: $0.1, job: 1) })
        } else {
            work.files = [SessionFinish.File(path: "a.txt", touched: true), SessionFinish.File(path: "b.txt")]
            work.fileCount = 2
        }
        return work
    }

    static func titles(_ message: PhoneMessage?) -> [String] { (message?.buttons ?? []).flatMap { $0.map(\.title) } }

    static func run(_ suite: TestSuite) {
        let say = { (work: SessionFinish.Status, replies: Bool, hide: Bool) in
            PhoneFinishing.message(work, agent: "Claude", replies: replies, hideCode: hide)
        }
        suite.run("phone finishing: a commit") {
            var commit = work(.commit)
            let ready = say(commit, true, false)
            suite.expect(ready?.text == "2 files on <code>feat/x</code> are not committed.", "what is there")
            suite.expect(titles(ready) == ["See changes", "Commit", "Commit and open PR"], "its buttons")
            suite.expect(titles(say(commit, true, true)) == ["Commit", "Commit and open PR"], "no diff with Don't send code")
            let asked = PhoneFinishing.commitQuestion(commit, name: "Dark mode", withPR: true, hideCode: false)
            suite.expect(asked.contains("Commit 1 file with this message?") && asked.contains("<pre>Dark mode</pre>")
                && asked.contains("• a.txt") && !asked.contains("b.txt"), "the message and the files first")
            suite.expect(!PhoneFinishing.commitQuestion(commit, name: "x", withPR: false, hideCode: true).contains("a.txt"),
                         "no file names with Don't send code")
            commit.files[0].touched = false
            suite.expect(titles(say(commit, true, false)) == ["See changes"], "nothing of the session's: picked on the Mac")
            suite.expect(say(commit, true, true) == nil, "and then nothing to offer")
            commit.merging = true
            suite.expect(say(commit, true, false) == nil, "a merge is under way")
        }
        suite.run("phone finishing: checks") {
            suite.expect(say(work(.open, checks: [("Tests", .running)]), true, false)?.text.contains("Checks are running") == true, "running")
            let failed = work(.open, checks: [("Lint", .passed), ("Tests", .failed)])
            suite.expect(titles(say(failed, true, false)) == ["Show log", "Let Claude fix it"], "failed")
            suite.expect(titles(say(failed, true, true)) == ["Let Claude fix it"], "the log stays with Don't send code")
            suite.expect(titles(say(failed, false, false)) == ["Show log"], "a session that takes no reply")
            suite.expect(titles(say(work(.open, checks: [("Tests", .cancelled)]), true, false)).isEmpty, "cancelled")
            suite.expect(titles(say(work(.open, checks: [("Tests", .passed)]), true, false)) == ["Clean up"], "passed")
            let prompt = PhoneFinishing.fixPrompt(failed, log: String(repeating: "x", count: 5000) + "<end>")
            suite.expect(prompt.hasPrefix("The check “Tests” failed") && prompt.hasSuffix("<end>") && prompt.count < 4000, "fits a reply")
            let shown = PhoneFinishing.fixQuestion(prompt, check: "Tests", hideCode: false)
            suite.expect(shown.contains("&lt;end&gt;") && shown.count < 4096, "shown before it goes")
            suite.expect(!PhoneFinishing.fixQuestion(prompt, check: "Tests", hideCode: true).contains("xxx"), "but for its log")
            suite.expect(PhoneFinishing.mark(failed) != PhoneFinishing.mark(work(.open, checks: [("Lint", .passed), ("Tests", .running)])),
                         "news is told")
        }
        suite.run("phone finishing: merged") {
            let merged = say(work(.merged, checks: []), true, false)
            suite.expect(titles(merged) == ["Keep", "Clean up"], "asks first")
            suite.expect(merged?.buttons.first?.last?.action == .finish(.cleanUpNow(false)), "and keeps unsaved changes")
        }
    }
}
