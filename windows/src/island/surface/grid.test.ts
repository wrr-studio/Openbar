// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { afterEach, describe, expect, it, vi } from "vitest";
import { gridLength, onGrid } from "./grid";

/** What the browser makes of a length: 64ths of a device pixel, the rest cut off. */
const laidOut = (length: number, ratio: number) => Math.trunc(length * ratio * 64);

describe("layout grid", () => {
  afterEach(() => vi.unstubAllGlobals());

  it.each([1, 1.25, 1.5, 1.75, 2])("keeps a strip in place while the island moves around it, at %s", (ratio) => {
    vi.stubGlobal("window", { devicePixelRatio: ratio });
    const rest = 226.3 + 1 / 3;
    const seen = new Set<number>();
    const cutDown = new Set<number>();
    for (let swell = 0; swell <= 6; swell += 0.013) {
      // The frame, the island in it and the strip in the island.
      const frame = rest - 3;
      const island = rest - swell / 2;
      seen.add(
        laidOut(gridLength(frame), ratio) +
          laidOut(gridLength(onGrid(island) - onGrid(frame)), ratio) +
          laidOut(gridLength(onGrid(rest) - onGrid(island)), ratio),
      );
      cutDown.add(laidOut(frame, ratio) + laidOut(island - frame, ratio) + laidOut(rest - island, ratio));
    }
    expect(seen.size).toBe(1);
    expect(cutDown.size).toBeGreaterThan(1);
  });

  it("holds on either side of zero", () => {
    vi.stubGlobal("window", { devicePixelRatio: 1.5 });
    for (const step of [-7, -1, 0, 1, 7]) expect(laidOut(gridLength(step / 96), 1.5)).toBe(step);
  });
});
