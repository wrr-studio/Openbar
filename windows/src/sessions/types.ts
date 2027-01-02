// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// What the Rust sessions service sends the island (event "sessions://snapshot").
// Times are epoch seconds. Text a session wrote is absent unless previews
// are on; a permission's detail and questions are always present. A session's
// `chat` comes only while a page (the island or the panel) has that session
// open (sessions_focus).

import type { Mark } from "../screenshot-preview/marks";

export type Phase =
  "generating" | "runningTool" | "waitingPermission" | "waitingInput" | "background" | "limited" | "finished" | "idle";

/** A turn the plan's usage limit stopped, as the agent recorded it (seconds). */
export interface LimitStop {
  at: number;
  /** When the limit lifts, when the agent said; otherwise the limits reading tells. */
  resetsAt?: number;
  kind?: "session" | "weekly" | "other";
}

/** A continue after the limit resets (limit_resume.rs, seconds). */
export interface AutoContinue {
  state: "scheduled" | "sending" | "continued" | "gaveUp" | "failed";
  resetsAt: number;
  /** A minute after the reset. */
  dueAt: number;
  /** The page's switch. */
  on: boolean;
  sentAt?: number;
  /** Sent well after its time: the computer slept through the reset. */
  late?: boolean;
  /** Why it failed, as the reply path said. */
  reason?: string;
}

export type HostKind =
  | "windowsTerminal"
  | "vscode"
  | "jetbrains"
  | "conhost"
  | "wezterm"
  | "tmux"
  | "zellij"
  | "herdr"
  | "kitty"
  | "alacritty"
  | "warp"
  | "linuxTab"
  | "orca"
  | "orcaChat"
  | "app"
  | "background"
  | "remote"
  | "unknown";

export interface ToolUse {
  id: string;
  name: string;
  summary?: string;
  started: number;
  finished?: number;
  failed: boolean;
}

export interface QuestionOption {
  label: string;
  description?: string;
  preview?: string;
}

export interface Question {
  question: string;
  header?: string;
  options: QuestionOption[];
  multiSelect: boolean;
}

/** One line of a file change's diff (ClaudeFileDiff.Line). */
export interface DiffLine {
  kind: "context" | "added" | "removed" | "gap";
  text: string;
  /** In the file: the new number, or the old one for a removed line. */
  number?: number;
  /** What a gap leaves out of the file as read; absent with no file behind it. */
  gap?: DiffGap;
}

/** The unchanged lines a gap leaves out (file_diff.rs Gap). */
export interface DiffGap {
  /** top opens upward from the first change, bottom downward from the last. */
  edge: "top" | "middle" | "bottom";
  /** How many lines it leaves out. */
  count: number;
  /** Kept from its start, right below the lines above it. */
  head: DiffLine[];
  /** Kept from its end, right above the lines below it. */
  tail: DiffLine[];
}

/** What a file change would do to one file (file_diff.rs). */
export interface FileDiff {
  path: string;
  change: "update" | "add" | "delete" | "replace";
  places?: number;
  everyMatch: boolean;
  /** Set for a notebook cell, empty when the edit names none. */
  cell?: string;
  movedTo?: string;
  added: number;
  removed: number;
  lines: DiffLine[];
  /** Lines past the limit, left out. */
  hidden: number;
}

export interface CommandMetadata {
  revision: string;
  complete: boolean;
  truncated: boolean;
  remaining: number | null;
  requiresInspection: boolean;
  available: boolean;
}
export interface CommandInspection {
  revision: string;
  token: string;
  text: string;
}

export interface Permission {
  requestId: string;
  tool: string;
  summary?: string;
  detail: string;
  command?: CommandMetadata | null;
  offersAlways: boolean;
  since: number;
  questions: Question[];
  /** A file change's diff, per file; empty for anything else. */
  diffs?: FileDiff[];
  /** For a plan, the modes it can be approved into, the one a plain approval picks first. */
  planModes?: PlanMode[];
  fitsOnALine: boolean;
  /** What it looks like it does, for the queue's Allow all (#269); only "safe" joins it. */
  risk?: PermissionRisk;
}

/** Why an ask stays out of Allow all, or "safe" (sessions/risk.rs). */
export type PermissionRisk =
  "safe" | "unassessed" | "rule" | "deletes" | "outside" | "network" | "system" | "runsCode" | "unfamiliar";

/** A mode a plan is approved into, by the name Claude Code takes (ClaudePlanMode). */
export type PlanMode = "bypassPermissions" | "auto" | "acceptEdits" | "default";

export interface Subagent {
  id: string;
  type: string;
  description?: string;
  started: number;
  finished?: number;
  /** The agent definition's `color:`, for its Clawd's shell. */
  color?: string;
}

export interface Tasks {
  done: number;
  total: number;
  current?: string;
  /** The list itself, in the agent's order (with previews on). */
  items?: TaskItem[];
}

export interface EditStats {
  added: number;
  removed: number;
  /** When each file it changed was last changed, oldest first. */
  touched: number[];
}

/** What kind of check a shell command ran (#404). */
export type CheckKind = "test" | "build" | "lint" | "typecheck" | "format";
export type CheckOutcome = "passed" | "failed" | "unknown" | "running";

export interface HandoffFile {
  /** Relative to the session's folder; only with previews on. */
  path?: string;
  added: number;
  removed: number;
}

export interface HandoffCheck {
  kind: CheckKind;
  /** The command's first line; only with previews on. */
  label?: string;
  outcome: CheckOutcome;
  exitCode?: number;
}

export interface HandoffOpen {
  source: "task" | "check" | "reply";
  /** What is open, in the agent's words; only with previews on. */
  text?: string;
}

/** What one turn left behind: what it changed, what it checked and what is still open (#404). */
export interface Handoff {
  changed: HandoffFile[];
  changedCount: number;
  added: number;
  removed: number;
  checks: HandoffCheck[];
  open: HandoffOpen[];
  openCount: number;
  /** False with previews off, when the last reply was not read for open items. */
  replyRead: boolean;
  /** The turn's changes as diffs, with previews on. */
  diffs?: FileDiff[];
}

export interface TaskItem {
  title: string;
  state: "done" | "current" | "pending";
  /** The teammate that took it, in an agent team (#311). */
  owner?: string;
}

/** A Claude Code agent team this session leads (#311). Only teams with at
 *  least one teammate are sent; every session with teams on has one. */
export interface Team {
  name: string;
  members: Teammate[];
}

/** How far a teammate is: on a turn, resting, held on the person, stopped
 *  by an error, or gone after agreeing to shut down. */
export type TeammateState = "working" | "idle" | "waiting" | "failed" | "shutDown";

export interface Teammate {
  name: string;
  /** The agent it was spawned as: general-purpose, or a custom one. */
  agentType: string;
  /** Claude Code's color for it, as in an agent definition's `color:`. */
  color?: string;
  /** A pane of its own (tmux or iTerm2), or none: inside the lead. */
  pane?: "tmux" | "iterm2";
  state: TeammateState;
  /** Since when it has been in that state. */
  since: number;
  /** The subject of the task it owns and is on. */
  task?: string;
  /** The tool it asks the person about, while waiting. */
  asks?: string;
  /** What its last tool call was, for a teammate on a team without tasks. */
  activity?: string;
  /** The held ask it waits on, when the island can answer it. */
  requestId?: string;
}

export interface Tokens {
  input: number;
  cacheWrite: number;
  cacheRead: number;
  output: number;
}

export interface ChatMessage {
  id: number;
  role: "user" | "assistant";
  text: string;
  images?: string[];
  at: number;
  endsTurn: boolean;
}

export type Provider =
  | "claude"
  | "codex"
  | "gemini"
  | "copilot"
  | "opencode"
  | "cursor"
  | "pi"
  | "vibe"
  | "devin"
  | "antigravity"
  | "grok"
  | "zcode"
  /** Nous Research's Hermes Agent, heard through shell hooks its gateway runs (#244). */
  | "hermes"
  /** Alibaba's Qwen Code, heard through hooks in its settings, whose permission hook the island holds (#239). */
  | "qwen"
  /** Factory's Droid, heard through hooks in ~/.factory; its prompts take the island's keys (#242). */
  | "droid"
  /** Cline (its VS Code extension and its CLI), read from its own session store; nothing is installed into it (#241). */
  | "cline"
  /** Moonshot AI's Kimi Code (kimi, kimi web and its app), heard through hooks in its config.toml; its terminal takes the island's keys, its server its answers (#240). */
  | "kimi"
  /** Amazon's Kiro CLI, heard through hooks in ~/.kiro/hooks; it asks in its own terminal (#238). */
  | "kiro"
  /** OpenClaw, the personal agent (openclaw tui, its Control UI and chat apps), heard through a plugin of the island's own in its gateway, which answers its approvals and takes replies (#316). */
  | "openclaw"
  /** Block's Goose (its CLI, its desktop app and goose acp), read from its own session store; nothing is installed into it, its CLI takes the island's keys (#313). */
  | "goose"
  /** Aider, read from its process, its terminal and its chat history; nothing is installed into it (#314). */
  | "aider"
  /** Sourcegraph's Amp (amp and the runners that serve its web and app threads), heard through a plugin of the island's own in its plugins folder, which takes replies; its approvals are answered in Amp (#312). */
  | "amp"
  /** DeepSeek Harness (dsh web, its Desktop app, dsh headless and dsh acp), heard through a plugin of the island's own that every dsh profile loads; it answers its approvals and questions, racing the Web UI's card, and takes replies (#321). */
  | "deepseek"
  /** Tencent's CodeBuddy (codebuddy and the CodeBuddy IDE's agent), heard through hooks in its settings, whose permission hook the island holds; its questions and plans take keys in its terminal (#319). */
  | "codebuddy"
  /** Command Code (cmd, commandcode), heard through a mod of the island's own in its mods folder, which every session loads; it holds its approvals and questions for the island before Command Code asks in its own dialog, and takes replies (#324). */
  | "commandcode"
  /** MiniMax Code CLI (mcode), heard through hooks in MiniMax's hooks.json, whose permission hook the island holds for a few seconds; its own dialogs take keys in its terminal (#320). */
  | "minimax"
  /** Xiaomi's MiMo Code (mimo) and the Xiaomi MiMo app, whose engine it is, heard through a plugin of the island's own in its plugins folder, as OpenCode's; it answers its permissions and questions, racing MiMo's own dialog, and takes replies (#322). */
  | "mimo"
  /** Oh My Pi (omp), a fork of Pi, heard through an extension of the island's own in its extensions folder; it hands Oh My Pi's approvals, plan reviews and questions to the island while Oh My Pi asks in its own dialog, and takes replies (#323). */
  | "ohmypi"
  /** Alibaba's Qoder (qodercli and the Qoder IDE's agent), heard through hooks in ~/.qoder/settings.json, whose permission hook the island answers while Qoder's own dialog is up, as Claude Code's (#318). */
  | "qoder"
  /** Kilo Code (kilo, Kilo Desktop, and its VS Code and JetBrains extensions, whose engine is that CLI), heard through a plugin of the island's own, as OpenCode's; it answers its permissions, questions and plans, racing Kilo's own dialog, and takes replies (#315). */
  | "kilo"
  /** ByteDance's TRAE IDE, its SOLO mode and Agent window, heard through hooks in ~/.trae/hooks.json once global hooks are on in Trae; it asks in its own window, so the island shows the session waiting there (#317). */
  | "trae"
  /** TRAE CLI 2.0 (traecli), heard through hooks in ~/.trae/cli/hooks.json once trusted; its permission hook holds a request for the island before its own dialog shows (#317). */
  | "traecli"
  /** A tool with Claude Code style hooks added on the Hooks page (#236): never one of the named agents. */
  | "custom";

/** Every agent, in the order the strip and lists take them. */
export const PROVIDERS: readonly Provider[] = [
  "claude",
  "codex",
  "gemini",
  "copilot",
  "opencode",
  "cursor",
  "pi",
  "vibe",
  "devin",
  "antigravity",
  "grok",
  "zcode",
  "hermes",
  "qwen",
  "droid",
  "cline",
  "kimi",
  "kiro",
  "openclaw",
  "goose",
  "aider",
  "amp",
  "deepseek",
  "codebuddy",
  "commandcode",
  "minimax",
  "mimo",
  "ohmypi",
  "qoder",
  "kilo",
  "trae",
  "traecli",
];

/** The agents that report through the island's hooks or plugin
 * (sessions/hook_agents.rs, docs/more-session-agents.md). */
export const HOOK_AGENTS = [
  "gemini",
  "copilot",
  "opencode",
  "cursor",
  "pi",
  "vibe",
  "devin",
  "antigravity",
  "grok",
  "zcode",
  "hermes",
  "qwen",
  "droid",
  "cline",
  "kimi",
  "kiro",
  "openclaw",
  "goose",
  "aider",
  "amp",
  "deepseek",
  "codebuddy",
  "commandcode",
  "minimax",
  "mimo",
  "ohmypi",
  "qoder",
  "kilo",
  "trae",
  "traecli",
] as const;
export type HookAgent = (typeof HOOK_AGENTS)[number];

/** The agent's name where room is short, as New session's picker. */
export const SHORT_NAMES: Readonly<Record<Provider, string>> = {
  claude: "Claude",
  codex: "Codex",
  gemini: "Gemini",
  copilot: "Copilot",
  opencode: "OpenCode",
  cursor: "Cursor",
  pi: "Pi",
  vibe: "Vibe",
  devin: "Devin",
  antigravity: "Antigravity",
  grok: "Grok",
  zcode: "ZCode",
  hermes: "Hermes",
  qwen: "Qwen",
  droid: "Droid",
  cline: "Cline",
  kimi: "Kimi",
  kiro: "Kiro",
  openclaw: "OpenClaw",
  goose: "Goose",
  aider: "Aider",
  amp: "Amp",
  deepseek: "DeepSeek",
  codebuddy: "CodeBuddy",
  commandcode: "Command Code",
  minimax: "MiniMax",
  mimo: "MiMo",
  ohmypi: "Oh My Pi",
  qoder: "Qoder",
  kilo: "Kilo",
  trae: "Trae",
  traecli: "Trae CLI",
  custom: "Other tool",
};

export const isHookAgent = (provider: Provider): provider is HookAgent =>
  (HOOK_AGENTS as readonly string[]).includes(provider);

/**
 * The agents whose own releases take no answer from outside, so the island
 * never answers their requests (sessions::hook_agents::answers_permissions,
 * #417): Cursor keeps its approvals, Pi asks none of its own, Mistral Vibe's
 * and Devin CLI's hooks can't approve, Google Antigravity's would have to
 * hold every call, Amp asks nothing, and TRAE IDE asks in its own window.
 */
export const NEVER_ANSWERED: readonly HookAgent[] = ["cursor", "pi", "vibe", "devin", "antigravity", "amp", "trae"];

/** What the island calls each agent; product names, the same in every language. */
/** The Allow all click an allow comes with, and the name its row showed (#281). */
export interface BatchClick {
  id: string;
  session: string;
}

/** One ask the queue's Allow all answered, as the app keeps it (#281). */
export interface BatchApproval {
  /** The click it came with; the asks of one click share it. */
  batch: string;
  /** Seconds since 1970. */
  at: number;
  sessionId: string;
  session: string;
  project: string;
  /** The agent, as a provider id. */
  agent: string;
  tool: string;
  /** The whole command, path or arguments. */
  detail: string;
  /** The files a change touches, when it names them. */
  paths?: string[];
}

export const PROVIDER_NAMES: Readonly<Record<Provider, string>> = {
  claude: "Claude Code",
  codex: "Codex",
  gemini: "Gemini CLI",
  copilot: "Copilot CLI",
  opencode: "OpenCode",
  cursor: "Cursor",
  pi: "Pi",
  vibe: "Mistral Vibe",
  devin: "Devin CLI",
  antigravity: "Google Antigravity",
  grok: "Grok CLI",
  zcode: "ZCode",
  hermes: "Hermes",
  qwen: "Qwen Code",
  droid: "Factory Droid",
  cline: "Cline",
  kimi: "Kimi Code",
  kiro: "Kiro CLI",
  openclaw: "OpenClaw",
  goose: "Goose",
  aider: "Aider",
  amp: "Amp",
  deepseek: "DeepSeek Harness",
  codebuddy: "CodeBuddy",
  commandcode: "Command Code",
  minimax: "MiniMax Code CLI",
  mimo: "MiMo Code",
  ohmypi: "Oh My Pi",
  qoder: "Qoder",
  kilo: "Kilo Code",
  trae: "Trae",
  traecli: "Trae CLI",
  custom: "Other tool",
};

/** The tokens in a session's context against what it compacts at (#308). */
export interface ContextUse {
  used: number;
  /** The model's context window. */
  window?: number;
  /** Where the agent last compacted by itself. */
  compactAt?: number;
  /** What `used` is measured against: where it compacts, else the window. */
  limit?: number;
  /** When the conversation was last compacted. */
  compactedAt?: number;
}

export interface Session {
  id: string;
  /** Claude Code or Codex: each has its own figure and channel. */
  provider: Provider;
  pid: number;
  cwd: string;
  project: string;
  name: string;
  nameSource?: string;
  branch?: string;
  model?: string;
  modelName?: string;
  /** The reasoning level the agent reports: low, medium, high, xhigh, max. */
  effort?: string;
  host: HostKind;
  acceptsReplies: boolean;
  /** The app holding the session as the person knows it, like "WezTerm" or "Git Bash". */
  hostName?: string;
  /** The SSH alias of the host it runs on, for a session on another machine. */
  remote?: string;
  /** Its folder as Windows names it, for one in WSL working on a Windows drive (#657). */
  windowsFolder?: string;
  phase: Phase;
  phaseSince: number;
  /**
   * When the island first saw a wait already under way, as after it restarts
   * or an SSH host comes back; `phaseSince` says when the wait began.
   * Reminders count from here.
   */
  waitSeen?: number;
  turnStarted?: number;
  /** Agent-reported creation and terminal turn facts, independent of UI acknowledgement. */
  startedAt?: number;
  turnEndedAt?: number;
  turnCompleted?: boolean;
  lastActive?: number;
  /** When its page was last opened (or a reply or decision sent), by the service. */
  lookedAt?: number;
  waitingFor?: string;
  currentTool?: ToolUse;
  permission?: Permission;
  /** Asks waiting behind `permission`, oldest first (#269). */
  laterAsks?: Permission[];
  /** A file change only the agent can answer, shown above "answer it there". */
  waitingDiffs?: FileDiff[];
  timeline: ToolUse[];
  subagents: Subagent[];
  tasks?: Tasks;
  /** The agent team it leads, with its teammates (#311). */
  team?: Team;
  /** Lines and files it changed so far (#215). */
  edits?: EditStats;
  /** What its last turn changed, checked and left open (#404). */
  handoff?: Handoff;
  /** The same across the whole session, for the enlarged page. */
  sessionHandoff?: Handoff;
  /** When its last turn stopped on an error. */
  failedAt?: number;
  tokens: Tokens;
  cost: number;
  /** How full its context is, where the agent says (#308). */
  context?: ContextUse;
  /** The island can stop its turn, or compact its conversation (#309). */
  canStop?: boolean;
  canCompact?: boolean;
  /** When the person stopped its turn from the island, until its next turn. */
  stoppedAt?: number;
  title?: string;
  lastText?: string;
  /** What the turn that ended did and wants, in one sentence (#658). */
  sentence?: Sentence;
  /** That turn ended on a question to the person. */
  asks?: boolean;
  /** One the agent marked: it can't go on without the answer. */
  needsAnswer?: boolean;
  hooked: boolean;
  /** The conversation; empty unless a page has the session open (sessions_focus). */
  chat: ChatMessage[];
  backgroundLabel?: string;
  services: number;
  /** Commands it left running, with their ports, read from its processes (#440). */
  running?: RunningTask[];
  /** When its agent exited, for a session kept listed while what it left runs (#440). */
  ended?: number;
  /** Set for a whole session running in the background, with no terminal. */
  background?: BackgroundDetails;
  /** Why the session stopped, while `phase` is "limited". */
  limitStop?: LimitStop;
  /** Continue after the limit resets (#511), while one is planned or just went. */
  autoContinue?: AutoContinue;
  /** The config folder of the Claude Code account it runs under, on this PC (#216). */
  account?: string;
  /** That account's identity, as the limits name it. */
  accountId?: string;
  /** That account's name, only while sessions of more than one account are listed. */
  accountLabel?: string;
  /** For a session heard through the hooks of a config folder or tool added on
   * the Hooks page, that folder's tag or the tool's id (#236): a Codex session
   * from a second Codex home, not Codex's server. */
  via?: string;
  /** It runs in its agent's no-ask mode: bypass permissions, Codex with approvals off (#234). */
  autoMode?: boolean;
  /** The Claude app runs it, in its Code tab or Cowork, not a terminal (#246). */
  origin?: SessionOrigin;
  /** The editor whose own panel runs it ("VS Code"): Cline's extension, which asks and takes replies there (#241). */
  editor?: string;
  /** Its agent's own local server holds it and takes the island's answers and replies: `kimi web` and the Kimi Code app (#240). */
  served?: boolean;
  /** The agent's own page in the browser, where Open takes the person: `dsh web`'s (#321). */
  page?: string;
  /** Muted or hidden by the person, one session or its folder (#310). */
  quiet?: { mode: "mute" | "hide"; byFolder: boolean };
  /** Permissions the island allowed without asking, newest last (#234). */
  letThrough?: LetThrough[];
  /** Requests answered from the phone, newest last (#214). */
  phoneAnswers?: PhoneAnswer[];
}

/** One permission the island allowed without asking (#234; sessions/auto_mode.rs). */
/** A request answered from the phone (#214; phone/answers.rs). */
export interface PhoneAnswer {
  id: string;
  tool: string;
  summary?: string;
  at: number;
  verdict: "allowed" | "always" | "denied" | "planApproved" | "keptPlanning" | "answered" | "skipped";
}

export interface LetThrough {
  id: string;
  tool: string;
  summary?: string;
  at: number;
  reason: "autoMode" | "alwaysProceed" | "rule";
  /** The pattern of the approval rule that answered it (#513; sessions/rules.rs). */
  rule?: string;
  /** The rule denied it rather than let it through. */
  denied?: boolean;
}

/** A Claude Code account: a config folder with its own sign-in (#216; hooks/mod.rs AccountStatus). */
export interface ClaudeAccount {
  id: string;
  path: string;
  name: string;
  named: boolean;
  manual: boolean;
  hidden: boolean;
  hooks: "installed" | "outdated" | "missing" | "unreadable";
}

export type BackgroundState = "working" | "blocked" | "done" | "failed" | "stopped";

export interface BackgroundDetails {
  job: string;
  state?: BackgroundState;
  /** Its process is gone; Open brings it back. */
  ended: boolean;
  configHome?: string;
}

/** A folder Claude Code has worked in, to start a new session there. */
export interface RecentFolder {
  path: string;
  name: string;
  configHome?: string;
  used?: number;
}

/** One sentence for a turn that ended (#658; sessions/sentence.rs). */
export interface Sentence {
  /** What was done. */
  said?: string;
  /** What the session wants from the person. */
  ask?: string;
  /** The agent's own line, Claude Code's recap, or worked out from the reply. */
  source: "agent" | "recap" | "reply";
  /** It is the whole reply, which isn't shown again below it. */
  whole?: boolean;
  /** The agent's own lines as they stand in the reply, left out of it there. */
  lines?: string[];
}

export interface Counts {
  /** Finished on a question to the person (#658), not among `finished`; absent from an older service. */
  asking?: number;
  working: number;
  /** Of `working`, the Codex ones. */
  workingCodex: number;
  /** Of `working`, each hook agent's; absent from an older service. */
  workingGemini?: number;
  workingCopilot?: number;
  workingOpencode?: number;
  workingCursor?: number;
  workingPi?: number;
  workingVibe?: number;
  workingDevin?: number;
  workingAntigravity?: number;
  workingGrok?: number;
  workingZcode?: number;
  workingHermes?: number;
  workingQwen?: number;
  workingDroid?: number;
  workingCline?: number;
  workingKimi?: number;
  workingKiro?: number;
  workingOpenclaw?: number;
  workingGoose?: number;
  workingAider?: number;
  workingAmp?: number;
  workingDeepseek?: number;
  workingCodebuddy?: number;
  workingCommandcode?: number;
  workingMinimax?: number;
  workingMimo?: number;
  workingOhmypi?: number;
  workingQoder?: number;
  workingKilo?: number;
  workingTrae?: number;
  workingTraecli?: number;
  /** Of `working`, the tools added on the Hooks page (#236). */
  workingCustom?: number;
  waiting: number;
  /** Stopped by the plan's usage limit; absent from an older service. */
  limited?: number;
  /** Open items the finished sessions' last turns left (#404); counted in the island. */
  open?: number;
  finished: number;
  /** Sessions to start later, waiting or missed (#512); counted in the island. */
  scheduled?: number;
}

/** What New session starts with (scheduled.rs StartRequest). */
export interface StartRequest {
  folder: string;
  configHome: string | null;
  prompt: string;
  background: boolean;
  agent: Provider;
  model: string | null;
  effort: string | null;
  /** In the folder even while another agent uses it (#686). */
  sameFolder: boolean;
  safeCommands: string[];
}

/** A session to start later (#512; scheduled.rs ScheduledStart). Times in seconds. */
export interface ScheduledStart {
  id: string;
  at: number;
  /** Picked as "when my limit resets". */
  limitReset: boolean;
  request: StartRequest;
  project: string;
  created: number;
  /**
   * missed: its time passed while Openbar was closed or the computer slept.
   * settingUp, setupFailed: the setup command of its new worktree (#639).
   */
  state: "waiting" | "missed" | "starting" | "failed" | "settingUp" | "setupFailed";
  reason?: string;
  setup?: WorktreeSetup;
}

/** A worktree made for a session that hasn't started in it yet (#639; scheduled.rs Setup). */
export interface WorktreeSetup {
  worktree: string;
  name: string;
  command: string;
  /** The first files copied into it, and how many in all. */
  copied: string[];
  copiedCount: number;
  missed: string[];
  /** When the command started, in seconds, and the last of what it printed. */
  began: number;
  output: string;
  code?: number | null;
}

/** What new worktrees of a repository get (#639; worktree_setup.rs Overview). */
export interface WorktreeSetupOverview {
  root: string;
  /** The patterns in the repository's `.worktreeinclude`. */
  shared: string[];
  /** The person's own. */
  copy: string[];
  /** Ignored `.env` files found that nothing brings yet. */
  suggested: string[];
  /** What a worktree made now would get. */
  files: string[];
  command: string;
  commands: { command: string; source: string }[];
  /** A WorktreeCreate hook makes Claude Code's worktrees here. */
  claudeHook: boolean;
}

/** A prompt queued for when a session's turn ends (#512; scheduled.rs QueuedPrompt). */
export interface QueuedPrompt {
  id: string;
  session: string;
  text: string;
  created: number;
  provider: string;
  project: string;
  name: string;
  /** unsent: its session ended, or the reply couldn't reach it. */
  state: "waiting" | "sending" | "unsent";
  reason?: string;
}

/** Whether New session has an agent to start: Claude Code, Codex, or any other found here. */
export const startsSessions = (s: Pick<Snapshot, "canStart" | "canStartCodex" | "startableAgents">): boolean =>
  s.canStart === true || s.canStartCodex === true || (s.startableAgents?.length ?? 0) > 0;

export interface Snapshot {
  sessions: Session[];
  counts: Counts;
  previews: boolean;
  /** Claude Code is installed, so the island can start sessions in a terminal. */
  canStart?: boolean;
  /** Its Agent View is on, so it can run them in the background too. */
  backgroundAvailable?: boolean;
  /** Codex is installed, so New session can start it too. */
  canStartCodex?: boolean;
  /** Gemini CLI, Copilot CLI, OpenCode and cursor-agent found on this PC, which New session starts in a console. */
  startableAgents?: HookAgent[];
  hooksInstalled: boolean;
  /** The agent teams sessions lead, by session id (#311); joined to the sessions on arrival. */
  teams?: Record<string, Team>;
  /** Sessions to start later (#512), in the order they were made. */
  scheduled?: ScheduledStart[];
  /** Prompts queued for a turn's end, and those left unsent (#512). */
  queued?: QueuedPrompt[];
}

export type SessionEvent =
  | { kind: "needsPermission"; id: string; tool: string }
  | { kind: "needsInput"; id: string }
  | { kind: "finished"; id: string; duration?: number };

export type Decision = "allow" | "always" | "deny";

/** Why a reply didn't go. The tab ones typed nothing into a tab that
 * couldn't be told apart for sure (#325, #540), and say why. */
/** "asked" and "notReturned": the words went in but weren't sent, so they sit in its prompt (#497). */
export type ReplyFailure =
  | "waiting"
  | "asked"
  | "notReturned"
  | "unreachable"
  | "noBridge"
  | "tabNotShown"
  | "tabSeveral"
  | "tabTaken"
  | "wslTabNotFound"
  | "detached";

/** A reply whose words went in but weren't sent: its field empties, so they don't go in twice (#497). */
export const leftTyped = (failure: ReplyFailure | null): boolean => failure === "asked" || failure === "notReturned";

export interface ReplyAttachment {
  path: string;
  preview: string;
  /** What it was before the marks on it, so they can be changed (#659). */
  drawn?: { source: string; marks: Mark[] };
}

/** A picture the agent made in a turn (#659). */
export interface TurnPicture {
  path: string;
  name: string;
}

export const isWorking = (p: Phase) => p === "generating" || p === "runningTool";
export const isActive = (p: Phase) => isWorking(p) || p === "background";
export const isWaiting = (p: Phase) => p === "waitingPermission" || p === "waitingInput";

/** A model a new session can start with; `id` null keeps the agent's own
 * default, which `detail` names when it can be told. */
export interface NewSessionModel {
  id: string | null;
  name: string;
  detail: string | null;
  /** How hard the model can think (#289), in the agent's order; none when it
   * takes no effort or the agent doesn't say. */
  efforts?: NewSessionEffort[];
  /** The level it starts at when none is picked: what the agent's settings
   * say, else the model's own default. */
  defaultEffort?: string | null;
}

/** A reasoning effort a model takes, under the agent's own name, with what the
 * agent marks it with ("Recommended", a usage warning, its default). */
export interface NewSessionEffort {
  id: string;
  name: string;
  detail: string | null;
}

export interface NewSessionModels {
  claude: NewSessionModel[];
  codex: NewSessionModel[];
  /** Grok CLI's, which it tells itself, a moment later (#602). */
  grok?: NewSessionModel[];
}

/** How many of one agent's sessions work: Claude's are the ones no other agent claims. */
export function workingOf(counts: Counts, provider: Provider): number {
  const total = Math.max(0, counts.working);
  const others: Record<Exclude<Provider, "claude">, number> = {
    codex: counts.workingCodex,
    gemini: counts.workingGemini ?? 0,
    copilot: counts.workingCopilot ?? 0,
    opencode: counts.workingOpencode ?? 0,
    cursor: counts.workingCursor ?? 0,
    pi: counts.workingPi ?? 0,
    vibe: counts.workingVibe ?? 0,
    devin: counts.workingDevin ?? 0,
    antigravity: counts.workingAntigravity ?? 0,
    grok: counts.workingGrok ?? 0,
    zcode: counts.workingZcode ?? 0,
    hermes: counts.workingHermes ?? 0,
    qwen: counts.workingQwen ?? 0,
    droid: counts.workingDroid ?? 0,
    cline: counts.workingCline ?? 0,
    kimi: counts.workingKimi ?? 0,
    kiro: counts.workingKiro ?? 0,
    openclaw: counts.workingOpenclaw ?? 0,
    goose: counts.workingGoose ?? 0,
    aider: counts.workingAider ?? 0,
    amp: counts.workingAmp ?? 0,
    deepseek: counts.workingDeepseek ?? 0,
    codebuddy: counts.workingCodebuddy ?? 0,
    commandcode: counts.workingCommandcode ?? 0,
    minimax: counts.workingMinimax ?? 0,
    mimo: counts.workingMimo ?? 0,
    ohmypi: counts.workingOhmypi ?? 0,
    qoder: counts.workingQoder ?? 0,
    kilo: counts.workingKilo ?? 0,
    trae: counts.workingTrae ?? 0,
    traecli: counts.workingTraecli ?? 0,
    custom: counts.workingCustom ?? 0,
  };
  if (provider === "claude") {
    return Math.max(0, total - Object.values(others).reduce((sum, n) => sum + Math.max(0, n), 0));
  }
  return Math.min(Math.max(0, others[provider]), total);
}

/** What a folder is to a session about to start there (apart.rs FolderUse). */
export interface FolderUse {
  repository: boolean;
  /** The agent that uses its checkout: a new session gets a worktree of its own. */
  agent?: Provider;
}

/** How removing a session or its worktree went. */
export type WorktreeRemoval = { kind: "done" } | { kind: "unsaved" } | { kind: "failed"; message: string };

/** Codex heard through its app-server, which the island answers and replies
 * through; a Codex session heard through hooks is not (#236). */
export const codexServer = (session: Pick<Session, "provider" | "via">): boolean =>
  session.provider === "codex" && !session.via;

/** Where a Claude session runs when not in a terminal (#246). */
export type SessionOrigin = "desktop" | "cowork";

/** The Claude app's name, the same in every language. */
export const CLAUDE_DESKTOP = "Claude Desktop";

/** A command a session left running, such as a dev server (#440). */
export interface RunningTask {
  /** Its shell's pid and start, which Stop names it by. */
  id: string;
  /** The program that runs, shortened: `npm run dev`. */
  command: string;
  /** The TCP ports it or its children listen on, lowest first. */
  ports?: number[];
  /** When its shell started, epoch seconds. */
  started: number;
  /** Found by the session's folder and start, not under its agent (`nohup`): no Stop. */
  guess?: boolean;
}
