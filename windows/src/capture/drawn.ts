// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

/** How long a page that isn't shown waits for a frame that may never come. */
const HIDDEN_WAIT_MS = 50;

/**
 * Calls back once the page is drawn. WebKitGTK gives a page whose window isn't
 * shown yet no frames at all (Ubuntu 24.04), and the selection's window shows
 * only after this: there a moment has to do. The returned function calls it off.
 */
export function whenDrawn(drawn: () => void): () => void {
  let late: ReturnType<typeof setTimeout> | undefined;
  const frame = requestAnimationFrame(() => {
    clearTimeout(late);
    drawn();
  });
  if (document.hidden)
    late = setTimeout(() => {
      cancelAnimationFrame(frame);
      drawn();
    }, HIDDEN_WAIT_MS);
  return () => {
    cancelAnimationFrame(frame);
    clearTimeout(late);
  };
}
