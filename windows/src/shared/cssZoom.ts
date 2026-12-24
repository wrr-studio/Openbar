// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Where an element really is on screen under CSS zoom (the island's fit).
// Engines disagree. Chromium 128 and later measures boxes on screen and names
// the zoom in currentCSSZoom. WebKitGTK (Linux) has no currentCSSZoom, and up
// to 2.50, the one inside the AppImage, it measures boxes in the element's own
// pixels, as if nothing were zoomed; WebView2 before 128 does the same.

let ownPixels: boolean | undefined;

/** Whether getBoundingClientRect leaves the zoom out here; measured once. */
function measuresInOwnPixels() {
  if (ownPixels === undefined) {
    const probe = document.createElement("div");
    probe.style.cssText = "position:fixed;visibility:hidden;width:100px;height:1px;zoom:0.5";
    document.documentElement.append(probe);
    ownPixels = probe.getBoundingClientRect().width > 75;
    probe.remove();
  }
  return ownPixels;
}

/** How many screen pixels (before the display's scale) one CSS pixel of `element` takes. */
export function zoomOf(element: Element): number {
  const known = (element as Element & { currentCSSZoom?: number }).currentCSSZoom;
  if (known) return known;
  let zoom = 1;
  for (let at: Element | null = element; at; at = at.parentElement) {
    zoom *= parseFloat(getComputedStyle(at).getPropertyValue("zoom")) || 1;
  }
  return zoom;
}

/** The element's box in the same pixels as a pointer event's clientX and clientY. */
export function boxOnScreen(element: Element, zoom = zoomOf(element)) {
  const box = element.getBoundingClientRect();
  const scale = measuresInOwnPixels() ? zoom : 1;
  return { left: box.left * scale, top: box.top * scale, width: box.width * scale, height: box.height * scale };
}

/** The element's top left corner in the same pixels as a pointer event's clientX and clientY. */
export function cornerOnScreen(element: Element, zoom = zoomOf(element)): { left: number; top: number } {
  const box = element.getBoundingClientRect();
  const scale = measuresInOwnPixels() ? zoom : 1;
  return { left: box.left * scale, top: box.top * scale };
}
