// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { describe, expect, it } from "vitest";

import { usageLabel } from "./Cards";
import { LIMIT_RED, resetTime, USAGE_TINTS, usageTint } from "./format";
import type { LimitWindow } from "./types";
import { sphereDots } from "./UsageParts";

const window = (kind: LimitWindow["kind"], minutes: number | null, scope: string | null = null): LimitWindow => ({
  id: `${kind}.${minutes}`,
  kind,
  minutes,
  scope,
  usedPercent: 40,
  resetsAt: null,
  estimatedResetsAt: null,
});

describe("usage cards", () => {
  it("names Claude's, Codex's and Grok's windows as their own apps do", () => {
    expect(usageLabel("claude", window("session", 300))).toBe("Current session");
    expect(usageLabel("claude", window("weekly", 10_080))).toBe("All models");
    expect(usageLabel("codex", window("session", 300))).toBe("5-hour limit");
    expect(usageLabel("codex", window("weekly", 10_080))).toBe("Weekly limit");
    expect(usageLabel("grok", window("weekly", 10_080))).toBe("Weekly limit");
    // A model's own allowance, another length, or another agent keep the usual names.
    expect(usageLabel("claude", window("weekly", 10_080, "Opus"))).toBe("Week · Opus");
    expect(usageLabel("codex", window("session", 240))).toBe("Session");
    expect(usageLabel("opencode", window("session", 300))).toBe("Session");
  });

  it("turns red only once a window is all but spent", () => {
    expect(usageTint("claude", 0.88)).toBe(USAGE_TINTS.claude);
    expect(usageTint("codex", 0.949)).toBe(USAGE_TINTS.codex);
    expect(usageTint("claude", 0.95)).toBe(LIMIT_RED);
  });

  it("gives the weekday only when the window renews on another day", () => {
    const now = new Date(2026, 11, 4, 10, 0).getTime();
    const later = new Date(2026, 11, 4, 13, 35).getTime();
    const monday = new Date(2026, 11, 7, 11, 21).getTime();
    expect(resetTime(later, now)).not.toMatch(/[A-Za-z]{3}\s/);
    expect(resetTime(later, now)).toMatch(/1:35|13:35/);
    expect(resetTime(monday, now)).toMatch(/^Mon/);
    expect(resetTime(monday, now, true)).not.toMatch(/Mon/);
    // From a week on a weekday would name the wrong one: Grok's month.
    expect(resetTime(new Date(2026, 11, 10, 23, 0).getTime(), now)).toMatch(/^Thu/);
    expect(resetTime(new Date(2026, 11, 11, 0, 5).getTime(), now)).toBe("Dec 11");
    expect(resetTime(new Date(2027, 0, 1).getTime(), now, true)).toBe("Jan 1");
  });

  it("spreads the sphere's dots over its whole surface", () => {
    const dots = sphereDots(210);
    expect(dots).toHaveLength(210);
    for (const dot of dots) expect(Math.hypot(dot.x, dot.y, dot.z)).toBeCloseTo(1, 6);
    // As many dots in the upper half as the lower one.
    expect(dots.filter((d) => d.y > 0)).toHaveLength(105);
  });
});
