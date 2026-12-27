// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The browser lays lengths out in 64ths of a device pixel and cuts each one
// down on its own. Two that change in every frame and cancel out (where the
// island is drawn in its frame, and where its strip stands in the island) then
// add up to a 64th more in one frame and less in the next, which is enough for
// text to land a whole pixel up or down. Counted in whole steps they add up to
// the same in every frame.

const steps = () => 64 * (globalThis.window?.devicePixelRatio || 1);

/** `value`, in CSS pixels, at the nearest step the browser can lay out. */
export function onGrid(value: number): number {
  // A hair up: what stands halfway goes the same way in every frame.
  return Math.round(value * steps() + 1e-4) / steps();
}

/** A length on the grid as a style, a little past its step: a float just short of it would be cut to the one nearer zero. */
export function gridLength(value: number): number {
  const step = Math.round(value * steps() + 1e-4);
  return (step + (step < 0 ? -0.25 : 0.25)) / steps();
}
