// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Finishing a session's work (#618), as finish.rs reads it from the
// repository, and the choices the strip makes from it.

import { bridge } from "../shared/bridge";
import type { FileDiff } from "./types";

export type FinishStep = "commit" | "openPr" | "push" | "open" | "merged" | "checking";

export interface FinishFile {
  path: string;
  /** Where a moved file was. */
  from?: string;
  change: FileDiff["change"];
  /** The session changed it, so it starts out picked. */
  touched: boolean;
}

export type FinishCheckState = "running" | "passed" | "failed" | "cancelled" | "skipped";

export interface FinishCheck {
  name: string;
  state: FinishCheckState;
  /** GitHub Actions ran it, so its log can be read. */
  log: boolean;
}

export interface FinishPr {
  number: number;
  url: string;
  draft: boolean;
  checks: FinishCheck[];
  /** Pushed just now: its checks aren't listed yet. */
  waiting: boolean;
}

export interface FinishStatus {
  step: FinishStep;
  /** None on a detached HEAD. */
  branch?: string;
  /** On the default branch or a detached HEAD: a branch comes first. */
  needsBranch: boolean;
  branchIdea?: string;
  /** The commit it was read at. */
  head: string;
  files: FinishFile[];
  fileCount: number;
  /** New files kept out for being hidden or named like a secret. */
  leftOut: number;
  ahead: number;
  unpushed: number;
  host: "none" | "github" | "other";
  /** `gh` is here and the remote is GitHub, so the pull request can be followed. */
  follows: boolean;
  /** The host has a page to open the pull request on. */
  hasPage: boolean;
  merging: boolean;
  worktree: boolean;
  pr?: FinishPr;
}

export type FinishProblem =
  | { kind: "hook"; message: string; output: string }
  | { kind: "failed"; message: string }
  | {
      kind:
        | "busy"
        | "moved"
        | "working"
        | "merging"
        | "emptyMessage"
        | "nothingPicked"
        | "needsBranch"
        | "badBranch"
        | "branchTaken"
        | "identity"
        | "rejected"
        | "defaultBranch"
        | "noRemote"
        | "network"
        | "signedOut"
        | "limited"
        | "notMerged"
        | "unsaved"
        | "noLog";
    };

export type FinishOpened = { kind: "pr"; pr: FinishPr } | { kind: "pushed"; url?: string | null };

/** The service's side; the browser preview puts its own in. */
export const finishCalls = {
  status: (id: string, name: string, online: boolean): Promise<FinishStatus | null> =>
    bridge.sessions.finishStatus(id, name, online).then((status) => status ?? null),
  changes: (id: string): Promise<FileDiff[] | null> => bridge.sessions.finishChanges(id).then((diffs) => diffs ?? null),
  commit: (id: string, head: string, files: string[], message: string, branch: string | null): Promise<string> =>
    bridge.sessions.finishCommit(id, head, files, message, branch),
  openPr: (id: string, head: string, branch: string | null): Promise<FinishOpened> =>
    bridge.sessions.finishOpenPr(id, head, branch),
  log: (id: string, check: string): Promise<string> => bridge.sessions.finishLog(id, check),
  cleanUp: async (id: string, head: string, anyway: boolean): Promise<void> => {
    await bridge.sessions.finishCleanUp(id, head, anyway);
  },
  keep: async (id: string, head: string): Promise<void> => {
    await bridge.sessions.finishKeep(id, head);
  },
  /** Calls back once a step was taken anywhere; returns how to stop. */
  listen: (changed: () => void): (() => void) => {
    const listening = bridge.sessions.onFinish(changed);
    return () => void listening.then((stop) => stop());
  },
};

export function asProblem(error: unknown): FinishProblem {
  if (error && typeof error === "object" && typeof (error as FinishProblem).kind === "string")
    return error as FinishProblem;
  return { kind: "failed", message: typeof error === "string" ? error : "" };
}

/** What the strip shows for a step. */
export type FinishView = "merging" | "commit" | "openPr" | "pushed" | "push" | "open" | "failed" | "merged";

export const isRunning = (pr?: FinishPr) => !!pr && (pr.waiting || pr.checks.some((c) => c.state === "running"));
/** The first check that went wrong, a failed one before a cancelled one. */
export const brokenCheck = (pr?: FinishPr) =>
  pr?.checks.find((c) => c.state === "failed") ?? pr?.checks.find((c) => c.state === "cancelled");
export const allPassed = (pr?: FinishPr) => !!pr?.checks.length && !isRunning(pr) && !brokenCheck(pr);

export function viewOf(status: FinishStatus | null, pushedHead?: string | null): FinishView | null {
  if (!status) return null;
  switch (status.step) {
    case "commit":
      return status.merging ? "merging" : "commit";
    case "openPr":
      // Pushed where the pull request can't be followed: opened, or not, over there.
      return status.unpushed === 0 && (!status.follows || pushedHead === status.head) ? "pushed" : "openPr";
    case "push":
      return "push";
    case "open":
      return brokenCheck(status.pr) ? "failed" : "open";
    case "merged":
      return "merged";
    // Until GitHub answers, nothing is claimed.
    case "checking":
      return null;
  }
}

/** How many of the steps at the bottom are done. */
export function stepsDone(view: FinishView, pr?: FinishPr): number {
  switch (view) {
    case "merged":
      return 3;
    case "open":
      return allPassed(pr) ? 3 : 2;
    case "failed":
    case "push":
      return 2;
    case "openPr":
    case "pushed":
      return 1;
    default:
      return 0;
  }
}

/** A reply holds 4000 characters, and what went wrong is at the end of an output. */
export function endOf(output: string, most = 3500): string {
  const letters = Array.from(output);
  return letters.length > most ? letters.slice(-most).join("") : output;
}

/** The first commit message: the session's name on one line. */
export function firstMessage(name: string): string {
  const line = name.replace(/\s+/g, " ").trim();
  return line.length > 72 ? `${line.slice(0, 71).trimEnd()}…` : line;
}

/** A long name as a start that may be cut and an end that stays, by whole characters. */
export function cutInMiddle(name: string, keep = 10): [string, string] {
  const letters = Array.from(name);
  if (letters.length <= keep * 2) return [name, ""];
  return [letters.slice(0, -keep).join(""), letters.slice(-keep).join("")];
}
