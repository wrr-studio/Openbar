// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// What crosses the sky of the open island: a far sleigh now and then, and
// the fireworks of New Year's night (FestiveSky.swift).

// MARK: The sleigh

/** Two reindeer, the reins and the sleigh, seen from afar; one letter a point. */
export const SLEIGH: readonly (readonly string[])[] = [
  [
    "..a.a.......a.a.....................",
    "...aa........aa............rr.......",
    "..ddd.......ddd............rw.......",
    "nddd.......dddd...........srrs..gg..",
    "..ddddddd...ddddddd.tttttt.srrsggggs",
    "...dddddd....dddddd.......sssssssss.",
    "...d...d.....d...d.........sssssss..",
    "..d.....d...d.....d......t..t...t...",
    ".........................ttttttttt..",
  ],
  [
    "..a.a.......a.a.....................",
    "...aa........aa............rr.......",
    "..ddd.......ddd............rw.......",
    "nddd.......dddd...........srrs..gg..",
    "..ddddddd...ddddddd.tttttt.srrsggggs",
    "...dddddd....dddddd.......sssssssss.",
    "....d.d.......d.d..........sssssss..",
    "....d.d.......d.d........t..t...t...",
    ".........................ttttttttt..",
  ],
];

export const SLEIGH_COLORS: Record<string, readonly [number, number, number]> = {
  a: [122, 98, 78],
  d: [150, 118, 90],
  n: [255, 82, 72],
  r: [204, 58, 58],
  w: [226, 230, 238],
  g: [196, 158, 74],
  s: [150, 52, 56],
  t: [128, 140, 162],
};
export const SLEIGH_SIZE = { width: 36, height: 9 };

/** One pass across `width` points takes this long, in seconds. */
export const passLength = (width: number) => (width + 2 * SLEIGH_SIZE.width) / 74;

/** Where the sleigh is `age` seconds into a pass, flying to the left, or null once it is gone. */
export function sleighAt(age: number, width: number, top: number) {
  if (age < 0 || age > passLength(width)) return null;
  return {
    x: width + SLEIGH_SIZE.width - age * 74 - SLEIGH_SIZE.width / 2,
    y: top + Math.sin(age * 1.5) * 5 - age * 1.6,
    frame: Math.floor(age * 5) % 2,
  };
}

/** Seconds until the next pass: more often on Christmas Eve. */
export const nextPass = (date: Date, random: number) => {
  const eve = date.getMonth() === 11 && date.getDate() === 24;
  return eve ? 22 + random * 20 : 55 + random * 60;
};

// MARK: Fireworks

export interface Spark {
  x: number;
  y: number;
  vx: number;
  vy: number;
  age: number;
  life: number;
  color: readonly [number, number, number];
}

interface Rocket {
  x: number;
  y: number;
  vy: number;
  burstAt: number;
  color: readonly [number, number, number];
}

const FIRE: readonly (readonly [number, number, number])[] = [
  [255, 205, 96],
  [255, 108, 92],
  [104, 208, 255],
  [122, 230, 150],
  [240, 240, 255],
];

/** Rockets that rise and open. Never more than two in a second, so nothing flashes. */
export class Fireworks {
  rockets: Rocket[] = [];
  sparks: Spark[] = [];
  private wait = 0;

  constructor(private readonly random: () => number = Math.random) {}

  get busy() {
    return this.rockets.length > 0 || this.sparks.length > 0;
  }

  /** A present opens: a small fountain out of it. */
  pop(x: number, y: number) {
    for (let i = 0; i < 22; i++) {
      const angle = -Math.PI / 2 + (this.random() - 0.5) * 1.9;
      const speed = 46 + this.random() * 60;
      this.sparks.push({
        x,
        y,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed,
        age: 0,
        life: 0.8 + this.random() * 0.5,
        color: FIRE[i % FIRE.length]!,
      });
    }
  }

  step(dt: number, width: number, height: number, launching: boolean) {
    if (launching) {
      this.wait -= dt;
      if (this.wait <= 0) {
        this.wait = 0.55 + this.random() * 0.7;
        const color = FIRE[Math.floor(this.random() * FIRE.length)]!;
        this.rockets.push({
          x: width * (0.12 + this.random() * 0.76),
          y: height,
          vy: -(height * (0.95 + this.random() * 0.4)),
          burstAt: height * (0.14 + this.random() * 0.4),
          color,
        });
      }
    }
    this.rockets = this.rockets.filter((rocket) => {
      rocket.y += rocket.vy * dt;
      rocket.vy *= 1 - 0.55 * dt;
      if (rocket.y > rocket.burstAt && rocket.vy < -30) return true;
      const reach = 70 + this.random() * 60;
      const pieces = Math.round(reach * 0.7);
      const second = FIRE[Math.floor(this.random() * FIRE.length)]!;
      // Every other spark flies to the rim; the rest fill the middle.
      for (let i = 0; i < pieces; i++) {
        const angle = (i / pieces) * Math.PI * 2;
        const speed = reach * (i % 2 === 0 ? 0.2 + this.random() * 0.6 : 0.92 + this.random() * 0.16);
        this.sparks.push({
          x: rocket.x,
          y: rocket.y,
          vx: Math.cos(angle) * speed,
          vy: Math.sin(angle) * speed,
          age: 0,
          life: 1 + this.random() * 0.6,
          color: i % 2 === 0 ? second : rocket.color,
        });
      }
      return false;
    });
    this.sparks = this.sparks.filter((spark) => {
      spark.age += dt;
      spark.vx *= 1 - 1.5 * dt;
      spark.vy = spark.vy * (1 - 1.5 * dt) + 34 * dt;
      spark.x += spark.vx * dt;
      spark.y += spark.vy * dt;
      return spark.age < spark.life;
    });
  }
}
