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

export interface FinishPr {
  number: number;
  url: string;
  draft: boolean;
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
        | "signedOut";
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
};

export function asProblem(error: unknown): FinishProblem {
  if (error && typeof error === "object" && typeof (error as FinishProblem).kind === "string")
    return error as FinishProblem;
  return { kind: "failed", message: typeof error === "string" ? error : "" };
}

/** What the strip shows for a step. */
export type FinishView = "merging" | "commit" | "openPr" | "pushed" | "push" | "open";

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
      return "open";
    // Clean up comes with its own step; until GitHub answers, nothing is claimed.
    case "merged":
    case "checking":
      return null;
  }
}

/** How many of the steps at the bottom are done. */
export function stepsDone(view: FinishView): number {
  return view === "open" || view === "push" ? 2 : view === "openPr" || view === "pushed" ? 1 : 0;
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
