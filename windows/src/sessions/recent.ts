// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Recent (#332): sessions that ended in the last days, read from the agents'
// own files by the app (sessions/recent.rs), grouped and searched here.

import type { Grouping } from "../shared/prefs";
import { formattingLocale } from "../i18n";
import { PROVIDER_NAMES, type Provider } from "./types";

/** How a session ended, as its own log tells it. */
export type RecentEnding = "finished" | "stopped" | "limit" | "unknown";

/** Whether the session's folder is still there: a worktree the island removed (#162) can be made again. */
export type RecentFolder = "ok" | "worktreeGone" | "missing";

export interface RecentSession {
  /** `<provider>:<session id>`, the key hiding goes by. */
  key: string;
  id: string;
  provider: Extract<Provider, "claude" | "codex" | "grok">;
  /** The Claude Code config folder or `CODEX_HOME` it ran under. */
  home: string;
  /** The account's name when more than one is in use (#216). */
  accountLabel?: string;
  cwd: string;
  project: string;
  branch?: string;
  /** The agent's own title. Without previews only a name a person gave it; never prompt text. */
  title?: string;
  startedAt: number;
  endedAt: number;
  ending: RecentEnding;
  /** When the plan's limit that stopped it lets go (epoch seconds). */
  resetsAt?: number;
  folder: RecentFolder;
  /** `claude --bg --resume`, or Codex's app server for a thread it ran. */
  canBackground: boolean;
  canFork: boolean;
}

export interface RecentGroup {
  key: string;
  kind: "project" | "agent";
  title: string;
  provider?: Provider;
  sessions: RecentSession[];
}

/** Newest first. */
export function orderRecent(list: readonly RecentSession[]): RecentSession[] {
  return [...list].sort((a, b) => b.endedAt - a.endedAt || a.key.localeCompare(b.key));
}

/** Groups in the order of their newest session; each keeps newest first. */
export function groupRecent(ordered: readonly RecentSession[], by: Exclude<Grouping, "none">): RecentGroup[] {
  const groups = new Map<string, RecentGroup>();
  for (const session of ordered) {
    const key = by === "agent" ? `recent:agent:${session.provider}` : `recent:project:${session.project}`;
    let group = groups.get(key);
    if (!group) {
      group =
        by === "agent"
          ? { key, kind: "agent", title: PROVIDER_NAMES[session.provider], provider: session.provider, sessions: [] }
          : { key, kind: "project", title: session.project, sessions: [] };
      groups.set(key, group);
    }
    group.sessions.push(session);
  }
  return [...groups.values()];
}

/** Case and accents folded, so "cafe" finds "Café". */
function fold(text: string): string {
  return text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
}

/**
 * What a search finds: only what the row shows (project, branch, the name on
 * the row), so with previews off no word of a prompt can match.
 */
export function searchRecent(
  list: readonly RecentSession[],
  query: string,
  shownName: (session: RecentSession) => string,
): RecentSession[] {
  const words = fold(query).split(/\s+/).filter(Boolean);
  if (words.length === 0) return [...list];
  return list.filter((session) => {
    const haystack = fold([session.project, session.branch ?? "", shownName(session)].join(" "));
    return words.every((word) => haystack.includes(word));
  });
}

/** "5m", "2h", "3d", "2w": how long ago, in the island's language, as short as it gets. */
export function ago(at: number, now: number): string {
  const seconds = Math.max(0, now - at);
  const unit = (value: number, name: "minute" | "hour" | "day" | "week") =>
    new Intl.NumberFormat(formattingLocale(), { style: "unit", unit: name, unitDisplay: "narrow" }).format(value);
  if (seconds < 60) return unit(1, "minute");
  if (seconds < 3600) return unit(Math.floor(seconds / 60), "minute");
  if (seconds < 86_400) return unit(Math.floor(seconds / 3600), "hour");
  if (seconds < 7 * 86_400) return unit(Math.floor(seconds / 86_400), "day");
  return unit(Math.floor(seconds / (7 * 86_400)), "week");
}

/** A clock time, "14:20", or a weekday with it past today. */
export function clockAt(at: number, now: number): string {
  const date = new Date(at * 1000);
  const sameDay = new Date(now * 1000).toDateString() === date.toDateString();
  return new Intl.DateTimeFormat(formattingLocale(), {
    ...(sameDay ? {} : { weekday: "short" }),
    hour: "numeric",
    minute: "2-digit",
  }).format(date);
}

/** The row's name: the island's own name for it, the agent's title, or the agent and when it ran. */
export function recentName(session: RecentSession, custom: string | undefined, now: number): string {
  return (
    custom?.trim() ||
    session.title?.trim() ||
    `${PROVIDER_NAMES[session.provider]} · ${clockAt(session.startedAt, now)}`
  );
}
