// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// What each agent's tile in the first-run window says (#168), as the Mac's
// OnboardingAgentTiles: the agents found connect by themselves while the step
// is open, the rest are counted and listed below them (#614).

import { PROVIDERS, type HookAgent, type Provider } from "../sessions/types";

export type TileState = "checking" | "connecting" | "connected" | "ready" | "off" | "missing" | "failed";

export interface ClaudeHooks {
  installed: boolean;
  error: string | null;
}

export type CodexStatus = "connected" | "notRunning" | "notFound";

export interface AgentHooks {
  agent: HookAgent;
  state: "installed" | "outdated" | "missing" | "unreadable";
  present: boolean;
  failure?: string;
}

/** Claude Code: its hooks go in from the window, once it is found. */
export function claudeTile(present: boolean | null, hooks: ClaudeHooks | null, failed: boolean): TileState {
  if (present === null || hooks === null) return "checking";
  if (hooks.installed) return "connected";
  if (failed) return "failed";
  return present ? "connecting" : "missing";
}

/** Codex needs nothing installed: its app-server is heard or not. */
export function codexTile(status: CodexStatus | null): TileState {
  switch (status) {
    case null:
      return "checking";
    case "connected":
      return "connected";
    case "notRunning":
      return "ready";
    case "notFound":
      return "missing";
  }
}

/** An agent the island puts nothing into (Codex, Cline, Goose, Aider): it is here or it isn't. */
export interface AgentPresence {
  agent: Provider;
  present: boolean;
}

/** The hook agents get their hooks from the service by themselves. */
export function hookAgentTile(status: AgentHooks, failed: boolean): TileState {
  // Uninstalled agents leave their hooks behind: those are no tile.
  if (!status.present) return "missing";
  if (status.failure || status.state === "unreadable") return "failed";
  if (status.state === "installed") return "connected";
  return failed ? "failed" : "connecting";
}

/** What the backend said about the agents; null until it answered. */
export interface AgentAnswers {
  claudePresent: boolean | null;
  claude: ClaudeHooks | null;
  claudeFailed: boolean;
  codex: CodexStatus | null;
  hooks: readonly AgentHooks[] | null;
  hookless: readonly AgentPresence[] | null;
  /** The agents here that the service won't connect: switched off, or their hooks taken out in Settings. */
  leftAlone: readonly string[];
  failed: ReadonlySet<string>;
}

export type TileStates = ReadonlyMap<Provider, TileState>;

/** Every agent's state. One no answer names isn't here, rather than being looked for forever. */
export function tileStates(a: AgentAnswers, agents: readonly Provider[] = PROVIDERS): TileStates {
  const state = (provider: Provider): TileState => {
    if (provider === "claude") return claudeTile(a.claudePresent, a.claude, a.claudeFailed);
    // Codex makes its folder on its first run; before that its command says it is here.
    if (provider === "codex" && a.codex !== "notFound") return codexTile(a.codex);
    if (!a.hooks || !a.hookless) return "checking";
    const hooks = a.hooks.find((h) => h.agent === provider);
    if (hooks) {
      const tile = hookAgentTile(hooks, a.failed.has(provider));
      return tile === "connecting" && a.leftAlone.includes(provider) ? "off" : tile;
    }
    return a.hookless.some((h) => h.agent === provider && h.present) ? "ready" : "missing";
  };
  return new Map(agents.map((provider) => [provider, state(provider)]));
}

export function settled(states: TileStates): boolean {
  return ![...states.values()].includes("checking");
}

/** The agents found, in the order they were: one found later goes last, so the others keep their places. */
export function foundAgents(before: readonly Provider[], states: TileStates): Provider[] {
  const here = [...states].filter(([, s]) => s !== "missing" && s !== "checking").map(([p]) => p);
  return [...before.filter((p) => here.includes(p)), ...here.filter((p) => !before.includes(p))];
}

/** Trae and Trae CLI are one agent, as openbar.run counts them. */
const counted = (provider: Provider): Provider => (provider === "traecli" ? "trae" : provider);

/** The other agents Openbar works with, each once. */
export function moreAgents(found: readonly Provider[], agents: readonly Provider[] = PROVIDERS): Provider[] {
  const here = new Set(found.map(counted));
  return [...new Set(agents.map(counted))].filter((p) => !here.has(p));
}

/** Whether Claude Code's hooks should be put in now: found, missing, not yet asked. */
export function shouldConnectClaude(present: boolean | null, hooks: ClaudeHooks | null, asked: boolean): boolean {
  return present === true && hooks !== null && !hooks.installed && !asked;
}

export type Step = "welcome" | "agents" | "tryIt" | "done";
export const STEPS: readonly Step[] = ["welcome", "agents", "tryIt", "done"];

export interface DemoRound {
  provider: Provider;
  project: string;
  command: string;
}

/** The requests the drawn island plays, each round another agent; the last one's command is this system's own. */
export function demoRounds(linux: boolean): DemoRound[] {
  return [
    { provider: "claude", project: "checkout-api", command: "npm test" },
    { provider: "codex", project: "mobile-app", command: "dotnet build" },
    { provider: "gemini", project: "landing-page", command: "git push" },
    { provider: "opencode", project: "infra", command: "terraform plan" },
    { provider: "copilot", project: "docs-site", command: "bun run build" },
    linux
      ? { provider: "cursor", project: "design-system", command: "rm -rf dist" }
      : { provider: "cursor", project: "design-system", command: "rd /s dist" },
  ];
}

/** The folder the demo's agent reads, as this system writes a path. */
export const demoFolder = (project: string, linux: boolean) => `${project}${linux ? "/" : "\\"}src`;

/** Where the last step draws the desktop's bar: Windows' taskbar is at the bottom, a Linux panel where the desktop keeps it. */
export type PanelEdge = "top" | "bottom";

export function panelEdge(linux: boolean, answer: unknown): PanelEdge {
  if (!linux) return "bottom";
  return answer === "bottom" ? "bottom" : "top";
}
