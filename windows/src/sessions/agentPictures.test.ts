// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { afterEach, expect, it, vi } from "vitest";
import { bridge } from "../shared/bridge";
import { demoSnapshot } from "./demo";
import { beforeAfter, checkPicture, mayHavePictures, mayMove, readPictures } from "./agentPictures";

afterEach(() => vi.restoreAllMocks());

const picture = (name: string, width = 800, height = 600) => ({ name, width, height });

it("pairs two pictures of one size whose names say before and after", () => {
  expect(beforeAfter([picture("home-after.png"), picture("home-before.png")])).toEqual({ before: 1, after: 0 });
  expect(beforeAfter([picture("Before.png"), picture("after.png")])).toEqual({ before: 0, after: 1 });
  expect(beforeAfter([picture("loginBefore.png"), picture("loginAfter.png")])).toEqual({ before: 0, after: 1 });
  expect(beforeAfter([picture("home before.png"), picture("menu after.png"), picture("home after.png")])).toEqual({
    before: 0,
    after: 2,
  });
});

it("leaves alone what isn't a pair", () => {
  expect(beforeAfter([picture("home-before.png"), picture("home-after.png", 801)])).toBeNull();
  expect(beforeAfter([picture("home-before.png"), picture("menu-after.png")])).toBeNull();
  expect(beforeAfter([picture("home-before.png"), picture("home.png")])).toBeNull();
  // A word that only holds them says nothing.
  expect(beforeAfter([picture("beforehand.png"), picture("afterhand.png")])).toBeNull();
  // One that couldn't be read has no size.
  expect(beforeAfter([picture("before.png", 0, 0), picture("after.png", 0, 0)])).toBeNull();
});

it("has pictures only at rest and on this computer", () => {
  const session = { ...demoSnapshot().sessions[0]!, phase: "finished" as const, turnStarted: 1, remote: undefined };
  expect(mayHavePictures(session)).toBe(true);
  expect(mayHavePictures({ ...session, phase: "idle" })).toBe(true);
  expect(mayHavePictures({ ...session, phase: "generating" })).toBe(false);
  expect(mayHavePictures({ ...session, remote: "box" })).toBe(false);
});

it("reads what was still being written once more, and keeps one that can't be shown", async () => {
  vi.spyOn(bridge.sessions, "turnPictures").mockResolvedValue([
    { path: "/a.png", name: "a.png" },
    { path: "/b.png", name: "b.png" },
  ]);
  const read = vi
    .spyOn(bridge.sessions, "turnPicture")
    .mockResolvedValueOnce({ image: "data:image/png;base64,YQ==", changed: false })
    .mockResolvedValue(null);
  expect(await readPictures("s", 1)).toEqual([
    { path: "/a.png", name: "a.png", image: "data:image/png;base64,YQ==", changed: false },
    { path: "/b.png", name: "b.png", image: null, changed: false },
  ]);
  expect(read).toHaveBeenCalledTimes(3);
});

it("keeps the picture it had and says the file has changed", async () => {
  const had = { path: "/a.png", name: "a.png", image: "data:image/png;base64,YQ==", changed: false };
  const read = vi.spyOn(bridge.sessions, "turnPicture");
  read.mockResolvedValueOnce({ image: "data:image/png;base64,Yg==", changed: true });
  expect(await checkPicture("s", had)).toEqual({ ...had, changed: true });
  // Gone since: what was read is still shown.
  read.mockResolvedValueOnce(null);
  expect(await checkPicture("s", had)).toEqual({ ...had, changed: true });
  read.mockResolvedValueOnce({ image: had.image, changed: false });
  expect(await checkPicture("s", had)).toEqual(had);
});

it("knows which formats may move", () => {
  expect(mayMove("data:image/gif;base64,R0")).toBe(true);
  expect(mayMove("data:image/png;base64,iV")).toBe(false);
});
