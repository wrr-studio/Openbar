// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The island's sizes and outlines on a display without a camera cutout,
// ported from NotchGeometry / NotchLayout (NotchSupport.swift) and NotchShape
// (NotchView.swift). One point here is one CSS pixel (one DIP on Windows).
// See windows/docs/spec/01-shell.md §1 for every formula and its source line.

import type { Size } from "./motion";
import type { Corners } from "../shared/bridge";
import { type HangingOutline, hangingBand, placeCompanion, wingRoom } from "../mascot/fit";

export type Silhouette = "notch" | "capsule";
export type LayoutPreset = "compact" | "spacious" | "custom";

/** Bézier constant for a quarter circle. */
const K = 0.55228475;
const SHOULDER = 14;
/** The simulated camera on a display without one: 180 · 24 / 32. */
const SIMULATED_CAMERA = 135;
const MINIMUM_WING = 44;
const QUICK_ACCESS_GUTTER = 72;
const HORIZONTAL_INSET = 28;
const BOTTOM_INSET = 16;
const HEADER_ROW = 36;

export const surfaceRadius = (h: number) => Math.min(28, h * 0.34);
export const shoulder = (h: number) => Math.min(SHOULDER, h * 0.19);
export const capsuleRadius = (h: number) => Math.min(Math.max(0, h) / 2, 28);

export interface GeometryInput {
  /** The display, in DIPs. */
  screen: Size;
  devicePixelRatio: number;
  silhouette: Silhouette;
  layout: LayoutPreset;
  customWidth?: number;
  customHeight?: number;
  notchWidth?: number;
  notchHeight?: number;
  roundness?: number;
  shoulderWidth?: number;
  shoulderHeight?: number;
  /** Capsule fit: width −40…40, height −4…4, drop 0…20. */
  capsuleFit?: { width: number; height: number; drop: number };
  /** Height of the bar the island sits in (the Windows menu bar imitation). */
  barHeight?: number;
}

export interface Geometry {
  input: GeometryInput;
  screen: Size;
  silhouette: Silhouette;
  /** Capsule only: how far the capsule floats below the top edge. */
  floatingGap: number | null;
  floatingDrop: number;
  cameraWidth: number;
  stripHeight: number;
  menuBarHeight: number;
  /** Where content may start below the strip. */
  safeContentTop: number;
  /** Free room either side of the camera in an empty bar. */
  compactSideRoom: number;
  /**
   * A notch on a side edge (`edgeLayoutGeometry`): laid out as
   * a capsule flush with the edge, with no camera beside its content, at the
   * notch's own thickness and length, its ends clear of the notch's ears.
   */
  edgeNotch?: boolean;
}

export function makeGeometry(input: GeometryInput): Geometry {
  const bar = input.barHeight ?? 24;
  const edge = Math.min(1, Math.max(0, 1 / input.devicePixelRatio));
  const fit = input.capsuleFit ?? { width: 0, height: 0, drop: 0 };
  const capsule = input.silhouette === "capsule";
  const gap = capsule ? Math.min(2, Math.max(0, Math.floor((bar - 20) / 2))) : null;
  const strip =
    gap !== null
      ? Math.max(bar - edge + fit.height, 2 * gap + 12)
      : Math.min(64, Math.max(20, input.notchHeight ?? bar));
  const camera = Math.min(
    gap !== null
      ? Math.round((180 * bar) / 32 + fit.width)
      : Math.min(400, Math.max(100, input.notchWidth ?? SIMULATED_CAMERA)),
    input.screen.width * 0.7,
  );
  return {
    input,
    screen: input.screen,
    silhouette: input.silhouette,
    floatingGap: gap,
    floatingDrop: gap !== null ? fit.drop : 0,
    cameraWidth: camera,
    stripHeight: strip,
    menuBarHeight: Math.max(strip, bar),
    safeContentTop: gap !== null ? BOTTOM_INSET : strip + 10,
    compactSideRoom: (input.screen.width - camera) / 2 - 8,
  };
}

/**
 * The geometry content is laid out with on `edge`. At the top it is the
 * chosen silhouette's. A notch on the bottom edge is the top's notch turned
 * over, the same width and height with the same settings. On a side edge
 * there is no camera beside the content, so it lays out as a capsule; a notch
 * keeps Notch fit's thickness and length, sits flush against its edge and
 * keeps its content between its ears.
 */
export function edgeLayoutGeometry(input: GeometryInput, edge: Edge): Geometry {
  if (edge === "top" || (edge === "bottom" && input.silhouette === "notch")) return makeGeometry(input);
  const side = edge === "left" || edge === "right";
  if (input.silhouette !== "notch") {
    const capsule = makeGeometry({ ...input, silhouette: "capsule" });
    if (!side) return capsule;
    // Standing on a side edge a capsule is as thick as a side strip must be; its float stays.
    const gap = capsule.floatingGap ?? 0;
    const heightOffset = input.capsuleFit?.height ?? 0;
    const base = makeGeometry({ ...input, silhouette: "capsule", capsuleFit: undefined });
    const thickness = sideThickness(base.stripHeight - 2 * gap, input.devicePixelRatio);
    return { ...capsule, stripHeight: Math.min(SIDE_MAX_THICKNESS, thickness + heightOffset) + 2 * gap };
  }
  const notch = makeGeometry(input);
  const capsule = makeGeometry({ ...input, silhouette: "capsule" });
  return {
    ...capsule,
    floatingGap: 0,
    floatingDrop: 0,
    cameraWidth: notch.cameraWidth,
    stripHeight: side ? sideThickness(notch.stripHeight, input.devicePixelRatio) : notch.stripHeight,
    menuBarHeight: notch.menuBarHeight,
    compactSideRoom: notch.compactSideRoom,
    edgeNotch: true,
  };
}

// MARK: Side edges

/** Room a side strip keeps across, between its silhouette and what it shows, on each side. */
export const SIDE_ACROSS = 6;
/** The sprite columns a side strip is made thick enough for: a figure with its arms out. A
 * figure holding something wider draws a step smaller rather than touch the outline. */
export const SIDE_FIGURE_COLUMNS = 20;
/** The most a side strip may be thick, as Notch fit's height at the top. */
export const SIDE_MAX_THICKNESS = 64;

/** Device pixels per sprite pixel on a side strip: whole device pixels, a figure's body about 24 px wide. */
export const sideFigurePixel = (devicePixelRatio: number) =>
  Math.max(1, Math.round((24 * Math.max(1, devicePixelRatio)) / 17));

/**
 * How thick a strip standing on a side edge is (its body, without a capsule's
 * float): Notch fit's thickness, but never too thin for a figure with even
 * room on both sides, whatever the display's scale; at most 64.
 */
export function sideThickness(base: number, devicePixelRatio: number): number {
  const dpr = Math.max(1, devicePixelRatio);
  const least = Math.ceil((SIDE_FIGURE_COLUMNS * sideFigurePixel(dpr)) / dpr) + 2 * SIDE_ACROSS;
  return Math.min(SIDE_MAX_THICKNESS, Math.max(least, Math.round(base)));
}

/** The body of an upright strip in its own box: across from the screen edge, along from its ends. */
export interface SideBody {
  /** The body's thickness across, and where it starts across from the screen edge. */
  thickness: number;
  start: number;
  /** Where the body starts along at each end: an edge notch's ears, a capsule's shoulders. */
  ends: number;
  /** Rounding of the body's corners away from the screen, and on the screen's side. */
  farRadius: number;
  edgeRadius: number;
}

/** The body of a strip of `size` (upright: width across, height along) standing on a side edge. */
export function sideBody(geometry: Geometry, size: Size): SideBody {
  return sideBodyAt(geometry, Math.max(size.width, size.height), Math.min(size.width, size.height));
}

/** The body of an island `along` long and `across` deep standing on a side edge, whichever is longer. */
export function sideBodyAt(geometry: Geometry, along: number, across: number): SideBody {
  if (geometry.edgeNotch) {
    const { s, b } = notchMetrics(along, across, geometry.input);
    return { thickness: across, start: 0, ends: s, farRadius: b, edgeRadius: 0 };
  }
  const body = capsuleBody(along, across, geometry.floatingGap ?? 0);
  const c = Math.min(
    capsuleRadius(body.height) * factor(geometry.input.roundness, 200),
    body.height / 2,
    body.width / 2,
  );
  return { thickness: body.height, start: body.y, ends: body.x, farRadius: c, edgeRadius: c };
}

/**
 * How far along from the body's end a box `width` wide, centred across the
 * body, must start to keep SIDE_ACROSS from a corner rounded by `radius`.
 */
function cornerRoom(body: SideBody, width: number, radius: number): number {
  const r = Math.max(0, radius - SIDE_ACROSS);
  const reach = width / 2 - (body.thickness / 2 - SIDE_ACROSS - r);
  if (reach <= 0 || r <= 0) return SIDE_ACROSS;
  return SIDE_ACROSS + r - Math.sqrt(Math.max(0, r * r - Math.min(r, reach) ** 2));
}

/**
 * How far along from the body's end a box `inset` from one of its sides
 * across starts, to keep `margin` inside that side's corner rounded by
 * `radius`. A box closer than `margin` to that side waits out the whole corner.
 */
export function sideEndRoom(inset: number, radius: number, margin: number): number {
  const r = Math.max(0, radius);
  if (r <= margin || inset >= r) return margin;
  const reach = r - margin;
  const across = r - inset;
  if (across >= reach) return r;
  return Math.max(margin, r - Math.sqrt(reach * reach - across * across));
}

/** The chooser beside a strip on a side edge (Mac: NotchSidePickerLayout). */
export const SIDE_PICKER = {
  choiceHeight: 36,
  choiceGap: 10,
  /** Between the strip and the choices. */
  spacing: 10,
  /** From the choices to the outline: its far side and, along, its ends. */
  farPad: 14,
  /** The least room kept from a rounded corner's curve. */
  cornerMargin: 12,
  /** Inside a choice: the name's room from its ends, the icon and the gap after it. */
  rowInset: 10,
  icon: 14,
  iconGap: 6,
  minChoice: 116,
  maxChoice: 220,
} as const;

export interface SidePickerLayout {
  /** On screen: across the edge, along it. */
  size: Size;
  choiceWidth: number;
  /** From the screen edge to the choices' near side. */
  choicesFromEdge: number;
  menuHeight: number;
}

/**
 * The strip stays against the edge where it stood; the choices stand beside
 * it, as wide as the longest name (`labelWidth`) needs, `farPad` from the
 * outline's far side and, along, past its ends and rounded corners.
 */
export function sidePickerLayout(geometry: Geometry, strip: Size, count: number, labelWidth: number): SidePickerLayout {
  const P = SIDE_PICKER;
  const choiceWidth = Math.min(
    P.maxChoice,
    Math.max(P.minChoice, Math.ceil(P.rowInset * 2 + P.icon + P.iconGap + labelWidth)),
  );
  const n = Math.max(1, count);
  const menuHeight = n * P.choiceHeight + (n - 1) * P.choiceGap;
  const across = Math.ceil(strip.width + P.spacing + choiceWidth + P.farPad + (geometry.floatingGap ?? 0));
  // The ends and corners stay the same at any length past both rounded ends.
  const body = sideBodyAt(geometry, Math.max(1000, strip.height), across);
  const far = body.start + body.thickness;
  const menuRoom =
    body.ends +
    Math.max(P.farPad, sideEndRoom(far - (strip.width + P.spacing + choiceWidth), body.farRadius, P.cornerMargin));
  // What the strip shows keeps its own room from its ends; the deeper shape's corner by the edge may ask for more.
  const frame = sideFrame(geometry, strip);
  const near = (strip.width - frame.inner) / 2;
  const stripRoom = body.ends + sideEndRoom(near - body.start, body.edgeRadius, SIDE_ACROSS);
  const height = Math.ceil(Math.max(strip.height + 2 * Math.max(0, stripRoom - frame.end), menuHeight + 2 * menuRoom));
  return { size: { width: across, height }, choiceWidth, choicesFromEdge: strip.width + P.spacing, menuHeight };
}

/** How a side strip lays out what it shows. */
export interface SideFrame {
  body: SideBody;
  /** The widest thing it may show across, keeping SIDE_ACROSS on both sides. */
  inner: number;
  /** From each end of the strip to where its content starts, clear of ears and rounded corners. */
  end: number;
  /** Between items along the strip. */
  gap: number;
  /** The size of readings. */
  text: number;
  /** CSS px per sprite pixel for figures, in whole device pixels. */
  pixel: number;
}

export function sideFrame(geometry: Geometry, size: Size): SideFrame {
  const body = sideBody(geometry, size);
  const inner = Math.max(0, body.thickness - 2 * SIDE_ACROSS);
  const dpr = Math.max(1, geometry.input.devicePixelRatio);
  // As many whole device pixels as fit the figure's columns in; a thicker strip grows its figures.
  const devicePixels = Math.max(1, Math.floor((inner * dpr) / SIDE_FIGURE_COLUMNS));
  const round = Math.max(cornerRoom(body, inner, body.farRadius), cornerRoom(body, inner, body.edgeRadius));
  return {
    body,
    inner,
    end: Math.ceil(body.ends + Math.max(round, Math.round(body.thickness * 0.22))),
    gap: Math.max(5, Math.round(body.thickness * 0.14)),
    text: Math.round(Math.min(15, Math.max(11, body.thickness * 0.3))),
    pixel: devicePixels / dpr,
  };
}

/**
 * An upright strip: as thick as the geometry's strip, as long as
 * `contentLength` with room at both ends, and never shorter than the resting
 * island, so Notch fit's width (or Capsule fit's) sets its length as at the
 * top; what it shows stays in its middle.
 */
export function sideStripSize(geometry: Geometry, contentLength: number): Size {
  const thickness = geometry.stripHeight;
  // The ends stop growing past a short strip's length; measure them on a long one.
  const frame = sideFrame(geometry, { width: thickness, height: 1000 });
  const least = Math.max(Math.round(thickness * 1.4), Math.round(restingSize(geometry).width));
  return { width: thickness, height: Math.max(least, Math.ceil(contentLength + 2 * frame.end)) };
}

/**
 * How far a closed strip's content keeps in from each end along the edge:
 * an edge notch's ears take that much of its length (Notch fit's extension
 * length); nothing on other shapes, whose content pads itself.
 */
export function stripEnds(geometry: Geometry): number {
  return geometry.edgeNotch ? notchMetrics(Number.MAX_SAFE_INTEGER, geometry.stripHeight, geometry.input).s : 0;
}

/** Room at each end of an upright strip between its outline and what it shows; thicker strips keep more. */
export const portraitEnd = (thickness: number) => Math.round(Math.min(24, Math.max(12, thickness * 0.55)));

/** The counts' and readings' size on an upright strip, growing with its thickness. */
export const portraitTextSize = (thickness: number) => Math.round(Math.min(15, Math.max(12, thickness * 0.45)));

// MARK: Outlines

/** SVG path of the hanging island ("notch"), top edge spanning the ears. */
type Contour = Pick<GeometryInput, "roundness" | "shoulderWidth" | "shoulderHeight">;
const factor = (value = 100, max = 300) => Math.min(max, Math.max(0, value)) / 100;

/** Shared by drawing, hit testing and content insets. */
export function notchMetrics(width: number, height: number, contour: Contour = {}) {
  const w = Math.max(0, width);
  const h = Math.max(0, height);
  const s = Math.min(shoulder(h) * factor(contour.shoulderWidth), w / 2);
  const rise = Math.min(shoulder(h) * factor(contour.shoulderHeight), h / 2);
  const b = Math.max(0, Math.min(surfaceRadius(h) * factor(contour.roundness, 200), h / 2, (w - s * 2) / 2));
  return { s, rise, b };
}

export function notchPath(width: number, height: number, contour: Contour = {}): string {
  const w = Math.max(0, width);
  const h = Math.max(0, height);
  const { s, rise, b } = notchMetrics(w, h, contour);
  const t = 1 - K;
  return [
    `M0 0`,
    `L${w} 0`,
    `C${w - s * K} 0 ${w - s} ${rise * t} ${w - s} ${rise}`,
    `L${w - s} ${h - b}`,
    `C${w - s} ${h - b * t} ${w - s - b * t} ${h} ${w - s - b} ${h}`,
    `L${s + b} ${h}`,
    `C${s + b * t} ${h} ${s} ${h - b * t} ${s} ${h - b}`,
    `L${s} ${rise}`,
    `C${s} ${rise * t} ${s * K} 0 0 0`,
    `Z`,
  ].join(" ");
}

export interface Rect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** The capsule inside a surface: `gap` in from top and bottom, shoulders in from the sides. */
export function capsuleBody(width: number, height: number, gap: number): Rect {
  const w = Math.max(0, width);
  const h = Math.max(0, height);
  const side = Math.min(shoulder(h), h > w ? w / 8 : w / 2);
  const inset = Math.min(Math.max(0, gap), h / 2);
  return { x: side, y: inset, width: w - side * 2, height: h - inset * 2 };
}

/** SVG path of the floating capsule; every size keeps the same elements so frames blend. */
export function capsulePath(width: number, height: number, gap: number, roundness = 100): string {
  const body = capsuleBody(width, height, gap);
  const c = Math.min(capsuleRadius(body.height) * factor(roundness, 200), body.height / 2, body.width / 2);
  const hd = c * (1 - K);
  const l = body.x;
  const r = body.x + body.width;
  const t = body.y;
  const b = body.y + body.height;
  return [
    `M${l + c} ${t}`,
    `L${r - c} ${t}`,
    `C${r - hd} ${t} ${r} ${t + hd} ${r} ${t + c}`,
    `L${r} ${b - c}`,
    `C${r} ${b - hd} ${r - hd} ${b} ${r - c} ${b}`,
    `L${l + c} ${b}`,
    `C${l + hd} ${b} ${l} ${b - hd} ${l} ${b - c}`,
    `L${l} ${t + c}`,
    `C${l} ${t + hd} ${l + hd} ${t} ${l + c} ${t}`,
    `Z`,
  ].join(" ");
}

export function islandPath(geometry: Geometry, size: Size): string {
  return geometry.floatingGap !== null
    ? capsulePath(size.width, size.height, geometry.floatingGap, geometry.input.roundness)
    : notchPath(size.width, size.height, geometry.input);
}

/** The screen edge the island hangs from. */
export type Edge = "top" | "bottom" | "left" | "right";

/** A size as seen from its edge: `width` runs along the edge, `height` away from it. */
export function edgeLocal(size: Size, edge: Edge): Size {
  return edge === "left" || edge === "right" ? { width: size.height, height: size.width } : size;
}

/** A point of the top-edge drawing of a shape of screen `size`, turned onto `edge`. */
export function fromEdge(x: number, y: number, size: Size, edge: Edge): [number, number] {
  switch (edge) {
    case "top":
      return [x, y];
    case "bottom":
      return [x, size.height - y];
    case "left":
      return [y, x];
    case "right":
      return [size.width - y, x];
  }
}

/**
 * The drawing geometry of an island on `edge`: a notch stays a notch on every
 * edge (flat against it, ears at its ends), a capsule stays a floating pill.
 */
export function outlineGeometry(geometry: Geometry, silhouette: Silhouette): Geometry {
  if (geometry.silhouette === silhouette) return geometry;
  return {
    ...geometry,
    silhouette,
    floatingGap: silhouette === "notch" ? null : (geometry.floatingGap ?? 2),
  };
}

/** `islandPath` drawn as if the edge were the top, then turned onto `edge`. */
export function edgePath(geometry: Geometry, size: Size, edge: Edge = "top"): string {
  const d = islandPath(geometry, edgeLocal(size, edge));
  if (edge === "top") return d;
  return d.replace(/(-?\d*\.?\d+(?:e-?\d+)?) (-?\d*\.?\d+(?:e-?\d+)?)/g, (_, x, y) => {
    const [sx, sy] = fromEdge(Number(x), Number(y), size, edge);
    return `${sx} ${sy}`;
  });
}

/** How far the outline's ends sit in from the panel's ends along its edge. */
export function alongInset(geometry: Geometry, size: Size, edge: Edge): number {
  const local = edgeLocal(size, edge);
  if (geometry.floatingGap !== null) return capsuleBody(local.width, local.height, geometry.floatingGap).x;
  return notchMetrics(local.width, local.height, geometry.input).s;
}

export interface HitShape {
  /** Where the pointer is answered. */
  rect: Rect;
  topRadius: number;
  bottomRadius: number;
  /**
   * What is painted: a capsule's body without the strip above it that only the pointer reaches.
   * On a side edge `corners` says how each corner is rounded, which a window cut to the drawing
   * (X11) follows, so it never shows the square corners of what was drawn before.
   */
  painted: { rect: Rect; topRadius: number; bottomRadius: number; corners?: Corners };
  /** A notch flares out of the top corners of its rect, `width` out and `rise` down (`notchPath`'s ears). */
  ears?: { width: number; rise: number };
}

/**
 * The area that takes the pointer, as rounded rects for the pointer watcher:
 * the visible body plus, for a capsule, the strip above it up to the screen
 * edge, so a pointer pushed against the top still hits the island. `painted`
 * is what is on screen, which a window cut to the drawing (X11) follows.
 */
export function hitShape(geometry: Geometry, size: Size): HitShape {
  if (geometry.floatingGap !== null) {
    const body = capsuleBody(size.width, size.height, geometry.floatingGap);
    const c = Math.min(
      capsuleRadius(body.height) * factor(geometry.input.roundness, 200),
      body.height / 2,
      body.width / 2,
    );
    return {
      rect: { x: body.x, y: 0, width: body.width, height: body.y + body.height },
      topRadius: 0,
      bottomRadius: c,
      painted: { rect: body, topRadius: c, bottomRadius: c },
    };
  }
  const { s, rise, b } = notchMetrics(size.width, size.height, geometry.input);
  const rect = { x: s, y: 0, width: Math.max(0, size.width - s * 2), height: size.height };
  return {
    rect,
    topRadius: 0,
    bottomRadius: b,
    painted: { rect, topRadius: 0, bottomRadius: b },
    ...(s > 0 && rise > 0 ? { ears: { width: s, rise } } : {}),
  };
}

/**
 * `hitShape` turned onto `edge`. A rect only rounds its top and bottom corners,
 * so on a side edge the corners stay square: a few pixels of extra reach. What is
 * painted there says each corner's radius instead.
 */
export function edgeHitShape(geometry: Geometry, size: Size, edge: Edge = "top"): HitShape {
  const local = hitShape(geometry, edgeLocal(size, edge));
  if (edge === "top") return local;
  const turn = (rect: Rect): Rect => {
    switch (edge) {
      case "bottom":
        return { ...rect, y: size.height - rect.y - rect.height };
      case "left":
        return { x: rect.y, y: rect.x, width: rect.height, height: rect.width };
      default:
        return { x: size.width - rect.y - rect.height, y: rect.x, width: rect.height, height: rect.width };
    }
  };
  const radii = (top: number, bottom: number) =>
    edge === "bottom" ? { topRadius: bottom, bottomRadius: top } : { topRadius: 0, bottomRadius: 0 };
  // The local top (against the edge) and bottom (away from it), turned onto the side.
  const sides = (top: number, bottom: number): Corners =>
    edge === "left"
      ? { topLeft: top, bottomLeft: top, topRight: bottom, bottomRight: bottom }
      : { topLeft: bottom, bottomLeft: bottom, topRight: top, bottomRight: top };
  return {
    rect: turn(local.rect),
    ...radii(local.topRadius, local.bottomRadius),
    painted: {
      rect: turn(local.painted.rect),
      ...radii(local.painted.topRadius, local.painted.bottomRadius),
      ...(edge === "bottom" ? {} : { corners: sides(local.painted.topRadius, local.painted.bottomRadius) }),
    },
  };
}

/**
 * How far in from either end a row of an island of `size` keeps clear of its
 * outline: past a notch's ears or a capsule's shoulders, and `gap` from the
 * rounded corners it reaches. The row lies `from` to `to` deep, counted from
 * the screen edge the island is on; `radius` rounds the row's own corners.
 */
export function rowInset(geometry: Geometry, size: Size, row: { from: number; to: number }, gap: number, radius = 0) {
  const body = geometry.floatingGap !== null ? capsuleBody(size.width, size.height, geometry.floatingGap) : null;
  const notch = notchMetrics(size.width, size.height, geometry.input);
  const side = body?.x ?? notch.s;
  const corner =
    (body
      ? Math.min(capsuleRadius(body.height) * factor(geometry.input.roundness, 200), body.height / 2, body.width / 2)
      : notch.b) - radius;
  // A notch is rounded away from the edge only, a capsule on both sides.
  const far = (body ? body.y + body.height : size.height) - row.to;
  const drop = corner - (body ? Math.min(far, row.from - body.y) : far);
  const reach = corner - gap;
  if (reach <= 0 || drop <= 0) return side + gap;
  return Math.max(side + gap, side + corner - (reach > drop ? Math.sqrt(reach * reach - drop * drop) : 0));
}

/** Keep content inside the chosen contour, including its bottom corners. */
export function contentInsets(geometry: Geometry, size: Size) {
  const body = geometry.floatingGap !== null ? capsuleBody(size.width, size.height, geometry.floatingGap) : null;
  const notch = notchMetrics(size.width, size.height, geometry.input);
  const corner = body
    ? Math.min(capsuleRadius(body.height) * factor(geometry.input.roundness, 200), body.height / 2, body.width / 2)
    : notch.b;
  const side = body?.x ?? notch.s;
  return {
    horizontal: Math.min(size.width / 2, Math.max(HORIZONTAL_INSET, side + Math.max(12, corner / 2))),
    bottom: Math.max(BOTTOM_INSET, (geometry.floatingGap ?? 0) + corner / 2),
  };
}

// MARK: Sizes

/** The closed island with nothing to show. */
export function restingSize(geometry: Geometry, showsIdleContent = false): Size {
  const strip = geometry.stripHeight;
  if (geometry.floatingGap !== null && !geometry.edgeNotch) {
    const body = strip - 2 * geometry.floatingGap;
    const fitWidth = geometry.input.capsuleFit?.width ?? 0;
    const width = Math.min(
      geometry.cameraWidth,
      Math.round(Math.max(5 * body + fitWidth, 2 * body) + 2 * shoulder(strip)),
    );
    return { width, height: strip };
  }
  const wing = showsIdleContent ? restingWingWidth(geometry) : 0;
  return { width: Math.min(geometry.screen.width - 24, geometry.cameraWidth + 2 * wing), height: strip };
}

/** The hanging island `wing` wide either side of its camera, as the companion sees it. */
export function hangingOutline(geometry: Geometry, wing: number): HangingOutline {
  const width = geometry.cameraWidth + 2 * wing;
  const { s, rise, b } = notchMetrics(width, geometry.stripHeight, geometry.input);
  return { width, height: geometry.stripHeight, s, rise, b };
}

/**
 * Whether the companion stands in a wing `wing` wide on either side at full
 * size, its sign beside it, clear of the ear, the rounded corner, the camera
 * and the screen's edge.
 */
function companionFitsWing(geometry: Geometry, wing: number): boolean {
  const outline = hangingOutline(geometry, wing);
  const band = hangingBand(geometry.stripHeight);
  const devicePixelRatio = geometry.input.devicePixelRatio;
  // As large as the strip's height lets it stand, with all the room in the world across.
  const full = placeCompanion({ band, room: () => [-1e6, 1e6], devicePixelRatio, signSide: -1 })?.cell ?? Infinity;
  return (["left", "right"] as const).every((side) => {
    const place = placeCompanion({
      band,
      room: wingRoom(outline, geometry.cameraWidth, side),
      devicePixelRatio,
      signSide: side === "left" ? -1 : 1,
    });
    return place !== null && place.signSide !== 0 && place.cell >= full - 1e-9;
  });
}

const wings = new Map<string, number>();

/**
 * The wing beside the camera the closed island opens for what rests there:
 * as wide as the companion needs to stand there at full size with its sign,
 * clear of the ear, the rounded corner and the camera, and never narrower
 * than a battery or a cover needs. None when the display has no room.
 */
export function restingWingWidth(geometry: Geometry): number {
  if (geometry.compactSideRoom < MINIMUM_WING) return 0;
  if (geometry.floatingGap !== null) return MINIMUM_WING;
  const input = geometry.input;
  const key = [
    geometry.stripHeight,
    geometry.cameraWidth,
    geometry.compactSideRoom,
    input.devicePixelRatio,
    input.roundness,
    input.shoulderWidth,
    input.shoulderHeight,
  ].join(",");
  let wing = wings.get(key);
  if (wing === undefined) {
    wing = MINIMUM_WING;
    while (wing < geometry.compactSideRoom && !companionFitsWing(geometry, wing)) wing++;
    wing = Math.min(wing, geometry.compactSideRoom);
    if (wings.size > 64) wings.clear();
    wings.set(key, wing);
  }
  return wing;
}

/** A subtle, proportional hover response; choices remain a click action. */
export function hoverPulse(geometry: Geometry, closed: Size): Size {
  const scale = Math.max(1, Math.min(1.03, (geometry.screen.width - 24) / closed.width));
  return {
    width: closed.width * scale,
    height: closed.height * scale,
  };
}

export function peekSize(geometry: Geometry): Size {
  return {
    width: Math.min(geometry.screen.width - 24, Math.max(geometry.cameraWidth + 110, 340)),
    height: geometry.safeContentTop + 52,
  };
}

export function preferredWidth(geometry: Geometry): number {
  switch (geometry.input.layout) {
    case "compact":
      return 480;
    case "spacious":
      return 560;
    case "custom":
      return geometry.input.customWidth ?? 440;
  }
}

/** Width of the open island; `natural` is a page's own width (music 344, timer 344, controls). */
export function expandedWidth(geometry: Geometry, opts: { natural?: number; enlarged?: boolean } = {}): number {
  const limit = geometry.screen.width - 24 - 2 * QUICK_ACCESS_GUTTER;
  const min = geometry.cameraWidth + 36;
  if (opts.enlarged) {
    return Math.min(Math.max(Math.min(1180, 0.66 * geometry.screen.width), min), limit);
  }
  const chosen = preferredWidth(geometry);
  const preferred =
    geometry.input.layout !== "custom" && opts.natural !== undefined ? Math.min(chosen, opts.natural + 56) : chosen;
  return Math.min(Math.max(preferred, min), limit);
}

export interface HeaderMetrics {
  headerTopInset: number;
  headerRowHeight: number;
  pageTopInset: number;
  headerChromeHeight: number;
}

export function headerMetrics(geometry: Geometry, hasRow: boolean): HeaderMetrics {
  const row = hasRow ? HEADER_ROW : 0;
  const top = row === 0 ? 16 : geometry.floatingGap !== null ? 16 - (HEADER_ROW - 28) / 2 : 0;
  const pageTop = row > 0 ? top + row + 12 : top;
  return {
    headerTopInset: top,
    headerRowHeight: row,
    pageTopInset: pageTop,
    headerChromeHeight: pageTop - top + 16,
  };
}

export function contentBudget(geometry: Geometry, hasRow: boolean): number {
  switch (geometry.input.layout) {
    case "compact":
      return 180;
    case "spacious":
      return 264;
    case "custom": {
      const h = headerMetrics(geometry, hasRow);
      return (geometry.input.customHeight ?? 480) - h.headerTopInset - h.headerChromeHeight;
    }
  }
}

/**
 * Height of the open island for a page whose content is `content` tall (or
 * the preset's budget when omitted), capped to the display.
 */
export function expandedHeight(
  geometry: Geometry,
  opts: { hasRow: boolean; content?: number; enlarged?: boolean; bottomBubbles?: boolean; fitWidth?: number },
): number {
  const cap = geometry.screen.height - 48 - (opts.bottomBubbles ? QUICK_ACCESS_GUTTER : 0);
  if (opts.enlarged) return Math.min(0.8 * geometry.screen.height, geometry.screen.height - 48 - 72);
  const h = headerMetrics(geometry, opts.hasRow);
  let height = h.headerTopInset + h.headerChromeHeight + (opts.content ?? contentBudget(geometry, opts.hasRow));
  if (geometry.input.layout === "custom") height = geometry.input.customHeight ?? 480;
  else if (opts.fitWidth && opts.content !== undefined) {
    const width = expandedWidth(geometry, { natural: opts.fitWidth });
    // Match the same proportional width fit as Expanded; otherwise a narrow
    // page gets a full unscaled height and a large empty area below it.
    for (let step = 0; step < 4; step++) {
      const insets = contentInsets(geometry, { width, height });
      const scale = Math.max(0, Math.min(1, (width - 2 * insets.horizontal) / opts.fitWidth));
      height = h.headerTopInset + (h.pageTopInset - h.headerTopInset + opts.content) * scale + insets.bottom;
    }
  }
  return Math.min(height, cap);
}

/** Fit a complete logical layout without stretching either axis or its children. */
export function fitContent(available: Size, content: Size) {
  const scale = Math.max(0, Math.min(available.width / content.width, available.height / content.height));
  return {
    scale,
    x: (available.width - content.width * scale) / 2,
    y: (available.height - content.height * scale) / 2,
  };
}

export const Layout = {
  horizontalInset: HORIZONTAL_INSET,
  bottomInset: BOTTOM_INSET,
  headerRow: HEADER_ROW,
  quickAccessGutter: QUICK_ACCESS_GUTTER,
  minimumWing: MINIMUM_WING,
} as const;

/** A banner opened under the pointer (NotchGeometry.notificationPreviewSize). */
export function notificationPreviewSize(geometry: Geometry, contentHeight: number): Size {
  const width = Math.min(Math.max(400, geometry.cameraWidth + 200), expandedWidth(geometry));
  const height = geometry.safeContentTop + contentHeight;
  const { bottom } = contentInsets(geometry, { width, height: height + BOTTOM_INSET });
  return { width, height: Math.min(height + bottom, geometry.screen.height - 48) };
}

// MARK: Live activities

/** Breathing room every compact strip keeps from its silhouette. */
export const COMPACT_EDGE_GAP = 5;

/** A closed island showing a live activity: wings of `wing` either side of the camera (capsule: one row). */
export function activitySize(geometry: Geometry, wing: number, capsuleContent?: number): Size {
  if (geometry.floatingGap !== null) {
    const rest = restingSize(geometry);
    const side = shoulder(geometry.stripHeight);
    const available = Math.min(geometry.screen.width - 24, geometry.cameraWidth + 2 * geometry.compactSideRoom);
    const content = capsuleContent ?? 2 * wing;
    const body = Math.ceil(content + 8 + 8 + 2 * side);
    return {
      // An edge notch is at least Notch fit's width long, like the top's
      // camera, and longer by its ears so the content clears them.
      width: Math.min(Math.max(body + 2 * stripEnds(geometry), rest.width), available),
      height: geometry.stripHeight,
    };
  }
  const extraInset = Math.max(
    0,
    notchMetrics(1000, geometry.stripHeight, geometry.input).s - shoulder(geometry.stripHeight),
  );
  return {
    width: Math.min(geometry.screen.width - 24, geometry.cameraWidth + 2 * (wing + extraInset)),
    height: geometry.stripHeight,
  };
}

/** The Mac's compact chooser: a stable strip above up to three named choices per row. */
export function activityPickerLayout(geometry: Geometry, strips: Size[]) {
  const limit = Math.max(1, geometry.screen.width - 24);
  const insets = contentInsets(geometry, { width: limit, height: 200 });
  const horizontal = Math.max(24, insets.horizontal);
  const columns = Math.min(3, Math.max(1, strips.length), Math.max(1, Math.floor((limit - 2 * horizontal + 6) / 118)));
  const rows = Math.ceil(Math.max(1, strips.length) / columns);
  const headerHeight = Math.max(geometry.stripHeight, ...strips.map((size) => size.height));
  return {
    columns,
    headerHeight,
    horizontal,
    size: {
      width: Math.min(
        limit,
        Math.max(...strips.map((size) => size.width), columns * 112 + (columns - 1) * 6) + 2 * horizontal,
      ),
      height: headerHeight + 12 + rows * 32 + (rows - 1) * 6 + Math.max(12, insets.bottom),
    },
  };
}

/** Space a compact strip's mark keeps from the silhouette across the strip. */
export const STRIP_MARK_MARGIN = 3.5;
/** How much of the strip's thickness a mark may take. */
export const STRIP_MARK_SHARE = 0.64;

/**
 * The largest mark a compact strip of `size` can draw across its thickness
 * and still keep STRIP_MARK_MARGIN from the outline, at the same share of
 * the thickness in every shape: a capsule's body is
 * thinner than its frame, and a strip standing on a side edge is as wide as
 * the island is thick elsewhere.
 */
export function stripMarkRoom(geometry: Geometry, size: Size): number {
  const portrait = size.height > size.width;
  const body =
    geometry.floatingGap !== null
      ? capsuleBody(portrait ? size.height : size.width, portrait ? size.width : size.height, geometry.floatingGap)
          .height
      : portrait
        ? size.width
        : size.height;
  // About the share of the strip the Mac's mark takes (20 of 32), never closer than the margin.
  return Math.max(6, Math.min(Math.floor(body - 2 * STRIP_MARK_MARGIN), Math.round(body * STRIP_MARK_SHARE)));
}

/**
 * How far in from the strip's end a vertically centred box of `boxHeight`,
 * rounded by `radius`, sits an even `gap` from the silhouette's bottom
 * corner (NotchGeometry.compactActivityEdgeInset).
 */
export function edgeInset(
  size: Size,
  boxHeight: number,
  radius: number,
  gap = COMPACT_EDGE_GAP,
  contour: Contour = {},
): number {
  const { s, b: corner } = notchMetrics(size.width, size.height, contour);
  const flat = s + gap;
  const below = (size.height - boxHeight) / 2;
  const reach = corner - radius - gap;
  const drop = corner - radius - below;
  if (reach <= 0 || drop <= 0) return Math.max(0, flat);
  const span = reach > drop ? Math.sqrt(reach * reach - drop * drop) : 0;
  return Math.max(0, flat, s + corner - radius - span);
}
