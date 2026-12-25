// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// Paints the string of lights into a canvas: the cord, then each bulb with
// its glow, which also falls on the island's black (FestiveLightsLayer.swift).
// Every colour's bulb is drawn once, unlit and lit, and a frame only puts
// those pictures down: curves and gradients for fifty bulbs a dozen times a
// second cost more than everything else on the island.

import {
  AMBER,
  BULB,
  BULB_COLORS,
  type Bulb,
  FINISHED,
  GLOW,
  type LightString,
  lit,
  type LightsMoment,
} from "./lights";
import type { Rgb } from "./lights";

type Context = CanvasRenderingContext2D;

const CORD = "rgb(38 66 50)";
const SOCKET = "rgb(24 44 33)";
const WHITE: Rgb = [255, 255, 255];

const css = (color: Rgb, alpha = 1) =>
  `rgb(${Math.round(color[0])} ${Math.round(color[1])} ${Math.round(color[2])} / ${alpha})`;
const blend = (a: Rgb, b: Rgb, share: number): Rgb => [
  a[0] + (b[0] - a[0]) * share,
  a[1] + (b[1] - a[1]) * share,
  a[2] + (b[2] - a[2]) * share,
];

// MARK: The pictures

/** The colours there are pictures of. */
const COLORS: readonly Rgb[] = [...BULB_COLORS, AMBER, FINISHED];
/** A glow's box, its middle in the middle. */
const GLOW_BOX = Math.ceil(GLOW * 2.2) + 2;
/** A bulb's box, and where in it the bulb hangs from. */
const GLASS_BOX = { width: 8, height: 10, x: 4, y: 1.5 };
/** Bulbs are drawn larger than shown, so they stay sharp however they lean. */
const FINER = 2;

interface Pictures {
  canvas: HTMLCanvasElement;
  scale: number;
}

let pictures: Pictures | null = null;

function glow(context: Context, color: Rgb) {
  const reach = GLOW * 1.1;
  const light = context.createRadialGradient(0, 0, 0, 0, 0, reach);
  light.addColorStop(0, css(color, 0.5));
  light.addColorStop(0.35, css(color, 0.2));
  light.addColorStop(1, css(color, 0));
  context.fillStyle = light;
  context.fillRect(-reach, -reach, reach * 2, reach * 2);
}

/** A bulb hanging straight down from the origin. Unlit glass keeps its colour, deep; lit, its heart is nearly white. */
function glass(context: Context, color: Rgb, on: boolean) {
  const { width, length } = BULB;
  const top = 1.1;
  const half = width / 2;
  if (!on) {
    context.fillStyle = SOCKET;
    context.fillRect(-1.15, -0.5, 2.3, 1.9);
  }
  context.beginPath();
  context.moveTo(0, top - 0.2);
  context.bezierCurveTo(half * 0.8, top - 0.2, half * 1.12, top + length * 0.38, half * 0.98, top + length * 0.62);
  context.bezierCurveTo(half * 0.8, top + length * 0.92, half * 0.34, top + length, 0, top + length);
  context.bezierCurveTo(
    -half * 0.34,
    top + length,
    -half * 0.8,
    top + length * 0.92,
    -half * 0.98,
    top + length * 0.62,
  );
  context.bezierCurveTo(-half * 1.12, top + length * 0.38, -half * 0.8, top - 0.2, 0, top - 0.2);
  context.fillStyle = css(on ? color : blend([0, 0, 0], color, 0.34));
  context.fill();
  if (on) {
    context.beginPath();
    context.ellipse(0, top + length * 0.58, half * 0.5, length * 0.24, 0, 0, Math.PI * 2);
    context.fillStyle = css(blend(color, WHITE, 0.72), 0.72);
    context.fill();
  }
  context.beginPath();
  context.ellipse(-half * 0.42, top + length * 0.34, 0.42, 0.85, 0.3, 0, Math.PI * 2);
  context.fillStyle = css(WHITE, on ? 0.65 : 0.3);
  context.fill();
}

/** A row for the glows, one for the bulbs unlit and one for them lit; a column for each colour. */
function picturesAt(ratio: number): Pictures {
  const scale = ratio * FINER;
  if (pictures?.scale === scale) return pictures;
  const canvas = document.createElement("canvas");
  canvas.width = Math.ceil(COLORS.length * GLOW_BOX * scale);
  canvas.height = Math.ceil((GLOW_BOX + 2 * GLASS_BOX.height) * scale);
  const context = canvas.getContext("2d");
  if (context)
    COLORS.forEach((color, column) => {
      const at = (x: number, y: number) =>
        context.setTransform(scale, 0, 0, scale, (column * GLOW_BOX + x) * scale, y * scale);
      at(GLOW_BOX / 2, GLOW_BOX / 2);
      glow(context, color);
      for (const [row, on] of [false, true].entries()) {
        at(GLASS_BOX.x, GLOW_BOX + row * GLASS_BOX.height + GLASS_BOX.y);
        glass(context, color, on);
      }
    });
  pictures = { canvas, scale };
  return pictures;
}

// MARK: A frame

/**
 * Draws `string` with the canvas's origin at `left`, `top` of the frame. `behind` is black under the lights: all
 * that shows of them in a window that keeps old pixels, so each frame covers the last one there.
 */
export function paintLights(
  context: Context,
  string: LightString,
  moment: LightsMoment,
  area: { left: number; top: number; width: number; height: number },
  devicePixelRatio: number,
  behind: readonly { x: number; y: number; width: number; height: number }[] = [],
) {
  const { canvas, scale } = picturesAt(devicePixelRatio);
  const looks = string.bulbs.map((bulb) => {
    const look = lit(bulb, string.half, moment);
    const over = look.over === AMBER ? BULB_COLORS.length : BULB_COLORS.length + 1;
    return { ...look, over: look.over && look.share > 0.01 ? over : null };
  });
  const [ox, oy] = [-area.left * devicePixelRatio, -area.top * devicePixelRatio];
  const straight = () => context.setTransform(devicePixelRatio, 0, 0, devicePixelRatio, ox, oy);
  context.setTransform(devicePixelRatio, 0, 0, devicePixelRatio, 0, 0);
  context.globalAlpha = 1;
  context.clearRect(0, 0, area.width, area.height);
  straight();
  // The window is cut on whole pixels, up to one further out.
  context.fillStyle = "#000";
  for (const { x, y, width, height } of behind) context.fillRect(x - 1, y - 1, width + 2, height + 2);

  const shine = (bulb: Bulb, column: number, level: number) => {
    const size = GLOW_BOX * (0.68 + 0.32 * level) * bulb.scale;
    context.globalAlpha = level;
    context.drawImage(
      canvas,
      column * GLOW_BOX * scale,
      0,
      GLOW_BOX * scale,
      GLOW_BOX * scale,
      bulb.x + bulb.dx * 1.2 - size / 2,
      bulb.y + bulb.dy * 1.2 - size / 2,
      size,
      size,
    );
  };
  string.bulbs.forEach((bulb, i) => {
    const { own, over, share, level } = looks[i]!;
    if (over === null) return shine(bulb, own, level);
    shine(bulb, own, level * (1 - share));
    shine(bulb, over, level * share);
  });

  context.globalAlpha = 1;
  context.beginPath();
  string.cord.forEach((point, i) => (i ? context.lineTo(point.x, point.y) : context.moveTo(point.x, point.y)));
  context.strokeStyle = CORD;
  context.lineWidth = 1.1;
  context.lineJoin = "round";
  context.lineCap = "round";
  context.stroke();

  const { width, height, x, y } = GLASS_BOX;
  const hang = (column: number, on: 0 | 1, alpha: number) => {
    if (alpha <= 0) return;
    context.globalAlpha = alpha;
    context.drawImage(
      canvas,
      column * GLOW_BOX * scale,
      (GLOW_BOX + on * height) * scale,
      width * scale,
      height * scale,
      -x,
      -y,
      width,
      height,
    );
  };
  string.bulbs.forEach((bulb, i) => {
    const { own, over, share, level } = looks[i]!;
    // Down the bulb's own axis: +y is where it points.
    const [cos, sin] = [bulb.dy * bulb.scale * devicePixelRatio, -bulb.dx * bulb.scale * devicePixelRatio];
    context.setTransform(cos, sin, -sin, cos, ox + bulb.hangX * devicePixelRatio, oy + bulb.hangY * devicePixelRatio);
    hang(own, 0, 1);
    if (over !== null) hang(over, 0, share);
    hang(own, 1, over === null ? level : level * (1 - share));
    if (over !== null) hang(over, 1, level * share);
  });
  context.globalAlpha = 1;
}
