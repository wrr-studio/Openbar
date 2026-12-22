// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { describe, expect, it } from "vitest";
import type { AgentSnapshot, LimitWindow } from "../agents/types";
import { scheduledCount } from "./presentation";
import {
  accountReset,
  atFor,
  firstPick,
  offersSendWhenDone,
  orderStarts,
  pickOf,
  promptLine,
  queuedFor,
  typed,
  unsent,
  wrap,
} from "./schedule";
import type { QueuedPrompt, ScheduledStart } from "./types";

const local = (y: number, mo: number, d: number, h: number, mi = 0) => new Date(y, mo, d, h, mi).getTime() / 1000;

const window = (over: Partial<LimitWindow>): LimitWindow => ({
  id: "w",
  kind: "session",
  minutes: 300,
  scope: null,
  usedPercent: 40,
  resetsAt: null,
  estimatedResetsAt: null,
  ...over,
});

const agents = (over: Partial<AgentSnapshot>): AgentSnapshot =>
  ({ limits: {}, claudeAccounts: [], claudeAccountId: null, ...over }) as unknown as AgentSnapshot;

const start = (over: Partial<ScheduledStart>): ScheduledStart => ({
  id: "s",
  at: 0,
  limitReset: false,
  request: {
    folder: "/p",
    configHome: null,
    prompt: "",
    background: true,
    agent: "claude",
    model: null,
    effort: null,
    worktree: false,
    worktreeName: null,
    safeCommands: [],
  },
  project: "p",
  created: 0,
  state: "waiting",
  ...over,
});

const prompt = (over: Partial<QueuedPrompt>): QueuedPrompt => ({
  id: "q",
  session: "a",
  text: "t",
  created: 0,
  provider: "claude",
  project: "p",
  name: "n",
  state: "waiting",
  ...over,
});

describe("start at a time", () => {
  it("names the time today or tomorrow by the computer's clock", () => {
    const now = local(2026, 11, 15, 13, 20);
    expect(atFor("today", { hour: 14, minute: 5 }, now)).toBe(local(2026, 11, 15, 14, 5));
    expect(atFor("tomorrow", { hour: 9, minute: 0 }, now)).toBe(local(2026, 11, 16, 9, 0));
    // Tomorrow across the end of the month and the year.
    expect(atFor("tomorrow", { hour: 0, minute: 30 }, local(2026, 11, 31, 22))).toBe(local(2027, 0, 1, 0, 30));
  });

  it("opens on the next full hour, or tomorrow at midnight late at night", () => {
    expect(firstPick(local(2026, 11, 15, 13, 20))).toEqual({ day: "today", clock: { hour: 14, minute: 0 } });
    expect(firstPick(local(2026, 11, 15, 23, 10))).toEqual({ day: "tomorrow", clock: { hour: 0, minute: 0 } });
  });

  it("reads a scheduled time back for Edit", () => {
    const now = local(2026, 11, 15, 10);
    expect(pickOf(local(2026, 11, 15, 18, 45), now)).toEqual({ day: "today", clock: { hour: 18, minute: 45 } });
    expect(pickOf(local(2026, 11, 16, 7, 5), now)).toEqual({ day: "tomorrow", clock: { hour: 7, minute: 5 } });
  });

  it("steps the fields like a clock and keeps typing in range", () => {
    expect(wrap(24, 24)).toBe(0);
    expect(wrap(-1, 24)).toBe(23);
    expect(wrap(-15, 60)).toBe(45);
    expect(typed("7", 24)).toBe(7);
    expect(typed("99", 24)).toBe(23);
    expect(typed("1a5", 60)).toBe(15);
    expect(typed("", 60)).toBeNull();
    // The last two digits typed count, as in a field that's full.
    expect(typed("123", 60)).toBe(23);
  });
});

describe("when my limit resets", () => {
  const now = 1_000_000;
  const ms = (s: number) => s * 1000;

  it("waits for every spent window, the latest reset", () => {
    const snapshot = agents({
      limits: {
        claude: {
          provider: "claude",
          windows: [
            window({ id: "5h", usedPercent: 100, resetsAt: ms(now + 600) }),
            window({ id: "wk", kind: "weekly", usedPercent: 100, resetsAt: ms(now + 7200) }),
          ],
        },
      } as AgentSnapshot["limits"],
    });
    expect(accountReset("claude", null, snapshot, now)).toBe(now + 7200);
  });

  it("waits for Grok's week or month, never for a limit in money", () => {
    const grok = (used: number) =>
      agents({
        limits: {
          grok: {
            provider: "grok",
            windows: [
              window({ id: "grok.weekly", kind: "weekly", usedPercent: used, resetsAt: ms(now + 90_000) }),
              window({
                id: "grok.spending",
                kind: "other",
                usedPercent: 100,
                resetsAt: ms(now + 900_000),
                spend: { used: 50, limit: 50 },
              }),
            ],
          },
        } as AgentSnapshot["limits"],
      });
    expect(accountReset("grok", null, grok(100), now)).toBe(now + 90_000);
    expect(accountReset("grok", null, grok(10), now)).toBe(now + 90_000);
  });

  it("with nothing spent, takes the session window's next reset", () => {
    const snapshot = agents({
      limits: {
        codex: {
          provider: "codex",
          windows: [
            window({ id: "wk", kind: "weekly", usedPercent: 30, resetsAt: ms(now + 90_000) }),
            window({ id: "5h", usedPercent: 60, resetsAt: ms(now + 1800) }),
          ],
        },
      } as AgentSnapshot["limits"],
    });
    expect(accountReset("codex", null, snapshot, now)).toBe(now + 1800);
  });

  it("reads another Claude account's own windows", () => {
    const snapshot = agents({
      claudeAccountId: "main",
      limits: {
        claude: { provider: "claude", windows: [window({ resetsAt: ms(now + 100) })] },
      } as AgentSnapshot["limits"],
      claudeAccounts: [
        {
          id: "work",
          name: "Work",
          plan: null,
          checking: false,
          failure: null,
          limits: { provider: "claude", windows: [window({ resetsAt: ms(now + 900) })] },
        },
      ] as AgentSnapshot["claudeAccounts"],
    });
    expect(accountReset("claude", "work", snapshot, now)).toBe(now + 900);
    expect(accountReset("claude", "main", snapshot, now)).toBe(now + 100);
    // An account the reading doesn't know offers no reset, rather than another account's.
    expect(accountReset("claude", "gone", snapshot, now)).toBeNull();
  });

  it("offers nothing without a reset to come, or for agents with no limits read", () => {
    const past = agents({
      limits: {
        claude: { provider: "claude", windows: [window({ usedPercent: 100, resetsAt: ms(now - 5) })] },
      } as AgentSnapshot["limits"],
    });
    expect(accountReset("claude", null, past, now)).toBeNull();
    expect(accountReset("gemini", null, past, now)).toBeNull();
  });
});

describe("the lists", () => {
  it("puts what needs an answer first, then the soonest", () => {
    const order = orderStarts([
      start({ id: "late", at: 300 }),
      start({ id: "soon", at: 100 }),
      start({ id: "missed", at: 500, state: "missed" }),
      start({ id: "failed", at: 50, state: "failed" }),
    ]).map((s) => s.id);
    expect(order).toEqual(["failed", "missed", "soon", "late"]);
  });

  it("counts on the closed island what is still to come or to answer", () => {
    const scheduled = [
      start({ id: "a" }),
      start({ id: "b", state: "missed" }),
      start({ id: "c", state: "starting" }),
      start({ id: "d", state: "failed" }),
    ];
    expect(scheduledCount({ scheduled })).toBe(3);
    expect(scheduledCount({})).toBe(0);
  });

  it("keeps a session's queue apart from the prompts left unsent", () => {
    const queued = [
      prompt({ id: "1", session: "a" }),
      prompt({ id: "2", session: "b" }),
      prompt({ id: "3", session: "a", state: "sending" }),
      prompt({ id: "4", session: "a", state: "unsent", reason: "ended" }),
    ];
    expect(queuedFor(queued, "a").map((p) => p.id)).toEqual(["1", "3"]);
    expect(unsent(queued).map((p) => p.id)).toEqual(["4"]);
    expect(queuedFor(undefined, "a")).toEqual([]);
  });

  it("shows a prompt's first line", () => {
    expect(promptLine("  fix the build\nthen run tests")).toBe("fix the build");
    expect(promptLine("   ")).toBe("");
  });
});

describe("Send when done", () => {
  it("shows while the session works and words are written", () => {
    expect(offersSendWhenDone("generating", true, false)).toBe(true);
    expect(offersSendWhenDone("runningTool", true, false)).toBe(true);
  });

  it("stays out of the way otherwise", () => {
    expect(offersSendWhenDone("generating", false, false)).toBe(false);
    expect(offersSendWhenDone("idle", true, false)).toBe(false);
    expect(offersSendWhenDone("finished", true, false)).toBe(false);
    // Pictures only go with Send, now.
    expect(offersSendWhenDone("generating", true, true)).toBe(false);
  });
});
