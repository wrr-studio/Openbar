// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The string of lights along the island's free edge: where the cord and each
// bulb hang, and how bright each is at a moment (FestiveLights.swift). Plain
// arithmetic, so both apps draw the same string and tests can check it.

import type { Size } from "../island/motion";
import { LIVELY, SLOW } from "./beat";
import {
  capsuleBody,
  capsuleRadius,
  edgeLocal,
  type Edge,
  fromEdge,
  type Geometry,
  notchMetrics,
} from "../island/geometry";

export type LightsMood =
  /** Nothing going on: steady, with a bulb blinking now and then. */
  | "rest"
  /** Agents at work: a slow wave runs along the string. */
  | "work"
  /** A session waits for the person: every bulb breathes over to amber and back. */
  | "wait"
  /** New Year: the colours run along the string. */
  | "party";

export type Rgb = readonly [number, number, number];

/** Red, gold, green, blue and warm white, in the order they hang. */
export const BULB_COLORS: readonly Rgb[] = [
  [255, 90, 78],
  [255, 194, 75],
  [79, 211, 123],
  [88, 166, 255],
  [255, 236, 204],
];
export const AMBER: Rgb = [255, 186, 66];
export const FINISHED: Rgb = [96, 224, 138];

/** Along the string between bulbs, in points. */
export const SPACING = 13;
/** Bulbs between two hooks. */
export const PER_SWAG = 4;
/** How far the cord sags between hooks. */
export const SAG = 3;
/** How far the string climbs each end: under half of it, so a closed island's cord stays off the display's edge. */
const RISE = 14;
const RISE_SHARE = 0.4;
/** Within this many points of an end no bulb hangs, and as many after them the last one grows in. */
const BARE = 3;
const GROWS_IN = 4;
/** From the cord to a bulb's middle, and how long and wide a bulb is. */
export const DROP = 3.4;
export const BULB = { length: 5.4, width: 3.8 };
/** Everything the string draws stays this close to the outline; the round buttons start 12 pt off it. */
export const DEPTH = SAG + DROP + BULB.length / 2 + 0.6;
/** How far a bulb's glow reaches. */
export const GLOW = 13;

export interface Bulb {
  /** Its number along the string: 0 right of the middle, -1 left of it. */
  index: number;
  x: number;
  y: number;
  /** Where on the cord it hangs from. */
  hangX: number;
  hangY: number;
  /** The way it points, a unit vector. */
  dx: number;
  dy: number;
  /** From the middle of the string, along it, negative to the left. */
  along: number;
  /** 0…1: bulbs at the ends grow in as the string lengthens. */
  scale: number;
}

export interface LightString {
  bulbs: Bulb[];
  /** The cord as points to draw through. */
  cord: { x: number; y: number }[];
  /** From the middle to either end, and to where the corners begin. */
  half: number;
  flat: number;
  /** The ends of the outline's free side, corners included. */
  ends: readonly [{ x: number; y: number }, { x: number; y: number }];
}

export interface Contour {
  /** Half the flat part, the corner's radius and the straight run up each end. */
  flat: number;
  radius: number;
  rise: number;
  /** The middle of the flat part, and its depth from the edge. */
  middle: number;
  depth: number;
}

/** The free side of the outline of `size` as seen from its edge: a flat run, two round corners, two short ends. */
export function contourOf(geometry: Geometry, local: Size): Contour {
  if (geometry.floatingGap !== null) {
    const body = capsuleBody(local.width, local.height, geometry.floatingGap);
    const roundness = Math.min(200, Math.max(0, geometry.input.roundness ?? 100)) / 100;
    const radius = Math.min(capsuleRadius(body.height) * roundness, body.height / 2, body.width / 2);
    return {
      flat: Math.max(0, body.width / 2 - radius),
      radius,
      rise: Math.max(0, Math.min((body.height - 2 * radius) * RISE_SHARE, RISE)),
      middle: body.x + body.width / 2,
      depth: body.y + body.height,
    };
  }
  const { s, rise, b } = notchMetrics(local.width, local.height, geometry.input);
  return {
    flat: Math.max(0, local.width / 2 - s - b),
    radius: b,
    rise: Math.max(0, Math.min((local.height - b - rise) * RISE_SHARE, RISE)),
    middle: local.width / 2,
    depth: local.height,
  };
}

/** The outline's point `along` from the middle, with its outward normal, as seen from the edge. */
function pointOn(contour: Contour, along: number) {
  const { flat, radius, middle, depth } = contour;
  const side = along < 0 ? -1 : 1;
  const distance = Math.abs(along);
  if (distance <= flat) return { x: middle + along, y: depth, nx: 0, ny: 1 };
  const arc = (Math.PI / 2) * radius;
  if (distance <= flat + arc && radius > 0) {
    const angle = (distance - flat) / radius;
    return {
      x: middle + side * (flat + Math.sin(angle) * radius),
      y: depth - radius + Math.cos(angle) * radius,
      nx: side * Math.sin(angle),
      ny: Math.cos(angle),
    };
  }
  return { x: middle + side * (flat + radius), y: depth - radius - (distance - flat - arc), nx: side, ny: 0 };
}

/** How far the cord hangs from the outline `along` from the middle: nothing at a hook, most between two. */
export function sagAt(along: number): number {
  const swag = PER_SWAG * SPACING;
  const share = (((along % swag) + swag) % swag) / swag;
  return SAG * 4 * share * (1 - share);
}

/** The cord's distance from the outline on a string that reaches `half` each way: its ends are pinned. */
function gapAt(along: number, half: number): number {
  const room = Math.max(0, half - Math.abs(along));
  return 0.6 + sagAt(along) * Math.min(1, room / SPACING);
}

/**
 * The string of an island of `size` on `edge`, in the frame's own points.
 * Bulbs keep their distance from the middle, so while the island grows the
 * string only gets longer at its ends. `lean` turns a bulb, in radians.
 */
export function lightString(
  geometry: Geometry,
  size: Size,
  edge: Edge,
  lean: (index: number) => number = () => 0,
): LightString {
  const local = edgeLocal(size, edge);
  const contour = contourOf(geometry, local);
  const half = contour.flat + (Math.PI / 2) * contour.radius + contour.rise;
  const turn = (x: number, y: number) => fromEdge(x, y, size, edge);
  const origin = turn(0, 0);
  const direction = (x: number, y: number) => {
    const [tx, ty] = turn(x, y);
    return [tx - origin[0], ty - origin[1]] as const;
  };

  const cord: { x: number; y: number }[] = [];
  const steps = Math.max(2, Math.ceil((2 * half) / 3));
  for (let step = 0; step <= steps; step++) {
    const along = -half + (2 * half * step) / steps;
    const point = pointOn(contour, along);
    const gap = gapAt(along, half);
    const [x, y] = turn(point.x + point.nx * gap, point.y + point.ny * gap);
    cord.push({ x, y });
  }

  const bulbs: Bulb[] = [];
  const count = Math.ceil(half / SPACING);
  for (let index = -count; index < count; index++) {
    const along = (index + 0.5) * SPACING;
    const scale = Math.min(1, (half - Math.abs(along) - BARE) / GROWS_IN);
    if (scale <= 0) continue;
    const point = pointOn(contour, along);
    const gap = gapAt(along, half);
    const [hangX, hangY] = turn(point.x + point.nx * gap, point.y + point.ny * gap);
    let [dx, dy] = direction(point.nx, point.ny);
    // On an upright run a bulb's weight pulls it down a little; on the island's top it stands.
    if (dy >= -0.5) {
      dy += 0.55;
      const length = Math.hypot(dx, dy) || 1;
      dx /= length;
      dy /= length;
    }
    const angle = lean(index);
    if (angle !== 0) {
      const [cos, sin] = [Math.cos(angle), Math.sin(angle)];
      [dx, dy] = [dx * cos - dy * sin, dx * sin + dy * cos];
    }
    bulbs.push({
      index,
      hangX,
      hangY,
      x: hangX + dx * DROP,
      y: hangY + dy * DROP,
      dx,
      dy,
      along,
      scale,
    });
  }
  const end = (side: -1 | 1) => {
    const [x, y] = turn(contour.middle + side * (contour.flat + contour.radius), contour.depth);
    return { x, y };
  };
  return { bulbs, cord, half, flat: contour.flat, ends: [end(-1), end(1)] };
}

/** The part of a string as far as `reach` from its middle. */
export function within(string: LightString, reach: number): LightString {
  if (reach >= string.half) return string;
  const last = string.cord.length - 1;
  // From an even point, as the cut takes the cord two steps at a time.
  const first = 2 * Math.ceil(((string.half - reach) / (2 * string.half)) * (last / 2));
  return {
    ...string,
    bulbs: string.bulbs.filter((bulb) => Math.abs(bulb.along) <= reach),
    cord: string.cord.slice(first, Math.max(first, last - first + 1)),
  };
}

/** A calm string's brightness, with a little difference from bulb to bulb. */
export const STEADY = 0.82;
const steadyOf = (index: number) => STEADY + 0.1 * Math.sin(index * 2.4);

/** How long a blink of one bulb takes. */
export const BLINK = 0.9;
/** A finished session's sweep, from the middle to both ends, twice. */
export const SWEEP = 1.7;
/** One turn of the wave while agents work, and one breath while a session waits. */
export const WAVE = 1.9;
export const BREATH = 2.4;

export interface LightsMoment {
  mood: LightsMood;
  /** Seconds. */
  time: number;
  /** The bulbs that blink, by index, with when each started. */
  blinks?: ReadonlyMap<number, number>;
  /** When a sweep for a finished session started. */
  sweep?: number | null;
  /** 0…1 for each bulb the pointer is near. */
  near?: (bulb: Bulb) => number;
  /** How far from its middle a string that is coming on is lit; all of it without this. */
  reach?: number;
  /** The part around the middle that was lit before. */
  kept?: number;
}

/** A string comes on bulb by bulb, over this many points of it at a time. */
export const FRONT = 60;

const smooth = (value: number) => {
  const t = Math.min(1, Math.max(0, value));
  return t * t * (3 - 2 * t);
};

const mix = (a: Rgb, b: Rgb, share: number): Rgb => [
  a[0] + (b[0] - a[0]) * share,
  a[1] + (b[1] - a[1]) * share,
  a[2] + (b[2] - a[2]) * share,
];

/** How a bulb looks at a moment. */
export interface BulbLook {
  /** Its own colour, as a place in BULB_COLORS. */
  own: number;
  /** The colour that says something, laid over its own by `share`. */
  over: Rgb | null;
  share: number;
  /** How bright it is, 0…1. */
  level: number;
}

/** The colour a look comes to. */
export const shownColor = ({ own, over, share }: BulbLook): Rgb =>
  over ? mix(BULB_COLORS[own]!, over, share) : BULB_COLORS[own]!;

const placeOf = (index: number) => ((index % BULB_COLORS.length) + BULB_COLORS.length) % BULB_COLORS.length;

/** One bulb at `moment`. */
export function lit(bulb: Bulb, half: number, moment: LightsMoment): BulbLook {
  const { mood, time } = moment;
  let own = placeOf(bulb.index);
  let over: Rgb | null = null;
  let share = 0;
  let level = steadyOf(bulb.index);
  if (mood === "wait") {
    const breath = 0.5 - 0.5 * Math.cos((time / BREATH) * 2 * Math.PI);
    over = AMBER;
    share = 0.12 + 0.88 * smooth(breath * 1.25);
    level = 0.58 + 0.4 * breath;
  } else if (mood === "party") {
    const run = bulb.index / 4 - time / 1.1;
    own = placeOf(bulb.index - Math.floor(time * 2));
    level = 0.3 + 0.7 * smooth(0.5 + 0.5 * Math.cos(run * 2 * Math.PI));
  } else if (mood === "work") {
    // The wave runs from left to right, one bulb in three bright.
    const phase = bulb.index / 3 - time / WAVE;
    level = 0.42 + 0.56 * smooth(0.5 + 0.5 * Math.cos(phase * 2 * Math.PI));
  } else {
    const blink = moment.blinks?.get(bulb.index);
    if (blink !== undefined) {
      const age = (time - blink) / BLINK;
      if (age >= 0 && age <= 1) level *= 1 - 0.72 * Math.sin(age * Math.PI);
    }
  }
  if (moment.sweep !== undefined && moment.sweep !== null) {
    const age = (time - moment.sweep) / SWEEP;
    if (age >= 0 && age <= 1) {
      const run = (age * 2) % 1;
      const front = run * (half + 40);
      const lead = 1 - Math.min(1, Math.abs(Math.abs(bulb.along) - front) / 46);
      const green = smooth(lead) * (age > 0.92 ? (1 - age) / 0.08 : 1);
      // Where the green passes it takes over from the amber.
      if (green > share || !over) {
        over = FINISHED;
        share = green;
      }
      level = Math.max(level, 0.35 + 0.65 * green);
    }
  }
  const near = moment.near?.(bulb) ?? 0;
  if (near > 0) level += (1 - level) * near;
  const away = Math.abs(bulb.along);
  if (moment.reach !== undefined && away > (moment.kept ?? 0)) level *= smooth((moment.reach - away) / FRONT);
  return { own, over, share, level: Math.min(1, Math.max(0, level)) };
}

/** Whether the string changes by itself in this mood, and how many times a second it is worth drawing. */
export const lightsRate = (mood: LightsMood): number => (mood === "party" ? LIVELY : mood === "rest" ? 0 : SLOW);

// MARK: Swinging

/** How stiff a hanging bulb is, and how soon it hangs still again. */
const STIFFNESS = 110;
const DAMPING = 2.6;
const MOST_LEAN = 0.9;

/** Each bulb on its cord: pushed by the island growing or by the pointer, it swings out within about a second. */
export class Swing {
  private bulbs = new Map<number, { angle: number; speed: number }>();

  readonly lean = (index: number) => this.bulbs.get(index)?.angle ?? 0;

  push(index: number, speed: number) {
    const bulb = this.bulbs.get(index) ?? { angle: 0, speed: 0 };
    bulb.speed = Math.min(9, Math.max(-9, bulb.speed + speed));
    this.bulbs.set(index, bulb);
  }

  /** Moves every bulb on by `seconds`. */
  step(seconds: number) {
    const steps = Math.max(1, Math.ceil(seconds / 0.012));
    const dt = Math.min(0.1, seconds) / steps;
    for (const [index, bulb] of this.bulbs) {
      for (let i = 0; i < steps; i++) {
        bulb.speed += (-STIFFNESS * bulb.angle - DAMPING * bulb.speed) * dt;
        bulb.angle = Math.min(MOST_LEAN, Math.max(-MOST_LEAN, bulb.angle + bulb.speed * dt));
      }
      if (Math.abs(bulb.angle) < 0.012 && Math.abs(bulb.speed) < 0.12) this.bulbs.delete(index);
    }
  }

  get moving() {
    return this.bulbs.size > 0;
  }

  still() {
    this.bulbs.clear();
  }
}
