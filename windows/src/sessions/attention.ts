// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import type { AttentionContext } from "../shared/bridge";
import type { SessionEvent } from "./types";
import { samePrompt, shouldPlay, type WaitingRequest } from "./waitingSound";

/**
 * How far a request may go now. On the desktop or in Openbar it opens the
 * island. While the person works in another app it says so in a notice, on
 * whichever desktop its terminal is (#594). Where no notice can show, in full
 * screen where the island hides, behind the lock and with the island hidden
 * until hover, it is held and says nothing yet, as in the moment before the
 * desktop counts.
 */
export type Reach = "open" | "tell" | "hold";

export function reachOf(
  context: AttentionContext,
  { hides, locked, hidden = false }: { hides: boolean; locked: boolean; hidden?: boolean },
): Reach {
  if (context.canAutoPresent) return "open";
  return context.busy && !locked && !hidden && !(context.fullscreen && hides) ? "tell" : "hold";
}

/** A request held until the person is back, with the event that told of it. */
export interface HeldRequest {
  event: SessionEvent;
  request: WaitingRequest;
}

/**
 * Opens the island for a request once the person may be interrupted, and
 * tells of it meanwhile. Each request opens it once and is told of once:
 * brought back on each return to the desktop, it opened the island again on
 * every switch there (#382); a resolved one never comes back. The same as the
 * Mac's NotchSessionAttention.swift.
 */
export class DeferredSessionAttention {
  private pending = new Map<string, HeldRequest>();
  private presented = new Map<string, WaitingRequest>();
  /** The requests a notice is on its way for, and the ones whose notice was `seen`. */
  private told = new Map<string, WaitingRequest>();
  private seen = new Map<string, WaitingRequest>();
  constructor(
    /** For one session's request, or without one, for anything. */
    private context: (session?: string) => Promise<Reach>,
    private request: (event: SessionEvent) => WaitingRequest | undefined,
    /** `told` when a notice has named the request already. False when nothing could show. */
    private present: (event: SessionEvent, told: boolean) => boolean | void,
    private tell: (held: HeldRequest) => void,
  ) {}
  /** What can't be read is not interrupted. */
  reach(session?: string): Promise<Reach> {
    return this.context(session).catch(() => "hold");
  }
  async handle(event: SessionEvent) {
    // A finished turn asks for nothing: it is told of over any app.
    if (event.kind === "finished") {
      if ((await this.reach()) !== "hold") this.present(event, false);
      return;
    }
    const asked = this.request(event);
    if (!asked) return;
    const reach = await this.reach(event.id);
    const request = this.request(event);
    if (!request || !samePrompt(asked, request)) return;
    if (this.knows(this.presented, request)) {
      this.pending.delete(event.id);
      return;
    }
    if (reach !== "open") {
      this.pending.set(event.id, { event, request });
      if (this.knows(this.told, request) || reach !== "tell") return;
      this.told.set(event.id, request);
      this.tell({ event, request });
      return;
    }
    this.pending.delete(event.id);
    this.presented.set(event.id, request);
    if (this.present(event, this.knows(this.seen, request)) !== false) return;
    this.presented.delete(event.id);
    this.pending.set(event.id, { event, request });
  }
  /** The hook's name for a prompt already known is kept, so the next one in the same wait is told apart. */
  private knows(requests: Map<string, WaitingRequest>, request: WaitingRequest): boolean {
    const known = requests.get(request.session);
    if (!known || !samePrompt(known, request)) return false;
    if (known.id === null) requests.set(request.session, request);
    return true;
  }
  /** Whether the request is still the one that waits for the person to be back. */
  holds({ event, request }: HeldRequest): boolean {
    const held = this.pending.get(event.id);
    const now = this.request(event);
    return !!held && !!now && samePrompt(held.request, now) && samePrompt(request, now);
  }
  /** How telling went: the person saw it, or nothing could show and it is told of later. */
  settle(held: readonly HeldRequest[], seen: boolean) {
    for (const { event, request } of held) {
      const told = this.told.get(event.id);
      // The session may have asked something else meanwhile.
      if (!told || !samePrompt(told, request)) continue;
      if (seen) this.seen.set(event.id, told);
      else this.told.delete(event.id);
    }
  }
  /** Snapshots are authoritative even if an event was missed or the app restarted. */
  async sync(events: SessionEvent[]) {
    const live = new Set(events.map((event) => event.id));
    for (const requests of [this.pending, this.presented, this.told, this.seen])
      for (const id of requests.keys()) if (!live.has(id)) requests.delete(id);
    await Promise.all(events.map((event) => this.handle(event)));
  }
  async resume() {
    const pending = [...this.pending.values()];
    this.pending.clear();
    for (const { event, request } of pending) {
      const now = this.request(event);
      if (now && samePrompt(now, request)) await this.handle(event);
    }
  }
}

/** How long requests are gathered before one notice tells of them all. */
export const HELD_BURST_MS = 300;
/** How long after an unlock they are told of, so the away card, which names them too, has come first. */
export const HELD_AFTER_UNLOCK_MS = 1000;

/**
 * Tells of the requests held while another app is in use: those of one
 * moment together, without the ones whose own terminal tab is in front, where
 * the person reads the prompt itself (#210), or answered meanwhile.
 */
export class HeldRequests {
  private batch = new Map<string, HeldRequest>();
  private timer: ReturnType<typeof setTimeout> | undefined;
  constructor(
    private readonly attention: Pick<DeferredSessionAttention, "holds" | "reach" | "settle">,
    private readonly terminalShown: (ids: string[]) => Promise<boolean | undefined>,
    /** False when no notice can show now. */
    private readonly show: (held: HeldRequest[]) => boolean,
  ) {}
  add(held: HeldRequest) {
    this.batch.set(held.event.id, held);
    this.timer ??= setTimeout(() => void this.flush(), HELD_BURST_MS);
  }
  private async flush() {
    this.timer = undefined;
    const batch = [...this.batch.values()];
    this.batch.clear();
    const checks = await Promise.all(
      batch.map(async (held) => ({
        held,
        unseen: await shouldPlay([held.event.id], this.terminalShown),
        reach: await this.attention.reach(held.event.id),
      })),
    );
    const due = checks
      .filter(({ held, unseen, reach }) => unseen && reach === "tell" && this.attention.holds(held))
      .map(({ held }) => held);
    const shown = due.length > 0 && this.show(due);
    for (const { held, unseen } of checks) this.attention.settle([held], !unseen || (shown && due.includes(held)));
  }
  dispose() {
    clearTimeout(this.timer);
    this.batch.clear();
  }
}
