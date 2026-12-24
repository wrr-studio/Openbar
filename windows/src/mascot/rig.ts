// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The companion, drawn with nested layers and an SVG, each motion a Web
// Animation (NotchMascotRig). The app says where it goes once and the browser
// draws the way there, with no timer or redraw here: even the blinks chain
// through their animations, each starting from the end of the last.
//
// The layers nest as the Mac's do: root (where it stands) › hopper › squasher
// › tilter › the figure in each pose, face window › attention (what its eyes
// are drawn to) › turner › face (the look its mood keeps) › eyes. The figure
// is pixel art (pixel.ts): one canvas a pose, a canvas pixel a cell, scaled up
// without smoothing, and every layer inside the box sits whole cells from its
// corner, so with the box on a device pixel every cell is sharp. What the Mac
// adds to a layer's transform goes in the separate translate, rotate and scale
// properties here, which stack on top of `transform` by themselves.

import {
  blinkInterval,
  blinksBeforeSleep,
  EXPRESSIONS,
  GLANCE_CHANCE,
  type MascotEye,
  type MascotExpression,
  type MascotLook,
  type MascotMood,
  type MascotReaction,
  moodBlinks,
  REACTION_LENGTH,
  REACTION_SIGN,
  sameLook,
  STANDARD_LOOK,
  yawForGaze,
} from "./model";
import { ART } from "./art";
import type { MascotPath } from "./motion";
import {
  EYE_COLOR,
  EYE_REACH,
  FIGURE_ROWS,
  FRAME_CELLS,
  GLINT_COLOR,
  GRID,
  type MascotSign,
  paintFigure,
  paintSign,
  PIXEL_EYES,
  PIXEL_POSES,
  PIXEL_UNIT,
  type PixelPose,
  pixelBlinkPath,
  pixelEyePath,
  pixelGlintPath,
  sharpCell,
  SIGN_LOOK,
  signIcon,
  type SignIcon,
  signPlace,
  WALK_POSES,
} from "./pixel";

const SVG = "http://www.w3.org/2000/svg";
/** The least a sign shows for, in seconds, so it can be read. */
const SIGN_LEAST = 1.4;
const SETTLE = "cubic-bezier(0.2, 0.8, 0.3, 1)";
const EASE_IN_OUT = "ease-in-out";

/** Seconds on the clock every animation and visit is timed against. */
export const mediaTime = () => performance.now() / 1000;

/** A cue is a one-off motion over its face: results turning up, or eyes darting about. */
export type MascotCue = "celebrate" | "glance";

const div = (className: string) => {
  const element = document.createElement("div");
  element.className = className;
  return element;
};
const svgPath = () => document.createElementNS(SVG, "path");

/** A damped spring as an easing, with how long it takes to settle. */
export function springEasing(damping: number, stiffness: number): { easing: string; duration: number } {
  const omega = Math.sqrt(stiffness);
  const zeta = damping / (2 * omega);
  const at = (t: number) => {
    if (zeta >= 1) return 1 - Math.exp(-omega * t) * (1 + omega * t);
    const damped = omega * Math.sqrt(1 - zeta * zeta);
    return 1 - Math.exp(-zeta * omega * t) * (Math.cos(damped * t) + ((zeta * omega) / damped) * Math.sin(damped * t));
  };
  let settle = 0.1;
  for (let t = 3; t > 0.1; t -= 0.02) {
    if (Math.abs(at(t) - 1) > 0.002) {
      settle = t + 0.02;
      break;
    }
  }
  const points = Array.from({ length: 41 }, (_, index) => at((index / 40) * settle).toFixed(4));
  points[points.length - 1] = "1";
  return { easing: `linear(${points.join(", ")})`, duration: settle };
}

const SPRING_GAZE = springEasing(16, 260);
const SPRING_TILT = springEasing(12, 200);

interface Play {
  key: string;
  /** Seconds. */
  duration: number;
  /** When it starts, on the media clock; now if left out. */
  begin?: number;
  easing?: string;
  fill?: FillMode;
  iterations?: number;
}

export class MascotRig {
  readonly root = div("mr-root");
  look: MascotLook = STANDARD_LOOK;
  size = 0;
  mood: MascotMood = "idle";
  /** Whether it blinks now and then and, after a long rest, grows sleepy. */
  idles = false;
  reduceMotion = false;
  /** Energy saver: it blinks half as often. */
  lowPower = false;

  private readonly hopper = div("mr-layer");
  private readonly squasher = div("mr-layer");
  private readonly tilter = div("mr-layer");
  private readonly attention = div("mr-layer");
  private readonly faceLayer = div("mr-layer");
  /** The body and what it wears: one image per turn of the head, the one showing at full opacity. */
  private readonly body = div("mr-sprites");
  private readonly item = div("mr-sprites");
  private readonly poses = div("mr-sprites");
  private readonly bodyFrames = ART.yaws.map(() => this.makeFrame());
  private readonly itemFrames = ART.yaws.map(() => this.makeFrame());
  /** The figure in another pose, over the body while a reaction plays. */
  private readonly poseFrames = new Map<PixelPose, HTMLCanvasElement>(
    PIXEL_POSES.filter((pose) => pose !== "rest").map((pose) => [pose, this.makeFrame()]),
  );
  /** A sign beside its head for what it reacts to. */
  private readonly signLayer = div("mr-sign");
  private readonly signImage = this.makeFrame();
  /** Which side of its head the sign shows on: away from the camera. */
  signSide: -1 | 1 = 1;
  /** Only where there is room beside it: not in a notice's symbol slot. */
  showsSigns = false;
  /**
   * Room over its figure for hops and stretches before it would come near
   * the island's top: what its place leaves (fit.ts), Infinity where nothing
   * is above it.
   */
  headroom = Infinity;
  /** The display's pixels per CSS pixel, for drawing its cells sharp. */
  devicePixelRatio = globalThis.devicePixelRatio || 1;
  /** Where the eyes may show: what it wears covers them as the head turns. */
  private readonly faceWindow = div("mr-layer");
  /** Moves the eyes with the head as it turns. */
  private readonly turner = div("mr-layer");
  /** Which way its head is turned, an index into `ART.yaws`. */
  yaw: number = ART.frontYaw;
  /** Where the eyes look beyond the face it keeps, held until told otherwise. */
  private heldAttention = 0;
  private readonly leftEye = this.makeEye();
  private readonly rightEye = this.makeEye();
  private readonly running = new Map<Element, Map<string, Animation>>();
  private blinks = 0;
  /** It grew sleepy on its own after a long rest, and anything that happens wakes it. */
  private dozed = false;
  /** When its eyes last went after something. */
  private attended = -Infinity;
  private visitEnds = 0;
  private blinksResume = 0;
  private blinkAnimation: Animation | null = null;
  private configured = false;
  /** Whether its cells are a device pixel or more, drawn with hard edges. */
  private sharp = true;
  private static nextPattern = 0;

  constructor() {
    this.body.append(...this.bodyFrames);
    this.item.append(...this.itemFrames);
    this.root.append(this.hopper);
    this.hopper.append(this.squasher, this.signLayer);
    this.squasher.append(this.tilter);
    this.poses.append(...this.poseFrames.values());
    this.signLayer.append(this.signImage);
    this.signLayer.style.opacity = "0";
    this.tilter.append(this.body, this.poses, this.item, this.faceWindow);
    this.faceWindow.append(this.attention);
    this.attention.append(this.turner);
    this.turner.append(this.faceLayer);
    this.faceLayer.append(this.leftEye.box, this.rightEye.box);
  }

  /** A canvas for one picture of it, a canvas pixel a cell. */
  private makeFrame() {
    const canvas = document.createElement("canvas");
    canvas.className = "mr-frame";
    canvas.setAttribute("aria-hidden", "true");
    return canvas;
  }

  /** An eye: its outline, filled with the fabric it is stitched from. */
  private makeEye() {
    const box = div("mr-eye");
    const svg = document.createElementNS(SVG, "svg");
    svg.setAttribute("aria-hidden", "true");
    const defs = document.createElementNS(SVG, "defs");
    const pattern = document.createElementNS(SVG, "pattern");
    pattern.id = `mascot-eye-${MascotRig.nextPattern++}`;
    pattern.setAttribute("patternUnits", "userSpaceOnUse");
    const fabric = document.createElementNS(SVG, "image");
    fabric.setAttribute("preserveAspectRatio", "none");
    pattern.append(fabric);
    defs.append(pattern);
    const path = svgPath();
    const glint = svgPath();
    glint.setAttribute("fill", GLINT_COLOR);
    svg.setAttribute("shape-rendering", "crispEdges");
    svg.append(defs, path, glint);
    box.append(svg);
    return { box, svg, path, glint, pattern, fabric };
  }

  // MARK: Animations

  /** Starts `frames` on `element` in place of the animation under `key`, as Core Animation's add(forKey:). */
  private play(element: Element, frames: Keyframe[], options: Play): Animation {
    const delay = options.begin === undefined ? 0 : (options.begin - mediaTime()) * 1000;
    const animation = element.animate(frames, {
      duration: Math.max(1, options.duration * 1000),
      delay,
      easing: options.easing ?? "linear",
      fill: options.fill ?? "none",
      iterations: options.iterations ?? 1,
    });
    let keys = this.running.get(element);
    if (!keys) this.running.set(element, (keys = new Map()));
    keys.get(options.key)?.cancel();
    keys.set(options.key, animation);
    const held = (options.fill ?? "none") !== "none";
    animation.onfinish = () => {
      if (!held && keys.get(options.key) === animation) keys.delete(options.key);
    };
    return animation;
  }

  private stop(element: Element, key: string) {
    const keys = this.running.get(element);
    keys?.get(key)?.cancel();
    keys?.delete(key);
  }

  private stopAll(element: Element) {
    this.running.get(element)?.forEach((animation) => animation.cancel());
    this.running.delete(element);
  }

  private current(element: Element, property: "transform" | "translate" | "fill"): string {
    return getComputedStyle(element)[property] || "none";
  }

  // MARK: Look

  /** Draws it at `size` pixels with `look`. Nothing moves, and a new look at the same size fades in. */
  configure(look: MascotLook, size: number) {
    const sharp = sharpCell(size * PIXEL_UNIT, this.devicePixelRatio);
    if (this.configured && sameLook(look, this.look) && size === this.size && sharp === this.sharp) return;
    this.sharp = sharp;
    const restyled = this.configured && !sameLook(look, this.look) && size === this.size && !this.reduceMotion;
    this.configured = true;
    this.look = look;
    this.size = size;
    for (const layer of [this.root, this.hopper, this.squasher, this.tilter, this.attention, this.faceLayer]) {
      layer.style.width = layer.style.height = `${size}px`;
    }
    for (const layer of [this.faceWindow, this.turner]) layer.style.width = layer.style.height = `${size}px`;
    const cell = size * PIXEL_UNIT;
    for (const layer of [this.body, this.item, this.poses]) {
      layer.style.left = layer.style.top = `${-FRAME_CELLS * cell}px`;
      layer.style.width = layer.style.height = `${GRID * cell}px`;
    }
    // Whole device pixels a cell and more: hard edges. Smaller: smoothed down, never a cell dropped.
    const rendering = sharp ? "pixelated" : "auto";
    for (const layer of [this.body, this.poses, this.signLayer]) layer.style.imageRendering = rendering;
    // One figure, whichever way it looks: the pixel figure faces you.
    for (const frame of this.bodyFrames) paintFigure(frame, "rest", look.santa);
    for (const frame of this.itemFrames) frame.style.display = "none";
    for (const [pose, frame] of this.poseFrames) {
      paintFigure(frame, pose, look.santa);
      frame.style.opacity = "0";
    }
    const face = { leftEye: PIXEL_EYES.left, rightEye: PIXEL_EYES.right };
    // Whole cells either side of the eye's centre, which is on a cell's corner.
    const side = 2 * EYE_REACH * cell;
    const place = (eye: ReturnType<MascotRig["makeEye"]>, at: { x: number; y: number }) => {
      eye.box.style.left = `${at.x * size - side / 2}px`;
      eye.box.style.top = `${at.y * size - side / 2}px`;
      eye.box.style.width = eye.box.style.height = `${side}px`;
      eye.svg.setAttribute("width", String(side));
      eye.svg.setAttribute("height", String(side));
      eye.svg.setAttribute("viewBox", `0 0 ${side} ${side}`);
      for (const node of [eye.pattern, eye.fabric]) {
        node.setAttribute("width", String(side));
        node.setAttribute("height", String(side));
      }
      eye.path.setAttribute("fill", EYE_COLOR);
      eye.svg.setAttribute("shape-rendering", sharp ? "crispEdges" : "geometricPrecision");
    };
    place(this.leftEye, face.leftEye);
    place(this.rightEye, face.rightEye);
    this.showYaw(this.yaw);
    if (restyled) this.play(this.tilter, [{ opacity: 0.2 }, { opacity: 1 }], { key: "look", duration: 0.24 });
    this.apply(EXPRESSIONS[this.mood], false);
    // A blink on its way was drawn at the old size.
    if (this.blinkAnimation) {
      this.stopBlinking();
      this.syncBlinking();
    }
  }

  // MARK: Faces

  setMood(mood: MascotMood, animated: boolean) {
    if (mood === this.mood) return;
    const previous = this.mood;
    this.mood = mood;
    if (this.dozed) this.stop(this.signLayer, "sign");
    this.dozed = false;
    if (mood !== "sleepy") this.blinks = 0;
    const moving = animated && !this.reduceMotion;
    // A blink on its way was drawn for the old eyes.
    this.stopBlinking();
    this.apply(EXPRESSIONS[mood], moving);
    if (animated && !this.reduceMotion && this.size > 0) {
      if (mood === "surprised") this.pop();
      else if (mood === "confused") this.wobble();
      else if (mood === "love") this.heartbeat();
      else if (mood === "idle" && previous === "sleepy") this.pop();
    }
    this.syncBlinking();
  }

  /** Where an eye's centre is in its own box: whole cells in from its corner. */
  private eyeCenter() {
    const reach = EYE_REACH * this.cell();
    return { x: reach, y: reach };
  }

  private eyeD(eye: MascotEye, right: boolean): string {
    return pixelEyePath(eye, this.cell(), this.eyeCenter(), right);
  }

  private glintD(eye: MascotEye, right: boolean): string {
    return pixelGlintPath(eye, this.cell(), this.eyeCenter(), right);
  }

  /** The eye shut for a blink: its bottom row. */
  private blinkD(eye: MascotEye, right: boolean): string {
    return pixelBlinkPath(eye, this.cell(), this.eyeCenter(), right);
  }

  /** `value` pixels, to the nearest whole cell: its eyes move a cell at a time, as pixel art does. */
  private cells(value: number) {
    const cell = this.cell();
    return cell > 0 ? Math.round(value / cell) * cell : 0;
  }

  private gazeTransform(gaze: { x: number; y: number }) {
    return `translate(${this.cells(gaze.x * this.size)}px, ${this.cells(gaze.y * this.size)}px)`;
  }

  private apply(expression: MascotExpression, animated: boolean) {
    if (this.size <= 0) return;
    const left = this.eyeD(expression.left, false);
    const right = this.eyeD(expression.right, true);
    const leftGlint = this.glintD(expression.left, false);
    const rightGlint = this.glintD(expression.right, true);
    const gaze = this.gazeTransform(expression.gaze);
    // Pixel art stays upright: a lean would blur and jag its cells.
    const tilt = "rotate(0rad)";
    if (animated) {
      for (const [path, d] of [
        [this.leftEye.path, left],
        [this.rightEye.path, right],
        [this.leftEye.glint, leftGlint],
        [this.rightEye.glint, rightGlint],
      ] as const) {
        this.play(path, [{ d: this.pathValue(path) }, { d: `path("${d}")` }], {
          key: "morph",
          duration: 0.22,
          easing: SETTLE,
        });
      }
      this.play(this.faceLayer, [{ transform: this.current(this.faceLayer, "transform") }, { transform: gaze }], {
        key: "gaze",
        duration: SPRING_GAZE.duration,
        easing: SPRING_GAZE.easing,
      });
      this.play(this.tilter, [{ transform: this.current(this.tilter, "transform") }, { transform: tilt }], {
        key: "tilt",
        duration: SPRING_TILT.duration,
        easing: SPRING_TILT.easing,
      });
    }
    this.leftEye.path.setAttribute("d", left);
    this.rightEye.path.setAttribute("d", right);
    this.leftEye.glint.setAttribute("d", leftGlint);
    this.rightEye.glint.setAttribute("d", rightGlint);
    this.faceLayer.style.transform = gaze;
    this.tilter.style.transform = tilt;
    const turn = yawForGaze(expression.gaze.x + this.heldAttention);
    if (animated) this.turnHead([turn], 0.22);
    else this.showYaw(turn);
  }

  // MARK: Turning

  /** The sprites and the eyes for the head turned to `yaw`, at once. */
  private showYaw(yaw: number) {
    this.yaw = yaw;
    // One figure faces you whichever way it looks: only one frame ever shows,
    // so a turn never fades two copies through each other.
    ART.yaws.forEach((_, index) => {
      this.bodyFrames[index]!.style.opacity = index === ART.frontYaw ? "1" : "0";
      this.itemFrames[index]!.style.opacity = "0";
    });
    this.turner.style.translate = this.turnTranslate(yaw);
  }

  /** The pixel figure always faces you: a turn of its head moves its eyes only with its gaze. */
  private turnTranslate(_yaw: number) {
    return "0px 0px";
  }

  /**
   * Turns the head through `yaws` over `duration`, each sprite fading into the
   * next as the eyes move with it. A single turn is where it stays; a run of
   * them (with `offsets`) plays and leaves it where it was.
   */
  private turnHead(yaws: number[], duration: number, offsets?: number[], begin?: number, key = "turn") {
    if (this.size <= 0 || yaws.length === 0) return;
    const steady = offsets === undefined;
    const last = yaws[yaws.length - 1]!;
    if (steady && last === this.yaw) return;
    const values = steady ? [this.yaw, last] : yaws;
    const at = offsets ?? [0, 1];
    this.play(
      this.turner,
      values.map((yaw, step): Keyframe => ({ translate: this.turnTranslate(yaw), offset: at[step]! })),
      { key, duration, begin, fill: begin === undefined ? "none" : "backwards" },
    );
    this.showYaw(last);
  }

  /** Where the head turns for the face it keeps and what holds its eyes. */
  private restingYaw() {
    return yawForGaze(EXPRESSIONS[this.mood].gaze.x + this.heldAttention);
  }

  /** The eye as drawn now, heavy from a doze or partway through a morph. */
  private pathValue(path: SVGPathElement): string {
    const computed = getComputedStyle(path).getPropertyValue("d");
    return computed && computed !== "none" ? computed : `path("${path.getAttribute("d") ?? ""}")`;
  }

  /** Back to its own face at rest, with every motion taken off. */
  reset(mood: MascotMood) {
    this.stopBlinking();
    for (const layer of [
      this.root,
      this.hopper,
      this.squasher,
      this.tilter,
      this.attention,
      this.turner,
      this.faceLayer,
      ...this.bodyFrames,
      ...this.itemFrames,
      ...this.poseFrames.values(),
      this.body,
      this.signLayer,
      this.leftEye.box,
      this.rightEye.box,
      this.leftEye.path,
      this.rightEye.path,
      this.leftEye.glint,
      this.rightEye.glint,
    ]) {
      this.stopAll(layer);
    }
    this.attention.style.transform = "";
    this.heldAttention = 0;
    this.mood = mood;
    this.blinks = 0;
    this.dozed = false;
    this.apply(EXPRESSIONS[mood], false);
  }

  /** Takes every animation off, as the view that holds it goes away. */
  dispose() {
    this.idles = false;
    this.stopBlinking();
    this.running.forEach((keys) => keys.forEach((animation) => animation.cancel()));
    this.running.clear();
  }

  // MARK: Attention

  /** Whether a stroll is moving it, with eyes for the way ahead. */
  get isVisiting() {
    return !!this.running.get(this.root)?.has("visit") && mediaTime() < this.visitEnds;
  }

  get isDozing() {
    return this.dozed;
  }

  /** Whether a visit under way has it standing at `x`, where ending the visit leaves it without a jump. */
  standsAt(x: number) {
    const transform = new DOMMatrixReadOnly(this.current(this.root, "transform"));
    return Math.abs(transform.m41 - this.pixelShift.x + this.size / 2 - x) < 0.5;
  }

  /** Ends a visit under way where it stands, and it blinks again. */
  endVisit() {
    for (const layer of [
      this.root,
      this.squasher,
      this.faceLayer,
      this.turner,
      this.body,
      ...this.bodyFrames,
      ...this.itemFrames,
      ...this.walkFrames(),
    ]) {
      this.stop(layer, "visit");
    }
    this.stop(this.root, "visitFade");
    this.blinksResume = mediaTime();
    this.stopBlinking();
    this.syncBlinking();
  }

  /** Lets go of the last frame a visit that ended out of sight held. */
  clearFinishedVisit() {
    if (!this.running.get(this.root)?.has("visit") || mediaTime() < this.visitEnds) return;
    for (const layer of [
      this.root,
      this.squasher,
      this.faceLayer,
      this.turner,
      this.body,
      ...this.bodyFrames,
      ...this.itemFrames,
      ...this.walkFrames(),
    ]) {
      this.stop(layer, "visit");
    }
    this.stop(this.root, "visitFade");
  }

  /**
   * Turns its eyes toward `target`, in shares of its size, on top of the face it
   * keeps. With `hold` they stay that long and come back; without it, they stay.
   * Each turn starts where the eyes are, never where the last one meant to go.
   */
  attend(target: { x: number; y: number }, hold?: number) {
    if (this.size <= 0 || this.reduceMotion) return;
    this.attended = mediaTime();
    const from = this.current(this.attention, "transform");
    const to = this.gazeTransform(target);
    if (hold !== undefined) {
      const move = 0.16;
      const back = 0.34;
      const total = move + Math.max(0, hold) + back;
      this.attention.style.transform = "";
      this.play(
        this.attention,
        [
          { transform: from, offset: 0, easing: SETTLE },
          { transform: to, offset: move / total, easing: "linear" },
          { transform: to, offset: (total - back) / total, easing: EASE_IN_OUT },
          { transform: "translate(0px, 0px)", offset: 1 },
        ],
        { key: "attention", duration: total },
      );
      // The head turns toward it with the eyes, and back.
      this.heldAttention = 0;
      const own = EXPRESSIONS[this.mood].gaze.x;
      const toward = yawForGaze(own + target.x);
      const ahead = yawForGaze(own);
      this.turnHead(
        [this.yaw, toward, toward, ahead],
        total,
        [0, move / total, (total - back) / total, 1],
        undefined,
        "turnAttention",
      );
    } else {
      this.attention.style.transform = to;
      this.play(this.attention, [{ transform: from }, { transform: to }], {
        key: "attention",
        duration: 0.2,
        easing: SETTLE,
      });
      this.heldAttention = target.x;
      this.turnHead([yawForGaze(EXPRESSIONS[this.mood].gaze.x + target.x)], 0.2);
    }
  }

  /** Its eyes come back to the face it keeps, after `delay`. */
  lookAhead(delay = 0) {
    if (this.size <= 0) return;
    const from = this.current(this.attention, "transform");
    this.attention.style.transform = "";
    this.heldAttention = 0;
    const rest = this.restingYaw();
    if (this.reduceMotion || from === "none") {
      this.stop(this.attention, "attention");
      this.showYaw(rest);
      return;
    }
    if (rest !== this.yaw) {
      const turnFrom = this.yaw;
      const wait = Math.max(0, delay) + 0.34;
      this.showYaw(rest);
      this.turnHead([turnFrom, turnFrom, rest], wait, [0, Math.max(0, delay) / wait, 1], undefined, "turnAttention");
    }
    const total = Math.max(0, delay) + 0.34;
    this.play(
      this.attention,
      [
        { transform: from, offset: 0, easing: "linear" },
        { transform: from, offset: Math.max(0, delay) / total, easing: EASE_IN_OUT },
        { transform: "translate(0px, 0px)", offset: 1 },
      ],
      { key: "attention", duration: total },
    );
  }

  // MARK: Cues

  cue(cue: MascotCue) {
    if (this.size <= 0) return;
    if (this.reduceMotion) {
      if (cue === "celebrate") this.flashFace("happy", 1);
      return;
    }
    if (cue === "celebrate") {
      this.hop(this.size * 0.28);
      this.flashFace("happy", 1);
    } else {
      const s = this.size;
      this.play(
        this.faceLayer,
        [
          { translate: "0px", offset: 0 },
          { translate: `${this.cells(s * 0.07)}px`, offset: 0.3 },
          { translate: `${this.cells(s * -0.06)}px`, offset: 0.7 },
          { translate: "0px", offset: 1 },
        ],
        { key: "glance", duration: 0.42, easing: EASE_IN_OUT },
      );
    }
  }

  /**
   * Positive flattens it on the ground, negative stretches it up, and its feet
   * stay where they were. A stretch reaches no higher than the room over it,
   * less `lift` where a hop takes some of that room at the same time.
   */
  private squashed(amount: number, lift = 0) {
    const cell = this.cell();
    // Its head rises the figure's height times the stretch; its feet stay put.
    const most = cell > 0 ? Math.max(0, this.headroom - lift) / (FIGURE_ROWS * cell) : 0;
    const clamped = amount < 0 ? Math.max(amount, -most) : amount;
    const scaleX = 1 + clamped * 0.8;
    const scaleY = 1 - clamped;
    const feet = (FIGURE_ROWS / 2 - 0.5) * cell;
    return `translate(0px, ${feet * (1 - scaleY)}px) scale(${scaleX}, ${scaleY})`;
  }

  private squashFrames(values: number[], offsets: number[], lift = 0): Keyframe[] {
    return values.map((value, index) => ({ transform: this.squashed(value, lift), offset: offsets[index]! }));
  }

  private hop(lift: number) {
    const height = Math.max(0, Math.min(lift, this.headroom));
    this.play(
      this.hopper,
      [
        { translate: "0px 0px", offset: 0, easing: "ease-out" },
        { translate: `0px ${-height}px`, offset: 0.32, easing: "ease-in" },
        { translate: "0px 0px", offset: 0.6, easing: "ease-out" },
        { translate: `0px ${-height * 0.3}px`, offset: 0.78, easing: "ease-in" },
        { translate: "0px 0px", offset: 1 },
      ],
      { key: "hop", duration: 0.62 },
    );
    this.play(
      this.squasher,
      this.squashFrames([0, -0.12, 0, 0.14, 0, 0.06, 0], [0, 0.12, 0.3, 0.62, 0.72, 0.84, 1], height),
      { key: "squash", duration: 0.62 },
    );
  }

  private pop() {
    this.play(this.squasher, this.squashFrames([0, -0.14, 0.06, 0], [0, 0.35, 0.7, 1]), { key: "pop", duration: 0.34 });
  }

  /** One cell of the pixel figure, in pixels. */
  private cell() {
    return PIXEL_UNIT * this.size;
  }

  private wobble() {
    this.play(
      this.tilter,
      [
        // A shake from side to side, upright, a cell at a time.
        { translate: "0px 0px", offset: 0 },
        { translate: `${this.cell()}px 0px`, offset: 0.25 },
        { translate: `${-this.cell()}px 0px`, offset: 0.5 },
        { translate: `${this.cell() * 0.5}px 0px`, offset: 0.75 },
        { translate: "0px 0px", offset: 1 },
      ],
      { key: "wobble", duration: 0.5 },
    );
  }

  private heartbeat(begin?: number) {
    for (const eye of [this.leftEye, this.rightEye]) {
      this.play(
        eye.box,
        [
          { scale: "1", offset: 0 },
          { scale: "1.3", offset: 0.2 },
          { scale: "1", offset: 0.45 },
          { scale: "1.22", offset: 0.65 },
          { scale: "1", offset: 1 },
        ],
        { key: "heartbeat", duration: 0.7, begin },
      );
    }
  }

  /** A slow stretch up and back, as a yawn or waking up. */
  private stretch(begin: number, duration: number) {
    const frames = this.squashFrames([0, -0.12, -0.12, 0.05, 0], [0, 0.35, 0.6, 0.82, 1]);
    ["ease-out", "linear", "ease-in", "ease-out"].forEach((easing, index) => {
      frames[index]!.easing = easing;
    });
    this.play(this.squasher, frames, { key: "stretch", duration, begin });
  }

  /** Its eyes through `shapes` in turn, a frame each: its own, shut (their bottom row) or wide open. */
  private eyesThrough(key: string, shapes: ("own" | "shut" | "wide")[], offsets: number[], duration: number) {
    const own = EXPRESSIONS[this.mood];
    for (const [eye, base, right] of [
      [this.leftEye, own.left, false],
      [this.rightEye, own.right, true],
    ] as const) {
      const d = (shape: "own" | "shut" | "wide") =>
        shape === "own"
          ? this.eyeD(base, right)
          : shape === "shut"
            ? this.blinkD(base, right)
            : this.eyeD("wide", right);
      const glint = (shape: "own" | "shut" | "wide") =>
        shape === "own" ? this.glintD(base, right) : shape === "shut" ? "M0 0" : this.glintD("wide", right);
      this.play(
        eye.path,
        shapes.map((shape, index) => ({ d: `path("${d(shape)}")`, offset: offsets[index]!, easing: "step-end" })),
        { key, duration },
      );
      this.play(
        eye.glint,
        shapes.map((shape, index) => ({ d: `path("${glint(shape)}")`, offset: offsets[index]!, easing: "step-end" })),
        { key, duration },
      );
    }
  }

  // MARK: Reactions

  /**
   * A short reaction to something the island saw happen, over the face it keeps.
   * `lift` is how high a hop may take it where it stands. With reduced motion it
   * only changes face.
   */
  react(reaction: MascotReaction, lift: number, sign?: MascotSign | null) {
    if (this.size <= 0) return;
    // Whatever it is, it wakes up for it.
    if (this.dozed && reaction !== "wakeUp") this.setMood("idle", !this.reduceMotion);
    this.blinks = 0;
    const now = mediaTime();
    const shown = sign === undefined ? REACTION_SIGN[reaction] : sign;
    // Long enough to read, however short the reaction.
    if (shown) this.showSign(shown, Math.max(SIGN_LEAST, REACTION_LENGTH[reaction] + 0.2));
    if (this.reduceMotion) {
      if (reaction === "celebrate" || reaction === "wakeUp") this.flashFace("happy", 1);
      else if (reaction === "love") this.flashFace("love", 1.2);
      else if (reaction === "surprised" || reaction === "flash") this.flashFace("surprised", 0.8);
      else if (reaction === "confused") this.flashFace("confused", 1.1);
      else if (reaction === "yawn" || reaction === "hush") this.flashFace("sleepy", 1.1);
      else if (reaction === "perk" || reaction === "bounce") this.flashFace("alert", 1);
      else if (reaction === "ready") this.flashFace("determined", 1);
      else this.flashFace("happy", 1.4);
      return;
    }
    switch (reaction) {
      case "celebrate":
        this.hop(lift);
        this.flashFace("happy", 1);
        break;
      case "love":
        this.flashFace("love", 1.4);
        this.heartbeat(now + 0.22);
        break;
      case "surprised":
        this.flashFace("surprised", 0.9);
        this.hop(lift * 0.7);
        break;
      case "flash":
        // Squeezed shut, then wide open, as a camera's flash goes off.
        this.eyesThrough("flashBlink", ["own", "shut", "shut", "wide", "own"], [0, 0.18, 0.42, 0.7, 1], 0.45);
        this.pop();
        this.pauseBlinking(0.5);
        break;
      case "confused":
        this.flashFace("confused", 1.2);
        this.wobble();
        break;
      case "wakeUp":
        // Heavy eyes, a stretch, and a glad face.
        if (this.dozed) this.setMood("idle", false);
        this.flashFace("sleepy", 0.7);
        this.stretch(now + 0.35, 0.6);
        this.flashFace("happy", 0.9, now + 0.7, "flashAfter");
        break;
      case "yawn":
        this.flashFace("sleepy", 1.2);
        this.stretch(now + 0.1, 0.9);
        break;
      case "perk":
        this.flashFace("alert", 1);
        this.hop(lift * 0.55);
        break;
      case "bounce": {
        // Time to go: two quick hops, the second lower, and a small rebound,
        // squashing as it lands and stretching to leave again.
        this.flashFace("alert", REACTION_LENGTH.bounce);
        const height = Math.max(0, Math.min(lift * 0.6, this.headroom));
        const heights = [0, -height, 0, -height * 0.7, 0, -height * 0.15, 0];
        const times = [0, 0.14, 0.32, 0.46, 0.63, 0.75, 0.88];
        this.play(
          this.hopper,
          [
            ...heights.map((y, index): Keyframe => ({
              translate: `0px ${y}px`,
              offset: times[index]!,
              easing: index % 2 === 0 ? "ease-out" : "ease-in",
            })),
            { translate: "0px 0px", offset: 1 },
          ],
          { key: "hop", duration: 0.95 },
        );
        this.play(
          this.squasher,
          [
            ...this.squashFrames(
              [0, -0.12, 0, 0.14, -0.1, 0, 0.12, 0, 0.04, 0],
              [0, 0.04, 0.14, 0.32, 0.36, 0.46, 0.63, 0.7, 0.8, 0.88],
              height,
            ),
            { transform: this.squashed(0), offset: 1 },
          ],
          { key: "squash", duration: 0.95 },
        );
        break;
      }
      case "hush":
        // Eyes shut for a moment as it ducks, then back.
        this.eyesThrough("hush", ["own", "shut", "shut", "own"], [0, 0.22, 0.78, 1], 0.95);
        this.play(this.squasher, this.squashFrames([0, 0.1, 0.1, -0.03, 0], [0, 0.25, 0.7, 0.88, 1]), {
          key: "duck",
          duration: 0.95,
        });
        this.pauseBlinking(1);
        break;
      case "ready":
        this.flashFace("determined", 1);
        // A nod: down a little, up past where it was, and settled.
        this.play(this.squasher, this.squashFrames([0, 0.1, -0.06, 0], [0, 0.3, 0.65, 1]), {
          key: "nod",
          duration: 0.5,
          begin: now + 0.12,
        });
        break;
      case "groove": {
        // It hears the music: smiling eyes, a bob on every beat and a lean one
        // way and the other, landing a little squashed.
        const length = REACTION_LENGTH.groove;
        this.flashFace("happy", length);
        const beats = 4;
        const height = Math.max(0, Math.min(lift * 0.45, this.headroom));
        const bob: Keyframe[] = [];
        const sway: Keyframe[] = [];
        const land: Keyframe[] = [];
        for (let step = 0; step <= beats * 2; step++) {
          const offset = step / (beats * 2);
          const up = step % 2 === 1;
          bob.push({ translate: `0px ${up ? -height : 0}px`, offset, easing: step % 2 === 0 ? "ease-out" : "ease-in" });
          sway.push({ translate: `${up ? (step % 4 === 1 ? this.cell() : -this.cell()) : 0}px 0px`, offset });
          land.push({
            transform: this.squashed(up ? -0.05 : step === 0 || step === beats * 2 ? 0 : 0.07, height),
            offset,
          });
        }
        this.play(this.hopper, bob, { key: "hop", duration: length });
        this.play(this.tilter, sway, { key: "wobble", duration: length, easing: EASE_IN_OUT });
        this.play(this.squasher, land, { key: "squash", duration: length });
        break;
      }
    }
  }

  /** Shows another face for a moment and comes back to its own, without changing the face it keeps. */
  private flashFace(mood: MascotMood, duration: number, begin?: number, key = "flash") {
    const expression = EXPRESSIONS[mood];
    const own = EXPRESSIONS[this.mood];
    for (const [eye, shape, base, right] of [
      [this.leftEye, expression.left, own.left, false],
      [this.rightEye, expression.right, own.right, true],
    ] as const) {
      const back = `path("${this.eyeD(base, right)}")`;
      const to = `path("${this.eyeD(shape, right)}")`;
      // One shown now leaves from the eyes on screen rather than its own face for a frame.
      const from = begin === undefined ? this.pathValue(eye.path) : back;
      const step = this.reduceMotion ? "step-end" : "linear";
      this.play(
        eye.path,
        [
          { d: from, offset: 0, easing: step },
          { d: to, offset: 0.15, easing: step },
          { d: to, offset: 0.85, easing: step },
          { d: back, offset: 1 },
        ],
        { key, duration, begin },
      );
      const glintBack = `path("${this.glintD(base, right)}")`;
      const glintTo = `path("${this.glintD(shape, right)}")`;
      const glintFrom = begin === undefined ? this.pathValue(eye.glint) : glintBack;
      this.play(
        eye.glint,
        [
          { d: glintFrom, offset: 0, easing: step },
          { d: glintTo, offset: 0.15, easing: step },
          { d: glintTo, offset: 0.85, easing: step },
          { d: glintBack, offset: 1 },
        ],
        { key, duration, begin },
      );
    }
    this.pauseBlinking(duration, begin);
  }

  // MARK: Poses and signs

  /** The figure in `pose` for `duration`, over the one at rest, and back. */
  private showPose(pose: PixelPose, duration: number, begin?: number) {
    const frame = this.poseFrames.get(pose);
    if (!frame || duration <= 0) return;
    // Only from `begin`: filled back to now, a greeting's wave would show all the way there.
    for (const other of this.poseFrames.values()) if (other !== frame) this.stop(other, "pose");
    this.play(frame, [{ opacity: 1 }, { opacity: 1 }], { key: "pose", duration, begin });
    this.play(this.body, [{ opacity: 0 }, { opacity: 0 }], { key: "pose", duration, begin });
  }

  /** Takes the pose `sign` asks for, lights its eyes up in its colour and shows its icon beside its head. */
  private showSign(sign: MascotSign, duration: number) {
    const look = SIGN_LOOK[sign];
    if (look.pose !== "rest") this.showPose(look.pose, duration);
    if (look.tint) {
      for (const path of [this.leftEye.path, this.rightEye.path]) {
        this.play(
          path,
          [
            { fill: EYE_COLOR, offset: 0 },
            { fill: look.tint, offset: 0.08 },
            { fill: look.tint, offset: 0.88 },
            { fill: EYE_COLOR, offset: 1 },
          ],
          { key: "tint", duration },
        );
      }
    }
    const icon = this.showsSigns ? signIcon(sign) : null;
    if (!icon) return;
    this.placeIcon(icon);
    const cell = this.cell();
    // It pops up beside its head from two cells lower, a cell at a time as
    // pixel art moves, stays, and fades where it is: never above the tip of
    // its mask, so never nearer the island's top than the figure itself.
    const frames: Keyframe[] = this.reduceMotion
      ? [
          { opacity: 0, offset: 0 },
          { opacity: 1, offset: 0.06 },
          { opacity: 1, offset: 0.85 },
          { opacity: 0, offset: 1 },
        ]
      : [
          { opacity: 0, translate: `0px ${2 * cell}px`, offset: 0, easing: "step-end" },
          { opacity: 1, translate: `0px ${2 * cell}px`, offset: 0.04, easing: "step-end" },
          { opacity: 1, translate: `0px ${cell}px`, offset: 0.08, easing: "step-end" },
          { opacity: 1, translate: "0px 0px", offset: 0.12 },
          { opacity: 1, translate: "0px 0px", offset: 0.82 },
          { opacity: 0, translate: "0px 0px", offset: 1 },
        ];
    this.play(this.signLayer, frames, { key: "sign", duration });
  }

  /** Puts `icon` beside its head, on the side it shows signs, whole cells from its box's corner. */
  private placeIcon(icon: SignIcon) {
    const cell = this.cell();
    const place = signPlace(icon, this.signSide);
    paintSign(this.signImage, icon);
    this.signLayer.style.left = `${(place.x - FRAME_CELLS) * cell}px`;
    this.signLayer.style.top = `${(place.y - FRAME_CELLS) * cell}px`;
    this.signLayer.style.width = `${icon.width * cell}px`;
    this.signLayer.style.height = `${icon.height * cell}px`;
  }

  /** Dozing on its own, z's drift up beside its head, a cell at a time, until something wakes it. */
  private snore() {
    const icon = this.showsSigns && !this.reduceMotion ? signIcon("zzz") : null;
    if (!icon) return;
    this.placeIcon(icon);
    const cell = this.cell();
    const rise = (cells: number) => `0px ${cells * cell}px`;
    this.play(
      this.signLayer,
      [
        { opacity: 0, translate: rise(3), offset: 0, easing: "step-end" },
        { opacity: 0.9, translate: rise(3), offset: 0.08, easing: "step-end" },
        { opacity: 0.9, translate: rise(2), offset: 0.32, easing: "step-end" },
        { opacity: 0.9, translate: rise(1), offset: 0.56 },
        { opacity: 0.9, translate: rise(0), offset: 0.8 },
        { opacity: 0, translate: rise(0), offset: 1 },
      ],
      { key: "sign", duration: 2.6, iterations: Infinity },
    );
  }

  // MARK: Visits

  /**
   * Plays a stroll that began at `start`, from where it should be now. `baseline`
   * is the height of its centre in its parent. With reduced motion it does not
   * walk, and greets at `stand` instead. `holdsEnd` keeps it where the visit
   * ends, out of sight, until what comes next takes over.
   */
  playVisit(
    path: MascotPath,
    greeting: MascotMood,
    baseline: number,
    stand: { x: number; y: number },
    start: number,
    holdsEnd = false,
    standing: { x: number; y: number } | null = null,
  ) {
    if (this.size <= 0 || path.duration <= 0 || path.x.length !== path.keyTimes.length) return;
    const now = mediaTime();
    // One that already ended out of sight still holds its last frame.
    if (now >= start + path.duration && !(holdsEnd && !this.reduceMotion)) return;
    this.visitEnds = start + path.duration;
    // Where it stands still (its own place, a cameo's), its cells land on device pixels too.
    const shift = this.pixelShift;
    const position = (x: number, y: number) =>
      `translate(${x - this.size / 2 + shift.x}px, ${y - this.size / 2 + shift.y}px)`;
    const greet = path.greeting[1] - path.greeting[0];
    if (this.reduceMotion) {
      // No stroll: it fades in where it would greet, says hello and fades out.
      this.play(this.root, [{ transform: position(stand.x, stand.y) }, { transform: position(stand.x, stand.y) }], {
        key: "visit",
        duration: path.duration,
        begin: start,
      });
      if (!standing || standing.x !== stand.x || standing.y !== stand.y) {
        // Staying on from where it stood, it only fades out at the end.
        const inPlace = Math.abs((path.x[0] ?? Infinity) - stand.x) < 0.5;
        this.play(
          this.root,
          [
            { opacity: inPlace ? 1 : 0, offset: 0 },
            { opacity: 1, offset: 0.12 },
            { opacity: 1, offset: 0.88 },
            { opacity: 0, offset: 1 },
          ],
          { key: "visitFade", duration: path.duration, begin: start },
        );
      }
      if (greet > 0) this.flashFace(greeting, greet, start + path.greeting[0]);
      return;
    }
    const walk: Keyframe[] = path.x.map((x, index) => ({
      transform: position(x, baseline - path.lift[index]!),
      offset: path.keyTimes[index]!,
    }));
    this.play(this.root, walk, {
      key: "visit",
      duration: path.duration,
      begin: start,
      fill: holdsEnd ? "forwards" : "none",
    });
    this.play(
      this.squasher,
      path.squash.map((squash, index) => ({
        transform: this.squashed(squash, path.lift[index]),
        offset: path.keyTimes[index]!,
      })),
      { key: "visit", duration: path.duration, begin: start },
    );
    this.walk(path, start);
    this.play(
      this.faceLayer,
      path.gaze.map((gaze, index) => ({ translate: `${gaze * this.size}px`, offset: path.keyTimes[index]! })),
      { key: "visit", duration: path.duration, begin: start },
    );
    // The head turns the way it walks.
    const resting = this.yaw;
    this.turnHead(
      path.gaze.map((gaze) => yawForGaze(gaze)),
      path.duration,
      path.keyTimes,
      start,
      "visit",
    );
    this.showYaw(resting);
    // Its eyes are for the way ahead while it walks.
    this.lookAhead();
    if (greet > 0) {
      this.flashFace(greeting, greet, start + path.greeting[0]);
      this.showPose("wave", greet, start + path.greeting[0]);
    }
    // No blink while it walks, as the face it shows is the greeting's.
    this.pauseBlinking(start + path.duration - now);
  }

  /** Its walk's two frames. */
  private walkFrames(): HTMLCanvasElement[] {
    return WALK_POSES.map((pose) => this.poseFrames.get(pose)!);
  }

  /**
   * Its legs walk while a stroll moves it along the ground: a foot up, then
   * the other, a step every `STEP` seconds, standing still in between and
   * while it hops through the air or says hello.
   */
  private walk(path: MascotPath, start: number) {
    const STEP = 0.14;
    const count = path.keyTimes.length;
    if (count < 2 || this.reduceMotion) return;
    const states: (PixelPose | null)[] = [];
    for (let index = 0; index < count; index++) {
      const time = path.keyTimes[index]! * path.duration;
      const before = Math.max(0, index - 1);
      const after = Math.min(count - 1, index + 1);
      const span = (path.keyTimes[after]! - path.keyTimes[before]!) * path.duration;
      const speed = span > 0 ? Math.abs(path.x[after]! - path.x[before]!) / span : 0;
      const greeting = time >= path.greeting[0] && time < path.greeting[1];
      const aloft = path.lift[index]! > Math.max(1, this.cell());
      const walking = speed > this.size * 0.5 && !greeting && !aloft;
      states.push(walking ? WALK_POSES[Math.floor(time / STEP) % 2]! : null);
    }
    if (states.every((state) => state === null)) return;
    const layers: [Element, (state: PixelPose | null) => number][] = [
      [this.body, (state) => (state ? 0 : 1)],
      ...WALK_POSES.map((pose): [Element, (state: PixelPose | null) => number] => [
        this.poseFrames.get(pose)!,
        (state) => (state === pose ? 1 : 0),
      ]),
    ];
    for (const [layer, opacity] of layers) {
      const frames: Keyframe[] = [];
      let last: number | null = null;
      states.forEach((state, index) => {
        const value = opacity(state);
        if (value === last) return;
        last = value;
        frames.push({ opacity: value, offset: path.keyTimes[index]!, easing: "step-end" });
      });
      frames.push({ opacity: last ?? 1, offset: 1 });
      if (frames[0]!.offset !== 0) frames.unshift({ opacity: opacity(null), offset: 0, easing: "step-end" });
      this.play(layer, frames, { key: "visit", duration: path.duration, begin: start });
    }
  }

  /** What the view adds to where it stands so its cells land on the screen's pixels. */
  pixelShift = { x: 0, y: 0 };

  // MARK: Blinking

  setIdles(idles: boolean) {
    if (idles === this.idles) return;
    this.idles = idles;
    if (!idles) {
      this.stopBlinking();
      if (this.dozed) this.setMood("idle", false);
    } else this.syncBlinking();
  }

  /** Wakes it from a long rest. A face shown sleepy on purpose stays. */
  wake(animated: boolean) {
    this.blinks = 0;
    if (this.dozed) this.setMood("idle", animated);
  }

  private syncBlinking() {
    if (!this.idles || !moodBlinks(this.mood) || this.size <= 0) {
      this.stopBlinking();
      return;
    }
    if (!this.blinkAnimation) this.scheduleBlink();
  }

  private stopBlinking() {
    if (this.blinkAnimation) this.blinkAnimation.onfinish = null;
    this.blinkAnimation = null;
    for (const eye of [this.leftEye, this.rightEye]) {
      this.stop(eye.path, "blink");
      this.stop(eye.glint, "blink");
    }
    // A glance on its way goes with the blink it led to; one under way
    // finishes, so the eyes never jump.
    const glance = this.running.get(this.attention)?.get("idleGlance");
    if (glance && glance.effect?.getComputedTiming().progress == null) this.stop(this.attention, "idleGlance");
  }

  private pauseBlinking(duration: number, begin?: number) {
    this.blinksResume = Math.max(this.blinksResume, (begin ?? mediaTime()) + Math.max(0, duration));
    if (!this.idles) return;
    this.stopBlinking();
    this.syncBlinking();
  }

  /** One blink, a few seconds from now. It starts the next when it ends, so blinking costs nothing in between. */
  private scheduleBlink() {
    const now = mediaTime();
    const [low, high] = blinkInterval(this.lowPower);
    const delay = Math.max(0, this.blinksResume - now) + low + Math.random() * (high - low);
    const twice = Math.random() < 0.18;
    // Pixel eyes don't squash shut: they drop to their bottom row for a frame or two and open again.
    const shapes: ("own" | "shut")[] = twice
      ? ["own", "shut", "own", "own", "shut", "own"]
      : ["own", "shut", "own", "own"];
    const offsets = twice ? [0, 0.16, 0.38, 0.56, 0.72, 0.94] : [0, 0.2, 0.75, 1];
    const begin = now + delay;
    const duration = twice ? 0.48 : 0.2;
    // Now and then its eyes wander to one side, and the blink comes as they find
    // their way back. Not while they follow something.
    if (!twice && !this.reduceMotion && now - this.attended > 3 && Math.random() < GLANCE_CHANCE) {
      const away = (Math.random() < 0.5 ? 1 : -1) * this.cells(this.size * 0.12);
      this.play(
        this.attention,
        [
          { translate: "0px", offset: 0, easing: SETTLE },
          { translate: `${away}px`, offset: 0.2, easing: "linear" },
          { translate: `${away}px`, offset: 0.8, easing: EASE_IN_OUT },
          { translate: "0px", offset: 1 },
        ],
        { key: "idleGlance", duration: 1.3, begin: begin - 1.1 },
      );
      const rest = this.yaw;
      const aside = yawForGaze(EXPRESSIONS[this.mood].gaze.x + away / Math.max(1, this.size));
      this.turnHead([rest, aside, aside, rest], 1.3, [0, 0.2, 0.8, 1], begin - 1.1, "turnGlance");
    }
    const own = EXPRESSIONS[this.mood];
    let blink: Animation | null = null;
    for (const [eye, base, right] of [
      [this.leftEye, own.left, false],
      [this.rightEye, own.right, true],
    ] as const) {
      const d = (shape: "own" | "shut") =>
        `path("${shape === "own" ? this.eyeD(base, right) : this.blinkD(base, right)}")`;
      const glint = (shape: "own" | "shut") => `path("${shape === "own" ? this.glintD(base, right) : "M0 0"}")`;
      const frames = (draw: (shape: "own" | "shut") => string) =>
        shapes.map((shape, index): Keyframe => ({ d: draw(shape), offset: offsets[index]!, easing: "step-end" }));
      const animation = this.play(eye.path, frames(d), { key: "blink", duration, begin });
      this.play(eye.glint, frames(glint), { key: "blink", duration, begin });
      blink ??= animation;
    }
    this.blinkAnimation = blink;
    blink!.onfinish = () => this.blinkDidStop(blink!);
  }

  private blinkDidStop(animation: Animation) {
    if (animation !== this.blinkAnimation || !this.idles) return;
    this.blinkAnimation = null;
    for (const eye of [this.leftEye, this.rightEye]) {
      this.running.get(eye.path)?.delete("blink");
      this.running.get(eye.glint)?.delete("blink");
    }
    this.blinks++;
    // A long rest makes its eyes heavy, and it stops blinking then.
    if (this.mood === "idle" && this.blinks >= blinksBeforeSleep(new Date().getHours())) {
      this.setMood("sleepy", true);
      this.dozed = true;
      this.snore();
      return;
    }
    this.syncBlinking();
  }
}
