// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { expect, it } from "vitest";
import { asProblem, cutInMiddle, type FinishStatus, firstMessage, stepsDone, viewOf } from "./finish";

const at = (over: Partial<FinishStatus>): FinishStatus => ({
  step: "commit",
  branch: "feat/x",
  needsBranch: false,
  head: "a",
  files: [],
  fileCount: 0,
  leftOut: 0,
  ahead: 0,
  unpushed: 0,
  host: "github",
  follows: true,
  hasPage: true,
  merging: false,
  worktree: true,
  ...over,
});

it("shows one view for each step", () => {
  expect(viewOf(null)).toBeNull();
  expect(viewOf(at({}))).toBe("commit");
  expect(viewOf(at({ merging: true }))).toBe("merging");
  expect(viewOf(at({ step: "openPr", ahead: 1, unpushed: 1 }))).toBe("openPr");
  expect(viewOf(at({ step: "push" }))).toBe("push");
  expect(viewOf(at({ step: "open" }))).toBe("open");
  // Nothing is claimed before GitHub answers.
  expect(viewOf(at({ step: "checking" }))).toBeNull();
});

it("knows a branch that is pushed where its pull request can't be followed", () => {
  expect(viewOf(at({ step: "openPr", ahead: 1, unpushed: 0, host: "other", follows: false }))).toBe("pushed");
  // On GitHub a pushed branch still has no pull request, unless this one was handed to the browser.
  expect(viewOf(at({ step: "openPr", ahead: 1, unpushed: 0 }))).toBe("openPr");
  expect(viewOf(at({ step: "openPr", ahead: 1, unpushed: 0 }), "a")).toBe("pushed");
  expect(viewOf(at({ step: "openPr", ahead: 2, unpushed: 0, head: "b" }), "a")).toBe("openPr");
});

it("counts the steps that are done", () => {
  expect([stepsDone("commit"), stepsDone("openPr"), stepsDone("push"), stepsDone("open")]).toEqual([0, 1, 2, 2]);
});

it("starts the message from the session's name, on one line", () => {
  expect(firstMessage("  Add dark\n mode ")).toBe("Add dark mode");
  expect(firstMessage("x".repeat(100))).toHaveLength(72);
});

it("cuts a long name in the middle, by whole characters", () => {
  expect(cutInMiddle("feat/dark-mode")).toEqual(["feat/dark-mode", ""]);
  const name = "feat/a-very-long-branch-name-for-🌙🌙";
  expect(cutInMiddle(name).join("")).toBe(name);
  expect(Array.from(cutInMiddle(name)[1])).toHaveLength(10);
});

it("reads whatever an action rejects with", () => {
  expect(asProblem({ kind: "rejected" })).toEqual({ kind: "rejected" });
  expect(asProblem("no such command")).toEqual({ kind: "failed", message: "no such command" });
  expect(asProblem(undefined)).toEqual({ kind: "failed", message: "" });
});
