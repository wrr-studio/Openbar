// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The winter scene behind the open island's page: snow that falls and piles
// up on the cards, a snowman in the free part of the top row, a sleigh now
// and then. It never lies over text, keeps up with the display only while
// someone plays with it, and rests when nobody has touched it for a while.
// Battery Saver and reduced motion leave the drifts and the snowman standing.

import { useEffect, useLayoutEffect, useRef } from "react";
import { type Edge, edgeLocal, type Geometry } from "../island/geometry";
import type { Size } from "../island/motion";
import { mascotLowPower as saverOn, onMascotLowPower as onSaver } from "../mascot/power";
import { boxOnScreen, zoomOf } from "../shared/cssZoom";
import { LIVELY, SLOW, untilBeat } from "./beat";
import { contourOf } from "./lights";
import { Fireworks, nextPass, passLength, sleighAt } from "./sky";
import { CELL, columnAt, type Ground, SnowField } from "./snow";
import {
  paintBall,
  paintClumps,
  paintFireworks,
  paintFlakes,
  paintPile,
  paintSleigh,
  paintSnowman,
  pileKey,
} from "./snowPainter";
import { presentDays } from "./season";
import {
  DRESSED,
  MOST_PRESENTS,
  presentAt,
  presentsFor,
  Snowman,
  SNOWMAN,
  SNOWMAN_BODY,
  type SnowmanPose,
  STILL_POSE,
} from "./snowman";
import { useFestive } from "./store";
import { festiveStrings as S } from "./strings";
import "./festive.css";

const now = () => performance.now() / 1000;
const reducedMotion = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;

/** As many frames a second as the display gives. */
const EVERY_FRAME = 60;
/** The snow stops falling after this long without the pointer, in seconds. */
const RESTS_AFTER = 90;
/** The cards are measured in each frame for this long after something changed, then now and then, in seconds. */
const SETTLES = 0.7;
/** While the page scrolls or the island grows the snow keeps up with the display, and this long after. */
const MOVES = 0.35;
const MEASURED_EVERY = 2;
const MEASURED_NEAR = 0.3;
const MOST_CARDS = 24;
/** The deepest the snowman's shelf is, in cells. */
const MOST_UNDER = 5;
/** What answers a press itself: no snowball starts there. */
const CONTROLS = "button,a,input,textarea,select,label,summary,video,[role],[contenteditable],[tabindex]";

/** Whether a press on `target` is for something inside `root`, which may be a dialog itself. */
export function onControl(target: Element | null, root: Element): boolean {
  const control = target?.closest(CONTROLS);
  return !!control && control !== root && root.contains(control);
}

/** Whether a box is drawn as a card: a fill, an inset ring or a border, with round corners. */
function looksLikeCard(style: CSSStyleDeclaration): boolean {
  if (parseFloat(style.borderTopLeftRadius) < 7) return false;
  if (style.visibility === "hidden" || parseFloat(style.opacity) < 0.3) return false;
  const clear = /^(transparent|rgba\(0, 0, 0, 0\))$/.test(style.backgroundColor);
  return !clear || style.boxShadow.includes("inset") || parseFloat(style.borderTopWidth) > 0;
}

/** The page's outermost cards, top to bottom. */
export function findCards(page: Element, width: number): HTMLElement[] {
  const found: HTMLElement[] = [];
  let looked = 0;
  const visit = (parent: Element, depth: number) => {
    for (const child of parent.children) {
      if (looked++ > 260 || found.length >= MOST_CARDS) return;
      if (!(child instanceof HTMLElement)) continue;
      if (child.offsetWidth < Math.min(90, width * 0.3) || child.offsetHeight < 28) continue;
      const card = looksLikeCard(getComputedStyle(child));
      if (card) found.push(child);
      else if (depth < 8) visit(child, depth + 1);
    }
  };
  visit(page, 0);
  return found;
}

/** Cells of snow that fit under the snowman's shelf before the next card: none where he stands on one. */
function roomUnder(shelf: { x: number; y: number; width: number }, grounds: readonly Ground[]): number {
  const below = grounds
    .filter(
      (g) =>
        g.kind === "card" && g.alpha > 0 && g.y > shelf.y - 6 && g.x < shelf.x + shelf.width && g.x + g.width > shelf.x,
    )
    .map((g) => Math.floor((g.y - shelf.y) / CELL) - 2);
  return Math.max(0, Math.min(MOST_UNDER, ...below));
}

/** The free stretch of the top row, between what stands at its left and at its right. */
function freeRow(row: Element, zoom: number) {
  const box = boxOnScreen(row, zoom);
  let left = box.left;
  let right = box.left + box.width;
  const leaves = (parent: Element | null, take: (box: { left: number; width: number }) => void) => {
    parent?.querySelectorAll("*").forEach((item) => {
      if (item.childElementCount > 0 && !item.matches("button,label,svg")) return;
      const leaf = boxOnScreen(item, zoom);
      if (leaf.width > 0) take(leaf);
    });
  };
  leaves(row.querySelector(".n-row-leading"), (leaf) => (left = Math.max(left, leaf.left + leaf.width)));
  leaves(row.querySelector(".n-row-trailing"), (leaf) => (right = Math.min(right, leaf.left)));
  return { left, right, bottom: box.top + box.height };
}

/** The floor as it was left, so what the person cleared stays cleared for a while. */
let leftFloor: { heights: Float32Array; at: number } | null = null;
/** When the next sleigh passes, on the page's clock. */
let sleighDue = 5;
/** The presents someone opened, one bit each; a while later there are new ones. */
let unwrapped = { boxes: 0, at: -Infinity };
const NEW_PRESENTS_AFTER = 900;

export interface SceneFrame {
  /** The island's outline, or null for a plain panel, whose corner is `corner`. */
  geometry: Geometry | null;
  size: Size;
  edge: Edge;
  corner?: number;
}

/** What the floor's snow lies on: the lower side of what is drawn, rising in its round corners. */
export function floorOf({ geometry, size, edge, corner }: SceneFrame): Ground {
  const base = { key: "floor", kind: "floor" as const, height: 0, alpha: 1 };
  if (!geometry || corner !== undefined)
    return { ...base, x: 0, y: size.height, width: size.width, radius: corner ?? 0 };
  const gap = geometry.floatingGap;
  // On the display's own edge a notch is flat, from ear to ear.
  if (edge === "bottom" && gap === null) return { ...base, x: 0, y: size.height, width: size.width, radius: 6 };
  const { flat, radius, middle, depth } = contourOf(geometry, edgeLocal(size, edge));
  if (edge === "top" || edge === "bottom")
    return { ...base, x: middle - flat - radius, y: depth, width: 2 * (flat + radius), radius };
  // On a side edge the page lies between the outline's ends, and a notch's snow runs on past the display's edge.
  if (gap !== null) return { ...base, x: gap, y: size.height, width: size.width - 2 * gap, radius };
  return { ...base, x: edge === "left" ? -radius : 0, y: size.height, width: size.width + radius, radius };
}

interface SceneProps extends SceneFrame {
  /** In a picture of the island: what it shows instead of today's state. */
  picture?: {
    /** The turns the snowman is dressed for. */
    finished: number;
    visits: boolean;
    /** Counts up to call the sleigh and the fireworks at once. */
    shows: number;
  };
}

export class SceneEngine {
  readonly field: SnowField;
  private readonly man: Snowman;
  private readonly fireworks: Fireworks;
  private canvas: HTMLCanvasElement | null = null;
  /** The drifts and the snowman, drawn again only when a cell of them changes. */
  private lying: HTMLCanvasElement | null = null;
  private lyingFor = "";
  private root: HTMLElement | null = null;
  private frame: (() => SceneFrame) | null = null;
  private raf = 0;
  private timer: ReturnType<typeof setTimeout> | undefined;
  private last = 0;
  private touched = now();
  private cards: HTMLElement[] = [];
  private cardsAt = -Infinity;
  private measuredAt = -Infinity;
  private changedAt = now();
  private movedAt = now();
  /** The top row's stretch with nothing written on it. */
  private clear: { left: number; right: number } | null = null;
  private readonly ids = new WeakMap<Element, number>();
  private nextId = 1;
  private stand: { x: number; y: number; count: number; presents: number; raised: number } | null = null;
  private pointer: { x: number; y: number } | null = null;
  private moves: { x: number; y: number; at: number }[] = [];
  private pressed: number | null = null;
  private sleigh: { start: number; top: number } | null = null;
  private first = true;
  finished = 0;
  fireworksUntil = 0;
  visits = false;
  /** The snowman tells how many turns finished today. */
  tips = true;

  constructor(random: () => number = Math.random) {
    this.field = new SnowField(random);
    this.man = new Snowman(random);
    this.fireworks = new Fireworks(random);
    this.field.onHit = (from, mass) => {
      const time = now();
      const stand = this.stand;
      if (this.man.hit(time, from, mass) && stand) {
        this.field.puff(stand.x + (SNOWMAN_BODY.column + SNOWMAN_BODY.columns / 2) * CELL, stand.y - 24, 40, 190);
      }
    };
  }

  attach(canvas: HTMLCanvasElement, root: HTMLElement, frame: () => SceneFrame) {
    this.canvas = canvas;
    this.root = root;
    this.frame = frame;
    const off: (() => unknown)[] = [onSaver(this.wake)];
    const on = <K extends keyof HTMLElementEventMap>(
      type: K,
      handler: (event: HTMLElementEventMap[K]) => void,
      options?: AddEventListenerOptions,
    ) => {
      root.addEventListener(type, handler, options);
      off.push(() => root.removeEventListener(type, handler, options));
    };
    on("pointermove", this.move);
    on("pointerdown", this.press);
    on("pointerup", this.letGo);
    on("pointercancel", this.letGo);
    on("pointerleave", this.leave);
    on("keydown", this.changed);
    on("scroll", this.moved, { capture: true, passive: true });
    document.addEventListener("visibilitychange", this.wake);
    off.push(() => document.removeEventListener("visibilitychange", this.wake));
    if (typeof MutationObserver === "function") {
      const seen = new MutationObserver(() => {
        this.cardsAt = -Infinity;
        this.changed();
      });
      seen.observe(root, { childList: true, subtree: true });
      off.push(() => seen.disconnect());
    }
    this.draw(now());
    this.moved();
    return () => {
      off.forEach((stop) => stop());
      cancelAnimationFrame(this.raf);
      clearTimeout(this.timer);
      this.raf = 0;
      root.classList.remove("fx-rolling");
      const floor = this.field.piles.get("floor");
      if (floor) leftFloor = { heights: floor.heights.slice(), at: now() };
      this.canvas = null;
      this.root = null;
    };
  }

  /** Someone is here: a frame at once, and more while there is something to show. */
  readonly wake = () => {
    if (this.raf || !this.canvas) return;
    clearTimeout(this.timer);
    this.raf = requestAnimationFrame(this.tick);
  };

  /** Cards came, went or changed: they are measured until they stand still. */
  readonly changed = () => {
    this.changedAt = now();
    this.wake();
  };

  private readonly moved = () => {
    this.movedAt = now();
    this.changed();
  };

  private readonly tick = () => {
    this.raf = 0;
    const time = now();
    this.draw(time);
    const rate = document.visibilityState === "hidden" ? 0 : this.rate(time);
    if (rate === EVERY_FRAME) this.raf = requestAnimationFrame(this.tick);
    else if (rate > 0) this.timer = setTimeout(this.tick, untilBeat(rate));
  };

  private calm() {
    return saverOn() || reducedMotion();
  }

  /** Frames a second worth drawing now; none once all is still. */
  private rate(time: number) {
    if (this.field.busy || time - this.movedAt < MOVES) return EVERY_FRAME;
    if (this.fireworks.busy || time - this.changedAt < SETTLES) return LIVELY;
    if (this.calm()) return this.man.busy(time) ? SLOW : 0;
    if (this.sleigh !== null || Date.now() < this.fireworksUntil) return LIVELY;
    if (time - this.touched >= RESTS_AFTER) return 0;
    return this.pointer ? LIVELY : SLOW;
  }

  /** The sleigh sets off now, with a few rockets. */
  show() {
    if (this.calm()) return;
    const time = now();
    this.touched = time;
    this.sleigh ??= { start: time, top: 9 };
    this.fireworksUntil = Date.now() + 2600;
    this.wake();
  }

  cheer() {
    if (!reducedMotion()) this.man.cheer(now());
    this.wake();
  }

  // MARK: Where things are

  private lay(frame: SceneFrame, time: number) {
    const root = this.root!;
    this.measuredAt = time;
    const box = root.getBoundingClientRect();
    const scale = box.width / frame.size.width || 1;
    const layout = root.querySelector(".n-expanded-layout");
    const zoom = layout ? zoomOf(layout) : 1;
    const page = root.querySelector(".n-page");
    const x = (left: number) => (left - box.left) / scale;
    const y = (top: number) => (top - box.top) / scale;
    const grounds: Ground[] = [floorOf(frame)];
    if (page) {
      if (time - this.cardsAt > MEASURED_EVERY) {
        this.cardsAt = time;
        this.cards = findCards(page, frame.size.width);
      }
      const bounds = boxOnScreen(page, zoom);
      const [top, bottom] = [y(bounds.top), y(bounds.top + bounds.height)];
      for (const card of this.cards) {
        if (!card.isConnected) continue;
        const place = boxOnScreen(card, zoom);
        const at = y(place.top);
        if (at > bottom || at < top - 8) continue;
        let id = this.ids.get(card);
        if (id === undefined) this.ids.set(card, (id = this.nextId++));
        const radius = (parseFloat(getComputedStyle(card).borderTopLeftRadius) || 0) * zoom;
        grounds.push({
          key: id,
          kind: "card",
          x: x(place.left),
          y: at,
          width: place.width / scale,
          height: place.height / scale,
          radius: Math.min(radius, place.height / scale / 2),
          alpha: Math.max(0, Math.min(1, (at - top + 6) / 6, (bottom - at) / 18)),
        });
      }
    }
    const row = root.querySelector(".n-row, .sp-row");
    const free = row ? freeRow(row, zoom) : null;
    this.clear = free && { left: x(free.left), right: x(free.right) };
    this.stand = free && page ? this.place(free, x, y, y(boxOnScreen(page, zoom).top)) : null;
    if (this.stand) {
      const from = this.stand.count >= DRESSED.tree ? 0 : SNOWMAN_BODY.column;
      const to = this.stand.presents ? SNOWMAN.columns : SNOWMAN_BODY.column + SNOWMAN_BODY.columns;
      const place = { x: this.stand.x + (from - 7) * CELL, y: this.stand.y, width: (to - from + 14) * CELL };
      const under = roomUnder(place, grounds);
      grounds.push({ key: "shelf", kind: "shelf", ...place, height: 0, radius: 0, alpha: 1, under });
      this.field.target = {
        x: this.stand.x + (SNOWMAN_BODY.column + 3) * CELL,
        y: this.stand.y - SNOWMAN_BODY.rows * CELL,
        width: (SNOWMAN_BODY.columns - 6) * CELL,
        height: SNOWMAN_BODY.rows * CELL,
      };
    } else this.field.target = null;
    this.field.lay(frame.size.width, frame.size.height, grounds);
  }

  /** The snowman at the right end of the row's free stretch, with as much of what he earned as fits. */
  private place(
    free: { left: number; right: number; bottom: number },
    x: (left: number) => number,
    y: (top: number) => number,
    pageTop: number,
  ) {
    const [left, right] = [x(free.left) + 14, x(free.right) - 12];
    const room = (right - left) / CELL;
    const ground = Math.min(pageTop, y(free.bottom) + 14);
    const { column, columns } = SNOWMAN_BODY;
    if (room < columns + 6 || ground < SNOWMAN_BODY.rows * CELL - 6) return null;
    // At Christmas the presents are there before any work is done, and matter more than the tree.
    const boxes = SNOWMAN.columns - column - columns;
    const presents =
      room < columns + boxes + 8 ? 0 : presentDays(new Date()) ? MOST_PRESENTS : presentsFor(this.finished);
    const end = presents ? SNOWMAN.columns : column + columns;
    const count = room < end + 8 ? Math.min(this.finished, DRESSED.tree - 1) : this.finished;
    return { x: Math.round(right - (end + 3) * CELL), y: Math.round(ground), count, presents, raised: 0 };
  }

  /** Cells the snow lifts the presents by: they sink one cell in. */
  private raised(stand: { x: number }): number {
    const snow = this.field.piles.get("shelf");
    if (!snow) return 0;
    const [first, last] = [presentAt(0), presentAt(1)];
    const from = columnAt(snow, stand.x + first.x * CELL);
    const under = snow.heights.subarray(Math.max(0, from), from + last.x + last.width - first.x);
    return under.length ? Math.max(0, Math.round(Math.min(...under)) - 1) : 0;
  }

  // MARK: Drawing

  private draw(time: number) {
    const canvas = this.canvas;
    const frame = this.frame?.();
    if (!canvas || !frame) return;
    const passed = this.last === 0 ? 0 : Math.min(0.1, time - this.last);
    this.last = time;
    const calm = this.calm();
    const { field } = this;
    const { width: w, height: h } = frame.size;
    if (w !== field.width || h !== field.height) this.changedAt = this.movedAt = time;
    const measured = time - this.measuredAt;
    if (time - this.changedAt < SETTLES || measured > (this.pointer ? MEASURED_NEAR : MEASURED_EVERY))
      this.lay(frame, time);
    if (this.first) {
      this.first = false;
      this.restoreFloor(time);
    }
    field.snowing = !calm && (time - this.touched < RESTS_AFTER || field.flakes.length === 0);
    field.flying = !reducedMotion();
    if (calm) field.flakes = [];
    else field.fill();
    // Slow frames are made up in two steps, so nothing jumps.
    for (let left = passed; left > 0; left -= 0.05) field.step(Math.min(0.05, left));

    const [width, height] = [Math.ceil(frame.size.width), Math.ceil(frame.size.height)];
    if (canvas.width !== width) canvas.width = width;
    if (canvas.height !== height) canvas.height = height;
    const context = canvas.getContext("2d");
    if (!context) return;
    context.clearRect(0, 0, width, height);
    if (!calm) this.paintSky(context, frame.size, time, passed);
    paintFlakes(context, field);
    context.drawImage(this.paintLying(width, height, time), 0, 0);
    paintClumps(context, field);
    if (field.ball) paintBall(context, field.ball);
  }

  private paintLying(width: number, height: number, time: number): HTMLCanvasElement {
    const { field, stand } = this;
    const lying = (this.lying ??= document.createElement("canvas"));
    let pose: SnowmanPose | null = null;
    if (stand) {
      stand.raised = this.raised(stand);
      const middle = stand.x + (SNOWMAN_BODY.column + SNOWMAN_BODY.columns / 2) * CELL;
      if (time - unwrapped.at > NEW_PRESENTS_AFTER) unwrapped = { boxes: 0, at: time };
      const still = reducedMotion();
      pose = {
        ...(still ? STILL_POSE : this.man.pose(time, this.pointer ? this.pointer.x - middle : null)),
        opened: unwrapped.boxes,
      };
    }
    const key = `${width} ${height} ${JSON.stringify([stand, pose])} ${[...field.piles.values()].map(pileKey).join()}`;
    if (key === this.lyingFor) return lying;
    this.lyingFor = key;
    // Setting its size clears it.
    lying.width = width;
    lying.height = height;
    const context = lying.getContext("2d");
    if (!context) return lying;
    if (stand && pose) paintSnowman(context, stand.x, stand.y, stand, pose);
    for (const pile of field.piles.values()) paintPile(context, pile);
    return lying;
  }

  private paintSky(context: CanvasRenderingContext2D, size: Size, time: number, passed: number) {
    if (this.sleigh === null && time > sleighDue && this.visits) {
      this.sleigh = { start: time, top: 8 + Math.random() * 14 };
      sleighDue = time + passLength(size.width) + nextPass(new Date(), Math.random());
    }
    if (this.sleigh) {
      const at = sleighAt(time - this.sleigh.start, size.width, this.sleigh.top);
      if (at) this.paintPass(context, size, at);
      else this.sleigh = null;
    }
    this.fireworks.step(passed, size.width, size.height, Date.now() < this.fireworksUntil);
    paintFireworks(context, this.fireworks);
  }

  /** The sleigh is only a shadow where it passes behind the row's words and buttons. */
  private paintPass(context: CanvasRenderingContext2D, size: Size, at: { x: number; y: number; frame: number }) {
    const left = Math.max(0, this.clear?.left ?? 0);
    const right = Math.max(left, Math.min(size.width, this.clear?.right ?? size.width));
    const through = (alpha: number, ...parts: [from: number, to: number][]) => {
      context.save();
      context.beginPath();
      for (const [from, to] of parts) context.rect(from, 0, to - from, size.height);
      context.clip();
      paintSleigh(context, at.x, at.y, at.frame, alpha);
      context.restore();
    };
    through(0.72, [left, right]);
    through(0.2, [0, left], [right, size.width]);
  }

  private restoreFloor(time: number) {
    const floor = this.field.piles.get("floor");
    if (!floor || !leftFloor) return;
    const grown = (time - leftFloor.at) * 0.03;
    for (let column = 0; column < floor.heights.length; column++) {
      const from = Math.floor((column / floor.heights.length) * leftFloor.heights.length);
      const kept = leftFloor.heights[from]!;
      const natural = floor.natural[column]!;
      floor.heights[column] = kept < natural ? Math.min(natural, kept + grown) : Math.max(natural, kept - grown);
    }
  }

  // MARK: The pointer

  private place2d(event: PointerEvent) {
    const box = this.root!.getBoundingClientRect();
    const scale = box.width / (this.frame?.().size.width ?? box.width) || 1;
    return { x: (event.clientX - box.left) / scale, y: (event.clientY - box.top) / scale };
  }

  private overMan(at: { x: number; y: number }) {
    const target = this.field.target;
    return (
      target !== null &&
      at.x > target.x - 4 &&
      at.x < target.x + target.width + 4 &&
      at.y > target.y &&
      at.y < target.y + target.height
    );
  }

  /** The closed present at a point, or -1. */
  private presentUnder(at: { x: number; y: number }): number {
    const { stand } = this;
    if (!stand) return -1;
    const top = stand.y - SNOWMAN.rows * CELL;
    // The one on top first.
    for (let i = stand.presents - 1; i >= 0; i--) {
      const box = presentAt(i, stand.raised);
      const [left, over] = [stand.x + box.x * CELL, top + box.y * CELL];
      const inside =
        at.x >= left - 2 && at.x <= left + box.width * CELL + 2 && at.y >= over && at.y <= over + box.height * CELL;
      if (inside && !(unwrapped.boxes & (1 << i))) return i;
    }
    return -1;
  }

  private unwrap(i: number) {
    unwrapped = { boxes: unwrapped.boxes | (1 << i), at: now() };
    const { x, y, raised } = this.stand!;
    const box = presentAt(i, raised);
    if (!this.calm()) this.fireworks.pop(x + (box.x + box.width / 2) * CELL, y - (SNOWMAN.rows - box.y) * CELL + CELL);
  }

  private readonly move = (event: PointerEvent) => {
    const at = this.place2d(event);
    const before = this.pointer;
    this.pointer = at;
    this.touched = now();
    this.moves.push({ ...at, at: this.touched });
    while (this.moves.length > 2 && this.touched - this.moves[0]!.at > 0.09) this.moves.shift();
    if (this.field.ball?.held) this.field.drag(at.x, at.y);
    else if (before) this.field.brush(at.x, at.y, at.x - before.x, at.y - before.y);
    const tip = this.tips && this.overMan(at) ? S.snowmanTip(this.finished) : "";
    if (this.root!.title !== tip) this.root!.title = tip;
    this.wake();
  };

  private readonly press = (event: PointerEvent) => {
    if (event.button !== 0) return;
    const at = this.place2d(event);
    this.touched = this.changedAt = now();
    this.pointer = at;
    this.moves = [{ ...at, at: this.touched }];
    const target = event.target instanceof Element ? event.target : null;
    const free = !onControl(target, this.root!);
    const present = free ? this.presentUnder(at) : -1;
    if (present >= 0) this.unwrap(present);
    else if (free && this.overMan(at)) this.man.poke(now());
    else {
      const card = this.cards.find((item) => target && item.contains(target));
      if (card) this.field.shake(this.ids.get(card) ?? -1);
      else if (target && free) {
        this.field.grab(at.x, at.y);
        if (this.field.ball) {
          this.pressed = event.pointerId;
          this.root!.classList.add("fx-rolling");
          this.root!.setPointerCapture?.(event.pointerId);
        }
      }
    }
    this.wake();
  };

  private readonly letGo = (event: PointerEvent) => {
    if (this.pressed !== event.pointerId) return;
    this.pressed = null;
    this.root!.classList.remove("fx-rolling");
    const [first, last] = [this.moves[0], this.moves[this.moves.length - 1]];
    const took = first && last ? last.at - first.at : 0;
    const still = !last || now() - last.at > 0.12 || took < 0.004;
    if (still) this.field.release(0, 0);
    else this.field.release((last!.x - first!.x) / took, (last!.y - first!.y) / took);
    this.wake();
  };

  private readonly leave = (event: PointerEvent) => {
    this.pointer = null;
    if (this.pressed !== null && !this.root!.hasPointerCapture?.(event.pointerId)) this.letGo(event);
    if (this.root!.title) this.root!.title = "";
  };
}

export function SceneCanvas(props: SceneProps) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const engine = useRef<SceneEngine | null>(null);
  engine.current ??= new SceneEngine();
  const latest = useRef<SceneFrame>(props);
  latest.current = props;
  const { picture } = props;
  const today = useFestive((s) => s.finished);
  const finished = picture?.finished ?? today;
  const visits = useFestive((s) => s.visits);
  const sweep = useFestive((s) => s.sweep);
  const fireworksUntil = useFestive((s) => s.fireworksUntil);

  engine.current.finished = finished;
  engine.current.visits = picture?.visits ?? visits;
  engine.current.tips = !picture;

  useLayoutEffect(
    () => engine.current!.attach(canvas.current!, canvas.current!.parentElement!, () => latest.current),
    [],
  );

  useEffect(() => {
    engine.current!.fireworksUntil = fireworksUntil;
    engine.current!.wake();
  }, [fireworksUntil]);

  useEffect(() => {
    engine.current!.changed();
  }, [props.size.width, props.size.height, finished]);

  const shows = picture?.shows ?? 0;
  useEffect(() => {
    if (shows > 0) engine.current!.show();
  }, [shows]);

  useEffect(() => {
    if (sweep !== null && now() - sweep < 1) engine.current!.cheer();
  }, [sweep]);

  return <canvas ref={canvas} className="fx-scene" aria-hidden />;
}

/** The scene, when snow is on. The first child of what it lies behind. */
export function SnowScene(props: SceneFrame) {
  const snow = useFestive((s) => s.snow);
  return snow ? <SceneCanvas {...props} /> : null;
}
