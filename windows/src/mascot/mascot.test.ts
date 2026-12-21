// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { describe, expect, it } from "vitest";
import { hangingOutline, makeGeometry, notchMetrics, restingWingWidth } from "../island/geometry";
import { EDGE_CLEAR, type HangingOutline, hangingInset, OUTLINE_CLEAR } from "./fit";
import { resolve } from "../shared/prefs";
import {
  blinkInterval,
  blinksBeforeSleep,
  EXPRESSIONS,
  faceOf,
  type MascotEye,
  MASCOT_MOMENTS,
  moodBlinks,
  MOMENT_REACTION,
  MOMENT_SIGN,
  REACTION_SIGN,
  bodySprite,
  creamEyes,
  eyeSprite,
  eyeWindow,
  itemSprite,
  MASCOT_ITEMS,
  MASCOT_PALETTES,
  MASCOT_TEXTURES,
  migratedLook,
  nextVisitDelay,
  paletteSwatch,
  pointerGaze,
  powerReaction,
  randomGreeting,
  ReactionGate,
  timerReaction,
  turnOffset,
  yawForGaze,
} from "./model";
import { ART } from "./art";
import {
  companionReach,
  crispCell,
  FIGURE_END_ROW,
  FIGURE_MIDDLE_COLUMN,
  FIGURE_ROWS,
  FIGURE_TOP_ROW,
  figureCells,
  figureUrl,
  FRAME_CELLS,
  MASCOT_SIGNS,
  PIXEL_EYES,
  PIXEL_FRAME,
  PIXEL_POSES,
  PIXEL_UNIT,
  pixelBlinkPath,
  pixelEyePath,
  SIGN_LOOK,
  signIcon,
  signPlace,
  WALK_POSES,
} from "./pixel";
import { spriteNames } from "./sprites";
import {
  activityTrack,
  CAMEO_ARRIVAL,
  cameoHold,
  endsOutOfSight,
  handBack,
  hopHeight,
  LAP_DURATION,
  leftSide,
  makeTrack,
  type MascotTrack,
  PASS_DURATION,
  restingTrack,
  scaledTrack,
  takesOnlyItsWing,
  type VisitKind,
  visitDuration,
  visitPath,
  visitReaction,
  watchesTimer,
} from "./motion";
import { EYE_CURVES, eyePath, eyePoints, figureOffset, resample, smoothClosedPath, spriteFrame } from "./shapes";

const EYES: MascotEye[] = ["open", "closed", "happy", "heart", "sleepy", "wide", "squint", "determined"];
const capsule = makeTrack({ stripWidth: 80, stripHeight: 24, wing: 0, cameraWidth: 0, floats: true, bodyHeight: 20 });
const notch = makeTrack({
  stripWidth: 223,
  stripHeight: 24,
  wing: 44,
  cameraWidth: 135,
  floats: false,
  bodyHeight: 24,
});
const KINDS: VisitKind[] = [
  { type: "lap" },
  { type: "pass" },
  { type: "cameo", reaction: "celebrate" },
  { type: "linger", reaction: "yawn" },
  { type: "countdown", total: 5 },
  { type: "retreat" },
  { type: "farewell" },
  { type: "cross" },
  { type: "arrive" },
];

/** The top of its figure at rest, in the strip. */
const figureTop = (track: MascotTrack) => track.baseline + (FIGURE_TOP_ROW - FRAME_CELLS - 9) * track.cell;
/** The middle of its figure across, at rest. */
const figureMiddle = (track: MascotTrack) => track.rest + (FIGURE_MIDDLE_COLUMN - FRAME_CELLS - 9) * track.cell;
/** Each row it may draw in at rest, with its sign and its sways: [top, bottom, left, right] in the strip. */
function reachRows(track: MascotTrack): [number, number, number, number][] {
  const left = track.rest - 9 * track.cell;
  const top = track.baseline - 9 * track.cell;
  const rows: [number, number, number, number][] = [];
  companionReach(track.signSide).forEach((span, row) => {
    if (!span) return;
    const y = top + (row - FRAME_CELLS) * track.cell;
    rows.push([
      y,
      y + track.cell,
      left + (span[0] - FRAME_CELLS) * track.cell,
      left + (span[1] - FRAME_CELLS) * track.cell,
    ]);
  });
  return rows;
}

/** How near a row [top, bottom, left, right] comes, in any direction, to a hanging island's sides, bottom corners and bottom. */
function outlineGap(outline: HangingOutline, [top, bottom, left, right]: [number, number, number, number]): number {
  const { width: w, height: h, s, rise, b } = outline;
  const path: [number, number][] = [
    [s, rise],
    [s, h - b],
  ];
  for (let i = 1; i <= 64; i++) {
    const angle = Math.PI - (i / 64) * (Math.PI / 2);
    path.push([s + b + b * Math.cos(angle), h - b + b * Math.sin(-angle + 2 * Math.PI) * -1]);
  }
  path.push([w - s - b, h]);
  for (let i = 0; i <= 64; i++) {
    const angle = Math.PI / 2 - (i / 64) * (Math.PI / 2);
    path.push([w - s - b + b * Math.cos(angle), h - b + b * Math.sin(angle)]);
  }
  path.push([w - s, rise]);
  const points: [number, number][] = [];
  for (let i = 0; i <= 8; i++) {
    const x = left + ((right - left) * i) / 8;
    const y = top + ((bottom - top) * i) / 8;
    points.push([x, top], [x, bottom], [left, y], [right, y]);
  }
  let least = Infinity;
  for (const [px, py] of points) {
    for (let i = 1; i < path.length; i++) {
      const [ax, ay] = path[i - 1]!;
      const [bx, by] = path[i]!;
      const dx = bx - ax;
      const dy = by - ay;
      const t = Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy || 1)));
      least = Math.min(least, Math.hypot(px - (ax + t * dx), py - (ay + t * dy)));
    }
  }
  return least;
}

describe("preferences", () => {
  it("starts off, with the Mac's defaults", () => {
    const { island } = resolve(null);
    expect(island.mascotEnabled).toBe(false);
    expect(island.mascotVisits).toBe(true);
    expect(island.mascotReactions).toBe(true);
    expect(island.mascotHidesWhenIdle).toBe(true);
    expect([island.mascotTexture, island.mascotPalette, island.mascotItem]).toEqual(["plush", "pearl", "helmet"]);
    expect(island.mascotSide).toBe("left");
    expect(island.mascotVisitFrequency).toBe("normal");
  });

  it("reads a hand-edited file's unknown choices as the default", () => {
    const stored = {
      mascotTexture: "cat",
      mascotItem: "cube",
      mascotPalette: "ochre",
      mascotSide: "up",
      mascotVisitFrequency: "always",
      mascotEnabled: "yes",
    };
    const { island } = resolve({ island: stored as never });
    expect([island.mascotTexture, island.mascotPalette, island.mascotItem]).toEqual(["plush", "pearl", "helmet"]);
    expect(island.mascotSide).toBe("left");
    expect(island.mascotVisitFrequency).toBe("normal");
    expect(island.mascotEnabled).toBe(false);
  });
});

describe("migration", () => {
  const migrate = (island: Record<string, unknown>) => resolve({ island: island as never }).island;

  it("gives the robot clay and the helmet, in its own colour", () => {
    const island = migrate({ mascotStyle: "robot", mascotShape: "pill", mascotPalette: "mint" });
    expect([island.mascotTexture, island.mascotPalette, island.mascotItem]).toEqual(["clay", "mint", "helmet"]);
  });

  it("turns each old shape into what it is made of, with nothing on its head", () => {
    expect(migrate({ mascotStyle: "minimal", mascotShape: "ball", mascotPalette: "lilac" })).toMatchObject({
      mascotTexture: "plush",
      mascotPalette: "lilac",
      mascotItem: "none",
    });
    expect(migrate({ mascotShape: "egg" }).mascotTexture).toBe("gummy");
    expect(migrate({ mascotShape: "squircle" }).mascotTexture).toBe("clay");
    expect(migrate({ mascotShape: "pill" }).mascotTexture).toBe("knit");
  });

  it("keeps its side and visits as they were", () => {
    const island = migrate({ mascotShape: "ball", mascotSide: "right", mascotVisitFrequency: "frequent" });
    expect([island.mascotSide, island.mascotVisitFrequency]).toEqual(["right", "frequent"]);
  });

  it("starts unknown or missing old values with the new companion", () => {
    expect(migrate({ mascotStyle: "dragon", mascotShape: "cube" })).toMatchObject({
      mascotTexture: "plush",
      mascotItem: "helmet",
    });
    expect(migratedLook(undefined, undefined)).toBeNull();
    expect(migratedLook(42, null)).toBeNull();
  });

  it("leaves a look picked after the change alone", () => {
    expect(migrate({ mascotShape: "ball", mascotTexture: "knit", mascotItem: "crown" })).toMatchObject({
      mascotTexture: "knit",
      mascotItem: "crown",
    });
  });
});

describe("art", () => {
  it("has every sprite a look needs", () => {
    const names = new Set(spriteNames());
    const missing: string[] = [];
    for (const texture of MASCOT_TEXTURES)
      for (const palette of MASCOT_PALETTES)
        for (const item of MASCOT_ITEMS) {
          const look = { texture, palette, item };
          ART.yaws.forEach((_, yaw) => {
            for (const name of [bodySprite(look, yaw), itemSprite(look, yaw), eyeWindow(look, yaw)])
              if (name && !names.has(name)) missing.push(name);
          });
          if (!names.has(eyeSprite(look))) missing.push(eyeSprite(look));
        }
    expect([...new Set(missing)]).toEqual([]);
  });

  it("matches the Mac's tables", async () => {
    const { readFileSync } = await import("node:fs");
    const swift = readFileSync(
      new URL("../../../Sources/Openbar/Services/Notch/NotchMascotArt.swift", import.meta.url),
      "utf8",
    );
    const number = (value: number) => value.toFixed(4);
    for (const value of Object.values(ART.spriteRect)) expect(swift).toContain(number(value));
    for (const eyes of ART.eyes)
      for (const at of [eyes.left, eyes.right])
        expect(swift).toContain(`CGPoint(x: ${number(at.x)}, y: ${number(at.y)})`);
  });

  it("turns the head the way the eyes look, no further than drawn", () => {
    expect(yawForGaze(0)).toBe(ART.frontYaw);
    expect(yawForGaze(0.05)).toBeGreaterThan(ART.frontYaw);
    expect(yawForGaze(0.08)).toBeGreaterThan(yawForGaze(0.05));
    expect(yawForGaze(-0.08)).toBe(0);
    expect(yawForGaze(5)).toBe(ART.yaws.length - 1);
    expect(turnOffset(ART.frontYaw)).toEqual({ x: 0, y: 0 });
    expect(turnOffset(ART.yaws.length - 1).x).toBeGreaterThan(0);
    expect(turnOffset(0).x).toBeLessThan(0);
  });

  it("covers its eyes only with something on its head, and gives dark felt cream eyes", () => {
    const bare = { texture: "plush", palette: "pearl", item: "none" } as const;
    expect(itemSprite(bare, 0)).toBeNull();
    expect(eyeWindow(bare, 0)).toBeNull();
    expect(eyeSprite({ ...bare, palette: "navy" })).toBe("eye-plush-cream");
    expect(eyeSprite(bare)).toBe("eye-plush-ink");
    expect(creamEyes("navy")).toBe(true);
    expect(paletteSwatch("pearl")).toBe("rgb(240 232 214)");
  });

  it("draws the sprites around its box, the body inside", () => {
    const frame = spriteFrame(20);
    expect(frame.x).toBeLessThan(0);
    expect(frame.y).toBeLessThan(0);
    expect(frame.x + frame.width).toBeGreaterThan(20);
  });
});

describe("pixel figure", () => {
  it("stands whole cells from its box's corner, its eyes either side of its nose", () => {
    expect(figureOffset()).toBeCloseTo(0, 6);
    // Whole cells, so every cell lands on the same pixel grid as its box.
    expect(PIXEL_FRAME.x / PIXEL_UNIT).toBeCloseTo(-FRAME_CELLS, 9);
    expect(PIXEL_FRAME.y / PIXEL_UNIT).toBeCloseTo(-FRAME_CELLS, 9);
    expect((PIXEL_EYES.left.x + PIXEL_EYES.right.x) / 2).toBeCloseTo(
      (FIGURE_MIDDLE_COLUMN - FRAME_CELLS) * PIXEL_UNIT,
      6,
    );
    expect(PIXEL_EYES.left.y).toBe(PIXEL_EYES.right.y);
    // Its rows, tip to toe, are centred on its box but for half a cell.
    expect(FIGURE_TOP_ROW).toBe(1);
    expect(FIGURE_ROWS).toBe(21);
  });

  it("walks a foot up at a time, the rest of it as it stands", () => {
    const rest = new Map(figureCells("rest").map(([x, y, color]) => [`${x},${y}`, color]));
    for (const pose of WALK_POSES) {
      const step = figureCells(pose);
      const changed = step.filter(([x, y, color]) => rest.get(`${x},${y}`) !== color);
      expect(changed.length).toBeGreaterThan(0);
      // Only its legs, shoes and an arm move: nothing above its chest.
      for (const [, y] of changed) expect(y).toBeGreaterThanOrEqual(15);
    }
    const left = figureCells("stepLeft").map(([x, y]) => `${x},${y}`);
    const right = figureCells("stepRight").map(([x, y]) => `${x},${y}`);
    expect(left).not.toEqual(right);
  });

  it("shows every sign beside its head, never above the tip of its mask", () => {
    for (const sign of MASCOT_SIGNS) {
      const icon = signIcon(sign);
      if (!icon) continue;
      for (const side of [-1, 1] as const) {
        const place = signPlace(icon, side);
        expect(place.y).toBeGreaterThanOrEqual(FIGURE_TOP_ROW);
        expect(place.y + icon.height).toBeLessThanOrEqual(FIGURE_END_ROW);
        // Clear of the head (columns 4 to 18) on its side.
        if (side > 0) expect(place.x).toBeGreaterThan(18);
        else expect(place.x + icon.width).toBeLessThanOrEqual(4);
      }
    }
  });

  it("blinks to the bottom row of its eyes", () => {
    expect(pixelBlinkPath("open", 1, { x: 0, y: 0 }, false)).toBe(pixelEyePath("sleepy", 1, { x: 0, y: 0 }, false));
    expect(pixelBlinkPath("wide", 2, { x: 4, y: 4 }, true)).toMatch(/^M/);
  });

  it("is drawn the same on both sides at rest", () => {
    const cells = figureCells("rest");
    const at = new Map(cells.map(([x, y, color]) => [`${x},${y}`, color]));
    // The ridge's light down the middle of the mask is the one cell allowed to differ from its twin.
    const shapes = new Set(cells.map(([x, y]) => `${x},${y}`));
    for (const [x, y] of cells) expect(shapes.has(`${22 - x},${y}`)).toBe(true);
    expect(at.get("11,1")).toBeDefined();
  });

  it("draws every pose and every eye", () => {
    for (const pose of PIXEL_POSES) expect(figureUrl(pose)).toMatch(/^data:image\/svg\+xml,/);
    for (const eye of EYES) {
      expect(pixelEyePath(eye, 1, { x: 0, y: 0 }, false)).toMatch(/^M/);
      expect(pixelEyePath(eye, 1, { x: 0, y: 0 }, true)).toMatch(/^M/);
    }
  });

  it("has a look for every sign, and a sign for every moment that reacts", () => {
    for (const sign of MASCOT_SIGNS) {
      expect(SIGN_LOOK[sign]).toBeDefined();
      const icon = signIcon(sign);
      if (icon) expect(icon.width * icon.height).toBeGreaterThan(0);
    }
    for (const moment of MASCOT_MOMENTS) expect(MOMENT_SIGN[moment] === null).toBe(MOMENT_REACTION[moment] === null);
    expect(REACTION_SIGN.wakeUp).toBeNull();
  });
});

describe("model", () => {
  it("blinks only with eyes that can", () => {
    expect(moodBlinks("idle")).toBe(true);
    expect(moodBlinks("alert")).toBe(true);
    expect(moodBlinks("happy")).toBe(false);
    expect(moodBlinks("wink")).toBe(false);
    expect(moodBlinks("sleepy")).toBe(false);
    expect(moodBlinks("love")).toBe(false);
  });

  it("lays the face out on its body, eyes either side of its middle", () => {
    const face = faceOf();
    expect(face.leftEye.x).toBeLessThan(0.5);
    expect(face.rightEye.x).toBeGreaterThan(0.5);
    expect(face.eye.height).toBeGreaterThan(face.eye.width);
    expect(faceOf(99)).toEqual(faceOf(ART.yaws.length - 1));
  });

  it("spaces reactions and keeps the same one from coming back soon", () => {
    const gate = new ReactionGate();
    expect(gate.admits("celebrate", 100)).toBe(true);
    expect(gate.admits("love", 101)).toBe(false);
    expect(gate.admits("celebrate", 110)).toBe(false);
    expect(gate.admits("love", 110)).toBe(true);
    expect(gate.admits("love", 139.9)).toBe(false);
    expect(gate.admits("love", 140)).toBe(true);
  });

  it("clamps the random values it is given", () => {
    expect(nextVisitDelay("rare", 0)).toBe(600);
    expect(nextVisitDelay("normal", 1)).toBe(540);
    expect(nextVisitDelay("frequent", 9)).toBe(180);
    expect(nextVisitDelay("frequent", -1)).toBe(90);
    expect(randomGreeting(0)).toBe("happy");
    expect(randomGreeting(0.999)).toBe("love");
    expect(randomGreeting(5)).toBe("love");
  });

  it("dozes sooner at night and blinks half as often in Energy saver", () => {
    expect(blinksBeforeSleep(12)).toBe(36);
    expect(blinksBeforeSleep(22)).toBe(12);
    expect(blinksBeforeSleep(5)).toBe(12);
    expect(blinksBeforeSleep(6)).toBe(36);
    expect(blinkInterval(true)).toEqual([5.2, 12.8]);
    expect(blinkInterval(false)).toEqual([2.6, 6.4]);
  });

  it("keeps a followed pointer inside its face", () => {
    expect(pointerGaze({ x: 0, y: 0 }, { x: 1000, y: -1000 }, 16)).toEqual({ x: 0.08, y: -0.05 });
    expect(pointerGaze({ x: 5, y: 5 }, { x: 5, y: 5 }, 16)).toEqual({ x: 0, y: 0 });
    expect(pointerGaze({ x: 0, y: 0 }, { x: 10, y: 10 }, 0)).toEqual({ x: 0, y: 0 });
  });

  it("takes power changes and a timer's end as the Mac does", () => {
    expect(powerReaction(true, false, false)).toBe("love");
    expect(powerReaction(false, true, false)).toBe("celebrate");
    expect(powerReaction(false, false, true)).toBe("yawn");
    expect(powerReaction(false, false, false)).toBeNull();
    expect(timerReaction("focus")).toBe("celebrate");
    expect(timerReaction("longBreak")).toBe("ready");
    expect(timerReaction("timer")).toBe("surprised");
  });

  it("gives every moment but a visit a reaction", () => {
    for (const moment of MASCOT_MOMENTS) expect(MOMENT_REACTION[moment] === null).toBe(moment === "visit");
  });
});

describe("shapes", () => {
  it("gives every eye the same number of points, so any can become another", () => {
    for (const eye of EYES) {
      for (const right of [false, true]) {
        const points = eyePoints(eye, 1.6, 3.2, right);
        expect(points).toHaveLength(EYE_CURVES);
        for (const point of points) {
          expect(Number.isFinite(point.x)).toBe(true);
          expect(Number.isFinite(point.y)).toBe(true);
        }
      }
    }
  });

  it("writes each eye with the same commands, which is what lets it morph", () => {
    const shape = (d: string) => d.replace(/[^A-Z]/g, "");
    const open = shape(eyePath("open", 2, 4, { x: 4, y: 4 }, false));
    expect(open).toBe(`M${"C".repeat(EYE_CURVES)}Z`);
    for (const eye of EYES) expect(shape(eyePath(eye, 2, 4, { x: 4, y: 4 }, true))).toBe(open);
  });

  it("mirrors the right eye of a lopsided one", () => {
    const left = eyePoints("determined", 2, 4, false);
    const right = eyePoints("determined", 2, 4, true);
    const span = (points: { x: number }[]) => points.reduce((sum, point) => sum + point.x, 0);
    expect(span(left)).toBeCloseTo(-span(right), 3);
  });

  it("survives a size too small to draw", () => {
    for (const eye of EYES) expect(eyePoints(eye, 0, 0, false)).toHaveLength(EYE_CURVES);
  });

  it("leaves an outline too short to resample as it is", () => {
    const short = [
      { x: 0, y: 0 },
      { x: 1, y: 1 },
    ];
    expect(resample(short, 24)).toEqual(short);
    expect(smoothClosedPath(short)).toBe("");
  });
});

describe("tracks", () => {
  it("takes whole device pixels a cell where that keeps most of its size", () => {
    expect(crispCell(1.3, 1)).toBe(1);
    expect(crispCell(1, 1.25)).toBeCloseTo(0.8, 9);
    expect(crispCell(1.24, 2)).toBe(1);
    // One and a half device pixels: whole ones would take a third off, so it keeps the fraction.
    expect(crispCell(1, 1.5)).toBe(1);
    // Under a device pixel nothing whole fits.
    expect(crispCell(0.9, 1)).toBeCloseTo(0.9, 9);
  });

  it("stands as tall as the strip leaves it, clear of its top and bottom", () => {
    for (const height of [20, 24, 32, 40, 64]) {
      for (const ratio of [1, 1.25, 1.5, 2]) {
        const track = makeTrack({
          stripWidth: 400,
          stripHeight: height,
          wing: 132,
          cameraWidth: 136,
          floats: false,
          bodyHeight: height,
          devicePixelRatio: ratio,
        });
        const top = figureTop(track);
        expect(top).toBeGreaterThanOrEqual(EDGE_CLEAR - 1e-6);
        expect(top + FIGURE_ROWS * track.cell).toBeLessThanOrEqual(height - OUTLINE_CLEAR + 1e-6);
        expect(FIGURE_ROWS * track.cell).toBeLessThanOrEqual(26 + 1e-6);
      }
    }
  });

  it("rests in a capsule's middle whatever the side", () => {
    expect(figureMiddle(capsule)).toBeCloseTo(40, 6);
    expect(capsule.hidden).toBeNull();
    const right = makeTrack({
      stripWidth: 80,
      stripHeight: 24,
      wing: 0,
      cameraWidth: 0,
      floats: true,
      bodyHeight: 20,
      side: "right",
    });
    expect(figureMiddle(right)).toBeCloseTo(40, 6);
    expect(right.mirrored).toBe(false);
  });

  it("rests in a wing beside the notch, on the side chosen", () => {
    expect(notch.hidden).toEqual([44, 179]);
    expect(notch.rest).toBeLessThan(44);
    const right = makeTrack({
      stripWidth: 223,
      stripHeight: 24,
      wing: 44,
      cameraWidth: 135,
      floats: false,
      bodyHeight: 24,
      side: "right",
    });
    expect(right.rest).toBeGreaterThan(179);
    expect(right.mirrored).toBe(true);
    expect(leftSide(right).rest).toBeLessThan(44);
  });

  it("watches a countdown from the left as if it rested there, sign and all", () => {
    const right = makeTrack({
      stripWidth: 223,
      stripHeight: 24,
      wing: 44,
      cameraWidth: 135,
      floats: false,
      bodyHeight: 24,
      side: "right",
    });
    const left = leftSide(right);
    expect(left.mirrored).toBe(false);
    expect(left.rest).toBeCloseTo(notch.rest, 6);
    expect(left.signSide).toBe(-1);
  });

  it("shows its signs away from the camera", () => {
    expect(notch.signSide).toBe(-1);
    expect(
      makeTrack({
        stripWidth: 223,
        stripHeight: 24,
        wing: 44,
        cameraWidth: 135,
        floats: false,
        bodyHeight: 24,
        side: "right",
      }).signSide,
    ).toBe(1);
  });

  it("never hops into the room kept over it", () => {
    for (const track of [capsule, notch]) {
      expect(figureTop(track) - hopHeight(track, 5)).toBeGreaterThanOrEqual(
        track.ceiling + (track.hidden ? EDGE_CLEAR : OUTLINE_CLEAR) - 1e-6,
      );
    }
  });

  // Draws every case pixel by pixel: seconds on CI, past the 5 s default on a
  // busy 4-core laptop. A slow machine shouldn't fail it; a wrong pixel does.
  it(
    "opens a wing that keeps all of it, and its sign, clear of the ear, the corner and the camera",
    { timeout: 60_000 },
    () => {
      for (const notchHeight of [20, 24, 32, 40, 64]) {
        for (const contour of [
          { shoulderWidth: 0, shoulderHeight: 0, roundness: 0 },
          { shoulderWidth: 100, shoulderHeight: 100, roundness: 100 },
          { shoulderWidth: 300, shoulderHeight: 300, roundness: 200 },
        ]) {
          for (const devicePixelRatio of [1, 1.25, 1.5, 2]) {
            const geometry = makeGeometry({
              screen: { width: 1920, height: 1080 },
              devicePixelRatio,
              silhouette: "notch",
              layout: "spacious",
              notchHeight,
              ...contour,
            });
            const wing = restingWingWidth(geometry);
            const outline = hangingOutline(geometry, wing);
            // Never wider than it needs: its reach with its sign (33 cells) and the room kept, past the ear and corner.
            const cell = restingTrack(geometry, 0, "left").cell;
            expect(wing).toBeLessThanOrEqual(
              Math.max(44, Math.ceil(outline.s + outline.b + 33 * cell + 2 * OUTLINE_CLEAR + 1)),
            );
            for (const side of ["left", "right"] as const) {
              const track = restingTrack(geometry, 0, side);
              expect(track.signSide).not.toBe(0);
              for (const row of reachRows(track)) {
                const [top, bottom, left, right] = row;
                const inset = hangingInset(outline, top, bottom);
                const description = `${notchHeight} ${JSON.stringify(contour)} @${devicePixelRatio} ${side}`;
                // In every direction, round the corners too, not only straight across.
                expect(outlineGap(outline, row), description).toBeGreaterThanOrEqual(OUTLINE_CLEAR - 0.02);
                expect(top, description).toBeGreaterThanOrEqual(EDGE_CLEAR - 1e-6);
                expect(bottom, description).toBeLessThanOrEqual(notchHeight - OUTLINE_CLEAR + 1e-6);
                if (side === "left") {
                  expect(left, description).toBeGreaterThanOrEqual(inset + OUTLINE_CLEAR - 1e-6);
                  expect(right, description).toBeLessThanOrEqual(wing - OUTLINE_CLEAR + 1e-6);
                } else {
                  expect(left, description).toBeGreaterThanOrEqual(wing + geometry.cameraWidth + OUTLINE_CLEAR - 1e-6);
                  expect(right, description).toBeLessThanOrEqual(outline.width - inset - OUTLINE_CLEAR + 1e-6);
                }
              }
            }
            expect(notchMetrics(outline.width, notchHeight, geometry.input).s).toBeLessThan(wing);
          }
        }
      }
    },
  );

  // Draws every case pixel by pixel: seconds on CI, past the 5 s default on a
  // busy 4-core laptop. A slow machine shouldn't fail it; a wrong pixel does.
  it("comes out over an activity's wing clear of its outline, sign and all, or not at all", { timeout: 60_000 }, () => {
    for (const notchHeight of [20, 24, 32, 40]) {
      for (const roundness of [0, 100, 200]) {
        for (const devicePixelRatio of [1, 1.25, 2]) {
          const geometry = makeGeometry({
            screen: { width: 1920, height: 1080 },
            devicePixelRatio,
            silhouette: "notch",
            layout: "spacious",
            notchHeight,
            roundness,
          });
          for (const wing of [30, 44, 54, 64, 90]) {
            const outline = hangingOutline(geometry, wing);
            for (const side of ["left", "right"] as const) {
              const track = activityTrack(geometry, outline.width, side);
              if (!track) continue;
              for (const row of reachRows(track)) {
                expect(
                  outlineGap(outline, row),
                  `${notchHeight} r${roundness} @${devicePixelRatio} w${wing} ${side}`,
                ).toBeGreaterThanOrEqual(OUTLINE_CLEAR - 0.02);
                if (side === "left") expect(row[3]).toBeLessThanOrEqual(wing - OUTLINE_CLEAR + 1e-6);
                else expect(row[2]).toBeGreaterThanOrEqual(wing + geometry.cameraWidth + OUTLINE_CLEAR - 1e-6);
              }
            }
          }
        }
      }
    }
  });

  it("grows every measure with the preview's scale", () => {
    const big = scaledTrack(notch, 2);
    expect(big.width).toBe(446);
    expect(big.size).toBe(notch.size * 2);
    expect(big.hidden).toEqual([88, 358]);
    expect(big.scale).toBe(2);
  });

  it("finds its way over an activity only where the wing fits", () => {
    const geometry = makeGeometry({
      screen: { width: 1920, height: 1080 },
      devicePixelRatio: 1,
      silhouette: "notch",
      layout: "spacious",
    });
    expect(activityTrack(geometry, geometry.cameraWidth + 2 * 44, "left")).not.toBeNull();
    expect(activityTrack(geometry, geometry.cameraWidth + 2 * 10, "left")).toBeNull();
    const floating = makeGeometry({
      screen: { width: 1920, height: 1080 },
      devicePixelRatio: 1,
      silhouette: "capsule",
      layout: "spacious",
    });
    expect(activityTrack(floating, 100, "right")?.hidden).toBeNull();
    expect(figureMiddle(restingTrack(floating, 100, "right"))).toBeCloseTo(50, 6);
    expect(restingTrack(geometry, 100, "right").width).toBe(geometry.cameraWidth + 88);
  });
});

describe("visits", () => {
  it("samples every kind in step, from start to end, on both tracks and sides", () => {
    const mirrored = { ...notch, mirrored: true, rest: notch.width - notch.rest };
    for (const track of [capsule, notch, mirrored]) {
      for (const kind of KINDS) {
        const path = visitPath(kind, track);
        const count = path.keyTimes.length;
        expect(count).toBeGreaterThan(1);
        expect(path.x).toHaveLength(count);
        expect(path.lift).toHaveLength(count);
        expect(path.squash).toHaveLength(count);
        expect(path.gaze).toHaveLength(count);
        expect(path.keyTimes[0]).toBe(0);
        expect(path.keyTimes[count - 1]).toBe(1);
        for (let index = 1; index < count; index++) {
          expect(path.keyTimes[index]!).toBeGreaterThanOrEqual(path.keyTimes[index - 1]!);
        }
        // A capsule has no sides to cross, so it only hops where it rests.
        if (kind.type !== "cross" || track.hidden) expect(path.duration).toBeCloseTo(visitDuration(kind));
      }
    }
  });

  it("ends a lap and an arrival where it rests, the rest out of sight", () => {
    for (const kind of KINDS) {
      const path = visitPath(kind, notch);
      const last = path.x[path.x.length - 1]!;
      if (endsOutOfSight(kind)) {
        if (kind.type !== "countdown" && kind.type !== "retreat") {
          expect(last).toBeGreaterThanOrEqual(notch.hidden![0]);
        }
      } else {
        expect(last).toBeCloseTo(notch.rest);
      }
    }
  });

  it("jumps from the far end to the near one in no time", () => {
    const path = visitPath({ type: "lap" }, capsule);
    const at = path.x.findIndex((x) => x === -capsule.size);
    expect(at).toBeGreaterThan(0);
    expect(path.keyTimes[at]).toBe(path.keyTimes[at - 1]);
    expect(LAP_DURATION).toBeGreaterThan(PASS_DURATION);
  });

  it("mirrors a stroll for the right side", () => {
    const right = { ...notch, mirrored: true, rest: notch.width - notch.rest };
    const seen = visitPath({ type: "pass" }, right);
    const plain = visitPath({ type: "pass" }, notch);
    expect(seen.x[10]).toBeCloseTo(notch.width - plain.x[10]!);
    expect(seen.gaze[40]).toBeCloseTo(-plain.gaze[40]!);
  });

  it("watches a countdown from the camera's left whichever side it rests on", () => {
    const right = { ...notch, mirrored: true, rest: notch.width - notch.rest };
    const path = visitPath({ type: "countdown", total: 5 }, right);
    const middle = path.x[Math.floor(path.x.length / 2)]!;
    expect(middle).toBeLessThan(notch.hidden![0]);
    const gazes = path.gaze.filter((gaze) => gaze === 0.07);
    expect(gazes.length).toBeGreaterThan(0);
  });

  it("hands the strip back on its way home", () => {
    const celebrate: VisitKind = { type: "cameo", reaction: "celebrate" };
    expect(handBack(celebrate, false)).toBeCloseTo(CAMEO_ARRIVAL + cameoHold("celebrate"));
    expect(handBack(celebrate, true)).toBeCloseTo(CAMEO_ARRIVAL + cameoHold("celebrate") + 0.08);
    expect(handBack({ type: "linger", reaction: "yawn" }, false)).toBeCloseTo(cameoHold("yawn"));
    expect(handBack({ type: "lap" }, false)).toBeNull();
  });

  it("names what each kind does", () => {
    expect(visitReaction({ type: "cameo", reaction: "love" })).toBe("love");
    expect(visitReaction({ type: "pass" })).toBeNull();
    expect(watchesTimer({ type: "retreat" })).toBe(true);
    expect(watchesTimer({ type: "cameo", reaction: "love" })).toBe(false);
    expect(takesOnlyItsWing({ type: "pass" })).toBe(false);
    expect(takesOnlyItsWing({ type: "linger", reaction: "yawn" })).toBe(true);
    expect(EXPRESSIONS.wink.left).toBe("open");
  });
});
