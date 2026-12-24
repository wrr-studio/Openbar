// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// When the holiday look is on: 1 December to 7 January, or always, or never
// (FestiveSeason.swift). Plain dates in local time, so it can be tested.

export type FestiveMode = "season" | "always" | "never";
export const FESTIVE_MODES: readonly FestiveMode[] = ["season", "always", "never"];

/** The first day, in December, and the last, in January. */
const FIRST_DAY = 1;
const LAST_DAY = 7;

export function inSeason(date: Date): boolean {
  const month = date.getMonth();
  return (month === 11 && date.getDate() >= FIRST_DAY) || (month === 0 && date.getDate() <= LAST_DAY);
}

export const festiveOn = (mode: FestiveMode, date: Date): boolean =>
  mode === "always" || (mode === "season" && inSeason(date));

/** The winter a date belongs to, by its December: one greeting a winter. */
export const winterOf = (date: Date): number => date.getFullYear() - (date.getMonth() < 6 ? 1 : 0);

const at = (year: number, month: number, day: number) => new Date(year, month, day).getTime();

/** The next midnight the season starts or ends at, in milliseconds. */
export function nextSeasonChange(date: Date): number {
  const year = date.getFullYear();
  const now = date.getTime();
  const changes = [at(year, 0, LAST_DAY + 1), at(year, 11, FIRST_DAY), at(year + 1, 0, LAST_DAY + 1)];
  return changes.find((change) => change > now)!;
}

/** The next New Year's midnight, in milliseconds. */
export const nextNewYear = (date: Date): number => at(date.getFullYear() + 1, 0, 1);

/** 24, 25 and 26 December: presents wait by the snowman. */
export const presentDays = (date: Date): boolean =>
  date.getMonth() === 11 && date.getDate() >= 24 && date.getDate() <= 26;

/** A local day as text, for what is counted by the day. */
export function dayKey(date: Date): string {
  const two = (value: number) => String(value).padStart(2, "0");
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}`;
}
