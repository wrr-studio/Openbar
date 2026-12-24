// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// Which of the lights hang where the island's window is cut to what it draws
// (X11). What a cut has just opened or closed is black for a frame, so the cut
// changes as seldom as it can: lights that hang stay in place while the island
// gets longer, and the rest hang once it stands still, dark at first.

import type { Edge } from "../island/geometry";
import type { HitRect } from "../shared/bridge";
import { BULB, type Bulb, FRONT, type LightString } from "./lights";

/** The island has stood still for this long, in seconds, before more lights hang. */
export const HANGS_AFTER = 0.1;
/** They come on away from the middle, by this many points a second. */
const LIGHTS_UP = 1000;
/** They follow an island that swells by less than this under the pointer (`hoverPulse`). */
const SWELLS = 7;
/** On an island that gets shorter they stay this far from its corners. */
const CLEAR = 12;
/** A swinging bulb keeps this much room to each side, so the cut seldom has to follow it. */
const ROOM = 1.2;

function bulbBox(bulb: Bulb, room = 0) {
  const upright = Math.abs(bulb.dy) >= Math.abs(bulb.dx);
  const [across, along] = [BULB.width + 0.6 + 2 * room, BULB.length + 1.4 + room];
  const [width, height] = upright ? [across, along] : [along, across];
  const [x, y] = [bulb.x + bulb.dx * 0.6 - width / 2, bulb.y + bulb.dy * 0.6 - height / 2];
  return { x, y, right: x + width, bottom: y + height };
}

/**
 * What the cut leaves open as far as `kept` from the middle: bulbs, those that
 * swing around where they are `still`, and the cord in short pieces.
 */
export function lightRects(
  string: LightString,
  left: number,
  top: number,
  { still = string, kept = string.half } = {},
): HitRect[] {
  const rects: HitRect[] = [];
  string.bulbs.forEach((bulb, i) => {
    if (bulb.scale < 0.35 || Math.abs(bulb.along) > kept) return;
    const own = bulbBox(bulb);
    const room = string === still ? own : bulbBox(still.bulbs[i]!, ROOM);
    const [x, y] = [Math.min(own.x, room.x), Math.min(own.y, room.y)];
    const [width, height] = [Math.max(own.right, room.right) - x, Math.max(own.bottom, room.bottom) - y];
    const radius = Math.min(width, height) / 2;
    rects.push({ x: left + x, y: top + y, width, height, topRadius: radius, bottomRadius: radius });
  });
  const step = (2 * string.half) / (string.cord.length - 1);
  for (let i = 0; i + 2 < string.cord.length; i += 2) {
    if (Math.abs((i + 1) * step - string.half) > kept) continue;
    const [a, b] = [string.cord[i]!, string.cord[i + 2]!];
    rects.push({
      x: left + Math.min(a.x, b.x) - 0.5,
      y: top + Math.min(a.y, b.y) - 0.5,
      width: Math.abs(a.x - b.x) + 1,
      height: Math.abs(a.y - b.y) + 1,
      topRadius: 0,
      bottomRadius: 0,
    });
  }
  return rects;
}

/** An island's free side: its middle along the edge, its distance from it and half the string's length. */
interface Side {
  middle: number;
  free: number;
  half: number;
}

const apart = (a: Side, b: Side) => Math.max(Math.abs(a.middle - b.middle), Math.abs(a.free - b.free));

/** Follows the string and says, moment by moment, what the cut leaves open for it and how far it is lit. */
export class Hanging {
  /** How far from its middle it is lit, and was before it got longer. */
  reach = 0;
  kept = 0;
  private rest: Side & { since: number } = { middle: Number.NaN, free: Number.NaN, half: 0, since: 0 };
  /** The string that hung last, where, and how far from its middle it still does. */
  private hung: (Side & { string: LightString; x: number; y: number; kept: number }) | null = null;
  private cut: { string: LightString; x: number; y: number; rects: HitRect[] } | null = null;

  /** More of the string is about to hang or to come on. */
  busy = true;

  /** The cut around `string`, drawn from `x`, `y`, `passed` seconds after the last one. `still` has no bulb swinging. */
  step(string: LightString, still: LightString, x: number, y: number, edge: Edge, time: number, passed: number) {
    const [from, to] = string.ends;
    const upright = edge === "left" || edge === "right";
    const here: Side = upright
      ? { middle: y + (from.y + to.y) / 2, free: x + from.x, half: string.half }
      : { middle: x + (from.x + to.x) / 2, free: y + from.y, half: string.half };
    const stands = apart(here, this.rest) <= 0.5 && Math.abs(here.half - this.rest.half) <= 0.5;
    if (!stands) this.rest = { ...here, since: time };

    if (time - this.rest.since >= HANGS_AFTER) {
      this.hung = { ...here, string: still, x, y, kept: string.half };
      this.reach = Math.min(string.half + FRONT, Math.max(this.reach, this.kept) + passed * LIGHTS_UP);
      this.busy = this.reach < string.half + FRONT;
      const { cut } = this;
      if (cut?.string === string && cut.x === x && cut.y === y) return cut.rects;
      this.cut = { string, x, y, rects: lightRects(string, x, y, { still }) };
      return this.cut.rects;
    }
    this.cut = null;
    this.busy = true;
    // An island that opens or moves away drops its lights.
    if (this.hung && apart(here, this.hung) > SWELLS) this.hung = null;
    const { hung } = this;
    if (hung && here.half < hung.half - SWELLS) hung.kept = Math.min(hung.kept, Math.max(0, string.flat - CLEAR));
    // Bulbs on its old corners are out of place on a longer one: they come on again with the rest.
    const lit = hung && here.half > hung.half + SWELLS ? Math.min(hung.kept, hung.string.flat) : (hung?.kept ?? 0);
    this.kept = Math.min(lit, Math.max(this.kept, this.reach - FRONT));
    this.reach = this.kept;
    if (!hung?.kept) return [];
    const [along, away] = [here.middle - hung.middle, here.free - hung.free];
    const [dx, dy] = upright ? [away, along] : [along, away];
    return lightRects(hung.string, hung.x + dx, hung.y + dy, { kept: hung.kept });
  }
}
