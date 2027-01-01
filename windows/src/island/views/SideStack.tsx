// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// A closed strip standing on a left or right edge: what it shows stacked down
// its middle, an even room from the outline across and, at its ends, clear of
// a notch's ears and of rounded corners (sideFrame). Every activity's upright
// strip draws through it, so none can come closer to the outline than that.

import { useLocale } from "../../i18n";

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import type { CSSProperties, ReactNode } from "react";
import { type Geometry, SIDE_ACROSS, sideFrame, type SideFrame, sideStripSize } from "../geometry";
import type { Size } from "../motion";
import type { IdleContent } from "../settings";

export interface SideItem {
  key: string;
  /** Along the strip. */
  length: number;
  node: ReactNode;
}

/** How long a stack of `lengths` is, with the frame's gap between them. */
export const stackLength = (lengths: number[], gap: number) =>
  lengths.reduce((sum, length) => sum + length, 0) + Math.max(0, lengths.length - 1) * gap;

/** The frame a strip on `geometry`'s side edge lays out with before its length is known. */
export const sideFrameOf = (geometry: Geometry) => sideFrame(geometry, { width: geometry.stripHeight, height: 1000 });

/** The upright strip for these items. */
export function sideStackSize(geometry: Geometry, lengths: number[]): Size {
  return sideStripSize(geometry, stackLength(lengths, sideFrameOf(geometry).gap));
}

export function SideStack(props: {
  geometry: Geometry;
  size: Size;
  items: SideItem[];
  label: string;
  title?: string;
  className?: string;
  style?: CSSProperties;
  onClick: () => void;
  /** For callers that also need the frame, e.g. to size what they draw. */
  frame?: SideFrame;
}) {
  useLocale();
  const reduce = useReducedMotion();
  const frame = props.frame ?? sideFrame(props.geometry, props.size);
  return (
    <button
      type="button"
      className={`side-stack${props.className ? ` ${props.className}` : ""}`}
      style={{
        width: props.size.width,
        height: props.size.height,
        paddingBlock: frame.end,
        gap: frame.gap,
        ...props.style,
      }}
      aria-label={props.label}
      title={props.title}
      onClick={props.onClick}
    >
      {/* An item joining the stack grows in from its feet and opens its room,
          so the rest slide apart on the spring the strip grows on; one leaving
          shrinks away. What is there when the strip appears does not animate. */}
      <AnimatePresence initial={false}>
        {props.items.map((item, i) => (
          <motion.span
            key={item.key}
            className="side-item"
            style={
              {
                maxWidth: frame.inner + SIDE_ACROSS,
                transformOrigin: "50% 100%",
                // Where in the stack it stands, from -1 to 1 (island.css).
                "--at": props.items.length > 1 ? (2 * i) / (props.items.length - 1) - 1 : 0,
              } as CSSProperties
            }
            initial={reduce ? false : { opacity: 0, scale: 0.2, height: 0 }}
            animate={{ opacity: 1, scale: 1, height: item.length }}
            exit={
              reduce ? { opacity: 0, height: 0, transition: { duration: 0 } } : { opacity: 0, scale: 0.5, height: 0 }
            }
            transition={reduce ? { duration: 0 } : SIDE_ITEM_SPRING}
          >
            {item.node}
          </motion.span>
        ))}
      </AnimatePresence>
    </button>
  );
}

/** As the island's sides grow (motion.ts growingWidth): a little bounce, never a swing. */
const SIDE_ITEM_SPRING = { type: "spring", visualDuration: 0.44, bounce: 0.22 } as const;

/** The size a reading's longest line takes to fit `width` across: `size` at most, 8 at least. */
export function fittedSize(text: string, size: number, width: number): number {
  const longest = Math.max(1, ...text.split(":").map((part) => part.length));
  return Math.max(8, Math.min(size, Math.floor(width / (longest * 0.64))));
}

/**
 * A reading standing in lines down the strip, "12:34" as 12 over 34, shrunk
 * to fit `width` across and, when it gained a line since the strip was
 * measured (an hour passing), `length` along.
 */
export function SideReading(props: {
  text: string;
  size: number;
  width: number;
  length?: number;
  color?: string;
  weight?: number;
}) {
  useLocale();
  const parts = props.text.split(":");
  const along = props.length === undefined ? Infinity : Math.floor(props.length / (parts.length * SIDE_LINE));
  return (
    <span
      className="side-reading"
      style={{
        lineHeight: SIDE_LINE,
        fontSize: Math.max(7, Math.min(fittedSize(props.text, props.size, props.width), along)),
        color: props.color,
        fontWeight: props.weight ?? 600,
      }}
      aria-hidden
    >
      {parts.map((part, i) => (
        <span key={i}>{part}</span>
      ))}
    </span>
  );
}

/** A reading's line height, as a share of its size: the glyphs' own height, so lines never overlap. */
export const SIDE_LINE = 1.25;

/** The length of a reading's lines at `size`. */
export const readingLength = (text: string, size: number) => text.split(":").length * Math.ceil(size * SIDE_LINE);

/** What rests in a strip standing on a side edge, top to bottom: the cover or icon, then the bars or reading. */
function restingSideLengths(geometry: Geometry, idleContent: IdleContent): number[] | null {
  const frame = sideFrameOf(geometry);
  switch (idleContent) {
    case "battery":
      return [restingSideIcon(frame.inner), Math.ceil(frame.text * SIDE_LINE)];
    case "music":
      return [restingSideCover(frame.inner), RESTING_SIDE_BARS];
    case "agents":
      return [14, Math.ceil(frame.text * SIDE_LINE)];
    case "clock":
      return [Math.ceil(frame.text * SIDE_LINE)];
    case "none":
      return null;
  }
}
export const RESTING_SIDE_BARS = 14;
export const restingSideIcon = (inner: number) => Math.min(18, inner);
export const restingSideCover = (inner: number) => Math.min(26, inner);

/** The resting strip on a side edge: as long as what rests in it, or, with nothing, as long as the island is wide. */
export function restingSideSize(geometry: Geometry, idleContent: IdleContent, landscape: Size): Size {
  const lengths = restingSideLengths(geometry, idleContent);
  if (lengths) return sideStackSize(geometry, lengths);
  const least = sideStripSize(geometry, 0);
  return { width: least.width, height: Math.max(least.height, landscape.width) };
}
