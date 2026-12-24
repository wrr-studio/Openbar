// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { describe, expect, it } from "vitest";
import { HOOK_AGENTS } from "../sessions/types";
import { DEFAULT_SESSION_PREFS, type SessionPrefs } from "../shared/prefs";
import {
  AGENT_PREF,
  agentsOn,
  agentsSummary,
  channelState,
  channelStateText,
  foldersSummary,
  foundFirst,
  keepGoingSummary,
  listSummary,
  names,
  placementSummary,
  quietSummary,
  remindersSummary,
  rulesSummary,
  soundsSummary,
  whenSummary,
} from "./agentPages";

const prefs = (changes: Partial<SessionPrefs> = {}): SessionPrefs => ({ ...DEFAULT_SESSION_PREFS, ...changes });

describe("what a folded group says (#615)", () => {
  it("says how things stand on a fresh install", () => {
    expect(placementSummary(prefs())).toBe("Island");
    expect(listSummary(prefs())).toBe("One list · Recent sessions: 14 days");
    expect(soundsSummary(prefs())).toBe("Session sound volume: 100%");
    expect(remindersSummary(prefs())).toBe("Off");
    expect(foldersSummary(prefs())).toBe("None");
    expect(quietSummary(prefs())).toBeUndefined();
    expect(keepGoingSummary(prefs())).toBe("Continue after the limit resets: Off");
    expect(whenSummary(prefs())).toBe("5 min without input");
    expect(rulesSummary(prefs().approvalRules)).toBe("Off");
  });

  it("follows what was chosen", () => {
    expect(placementSummary(prefs({ placement: "tray" }))).toBe("Tray");
    expect(placementSummary(prefs({ placement: "both" }))).toBe("Both");
    expect(listSummary(prefs({ grouping: "project", recentEnabled: false }))).toBe("By project · Recent sessions: Off");
    expect(soundsSummary(prefs({ soundVolume: 40 }))).toBe("Session sound volume: 40%");
    expect(quietSummary(prefs({ quietHours: true, quietTo: "07:30" }))).toBe("22:00 to 07:30");
    expect(remindersSummary(prefs({ remindQuestion: true, remindAfter: 5, remindEvery: 0 }))).toContain("5 min");
    expect(keepGoingSummary(prefs({ keepAwakeWhileAgentsWork: true, continueAfterLimit: "ask" }))).toMatch(
      /^.+ · Continue after the limit resets: .+$/,
    );
    expect(whenSummary(prefs({ phoneSendAlways: true }))).not.toContain("5 min");
  });

  it("names folders by their last part, then how many more there are", () => {
    const quietFolders = ["C:\\work\\api\\", "/home/ada/web", "docs", "D:\\old"].map((path) => ({
      path,
      mode: "mute" as const,
    }));
    expect(foldersSummary(prefs({ quietFolders }))).toBe("api, web, docs +1");
    expect(names([])).toBe("None");
    expect(names(["a", "b", "c"])).toBe("a, b, c");
  });

  it("counts the rules that are on by what they do", () => {
    const [first, ...rest] = prefs().approvalRules;
    expect(rulesSummary([])).not.toBe("Off");
    expect(rulesSummary([{ ...first!, on: true, action: "deny" }, ...rest])).toBe("Deny 1");
    expect(
      rulesSummary([
        { ...first!, on: true, action: "deny" },
        { ...rest[0]!, on: true, action: "allow" },
        { ...rest[1]!, on: true, action: "allow" },
      ]),
    ).toBe("Allow 2 · Deny 1");
  });

  it("names the agents whose switch is on", () => {
    const pair = [
      ["claude", "autoRunClaude"],
      ["codex", "autoRunCodex"],
    ] as const;
    expect(agentsOn(prefs(), pair)).toBe("Claude Code, Codex");
    expect(agentsOn(prefs({ autoRunClaude: false }), pair)).toBe("Codex");
    expect(agentsOn(prefs({ autoRunClaude: false, autoRunCodex: false }), pair)).toBe("Off");
  });
});

describe("More agents (#615)", () => {
  it("has a switch for each agent and says how many are on", () => {
    expect(Object.keys(AGENT_PREF).sort()).toEqual([...HOOK_AGENTS].sort());
    const total = HOOK_AGENTS.length;
    expect(agentsSummary(prefs())).toBe(`${total - 1} of ${total} on`);
    expect(agentsSummary(prefs({ agentGemini: false, agentCursor: false }))).toBe(`${total - 3} of ${total} on`);
  });

  it("puts the agents found on this computer first, and loses none", () => {
    const { here, others } = foundFirst(new Set(["cursor", "gemini", "claude"]));
    expect(here).toEqual(HOOK_AGENTS.filter((a) => a === "cursor" || a === "gemini"));
    expect([...here, ...others].sort()).toEqual([...HOOK_AGENTS].sort());
    expect(foundFirst(new Set()).others).toEqual([...HOOK_AGENTS]);
  });
});

describe("a phone channel's state (#615)", () => {
  const none = { linked: null, linking: null, bot: null };
  it("is Off, Waiting for the code or Connected", () => {
    expect(channelState(null, true)).toBe("off");
    expect(channelState(none, true)).toBe("off");
    // A bot that is known but not being linked waits for nothing.
    expect(channelState({ ...none, bot: "openbar_bot" }, true)).toBe("off");
    expect(channelState({ ...none, bot: "openbar_bot", linking: { code: "1" } }, false)).toBe("waiting");
    expect(channelState({ ...none, bot: "openbar_bot", linked: "Ada" }, true)).toBe("connected");
    // Linked, with its switch off: nothing goes out.
    expect(channelState({ ...none, bot: "openbar_bot", linked: "Ada" }, false)).toBe("off");
  });

  it("says so in words", () => {
    expect((["off", "waiting", "connected"] as const).map(channelStateText)).toEqual([
      "Off",
      "Waiting for the code",
      "Connected",
    ]);
  });
});
