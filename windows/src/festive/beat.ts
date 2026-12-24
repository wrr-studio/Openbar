// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// One clock for everything that is drawn a few times a second, so the lights
// and the snow change in the same frames instead of waking the page apart.
// Showing a frame costs far more than drawing it, so the closed island gets a
// dozen a second and only the open one twice that.

/** Frames a second of what moves slowly, and of what someone watches. */
export const SLOW = 12;
export const LIVELY = 24;

/** Milliseconds until the next of `rate` beats a second on the page's clock. */
export function untilBeat(rate: number, time = performance.now()): number {
  const beat = 1000 / rate;
  const left = beat - (time % beat);
  return left < beat * 0.2 ? left + beat : left;
}
