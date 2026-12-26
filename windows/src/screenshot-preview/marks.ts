// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Marks drawn on a picture to point at something (#659): a pen, an arrow, a
// box and a number that counts up. They are kept in the picture's own pixels,
// so they land on the same place whatever size and display scale it is shown
// at, and one routine draws them on the screen and into the picture sent.

import { t } from "../i18n";

export type Tool = "pen" | "arrow" | "box" | "number";
export const TOOLS: Tool[] = ["pen", "arrow", "box", "number"];

export interface Point {
  x: number;
  y: number;
}
export interface Size {
  width: number;
  height: number;
}
export type Mark =
  | { kind: "pen"; points: Point[] }
  | { kind: "arrow" | "box"; from: Point; to: Point }
  | { kind: "number"; at: Point; value: number };

/** The red the island already uses for what went wrong, with a white edge so it shows on any picture. */
export const COLOR = "#ff453a";
export const EDGE = "#ffffff";

/** A line's width in the picture's pixels: the same share of any picture. */
export const strokeOf = ({ width, height }: Size) => Math.min(36, Math.max(3, Math.max(width, height) / 130));
/** A number's radius. */
export const radiusOf = (size: Size) => strokeOf(size) * 3.4;

const clamp = (value: number, most: number) => Math.min(most, Math.max(0, value));

/** Where a pointer is in the picture, from where the picture is on the screen. */
export function toPicture(
  pointer: Point,
  shown: { left: number; top: number; width: number; height: number },
  size: Size,
): Point {
  return {
    x: clamp(((pointer.x - shown.left) / Math.max(1, shown.width)) * size.width, size.width),
    y: clamp(((pointer.y - shown.top) / Math.max(1, shown.height)) * size.height, size.height),
  };
}

export const nextNumber = (marks: Mark[]) =>
  marks.reduce((most, mark) => (mark.kind === "number" ? Math.max(most, mark.value) : most), 0) + 1;

export function begin(tool: Tool, at: Point, marks: Mark[]): Mark {
  if (tool === "pen") return { kind: "pen", points: [at] };
  if (tool === "number") return { kind: "number", at, value: nextNumber(marks) };
  return { kind: tool, from: at, to: at };
}

export function extend(mark: Mark, to: Point, size: Size): Mark {
  if (mark.kind === "number") return { ...mark, at: to };
  if (mark.kind !== "pen") return { ...mark, to };
  const last = mark.points.at(-1)!;
  // Points closer than a third of the line add nothing.
  if (Math.hypot(to.x - last.x, to.y - last.y) < strokeOf(size) / 3) return mark;
  return { kind: "pen", points: [...mark.points, to] };
}

/** A click that never became an arrow or a box leaves nothing behind. */
export function counts(mark: Mark, size: Size): boolean {
  if (mark.kind === "pen" || mark.kind === "number") return true;
  return Math.hypot(mark.to.x - mark.from.x, mark.to.y - mark.from.y) >= strokeOf(size) * 2;
}

/** An arrow's head: its two back corners and where its line ends, so the line never shows past the tip. */
export function arrowHead(from: Point, to: Point, stroke: number): { left: Point; right: Point; neck: Point } {
  const length = Math.hypot(to.x - from.x, to.y - from.y) || 1;
  const head = Math.min(stroke * 4.5, length);
  const [dx, dy] = [(to.x - from.x) / length, (to.y - from.y) / length];
  const back = { x: to.x - dx * head, y: to.y - dy * head };
  const half = head * 0.55;
  return {
    left: { x: back.x - dy * half, y: back.y + dx * half },
    right: { x: back.x + dy * half, y: back.y - dx * half },
    neck: { x: to.x - dx * head * 0.8, y: to.y - dy * head * 0.8 },
  };
}

type Canvas = Pick<
  CanvasRenderingContext2D,
  | "save"
  | "restore"
  | "beginPath"
  | "closePath"
  | "moveTo"
  | "lineTo"
  | "quadraticCurveTo"
  | "arc"
  | "rect"
  | "stroke"
  | "fill"
  | "fillText"
  | "lineWidth"
  | "lineCap"
  | "lineJoin"
  | "strokeStyle"
  | "fillStyle"
  | "font"
  | "textAlign"
  | "textBaseline"
>;

/** Draws the marks in the picture's pixels; the caller scales the canvas to what it shows. */
export function drawMarks(ctx: Canvas, marks: Mark[], size: Size) {
  const stroke = strokeOf(size);
  const edge = Math.max(1, stroke * 0.35);
  ctx.save();
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  for (const mark of marks) {
    if (mark.kind === "number") {
      drawNumber(ctx, mark.at, mark.value, radiusOf(size), edge);
      continue;
    }
    // The white edge first, the color over it.
    for (const [color, width] of [
      [EDGE, stroke + edge * 2],
      [COLOR, stroke],
    ] as const) {
      ctx.strokeStyle = color;
      ctx.fillStyle = color;
      ctx.lineWidth = width;
      ctx.beginPath();
      if (mark.kind === "pen") tracePen(ctx, mark.points);
      else if (mark.kind === "box")
        ctx.rect(
          Math.min(mark.from.x, mark.to.x),
          Math.min(mark.from.y, mark.to.y),
          Math.abs(mark.to.x - mark.from.x),
          Math.abs(mark.to.y - mark.from.y),
        );
      else {
        const { left, right, neck } = arrowHead(mark.from, mark.to, stroke);
        ctx.moveTo(mark.from.x, mark.from.y);
        ctx.lineTo(neck.x, neck.y);
        ctx.stroke();
        ctx.beginPath();
        ctx.moveTo(mark.to.x, mark.to.y);
        ctx.lineTo(left.x, left.y);
        ctx.lineTo(right.x, right.y);
        ctx.closePath();
        ctx.fill();
        // The head keeps its corners round, and its edge as wide as the line's.
        ctx.lineWidth = color === EDGE ? edge * 2 + stroke * 0.4 : stroke * 0.4;
      }
      ctx.stroke();
    }
  }
  ctx.restore();
}

function tracePen(ctx: Canvas, points: Point[]) {
  const first = points[0]!;
  ctx.moveTo(first.x, first.y);
  // A dot: a line to itself, which the round cap draws.
  if (points.length === 1) ctx.lineTo(first.x, first.y);
  for (let i = 1; i < points.length; i++) {
    const [a, b] = [points[i - 1]!, points[i]!];
    ctx.quadraticCurveTo(a.x, a.y, (a.x + b.x) / 2, (a.y + b.y) / 2);
  }
  const last = points.at(-1)!;
  ctx.lineTo(last.x, last.y);
}

function drawNumber(ctx: Canvas, at: Point, value: number, radius: number, edge: number) {
  ctx.beginPath();
  ctx.arc(at.x, at.y, radius + edge, 0, Math.PI * 2);
  ctx.fillStyle = EDGE;
  ctx.fill();
  ctx.beginPath();
  ctx.arc(at.x, at.y, radius, 0, Math.PI * 2);
  ctx.fillStyle = COLOR;
  ctx.fill();
  ctx.fillStyle = EDGE;
  ctx.font = `700 ${radius * (value > 9 ? 1.05 : 1.3)}px "Inter Variable", sans-serif`;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(String(value), at.x, at.y + radius * 0.06);
}

// MARK: The picture sent

/** The longest side an agent's model takes; a taller scroll capture is made to fit. */
export const LONGEST = 8000;
/** What the attachments' folder takes, with room to spare. */
export const HEAVIEST = 19 * 1024 * 1024;

export function sentSize(size: Size): Size {
  const scale = Math.min(1, LONGEST / Math.max(size.width, size.height, 1));
  return { width: Math.max(1, Math.round(size.width * scale)), height: Math.max(1, Math.round(size.height * scale)) };
}

/** The picture at its own size with its marks, as PNG: what the clipboard takes. */
export function picturePng(image: HTMLImageElement, marks: Mark[]): string {
  const size = { width: image.naturalWidth, height: image.naturalHeight };
  const canvas = document.createElement("canvas");
  canvas.width = size.width;
  canvas.height = size.height;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error(t("windows.sessions.cannotReadImage"));
  ctx.drawImage(image, 0, 0);
  drawMarks(ctx, marks, size);
  return canvas.toDataURL("image/png");
}

const bytesOf = (dataUrl: string) => Math.floor((dataUrl.length - dataUrl.indexOf(",") - 1) * 0.75);

/**
 * The picture as it goes: itself when nothing is drawn on it and it fits,
 * else a copy with the marks in it. The original is never touched.
 */
export function pictureToSend(image: HTMLImageElement, marks: Mark[]): string {
  const size = { width: image.naturalWidth, height: image.naturalHeight };
  const sent = sentSize(size);
  const itself = /^data:image\/(png|jpeg|webp|gif);base64,/.test(image.src);
  if (
    !marks.length &&
    itself &&
    sent.width === size.width &&
    sent.height === size.height &&
    bytesOf(image.src) <= HEAVIEST
  )
    return image.src;
  const canvas = document.createElement("canvas");
  canvas.width = sent.width;
  canvas.height = sent.height;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error(t("windows.sessions.cannotReadImage"));
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(image, 0, 0, sent.width, sent.height);
  ctx.scale(sent.width / size.width, sent.height / size.height);
  drawMarks(ctx, marks, size);
  const png = canvas.toDataURL("image/png");
  return bytesOf(png) <= HEAVIEST ? png : canvas.toDataURL("image/jpeg", 0.9);
}
