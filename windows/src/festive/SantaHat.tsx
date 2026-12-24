// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// A pixel Santa hat for whatever stands still: the app's mark, an empty
// page's glyph. The figures that move wear their own (FestiveHat.swift).

import { memo } from "react";
import { useFestive } from "./store";
import "./festive.css";

export const HAT_ROWS = [
  "......RRRR....",
  "....RRRRRRRr..",
  "...RRRRRRRRrr.",
  "..RRRRRRRRrrr.",
  "..RRRRRRRr.rr.",
  ".RRRRRRRRr.WW.",
  "WWWWWWWWWWVWWV",
  "WWWWWWWWWWV.V.",
  ".VVVVVVVVV....",
] as const;
const HAT_COLORS = { R: "#D8393B", r: "#A62B34", W: "#F6F7FA", V: "#CBD5E4" } as const;
const HAT = { columns: HAT_ROWS[0].length, rows: HAT_ROWS.length };

/** One path a colour, in runs of a row. */
function paths(): { color: string; d: string }[] {
  const drawn = new Map<string, string>();
  HAT_ROWS.forEach((row, y) => {
    for (const run of row.matchAll(/([RrWV])\1*/g)) {
      const color = HAT_COLORS[run[1] as keyof typeof HAT_COLORS];
      drawn.set(color, `${drawn.get(color) ?? ""}M${run.index} ${y}h${run[0].length}v1h${-run[0].length}z`);
    }
  });
  return [...drawn].map(([color, d]) => ({ color, d }));
}

const PATHS = paths();

/** The hat with each of its cells `cell` points wide, placed by `className`, while the winter outfits are on. */
export const SantaHat = memo(function SantaHat({ cell, className }: { cell: number; className: string }) {
  if (!useFestive((s) => s.outfits)) return null;
  return (
    <svg
      className={`fx-hat ${className}`}
      width={HAT.columns * cell}
      height={HAT.rows * cell}
      viewBox={`0 0 ${HAT.columns} ${HAT.rows}`}
      shapeRendering="crispEdges"
      aria-hidden
    >
      {PATHS.map(({ color, d }) => (
        <path key={color} d={d} fill={color} />
      ))}
    </svg>
  );
});
