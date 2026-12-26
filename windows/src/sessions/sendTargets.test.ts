// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { describe, expect, it } from "vitest";
import { demoSnapshot } from "./demo";
import { filterTargets, pickedInAdvance, sendTargets, step } from "./sendTargets";
import type { Session } from "./types";

const base = demoSnapshot().sessions[2]!;
const session = (id: string, lastActive: number, over: Partial<Session> = {}): Session => ({
  ...base,
  id,
  name: id,
  title: undefined,
  nameSource: undefined,
  project: "shop",
  provider: "claude",
  acceptsReplies: true,
  phase: "idle",
  waitingFor: undefined,
  background: undefined,
  remote: undefined,
  ended: undefined,
  quiet: undefined,
  lastActive,
  ...over,
});
const ids = (list: Session[]) => sendTargets(list).map((t) => t.session.id);

describe("the sessions a screenshot can go to", () => {
  it("lists those that take a reply, newest work first", () => {
    const list = [
      session("old", 10),
      session("new", 30),
      session("no-replies", 99, { acceptsReplies: false }),
      session("ended", 98, { ended: 5 }),
      session("hidden", 97, { quiet: { mode: "hide", byFolder: false } }),
      session("muted", 20, { quiet: { mode: "mute", byFolder: false } }),
    ];
    expect(ids(list)).toEqual(["new", "muted", "old"]);
  });

  it("keeps a host's session in the list, as one that takes text only", () => {
    const [target] = sendTargets([session("far", 5, { remote: "build-box" })]);
    expect(target!.block).toBe("textOnly");
    expect(sendTargets([session("asks", 5, { phase: "waitingPermission" })])[0]!.block).toBe("asking");
  });

  it("picks the open page, then the captured window's session, then the last at work", () => {
    const targets = sendTargets([session("a", 10), session("b", 20), session("c", 30)]);
    expect(pickedInAdvance(targets, "a", ["b"])).toBe("a");
    expect(pickedInAdvance(targets, null, ["b"])).toBe("b");
    expect(pickedInAdvance(targets, null, [])).toBe("c");
    expect(pickedInAdvance(targets, "gone", ["gone too"])).toBe("c");
    expect(pickedInAdvance([], "a", ["a"])).toBeNull();
  });

  it("settles a tie of the captured window by who worked last", () => {
    const targets = sendTargets([session("a", 10), session("b", 20), session("c", 30)]);
    expect(pickedInAdvance(targets, null, ["a", "b"])).toBe("b");
  });

  it("never picks one that takes text only, and one that asks only by its page or window", () => {
    const far = session("far", 50, { remote: "box" });
    const asks = session("asks", 40, { phase: "waitingInput" });
    const targets = sendTargets([far, asks, session("free", 10)]);
    expect(pickedInAdvance(targets, "far", ["far"])).toBe("free");
    expect(pickedInAdvance(targets, null, [])).toBe("free");
    expect(pickedInAdvance(targets, "asks", [])).toBe("asks");
    expect(pickedInAdvance(targets, null, ["asks"])).toBe("asks");
    expect(pickedInAdvance(sendTargets([far]), null, [])).toBeNull();
  });

  it("filters by name, project and agent, without minding accents", () => {
    const targets = sendTargets([
      session("checkout-fix", 3),
      session("Źródło", 2, { project: "sklep" }),
      session("api", 1, { provider: "codex" }),
    ]);
    const found = (typed: string) => filterTargets(targets, typed).map((t) => t.session.id);
    expect(found("")).toHaveLength(3);
    expect(found("zrodlo")).toEqual(["Źródło"]);
    expect(found("codex")).toEqual(["api"]);
    expect(found("shop fix")).toEqual(["checkout-fix"]);
    expect(found("nothing")).toEqual([]);
    expect(filterTargets(targets, "renamed", { api: "Renamed" }).map((t) => t.session.id)).toEqual(["api"]);
  });

  it("moves with the arrows past those that take text only, and stops at the ends", () => {
    const targets = sendTargets([session("a", 30), session("far", 20, { remote: "box" }), session("b", 10)]);
    expect(step(targets, "a", 1)).toBe("b");
    expect(step(targets, "b", -1)).toBe("a");
    expect(step(targets, "a", -1)).toBe("a");
    expect(step(targets, "b", 1, ["new"])).toBe("new");
    expect(step(targets, null, 1)).toBe("a");
    expect(step([], null, 1)).toBeNull();
  });
});
