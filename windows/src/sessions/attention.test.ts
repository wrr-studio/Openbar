// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  DeferredSessionAttention,
  HELD_BURST_MS,
  HeldRequests,
  reachOf,
  type HeldRequest,
  type Reach,
} from "./attention";
import type { SessionEvent } from "./types";
import type { WaitingRequest } from "./waitingSound";

const event: SessionEvent = { kind: "needsPermission", id: "fixture", tool: "Shell" };
const named = (id: string | null, wait = "waitingPermission:1"): WaitingRequest => ({ session: "fixture", wait, id });

/** The attention with what is in front and what the session asks in the test's hands. */
function fixture(reach: Reach, request = named("request1")) {
  const state: { reach: Reach; request: WaitingRequest | undefined } = { reach, request };
  const present = vi.fn();
  const tell = vi.fn();
  const attention = new DeferredSessionAttention(
    async () => state.reach,
    () => state.request,
    present,
    tell,
  );
  return { state, present, tell, attention };
}

describe("session attention", () => {
  it("finds an existing prompt from snapshots without a new permission event", async () => {
    const { state, present, attention } = fixture("hold");
    await attention.sync([event]);
    expect(present).not.toHaveBeenCalled();
    state.reach = "open";
    await attention.sync([event]);
    await attention.sync([event]);
    expect(present).toHaveBeenCalledExactlyOnceWith(event, false);
  });
  it("does not reopen a dismissed desktop prompt on each polling snapshot, nor after a return to the desktop (#382)", async () => {
    const { state, present, tell, attention } = fixture("open");
    await attention.sync([event]);
    await attention.handle(event);
    await attention.sync([event]);
    expect(present).toHaveBeenCalledTimes(1);
    for (let round = 0; round < 2; round++) {
      state.reach = "tell";
      await attention.sync([event]);
      state.reach = "open";
      await attention.sync([event]);
      await attention.resume();
    }
    expect(present).toHaveBeenCalledTimes(1);
    expect(tell).not.toHaveBeenCalled();
    // The session's next prompt, asked while away, is still shown on return, once.
    state.request = named("request2");
    state.reach = "tell";
    await attention.sync([event]);
    state.reach = "open";
    await attention.sync([event]);
    await attention.resume();
    expect(present).toHaveBeenCalledTimes(2);
  });
  it("tells of a request once while another app is in use, and opens on it once back (#594)", async () => {
    const { state, present, tell, attention } = fixture("tell");
    await attention.handle(event);
    await attention.sync([event]);
    await attention.sync([event]);
    expect(tell).toHaveBeenCalledExactlyOnceWith({ event, request: named("request1") });
    expect(present).not.toHaveBeenCalled();
    expect(attention.holds({ event, request: named("request1") })).toBe(true);
    // The next one in the same session is told of too.
    state.request = named("request2");
    await attention.sync([event]);
    expect(tell).toHaveBeenCalledTimes(2);
    expect(attention.holds({ event, request: named("request1") })).toBe(false);
    state.reach = "open";
    await attention.sync([event]);
    expect(present).toHaveBeenCalledExactlyOnceWith(event, false);
    expect(attention.holds({ event, request: named("request2") })).toBe(false);
  });
  it("says whether a notice was seen, so the desktop brings no second one (#594)", async () => {
    const { state, present, attention } = fixture("tell", named(null));
    await attention.sync([event]);
    attention.settle([{ event, request: named(null) }], true);
    state.request = named("request1");
    state.reach = "open";
    await attention.sync([event]);
    expect(present).toHaveBeenLastCalledWith(event, true);
    // Seen was the last prompt, not the next one.
    state.request = named("request2");
    await attention.sync([event]);
    expect(present).toHaveBeenLastCalledWith(event, false);
  });
  it("tries a request again that nothing could show at the desktop (#594)", async () => {
    const { present, attention } = fixture("open");
    present.mockReturnValueOnce(false);
    await attention.sync([event]);
    await attention.sync([event]);
    await attention.sync([event]);
    expect(present).toHaveBeenCalledTimes(2);
  });
  it("asks how far each session's own request may go, and forgets a session that ended", async () => {
    const reach = vi.fn(async (id?: string): Promise<Reach> => (id === "fixture" ? "tell" : "hold"));
    const tell = vi.fn();
    const attention = new DeferredSessionAttention(reach, () => named(null), vi.fn(), tell);
    await attention.sync([event]);
    await attention.handle({ kind: "finished", id: "fixture" });
    expect(reach.mock.calls).toEqual([["fixture"], [undefined]]);
    await attention.sync([]);
    await attention.sync([event]);
    expect(tell).toHaveBeenCalledTimes(2);
  });
  it("drops a request answered while what is in front was read", async () => {
    const { state, present, tell, attention } = fixture("tell");
    const handled = attention.handle(event);
    state.request = undefined;
    await handled;
    expect(present).not.toHaveBeenCalled();
    expect(tell).not.toHaveBeenCalled();
  });
  it("tells of a request held in a game or behind the lock once the person leaves it (#594)", async () => {
    const { state, present, tell, attention } = fixture("hold");
    await attention.handle(event);
    await attention.sync([event]);
    expect(tell).not.toHaveBeenCalled();
    state.reach = "tell";
    await attention.sync([event]);
    expect(tell).toHaveBeenCalledTimes(1);
    expect(present).not.toHaveBeenCalled();
    // Nothing could show it after all, so the next reading tells of it again.
    attention.settle([{ event, request: named("request1") }], false);
    await attention.sync([event]);
    await attention.sync([event]);
    expect(tell).toHaveBeenCalledTimes(2);
    // An answer about the last prompt says nothing of the one on its way.
    state.request = named("request2");
    await attention.sync([event]);
    attention.settle([{ event, request: named("request1") }], false);
    await attention.sync([event]);
    expect(tell).toHaveBeenCalledTimes(3);
  });
  it("takes the terminal's record of a prompt and the hook naming it for one", async () => {
    const told = fixture("tell", named(null));
    const opened = fixture("open", named(null));
    for (const { state, attention } of [told, opened]) {
      await attention.sync([event]);
      state.request = named("request1");
      await attention.sync([event]);
    }
    expect(told.tell).toHaveBeenCalledTimes(1);
    expect(opened.present).toHaveBeenCalledTimes(1);
    // Named by now, the next prompt in the same wait is another one.
    for (const { state, attention } of [told, opened]) {
      state.request = named("request2");
      await attention.sync([event]);
    }
    expect(told.tell).toHaveBeenCalledTimes(2);
    expect(opened.present).toHaveBeenCalledTimes(2);
  });
  it("keeps game prompts queued and presents a still-pending prompt once on desktop return", async () => {
    const { state, present, attention } = fixture("hold");
    await attention.handle(event);
    await attention.resume();
    expect(present).not.toHaveBeenCalled();
    state.reach = "open";
    await attention.resume();
    await attention.resume();
    expect(present).toHaveBeenCalledExactlyOnceWith(event, false);
  });
  it("discards requests answered elsewhere while playing", async () => {
    const { state, present, attention } = fixture("hold");
    await attention.handle(event);
    state.request = undefined;
    state.reach = "open";
    await attention.resume();
    expect(present).not.toHaveBeenCalled();
    expect(attention.holds({ event, request: named("request1") })).toBe(false);
  });
  it("does not replay an old approval when a different request replaced it", async () => {
    const { state, present, attention } = fixture("hold");
    await attention.handle(event);
    state.request = named("request2");
    state.reach = "open";
    await attention.resume();
    expect(present).not.toHaveBeenCalled();
  });
  it("tells of a finished turn over another app, as the Mac does, but not over a game (#594)", async () => {
    const finished: SessionEvent = { kind: "finished", id: "fixture" };
    const { state, present, tell, attention } = fixture("tell");
    await attention.handle(finished);
    expect(present).toHaveBeenCalledExactlyOnceWith(finished, false);
    expect(tell).not.toHaveBeenCalled();
    state.reach = "hold";
    await attention.handle(finished);
    expect(present).toHaveBeenCalledTimes(1);
  });
  it("shows nothing if foreground detection fails", async () => {
    const present = vi.fn();
    const tell = vi.fn();
    const attention = new DeferredSessionAttention(
      async () => {
        throw new Error("unavailable");
      },
      () => named("request1"),
      present,
      tell,
    );
    await attention.handle({ kind: "finished", id: "fixture" });
    await attention.handle(event);
    await attention.resume();
    expect(present).not.toHaveBeenCalled();
    expect(tell).not.toHaveBeenCalled();
  });
});

describe("how far a request may go", () => {
  const desktop = { canAutoPresent: true, busy: false, fullscreen: false };
  const app = { canAutoPresent: false, busy: true, fullscreen: false };
  const free = { hides: true, locked: false };
  it("opens on the desktop and says so over another app", () => {
    expect(reachOf(desktop, free)).toBe("open");
    expect(reachOf(app, free)).toBe("tell");
  });
  it("holds in full screen only where the island hides there", () => {
    expect(reachOf({ ...app, fullscreen: true }, free)).toBe("hold");
    expect(reachOf({ ...app, fullscreen: true }, { ...free, hides: false })).toBe("tell");
  });
  it("holds with the island hidden until hover, which draws no notice", () => {
    expect(reachOf(app, { ...free, hidden: true })).toBe("hold");
    expect(reachOf(desktop, { ...free, hidden: true })).toBe("open");
  });
  it("holds behind the lock, and while the desktop has only just come forward", () => {
    expect(reachOf(app, { ...free, locked: true })).toBe("hold");
    expect(reachOf({ ...desktop, canAutoPresent: false }, free)).toBe("hold");
  });
});

describe("telling of held requests", () => {
  beforeEach(() => void vi.useFakeTimers());
  afterEach(() => void vi.useRealTimers());
  const ask = (id: string): SessionEvent => ({ kind: "needsPermission", id, tool: "Shell" });
  const held = (id: string): HeldRequest => ({ event: ask(id), request: { session: id, wait: "w", id } });
  const burst = () => vi.advanceTimersByTimeAsync(HELD_BURST_MS);
  function telling(terminalShown: (ids: string[]) => Promise<boolean>, waits: Set<string> | null = null) {
    const state = { reach: "tell" as Reach, shows: true };
    const outcome: Record<string, boolean> = {};
    const show = vi.fn(() => state.shows);
    const attention = {
      holds: ({ event }: HeldRequest) => waits?.has(event.id) ?? true,
      reach: async () => state.reach,
      settle: (held: readonly HeldRequest[], seen: boolean) => {
        for (const { event } of held) outcome[event.id] = seen;
      },
    };
    return { state, outcome, show, requests: new HeldRequests(attention, terminalShown, show) };
  }

  it("gathers the requests of one moment, without the one whose own tab is in front (#210)", async () => {
    const { requests, show, outcome } = telling(async (ids) => ids[0] === "seen");
    requests.add(held("a"));
    await vi.advanceTimersByTimeAsync(HELD_BURST_MS - 100);
    for (const id of ["seen", "b", "a"]) requests.add(held(id));
    await burst();
    expect(show).toHaveBeenCalledExactlyOnceWith([held("a"), held("b")]);
    requests.add(held("seen"));
    await burst();
    expect(show).toHaveBeenCalledTimes(1);
    requests.add(held("c"));
    await burst();
    expect(show).toHaveBeenLastCalledWith([held("c")]);
    expect(outcome).toEqual({ a: true, seen: true, b: true, c: true });
  });
  it("says nothing of a request answered while it was gathered, or while the terminals were asked", async () => {
    const waits = new Set(["quick", "slow"]);
    const { requests, show, outcome } = telling(async (ids) => (waits.delete(ids[0]), false), waits);
    requests.add(held("quick"));
    requests.add(held("slow"));
    waits.delete("quick");
    await burst();
    expect(show).not.toHaveBeenCalled();
    // Quiet hours may have begun instead: it is told of when they end.
    expect(outcome).toEqual({ quick: false, slow: false });
  });
  it("tells of a request whose terminal can't say which tab is in front", async () => {
    const { requests, show } = telling(async () => {
      throw new Error("no answer");
    });
    requests.add(held("a"));
    await burst();
    expect(show).toHaveBeenCalledExactlyOnceWith([held("a")]);
  });
  it("leaves a request untold when the lock, a game or another notice came first", async () => {
    const { state, requests, show, outcome } = telling(async () => false);
    state.reach = "hold";
    requests.add(held("a"));
    await burst();
    expect(show).not.toHaveBeenCalled();
    expect(outcome).toEqual({ a: false });
    state.reach = "tell";
    state.shows = false;
    requests.add(held("b"));
    await burst();
    expect(show).toHaveBeenCalledTimes(1);
    expect(outcome).toEqual({ a: false, b: false });
  });
});
