// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// Snow on the round buttons beside the open island. It lies inside the
// circle, so the button's shape stays the same, slides off when the pointer
// comes and is back a while later.

import { memo, useEffect, useMemo, useRef, useState } from "react";
import { CELL } from "./snow";
import { useFestive } from "./store";
import "./festive.css";

/** How long a button stays bare, in milliseconds. */
const BACK_AFTER = 20_000;

/** One path a shade for the snow at the top of a circle `size` across. */
export function capPaths(size: number, seed: number): { top: string; middle: string; low: string } {
  const radius = size / 2;
  const columns = Math.floor(size / CELL);
  const paths = { top: "", middle: "", low: "" };
  const cell = (x: number, y: number) => `M${x} ${y}h${CELL}v${CELL}h${-CELL}z`;
  for (let column = 0; column < columns; column++) {
    const across = (column + 0.5) * CELL - radius;
    const share = Math.abs(across) / radius;
    if (share > 0.8) continue;
    const thick =
      3.1 - 2.6 * share * share + 0.9 * Math.sin(column * 0.62 + seed) + 0.5 * Math.sin(column * 1.7 + seed * 2);
    const cells = Math.max(0, Math.round(thick));
    const rim = Math.floor((radius - Math.sqrt(radius * radius - across * across)) / CELL) * CELL;
    for (let row = 0; row < cells; row++) {
      const shade = row === 0 ? "top" : row === cells - 1 ? "low" : "middle";
      paths[shade] += cell(column * CELL, rim + row * CELL);
    }
  }
  return paths;
}

const Cap = memo(function Cap({ size, seed }: { size: number; seed: number }) {
  const [bare, setBare] = useState(false);
  const mark = useRef<SVGSVGElement>(null);
  const paths = useMemo(() => capPaths(size, seed), [size, seed]);

  useEffect(() => {
    const button = mark.current?.parentElement;
    if (!button) return;
    const shed = () => setBare(true);
    button.addEventListener("pointerenter", shed);
    button.addEventListener("focus", shed);
    return () => {
      button.removeEventListener("pointerenter", shed);
      button.removeEventListener("focus", shed);
    };
  }, []);

  useEffect(() => {
    if (!bare) return;
    const back = setTimeout(() => setBare(false), BACK_AFTER);
    return () => clearTimeout(back);
  }, [bare]);

  return (
    <svg
      ref={mark}
      className={`fx-cap${bare ? " is-bare" : ""}${seed % 2 ? " is-left" : ""}`}
      viewBox={`0 0 ${size} ${size}`}
      shapeRendering="crispEdges"
      aria-hidden
    >
      <g>
        <path className="fx-snow-top" d={paths.top} />
        <path className="fx-snow-middle" d={paths.middle} />
        <path className="fx-snow-low" d={paths.low} />
      </g>
    </svg>
  );
});

/** The snow on a round button, when snow is on. Goes inside the button. */
export function SnowCap(props: { size: number; seed: number }) {
  return useFestive((s) => s.snow) ? <Cap {...props} /> : null;
}
