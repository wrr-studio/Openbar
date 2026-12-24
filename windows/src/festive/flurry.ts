// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The snowfall of the closed island: a few flakes sift through it, dim behind
// what it says, and on out of it for a little way (FestiveFlurry.swift).
// Points here are measured from where the island touches its edge, in the
// middle, so the flakes stay where they are while it changes its size.

import { edgeLocal, type Edge, fromEdge, type Geometry } from "../island/geometry";
import type { Size } from "../island/motion";
import { SLOW } from "./beat";
import { contourOf } from "./lights";

/** How far outside the island a flake is seen. */
export const REACH = 36;
/** Times a second the flakes move on. */
export const FLURRY_RATE = SLOW;
const MOST = 34;

export interface FlurryFlake {
  x: number;
  y: number;
  vx: number;
  fall: number;
  phase: number;
  far: boolean;
  /** Its place among the lights' colours: confetti at New Year. */
  tint: number | null;
}

/** Where flakes fall. `top` and `bottom` take in the stretch outside the island. */
export interface FlurrySky {
  /** The island's middle on its edge, in the frame's points. */
  origin: { x: number; y: number };
  left: number;
  right: number;
  top: number;
  bottom: number;
  /** The part over the island, its flat half and its corner. */
  inner: { top: number; bottom: number };
  flat: number;
  radius: number;
  edge: Edge;
}

/** The sky of an island of `size`, which ends `reach` points outside it. */
export function flurrySky(geometry: Geometry, size: Size, edge: Edge, reach = REACH): FlurrySky {
  const local = edgeLocal(size, edge);
  const contour = contourOf(geometry, local);
  const { flat, radius, depth } = contour;
  const gap = geometry.floatingGap ?? 0;
  const [x, y] = fromEdge(contour.middle, 0, size, edge);
  const base = { origin: { x, y }, flat, radius, edge };
  const half = Math.max(4, flat + radius - 3);
  if (edge === "top")
    return { ...base, left: -half, right: half, top: gap, bottom: depth + reach, inner: { top: gap, bottom: depth } };
  if (edge === "bottom")
    return {
      ...base,
      left: -half,
      right: half,
      top: -depth - reach,
      bottom: -gap,
      inner: { top: -depth, bottom: -gap },
    };
  const [near, end] = [gap + 3, Math.max(gap + 5, depth - 3)];
  const across = edge === "left" ? { left: near, right: end } : { left: -end, right: -near };
  return { ...base, ...across, top: -half, bottom: half + reach, inner: { top: -half, bottom: half } };
}

/** Where the island's outline is under or over `x`, on its free side. */
function outlineAt(sky: FlurrySky, x: number): { top: number; bottom: number } {
  const past = Math.abs(x) - sky.flat;
  if (past <= 0 || sky.edge === "left" || sky.edge === "right") return sky.inner;
  const rise = sky.radius - Math.sqrt(Math.max(0, sky.radius ** 2 - past ** 2));
  return sky.edge === "top"
    ? { top: sky.inner.top, bottom: sky.inner.bottom - rise }
    : { top: sky.inner.top + rise, bottom: sky.inner.bottom };
}

/** How a flake shows, `cell` points large: dim over the island, clear outside it, gone at the sky's end. */
export function flakeLook(sky: FlurrySky, flake: Pick<FlurryFlake, "x" | "y" | "far">) {
  const { top, bottom } = outlineAt(sky, flake.x);
  const cell = flake.far ? 1 : 2;
  const past = Math.max(top - flake.y - cell, flake.y - bottom);
  const strength = flake.far ? 0.55 : 1;
  if (past > 0) {
    const reach = Math.max(1, sky.bottom - sky.top - (sky.inner.bottom - sky.inner.top));
    return { alpha: 0.92 * strength * Math.max(0, 1 - past / reach), cell };
  }
  // It comes out of the island's own top edge softly.
  const begun = sky.top === sky.inner.top ? Math.min(1, Math.max(0, flake.y - sky.top) / 5) : 1;
  return { alpha: 0.42 * strength * begun, cell };
}

export class Flurry {
  flakes: FlurryFlake[] = [];
  /** New flakes come in the lights' colours. */
  confetti = false;
  private due = 0;

  constructor(private readonly random: () => number = Math.random) {}

  private flake(x: number, y: number, vx = 0): FlurryFlake {
    const far = this.random() < 0.4;
    return {
      x,
      y,
      vx,
      fall: far ? 9 + this.random() * 5 : 15 + this.random() * 9,
      phase: this.random() * Math.PI * 2,
      far,
      tint: this.confetti ? Math.floor(this.random() * 5) : null,
    };
  }

  /** Moves everything on by `seconds`, letting in `rate` flakes a second. */
  step(seconds: number, sky: FlurrySky, rate: number) {
    for (const flake of this.flakes) {
      flake.phase += seconds * 1.6;
      flake.vx *= Math.exp(-seconds * 2.4);
      flake.x += (flake.vx + Math.sin(flake.phase) * 4) * seconds;
      flake.y += flake.fall * seconds;
    }
    this.flakes = this.flakes.filter((flake) => flake.y < sky.bottom);
    if (rate <= 0) {
      this.due = 0;
      return;
    }
    this.due += seconds * rate;
    while (this.due >= 1) {
      this.due -= 1;
      if (this.flakes.length < MOST)
        this.flakes.push(this.flake(sky.left + this.random() * (sky.right - sky.left), sky.top));
    }
  }

  /** Shakes `count` flakes off the island's lower side. */
  shake(count: number, sky: FlurrySky) {
    for (let i = 0; i < count && this.flakes.length < MOST; i++) {
      const x = sky.left + this.random() * (sky.right - sky.left);
      const y = outlineAt(sky, x).bottom - 2 - this.random() * 12;
      this.flakes.push(this.flake(x, y, (this.random() - 0.5) * 22));
    }
  }

  get falling() {
    return this.flakes.length > 0;
  }
}

/** Flakes a second for an island this wide while it snows: a long strip needs more to look the same. */
export const flurryRate = (sky: FlurrySky): number => Math.min(6, Math.max(1.4, (sky.right - sky.left) / 62));
