// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { describe, expect, it } from "vitest";
import { capsuleBody, makeGeometry, notchMetrics, rowInset } from "./geometry";

const size = { width: 600, height: 64 };
const geometry = (silhouette: "notch" | "capsule", roundness: number, ears: number) =>
  makeGeometry({
    screen: { width: 1920, height: 1080 },
    devicePixelRatio: 1,
    silhouette,
    layout: "spacious",
    roundness,
    shoulderWidth: ears,
    shoulderHeight: ears,
  });

describe("a row's room to the outline's ends", () => {
  it("keeps clear of a notch's ears, and of its corners where they reach the row", () => {
    const round = geometry("notch", 200, 300);
    const { s, b } = notchMetrics(size.width, size.height, round.input);
    const beside = rowInset(round, size, { from: 4, to: 20 }, 8);
    const far = rowInset(round, size, { from: 44, to: 60 }, 8);
    expect(beside).toBe(s + 8);
    expect(far).toBeGreaterThan(beside);
    // The row's outer corner is inside the rounded one.
    const [x, y] = [far - s - b, 60 - (size.height - b)];
    expect(x >= 0 || Math.hypot(x, y) <= b).toBe(true);
  });

  it("is the same at both sides of a capsule", () => {
    const round = geometry("capsule", 200, 100);
    const body = capsuleBody(size.width, size.height, round.floatingGap!);
    const near = rowInset(round, size, { from: body.y + 3, to: body.y + 18 }, 8);
    const far = rowInset(round, size, { from: size.height - body.y - 18, to: size.height - body.y - 3 }, 8);
    expect(near).toBeCloseTo(far, 6);
    expect(near).toBeGreaterThan(rowInset(round, size, { from: 24, to: 40 }, 8));
  });

  it("asks for the gap alone beside square corners", () => {
    const square = geometry("notch", 0, 0);
    expect(rowInset(square, size, { from: 44, to: 60 }, 8)).toBe(8);
  });
});
