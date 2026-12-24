// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// What the groups of Settings' Agents pages (Sessions, Approvals, Phone) say
// in one line while they are folded (#615), and which agents More agents
// lists first. The same as the Mac's AgentPagesSummary.swift.

import { t, tf } from "../i18n";
import { HOOK_AGENTS, type HookAgent, PROVIDER_NAMES, type Provider } from "../sessions/types";
import type { ApprovalRule } from "../sessions/approvalRules";
import type { SessionPrefs } from "../shared/prefs";
import { T } from "./strings";

export const off = () => t("notchAgents.off");
export const none = () => t("windows.settings.agentPages.none");

const joined = (parts: (string | false | undefined)[]) => parts.filter(Boolean).join(" · ");

/** The first few names, then how many more: "api, web, docs +2". */
export function names(all: readonly string[], shown = 3): string {
  if (all.length === 0) return none();
  const rest = all.length - shown;
  return all.slice(0, shown).join(", ") + (rest > 0 ? ` +${rest}` : "");
}

export function placementSummary(prefs: SessionPrefs): string {
  const { placement } = prefs;
  if (placement === "tray") return t("windows.settings.sessions.placementTray");
  return placement === "both"
    ? t("windows.settings.sessions.placementBoth")
    : t("windows.settings.sessions.placementIsland");
}

export function listSummary(prefs: SessionPrefs): string {
  const S = T.sessions;
  const grouping =
    prefs.grouping === "project" ? S.groupByProject : prefs.grouping === "agent" ? S.groupByAgent : S.groupNone;
  return joined([grouping, `${S.recent}: ${prefs.recentEnabled ? S.recentDaysValue(prefs.recentDays) : off()}`]);
}

export function soundsSummary(prefs: SessionPrefs): string {
  return `${t("windows.settings.sessions.sounds.volume")}: ${Math.round(prefs.soundVolume)}%`;
}

export function remindersSummary(prefs: SessionPrefs): string {
  const S = T.sessions;
  if (!prefs.remindPermission && !prefs.remindQuestion && !prefs.remindFinished) return off();
  return joined([
    `${S.remindAfter}: ${S.remindAfterValue(prefs.remindAfter)}`,
    prefs.remindEvery === 0 ? S.remindOnce : S.remindEveryValue(prefs.remindEvery),
  ]);
}

/** A folder by its own name, as a person calls it. */
const folderName = (path: string) =>
  path
    .replace(/[\\/]+$/, "")
    .split(/[\\/]/)
    .pop() || path;

export function foldersSummary(prefs: SessionPrefs): string {
  return names(prefs.quietFolders.map((f) => folderName(f.path)));
}

/** "22:00 to 08:00"; while off, its switch says so. */
export function quietSummary(prefs: SessionPrefs): string | undefined {
  return prefs.quietHours ? tf("windows.settings.agentPages.quietRange", prefs.quietFrom, prefs.quietTo) : undefined;
}

export function keepGoingSummary(prefs: SessionPrefs): string {
  const limit = {
    off: off(),
    ask: t("windows.settings.sessions.continueAfterLimitAsk"),
    always: t("windows.settings.sessions.continueAfterLimitAlways"),
  }[prefs.continueAfterLimit];
  return joined([
    prefs.keepAwakeWhileAgentsWork && t("keepAwakeAutomation.agentWorkToggle"),
    `${t("windows.settings.sessions.continueAfterLimit")}: ${limit}`,
  ]);
}

/** The switch of each agent under More agents. */
export const AGENT_PREF = {
  gemini: "agentGemini",
  copilot: "agentCopilot",
  opencode: "agentOpencode",
  cursor: "agentCursor",
  pi: "agentPi",
  vibe: "agentVibe",
  devin: "agentDevin",
  antigravity: "agentAntigravity",
  grok: "agentGrok",
  zcode: "agentZcode",
  hermes: "agentHermes",
  qwen: "agentQwen",
  droid: "agentDroid",
  cline: "agentCline",
  kimi: "agentKimi",
  kiro: "agentKiro",
  openclaw: "agentOpenclaw",
  goose: "agentGoose",
  aider: "agentAider",
  amp: "agentAmp",
  deepseek: "agentDeepseek",
  codebuddy: "agentCodebuddy",
  commandcode: "agentCommandcode",
  minimax: "agentMinimax",
  mimo: "agentMimo",
  ohmypi: "agentOhmypi",
  qoder: "agentQoder",
  kilo: "agentKilo",
  trae: "agentTrae",
  traecli: "agentTraecli",
} as const satisfies Record<HookAgent, keyof SessionPrefs>;

export function agentsSummary(prefs: SessionPrefs): string {
  const on = HOOK_AGENTS.filter((agent) => prefs[AGENT_PREF[agent]]).length;
  return tf("windows.settings.agentPages.agentsOn", on, HOOK_AGENTS.length);
}

/** The agents found on this computer, then the rest, each in the usual order. */
export function foundFirst(found: ReadonlySet<string>): { here: HookAgent[]; others: HookAgent[] } {
  return {
    here: HOOK_AGENTS.filter((agent) => found.has(agent)),
    others: HOOK_AGENTS.filter((agent) => !found.has(agent)),
  };
}

/** "Allow 2 · Deny 1": how many of the rules that are on do what. */
export function rulesSummary(rules: readonly ApprovalRule[]): string {
  const S = T.sessions;
  if (rules.length === 0) return S.rulesEmpty;
  const count = (action: ApprovalRule["action"]) => rules.filter((r) => r.on && r.action === action).length;
  return (
    joined(
      (["allow", "ask", "deny"] as const).map(
        (action) => count(action) > 0 && `${S.ruleAction(action)} ${count(action)}`,
      ),
    ) || off()
  );
}

/** The agents of `switches` that are on, by name. */
export function agentsOn(prefs: SessionPrefs, switches: readonly (readonly [Provider, keyof SessionPrefs])[]): string {
  const on = switches.filter(([, key]) => prefs[key]).map(([provider]) => PROVIDER_NAMES[provider]);
  return on.length ? names(on, on.length) : off();
}

export function whenSummary(prefs: SessionPrefs): string {
  return prefs.phoneSendAlways
    ? t("windows.settings.sessions.phoneSendAlways")
    : tf("windows.settings.sessions.phoneMinutes", prefs.phoneAwayMinutes);
}

/** A phone channel's state on its card. */
export type ChannelState = "off" | "waiting" | "connected";

export function channelState(
  status: { linked: string | null; linking: unknown; bot: string | null } | null,
  enabled: boolean,
): ChannelState {
  if (status?.linked) return enabled ? "connected" : "off";
  return status?.linking && status.bot ? "waiting" : "off";
}

export function channelStateText(state: ChannelState): string {
  if (state === "connected") return t("notchActivities.connected");
  return state === "waiting" ? t("windows.settings.agentPages.waitingForCode") : off();
}
