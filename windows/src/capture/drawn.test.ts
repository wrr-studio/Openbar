// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { whenDrawn } from "./drawn";

let frames: Map<number, () => void>;
const page = (hidden: boolean) => vi.stubGlobal("document", { hidden });
const drawFrame = () => {
  const due = [...frames.values()];
  frames.clear();
  for (const frame of due) frame();
};

beforeEach(() => {
  vi.useFakeTimers();
  frames = new Map();
  let next = 0;
  vi.stubGlobal("requestAnimationFrame", (frame: () => void) => (frames.set(++next, frame), next));
  vi.stubGlobal("cancelAnimationFrame", (id: number) => frames.delete(id));
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

// WebKitGTK draws nothing in a window that isn't shown, and the selection's shows once it is drawn.
it("a hidden page that gets no frames is still said to be drawn, once", () => {
  page(true);
  const drawn = vi.fn();
  whenDrawn(drawn);
  expect(drawn).not.toHaveBeenCalled();
  vi.advanceTimersByTime(1000);
  drawFrame();
  expect(drawn).toHaveBeenCalledTimes(1);
});

it("a page that gets its frame goes by that alone", () => {
  for (const hidden of [false, true]) {
    page(hidden);
    const drawn = vi.fn();
    whenDrawn(drawn);
    drawFrame();
    vi.advanceTimersByTime(1000);
    expect(drawn).toHaveBeenCalledTimes(1);
  }
  page(false);
  const waiting = vi.fn();
  whenDrawn(waiting);
  vi.advanceTimersByTime(1000);
  expect(waiting, "a shown page waits for its frame").not.toHaveBeenCalled();
});

it("a selection that is gone says nothing", () => {
  page(true);
  const drawn = vi.fn();
  whenDrawn(drawn)();
  vi.advanceTimersByTime(1000);
  drawFrame();
  expect(drawn).not.toHaveBeenCalled();
});
