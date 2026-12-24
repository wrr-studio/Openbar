// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Every ask waiting on the person, on top of the Sessions list (#269): how
// many, Allow all for the ones that look safe, and each ask on its own row
// with its own buttons. A new ask joins at the foot
// (NotchPermissionQueueView.swift).

import { useLocale } from "../i18n";
import { ArrowRight, BadgeCheck, Check, Hand, X } from "lucide-react";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { forwardRef, useLayoutEffect, useRef, type CSSProperties } from "react";
import { quietEntries, QuietButton, QuietMark } from "./QuietMenu";
import { useMenu } from "../shared/ui/Menu";
import { SessionAvatar } from "./SessionAvatar";
import { askClock, clock, displayName, projectColor } from "./format";
import { branchLabel } from "./groups";
import { TeamRows } from "./team/TeamRows";
import { PLAN_TOOL } from "./PermissionCard";
import { answersHere, offersAlways, rowLine, type PermissionQueue as Queue, type QueueRow } from "./queue";
import { S } from "./strings";
import { useSessions } from "./store";
import { codexServer } from "./types";
import { useSettled } from "./useSettled";

/** Spring(response 0.32, damping 0.86), as rows join and leave. */
const ROW_SPRING = { type: "spring", stiffness: 385, damping: 33.8 } as const;

/** The ref lets AnimatePresence lift it out of the list as it leaves, so the rows close up at once. */
export const PermissionQueue = forwardRef<HTMLElement, { queue: Queue; now: number }>(function PermissionQueue(
  { queue, now },
  ref,
) {
  useLocale();
  const reduce = useReducedMotion();
  const allowAll = queue.allowAll;
  // A session's team hangs under its first row, which a new ask never moves (#616).
  const first = new Map<string, string>();
  for (const row of queue.rows) if (!first.has(row.session.id)) first.set(row.session.id, row.id);
  return (
    <motion.section
      ref={ref}
      className="s-queue"
      aria-label={S.queueTitle(queue.count)}
      initial={reduce ? { opacity: 0 } : { opacity: 0, y: -8 }}
      animate={{ opacity: 1, y: 0 }}
      exit={reduce ? { opacity: 0 } : { opacity: 0, y: -8 }}
      transition={reduce ? { duration: 0.15 } : ROW_SPRING}
    >
      <header className="s-queue-head">
        <Hand size={12} strokeWidth={2.4} aria-hidden />
        <span className="s-queue-title">{S.queueTitle(queue.count)}</span>
        {allowAll.length > 0 ? (
          <button
            type="button"
            className="s-queue-all"
            title={S.allowAllHelp}
            aria-label={`${S.allowAll}, ${allowAll.length}`}
            onClick={() => void useSessions.getState().allowAll(queue)}
          >
            <Check size={11} strokeWidth={3} aria-hidden />
            <span>{S.allowAll}</span>
            <span className="s-queue-count">{allowAll.length}</span>
          </button>
        ) : null}
      </header>
      <div className="s-queue-rows">
        {/* No popLayout: an answered row keeps its place as it fades, so a
            double-click on it can't answer the row below. */}
        <AnimatePresence initial={false}>
          {queue.rows.map((row) => (
            <motion.div
              key={row.id}
              layout={reduce ? false : "position"}
              transition={ROW_SPRING}
              initial={reduce ? { opacity: 0 } : { opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              exit={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.97 }}
            >
              <QueueRowView row={row} now={now} />
              {first.get(row.session.id) === row.id ? <TeamRows session={row.session} /> : null}
            </motion.div>
          ))}
        </AnimatePresence>
      </div>
      {queue.heldBack > 0 && allowAll.length > 0 ? (
        <p className="s-queue-held">{S.queueHeldBack(queue.heldBack)}</p>
      ) : null}
    </motion.section>
  );
});

/**
 * "waiting 12 min" where the row's first line has room for everything on it,
 * 12:07 where something would be cut (#616). Set on the element before it
 * paints, so a row never shows one and then the other.
 */
function useShortClock(...shown: (string | null)[]) {
  const line = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    const el = line.current;
    if (!el) return;
    const fit = () => {
      el.classList.remove("is-tight", "no-tool");
      const cut = [...el.children].some((child) => child.scrollWidth > child.clientWidth && child.clientWidth > 0);
      el.classList.toggle("is-tight", cut || el.scrollWidth > el.clientWidth);
      // A letter or two of the tool says nothing; the project gets the room.
      const tool = el.querySelector<HTMLElement>(".s-queue-tool");
      el.classList.toggle("no-tool", !!tool && tool.scrollWidth > tool.clientWidth && tool.clientWidth < 28);
    };
    fit();
    const watch = new ResizeObserver(fit);
    watch.observe(el);
    return () => watch.disconnect();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, shown);
  return line;
}

/** One ask: whose, which tool, what it would run or touch, and why Allow all leaves it out. */
function QueueRowView({ row, now }: { row: QueueRow; now: number }) {
  useLocale();
  const { session, ask } = row;
  const custom = useSessions((s) => s.names[session.id]);
  const lookedAt = useSessions((s) => s.lookedAt[session.id]);
  const decide = useSessions((s) => s.decide);
  const toggleAutoAllow = useSessions((s) => s.toggleAutoAllow);
  // Its buttons wait a moment after it appears, so a click meant for the
  // row that was there cannot answer it.
  const ready = useSettled(row.id);
  const menu = useMenu();
  const name = displayName(session, custom);
  const title = ask.questions.length ? S.questionFor(session.provider) : ask.tool === PLAN_TOOL ? S.plan : ask.tool;
  // A question does nothing until it is answered.
  const risk = ask.questions.length ? null : S.risk(ask.risk);
  const line = rowLine(ask);
  const prose = ask.tool === PLAN_TOOL || ask.questions.length > 0;
  const shown = { ...session, permission: ask };
  const open = () => useSessions.getState().focus(session.id, ask.requestId);
  const branch = branchLabel(session)?.full;
  const waited = askClock(ask, now);
  const color = projectColor(session.project);
  const line1 = useShortClock(name, session.project, title, risk, waited);
  return (
    <>
      <div
        className="s-queue-row"
        onContextMenu={(e) => {
          e.preventDefault();
          menu.open({ x: e.clientX, y: e.clientY }, quietEntries(session));
        }}
      >
        <div className="s-queue-main">
          <button
            type="button"
            className="s-queue-open"
            title={[branch, S.queueOpenHelp].filter(Boolean).join("\n")}
            aria-label={[name, session.project, branch, title, risk, line, waited].filter(Boolean).join(", ")}
            onClick={open}
          >
            <SessionAvatar session={session} now={now} lookedAt={lookedAt} size="queue" agentMark />
            <span className="s-queue-text">
              <span className="s-queue-line1" ref={line1}>
                <span className="s-queue-name">{name}</span>
                <QuietMark session={session} />
                <span
                  className="s-tag"
                  style={
                    {
                      color,
                      background: `color-mix(in srgb, ${color} 16%, transparent)`,
                      "--s-tag-length": [...session.project].length,
                    } as CSSProperties
                  }
                >
                  {session.project}
                </span>
                <span className="s-queue-tool">{title}</span>
                {risk ? <span className="s-queue-risk">{risk}</span> : null}
                <span className="s-clock">{waited}</span>
                <span className="s-clock is-short">{clock(now - ask.since)}</span>
              </span>
              {line ? <span className={`s-queue-detail${prose ? " is-prose" : ""}`}>{line}</span> : null}
            </span>
          </button>
          {/* The ⋯ takes the clock's place, as on a row of the list. Beside the button: one can't hold another. */}
          <span className="s-more-slot">
            <QuietButton session={session} />
          </span>
        </div>
        <div className="s-quick" onClick={(e) => e.stopPropagation()}>
          {answersHere(ask) ? (
            <>
              <button
                type="button"
                className="s-quick-button is-deny"
                aria-label={S.deny}
                title={S.deny}
                disabled={!ready}
                onClick={() => void decide(shown, "deny")}
              >
                <X size={12} strokeWidth={3} />
              </button>
              {offersAlways(row) ? (
                <button
                  type="button"
                  className="s-quick-button is-secondary"
                  aria-label={S.alwaysAllow}
                  title={S.alwaysAllow}
                  disabled={!ready}
                  onClick={() => {
                    // Codex's Always lasts its turn, as on its card.
                    if (codexServer(session)) {
                      if (!useSessions.getState().autoAllow[session.id]) toggleAutoAllow(session.id);
                      void decide(shown, "allow");
                    } else void decide(shown, "always");
                  }}
                >
                  <BadgeCheck size={12} strokeWidth={2.4} />
                </button>
              ) : null}
              <button
                type="button"
                className="s-quick-button is-allow"
                aria-label={S.allow}
                title={S.allow}
                disabled={!ready}
                onClick={() => void decide(shown, "allow")}
              >
                <Check size={12} strokeWidth={3} />
              </button>
            </>
          ) : (
            // A question, a plan or a command to read whole: on its card.
            <button type="button" className="s-button is-secondary" disabled={!ready} onClick={open}>
              <span>{S.queueReview}</span>
              <ArrowRight size={11} strokeWidth={2.5} />
            </button>
          )}
        </div>
      </div>
      {menu.menu}
    </>
  );
}
