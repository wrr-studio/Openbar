// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { setRegionalSettings } from "../i18n";

import { beforeEach, describe, expect, it } from "vitest";

beforeEach(() => setRegionalSettings({ preferred: ["en-US"], region: "US", hourCycle: "h12", firstWeekday: 0 }));
import { pageHeight } from "./AgentsPage";
import {
  binding,
  cardWindows,
  contentHeight,
  current,
  focusedLimit,
  heatLevels,
  heatOpacity,
  limitShare,
  orderedCards,
  pace,
  readingShape,
  rowHeight,
  rows,
  shownCards,
  stripReading,
  tiles,
  weekColumns,
  windowLabel,
  limitsAreStale,
  CLAUDE_FRESHNESS,
  streak,
  accountNotes,
  ACCOUNT_STALENESS,
  pageProviders,
  showsCodexAccounts,
  shownBalances,
  limitsProviders,
  spendText,
  restingLimit,
} from "./model";
import { A } from "./strings";
import { emptySnapshot, emptyTotals } from "./store";
import type { LimitFocus, LimitWindow, Limits } from "./types";

const ids = (r: ReturnType<typeof rows>) => r.map((row) => row.map((t) => t.id));

describe("cards and rows (NotchAgentSupport)", () => {
  it("keeps the saved order and appends cards it leaves out", () => {
    expect(orderedCards(["trend", "limits", "trend"])).toEqual([
      "trend",
      "limits",
      "spend",
      "live",
      "models",
      "projects",
      "activity",
      "resets",
    ]);
    expect(shownCards([], ["models", "resets"])).not.toContain("models");
  });

  it("gives every agent that reports limits a card, and Resets only with Codex", () => {
    const list = tiles(["limits", "resets", "spend"], ["claude", "copilot", "grok"]);
    expect(list.map((t) => t.id)).toEqual(["limits.claude", "limits.grok", "spend"]);
    expect(tiles(["resets"], ["codex"]).map((t) => t.id)).toEqual(["resets.codex"]);
  });

  it("pairs cards in reading order at 390 or wider; charts take a row", () => {
    const list = tiles(["limits", "spend", "trend", "live", "models", "activity", "projects"], ["claude", "codex"]);
    expect(ids(rows(list, 496))).toEqual([
      ["limits.claude", "limits.codex"],
      ["spend"],
      ["trend"],
      ["live", "models"],
      ["activity"],
      ["projects"],
    ]);
    expect(rows(list, 389).every((row) => row.length === 1)).toBe(true);
  });

  it("measures rows 96 tall, 136 for usage cards, 118 for charts, 10 apart", () => {
    const list = rows(tiles(["limits", "trend", "spend", "live"], ["claude", "codex"]), 496);
    expect(list.map(rowHeight)).toEqual([136, 118, 96]);
    expect(contentHeight(list)).toBe(136 + 118 + 96 + 20);
    // A usage card left alone, or paired with another card, keeps its height.
    expect(rows(tiles(["limits", "spend"], ["claude"]), 496).map(rowHeight)).toEqual([136]);
    expect(contentHeight([])).toBe(0);
  });

  it("gives each added Codex home a card in Codex's place, and the Resets card names its account", () => {
    const list = tiles(["limits", "resets", "spend"], ["claude", "codex"], ["a", "b"]);
    expect(list.map((t) => t.id)).toEqual([
      "limits.claude",
      "limits.codex.a",
      "limits.codex.b",
      "resets.codex",
      "spend",
    ]);
    expect(list.filter((t) => t.account).map((t) => t.account)).toEqual(["a", "b"]);
    expect(list.find((t) => t.card === "resets")?.namesDefaultAccount).toBe(true);
    expect(tiles(["resets"], ["codex"])[0]?.namesDefaultAccount).toBe(false);
    // Without Codex read, the homes have no cards at all.
    expect(tiles(["limits", "resets"], ["claude"], ["a"]).map((t) => t.id)).toEqual(["limits.claude"]);
  });

  it("measures rows with an account's usage card 156 tall, and the Resets card beside them 116", () => {
    const list = rows(tiles(["limits", "resets", "spend", "trend"], ["claude", "codex"], ["a"]), 496);
    expect(ids(list)).toEqual([["limits.claude", "limits.codex.a"], ["resets.codex", "spend"], ["trend"]]);
    expect(list.map(rowHeight)).toEqual([156, 116, 118]);
    expect(rowHeight(rows(tiles(["spend", "live"], []), 496)[0]!)).toBe(96);
  });

  it("shows Codex for its added homes even before it left a log", () => {
    const snapshot = emptySnapshot();
    const enabled = { claude: true, codex: true, opencode: true, copilot: true, grok: true };
    expect(pageProviders(snapshot, enabled)).toEqual([]);
    expect(pageProviders(snapshot, enabled, true)).toEqual(["codex"]);
    expect(pageProviders(snapshot, { ...enabled, codex: false }, true)).toEqual([]);
    expect(showsCodexAccounts(true, [])).toBe(true);
    expect(showsCodexAccounts(true, ["limits"])).toBe(false);
    expect(showsCodexAccounts(false, [])).toBe(false);
  });

  it("puts a failure in place of the windows or under them, never both", () => {
    expect(accountNotes(false, true, "Failed", null)).toEqual({ placeholder: A.loading, caption: null });
    expect(accountNotes(false, false, "Failed", null)).toEqual({ placeholder: "Failed", caption: null });
    expect(accountNotes(false, false, null, null)).toEqual({ placeholder: A.accountRefreshHint, caption: null });
    expect(accountNotes(true, false, "Failed", "Updated 1m")).toEqual({ placeholder: null, caption: "Failed" });
    expect(accountNotes(true, true, null, "Updated 1m")).toEqual({ placeholder: null, caption: "Updated 1m" });
  });

  it("asks the island for the cards' height up to the budget, 140 when empty", () => {
    expect(pageHeight(false, 2, 400, 264)).toBeNull();
    expect(pageHeight(true, 0, 0, 264)).toBe(140);
    expect(pageHeight(true, 2, 0, 264)).toBe(140);
    expect(pageHeight(true, 2, 224, 264)).toBe(224);
    expect(pageHeight(true, 2, 430, 264)).toBe(264);
  });
});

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
const limits = (windows: LimitWindow[]): Limits => ({ provider: "claude", windows, observedAt: 0, source: "account" });

describe("limit windows (AgentLimitSupport)", () => {
  const now = 10 * 3_600_000;

  it("a window whose reset passed has nothing spent", () => {
    expect(current(window({ resetsAt: now - 1 }), now).usedPercent).toBe(0);
    expect(current(window({ resetsAt: now + 1 }), now).usedPercent).toBe(40);
  });

  it("places the pace tick at the elapsed share of the window", () => {
    expect(pace(window({ resetsAt: now + 150 * 60_000 }), now)).toBeCloseTo(0.5);
    expect(pace(window({ resetsAt: null }), now)).toBeNull();
  });

  it("binds on the most spent window, the later reset on a tie", () => {
    const a = window({ id: "a", usedPercent: 60, resetsAt: now + 1000 });
    const b = window({ id: "b", kind: "weekly", usedPercent: 60, resetsAt: now + 5000 });
    expect(binding(limits([a, b]), now)?.id).toBe("b");
  });

  it("focuses the chosen plan-wide window, never a model's own", () => {
    const session = window({ id: "s", usedPercent: 10 });
    const opus = window({ id: "o", kind: "weekly", scope: "Opus", usedPercent: 90 });
    const week = window({ id: "w", kind: "weekly", usedPercent: 30 });
    expect(focusedLimit(limits([session, opus, week]), "weekly", now)?.id).toBe("w");
    expect(focusedLimit(limits([session, opus]), "weekly", now)?.id).toBe("o");
    expect(focusedLimit(limits([session, opus, week]), "mostUsed", now)?.id).toBe("o");
  });

  it("shows the session and the most spent longer window", () => {
    const list = cardWindows(
      limits([
        window({ id: "s" }),
        window({ id: "w", kind: "weekly", usedPercent: 20 }),
        window({ id: "o", kind: "weekly", scope: "Opus", usedPercent: 70 }),
      ]),
      now,
    );
    expect(list.map((w) => w.id)).toEqual(["s", "o"]);
  });

  it("keeps a row for the limit in the ring, the one the closed island shows (#619)", () => {
    const session = (usedPercent: number, resetsAt = now + 1000) => window({ id: "s", usedPercent, resetsAt });
    const week = (usedPercent: number, resetsAt = now + 9000) =>
      window({ id: "w", kind: "weekly", usedPercent, resetsAt });
    const opus = (usedPercent: number, resetsAt = now + 5000) =>
      window({ id: "o", kind: "weekly", scope: "Opus", usedPercent, resetsAt });
    const cases: [LimitWindow[], LimitFocus, string, string[]][] = [
      [[session(9), week(96)], "mostUsed", "w", ["s", "w"]],
      [[session(96), week(9)], "mostUsed", "s", ["s", "w"]],
      [[session(60), week(60)], "mostUsed", "w", ["s", "w"]],
      [[session(10), week(30), opus(90)], "mostUsed", "o", ["s", "o"]],
      // On a tie the later reset binds, whichever is listed first.
      [[session(10), opus(60), week(60)], "mostUsed", "w", ["s", "w"]],
      // A limit that renewed has nothing spent, whatever it last read.
      [[session(40), week(96, now - 1)], "mostUsed", "s", ["s", "w"]],
      [[session(9), week(96)], "session", "s", ["s", "w"]],
      [[session(96), week(9)], "weekly", "w", ["s", "w"]],
      // The chosen week keeps its row though Opus is closer to running out.
      [[session(10), week(30), opus(90)], "weekly", "w", ["s", "w"]],
      [[week(30)], "session", "w", ["w"]],
    ];
    for (const [windows, focus, headline, rows] of cases) {
      const reading = limits(windows);
      expect(focusedLimit(reading, focus, now)?.id).toBe(headline);
      expect(cardWindows(reading, now, focus).map((w) => w.id)).toEqual(rows);
      const snapshot = { ...emptySnapshot(), limits: { claude: reading } };
      expect(restingLimit(snapshot, focus, now)?.window.id).toBe(headline);
      // Beside a working agent the closed island reads the ring's number, as left or used.
      const used = focusedLimit(reading, focus, now)!.usedPercent;
      const live = {
        id: "a",
        provider: "claude" as const,
        started: now,
        lastActivity: now,
        model: "",
        project: "",
        tokens: emptyTotals().tokens,
        cost: 0,
      };
      const working = { ...snapshot, live: [live] };
      expect(stripReading(working, "limit", "remaining", focus, now)).toBe(`${100 - used}%`);
      expect(stripReading(working, "limit", "used", focus, now)).toBe(`${used}%`);
    }
    expect(focusedLimit(undefined, "mostUsed", now)).toBeNull();
  });

  const money = (id: string, used: number, limit: number) =>
    window({ id, kind: "other", minutes: null, usedPercent: (used / limit) * 100, spend: { used, limit } });

  it("gives Grok's second row to the limit in money closest to running out", () => {
    const week = window({ id: "grok.weekly", kind: "weekly", usedPercent: 20 });
    const payg = money("grok.payg", 5, 50);
    const team = money("grok.spending", 90, 100);
    const shown = (list: LimitWindow[]) => cardWindows(limits(list), now).map((w) => w.id);
    expect(shown([week, payg, team])).toEqual(["grok.weekly", "grok.spending"]);
    expect(shown([payg])).toEqual(["grok.payg"]);
    // Where a session and a longer window fill both rows, money waits.
    expect(shown([window({ id: "s" }), week, team])).toEqual(["s", "grok.weekly"]);
    expect(windowLabel(payg)).toBe("Pay as you go");
    expect(windowLabel(team)).toBe("API spending limit");
    expect(spendText({ used: 3.55, limit: 50 })).toBe("$3.55 / $50");
    expect(spendText({ used: 99.99, limit: 100 })).toBe("$99 / $100");
    expect(spendText({ used: 0, limit: 5 })).toBe("$0.00 / $5.00");
  });

  it("never lets a limit in money stand for a plan that has its own", () => {
    const week = window({ id: "grok.weekly", kind: "weekly", usedPercent: 20 });
    const team = money("grok.spending", 90, 100);
    expect(binding(limits([week, team]), now)?.id).toBe("grok.weekly");
    expect(focusedLimit(limits([week, team]), "session", now)?.id).toBe("grok.weekly");
    // Someone with only an API team still sees how close its limit is.
    expect(binding(limits([team]), now)?.id).toBe("grok.spending");
    const snapshot = { ...emptySnapshot(), limits: { grok: { ...limits([week, team]), provider: "grok" as const } } };
    expect(restingLimit(snapshot, "mostUsed", now)?.window.id).toBe("grok.weekly");
  });

  it("names windows and reads their share", () => {
    expect(windowLabel(window({}))).toBe("Session");
    expect(windowLabel(window({ kind: "weekly", scope: "Opus" }))).toBe("Week · Opus");
    expect(windowLabel(window({ kind: "other", minutes: 1440 }))).toBe("1d");
    expect(windowLabel(window({ kind: "other", minutes: null }))).toBe("Limit");
    expect(limitShare(window({ usedPercent: 80 }), "remaining")).toBe("20% left");
    expect(limitShare(window({ usedPercent: 80 }), "used")).toBe("80% used");
  });
});

describe("strip reading", () => {
  const now = 1_000_000_000;
  const snapshot = emptySnapshot();
  snapshot.live = [
    {
      id: "a",
      provider: "codex",
      started: now - 754_000,
      lastActivity: now,
      model: "",
      project: "",
      tokens: { input: 1_180_000, cacheWrite: 0, cacheRead: 0, output: 20_000, reasoning: 0 },
      cost: 4.56,
    },
  ];

  it("reads elapsed time, tokens written, cost or the focused limit", () => {
    expect(stripReading(snapshot, "elapsed", "remaining", "mostUsed", now)).toBe("12:34");
    expect(stripReading(snapshot, "tokens", "remaining", "mostUsed", now)).toBe("20K");
    expect(stripReading(snapshot, "cost", "remaining", "mostUsed", now)).toBe("$4.56");
    // No limits known: the time elapsed stands in.
    expect(stripReading(snapshot, "limit", "remaining", "mostUsed", now)).toBe("12:34");
    snapshot.limits.codex = { ...limits([window({ usedPercent: 30 })]), provider: "codex" };
    expect(stripReading(snapshot, "limit", "remaining", "mostUsed", now)).toBe("70%");
    expect(stripReading(snapshot, "limit", "used", "mostUsed", now)).toBe("30%");
  });

  it("measures on the reading's shape", () => {
    expect(readingShape("12:34")).toBe(readingShape("59:59"));
    expect(readingShape("1:00:00")).not.toBe(readingShape("59:59"));
  });
});

describe("activity heatmap", () => {
  it("shades by quartile of the active days", () => {
    const levels = heatLevels([0, 1, 2, 3, 4, 0]);
    expect(levels).toEqual([2, 3, 4]);
    expect(heatOpacity(0, levels)).toBe(0.07);
    expect(heatOpacity(1, levels)).toBe(0.28);
    expect(heatOpacity(4, levels)).toBe(0.65);
    expect(heatOpacity(9, levels)).toBe(0.9);
  });

  it("lays days into weeks from the first weekday", () => {
    // 2026-10-19 is a Monday.
    const days = Array.from({ length: 10 }, (_, i) => ({ start: new Date(2026, 9, 19 + i).getTime() }));
    const weeks = weekColumns(days, 1);
    expect(weeks).toHaveLength(2);
    expect(weeks[0]![0]).toBe(days[0]);
    expect(weekColumns(days, 0)[0]![1]).toBe(days[0]);
  });
});

describe("activity streak and limit freshness", () => {
  const day = (requests: number) => ({
    start: 0,
    byProvider: requests ? { claude: { ...emptyTotals(), requests } } : {},
  });
  const withDays = (requests: number[]) => ({ ...emptySnapshot(), days: requests.map(day) });

  it("counts days in a row with use, today only once it has some", () => {
    expect(streak(withDays([1, 0, 3, 2, 5]))).toBe(3);
    expect(streak(withDays([1, 0, 3, 2, 0]))).toBe(2);
    expect(streak(withDays([4, 0, 0]))).toBe(0);
    expect(streak(withDays([]))).toBe(0);
  });

  it("calls only Claude's limits stale, after half an hour", () => {
    const limits = { observedAt: 1_000 } as Limits;
    expect(limitsAreStale(limits, "claude", 1_000 + CLAUDE_FRESHNESS - 1)).toBe(false);
    expect(limitsAreStale(limits, "claude", 1_000 + CLAUDE_FRESHNESS)).toBe(true);
    expect(limitsAreStale(limits, "codex", 1_000 + 10 * CLAUDE_FRESHNESS)).toBe(false);
    expect(limitsAreStale(limits, "grok", 1_000 + CLAUDE_FRESHNESS)).toBe(true);
    expect(limitsAreStale(undefined, "claude", 1e12)).toBe(false);
    // An account card's reading after two missed checks.
    expect(limitsAreStale(limits, "codex", 1_000 + ACCOUNT_STALENESS - 1, true)).toBe(false);
    expect(limitsAreStale(limits, "codex", 1_000 + ACCOUNT_STALENESS, true)).toBe(true);
    expect(limitsAreStale(null, "codex", 1e12, true)).toBe(false);
  });
});

describe("an agent's money (#602)", () => {
  const credit = { id: "grok.plan" as const, provider: "grok" as const, amount: 12.4, estimated: false };
  const grok = (failure: "missing" | "noPlan" | null, added: boolean) => ({
    checkedAt: null,
    failure,
    team: { added, checking: false, checkedAt: null, failure: null },
  });

  it("shows a balance only while its agent is on", () => {
    const snapshot = { ...emptySnapshot(), balances: [credit] };
    expect(shownBalances(snapshot, ["claude", "grok"])).toEqual([credit]);
    expect(shownBalances(snapshot, ["claude"])).toEqual([]);
    expect(shownBalances(emptySnapshot(), ["grok"])).toEqual([]);
  });

  it("makes the Spend card taller by a line per balance", () => {
    const height = (balances: number) => {
      const list = tiles(["spend"], ["grok"], [], [], balances);
      return rowHeight(list);
    };
    expect(height(1) - height(0)).toBe(20);
    expect(height(2) - height(0)).toBe(40);
  });

  it("gives an API team alone a Grok card only once it has a limit", () => {
    const alone = { ...emptySnapshot(), grok: grok("missing", true) } as ReturnType<typeof emptySnapshot>;
    expect(limitsProviders(alone, ["claude", "copilot", "grok"])).toEqual(["claude"]);
    const limited = {
      ...alone,
      limits: { grok: { ...limits([]), provider: "grok" as const } },
    } as ReturnType<typeof emptySnapshot>;
    expect(limitsProviders(limited, ["claude", "grok"])).toEqual(["claude", "grok"]);
    // Without a team, a missing CLI still says so on its card.
    const missing = { ...emptySnapshot(), grok: grok("missing", false) } as ReturnType<typeof emptySnapshot>;
    expect(limitsProviders(missing, ["grok"])).toEqual(["grok"]);
  });
});
