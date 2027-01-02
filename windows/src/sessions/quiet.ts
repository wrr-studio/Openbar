// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

// Sessions the person muted or hid, and quiet hours (#310; quiet.rs). A muted
// session stays in the list with its state but makes no sound, opens no
// island and sends no reminder; a hidden one is not listed until asked for.

import type { QuietFolder, SessionPrefs } from "../shared/prefs";
import type { Session } from "./types";

export const isMuted = (session: Pick<Session, "quiet">) => session.quiet?.mode === "mute";
export const isHidden = (session: Pick<Session, "quiet">) => session.quiet?.mode === "hide";
/** Muted or hidden: nothing of it reaches the person by itself. */
export const isQuiet = (session: Pick<Session, "quiet">) => session.quiet !== undefined;

type Hours = Pick<
  SessionPrefs,
  "quietHours" | "quietFrom" | "quietTo" | "quietDays" | "quietAsksThrough" | "quietFocus"
>;

/** Minutes after midnight of "HH:MM", or null for anything else. */
export function minutesOf(time: string): number | null {
  const match = /^(\d{1,2}):(\d{2})$/.exec(time.trim());
  if (!match) return null;
  const hours = Number(match[1]);
  const minutes = Number(match[2]);
  return hours < 24 && minutes < 60 ? hours * 60 + minutes : null;
}

/**
 * Whether the clock is inside the quiet hours: from–to on the chosen days,
 * crossing midnight when `to` is earlier than `from`. A day names the day the
 * period starts, so 22:00–08:00 on Friday runs into Saturday morning. It goes
 * by the wall clock, so the night clocks change is as long as the clock says.
 */
export function inQuietHours(hours: Hours, now: Date): boolean {
  if (!hours.quietHours) return false;
  const from = minutesOf(hours.quietFrom);
  const to = minutesOf(hours.quietTo);
  if (from === null || to === null || from === to) return false;
  const at = now.getHours() * 60 + now.getMinutes();
  const today = now.getDay();
  const yesterday = (today + 6) % 7;
  const on = (day: number) => hours.quietDays.includes(day);
  if (from < to) return on(today) && at >= from && at < to;
  return (at >= from && on(today)) || (at < to && on(yesterday));
}

/** Quiet hours are in force: the clock says so, or Focus / Do Not Disturb does where the person asked. */
export function quietNow(hours: Hours, now: Date, dnd: boolean | null): boolean {
  if (!hours.quietHours) return false;
  return inQuietHours(hours, now) || (hours.quietFocus && dnd === true);
}

export type Attention = "permission" | "question" | "finished" | "error" | "limit" | "started";

/** Whether something of this kind may make a sound or open the island by itself right now. */
export function mayInterrupt(hours: Hours, now: Date, dnd: boolean | null, kind: Attention): boolean {
  if (!quietNow(hours, now, dnd)) return true;
  return kind === "permission" && hours.quietAsksThrough;
}

/** The folder a session's menu would mute: its project, with the host it runs on. */
export function folderOf(session: Pick<Session, "cwd" | "remote" | "windowsFolder">): QuietFolder {
  // One in WSL on a Windows drive is in the same project as from Windows (#657).
  const remote = session.windowsFolder ? undefined : session.remote;
  const flat = (session.windowsFolder ?? session.cwd).replace(/\\/g, "/");
  const markers = ["/.claude/worktrees/", "/.openbar/worktrees/", "/.gemini/worktrees/"];
  const lower = flat.toLowerCase();
  let path = flat;
  for (const marker of markers) {
    const at = lower.indexOf(marker);
    if (at >= 0) {
      path = flat.slice(0, at);
      break;
    }
  }
  const trimmed = path.length > 1 ? path.replace(/\/+$/, "") : path;
  return { path: trimmed, ...(remote ? { remote } : {}), mode: "mute" };
}

/** The folder rule that already covers this exact project, if any. */
export function ruleFor(folders: readonly QuietFolder[], target: QuietFolder): QuietFolder | undefined {
  const same = (path: string) => path.replace(/\\/g, "/").replace(/\/+$/, "").toLowerCase();
  return folders.find((f) => (f.remote ?? "") === (target.remote ?? "") && same(f.path) === same(target.path));
}

/** The folders with this one added or, when it is there, changed to `mode`. */
export function withFolder(folders: readonly QuietFolder[], target: QuietFolder): QuietFolder[] {
  const at = folders.findIndex((f) => ruleFor([f], target));
  if (at < 0) return [...folders, target];
  return folders.map((f, i) => (i === at ? { ...f, mode: target.mode } : f));
}

export function withoutFolder(folders: readonly QuietFolder[], target: QuietFolder): QuietFolder[] {
  return folders.filter((f) => !ruleFor([f], target));
}
