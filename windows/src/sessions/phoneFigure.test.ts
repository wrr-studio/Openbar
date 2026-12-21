// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { describe, expect, it } from "vitest";
import { characterOf, resolvedCostume } from "./clawd/costume";
import { basePose, HEIGHT, pixels, WIDTH } from "./clawd/sprite";
import { FIGURE_BACKGROUND, FIGURE_CANVAS, FIGURE_SCALE, figureImage } from "./phoneFigure";

const at = (image: Uint8ClampedArray, width: number, x: number, y: number) =>
  Array.from(image.slice((y * width + x) * 4, (y * width + x) * 4 + 4));

describe("a session's figure for the phone", () => {
  it("blows each pixel up into a square, centred, on a solid background", () => {
    // Two pixels: red, then clear.
    const sprite = new Uint8ClampedArray([255, 0, 0, 255, 0, 0, 0, 0]);
    const image = figureImage(sprite, 2, 1, 2, { width: 6, height: 4 }, [1, 2, 3]);
    expect(image.length).toBe(6 * 4 * 4);
    const red = [255, 0, 0, 255];
    const background = [1, 2, 3, 255];
    for (const [x, y] of [
      [1, 1],
      [2, 1],
      [1, 2],
      [2, 2],
    ])
      expect(at(image, 6, x, y)).toEqual(red);
    for (const [x, y] of [
      [0, 0],
      [3, 1],
      [4, 2],
      [5, 3],
      [1, 0],
      [1, 3],
    ])
      expect(at(image, 6, x, y)).toEqual(background);
  });

  // Draws every case pixel by pixel: seconds on CI, past the 5 s default on a
  // busy 4-core laptop. A slow machine shouldn't fail it; a wrong pixel does.
  it("draws Clawd 12 times its size in the middle of 360 × 330, nothing clear", { timeout: 60_000 }, () => {
    const character = characterOf("claude");
    const image = figureImage(pixels(resolvedCostume("s1", null, null, character), basePose({}), character));
    const { width, height } = FIGURE_CANVAS;
    expect(image.length).toBe(width * height * 4);
    for (let i = 3; i < image.length; i += 4) expect(image[i]).toBe(255);
    const background = [...FIGURE_BACKGROUND, 255];
    const left = (width - WIDTH * FIGURE_SCALE) / 2;
    const top = (height - HEIGHT * FIGURE_SCALE) / 2;
    expect([left, top]).toEqual([36, 33]);
    // Outside the figure's square: only the background.
    let drawn = 0;
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const inside = x >= left && x < width - left && y >= top && y < height - top;
        const pixel = at(image, width, x, y);
        if (!inside) expect(pixel).toEqual(background);
        else if (pixel.join() !== background.join()) drawn++;
      }
    }
    // Whole 12 × 12 squares of the sprite's pixels.
    expect(drawn % (FIGURE_SCALE * FIGURE_SCALE)).toBe(0);
    expect(drawn).toBeGreaterThan(0);
  });
});
