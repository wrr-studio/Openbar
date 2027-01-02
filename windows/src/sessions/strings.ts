// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The Sessions section's strings, from the Mac's NotchClaudeSessionStrings
// tables (one per language under Core/Localizations); Mac-only wording is
// swapped for Windows here.

import type { FinishCheckState, FinishProblem } from "./finish";
import {
  CLAUDE_DESKTOP,
  type CheckKind,
  type CheckOutcome,
  isHookAgent,
  NEVER_ANSWERED,
  PROVIDER_NAMES,
  type PermissionRisk,
  type PlanMode,
  type Provider,
  type ReplyFailure,
  type Session,
  type SessionOrigin,
} from "./types";
import { getLanguage, pluralForm, t, tf } from "../i18n";
import { EXPAND_STEP } from "./diffGaps";
import { containerTitle, isContainer } from "./containers";
import { isWsl, wslTitle } from "./wsl";

export const S = {
  get stepProject() {
    return t("windows.sessions.stepProject");
  },
  get stepAgent() {
    return t("windows.sessions.stepAgent");
  },
  get stepOptions() {
    return t("windows.sessions.stepOptions");
  },
  get stepPrompt() {
    return t("windows.sessions.stepPrompt");
  },
  get stepsLabel() {
    return t("windows.sessions.stepsLabel");
  },
  get previousStep() {
    return t("windows.sessions.previousStep");
  },
  get nextStep() {
    return t("windows.sessions.nextStep");
  },
  get rememberedProject() {
    return t("windows.sessions.rememberedProject");
  },
  get safeCommands() {
    return t("windows.sessions.safeCommands");
  },
  get safeCommandsHelp() {
    return t("windows.sessions.safeCommandsHelp");
  },
  get addCommand() {
    return t("windows.sessions.addCommand");
  },
  get removeCommand() {
    return t("windows.sessions.removeCommand");
  },
  get commandRefused() {
    return t("windows.sessions.commandRefused");
  },
  stepLabel(number: number, total: number, title: string) {
    return tf("windows.sessions.stepLabel", String(number), String(total), title);
  },
  safeCount(count: number) {
    return count === 1 ? t("windows.sessions.safeCountOne") : tf("windows.sessions.safeCount", String(count));
  },
  folderInUse(agent: string) {
    return tf("notchClaudeSessions.folderInUse", agent);
  },
  get folderInUseHelp() {
    return t("notchClaudeSessions.folderInUseHelp");
  },
  get ownCopy() {
    return t("notchClaudeSessions.ownCopy");
  },
  folderShared(agent: string) {
    return tf("notchClaudeSessions.folderShared", agent);
  },
  get shareFolder() {
    return t("notchClaudeSessions.shareFolder");
  },
  get separateFolder() {
    return t("notchClaudeSessions.separateFolder");
  },
  get worktreeFailed() {
    return t("notchClaudeSessions.worktreeFailed");
  },
  get worktreeMark() {
    return t("notchClaudeSessions.worktreeMark");
  },
  get openWorktree() {
    return t("notchClaudeSessions.openWorktree");
  },
  get copyBranch() {
    return t("notchClaudeSessions.copyBranch");
  },
  get branchCopied() {
    return t("notchClaudeSessions.branchCopied");
  },
  get removeWorktree() {
    return t("notchClaudeSessions.removeWorktree");
  },
  get removeWorktreeConfirm() {
    return t("notchClaudeSessions.removeWorktreeConfirm");
  },
  get worktreeUnsaved() {
    return t("notchClaudeSessions.worktreeUnsaved");
  },
  get removeAnyway() {
    return t("notchClaudeSessions.removeAnyway");
  },
  get diffLabel() {
    return t("windows.sessions.diffLabel");
  },
  get diffNewFile() {
    return t("windows.sessions.diffNewFile");
  },
  get diffDeletedFile() {
    return t("windows.sessions.diffDeletedFile");
  },
  get diffReplacesFile() {
    return t("windows.sessions.diffReplacesFile");
  },
  get diffNewCell() {
    return t("windows.sessions.diffNewCell");
  },
  get diffDeletedCell() {
    return t("windows.sessions.diffDeletedCell");
  },
  get diffEveryMatch() {
    return t("windows.sessions.diffEveryMatch");
  },
  diffCell: (id: string) => tf("windows.sessions.diffCell", id),
  diffPlaces: (n: number) => tf("windows.sessions.diffPlaces", n),
  diffMovesTo: (path: string) => tf("windows.sessions.diffMovesTo", path),
  diffMoreLines: (n: number) => tf("windows.sessions.diffMoreLines", n),
  diffHiddenLines: (n: number) => tf("windows.sessions.diffHiddenLines", n),
  diffShowAll: (n: number) => tf("windows.sessions.diffShowAll", n),
  get diffShowBelow() {
    return tf("windows.sessions.diffShowBelow", EXPAND_STEP);
  },
  get diffShowAbove() {
    return tf("windows.sessions.diffShowAbove", EXPAND_STEP);
  },
  diffCounts: (added: number, removed: number) => tf("windows.sessions.diffCounts", added, removed),
  /** "Added, line 12: text", read out for one line of a diff. */
  diffLineLabel(line: { kind: string; number?: number; text: string }) {
    const kind =
      line.kind === "added"
        ? t("windows.sessions.diffAdded")
        : line.kind === "removed"
          ? t("windows.sessions.diffRemoved")
          : t("windows.sessions.diffUnchanged");
    const head = line.number === undefined ? kind : tf("windows.sessions.diffLine", kind, line.number);
    return [head, line.text].join(": ");
  },
  get title() {
    return t("notchClaudeSessions.title");
  },
  get emptyTitle() {
    return t("notchClaudeSessions.emptyTitle");
  },
  get emptyDetail() {
    return t("windows.sessions.emptyDetail");
  },
  get generating() {
    return t("notchLockScreen.working");
  },
  get runningTool() {
    return t("notchClaudeSessions.runningTool");
  },
  get waitingPermission() {
    return t("notchClaudeSessions.permissionNotice");
  },
  get waitingInput() {
    return t("notchClaudeSessions.waitingInput");
  },
  get background() {
    return t("notchClaudeSessions.background");
  },
  get limited() {
    return t("notchClaudeSessions.limited");
  },
  resumes: (when: string) => tf("notchClaudeSessions.resumesFormat", when),
  get finished() {
    return t("feedback.done");
  },
  get idle() {
    return t("notchAgents.idle");
  },
  get allow() {
    return t("notchClaudeSessions.allow");
  },
  get alwaysAllow() {
    return t("notchClaudeSessions.alwaysAllow");
  },
  get deny() {
    return t("notchClaudeSessions.deny");
  },
  get plan() {
    return t("notchClaudeSessions.plan");
  },
  get approvePlan() {
    return t("notchClaudeSessions.approvePlan");
  },
  get keepPlanning() {
    return t("notchClaudeSessions.keepPlanning");
  },
  /** A plan's approval mode, as Claude Code's plan dialog names it (NotchClaudeSessionStrings.planMode). */
  planMode(mode: PlanMode): string {
    switch (mode) {
      case "auto":
        return t("notchClaudeSessions.planAuto");
      case "acceptEdits":
        return t("notchClaudeSessions.planAcceptEdits");
      case "bypassPermissions":
        return t("notchClaudeSessions.planBypass");
      case "default":
        return t("notchClaudeSessions.planManual");
    }
  },
  planModeHelp(mode: PlanMode): string {
    switch (mode) {
      case "auto":
        return t("notchClaudeSessions.planAutoHelp");
      case "acceptEdits":
        return t("notchClaudeSessions.planAcceptEditsHelp");
      case "bypassPermissions":
        return t("notchClaudeSessions.planBypassHelp");
      case "default":
        return t("notchClaudeSessions.planManualHelp");
    }
  },
  /** The hint on a plan's card, with the mode Ctrl+Y picks. */
  shortcutsHintPlan: (mode: string) => tf("windows.sessions.shortcutsHintPlan", mode),
  get answerInTerminal() {
    return t("notchClaudeSessions.answerInTerminal");
  },
  get question() {
    return t("notchClaudeSessions.question");
  },
  get codexQuestion() {
    return t("notchClaudeSessions.questionCodex");
  },
  /** A question's title: the agent that asks, as on the Mac (question(for:)). */
  questionFor(provider: Provider) {
    if (provider === "claude") return this.question;
    return this.codexQuestion.split("Codex").join(PROVIDER_NAMES[provider]);
  },
  get pickAny() {
    return t("notchClaudeSessions.pickAny");
  },
  get ownAnswer() {
    return t("notchClaudeSessions.ownAnswer");
  },
  get sendAnswer() {
    return t("commandBar.kindAnswer");
  },
  get skip() {
    return t("notchClaudeSessions.skip");
  },
  get questionHint() {
    return t("windows.sessions.questionHint");
  },
  get codexQuestionHint() {
    return t("windows.sessions.codexQuestionHint");
  },
  /** Under a question's card: the agent it goes to, as on the Mac (questionHint(for:)). */
  questionHintFor(provider: Provider) {
    if (provider === "claude") return this.questionHint;
    return this.codexQuestionHint.split("Codex").join(PROVIDER_NAMES[provider]);
  },
  get open() {
    return t("appUpdates.openApp");
  },
  get enlarge() {
    return t("notchClaudeSessions.enlarge");
  },
  get shrink() {
    return t("notchClaudeSessions.shrink");
  },
  leftRunning: (n: number) => tf("notchClaudeSessions.leftRunningFormat", n),
  get rename() {
    return t("finderRename.shortcutLabel");
  },
  get renamePlaceholder() {
    return t("notchClaudeSessions.renamePlaceholder");
  },
  get conversation() {
    return t("notchClaudeSessions.conversation");
  },
  get details() {
    return t("windows.sessions.details");
  },
  get showDetails() {
    return t("s.homebrewOperationShowDetails");
  },
  get hideDetails() {
    return t("s.homebrewOperationHideDetails");
  },
  get you() {
    return t("windows.sessions.you");
  },
  get enablePreviews() {
    return t("windows.sessions.enablePreviews");
  },
  get previewsFailed() {
    return t("windows.sessions.previewsFailed");
  },
  get noMessages() {
    return t("notchClaudeSessions.noMessages");
  },
  get answer() {
    return t("notchClaudeSessions.answer");
  },
  showAll: (n: number) => tf("notchClaudeSessions.showAllFormat", n),
  get showLess() {
    return t("notchClaudeSessions.showLess");
  },
  get smallerText() {
    return t("notchClaudeSessions.smallerText");
  },
  get largerText() {
    return t("notchClaudeSessions.largerText");
  },
  get sendShortcut() {
    return t("windows.sessions.sendShortcut");
  },
  get pasteImages() {
    return t("windows.sessions.pasteImages");
  },
  get removeImage() {
    return t("notchClaudeSessions.removeImage");
  },
  get send() {
    return t("notchClaudeSessions.send");
  },
  get replyPlaceholder() {
    return t("notchClaudeSessions.replyPlaceholder");
  },
  get replyPlaceholderCodex() {
    return t("notchClaudeSessions.replyPlaceholderCodex");
  },
  /** "Reply to Gemini CLI…": the reply field of each agent but Claude. */
  replyPlaceholderFor(provider: Provider) {
    if (provider === "claude") return this.replyPlaceholder;
    if (provider === "codex") return this.replyPlaceholderCodex;
    return tf("windows.sessions.replyToAgent", PROVIDER_NAMES[provider]);
  },
  /** Where a request the island can't answer is answered; an agent the
   * island never answers says so plainly, so nobody waits on Allow (#417). */
  answerIn(provider: Provider) {
    if (!isHookAgent(provider)) return this.answerInTerminal;
    return NEVER_ANSWERED.includes(provider)
      ? tf("windows.sessions.onlyAgentAnswers", PROVIDER_NAMES[provider])
      : tf("windows.sessions.answerInAgent", PROVIDER_NAMES[provider]);
  },
  /** The same for one session: the Claude app for its own sessions (#246),
   * Orca for its chats, which have no terminal (#630). */
  answerInSession(session: Pick<Session, "provider" | "origin"> & Partial<Pick<Session, "host">>) {
    if (session.origin) return tf("windows.sessions.answerInAgent", CLAUDE_DESKTOP);
    if (session.host === "orcaChat") return tf("windows.sessions.answerInAgent", "Orca");
    return this.answerIn(session.provider);
  },
  /** The label on a Claude app session's row, a product name in every language. */
  originMark: (origin: SessionOrigin) => (origin === "cowork" ? "Cowork" : "Desktop"),
  originHelp: (origin: SessionOrigin) =>
    t(origin === "cowork" ? "windows.sessions.originHelpCowork" : "windows.sessions.originHelpDesktop"),
  /** Cursor's app keeps its own chat. */
  replyIn(provider: Provider) {
    return tf("windows.sessions.replyInAgent", PROVIDER_NAMES[provider]);
  },
  get replyUnavailable() {
    return t("windows.sessions.replyUnavailable");
  },
  /** Replies can't reach the app showing the session, named. */
  replyUnavailableIn: (name: string) => tf("notchClaudeSessions.replyUnavailableFormat", name),
  openIn: (name: string) => tf("notchClaudeSessions.openInFormat", name),
  get replyWhileWaiting() {
    return t("notchClaudeSessions.replyWhileWaiting");
  },
  get replyWhileDialog() {
    return t("notchClaudeSessions.replyWhileDialog");
  },
  tasks: (done: number, total: number) => tf("notchClaudeSessions.tasksFormat", done, total),
  get subagents() {
    return t("notchClaudeSessions.subagents");
  },
  moreSubagents: (n: number) => tf("notchClaudeSessions.moreSubagentsFormat", n),
  get recentTools() {
    return t("clipboard.recent");
  },
  get lastReply() {
    return t("notchClaudeSessions.lastReply");
  },
  get previewsOff() {
    return t("notchClaudeSessions.previewsOff");
  },
  get previewsOffCodex() {
    return t("notchClaudeSessions.previewsOffCodex");
  },
  /** What to turn on to see what the session's agent wrote: Claude's own
   * line, or Codex's with the agent's name in its place, as the Mac does
   * (NotchClaudeSessionStrings.previewsOff(for:)). */
  previewsOffFor(provider: Provider) {
    if (provider === "claude") return this.previewsOff;
    return this.previewsOffCodex.replace("Codex", PROVIDER_NAMES[provider]);
  },
  get permissionNotice() {
    return t("notchClaudeSessions.permissionNotice");
  },
  get inputNotice() {
    return t("notchClaudeSessions.inputNotice");
  },
  get finishedNotice() {
    return t("feedback.done");
  },
  finishedAfter: (d: string) => tf("notchClaudeSessions.finishedAfterFormat", d),
  get shortcutsHint() {
    return t("windows.sessions.shortcutsHint");
  },
  // #224: a request whose text didn't fit or holds invisible characters.
  get shortcutsHintInspect() {
    return t("windows.sessions.shortcutsHintInspect");
  },
  get shortcutsHintDenyOnly() {
    return t("windows.sessions.shortcutsHintDenyOnly");
  },
  get commandCut() {
    return t("notchClaudeSessions.commandCut");
  },
  get commandControls() {
    return t("notchClaudeSessions.commandControls");
  },
  get commandIncomplete() {
    return t("notchClaudeSessions.commandIncomplete");
  },
  get commandTooLarge() {
    return t("notchClaudeSessions.commandTooLarge");
  },
  get commandOpen() {
    return t("notchClaudeSessions.commandOpen");
  },
  get showCommand() {
    return t("notchClaudeSessions.showCommand");
  },
  get hideCommand() {
    return t("notchClaudeSessions.hideCommand");
  },
  get openingCommand() {
    return t("notchClaudeSessions.openingCommand");
  },
  get commandOpenFailed() {
    return t("notchClaudeSessions.commandOpenFailed");
  },
  get sendFailed() {
    return t("notchClaudeSessions.sendFailed");
  },
  get sendWhileWaiting() {
    return t("notchClaudeSessions.sendWhileWaiting");
  },
  /** Why a reply didn't go, in words; `app` names what the session runs in. */
  replyFailure(failure: ReplyFailure, app = ""): string {
    switch (failure) {
      case "waiting":
        return t("notchClaudeSessions.sendWhileWaiting");
      // The words went in, not the Return (#497): they're in its prompt.
      case "asked":
        return t("windows.sessions.replyAsked");
      case "notReturned":
        return t("windows.sessions.replyNotSent");
      case "tabNotShown":
        return tf("windows.sessions.tabNotShown", app);
      case "tabSeveral":
        return tf("windows.sessions.tabSeveral", app);
      case "tabTaken":
        return tf("windows.sessions.tabTaken", app);
      case "wslTabNotFound":
        return t("windows.sessions.wslTabNotFound");
      case "unreachable":
      case "detached":
        return t("notchClaudeSessions.sendFailed");
      // The session's editor has no terminal bridge (#510).
      case "noBridge":
        return app ? tf("windows.sessions.replyNoBridge", app) : t("notchClaudeSessions.sendFailed");
    }
  },
  /** On Linux a Warp that names no tab (from before May 2026, or on Wayland) is reached through tmux or zellij (#325). */
  get replyWarpMultiplexer() {
    return t("windows.sessions.replyWarpMultiplexer");
  },
  get backgroundMark() {
    return t("windows.sessions.backgroundMark");
  },
  remoteHelp: (alias: string) => tf("windows.sessions.remoteHelp", alias),
  /** "On box, over SSH", "In the container shop" (#330), or "In WSL, Ubuntu" (#657). */
  hostHelp: (alias: string) =>
    isWsl(alias)
      ? tf("windows.sessions.wslHelp", wslTitle(alias))
      : isContainer(alias)
        ? tf("windows.sessions.containerHelp", containerTitle(alias))
        : tf("windows.sessions.remoteHelp", alias),
  /** An editor's own terminal in WSL, which replies don't reach yet (#657). */
  wslReplyIn: (editor: string) => tf("windows.sessions.wslReplyIn", editor),
  // #235: the tmux or zellij a session's pane belongs to, and one with no terminal attached.
  // "In an Orca pane": English's article before a vowel (#570).
  multiplexerHelp: (name: string) =>
    tf("windows.sessions.multiplexerHelp", name).replace(/^In a (?=[AEIOU])/, "In an "),
  /** "Cline in VS Code": an agent that runs in an editor's own panel (#241). */
  agentInEditor: (agent: string, editor: string) => tf("windows.sessions.agentInEditor", agent, editor),
  get detachedAttach() {
    return t("windows.sessions.detachedAttach");
  },
  get detachedMark() {
    return t("windows.sessions.detachedMark");
  },
  detachedHelp: (name: string) => tf("windows.sessions.detachedHelp", name),
  // #233: the list in groups.
  get groupSessions() {
    return t("windows.sessions.groupSessions");
  },
  get groupNone() {
    return t("windows.sessions.groupNone");
  },
  get groupByProject() {
    return t("windows.sessions.groupByProject");
  },
  get groupByAgent() {
    return t("windows.sessions.groupByAgent");
  },
  groupCount: (n: number) => tf("windows.sessions.groupCount", String(n)),
  get recentShow() {
    return t("windows.sessions.recentShow");
  },
  get recentBack() {
    return t("windows.sessions.recentBack");
  },
  get recentSearch() {
    return t("windows.sessions.recentSearch");
  },
  get recentResume() {
    return t("windows.sessions.recentResume");
  },
  get recentBackground() {
    return t("windows.sessions.recentBackground");
  },
  get recentFork() {
    return t("windows.sessions.recentFork");
  },
  get recentFolder() {
    return t("windows.sessions.recentFolder");
  },
  get recentCopy() {
    return t("windows.sessions.recentCopy");
  },
  get recentCopied() {
    return t("windows.sessions.recentCopied");
  },
  get recentHide() {
    return t("windows.sessions.recentHide");
  },
  get recentHidden() {
    return t("windows.sessions.recentHidden");
  },
  get recentUndo() {
    return t("windows.sessions.recentUndo");
  },
  get recentClear() {
    return t("windows.sessions.recentClear");
  },
  get recentEmptyTitle() {
    return t("windows.sessions.recentEmptyTitle");
  },
  get recentEmptyDetail() {
    return t("windows.sessions.recentEmptyDetail");
  },
  get recentNoMatches() {
    return t("windows.sessions.recentNoMatches");
  },
  get recentFinished() {
    return t("windows.sessions.recentFinished");
  },
  get recentStopped() {
    return t("windows.sessions.recentStopped");
  },
  get recentLimit() {
    return t("windows.sessions.recentLimit");
  },
  get recentWorktreeGone() {
    return t("windows.sessions.recentWorktreeGone");
  },
  get recentRecreate() {
    return t("windows.sessions.recentRecreate");
  },
  get recentMainFolder() {
    return t("windows.sessions.recentMainFolder");
  },
  get recentFolderGone() {
    return t("windows.sessions.recentFolderGone");
  },
  get recentFailed() {
    return t("windows.sessions.recentFailed");
  },
  get recentMore() {
    return t("windows.sessions.recentMore");
  },
  get recentAskPlaceholder() {
    return t("windows.sessions.recentAskPlaceholder");
  },
  recentClearConfirm: (n: number) => tf("windows.sessions.recentClearConfirm", String(n)),
  recentLimitResets: (when: string) => tf("windows.sessions.recentLimitResets", when),
  groupWaiting: (n: number) => tf("windows.sessions.groupWaiting", String(n)),
  get containerReplyNeedsTmux() {
    return t("windows.sessions.containerReplyNeedsTmux");
  },
  get replyNeedsTmux() {
    return t("windows.sessions.replyNeedsTmux");
  },
  get replyJetBrainsBridge() {
    return t("windows.sessions.replyJetBrainsBridge");
  },
  get openBridgeSettings() {
    return t("windows.sessions.openBridgeSettings");
  },
  get backgroundHelp() {
    return t("windows.sessions.backgroundHelp");
  },
  get backgroundStopped() {
    return t("windows.sessions.backgroundStopped");
  },
  get backgroundFailed() {
    return t("windows.sessions.backgroundFailed");
  },
  get backgroundNeedsReply() {
    return t("windows.sessions.backgroundNeedsReply");
  },
  get logs() {
    return t("windows.sessions.logs");
  },
  get logsTitle() {
    return t("windows.sessions.logsTitle");
  },
  get logsEmpty() {
    return t("windows.sessions.logsEmpty");
  },
  get logsGone() {
    return t("windows.sessions.logsGone");
  },
  get stopSession() {
    return t("windows.sessions.stopSession");
  },
  get stopConfirm() {
    return t("windows.sessions.stopConfirm");
  },
  get removeSession() {
    return t("windows.sessions.removeSession");
  },
  get removeConfirm() {
    return t("windows.sessions.removeConfirm");
  },
  get keepSession() {
    return t("windows.sessions.keepSession");
  },
  get replyEnded() {
    return t("windows.sessions.replyEnded");
  },
  get commandFailed() {
    return t("windows.sessions.commandFailed");
  },
  get newSession() {
    return t("windows.sessions.newSession");
  },
  get browseFolder() {
    return t("windows.sessions.browseFolder");
  },
  get noRecentFolders() {
    return t("windows.sessions.noRecentFolders");
  },
  get firstPrompt() {
    return t("windows.sessions.firstPrompt");
  },
  get firstPromptRequired() {
    return t("windows.sessions.firstPromptRequired");
  },
  get runInBackground() {
    return t("windows.sessions.runInBackground");
  },
  get runInTerminal() {
    return t("windows.sessions.runInTerminal");
  },
  get backgroundOffHelp() {
    return t("windows.sessions.backgroundOffHelp");
  },
  get startSession() {
    return t("windows.sessions.startSession");
  },
  get folderNotTrusted() {
    return t("windows.sessions.folderNotTrusted");
  },
  get agentPicker() {
    return t("windows.sessions.agentPicker");
  },
  get modelPicker() {
    return t("windows.sessions.modelPicker");
  },
  get defaultModel() {
    return t("windows.sessions.defaultModel");
  },
  get effortPicker() {
    return t("windows.sessions.effortPicker");
  },
  get defaultEffort() {
    return t("windows.sessions.defaultEffort");
  },
  get backgroundNeedsPrompt() {
    return t("windows.sessions.backgroundNeedsPrompt");
  },
  get codexNotStarted() {
    return t("windows.sessions.codexNotStarted");
  },
  get codexFailed() {
    return t("windows.sessions.codexFailed");
  },
  /** The agents' names, as Settings words them. */
  get claudeCode() {
    return t("windows.settings.claudeCode");
  },
  get codex() {
    return t("windows.settings.codex");
  },
  get openFailed() {
    return t("notchClaudeSessions.openFailed");
  },
  get back() {
    return t("radialMenu.backButton");
  },
  // What a turn left behind (#404).
  get handoffTitle() {
    return t("windows.sessions.handoffTitle");
  },
  handoffFiles: (n: number) => {
    const form = pluralForm(getLanguage(), n);
    return tf(
      form === "one"
        ? "windows.sessions.handoffFilesOne"
        : form === "few"
          ? "windows.sessions.handoffFilesFew"
          : "windows.sessions.handoffFilesMany",
      n,
    );
  },
  handoffOpen: (n: number) => {
    const form = pluralForm(getLanguage(), n);
    return tf(
      form === "one"
        ? "windows.sessions.handoffOpenOne"
        : form === "few"
          ? "windows.sessions.handoffOpenFew"
          : "windows.sessions.handoffOpenMany",
      n,
    );
  },
  get handoffNothingChecked() {
    return t("windows.sessions.handoffNothingChecked");
  },
  handoffKind: (kind: CheckKind) =>
    t(
      kind === "test"
        ? "windows.sessions.handoffKindTest"
        : kind === "build"
          ? "windows.sessions.handoffKindBuild"
          : kind === "lint"
            ? "windows.sessions.handoffKindLint"
            : kind === "typecheck"
              ? "windows.sessions.handoffKindTypecheck"
              : "windows.sessions.handoffKindFormat",
    ),
  /** A check and how it went, as a sentence: "Tests failed". */
  handoffCheck: (what: string, outcome: CheckOutcome) =>
    tf(
      outcome === "passed"
        ? "windows.sessions.handoffCheckPassed"
        : outcome === "failed"
          ? "windows.sessions.handoffCheckFailed"
          : outcome === "running"
            ? "windows.sessions.handoffCheckRunning"
            : "windows.sessions.handoffCheckRan",
      what,
    ),
  get handoffTurnChanges() {
    return t("windows.sessions.handoffTurnChanges");
  },
  get handoffShowChanges() {
    return t("windows.sessions.handoffShowChanges");
  },
  get handoffOpenTask() {
    return t("windows.sessions.handoffOpenTask");
  },
  get handoffOpenItems() {
    return t("windows.sessions.handoffOpenItems");
  },
  get handoffSession() {
    return t("windows.sessions.handoffSession");
  },
  // Finishing the work (#618).
  finishFiles: (n: number) => {
    const form = pluralForm(getLanguage(), n);
    return tf(
      form === "one"
        ? "windows.sessions.finishFilesOne"
        : form === "few"
          ? "windows.sessions.finishFilesFew"
          : "windows.sessions.finishFilesMany",
      n,
    );
  },
  finishCommits: (n: number) => {
    const form = pluralForm(getLanguage(), n);
    return tf(
      form === "one"
        ? "windows.sessions.finishCommitsOne"
        : form === "few"
          ? "windows.sessions.finishCommitsFew"
          : "windows.sessions.finishCommitsMany",
      n,
    );
  },
  finishUnpushed: (n: number) => {
    const form = pluralForm(getLanguage(), n);
    return tf(
      form === "one"
        ? "windows.sessions.finishUnpushedOne"
        : form === "few"
          ? "windows.sessions.finishUnpushedFew"
          : "windows.sessions.finishUnpushedMany",
      n,
    );
  },
  get finishSeeChanges() {
    return t("windows.sessions.finishSeeChanges");
  },
  get finishChanges() {
    return t("windows.sessions.finishChanges");
  },
  get finishNoChanges() {
    return t("windows.sessions.finishNoChanges");
  },
  get finishCommit() {
    return t("windows.sessions.finishCommit");
  },
  get finishMessage() {
    return t("windows.sessions.finishMessage");
  },
  get finishCancel() {
    return t("windows.sessions.finishCancel");
  },
  get finishCommitOnly() {
    return t("windows.sessions.finishCommitOnly");
  },
  get finishCommitAndPr() {
    return t("windows.sessions.finishCommitAndPr");
  },
  get finishCommitAndPush() {
    return t("windows.sessions.finishCommitAndPush");
  },
  get finishOpenDraft() {
    return t("windows.sessions.finishOpenDraft");
  },
  get finishPush() {
    return t("windows.sessions.finishPush");
  },
  get finishViewPr() {
    return t("windows.sessions.finishViewPr");
  },
  get finishPushed() {
    return t("windows.sessions.finishPushed");
  },
  get finishPushedNote() {
    return t("windows.sessions.finishPushedNote");
  },
  get finishCommitted() {
    return t("windows.sessions.finishCommitted");
  },
  get finishNewBranch() {
    return t("windows.sessions.finishNewBranch");
  },
  get finishNoBranch() {
    return t("windows.sessions.finishNoBranch");
  },
  get finishSteps() {
    return t("windows.sessions.finishSteps");
  },
  get finishStepPr() {
    return t("windows.sessions.finishStepPr");
  },
  get finishStepChecks() {
    return t("windows.sessions.finishStepChecks");
  },
  get finishStepCleanUp() {
    return t("windows.sessions.finishStepCleanUp");
  },
  get finishMerging() {
    return t("windows.sessions.finishMerging");
  },
  get finishMergingNote() {
    return t("windows.sessions.finishMergingNote");
  },
  get finishSend() {
    return t("windows.sessions.finishSend");
  },
  get finishNotSent() {
    return t("windows.sessions.finishNotSent");
  },
  get finishWaiting() {
    return t("windows.sessions.finishWaiting");
  },
  get finishNoChecks() {
    return t("windows.sessions.finishNoChecks");
  },
  get finishChecksPassed() {
    return t("windows.sessions.finishChecksPassed");
  },
  get finishShowLog() {
    return t("windows.sessions.finishShowLog");
  },
  get finishMergedNote() {
    return t("windows.sessions.finishMergedNote");
  },
  get finishKeep() {
    return t("windows.sessions.finishKeep");
  },
  get finishAllDone() {
    return t("windows.sessions.finishAllDone");
  },
  get finishReadingLog() {
    return t("windows.sessions.finishReadingLog");
  },
  finishChecksOf: (passed: number, of: number) => tf("windows.sessions.finishChecksOf", String(passed), String(of)),
  finishCheckEnded: (check: string, cancelled: boolean) =>
    tf(cancelled ? "windows.sessions.finishCheckCancelled" : "windows.sessions.finishCheckFailed", check),
  finishMoreFailed: (n: number) => tf("windows.sessions.finishMoreFailed", String(n)),
  finishFix: (agent: string) => tf("windows.sessions.finishFix", agent),
  finishLogOf: (check: string) => tf("windows.sessions.finishLogOf", check),
  finishCheckPrompt: (check: string, log: string) =>
    [tf("windows.sessions.finishCheckPrompt", check), log].join("\n\n"),
  finishMerged: (number: number) => tf("windows.sessions.finishMerged", String(number)),
  finishCheckState: (state: FinishCheckState): string => {
    switch (state) {
      case "running":
        return t("windows.sessions.finishStateRunning");
      case "passed":
        return t("windows.sessions.finishStatePassed");
      case "failed":
        return t("windows.sessions.finishStateFailed");
      case "cancelled":
        return t("windows.sessions.finishStateCancelled");
      case "skipped":
        return t("windows.sessions.finishStateSkipped");
    }
  },
  finishPrOpen: (number: number, draft: boolean) =>
    tf(draft ? "windows.sessions.finishDraftOpen" : "windows.sessions.finishPrOpen", String(number)),
  finishPicked: (picked: number, of: number) => tf("windows.sessions.finishPicked", String(picked), String(of)),
  finishLeftOut: (n: number) => tf("windows.sessions.finishLeftOut", String(n)),
  finishStepDone: (step: string) => tf("windows.sessions.finishStepDone", step),
  finishSendTo: (agent: string) => tf("windows.sessions.finishSendTo", agent),
  finishHookPrompt: (output: string) => [t("windows.sessions.finishHookPrompt"), output].join("\n\n"),
  finishProblem: (problem: FinishProblem): string => {
    switch (problem.kind) {
      case "hook":
        return tf("windows.sessions.finishProblemHook", problem.message);
      case "failed":
        return problem.message || t("windows.sessions.finishProblemFailed");
      case "merging":
        return t("windows.sessions.finishMergingNote");
      case "needsBranch":
        return t("windows.sessions.finishProblemBadBranch");
      case "busy":
        return t("windows.sessions.finishProblemBusy");
      case "moved":
        return t("windows.sessions.finishProblemMoved");
      case "working":
        return t("windows.sessions.finishProblemWorking");
      case "emptyMessage":
        return t("windows.sessions.finishProblemEmptyMessage");
      case "nothingPicked":
        return t("windows.sessions.finishProblemNothingPicked");
      case "badBranch":
        return t("windows.sessions.finishProblemBadBranch");
      case "branchTaken":
        return t("windows.sessions.finishProblemBranchTaken");
      case "identity":
        return t("windows.sessions.finishProblemIdentity");
      case "rejected":
        return t("windows.sessions.finishProblemRejected");
      case "defaultBranch":
        return t("windows.sessions.finishProblemDefaultBranch");
      case "noRemote":
        return t("windows.sessions.finishProblemNoRemote");
      case "network":
        return t("windows.sessions.finishProblemNetwork");
      case "signedOut":
        return t("windows.sessions.finishProblemSignedOut");
      case "limited":
        return t("windows.sessions.finishProblemLimited");
      case "notMerged":
        return t("windows.sessions.finishProblemNotMerged");
      case "unsaved":
        return t("notchClaudeSessions.worktreeUnsaved");
      case "noLog":
        return t("windows.sessions.finishProblemNoLog");
    }
  },
  // While you were away (#215).
  get awayTitle() {
    return t("windows.sessions.awayTitle");
  },
  awayFor: (minutes: number) =>
    minutes >= 60
      ? tf("windows.sessions.valueHValueM", Math.floor(minutes / 60), minutes % 60)
      : tf("windows.sessions.awayMinutesFormat", minutes),
  awayFiles: (n: number) => tf("windows.sessions.awayFilesFormat", n),
  /** How long a session has waited on the person, on its row (#231). */
  waitingFor: (minutes: number) =>
    minutes >= 60
      ? tf("windows.sessions.waitingHoursMinutes", Math.floor(minutes / 60), minutes % 60)
      : tf("windows.sessions.waitingMinutes", minutes),
  get contextLabel() {
    return t("windows.sessions.contextLabel");
  },
  context: (percent: number) => tf("windows.sessions.contextFull", percent),
  contextSoon: (agent: string) => tf("windows.sessions.contextSoon", agent),
  compactedAt: (time: string) => tf("windows.sessions.compactedAt", time),
  get stop() {
    return t("windows.sessions.stop");
  },
  get stopHold() {
    return t("windows.sessions.stopHold");
  },
  get stoppedByYou() {
    return t("windows.sessions.stoppedByYou");
  },
  get compact() {
    return t("windows.sessions.compact");
  },
  get compactInstructions() {
    return t("windows.sessions.compactInstructions");
  },
  get stopFailed() {
    return t("windows.sessions.stopFailed");
  },
  get stopInTerminal() {
    return t("windows.sessions.stopInTerminal");
  },
  get reminderStill() {
    return t("windows.sessions.reminderStill");
  },
  reminderTitle: (n: number) => tf("windows.sessions.reminderTitle", n),
  // #410: `openbar notify` and `openbar ask`.
  noticeFrom: (source: string) => tf("windows.sessions.externalNoticeFrom", source),
  questionFrom: (source: string) => tf("windows.sessions.externalQuestionFrom", source),
  get justNow() {
    return t("windows.sessions.externalNow");
  },
  get externalYes() {
    return t("windows.sessions.externalYes");
  },
  get externalNo() {
    return t("windows.sessions.externalNo");
  },
  get externalDismiss() {
    return t("windows.sessions.externalDismiss");
  },
  get externalNotice() {
    return t("windows.sessions.externalNotice");
  },
  get externalQuestion() {
    return t("windows.sessions.externalQuestion");
  },
  // #310: mute or hide a session or a folder.
  get quietMenu() {
    return t("windows.sessions.quietMenu");
  },
  get quietMute() {
    return t("windows.sessions.quietMute");
  },
  get quietUnmute() {
    return t("windows.sessions.quietUnmute");
  },
  get quietHide() {
    return t("windows.sessions.quietHide");
  },
  get quietUnhide() {
    return t("windows.sessions.quietUnhide");
  },
  get quietMuteFolder() {
    return t("windows.sessions.quietMuteFolder");
  },
  get quietUnmuteFolder() {
    return t("windows.sessions.quietUnmuteFolder");
  },
  get quietHideFolder() {
    return t("windows.sessions.quietHideFolder");
  },
  get quietUnhideFolder() {
    return t("windows.sessions.quietUnhideFolder");
  },
  get quietMuted() {
    return t("windows.sessions.quietMuted");
  },
  get quietMutedByFolder() {
    return t("windows.sessions.quietMutedByFolder");
  },
  get quietHidden() {
    return t("windows.sessions.quietHidden");
  },
  get quietShowHidden() {
    return t("windows.sessions.quietShowHidden");
  },
  get quietHideAgain() {
    return t("windows.sessions.quietHideAgain");
  },
  quietHiddenCount: (n: number) => tf("windows.sessions.quietHiddenCount", n),
  // #331: the sessions' own tray icon and its menu.
  get trayName() {
    return t("windows.sessions.trayName");
  },
  /** What waits, as the icon's tooltip and its menu's first line say it. */
  trayWaiting: (n: number) => {
    if (n <= 0) return t("windows.sessions.trayNothingWaiting");
    if (n === 1) return t("windows.sessions.trayOneWaiting");
    const form = pluralForm(getLanguage(), n);
    return tf(
      form === "one"
        ? "windows.sessions.trayWaitingOne"
        : form === "few"
          ? "windows.sessions.trayWaitingFew"
          : "windows.sessions.trayWaitingMany",
      n,
    );
  },
  get trayOpenSessions() {
    return t("windows.sessions.trayOpenSessions");
  },
  get trayOpenAsk() {
    return t("windows.sessions.trayOpenAsk");
  },
  get traySettings() {
    return t("windows.sessions.traySettings");
  },
  // #269: every waiting ask in one queue.
  queueTitle: (n: number) => tf("windows.sessions.queueTitle", n),
  get allowAll() {
    return t("windows.sessions.allowAll");
  },
  get allowAllHelp() {
    return t("windows.sessions.allowAllHelp");
  },
  queueHeldBack: (n: number) => tf("windows.sessions.queueHeldBack", n),
  get queueReview() {
    return t("windows.sessions.queueReview");
  },
  get queueOpenHelp() {
    return t("windows.sessions.queueOpenHelp");
  },
  /** Why Allow all leaves an ask out, in a word or three; nothing for a safe one. */
  risk(risk: PermissionRisk | undefined): string | null {
    switch (risk) {
      case "safe":
        return null;
      case undefined:
      case "unassessed":
        return t("windows.sessions.riskUnassessed");
      case "rule":
        return t("windows.sessions.riskRule");
      case "deletes":
        return t("windows.sessions.riskDeletes");
      case "outside":
        return t("windows.sessions.riskOutside");
      case "network":
        return t("windows.sessions.riskNetwork");
      case "system":
        return t("windows.sessions.riskSystem");
      case "runsCode":
        return t("windows.sessions.riskRunsCode");
      default:
        return t("windows.sessions.riskUnfamiliar");
    }
  },
  // #234: sessions in their agent's no-ask mode.
  get autoMark() {
    return t("windows.sessions.autoMark");
  },
  autoMarkHelp: (provider: string) =>
    provider === "codex" ? t("windows.sessions.autoMarkHelpCodex") : t("windows.sessions.autoMarkHelpClaude"),
  get letThroughTitle() {
    return t("windows.sessions.letThroughTitle");
  },
  get letThroughAlways() {
    return t("windows.sessions.letThroughAlways");
  },
  moreLetThrough: (n: number) => tf("windows.sessions.moreLetThrough", n),
  // #513: approval rules.
  get makeRule() {
    return t("windows.sessions.makeRule");
  },
  get rulesTitle() {
    return t("windows.sessions.rulesTitle");
  },
  allowedByRule: (rule: string) => tf("windows.sessions.allowedByRule", rule),
  deniedByRule: (rule: string) => tf("windows.sessions.deniedByRule", rule),
  get awayWaiting() {
    return t("windows.sessions.awayWaiting");
  },
  /** A turn that ended on a question to the person (#658). */
  get asksYou() {
    return t("windows.sessions.asksYou");
  },
  get awayError() {
    return t("windows.sessions.awayError");
  },
  get awayLimited() {
    return t("windows.sessions.awayLimited");
  },
  get awayFinished() {
    return t("windows.sessions.awayFinished");
  },
  get awayWorking() {
    return t("windows.sessions.awayWorking");
  },
  get awayClose() {
    return t("windows.sessions.awayClose");
  },
} as const;
