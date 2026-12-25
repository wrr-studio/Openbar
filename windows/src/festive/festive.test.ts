// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The holiday look's arithmetic. Tests/FestiveTests.swift checks the Mac's
// copy against the same numbers.

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { type Edge, hoverPulse, makeGeometry } from "../island/geometry";
import { DEFAULT_SETTINGS } from "../island/settings";
import { useIsland } from "../island/store";
import type { Session } from "../sessions/types";
import { bridge, type HitRect } from "../shared/bridge";
import { untilBeat } from "./beat";
import { Flurry, flakeLook, flurryRate, flurrySky, REACH } from "./flurry";
import { brushes } from "./FairyLights";
import { Hanging, lightRects } from "./hanging";
import { floorOf, onControl } from "./Scene";
import { paintLights } from "./lightsPainter";
import { AMBER, BULB_COLORS, DEPTH, FINISHED, FRONT, lightString, lit, shownColor, Swing, within } from "./lights";
import { dayKey, festiveOn, inSeason, nextNewYear, nextSeasonChange, presentDays, winterOf } from "./season";
import { dressTray, followNewYear } from "./service";
import { Fireworks, passLength, sleighAt } from "./sky";
import { capPaths } from "./SnowCap";
import { ballRadius, type Ground, hangAt, makePile, SnowField } from "./snow";
import {
  DRESSED,
  FALLS_AFTER,
  MOST_PRESENTS,
  presentAt,
  presentsFor,
  Snowman,
  SNOWMAN,
  SNOWMAN_COLORS,
  snowmanCells,
  STILL_POSE,
} from "./snowman";
import { festiveParts, followFestive, resetFestive, useFestive } from "./store";
import { type Tally, tallied } from "./tally";

/** The same numbers every run. */
function dice(seed = 7) {
  let state = seed;
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 2 ** 32;
  };
}

const screen = { width: 1920, height: 1080 };
const notch = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "notch", layout: "spacious" });
const capsule = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "capsule", layout: "spacious" });

describe("the season", () => {
  it("runs from 1 December through 7 January", () => {
    expect(inSeason(new Date(2026, 10, 30, 23, 59))).toBe(false);
    expect(inSeason(new Date(2026, 11, 1))).toBe(true);
    expect(inSeason(new Date(2027, 0, 7, 23, 59))).toBe(true);
    expect(inSeason(new Date(2027, 0, 8))).toBe(false);
    expect(festiveOn("always", new Date(2026, 6, 1))).toBe(true);
    expect(festiveOn("never", new Date(2026, 11, 24))).toBe(false);
  });

  it("knows the next midnight it starts or ends at", () => {
    expect(new Date(nextSeasonChange(new Date(2026, 5, 1)))).toEqual(new Date(2026, 11, 1));
    expect(new Date(nextSeasonChange(new Date(2026, 11, 24)))).toEqual(new Date(2027, 0, 8));
    expect(new Date(nextSeasonChange(new Date(2027, 0, 3)))).toEqual(new Date(2027, 0, 8));
    expect(new Date(nextNewYear(new Date(2026, 11, 31, 23, 59)))).toEqual(new Date(2027, 0, 1));
  });

  it("counts January to the winter that began the year before", () => {
    expect(winterOf(new Date(2026, 11, 24))).toBe(2026);
    expect(winterOf(new Date(2027, 0, 3))).toBe(2026);
    expect(presentDays(new Date(2026, 11, 23))).toBe(false);
    expect(presentDays(new Date(2026, 11, 24))).toBe(true);
    expect(presentDays(new Date(2026, 11, 26))).toBe(true);
    expect(dayKey(new Date(2027, 0, 3))).toBe("2027-01-03");
  });
});

describe("what is on", () => {
  const settings = {
    festive: "season",
    festiveSnow: true,
    festiveLights: false,
    festiveOutfits: true,
    festiveVisits: true,
  } as const;
  afterEach(() => {
    resetFestive();
    vi.useRealTimers();
  });

  it("follows each switch in season and nothing out of it", () => {
    expect(festiveParts(settings, new Date(2026, 11, 24))).toEqual({
      on: true,
      snow: true,
      lights: false,
      outfits: true,
      visits: true,
    });
    expect(Object.values(festiveParts(settings, new Date(2026, 6, 1))).some(Boolean)).toBe(false);
    expect(Object.values(festiveParts({ ...settings, festive: "never" }, new Date(2026, 11, 24))).some(Boolean)).toBe(
      false,
    );
  });

  it("comes and goes by itself at the season's midnights", () => {
    vi.useFakeTimers({ now: new Date(2026, 10, 30, 23, 59, 50) });
    followFestive(settings);
    expect(useFestive.getState().on).toBe(false);
    vi.advanceTimersByTime(15_000);
    expect(useFestive.getState().snow).toBe(true);
    vi.setSystemTime(new Date(2027, 0, 7, 23, 59, 50));
    followFestive(settings);
    vi.advanceTimersByTime(15_000);
    expect(useFestive.getState().on).toBe(false);
  });

  it("is on by default, in season only", () => {
    expect(DEFAULT_SETTINGS.festive).toBe("season");
    expect(DEFAULT_SETTINGS.festiveSnow && DEFAULT_SETTINGS.festiveLights && DEFAULT_SETTINGS.festiveOutfits).toBe(
      true,
    );
  });
});

describe("finished turns", () => {
  const day = new Date(2026, 11, 24, 12);
  const at = (hour: number, minute = 0) => new Date(2026, 11, 24, hour, minute).getTime() / 1000;
  const session = (id: string, ended: number, more: Partial<Session> = {}) =>
    ({ id, phase: "idle", turnCompleted: true, turnStarted: ended - 60, turnEndedAt: ended, ...more }) as Session;
  const none: Tally = { day: "", count: 0, last: 0 };

  it("counts each once, and only today's", () => {
    const sessions = [session("a", at(9)), session("b", at(10)), session("old", at(9) - 86400)];
    const first = tallied(none, sessions, day);
    expect(first).toEqual({ day: "2026-12-24", count: 2, last: at(10) });
    expect(tallied(first, sessions, day)).toBe(first);
    expect(tallied(first, [...sessions, session("a", at(11))], day).count).toBe(3);
  });

  it("leaves out failed and running turns, and starts over the next day", () => {
    const failed = session("f", at(9), { failedAt: at(9) });
    const running = session("r", at(9), { phase: "generating" });
    expect(tallied(none, [failed, running], day).count).toBe(0);
    const kept: Tally = { day: "2026-12-23", count: 9, last: at(9) - 86400 };
    expect(tallied(kept, [session("a", at(9))], day)).toEqual({ day: "2026-12-24", count: 1, last: at(9) });
  });
});

describe("the floor", () => {
  const size = { width: 620, height: 300 };
  const on = (edge: Edge, geometry = notch) => {
    const { x, y, width, radius } = floorOf({ geometry, size, edge });
    return { left: x, right: x + width, y, radius };
  };

  it("lies between the corners at the top and at the bottom of the display", () => {
    const top = on("top");
    expect(top.left).toBeGreaterThan(0);
    expect(top.left + top.right).toBeCloseTo(size.width);
    expect(top.y).toBe(300);
    expect(on("bottom")).toMatchObject({ left: 0, right: 620, y: 300 });
    // A capsule floats, so its snow keeps off the display's edge.
    expect(on("bottom", capsule).y).toBe(300 - capsule.floatingGap!);
  });

  it("runs on past the display's edge under a notch on a side, and stays inside a capsule", () => {
    const [left, right, floating] = [on("left"), on("right"), on("left", capsule)];
    expect(left).toMatchObject({ left: -left.radius, right: 620, y: 300 });
    expect(right).toMatchObject({ left: 0, right: 620 + right.radius, y: 300 });
    expect(left.radius).toBeGreaterThan(8);
    expect(floating).toMatchObject({ left: capsule.floatingGap, right: 620 - capsule.floatingGap!, y: 300 });
  });
});

describe("the lights", () => {
  const size = { width: 300, height: 32 };

  it("hang evenly from the middle and stay close to the outline", () => {
    const { bulbs } = lightString(notch, size, "top");
    expect(bulbs.length).toBeGreaterThan(12);
    for (const bulb of bulbs) {
      expect(bulb.y).toBeLessThanOrEqual(size.height + DEPTH);
      const twin = bulbs.find((other) => Math.abs(other.along + bulb.along) < 1e-6);
      expect(twin && Math.abs(twin.x + bulb.x - size.width)).toBeLessThan(1e-6);
    }
  });

  it("keep their places while the island grows", () => {
    const small = lightString(notch, size, "top").bulbs.find((bulb) => bulb.index === 2)!;
    const large = lightString(notch, { width: 340, height: 32 }, "top").bulbs.find((bulb) => bulb.index === 2)!;
    expect(large.x - 170).toBeCloseTo(small.x - 150);
  });

  it("are pinned to the outline at both ends, without a speck of a bulb", () => {
    for (let width = 180; width < 260; width += 1.5) {
      const { cord, ends, bulbs, half } = lightString(capsule, { width, height: 32 }, "top");
      expect(cord[0]!.x).toBeCloseTo(ends[0].x - 0.6);
      expect(cord.at(-1)!.x).toBeCloseTo(ends[1].x + 0.6);
      for (const { along, scale } of bulbs) expect(scale > 0 && half - Math.abs(along) > 3).toBe(true);
      // Only the last of each side may still be growing.
      expect(bulbs.filter((bulb) => bulb.scale < 1).length).toBeLessThanOrEqual(2);
    }
  });

  it("hang from the free side on every edge", () => {
    const tall = { width: 32, height: 260 };
    const ends = (bulbs: { x: number; y: number }[]) => ({
      right: Math.max(...bulbs.map((b) => b.x)),
      left: Math.min(...bulbs.map((b) => b.x)),
      top: Math.min(...bulbs.map((b) => b.y)),
    });
    expect(ends(lightString(notch, tall, "left").bulbs).right).toBeGreaterThan(32);
    expect(ends(lightString(notch, tall, "right").bulbs).left).toBeLessThan(0);
    expect(ends(lightString(capsule, size, "bottom").bulbs).top).toBeLessThan(0);
  });

  it("tell what the agents do by colour and brightness", () => {
    const { bulbs, half } = lightString(notch, size, "top");
    const bulb = bulbs.find((item) => item.index === 0)!;
    const rest = lit(bulb, half, { mood: "rest", time: 3 });
    expect(shownColor(rest)).toEqual(BULB_COLORS[0]);
    const waits = lit(bulb, half, { mood: "wait", time: 1.2 });
    shownColor(waits).forEach((part, i) => expect(part).toBeCloseTo(AMBER[i]!, 0));
    expect(waits.level).toBeGreaterThan(0.9);
    // Green passes the middle first.
    const done = lit(bulb, half, { mood: "rest", time: 0.06, sweep: 0 });
    shownColor(done).forEach((part, i) => expect(Math.abs(part - FINISHED[i]!)).toBeLessThan(30));
    for (let time = 0; time < 5; time += 0.13)
      for (const mood of ["rest", "work", "wait", "party"] as const) {
        const { level } = lit(bulb, half, { mood, time, near: () => 1 });
        expect(level >= 0 && level <= 1).toBe(true);
      }
  });

  it("can be cut out of a window", () => {
    const string = lightString(notch, size, "top");
    const rects = lightRects(string, 100, 0);
    expect(rects.length).toBeGreaterThan(string.bulbs.length);
    expect(Math.max(...rects.map((r) => Math.abs(r.x + r.width / 2 - 250)))).toBeLessThan(size.width / 2 + 12);
    const [from, to] = string.ends;
    expect([from.y, to.y]).toEqual([size.height, size.height]);
    expect(from.x + to.x).toBeCloseTo(size.width);
    // A little swinging does not change the cut; much of it widens the cut to the bulb.
    const swung = (lean: number) =>
      lightRects(
        lightString(notch, size, "top", () => lean),
        100,
        0,
        string,
      );
    expect(swung(0.05)).toEqual(swung(0));
    expect(swung(0.5)).not.toEqual(swung(0));
    // A bulb that swung keeps its room, so swinging again changes nothing.
    const rooms = new Map<number, number>();
    const one = (lean: number) => {
      const leans = (index: number) => (index === 2 ? lean : 0);
      return lightRects(lightString(notch, size, "top", leans), 100, 0, string, rooms);
    };
    const first = one(0.4);
    expect(first.filter((r, i) => JSON.stringify(r) !== JSON.stringify(rects[i]))).toHaveLength(1);
    for (const lean of [0, -0.4, 0.2]) expect(one(lean)).toEqual(first);
    // On an island that gets longer the part that hung there keeps its place in the cut.
    const kept = lightRects(within(string, 60), 100, 0);
    expect(kept.length).toBeGreaterThan(8);
    expect(rects).toEqual(expect.arrayContaining(kept));
    for (const r of kept) expect(Math.abs(r.x + r.width / 2 - 250)).toBeLessThan(66);
  });

  it("come on from the middle", () => {
    const { bulbs, half } = lightString(notch, size, "top");
    const levels = (reach: number) => bulbs.map((bulb) => lit(bulb, half, { mood: "rest", time: 0, reach }).level);
    expect(Math.max(...levels(0))).toBe(0);
    const some = levels(70);
    expect(bulbs.some((_, i) => some[i]! > 0.5)).toBe(true);
    bulbs.forEach((bulb, i) => Math.abs(bulb.along) > 70 && expect(some[i]).toBe(0));
    expect(Math.min(...levels(half + FRONT))).toBeGreaterThan(0.5);
    // What was lit before the string got longer stays lit.
    for (const bulb of bulbs) {
      const longer = lit(bulb, half, { mood: "rest", time: 0, reach: 70, kept: 70 }).level;
      expect(longer > 0.5).toBe(Math.abs(bulb.along) <= 70);
    }
  });

  it("cover the last picture of them in a window that keeps it", () => {
    const drawn: unknown[][] = [];
    const context = new Proxy({} as Record<string, unknown>, {
      get: (at, name: string) =>
        name in at
          ? at[name]
          : (...args: unknown[]) => void (/Rect$|^drawImage$/.test(name) && drawn.push([name, at.fillStyle, ...args])),
    }) as unknown as CanvasRenderingContext2D;
    vi.stubGlobal("document", { createElement: () => ({ getContext: () => null }) });
    const area = { left: -20, top: 0, width: 340, height: 60 };
    const paint = (behind?: HitRect[]) => {
      drawn.length = 0;
      paintLights(context, lightString(notch, size, "top"), { mood: "rest", time: 0 }, area, 1, behind);
      return drawn.map(([name]) => name);
    };
    const plain = paint();
    expect(plain[0]).toBe("clearRect");
    expect(plain).not.toContain("fillRect");
    // Black under the first light and past its box, as the window is cut on whole pixels.
    const box = { x: 10, y: 34, width: 4, height: 6, topRadius: 2, bottomRadius: 2 };
    expect(paint([box])).toEqual(["clearRect", "fillRect", ...plain.slice(1)]);
    expect(drawn[1]).toEqual(["fillRect", "#000", 9, 33, 6, 8]);
    vi.unstubAllGlobals();
  });

  describe("where the window is cut to them", () => {
    /** An island `width` by `height` on the middle of a display, and its string's cut a frame later. */
    const island = () => {
      const hanging = new Hanging();
      let time = 0;
      const frame = (width: number, height = 32, left = 500 - width / 2) => {
        const string = lightString(notch, { width, height }, "top");
        time += 0.016;
        return { string, rects: hanging.step(string, string, left, 0, "top", time, 0.016) };
      };
      const stand = (width: number, height = 32) => {
        for (let i = 0; i < 60; i++) frame(width, height);
        return frame(width, height);
      };
      return { hanging, frame, stand };
    };
    const key = (rects: HitRect[]) => rects.map((r) => JSON.stringify(r));

    it("hang dark once the island stands still, then come on from the middle", () => {
      const { hanging, frame, stand } = island();
      let frames = 0;
      while (!frame(240).rects.length) frames++;
      expect(frames).toBeGreaterThan(4);
      expect(hanging.reach).toBeLessThan(20);
      const { string, rects } = stand(240);
      expect(rects).toEqual(lightRects(string, 380, 0));
      expect(hanging.reach).toBe(string.half + FRONT);
      expect(hanging.busy).toBe(false);
      // Nothing changes, so nothing is worked out again.
      expect(hanging.step(string, string, 380, 0, "top", 99, 0.016)).toBe(
        hanging.step(string, string, 380, 0, "top", 99.1, 0.016),
      );
    });

    it("stay in place and lit while the island gets longer, and the rest hang when it stands", () => {
      const { hanging, frame, stand } = island();
      const before = stand(240);
      for (let width = 246; width <= 700; width += 24) {
        expect(key(frame(width).rects)).toEqual(key(before.rects));
        expect(hanging.hangs).toBeCloseTo(before.string.half);
        expect(hanging.reach).toBe(hanging.kept);
        expect(hanging.kept).toBeCloseTo(width < 250 ? before.string.half : before.string.flat);
      }
      const after = stand(700);
      expect(after.rects.length).toBeGreaterThan(before.rects.length * 2);
      expect(hanging.reach).toBe(after.string.half + FRONT);
    });

    it("go as soon as the island is no longer there", () => {
      const { hanging, frame, stand } = island();
      stand(700);
      let shortest = 700;
      for (const width of [600, 400, 300, 420]) {
        const { rects } = frame(width);
        shortest = Math.min(shortest, width);
        expect(rects.length).toBeGreaterThan(5);
        for (const r of rects) expect(Math.abs(r.x + r.width / 2 - 500)).toBeLessThan(shortest / 2);
      }
      stand(240);
      expect(frame(300, 90).rects).toEqual([]);
      expect(hanging.hangs).toBe(0);
      stand(240);
      expect(frame(240, 32, 200).rects).toEqual([]);
    });

    it("follow an island that swells under the pointer", () => {
      const { frame, stand } = island();
      const { rects } = stand(240);
      const swelled = hoverPulse(notch, { width: 240, height: 32 });
      const moved = frame(swelled.width, swelled.height).rects;
      expect(moved.length).toBe(rects.length);
      const down = swelled.height - 32;
      moved.forEach((r, i) => expect(r.y - rects[i]!.y).toBeCloseTo(down, 5));
    });
  });

  it("hear a pointer that brushes them below the island", () => {
    let told: Parameters<typeof bridge.onBrushed>[0] = () => {};
    const off = vi.fn();
    const asked = vi.spyOn(bridge, "setBrushed").mockResolvedValue(undefined);
    vi.spyOn(bridge, "onBrushed").mockImplementation((handler) => {
      told = handler;
      return Promise.resolve(off);
    });
    const [point, leave] = [vi.fn(), vi.fn()];
    const stop = brushes(point, leave);
    told([500, 40]);
    told([512, 41]);
    told(null);
    told([600, 40]);
    // Coming from elsewhere pushes nothing, moving along does.
    expect(point.mock.calls).toEqual([
      [500, 40, 0],
      [512, 41, 12],
      [600, 40, 0],
    ]);
    expect(leave).toHaveBeenCalledTimes(1);
    stop();
    expect(asked.mock.calls).toEqual([[true], [false]]);
  });

  it("swing when pushed and hang still again", () => {
    const swing = new Swing();
    swing.push(3, 6);
    swing.step(0.05);
    expect(Math.abs(swing.lean(3))).toBeGreaterThan(0.05);
    for (let i = 0; i < 80; i++) swing.step(0.05);
    expect(swing.moving).toBe(false);
  });

  it("are drawn on one beat with the snow", () => {
    expect(untilBeat(10, 1040)).toBeCloseTo(60);
    // One about to fall is skipped, so a late timer does not fire twice.
    expect(untilBeat(10, 1095)).toBeCloseTo(105);
  });
});

describe("the closed island's snowfall", () => {
  const size = { width: 240, height: 32 };

  it("falls through the island and out of it, then is gone", () => {
    const sky = flurrySky(notch, size, "top");
    const flurry = new Flurry(dice());
    for (let i = 0; i < 30; i++) flurry.step(0.1, sky, 5);
    expect(flurry.flakes.length).toBeGreaterThan(6);
    for (const flake of flurry.flakes) expect(flake.y).toBeLessThan(sky.bottom);
    for (let i = 0; i < 120; i++) flurry.step(0.1, sky, 0);
    expect(flurry.falling).toBe(false);
  });

  it("is dim behind what the island says and clear outside it", () => {
    const sky = flurrySky(notch, size, "top");
    const near = { x: 0, far: false };
    const inside = flakeLook(sky, { ...near, y: 15 });
    const outside = flakeLook(sky, { ...near, y: 34 });
    expect(outside.alpha).toBeGreaterThan(inside.alpha * 1.8);
    expect(flakeLook(sky, { ...near, y: 32 + REACH }).alpha).toBeLessThan(0.05);
    // A window cut to the island has no snow outside it.
    const cut = flurrySky(notch, size, "top", 0);
    expect(cut.bottom).toBe(cut.inner.bottom);
    expect(flakeLook(cut, { ...near, y: 34 }).alpha).toBe(0);
  });

  it("keeps to the island on each edge", () => {
    const bottom = flurrySky(capsule, size, "bottom");
    expect(bottom.top).toBeCloseTo(bottom.inner.top - REACH);
    expect(bottom.origin.y).toBe(32);
    const left = flurrySky(notch, { width: 32, height: 260 }, "left");
    expect(left.right).toBeLessThanOrEqual(32);
    expect(left.bottom).toBeCloseTo(left.inner.bottom + REACH);
    expect(flurryRate(flurrySky(notch, { width: 700, height: 32 }, "top"))).toBeLessThanOrEqual(6);
  });
});

describe("the snow", () => {
  const floor: Ground = { key: "floor", kind: "floor", x: 0, y: 300, width: 400, height: 0, radius: 20, alpha: 1 };
  const card: Ground = { key: 1, kind: "card", x: 40, y: 120, width: 200, height: 60, radius: 12, alpha: 1 };
  let field: SnowField;
  beforeEach(() => {
    field = new SnowField(dice());
    field.lay(400, 300, [floor, card]);
  });
  const run = (seconds: number) => {
    for (let time = 0; time < seconds; time += 0.03) field.step(0.03);
  };
  const lying = (key: string | number) => field.piles.get(key)!.heights.reduce((sum, height) => sum + height, 0);

  it("lies on every card and the floor, and never piles up without end", () => {
    expect(lying(1)).toBeGreaterThan(20);
    expect(lying("floor")).toBeGreaterThan(200);
    field.fill();
    run(60);
    for (const pile of field.piles.values())
      for (const height of pile.heights) expect(height).toBeLessThan(pile.most * 1.6);
  });

  it("gives way to the pointer and comes back", () => {
    const pile = field.piles.get("floor")!;
    const before = pile.heights[100]!;
    for (let x = 180; x < 224; x += 6) field.brush(x, 296, 6, 0);
    expect(pile.heights[100]!).toBeLessThan(before * 0.6);
    expect(field.clumps.length).toBeGreaterThan(0);
    field.fill();
    run(100);
    expect(pile.heights[100]!).toBeGreaterThan(before * 0.6);
    expect(field.busy).toBe(false);
  });

  it("keeps nothing on the way of a quick hand", () => {
    const before = lying(1);
    for (let x = 10; x <= 280; x += 30) field.brush(x, 120, 30, 0);
    expect(lying(1)).toBeLessThan(before * 0.15);
    // What flew up falls to the floor, not back on the card.
    run(1.5);
    expect(lying(1)).toBeLessThan(before * 0.2);
  });

  it("falls off a card that is pressed", () => {
    const before = lying(1);
    field.shake(1);
    expect(lying(1)).toBeLessThan(before * 0.5);
  });

  it("keeps a card's drift while the card moves", () => {
    field.shake(1);
    const left = lying(1);
    field.lay(400, 300, [floor, { ...card, y: 90 }]);
    expect(lying(1)).toBeCloseTo(left);
    expect(field.piles.get(1)!.y).toBe(90);
    field.lay(400, 300, [floor]);
    expect(field.piles.has(1)).toBe(false);
  });

  it("is a small cloud under a snowman nothing holds up, and bare over a card", () => {
    const shelf: Ground = { key: "shelf", kind: "shelf", x: 0, y: 60, width: 120, height: 0, radius: 0, alpha: 1 };
    const depths = (under: number) => {
      const pile = makePile({ ...shelf, under }, 1);
      return Array.from(pile.heights, (_, column) => hangAt(pile, column));
    };
    expect(Math.max(...depths(5))).toBe(5);
    expect(Math.max(depths(5)[0]!, depths(5).at(-1)!)).toBeLessThanOrEqual(1);
    expect(Math.max(...depths(0))).toBe(0);
  });

  it("rolls into a ball that grows, flies and hits", () => {
    const hits: [number, number][] = [];
    field.onHit = (from, mass) => hits.push([from, mass]);
    field.target = { x: 330, y: 230, width: 30, height: 40 };
    field.grab(60, 290);
    for (let x = 60; x < 200; x += 5) field.drag(x, 290);
    expect(field.ball!.mass).toBeGreaterThan(20);
    expect(ballRadius(field.ball!.mass)).toBeLessThanOrEqual(13);
    field.release(700, -260);
    run(1);
    expect(hits).toHaveLength(1);
    expect(hits[0]![0]).toBe(-1);
    expect(field.ball).toBeNull();
  });

  it("rolls into the same ball under a quick hand", () => {
    const rolled = (step: number) => {
      const other = new SnowField(dice());
      other.lay(400, 300, [floor]);
      other.grab(60, 290);
      for (let x = 60 + step; x <= 340; x += step) other.drag(x, 290);
      return other.ball!.mass;
    };
    expect(rolled(40) / rolled(8)).toBeCloseTo(1, 1);
  });

  it("throws nothing with reduced motion", () => {
    field.flying = false;
    field.grab(60, 290);
    field.shake(1);
    expect(field.ball).toBeNull();
    expect(field.clumps).toHaveLength(0);
  });
});

describe("a press on the scene", () => {
  it("is for the snow unless a control inside the scene takes it", () => {
    const button = {} as Element;
    const root = { contains: (one: unknown) => one === button || one === root } as unknown as Element;
    const inside = (nearest: Element | null) => ({ closest: () => nearest }) as unknown as Element;
    expect(onControl(inside(button), root)).toBe(true);
    expect(onControl(inside(null), root)).toBe(false);
    // The tray panel is a dialog, which is no control.
    expect(onControl(inside(root), root)).toBe(false);
    expect(onControl(inside({} as Element), root)).toBe(false);
    expect(onControl(null, root)).toBe(false);
  });
});

describe("the snow on a round button", () => {
  it("stays inside the button, in the middle of its top", () => {
    for (const size of [32, 36, 44])
      for (let seed = 0; seed < 9; seed++) {
        const paths = capPaths(size, seed);
        const cells = [...`${paths.top}${paths.middle}${paths.low}`.matchAll(/M(\d+) (\d+)/g)];
        expect(cells.length).toBeGreaterThan(8);
        for (const [, x, y] of cells) {
          const away = Math.hypot(Number(x) + 1 - size / 2, Number(y) + 1 - size / 2);
          expect(away).toBeLessThan(size / 2 + 1);
          expect(Number(y)).toBeLessThan(size / 2);
        }
      }
  });
});

describe("the snowman", () => {
  const has = (count: number, letters: string, pose = STILL_POSE, presents?: number) =>
    snowmanCells(count, pose, presents).some((letter) => letter !== undefined && letters.includes(letter));

  it("gets something new for each finished turn", () => {
    const drawings = Array.from({ length: DRESSED.present + MOST_PRESENTS + 1 }, (_, count) =>
      snowmanCells(count, STILL_POSE).join(","),
    );
    const steps = DRESSED.present + MOST_PRESENTS;
    expect(new Set(drawings.slice(0, steps)).size).toBe(steps);
    expect(drawings[steps]).toBe(drawings[steps - 1]);
    expect(has(DRESSED.scarf - 1, "R")).toBe(false);
    expect(has(DRESSED.scarf, "R")).toBe(true);
    expect(has(DRESSED.tree - 1, "G")).toBe(false);
  });

  it("is painted with known colours in every pose", () => {
    for (const hat of ["on", "tipped", "off"] as const)
      for (const heap of [false, true])
        for (const tick of [0, 1] as const)
          for (const letter of snowmanCells(12, {
            ...STILL_POSE,
            hat,
            heap,
            tick,
            armsUp: tick === 1,
            opened: tick * 7,
          }))
            if (letter !== undefined) expect(SNOWMAN_COLORS[letter]).toBeDefined();
  });

  it("has presents that stand in the picture and open one by one", () => {
    expect(presentsFor(DRESSED.present - 1)).toBe(0);
    expect(presentsFor(99)).toBe(MOST_PRESENTS);
    for (let i = 0; i < MOST_PRESENTS; i++) {
      const box = presentAt(i);
      expect(box.x + box.width).toBeLessThanOrEqual(SNOWMAN.columns);
      expect(box.y + box.height).toBeLessThanOrEqual(SNOWMAN.rows);
      const open = snowmanCells(0, { ...STILL_POSE, opened: 1 << i }, MOST_PRESENTS).join(",");
      expect(open).not.toBe(snowmanCells(0, STILL_POSE, MOST_PRESENTS).join(","));
      expect(presentAt(i, 2)).toEqual({ ...box, y: box.y - 2 });
    }
    const lowest = (raised: number) => snowmanCells(0, STILL_POSE, 1, raised).lastIndexOf("Y");
    expect(lowest(0) - lowest(2)).toBe(2 * SNOWMAN.columns);
  });

  it("loses his hat, falls apart after enough snowballs and stands up again", () => {
    const man = new Snowman(dice());
    expect(man.hit(10, -1, 5)).toBe(false);
    expect(man.pose(10.1, null).hat).toBe("on");
    man.hit(11, -1, 5);
    expect(man.pose(11.1, null).hat).toBe("off");
    let fell = false;
    for (let i = 2; i < FALLS_AFTER; i++) fell = man.hit(11 + i, 1, 5);
    expect(fell).toBe(true);
    expect(man.pose(16, null).heap).toBe(true);
    expect(man.hit(16, 1, 5)).toBe(false);
    expect(man.pose(30, null)).toMatchObject({ heap: false, balls: 3, hat: "on" });
  });

  it("looks at the pointer and lifts his hat when pressed", () => {
    const man = new Snowman(dice());
    expect(man.pose(1, -80).look).toBe(-1);
    expect(man.pose(1, 80).look).toBe(1);
    man.poke(2);
    expect(man.pose(2.1, null).hat).toBe("tipped");
    expect(man.busy(2.1)).toBe(true);
    expect(man.busy(9)).toBe(false);
  });
});

describe("the sky", () => {
  it("has a sleigh that crosses from right to left and is gone", () => {
    expect(sleighAt(0, 500, 10)!.x).toBeGreaterThan(500);
    expect(sleighAt(3, 500, 10)!.x).toBeLessThan(sleighAt(2, 500, 10)!.x);
    expect(sleighAt(passLength(500) + 0.1, 500, 10)).toBeNull();
  });

  it("has fireworks that open at most twice a second and burn out", () => {
    const fireworks = new Fireworks(dice());
    let launched = 0;
    for (let time = 0; time < 10; time += 0.03) {
      const before = fireworks.rockets.length;
      fireworks.step(0.03, 500, 300, true);
      if (fireworks.rockets.length > before) launched++;
    }
    expect(launched).toBeGreaterThan(5);
    expect(launched).toBeLessThanOrEqual(20);
    for (let time = 0; time < 6; time += 0.03) fireworks.step(0.03, 500, 300, false);
    expect(fireworks.busy).toBe(false);
  });
});

describe("the tray icon", () => {
  afterEach(resetFestive);

  it("wears a hat with the winter outfits, and is told only of a change", () => {
    const told = vi.spyOn(bridge.tray, "hat").mockResolvedValue(undefined);
    const stop = dressTray();
    expect(told).not.toHaveBeenCalled();
    useFestive.setState({ on: true, outfits: true });
    useFestive.setState({ finished: 3 });
    expect(told.mock.calls).toEqual([[true]]);
    useFestive.setState({ outfits: false });
    expect(told).toHaveBeenLastCalledWith(false);
    stop();
    useFestive.setState({ outfits: true });
    expect(told).toHaveBeenCalledTimes(2);
  });
});

describe("New Year", () => {
  const shown: string[] = [];
  const { showNotice } = useIsland.getState();
  beforeEach(() => {
    shown.length = 0;
    useIsland.setState({
      showNotice: (notice) => {
        shown.push(notice.title);
        return true;
      },
    });
  });
  afterEach(() => {
    useIsland.setState({ showNotice });
    resetFestive();
    vi.useRealTimers();
  });

  it("is counted down from ten and greeted with fireworks", () => {
    vi.useFakeTimers({ now: new Date(2026, 11, 31, 23, 59, 30) });
    useFestive.setState({ on: true, visits: true });
    const stop = followNewYear();
    vi.advanceTimersByTime(19_000);
    expect(shown).toHaveLength(0);
    vi.advanceTimersByTime(12_000);
    expect(shown).toHaveLength(11);
    expect(shown[0]).toContain("10");
    expect(shown[9]).toContain("1");
    expect(useFestive.getState().party).toBe(true);
    expect(useFestive.getState().fireworksUntil).toBeGreaterThan(Date.now());
    vi.advanceTimersByTime(60_000);
    expect(shown).toHaveLength(11);
    stop();
  });

  it("says nothing when it is switched off", () => {
    vi.useFakeTimers({ now: new Date(2026, 11, 31, 23, 59, 55) });
    useFestive.setState({ on: false, visits: false });
    const stop = followNewYear();
    vi.advanceTimersByTime(20_000);
    expect(shown).toHaveLength(0);
    stop();
  });
});
