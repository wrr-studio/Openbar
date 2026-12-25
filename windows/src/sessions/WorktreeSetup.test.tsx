// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import cases from "../../src-tauri/src/sessions/worktree_setup_cases.json";
import { startNote } from "./Later";
import { scheduledCount } from "./presentation";
import { asksFor, namesLine, orderStarts } from "./schedule";
import type { ScheduledStart, WorktreeSetup, WorktreeSetupOverview } from "./types";
import { cleanedPattern, SetupPanel, WorktreeSetupOptions, type WorktreeSetupState } from "./WorktreeSetup";

const made = (over: Partial<WorktreeSetup> = {}): WorktreeSetup => ({
  worktree: "/p/.openbar/worktrees/fix",
  name: "fix",
  command: "npm ci",
  copied: [".env"],
  copiedCount: 1,
  missed: [],
  began: 0,
  output: "npm error code E404",
  code: null,
  ...over,
});

const start = (over: Partial<ScheduledStart>): ScheduledStart => ({
  id: "s",
  at: 0,
  limitReset: false,
  request: {
    folder: "/p",
    configHome: null,
    prompt: "",
    background: true,
    agent: "codex",
    model: null,
    effort: null,
    worktree: true,
    worktreeName: null,
    safeCommands: [],
  },
  project: "p",
  created: 0,
  state: "settingUp",
  setup: made(),
  ...over,
});

describe("a new worktree's setup", () => {
  it("takes the same patterns the service does", () => {
    for (const { text, expect: wanted } of cases.patterns) expect(cleanedPattern(text), text).toBe(wanted);
  });

  it("says how the setup goes on the row", () => {
    const note = (over: Partial<ScheduledStart>) => startNote(start(over), 0, "en-US");
    expect(note({})).toBe("Setting up: npm ci");
    expect(note({ state: "setupFailed", setup: made({ code: 1 }) })).toBe("Setup failed with code 1");
    expect(note({ state: "setupFailed" })).toBe("Setup stopped early");
    expect(note({ state: "setupFailed", reason: "copy" })).toBe("Some files couldn’t be copied");
    expect(note({ state: "setupFailed", reason: "notRun" })).toBe("The setup command couldn’t start");
    expect(note({ state: "setupFailed", reason: "interrupted" })).toBe("Openbar quit during setup");
  });

  it("asks before starting only once it failed, and lists that first", () => {
    const running = start({ id: "a" });
    const failed = start({ id: "b", state: "setupFailed", at: 9 });
    expect([asksFor(running), asksFor(failed)]).toEqual([false, true]);
    expect(orderStarts([running, failed]).map((s) => s.id)).toEqual(["b", "a"]);
    expect(scheduledCount({ scheduled: [running, failed] })).toBe(2);
    const text = (s: ScheduledStart) => renderToStaticMarkup(<SetupPanel start={s} />);
    expect(text(running)).toContain("npm error code E404");
    expect(text(running)).not.toContain("Start anyway");
    for (const said of ["Try again", "Start anyway", "Cancel", "Copied: .env"]) expect(text(failed)).toContain(said);
    // The agent itself didn't start: the row is an ordinary failed one again.
    expect(text(start({ state: "failed" }))).toBe("");
  });

  it("names a few files and counts the rest", () => {
    expect(namesLine([".env"], 1)).toBe(".env");
    expect(namesLine(["a", "b", "c", "d"], 40)).toBe("a, b, c +37");
  });

  it("shows what is copied and offers what isn't", () => {
    const overview: WorktreeSetupOverview = {
      root: "/p",
      shared: [".env"],
      copy: ["certs/"],
      suggested: [".env.local"],
      files: [".env", "certs/dev.pem"],
      command: "",
      commands: [{ command: "npm ci", source: "package-lock.json" }],
      claudeHook: true,
    };
    const setup = { overview, command: "" } as WorktreeSetupState;
    const page = (claude: boolean) => renderToStaticMarkup(<WorktreeSetupOptions setup={setup} claude={claude} />);
    for (const said of [".env, certs/dev.pem", ".env.local", "Suggested by package-lock.json"])
      expect(page(false)).toContain(said);
    // The hook makes only Claude Code's worktrees.
    expect(page(true)).toContain("WorktreeCreate");
    expect(page(true)).not.toContain(".env.local");
  });
});
