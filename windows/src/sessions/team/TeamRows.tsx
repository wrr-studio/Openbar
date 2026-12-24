// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// A team's teammates under their lead's row (#311). The ones that want the
// person come first; each says who it is, how far it is and what it is on.

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { CircleAlert, Hand, LogOut } from "lucide-react";
import type { CSSProperties } from "react";
import { useLocale } from "../../i18n";
import { Clawd, useWinterOutfits } from "../clawd/Clawd";
import { resolvedCostume, subagentKey } from "../clawd/costume";
import { CLAWD_SIZES, type ClawdMotion } from "../clawd/sprite";
import { useSessions } from "../store";
import type { Session, Team, Teammate, TeammateState } from "../types";
import {
  markTint,
  orderedMembers,
  shownType,
  stateLabel,
  teammateDetail,
  teammateLabel,
  teammateTint,
  teamOf,
} from "./team";
import "./team.css";

/** A row's spring when the order changes (the list's REORDER). */
const REORDER = { type: "spring", stiffness: 322.3, damping: 30.5 } as const;
const ENTER = { type: "spring", stiffness: 420, damping: 34 } as const;

const MOTION: Record<TeammateState, ClawdMotion> = {
  working: "work",
  idle: "rest",
  waiting: "alert",
  failed: "slow",
  shutDown: "done",
};

/** The teammate's own Clawd, in the color Claude Code gave it. */
export function TeammateAvatar(props: { session: Session; mate: Teammate; large?: boolean }) {
  useWinterOutfits();
  const key = subagentKey(props.session.id, `team:${props.mate.name}`);
  const kept = useSessions((s) => s.costumes[key]);
  const size = props.large ? CLAWD_SIZES.subagentRowLarge : CLAWD_SIZES.subagentRow;
  return (
    <Clawd
      costume={resolvedCostume(key, kept, props.mate.color)}
      motion={MOTION[props.mate.state]}
      seed={key}
      since={props.mate.since * 1000}
      width={size.width}
      height={size.height}
      style={{ flex: "none", opacity: props.mate.state === "shutDown" ? 0.5 : 1 }}
    />
  );
}

/** The state as a mark and a word, never color alone. `color` is the
 * teammate's own, which the mark wears while it works. */
export function StateMark({
  state,
  color,
  compact = false,
}: {
  state: TeammateState;
  color?: string;
  compact?: boolean;
}) {
  const reduce = useReducedMotion();
  return (
    <span className={`tm-state is-${state}`} style={{ "--tm-state": markTint(state, color) } as CSSProperties}>
      <AnimatePresence initial={false} mode="popLayout">
        <motion.span
          key={state}
          className="tm-state-inner"
          initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.6 }}
          animate={
            state === "failed" && !reduce
              ? { opacity: 1, scale: 1, x: [0, -2.5, 2.5, -1.5, 0] }
              : { opacity: 1, scale: 1, x: 0 }
          }
          exit={{ opacity: 0, transition: { duration: 0.1 } }}
          transition={{ ...ENTER, x: { duration: 0.32, ease: "easeOut" } }}
        >
          <StateGlyph state={state} />
          {compact ? null : <span className="tm-state-word">{stateLabel(state)}</span>}
        </motion.span>
      </AnimatePresence>
    </span>
  );
}

function StateGlyph({ state }: { state: TeammateState }) {
  switch (state) {
    case "working":
      return <span className="tm-glyph tm-dot is-breathing" aria-hidden />;
    case "idle":
      return <span className="tm-glyph tm-ring" aria-hidden />;
    case "waiting":
      return (
        <span className="tm-glyph tm-pulse" aria-hidden>
          <Hand size={9} strokeWidth={2.6} />
        </span>
      );
    case "failed":
      return <CircleAlert className="tm-glyph" size={10} strokeWidth={2.6} aria-hidden />;
    case "shutDown":
      return <LogOut className="tm-glyph" size={9} strokeWidth={2.4} aria-hidden />;
  }
}

/** One teammate: its Clawd, name, kind, what it is on, and its state. */
function TeammateRow(props: { session: Session; mate: Teammate; index: number; last: boolean; first: boolean }) {
  const { session, mate } = props;
  const reduce = useReducedMotion();
  const type = shownType(mate);
  const open = () => useSessions.getState().focus(session.id);
  return (
    <motion.div
      layout="position"
      className={`tm-row is-${mate.state}${props.last ? " is-last" : ""}`}
      style={{ "--tm-color": teammateTint(mate.color) } as CSSProperties}
      initial={reduce ? { opacity: 0 } : { opacity: 0, x: -6 }}
      animate={{ opacity: mate.state === "shutDown" ? 0.55 : 1, x: 0 }}
      exit={reduce ? { opacity: 0 } : { opacity: 0, x: -4, transition: { duration: 0.14 } }}
      transition={{ layout: REORDER, default: { ...ENTER, delay: props.first ? props.index * 0.04 : 0 } }}
      role="button"
      tabIndex={0}
      aria-label={teammateLabel(mate)}
      onClick={(e) => {
        e.stopPropagation();
        open();
      }}
      onKeyDown={(e) => e.key === "Enter" && open()}
    >
      <span className="tm-elbow" aria-hidden />
      <TeammateAvatar session={session} mate={mate} />
      <span className="tm-name">{mate.name}</span>
      {type ? <span className="tm-type">{type}</span> : null}
      <span className="tm-detail">{teammateDetail(mate)}</span>
      <StateMark state={mate.state} color={mate.color} />
    </motion.div>
  );
}

/** The rows, hanging off a rail drawn down from the lead's Clawd. */
function TeamTree({ session, team, first }: { session: Session; team: Team; first: boolean }) {
  const reduce = useReducedMotion();
  const members = orderedMembers(team);
  return (
    <div className="tm-tree">
      <motion.span
        className="tm-rail"
        aria-hidden
        initial={first && !reduce ? { scaleY: 0 } : false}
        animate={{ scaleY: 1 }}
        transition={{ duration: 0.32, ease: [0.2, 0.8, 0.2, 1] }}
      />
      <AnimatePresence initial={first}>
        {members.map((mate, i) => (
          <TeammateRow
            key={mate.name}
            session={session}
            mate={mate}
            index={i}
            first={first}
            last={i === members.length - 1}
          />
        ))}
      </AnimatePresence>
    </div>
  );
}

/** Seen teams, so a team that was already on screen doesn't play its entrance again. */
const seen = new Set<string>();

/** The teammates of a session's team under its row. */
export function TeamRows({ session }: { session: Session }) {
  useLocale();
  const team = teamOf(session);
  if (!team) return null;
  const key = `${session.id}/${team.name}`;
  const first = !seen.has(key);
  if (first) queueMicrotask(() => seen.add(key));
  return <TeamTree session={session} team={team} first={first} />;
}
