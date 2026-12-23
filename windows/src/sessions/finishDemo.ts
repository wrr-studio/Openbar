// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The strip in a plain browser: ?sessions&handoff&case=clean&finish, a sample
// checkout that answers as finish.rs does. &finish=other|main|none|hook|
// rejected|open|push|merging|untouched starts it elsewhere; &slow=<ms> sets
// how long git and GitHub take.

import { finishCalls, type FinishStatus } from "./finish";
import type { FileDiff } from "./types";

const wait = (ms: number) => new Promise((done) => setTimeout(done, ms));

export function startFinishDemo(kind: string, slow: number, diffs: FileDiff[]) {
  const files = [
    { path: "Sources/Settings/SettingsView.swift", change: "update" as const, touched: true },
    { path: "Sources/Theme/Colors.swift", change: "add" as const, touched: true },
    { path: "Sources/Home/HomeView.swift", change: "update" as const, touched: true },
    { path: "Package.resolved", change: "update" as const, touched: false },
  ].map((file) => ({ ...file, touched: file.touched && kind !== "untouched" }));
  const pr = { number: 128, url: "https://github.com/sample/ios-client/pull/128", draft: true };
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
    return { kind: "pr", pr };
  };
}
