// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Sample sessions for designing the section in a plain browser (?sessions).

import type { AwayLine } from "./away";
import type { Handoff, Session, Snapshot } from "./types";

function base(over: Partial<Session> & Pick<Session, "id" | "project" | "phase">): Session {
  const t = Date.now() / 1000;
  return {
    provider: "claude",
    pid: 1000 + over.id.length,
    cwd: `C:\\Users\\vors\\Projekty\\${over.project}`,
    name: over.project,
    host: "windowsTerminal",
    acceptsReplies: true,
    phaseSince: t - 42,
    timeline: [],
    subagents: [],
    tokens: { input: 1200, cacheWrite: 30000, cacheRead: 120000, output: 4200 },
    cost: 0.19,
    hooked: true,
    chat: [],
    services: 0,
    ...over,
  };
}

export function demoSnapshot(): Snapshot {
  const t = Date.now() / 1000;
  const sessions: Session[] = [
    base({
      id: "a1",
      project: "checkout-api",
      phase: "waitingPermission",
      branch: "feat/apple-pay",
      title: "Npm test suite failures",
      permission: {
        requestId: "r1",
        tool: "Bash",
        summary: "npm test -- --runInBand",
        detail: "npm test -- --runInBand",
        offersAlways: true,
        since: t - 12,
        questions: [],
        fitsOnALine: true,
      },
      currentTool: { id: "t1", name: "Bash", summary: "npm test -- --runInBand", started: t - 12, failed: false },
    }),
    base({
      id: "b2",
      project: "landing-page",
      phase: "waitingInput",
      branch: "feat/new-hero",
      permission: {
        requestId: "r2",
        tool: "AskUserQuestion",
        summary: "Which headline should the hero use?",
        detail: "",
        offersAlways: false,
        since: t - 30,
        fitsOnALine: false,
        questions: [
          {
            question: "Which headline should the hero use?",
            header: "Headline",
            multiSelect: false,
            options: [
              { label: "Ship faster", description: "Short and direct, matches the old tone." },
              { label: "Your agents, at a glance", description: "Leads with the island." },
            ],
          },
        ],
      },
    }),
    base({
      id: "c3",
      project: "developer-docs",
      phase: "runningTool",
      branch: "docs/quickstart",
      turnStarted: t - 95,
      title: "Quickstart docs",
      currentTool: { id: "t2", name: "Edit", summary: "quickstart.md", started: t - 3, failed: false },
      timeline: [
        { id: "x1", name: "Read", summary: "README.md", started: t - 80, finished: t - 79, failed: false },
        { id: "x2", name: "Grep", summary: "install", started: t - 60, finished: t - 59, failed: false },
        { id: "x3", name: "Bash", summary: "npm run build", started: t - 40, finished: t - 20, failed: true },
        { id: "t2", name: "Edit", summary: "quickstart.md", started: t - 3, failed: false },
      ],
      subagents: [{ id: "s1", type: "Explore", description: "Find every install snippet", started: t - 70 }],
      model: "claude-opus-5-5",
      effort: "high",
      tasks: {
        done: 2,
        total: 5,
        current: "Rewrite the install section",
        items: [
          { title: "Read the current quickstart", state: "done" },
          { title: "List every install snippet", state: "done" },
          { title: "Rewrite the install section", state: "current" },
          { title: "Add the Windows steps", state: "pending" },
          { title: "Check the code blocks build", state: "pending" },
        ],
      },
      edits: { added: 42, removed: 7, touched: [t - 60, t - 30, t - 3] },
    }),
    base({
      id: "e5",
      provider: "codex",
      project: "payments-service",
      phase: "generating",
      branch: "fix/retry",
      turnStarted: t - 31,
      host: "unknown",
      title: "Retry failed webhooks",
      model: "gpt-5.5-codex",
      effort: "medium",
      tasks: { done: 1, total: 4 },
    }),
    base({
      id: "d5",
      provider: "codex",
      project: "data-pipeline",
      phase: "limited",
      branch: "main",
      host: "unknown",
      title: "Backfill the events table",
      phaseSince: t - 600,
      // The plan's limit stopped it; Codex names no reset, the limits reading has it.
      limitStop: { at: t - 600 },
    }),
    base({
      id: "d4",
      project: "ios-client",
      phase: "finished",
      branch: "feat/dark-mode",
      title: "SettingsView.swift overview",
      model: "claude-sonnet-5-5",
      effort: "medium",
      lastText: "Dark mode is in, every screen follows the system setting.",
      edits: { added: 128, removed: 34, touched: [t - 900, t - 700, t - 400, t - 260, t - 230] },
      phaseSince: t - 200,
      cost: 0.17,
    }),
  ];
  // ?sessions&handoff: what the finished turn left behind (#404).
  // &case=clean|private picks the clean turn or one read with previews off.
  const handoffCase = typeof location !== "undefined" ? new URLSearchParams(location.search) : null;
  if (handoffCase?.has("handoff")) {
    const done = sessions.find((session) => session.id === "d4");
    const kind = handoffCase.get("case");
    if (done) {
      // &tree: it works in a worktree, whose bar takes some of the page (#618).
      if (handoffCase.has("tree")) {
        done.cwd = `C:\\Users\\vors\\Projekty\\${done.project}\\.openbar\\worktrees\\dark-mode`;
        done.branch = "openbar/dark-mode";
      }
      done.lastText =
        "Dark mode is in, every screen follows the system setting.\n\n**Still to do**\n- Deploy to TestFlight\n- Check the widgets in dark mode on a real phone";
      done.tasks = {
        done: 3,
        total: 4,
        items: [
          { title: "Add the color assets", state: "done" },
          { title: "Switch every screen to semantic colors", state: "done" },
          { title: "Follow the system setting", state: "done" },
          { title: "Snapshot tests for both modes", state: "pending" },
        ],
      };
      done.handoff =
        kind === "clean"
          ? {
              changed: [
                { path: "Sources/Settings/SettingsView.swift", added: 41, removed: 12 },
                { path: "Sources/Theme/Colors.swift", added: 18, removed: 0 },
              ],
              changedCount: 2,
              added: 59,
              removed: 12,
              checks: [
                { kind: "build", label: "xcodebuild -scheme App build", outcome: "passed", exitCode: 0 },
                { kind: "test", label: "swift test", outcome: "passed", exitCode: 0 },
              ],
              open: [],
              openCount: 0,
              replyRead: true,
              diffs: [
                {
                  path: "Sources/Settings/SettingsView.swift",
                  change: "update",
                  everyMatch: false,
                  added: 3,
                  removed: 2,
                  hidden: 0,
                  lines: [
                    { kind: "context", text: "struct SettingsView: View {", number: 12 },
                    { kind: "removed", text: "    let background = Color.white", number: 13 },
                    { kind: "removed", text: "    let text = Color.black", number: 14 },
                    { kind: "added", text: "    @Environment(\\.colorScheme) private var scheme", number: 13 },
                    { kind: "added", text: "    let background = Color(.systemBackground)", number: 14 },
                    { kind: "added", text: "    let text = Color(.label)", number: 15 },
                    { kind: "context", text: "", number: 16 },
                  ],
                },
                {
                  path: "Sources/Theme/Colors.swift",
                  change: "add",
                  everyMatch: false,
                  added: 3,
                  removed: 0,
                  hidden: 0,
                  lines: [
                    { kind: "added", text: "extension Color {", number: 1 },
                    { kind: "added", text: '    static let accentSoft = Color("AccentSoft")', number: 2 },
                    { kind: "added", text: "}", number: 3 },
                  ],
                },
              ],
            }
          : {
              changed: [
                { path: "Sources/Settings/SettingsView.swift", added: 41, removed: 12 },
                { path: "Sources/Theme/Colors.swift", added: 18, removed: 0 },
                { path: "Sources/Home/HomeView.swift", added: 52, removed: 20 },
                { path: "Tests/ThemeTests.swift", added: 17, removed: 2 },
              ],
              changedCount: 4,
              added: 128,
              removed: 34,
              checks: [
                { kind: "build", label: "xcodebuild -scheme App build", outcome: "passed", exitCode: 0 },
                { kind: "test", label: "swift test --filter ThemeTests", outcome: "failed", exitCode: 1 },
                { kind: "lint", label: "swiftlint", outcome: "passed", exitCode: 0 },
              ],
              open: [
                { source: "check", text: "swift test --filter ThemeTests" },
                { source: "task", text: "Snapshot tests for both modes" },
                { source: "reply", text: "Deploy to TestFlight" },
                { source: "reply", text: "Check the widgets in dark mode on a real phone" },
              ],
              openCount: 4,
              replyRead: true,
              diffs: [
                {
                  path: "Sources/Settings/SettingsView.swift",
                  change: "update",
                  everyMatch: false,
                  added: 3,
                  removed: 2,
                  hidden: 0,
                  lines: [
                    { kind: "context", text: "struct SettingsView: View {", number: 12 },
                    { kind: "removed", text: "    let background = Color.white", number: 13 },
                    { kind: "removed", text: "    let text = Color.black", number: 14 },
                    { kind: "added", text: "    @Environment(\\.colorScheme) private var scheme", number: 13 },
                    { kind: "added", text: "    let background = Color(.systemBackground)", number: 14 },
                    { kind: "added", text: "    let text = Color(.label)", number: 15 },
                    { kind: "context", text: "", number: 16 },
                  ],
                },
                {
                  path: "Sources/Theme/Colors.swift",
                  change: "add",
                  everyMatch: false,
                  added: 3,
                  removed: 0,
                  hidden: 0,
                  lines: [
                    { kind: "added", text: "extension Color {", number: 1 },
                    { kind: "added", text: '    static let accentSoft = Color("AccentSoft")', number: 2 },
                    { kind: "added", text: "}", number: 3 },
                  ],
                },
              ],
            };
      if (kind === "private" && done.handoff) {
        done.lastText = undefined;
        done.tasks = { done: 3, total: 4 };
        done.handoff = {
          ...done.handoff,
          changed: done.handoff.changed.map(({ added, removed }) => ({ added, removed })),
          checks: done.handoff.checks.map(({ kind, outcome, exitCode }) => ({ kind, outcome, exitCode })),
          open: [{ source: "check" }, { source: "task" }],
          openCount: 2,
          replyRead: false,
          diffs: undefined,
        };
        return {
          sessions,
          counts: { waiting: 2, working: 2, workingCodex: 1, limited: 1, finished: 1 },
          previews: false,
          hooksInstalled: true,
        };
      }
    }
  }
  // ?sessions&markdown: a finished session whose reply is Markdown, as agents write it (#363).
  if (typeof location !== "undefined" && new URLSearchParams(location.search).has("markdown")) {
    const done = sessions.find((session) => session.id === "d4");
    if (done) {
      done.lastText = MARKDOWN_REPLY;
      done.chat = [
        {
          id: 1,
          role: "user",
          text: "Fix the stale voice list and tell me what changed.",
          at: t - 260,
          endsTurn: false,
        },
        { id: 2, role: "assistant", text: MARKDOWN_REPLY, at: t - 200, endsTurn: true },
      ];
    }
  }
  // ?sessions&groups: more sessions in the same projects, worktrees, another agent and a host (#233).
  if (typeof location !== "undefined" && new URLSearchParams(location.search).has("groups")) {
    const root = "C:\\Users\\vors\\Projekty";
    sessions.push(
      base({
        id: "g1",
        project: "checkout-api",
        cwd: `${root}\\checkout-api\\.claude\\worktrees\\refund-flow`,
        phase: "generating",
        branch: "worktree-refund-flow",
        turnStarted: t - 64,
        title: "Refunds in one step",
        model: "claude-opus-5-5",
        effort: "high",
      }),
      base({
        id: "g2",
        provider: "codex",
        project: "checkout-api",
        phase: "finished",
        branch: "fix/currency-rounding-for-the-new-checkout-totals",
        host: "unknown",
        title: "Round totals once",
        phaseSince: t - 320,
      }),
      base({
        id: "g3",
        provider: "gemini",
        project: "landing-page",
        phase: "runningTool",
        branch: "main",
        turnStarted: t - 18,
        currentTool: { id: "t9", name: "WriteFile", summary: "hero.tsx", started: t - 2, failed: false },
        title: "Hero copy",
      }),
      base({
        id: "g4",
        project: "checkout-api",
        cwd: "/home/vors/checkout-api",
        remote: "devbox",
        host: "remote",
        phase: "generating",
        branch: "release/2.4",
        turnStarted: t - 140,
        title: "Release notes for 2.4",
      }),
      base({
        id: "g5",
        project: "developer-docs",
        cwd: `${root}\\developer-docs\\.openbar\\worktrees\\api-reference`,
        phase: "idle",
        branch: "openbar/api-reference",
        lastActive: t - 900,
        title: "API reference pages",
      }),
    );
    return {
      sessions,
      counts: { waiting: 2, working: 5, workingCodex: 1, workingGemini: 1, limited: 1, finished: 2 },
      previews: true,
      hooksInstalled: true,
      canStart: true,
    };
  }
  // ?sessions&accounts: Claude sessions under two accounts carry their names (#216).
  if (typeof location !== "undefined" && new URLSearchParams(location.search).has("accounts")) {
    for (const session of sessions) {
      if (session.provider !== "claude") continue;
      const work = session.id === "b2" || session.id === "d4";
      session.account = work ? "C:\\Users\\vors\\.claude-work" : "C:\\Users\\vors\\.claude";
      session.accountId = work ? "c:\\users\\vors\\.claude-work" : "c:\\users\\vors\\.claude";
      session.accountLabel = work ? "Work" : "Personal";
    }
  }
  // ?sessions&calm: only sessions at work and done, so the strip shows the agent's mark (#215).
  // ?sessions&calm=claude leaves Claude's alone at work.
  const calm = typeof location !== "undefined" ? new URLSearchParams(location.search).get("calm") : null;
  if (calm !== null) {
    const claudeOnly = calm === "claude";
    return {
      sessions: sessions.filter(
        (s) => !s.phase.startsWith("waiting") && s.phase !== "limited" && (!claudeOnly || s.provider === "claude"),
      ),
      counts: { waiting: 0, working: claudeOnly ? 1 : 2, workingCodex: claudeOnly ? 0 : 1, limited: 0, finished: 1 },
      previews: true,
      hooksInstalled: true,
    };
  }
  // ?sessions&sentence: turns that ended, each with its one sentence (#658).
  if (typeof location !== "undefined" && new URLSearchParams(location.search).has("sentence")) {
    const ended = demoSentences(t);
    return {
      sessions: [sessions[0], ...ended.slice(0, 2), sessions[2], ...ended.slice(2)],
      counts: { waiting: 1, asking: 2, working: 1, workingCodex: 0, limited: 0, finished: 2 },
      previews: true,
      hooksInstalled: true,
    };
  }
  return {
    sessions,
    counts: { waiting: 2, working: 2, workingCodex: 1, limited: 1, finished: 1 },
    previews: true,
    hooksInstalled: true,
  };
}

/** Finished turns with their sentences (#658): a question the agent waits on, an offer, a worked-out one, a recap. */
function demoSentences(t: number): Session[] {
  const checks: Handoff["checks"] = [{ kind: "test", label: "npm test", outcome: "passed", exitCode: 0 }];
  const handoff = (files: string[], openCount = 0): Handoff => ({
    changed: files.map((path, i) => ({ path, added: 12 + i * 5, removed: 3 + i })),
    changedCount: files.length,
    added: files.reduce((sum, _, i) => sum + 12 + i * 5, 0),
    removed: files.reduce((sum, _, i) => sum + 3 + i, 0),
    checks,
    open: Array.from({ length: openCount }, (_, i) => ({ source: "reply" as const, text: `Step ${i + 1}` })),
    openCount,
    replyRead: true,
  });
  const line = "TL;DR?: Fixed the login redirect and the tests pass. Should the old links redirect too?";
  return [
    base({
      id: "w1",
      project: "web-app",
      phase: "finished",
      phaseSince: t - 40,
      turnStarted: t - 280,
      turnEndedAt: t - 40,
      turnCompleted: true,
      branch: "fix/login",
      title: "Login redirect loops",
      asks: true,
      needsAnswer: true,
      handoff: handoff(["src/auth/middleware.ts", "src/auth/cookie.ts", "tests/login.test.ts", "docs/auth.md"], 2),
      sentence: {
        said: "Fixed the login redirect and the tests pass.",
        ask: "Should the old links redirect too?",
        source: "agent",
        lines: [line],
      },
      lastText: `The middleware read the old cookie name, so every signed-in request was sent back to the login page. I renamed it in one place and added a test for both names.\n\n${line}`,
      chat: [
        {
          id: 1,
          role: "user",
          text: "The login page loops after signing in, can you fix it?",
          at: t - 280,
          endsTurn: false,
        },
        {
          id: 2,
          role: "assistant",
          text: `The middleware read the old cookie name, so every signed-in request was sent back to the login page. I renamed it in one place and added a test for both names.\n\n${line}`,
          at: t - 40,
          endsTurn: true,
        },
      ],
      edits: { added: 78, removed: 18, touched: [t - 200, t - 150, t - 90, t - 60] },
    }),
    base({
      id: "w2",
      provider: "codex",
      project: "sklep",
      phase: "finished",
      phaseSince: t - 95,
      turnStarted: t - 400,
      turnEndedAt: t - 95,
      turnCompleted: true,
      branch: "main",
      title: "Cennik",
      asks: true,
      handoff: handoff(["src/prices.ts"]),
      sentence: {
        said: "Ceny w koszyku liczą się już z rabatem.",
        ask: "Zrobić od razu commit?",
        source: "reply",
      },
      lastText: "Ceny w koszyku liczą się już z rabatem.\n\nZrobić od razu commit?",
      edits: { added: 12, removed: 3, touched: [t - 120] },
    }),
    base({
      id: "w3",
      project: "data-pipeline",
      phase: "finished",
      phaseSince: t - 200,
      turnStarted: t - 900,
      turnEndedAt: t - 200,
      turnCompleted: true,
      branch: "feat/backfill",
      title: "Backfill the events table",
      handoff: handoff(["jobs/backfill.py", "jobs/events.sql", "tests/test_backfill.py"]),
      sentence: {
        said: "The backfill now runs in batches of ten thousand rows and picks up where it stopped after an error, with the progress kept in its own table.",
        source: "reply",
      },
      lastText:
        "The backfill now runs in batches of ten thousand rows and picks up where it stopped after an error, with the progress kept in its own table. I tried it on a copy of last month's data and compared the counts.",
      edits: { added: 51, removed: 12, touched: [t - 500, t - 400, t - 300] },
      cost: 1.24,
    }),
    base({
      id: "w4",
      provider: "gemini",
      project: "docs",
      phase: "idle",
      phaseSince: t - 1500,
      turnStarted: t - 2000,
      turnEndedAt: t - 1500,
      branch: "main",
      title: "Install page",
      sentence: { said: "The install page has the Windows steps.", source: "recap" },
      lastText: "The install page now has the Windows steps, with the same pictures as the Mac ones.",
    }),
  ];
}

/**
 * A request only its own agent can answer (Cursor's), beside Gemini CLI's,
 * which the island answers by its dialog's keys (?sessions&only, #417).
 */
export function demoOnly(): Session[] {
  const t = Date.now() / 1000;
  return [
    base({
      id: "o1",
      provider: "cursor",
      project: "mobile-app",
      phase: "waitingPermission",
      branch: "main",
      waitingFor: "answerInTerminal",
      currentTool: { id: "o1t", name: "Bash", summary: "pnpm install", started: t - 9, failed: false },
      title: "Add the share sheet",
    }),
    base({
      id: "o2",
      provider: "gemini",
      project: "landing-page",
      phase: "waitingPermission",
      branch: "main",
      permission: {
        requestId: "o2r",
        tool: "Bash",
        summary: "touch island-demo.txt",
        detail: "touch island-demo.txt",
        offersAlways: true,
        since: t - 6,
        questions: [],
        fitsOnALine: true,
      },
      currentTool: { id: "o2t", name: "Bash", summary: "touch island-demo.txt", started: t - 6, failed: false },
      title: "Hero copy",
    }),
  ];
}

/** The away card's tiles for the samples (?sessions&away). */
export function demoAwayLines(): AwayLine[] {
  // ?sessions&sentence&away: with a sentence on each (#658).
  if (typeof location !== "undefined" && new URLSearchParams(location.search).has("sentence"))
    return [
      { id: "w1", outcome: "asking", files: 4, added: 78, removed: 18, open: 2 },
      { id: "w2", outcome: "asking", files: 1, added: 12, removed: 3 },
      { id: "w3", outcome: "finished", files: 3, added: 51, removed: 12 },
    ];
  return [
    { id: "a1", outcome: "waiting", files: 2, added: 18, removed: 3 },
    { id: "d5", outcome: "limited", files: 1, added: 9, removed: 0 },
    { id: "d4", outcome: "finished", files: 5, added: 128, removed: 34, open: 4 },
    { id: "c3", outcome: "working", files: 3, added: 42, removed: 7, tasks: { from: 0, to: 2, total: 5 } },
    { id: "e5", outcome: "working", files: 0, added: 0, removed: 0, tasks: { from: 0, to: 1, total: 4 } },
  ];
}

const MARKDOWN_REPLY = `## What I changed

Fixed the **stale tree** bug in \`DiscordVoiceService\`. The voice list now
refreshes when a channel closes.

### Steps

1. Read the guild state on reconnect
2. Drop members who left
   - including *muted* ones
   - and bots
3. Re-render the list

- [x] Unit tests pass
- [ ] Windows parity

> Note: the old cache is cleared once, at launch.

| File | Lines | Status |
|---|---:|:---:|
| DiscordVoiceService.swift | 42 | ✅ |
| DiscordVoiceTests.swift | 118 | ✅ |

\`\`\`swift
func refresh() {
    members = guild.voiceMembers.filter { !$0.left }
}
\`\`\`

---

PR: https://github.com/wrr-studio/OpenBar/pull/370 and [the docs](https://example.com).`;

/** Notices and questions from scripts and agents (#410), for ?sessions&external. */
export function demoExternal(): import("./externalTypes").ExternalItem[] {
  const t = Date.now() / 1000;
  const item = (over: Partial<import("./externalTypes").ExternalItem>) => ({
    id: Math.random().toString(36).slice(2),
    kind: "notice" as const,
    source: "CI",
    text: "",
    private: false,
    level: "info" as const,
    options: [],
    yesNo: false,
    at: t,
    ...over,
  });
  return [
    item({
      kind: "question",
      source: "deploy.sh",
      title: "Release 2.4",
      text: "Migrate the production database?",
      project: "C:\\Users\\vors\\Projekty\\checkout-api",
      projectName: "checkout-api",
      options: ["yes", "no"],
      yesNo: true,
      at: t - 21,
      deadline: t + 279,
    }),
    item({
      kind: "question",
      source: "claude-code",
      text: "Which environment should I deploy to?",
      options: ["staging", "production", "cancel"],
      at: t - 8,
      deadline: t + 112,
    }),
    item({ source: "CI", title: "Build", text: "All 214 tests passed in 3m 12s", level: "success", at: t - 30 }),
    item({ source: "backup", text: "Snapshot upload failed: disk full", level: "error", at: t - 240 }),
  ];
}
