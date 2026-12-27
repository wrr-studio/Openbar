// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The island's view of Claude Code sessions: the latest snapshot from the
// Rust service, which session page is open, drafts kept while the island
// closes, and the actions that go back to Rust.

import { withTeams } from "./team/team";
import { create } from "zustand";
import { bridge } from "../shared/bridge";
import { flush as flushStill, whenStill } from "../shared/stillness";
import { localCostumeStore } from "./clawd/costume";
import { autoAllowConsent } from "./autoAllowConsent";
import { codexServer, leftTyped } from "./types";
import type {
  BatchClick,
  Decision,
  PlanMode,
  ReplyAttachment,
  ReplyFailure,
  Session,
  SessionEvent,
  Snapshot,
} from "./types";
import { DEFAULT_SESSION_PREFS, type SessionPrefs } from "../shared/prefs";
import type { AwayCardState } from "./away";
import { asks, type PermissionQueue } from "./queue";
import { displayName } from "./format";
import { startExternal } from "./external";

/** A permission must be on screen this long before a click or Ctrl+Y can answer it. */
export const SETTLE_DELAY = 0.8;
export const REPLY_LIMIT = 4000;
export const OWN_ANSWER_LIMIT = 7500;

export interface NewStart {
  pictures: ReplyAttachment[];
  words: string;
}

interface SessionsState {
  snapshot: Snapshot;
  /** The session whose page is open, if any. */
  focused: string | null;
  /** The ask that page shows, when the queue opened it on one behind another (#269). */
  focusedRequest: string | null;
  /** When each permission request first showed, by request id. */
  shownAt: Record<string, number>;
  drafts: Record<string, string>;
  attachments: Record<string, ReplyAttachment[]>;
  names: Record<string, string>;
  lookedAt: Record<string, number>;
  renaming: boolean;
  /** The page that starts a new session is open. */
  composing: boolean;
  /** What that page begins with, from a screenshot (#659). */
  newStart: NewStart | null;
  /** Opens that page with pictures and words. */
  compose(start: NewStart): void;
  removeNewPicture(path: string): void;
  /** Hidden sessions (#310) show in the list for now. */
  showHidden: boolean;
  /** The background session whose output shows in place of its work. Kept here: enlarging the page remounts it. */
  logsFor: string | null;
  /** The wardrobe is open on the focused session's page. */
  wardrobe: boolean;
  /** The "while you were away" card the island shows on return (#215). */
  away: AwayCardState | null;
  /** The last such card, for the Sessions page to bring back once it closed (#658). */
  lastAway: AwayCardState | null;
  /** Explicit opt-in for the current Codex turn; cleared when it ends. */
  autoAllow: Record<string, boolean>;
  toggleAutoAllow(id: string): void;
  /** Codex's Always tapped on the phone (#214): on for the turn, never toggled off. */
  enableAutoAllow(id: string): void;
  /** The section's preferences (Settings › Sessions). */
  prefs: SessionPrefs;
  /** Outfits changed in the wardrobe, by session (or subagent) key. */
  costumes: Record<string, string>;
  setCostume(key: string, code: string | null): void;
  /** "Couldn’t find that window" shows until this time. */
  openFailedUntil: number;
  /** The session whose tmux or zellij Open found detached, offering Attach until `until` (#235). */
  detached: { id: string; until: number } | null;
  receive(snapshot: Snapshot): void;
  focus(id: string | null, request?: string | null): void;
  /** Allows every ask of the queue that looks safe and has been on screen a moment (#269). */
  allowAll(queue: PermissionQueue): Promise<number>;
  setDraft(id: string, text: string): void;
  addAttachments(id: string, images: ReplyAttachment[]): void;
  /** Puts a picture where another one was, with the marks drawn on it (#659). */
  replaceAttachment(id: string, path: string, image: ReplyAttachment): void;
  removeAttachment(id: string, path: string): void;
  rename(id: string, name: string): void;
  /** `batch` names an Allow all click, so the app lists the ask once it went through (#281). */
  decide(
    session: Session,
    decision: Decision,
    planMode?: PlanMode,
    inspectionToken?: string,
    batch?: BatchClick,
  ): Promise<boolean>;
  answer(session: Session, answers: Record<string, string | string[]>): Promise<boolean>;
  skip(session: Session): Promise<boolean>;
  reply(session: Session, text: string, images: string[]): Promise<ReplyFailure | null>;
  openWindow(session: Session): Promise<boolean>;
  /** Attaches the session's detached tmux or zellij in a new terminal window. */
  attachDetached(session: Session): Promise<boolean>;
}

const EMPTY: Snapshot = {
  sessions: [],
  counts: { working: 0, workingCodex: 0, waiting: 0, finished: 0 },
  previews: false,
  hooksInstalled: false,
};

const now = () => Date.now() / 1000;
const costumeStore = localCostumeStore();
const autoAllowStore = autoAllowConsent();

function loadNames(): Record<string, string> {
  try {
    return JSON.parse(localStorage.getItem("sessions.names") ?? "{}");
  } catch {
    return {};
  }
}

/** An id for one Allow all click. */
export function batchId(): string {
  try {
    return crypto.randomUUID();
  } catch {
    return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
  }
}

/** The request is still the one shown for that session, and has been on screen long enough. */
export function settled(state: Pick<SessionsState, "shownAt">, session: Session, at = now()): boolean {
  const p = session.permission;
  if (!p) return false;
  const shown = state.shownAt[p.requestId];
  return shown !== undefined && at - shown >= SETTLE_DELAY;
}

export const useSessions = create<SessionsState>()((set, get) => ({
  snapshot: EMPTY,
  focused: null,
  focusedRequest: null,
  shownAt: {},
  drafts: {},
  attachments: {},
  names: loadNames(),
  lookedAt: {},
  renaming: false,
  composing: false,
  newStart: null,
  compose(newStart) {
    get().focus(null);
    set({ composing: true, newStart });
  },
  removeNewPicture: (path) =>
    set((s) =>
      s.newStart ? { newStart: { ...s.newStart, pictures: s.newStart.pictures.filter((x) => x.path !== path) } } : {},
    ),
  showHidden: false,
  logsFor: null,
  wardrobe: false,
  away: null,
  lastAway: null,
  autoAllow: {},
  enableAutoAllow(id) {
    if (get().autoAllow[id]) return;
    get().toggleAutoAllow(id);
  },
  toggleAutoAllow(id) {
    if (
      !get().snapshot.sessions.some(
        (s) => s.id === id && codexServer(s) && s.phase !== "finished" && s.phase !== "idle",
      )
    )
      return;
    set((s) => ({ autoAllow: { ...s.autoAllow, [id]: !s.autoAllow[id] } }));
  },
  prefs: DEFAULT_SESSION_PREFS,
  costumes: costumeStore.all(),
  openFailedUntil: 0,
  detached: null,

  setCostume(key, code) {
    const live = new Set(get().snapshot.sessions.map((x) => x.id));
    costumeStore.set(key, code, live);
    set({ costumes: costumeStore.all() });
  },

  receive(raw) {
    // Teams come apart from the sessions they belong to (#311).
    const snapshot = withTeams(raw);
    const previous = get();
    // Expire consent before subscribers can schedule approvals for a new turn.
    // Comparing turn starts also covers a completion missed between snapshots.
    const granted = {
      ...autoAllowStore.restore(snapshot.sessions),
      ...Object.fromEntries(
        Object.entries(previous.autoAllow).filter(([id, enabled]) => {
          if (!enabled) return false;
          const session = snapshot.sessions.find((s) => s.id === id);
          const before = previous.snapshot.sessions.find((s) => s.id === id);
          return (
            !!session &&
            codexServer(session) &&
            session.phase !== "finished" &&
            session.phase !== "idle" &&
            !!before &&
            (before.turnStarted === undefined ||
              session.turnStarted === undefined ||
              before.turnStarted === session.turnStarted)
          );
        }),
      ),
    };
    // The same grants keep the same object: a new one each second would go to
    // the tray's panel as a change every time (sharedState).
    const autoAllow = sameFlags(granted, previous.autoAllow) ? previous.autoAllow : granted;
    const shownAt: Record<string, number> = {};
    const t = now();
    // Every ask a session holds settles on its own, the ones behind the first too (#269).
    for (const s of snapshot.sessions) {
      for (const p of asks(s)) shownAt[p.requestId] = get().shownAt[p.requestId] ?? t;
    }
    set({ snapshot, shownAt, autoAllow });
  },

  focus(id, request = null) {
    set((s) => ({
      focused: id,
      focusedRequest: id ? request : null,
      renaming: false,
      logsFor: null,
      wardrobe: false,
      away: null,
      lookedAt: id ? { ...s.lookedAt, [id]: now() } : s.lookedAt,
    }));
    if (id) void bridge.sessions.acknowledge(id);
    void bridge.sessions.focus(id);
  },

  setDraft: (id, text) => set((s) => ({ drafts: { ...s.drafts, [id]: text.slice(0, REPLY_LIMIT) } })),

  addAttachments: (id, images) =>
    set((s) => ({
      attachments: {
        ...s.attachments,
        [id]: [...(s.attachments[id] ?? []), ...images].slice(0, 5),
      },
    })),

  replaceAttachment: (id, path, image) =>
    set((s) => ({
      attachments: {
        ...s.attachments,
        [id]: (s.attachments[id] ?? []).map((one) => (one.path === path ? image : one)),
      },
    })),

  removeAttachment: (id, path) =>
    set((s) => ({
      attachments: {
        ...s.attachments,
        [id]: (s.attachments[id] ?? []).filter((image) => image.path !== path),
      },
    })),

  rename(id, name) {
    const trimmed = name.trim().slice(0, 60);
    set((s) => {
      const names = { ...s.names };
      if (trimmed) names[id] = trimmed;
      else delete names[id];
      // At most 100 kept; names of sessions no longer running go first.
      const running = new Set(s.snapshot.sessions.map((x) => x.id));
      const keys = Object.keys(names);
      for (const key of keys.filter((k) => !running.has(k))) {
        if (Object.keys(names).length <= 100) break;
        delete names[key];
      }
      try {
        localStorage.setItem("sessions.names", JSON.stringify(names));
      } catch {
        // Names are a convenience; losing them is fine.
      }
      return { names };
    });
  },

  async decide(session, decision, planMode, inspectionToken, batch) {
    if (
      !session.permission ||
      session.permission.questions.length > 0 ||
      // Deny waits the same moment, so a Ctrl+N meant for the request before cannot deny this one.
      !settled(get(), session)
    )
      return false;
    const { id } = session;
    const request = session.permission.requestId;
    const p = session.permission;
    // Any ask the session still holds, not only its first (#269).
    const held = get().snapshot.sessions.find((s) => s.id === id);
    const live = held ? asks(held).find((x) => x.requestId === request) : undefined;
    if (!live || live.requestId !== request || live.command?.revision !== p.command?.revision) return false;
    if (decision !== "deny" && p.command && (!p.command.complete || (p.command.requiresInspection && !inspectionToken)))
      return false;
    // A mode goes along only for a plan's approval.
    // An Allow all click names itself, so the app lists the ask (#281).
    const listed = batch ? ([batch] as const) : ([] as const);
    const sent = p.command
      ? bridge.sessions.decide(id, request, decision, planMode, p.command.revision, inspectionToken, ...listed)
      : planMode
        ? bridge.sessions.decide(id, request, decision, planMode)
        : batch
          ? bridge.sessions.decide(id, request, decision, undefined, undefined, undefined, batch)
          : bridge.sessions.decide(id, request, decision);
    return (await sent) ?? false;
  },

  async allowAll(queue) {
    // Each goes through decide like a click on its row, so one that changed,
    // or came since, is left for the person. The click's id lets the app
    // list what went through (#281).
    const batch = batchId();
    const results = await Promise.all(
      queue.allowAll.map((row) => {
        const session = { ...row.session, permission: row.ask };
        return settled(get(), session)
          ? get().decide(session, "allow", undefined, undefined, {
              id: batch,
              session: displayName(row.session, get().names[row.session.id]),
            })
          : Promise.resolve(false);
      }),
    );
    return results.filter(Boolean).length;
  },

  async answer(session, answers) {
    const p = session.permission;
    if (!p || p.questions.length === 0 || !settled(get(), session)) return false;
    return (await bridge.sessions.answer(session.id, p.requestId, answers)) ?? false;
  },

  async skip(session) {
    const p = session.permission;
    if (!p || !settled(get(), session)) return false;
    return (await bridge.sessions.decide(session.id, p.requestId, "deny")) ?? false;
  },

  async reply(session, text, images) {
    const body = text.trim().slice(0, REPLY_LIMIT);
    if (!body && images.length === 0) return null;
    // undefined means no app answered at all (a plain browser).
    const result = await bridge.sessions.reply(session.id, body, images);
    const failure = result === undefined ? "unreachable" : result;
    // Words left typed in its prompt (#497) empty the field too: sent again, they'd go in twice.
    if (failure === null || leftTyped(failure))
      set((s) => ({ drafts: { ...s.drafts, [session.id]: "" }, attachments: { ...s.attachments, [session.id]: [] } }));
    return failure;
  },

  async openWindow(session) {
    const result = await bridge.sessions.open(session.id);
    if (result === "detached") {
      // The offer lapses, so a session attached meanwhile opens as usual.
      set({ detached: { id: session.id, until: now() + 10 } });
      return false;
    }
    const ok = result === "opened";
    set({ detached: null });
    if (!ok) set({ openFailedUntil: now() + 3 });
    else void bridge.sessions.acknowledge(session.id);
    return ok;
  },

  async attachDetached(session) {
    set({ detached: null });
    const ok = (await bridge.sessions.attach(session.id)) ?? false;
    if (!ok) set({ openFailedUntil: now() + 3 });
    return ok;
  },
}));

function sameFlags(a: Record<string, boolean>, b: Record<string, boolean>) {
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length && keys.every((key) => Object.hasOwn(b, key) && a[key] === b[key]);
}

// Closed, the New session page lets go of the pictures it was given.
useSessions.subscribe((state) => {
  if (!state.composing && state.newStart) useSessions.setState({ newStart: null });
});

// Includes explicit cancellation and failed approvals, which update the store
// directly. Never persist a blanket setting for future tasks.
useSessions.subscribe((state, previous) => {
  if (state.autoAllow !== previous.autoAllow || state.snapshot !== previous.snapshot) {
    autoAllowStore.save(state.snapshot.sessions, state.autoAllow);
  }
});

/**
 * Whether `next` brings the conversation of the session this page has open
 * where it has none yet: snapshots carry it only once the page asked for it
 * (sessions_focus), and it should not wait out an opening.
 */
export function bringsOpenChat(next: Snapshot, state: Pick<SessionsState, "focused" | "snapshot">): boolean {
  const id = state.focused;
  if (!id || !next.sessions.find((s) => s.id === id)?.chat.length) return false;
  return !state.snapshot.sessions.find((s) => s.id === id)?.chat.length;
}

export function subscribeSessions(onEvent: (e: SessionEvent) => void): () => void {
  // Notices and questions from scripts and agents (#410) show with the sessions.
  startExternal();
  // A snapshot waits for the island's outline to settle (shared/stillness),
  // except the one bringing the conversation of a session just opened; an
  // event, sent after its snapshot, reads the sessions it came with.
  const a = bridge.sessions.onSnapshot((s) => {
    whenStill("sessions", () => useSessions.getState().receive(s));
    if (bringsOpenChat(s, useSessions.getState())) flushStill("sessions");
  });
  const b = bridge.sessions.onEvent((e) => {
    flushStill("sessions");
    onEvent(e);
  });
  return () => {
    void a.then((f) => f());
    void b.then((f) => f());
  };
}
