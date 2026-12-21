// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Work a page can put off while the island's outline moves. A sessions
// snapshot that came in during an opening drew the open page again inside the
// animation and cost it a frame of 50 to 100 ms on a Linux laptop; it now
// waits for the outline to settle, and never longer than HOLD_MS.

export const HOLD_MS = 600;

const moving = new Set<object>();
const held = new Map<string, () => void>();
let timer: ReturnType<typeof setTimeout> | undefined;

/** A surface started or stopped moving; the held work runs once none moves. */
export function setMoving(surface: object, value: boolean) {
  if (value) moving.add(surface);
  else if (moving.delete(surface) && moving.size === 0) flush();
}

/** Runs `run` now, or once no surface moves. A later call with the same key replaces a held one. */
export function whenStill(key: string, run: () => void) {
  if (moving.size === 0) {
    run();
    return;
  }
  held.set(key, run);
  timer ??= setTimeout(flush, HOLD_MS);
}

/** Runs the held work at once: all of it, or only `key`'s, for something that must see it first. */
export function flush(key?: string) {
  const runs = key === undefined ? [...held.values()] : [held.get(key)].filter((run) => run !== undefined);
  if (key === undefined) held.clear();
  else held.delete(key);
  if (held.size === 0) {
    clearTimeout(timer);
    timer = undefined;
  }
  for (const run of runs) {
    try {
      run();
    } catch (error) {
      // Run from inside the island's frame: reported, without stopping the frame or the rest.
      setTimeout(() => {
        throw error;
      });
    }
  }
}
