// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { afterEach, expect, it, vi } from "vitest";
import { bridge } from "../shared/bridge";
import { demoSnapshot } from "./demo";
import { useSessions } from "./store";
import { S } from "./strings";
import { leftTyped, type ReplyFailure } from "./types";

afterEach(() => vi.restoreAllMocks());

// A reply whose words went in but weren't sent sits in the session's prompt:
// the field empties, so sending again doesn't type them twice (#497).
it.each<[ReplyFailure | null, string]>([
  [null, ""],
  ["asked", ""],
  ["notReturned", ""],
  ["waiting", "run the tests"],
  ["unreachable", "run the tests"],
  ["tabTaken", "run the tests"],
])("a reply that comes back %s leaves the field as %j", async (failure, left) => {
  const session = demoSnapshot().sessions[2]!;
  useSessions.setState({ drafts: { [session.id]: "run the tests" } });
  vi.spyOn(bridge.sessions, "reply").mockResolvedValue(failure);
  expect(await useSessions.getState().reply(session, "run the tests", [])).toBe(failure);
  expect(useSessions.getState().drafts[session.id]).toBe(left);
});

it("says where the words went when they weren't sent", () => {
  expect(leftTyped("asked") && leftTyped("notReturned")).toBe(true);
  expect(leftTyped("waiting") || leftTyped("unreachable") || leftTyped(null)).toBe(false);
  expect(S.replyFailure("asked")).toBe("It started asking something first. Your words are in its prompt, not sent.");
  expect(S.replyFailure("notReturned")).toBe("Your words are in its prompt, but Return couldn’t be pressed.");
  expect(S.replyFailure("waiting")).toBe(S.sendWhileWaiting);
});
