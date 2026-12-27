// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// How sessions read in the island (NotchClaudeSessionsSupport.swift,
// NotchAgentSupport.swift; spec 02-sessions §4).

import { t, tf } from "../i18n";

import { S } from "./strings";
import { waitedMinutes } from "./reminders";
import { asksYou, lookOf } from "./sentence";
import {
  isWaiting,
  isWorking,
  type Permission,
  type Phase,
  type Provider,
  type Session,
  type Tokens,
  isActive,
} from "./types";

export const CLAUDE_TINT = "#D97857";
/** Codex's periwinkle, the same as the Mac's agent tint. */
export const CODEX_TINT = "#7D99FF";
export const WAITING_TINT = "#FFC747";
export const FINISHED_TINT = "#5CD685";
/** Coral, apart from waiting's amber: the work stopped and waits on the plan. */
export const LIMITED_TINT = "#FF756B";
/** Sessions to start later (#512): the island's own dim white, as nothing runs yet. */
export const SCHEDULED_TINT = "rgba(255, 255, 255, 0.72)";
export const IDLE_TINT = "rgba(255,255,255,0.45)";
export const LINK = "#6BA8FF";

const PROJECT_PALETTE = ["#6BA3FF", "#B88CFF", "#FF80BD", "#45D1D6", "#9ED65C", "#D6AD85", "#61DBFF", "#DBC7FF"];

/** Gemini CLI's cyan, the first light of its star; Copilot's teal and
 * OpenCode's green, as on the AI page; Cursor's silver for its grey cube;
 * Pi the pink of its P, Mistral Vibe the amber of Mistral's M, Devin CLI a
 * violet no other agent wears, Google Antigravity the deep blue of its
 * arch's foot, Grok CLI, whose mark has no color, the moss green no
 * other agent wears, and ZCode, black and white too, a magenta no other
 * agent wears. */
export const GEMINI_TINT = "#4DBDFA";
export const COPILOT_TINT = "#4DC7AD";
export const OPENCODE_TINT = "#0FBA82";
export const CURSOR_TINT = "#CCD1E6";
export const PI_TINT = "#F28C8F";
export const VIBE_TINT = "#FFB000";
export const DEVIN_TINT = "#B38CFF";
export const ANTIGRAVITY_TINT = "#3087FF";
export const GROK_TINT = "#8CCC66";
export const ZCODE_TINT = "#E070C7";
/** Hermes's pale gold, from its terminal's own colors, apart from Vibe's amber. */
export const HERMES_TINT = "#F5D666";
/** Qwen Code's indigo, from its mark, between Antigravity's blue and Devin's violet. */
export const QWEN_TINT = "#7873FF";
/** Factory Droid's tangerine, from its terminal's own highlights: redder than Vibe's amber, brighter than Claude's clay. */
export const DROID_TINT = "#FF6B21";
/** Cline's sea green: its mark is white on black too, so a color no other agent wears, between Gemini's sky and Grok's moss. */
export const CLINE_TINT = "#40D6BD";
/** Kimi Code's pale blue, the one its mark's head fades to: lighter than Antigravity's, less green than Gemini's sky. */
export const KIMI_TINT = "#78B5FF";
/** Kiro CLI's violet, the one of its ghost's ground: deeper than Devin's orchid, redder than Qwen's indigo. */
export const KIRO_TINT = "#9A5CFF";
/** OpenClaw's lobster red, the one of its mark: redder than Droid's tangerine and Antigravity's coral. */
export const OPENCLAW_TINT = "#FF4D4D";
/** Goose's lime: its mark is black and white, so a color no other agent wears, yellower and lighter than Grok's moss. */
export const GOOSE_TINT = "#CCED4A";
/** Aider's spring green, the one its "a" glows in: brighter and greener than Cline's sea green. */
export const AIDER_TINT = "#00FF9B";
/** Amp's coral, the one of its mark: softer than OpenClaw's red, redder than Droid's tangerine. */
export const AMP_TINT = "#F56B54";
/** DeepSeek's blue, the one of its whale: deeper than Antigravity's, bluer than Qwen's indigo. */
export const DEEPSEEK_TINT = "#4D6BFE";
/** CodeBuddy's teal, the one its mark's square starts from: deeper and bluer than Cline's sea green. */
export const CODEBUDDY_TINT = "#33B3A8";
/** Command Code's white, the one its black key turns on the dark island: warmer than a tool's grey. */
export const COMMANDCODE_TINT = "#EDEDED";
/** MiniMax Code CLI's raspberry, the one its mark starts from: redder than ZCode's orchid, bluer than OpenClaw's red. */
export const MINIMAX_TINT = "#ED3380";
/** MiMo Code's apricot: the orange of its wordmark, lifted lighter than Droid's tangerine and Amp's coral. */
export const MIMO_TINT = "#FF9E5C";
/** Oh My Pi's pink, the one its π starts from, lifted for the dark island: pinker than Pi's coral. */
export const OHMYPI_TINT = "#F76BD6";
/** Qoder's green, the one of its Q: deeper than Aider's spring green, bluer than Grok's moss. */
export const QODER_TINT = "#29DB5C";
/** Kilo Code's yellow, the one of its letters: brighter than Hermes's pale gold, yellower than Vibe's amber and the amber of waiting. */
export const KILO_TINT = "#FFDE00";
/** Trae's and TRAE CLI's mint, the green of its screen paled: lighter than Aider's spring green and Qoder's. */
export const TRAE_TINT = "#9EFACC";

const PROVIDER_TINTS: Readonly<Record<Provider, string>> = {
  claude: CLAUDE_TINT,
  codex: CODEX_TINT,
  gemini: GEMINI_TINT,
  copilot: COPILOT_TINT,
  opencode: OPENCODE_TINT,
  cursor: CURSOR_TINT,
  pi: PI_TINT,
  vibe: VIBE_TINT,
  devin: DEVIN_TINT,
  antigravity: ANTIGRAVITY_TINT,
  grok: GROK_TINT,
  zcode: ZCODE_TINT,
  hermes: HERMES_TINT,
  qwen: QWEN_TINT,
  droid: DROID_TINT,
  cline: CLINE_TINT,
  kimi: KIMI_TINT,
  kiro: KIRO_TINT,
  openclaw: OPENCLAW_TINT,
  goose: GOOSE_TINT,
  aider: AIDER_TINT,
  amp: AMP_TINT,
  deepseek: DEEPSEEK_TINT,
  codebuddy: CODEBUDDY_TINT,
  commandcode: COMMANDCODE_TINT,
  minimax: MINIMAX_TINT,
  mimo: MIMO_TINT,
  ohmypi: OHMYPI_TINT,
  qoder: QODER_TINT,
  kilo: KILO_TINT,
  trae: TRAE_TINT,
  traecli: TRAE_TINT,
  // A tool added by hand has no color of its own (#236).
  custom: CURSOR_TINT,
};

export function providerTint(provider: Provider): string {
  return PROVIDER_TINTS[provider] ?? CLAUDE_TINT;
}

/** Working phases take the agent's own color, the rest are shared. */
export function phaseTint(phase: Phase, provider: Provider = "claude"): string {
  switch (phase) {
    case "generating":
    case "runningTool":
      return providerTint(provider);
    case "background":
      return `color-mix(in srgb, ${providerTint(provider)} 75%, transparent)`;
    case "waitingPermission":
    case "waitingInput":
      return WAITING_TINT;
    case "limited":
      return LIMITED_TINT;
    case "finished":
      return FINISHED_TINT;
    case "idle":
      return IDLE_TINT;
  }
}

export function phaseLabel(phase: Phase): string {
  return S[phase];
}

/**
 * A background session's state in words where the phase doesn't say it. Agent
 * View's `blocked` on a quiet session means it waits for a reply, with no
 * dialog open.
 */
export function backgroundPhase(session: Session): string | null {
  const details = session.background;
  if (!details) return null;
  if (details.ended) {
    if (details.state === "failed") return S.backgroundFailed;
    return details.state === "done" ? S.finished : S.backgroundStopped;
  }
  if (details.state === "blocked" && !isWaiting(session.phase) && !isActive(session.phase))
    return S.backgroundNeedsReply;
  return null;
}

export const sessionPhaseLabel = (session: Session): string =>
  // Its agent exited; it stays while something it left runs (#440).
  session.ended !== undefined
    ? t("windows.sessions.ended")
    : (backgroundPhase(session) ?? (asksYou(session) ? S.asksYou : phaseLabel(session.phase)));

/** The tint of a session's state: a turn that ended on a question wears the one of a wait (#658). */
export const sessionTint = (session: Session): string => phaseTint(lookOf(session), session.provider);

export const canStopBackground = (session: Session): boolean => !!session.background && !session.background.ended;

/** Only a session no longer at work should be removed. */
export function canRemoveBackground(session: Session): boolean {
  const details = session.background;
  if (!details) return false;
  if (details.ended) return true;
  if (isActive(session.phase) || isWaiting(session.phase)) return false;
  return details.state === "done" || details.state === "failed" || details.state === "stopped";
}

/** What the service says went wrong, in words. Claude Code's own words pass as they are. */
export function problemText(failure: string | null | undefined): string | null {
  if (failure === null) return null;
  if (failure === undefined || failure === "unavailable") return S.commandFailed;
  if (failure === "needsPrompt") return S.backgroundNeedsPrompt;
  if (failure === "codexNotStarted") return S.codexNotStarted;
  if (failure === "worktreeFailed") return S.worktreeFailed;
  if (failure.startsWith("worktreeFailed: ")) return `${S.worktreeFailed}: ${failure.slice("worktreeFailed: ".length)}`;
  if (failure === "folderGone") return S.recentFolderGone;
  return failure === "notTrusted" ? S.folderNotTrusted : failure;
}

/** FNV-1a 64 over the lowercased project's UTF-8, mod 8: the same color as on the Mac. */
export function projectColor(project: string): string {
  let hash = 0xcbf29ce484222325n;
  for (const byte of new TextEncoder().encode(project.toLowerCase())) {
    hash ^= BigInt(byte);
    hash = (hash * 0x100000001b3n) & 0xffffffffffffffffn;
  }
  return PROJECT_PALETTE[Number(hash % 8n)]!;
}

/** The island's own name, else the registry name set by /rename, else the title, name, project. */
export function displayName(session: Session, custom?: string): string {
  if (custom) return custom;
  if (session.nameSource === "user" && session.name) return session.name;
  // A background session goes by the name Agent View lists it under.
  if (session.background && session.nameSource && session.name) return session.name;
  return session.title || session.name || session.project;
}

/** m:ss or h:mm:ss, never negative. */
export function clock(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const ss = String(s % 60).padStart(2, "0");
  return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${ss}` : `${m}:${ss}`;
}

/** The row's clock: since the turn began while working, since the phase began while waiting or in background. */
export function phaseClock(session: Session, now: number): string | null {
  if (isWorking(session.phase)) return clock(now - (session.turnStarted ?? session.phaseSince));
  if (isWaiting(session.phase)) {
    // From a minute on, how long it has waited in words (#231).
    const minutes = waitedMinutes(session, now);
    if (minutes !== null) return S.waitingFor(minutes);
  }
  if (isWaiting(session.phase) || session.phase === "background") return clock(now - session.phaseSince);
  return null;
}

/** How long one ask has waited, worded as the row's clock: seconds first, whole minutes from one on (#616). */
export function askClock(ask: Permission, now: number): string {
  const waited = Math.max(0, now - ask.since);
  const minutes = Math.floor(waited / 60);
  return minutes >= 1 ? S.waitingFor(minutes) : clock(waited);
}

/** "Done after 4m 12s". */
export function duration(seconds: number): string {
  const s = Math.max(0, Math.round(seconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const r = s % 60;
  if (h > 0) return tf("windows.sessions.valueHValueM", h, m);
  if (m > 0) return tf("windows.sessions.valueMValueS", m, r);
  return `${r}s`;
}

export function totalTokens(t: Tokens): number {
  return t.input + t.cacheWrite + t.cacheRead + t.output;
}

/** n, 4.2K, 48K, 1.2M: one decimal below 10, floored. */
export function compactNumber(n: number): string {
  const units: [number, string][] = [
    [1e9, "B"],
    [1e6, "M"],
    [1e3, "K"],
  ];
  for (const [size, unit] of units) {
    if (n >= size) {
      const v = n / size;
      return v < 10 ? `${Math.floor(v * 10) / 10}${unit}` : `${Math.floor(v)}${unit}`;
    }
  }
  return String(Math.floor(n));
}

/** $0.42, $123, $12K. */
export function cost(value: number): string {
  if (value >= 1000) return `$${compactNumber(value)}`;
  if (value >= 100) return `$${Math.round(value)}`;
  return `$${value.toFixed(2)}`;
}

/** What a row says after its phase (NotchClaudeSessionsView.activityText).
 * `resumes` is when a session the plan's limit stopped goes on, as words. */
export function activityText(session: Session, name: string, resumes?: string | null): string {
  const parts: (string | undefined)[] = [sessionPhaseLabel(session)];
  const p = session.permission;
  switch (session.phase) {
    case "limited":
      parts.push(resumes ? S.resumes(resumes) : undefined);
      parts.push(session.title !== name ? session.title : undefined);
      break;
    case "waitingPermission":
      parts.push(p?.tool ?? session.currentTool?.name, p ? (p.fitsOnALine ? p.detail : p.summary) : undefined);
      break;
    case "runningTool": {
      const t = session.currentTool;
      parts.push(t ? (t.summary ? `${t.name}: ${t.summary}` : t.name) : undefined);
      break;
    }
    case "waitingInput":
      parts.push(p?.summary ?? (session.title !== name ? session.title : undefined));
      break;
    case "generating":
      parts.push(session.title !== name ? session.title : undefined);
      break;
    case "background":
      parts.push(session.backgroundLabel ?? (session.title !== name ? session.title : undefined));
      if (session.cost > 0) parts.push(cost(session.cost));
      break;
    case "finished":
    case "idle":
      // Stopped from the island, until the session's next turn (#309).
      if (session.stoppedAt) parts.push(S.stoppedByYou);
      // The sentence says what the title would, and the row draws it itself (#658).
      if (!session.sentence) parts.push(session.title !== name ? session.title : undefined);
      if (session.cost > 0) parts.push(cost(session.cost));
      break;
  }
  // The row's own mark says it, once the processes are read (#440).
  if (session.services > 0 && !isWorking(session.phase) && !session.running?.length)
    parts.push(S.leftRunning(session.services));
  // The row draws the list's reading itself (#215), so the words leave it out.
  return parts.filter((x): x is string => !!x && x.length > 0).join(" · ");
}

/** Idle for five minutes since it last did anything or was looked at: the Clawd dozes. */
export function dozing(session: Session, now: number, lookedAt?: number): boolean {
  if (session.phase !== "idle") return false;
  const last = Math.max(session.lastActive ?? session.phaseSince, session.lookedAt ?? 0, lookedAt ?? 0);
  return now - last >= 300;
}

const THINKING = [
  "Thinking",
  "Pondering",
  "Brewing",
  "Musing",
  "Noodling",
  "Percolating",
  "Simmering",
  "Tinkering",
  "Mulling",
  "Crafting",
  "Conjuring",
  "Pontificating",
  "Ruminating",
  "Churning",
  "Whirring",
  "Cogitating",
];

/** One word per turn, seeded like the Mac (seconds since 2001-01-01) so both show the same. */
export function thinkingWord(turnStarted: number): string {
  const index = ((Math.floor(turnStarted - 978307200) % 16) + 16) % 16;
  return `${THINKING[index]}…`;
}

/** The open items a finished session's last turn left (#404), 0 for any other. */
export const openCount = (session: Session): number =>
  session.phase === "finished" ? (session.handoff?.openCount ?? 0) : 0;

/** A finished turn's notice: "Done after 4m", and " · 2 open" when it left work open (#404). */
export function finishedDetail(session: Session, seconds?: number): string {
  const done = asksYou(session) ? S.asksYou : seconds ? S.finishedAfter(duration(seconds)) : S.finishedNotice;
  const open = openCount(session);
  return open ? `${done} · ${S.handoffOpen(open)}` : done;
}
