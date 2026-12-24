// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The winter night behind the settings' preview: a sky with stars, two ranges
// of snowy hills and pines, in the same pixels as the snow (FestiveLandscape.swift).

import { CELL } from "./snow";

type Rgb = readonly [number, number, number];

const SKY: readonly Rgb[] = [
  [13, 22, 41],
  [18, 31, 55],
  [26, 44, 73],
  [38, 62, 94],
  [56, 84, 116],
];
const FAR_HILL: Rgb = [92, 121, 153];
const FAR_EDGE: Rgb = [128, 156, 186];
const NEAR_HILL: Rgb = [203, 217, 234];
const NEAR_EDGE: Rgb = [240, 245, 251];
const NEAR_SHADE: Rgb = [176, 194, 218];
const PINE: Rgb = [27, 58, 57];
const PINE_SHADE: Rgb = [20, 44, 47];
const FAR_PINE: Rgb = [58, 87, 112];

/** A fixed row of numbers in 0…1, so the picture is the same every time. */
export function scatter(index: number, salt = 0): number {
  const value = Math.sin(index * 127.1 + salt * 311.7) * 43758.5453;
  return value - Math.floor(value);
}

/** How high the hills stand in a column, in cells. */
export const farHill = (column: number) =>
  Math.round(26 + 7 * Math.sin(column * 0.031 + 0.6) + 4 * Math.sin(column * 0.073 + 2));
export const nearHill = (column: number) =>
  Math.round(11 + 5 * Math.sin(column * 0.022 + 3.4) + 2.4 * Math.sin(column * 0.061));

/** Paints it `width` by `height` points, its ground at the bottom. */
export function paintLandscape(context: CanvasRenderingContext2D, width: number, height: number) {
  const columns = Math.ceil(width / CELL);
  const rows = Math.ceil(height / CELL);
  const cell = (x: number, y: number, w: number, h: number, color: Rgb, alpha = 1) => {
    context.fillStyle = `rgb(${color[0]} ${color[1]} ${color[2]} / ${alpha})`;
    context.fillRect(x * CELL, y * CELL, w * CELL, h * CELL);
  };
  const band = rows / SKY.length;
  SKY.forEach((color, i) => {
    cell(0, Math.floor(i * band), columns, Math.ceil(band) + 1, color);
    // Bands meet in a dither of two rows.
    if (i === 0) return;
    const y = Math.floor(i * band);
    for (let x = 0; x < columns; x++) {
      if (x % 2 === 0) cell(x, y, 1, 1, SKY[i - 1]!);
      if (x % 4 === 1) cell(x, y + 1, 1, 1, SKY[i - 1]!);
    }
  });
  const stars = Math.round(columns / 9);
  for (let i = 0; i < stars; i++) {
    const x = Math.floor(scatter(i, 1) * columns);
    const y = Math.floor(scatter(i, 2) * rows * 0.5);
    cell(x, y, 1, 1, [226, 236, 250], 0.25 + 0.6 * scatter(i, 3));
  }

  const pine = (x: number, ground: number, tall: number, color: Rgb, shade: Rgb, snow: Rgb | null) => {
    for (let row = 0; row < tall; row++) {
      const tier = row % 4;
      const half = Math.floor((row / tall) * (tall * 0.36)) + (tier === 3 ? 1 : 0);
      const y = ground - tall + row;
      cell(x - half, y, half * 2 + 1, 1, color);
      if (half > 0) cell(x + 1, y, half, 1, shade);
      if (snow && tier === 0 && half > 0) cell(x - half, y, Math.max(1, half), 1, snow);
    }
    if (snow) cell(x, ground - tall, 1, 1, snow);
    cell(x, ground, 1, 1, shade);
  };

  for (let i = 0; i < columns / 13; i++) {
    const x = Math.floor((i + scatter(i, 4)) * 13);
    pine(x, rows - farHill(x) + 1, 5 + Math.floor(scatter(i, 5) * 4), FAR_PINE, FAR_PINE, null);
  }
  for (let x = 0; x < columns; x++) {
    const top = rows - farHill(x);
    cell(x, top, 1, rows - top, FAR_HILL);
    cell(x, top, 1, 1, FAR_EDGE);
  }
  for (let i = 0; i < columns / 30; i++) {
    const x = Math.floor((i + 0.15 + scatter(i, 6) * 0.7) * 30);
    pine(x, rows - nearHill(x) + 1, 12 + Math.floor(scatter(i, 7) * 9), PINE, PINE_SHADE, NEAR_EDGE);
  }
  for (let x = 0; x < columns; x++) {
    const top = rows - nearHill(x);
    cell(x, top, 1, rows - top, NEAR_HILL);
    cell(x, top, 1, 1, NEAR_EDGE);
    if (scatter(x, 8) < 0.16) cell(x, top + 2 + Math.floor(scatter(x, 9) * 6), 2, 1, NEAR_SHADE);
  }
}
