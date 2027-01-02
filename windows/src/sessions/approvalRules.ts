// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

// Approval rules for every agent (#513): Allow, Ask or Deny for a command, a
// file edit or a tool. The island's backend applies them (sessions/rules.rs,
// the Mac's ApprovalRules.swift); this side keeps the list in the settings,
// makes a rule from a waiting request, and reads what the rules did.

import cases from "../../src-tauri/src/sessions/approval_rule_cases.json";
import { cleanedCommand } from "./newSessionChoices";
import type { LetThrough, Permission, Provider, Session } from "./types";

export type RuleAction = "allow" | "ask" | "deny";
export type RuleTarget = "command" | "edit" | "tool";

export interface ApprovalRule {
  id: string;
  action: RuleAction;
  target: RuleTarget;
  /** The command's first words, the path or folder, or the tool's name. */
  pattern: string;
  /** A command rule that holds only for a path outside the project. */
  outside?: boolean;
  /** The folder it holds in; none for every project. */
  folder?: string;
  /** Agents by their key; empty for every agent. */
  agents: Provider[];
  on: boolean;
}

export const RULE_ACTIONS: RuleAction[] = ["allow", "ask", "deny"];
export const RULE_TARGETS: RuleTarget[] = ["command", "edit", "tool"];

/** The agents a rule can be limited to: those whose requests the island answers. */
export const RULE_AGENTS: Provider[] = [
  "claude",
  "codex",
  "gemini",
  "copilot",
  "opencode",
  "vibe",
  "goose",
  "droid",
  "qwen",
  "kiro",
  "grok",
];

/** Suggested rules, all off until turned on; the same list on every platform. */
export const SUGGESTED_RULES: ApprovalRule[] = (cases.suggested as ApprovalRule[]).map((r) => ({
  ...r,
  agents: [...r.agents],
}));

/** Rules as the settings file holds them: malformed ones left out, each id once. */
export function approvalRules(value: unknown): ApprovalRule[] {
  if (!Array.isArray(value)) return SUGGESTED_RULES.map((r) => ({ ...r, agents: [...r.agents] }));
  const seen = new Set<string>();
  const rules: ApprovalRule[] = [];
  for (const entry of value) {
    if (typeof entry !== "object" || entry === null) continue;
    const e = entry as Record<string, unknown>;
    if (!RULE_ACTIONS.includes(e.action as RuleAction) || !RULE_TARGETS.includes(e.target as RuleTarget)) continue;
    if (typeof e.pattern !== "string" || !e.pattern.trim()) continue;
    let id = typeof e.id === "string" && e.id ? e.id : newRuleId();
    while (seen.has(id)) id = newRuleId();
    seen.add(id);
    const folder = typeof e.folder === "string" && e.folder.trim() ? e.folder.trim() : undefined;
    rules.push({
      id,
      action: e.action as RuleAction,
      target: e.target as RuleTarget,
      pattern: e.pattern.trim(),
      ...(e.outside === true ? { outside: true } : {}),
      ...(folder ? { folder } : {}),
      agents: Array.isArray(e.agents) ? (e.agents.filter((a) => typeof a === "string") as Provider[]) : [],
      on: e.on !== false,
    });
  }
  return rules;
}

let counter = 0;
export function newRuleId(): string {
  counter += 1;
  return `rule.${Date.now().toString(36)}.${counter}`;
}

/** Whether a rule may be saved; for a command, plain words as safe commands take (#270). */
export function cleanedPattern(target: RuleTarget, text: string): string | null {
  if (target === "command") return cleanedCommand(text);
  const pattern = text.trim();
  if (!pattern || pattern.length > 260 || /[\n\r]/.test(pattern)) return null;
  return pattern;
}

/** What the tool does, as the rules read it (risk.rs Kind). */
export function targetOf(tool: string): RuleTarget {
  if (["Bash", "PowerShell", "Command"].includes(tool)) return "command";
  if (["Edit", "Write", "MultiEdit", "NotebookEdit", "Delete"].includes(tool)) return "edit";
  return "tool";
}

/** Programs whose second word says what runs: `git status`, `npm test`. */
const TWO_WORDS = new Set([
  "git",
  "npm",
  "pnpm",
  "yarn",
  "bun",
  "npx",
  "cargo",
  "go",
  "swift",
  "make",
  "docker",
  "kubectl",
  "gh",
  "pip",
  "uv",
  "dotnet",
  "gradle",
  "mvn",
]);

/** The script inside `bash -lc '…'`, `powershell -Command '…'` or `cmd /c …`, as Codex runs commands. */
export function unwrapped(command: string): string {
  const text = command.trim();
  const shell =
    /^(?:"[^"]*[\\/])?(?:\S*[\\/])?(?:sh|bash|zsh|dash|pwsh|powershell)(?:\.exe)?"?\s+(?:-l\s+)?(?:-c|-lc|-cl|-Command|-NoProfile\s+-Command)\s+(['"])([\s\S]*)\1\s*$/i.exec(
      text,
    );
  if (shell) return shell[2];
  const cmd = /^(?:\S*[\\/])?cmd(?:\.exe)?\s+\/c\s+([\s\S]*)$/i.exec(text);
  return cmd ? cmd[1] : text;
}

/** A path's folder, from the project when it lies in it. */
function folderOf(path: string, cwd: string): string {
  const slash = path.replace(/\\/g, "/");
  const root = cwd.replace(/\\/g, "/").replace(/\/+$/, "");
  const parent = slash.includes("/") ? slash.slice(0, slash.lastIndexOf("/")) : "";
  const inside = root && (parent === root || parent.toLowerCase().startsWith(`${root.toLowerCase()}/`));
  const shown = inside ? parent.slice(root.length + 1) : parent;
  // A file at the project's top is a rule for itself.
  if (!shown) return inside ? slash.slice(root.length + 1) : slash;
  return path.includes("\\") && !inside ? shown.replace(/\//g, "\\") : shown;
}

/** A new rule filled in from a waiting request ("Make a rule…"): Allow, this
 * agent, this project, and the command's first words, the changed file's
 * folder, or the tool. */
export function ruleFrom(session: Pick<Session, "provider" | "cwd" | "windowsFolder">, ask: Permission): ApprovalRule {
  const target = targetOf(ask.tool);
  let pattern = ask.tool;
  if (target === "command") {
    const script = unwrapped(ask.detail || ask.summary || "");
    const first = script.split(/[;&|<>`$(\n\r]/)[0] ?? "";
    const words = first.trim().split(/\s+/).filter(Boolean);
    const name = (words[0] ?? "").replace(/^.*[\\/]/, "").replace(/\.exe$/i, "");
    const second = words[1];
    const take = TWO_WORDS.has(name.toLowerCase()) && second && /^[\w:.@/-]+$/.test(second) && !second.startsWith("-");
    pattern = cleanedCommand(take ? `${name} ${second}` : name) ?? "";
  } else if (target === "edit") {
    const path = ask.diffs?.[0]?.path ?? ask.detail.split("\n").find((l) => l.trim()) ?? "";
    pattern = path ? folderOf(path.trim(), session.cwd) : "";
  }
  return {
    id: newRuleId(),
    action: "allow",
    target,
    pattern,
    // One in WSL on a Windows drive is in the same project as from Windows (#657).
    ...(session.cwd ? { folder: session.windowsFolder ?? session.cwd } : {}),
    agents: [session.provider],
    on: true,
  };
}

/** Where a draft waits for the settings window, from the island's card. */
export const DRAFT_KEY = "openbar.approvalRules.draft";

export function saveDraft(rule: ApprovalRule, to: Storage | undefined = globalThis.localStorage) {
  try {
    to?.setItem(DRAFT_KEY, JSON.stringify(rule));
  } catch {
    // Storage full or off: the settings open on the list without a draft.
  }
}

/** The draft, taken once. */
export function takeDraft(from: Storage | undefined = globalThis.localStorage): ApprovalRule | null {
  try {
    const text = from?.getItem(DRAFT_KEY);
    if (!text) return null;
    from?.removeItem(DRAFT_KEY);
    return approvalRules([JSON.parse(text)])[0] ?? null;
  } catch {
    return null;
  }
}

/** What a rule did, on the session's page and in a notice. */
export const byRule = (entry: LetThrough) => entry.reason === "rule";

/** Rule denials a new snapshot brings: each once, only while fresh. */
export function newDenials(
  before: readonly Session[],
  after: readonly Session[],
  now: number,
  fresh = 15,
): { session: Session; entry: LetThrough }[] {
  const seen = new Set(before.flatMap((s) => (s.letThrough ?? []).map((e) => `${s.id}\n${e.id}`)));
  const found: { session: Session; entry: LetThrough }[] = [];
  for (const session of after) {
    for (const entry of session.letThrough ?? []) {
      if (!byRule(entry) || !entry.denied || now - entry.at > fresh) continue;
      if (seen.has(`${session.id}\n${entry.id}`)) continue;
      found.push({ session, entry });
    }
  }
  return found;
}
