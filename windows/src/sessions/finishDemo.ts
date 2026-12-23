// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The strip in a plain browser: ?sessions&handoff&case=clean&finish, a sample
// checkout that answers as finish.rs does. &finish=other|main|none|hook|
// rejected|open|push|merging|untouched starts it elsewhere; &slow=<ms> sets
// how long git and GitHub take. checks|passed|failed|cancelled|nochecks|many|
// merged|unsaved start it later, and &story[=fail] goes on by itself: the
// checks end 2.5 s after the pull request opens, and it is merged 3 s later.

import { finishCalls, type FinishCheckState, type FinishStatus } from "./finish";
import type { FileDiff } from "./types";

const wait = (ms: number) => new Promise((done) => setTimeout(done, ms));

export function startFinishDemo(kind: string, slow: number, diffs: FileDiff[]) {
  const files = [
    { path: "Sources/Settings/SettingsView.swift", change: "update" as const, touched: true },
    { path: "Sources/Theme/Colors.swift", change: "add" as const, touched: true },
    { path: "Sources/Home/HomeView.swift", change: "update" as const, touched: true },
    { path: "Package.resolved", change: "update" as const, touched: false },
  ].map((file) => ({ ...file, touched: file.touched && kind !== "untouched" }));
  const checks = (tests: FinishCheckState) => [
    { name: "Build", state: "passed" as FinishCheckState, log: true },
    { name: "Lint", state: "passed" as FinishCheckState, log: true },
    { name: "Tests", state: tests, log: true },
  ];
  const pr = {
    number: 128,
    url: "https://github.com/sample/ios-client/pull/128",
    draft: true,
    checks: checks("running"),
    waiting: false,
  };
  const listeners = new Set<() => void>();
  finishCalls.listen = (changed) => {
    listeners.add(changed);
    return () => void listeners.delete(changed);
  };
  let state: FinishStatus | null = {
    step: "commit",
    branch: new URLSearchParams(location.search).get("branch") ?? (kind === "main" ? "main" : "feat/dark-mode"),
    needsBranch: kind === "main",
    branchIdea: kind === "main" ? "dark-mode" : undefined,
    head: "a",
    files,
    fileCount: files.length,
    leftOut: 1,
    ahead: 0,
    unpushed: 0,
    host: kind === "none" ? "none" : kind === "other" ? "other" : "github",
    follows: kind !== "none" && kind !== "other",
    hasPage: kind !== "none" && kind !== "other",
    merging: kind === "merging",
    worktree: kind !== "main",
  };
  if (kind === "open" || kind === "push")
    state = { ...state, step: kind, files: [], fileCount: 0, ahead: 2, unpushed: kind === "push" ? 1 : 0, pr };
  const later: Record<string, FinishCheckState> = {
    checks: "running",
    passed: "passed",
    failed: "failed",
    cancelled: "cancelled",
    many: "running",
    nochecks: "running",
  };
  const beyond = { ...state, files: [], fileCount: 0, ahead: 2, unpushed: 0 };
  if (later[kind]) {
    const list = checks(later[kind]!);
    const all = kind === "nochecks" ? [] : kind === "many" ? [...list, ...list.slice(0, 2), ...list.slice(0, 2)] : list;
    state = { ...beyond, step: "open", pr: { ...pr, checks: all } };
  }
  if (kind === "merged" || kind === "unsaved")
    state = { ...beyond, step: "merged", pr: { ...pr, checks: checks("passed") } };
  const story = new URLSearchParams(location.search).get("story");
  const goOn = async () => {
    if (story === null) return;
    const turn = (change: Partial<FinishStatus>) => {
      if (state) state = { ...state, ...change };
      listeners.forEach((changed) => changed());
    };
    await wait(2500);
    turn({ pr: { ...pr, checks: checks(story === "fail" ? "failed" : "passed") } });
    if (story === "fail") return;
    await wait(3000);
    turn({ step: "merged" });
  };
  // &long is as long as a real one.
  const before = new URLSearchParams(location.search).has("long")
    ? Array.from({ length: 50 }, (_, i) => `Compiling part ${i + 1} of 50\n`).join("")
    : "";
  finishCalls.log = async () => (
    await wait(slow),
    before +
      "Run swift test\nTest Suite 'ThemeTests' started\nThemeTests.swift:41: error: darkFollowsSystem: expected .dark, got .light\nThemeTests: 1 of 48 failed\nProcess completed with exit code 1."
  );
  finishCalls.cleanUp = async (_id, _head, anyway) => {
    await wait(slow);
    if (kind === "unsaved" && !anyway) throw { kind: "unsaved" };
    state = null;
  };
  finishCalls.keep = async () => (await wait(slow), void (state = null));
  finishCalls.status = async () => (await wait(60), state);
  finishCalls.changes = async () => (await wait(60), diffs);
  finishCalls.commit = async (_id, _head, picked, message, branch) => {
    await wait(slow);
    if (!message.trim()) throw { kind: "emptyMessage" };
    if (!picked.length) throw { kind: "nothingPicked" };
    if (kind === "hook")
      throw {
        kind: "hook",
        message: "2 problems (2 errors, 0 warnings)",
        output:
          "lint-staged: checking 3 files\nSettingsView.swift:14 unused variable 'text'\nColors.swift:2 line too long\n2 problems (2 errors, 0 warnings)",
      };
    if (kind === "none") return ((state = null), "b");
    state = {
      ...state!,
      step: "openPr",
      head: "b",
      ahead: 1,
      unpushed: 1,
      files: [],
      fileCount: 0,
      branch: branch ?? state!.branch,
      needsBranch: false,
    };
    return "b";
  };
  finishCalls.openPr = async () => {
    await wait(slow);
    if (kind === "rejected") throw { kind: "rejected" };
    if (kind === "other") return ((state = { ...state!, unpushed: 0 }), { kind: "pushed", url: null });
    state = { ...state!, step: "open", unpushed: 0, pr };
    void goOn();
    return { kind: "pr", pr };
  };
}
