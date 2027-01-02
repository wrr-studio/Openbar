// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

import { describe, expect, it } from "vitest";
import cases from "../../src-tauri/src/sessions/approval_rule_cases.json";
import {
  approvalRules,
  cleanedPattern,
  newDenials,
  ruleFrom,
  saveDraft,
  SUGGESTED_RULES,
  takeDraft,
  unwrapped,
} from "./approvalRules";
import type { Permission, Session } from "./types";

const ask = (tool: string, detail: string, paths: string[] = []): Permission => ({
  requestId: "r1",
  tool,
  detail,
  offersAlways: true,
  since: 0,
  questions: [],
  diffs: paths.map((path) => ({ path, change: "update" }) as never),
  fitsOnALine: true,
});

class Memory {
  map = new Map<string, string>();
  getItem = (k: string) => this.map.get(k) ?? null;
  setItem = (k: string, v: string) => void this.map.set(k, v);
  removeItem = (k: string) => void this.map.delete(k);
}

describe("approval rules (#513)", () => {
  it("starts from the shared suggestions, all off", () => {
    expect(SUGGESTED_RULES).toEqual(cases.suggested);
    expect(SUGGESTED_RULES.every((r) => !r.on)).toBe(true);
    expect(approvalRules(undefined)).toEqual(SUGGESTED_RULES);
    expect(SUGGESTED_RULES.map((r) => r.pattern)).toEqual(
      expect.arrayContaining(["rm -rf", "git push --force", "sudo", "ls", "cat", "git status", "git diff", "git log"]),
    );
  });

  it("reads the shared cases' rules as the backend does, and drops malformed ones", () => {
    const rules = approvalRules(cases.rules);
    expect(rules).toHaveLength(cases.rules.length);
    expect(rules.find((r) => r.id === "off")?.on).toBe(false);
    expect(rules.find((r) => r.id === "d.rm")?.on).toBe(true);
    expect(
      approvalRules([
        { action: "maybe", target: "command", pattern: "x" },
        { action: "deny", target: "command", pattern: "  " },
        { action: "deny", target: "tool", pattern: "WebFetch", id: "a" },
        { action: "allow", target: "tool", pattern: "Read", id: "a" },
      ]).map((r) => r.pattern),
    ).toEqual(["WebFetch", "Read"]);
    expect(
      new Set(
        approvalRules([
          { action: "deny", target: "tool", pattern: "x", id: "a" },
          { action: "deny", target: "tool", pattern: "y", id: "a" },
        ]).map((r) => r.id),
      ).size,
    ).toBe(2);
    expect(approvalRules([])).toEqual([]);
  });

  it("takes only plain words for a command, as safe commands do", () => {
    expect(cleanedPattern("command", "  npm   test ")).toBe("npm test");
    for (const bad of ["a; b", "x | sh", "rm $(x)", "echo 'x'", "cat > f", "ls *"])
      expect(cleanedPattern("command", bad)).toBeNull();
    expect(cleanedPattern("edit", "*.env")).toBe("*.env");
    expect(cleanedPattern("tool", "mcp__github*")).toBe("mcp__github*");
    expect(cleanedPattern("tool", "")).toBeNull();
  });

  it("makes a rule from a waiting request", () => {
    const session = { provider: "codex" as const, cwd: "/w/app" };
    expect(ruleFrom(session, ask("Command", "/bin/zsh -lc 'npm test -- --watch=false'"))).toMatchObject({
      action: "allow",
      target: "command",
      pattern: "npm test",
      folder: "/w/app",
      agents: ["codex"],
      on: true,
    });
    expect(ruleFrom(session, ask("Bash", "ls -la && rm x")).pattern).toBe("ls");
    expect(ruleFrom(session, ask("Bash", "git status --short")).pattern).toBe("git status");
    expect(ruleFrom(session, ask("Bash", "git --no-pager log")).pattern).toBe("git");
    expect(ruleFrom(session, ask("Edit", "", ["/w/app/src/main.ts"])).pattern).toBe("src");
    expect(ruleFrom(session, ask("Write", "", ["/w/app/README.md"])).pattern).toBe("README.md");
    expect(ruleFrom(session, ask("Edit", "", ["/etc/hosts"])).pattern).toBe("/etc");
    expect(
      ruleFrom({ provider: "claude", cwd: "C:\\code\\app" }, ask("Edit", "", ["C:\\code\\app\\src\\a.ts"])).pattern,
    ).toBe("src");
    expect(
      ruleFrom(
        { provider: "claude", cwd: "/mnt/c/code/app", windowsFolder: "C:\\code\\app" },
        ask("Edit", "", ["/mnt/c/code/app/src/a.ts"]),
      ),
    ).toMatchObject({ pattern: "src", folder: "C:\\code\\app" });
    expect(ruleFrom(session, ask("WebFetch", "url: x"))).toMatchObject({ target: "tool", pattern: "WebFetch" });
  });

  it("unwraps the shells Codex runs commands in", () => {
    expect(unwrapped("/bin/bash -lc 'git diff'")).toBe("git diff");
    expect(unwrapped("\"C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe\" -Command 'cargo test'")).toBe(
      "cargo test",
    );
    expect(unwrapped("cmd.exe /c npm run build")).toBe("npm run build");
    expect(unwrapped("git status")).toBe("git status");
  });

  it("hands a draft to the settings window once", () => {
    const storage = new Memory() as unknown as Storage;
    const rule = ruleFrom({ provider: "claude", cwd: "/w" }, ask("Bash", "npm test"));
    saveDraft(rule, storage);
    expect(takeDraft(storage)).toEqual(rule);
    expect(takeDraft(storage)).toBeNull();
  });

  it("brings up each fresh rule denial once", () => {
    const session = (letThrough: Session["letThrough"]) => ({ id: "s1", letThrough }) as Session;
    const denied = { id: "r1", tool: "Bash", at: 100, reason: "rule" as const, rule: "rm -rf", denied: true };
    const allowed = { ...denied, id: "r2", denied: false };
    const old = { ...denied, id: "r3", at: 10 };
    const before = [session([])];
    const after = [session([denied, allowed, old])];
    expect(newDenials(before, after, 101).map((d) => d.entry.id)).toEqual(["r1"]);
    expect(newDenials(after, after, 101)).toEqual([]);
  });
});
