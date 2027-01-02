// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// The options that moved to the Sessions, Approvals and Phone pages (#615)
// keep their keys: a settings.json written by Windows 1.15.0 or Linux 1.13.0
// (they store the same ones) reads back as it was, with nothing reset.

import { describe, expect, it } from "vitest";
import { DEFAULT_SESSION_PREFS, resolve, type SessionPrefs, type StoredPrefs } from "../shared/prefs";

/** Every option of Sessions as those versions store it, each set to something other than its default. */
const SAVED = {
  previews: true,
  keepAwakeWhileAgentsWork: true,
  continueAfterLimit: "ask",
  continueAfterLimitText: "go on",
  autoExpand: false,
  waitingSound: false,
  waitingSoundChoice: "windows:Ding",
  live: false,
  buddies: false,
  limits: false,
  agentGemini: false,
  agentCopilot: false,
  agentOpencode: false,
  agentCursor: false,
  agentPi: false,
  agentVibe: false,
  agentDevin: false,
  agentAntigravity: false,
  agentGrok: false,
  agentZcode: false,
  agentHermes: true,
  agentQwen: false,
  agentDroid: false,
  agentCline: false,
  agentKimi: false,
  agentKiro: false,
  agentOpenclaw: false,
  agentGoose: false,
  agentAider: false,
  agentAmp: false,
  agentDeepseek: false,
  agentCodebuddy: false,
  agentCommandcode: false,
  agentMinimax: false,
  agentMimo: false,
  agentOhmypi: false,
  agentQoder: false,
  agentKilo: false,
  agentTrae: false,
  agentTraecli: false,
  claudeDesktop: false,
  claudeCowork: true,
  voiceReplies: false,
  voiceLanguage: "pl",
  voiceSendOnStop: true,
  voiceShortcutEnabled: true,
  voiceShortcut: "Ctrl+Alt+B",
  remoteHostsEnabled: true,
  remoteHosts: ["build-box"],
  containersEnabled: true,
  containers: [{ folder: "/home/ada/api" }, { name: "db", setUp: "3f2a" }],
  wslEnabled: true,
  wslDistributions: [
    { name: "Ubuntu", setUp: true },
    { name: "Debian", user: "root" },
  ],
  claudeAccounts: [{ path: "/home/ada/.claude-work", name: "Work", manual: true }],
  progressStyle: "bar",
  contextUse: false,
  shortSummary: "ask",
  awayCard: false,
  awayMinutes: 30,
  remindPermission: true,
  remindQuestion: true,
  remindFinished: true,
  remindAfter: 10,
  remindEvery: 15,
  remindDuringDnd: true,
  quietFolders: [{ path: "/home/ada/old", mode: "hide" }],
  quietHours: true,
  quietFrom: "21:30",
  quietTo: "07:15",
  quietDays: [1, 2, 3],
  quietAsksThrough: false,
  quietFocus: true,
  autoRunClaude: false,
  autoRunCodex: false,
  alwaysProceedClaude: true,
  alwaysProceedCodex: true,
  alwaysProceedOpencode: true,
  alwaysProceedVibe: true,
  approvalRules: [
    {
      id: "mine",
      action: "allow",
      target: "command",
      pattern: "bun test",
      folder: "/home/ada/api",
      agents: [],
      on: true,
    },
  ],
  grouping: "agent",
  collapsedGroups: ["project:api"],
  placement: "both",
  trayOpensPanel: true,
  recentEnabled: false,
  recentDays: 30,
  recentHidden: ["claude:1"],
  recentClearedAt: 1_790_000_000,
  phoneEnabled: true,
  phoneAwayMinutes: 15,
  phoneSendAlways: true,
  phoneHideCode: true,
  phoneEvents: ["permission", "limit"],
  phoneFeed: false,
  phoneScreenshots: false,
  discordEnabled: true,
  discordHideCode: true,
  discordEvents: ["question"],
  discordFeed: false,
  discordScreenshots: false,
  awayChannels: [{ kind: "discord", enabled: false, events: ["finished"], hideCode: true }],
  soundPermission: "windows:Ding",
  soundQuestion: "none",
  soundFinished: "windows:Tada",
  soundError: "windows:Ding",
  soundLimit: "windows:Ding",
  soundStarted: "windows:Ding",
  soundVolume: 35,
  soundMutedUntil: 1_790_000_100,
} satisfies Partial<SessionPrefs>;

describe("settings saved before the pages moved (#615)", () => {
  it("read back with the same values", () => {
    const stored = JSON.parse(JSON.stringify({ sessions: SAVED })) as StoredPrefs;
    expect(resolve(stored).sessions).toMatchObject(SAVED);
  });

  it("cover every option there is, except the ones those versions didn't have", () => {
    const added = ["alwaysProceedGrok", "autoRunGrok"];
    expect(Object.keys(SAVED).concat(added).sort()).toEqual(Object.keys(DEFAULT_SESSION_PREFS).sort());
    for (const [key, value] of Object.entries(SAVED)) {
      expect(value, key).not.toEqual(DEFAULT_SESSION_PREFS[key as keyof SessionPrefs]);
    }
  });

  it("leave what was never touched on its default", () => {
    expect(resolve({ sessions: { live: false } }).sessions).toEqual({ ...DEFAULT_SESSION_PREFS, live: false });
  });
});
