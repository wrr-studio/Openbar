// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Sessions section in each language (#502): every table reads its own
/// words, counted phrases take the form the language wants, and English reads
/// exactly as it did before the words moved into fields.
enum SessionStringsLocalizationTests {
    static let translated = AppLanguage.allCases.filter { $0 != .enUS }

    /// Fields some language writes the same as English: the French
    /// "Sessions", the German "Build", Claude Code's "Bypass" and the like.
    static let sameInSomeLanguages: Set<String> = [
        "agentInEditorFormat", "agentPicker", "autoMark", "background", "checkBuild", "checkLint", "checkTests",
        "chooseFolder",
        "conversation", "effortPicker", "extrasTitle", "handoffFilesOne", "imageFormat", "laterMinute", "logs", "minutesFormat",
        "modelPicker", "noticeNo", "planBypass", "planManual", "progressRing", "recentFork", "ruleActionLabel", "ruleAgents", "ruleFolder", "runInTerminal",
        "scheduledInFormat",
        "stepAgent", "stepOptions", "stepPrompt", "teamTitle", "title", "worktreeMark",
    ]

    static func run(_ suite: TestSuite) {
        english(suite)
        let base = FeatureStrings.notchClaudeSessions(.enUS)
        for language in translated {
            let text = FeatureStrings.notchClaudeSessions(language)
            let name = language.rawValue
            suite.expect(text.language == language, "\(name): the Sessions table knows its language")
            suite.expect(text.waitingPermission != base.waitingPermission
                         && text.newSession != base.newSession
                         && text.waitingFor(minutes: 17) != base.waitingFor(minutes: 17),
                         "\(name): the words from #502 are translated")
            let fields = LocalizationTests.fields(text)
            let still = LocalizationTests.fields(base)
                .filter { fields[$0.key] == $0.value && !sameInSomeLanguages.contains($0.key) }
                .keys.sorted()
            suite.expect(still.isEmpty, "\(name): Sessions words still in English: \(still.joined(separator: ", "))")
            suite.expect(Set(text.shells.keys) == Set(base.shells.keys) && Set(text.hats.keys) == Set(base.hats.keys)
                         && Set(text.eyewears.keys) == Set(base.eyewears.keys)
                         && Set(text.extras.keys) == Set(base.extras.keys),
                         "\(name): every outfit has a name")
            suite.expect(text.waitingFor(minutes: 17).contains("17") && text.waitingFor(minutes: 75).contains("15")
                         && text.contextFull(80).contains("80") && text.contextFull(80).contains("%") && text.stepLabel(2, of: 4, "X").contains("X"),
                         "\(name): formatted Sessions words carry their numbers and names")
        }
        counted(suite)
    }

    /// The fields replaced phrases written in code; English must not change.
    static func english(_ suite: TestSuite) {
        let text = FeatureStrings.notchClaudeSessions(.enUS)
        suite.expect(text.waitingFor(minutes: 17) == "waiting 17 min" && text.waitingFor(minutes: 75) == "waiting 1h 15m",
                     "English waiting time reads as before")
        suite.expect(text.awayFor(minutes: 45) == "45 min" && text.awayFor(minutes: 130) == "2h 10m"
                     && text.minutes(5) == "5 min", "English away time reads as before")
        suite.expect(text.contextFull(80) == "Context 80% full" && text.contextSoon("Codex") == "Codex will compact this conversation soon"
                     && text.compactedAt("15:30") == "Compacted 15:30", "English context words read as before")
        suite.expect(text.teamMembers(1) == "Team · 1 teammate" && text.teamMembers(3) == "Team · 3 teammates"
                     && text.teamTasks(2, 5) == "Team · 2 of 5 tasks" && text.teamWantsToRun("ann", "ls") == "ann wants to run ls",
                     "English team words read as before")
        suite.expect(text.menuBarWaiting(0) == "Nothing is waiting for you" && text.menuBarWaiting(1) == "1 session is waiting for you"
                     && text.menuBarWaiting(4) == "4 sessions are waiting for you", "English menu bar count reads as before")
        suite.expect(text.handoffFiles(1) == "1 file" && text.handoffFiles(2) == "2 files"
                     && text.handoffCheckFailed(.lint) == "Lint failed" && text.handoffKind(.format) == "Format",
                     "English handoff words read as before")
        suite.expect(text.diffShowAll(1) == "Show the line" && text.diffShowAll(7) == "Show all 7 lines"
                     && text.diffMoreLines(1) == "… 1 more line" && text.diffHiddenLines(3) == "3 unchanged lines"
                     && text.diffShowBelow == "Show \(ClaudeFileDiffs.expandStep) more lines below"
                     && text.diffCounts(added: 2, removed: 1) == "2 added, 1 removed"
                     && text.diffLineLabel(added: true, removed: false, number: 3, text: "x") == "Added, line 3: x"
                     && text.diffLineLabel(added: false, removed: false, number: nil, text: "y") == "Unchanged: y",
                     "English diff words read as before")
        suite.expect(text.stepLabel(2, of: 4, "Agent") == "Step 2 of 4: Agent" && text.safeCount(1) == "1 safe command"
                     && text.safeCount(2) == "2 safe commands" && text.recentDaysValue(1) == "1 day"
                     && text.recentDaysValue(30) == "30 days" && text.recentClearConfirm(4) == "Clear 4",
                     "English new-session and recent words read as before")
        suite.expect(text.risk(.deletes) == "Deletes files" && text.risk(.safe) == nil
                     && text.autoMarkHelp(.codex).hasPrefix("Codex runs with approvals off")
                     && text.alwaysProceedConfirmTitle("Codex") == "Always proceed for Codex?"
                     && text.agentAutoState(.installed, present: false, shown: true) == "Connected, not found on this Mac",
                     "English risk and agent words read as before")
        suite.expect(text.teamAsks("Bash") == "Asks to use Bash" && text.teamReplyTo("ann") == "Reply to ann…"
                     && text.teamOpenPane("ann") == "Open ann’s pane" && text.quietHiddenCount(3) == "3 hidden"
                     && text.noticeFrom("ci") == "Notice from ci" && text.questionFrom("ci") == "Question from ci"
                     && text.noticeLeft("2 min") == "2 min left" && text.inMultiplexer("tmux") == "In a tmux pane"
                     && text.cliInstalled("/usr/local/bin/openbar") == "Installed at /usr/local/bin/openbar"
                     && text.cliOccupied("/x") == "Something else is already at /x"
                     && text.cliFailed("100% full") == "Couldn’t do it: 100% full",
                     "English team, notice and command line words read as before")
        suite.expect(text.awayFiles(4) == "4 files changed" && text.groupCount(3) == "Sessions: 3"
                     && text.groupWaiting(2) == "Waiting for you: 2" && text.remindEveryMinutes(5) == "Every 5 min"
                     && text.reminderTitle(2) == "2 sessions waiting" && text.menuBarAnnouncement("api") == "api needs you"
                     && text.queueTitle(3) == "3 waiting" && text.batchApprovalsCount(7) == "7 allowed"
                     && text.queueHeldBack(2) == "Left for you: 2" && text.moreLetThrough(4) == "4 more"
                     && text.recentLimitResets("at 17:00") == "Limit resets at 17:00",
                     "English counts read as before")
        suite.expect(SessionHandoff.CheckKind.allCases.map(text.handoffKind) == ["Tests", "Build", "Lint", "Typecheck", "Format"]
                     && [PermissionRisk.unassessed, .rule, .outside, .network, .system, .runsCode, .unfamiliar].map(text.risk)
                     == ["Not checked yet", "Your settings ask first", "Outside the project", "Uses the network",
                         "Changes the system", "Runs code it builds", "Unfamiliar tool"],
                     "English check and risk names read as before")
        suite.expect(text.autoMarkHelp(.claude) == "Claude Code runs with bypass permissions here. The island lets its permission requests through and still brings you its questions."
                     && text.autoMarkHelp(.codex) == "Codex runs with approvals off here. The island lets its permission requests through and still brings you its questions."
                     && text.alwaysProceedConfirmMessage("Codex") == "The island will allow every command and file change Codex asks for, in every session and mode, without showing it to you first. That includes deleting files and reaching the network. Questions still come to you, and each request it allows is listed on the session’s page.",
                     "English auto-mode words read as before")
        suite.expect(text.diffCell("3") == "Cell 3" && text.diffPlaces(4) == "4 places"
                     && text.diffMovesTo("b.swift") == "Moves to b.swift"
                     && text.diffShowAbove == "Show \(ClaudeFileDiffs.expandStep) more lines above"
                     && text.diffMoreLines(5) == "… 5 more lines" && text.diffHiddenLines(1) == "1 unchanged line"
                     && text.diffLineLabel(added: false, removed: true, number: nil, text: "z") == "Removed: z",
                     "English diff words outside the first check read as before")
        suite.expect(text.originHelp(.cowork) == "A Cowork session in Claude Desktop"
                     && text.originHelp(.desktop) == "A session in Claude Desktop’s Code tab"
                     && text.opensInTerminal("Aider") == "Aider opens in a terminal, with your first prompt."
                     && text.agentAutoState(.installed, present: true, shown: false) == "Turning off…"
                     && text.agentAutoState(.outdated, present: true, shown: true) == "Updating…"
                     && text.agentAutoState(.missing, present: true, shown: true) == "Connecting…"
                     && text.jetbrainsRestart("PyCharm") == "Restart PyCharm to load it"
                     && text.jetbrainsRestartRemoved("PyCharm") == "Restart PyCharm to unload it",
                     "English agent and JetBrains words read as before")
    }

    /// Russian and Ukrainian pick the form by the last digits, Slovak by the
    /// whole number, Polish by both, and the rest tell one from many.
    static func counted(_ suite: TestSuite) {
        func picks(_ language: AppLanguage, _ cases: [(Int, KeyPath<NotchClaudeSessionStrings, String>)]) {
            let text = FeatureStrings.notchClaudeSessions(language)
            for (count, form) in cases {
                suite.expect(text.handoffFiles(count) == String(format: text[keyPath: form], count),
                             "\(language.rawValue): \(count) files takes its form")
            }
        }
        let one = \NotchClaudeSessionStrings.handoffFilesOne
        let few = \NotchClaudeSessionStrings.handoffFilesFew
        let many = \NotchClaudeSessionStrings.handoffFilesMany
        for language in [AppLanguage.ru, .uk] {
            picks(language, [(1, one), (2, few), (4, few), (5, many), (11, many), (12, many),
                             (21, one), (22, few), (25, many), (111, many), (0, many)])
        }
        picks(.sk, [(1, one), (2, few), (4, few), (5, many), (21, many), (22, many), (0, many)])
        picks(.pl, [(1, one), (2, few), (4, few), (5, many), (12, many), (14, many),
                    (21, many), (22, few), (25, many), (112, many), (122, few), (0, many)])
        picks(.de, [(1, one), (2, many), (21, many), (0, many)])
        let russian = FeatureStrings.notchClaudeSessions(.ru)
        suite.expect(russian.handoffFilesOne != russian.handoffFilesFew && russian.handoffFilesFew != russian.handoffFilesMany,
                     "Russian has three forms of a counted file")
    }
}
