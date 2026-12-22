// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { afterEach, describe, expect, it, vi } from "vitest";

/**
 * A 28 px icon 10 px into a page zoomed to 0.8 whose corner is at (100, 50) on
 * screen, as each engine reports it: `named` has currentCSSZoom, `ownPixels`
 * measures boxes with the zoom left out.
 */
async function engine({ named, ownPixels }: { named: boolean; ownPixels: boolean }) {
  vi.resetModules();
  const zooms = new Map<object, string>();
  const root = { parentElement: null };
  const page = { parentElement: root };
  const box = ownPixels ? { left: 108 / 0.8, top: 58 / 0.8 } : { left: 108, top: 58 };
  const icon = { parentElement: page, getBoundingClientRect: () => box, ...(named ? { currentCSSZoom: 0.8 } : {}) };
  zooms.set(root, "1").set(page, "0.8").set(icon, "normal");
  vi.stubGlobal("getComputedStyle", (at: object) => ({ getPropertyValue: () => zooms.get(at) }));
  const probe = { style: {}, remove: vi.fn(), getBoundingClientRect: () => ({ width: ownPixels ? 100 : 50 }) };
  const createElement = vi.fn(() => probe);
  vi.stubGlobal("document", { createElement, documentElement: { append: vi.fn() } });
  return { icon: icon as unknown as Element, probe, createElement, ...(await import("./cssZoom")) };
}

afterEach(() => vi.unstubAllGlobals());

describe("an element's place on screen under CSS zoom", () => {
  it.each([
    ["Chromium 128 and later", { named: true, ownPixels: false }],
    ["WebKitGTK 2.54", { named: false, ownPixels: false }],
    ["WebKitGTK 2.50 (the AppImage) and older WebView2", { named: false, ownPixels: true }],
  ])("is the same in %s", async (_, kind) => {
    const { icon, zoomOf, cornerOnScreen } = await engine(kind);
    expect(zoomOf(icon)).toBeCloseTo(0.8);
    expect(cornerOnScreen(icon).left).toBeCloseTo(108);
    expect(cornerOnScreen(icon).top).toBeCloseTo(58);
  });

  it("probes the engine once and leaves nothing in the page", async () => {
    const { icon, cornerOnScreen, probe, createElement } = await engine({ named: false, ownPixels: true });
    cornerOnScreen(icon);
    cornerOnScreen(icon);
    expect(createElement).toHaveBeenCalledTimes(1);
    expect(probe.remove).toHaveBeenCalledTimes(1);
  });
});
