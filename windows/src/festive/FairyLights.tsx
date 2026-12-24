// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The string of lights hanging from the island. It follows the outline frame
// by frame, tells what the agents are doing (a slow wave at work, amber while
// one waits, a green sweep when one finishes) and answers the pointer. At
// rest a bulb blinks every few seconds and nothing runs in between; Battery
// Saver and reduced motion keep it steady.

import { useEffect, useLayoutEffect, useRef } from "react";
import type { Edge, Geometry } from "../island/geometry";
import type { Size } from "../island/motion";
import { modulesOf, useIsland } from "../island/store";
import { setDecor, SWELL, windowIsCut } from "../island/surface/hits";
import { onMascotLowPower as onSaver, mascotLowPower as saverOn } from "../mascot/power";
import { presentedSnapshot } from "../sessions/presentation";
import { useSessions } from "../sessions/store";
import type { HitRect } from "../shared/bridge";
import { LIVELY, SLOW, untilBeat } from "./beat";
import {
  BLINK,
  BULB,
  type Bulb,
  DEPTH,
  FRONT,
  GLOW,
  type LightString,
  lightsRate,
  lightString,
  type LightsMood,
  SWEEP,
  Swing,
} from "./lights";
import { paintLights } from "./lightsPainter";
import { useFestive } from "./store";
import "./festive.css";

const now = () => performance.now() / 1000;
const reducedMotion = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;

/** How far from the pointer a bulb brightens. */
const NEAR = 42;
const MARGIN = Math.ceil(DEPTH + GLOW);
/**
 * Where the window is cut to the string (X11), it hangs once the island has been as deep as it gets
 * for this long, all of it and dark: what a cut newly opens is black for a frame. Then it lights up
 * from its middle by this many points a second.
 */
const HANGS_AFTER = 0.1;
const LIGHTS_UP = 1000;
/** At rest one bulb blinks after this long, in milliseconds. */
const BLINKS_AFTER = [2600, 6400] as const;

/** What the string shows: New Year first, then what the agents are doing. */
export function useMood(): LightsMood {
  const shown = useIsland((s) => modulesOf(s).includes("sessions"));
  const party = useFestive((s) => s.party);
  return useSessions((s) => {
    if (party) return "party";
    if (!shown) return "rest";
    const { waiting, working } = presentedSnapshot(s).counts;
    return waiting > 0 ? "wait" : working > 0 ? "work" : "rest";
  });
}

/** A swinging bulb keeps this much room to each side, so the cut seldom has to follow it. */
const ROOM = 1.2;

function bulbBox(bulb: Bulb, room = 0) {
  const upright = Math.abs(bulb.dy) >= Math.abs(bulb.dx);
  const [across, along] = [BULB.width + 0.6 + 2 * room, BULB.length + 1.4 + room];
  const [width, height] = upright ? [across, along] : [along, across];
  const [x, y] = [bulb.x + bulb.dx * 0.6 - width / 2, bulb.y + bulb.dy * 0.6 - height / 2];
  return { x, y, right: x + width, bottom: y + height };
}

/** What a window cut to the drawing (X11) must leave open: bulbs, those that swing around where they are `still`, and the cord in short pieces. */
export function lightRects(string: LightString, left: number, top: number, still = string): HitRect[] {
  const rects: HitRect[] = [];
  string.bulbs.forEach((bulb, i) => {
    if (bulb.scale < 0.35) return;
    const own = bulbBox(bulb);
    const kept = string === still ? own : bulbBox(still.bulbs[i]!, ROOM);
    const [x, y] = [Math.min(own.x, kept.x), Math.min(own.y, kept.y)];
    const [width, height] = [Math.max(own.right, kept.right) - x, Math.max(own.bottom, kept.bottom) - y];
    const radius = Math.min(width, height) / 2;
    rects.push({ x: left + x, y: top + y, width, height, topRadius: radius, bottomRadius: radius });
  });
  for (let i = 0; i + 2 < string.cord.length; i += 2) {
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

class LightsEngine {
  private canvas: HTMLCanvasElement | null = null;
  private frame: (() => { geometry: Geometry; size: Size; offset: { x: number; y: number }; edge: Edge }) | null = null;
  private swing = new Swing();
  private blinks = new Map<number, number>();
  private timer: ReturnType<typeof setTimeout> | undefined;
  private raf = 0;
  private last = now();
  private pointer: { x: number; y: number; strength: number; inside: boolean } = {
    x: 0,
    y: 0,
    strength: 0,
    inside: false,
  };
  private width = 0;
  private string: LightString | null = null;
  /** The string while no bulb swings, and the outline it hangs from. */
  private still: LightString | null = null;
  private hungFor: { geometry: Geometry; edge: Edge; width: number; height: number } | null = null;
  /** Where the string was when the window was last cut, and whether it hung there. */
  private cutAt: { string: LightString; x: number; y: number; hangs: boolean } | null = null;
  /** How far from its middle it is lit there. */
  private reach = 0;
  private free = { at: Number.NaN, since: 0 };
  mood: LightsMood = "rest";
  sweep: number | null = null;
  /** The island's own window is cut to what is drawn, where windows are (X11). */
  cut = windowIsCut;

  attach(canvas: HTMLCanvasElement, frame: NonNullable<LightsEngine["frame"]>) {
    this.canvas = canvas;
    this.frame = frame;
    document.addEventListener("visibilitychange", this.wake);
    const off = onSaver(this.wake);
    return () => {
      document.removeEventListener("visibilitychange", this.wake);
      off();
      this.stop();
      this.canvas = null;
      this.cutAt = null;
      this.reach = 0;
      if (this.cut) setDecor([]);
    };
  }

  private stop() {
    clearTimeout(this.timer);
    cancelAnimationFrame(this.raf);
    this.timer = undefined;
    this.raf = 0;
  }

  readonly wake = () => {
    this.stop();
    this.draw();
  };

  private calm() {
    return saverOn() || reducedMotion();
  }

  /** The outline changed: bulbs lag behind a string that grows, and it is drawn at once. */
  follow() {
    const frame = this.frame?.();
    if (!frame) return;
    const along = frame.edge === "top" || frame.edge === "bottom" ? frame.size.width : frame.size.height;
    const grew = this.width ? along - this.width : 0;
    this.width = along;
    if (Math.abs(grew) > 0.4 && !this.calm()) {
      for (const bulb of this.string?.bulbs ?? []) {
        const share = Math.min(1, Math.abs(bulb.along) / 90) * Math.sign(bulb.along);
        this.swing.push(bulb.index, Math.min(0.5, Math.abs(grew) * 0.02) * Math.sign(grew) * share);
      }
    }
    this.draw();
  }

  point(x: number, y: number, dx: number) {
    this.pointer = { x, y, strength: this.pointer.strength, inside: true };
    if (this.calm()) return;
    for (const bulb of this.string?.bulbs ?? []) {
      const away = Math.hypot(bulb.x - x, bulb.y - y);
      if (away < NEAR * 0.7) this.swing.push(bulb.index, -Math.max(-14, Math.min(14, dx)) * 0.05 * (1 - away / NEAR));
    }
    this.queue();
  }

  leave() {
    this.pointer.inside = false;
    this.queue();
  }

  /** A frame soon, unless one is on its way. */
  private queue() {
    if (this.raf) return;
    clearTimeout(this.timer);
    this.timer = undefined;
    this.raf = requestAnimationFrame(() => {
      this.raf = 0;
      this.draw();
    });
  }

  private draw() {
    const canvas = this.canvas;
    const frame = this.frame?.();
    if (!canvas || !frame) return;
    const time = now();
    const passed = Math.min(0.1, time - this.last);
    this.last = time;
    const calm = this.calm();
    if (calm) this.swing.still();
    else this.swing.step(passed);
    const wanted = this.pointer.inside && !calm ? 1 : 0;
    this.pointer.strength += (wanted - this.pointer.strength) * Math.min(1, passed * 9);
    if (Math.abs(wanted - this.pointer.strength) < 0.02) this.pointer.strength = wanted;
    for (const [index, start] of this.blinks) if (time - start > BLINK) this.blinks.delete(index);
    if (this.sweep !== null && time - this.sweep > SWEEP) this.sweep = null;

    const { geometry, size, offset, edge } = frame;
    const string = this.hang(geometry, size, edge);
    const area = this.area(size, edge);
    const ratio = globalThis.devicePixelRatio || 1;
    const [w, h] = [Math.ceil(area.width * ratio), Math.ceil(area.height * ratio)];
    if (canvas.width !== w) canvas.width = w;
    if (canvas.height !== h) canvas.height = h;
    canvas.style.width = `${area.width}px`;
    canvas.style.height = `${area.height}px`;
    canvas.style.transform = `translate(${offset.x + area.left}px, ${offset.y + area.top}px)`;
    const context = canvas.getContext("2d");
    if (!context) return;
    const box = this.cut ? canvas.parentElement?.getBoundingClientRect() : undefined;
    if (box) this.cutOut(string, box.left + offset.x, box.top + offset.y, edge, time, calm ? 1 : passed);
    const { pointer } = this;
    paintLights(
      context,
      string,
      {
        mood: this.mood,
        // Steady moods stand at their brightest.
        time: calm ? (this.mood === "wait" ? 1.2 : 0) : time,
        blinks: this.blinks,
        sweep: calm ? null : this.sweep,
        near: (bulb: Bulb) =>
          pointer.strength * Math.max(0, 1 - Math.hypot(bulb.x - pointer.x, bulb.y - pointer.y) / NEAR),
        ...(box ? { reach: this.reach } : {}),
      },
      area,
      ratio,
    );
    this.plan(calm, time);
  }

  /** Cuts the window around the string at `x`, `y` once the island stands still, and lights it `passed` seconds further. */
  private cutOut(string: LightString, x: number, y: number, edge: Edge, time: number, passed: number) {
    const { cutAt } = this;
    const [from, to] = string.ends;
    const flat = edge === "top" || edge === "bottom";
    const free = flat ? y + from.y : x + from.x;
    // While lit it may swell a little; dark, it waits until the island stands still.
    const steady = Math.abs(free - this.free.at) <= (this.reach > 0 ? SWELL / 2 : 0.5);
    if (!steady) this.free = { at: free, since: time };
    const hangs = time - this.free.since >= HANGS_AFTER;
    if (cutAt?.string !== string || cutAt.x !== x || cutAt.y !== y || cutAt.hangs !== hangs) {
      const run = flat ? { from: x + from.x, to: x + to.x, free } : { from: y + from.y, to: y + to.y, free };
      setDecor(hangs ? lightRects(string, x, y, this.still ?? string) : [], { edge, ...run });
    }
    this.reach = hangs ? Math.min(string.half + FRONT, this.reach + passed * LIGHTS_UP) : 0;
    this.cutAt = { string, x, y, hangs };
  }

  /** The string of this outline as it hangs now. */
  private hang(geometry: Geometry, size: Size, edge: Edge): LightString {
    const { hungFor } = this;
    const { width, height } = size;
    const same = hungFor?.geometry === geometry && hungFor.edge === edge;
    if (!this.still || !same || hungFor.width !== width || hungFor.height !== height) {
      this.still = lightString(geometry, size, edge);
      this.hungFor = { geometry, edge, width, height };
    }
    return (this.string = this.swing.moving ? lightString(geometry, size, edge, this.swing.lean) : this.still);
  }

  /** The part of the island the lights reach: a band along its free side. */
  private area(size: Size, edge: Edge) {
    const band = 46 + 2 * MARGIN;
    const deep = Math.min(edge === "top" || edge === "bottom" ? size.height : size.width, 46) + MARGIN;
    if (edge === "top" || edge === "bottom") {
      const width = Math.ceil(size.width) + 2 * MARGIN;
      return { left: -MARGIN, top: edge === "top" ? size.height - deep : -MARGIN, width, height: band };
    }
    const height = Math.ceil(size.height) + 2 * MARGIN;
    return { left: edge === "left" ? size.width - deep : -MARGIN, top: -MARGIN, width: band, height };
  }

  /** When the next frame is worth drawing: at once while something moves, else at the next blink. */
  private plan(calm: boolean, time: number) {
    if (this.raf || this.timer !== undefined || document.visibilityState === "hidden") return;
    const lightsUp = this.cut && this.reach < (this.string?.half ?? 0) + FRONT;
    if (calm && !lightsUp) return;
    const settling = this.pointer.strength > 0 && this.pointer.strength < 1;
    if (this.swing.moving || settling || lightsUp) {
      this.raf = requestAnimationFrame(() => {
        this.raf = 0;
        this.draw();
      });
      return;
    }
    const rate = this.sweep !== null ? LIVELY : this.blinks.size > 0 ? SLOW : lightsRate(this.mood);
    const [least, most] = BLINKS_AFTER;
    const wait = rate > 0 ? untilBeat(rate) : least + Math.random() * (most - least);
    this.timer = setTimeout(() => {
      this.timer = undefined;
      if (rate === 0) {
        const bulbs = this.string?.bulbs ?? [];
        const bulb = bulbs[Math.floor(Math.random() * bulbs.length)];
        if (bulb) this.blinks.set(bulb.index, now());
      }
      this.last = Math.max(this.last, time);
      this.draw();
    }, wait);
  }
}

interface LightsProps {
  geometry: Geometry;
  size: Size;
  offset: { x: number; y: number };
  edge: Edge;
  /** A picture of the island in another window, which is never cut. */
  picture?: boolean;
}

export function FairyLights(props: LightsProps) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const engine = useRef<LightsEngine | null>(null);
  engine.current ??= new LightsEngine();
  if (props.picture) engine.current.cut = false;
  const latest = useRef(props);
  latest.current = props;
  const mood = useMood();
  const sweep = useFestive((s) => s.sweep);

  useEffect(() => engine.current!.attach(canvas.current!, () => latest.current), []);

  // Drawn with the outline, in the same frame.
  useLayoutEffect(() => {
    engine.current!.follow();
  }, [props.geometry, props.size.width, props.size.height, props.offset.x, props.offset.y, props.edge]);

  useEffect(() => {
    engine.current!.mood = mood;
    engine.current!.wake();
  }, [mood]);

  useEffect(() => {
    if (sweep === null || now() - sweep > 1) return;
    engine.current!.sweep = sweep;
    engine.current!.wake();
  }, [sweep]);

  // Moves reach the page only over the island itself, whose lower edge the bulbs hang from.
  useEffect(() => {
    const frame = canvas.current?.parentElement;
    if (!frame) return;
    const move = (event: PointerEvent) => {
      const box = frame.getBoundingClientRect();
      const { offset } = latest.current;
      engine.current!.point(event.clientX - box.left - offset.x, event.clientY - box.top - offset.y, event.movementX);
    };
    const leave = () => engine.current!.leave();
    frame.addEventListener("pointermove", move);
    frame.addEventListener("pointerleave", leave);
    return () => {
      frame.removeEventListener("pointermove", move);
      frame.removeEventListener("pointerleave", leave);
    };
  }, []);

  return <canvas ref={canvas} className="fx-lights" aria-hidden />;
}
