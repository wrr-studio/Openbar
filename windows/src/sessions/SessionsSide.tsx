// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The sessions strip standing on a left or right edge (Windows and Linux): one
// figure per session, stacked, each moving with its phase; a session that
// waits glows amber, a finished one wears a green dot (amber when its turn
// left work open, #404). Past three, a "+n".
// With Settings › Layout › Agent figures off, each agent's mark and how many
// of its sessions run take their place. Each figure is fitted
// to everything it may ever draw (spriteExtent), so no hat,
// held item or hop reaches the outline.

import { useLocale } from "../i18n";

import type { CSSProperties } from "react";
import { type Geometry, SIDE_ACROSS, SIDE_FIGURE_COLUMNS, sideFrame, type SideFrame } from "../island/geometry";
import type { Size } from "../island/motion";
import { useIsland } from "../island/store";
import { SIDE_LINE, type SideItem, SideStack, sideFrameOf, sideStackSize } from "../island/views/SideStack";
import { useAgents } from "../agents/store";
import { Clawd, useWinterOutfits } from "./clawd/Clawd";
import { type Character, type ClawdCostume, characterOf, resolvedCostume } from "./clawd/costume";
import { motionForPhase, spriteExtent } from "./clawd/sprite";
import { FINISHED_TINT, LIMITED_TINT, openCount, providerTint, SCHEDULED_TINT, WAITING_TINT } from "./format";
import { GaugeFill, HandFill, MARK_SCALE, markOf, QuestionFill } from "./glyphs";
import { presentedSnapshot } from "./presentation";
import { asksYou } from "./sentence";
import { S } from "./strings";
import { useSessions } from "./store";
import { currentStripLimit } from "./stripLimit";
import { ClockMark, LimitRing, limitRing, openSessions } from "./SessionsStrip";
import { limitTint } from "../agents/format";
import { type Provider, type Session } from "./types";

/** Figures stacked at most; the rest show as "+n". */
export const SIDE_FIGURES_SHOWN = 3;

const waiting = (s: Session) => !!s.permission || s.phase.startsWith("waiting");
/** Ended on a question to the person (#658); a muted one never counts as waiting. */
const asks = (s: Session) => !s.quiet && asksYou(s);
const working = (s: Session) => s.phase === "generating" || s.phase === "runningTool" || s.phase === "background";
const rank = (s: Session) => (waiting(s) ? 0 : asks(s) ? 1 : working(s) ? 2 : s.phase === "limited" ? 3 : 4);

/** The sessions the strip stands up for, most pressing first: waiting, asking, at work, stopped by a limit, done. */
export function sideSessions(sessions: readonly Session[]): Session[] {
  return sessions
    .filter((s) => s.quiet?.mode !== "hide" && s.phase !== "idle")
    .map((s, i) => ({ s, i }))
    .sort((a, b) => rank(a.s) - rank(b.s) || a.i - b.i)
    .map(({ s }) => s);
}

/**
 * A figure's box and where its canvas sits in it: its whole extent at the
 * frame's pixel, centred. Something it holds may reach into the room kept
 * across, at most half of it; wider, the figure draws a step smaller, so
 * nothing it does comes closer to the outline than SIDE_ACROSS / 2.
 */
export function figureBox(
  costume: ClawdCostume,
  character: Character,
  frame: SideFrame,
  devicePixelRatio: number,
  capsule = false,
) {
  const extent = spriteExtent(costume, character);
  const dpr = Math.max(1, devicePixelRatio);
  const room = frame.inner + SIDE_ACROSS;
  const devicePixels = Math.max(1, Math.min(Math.round(frame.pixel * dpr), Math.floor((room * dpr) / extent.columns)));
  // The capsule uses the animated frame width. Snapping it to whole pixels
  // would turn a small width change into a large step in sprite size.
  const pixel = capsule ? Math.min(frame.inner / SIDE_FIGURE_COLUMNS, room / extent.columns) : devicePixels / dpr;
  return {
    width: extent.columns * pixel,
    height: extent.rows * pixel,
    fit: { pixel, x: -extent.x * pixel, y: -extent.y * pixel },
  };
}

function costumeOf(session: Session, kept: string | undefined) {
  const character = characterOf(session.provider);
  return { character, costume: resolvedCostume(session.id, kept, null, character) };
}

/** Each agent's sessions in one group, waiting ones in their own, in the strip's order. */
function markGroups(list: Session[]) {
  const groups: {
    key: string;
    provider: Provider;
    waits: boolean;
    asks: boolean;
    limited: boolean;
    n: number;
  }[] = [];
  for (const s of list) {
    const waits = waiting(s);
    const limited = !waits && s.phase === "limited";
    const question = asks(s);
    const key = waits ? "waiting" : question ? "asking" : limited ? "limited" : s.provider;
    const group = groups.find((g) => g.key === key);
    if (group) group.n++;
    else groups.push({ key, provider: s.provider, waits, asks: question, limited, n: 1 });
  }
  return groups;
}

const MARK = 16;
const isCapsule = (geometry: Geometry) => geometry.floatingGap !== null && !geometry.edgeNotch;
const markSize = (frame: SideFrame, capsule: boolean) =>
  capsule ? Math.min(frame.inner, frame.body.thickness * 0.4) : MARK;
const countLength = (frame: SideFrame) => Math.ceil(frame.text * SIDE_LINE);

/** How long the upright sessions strip is for what it shows now. */
export function sessionsSideSize(geometry: Geometry): Size {
  const frame = sideFrameOf(geometry);
  const capsule = isCapsule(geometry);
  const mark = markSize(frame, capsule);
  const state = useSessions.getState();
  const list = sideSessions(presentedSnapshot(state).sessions);
  const lengths: number[] = [];
  if (useIsland.getState().settings.sideFigures === "off" || list.length === 0) {
    for (const _ of markGroups(list)) lengths.push(mark + 3 + countLength(frame));
  } else {
    for (const s of list.slice(0, SIDE_FIGURES_SHOWN)) {
      const { character, costume } = costumeOf(s, state.costumes[s.id]);
      lengths.push(figureBox(costume, character, frame, geometry.input.devicePixelRatio, capsule).height);
    }
    if (list.length > SIDE_FIGURES_SHOWN) lengths.push(MORE);
  }
  // Starts scheduled for later (#512): the clock and its count, last.
  const later = presentedSnapshot(state).counts.scheduled ?? 0;
  if (lengths.length === 0 && later === 0) lengths.push(mark);
  if (currentStripLimit()) lengths.push(limitLength(frame));
  if (later > 0) lengths.push(mark + 3 + countLength(frame));
  return sideStackSize(geometry, lengths);
}

const MORE = 18;
const limitLength = (frame: SideFrame) => limitRing(frame.text) + 2 + countLength(frame);

export function SessionsSide({ geometry, size }: { geometry: Geometry; size: Size }) {
  useLocale();
  useWinterOutfits();
  const sessions = useSessions((s) => presentedSnapshot(s).sessions);
  const later = useSessions((s) => presentedSnapshot(s).counts.scheduled ?? 0);
  const costumes = useSessions((s) => s.costumes);
  const mode = useIsland((s) => s.settings.sideFigures);
  useAgents((s) => s.snapshot);
  const limit = currentStripLimit();
  const frame = sideFrame(geometry, size);
  const capsule = isCapsule(geometry);
  const mark = markSize(frame, capsule);
  const list = sideSessions(sessions);
  const items: SideItem[] = [];

  if (mode === "off" || list.length === 0) {
    for (const g of markGroups(list)) {
      const tint = g.waits || g.asks ? WAITING_TINT : g.limited ? LIMITED_TINT : providerTint(g.provider);
      const Mark = g.waits ? HandFill : g.asks ? QuestionFill : g.limited ? GaugeFill : markOf(g.provider);
      const scale = g.waits || g.asks || g.limited ? 1 : MARK_SCALE[g.provider];
      items.push({
        key: g.key,
        length: mark + 3 + countLength(frame),
        node: (
          <span className="side-mark" style={{ color: tint, gap: 3 }}>
            <Mark size={Math.min(frame.inner, mark * scale)} working={!g.waits && !g.asks && !g.limited} />
            <b style={{ fontSize: frame.text, lineHeight: SIDE_LINE }}>{g.n}</b>
          </span>
        ),
      });
    }
  } else {
    for (const s of list.slice(0, SIDE_FIGURES_SHOWN)) {
      const { character, costume } = costumeOf(s, costumes[s.id]);
      const box = figureBox(costume, character, frame, geometry.input.devicePixelRatio, capsule);
      const question = asks(s);
      const done = s.phase === "finished" && !question;
      items.push({
        key: s.id,
        length: box.height,
        node: (
          <span
            className={`side-figure${waiting(s) || question ? " is-waiting" : ""}${done ? " is-done" : ""}`}
            style={{ width: box.width, height: box.height, "--side-glow": WAITING_TINT } as CSSProperties}
          >
            <Clawd
              character={character}
              costume={costume}
              motion={motionForPhase(question ? "waitingInput" : s.phase)}
              seed={s.id}
              since={s.phaseSince * 1000}
              cheer={done ? s.phaseSince * 1000 : null}
              bubbles={false}
              still={mode === "still" ? true : undefined}
              width={box.width}
              height={box.height}
              fit={box.fit}
            />
            {done ? (
              <span
                className="side-figure-dot"
                style={{
                  // Amber when the turn left something open (#404).
                  background: openCount(s) ? WAITING_TINT : FINISHED_TINT,
                  ...(capsule ? { width: box.fit.pixel * 3, height: box.fit.pixel * 3 } : {}),
                }}
              />
            ) : null}
          </span>
        ),
      });
    }
    if (list.length > SIDE_FIGURES_SHOWN)
      items.push({
        key: "more",
        length: MORE,
        node: <span className="side-more">+{list.length - SIDE_FIGURES_SHOWN}</span>,
      });
  }
  if (limit) {
    const display = useIsland.getState().settings.agentsLimitDisplay;
    const used = Math.min(1, Math.max(0, limit.window.usedPercent / 100));
    items.push({
      key: "limit",
      length: limitLength(frame),
      node: (
        <span className="side-mark" style={{ color: limitTint(limit.provider, used), gap: 2 }}>
          <LimitRing value={display === "used" ? used : 1 - used} size={limitRing(frame.text)} />
          <span style={{ fontSize: Math.min(frame.text, Math.floor(frame.inner / (limit.share.length * 0.62))) }}>
            {limit.share}
          </span>
        </span>
      ),
    });
  }

  if (later > 0)
    items.push({
      key: "scheduled",
      length: mark + 3 + countLength(frame),
      node: (
        <span className="side-mark" style={{ color: SCHEDULED_TINT, gap: 3 }}>
          <ClockMark size={Math.min(frame.inner, mark * 0.9)} />
          <b style={{ fontSize: frame.text, lineHeight: SIDE_LINE }}>{later}</b>
        </span>
      ),
    });

  return (
    <SideStack
      geometry={geometry}
      size={size}
      frame={frame}
      items={items}
      label={S.title}
      className="s-side"
      onClick={openSessions}
    />
  );
}
