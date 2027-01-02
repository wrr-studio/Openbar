// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The person's preferences as every window sees them. The Rust side keeps
// only what was changed (prefs.rs); the defaults live here, so a value never
// set follows the defaults if they ever change.

import { invoke } from "@tauri-apps/api/core";
import { DEFAULT_SOUND_PREFS, resolveSessionSounds, type SessionSoundPrefs } from "../sessions/soundPreferences";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";
import { MODULES, type ModuleId } from "../island/modules";
import {
  CLIPBOARD_LIMITS,
  CLIPBOARD_RETENTION_DAYS,
  DEFAULT_SETTINGS,
  SIDE_FIGURES,
  SIDE_NOTICES,
  type IslandSettings,
  type QuickButton,
} from "../island/settings";
import { inTauri } from "./bridge";
import { FESTIVE_MODES } from "../festive/season";
import type { ContainerTarget } from "../sessions/containers";
import type { WslTarget } from "../sessions/wsl";
import { approvalRules, SUGGESTED_RULES, type ApprovalRule } from "../sessions/approvalRules";
import { constrainIslandPosition } from "../island/placement";
import { MONITOR_METRICS, type MonitorMetric } from "../system/types";
import { CONTROL_ITEMS, type ControlItem } from "../controls/types";
import { LANGUAGES } from "../i18n/languages";
import { AGENT_CARDS, type AgentCard, type CodexProfile } from "../agents/types";
import {
  MASCOT_FREQUENCIES,
  MASCOT_ITEMS,
  MASCOT_PALETTES,
  MASCOT_SIDES,
  MASCOT_TEXTURES,
  migratedLook,
} from "../mascot/model";

/** The Sessions section's own preferences (spec 01-shell §7.2, sessions). */
export interface SessionPrefs extends SessionSoundPrefs {
  /** Show what sessions say and run; off keeps only names and phases. */
  previews: boolean;
  /** One sentence for a turn that ended (#658): off, when there is one, or asked of the agent. */
  shortSummary: ShortSummary;
  keepAwakeWhileAgentsWork: boolean;
  /** Continue a session the plan's limit stopped once the limit resets (#511). */
  continueAfterLimit: ContinueAfterLimit;
  /** What it types into the session then; empty sends "continue". */
  continueAfterLimitText: string;
  /** A session that needs the person opens the island on its page. */
  autoExpand: boolean;
  /** A sound once when a session starts waiting for the person (sessions/waitingSound.ts). */
  waitingSound: boolean;
  /** The system sound it plays, an id from `sound_list`; empty is Openbar's chime. */
  waitingSoundChoice: string;
  /** Sessions show beside the camera while they work. */
  live: boolean;
  /** Each session's pixel buddy; off shows a round phase badge. */
  buddies: boolean;
  /** Plan limits beside the sessions; agent_usage keeps reading them for
   * this with the AI section off. */
  limits: boolean;
  /** Each hook agent's sessions show in the list (sessions/hook_agents.rs). */
  agentGemini: boolean;
  agentCopilot: boolean;
  agentOpencode: boolean;
  agentCursor: boolean;
  agentPi: boolean;
  agentVibe: boolean;
  agentDevin: boolean;
  agentAntigravity: boolean;
  agentGrok: boolean;
  agentZcode: boolean;
  /** Off until turned on: Hermes asks the person to allow each new hook (#244). */
  agentHermes: boolean;
  /** Qwen Code's sessions (#239). */
  agentQwen: boolean;
  /** Factory Droid's sessions (#242). */
  agentDroid: boolean;
  /** Cline's sessions, read from its own store (#241). */
  agentCline: boolean;
  /** Kimi Code's sessions (#240). */
  agentKimi: boolean;
  /** Kiro CLI's sessions (#238). */
  agentKiro: boolean;
  /** OpenClaw's sessions (#316). */
  agentOpenclaw: boolean;
  /** Goose's sessions (#313). */
  agentGoose: boolean;
  /** Aider's sessions (#314). */
  agentAider: boolean;
  /** Amp's threads (#312). */
  agentAmp: boolean;
  /** DeepSeek Harness's sessions (#321). */
  agentDeepseek: boolean;
  /** CodeBuddy's sessions (#319). */
  agentCodebuddy: boolean;
  /** Command Code's sessions (#324). */
  agentCommandcode: boolean;
  /** MiniMax Code CLI's sessions (#320). */
  agentMinimax: boolean;
  /** MiMo Code's and the Xiaomi MiMo app's sessions (#322). */
  agentMimo: boolean;
  /** Oh My Pi's sessions (#323). */
  agentOhmypi: boolean;
  /** Qoder's sessions (#318). */
  agentQoder: boolean;
  /** Kilo Code's sessions, from kilo and its editors' extensions (#315). */
  agentKilo: boolean;
  /** The TRAE IDE's sessions, SOLO's among them (#317). */
  agentTrae: boolean;
  /** TRAE CLI's sessions (#317). */
  agentTraecli: boolean;
  /** The Claude app's Code tab sessions in the list (#246). */
  claudeDesktop: boolean;
  /** Cowork's sessions, read from the Claude app's files; off until turned on (#246). */
  claudeCowork: boolean;
  /** A microphone in the reply field; speech is recognized on this PC only. */
  voiceReplies: boolean;
  /** The language voice replies are heard in; empty follows the app. */
  voiceLanguage: string;
  /** Words go to the session as soon as recording ends. */
  voiceSendOnStop: boolean;
  /** Hold-to-talk, off until turned on, and its keys. */
  voiceShortcutEnabled: boolean;
  voiceShortcut: string;
  /** Sessions on machines reached over SSH (sessions/remote.rs); off until turned on. */
  remoteHostsEnabled: boolean;
  /** The hosts, by their alias in ~/.ssh/config. */
  remoteHosts: string[];
  /** Sessions in Docker containers and devcontainers (#330); off until turned on. */
  containersEnabled: boolean;
  /** The containers picked: a devcontainer by its folder, any other by its name. */
  containers: ContainerTarget[];
  /** Sessions in WSL distributions (#657); off until turned on. */
  wslEnabled: boolean;
  /** The distributions added, and whether Openbar's hooks went in. */
  wslDistributions: WslTarget[];
  /** Claude Code accounts (config folders) the person named, hid or added by
   * hand (#216; sessions/accounts.rs). */
  claudeAccounts: ClaudeAccountSetting[];
  /** How a session's task list shows on its row (#215). */
  progressStyle: ProgressStyle;
  /** How full each session's context is, as a ring on its row (#308). */
  contextUse: boolean;
  /** A card of what sessions did, on return after the lock screen or a break. */
  awayCard: boolean;
  /** Minutes without input that count as a break. */
  awayMinutes: number;
  /** Reminders of a session nobody reacted to (#231; sessions/reminders.ts):
   * which waits, the minutes before the first one, the minutes between
   * repeats (0 for once), and whether they come during Do Not Disturb. */
  remindPermission: boolean;
  remindQuestion: boolean;
  remindFinished: boolean;
  remindAfter: number;
  remindEvery: number;
  remindDuringDnd: boolean;
  /** Sessions in their agent's no-ask mode run without the island, per agent
   * whose mode it tells (#234; sessions/auto_mode.rs); on by default. */
  autoRunClaude: boolean;
  autoRunCodex: boolean;
  autoRunGrok: boolean;
  /** Every permission of the agent is allowed without asking (#234); off unless chosen. */
  alwaysProceedClaude: boolean;
  alwaysProceedCodex: boolean;
  alwaysProceedOpencode: boolean;
  alwaysProceedVibe: boolean;
  alwaysProceedGrok: boolean;
  /** Allow, Ask or Deny for any agent's requests (#513; sessions/rules.rs);
   * starts with the suggested rules, all off. */
  approvalRules: ApprovalRule[];
  /** Folders muted or hidden, with their worktrees and subfolders (#310). */
  quietFolders: QuietFolder[];
  /** Quiet hours (#310): no sounds and no island opening by itself between
   * `quietFrom` and `quietTo` ("HH:MM", across midnight when later), on the
   * days named (0 is Sunday) that the period starts. */
  quietHours: boolean;
  quietFrom: string;
  quietTo: string;
  quietDays: number[];
  /** A permission ask still opens the island and plays its sound. */
  quietAsksThrough: boolean;
  /** Focus or Do Not Disturb counts as quiet hours too. */
  quietFocus: boolean;
  /** The list as one column, or grouped by project or by agent (#233). */
  grouping: Grouping;
  /** Groups the person folded, by their key (sessions/groups.ts). */
  collapsedGroups: string[];
  /** Where the sessions show (#331): the island, a panel from their own
   * tray icon, or both. The tray keeps them with the island turned off. */
  placement: SessionsPlacement;
  /** In the tray, the panel opens by itself when a session waits, under
   * the island's own rule (#167); off by default. */
  trayOpensPanel: boolean;
  /** Recent (#332): sessions that ended, and how many days back they go (1–90). */
  recentEnabled: boolean;
  recentDays: number;
  /** Sessions hidden from Recent, by key (`claude:<id>`); the agents' files stay. */
  recentHidden: string[];
  /** Everything that ended before this (epoch seconds) is cleared from Recent. */
  recentClearedAt: number;
  /** Notifications away from the computer (#214; phone/ in Rust). For every
   * channel: the minutes without input before anything goes out, or always;
   * the island's quiet hours and muted folders apply. Telegram: on once a
   * bot is linked, messages without code, the events it hears of, what
   * each session is doing (its words and "typing…" in its own thread, or a
   * live card without threads), and screenshots asked for with /screen. */
  phoneEnabled: boolean;
  phoneAwayMinutes: number;
  phoneSendAlways: boolean;
  phoneHideCode: boolean;
  phoneEvents: AwayEvent[];
  phoneFeed: boolean;
  phoneScreenshots: boolean;
  /** Discord's bot (#497; phone/discord in Rust), Telegram's sibling: on
   * once linked, and its own messages without code, events, feed and
   * screenshots. When anything goes out (away minutes, always, quiet
   * hours) is the phone* choices above, shared. */
  discordEnabled: boolean;
  discordHideCode: boolean;
  discordEvents: AwayEvent[];
  discordFeed: boolean;
  discordScreenshots: boolean;
  /** The other channels (Discord), one of each kind; their webhook
   * addresses are in the system's credential store, never here. */
  awayChannels: AwayChannel[];
}

export const AWAY_EVENTS = ["permission", "question", "finished", "error", "limit", "continued"] as const;
export type AwayEvent = (typeof AWAY_EVENTS)[number];

/** Settings › Sessions › Continue after the limit resets (#511). */
export const CONTINUE_AFTER_LIMIT = ["off", "ask", "always"] as const;
export type ContinueAfterLimit = (typeof CONTINUE_AFTER_LIMIT)[number];

/** Settings › Sessions › Short summary (#658). */
export const SHORT_SUMMARY = ["off", "found", "ask"] as const;
export type ShortSummary = (typeof SHORT_SUMMARY)[number];
export const AWAY_KINDS = ["discord"] as const;
export type AwayKind = (typeof AWAY_KINDS)[number];
export interface AwayChannel {
  kind: AwayKind;
  enabled: boolean;
  events: AwayEvent[];
  hideCode: boolean;
}

export const SESSIONS_PLACEMENTS = ["island", "tray", "both"] as const;
export type SessionsPlacement = (typeof SESSIONS_PLACEMENTS)[number];

export const GROUPINGS = ["none", "project", "agent"] as const;
export type Grouping = (typeof GROUPINGS)[number];

export const PROGRESS_STYLES = ["ring", "dots", "bar"] as const;
export type ProgressStyle = (typeof PROGRESS_STYLES)[number];

/** A folder whose sessions are muted or hidden (#310; sessions/quiet.rs). */
export interface QuietFolder {
  /** Its project's path, on this PC or on `remote`. */
  path: string;
  /** The SSH alias, for a folder on another machine. */
  remote?: string;
  mode: "mute" | "hide";
}

/** What the person changed about one Claude account. */
export interface ClaudeAccountSetting {
  path: string;
  name?: string;
  hidden?: boolean;
  manual?: boolean;
}

export const DEFAULT_SESSION_PREFS: SessionPrefs = {
  ...DEFAULT_SOUND_PREFS,
  previews: false,
  shortSummary: "found",
  keepAwakeWhileAgentsWork: false,
  continueAfterLimit: "off",
  continueAfterLimitText: "continue",
  autoExpand: true,
  waitingSound: true,
  waitingSoundChoice: "",
  live: true,
  buddies: true,
  limits: true,
  agentGemini: true,
  agentCopilot: true,
  agentOpencode: true,
  agentCursor: true,
  agentPi: true,
  agentVibe: true,
  agentDevin: true,
  agentAntigravity: true,
  agentGrok: true,
  agentZcode: true,
  agentHermes: false,
  agentQwen: true,
  agentDroid: true,
  agentCline: true,
  agentKimi: true,
  agentKiro: true,
  agentOpenclaw: true,
  agentGoose: true,
  agentAider: true,
  agentAmp: true,
  agentDeepseek: true,
  agentCodebuddy: true,
  agentCommandcode: true,
  agentMinimax: true,
  agentMimo: true,
  agentOhmypi: true,
  agentQoder: true,
  agentKilo: true,
  agentTrae: true,
  agentTraecli: true,
  claudeDesktop: true,
  claudeCowork: false,
  voiceReplies: true,
  voiceLanguage: "",
  voiceSendOnStop: false,
  voiceShortcutEnabled: false,
  voiceShortcut: "Ctrl+Alt+V",
  remoteHostsEnabled: false,
  remoteHosts: [],
  containersEnabled: false,
  containers: [],
  wslEnabled: false,
  wslDistributions: [],
  claudeAccounts: [],
  progressStyle: "ring",
  contextUse: true,
  awayCard: true,
  awayMinutes: 10,
  remindPermission: false,
  remindQuestion: false,
  remindFinished: false,
  remindAfter: 5,
  remindEvery: 0,
  remindDuringDnd: false,
  quietFolders: [],
  quietHours: false,
  quietFrom: "22:00",
  quietTo: "08:00",
  quietDays: [0, 1, 2, 3, 4, 5, 6],
  quietAsksThrough: true,
  quietFocus: false,
  autoRunClaude: true,
  autoRunCodex: true,
  autoRunGrok: true,
  alwaysProceedClaude: false,
  alwaysProceedCodex: false,
  alwaysProceedOpencode: false,
  alwaysProceedVibe: false,
  alwaysProceedGrok: false,
  approvalRules: SUGGESTED_RULES,
  grouping: "none",
  collapsedGroups: [],
  placement: "island",
  trayOpensPanel: false,
  recentEnabled: true,
  recentDays: 14,
  recentHidden: [],
  recentClearedAt: 0,
  phoneEnabled: false,
  phoneAwayMinutes: 5,
  phoneSendAlways: false,
  phoneHideCode: false,
  phoneEvents: [...AWAY_EVENTS],
  phoneFeed: true,
  phoneScreenshots: true,
  discordEnabled: false,
  discordHideCode: false,
  discordEvents: [...AWAY_EVENTS],
  discordFeed: true,
  discordScreenshots: true,
  awayChannels: [],
};

/** The days Recent can show, as Settings offers them. */
export const RECENT_DAYS = [1, 3, 7, 14, 30, 60, 90] as const;
/** How many hidden sessions are remembered; the oldest go first. */
export const RECENT_HIDDEN_LIMIT = 500;

/** What is stored: only what differs from the defaults. */
export interface StoredPrefs {
  island?: Partial<IslandSettings>;
  sessions?: Partial<SessionPrefs>;
}

export interface Prefs {
  island: IslandSettings;
  sessions: SessionPrefs;
}

/** A patch: objects merge, anything else replaces, null puts the default back. */
export type PrefsPatch = {
  island?: { [K in keyof IslandSettings]?: IslandSettings[K] | null };
  sessions?: { [K in keyof SessionPrefs]?: SessionPrefs[K] | null };
};

/** Values settings.json may hold for the enumerated keys; anything else reads as the default. */
const CHOICES: Partial<Record<keyof IslandSettings | keyof SessionPrefs, readonly string[]>> = {
  progressStyle: PROGRESS_STYLES,
  grouping: GROUPINGS,
  placement: SESSIONS_PLACEMENTS,
  shellMode: ["island", "taskbar"],
  taskbarSide: ["left", "right"],
  taskbarAlign: ["apps", "edge"],
  taskbarDisplay: ["primary", "all"],
  language: ["auto", ...LANGUAGES.map((language) => language.value)],
  silhouette: ["notch", "capsule"],
  sectionTileStyle: ["classic", "glass"],
  layout: ["compact", "spacious", "custom"],
  opening: ["click", "hoverPreview", "hoverExpand", "hiddenUntilHover"],
  idleContent: ["none", "battery", "music", "agents"],
  sideFigures: SIDE_FIGURES,
  sideNotices: SIDE_NOTICES,
  display: ["primary", "cursor", "all"],
  timerMode: ["timer", "pomodoro", "stopwatch"],
  networkSpeedUnit: ["bytes", "bits"],
  colorPickerFormat: ["hex", "rgb", "hsl"],
  scratchpadRetention: ["never", "day", "week", "month"],
  clipboardCardSize: ["compact", "comfortable"],
  agentsPeriod: ["today", "week", "month"],
  agentsLimitDisplay: ["remaining", "used"],
  agentsLimitFocus: ["mostUsed", "session", "weekly"],
  agentsReadout: ["elapsed", "tokens", "cost", "limit"],
  watchCondition: ["changes", "settles", "contains", "reaches"],
  mascotTexture: MASCOT_TEXTURES,
  mascotItem: MASCOT_ITEMS,
  mascotPalette: MASCOT_PALETTES,
  mascotSide: MASCOT_SIDES,
  mascotVisitFrequency: MASCOT_FREQUENCIES,
  festive: FESTIVE_MODES,
};

/** Lists of ids or names: strings only, each once. */
function stringList(value: unknown): string[] | undefined {
  if (!Array.isArray(value)) return undefined;
  return [...new Set(value.filter((v): v is string => typeof v === "string" && v.trim().length > 0))];
}

const KNOWN = new Set<string>(MODULES.map((m) => m.id));

/** Known section ids, each once. */
function moduleList(value: unknown): ModuleId[] | undefined {
  if (!Array.isArray(value)) return undefined;
  return [...new Set(value.filter((id): id is ModuleId => typeof id === "string" && KNOWN.has(id)))];
}

/** Known AI page cards, each once. */
function cardList(value: unknown): AgentCard[] | undefined {
  if (!Array.isArray(value)) return undefined;
  return [...new Set(value.filter((id): id is AgentCard => AGENT_CARDS.includes(id as AgentCard)))];
}

/** Takes from `stored` only what has the default's type (and a known value), so a hand-edited file can't break a window. */
function checked<T extends object>(defaults: T, stored: unknown): Partial<T> {
  if (!isObject(stored)) return {};
  const out: Partial<T> = {};
  for (const key of Object.keys(defaults) as (keyof T & string)[]) {
    const value = stored[key];
    const fallback = defaults[key];
    if (value === undefined || value === null) continue;
    if (Array.isArray(fallback) ? !Array.isArray(value) : typeof value !== typeof fallback) continue;
    if (typeof value === "number" && !Number.isFinite(value)) continue;
    const choices = CHOICES[key as keyof IslandSettings | keyof SessionPrefs];
    if (choices && !choices.includes(value as string)) continue;
    out[key] = value as T[keyof T & string];
  }
  return out;
}

/** Buttons around the island that every reader can draw: a known side and action. */
function quickButtons(value: unknown): QuickButton[] | undefined {
  if (!Array.isArray(value)) return undefined;
  return value.filter((b): b is QuickButton => {
    if (!isObject(b) || typeof b.id !== "string" || !["left", "right", "bottom"].includes(b.side as string))
      return false;
    if (b.label !== undefined && typeof b.label !== "string") return false;
    const action = b.action;
    if (!isObject(action)) return false;
    if (action.kind === "module") return typeof action.module === "string" && KNOWN.has(action.module);
    return action.kind === "explore" || action.kind === "settings" || action.kind === "pin";
  });
}

/** Known home-page items, each once. */
function controlList(value: unknown): ControlItem[] | undefined {
  if (!Array.isArray(value)) return undefined;
  const known = new Set<string>(CONTROL_ITEMS);
  return [...new Set(value.filter((id): id is ControlItem => typeof id === "string" && known.has(id)))];
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** At most eight homes (CodexAccountProfile.maximum). */
export const CODEX_PROFILES_MAXIMUM = 8;
export const CODEX_PROFILE_NAME_MAXIMUM = 40;
/** One folder spelled with other slashes or case is the same folder. */
export const codexHomeKey = (directory: string) => directory.replace(/\//g, "\\").replace(/\\+$/, "").toLowerCase();

/** White space by either JavaScript's or Rust's reckoning (agent_usage::profiles::is_blank). */
export const isBlank = (name: string) => /^[\s\u0085]*$/.test(name);

/** Saved Codex homes as the usage service reads them (agent_usage::profiles::decode). */
function codexProfiles(value: unknown): CodexProfile[] {
  if (!Array.isArray(value)) return [];
  const ids = new Set<string>();
  const paths = new Set<string>();
  return value.slice(0, CODEX_PROFILES_MAXIMUM).filter((p): p is CodexProfile => {
    if (!isObject(p) || typeof p.id !== "string" || typeof p.name !== "string" || typeof p.directory !== "string")
      return false;
    const id = p.id.toLowerCase();
    const path = codexHomeKey(p.directory);
    if (
      !UUID.test(p.id) ||
      isBlank(p.name) ||
      [...p.name].length > CODEX_PROFILE_NAME_MAXIMUM ||
      !/^[a-z]:[\\/]/i.test(p.directory) ||
      ids.has(id) ||
      paths.has(path)
    )
      return false;
    ids.add(id);
    paths.add(path);
    return true;
  });
}

const strings = (value: unknown): string[] =>
  Array.isArray(value) ? [...new Set(value.filter((v): v is string => typeof v === "string" && v.length > 0))] : [];

/** The mixer's pinned apps and order; anything else reads as none. */
function arrangement(value: unknown): IslandSettings["mixerAppArrangement"] {
  if (!isObject(value)) return DEFAULT_SETTINGS.mixerAppArrangement;
  return { order: strings(value.order), pinned: strings(value.pinned) };
}

function hiddenApps(value: unknown): Record<string, string> {
  if (!isObject(value)) return {};
  return Object.fromEntries(
    Object.entries(value).filter(([key, name]) => key.length > 0 && typeof name === "string"),
  ) as Record<string, string>;
}

export function resolve(stored: StoredPrefs | null | undefined): Prefs {
  const island = checked(DEFAULT_SETTINGS, stored?.island);
  const raw = isObject(stored?.island) ? stored.island : {};
  // A companion picked before it was Openbar's own (a pearl ball, egg, rounded
  // square or pill, or the robot) starts as the closest new look. Its colour
  // keeps its name, and its side and visits stay as they were.
  if (raw.mascotTexture === undefined && raw.mascotItem === undefined) {
    const legacy = raw as { mascotStyle?: unknown; mascotShape?: unknown };
    const migrated = migratedLook(legacy.mascotStyle, legacy.mascotShape);
    if (migrated) {
      island.mascotTexture = migrated.texture;
      island.mascotItem = migrated.item;
    }
  }
  if (
    island.preferredPlayer !== undefined &&
    (island.preferredPlayer.length > 256 || /[\x00-\x1f]/.test(island.preferredPlayer))
  )
    delete island.preferredPlayer;
  if (island.screenshotPreviewDuration !== undefined)
    island.screenshotPreviewDuration = Math.min(300, Math.max(0, Math.round(island.screenshotPreviewDuration)));
  const quickAccess = quickButtons(raw.quickAccess);
  const hiddenModules = moduleList(raw.hiddenModules);
  const moduleOrder = moduleList(raw.moduleOrder);
  const controlOrder = controlList(raw.controlOrder);
  const hiddenControls = controlList(raw.hiddenControls);
  const agentsCardOrder = cardList(raw.agentsCardOrder);
  const agentsHiddenCards = cardList(raw.agentsHiddenCards);
  // Clamped as the Mac reads them (NotchAgentSupport.finishMinimum, limitThreshold, dailyBudget).
  if (island.agentsFinishMinimum !== undefined)
    island.agentsFinishMinimum = Math.min(3600, Math.max(0, island.agentsFinishMinimum));
  if (island.agentsLimitThreshold !== undefined)
    island.agentsLimitThreshold = Math.min(100, Math.max(1, island.agentsLimitThreshold));
  if (island.agentsDailyBudget !== undefined) island.agentsDailyBudget = Math.max(0, island.agentsDailyBudget);
  if (island.mixerHeadphonesDisconnectVolumePercent !== undefined)
    island.mixerHeadphonesDisconnectVolumePercent = Math.min(
      100,
      Math.max(0, Math.round(island.mixerHeadphonesDisconnectVolumePercent)),
    );
  if (island.soundOutputSwitcherShortcut !== undefined && island.soundOutputSwitcherShortcut.trim() === "")
    delete island.soundOutputSwitcherShortcut;
  // At least one agent stays read, as the usage service treats none (agent_usage::settings).
  const agents = ["agentsClaude", "agentsCodex", "agentsOpenCode", "agentsCopilot", "agentsGrok"] as const;
  if (agents.every((key) => island[key] === false)) agents.forEach((key) => delete island[key]);
  if (island.homeModule !== undefined && island.homeModule !== "explore" && !KNOWN.has(island.homeModule)) {
    delete island.homeModule;
  }
  // The Mac's choices only; any other number reads as the default.
  if (island.clipboardHistoryLimit !== undefined && !CLIPBOARD_LIMITS.includes(island.clipboardHistoryLimit))
    delete island.clipboardHistoryLimit;
  if (
    island.clipboardHistoryRetentionDays !== undefined &&
    !CLIPBOARD_RETENTION_DAYS.includes(island.clipboardHistoryRetentionDays)
  )
    delete island.clipboardHistoryRetentionDays;
  return {
    island: {
      ...DEFAULT_SETTINGS,
      ...island,
      position:
        isObject(raw.position) &&
        typeof raw.position.x === "number" &&
        Number.isFinite(raw.position.x) &&
        typeof raw.position.y === "number" &&
        Number.isFinite(raw.position.y)
          ? constrainIslandPosition(raw.position, {
              width: typeof window === "undefined" ? 1920 : window.screen.width || 1920,
              height: typeof window === "undefined" ? 1080 : window.screen.height || 1080,
            })
          : DEFAULT_SETTINGS.position,
      ...(hiddenModules ? { hiddenModules } : {}),
      ...(moduleOrder ? { moduleOrder } : {}),
      ...(quickAccess ? { quickAccess } : {}),
      ...(controlOrder ? { controlOrder } : {}),
      ...(hiddenControls ? { hiddenControls } : {}),
      mixerAppArrangement: arrangement(raw.mixerAppArrangement),
      mixerHiddenApps: hiddenApps(raw.mixerHiddenApps),
      ...(agentsCardOrder ? { agentsCardOrder } : {}),
      ...(agentsHiddenCards ? { agentsHiddenCards } : {}),
      agentsCodexProfiles: codexProfiles(raw.agentsCodexProfiles).map(({ id, name, directory }) => ({
        id,
        name,
        directory,
      })),
      downloadFolders: Array.isArray(raw.downloadFolders)
        ? raw.downloadFolders.filter((v): v is string => typeof v === "string" && v.length > 0)
        : [],
      ...Object.fromEntries(
        (
          [
            "toolsOrder",
            "toolsHidden",
            "togglesOrder",
            "togglesHidden",
            "ejectExcluded",
            "soundOutputSwitcherDevices",
          ] as const
        ).map((key) => [key, stringList(raw[key]) ?? []]),
      ),
      clipboardIgnoredApps: Array.isArray(raw.clipboardIgnoredApps)
        ? raw.clipboardIgnoredApps.filter((v): v is string => typeof v === "string" && v.trim().length > 0)
        : [],
      capsuleFit: { ...DEFAULT_SETTINGS.capsuleFit, ...checked(DEFAULT_SETTINGS.capsuleFit, raw.capsuleFit) },
      calendarExcluded: Array.isArray(raw.calendarExcluded)
        ? raw.calendarExcluded.filter((v): v is string => typeof v === "string")
        : [],
      calendarChosenCountdowns: isObject(raw.calendarChosenCountdowns)
        ? Object.fromEntries(
            Object.entries(raw.calendarChosenCountdowns).filter(
              (entry): entry is [string, number] => typeof entry[1] === "number" && Number.isFinite(entry[1]),
            ),
          )
        : {},
      sections: { ...DEFAULT_SETTINGS.sections, ...sectionSwitches(raw.sections) },
      monitorInterval: [1, 2, 5].includes(raw.monitorInterval as number)
        ? (raw.monitorInterval as number)
        : DEFAULT_SETTINGS.monitorInterval,
      hiddenSystemMetrics: Array.isArray(raw.hiddenSystemMetrics)
        ? [
            ...new Set(
              raw.hiddenSystemMetrics.filter((m): m is MonitorMetric => MONITOR_METRICS.includes(m as MonitorMetric)),
            ),
          ]
        : [],
    },
    sessions: sessionPrefs(stored?.sessions),
  };
}

function sessionPrefs(stored: unknown): SessionPrefs {
  const sessions: SessionPrefs = {
    ...DEFAULT_SESSION_PREFS,
    ...checked(DEFAULT_SESSION_PREFS, stored),
    ...resolveSessionSounds(stored),
  };
  sessions.collapsedGroups = stringList(sessions.collapsedGroups) ?? [];
  sessions.recentHidden = (stringList(sessions.recentHidden) ?? []).slice(-RECENT_HIDDEN_LIMIT);
  sessions.recentDays = Number.isFinite(sessions.recentDays)
    ? Math.min(90, Math.max(1, Math.round(sessions.recentDays)))
    : DEFAULT_SESSION_PREFS.recentDays;
  if (!Number.isFinite(sessions.recentClearedAt) || sessions.recentClearedAt < 0) sessions.recentClearedAt = 0;
  sessions.quietFolders = quietFolders(sessions.quietFolders);
  sessions.wslDistributions = wslTargets(sessions.wslDistributions);
  sessions.approvalRules = approvalRules(sessions.approvalRules);
  sessions.quietDays = [...new Set(sessions.quietDays.filter((d) => Number.isInteger(d) && d >= 0 && d <= 6))].sort();
  sessions.phoneEvents = awayEvents(sessions.phoneEvents) ?? [...AWAY_EVENTS];
  sessions.discordEvents = awayEvents(sessions.discordEvents) ?? [...AWAY_EVENTS];
  if (!SHORT_SUMMARY.includes(sessions.shortSummary)) sessions.shortSummary = "found";
  if (!CONTINUE_AFTER_LIMIT.includes(sessions.continueAfterLimit)) sessions.continueAfterLimit = "off";
  sessions.continueAfterLimitText = sessions.continueAfterLimitText.slice(0, 4000);
  sessions.awayChannels = awayChannels(sessions.awayChannels);
  return sessions;
}

/** Known events, each once, in their order; null for anything but a list. */
export function awayEvents(value: unknown): AwayEvent[] | null {
  if (!Array.isArray(value)) return null;
  return AWAY_EVENTS.filter((e) => value.includes(e));
}

/** Channels of a known kind, one of each, in the order they were added. */
export function awayChannels(value: unknown): AwayChannel[] {
  if (!Array.isArray(value)) return [];
  const seen = new Set<string>();
  const channels: AwayChannel[] = [];
  for (const entry of value) {
    if (!isObject(entry) || !AWAY_KINDS.includes(entry.kind as AwayKind) || seen.has(entry.kind as string)) continue;
    seen.add(entry.kind as string);
    channels.push({
      kind: entry.kind as AwayKind,
      enabled: entry.enabled !== false,
      events: awayEvents(entry.events) ?? ["permission", "question"],
      hideCode: entry.hideCode === true,
    });
  }
  return channels;
}

/** WSL distributions the app takes too (`Target::is_valid` in sessions/wsl.rs), each once. */
function wslTargets(value: unknown): WslTarget[] {
  if (!Array.isArray(value)) return [];
  const seen = new Set<string>();
  return value.filter((entry): entry is WslTarget => {
    if (!isObject(entry) || typeof entry.name !== "string" || !entry.name) return false;
    if (entry.user !== undefined && (typeof entry.user !== "string" || !entry.user)) return false;
    const key = `${entry.user ?? ""}:${entry.name}`;
    return !seen.has(key) && !!seen.add(key);
  });
}

/** Folders with a path and a known mode, each once. */
function quietFolders(value: unknown): QuietFolder[] {
  if (!Array.isArray(value)) return [];
  const seen = new Set<string>();
  const folders: QuietFolder[] = [];
  for (const entry of value) {
    if (!isObject(entry) || typeof entry.path !== "string" || !entry.path.trim()) continue;
    const remote = typeof entry.remote === "string" && entry.remote ? entry.remote : undefined;
    const key = `${remote ?? ""}\n${entry.path}`;
    if (seen.has(key)) continue;
    seen.add(key);
    folders.push({ path: entry.path, ...(remote ? { remote } : {}), mode: entry.mode === "hide" ? "hide" : "mute" });
  }
  return folders;
}

function sectionSwitches(value: unknown): Partial<Record<ModuleId, boolean>> {
  if (!isObject(value)) return {};
  return Object.fromEntries(Object.entries(value).filter(([id, on]) => KNOWN.has(id) && typeof on === "boolean"));
}

// Outside Tauri (designing in a browser) the preferences live in memory.
let memory: StoredPrefs = {};
const memoryListeners = new Set<(p: Prefs) => void>();

function mergeInto(target: Record<string, unknown>, patch: Record<string, unknown>) {
  for (const [key, value] of Object.entries(patch)) {
    if (value === null) delete target[key];
    else if (isObject(value)) {
      // A new object is merged into nothing, so its nulls drop out (as in prefs.rs).
      if (!isObject(target[key])) target[key] = {};
      mergeInto(target[key] as Record<string, unknown>, value);
    } else target[key] = Array.isArray(value) ? structuredClone(value) : value;
  }
}

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === "object" && v !== null && !Array.isArray(v);

export async function loadPrefs(): Promise<Prefs> {
  if (!inTauri) return resolve(memory);
  return resolve(await invoke<StoredPrefs>("prefs_get"));
}

export async function setPrefs(patch: PrefsPatch): Promise<Prefs> {
  if (!inTauri) {
    mergeInto(memory as Record<string, unknown>, patch as Record<string, unknown>);
    const next = resolve(memory);
    memoryListeners.forEach((l) => l(next));
    return next;
  }
  return resolve(await invoke<StoredPrefs>("prefs_set", { patch }));
}

export function onPrefs(handler: (p: Prefs) => void): Promise<UnlistenFn> {
  if (!inTauri) {
    memoryListeners.add(handler);
    return Promise.resolve(() => memoryListeners.delete(handler));
  }
  return listen<StoredPrefs>("prefs://changed", (e) => handler(resolve(e.payload)));
}

export const launchAtLogin = {
  get: async () => (inTauri ? invoke<boolean>("launch_at_login_get") : false),
  set: async (on: boolean) => (inTauri ? invoke<boolean>("launch_at_login_set", { on }) : on),
};

export { mergeInto as mergePatch };
