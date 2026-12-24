// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// Draws the snow, the snowman and the sky into a canvas with one pixel a
// point, which the page scales up unsmoothed (FestiveScene.swift).

import { type Ball, ballRadius, CELL, hangAt, type Pile, type SnowField } from "./snow";
import { type Fireworks, SLEIGH, SLEIGH_COLORS } from "./sky";
import { SNOWMAN, SNOWMAN_COLORS, snowmanCells, type SnowmanPose } from "./snowman";

type Context = CanvasRenderingContext2D;
type Rgb = readonly [number, number, number];

const rgb = (color: Rgb, alpha = 1) => `rgb(${color[0]} ${color[1]} ${color[2]} / ${alpha})`;

export const SNOW: Rgb = [246, 249, 253];
const SNOW_MIDDLE: Rgb = [219, 229, 241];
const SNOW_LOW: Rgb = [176, 192, 216];

/** A column's height in whole cells and its ground in whole points, filled again for each pile. */
let cells = new Int16Array(1024);
let bases = new Int16Array(1024);
const NO_GROUND = -32768;

/** A number that changes when a drift would be drawn differently. */
export function pileKey(pile: Pile): number {
  let key =
    Math.imul(Math.round(pile.x) * 4099 + Math.round(pile.y), 31) + Math.round(pile.alpha * 50) + (pile.under ?? 0);
  for (const height of pile.heights) key = (Math.imul(key, 31) + Math.round(height)) | 0;
  return key;
}

/** Row by row in runs of one shade, so a whole drift is a few dozen rectangles. */
export function paintPile(context: Context, pile: Pile) {
  if (pile.alpha <= 0) return;
  const { heights, ground } = pile;
  const columns = heights.length;
  if (cells.length <= columns) {
    cells = new Int16Array(columns + 1);
    bases = new Int16Array(columns + 1);
  }
  let tallest = 0;
  for (let column = 0; column < columns; column++) {
    cells[column] = Math.max(0, Math.round(heights[column]!));
    bases[column] = Number.isNaN(ground[column]!) ? NO_GROUND : Math.round(pile.y + ground[column]!);
    tallest = Math.max(tallest, cells[column]!);
  }
  const left = Math.round(pile.x);
  const shades = [rgb(SNOW_LOW, pile.alpha), rgb(SNOW_MIDDLE, pile.alpha), rgb(SNOW, pile.alpha)];
  const shadeAt = (column: number, level: number) => {
    if (column >= columns || bases[column] === NO_GROUND || cells[column]! <= level) return -1;
    return level === cells[column]! - 1 ? 2 : level === 0 && cells[column]! > 2 ? 0 : 1;
  };
  for (let level = 0; level < tallest; level++) {
    let start = 0;
    let shade = shadeAt(0, level);
    for (let column = 1; column <= columns; column++) {
      const next = shadeAt(column, level);
      if (next === shade && (next < 0 || bases[column] === bases[start])) continue;
      if (shade >= 0) {
        context.fillStyle = shades[shade]!;
        context.fillRect(left + start * CELL, bases[start]! - (level + 1) * CELL, (column - start) * CELL, CELL);
      }
      start = column;
      shade = next;
    }
  }
  const deepest = pile.kind === "card" ? 2 : (pile.under ?? 0);
  for (let row = 0; row < deepest; row++) {
    let start = 0;
    let shade = -1;
    for (let column = 0; column <= columns; column++) {
      const hang = column < columns ? hangAt(pile, column) : 0;
      const next = hang <= row ? -1 : row === hang - 1 ? 0 : 1;
      if (next === shade) continue;
      if (shade >= 0) {
        context.fillStyle = shades[shade]!;
        context.fillRect(left + start * CELL, bases[start]! + row * CELL, (column - start) * CELL, CELL);
      }
      start = column;
      shade = next;
    }
  }
}

const inCard = (field: SnowField, x: number, y: number) => {
  for (const pile of field.piles.values()) {
    if (pile.kind === "card" && x >= pile.x && x < pile.x + pile.width && y >= pile.y && y < pile.y + pile.height)
      return true;
  }
  return false;
};

/** Far ones and near ones, each dimmer behind a card. */
const FLAKES = [
  { far: true, behind: true, style: rgb(SNOW_LOW, 0.16), size: 1 },
  { far: true, behind: false, style: rgb(SNOW_LOW, 0.42), size: 1 },
  { far: false, behind: true, style: rgb(SNOW, 0.2), size: CELL },
  { far: false, behind: false, style: rgb(SNOW, 0.86), size: CELL },
];

export function paintFlakes(context: Context, field: SnowField) {
  const at = field.flakes.map((flake) => {
    const [x, y] = [Math.round(flake.x), Math.round(flake.y)];
    return { x, y, far: flake.far, behind: inCard(field, x, y) };
  });
  for (const { far, behind, style, size } of FLAKES) {
    context.fillStyle = style;
    for (const flake of at)
      if (flake.far === far && flake.behind === behind) context.fillRect(flake.x, flake.y, size, size);
  }
}

export function paintClumps(context: Context, field: SnowField) {
  for (const clump of field.clumps) {
    context.fillStyle = rgb(clump.age < 0.12 ? SNOW : SNOW_MIDDLE, inCard(field, clump.x, clump.y) ? 0.45 : 1);
    context.fillRect(Math.round(clump.x), Math.round(clump.y), clump.size, clump.size);
  }
}

export function paintBall(context: Context, ball: Ball) {
  const cells = Math.max(2, Math.round(ballRadius(ball.mass) / CELL));
  const [cx, cy] = [Math.round(ball.x), Math.round(ball.y)];
  for (let row = -cells; row < cells; row++) {
    const across = Math.round(Math.sqrt(Math.max(0, cells * cells - (row + 0.5) ** 2)));
    if (across <= 0) continue;
    const y = cy + row * CELL;
    context.fillStyle = rgb(SNOW);
    context.fillRect(cx - across * CELL, y, across * 2 * CELL, CELL);
    // The shade stays below and to the right, like the light.
    const shade = Math.max(0, Math.round(across * 0.55 + row * 0.5));
    if (shade > 0) {
      context.fillStyle = rgb(row > cells * 0.35 ? SNOW_LOW : SNOW_MIDDLE);
      context.fillRect(cx + (across - shade) * CELL, y, shade * CELL, CELL);
    }
  }
  if (cells < 3) return;
  // Two dents turn with it.
  for (const turn of [0, 2.4]) {
    const angle = ball.angle + turn;
    context.fillStyle = rgb(SNOW_LOW);
    context.fillRect(
      cx + Math.round((Math.cos(angle) * cells * 0.5 * CELL) / CELL) * CELL,
      cy + Math.round((Math.sin(angle) * cells * 0.5 * CELL) / CELL) * CELL,
      CELL,
      CELL,
    );
  }
}

/** The snowman with his things, his ground at `y` and the picture's left side at `x`. */
export function paintSnowman(
  context: Context,
  x: number,
  y: number,
  { count, presents, raised }: { count: number; presents: number; raised: number },
  pose: SnowmanPose,
) {
  const cells = snowmanCells(count, pose, presents, raised);
  const top = Math.round(y) - SNOWMAN.rows * CELL;
  for (let row = 0; row < SNOWMAN.rows; row++) {
    let from = 0;
    for (let column = 1; column <= SNOWMAN.columns; column++) {
      const letter = cells[row * SNOWMAN.columns + from];
      if (column < SNOWMAN.columns && cells[row * SNOWMAN.columns + column] === letter) continue;
      if (letter !== undefined) {
        context.fillStyle = rgb(SNOWMAN_COLORS[letter]!);
        context.fillRect(Math.round(x) + from * CELL, top + row * CELL, (column - from) * CELL, CELL);
      }
      from = column;
    }
  }
}

/** The far sleigh, dim as something behind the snow. */
export function paintSleigh(context: Context, x: number, y: number, frame: number, alpha = 0.8) {
  const rows = SLEIGH[frame % SLEIGH.length]!;
  rows.forEach((row, dy) => {
    for (let dx = 0; dx < row.length; dx++) {
      const color = SLEIGH_COLORS[row[dx]!];
      if (!color) continue;
      context.fillStyle = rgb(color, alpha);
      context.fillRect(Math.round(x) + dx, Math.round(y) + dy, 1, 1);
    }
  });
}

/** The trail behind a spark: how long ago it was there, and how much of it is left. */
const TRAIL = [
  [0.13, 0.2],
  [0.065, 0.45],
  [0, 1],
] as const;

export function paintFireworks(context: Context, fireworks: Fireworks) {
  for (const rocket of fireworks.rockets) {
    context.fillStyle = rgb(rocket.color, 0.9);
    context.fillRect(Math.round(rocket.x), Math.round(rocket.y), 2, 4);
    context.fillStyle = rgb(rocket.color, 0.3);
    context.fillRect(Math.round(rocket.x), Math.round(rocket.y) + 4, 1, 8);
  }
  for (const spark of fireworks.sparks) {
    const left = 1 - spark.age / spark.life;
    for (const [back, dim] of TRAIL) {
      const ago = Math.min(back, spark.age);
      const size = back === 0 && left > 0.55 ? 2 : 1;
      context.fillStyle = rgb(spark.color, Math.min(1, left * 1.6) * dim);
      context.fillRect(Math.round(spark.x - spark.vx * ago), Math.round(spark.y - spark.vy * ago), size, size);
    }
  }
}
