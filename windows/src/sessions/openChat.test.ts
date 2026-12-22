// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { expect, it } from "vitest";
import { demoSnapshot } from "./demo";
import { bringsOpenChat } from "./store";
import type { ChatMessage, Snapshot } from "./types";

const message: ChatMessage = { id: 1, role: "assistant", text: "Done.", images: [], at: 1, endsTurn: true };
const base = demoSnapshot();
const id = base.sessions[0]!.id;
const withChat = (snapshot: Snapshot, chat: ChatMessage[]): Snapshot => ({
  ...snapshot,
  sessions: snapshot.sessions.map((s) => (s.id === id ? { ...s, chat } : { ...s, chat: [] })),
});
const empty = withChat(base, []);
const full = withChat(base, [message]);

it("lets in at once the conversation of the session just opened", () => {
  expect(bringsOpenChat(full, { focused: id, snapshot: empty })).toBe(true);
});

it("holds every other reading", () => {
  // The page already has it: only a newer reading of the same conversation.
  expect(bringsOpenChat(full, { focused: id, snapshot: full })).toBe(false);
  // Nothing open, or the reading has no conversation for it.
  expect(bringsOpenChat(full, { focused: null, snapshot: empty })).toBe(false);
  expect(bringsOpenChat(empty, { focused: id, snapshot: empty })).toBe(false);
  // A session the reading does not have.
  expect(bringsOpenChat(full, { focused: "gone", snapshot: empty })).toBe(false);
});
