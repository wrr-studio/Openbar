// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Icons on whole device pixels. At 125% (and under the island's fit zoom) a
// tile's icon usually starts a fraction of a pixel in, and every straight
// stroke is then drawn as two half-lit pixel rows: the icon reads as blurred.
// Nudging each icon by less than a device pixel puts its box back on the grid.

import { type DependencyList, type RefObject, useLayoutEffect } from "react";
import { cornerOnScreen, zoomOf } from "../../shared/cssZoom";

/** Moves every `selector` element under `root` onto whole device pixels. */
export function snapToDevicePixels(root: HTMLElement, selector: string) {
  const ratio = window.devicePixelRatio || 1;
  const items = [...root.querySelectorAll<SVGElement | HTMLElement>(selector)];
  if (!items.length) return;
  // The icons share the root's zoom: a translate of one CSS pixel moves them
  // that many pixels on screen.
  const zoom = zoomOf(root);
  for (const item of items) item.style.translate = "";
  const nudges = items.map((item) => {
    const { left, top } = cornerOnScreen(item, zoom);
    return {
      x: Math.round(left * ratio) / ratio - left,
      y: Math.round(top * ratio) / ratio - top,
      left,
      top,
    };
  });
  items.forEach((item, i) => {
    const { x, y } = nudges[i];
    if (Math.abs(x) > 0.005 || Math.abs(y) > 0.005) item.style.translate = `${x / zoom}px ${y / zoom}px`;
  });
  // A scale above (the island still growing open) stretches the nudge too:
  // measure how far it went and scale it to land.
  items.forEach((item, i) => {
    const nudge = nudges[i];
    if (!item.style.translate) return;
    const { left, top } = cornerOnScreen(item, zoom);
    const kx = nudge.x ? (left - nudge.left) / nudge.x : 1;
    const ky = nudge.y ? (top - nudge.top) / nudge.y : 1;
    if (kx > 0 && ky > 0 && (Math.abs(kx - 1) > 0.01 || Math.abs(ky - 1) > 0.01)) {
      item.style.translate = `${nudge.x / zoom / kx}px ${nudge.y / zoom / ky}px`;
    }
  });
}

/**
 * Keeps `selector` elements under `ref` on whole device pixels: after each
 * render with new `deps`, when the root resizes, when the display's scale
 * changes, and when a transition or animation around it settles (the island
 * opening, a page of rows sliding in).
 */
export function usePixelSnap(ref: RefObject<HTMLElement | null>, selector: string, deps: DependencyList) {
  useLayoutEffect(() => {
    const root = ref.current;
    if (!root) return;
    let frame = 0;
    const schedule = () => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(() => snapToDevicePixels(root, selector));
    };
    snapToDevicePixels(root, selector);
    const resize = new ResizeObserver(schedule);
    resize.observe(root);
    window.addEventListener("resize", schedule);
    // Settling motion anywhere above the root moves it; ignore the tiles' own fades.
    const settled = (e: Event) => {
      const target = e.target as Node | null;
      if (target && root.contains(target) && target !== root) return;
      schedule();
    };
    document.addEventListener("transitionend", settled, true);
    document.addEventListener("animationend", settled, true);
    // Script-driven motion (the island growing open) ends without an event.
    const late = [150, 450, 900].map((ms) => window.setTimeout(schedule, ms));
    return () => {
      cancelAnimationFrame(frame);
      resize.disconnect();
      window.removeEventListener("resize", schedule);
      document.removeEventListener("transitionend", settled, true);
      document.removeEventListener("animationend", settled, true);
      late.forEach((id) => window.clearTimeout(id));
    };
  }, deps);
}
