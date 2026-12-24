// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { closeForApp, onTyping, TOLD_LATE_MS, typed } from "./typing";

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.advanceTimersByTime(TOLD_LATE_MS);
  vi.useRealTimers();
});

/** A command the test answers itself. */
function command() {
  let answer!: (why: string | null) => void;
  let fail!: (error: Error) => void;
  const result = typed(
    new Promise<string | null>((resolve, reject) => {
      answer = resolve;
      fail = reject;
    }),
  );
  return { result, answer, fail };
}

it("closes the page at once for an app nothing was typed into", () => {
  const close = vi.fn();
  closeForApp(close);
  expect(close).toHaveBeenCalledOnce();
});

it("closes the page for the terminal a reply brought forward only once the reply went in", async () => {
  const close = vi.fn();
  const reply = command();
  closeForApp(close);
  closeForApp(close);
  expect(close).not.toHaveBeenCalled();
  reply.answer(null);
  expect(await reply.result).toBeNull();
  expect(close).toHaveBeenCalledOnce();
});

it("leaves the page open when nothing was typed, also for an app told of late", async () => {
  const close = vi.fn();
  const reply = command();
  closeForApp(close);
  reply.answer("tabNotShown");
  expect(await reply.result).toBe("tabNotShown");
  vi.advanceTimersByTime(TOLD_LATE_MS - 1);
  closeForApp(close);
  expect(close).not.toHaveBeenCalled();
  // The person turning to an app later closes it as always.
  vi.advanceTimersByTime(1);
  closeForApp(close);
  expect(close).toHaveBeenCalledOnce();
});

it("leaves the page open for a command that broke", async () => {
  const close = vi.fn();
  const reply = command();
  closeForApp(close);
  reply.fail(new Error("no answer"));
  await expect(reply.result).rejects.toThrow("no answer");
  closeForApp(close);
  expect(close).not.toHaveBeenCalled();
});

it("waits for the last of two commands", async () => {
  const close = vi.fn();
  const [first, second] = [command(), command()];
  closeForApp(close);
  first.answer(null);
  await first.result;
  expect(close).not.toHaveBeenCalled();
  second.answer(null);
  await second.result;
  expect(close).toHaveBeenCalledOnce();
});

it("tells the window from the first command to the last answer", async () => {
  const told = vi.fn();
  onTyping(told);
  const [first, second] = [command(), command()];
  expect(told.mock.calls).toEqual([[true, false]]);
  first.answer("tabNotShown");
  await first.result;
  expect(told).toHaveBeenCalledOnce();
  second.answer(null);
  await second.result;
  expect(told).toHaveBeenLastCalledWith(false, true);
  const refused = command();
  refused.answer("tabNotShown");
  await refused.result;
  expect(told).toHaveBeenLastCalledWith(false, false);
});
