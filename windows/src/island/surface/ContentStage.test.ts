// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { afterEach, expect, it, vi } from "vitest";
import type { ContentTransition } from "../store";
import { animateIn } from "./ContentStage";

const LINUX = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/605.1.15 (KHTML, like Gecko)";
const WINDOWS =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36 Edg/140.0.0.0";

afterEach(() => vi.unstubAllGlobals());

function framesOf(kind: ContentTransition, agent: string, clear = 0) {
  vi.stubGlobal("navigator", { userAgent: agent });
  vi.stubGlobal("window", { matchMedia: () => ({ matches: false }) });
  const frames: Keyframe[][] = [];
  const el = { animate: (keyframes: Keyframe[]) => (frames.push(keyframes), {} as Animation) };
  animateIn(el, kind, false, clear);
  return frames;
}

it("keeps the content out of sight until the outline has room for it", () => {
  const [soon] = framesOf("reveal", WINDOWS);
  const [late] = framesOf("reveal", WINDOWS, 225);
  expect(soon[1]).toMatchObject({ opacity: 0, offset: 0.35 });
  expect(late[1]).toMatchObject({ opacity: 0, offset: 0.5 });
});

const blurred = (frames: Keyframe[][]) => frames.flat().filter((frame) => "filter" in frame);

it("brings the content in without a blur on Linux, with the same fade and growth", () => {
  for (const kind of ["reveal", "dismiss"] as const) {
    const linux = framesOf(kind, LINUX);
    const windows = framesOf(kind, WINDOWS);
    expect(blurred(linux)).toEqual([]);
    expect(blurred(windows).length).toBeGreaterThan(0);
    const strip = (frames: Keyframe[][]) => frames.map((keyframes) => keyframes.map(({ filter: _, ...rest }) => rest));
    expect(linux).toEqual(strip(windows));
  }
});
