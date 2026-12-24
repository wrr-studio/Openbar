// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// How many turns finished today: the snowman is dressed by them. The island
// counts, and the other windows read what it kept (FestiveTally.swift).

import { terminalSound } from "../sessions/waitingSound";
import type { Session } from "../sessions/types";
import { dayKey } from "./season";

const TALLY_KEY = "festive.finished";

export interface Tally {
  day: string;
  count: number;
  /** The latest turn's end counted so far, in epoch seconds. */
  last: number;
}

/** Counts turns that finished on `date`'s day after the last one counted; a new day starts from none. */
export function tallied(tally: Tally, sessions: readonly Session[], date: Date): Tally {
  const day = dayKey(date);
  let next = tally.day === day ? tally : { day, count: 0, last: tally.last };
  const ends = sessions
    .map((session) => terminalSound(session))
    .filter((event) => event?.kind === "finished" && dayKey(new Date(event.at * 1000)) === day)
    .map((event) => event!.at)
    .sort((a, b) => a - b);
  for (const at of ends) if (at > next.last) next = { ...next, count: next.count + 1, last: at };
  return next;
}

export function loadTally(): Tally {
  try {
    const kept = JSON.parse(localStorage.getItem(TALLY_KEY) ?? "null") as Partial<Tally> | null;
    if (kept && typeof kept.day === "string" && Number.isFinite(kept.count) && Number.isFinite(kept.last))
      return { day: kept.day, count: Math.max(0, Math.trunc(kept.count!)), last: kept.last! };
  } catch {
    // Unreadable: the day starts over.
  }
  return { day: "", count: 0, last: 0 };
}

export function saveTally(tally: Tally) {
  try {
    localStorage.setItem(TALLY_KEY, JSON.stringify(tally));
  } catch {
    // Counted until the island reloads.
  }
}

/** Follows today's count from a window that does not count itself. */
export function watchTally(change: (finished: number) => void): () => void {
  const read = () => {
    const tally = loadTally();
    change(tally.day === dayKey(new Date()) ? tally.count : 0);
  };
  const stored = (event: StorageEvent) => {
    if (event.key === TALLY_KEY) read();
  };
  read();
  window.addEventListener("storage", stored);
  return () => window.removeEventListener("storage", stored);
}
