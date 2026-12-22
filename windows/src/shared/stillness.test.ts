// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { flush, HOLD_MS, setMoving, whenStill } from "./stillness";

const surface = {};
beforeEach(() => vi.useFakeTimers());
afterEach(() => {
  setMoving(surface, false);
  flush();
  vi.useRealTimers();
});

it("runs at once while nothing moves", () => {
  const run = vi.fn();
  whenStill("sessions", run);
  expect(run).toHaveBeenCalledTimes(1);
});

it("holds the latest work while the outline moves and runs it once it settles", () => {
  const first = vi.fn();
  const latest = vi.fn();
  setMoving(surface, true);
  whenStill("sessions", first);
  whenStill("sessions", latest);
  expect(latest).not.toHaveBeenCalled();
  setMoving(surface, false);
  expect(first).not.toHaveBeenCalled();
  expect(latest).toHaveBeenCalledTimes(1);
});

it("never holds work longer than HOLD_MS, however long the outline moves", () => {
  const run = vi.fn();
  setMoving(surface, true);
  whenStill("sessions", run);
  vi.advanceTimersByTime(HOLD_MS - 1);
  expect(run).not.toHaveBeenCalled();
  vi.advanceTimersByTime(1);
  expect(run).toHaveBeenCalledTimes(1);
  // Still moving: the next one is held again, for at most as long.
  const next = vi.fn();
  whenStill("sessions", next);
  vi.advanceTimersByTime(HOLD_MS);
  expect(next).toHaveBeenCalledTimes(1);
});

it("runs one key's held work at once when asked, and keeps the others", () => {
  const sessions = vi.fn();
  const other = vi.fn();
  setMoving(surface, true);
  whenStill("sessions", sessions);
  whenStill("other", other);
  flush("sessions");
  expect(sessions).toHaveBeenCalledTimes(1);
  expect(other).not.toHaveBeenCalled();
  setMoving(surface, false);
  expect(other).toHaveBeenCalledTimes(1);
  expect(sessions).toHaveBeenCalledTimes(1);
});

it("waits for every moving surface", () => {
  const second = {};
  const run = vi.fn();
  setMoving(surface, true);
  setMoving(second, true);
  whenStill("sessions", run);
  setMoving(surface, false);
  expect(run).not.toHaveBeenCalled();
  setMoving(second, false);
  expect(run).toHaveBeenCalledTimes(1);
});

it("runs the rest and keeps the frame going when held work throws", () => {
  const after = vi.fn();
  setMoving(surface, true);
  whenStill("sessions", () => {
    throw new Error("broken reading");
  });
  whenStill("other", after);
  expect(() => setMoving(surface, false)).not.toThrow();
  expect(after).toHaveBeenCalledTimes(1);
  // The error is reported on its own.
  expect(() => vi.runOnlyPendingTimers()).toThrow("broken reading");
});

it("drops the timer once nothing is held", () => {
  const run = vi.fn();
  setMoving(surface, true);
  whenStill("sessions", run);
  flush("sessions");
  expect(vi.getTimerCount()).toBe(0);
  vi.advanceTimersByTime(HOLD_MS);
  expect(run).toHaveBeenCalledTimes(1);
});
