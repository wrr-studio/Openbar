// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar
// The island's window is cut to what the page says it draws. Nothing of the
// island may be outside that cut while it closes or changes its page.
import assert from "node:assert/strict";

/** Room the Windows app keeps around what is drawn (FIT_MARGIN, island.rs). */
const MARGIN = 40;
/** A frame is on screen about two frames after the window is cut to it. */
const BEHIND_MS = 34;

const QUIET = 700;
const EDGES = [
  ["top", 0.5, 0],
  ["bottom", 0.5, 1],
  ["left", 0, 0.5],
  ["right", 1, 0.5],
];
const CASES = [
  ["closes", `island.getState().collapse()`],
  ["closes while it still opens", `island.getState().collapse()`, 170],
  ["turns to a smaller page", `island.getState().select('timer')`],
  ["loses a button", `island.setState(s=>({settings:{...s.settings,quickAccess:s.settings.quickAccess.slice(1)}}))`],
];

export async function checkIslandClose({ send, evaluate, base }) {
  const agent = await evaluate(`navigator.userAgent`);
  const problems = [];
  let frames = 0;
  const load = async (cut, motion) => {
    await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: motion }] });
    // X11 cuts the window to the painted shapes themselves, and the page knows it by its name.
    await send("Emulation.setUserAgentOverride", {
      userAgent: cut === "shape" ? "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/605.1.15" : agent,
    });
    await send("Page.navigate", { url: `${base}island.html?music&sessions` });
    for (let attempt = 0; attempt < 100; attempt++) {
      if (await evaluate(`!!document.querySelector('.island-frame')`).catch(() => false)) break;
      await new Promise((r) => setTimeout(r, 100));
    }
    await evaluate(`(async () => {
      window.island = (await import('/src/island/store.ts')).useIsland;
      const { bridge } = await import('/src/shared/bridge.ts');
      window.cut = { rects: [], drawn: [] };
      bridge.setHitRects = async (rects, drawn) => { window.cut = { rects, drawn }; };
      window.initialButtons = structuredClone(island.getState().settings.quickAccess);
      // The buttons on screen now.
      window.bubbles = () => [...document.querySelectorAll('.n-quick-bubble')].flatMap((bubble) => {
        const { x, y, width, height } = bubble.getBoundingClientRect();
        return width > 1 && Number(getComputedStyle(bubble).opacity) > 0.02 ? [{ x, y, width, height }] : [];
      });
      window.play = (act, wait) => new Promise((done) => {
        const seen = [];
        const started = performance.now();
        const channel = new MessageChannel();
        channel.port1.onmessage = () => {
          // After this frame's own work, as the screen gets it.
          const { x, y, width, height } = document.querySelector('.island-backdrop path').getBoundingClientRect();
          seen.push({ at: performance.now(), bubbles: bubbles(), island: { x, y, width, height }, cut: window.cut });
          if (performance.now() - started < wait) requestAnimationFrame(() => channel.port2.postMessage(0));
          else done(seen);
        };
        act();
        requestAnimationFrame(() => channel.port2.postMessage(0));
      });
    })()`);
  };
  const watch = async (label, [, x, y], act, opening = QUIET) => {
    const out = await evaluate(`(async () => {
      island.setState((s) => ({ expanded: false, pinned: false, settings: { ...s.settings,
        quickAccess: initialButtons, position: { x: ${x}, y: ${y} } } }));
      await new Promise((r) => setTimeout(r, ${QUIET}));
      island.getState().open('music');
      await new Promise((r) => setTimeout(r, ${opening}));
      return bubbles().length;
    })()`);
    const seen = await evaluate(`play(() => { ${act} }, 650)`);
    assert(seen.length > 15, `${label}: too few frames (${seen.length})`);
    if (opening === QUIET) assert(out > 3, `${label}: the buttons were not out`);
    frames += seen.length;
    return seen;
  };
  for (const cut of ["rectangle", "shape"]) {
    await load(cut, "no-preference");
    for (const edge of EDGES)
      for (const [name, act, opening] of CASES) {
        const label = `${cut}, ${edge[0]}, ${name}`;
        const seen = await watch(label, edge, act, opening);
        const cutOff = cut === "shape" ? outsideShapes(seen) : outsideWindow(seen);
        if (cutOff.length)
          problems.push(`${label}: ${cutOff.length} of ${seen.length} frames, ${cutOff.slice(0, 3).join(", ")}`);
      }
  }
  // Without motion the island is closed at once, and its buttons with it.
  await load("rectangle", "reduce");
  for (const edge of EDGES) {
    const label = `reduced motion, ${edge[0]}`;
    const seen = await watch(label, edge, CASES[0][1]);
    const { width, height } = seen.at(-1).island;
    const closed = seen.find((s) => Math.abs(s.island.width - width) + Math.abs(s.island.height - height) < 2);
    const left = seen.filter((s) => s.bubbles.length && s.at - closed.at > BEHIND_MS);
    if (left.length) problems.push(`${label}: buttons beside the closed island in ${left.length} frames`);
  }
  await send("Emulation.setUserAgentOverride", { userAgent: agent });
  assert.equal(problems.length, 0, `Not whole:\n${problems.join("\n")}`);
  console.log(`Island closing passed: nothing outside the window's cut in ${frames} frames.`);
}

/** Windows: one rectangle around everything, which is there before the frame it was made for. */
function outsideWindow(seen) {
  return seen.flatMap(({ at, cut }, i) => {
    const kept = [...cut.rects, ...cut.drawn];
    const left = Math.min(...kept.map((r) => r.x)) - MARGIN;
    const top = Math.min(...kept.map((r) => r.y)) - MARGIN;
    const right = Math.max(...kept.map((r) => r.x + r.width)) + MARGIN;
    const bottom = Math.max(...kept.map((r) => r.y + r.height)) + MARGIN;
    return seen
      .slice(0, i + 1)
      .filter((earlier) => at - earlier.at <= BEHIND_MS)
      .flatMap((earlier) => [...earlier.bubbles, earlier.island])
      .map((b) => Math.round(Math.max(left - b.x, top - b.y, b.x + b.width - right, b.y + b.height - bottom)))
      .filter((by) => by > 0)
      .slice(0, 1)
      .map((by) => `${by}px at ${Math.round(at - seen[0].at)}ms`);
  });
}

/** X11: each button needs a hole of its own size where it is. */
function outsideShapes(seen) {
  return seen.flatMap(({ at, bubbles, cut }) =>
    bubbles
      .map((b) =>
        Math.min(
          ...cut.drawn.map((r) =>
            Math.max(
              Math.abs(r.x + r.width / 2 - b.x - b.width / 2),
              Math.abs(r.y + r.height / 2 - b.y - b.height / 2),
              (b.width - r.width) / 2,
            ),
          ),
        ),
      )
      .filter((by) => by > 3)
      .slice(0, 1)
      .map((by) => `${Math.round(by)}px at ${Math.round(at - seen[0].at)}ms`),
  );
}
