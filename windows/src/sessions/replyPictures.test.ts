// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { afterEach, beforeEach, expect, it, vi } from "vitest";
import type { ReplyAttachment, ReplyFailure } from "./types";

const heard = vi.hoisted(() => ({ final: null as ((e: { id: number; text: string }) => void) | null }));
vi.mock("../shared/bridge", async (original) => {
  const actual = await original<typeof import("../shared/bridge")>();
  const voice = {
    ...actual.bridge.voice,
    start: () => Promise.resolve(7),
    stop: () => Promise.resolve(undefined),
    onFinal: (handler: (e: { id: number; text: string }) => void) => {
      heard.final = handler;
      return Promise.resolve(() => {});
    },
  };
  return { ...actual, bridge: { ...actual.bridge, voice } };
});

import { bridge } from "../shared/bridge";
import { demoSnapshot } from "./demo";
import { useSessions } from "./store";
import { useVoice } from "./voice";

const picture = (name: string): ReplyAttachment => ({ path: `/tmp/${name}.png`, preview: "data:image/png;base64," });
const session = { ...demoSnapshot().sessions[2]!, acceptsReplies: true, phase: "idle" as const, waitingFor: undefined };

beforeEach(() => {
  vi.stubGlobal("window", globalThis);
  useSessions.setState({
    snapshot: { ...demoSnapshot(), sessions: [session] },
    drafts: { [session.id]: "make it look like this" },
    attachments: { [session.id]: [picture("a"), picture("b")] },
  });
});
afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

// The box empties only once everything in it was handed over (#655).
it.each<[ReplyFailure | null, boolean]>([
  [null, false],
  ["unreachable", true],
  ["waiting", true],
  ["tabTaken", true],
])("a reply that comes back %s keeps its words and pictures: %s", async (failure, kept) => {
  const sent = vi.spyOn(bridge.sessions, "reply").mockResolvedValue(failure);
  const paths = ["/tmp/a.png", "/tmp/b.png"];
  expect(await useSessions.getState().reply(session, "make it look like this", paths)).toBe(failure);
  expect(sent).toHaveBeenCalledWith(session.id, "make it look like this", paths);
  expect(useSessions.getState().drafts[session.id]).toBe(kept ? "make it look like this" : "");
  expect(useSessions.getState().attachments[session.id]).toHaveLength(kept ? 2 : 0);
});

it("sends a picture without words", async () => {
  const sent = vi.spyOn(bridge.sessions, "reply").mockResolvedValue(null);
  expect(await useSessions.getState().reply(session, "  ", ["/tmp/a.png"])).toBeNull();
  expect(sent).toHaveBeenCalledWith(session.id, "", ["/tmp/a.png"]);
});

it("a spoken reply takes the pictures by the words along", async () => {
  const sent = vi.spyOn(bridge.sessions, "reply").mockResolvedValue(null);
  const { prefs } = useSessions.getState();
  useSessions.setState({
    drafts: {},
    prefs: { ...prefs, voiceReplies: true, voiceSendOnStop: true },
  });
  useVoice.getState().start(session);
  await vi.waitFor(() => expect(useVoice.getState().machine.phase.kind).toBe("recording"));
  useVoice.getState().end("stopped");
  heard.final!({ id: 7, text: "like this one" });
  await vi.waitFor(() => expect(sent).toHaveBeenCalled());
  expect(sent).toHaveBeenCalledWith(session.id, "like this one", ["/tmp/a.png", "/tmp/b.png"]);
});
