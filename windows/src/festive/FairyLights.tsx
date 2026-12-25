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
import { setDecor, windowIsCut, windowKeepsPixels } from "../island/surface/hits";
import { onMascotLowPower as onSaver, mascotLowPower as saverOn } from "../mascot/power";
import { presentedSnapshot } from "../sessions/presentation";
import { useSessions } from "../sessions/store";
import { bridge, type HitRect } from "../shared/bridge";
import { LIVELY, SLOW, untilBeat } from "./beat";
import { Hanging } from "./hanging";
import {
  BLINK,
  type Bulb,
  DEPTH,
  GLOW,
  type LightString,
  lightsRate,
  lightString,
  type LightsMood,
  SWEEP,
  Swing,
  within,
} from "./lights";
import { paintLights } from "./lightsPainter";
import { useFestive } from "./store";
import "./festive.css";

const now = () => performance.now() / 1000;
const reducedMotion = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;

/** How far from the pointer a bulb brightens. */
const NEAR = 42;
/** How hard each point the pointer moves pushes a bulb: at an easy pace it swings out by some 25 degrees. */
const PUSH = 0.22;
const MARGIN = Math.ceil(DEPTH + GLOW);
/** The canvas grows by this much at a time: WebKitGTK shows nothing on one that changes in every frame. */
const ROOMY = 640;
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
  /** What of it hangs in a window that is cut to it. */
  private hanging = new Hanging();
  mood: LightsMood = "rest";
  sweep: number | null = null;
  /** The island's own window is cut to what is drawn, where windows are (X11). */
  cut = windowIsCut;
  /** What was drawn once stays in it: the lights hang still, on black. */
  keeps = windowKeepsPixels;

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
      this.hanging = new Hanging();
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
    if (Math.abs(grew) > 0.4 && !this.calm() && !this.keeps) {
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
    for (const bulb of this.keeps ? [] : (this.string?.bulbs ?? [])) {
      const away = Math.hypot(bulb.x - x, bulb.y - y);
      if (away < NEAR * 0.7) this.swing.push(bulb.index, -Math.max(-14, Math.min(14, dx)) * PUSH * (1 - away / NEAR));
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
    const area = this.area(size, offset, edge);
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
    const { pointer, hanging } = this;
    let behind: HitRect[] = [];
    if (box) {
      const still = this.still ?? string;
      const [x, y] = [box.left + offset.x, box.top + offset.y];
      const rects = hanging.step(string, still, x, y, edge, time, calm ? 1 : passed);
      setDecor(rects);
      if (this.keeps) behind = rects.map((rect) => ({ ...rect, x: rect.x - x, y: rect.y - y }));
    }
    paintLights(
      context,
      box ? within(string, hanging.hangs) : string,
      {
        mood: this.mood,
        // Steady moods stand at their brightest.
        time: calm ? (this.mood === "wait" ? 1.2 : 0) : time,
        blinks: this.blinks,
        sweep: calm ? null : this.sweep,
        near: (bulb: Bulb) =>
          pointer.strength * Math.max(0, 1 - Math.hypot(bulb.x - pointer.x, bulb.y - pointer.y) / NEAR),
        ...(box ? { reach: hanging.reach, kept: hanging.kept } : {}),
      },
      area,
      ratio,
      behind,
    );
    this.plan(calm, time);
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

  /** The band along the island's free side that the lights reach, around the string's middle and on whole points. */
  private area(size: Size, offset: { x: number; y: number }, edge: Edge) {
    const band = 46 + 2 * MARGIN;
    const upright = edge === "left" || edge === "right";
    const [length, depth] = upright ? [size.height, size.width] : [size.width, size.height];
    const long = Math.ceil((length + 2 * MARGIN) / ROOMY) * ROOMY;
    const along = (length - long) / 2;
    const away = edge === "top" || edge === "left" ? depth - Math.min(depth, 46) - MARGIN : -MARGIN;
    const whole = (at: number, from: number) => Math.round(from + at) - from;
    return upright
      ? { left: away, top: whole(along, offset.y), width: band, height: long }
      : { left: whole(along, offset.x), top: away, width: long, height: band };
  }

  /** When the next frame is worth drawing: at once while something moves, else at the next blink. */
  private plan(calm: boolean, time: number) {
    if (this.raf || document.visibilityState === "hidden") return;
    const hangs = this.cut && this.hanging.busy;
    if (calm && !hangs) return;
    const settling = this.pointer.strength > 0 && this.pointer.strength < 1;
    if (this.swing.moving || settling || hangs) return this.queue();
    if (this.timer !== undefined) return;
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

/** Hears a pointer that passes close by the island, until the returned function is called. */
export function brushes(point: (x: number, y: number, dx: number) => void, leave: () => void) {
  let from: number | null = null;
  void bridge.setBrushed(true);
  const heard = bridge.onBrushed((at) => {
    if (at) point(at[0], at[1], from === null ? 0 : at[0] - from);
    else leave();
    from = at && at[0];
  });
  return () => {
    void bridge.setBrushed(false);
    void heard.then((off) => off());
  };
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
  if (props.picture) engine.current.cut = engine.current.keeps = false;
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

  // Moves reach the page only over the island itself: the watcher tells of a pointer that brushes the bulbs below it.
  useEffect(() => {
    const frame = canvas.current?.parentElement;
    if (!frame) return;
    const point = (x: number, y: number, dx: number) => {
      const box = frame.getBoundingClientRect();
      const { offset } = latest.current;
      engine.current!.point(x - box.left - offset.x, y - box.top - offset.y, dx);
    };
    const move = (event: PointerEvent) => point(event.clientX, event.clientY, event.movementX);
    const leave = () => engine.current!.leave();
    frame.addEventListener("pointermove", move);
    frame.addEventListener("pointerleave", leave);
    const quiet = latest.current.picture ? null : brushes(point, leave);
    return () => {
      frame.removeEventListener("pointermove", move);
      frame.removeEventListener("pointerleave", leave);
      quiet?.();
    };
  }, []);

  return <canvas ref={canvas} className="fx-lights" aria-hidden />;
}
