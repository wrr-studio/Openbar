// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The closed island's snowfall. It snows while agents work, in a short gust
// every minute or so otherwise, and a few flakes shake loose when the pointer
// comes, a session finishes or the island closes. Nothing runs in between, in
// Battery Saver or with reduced motion.

import { useEffect, useLayoutEffect, useRef } from "react";
import type { Edge, Geometry } from "../island/geometry";
import type { Size } from "../island/motion";
import { windowIsCut } from "../island/surface/hits";
import { mascotLowPower as saverOn, onMascotLowPower as onSaver } from "../mascot/power";
import { untilBeat } from "./beat";
import { useMood } from "./FairyLights";
import { Flurry, FLURRY_RATE, flakeLook, flurryRate, type FlurrySky, flurrySky, REACH } from "./flurry";
import { BULB_COLORS } from "./lights";
import { SNOW } from "./snowPainter";
import { useFestive } from "./store";
import "./festive.css";

const now = () => performance.now() / 1000;
const reducedMotion = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;

/** A gust's length and the quiet after it, in seconds. */
const GUST = 6;
const QUIET = [40, 70] as const;
/** The pointer shakes snow loose at most this often. */
const SHAKES_AGAIN = 4;
/** Room around the canvas for flakes that drift aside. */
const ASIDE = 12;
/**
 * A window that is cut to the island keeps its snow inside. Cutting it to each
 * flake as well leaves black specks around them: a window manager's frame
 * follows every new cut a few frames late (Openbox).
 */
const OUTSIDE = windowIsCut ? 0 : REACH;

interface FlurryProps {
  geometry: Geometry;
  size: Size;
  offset: { x: number; y: number };
  edge: Edge;
  /** The island is open: its page has snow of its own. */
  away: boolean;
}

export class FlurryEngine {
  readonly flurry = new Flurry();
  private canvas: HTMLCanvasElement | null = null;
  private frame: (() => FlurryProps) | null = null;
  private timer: ReturnType<typeof setTimeout> | undefined;
  private last = 0;
  private gustUntil = 0;
  private gustDue = now() + 3;
  private shaken = -Infinity;
  /** It snows all the time while agents work. */
  steady = false;
  party = false;

  attach(canvas: HTMLCanvasElement, frame: () => FlurryProps) {
    this.canvas = canvas;
    this.frame = frame;
    document.addEventListener("visibilitychange", this.wake);
    const off = onSaver(this.wake);
    this.wake();
    return () => {
      document.removeEventListener("visibilitychange", this.wake);
      off();
      clearTimeout(this.timer);
      this.canvas = null;
    };
  }

  private resting() {
    return saverOn() || reducedMotion() || document.visibilityState === "hidden" || this.frame?.().away !== false;
  }

  readonly wake = () => {
    clearTimeout(this.timer);
    if (!this.canvas) return;
    if (this.resting()) {
      this.flurry.flakes = [];
      this.draw();
      return;
    }
    this.last = now();
    this.beat();
  };

  /** A few flakes at once; the pointer's are held back a while. */
  shake(count: number, often = true) {
    const time = now();
    if (this.resting() || (!often && time - this.shaken < SHAKES_AGAIN)) return;
    this.shaken = time;
    this.flurry.shake(count, this.sky());
    this.wake();
  }

  private sky(): FlurrySky {
    const { geometry, size, edge } = this.frame!();
    return flurrySky(geometry, size, edge, OUTSIDE);
  }

  private readonly beat = () => {
    if (!this.canvas || this.resting()) return;
    const time = now();
    const sky = this.sky();
    if (!this.steady && !this.party && time >= this.gustDue) {
      this.gustUntil = time + GUST;
      this.gustDue = time + GUST + QUIET[0] + Math.random() * (QUIET[1] - QUIET[0]);
    }
    const snowing = this.steady || this.party || time < this.gustUntil;
    this.flurry.confetti = this.party;
    this.flurry.step(Math.min(0.25, time - this.last), sky, snowing ? flurryRate(sky) * (this.party ? 3 : 1) : 0);
    this.last = time;
    this.draw(sky);
    const moving = snowing || this.flurry.falling;
    this.timer = setTimeout(
      this.wakeBeat,
      moving ? untilBeat(FLURRY_RATE) : Math.max(100, (this.gustDue - time) * 1000),
    );
  };

  private readonly wakeBeat = () => {
    // After a quiet spell the clock starts over.
    if (now() - this.last > 0.5) this.last = now();
    this.beat();
  };

  /** Lays the canvas over the sky and draws the flakes. */
  draw(sky: FlurrySky | null = null) {
    const canvas = this.canvas;
    const frame = this.frame?.();
    if (!canvas || !frame) return;
    const context = canvas.getContext("2d");
    if (!context) return;
    const { flakes } = this.flurry;
    if (flakes.length === 0) {
      if (canvas.width > 1) canvas.width = canvas.height = 1;
      return;
    }
    const at = sky ?? this.sky();
    // The canvas lies on whole points of the window, so its pixels stay square.
    const box = canvas.parentElement!.getBoundingClientRect();
    const x = box.left + frame.offset.x + at.origin.x;
    const y = box.top + frame.offset.y + at.origin.y;
    const [left, top] = [Math.floor(x + at.left) - ASIDE, Math.floor(y + at.top)];
    const width = Math.ceil(at.right - at.left) + 2 * ASIDE;
    const height = Math.ceil(at.bottom - at.top);
    if (canvas.width !== width) canvas.width = width;
    if (canvas.height !== height) canvas.height = height;
    canvas.style.width = `${width}px`;
    canvas.style.height = `${height}px`;
    canvas.style.left = `${left - box.left}px`;
    canvas.style.top = `${top - box.top}px`;
    context.clearRect(0, 0, width, height);
    for (const flake of flakes) {
      const { alpha, cell } = flakeLook(at, flake);
      if (alpha <= 0) continue;
      const [red, green, blue] = flake.tint === null ? SNOW : BULB_COLORS[flake.tint]!;
      context.fillStyle = `rgb(${red} ${green} ${blue} / ${alpha.toFixed(3)})`;
      context.fillRect(Math.round(x + flake.x) - left, Math.round(y + flake.y) - top, cell, cell);
    }
  }
}

function FlurryCanvas(props: FlurryProps) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const engine = useRef<FlurryEngine | null>(null);
  engine.current ??= new FlurryEngine();
  const latest = useRef(props);
  latest.current = props;
  const mood = useMood();
  const sweep = useFestive((s) => s.sweep);
  const { away } = props;

  useEffect(() => engine.current!.attach(canvas.current!, () => latest.current), []);

  // Its flakes keep their places while the outline moves around them.
  useLayoutEffect(() => {
    engine.current!.draw();
  }, [props.geometry, props.size.width, props.size.height, props.offset.x, props.offset.y, props.edge]);

  useEffect(() => {
    engine.current!.steady = mood === "work" || mood === "wait";
    engine.current!.party = mood === "party";
    engine.current!.wake();
  }, [mood]);

  const wasAway = useRef(away);
  useEffect(() => {
    engine.current!.wake();
    if (wasAway.current && !away) engine.current!.shake(9);
    wasAway.current = away;
  }, [away]);

  useEffect(() => {
    if (sweep !== null && now() - sweep < 1) engine.current!.shake(14);
  }, [sweep]);

  useEffect(() => {
    const frame = canvas.current?.parentElement;
    const enter = () => engine.current!.shake(7, false);
    frame?.addEventListener("pointerenter", enter);
    return () => frame?.removeEventListener("pointerenter", enter);
  }, []);

  return <canvas ref={canvas} className="fx-flurry" width={1} height={1} aria-hidden />;
}

/** The closed island's snowfall, when snow is on: a child of its frame, behind its content. */
export function IslandFlurry(props: FlurryProps) {
  return useFestive((s) => s.snow) ? <FlurryCanvas {...props} /> : null;
}
