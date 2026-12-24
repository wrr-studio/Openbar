// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// Which parts of the holiday look are on, for every window that draws them.
// Off until a window follows the preferences (followFestive), so nothing
// else, tests included, changes with the date.

import { create } from "zustand";
import type { IslandSettings } from "../island/settings";
import { setWinterOutfits } from "../sessions/clawd/costume";
import { inTauri } from "../shared/bridge";
import { festiveOn, nextSeasonChange } from "./season";

export type FestiveSettings = Pick<
  IslandSettings,
  "festive" | "festiveSnow" | "festiveLights" | "festiveOutfits" | "festiveVisits"
>;

export interface FestiveState {
  on: boolean;
  snow: boolean;
  lights: boolean;
  outfits: boolean;
  visits: boolean;
  /** Turns that finished today, which the snowman grows by. */
  finished: number;
  /** When the lights last swept green for a finished turn, on the page's clock in seconds. */
  sweep: number | null;
  /** Fireworks light the open island until then, in epoch milliseconds. */
  fireworksUntil: number;
  /** The lights celebrate New Year. */
  party: boolean;
}

const OFF = { on: false, snow: false, lights: false, outfits: false, visits: false };

const QUIET = { finished: 0, sweep: null, fireworksUntil: 0, party: false };

export const useFestive = create<FestiveState>(() => ({ ...OFF, ...QUIET }));

export function festiveParts(settings: FestiveSettings, date: Date) {
  if (!festiveOn(settings.festive, date)) return OFF;
  return {
    on: true,
    snow: settings.festiveSnow,
    lights: settings.festiveLights,
    outfits: settings.festiveOutfits,
    visits: settings.festiveVisits,
  };
}

/** The longest a timer is set for: past about 24 days a browser's fires at once. */
const LONGEST_WAIT = 12 * 60 * 60 * 1000;

let latest: FestiveSettings | null = null;
let timer: ReturnType<typeof setTimeout> | undefined;

function apply() {
  if (!latest) return;
  const date = new Date();
  const parts = festiveParts(latest, date);
  const now = useFestive.getState();
  if ((Object.keys(parts) as (keyof typeof parts)[]).some((key) => parts[key] !== now[key])) useFestive.setState(parts);
  setWinterOutfits(parts.outfits);
  clearTimeout(timer);
  if (latest.festive === "season") {
    timer = setTimeout(apply, Math.min(LONGEST_WAIT, Math.max(1000, nextSeasonChange(date) - date.getTime() + 500)));
  }
}

/** Follows `settings`: called on every change of the preferences. */
export function followFestive(settings: FestiveSettings) {
  latest = settings;
  apply();
}

/**
 * The same for a window's preferences. In a plain browser the look shows only
 * when asked for (?festive), so pictures and layout checks do not change with
 * the date.
 */
export function followFestivePrefs(settings: FestiveSettings) {
  if (inTauri) followFestive(settings);
  else if (typeof location !== "undefined" && new URLSearchParams(location.search).has("festive"))
    followFestive({ ...settings, festive: settings.festive === "never" ? "never" : "always" });
}

/** For tests: everything off again. */
export function resetFestive() {
  latest = null;
  clearTimeout(timer);
  useFestive.setState({ ...OFF, ...QUIET });
  setWinterOutfits(false);
}
