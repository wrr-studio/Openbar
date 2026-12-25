// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Start a session later, and queue a prompt for when a turn ends (#512): the
// times the picker offers and how the list tells them. The service keeps,
// starts and sends them (scheduled.rs); nothing here waits on a timer.
// Kept in step with SessionSchedule.swift on the Mac.

import { displayedReset } from "../agents/model";
import type { AgentSnapshot, LimitWindow } from "../agents/types";
import { SPENT_PERCENT } from "./limits";
import type { Provider, QueuedPrompt, ScheduledStart } from "./types";

export type LaterDay = "today" | "tomorrow";

/** A start picked as "when my limit resets" goes this long after it, as a continue does (#511). */
export const AFTER_RESET = 60;

/** A time of day the picker holds. */
export interface Clock {
  hour: number;
  minute: number;
}

/** The moment `clock` names on `day`, in epoch seconds, by the computer's clock. */
export function atFor(day: LaterDay, clock: Clock, nowSeconds: number): number {
  const date = new Date(nowSeconds * 1000);
  date.setHours(clock.hour, clock.minute, 0, 0);
  if (day === "tomorrow") date.setDate(date.getDate() + 1);
  return date.getTime() / 1000;
}

/** What the picker opens on: the next full hour, today, or tomorrow past 23:00. */
export function firstPick(nowSeconds: number): { day: LaterDay; clock: Clock } {
  const date = new Date(nowSeconds * 1000);
  const hour = date.getHours() + 1;
  return hour > 23 ? { day: "tomorrow", clock: { hour: 0, minute: 0 } } : { day: "today", clock: { hour, minute: 0 } };
}

/** The day and clock a scheduled time reads as, for Edit. Past tomorrow it reads as tomorrow. */
export function pickOf(atSeconds: number, nowSeconds: number): { day: LaterDay; clock: Clock } {
  const at = new Date(atSeconds * 1000);
  const today = new Date(nowSeconds * 1000);
  const sameDay = at.toDateString() === today.toDateString();
  return { day: sameDay ? "today" : "tomorrow", clock: { hour: at.getHours(), minute: at.getMinutes() } };
}

/** A field's number kept in range, wrapping as a clock does when stepped past an end. */
export function wrap(value: number, size: number): number {
  return ((Math.round(value) % size) + size) % size;
}

/** What a typed hour or minute reads as: digits only, at most two, kept in range; null when empty. */
export function typed(text: string, size: number): number | null {
  const digits = text.replace(/\D/g, "").slice(-2);
  if (!digits) return null;
  return Math.min(size - 1, Number(digits));
}

const pad = (n: number) => String(n).padStart(2, "0");

/** The clock as the fields show it: 09 and 05. */
export const two = pad;

/**
 * When the limit of an agent's account next resets, in epoch seconds: the
 * latest reset among its spent windows, since the work waits for all of
 * them; with none spent, the session window's, or Grok's plan's. Null while the reading has
 * no reset for it, or for an agent with no plan limits read.
 */
export function accountReset(
  agent: Provider,
  accountId: string | null | undefined,
  snapshot: AgentSnapshot,
  nowSeconds: number,
): number | null {
  if (agent !== "claude" && agent !== "codex" && agent !== "grok") return null;
  const other =
    agent === "claude" && accountId && accountId !== snapshot.claudeAccountId
      ? (snapshot.claudeAccounts ?? []).find((account) => account.id === accountId)
      : undefined;
  if (agent === "claude" && accountId && accountId !== snapshot.claudeAccountId && !other) return null;
  const all: LimitWindow[] = other ? (other.limits?.windows ?? []) : (snapshot.limits[agent]?.windows ?? []);
  // A session waits for its plan, not for a limit in money (#602).
  const windows = all.filter((w) => !w.spend);
  const reset = (w: LimitWindow) => {
    const at = displayedReset(w, nowSeconds * 1000);
    return at !== null && at / 1000 > nowSeconds ? at / 1000 : null;
  };
  const spent = windows
    .filter((w) => w.usedPercent >= SPENT_PERCENT)
    .map(reset)
    .filter((r): r is number => r !== null);
  if (spent.length) return Math.max(...spent);
  // Grok's plan has no session window: its week or month is what resets.
  const session = windows
    .filter((w) => w.kind === "session" || agent === "grok")
    .map(reset)
    .filter((r): r is number => r !== null);
  return session.length ? Math.min(...session) : null;
}

/** The start waits for the person to decide. */
export const asksFor = (start: ScheduledStart): boolean =>
  start.state === "missed" || start.state === "failed" || start.state === "setupFailed";

/** The setup of a start's worktree is on its row: it runs, or it failed (#639). */
export const inSetup = (start: ScheduledStart): boolean => start.state === "settingUp" || start.state === "setupFailed";

/** File names on one line: as many as `most`, then how many more. */
export function namesLine(names: readonly string[], total: number, most = 3): string {
  const shown = names.slice(0, most).join(", ");
  const more = total - Math.min(names.length, most);
  return more > 0 ? `${shown} +${more}` : shown;
}

/** The list's order: what needs an answer first, then by time. */
export function orderStarts(starts: readonly ScheduledStart[]): ScheduledStart[] {
  const rank = (s: ScheduledStart) => (asksFor(s) ? 0 : 1);
  return [...starts].sort((a, b) => rank(a) - rank(b) || a.at - b.at || a.created - b.created);
}

/** The prompts queued on a session that still wait or go, oldest first. */
export function queuedFor(queued: readonly QueuedPrompt[] | undefined, sessionId: string): QueuedPrompt[] {
  return (queued ?? []).filter((p) => p.session === sessionId && p.state !== "unsent");
}

/** The prompts left unsent, of any session, oldest first. */
export function unsent(queued: readonly QueuedPrompt[] | undefined): QueuedPrompt[] {
  return (queued ?? []).filter((p) => p.state === "unsent");
}

/** The first line of a prompt, as the list shows it. */
export function promptLine(text: string): string {
  return text.trim().split(/\r?\n/)[0]?.trim() ?? "";
}

/** Send when done shows while the session works and words are written; pictures go only with Send. */
export function offersSendWhenDone(phase: string, hasText: boolean, hasImages: boolean): boolean {
  return (phase === "generating" || phase === "runningTool") && hasText && !hasImages;
}
