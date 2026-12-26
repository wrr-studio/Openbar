// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { describe, expect, it } from "vitest";
import {
  arrowHead,
  begin,
  counts,
  drawMarks,
  extend,
  LONGEST,
  nextNumber,
  sentSize,
  toPicture,
  type Mark,
} from "./marks";

const size = { width: 1600, height: 900 };

/** Notes the calls a canvas gets. */
function recorder() {
  const calls: [string, ...unknown[]][] = [];
  const ctx = new Proxy({} as Record<string, unknown>, {
    get: (target, key: string) => target[key] ?? ((...args: unknown[]) => calls.push([key, ...args])),
    set: (target, key: string, value) => {
      target[key] = value;
      calls.push([`${key}=`, value]);
      return true;
    },
  });
  return { ctx: ctx as unknown as Parameters<typeof drawMarks>[0], calls };
}

describe("marks on a picture", () => {
  // The same spot of the screen's picture, at the sizes 100, 150 and 200 % leave it on the page.
  it.each([1, 1.5, 2])("land on the same place at %d scale", (scale) => {
    const shown = { left: 40 / scale, top: 20 / scale, width: 800 / scale, height: 450 / scale };
    const pointer = { x: shown.left + shown.width * 0.25, y: shown.top + shown.height * 0.5 };
    const at = toPicture(pointer, shown, size);
    expect(at.x).toBeCloseTo(400, 6);
    expect(at.y).toBeCloseTo(450, 6);
  });

  it("stay in the picture when the pointer leaves it", () => {
    const shown = { left: 10, top: 10, width: 100, height: 100 };
    expect(toPicture({ x: -50, y: 500 }, shown, size)).toEqual({ x: 0, y: 900 });
  });

  it("count up, and go on from the last number after an undo", () => {
    const marks: Mark[] = [];
    for (const x of [1, 2, 3]) marks.push(begin("number", { x, y: 0 }, marks));
    expect(marks.map((m) => m.kind === "number" && m.value)).toEqual([1, 2, 3]);
    expect(nextNumber(marks.slice(0, -1))).toBe(3);
    expect(nextNumber([])).toBe(1);
  });

  it("a click with the arrow or the box leaves nothing, with the pen a dot", () => {
    const at = { x: 5, y: 5 };
    expect(counts(begin("arrow", at, []), size)).toBe(false);
    expect(counts(begin("box", at, []), size)).toBe(false);
    expect(counts(begin("pen", at, []), size)).toBe(true);
    expect(counts(extend(begin("arrow", at, []), { x: 300, y: 5 }, size), size)).toBe(true);
  });

  it("a pen drops points that add nothing", () => {
    const pen = begin("pen", { x: 0, y: 0 }, []);
    expect(extend(pen, { x: 1, y: 0 }, size)).toBe(pen);
    expect(extend(pen, { x: 40, y: 0 }, size)).toMatchObject({ points: [{ x: 0 }, { x: 40 }] });
  });

  it("an arrow ends at its tip", () => {
    const { left, right, neck } = arrowHead({ x: 0, y: 0 }, { x: 200, y: 0 }, 10);
    expect(neck.x).toBeLessThan(200);
    expect(left.x).toBeLessThan(neck.x);
    expect(left.y).toBeCloseTo(-right.y);
  });

  it("are drawn in the picture's pixels, the white edge under the color", () => {
    const { ctx, calls } = recorder();
    drawMarks(ctx, [{ kind: "box", from: { x: 300, y: 200 }, to: { x: 100, y: 50 } }], size);
    expect(calls.filter(([name]) => name === "rect")).toEqual([
      ["rect", 100, 50, 200, 150],
      ["rect", 100, 50, 200, 150],
    ]);
    const colors = calls.filter(([name]) => name === "strokeStyle=").map(([, color]) => color);
    expect(colors).toEqual(["#ffffff", "#ff453a"]);
  });

  it("a picture too long for a model is made to fit, any other keeps its size", () => {
    expect(sentSize(size)).toEqual(size);
    expect(sentSize({ width: 1000, height: LONGEST * 2 })).toEqual({ width: 500, height: LONGEST });
  });
});
