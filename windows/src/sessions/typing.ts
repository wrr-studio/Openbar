// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Words and keys the island types into a session's terminal. Some terminals
// take them only in front, and an app in front closes the sessions page: the
// page waits for the answer, or nobody would see why nothing was typed.

/** An app that came forward can be told of this long after the answer. */
export const TOLD_LATE_MS = 800;

let typing = 0;
let refusedAt = -Infinity;
let closing: (() => void) | null = null;
let told: ((typing: boolean, through: boolean) => void) | null = null;

/** Tells when the first command starts typing, and once the last one is answered whether it went through. */
export function onTyping(tell: (typing: boolean, through: boolean) => void): void {
  told = tell;
}

/** Follows a command that types; its answer is null once it went through, else why not. */
export async function typed<T>(answer: Promise<T>): Promise<T> {
  if (typing++ === 0) told?.(true, false);
  let through = false;
  try {
    const why = await answer;
    through = why === null;
    return why;
  } finally {
    typing--;
    if (!through) {
      refusedAt = performance.now();
      closing = null;
    } else if (typing === 0) {
      const close = closing;
      closing = null;
      close?.();
    }
    if (typing === 0) told?.(false, through);
  }
}

/** Closes the page for an app that came forward. One that came for something
 *  typed closes it once that went through, and leaves it open when it didn't. */
export function closeForApp(close: () => void): void {
  if (typing > 0) closing = close;
  else if (performance.now() - refusedAt >= TOLD_LATE_MS) close();
}
