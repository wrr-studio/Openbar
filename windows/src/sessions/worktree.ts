// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// A session's own git worktree, as the page reads it (SessionWorktrees.swift,
// worktree.rs): which one a session works in, and whose it is.

/** Folders agents keep worktrees in, inside the repository they belong to. */
const MARKERS = ["/.claude/worktrees/", "/.openbar/worktrees/", "/.gemini/worktrees/"];

function markerEnd(cwd: string): number | null {
  const normal = cwd.replace(/\\/g, "/").toLowerCase();
  for (const marker of MARKERS) {
    const at = normal.indexOf(marker);
    if (at >= 0) return at + marker.length;
  }
  return null;
}

/** The worktree a session works in, when an agent or the island made it one. */
export function worktreeName(cwd: string | undefined): string | null {
  if (!cwd) return null;
  const end = markerEnd(cwd);
  if (end === null) return null;
  return cwd.slice(end).split(/[\\/]/)[0] || null;
}

/** Whether the island made it, so the island may remove it. */
export function isOwnWorktree(cwd: string | undefined): boolean {
  return !!cwd && cwd.replace(/\\/g, "/").toLowerCase().includes("/.openbar/worktrees/");
}
