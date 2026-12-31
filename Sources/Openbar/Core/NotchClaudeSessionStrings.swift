// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchClaudeSessionStrings {
    let title: String
    let summary: String
    let settingsDescription: String
    let emptyTitle: String
    let emptyDetail: String
    let generating: String
    let runningTool: String
    let waitingPermission: String
    let waitingInput: String
    let finished: String
    let idle: String
    /// A session the plan's usage limit stopped, and when it goes on.
    let limited: String
    let resumesFormat: String
    /// The plan limits on the island, and their setting.
    let limitsSetting: String
    let limitsSettingHint: String
    // #215: task progress and the away card.
    var progressStyle = "Task progress"
    var progressStyleHint = "How a session’s task list shows on its row."
    var progressRing = "Ring"
    var progressDots = "Dots"
    var progressBar = "Bar"
    var awayCard = "While you were away"
    var awayCardHint = "Back from the lock screen or a break, one card shows what your sessions did."
    var awayMinutes = "Break after"
    // #382: what may open the island by itself, beside how it opens.
    var autoExpandOpeningHint = "When this is off, sessions only show a notice, the “While you were away” card included. The island opens when you click it."
    // #308: how full a session's context is.
    var contextUse = "Show context use"
    var contextUseHint = "A small ring on each session shows how full its conversation is, and turns amber and then red before the agent compacts it."
    var contextLabel = "Context"
    var contextFullFormat = "Context %d%% full"
    var contextSoonFormat = "%@ will compact this conversation soon"
    var compactedAtFormat = "Compacted %@"
    func contextFull(_ percent: Int) -> String { String(format: contextFullFormat, percent) }
    func contextSoon(_ agent: String) -> String { String(format: contextSoonFormat, agent) }
    func compactedAt(_ time: String) -> String { String(format: compactedAtFormat, time) }
    // #311: Claude Code agent teams under their lead.
    var teamTitle = "Team"
    var teamTasksTitle = "Tasks"
    var teamWorking = "Working"
    var teamIdle = "Idle"
    var teamWaiting = "Needs you"
    var teamFailed = "Failed"
    var teamShutDown = "Shut down"
    var teamTasksFormat = "Team · %1$d of %2$d tasks"
    var teamMembersOne = "Team · %d teammate"
    var teamMembersFew = "Team · %d teammates"
    var teamMembersMany = "Team · %d teammates"
    var teamAsksFormat = "Asks to use %@"
    func teamTasks(_ done: Int, _ total: Int) -> String { String(format: teamTasksFormat, done, total) }
    func teamMembers(_ count: Int) -> String { counted(count, teamMembersOne, teamMembersFew, teamMembersMany) }
    func teamAsks(_ tool: String) -> String { String(format: teamAsksFormat, tool) }
    var teamFailedDetail = "Stopped on an error"
    var teamShutDownDetail = "Left the team"
    var teamFree = "Waiting for a task"
    var teamBusy = "Busy"
    /// "researcher asks": the words around the teammate's name.
    var teamAskerAfter = " asks"
    var teamWantsToRunFormat = "%1$@ wants to run %2$@"
    func teamWantsToRun(_ name: String, _ what: String) -> String { String(format: teamWantsToRunFormat, name, what) }
    var teamAnswerInLead = "Answer it in the lead’s terminal."
    var teamReplyLeadOnly = "To reach a teammate inside the lead, reply to the lead."
    var teamReplyToFormat = "Reply to %@…"
    var teamOpenPaneFormat = "Open %@’s pane"
    func teamReplyTo(_ name: String) -> String { String(format: teamReplyToFormat, name) }
    func teamOpenPane(_ name: String) -> String { String(format: teamOpenPaneFormat, name) }
    var teamReplyFailed = "Couldn’t reach its pane"
    var teamUnowned = "Nobody yet"
    var teamSend = "Send"
    var hooksTeamEvents = "Also hears agent teams: TeammateIdle, TaskCreated and TaskCompleted. Openbar lets each one through."
    // #309: stop a turn and compact a conversation from the island.
    var stop = "Stop"
    var stopHold = "Hold to stop this turn"
    var stoppedByYou = "Stopped by you"
    var compact = "Compact"
    var compactInstructions = "What to keep in the summary (optional)"
    var stopFailed = "Couldn’t reach it. Do it in its terminal."
    var stopInTerminal = "Stop it in its terminal"
    // #440: what a session left running, with its ports.
    var running = "Running"
    var runningStop = "Stop"
    var runningStopHold = "Hold to stop it and what it started"
    var runningStopFailed = "Couldn’t stop it. Hold to try again."
    var runningOpenPortFormat = "Open %@ in the browser"
    /// The row's mark while more than one command runs, or one with no port.
    var runningCountFormat = "%d running"
    /// A session whose agent exited, kept while what it left still runs.
    var endedMark = "Ended"
    var endedReply = "Its agent has exited; what it left running is below."
    /// A server matched by the session's folder and start, not its agent (`nohup`): no Stop.
    var runningGuess = "Not under its agent: matched by the session’s folder and start time. Stop it where it runs."
    // #310: mute or hide a session or its folder, and quiet hours.
    var quietMenu = "Mute or hide"
    var quietMute = "Mute"
    var quietUnmute = "Unmute"
    var quietHide = "Hide"
    var quietUnhide = "Show again"
    var quietMuteFolder = "Mute this folder"
    var quietUnmuteFolder = "Unmute this folder"
    var quietHideFolder = "Hide this folder"
    var quietUnhideFolder = "Stop hiding this folder"
    var quietMuted = "Muted"
    var quietMutedByFolder = "Muted with its folder"
    var quietHidden = "Hidden"
    var quietShowHidden = "Show"
    var quietHideAgain = "Hide again"
    var quietHiddenCountFormat = "%d hidden"
    func quietHiddenCount(_ count: Int) -> String { String(format: quietHiddenCountFormat, count) }
    // #410: notices and questions from `openbar` and scripts.
    var noticeFromFormat = "Notice from %@"
    var questionFromFormat = "Question from %@"
    func noticeFrom(_ source: String) -> String { String(format: noticeFromFormat, source) }
    func questionFrom(_ source: String) -> String { String(format: questionFromFormat, source) }
    var noticeNow = "now"
    var noticeDismiss = "Dismiss"
    var noticeYes = "Yes"
    var noticeNo = "No"
    var noticeLeftFormat = "%@ left"
    func noticeLeft(_ time: String) -> String { String(format: noticeLeftFormat, time) }
    var cliTitle = "Command line tool"
    var cliCaption = "Scripts and agents can post notices and ask questions here with openbar notify, openbar ask and openbar mcp."
    var cliInstall = "Install"
    var cliUninstall = "Uninstall"
    var cliNotInstalled = "Not installed"
    var cliInstalledFormat = "Installed at %@"
    var cliOccupiedFormat = "Something else is already at %@"
    func cliInstalled(_ path: String) -> String { String(format: cliInstalledFormat, path) }
    func cliOccupied(_ path: String) -> String { String(format: cliOccupiedFormat, path) }
    var cliCancelled = "Cancelled"
    var cliFailedFormat = "Couldn’t do it: %@"
    func cliFailed(_ reason: String) -> String { String(format: cliFailedFormat, reason) }
    var cliMissing = "This copy of Openbar has no command line tool."
    var cliDocs = "How it works"
    var quietFolders = "Muted and hidden folders"
    var quietFoldersCaption = "A folder covers its subfolders and git worktrees. Muted sessions stay in the list without sounds, island or reminders. Hidden ones leave the list, and their permission asks go to the terminal."
    var quietFoldersEmpty = "No folders yet. Use Mute this folder in a session’s menu, or add one below."
    var quietAddFolder = "Add Folder…"
    var quietRemove = "Remove folder"
    var quietHours = "Quiet hours"
    var quietHoursCaption = "No sounds, and the island does not open by itself. Sessions still update in the list, and reminders wait."
    var quietFrom = "From"
    var quietTo = "To"
    var quietDays = "Days"
    var quietAsksThrough = "Let permission asks through"
    var quietAsksThroughCaption = "An agent blocked on you still opens the island. Finished turns and questions stay quiet."
    var quietFocus = "Also when Focus is on"
    var quietFocusCaption = "Uses the same detection as reminders. Without Accessibility, only the schedule counts."
    // #235: a tmux or zellij with no terminal attached.
    var detachedAttach = "Attach"
    var detachedMark = "detached"
    var detachedHelpFormat = "No terminal shows this %@ session. Attach opens it in a new window."
    var attachFailed = "Couldn’t open a terminal"
    func detachedHelp(_ multiplexer: String) -> String { String(format: detachedHelpFormat, multiplexer) }
    var inMultiplexerFormat = "In a %@ pane"
    func inMultiplexer(_ multiplexer: String) -> String {
        let text = String(format: inMultiplexerFormat, multiplexer)
        // "In an Orca pane": English's article before a vowel (#570).
        guard text.hasPrefix("In a "), let first = multiplexer.first, "AEIOU".contains(first) else { return text }
        return "In an " + text.dropFirst(5)
    }
    var awayWaiting = "waiting for you"
    var awayError = "stopped on an error"
    var awayLimited = "hit a limit"
    var awayFinished = "finished"
    var awayWorking = "still working"
    var awayClose = "Close"
    var minutesFormat = "%d min"
    var hoursMinutesFormat = "%1$dh %2$dm"
    var awayFilesFormat = "%d files changed"
    func awayFor(minutes: Int) -> String {
        minutes >= 60 ? String(format: hoursMinutesFormat, minutes / 60, minutes % 60) : self.minutes(minutes)
    }
    func minutes(_ n: Int) -> String { String(format: minutesFormat, n) }
    func awayFiles(_ n: Int) -> String { String(format: awayFilesFormat, n) }
    // #404: what a turn left behind.
    var handoff = "Handoff"
    var handoffWholeSession = "Whole session"
    var handoffNothingChecked = "Nothing checked"
    var handoffTurnChanges = "Changes in this turn"
    var handoffBack = "Back"
    var handoffOpenTask = "A task not done yet"
    var handoffPassed = "passed"
    var handoffFailed = "failed"
    var handoffUnknown = "ran, result unknown"
    var handoffRunning = "running"
    // One sentence for a finished turn (#658).
    var asksYou = "Has a question"
    var shortSummary = "Short summary"
    var shortSummaryCaption = "One sentence for each finished turn: what was done, and what the session needs from you."
    var shortSummaryFound = "When there is one"
    var shortSummaryAsk = "Ask the agent"
    var shortSummaryAskCaption = "Each prompt also asks the agent to end its reply with one line for Openbar. That uses some tokens, and the line shows in the terminal too."
    var shortSummaryPreviewsFormat = "Turn on “%@” first."
    /// Previews off, there is nothing to read: which switch turns them on.
    var shortSummaryPreviews: String { String(format: shortSummaryPreviewsFormat, contentPreview) }

    var handoffFilesOne = "%d file"
    var handoffFilesFew = "%d files"
    var handoffFilesMany = "%d files"
    var handoffOpenFormat = "%d open"
    var checkTests = "Tests"
    var checkBuild = "Build"
    var checkLint = "Lint"
    var checkTypecheck = "Typecheck"
    var checkFormat = "Format"
    var handoffCheckFailedFormat = "%@ failed"
    func handoffFiles(_ n: Int) -> String { counted(n, handoffFilesOne, handoffFilesFew, handoffFilesMany) }
    func handoffOpen(_ n: Int) -> String { String(format: handoffOpenFormat, n) }
    func handoffKind(_ kind: SessionHandoff.CheckKind) -> String {
        switch kind {
        case .test: return checkTests
        case .build: return checkBuild
        case .lint: return checkLint
        case .typecheck: return checkTypecheck
        case .format: return checkFormat
        }
    }
    func handoffCheckFailed(_ kind: SessionHandoff.CheckKind) -> String {
        String(format: handoffCheckFailedFormat, handoffKind(kind))
    }
    func handoffOutcome(_ outcome: SessionHandoff.Outcome) -> String {
        switch outcome {
        case .passed: return handoffPassed
        case .failed: return handoffFailed
        case .unknown: return handoffUnknown
        case .running: return handoffRunning
        }
    }
    // #233: the list in groups.
    var groupSessions = "Group sessions"
    var groupNone = "One list"
    var groupByProject = "By project"
    var groupByAgent = "By agent"
    var groupingSetting = "Group the list"
    var groupingSettingHint = "Sessions of one project, or of one agent, sit together under a header you can fold."
    var groupFolded = "Folded"
    var groupOpen = "Open"
    var groupOpenHint = "Shows its sessions."
    var groupFoldHint = "Hides its sessions."
    var groupCountFormat = "Sessions: %d"
    var groupWaitingFormat = "Waiting for you: %d"
    func groupCount(_ n: Int) -> String { String(format: groupCountFormat, n) }
    func groupWaiting(_ n: Int) -> String { String(format: groupWaitingFormat, n) }
    // #231: reminders of a session nobody reacted to.
    var remindersSetting = "Remind me"
    var remindersSettingHint = "When a session waits and nobody reacts, the island opens on it again and plays its sound. Not while its own terminal tab is in front or the screen is locked."
    var remindPermission = "Unanswered permission"
    var remindQuestion = "Unanswered question"
    var remindFinished = "Finished turn nobody looked at"
    var remindAfter = "Remind after"
    var remindEvery = "Remind again"
    var remindOnce = "Once"
    var remindEveryFormat = "Every %d min"
    func remindEveryMinutes(_ n: Int) -> String { String(format: remindEveryFormat, n) }
    var remindDuringFocus = "Also during Focus"
    var remindDuringFocusHint = "Reminds while Focus or Do Not Disturb is on. Otherwise the reminder waits until it ends."
    var reminderStill = "Still waiting"
    var reminderTitleFormat = "%d sessions waiting"
    func reminderTitle(_ n: Int) -> String { String(format: reminderTitleFormat, n) }
    // #331: sessions in the menu bar.
    var placementSetting = "Show sessions in"
    var placementSettingHint = "Sessions show in the island, in a panel under their own menu bar icon, or in both. The menu bar works even with the island turned off."
    var placementIsland = "Island"
    var placementMenuBar = "Menu bar"
    var placementBoth = "Both"
    var menuBarOpens = "Open the panel when a session needs you"
    var menuBarOpensHint = "Only when you’re on the desktop or in Openbar, as the island does. Otherwise the icon pulses and the ask waits."
    var menuBarItemName = "Openbar Sessions"
    var menuBarWaitingNone = "Nothing is waiting for you"
    var menuBarWaitingOne = "%d session is waiting for you"
    var menuBarWaitingFew = "%d sessions are waiting for you"
    var menuBarWaitingMany = "%d sessions are waiting for you"
    func menuBarWaiting(_ n: Int) -> String {
        n == 0 ? menuBarWaitingNone : counted(n, menuBarWaitingOne, menuBarWaitingFew, menuBarWaitingMany)
    }
    var menuBarOpenSessions = "Open Sessions"
    var menuBarOpenAsk = "Open"
    var menuBarSettings = "Sessions Settings…"
    var menuBarAsksAction = "Show waiting asks"
    var menuBarAnnouncementFormat = "%@ needs you"
    func menuBarAnnouncement(_ name: String) -> String { String(format: menuBarAnnouncementFormat, name) }
    // #269: every waiting ask in one queue.
    var queueTitleFormat = "%d waiting"
    func queueTitle(_ n: Int) -> String { String(format: queueTitleFormat, n) }
    var allowAll = "Allow all"
    var allowAllHelp = "Allows the asks that look safe. The others stay here for you."
    // #281: what Allow all let through, in Settings › Approvals.
    var batchApprovals = "Recent batch approvals"
    var batchApprovalsHint = "Every ask Allow all let through in the queue, newest first, with its whole command or file paths. Asks you allowed one by one aren’t listed. The last 500 stay on this Mac."
    var batchApprovalsEmpty = "Nothing has gone through Allow all yet."
    var batchApprovalsClear = "Clear"
    var batchApprovalsCountFormat = "%d allowed"
    var queueHeldBackFormat = "Left for you: %d"
    func batchApprovalsCount(_ n: Int) -> String { String(format: batchApprovalsCountFormat, n) }
    func queueHeldBack(_ n: Int) -> String { String(format: queueHeldBackFormat, n) }
    var queueReview = "Review"
    var queueOpenHelp = "Open this ask on its session’s page"
    var riskUnassessed = "Not checked yet"
    var riskRule = "Your settings ask first"
    var riskDeletes = "Deletes files"
    var riskOutside = "Outside the project"
    var riskNetwork = "Uses the network"
    var riskSystem = "Changes the system"
    var riskRunsCode = "Runs code it builds"
    var riskUnfamiliar = "Unfamiliar tool"
    func risk(_ risk: PermissionRisk) -> String? {
        switch risk {
        case .safe: return nil
        case .unassessed: return riskUnassessed
        case .rule: return riskRule
        case .deletes: return riskDeletes
        case .outside: return riskOutside
        case .network: return riskNetwork
        case .system: return riskSystem
        case .runsCode: return riskRunsCode
        case .unfamiliar: return riskUnfamiliar
        }
    }
    // #234: sessions in their agent's no-ask mode, and Always proceed.
    var autoMark = "auto"
    var autoMarkHelpCodex = "Codex runs with approvals off here. The island lets its permission requests through and still brings you its questions."
    var autoMarkHelpClaude = "Claude Code runs with bypass permissions here. The island lets its permission requests through and still brings you its questions."
    func autoMarkHelp(_ provider: ClaudeSessionProvider) -> String { named(autoMarkHelpClaude, autoMarkHelpCodex, provider) }
    var letThroughTitle = "Let through"
    var letThroughAlways = "Always proceed"
    var moreLetThroughFormat = "%d more"
    func moreLetThrough(_ n: Int) -> String { String(format: moreLetThroughFormat, n) }
    // #513: approval rules for every agent.
    var rulesTitle = "Rules"
    var rulesCaption = "Allow, ask or deny what any agent asks for, before a card shows. Deny wins over Allow, and a chained or redirected command never matches Allow. Rules stay in Openbar and change no agent’s settings."
    var rulesEmpty = "No rules yet."
    var ruleNew = "New rule"
    var ruleAdd = "Add rule"
    var ruleRemove = "Remove rule"
    var ruleFolder = "Folder"
    var ruleAgents = "Agents"
    var ruleAllProjects = "All projects"
    var ruleAllAgents = "All agents"
    var ruleOutside = "Outside the project only"
    var ruleRefused = "Plain words only: no ; | & > < $, quotes or brackets."
    var ruleActionLabel = "Action"
    var ruleWhat = "Matches"
    var makeRule = "Make a rule…"
    var byRuleTitle = "By rule"
    var ruleAllow = "Allow"
    var ruleAsk = "Ask"
    var ruleDeny = "Deny"
    var ruleCommand = "Command"
    var ruleEdit = "File edit"
    var ruleTool = "Tool"
    var rulePatternCommand = "First words, like npm test"
    var rulePatternEdit = "File or folder, like src or *.env"
    var rulePatternTool = "Tool name, like WebFetch"
    var allowedByRuleFormat = "Allowed by rule: %@"
    var deniedByRuleFormat = "Denied by rule: %@"
    // #511: continue after the limit resets.
    var continueAtFormat = "Continue at %@"
    var continueTitle = "Continue after the limit"
    var continueSwitch = "Continue by itself"
    var continueInFormat = "Continues in %@"
    var continueSending = "Continuing…"
    var continuedFormat = "Continued at %@."
    var continuedLateFormat = "Continued late, at %@: the computer was asleep at the reset."
    var continueGaveUp = "It hit the limit again right away, so Openbar stopped trying."
    var continueFailed = "Openbar couldn’t type into the session."
    var continueAfterLimitSetting = "Continue after the limit resets"
    var continueAfterLimitCaption = "When a session stops at its plan limit, Openbar types a reply into it a minute after the limit resets."
    var continueAfterLimitOff = "Off"
    var continueAfterLimitAsk = "Ask on each session"
    var continueAfterLimitAlways = "Always"
    var continueAfterLimitText = "Reply"
    var continueAfterLimitTextCaption = "What Openbar types into the session."
    // #512: start a session later, and queue a prompt for when a turn ends.
    var laterStartNow = "Start now"
    var laterStartAt = "Start at…"
    var laterToday = "Today"
    var laterTomorrow = "Tomorrow"
    var laterLimitReset = "When my limit resets"
    var laterHour = "Hour"
    var laterMinute = "Minute"
    var laterScheduleFormat = "Start at %@"
    var laterCancel = "Cancel"
    var laterPast = "That time has already passed."
    var laterFull = "Openbar can’t hold more scheduled sessions."
    var scheduledTitle = "Scheduled"
    var scheduledInFormat = "in %@"
    var scheduledAtResetFormat = "At the limit reset, %@"
    var scheduledMissedFormat = "Missed at %@"
    var scheduledMissedHelp = "Openbar was closed or the computer was asleep at that time."
    var scheduledFailedFormat = "Didn’t start: %@"
    var scheduledStarting = "Starting…"
    var scheduledNoPrompt = "No first prompt"
    var scheduledEdit = "Edit"
    var scheduledSkip = "Skip"
    var scheduledSave = "Save"
    var scheduledCountFormat = "%@ scheduled"
    // #639: files copied into a new worktree, and its setup command.
    var worktreeCopyFiles = "Copied files"
    var worktreeCopyFilesHelp = "Each new worktree of this repository gets a copy of these ignored files."
    var worktreeCopyFilesNone = "Ignored files like .env stay out of the worktree unless you add them."
    var worktreeCopyFilesNoMatch = "No ignored files match these patterns."
    var worktreeCopyShared = "From .worktreeinclude in the repository"
    var worktreeCopyAdd = "Add a file or pattern"
    var worktreeCopyRemoveFormat = "Stop copying %@"
    var worktreeCopyRefused = "Use a path or pattern inside the repository."
    var worktreeSetupCommand = "Setup command"
    var worktreeSetupCommandHelp = "Runs in each new worktree before the agent starts."
    var worktreeSetupFromFormat = "Suggested by %@"
    var worktreeSetupClaudeHook = "A WorktreeCreate hook makes Claude Code’s worktrees here, so these settings don’t apply."
    var worktreeSettingUpTitle = "Setting up"
    var worktreeSettingUpFormat = "Setting up: %@"
    var worktreeSetupFailedCodeFormat = "Setup failed with code %@"
    var worktreeSetupFailed = "Setup stopped early"
    var worktreeSetupNotRun = "The setup command couldn’t start"
    var worktreeSetupInterrupted = "Openbar quit during setup"
    var worktreeSetupCopyFailed = "Some files couldn’t be copied"
    var worktreeSetupStartAnyway = "Start anyway"
    var worktreeSetupTryAgain = "Try again"
    var worktreeSetupCopiedFormat = "Copied: %@"
    var worktreeSetupMissedFormat = "Not copied: %@"
    var worktreeSetupOutput = "Setup output"
    var sendWhenDone = "Send when done"
    var queuedTitle = "Goes in when it’s done"
    var queuedSending = "Sending…"
    var queuedRemove = "Remove"
    var unsentTitle = "Unsent prompts"
    var unsentEnded = "Its session ended before it went in."
    var unsentFailed = "Openbar couldn’t send it."
    var unsentCopy = "Copy"
    var unsentCopied = "Copied"
    func continueAt(_ time: String) -> String { String(format: continueAtFormat, time) }
    func continueIn(_ left: String) -> String { String(format: continueInFormat, left) }
    func continued(_ time: String) -> String { String(format: continuedFormat, time) }
    func continuedLate(_ time: String) -> String { String(format: continuedLateFormat, time) }
    func laterSchedule(_ time: String) -> String { String(format: laterScheduleFormat, time) }
    func scheduledIn(_ left: String) -> String { String(format: scheduledInFormat, left) }
    func scheduledAtReset(_ left: String) -> String { String(format: scheduledAtResetFormat, left) }
    func scheduledMissed(_ time: String) -> String { String(format: scheduledMissedFormat, time) }
    func scheduledFailed(_ why: String) -> String { String(format: scheduledFailedFormat, why) }
    func worktreeCopyRemove(_ text: String) -> String { String(format: worktreeCopyRemoveFormat, text) }
    func worktreeSetupFrom(_ text: String) -> String { String(format: worktreeSetupFromFormat, text) }
    func worktreeSettingUp(_ text: String) -> String { String(format: worktreeSettingUpFormat, text) }
    func worktreeSetupFailedCode(_ text: String) -> String { String(format: worktreeSetupFailedCodeFormat, text) }
    func worktreeSetupCopied(_ text: String) -> String { String(format: worktreeSetupCopiedFormat, text) }
    func worktreeSetupMissed(_ text: String) -> String { String(format: worktreeSetupMissedFormat, text) }
    func scheduledCount(_ count: Int) -> String { String(format: scheduledCountFormat, "\(count)") }
    func continueAfterLimitMode(_ mode: SessionLimitResume.Mode) -> String {
        switch mode {
        case .off: continueAfterLimitOff
        case .ask: continueAfterLimitAsk
        case .always: continueAfterLimitAlways
        }
    }
    func ruleAction(_ action: ApprovalRules.Action) -> String {
        switch action {
        case .allow: ruleAllow
        case .ask: ruleAsk
        case .deny: ruleDeny
        }
    }
    func ruleTarget(_ target: ApprovalRules.Target) -> String {
        switch target {
        case .command: ruleCommand
        case .edit: ruleEdit
        case .tool: ruleTool
        }
    }
    func rulePattern(_ target: ApprovalRules.Target) -> String {
        switch target {
        case .command: rulePatternCommand
        case .edit: rulePatternEdit
        case .tool: rulePatternTool
        }
    }
    func allowedByRule(_ rule: String) -> String { String(format: allowedByRuleFormat, rule) }
    func deniedByRule(_ rule: String) -> String { String(format: deniedByRuleFormat, rule) }
    var autoModeSetting = "Let auto-mode sessions run without the island"
    var autoModeSettingHint = "A session started in its agent’s no-ask mode never waits on the island: Claude Code with bypass permissions, Codex with approvals off (yolo), Grok CLI in always-approve. Its requests go ahead at once and are listed on its page. Questions still come to you."
    var alwaysProceedSetting = "Always proceed"
    var alwaysProceedSettingHint = "The island allows every permission request of the agents you pick, in any mode, without asking. Questions still come to you."
    var alwaysProceedConfirmTitleFormat = "Always proceed for %@?"
    var alwaysProceedConfirmMessageFormat = "The island will allow every command and file change %@ asks for, in every session and mode, without showing it to you first. That includes deleting files and reaching the network. Questions still come to you, and each request it allows is listed on the session’s page."
    func alwaysProceedConfirmTitle(_ agent: String) -> String { String(format: alwaysProceedConfirmTitleFormat, agent) }
    func alwaysProceedConfirmMessage(_ agent: String) -> String { String(format: alwaysProceedConfirmMessageFormat, agent) }
    var alwaysProceedConfirm = "Always proceed"
    var cancel = "Cancel"
    var alwaysProceedOnWarning = "On: requests of this agent are allowed without asking."
    var waitingMinutesFormat = "waiting %d min"
    var waitingHoursMinutesFormat = "waiting %1$dh %2$dm"
    func waitingFor(minutes: Int) -> String {
        minutes >= 60 ? String(format: waitingHoursMinutesFormat, minutes / 60, minutes % 60)
            : String(format: waitingMinutesFormat, minutes)
    }
    let allow: String
    let alwaysAllow: String
    /// Always while it allows every request of a Codex turn.
    let alwaysOn: String
    let alwaysOnHelp: String
    let alwaysOffHelp: String
    let cancelAlways: String
    let cancelAlwaysHelp: String
    let deny: String
    /// A plan Claude asks to have approved, and its two answers.
    let plan: String
    let approvePlan: String
    let keepPlanning: String
    /// The modes a plan is approved into, as Claude Code's plan dialog
    /// offers them, each with what it does.
    let planAuto: String
    let planAutoHelp: String
    let planAcceptEdits: String
    let planAcceptEditsHelp: String
    let planBypass: String
    let planBypassHelp: String
    let planManual: String
    let planManualHelp: String
    let answerInTerminal: String
    let question: String
    let questionCodex: String
    let pickAny: String
    let ownAnswer: String
    let sendAnswer: String
    let skip: String
    let questionHint: String
    let questionHintCodex: String
    let open: String
    let enlarge: String
    let leftRunningFormat: String
    let showDetails: String
    let hideDetails: String
    let rename: String
    let renamePlaceholder: String
    let conversation: String
    let noMessages: String
    let answer: String
    let showAllFormat: String
    let showLess: String
    let shrink: String
    let smallerText: String
    let largerText: String
    let sendShortcut: String
    let pasteImages: String
    let removeImage: String
    let imageFormat: String
    let imageUnavailable: String
    let send: String
    let replyPlaceholder: String
    let replyPlaceholderCodex: String
    let replyUnavailable: String
    /// Replies can't reach the app showing this session, named.
    let replyUnavailableFormat: String
    let replyKittyRemote: String
    let openInFormat: String
    let replyWhileWaiting: String
    let replyWhileDialog: String
    let tasksFormat: String
    let subagents: String
    let moreSubagentsFormat: String
    let recentTools: String
    let lastReply: String
    let previewsOff: String
    let previewsOffCodex: String
    let permissionNotice: String
    let inputNotice: String
    let finishedNotice: String
    let finishedAfterFormat: String
    let liveActivity: String
    let autoExpand: String
    let autoExpandHint: String
    let waitingSound: String
    let waitingSoundHint: String
    let waitingSoundChoice: String
    let playSound: String
    let contentPreview: String
    let contentPreviewHint: String
    let hooksTitle: String
    let hooksHint: String
    let hooksInstalled: String
    let hooksMissing: String
    let installHooks: String
    let removeHooks: String
    let hooksFailedFormat: String
    let shortcutsHint: String
    /// The same, on a card that offers Always.
    let shortcutsHintAlways: String
    /// The same, on a plan's card, with the mode ⌘Y picks.
    let shortcutsHintPlanFormat: String
    /// A request whose text didn't fit or holds invisible characters (#224):
    /// why Allow waits, the button that opens the whole text, and the hints.
    let commandCut: String
    let commandControls: String
    let commandIncomplete: String
    let commandTooLarge: String
    let commandOpen: String
    let showCommand: String
    let hideCommand: String
    let openingCommand: String
    let commandOpenFailed: String
    let shortcutsHintInspect: String
    let shortcutsHintDenyOnly: String
    let sendFailed: String
    let sendWhileWaiting: String
    /// A reply's words went in, its return didn't (#497).
    let sendTypedAsked: String
    let sendTypedNotSent: String
    let bridgeTitle: String
    let bridgeHint: String
    let codexHint: String
    let codexConnected: String
    let codexNotRunning: String
    let codexNotFound: String
    let installBridge: String
    let updateBridge: String
    let settingsUnreadable: String
    let settingsBusy: String
    let settingsNoBackup: String
    let bridgeMissing: String
    let editorMissingFormat: String
    let bridgePackageFailed: String
    let bridgeRefusedFormat: String
    let bridgeNoEditors: String
    let openFailed: String
    /// A whole session running with no terminal, and what can be done with it.
    let backgroundMark: String
    let backgroundHelp: String
    let backgroundStopped: String
    let backgroundFailed: String
    let backgroundNeedsReply: String
    let logs: String
    let logsTitle: String
    let logsEmpty: String
    let logsGone: String
    let stopSession: String
    let stopConfirm: String
    let removeSession: String
    let removeConfirm: String
    let keepSession: String
    let replyEnded: String
    let commandFailed: String
    /// The page that starts a session.
    let newSession: String
    let chooseFolder: String
    let browseFolder: String
    let noRecentFolders: String
    let firstPrompt: String
    let firstPromptRequired: String
    let runInBackground: String
    let runInTerminal: String
    let backgroundOffHelp: String
    let startSession: String
    let folderNotTrusted: String
    /// Where a new session starts while an agent (`%@`) uses the folder (#686).
    let folderInUse: String
    let folderInUseHelp: String
    let ownCopy: String
    let folderShared: String
    let shareFolder: String
    let separateFolder: String
    /// A session's own git worktree.
    let worktreeFailed: String
    let worktreeMark: String
    let openWorktree: String
    let copyBranch: String
    let branchCopied: String
    let removeWorktree: String
    let removeWorktreeConfirm: String
    let worktreeUnsaved: String
    let removeAnyway: String
    let agentPicker: String
    let modelPicker: String
    let defaultModel: String
    let effortPicker: String
    let defaultEffort: String
    let backgroundNeedsPrompt: String
    let codexNotStarted: String
    let codexFailed: String
    let background: String
    let buddies: String
    let buddiesHint: String
    let wardrobe: String
    let dressUp: String
    let dressUpFormat: String
    let surpriseMe: String
    let ownOutfit: String
    let goToSession: String
    let shellTitle: String
    let hatTitle: String
    let eyewearTitle: String
    let extrasTitle: String
    let nothing: String
    let shells: [ClawdShell: String]
    let hats: [ClawdHat: String]
    let eyewears: [ClawdEyewear: String]
    let extras: [ClawdExtra: String]

    // The words below have English defaults. A language table sets its own
    // in the `with` block after its constructor.
    /// The table's language, which picks the counted forms.
    var language: AppLanguage = .enUS

    // A file change's diff on the permission card.
    var diffNewFile = "New file"
    var diffDeletedFile = "Deletes the file"
    var diffReplacesFile = "Replaces the whole file"
    var diffNewCell = "New cell"
    var diffDeletedCell = "Deletes the cell"
    var diffEveryMatch = "Every match"
    var diffCellFormat = "Cell %@"
    var diffPlacesFormat = "%d places"
    var diffMovesToFormat = "Moves to %@"
    var diffMoreLinesOne = "… %d more line"
    var diffMoreLinesFew = "… %d more lines"
    var diffMoreLinesMany = "… %d more lines"
    var diffHiddenLinesOne = "%d unchanged line"
    var diffHiddenLinesFew = "%d unchanged lines"
    var diffHiddenLinesMany = "%d unchanged lines"
    var diffShowLine = "Show the line"
    var diffShowAllOne = "Show all %d lines"
    var diffShowAllFew = "Show all %d lines"
    var diffShowAllMany = "Show all %d lines"
    var diffShowBelowFormat = "Show %d more lines below"
    var diffShowAboveFormat = "Show %d more lines above"
    var diffCountsFormat = "%1$d added, %2$d removed"
    var diffAdded = "Added"
    var diffRemoved = "Removed"
    var diffUnchanged = "Unchanged"
    var diffLineFormat = "%1$@, line %2$d"
    var answerInAgentFormat = "Answer this one in %@."
    var onlyAgentAnswersFormat = "Only %@ can answer this."
    var originHelpCowork = "A Cowork session in Claude Desktop"
    var originHelpDesktop = "A session in Claude Desktop’s Code tab"
    var claudeDesktopCodeTab = "Code tab sessions"
    var claudeDesktopCodeTabHint = "Sessions from Claude Desktop’s Code tab, with a Desktop label. They come in through Claude Code’s hooks, so permissions can be answered in the island."
    var claudeDesktopCowork = "Read Cowork sessions"
    var claudeDesktopCoworkHint = "Reads the session files Claude Desktop keeps for Cowork, without changing them, to list sessions active in the last few minutes. Cowork asks and takes replies in Claude Desktop only."
    var replyInAgentFormat = "Reply in %@"
    var agentHooksOutdated = "Needs an update"
    var tryAgain = "Try Again"
    /// An agent's state now that its hooks follow its switch by themselves.
    var agentOff = "Off"
    var agentTurningOff = "Turning off…"
    var agentConnected = "Connected"
    var agentConnectedNotFound = "Connected, not found on this Mac"
    var agentUpdating = "Updating…"
    var agentConnecting = "Connecting…"
    var opensInTerminalFormat = "%@ opens in a terminal, with your first prompt."
    var agentHooksUnreadable = "Its settings couldn’t be read"
    var agentsTitle = "More agents"
    var agentsHint = "Each agent installed on this Mac is connected by itself: the island adds its hooks or plugin next to your own, after a backup. Turning an agent off takes out only what the island added."
    var agentHintGemini = "Hooks in ~/.gemini/settings.json, next to your own. Sessions show what runs and when Gemini CLI waits on you. Allow, Always and Deny press its prompt’s keys where its terminal takes them (Gemini CLI 0.66 or later); elsewhere you answer in Gemini CLI. Replies are typed into its terminal."
    var agentHintCopilot = "A hooks file of the island’s own in ~/.copilot/hooks. Sessions show what runs and when Copilot CLI waits on you. Allow, Always and Deny press its prompt’s keys where its terminal takes them (Copilot CLI 1.0.105 or later); elsewhere you answer in Copilot CLI. Replies are typed into its terminal."
    var agentHintOpenCode = "A plugin of the island’s own in ~/.config/opencode/plugins. It shows what each session does, and lets you allow or deny OpenCode’s permission requests and send replies from the island."
    var agentHintCursor = "Hooks in ~/.cursor/hooks.json, next to your own, for Cursor’s agent and cursor-agent. Approvals stay in Cursor; Open takes you there."
    var agentHintPi = "An extension of the island’s own in ~/.pi/agent/extensions. It shows what each session does and sends replies from the island; Pi asks no permissions, and a dialog another extension opens is answered in Pi."
    var agentHintVibe = "Hooks in ~/.vibe/hooks.toml, after your own. Sessions show what runs and when Mistral Vibe waits on you. Ones started with New session answer its approvals and questions here, through the Vibe app server; ones you start yourself are answered in the terminal, and replies are typed there."
    var agentHintDevin = "Hooks in ~/.config/devin/config.json, next to your own. Sessions show what runs and when Devin CLI waits on you; you answer its permission prompts in the terminal, and replies are typed there."
    var agentHintGrok = "Hooks in a file of the island’s own in ~/.grok/hooks. Sessions show what runs and when Grok CLI waits on you. Allow and Deny press Return or Ctrl-C at its prompt in Terminal, iTerm2, tmux, zellij, WezTerm or kitty; elsewhere you answer in Grok CLI. Its questions are answered there, and replies are typed into its terminal."
    var agentHintZCode = "Hooks in ~/.zcode/cli/config.json, next to your own, for zcode and the ZCode app. Sessions show what runs and when ZCode waits on you. Allow, Deny and its questions are answered here or in ZCode, whichever comes first; replies are typed into the terminal of a zcode session."
    var agentHintQwen = "Hooks in ~/.qwen/settings.json, next to your own, for qwen. Sessions show what runs and when Qwen Code waits on you. Allow and Deny are answered on the island, which holds Qwen Code’s request until you answer: press Open to answer in Qwen Code instead. Its questions and plans are answered on the island too, by keys typed into its terminal; replies are typed there as well."
    var agentInEditorFormat = "%@ in %@"
    var agentHintCline = "Nothing is added to Cline: the island reads the sessions Cline keeps in ~/.cline, from VS Code (and the editors built on it) and from cline. In the CLI, Approve, Deny and its questions are answered on the island by keys typed into its terminal, or through Cline’s hub; replies go the same way. The extension asks in its own panel, where Open takes you."
    var agentHintKimi = "Hooks in ~/.kimi-code/config.toml, next to your own, for kimi, kimi web and the Kimi Code app. Sessions show what runs and when Kimi Code waits on you. Allow, Always, Deny, its questions and its plans are answered on the island: by keys typed into its terminal in Terminal, iTerm2, tmux, zellij, WezTerm or kitty, and through Kimi’s own server in kimi web and the app. Replies go the same way. Kimi Code for VS Code asks in its own panel, where Open takes you."
    var agentHintGoose = "Nothing is added to Goose: the island reads the sessions Goose keeps in ~/.local/share/goose, from goose session, goose run, its desktop app and goose acp in your editor. In the CLI, Allow, Always and Deny are answered on the island by keys typed into its terminal, and replies go the same way. The desktop app and editors ask in their own windows, where Open takes you."
    var agentHintOpenClaw = "A plugin of the island’s own in ~/.openclaw/extensions, turned on in openclaw.json next to your own settings. Sessions from openclaw tui, the Control UI and your chat apps show what runs and when OpenClaw waits on you. Allow, Always and Deny are answered on the island for the commands OpenClaw asks about once you turn its exec approvals on, and replies go straight into the session."
    var agentHintAider = "Nothing is added to Aider: the island finds aider by its process and reads its chat history and its terminal. Its yes/no questions are answered on the island by keys typed into its terminal in Terminal, iTerm2, tmux, WezTerm or kitty, where the island can read the question off the screen; elsewhere you answer in Aider. Replies are typed there too."
    var agentHintAmp = "A plugin of the island’s own in ~/.config/amp/plugins, for amp and the runners that serve your Amp threads. Threads show what runs and when Amp waits on you. Amp asks nothing by default; what your own rules or plugins ask is answered in Amp, where Open takes you. Replies go straight into the thread."
    var agentHintDeepSeek = "A plugin of the island’s own in ~/.dsh, loaded by one row in ~/.dsh/cordis.patch.yml next to your own, for dsh web, the DeepSeek Harness app, dsh headless and dsh acp. Sessions show what runs and when DeepSeek Harness waits on you. Allow, Deny and its questions are answered on the island or in its own window, whichever comes first, and replies go straight into the session. A change to the plugin reaches a dsh already running once it restarts."
    var agentHintCodeBuddy = "Hooks in ~/.codebuddy/settings.json, next to your own, for codebuddy and the CodeBuddy IDE. Sessions show what runs and when CodeBuddy waits on you. Allow and Deny are answered on the island, which holds CodeBuddy Code’s request until you answer: press Open to answer in CodeBuddy instead. Its questions and plans are answered on the island too, by keys in iTerm2, tmux, zellij, WezTerm, kitty or Alacritty; replies are typed into its terminal. The IDE asks in its own window."
    var agentHintCommandCode = "A mod of the island’s own in ~/.commandcode/mods, for cmd, cmd -p and cmd acp. Sessions show what runs and when Command Code waits on you. Allow, Deny and its questions are answered on the island, which holds Command Code’s request until you answer: press Open to answer in Command Code instead. A plan and Command Code’s safety checks are answered in Command Code. Replies go straight into the session. A session already running picks up the mod once it restarts."
    var agentHintMiniMax = "Hooks in ~/.minimax/hooks.json, next to your own, for mcode. Sessions show what runs and when MiniMax waits on you. Allow and Deny are answered on the island for a few seconds, which is as long as MiniMax waits on a hook; after that MiniMax asks in its terminal, where the island still answers by keys in iTerm2, tmux, zellij, WezTerm, kitty or Alacritty. Its questions and plans are answered the same way. Replies are typed into its terminal."
    var agentHintMiMo = "A plugin of the island’s own in ~/.config/mimocode/plugins, for mimo and the Xiaomi MiMo app, whose engine is MiMo Code. Sessions show what runs and when MiMo waits on you. Allow, Deny and its questions are answered on the island or in MiMo, whichever comes first, and replies go straight into the session. MiMo loads plugins when it starts: restart a mimo or Xiaomi MiMo already running once after Install."
    var agentHintOhMyPi = "An extension of the island’s own in ~/.omp/agent/extensions, for omp. Sessions show what runs and when Oh My Pi waits on you. Allow, Deny, plans and its questions are answered on the island or in Oh My Pi, whichever comes first; a form the island can’t show, a safety check or a restricted folder is answered in Oh My Pi. Replies go straight into the session. A session already running picks up the extension once it restarts."
    var agentHintQoder = "Hooks in ~/.qoder/settings.json, next to your own, for qodercli and the Qoder IDE. Sessions show what runs and when Qoder waits on you. Allow, Deny, Always, its questions and its plans are answered on the island or in Qoder, whichever comes first, and replies are typed into its terminal. The IDE asks in its own window. Add ~/.qoder-cn or ~/.qoderwork on the Hooks page for Qoder CN or QoderWork."
    var agentHintKilo = "A plugin of the island’s own in ~/.config/kilo, for kilo, Kilo Desktop and Kilo Code in VS Code and JetBrains, which run kilo inside. Sessions show what runs and when Kilo waits on you. Allow, Deny, its questions and its plans are answered on the island or in Kilo, whichever comes first, and replies go straight into the session. Kilo loads plugins when it starts: restart a kilo, Kilo Desktop or an editor already running once after Install."
    var agentHintTrae = "Hooks in ~/.trae/hooks.json, next to your own, for the TRAE IDE, its SOLO mode and its Agent window. Trae runs them once you turn on Settings › Hooks › Global in Trae. Sessions show what runs and when Trae waits on you; its approvals and questions are answered in Trae. Add ~/.trae-cn on the Hooks page for TRAE CN."
    var agentHintTraeCli = "Hooks in ~/.trae/cli/hooks.json, next to your own, for traecli. TRAE CLI asks you to trust new hooks once: pick Trust all and continue. Sessions show what runs and when TRAE CLI waits on you. Allow and Deny are answered on the island, which holds TRAE CLI’s request until you answer; open the session and it asks in its terminal. Its questions and plans are answered there, and replies are typed into it."
    var agentHintKiro = "A hooks file of the island’s own in ~/.kiro/hooks, for kiro-cli. Sessions show what runs and when Kiro CLI waits on you. Allow and Deny are answered on the island, which holds Kiro’s request until you answer; open the session and Kiro asks in its terminal, where the island can still answer it by keys in Terminal, iTerm2, tmux, zellij, WezTerm or kitty. Replies are typed there too."
    var agentHintDroid = "Hooks in ~/.factory, next to your own, for droid. Sessions show what runs and when Factory Droid waits on you. Allow and Deny, its questions and its specs are answered on the island by keys typed into its terminal in Terminal, iTerm2, tmux, zellij, WezTerm or kitty; elsewhere you answer in Factory Droid. Replies are typed there too."
    var agentHintHermes = "Hooks in ~/.hermes/config.yaml, next to your own, for hermes, its terminal UI and its app. Hermes asks you once to allow each new hook: answer y in its terminal, or run hermes --accept-hooks once. Until then its app and gateway skip them. Allow, Deny and its questions are answered on the island, in its terminal UI, its Ink UI and its app. A sudo password is still typed in Hermes. Chats it answers on Telegram, Discord and the like aren’t listed."
    /// Under Hermes's switch (#244): Hermes asks once for each new hook.
    var hermesOff = "Turning this on adds the island’s hooks to ~/.hermes/config.yaml, next to yours. Hermes then asks once, in its terminal, before it runs each of them."
    var hermesWaitingFormat = "Hermes hasn’t allowed %d of the island’s hooks yet, so it skips them. Answer y when hermes asks in a terminal, or run hermes --accept-hooks once."
    var hermesApproved = "Hermes runs the island’s hooks. You can answer its permission prompts and questions on the island."
    var agentHintAntigravity = "Hooks in ~/.gemini/config/hooks.json, next to your own, for Antigravity’s app, its IDE and agy. Sessions show what its agent runs; approvals stay in Antigravity, and Open takes you there."

    // New session in steps, with safe commands (#270).
    var stepProject = "Project"
    var stepAgent = "Agent"
    var stepOptions = "Options"
    var stepPrompt = "Prompt"
    var stepsLabel = "Steps"
    var stepLabelFormat = "Step %1$d of %2$d: %3$@"
    var previousStep = "Back"
    var nextStep = "Next"
    var rememberedProject = "Starts as last time. Click to go to the prompt."
    var safeCommands = "Safe commands"
    var safeCommandsHelp = "Run without asking, in this session only. Anything else still asks here."
    var safeCountOne = "%d safe command"
    var safeCountFew = "%d safe commands"
    var safeCountMany = "%d safe commands"
    var addCommand = "Add a command"
    var removeCommand = "Remove"
    var commandRefused = "Plain commands only: no quotes, ; | & > $ or *."

    // Warp (#325)
    /// The reply field of a session in a Warp too old to name its tabs.
    var replyWarpMultiplexer = "Replies reach Warp when the session runs inside tmux or zellij"
    /// Why a reply typed nothing into a tab the island had to find for itself.
    var unsureNotShownFormat = "Couldn’t tell that this session’s %@ tab is in front, so nothing was typed"
    var unsureSeveralFormat = "More than one %@ tab looked like this session’s, so nothing was typed"
    var unsureTakenFormat = "Something else runs in front of this session in its %@ tab, so nothing was typed"

    // JetBrains IDEs (#329)
    var replyJetBrainsBridge = "Install the JetBrains bridge to reply"
    var replyJetBrainsRestartFormat = "Restart %@ to reply"
    var bridgeSettings = "Settings"
    var jetbrainsTitle = "JetBrains bridge"
    var jetbrainsNone = "No JetBrains IDEs found"
    var jetbrainsHint = "Open finds a session’s project window in any JetBrains IDE. With the bridge plugin it also selects the terminal tab, and replies type into it. The IDE loads the plugin when it restarts."
    var installPlugin = "Install Plugin"
    var updatePlugin = "Update Plugin"
    var removeBridge = "Remove"
    var jetbrainsRestartFormat = "Restart %@ to load it"
    var jetbrainsRestartRemovedFormat = "Restart %@ to unload it"
    var jetbrainsMissing = "This build of Openbar has no JetBrains bridge."

    // Recent (#332)
    var recentShow = "Recent sessions"
    var recentBack = "Running sessions"
    var recentSearch = "Search"
    var recentResume = "Resume"
    var recentBackground = "Resume in background"
    var recentFork = "Fork"
    var recentFolder = "Open folder"
    var recentCopy = "Copy resume command"
    var recentCopied = "Copied"
    var recentHide = "Hide"
    var recentHidden = "Hidden"
    var recentUndo = "Undo"
    var recentClear = "Clear Recent"
    var recentClearConfirmFormat = "Clear %d"
    var recentEmptyTitle = "Nothing recent"
    var recentEmptyDetail = "Sessions show up here when they end."
    var recentNoMatches = "No matches"
    var recentFinished = "Finished"
    var recentStopped = "Stopped"
    var recentLimit = "Hit the limit"
    var recentLimitResetsFormat = "Limit resets %@"
    var recentWorktreeGone = "Worktree removed"
    var recentRecreate = "Recreate"
    var recentMainFolder = "Main folder"
    var recentFolderGone = "Folder is gone"
    var recentFailed = "Didn’t work"
    var recentMore = "More"
    var recentAskPlaceholder = "What should it do next?"
    var recentSetting = "Recent sessions"
    var recentSettingHelp = "Sessions that ended, ready to resume. Hiding or clearing one never touches the agent’s own files."
    var recentDays = "Keep for"
    var recentDaysOne = "%d day"
    var recentDaysFew = "%d days"
    var recentDaysMany = "%d days"

    /// "3 files", in the form the language wants for that number, by the
    /// rules ShelfFolderStrings.itemCount follows.
    private func counted(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        let magnitude = abs(count)
        let format: String
        switch language.countAgreement {
        case .oneAndMany:
            format = magnitude == 1 ? one : many
        case .byWholeNumber:
            format = magnitude == 1 ? one : (2...4).contains(magnitude) ? few : many
        case .oneThenLastDigits:
            let takesFew = (2...4).contains(magnitude % 10) && !(12...14).contains(magnitude % 100)
            format = magnitude == 1 ? one : takesFew ? few : many
        case .byLastDigits:
            if (11...14).contains(magnitude % 100) {
                format = many
            } else {
                switch magnitude % 10 {
                case 1: format = one
                case 2, 3, 4: format = few
                default: format = many
                }
            }
        }
        return String(format: format, count)
    }

    /// A copy with some fields changed: how a language table sets the
    /// fields its constructor doesn't take.
    func with(_ change: (inout NotchClaudeSessionStrings) -> Void) -> NotchClaudeSessionStrings {
        var copy = self
        change(&copy)
        return copy
    }

    func phase(_ phase: ClaudeSessionPhase) -> String {
        switch phase {
        case .generating: return generating
        case .runningTool: return runningTool
        case .waitingPermission: return waitingPermission
        case .waitingInput: return waitingInput
        case .background: return background
        case .limited: return limited
        case .finished: return finished
        case .idle: return idle
        }
    }

    func resumes(_ when: String) -> String { String(format: resumesFormat, when) }

    /// What names the agent of a session, where Claude would otherwise be
    /// named. Codex's wording is the pattern for the agents after it.
    func question(for provider: ClaudeSessionProvider) -> String { named(question, questionCodex, provider) }
    func questionHint(for provider: ClaudeSessionProvider) -> String { named(questionHint, questionHintCodex, provider) }
    func replyPlaceholder(for provider: ClaudeSessionProvider) -> String {
        named(replyPlaceholder, replyPlaceholderCodex, provider)
    }
    func previewsOff(for provider: ClaudeSessionProvider) -> String { named(previewsOff, previewsOffCodex, provider) }
    /// The agent's own name, which is the same in every language.
    func agent(_ provider: ClaudeSessionProvider) -> String {
        switch provider {
        case .claude: return "Claude"
        case .codex: return "Codex"
        default: return provider.displayName
        }
    }

    private func named(_ claude: String, _ codex: String, _ provider: ClaudeSessionProvider) -> String {
        switch provider {
        case .claude: return claude
        case .codex: return codex
        default: return codex.replacingOccurrences(of: "Codex", with: agent(provider))
        }
    }

    /// Where a request the island can't answer is answered.
    /// An agent the island never answers says so plainly, so nobody waits
    /// on Allow there (#417).
    func answerIn(_ provider: ClaudeSessionProvider) -> String {
        guard provider.reportsThroughHooks else { return answerInTerminal }
        return String(format: provider.answersPermissions ? answerInAgentFormat : onlyAgentAnswersFormat, provider.displayName)
    }

    /// Where a session's request the island can't answer is answered: the
    /// Claude app for its own sessions (#246), Orca for its chats, which have
    /// no terminal (#630).
    func answerIn(_ session: ClaudeSession) -> String {
        if session.origin != nil { return String(format: answerInAgentFormat, ClaudeDesktop.name) }
        if let app = session.host.chatApp { return String(format: answerInAgentFormat, app) }
        return answerIn(session.provider)
    }

    /// The reply field of a session replies can't reach.
    func replyUnavailable(for session: ClaudeSession) -> String {
        if session.provider == .cursor || session.provider == .antigravity || session.editor != nil {
            return String(format: replyInAgentFormat, session.provider.displayName)
        }
        // The Claude app has no terminal to type into (#246).
        if session.origin != nil { return String(format: replyInAgentFormat, ClaudeDesktop.name) }
        return replyUnavailable(for: session.host)
    }

    func agentHint(_ provider: ClaudeSessionProvider) -> String {
        switch provider {
        case .gemini: return agentHintGemini
        case .copilot: return agentHintCopilot
        case .opencode: return agentHintOpenCode
        case .cursor: return agentHintCursor
        case .pi: return agentHintPi
        case .vibe: return agentHintVibe
        case .devin: return agentHintDevin
        case .antigravity: return agentHintAntigravity
        case .grok: return agentHintGrok
        case .zcode: return agentHintZCode
        case .hermes: return agentHintHermes
        case .qwen: return agentHintQwen
        case .droid: return agentHintDroid
        case .cline: return agentHintCline
        case .kimi: return agentHintKimi
        case .kiro: return agentHintKiro
        case .openclaw: return agentHintOpenClaw
        case .goose: return agentHintGoose
        case .aider: return agentHintAider
        case .amp: return agentHintAmp
        case .deepseek: return agentHintDeepSeek
        case .codebuddy: return agentHintCodeBuddy
        case .commandcode: return agentHintCommandCode
        case .minimax: return agentHintMiniMax
        case .mimo: return agentHintMiMo
        case .ohmypi: return agentHintOhMyPi
        case .qoder: return agentHintQoder
        case .kilo: return agentHintKilo
        case .trae: return agentHintTrae
        case .traecli: return agentHintTraeCli
        case .claude, .codex, .custom: return ""
        }
    }


    func moreSubagents(_ count: Int) -> String { String(format: moreSubagentsFormat, count) }
    func tasks(done: Int, total: Int) -> String { String(format: tasksFormat, done, total) }
    func showAll(_ count: Int) -> String { String(format: showAllFormat, count) }
    func leftRunning(_ count: Int) -> String { String(format: leftRunningFormat, count) }
    func finishedAfter(_ duration: String) -> String { String(format: finishedAfterFormat, duration) }
    func hooksFailed(_ reason: String) -> String { String(format: hooksFailedFormat, reason) }
    func editorMissing(_ name: String) -> String { String(format: editorMissingFormat, name) }
    func bridgeRefused(_ name: String) -> String { String(format: bridgeRefusedFormat, name) }
    func openIn(_ name: String) -> String { String(format: openInFormat, name) }
    /// "Cline in VS Code": an agent that runs in an editor's own panel (#241).
    func agentInEditor(_ agent: String, _ editor: String) -> String { String(format: agentInEditorFormat, agent, editor) }

    /// What the reply field says when replies can't reach the session's
    /// terminal, naming that terminal when the island knows it.
    func replyUnavailable(for host: ClaudeSessionHost) -> String {
        if case .kitty = host { return replyKittyRemote }
        // A Warp from before May 2026 names no tab; tmux and zellij reach it (#325).
        if case .app(let bundle) = host, ClaudeWarp.isWarp(bundle) { return replyWarpMultiplexer }
        if case .remote(let alias, _) = host {
            return RemoteHostName.isContainer(alias) ? ContainerStrings.replyNeedsTmux : RemoteHostStrings.replyNeedsTmux
        }
        // The bridge plugin is in the IDE but waits for it to restart (#329).
        if case .jetbrains(let bundle, let ide) = host {
            return ClaudeJetBrains.installed(bundle: bundle) ? replyJetBrainsRestart(ClaudeJetBrains.name(bundle: bundle, ide: ide)) : replyJetBrainsBridge
        }
        guard let bundle = host.bundle else { return replyUnavailable }
        return String(format: replyUnavailableFormat, ClaudeTerminalApps.name(of: bundle))
    }
    func dressUp(_ name: String) -> String { String(format: dressUpFormat, name) }
    func image(_ number: Int) -> String { String(format: imageFormat, number) }

    func name(_ shell: ClawdShell) -> String { shells[shell] ?? shell.rawValue }
    func name(_ hat: ClawdHat) -> String { hat == .none ? nothing : hats[hat] ?? hat.rawValue }
    func name(_ eyewear: ClawdEyewear) -> String { eyewear == .none ? nothing : eyewears[eyewear] ?? eyewear.rawValue }
    func name(_ extra: ClawdExtra) -> String { extra == .none ? nothing : extras[extra] ?? extra.rawValue }
}

extension FeatureStrings {
    /// Each language's table lives in Localizations/NotchClaudeSessionStrings+<Language>.swift.
    /// Product names such as Claude Code and Codex stay as they are in every one.
    static func notchClaudeSessions(_ language: AppLanguage) -> NotchClaudeSessionStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .uk: return .uk
        case .pl: return .pl
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension NotchClaudeSessionStrings {
    static let enUS = NotchClaudeSessionStrings(
        title: "Sessions",
        summary: "Running Claude Code and Codex sessions, and what each one needs from you.",
        settingsDescription: "Reads the state Claude Code and Codex keep for each running session on this Mac. Prompts and replies stay unread unless you turn on previews, and they never leave your Mac.",
        emptyTitle: "No sessions running",
        emptyDetail: "Start Claude Code or Codex in a terminal or an editor and it shows up here.",
        generating: "Working",
        runningTool: "Running",
        waitingPermission: "Needs permission",
        waitingInput: "Needs you",
        finished: "Done",
        idle: "Idle",
        limited: "Limit reached",
        resumesFormat: "resumes %@",
        limitsSetting: "Show plan limits",
        limitsSettingHint: "Puts a Claude, Codex or Grok limit on the strip once it gets close, and says when a session stopped at its limit goes on. With the AI section off, the island keeps reading the limits for this.",
        allow: "Allow",
        alwaysAllow: "Always",
        alwaysOn: "Always: ON",
        alwaysOnHelp: "⌘T. Allows every request of this Codex task as it comes. Turns off when the task ends.",
        alwaysOffHelp: "Allowing every request of this Codex task. Click to turn it off.",
        cancelAlways: "Cancel",
        cancelAlwaysHelp: "Stop allowing this task’s requests by itself.",
        deny: "Deny",
        plan: "Plan to approve",
        approvePlan: "Approve",
        keepPlanning: "Keep planning",
        planAuto: "Auto mode",
        planAutoHelp: "Approve the plan and switch to auto mode, where a reviewer model screens what Claude does instead of asking you.",
        planAcceptEdits: "Accept edits",
        planAcceptEditsHelp: "Approve the plan and let Claude edit files without asking.",
        planBypass: "Bypass",
        planBypassHelp: "Approve the plan and bypass permissions, so Claude asks for nothing.",
        planManual: "Manual",
        planManualHelp: "Approve the plan and have Claude ask before each edit.",
        answerInTerminal: "Answer this one in the terminal.",
        question: "Claude asks",
        questionCodex: "Codex asks",
        pickAny: "Pick any that apply",
        ownAnswer: "Or write your own answer…",
        sendAnswer: "Answer",
        skip: "Skip",
        questionHint: "Your answer goes straight to Claude. Return sends what you wrote, and ⌘N skips the question.",
        questionHintCodex: "Your answer goes straight to Codex. Return sends what you wrote, and ⌘N skips the question.",
        open: "Open",
        enlarge: "Enlarge",
        leftRunningFormat: "%d left running",
        showDetails: "Show details",
        hideDetails: "Hide details",
        rename: "Rename",
        renamePlaceholder: "Name this session",
        conversation: "Conversation",
        noMessages: "Nothing said yet.",
        answer: "Summary",
        showAllFormat: "Show all %d",
        showLess: "Show less",
        shrink: "Shrink",
        smallerText: "Smaller text",
        largerText: "Larger text",
        sendShortcut: "⌘↩ sends",
        pasteImages: "⌘V or drop to add images",
        removeImage: "Remove image",
        imageFormat: "Image %d",
        imageUnavailable: "Image unavailable",
        send: "Send",
        replyPlaceholder: "Reply to Claude…",
        replyPlaceholderCodex: "Reply to Codex…",
        replyUnavailable: "Replies can’t reach this session yet",
        replyUnavailableFormat: "Replies aren’t available in %@ yet",
        replyKittyRemote: "Turn on remote control in kitty.conf to reply",
        openInFormat: "Open in %@",
        replyWhileWaiting: "Answer the prompt first",
        replyWhileDialog: "Close the dialog in the terminal first",
        tasksFormat: "%1$d of %2$d tasks",
        subagents: "Subagents",
        moreSubagentsFormat: "%d more",
        recentTools: "Recent",
        lastReply: "Last reply",
        previewsOff: "Turn on previews in Settings to see what Claude wrote.",
        previewsOffCodex: "Turn on previews in Settings to see what Codex wrote.",
        permissionNotice: "Needs permission",
        inputNotice: "Waiting for you",
        finishedNotice: "Done",
        finishedAfterFormat: "Done after %@",
        liveActivity: "Show sessions beside the camera",
        autoExpand: "Open the island when a session needs you",
        autoExpandHint: "It won’t replace a page you already have open.",
        waitingSound: "Sound when a session waits",
        waitingSoundHint: "Plays a short sound when a session asks for permission, asks a question or waits for you to approve a plan. It stays quiet when a turn simply ends, when the island already shows the session, and when the session’s own terminal tab is in front.",
        waitingSoundChoice: "Sound",
        playSound: "Play",
        contentPreview: "Show previews",
        contentPreviewHint: "Shows titles, commands, file names and the conversation. They stay in memory and are cleared when you turn this off.",
        hooksTitle: "Claude Code hooks",
        hooksHint: "Hooks let the island show which tool runs, answer permission prompts and answer Claude’s questions. They’re added to the settings.json of each Claude account below, next to your own hooks, with a backup first. Without the app running, Claude Code asks in the terminal as usual.",
        hooksInstalled: "Installed",
        hooksMissing: "Not installed",
        installHooks: "Install Hooks",
        removeHooks: "Remove Hooks",
        hooksFailedFormat: "Couldn’t change the settings: %@",
        shortcutsHint: "⌘Y allows and ⌘N denies, even while another app is in front.",
        shortcutsHintAlways: "⌘Y allows, ⌘T picks Always and ⌘N denies, even while another app is in front.",
        shortcutsHintPlanFormat: "⌘Y approves with %@ and ⌘N keeps planning, even while another app is in front.",
        commandCut: "Too long to show here. Open the whole command before you allow it.",
        commandControls: "Has invisible characters. Open the whole command to see them before you allow it.",
        commandIncomplete: "The agent didn’t send the whole command, so it can’t be allowed here. Deny it or answer in the agent.",
        commandTooLarge: "Too large to open here, so it can’t be allowed here. Deny it or answer in the agent.",
        commandOpen: "The whole command. Invisible characters show as ⟦U+XXXX⟧.",
        showCommand: "Show all",
        hideCommand: "Hide",
        openingCommand: "Opening…",
        commandOpenFailed: "Couldn’t open the command. Allow stays off.",
        shortcutsHintInspect: "⌘N denies. Allow works from the buttons once the whole command is open.",
        shortcutsHintDenyOnly: "⌘N denies, even while another app is in front.",
        sendFailed: "Couldn’t reach that terminal",
        sendWhileWaiting: "It’s waiting on a prompt now. Answer it first.",
        sendTypedAsked: "It started asking something first. Your words are in its prompt, not sent.",
        sendTypedNotSent: "Your words are in its prompt, but Return couldn’t be pressed.",
        bridgeTitle: "Editor extension",
        bridgeHint: "Replies to sessions in the terminal of VS Code, Cursor, Windsurf or Antigravity go through a small extension included with this app. It shows a terminal or types into it only when you ask.",
        codexHint: "Nothing to install. The island talks to the app server Codex runs while it’s open, so approvals and replies go to Codex itself, not through the terminal.",
        codexConnected: "Connected",
        codexNotRunning: "Starts with Codex",
        codexNotFound: "Not found on this Mac",
        installBridge: "Install Extension",
        updateBridge: "Update Extension",
        settingsUnreadable: "settings.json can’t be read, so it was left alone",
        settingsBusy: "Claude Code kept changing settings.json",
        settingsNoBackup: "Couldn’t keep a copy of settings.json, so it was left alone",
        bridgeMissing: "The extension is missing from the app",
        editorMissingFormat: "%@ isn’t installed",
        bridgePackageFailed: "Couldn’t package the extension",
        bridgeRefusedFormat: "%@ refused the extension",
        bridgeNoEditors: "No VS Code, Cursor, Windsurf or Antigravity on this Mac",
        openFailed: "Couldn’t find that window",
        backgroundMark: "Background",
        backgroundHelp: "Runs in the background, with no terminal. Open attaches one.",
        backgroundStopped: "Stopped",
        backgroundFailed: "Failed",
        backgroundNeedsReply: "Needs a reply",
        logs: "Logs",
        logsTitle: "Recent output",
        logsEmpty: "Nothing printed yet",
        logsGone: "A stopped session keeps no output. Open it to bring it back.",
        stopSession: "Stop",
        stopConfirm: "Stop this session? Its conversation is kept, and Open brings it back.",
        removeSession: "Remove",
        removeConfirm: "Remove this session for good? Claude Code deletes it, and its worktree when that’s safe.",
        keepSession: "Keep",
        replyEnded: "Open this session to continue it",
        commandFailed: "Claude Code couldn’t do that",
        newSession: "New session",
        chooseFolder: "Folder",
        browseFolder: "Browse…",
        noRecentFolders: "No recent projects yet",
        firstPrompt: "First prompt (optional)",
        firstPromptRequired: "First prompt",
        runInBackground: "Background",
        runInTerminal: "Terminal",
        backgroundOffHelp: "Agent View is off in Claude Code, so sessions can only start in a terminal.",
        startSession: "Start",
        folderNotTrusted: "Claude Code doesn’t trust this folder yet. Start it in a terminal once and say yes.",
        folderInUse: "%@ uses this folder, so this session gets a copy.",
        folderInUseHelp: "The copy is a git worktree, so the two agents don’t change each other’s files. Uncommitted changes stay in the folder.",
        ownCopy: "Own copy",
        folderShared: "This session shares the folder with %@.",
        shareFolder: "Share folder",
        separateFolder: "Use a copy",
        worktreeFailed: "Couldn’t make a worktree",
        worktreeMark: "Worktree",
        openWorktree: "Open folder",
        copyBranch: "Copy branch",
        branchCopied: "Copied",
        removeWorktree: "Remove worktree",
        removeWorktreeConfirm: "Remove this worktree? Its branch stays, with any commits on it.",
        worktreeUnsaved: "This worktree has unsaved changes. Remove anyway?",
        removeAnyway: "Remove anyway",
        agentPicker: "Agent",
        modelPicker: "Model",
        defaultModel: "Default",
        effortPicker: "Effort",
        defaultEffort: "Default",
        backgroundNeedsPrompt: "In the background, a session needs a first prompt.",
        codexNotStarted: "Codex’s background server didn’t start. Try Terminal.",
        codexFailed: "Codex couldn’t start the session",
        background: "In background",
        buddies: "A buddy for every session",
        buddiesHint: "Each session and subagent gets its own buddy, dressed at random: Clawd for Claude Code, a little robot for Codex. Click one on its session’s page to change the outfit.",
        wardrobe: "Wardrobe",
        dressUp: "Change outfit",
        dressUpFormat: "Change %@’s outfit",
        surpriseMe: "Surprise me",
        ownOutfit: "Back to the original outfit",
        goToSession: "Go to it",
        shellTitle: "Shell",
        hatTitle: "Hat",
        eyewearTitle: "Eyewear & masks",
        extrasTitle: "Extras",
        nothing: "None",
        shells: [.clay: "Clay", .coral: "Coral", .amber: "Amber", .moss: "Moss", .mint: "Mint", .teal: "Teal",
                 .sky: "Sky", .iris: "Iris", .orchid: "Orchid", .rose: "Rose", .midnight: "Midnight"],
        hats: [.beanie: "Beanie", .cap: "Cap", .beret: "Beret", .topHat: "Top hat", .crown: "Crown",
                 .party: "Party hat", .propeller: "Propeller cap", .chef: "Chef’s hat",
                 .doomHood: "Doctor Doom hood", .thorHelmet: "Thor helmet", .lokiHorns: "Loki horns",
                 .wonderTiara: "Wonder Woman tiara", .mouseEars: "Mouse ears", .bowEars: "Mouse ears with bow",
                 .sorcererHat: "Sorcerer’s hat",
                 .santaHat: "Santa hat", .pirateHat: "Pirate hat", .cowboyHat: "Cowboy hat", .graduationCap: "Graduation cap", .halo: "Halo", .bunnyEars: "Bunny ears",
                 .elfHat: "Elf hat", .antlers: "Reindeer antlers", .earmuffs: "Earmuffs", .treeHat: "Christmas tree", .snowPile: "Pile of snow"],
        eyewears: [.glasses: "Glasses", .shades: "Sunglasses", .round: "Round glasses", .monocle: "Monocle",
                 .anaglyph: "3D glasses", .batmanMask: "Batman mask", .ironManMask: "Iron Man mask",
                 .spiderManMask: "Spider-Man mask", .doomMask: "Doctor Doom mask", .wolverineMask: "Wolverine mask",
                 .flashMask: "Flash mask", .captainMask: "Captain America mask", .deadpoolMask: "Deadpool mask",
                 .venomMask: "Venom mask", .blackPantherMask: "Black Panther mask", .daredevilMask: "Daredevil mask",
                 .starLordMask: "Star-Lord mask", .greenLanternMask: "Green Lantern mask", .robinMask: "Robin mask",
                 .heartGlasses: "Heart glasses", .catEyeGlasses: "Cat-eye glasses", .pixelShades: "Pixel sunglasses", .skiGoggles: "Ski goggles", .eyePatch: "Eye patch",
                 .redNose: "Red nose", .whiteBeard: "White beard"],
        extras: [.bow: "Bow", .scarf: "Scarf", .bowTie: "Bow tie", .flower: "Flower", .headphones: "Headphones",
                 .coffee: "Coffee", .doomCape: "Doctor Doom cape", .strangeCape: "Doctor Strange cloak",
                 .thorCape: "Thor cape", .supermanCape: "Superman cape", .batmanCape: "Batman cape",
                 .captainShield: "Captain America shield", .mjolnir: "Thor / Mjolnir",
                 .aquamanTrident: "Aquaman trident", .lanternRing: "Green Lantern ring",
                 .wolverineClaws: "Wolverine claws", .batarang: "Batman batarang", .hawkeyeBow: "Hawkeye bow",
                 .strangeSpell: "Doctor Strange spell", .webShooter: "Spider-Man web",
                 .ironReactor: "Iron Man arc reactor", .supermanEmblem: "Superman emblem",
                 .flashEmblem: "Flash lightning", .lanternEmblem: "Green Lantern emblem",
                 .fairyWand: "Fairy wand", .magicLamp: "Magic lamp",
                 .balloon: "Balloon", .iceCream: "Ice cream", .candyCane: "Candy cane", .lollipop: "Lollipop", .giftBox: "Gift box", .pizza: "Pizza slice",
                 .stringLights: "String lights", .cocoa: "Cocoa", .snowball: "Snowball", .sparkler: "Sparkler"])
}

extension NotchClaudeSessionStrings {
    func diffCell(_ id: String) -> String { String(format: diffCellFormat, id) }
    func diffPlaces(_ count: Int) -> String { String(format: diffPlacesFormat, count) }
    func diffMovesTo(_ path: String) -> String { String(format: diffMovesToFormat, path) }
    func diffMoreLines(_ count: Int) -> String { counted(count, diffMoreLinesOne, diffMoreLinesFew, diffMoreLinesMany) }
    func diffHiddenLines(_ count: Int) -> String {
        counted(count, diffHiddenLinesOne, diffHiddenLinesFew, diffHiddenLinesMany)
    }
    func diffShowAll(_ count: Int) -> String {
        count == 1 ? diffShowLine : counted(count, diffShowAllOne, diffShowAllFew, diffShowAllMany)
    }
    var diffShowBelow: String { String(format: diffShowBelowFormat, ClaudeFileDiffs.expandStep) }
    var diffShowAbove: String { String(format: diffShowAboveFormat, ClaudeFileDiffs.expandStep) }
    func diffCounts(added: Int, removed: Int) -> String { String(format: diffCountsFormat, added, removed) }
    func diffLineLabel(added: Bool, removed: Bool, number: Int?, text: String) -> String {
        let kind = added ? diffAdded : removed ? diffRemoved : diffUnchanged
        return [number.map { String(format: diffLineFormat, kind, $0) } ?? kind, text].joined(separator: ": ")
    }

    /// The Claude app's two kinds of session, named on their rows (#246).
    func originBadge(_ origin: ClaudeSessionOrigin) -> String { origin == .cowork ? "Cowork" : "Desktop" }
    func originHelp(_ origin: ClaudeSessionOrigin) -> String { origin == .cowork ? originHelpCowork : originHelpDesktop }
    var claudeDesktopTitle: String { "Claude Desktop" }
    func agentAutoState(_ state: AgentHookInstaller.State, present: Bool, shown: Bool) -> String {
        if state == .unreadable { return agentHooksUnreadable }
        if !shown { return state == .missing ? agentOff : agentTurningOff }
        if state == .installed { return present ? agentConnected : agentConnectedNotFound }
        if !present { return codexNotFound }
        return state == .outdated ? agentUpdating : agentConnecting
    }
    func opensInTerminal(_ name: String) -> String { String(format: opensInTerminalFormat, name) }
}

extension NotchClaudeSessionStrings {
    func planMode(_ mode: ClaudePlanMode) -> String {
        switch mode {
        case .auto: return planAuto
        case .acceptEdits: return planAcceptEdits
        case .bypass: return planBypass
        case .manual: return planManual
        }
    }

    func planModeHelp(_ mode: ClaudePlanMode) -> String {
        switch mode {
        case .auto: return planAutoHelp
        case .acceptEdits: return planAcceptEditsHelp
        case .bypass: return planBypassHelp
        case .manual: return planManualHelp
        }
    }
}

extension NotchClaudeSessionStrings {
    func stepLabel(_ number: Int, of total: Int, _ title: String) -> String {
        String(format: stepLabelFormat, number, total, title)
    }
    func safeCount(_ count: Int) -> String { counted(count, safeCountOne, safeCountFew, safeCountMany) }
    var addCommandPlaceholder: String { "make check" }

    // MARK: Warp (#325)

    func unsure(_ doubt: ClaudeTabDoubt) -> String {
        switch doubt.reason {
        case .notShown: return String(format: unsureNotShownFormat, doubt.terminal)
        case .several: return String(format: unsureSeveralFormat, doubt.terminal)
        case .taken: return String(format: unsureTakenFormat, doubt.terminal)
        }
    }

    // MARK: JetBrains IDEs (#329)

    func replyJetBrainsRestart(_ ide: String) -> String { String(format: replyJetBrainsRestartFormat, ide) }
    func jetbrainsRestart(_ ide: String) -> String { String(format: jetbrainsRestartFormat, ide) }
    func jetbrainsRestartRemoved(_ ide: String) -> String { String(format: jetbrainsRestartRemovedFormat, ide) }
}

extension NotchClaudeSessionStrings {
    // MARK: Recent (#332)

    func runningOpenPort(_ address: String) -> String { String(format: runningOpenPortFormat, address) }
    func runningCount(_ count: Int) -> String { String(format: runningCountFormat, count) }
    func recentClearConfirm(_ count: Int) -> String { String(format: recentClearConfirmFormat, count) }
    func recentLimitResets(_ when: String) -> String { String(format: recentLimitResetsFormat, when) }
    func recentDaysValue(_ days: Int) -> String { counted(days, recentDaysOne, recentDaysFew, recentDaysMany) }
}
