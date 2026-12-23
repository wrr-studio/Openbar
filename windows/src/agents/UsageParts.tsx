// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// A usage card's pieces (NotchAgentUsageParts.swift): the ring with a slowly
// turning sphere of dots inside and the share under it, the window rows with
// their renewal time and bar, and the motion that brings them in.

import { type RefObject, useEffect, useLayoutEffect, useRef, useState } from "react";

import { percent } from "./format";

const REDUCED_MOTION = "(prefers-reduced-motion: reduce)";

export function prefersReducedMotion(): boolean {
  return typeof matchMedia === "function" && matchMedia(REDUCED_MOTION).matches;
}

/** False on the first frame, true after it: lets a ring or bar fill from empty when it appears. */
export function useEntered(): boolean {
  const [entered, setEntered] = useState(prefersReducedMotion);
  useEffect(() => {
    if (entered) return;
    // Two frames, so the empty state is painted before the fill transitions from it.
    let second = 0;
    const first = requestAnimationFrame(() => {
      second = requestAnimationFrame(() => setEntered(true));
    });
    return () => {
      cancelAnimationFrame(first);
      cancelAnimationFrame(second);
    };
  }, [entered]);
  return entered;
}

const easeOut = (t: number) => 1 - Math.pow(1 - t, 3);

/** A number that counts toward its target instead of jumping; at once under reduced motion. */
export function useAnimatedNumber(target: number, duration = 900): number {
  const [value, setValue] = useState(() => (prefersReducedMotion() ? target : 0));
  const current = useRef(value);
  useEffect(() => {
    const from = current.current;
    if (prefersReducedMotion() || from === target || !Number.isFinite(target)) {
      current.current = target;
      setValue(target);
      return;
    }
    const start = performance.now();
    let frame = requestAnimationFrame(function step(now) {
      // A frame can carry a time from before the change, which would count backwards at first.
      const t = Math.min(1, Math.max(0, (now - start) / duration));
      current.current = from + (target - from) * easeOut(t);
      setValue(current.current);
      if (t < 1) frame = requestAnimationFrame(step);
    });
    return () => cancelAnimationFrame(frame);
  }, [target, duration]);
  return value;
}

/** How much of the renewal time a row shows: all of it, no clock, no weekday, and only then a name cut short. */
export const NAME_FITS = ["clock", "weekday", "time", "cut"] as const;
/** A card's title: "Claude Usage", or the agent's or account's name alone, cut only when even that is too long. */
export const TITLE_FITS = ["title", "name", "cut"] as const;

/**
 * Marks a line with the first of `steps` at which all of it fits, as the
 * Mac's ViewThatFits does (#619). A limit's name says what the number in the
 * ring is for, so it stays whole and the time it renews gives way: the
 * tooltip keeps the date. `content` is whatever changes the line's width.
 */
export function useLineFit(steps: readonly string[], content: string): RefObject<HTMLDivElement | null> {
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const line = ref.current;
    if (!line) return;
    const fit = () => {
      for (const step of steps) {
        line.dataset.fit = step;
        // Until the last step nothing shrinks, so what doesn't fit reaches past the line.
        const last = line.lastElementChild?.getBoundingClientRect().right ?? 0;
        if (last <= line.getBoundingClientRect().right + 0.1) break;
      }
    };
    fit();
    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(fit);
    observer.observe(line);
    // What stands beside the text can come later, as an account's plan does.
    if (line.lastElementChild) observer.observe(line.lastElementChild);
    return () => observer.disconnect();
  }, [steps, content]);
  return ref;
}

// MARK: Sphere

interface Dot {
  x: number;
  y: number;
  z: number;
}

/** Points spread evenly over a unit sphere (a Fibonacci lattice). */
export function sphereDots(count: number): Dot[] {
  const dots: Dot[] = [];
  const golden = Math.PI * (3 - Math.sqrt(5));
  for (let i = 0; i < count; i++) {
    const y = 1 - (2 * (i + 0.5)) / count;
    const radius = Math.sqrt(1 - y * y);
    const angle = golden * i;
    dots.push({ x: Math.cos(angle) * radius, y, z: Math.sin(angle) * radius });
  }
  return dots;
}

const DOTS = sphereDots(210);
const TILT = 0.38;

/** A sphere of dots turning slowly, faster while the agent works; one still frame under reduced motion. */
export function ParticleSphere(props: { size: number; color: string; working: boolean }) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const speed = useRef(props.working ? 0.9 : 0.35);
  speed.current = props.working ? 0.9 : 0.35;

  useEffect(() => {
    const element = canvas.current;
    const context = element?.getContext("2d");
    if (!element || !context) return;
    const scale = Math.max(1, Math.min(3, window.devicePixelRatio || 1));
    const size = props.size;
    element.width = Math.round(size * scale);
    element.height = Math.round(size * scale);
    context.setTransform(scale, 0, 0, scale, 0, 0);

    const half = size / 2;
    const radius = half - 1.8;
    const cosTilt = Math.cos(TILT);
    const sinTilt = Math.sin(TILT);
    const draw = (angle: number) => {
      context.clearRect(0, 0, size, size);
      context.fillStyle = props.color;
      const cos = Math.cos(angle);
      const sin = Math.sin(angle);
      for (const dot of DOTS) {
        // Turn about the vertical axis, then lean toward the viewer.
        const x = dot.x * cos + dot.z * sin;
        const z0 = -dot.x * sin + dot.z * cos;
        const y = dot.y * cosTilt - z0 * sinTilt;
        const z = dot.y * sinTilt + z0 * cosTilt;
        const depth = (z + 1) / 2;
        context.globalAlpha = 0.16 + 0.84 * depth * depth;
        const r = 0.4 + 0.62 * depth;
        context.beginPath();
        context.arc(half + x * radius, half + y * radius, r, 0, Math.PI * 2);
        context.fill();
      }
      context.globalAlpha = 1;
    };

    if (prefersReducedMotion()) {
      draw(0.6);
      return;
    }
    // About 30 frames a second is smooth at this size and half the work of 60.
    let angle = 0.6;
    let last = performance.now();
    let drawn = 0;
    let frame = requestAnimationFrame(function step(now) {
      const elapsed = Math.min(0.1, (now - last) / 1000);
      last = now;
      angle += elapsed * speed.current;
      if (now - drawn >= 32 && document.visibilityState === "visible") {
        drawn = now;
        draw(angle);
      }
      frame = requestAnimationFrame(step);
    });
    draw(angle);
    return () => cancelAnimationFrame(frame);
  }, [props.size, props.color]);

  return <canvas ref={canvas} className="ag-u-sphere" style={{ width: props.size, height: props.size }} aria-hidden />;
}

// MARK: Ring

export const RING_SIZE = 60;
const RING_LINE = 5;

/** The ring filled by one limit's share, the sphere inside, and the share in large type under it. */
export function UsageRing(props: {
  /** 0…1, or null without a reading: an empty track and a dash. */
  value: number | null;
  /** The limit and its share in words, for a screen reader. */
  label?: string;
  tint: string;
  dots: string;
  working: boolean;
  dimmed?: boolean;
}) {
  const entered = useEntered();
  const value = props.value === null ? 0 : Math.min(1, Math.max(0, props.value));
  const counted = useAnimatedNumber(props.value === null ? 0 : value);
  const radius = (RING_SIZE - RING_LINE) / 2;
  const circumference = 2 * Math.PI * radius;
  const shown = entered ? value : 0;
  return (
    <div
      className="ag-u-gauge"
      style={{ opacity: props.dimmed ? 0.6 : 1 }}
      role={props.label ? "img" : undefined}
      aria-label={props.label}
    >
      <div className="ag-u-ring" style={{ width: RING_SIZE, height: RING_SIZE }}>
        <svg width={RING_SIZE} height={RING_SIZE} viewBox={`0 0 ${RING_SIZE} ${RING_SIZE}`} aria-hidden>
          <circle
            cx={RING_SIZE / 2}
            cy={RING_SIZE / 2}
            r={radius}
            fill="none"
            stroke="rgba(255,255,255,0.13)"
            strokeWidth={RING_LINE}
          />
          {props.value !== null ? (
            <circle
              className={`ag-u-arc${shown > 0 ? "" : " is-empty"}`}
              cx={RING_SIZE / 2}
              cy={RING_SIZE / 2}
              r={radius}
              fill="none"
              stroke={props.tint}
              strokeWidth={RING_LINE}
              strokeLinecap="round"
              strokeDasharray={circumference}
              // A sliver stays visible at 0 % only while the arc grows in.
              strokeDashoffset={circumference * (1 - shown)}
              opacity={shown > 0 ? 1 : 0}
              transform={`rotate(-90 ${RING_SIZE / 2} ${RING_SIZE / 2})`}
            />
          ) : null}
        </svg>
        <ParticleSphere size={RING_SIZE - RING_LINE * 2 - 6} color={props.dots} working={props.working} />
      </div>
      <span className="ag-u-share">{props.value === null ? "—" : percent(counted)}</span>
    </div>
  );
}

// MARK: Bar

/** A thicker capsule than the other cards' meters, filling from empty when it appears, with the pace tick. */
export function UsageBar(props: { value: number; pace?: number | null; tint: string; dimmed?: boolean }) {
  const entered = useEntered();
  const fraction = Number.isFinite(props.value) ? Math.min(1, Math.max(0, props.value)) : 0;
  const shown = entered ? fraction : 0;
  const pace = props.pace;
  return (
    <span className="ag-u-bar" aria-hidden>
      <span
        className="ag-u-bar-fill"
        style={{
          width: shown > 0 ? `max(5px, ${shown * 100}%)` : 0,
          background: props.tint,
          opacity: props.dimmed ? 0.45 : 1,
        }}
      />
      {pace != null && Number.isFinite(pace) && pace > 0.02 && pace < 0.98 ? (
        <span className="ag-u-bar-pace" style={{ left: `calc(${pace * 100}% - 0.75px)` }} />
      ) : null}
    </span>
  );
}
