// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The snow of the open island: flakes that fall, land and pile up on every
// card and on the floor, and what the pointer does to them. It ploughs a
// drift, a press shakes a card clean, and a drag rolls a snowball to throw
// (FestiveSnow.swift). Only arithmetic here, in points; Scene.tsx draws it.

/** Piles are built from cells this big, as the figures' pixels are. */
export const CELL = 2;

export type GroundKind = "card" | "shelf" | "floor";

/** Something snow lies on, where it is now. */
export interface Ground {
  key: string | number;
  kind: GroundKind;
  x: number;
  y: number;
  width: number;
  /** A card's height, behind which flakes are dimmer; 0 for the others. */
  height: number;
  /** A card's corner, which snow lies along, or the floor's, which rises. */
  radius: number;
  /** 0…1: a card fades with its list's ends. */
  alpha: number;
  /** Cells of snow under a shelf that nothing holds up. */
  under?: number;
}

export interface Pile extends Ground {
  /** Cells of snow in each column. */
  heights: Float32Array;
  /** How far under `y` the ground is in each column, in points; NaN where no snow holds. */
  ground: Float32Array;
  natural: Float32Array;
  most: number;
  seed: number;
}

export interface Flake {
  x: number;
  y: number;
  fall: number;
  phase: number;
  /** Far flakes are one point wide and never land. */
  far: boolean;
  /** How many cards a near flake falls past before it lands on one. */
  passes: number;
}

/** Snow thrown by the pointer, a shaken card or a ball. */
export interface Clump {
  x: number;
  y: number;
  vx: number;
  vy: number;
  size: number;
  /** Cells it adds where it lands. */
  mass: number;
  age: number;
}

export interface Ball {
  x: number;
  y: number;
  vx: number;
  vy: number;
  mass: number;
  held: boolean;
  /** Turns as it rolls, for its shading. */
  angle: number;
}

/** What a ball can hit, in points. */
export interface Target {
  x: number;
  y: number;
  width: number;
  height: number;
}

const MOST: Record<GroundKind, number> = { card: 2, shelf: 4, floor: 8 };
/** The steepest a drift stands, in cells between two columns. */
const SLOPE: Record<GroundKind, number> = { card: 0.5, shelf: 0.6, floor: 0.75 };
const GRAVITY = 620;
const MOST_CLUMPS = 260;
const FLAKE_MASS = 0.34;
/** How a landing piece spreads over its column and the two on either side. */
const SPREAD = [0.1, 0.2, 0.4, 0.2, 0.1];
/** How fast a cleared place snows over, and an overfull one sinks, a second. */
const REGROW = 0.045;
const SINK = 0.02;
/** Points the pointer goes at most between two looks at the snow under it. */
const STRIDE = 8;

export const ballRadius = (mass: number) => Math.min(13, 3 + Math.sqrt(Math.max(0, mass)) * 0.72);

/** How far below the top of a round corner its outline is, `inset` points in from the side. */
function cornerDrop(radius: number, inset: number): number {
  if (inset >= radius) return 0;
  const across = radius - inset;
  return radius - Math.sqrt(Math.max(0, radius * radius - across * across));
}

/** The lie of the snow before anyone touches it: waves, thinning out at both ends. */
export function naturalHeight(kind: GroundKind, most: number, column: number, columns: number, seed: number): number {
  const end = Math.min(column, columns - 1 - column);
  const wave = 0.5 + 0.3 * Math.sin(column * 0.13 + seed) + 0.2 * Math.sin(column * 0.051 + seed * 2.7);
  if (kind === "floor") return most * (0.2 + 0.4 * wave) + Math.max(0, 1 - end / 26) * 1.4;
  if (kind === "shelf") {
    const share = (column + 0.5) / columns;
    return most * (0.25 + 0.5 * wave) * Math.min(1, Math.sin(Math.PI * share) * 1.5);
  }
  // A card's is patchy: thick here, bare there.
  return Math.max(0, 2.9 * wave - 0.4) * Math.min(1, (end + 1) / 4);
}

/** A shelf in the air is a small cloud: the middle, half width and depth of each puff under it. */
const PUFFS = [
  [0.2, 0.2, 0.6],
  [0.48, 0.3, 1],
  [0.79, 0.21, 0.7],
] as const;

/** How many cells the snow in a column hangs over a card's edge, as icing does, or under a shelf. */
export function hangAt(pile: Pile, column: number): number {
  const { heights, ground, seed } = pile;
  if (pile.kind === "shelf") {
    const share = (column + 0.5) / heights.length;
    const deep = PUFFS.map(
      ([middle, half, depth]) => depth * Math.sqrt(Math.max(0, 1 - ((share - middle) / half) ** 2)),
    );
    return Math.round((pile.under ?? 0) * Math.max(...deep));
  }
  if (pile.kind !== "card" || column < 1 || column > heights.length - 2 || ground[column] !== 0) return 0;
  if (Math.min(heights[column - 1]!, heights[column]!, heights[column + 1]!) < 0.6) return 0;
  const wave = 0.45 + 0.8 * Math.sin(column * 0.31 + seed * 5) + 0.6 * Math.sin(column * 0.117 + seed * 3.1);
  return Math.max(0, Math.min(2, Math.round(wave)));
}

export function makePile(ground: Ground, seed: number): Pile {
  const columns = Math.max(1, Math.floor(ground.width / CELL));
  const most = MOST[ground.kind];
  const pile: Pile = {
    ...ground,
    heights: new Float32Array(columns),
    ground: new Float32Array(columns),
    natural: new Float32Array(columns),
    most,
    seed,
  };
  for (let column = 0; column < columns; column++) {
    const inset = Math.min(column + 0.5, columns - column - 0.5) * CELL;
    if (ground.kind === "card") {
      // Snow holds from where the corner is flat enough.
      pile.ground[column] = inset < ground.radius * 0.36 ? Number.NaN : cornerDrop(ground.radius, inset);
    } else if (ground.kind === "floor") {
      pile.ground[column] = -cornerDrop(ground.radius, inset);
    }
    pile.natural[column] = Number.isNaN(pile.ground[column]!)
      ? 0
      : Math.min(most, naturalHeight(ground.kind, most, column, columns, seed));
    pile.heights[column] = pile.natural[column]!;
  }
  if (ground.kind === "card") {
    // The first cells that hold are thin, whatever the corner's size.
    const first = pile.ground.findIndex((value) => !Number.isNaN(value));
    for (let i = 0; i < 4 && first >= 0; i++) {
      for (const column of [first + i, columns - 1 - first - i]) {
        if (column < 0 || column >= columns) continue;
        pile.natural[column] = Math.min(pile.natural[column]!, 0.5 + i * 0.5);
        pile.heights[column] = pile.natural[column]!;
      }
    }
  }
  return pile;
}

/** Where the snow's surface is in a column, in points. */
export const surfaceAt = (pile: Pile, column: number): number =>
  pile.y + (pile.ground[column] || 0) - pile.heights[column]! * CELL;

export const columnAt = (pile: Pile, x: number): number => Math.floor((x - pile.x) / CELL);

/** Places on the way of a move, as what is left to its end: a quick hand is seen only now and then. */
function* wayTo(dx: number, dy: number): Generator<[number, number]> {
  const steps = Math.ceil(Math.hypot(dx, dy) / STRIDE);
  for (let left = steps - 1; left >= 0; left--) yield [(dx * left) / steps, (dy * left) / steps];
}

const holds = (pile: Pile, column: number) =>
  column >= 0 && column < pile.heights.length && !Number.isNaN(pile.ground[column]!);

export class SnowField {
  width = 0;
  height = 0;
  readonly piles = new Map<string | number, Pile>();
  flakes: Flake[] = [];
  clumps: Clump[] = [];
  ball: Ball | null = null;
  target: Target | null = null;
  /** Called when a ball hits the target: from the left or the right, and how big it was. */
  onHit: ((from: -1 | 1, mass: number) => void) | null = null;
  /** No flakes fall and nothing flies: Battery Saver leaves the drifts, reduced motion too. */
  snowing = true;
  flying = true;
  private time = 0;
  private loose = 0;

  constructor(private readonly random: () => number = Math.random) {}

  /** Takes in where everything lies now. Drifts keep their snow as cards move, and a new card starts with its own. */
  lay(width: number, height: number, grounds: readonly Ground[]) {
    this.width = width;
    this.height = height;
    const keys = new Set<string | number>();
    grounds.forEach((ground, index) => {
      keys.add(ground.key);
      const old = this.piles.get(ground.key);
      const columns = Math.max(1, Math.floor(ground.width / CELL));
      if (old && old.heights.length === columns && old.radius === ground.radius) {
        Object.assign(old, ground);
        return;
      }
      const pile = makePile(ground, old?.seed ?? index * 1.9 + ground.width * 0.013);
      if (old) {
        // Resized: the drift stretches with it.
        for (let column = 0; column < columns; column++) {
          const from = Math.min(old.heights.length - 1, Math.floor((column / columns) * old.heights.length));
          if (!Number.isNaN(pile.ground[column]!)) pile.heights[column] = old.heights[from]!;
        }
      }
      this.piles.set(ground.key, pile);
    });
    for (const key of this.piles.keys()) if (!keys.has(key)) this.piles.delete(key);
  }

  /** The wind at a moment, in points a second. */
  wind(time = this.time) {
    return Math.sin(time * 0.23) * 5 + Math.sin(time * 0.071 + 1.3) * 7;
  }

  /** Flakes for this much sky, already spread over it. */
  fill() {
    const area = this.width * this.height;
    const near = Math.min(80, Math.round(area / 3800));
    const far = Math.min(140, Math.round(area / 2000));
    while (this.flakes.length < near + far) this.flakes.push(this.flake(this.flakes.length >= near, true));
    this.flakes.length = near + far;
  }

  private flake(far: boolean, anywhere: boolean): Flake {
    return {
      x: this.random() * this.width,
      y: anywhere ? this.random() * this.height : -4 - this.random() * 20,
      fall: far ? 9 + this.random() * 9 : 20 + this.random() * 15,
      phase: this.random() * Math.PI * 2,
      far,
      passes: Math.floor(this.random() * (this.piles.size + 1)),
    };
  }

  /** Whether anything still moves by itself. */
  get busy() {
    return this.clumps.length > 0 || this.ball !== null || this.loose > 0;
  }

  step(seconds: number) {
    const dt = Math.min(0.05, seconds);
    this.time += dt;
    if (this.snowing) this.fall(dt);
    this.throwOn(dt);
    this.roll(dt);
    this.settle(dt);
    if (this.loose > 0) this.loose = Math.max(0, this.loose - dt);
  }

  private fall(dt: number) {
    const wind = this.wind();
    for (let i = 0; i < this.flakes.length; i++) {
      const flake = this.flakes[i]!;
      const before = flake.y;
      flake.x += (wind * (flake.far ? 0.45 : 1) + Math.sin(this.time * 1.1 + flake.phase) * 7) * dt;
      flake.y += flake.fall * dt;
      if (flake.x < -4) flake.x += this.width + 8;
      else if (flake.x > this.width + 4) flake.x -= this.width + 8;
      if (flake.far) {
        if (flake.y > this.height + 4) this.flakes[i] = this.flake(true, false);
        continue;
      }
      const landed = this.landing(flake.x, before, flake.y, (pile) => pile.kind !== "card" || flake.passes-- <= 0);
      if (landed) {
        this.pile(landed.pile, landed.column, FLAKE_MASS);
        this.flakes[i] = this.flake(false, false);
      } else if (flake.y > this.height + 4) this.flakes[i] = this.flake(false, false);
    }
  }

  /** The pile something falling from `before` to `after` meets, if any. */
  private landing(x: number, before: number, after: number, stops: (pile: Pile) => boolean) {
    for (const pile of this.piles.values()) {
      if (pile.alpha < 0.5) continue;
      const column = columnAt(pile, x);
      if (!holds(pile, column)) continue;
      const surface = surfaceAt(pile, column);
      if (before < surface && after >= surface && stops(pile)) return { pile, column };
    }
    return null;
  }

  /** Lays `mass` cells around a column, up to what holds there. */
  private pile(pile: Pile, column: number, mass: number) {
    SPREAD.forEach((share, i) => {
      const at = column + i - 2;
      if (!holds(pile, at)) return;
      const room = pile.most * 1.5 - pile.heights[at]!;
      pile.heights[at]! += Math.max(0, Math.min(room, mass * share));
    });
  }

  private throwOn(dt: number) {
    const kept: Clump[] = [];
    for (const clump of this.clumps) {
      clump.age += dt;
      const before = clump.y;
      clump.vy += GRAVITY * dt;
      clump.vx *= 1 - 1.1 * dt;
      clump.x += clump.vx * dt;
      clump.y += clump.vy * dt;
      if (clump.age > 3 || clump.y > this.height + 6 || clump.x < -6 || clump.x > this.width + 6) continue;
      // What a card loses falls past the others, down to the floor.
      const landed = clump.vy > 0 ? this.landing(clump.x, before, clump.y, (pile) => pile.kind !== "card") : null;
      if (landed) this.pile(landed.pile, landed.column, clump.mass);
      else kept.push(clump);
    }
    this.clumps = kept;
  }

  private throwClump(x: number, y: number, vx: number, vy: number, mass: number) {
    if (!this.flying || this.clumps.length >= MOST_CLUMPS) return;
    this.clumps.push({ x, y, vx, vy, mass, age: 0, size: mass > 0.8 ? CELL : 1 + Math.round(this.random()) });
  }

  private settle(dt: number) {
    for (const pile of this.piles.values()) {
      const { heights, natural, ground } = pile;
      const slope = SLOPE[pile.kind];
      for (let column = 0; column < heights.length; column++) {
        if (Number.isNaN(ground[column]!)) {
          heights[column] = 0;
          continue;
        }
        const next = column + 1;
        if (next < heights.length && !Number.isNaN(ground[next]!)) {
          const lean = heights[column]! - heights[next]!;
          if (Math.abs(lean) > slope) {
            const moved = (Math.abs(lean) - slope) * Math.min(0.5, dt * 9) * Math.sign(lean);
            heights[column]! -= moved;
            heights[next]! += moved;
          }
        }
        const missing = natural[column]! - heights[column]!;
        if (missing > 0) heights[column]! += this.snowing ? Math.min(missing, REGROW * dt) : 0;
        else heights[column]! += Math.max(missing, -SINK * dt * (heights[column]! > pile.most ? 12 : 1));
      }
    }
  }

  // MARK: Playing

  /**
   * The pointer goes through the snow to `x`, `y`, having moved by `dx`,
   * `dy`: it pushes a heap ahead of itself and some of it flies.
   */
  brush(x: number, y: number, dx: number, dy: number) {
    const speed = Math.hypot(dx, dy);
    if (speed < 0.5) return;
    this.blow(x, y, dx, dy);
    for (const [backX, backY] of wayTo(dx, dy)) this.sweep(x - backX, y - backY, dx, dy, speed);
  }

  private sweep(x: number, y: number, dx: number, dy: number, speed: number) {
    const ahead = dx === 0 ? 0 : Math.sign(dx);
    for (const pile of this.piles.values()) {
      if (pile.alpha < 0.5) continue;
      const middle = columnAt(pile, x);
      const reach = 5;
      if (middle < -reach || middle >= pile.heights.length + reach) continue;
      let pushed = 0;
      for (let column = middle - reach; column <= middle + reach; column++) {
        if (!holds(pile, column)) continue;
        const surface = surfaceAt(pile, column);
        const floor = pile.y + pile.ground[column]!;
        if (y < surface - 5 || y > floor + 8) continue;
        const depth = Math.min(pile.heights[column]!, (y + 5 - surface) / CELL);
        const near = 1 - ((column - middle) / (reach + 1)) ** 2;
        const taken = Math.max(0, depth) * near * Math.min(1, speed / 7);
        pile.heights[column]! -= taken;
        pushed += taken;
      }
      if (pushed <= 0) continue;
      this.loose = 1.5;
      let flies = pushed * (ahead === 0 ? 1 : 0.3);
      if (ahead !== 0) {
        const share = (pushed - flies) / 4;
        for (let i = 0; i < 4; i++) {
          const column = middle + ahead * (reach + i);
          if (holds(pile, column) && pile.heights[column]! < pile.most * 1.5) pile.heights[column]! += share;
          else flies += share;
        }
      }
      this.spray(x + ahead * reach, y, dx, dy, flies);
    }
  }

  /** Throws `mass` cells up from a place, along with the pointer's move. */
  private spray(x: number, y: number, dx: number, dy: number, mass: number) {
    let left = mass;
    while (left > 0.15) {
      const part = Math.min(left, 0.5 + this.random() * 0.8);
      left -= part;
      const push = Math.min(1, Math.hypot(dx, dy) / 12);
      this.throwClump(
        x + (this.random() - 0.5) * 9,
        y - this.random() * 4,
        dx * 9 * (0.4 + this.random() * 0.9) + (this.random() - 0.5) * 46,
        -40 - this.random() * 110 * push + Math.min(0, dy) * 5,
        part,
      );
    }
  }

  /** Flakes in the air give way to the pointer. */
  private blow(x: number, y: number, dx: number, dy: number) {
    for (const flake of this.flakes) {
      const away = Math.hypot(flake.x - x, flake.y - y);
      if (away > 34) continue;
      const push = (1 - away / 34) * (flake.far ? 0.35 : 0.8);
      flake.x += Math.max(-9, Math.min(9, dx)) * push;
      flake.y += Math.max(-5, Math.min(5, dy)) * push;
    }
  }

  /** A press on a card shakes the snow off it. */
  shake(key: string | number) {
    const pile = this.piles.get(key);
    if (!pile) return;
    this.loose = 1.5;
    for (let column = 0; column < pile.heights.length; column++) {
      const height = pile.heights[column]!;
      if (height < 0.3) continue;
      const taken = height * (0.55 + this.random() * 0.4);
      pile.heights[column] = height - taken;
      if (column % 3 === 0) {
        this.throwClump(
          pile.x + (column + 0.5) * CELL,
          surfaceAt(pile, column) - 1,
          (this.random() - 0.5) * 70,
          -30 - this.random() * 70,
          taken,
        );
      }
    }
  }

  /** A press on free ground: a snowball in the hand. */
  grab(x: number, y: number) {
    if (!this.flying) return;
    this.ball = { x, y, vx: 0, vy: 0, mass: 3, held: true, angle: 0 };
  }

  /** The hand moves: the ball follows and takes up the snow it rolls through. */
  drag(x: number, y: number) {
    const ball = this.ball;
    if (!ball?.held) return;
    const [dx, dy] = [x - ball.x, y - ball.y];
    ball.x = x;
    ball.y = y;
    ball.angle += dx / Math.max(4, ballRadius(ball.mass));
    if (Math.hypot(dx, dy) < 0.5) return;
    for (const [backX, backY] of wayTo(dx, dy)) this.gather(ball, x - backX, y - backY);
  }

  private gather(ball: Ball, x: number, y: number) {
    const radius = ballRadius(ball.mass);
    const reach = Math.ceil(radius / CELL) + 1;
    for (const pile of this.piles.values()) {
      if (pile.alpha < 0.5) continue;
      const middle = columnAt(pile, x);
      for (let column = middle - reach; column <= middle + reach; column++) {
        if (!holds(pile, column)) continue;
        const surface = surfaceAt(pile, column);
        const bottom = y + Math.sqrt(Math.max(0, (radius + 2) ** 2 - ((column - middle) * CELL) ** 2));
        if (bottom < surface || y - radius > pile.y + pile.ground[column]! + 2) continue;
        const taken = Math.min(pile.heights[column]!, (bottom - surface) / CELL) * 0.6;
        pile.heights[column]! -= taken;
        ball.mass = Math.min(230, ball.mass + taken);
        this.loose = 1.5;
      }
    }
  }

  /** The hand lets go at this speed, in points a second. */
  release(vx: number, vy: number) {
    const ball = this.ball;
    if (!ball?.held) return;
    const speed = Math.hypot(vx, vy);
    const share = speed > 1100 ? 1100 / speed : 1;
    ball.held = false;
    ball.vx = vx * share;
    ball.vy = vy * share;
  }

  private roll(dt: number) {
    const ball = this.ball;
    if (!ball || ball.held) return;
    const radius = ballRadius(ball.mass);
    // In small steps, so a fast ball goes through nothing.
    const steps = Math.max(1, Math.ceil((Math.hypot(ball.vx, ball.vy) * dt) / 5));
    for (let i = 0; i < steps; i++) {
      const part = dt / steps;
      ball.vy += GRAVITY * 1.25 * part;
      const before = ball.y;
      ball.x += ball.vx * part;
      ball.y += ball.vy * part;
      ball.angle += (ball.vx * part) / Math.max(4, radius);
      const target = this.target;
      if (
        target &&
        ball.x + radius > target.x &&
        ball.x - radius < target.x + target.width &&
        ball.y + radius > target.y &&
        ball.y - radius < target.y + target.height
      ) {
        this.onHit?.(ball.vx >= 0 ? -1 : 1, ball.mass);
        return this.burst(null);
      }
      if (ball.x < radius || ball.x > this.width - radius) return this.burst(null);
      if (ball.vy > 0) {
        const landed = this.landing(ball.x, before + radius, ball.y + radius, () => true);
        if (landed) return this.burst(landed);
      }
      if (ball.y - radius > this.height) return this.burst(null);
    }
  }

  /** The ball breaks: some of it stays where it landed and the rest flies. */
  private burst(landed: { pile: Pile; column: number } | null) {
    const ball = this.ball;
    if (!ball) return;
    this.ball = null;
    this.loose = 1.5;
    const pieces = Math.min(34, Math.round(7 + ball.mass * 0.35));
    let mass = ball.mass;
    if (landed) {
      const heap = mass * 0.45;
      mass -= heap;
      const spread = Math.max(2, Math.ceil(ballRadius(ball.mass) / CELL));
      for (let i = -spread; i <= spread; i++) {
        const column = landed.column + i;
        if (holds(landed.pile, column))
          this.pile(landed.pile, column, (heap / spread) * (1 - Math.abs(i) / (spread + 1)));
      }
    }
    for (let i = 0; i < pieces; i++) {
      const angle = this.random() * Math.PI * 2;
      const speed = 30 + this.random() * 130;
      this.throwClump(
        ball.x + Math.cos(angle) * 3,
        ball.y + Math.sin(angle) * 3 - 2,
        Math.cos(angle) * speed + ball.vx * (landed ? 0.22 : -0.12),
        Math.sin(angle) * speed * 0.7 - 70 + Math.min(0, ball.vy * 0.1),
        Math.min(2, mass / pieces),
      );
    }
  }

  /** Snow bursting out of a place: the snowman falling apart, or a present opening. */
  puff(x: number, y: number, pieces: number, speed = 120) {
    this.loose = 1.5;
    for (let i = 0; i < pieces; i++) {
      const angle = Math.PI + this.random() * Math.PI;
      const fast = speed * (0.35 + this.random() * 0.75);
      this.throwClump(x + (this.random() - 0.5) * 16, y, Math.cos(angle) * fast, Math.sin(angle) * fast, 0.7);
    }
  }
}
