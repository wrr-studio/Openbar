// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// One sentence for a turn that ended (#658), as the service worked it out
// (sessions/sentence.rs; SessionSentence.swift): what was done, and what the
// session wants from the person. Here: where it shows, and what it leaves out
// of the reply below it.

import { S } from "./strings";
import type { Phase, Session } from "./types";

/** The last turn ended on a question and the person has not looked at it yet. */
export const asksYou = (session: Pick<Session, "phase" | "asks">): boolean =>
  session.phase === "finished" && !!session.asks;

/** The phase a session looks like: a turn that ended on a question looks like one that waits for an answer. */
export const lookOf = (session: Pick<Session, "phase" | "asks">): Phase =>
  asksYou(session) ? "waitingInput" : session.phase;

/**
 * What the turn did in figures, before a sentence that was worked out from
 * the reply: "4 files · Tests passed". The agent's own words say it themselves.
 */
export function sentenceFacts(session: Session): string {
  if (session.sentence?.source !== "reply") return "";
  const handoff = session.handoff;
  if (!handoff) return "";
  const checks = handoff.checks.filter((c) => c.outcome === "failed" || c.outcome === "passed");
  // A failed check is worth the place more than one that passed.
  const check =
    checks.findLast((c) => c.outcome === "failed") ?? checks.findLast((c) => c.kind === "test") ?? checks.at(-1);
  return [
    handoff.changedCount > 0 ? S.handoffFiles(handoff.changedCount) : "",
    check ? S.handoffCheck(S.handoffKind(check.kind), check.outcome) : "",
  ]
    .filter(Boolean)
    .join(" · ");
}

/** The whole sentence, for a tooltip or a screen reader. */
export const sentenceText = (session: Pick<Session, "sentence">): string =>
  [session.sentence?.said, session.sentence?.ask].filter(Boolean).join(" ");

/** The reply without the agent's own line, which shows above it. */
export function withoutLines(text: string, lines: readonly string[] | undefined): string {
  if (!lines?.length) return text;
  let rest = text;
  for (const line of lines) rest = rest.split(line).join("");
  return rest.replace(/\n{3,}/g, "\n\n").trim();
}

/** Whether a page shows the sentence over the reply: not when it is the whole reply. */
export const overReply = (session: Session): boolean =>
  !!session.sentence && !session.sentence.whole && (session.phase === "finished" || session.phase === "idle");
