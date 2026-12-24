// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// What the island's own window does for the holidays: counts the turns that
// finish, which sweep the lights green and build the snowman, greets once a
// winter, counts down to New Year, and puts a hat on the tray icon.

import { PartyPopper, Snowflake } from "lucide-react";
import { useIsland } from "../island/store";
import { useSessions } from "../sessions/store";
import { bridge } from "../shared/bridge";
import { setPrefs } from "../shared/prefs";
import { nextNewYear, winterOf } from "./season";
import { useFestive } from "./store";
import { festiveStrings as S } from "./strings";
import { loadTally, saveTally, tallied } from "./tally";

/** Ice, for the notices' glyph and title. */
const TINT = "#a9d8ff";
const GOLD = "#ffcf5a";

// MARK: Finished turns

function followSessions(): () => void {
  let tally = loadTally();
  let first = true;
  const count = () => {
    if (!useFestive.getState().on) return;
    const next = tallied(tally, useSessions.getState().snapshot.sessions, new Date());
    // The turns that ended before the island started count, without a sweep for them.
    const fresh = !first && next.count > tally.count && next.day === tally.day;
    first = false;
    if (next !== tally) {
      tally = next;
      saveTally(tally);
    }
    if (useFestive.getState().finished !== tally.count) useFestive.setState({ finished: tally.count });
    if (fresh) useFestive.setState({ sweep: performance.now() / 1000 });
  };
  count();
  const offSessions = useSessions.subscribe((s, before) => {
    if (s.snapshot !== before.snapshot) count();
  });
  const offFestive = useFestive.subscribe((s, before) => {
    if (s.on && !before.on) count();
  });
  return () => {
    offSessions();
    offFestive();
  };
}

// MARK: The greeting

const GREETS_AFTER = 7000;
const GREETS_AGAIN = 60_000;

/** One notice a winter says what the snow is; a tap on it opens the island. */
export function greet(): boolean {
  return useIsland.getState().showNotice({
    id: "festive-greeting",
    kind: "festive",
    title: S.greeting,
    detail: S.greetingDetail,
    priority: 1,
    duration: 8,
    icon: Snowflake,
    tint: TINT,
  });
}

function greetOnce(): () => void {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const plan = (wait: number) => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      const { settings, expanded, attentionFullscreen } = useIsland.getState();
      const winter = winterOf(new Date());
      if (!useFestive.getState().on || settings.festiveGreeted === winter) return;
      // Not over something else: another try a minute later.
      if (!settings.enabled || expanded || attentionFullscreen || !greet()) return plan(GREETS_AGAIN);
      void setPrefs({ island: { festiveGreeted: winter } }).catch(() => undefined);
    }, wait);
  };
  if (useFestive.getState().on) plan(GREETS_AFTER);
  const off = useFestive.subscribe((s, before) => {
    if (s.on && !before.on) plan(GREETS_AFTER);
  });
  return () => {
    clearTimeout(timer);
    off();
  };
}

// MARK: New Year

const COUNTS_FROM = 10;
const LONGEST_WAIT = 12 * 60 * 60 * 1000;
const FIREWORKS_LAST = 3 * 60 * 1000;
const PARTY_LASTS = 25_000;
let partyTimer: ReturnType<typeof setTimeout> | undefined;

/** Fireworks in the open island, and the lights run for a while. */
export function celebrate() {
  useFestive.setState({ fireworksUntil: Date.now() + FIREWORKS_LAST, party: true });
  clearTimeout(partyTimer);
  partyTimer = setTimeout(() => useFestive.setState({ party: false }), PARTY_LASTS);
  useIsland.getState().showNotice({
    id: "festive-new-year",
    kind: "festive",
    title: S.happyNewYear,
    priority: 1,
    duration: 9,
    icon: PartyPopper,
    tint: GOLD,
  });
}

/** Counts the last seconds before `midnight`; a computer that slept through it says nothing. */
export function followNewYear(midnightAfter: (date: Date) => number = nextNewYear): () => void {
  let midnight = midnightAfter(new Date());
  let timer: ReturnType<typeof setTimeout> | undefined;
  const wait = (ms: number) => {
    timer = setTimeout(check, Math.max(20, Math.min(LONGEST_WAIT, ms)));
  };
  function check() {
    const left = midnight - Date.now();
    if (left > COUNTS_FROM * 1000) return wait(left - COUNTS_FROM * 1000);
    const shows = useFestive.getState().visits;
    if (left <= 0) {
      if (shows && left > -30_000) celebrate();
      midnight = midnightAfter(new Date(Date.now() + 1000));
      return wait(LONGEST_WAIT);
    }
    const seconds = Math.ceil(left / 1000);
    if (shows)
      useIsland.getState().showNotice({
        id: "festive-new-year",
        kind: "festive",
        title: S.newYearIn(seconds),
        priority: 1,
        duration: 2.5,
        icon: PartyPopper,
        tint: GOLD,
      });
    wait(left - (seconds - 1) * 1000);
  }
  check();
  return () => clearTimeout(timer);
}

// MARK: The tray icon

/** Its hat goes with the winter outfits. */
export function dressTray(): () => void {
  let worn = false;
  const dress = () => {
    const { outfits } = useFestive.getState();
    if (outfits === worn) return;
    worn = outfits;
    bridge.tray.hat(worn).catch(() => {});
  };
  dress();
  return useFestive.subscribe(dress);
}

let stop: (() => void) | null = null;

/** Starts everything above; the parts that are off cost nothing. */
export function startFestive() {
  stop?.();
  const parts = [followSessions(), greetOnce(), followNewYear(), dressTray()];
  stop = () => {
    parts.forEach((part) => part());
    clearTimeout(partyTimer);
    stop = null;
  };
  return stop;
}
