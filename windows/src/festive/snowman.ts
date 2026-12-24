// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// The snowman of the open island. Every turn that finishes today dresses him
// a little more; he looks at the pointer, and a snowball knocks his hat off
// (FestiveSnowman.swift). Rows of letters, one letter a cell, as the figures.

/** What each letter paints. */
export const SNOWMAN_COLORS: Record<string, readonly [number, number, number]> = {
  W: [246, 249, 253],
  w: [211, 222, 236],
  s: [172, 188, 212],
  K: [30, 34, 44],
  O: [255, 141, 61],
  o: [222, 100, 38],
  R: [226, 62, 58],
  r: [172, 40, 48],
  H: [46, 51, 64],
  h: [70, 78, 98],
  B: [140, 92, 56],
  b: [102, 66, 42],
  G: [56, 158, 92],
  g: [34, 116, 72],
  Y: [255, 205, 84],
  C: [92, 172, 255],
  c: [52, 118, 206],
  P: [238, 236, 230],
};

/** How many finished turns bring each thing; more bring presents. */
export const DRESSED = { arms: 1, buttons: 2, scarf: 3, hat: 4, tree: 5, lights: 6, present: 7 } as const;
export const MOST_PRESENTS = 3;

export interface SnowmanPose {
  look: -1 | 0 | 1;
  blink: boolean;
  /** Cells he is off the ground. */
  hop: number;
  /** How far his head leans, in cells; his middle leans half as far. */
  lean: number;
  hat: "on" | "tipped" | "off";
  armsUp: boolean;
  tick: 0 | 1;
  /** 0…3 snowballs stand when he is being built again, 3 in full. */
  balls: number;
  /** Fallen apart into a heap. */
  heap: boolean;
  /** Which presents are open, one bit each. */
  opened: number;
}

export const STILL_POSE: SnowmanPose = {
  look: 0,
  blink: false,
  hop: 0,
  lean: 0,
  hat: "on",
  armsUp: false,
  tick: 0,
  balls: 3,
  heap: false,
  opened: 0,
};

/** The picture's size in cells: room for a hop above, the tree on the left and presents on the right. */
export const SNOWMAN = { columns: 38, rows: 25 };
/** Where he himself stands in it, for a snowball or the pointer. */
export const SNOWMAN_BODY = { column: 12, columns: 17, row: 4, rows: 21 };

type Grid = (string | undefined)[];

function stamp(grid: Grid, x: number, y: number, rows: readonly string[]) {
  rows.forEach((row, dy) => {
    for (let dx = 0; dx < row.length; dx++) {
      const letter = row[dx]!;
      const [column, line] = [x + dx, y + dy];
      if (letter === "." || column < 0 || line < 0 || column >= SNOWMAN.columns || line >= SNOWMAN.rows) continue;
      grid[line * SNOWMAN.columns + column] = letter;
    }
  });
}

const BOTTOM = [
  "...WWWWWWW...",
  "..WWWWWWWWW..",
  ".WWWWWWWWWWw.",
  "WWWWWWWWWWWww",
  "WWWWWWWWWWWww",
  "wWWWWWWWWWwws",
  ".wwWWWWWwwws.",
  "..ssswwwsss..",
];
const MIDDLE = ["..WWWWW..", ".WWWWWWw.", "WWWWWWWWw", "WWWWWWWww", "wWWWWWwws", ".sswwwss."];
const HEAD = [".WWWWW.", "WWWWWWw", "WWWWWWw", "WWWWWww", "wWWWwws", ".swwws."];
const HAT = ["..HHHHH..", "..HhHHH..", "..HHHHH..", "..RRRRr..", "HHHHHHHHH"];
const HEAP = [
  "......WWWWWW........",
  "....WWWWWWWWWww.....",
  "..WWWWWWWWWWWWWww...",
  ".WWWWWWWWWWWWWWwww..",
  "wWWWWWWWWWWWWWwwwws.",
  ".sswwwwwwwwwwwwsss..",
];
const TREE = [
  "....Y....",
  "....G....",
  "...GGg...",
  "..GGGGg..",
  "...GGg...",
  "..GGGGg..",
  ".GGGGGGg.",
  "..GGGGg..",
  ".GGGGGGg.",
  "GGGGGGGgg",
  "gggggggg.",
  "...BBb...",
  "...BBb...",
];
/** Where the tree's lights sit, and their colours, which take turns. */
const TREE_LIGHTS: readonly (readonly [number, number, string])[] = [
  [4, 3, "R"],
  [3, 5, "Y"],
  [5, 6, "C"],
  [2, 6, "R"],
  [4, 8, "Y"],
  [2, 9, "C"],
  [6, 9, "R"],
];
const PRESENTS: readonly (readonly string[])[] = [
  [".Y.Y.", "RRYRr", "YYYYY", "RRYRr", "rrYrr"],
  ["Y.Y.", "CYCc", "YYYY", "cYcc"],
  [".R.R.", "PPRPP", "RRRRR", "PPRPP"],
];

/** The same boxes with their lids off. */
const OPENED: readonly (readonly string[])[] = [
  ["Y...Y", "KKKKK", "RKKKr", "RRYRr", "rrYrr"],
  ["Y..Y", "KKKK", "CKKc", "cYcc"],
  ["R...R", "KKKKK", "PKKKP", "PPRPP"],
];

/** The picture's letters, row after row: `count` turns finished today and `presents` beside him, `raised` by snow. */
export function snowmanCells(count: number, pose: SnowmanPose, presents = presentsFor(count), raised = 0): Grid {
  const grid: Grid = new Array(SNOWMAN.columns * SNOWMAN.rows).fill(undefined);
  const ground = SNOWMAN.rows;
  const left = SNOWMAN_BODY.column;

  if (count >= DRESSED.tree) {
    stamp(grid, 0, ground - TREE.length, TREE);
    if (count >= DRESSED.lights) {
      TREE_LIGHTS.forEach(([x, y, letter], i) => {
        // Every other light rests at a time; a resting one keeps a dark glass.
        const on = i % 2 === pose.tick;
        stamp(grid, x, ground - TREE.length + y, [on ? letter : letter === "R" ? "r" : letter === "C" ? "c" : "o"]);
      });
    }
  }

  if (pose.heap) {
    stamp(grid, left - 1, ground - HEAP.length, HEAP);
    stamp(grid, left + 4, ground - 4, ["OOo"]);
    if (count >= DRESSED.arms) stamp(grid, left + 13, ground - 8, ["..B", ".B.", "B.."]);
    if (count >= DRESSED.scarf) stamp(grid, left + 1, ground - 3, ["RRRr", "...R"]);
  } else {
    const middleLean = Math.round(pose.lean / 2);
    const headLean = Math.round(pose.lean);
    const bottom = ground - BOTTOM.length - pose.hop;
    const middle = bottom - MIDDLE.length + 2;
    const head = middle - HEAD.length + 1;
    if (pose.balls >= 1) stamp(grid, left + 2, bottom, BOTTOM);
    if (pose.balls >= 2) stamp(grid, left + 4 + middleLean, middle, MIDDLE);
    if (count >= DRESSED.arms && pose.balls >= 3) {
      const x = left + middleLean;
      if (pose.armsUp) {
        stamp(grid, x, middle - 3, ["B...", "bB..", ".B..", "..B.", "...B"]);
        stamp(grid, x + 13, middle - 3, ["...B", "..Bb", "..B.", ".B..", "B..."]);
      } else {
        stamp(grid, x, middle, ["B.B.", ".BB.", "...B"]);
        stamp(grid, x + 13, middle, [".B.B", ".BB.", "B..."]);
      }
    }
    if (count >= DRESSED.buttons && pose.balls >= 2) {
      stamp(grid, left + 8 + middleLean, middle + 2, ["K", ".", "K"]);
      stamp(grid, left + 8, bottom + 3, ["K"]);
    }
    if (pose.balls >= 3) {
      const x = left + 5 + headLean;
      stamp(grid, x, head, HEAD);
      const look = pose.look;
      stamp(grid, x + 2 + look, head + 1, pose.blink ? ["...", "s.s"] : ["K.K", "K.K"]);
      if (look < 0) stamp(grid, x, head + 3, ["oOO"]);
      else stamp(grid, x + 3 + look, head + 3, ["OOo"]);
      if (count >= DRESSED.scarf) {
        stamp(grid, x, head + 5, ["RRRRRRr"]);
        stamp(grid, x - 1, head + 6, [".RRRRRr"]);
        stamp(grid, x - 1, head + 6, pose.tick === 0 ? ["RR", "Rr", "R."] : ["RR", "rR", ".R"]);
      }
      if (count >= DRESSED.hat && pose.hat !== "off") {
        const lifted = pose.hat === "tipped" ? 2 : 0;
        stamp(grid, x - 1 + (lifted ? 1 : 0), head - HAT.length + 1 - lifted, HAT);
      }
    }
  }

  for (let i = 0; i < presents; i++) {
    const { x, y } = presentAt(i, raised);
    stamp(grid, x, y, (pose.opened & (1 << i) ? OPENED : PRESENTS)[i]!);
  }
  return grid;
}

/** The presents that many turns bring. */
export const presentsFor = (count: number) => Math.min(MOST_PRESENTS, Math.max(0, count - DRESSED.present + 1));

/** Where present `i` stands, `raised` by the snow, and its size, in cells. The third stands on the first two. */
export function presentAt(i: number, raised = 0) {
  const rows = PRESENTS[i]!;
  const x = SNOWMAN_BODY.column + [17, 22, 19][i]!;
  const y = SNOWMAN.rows - rows.length - (i === 2 ? 4 : 0) - raised;
  return { x, y, width: rows[1]!.length, height: rows.length };
}

/** Knocks in a row that bring him down, and how long until he starts over. */
export const FALLS_AFTER = 5;
const FORGETS = 6;
const HAT_BACK = 3;
const HEAP_LASTS = 3.2;
const REBUILD_STEP = 0.32;

/** What he is doing, moment by moment. */
export class Snowman {
  private lastHit = -Infinity;
  private hits = 0;
  private from: -1 | 1 = 1;
  private strength = 0;
  private hatOff = -Infinity;
  private fell = -Infinity;
  private hopped = -Infinity;
  private cheered = -Infinity;
  private nextBlink = 2;
  private blinked = -Infinity;

  constructor(private readonly random: () => number = Math.random) {}

  /** A snowball hits him from the left (-1) or the right (1). True when he falls apart. */
  hit(time: number, from: -1 | 1, mass: number): boolean {
    if (this.down(time)) return false;
    this.hits = time - this.lastHit > FORGETS ? 1 : this.hits + 1;
    this.lastHit = time;
    this.from = from;
    this.strength = Math.min(1, 0.45 + mass / 40);
    if (this.hits >= FALLS_AFTER || mass > 120) {
      this.hits = 0;
      this.fell = time;
      return true;
    }
    if (this.hits >= 2 || mass > 24) this.hatOff = time;
    return false;
  }

  /** A click on him: he lifts his hat. */
  poke(time: number) {
    if (!this.down(time)) this.hopped = time;
  }

  /** A turn finished: his arms go up. */
  cheer(time: number) {
    this.cheered = time;
  }

  /** Whether he lies in a heap or is being put back together. */
  down(time: number) {
    return time - this.fell < HEAP_LASTS + 3 * REBUILD_STEP;
  }

  /** Whether his hat was just knocked off, for the piece that flies. */
  hatFlew(time: number) {
    return this.hatOff === time;
  }

  /** Something about him moves at this moment, beyond the blink and the scarf. */
  busy(time: number) {
    return (
      this.down(time) ||
      time - this.lastHit < 1.4 ||
      time - this.hopped < 0.9 ||
      time - this.cheered < 2 ||
      time - this.hatOff < HAT_BACK + 0.4
    );
  }

  /** Him at `time`, in seconds; `pointer` is how far right of him the pointer is, in points, if it is near. */
  pose(time: number, pointer: number | null): SnowmanPose {
    const tick = Math.floor(time * 2) % 2 === 0 ? 0 : 1;
    if (time > this.nextBlink) {
      this.blinked = time;
      this.nextBlink = time + 2.4 + this.random() * 3.4;
    }
    const pose: SnowmanPose = {
      ...STILL_POSE,
      tick,
      blink: time - this.blinked < 0.14,
      look: pointer === null || Math.abs(pointer) < 14 ? 0 : pointer < 0 ? -1 : 1,
    };
    const fallen = time - this.fell;
    if (fallen < HEAP_LASTS) return { ...pose, heap: true, balls: 0 };
    if (fallen < HEAP_LASTS + 3 * REBUILD_STEP) {
      return { ...pose, balls: 1 + Math.floor((fallen - HEAP_LASTS) / REBUILD_STEP), hat: "off", blink: false };
    }
    const hit = time - this.lastHit;
    if (hit < 1.4) {
      pose.lean = -this.from * 2.6 * this.strength * Math.cos(hit * 17) * Math.exp(-hit * 3.1);
      if (hit < 0.35) pose.blink = true;
    }
    const hop = time - this.hopped;
    if (hop < 0.9) {
      pose.hop = Math.round(Math.max(0, Math.sin(Math.min(1, hop / 0.32) * Math.PI)) * 2);
      if (hop < 0.75) pose.hat = "tipped";
    }
    const cheer = time - this.cheered;
    if (cheer < 2) {
      pose.armsUp = true;
      pose.hop = Math.max(pose.hop, Math.round(Math.abs(Math.sin(cheer * Math.PI * 2)) * 2));
    }
    if (time - this.hatOff < HAT_BACK) pose.hat = "off";
    return pose;
  }
}
