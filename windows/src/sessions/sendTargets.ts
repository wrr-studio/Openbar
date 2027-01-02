// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Who a screenshot can go to (#659): the sessions its preview lists, the one
// picked in advance, and what typing leaves of them. SessionSendTargets.swift
// on the Mac, by the same rules.

import { displayName } from "./format";
import { isWsl } from "./wsl";
import { isWaiting, PROVIDER_NAMES, type Session } from "./types";

/** Why a session listed can't take the picture: it takes text only, or it asks something first. */
export type SendBlock = "textOnly" | "asking";

export interface SendTarget {
  session: Session;
  block: SendBlock | null;
}

const lastWork = (s: Session) => s.lastActive ?? s.phaseSince ?? 0;

/** The sessions a reply reaches, newest work first. Hidden and ended ones stay out. */
export function sendTargets(sessions: Session[]): SendTarget[] {
  return sessions
    .filter((s) => s.acceptsReplies && s.ended === undefined && !s.background?.ended && s.quiet?.mode !== "hide")
    .sort((a, b) => lastWork(b) - lastWork(a) || (a.id < b.id ? -1 : 1))
    .map((session) => ({ session, block: blockOf(session) }));
}

export function blockOf(session: Session): SendBlock | null {
  // A host or a container can't open this computer's files; a WSL distribution can (#657).
  if (session.remote && !isWsl(session.remote)) return "textOnly";
  return isWaiting(session.phase) || session.waitingFor ? "asking" : null;
}

/**
 * The session picked in advance: the one whose page is open, else the one the
 * captured window belongs to, else the one last at work. `captured` may name
 * several (two agents in one project): the last at work of them. The first two
 * are picked even while they ask something, which the preview then says.
 */
export function pickedInAdvance(targets: SendTarget[], open: string | null, captured: string[]): string | null {
  const able = targets.filter((t) => t.block !== "textOnly");
  const free = (among: SendTarget[]) => among.find((t) => t.block === null) ?? among[0];
  const found =
    able.find((t) => t.session.id === open) ??
    free(able.filter((t) => captured.includes(t.session.id))) ??
    able.find((t) => t.block === null) ??
    able[0];
  return found?.session.id ?? null;
}

const plain = (text: string) => text.normalize("NFD").replace(/\p{M}/gu, "").replace(/ł/gi, "l").toLocaleLowerCase();

/** Those whose name, project or agent has every word typed. */
export function filterTargets(targets: SendTarget[], typed: string, names: Record<string, string> = {}): SendTarget[] {
  const words = plain(typed).split(/\s+/).filter(Boolean);
  if (!words.length) return targets;
  return targets.filter(({ session }) => {
    const text = plain(
      `${displayName(session, names[session.id])} ${session.project} ${PROVIDER_NAMES[session.provider] ?? ""}`,
    );
    return words.every((word) => text.includes(word));
  });
}

/** Whether the pick can be seen: what is typed may leave it out, and Enter never goes to one out of sight. */
export function inSight(shown: SendTarget[], typed: string, pick: string | null, extra: string[] = []): boolean {
  return !typed.trim() || pick === null || extra.includes(pick) || shown.some((t) => t.session.id === pick);
}

/** The entry a key moves to, past those that can't take it; stops at the ends. */
export function step(targets: SendTarget[], from: string | null, by: 1 | -1, extra: string[] = []): string | null {
  const ids = [...targets.filter((t) => t.block !== "textOnly").map((t) => t.session.id), ...extra];
  if (!ids.length) return null;
  const at = from === null ? -1 : ids.indexOf(from);
  if (at < 0) return by > 0 ? ids[0]! : ids.at(-1)!;
  return ids[Math.min(ids.length - 1, Math.max(0, at + by))]!;
}
