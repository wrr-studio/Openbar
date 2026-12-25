import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { bridge, type HitRect } from "../../shared/bridge";
import { makeGeometry } from "../geometry";
import {
  clearAreas,
  LAG_MS,
  Lingering,
  setCircles,
  setPaintedCircles,
  setDecor,
  setSurface,
  surfaceArea,
  Trailing,
} from "./hits";

const screen = { width: 1920, height: 1080 };
const notch = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "notch", layout: "spacious" });
const open = { width: 560, height: 328 };
const closed = { width: 200, height: 32 };

const disc = (x: number, y: number): HitRect => ({
  x,
  y,
  width: 44,
  height: 44,
  topRadius: 22,
  bottomRadius: 22,
});

describe("a growing island", () => {
  it("answers to where it is going but is drawn where it is", () => {
    const area = surfaceArea(notch, open, closed, closed, 100);
    expect(area.reach.width).toBeGreaterThan(area.drawn.width);
    expect(area.reach.height).toBe(open.height);
    expect(area.drawn.height).toBeLessThan(open.height);
    // Both are centred on the same line.
    expect(area.reach.x + area.reach.width / 2).toBeCloseTo(area.drawn.x + area.drawn.width / 2);
  });

  it("keeps hit areas against the bottom and side anchors during growth", () => {
    const capsule = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "capsule", layout: "spacious" });
    // As at the top, the pointer is answered up to the screen edge the capsule floats from.
    const bottom = surfaceArea(capsule, open, closed, closed, 100, 50, "bottom");
    expect(bottom.reach.y + bottom.reach.height).toBe(50 + open.height);
    expect(bottom.reach.y + bottom.reach.height - (bottom.drawn.y + bottom.drawn.height)).toBeCloseTo(
      capsule.floatingGap!,
    );
    const tall = { width: 32, height: 200 };
    const right = surfaceArea(capsule, open, tall, tall, 100, 50, "right");
    expect(right.reach.x + right.reach.width).toBe(100 + open.width);
    expect(Math.abs(right.drawn.y + right.drawn.height / 2 - right.reach.y - right.reach.height / 2)).toBeLessThan(2);
    const left = surfaceArea(capsule, open, tall, tall, 100, 50, "left");
    expect(left.reach.x).toBe(100);
    expect(left.drawn.x).toBeCloseTo(100 + capsule.floatingGap!);
  });

  it("turns a notch's hit area onto a side edge, flat against it", () => {
    const panel = { width: 400, height: 300 };
    const area = surfaceArea(notch, panel, panel, panel, 0, 100, "left");
    // The ears take the panel's ends along the edge; the body runs the full depth.
    expect(area.drawn).toMatchObject({ x: 0, y: 114, width: 400, height: 272 });
    const right = surfaceArea(notch, panel, panel, panel, 1520, 100, "right");
    expect(right.drawn.x + right.drawn.width).toBe(1920);
  });

  it("rounds what a side edge paints away from the edge only, and leaves the top edge to its two radii", () => {
    const panel = { width: 400, height: 300 };
    const right = surfaceArea(notch, panel, panel, panel, 1520, 100, "right").drawn.corners!;
    expect(right.topLeft).toBeGreaterThan(0);
    expect(right.bottomLeft).toBe(right.topLeft);
    expect(right).toMatchObject({ topRight: 0, bottomRight: 0 });
    const left = surfaceArea(notch, panel, panel, panel, 0, 100, "left").drawn.corners!;
    expect(left).toEqual({ topLeft: 0, bottomLeft: 0, topRight: right.topLeft, bottomRight: right.topLeft });
    // A floating capsule is away from the edge on every side.
    const capsule = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "capsule", layout: "spacious" });
    const floating = surfaceArea(capsule, panel, panel, panel, 1520, 100, "right").drawn.corners!;
    expect(floating.topRight).toBeGreaterThan(0);
    expect(floating.topLeft).toBe(floating.topRight);
    // Only what is painted says it; the top and bottom edges keep their radii.
    expect(surfaceArea(notch, panel, panel, panel, 1520, 100, "right").reach.corners).toBeUndefined();
    expect(surfaceArea(notch, open, open, open, 680).drawn.corners).toBeUndefined();
    expect(surfaceArea(notch, panel, panel, panel, 760, 0, "bottom").drawn.corners).toBeUndefined();
  });

  it("answers to what is drawn while it shrinks, and to both when it has arrived", () => {
    const shrinking = surfaceArea(notch, closed, open, open, 100);
    expect(shrinking.reach).toEqual(shrinking.drawn);
    const arrived = surfaceArea(notch, open, open, open, 100);
    expect(arrived.reach).toEqual(arrived.drawn);
  });

  it("is cut to the notch as painted, ears and all, and answers to the same", () => {
    const area = surfaceArea(notch, open, open, open, 100);
    expect(area.drawn.ears).toEqual({ width: 14, rise: 14 });
    expect(area.reach.ears).toEqual(area.drawn.ears);
    // The ears flare out of the body, which is where the island's rect is.
    expect(area.drawn.x).toBe(100 + 14);
    expect(area.drawn.y).toBe(0);
  });

  it("is cut to the capsule without the strip above it, though the pointer is answered up to the screen edge", () => {
    const capsule = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "capsule", layout: "spacious" });
    const size = { width: 200, height: 32 };
    const area = surfaceArea(capsule, size, size, size, 100);
    expect(area.reach.y).toBe(0);
    expect(area.drawn.y).toBeGreaterThan(0);
    expect(area.drawn.y + area.drawn.height).toBeCloseTo(area.reach.y + area.reach.height, 5);
    expect(area.drawn.topRadius).toBeGreaterThan(0);
    expect(area.drawn.ears).toBeUndefined();
  });

  it("is cut to the held size, which answers to nothing larger than what is drawn", () => {
    const middle = { width: 380, height: 180 };
    const area = surfaceArea(notch, open, middle, closed, 100);
    expect(area.drawn.width).toBeLessThan(surfaceArea(notch, open, middle, middle, 100).drawn.width);
    expect(area.reach).toEqual(surfaceArea(notch, open, middle, middle, 100).reach);
  });
});

describe("the cut trailing the drawing", () => {
  const at = (n: number) => n * 16;
  const grow = (n: number) => ({ width: 200 + n * 30, height: 32 + n * 20 });

  it("holds a growing island back to what the last frames drew, so the cut is never ahead of the screen", () => {
    const trail = new Trailing();
    const held = Array.from({ length: 12 }, (_, n) => trail.push(grow(n), at(n)));
    held.forEach((size, n) => {
      expect(size.width).toBeLessThanOrEqual(grow(n).width);
      expect(size.height).toBeLessThanOrEqual(grow(n).height);
    });
    // Once the lag has passed, the cut is the oldest size still inside it.
    const frames = Math.floor(LAG_MS / 16);
    expect(held[11]).toEqual(grow(11 - frames));
  });

  it("cuts a shrinking island at once", () => {
    const trail = new Trailing();
    for (let n = 0; n < 8; n++) trail.push(grow(7 - n), at(n));
    expect(trail.push(grow(-1), at(8))).toEqual(grow(-1));
  });

  it("takes width and height on their own", () => {
    const trail = new Trailing();
    trail.push({ width: 300, height: 100 }, 0);
    expect(trail.push({ width: 200, height: 160 }, 16)).toEqual({ width: 200, height: 100 });
  });

  it("forgets what is older than the lag and what came before it arrived", () => {
    const trail = new Trailing();
    trail.push({ width: 100, height: 40 }, 0);
    expect(trail.push({ width: 400, height: 300 }, LAG_MS + 1)).toEqual({ width: 400, height: 300 });
    trail.push({ width: 100, height: 40 }, LAG_MS + 2);
    trail.reset();
    expect(trail.push({ width: 400, height: 300 }, LAG_MS + 3)).toEqual({ width: 400, height: 300 });
  });
});

describe("a window that is smaller before the screen is", () => {
  const box = (x: number, width: number, height: number): HitRect => ({
    x,
    y: 0,
    width,
    height,
    topRadius: 0,
    bottomRadius: 0,
  });

  it("keeps the room of what was drawn until the screen has caught up", () => {
    const lingering = new Lingering();
    expect(lingering.push([box(0, 400, 300)], 0)).toBeNull();
    expect(lingering.push([box(100, 200, 40)], 1000)).toEqual(box(0, 400, 300));
    expect(lingering.push([box(100, 200, 40)], 1000 + LAG_MS - 1)).toEqual(box(0, 400, 300));
    expect(lingering.push([box(100, 200, 40)], 1000 + LAG_MS)).toBeNull();
  });

  it("follows an island that closes, a little behind it", () => {
    const lingering = new Lingering();
    for (const [at, height] of [
      [0, 300],
      [LAG_MS / 2, 200],
      [LAG_MS, 100],
    ])
      lingering.push([box(0, 400, height)], at);
    // 300 was left at half the lag, 200 at the whole of it.
    expect(lingering.push([box(0, 400, 50)], LAG_MS * 1.5)).toEqual(box(0, 400, 200));
  });

  it("asks for nothing more while the island grows", () => {
    const lingering = new Lingering();
    lingering.push([box(100, 200, 40)], 0);
    expect(lingering.push([box(0, 400, 300)], 10)).toBeNull();
  });

  it("keeps room for the last thing drawn as well, and none once it is reset", () => {
    const lingering = new Lingering();
    lingering.push([box(0, 400, 300)], 0);
    expect(lingering.push([], 10)).toEqual(box(0, 400, 300));
    lingering.reset();
    expect(lingering.push([], 11)).toBeNull();
  });
});

describe("something that floats over the island", () => {
  const element = { getBoundingClientRect: () => ({ left: 20, top: 40, width: 200, height: 160 }) } as HTMLElement;
  const box = { x: 20, y: 40, width: 200, height: 160, topRadius: 6, bottomRadius: 6 };

  /** The module as the island's page has it on X11, whose window WebKit clears for every picture or never. */
  const page = async (keeps: boolean) => {
    vi.resetModules();
    vi.useFakeTimers();
    vi.stubGlobal("navigator", { userAgent: "Mozilla/5.0 (X11; Linux x86_64)" });
    vi.stubGlobal("window", { __openbarKeepsPixels: keeps });
    const classes: string[] = [];
    vi.stubGlobal("document", { documentElement: { classList: { add: (name: string) => classes.push(name) } } });
    vi.stubGlobal("getComputedStyle", () => ({ borderTopLeftRadius: "6px" }));
    vi.stubGlobal(
      "ResizeObserver",
      class {
        constructor(private changed: () => void) {}
        observe() {
          this.changed();
        }
        disconnect() {}
      },
    );
    const { bridge } = await import("../../shared/bridge");
    const sent: { rects: HitRect[]; drawn?: HitRect[] }[] = [];
    vi.spyOn(bridge, "setHitRects").mockImplementation(async (rects, drawn) => void sent.push({ rects, drawn }));
    const capture = vi.spyOn(bridge, "setCapture").mockResolvedValue(undefined);
    let click = () => {};
    const deaf = vi.fn();
    vi.spyOn(bridge, "onOutsideClick").mockImplementation(async (handler) => {
      click = handler;
      return deaf;
    });
    const { holdWindow, windowKeepsPixels } = await import("./hits");
    return { classes, sent, capture, deaf, click: () => click(), holdWindow, windowKeepsPixels };
  };

  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("takes the whole window where WebKit clears it", async () => {
    const { classes, sent, capture, holdWindow, windowKeepsPixels } = await page(false);
    expect(windowKeepsPixels).toBe(false);
    expect(classes).toEqual(["window-cut"]);
    const release = holdWindow(element, vi.fn());
    await vi.advanceTimersByTimeAsync(LAG_MS * 2);
    expect(capture.mock.calls).toEqual([[true]]);
    release();
    expect(capture.mock.lastCall).toEqual([false]);
    expect(sent).toEqual([]);
  });

  it("is let into the cut alone, once it is on screen, where the window keeps old pixels", async () => {
    const { classes, sent, capture, deaf, click, holdWindow, windowKeepsPixels } = await page(true);
    expect(windowKeepsPixels).toBe(true);
    expect(classes).toEqual(["window-cut", "window-keeps"]);
    const outside = vi.fn();
    const release = holdWindow(element, outside);
    await vi.advanceTimersByTimeAsync(LAG_MS - 1);
    expect(sent).toEqual([]);
    await vi.advanceTimersByTimeAsync(1);
    expect(sent).toEqual([{ rects: [box], drawn: [box] }]);
    // The island hears of a click elsewhere first, while it is still held.
    click();
    expect(outside).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(0);
    expect(outside).toHaveBeenCalledOnce();
    release();
    await vi.advanceTimersByTimeAsync(LAG_MS);
    expect(sent.at(-1)).toEqual({ rects: [], drawn: [] });
    expect(deaf).toHaveBeenCalledOnce();
    expect(capture).not.toHaveBeenCalled();
  });
});

describe("what goes out to Rust", () => {
  let sent: { rects: HitRect[]; drawn?: HitRect[] }[];
  const settle = () => Promise.resolve();

  beforeEach(() => {
    sent = [];
    vi.spyOn(bridge, "setHitRects").mockImplementation(async (rects, drawn) => {
      sent.push({ rects, drawn });
    });
    clearAreas();
    sent = [];
  });
  afterEach(() => vi.restoreAllMocks());

  it("sends what changed in one frame as one message", async () => {
    const area = surfaceArea(notch, open, closed, closed, 100);
    setSurface(area);
    const half = { x: 21, y: 21, width: 22, height: 22, topRadius: 11, bottomRadius: 11 };
    setCircles([disc(10, 10)]);
    setPaintedCircles([half]);
    await settle();
    expect(sent).toHaveLength(1);
    expect(sent[0].rects).toEqual([area.reach, disc(10, 10)]);
    expect(sent[0].drawn).toEqual([area.drawn, half]);
  });

  it("draws lights beside the island without making them clickable", async () => {
    const area = surfaceArea(notch, open, closed, closed, 100);
    setSurface(area);
    setDecor([disc(10, 40), disc(60, 40)]);
    await settle();
    expect(sent.at(-1)?.rects).toEqual([area.reach]);
    expect(sent.at(-1)?.drawn).toEqual([area.drawn, disc(10, 40), disc(60, 40)]);
    // Nothing hangs in the air once the island is gone.
    clearAreas();
    await settle();
    await settle();
    expect(sent.at(-1)?.drawn).toEqual([]);
  });

  it("sends the painted capsule beside its square-corner pointer reach", async () => {
    const capsule = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "capsule", layout: "spacious" });
    const area = surfaceArea(capsule, closed, closed, closed, 100);
    setSurface(area);
    await settle();
    expect(sent[0].rects[0].topRadius).toBe(0);
    expect(sent[0].drawn?.[0].topRadius).toBeGreaterThan(0);
    expect(sent[0].drawn?.[0].y).toBeGreaterThan(sent[0].rects[0].y);
  });

  it("keeps the previous visible strip interactive throughout a side transition", async () => {
    const capsule = makeGeometry({ screen, devicePixelRatio: 1.25, silhouette: "capsule", layout: "spacious" });
    const narrow = { width: 30, height: 200 };
    const wide = { width: 210, height: 320 };
    const old = surfaceArea(capsule, narrow, narrow, narrow, 100, 50, "left");
    setSurface(old);
    await settle();
    const growing = surfaceArea(capsule, wide, narrow, narrow, 100, 10, "left");
    setSurface(growing, false);
    await settle();
    await settle();
    expect(sent.at(-1)?.rects).toContainEqual(old.drawn);
    setSurface(surfaceArea(capsule, wide, wide, wide, 100, 10, "left"), true);
    await settle();
    await settle();
    expect(sent.at(-1)?.rects).not.toContainEqual(old.drawn);
  });

  it("does not let an older hit area overtake a newer frame", async () => {
    let finishFirst!: () => void;
    const first = new Promise<void>((resolve) => {
      finishFirst = resolve;
    });
    vi.mocked(bridge.setHitRects).mockImplementationOnce(async (rects, drawn) => {
      sent.push({ rects, drawn });
      await first;
    });
    const narrow = surfaceArea(notch, closed, closed, closed, 100);
    const wide = surfaceArea(notch, open, open, open, 100);
    setSurface(narrow);
    await settle();
    setSurface(wide);
    await settle();
    expect(sent).toHaveLength(1);
    finishFirst();
    await settle();
    await settle();
    await settle();
    expect(sent.at(-1)?.rects[0]).toEqual(wide.reach);
  });

  it("leaves a button out of the drawing until it is on screen, and again when it is gone", async () => {
    vi.useFakeTimers();
    try {
      const area = surfaceArea(notch, open, open, open, 100);
      setSurface(area);
      setCircles([disc(10, 10), disc(70, 10)]);
      await settle();
      expect(sent[0].rects).toHaveLength(3);
      expect(sent[0].drawn).toEqual([area.drawn]);

      setPaintedCircles([disc(70, 10)]);
      await settle();
      expect(sent[1].drawn).toEqual([area.drawn, disc(70, 10)]);

      setPaintedCircles([]);
      await vi.advanceTimersByTimeAsync(LAG_MS + 1);
      expect(sent.at(-1)?.drawn).toEqual([area.drawn]);
    } finally {
      vi.useRealTimers();
    }
  });

  it("keeps drawing the buttons of a closing island after they let go of the pointer", async () => {
    const area = surfaceArea(notch, open, open, open, 100);
    setSurface(area);
    setCircles([disc(10, 10)]);
    setPaintedCircles([disc(10, 10)]);
    await settle();
    setCircles([]);
    await settle();
    await settle();
    expect(sent.at(-1)?.rects).toEqual([area.reach]);
    expect(sent.at(-1)?.drawn).toEqual([area.drawn, disc(10, 10)]);
  });

  it("does not repeat a message that says nothing new", async () => {
    setSurface(surfaceArea(notch, open, closed, closed, 100));
    await settle();
    setSurface(surfaceArea(notch, open, closed, closed, 100));
    setPaintedCircles([]);
    await settle();
    expect(sent).toHaveLength(1);
  });

  it("takes everything back when the island is off", async () => {
    setSurface(surfaceArea(notch, open, closed, closed, 100));
    setCircles([disc(10, 10)]);
    setPaintedCircles([disc(10, 10)]);
    await settle();
    sent = [];
    clearAreas();
    await settle();
    await settle();
    expect(sent).toEqual([{ rects: [], drawn: [] }]);
  });
});
