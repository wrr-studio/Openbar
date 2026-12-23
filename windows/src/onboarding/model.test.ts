// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { HOOK_AGENTS, PROVIDERS, type HookAgent, type Provider } from "../sessions/types";
import {
  claudeTile,
  codexTile,
  demoFolder,
  demoRounds,
  foundAgents,
  hookAgentTile,
  moreAgents,
  panelEdge,
  settled,
  shouldConnectClaude,
  STEPS,
  tileStates,
  type AgentAnswers,
} from "./model";

const HOOKLESS: readonly HookAgent[] = ["cline", "goose", "aider"];

/** The backend's answers with these agents here and their hooks in. */
function answers(here: readonly Provider[], agents: readonly HookAgent[] = HOOK_AGENTS): AgentAnswers {
  const present = (agent: Provider) => here.includes(agent);
  return {
    claudePresent: present("claude"),
    claude: { installed: present("claude"), error: null },
    claudeFailed: false,
    codex: present("codex") ? "notRunning" : "notFound",
    hooks: agents
      .filter((a) => !HOOKLESS.includes(a))
      .map((agent) => ({ agent, present: present(agent), state: present(agent) ? "installed" : "missing" })),
    hookless: HOOKLESS.map((agent) => ({ agent, present: present(agent) })),
    leftAlone: [],
    failed: new Set(),
  };
}

describe("the agents found and the rest", () => {
  // Trae and Trae CLI are one agent.
  const total = PROVIDERS.length - 1;

  it("shows only Kiro CLI when only Kiro CLI is here", () => {
    const states = tileStates(answers(["kiro"]));
    expect(foundAgents([], states)).toEqual(["kiro"]);
    expect(states.get("kiro")).toBe("connected");
    expect(moreAgents(["kiro"])).toHaveLength(total - 1);
    expect(moreAgents(["kiro"])).not.toContain("kiro");
  });

  it("lists every agent once when nothing is here", () => {
    const states = tileStates(answers([]));
    expect(settled(states)).toBe(true);
    expect(foundAgents([], states)).toEqual([]);
    expect(moreAgents([])).toHaveLength(total);
  });

  it("leaves nothing to count when everything is here", () => {
    const found = foundAgents([], tileStates(answers(PROVIDERS)));
    expect(found).toEqual(PROVIDERS);
    expect(moreAgents(found)).toEqual([]);
  });

  it("puts an agent found later last, so the others keep their places", () => {
    const first = foundAgents([], tileStates(answers(["kiro", "qwen"])));
    expect(foundAgents(first, tileStates(answers(["gemini", "kiro", "qwen"])))).toEqual([...first, "gemini"]);
    expect(foundAgents(first, tileStates(answers(["qwen"])))).toEqual(["qwen"]);
  });

  it("says Cline, Goose and Aider are ready or not here, never checking", () => {
    for (const agent of HOOKLESS) {
      expect(tileStates(answers([agent])).get(agent)).toBe("ready");
      expect(tileStates(answers([])).get(agent)).toBe("missing");
    }
  });

  it("finds a Codex that was installed and never run", () => {
    const fresh = { ...answers([]), hookless: [{ agent: "codex", present: true } as const] };
    expect(tileStates(fresh).get("codex")).toBe("ready");
    expect(tileStates({ ...fresh, codex: "connected" }).get("codex")).toBe("connected");
    expect(tileStates({ ...fresh, codex: null }).get("codex")).toBe("checking");
    expect(tileStates({ ...answers([]), hookless: null }).get("codex")).toBe("checking");
  });

  it("checks only until the backend answered, even for an agent it says nothing about", () => {
    expect(settled(tileStates({ ...answers([]), hookless: null }))).toBe(false);
    expect(settled(tileStates({ ...answers([]), hooks: [], hookless: [] }))).toBe(true);
  });

  it("counts Trae and Trae CLI as one agent", () => {
    expect(moreAgents([])).not.toContain("traecli");
    expect(moreAgents(["traecli"])).not.toContain("trae");
    expect(moreAgents(["trae"])).toHaveLength(total - 1);
  });

  it("doesn't keep connecting an agent the person turned off", () => {
    const off = answers(["kiro"]);
    off.hooks = off.hooks!.map((h) => (h.agent === "kiro" ? { ...h, state: "missing" } : h));
    expect(tileStates(off).get("kiro")).toBe("connecting");
    expect(tileStates({ ...off, leftAlone: ["kiro"] }).get("kiro")).toBe("off");
    // Hooks put in on the way there still say so.
    expect(tileStates({ ...answers(["kiro"]), leftAlone: ["kiro"] }).get("kiro")).toBe("connected");
  });

  it("drops the tile of an agent uninstalled while the step is open, its hooks left behind", () => {
    const gone = answers(["kiro", "qwen"]);
    gone.hooks = gone.hooks!.map((h) => (h.agent === "kiro" ? { ...h, present: false } : h));
    expect(foundAgents(["kiro", "qwen"], tileStates(gone))).toEqual(["qwen"]);
  });

  it("draws the agents of the lists the rest of the app reads", () => {
    expect(PROVIDERS).toEqual(["claude", "codex", ...HOOK_AGENTS]);
    const rust = readFileSync(new URL("../../src-tauri/src/sessions/hook_agents.rs", import.meta.url), "utf8");
    const list = /HOOK_AGENTS: \[Provider; \d+\] = \[([^\]]*)\]/.exec(rust)![1];
    expect([...list.matchAll(/Provider::(\w+)/g)].map((m) => m[1].toLowerCase())).toEqual([...HOOK_AGENTS]);
  });

  it("takes an agent added to the list later", () => {
    const added = "newagent" as HookAgent;
    const agents = [...PROVIDERS, added];
    const states = tileStates(answers([added], [...HOOK_AGENTS, added]), agents);
    expect(foundAgents([], states)).toEqual([added]);
    expect(moreAgents([], agents)).toContain(added);
  });
});

describe("first-run agent tiles", () => {
  it("reads Claude Code from its presence and hooks", () => {
    expect(claudeTile(null, null, false)).toBe("checking");
    expect(claudeTile(true, null, false)).toBe("checking");
    expect(claudeTile(true, { installed: false, error: null }, false)).toBe("connecting");
    expect(claudeTile(true, { installed: true, error: null }, false)).toBe("connected");
    expect(claudeTile(false, { installed: false, error: null }, false)).toBe("missing");
    expect(claudeTile(true, { installed: false, error: null }, true)).toBe("failed");
    // Hooks someone put in by hand count even where no claude command is found.
    expect(claudeTile(false, { installed: true, error: null }, false)).toBe("connected");
  });

  it("connects Claude Code once, only when it is here and lacks the hooks", () => {
    expect(shouldConnectClaude(true, { installed: false, error: null }, false)).toBe(true);
    expect(shouldConnectClaude(true, { installed: false, error: null }, true)).toBe(false);
    expect(shouldConnectClaude(true, { installed: true, error: null }, false)).toBe(false);
    expect(shouldConnectClaude(false, { installed: false, error: null }, false)).toBe(false);
    expect(shouldConnectClaude(null, null, false)).toBe(false);
  });

  it("reads Codex from its app-server", () => {
    expect(codexTile(null)).toBe("checking");
    expect(codexTile("connected")).toBe("connected");
    expect(codexTile("notRunning")).toBe("ready");
    expect(codexTile("notFound")).toBe("missing");
  });

  it("reads the hook agents from their hooks", () => {
    expect(hookAgentTile({ agent: "gemini", state: "installed", present: true }, false)).toBe("connected");
    expect(hookAgentTile({ agent: "gemini", state: "missing", present: true }, false)).toBe("connecting");
    expect(hookAgentTile({ agent: "gemini", state: "outdated", present: true }, false)).toBe("connecting");
    expect(hookAgentTile({ agent: "cursor", state: "missing", present: false }, false)).toBe("missing");
    expect(hookAgentTile({ agent: "copilot", state: "unreadable", present: true }, false)).toBe("failed");
    expect(hookAgentTile({ agent: "copilot", state: "unreadable", present: false }, false)).toBe("missing");
    expect(hookAgentTile({ agent: "opencode", state: "missing", present: true, failure: "denied" }, false)).toBe(
      "failed",
    );
    expect(hookAgentTile({ agent: "opencode", state: "missing", present: true }, true)).toBe("failed");
    // Try again failed, then the service's own round got them in.
    expect(hookAgentTile({ agent: "opencode", state: "installed", present: true }, true)).toBe("connected");
  });

  it("walks the same steps as the Mac, minus what Windows has no use for", () => {
    expect(STEPS).toEqual(["welcome", "agents", "tryIt", "done"]);
  });
});

describe("what the window draws of the system", () => {
  it("plays the demo with Linux's own path and command on Linux (#541)", () => {
    const linux = demoRounds(true);
    expect(linux.map((r) => r.command).join(" ")).not.toMatch(/\brd \/s\b/);
    expect(linux.at(-1)?.command).toBe("rm -rf dist");
    expect(demoFolder("mobile-app", true)).toBe("mobile-app/src");
    // The agents and their projects are the same on both.
    expect(linux.map((r) => [r.provider, r.project])).toEqual(demoRounds(false).map((r) => [r.provider, r.project]));
  });

  it("keeps cmd.exe's command and a backslash on Windows", () => {
    expect(demoRounds(false).at(-1)?.command).toBe("rd /s dist");
    expect(demoFolder("mobile-app", false)).toBe("mobile-app\\src");
  });

  it("draws the bar where the desktop keeps it", () => {
    expect(panelEdge(false, "top")).toBe("bottom");
    expect(panelEdge(true, "bottom")).toBe("bottom");
    expect(panelEdge(true, "top")).toBe("top");
    // Until the backend answers, and in a browser: a Linux panel is at the top more often than not.
    expect(panelEdge(true, null)).toBe("top");
  });
});
