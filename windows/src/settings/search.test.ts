// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar contributors

import { describe, expect, it } from "vitest";
import { festiveStrings } from "../festive/strings";
import { t } from "../i18n";
import { CLAUDE_DESKTOP } from "../sessions/types";
import { searchSettings, type SettingsPageId } from "./search";
import { T } from "./strings";

const pages: { id: SettingsPageId; label: string }[] = [
  { id: "sessions", label: t("module.sessions") },
  { id: "approvals", label: t("windows.settings.agentPages.approvals") },
  { id: "phone", label: t("windows.settings.agentPages.phone") },
  { id: "layout", label: T.nav.layout },
  { id: "content", label: T.nav.content },
];

const titles = (query: string) => searchSettings(query, pages).map((result) => `${result.page}: ${result.title}`);

describe("settings search: section tile style", () => {
  it("finds the tile style by its name and by either style", () => {
    // "glass" is the style's earlier name, still found by search.
    for (const query of ["tile style", "glass", "classic"]) {
      expect(titles(query)[0]).toBe(`layout: ${T.layout.sectionTileStyle}`);
    }
    // Its name now, Edge Light, shares both words with the outline's caption.
    expect(titles("edge light")).toContain(`layout: ${T.layout.sectionTileStyle}`);
  });

  it("finds the section names switch on the Layout page, next to the style", () => {
    expect(titles("section names")).toEqual([`layout: ${T.content.showSectionTileLabels}`]);
    expect(titles("edge light")).toContain(`layout: ${T.content.showSectionTileLabels}`);
  });

  it("points a result at the title it reveals", () => {
    const [result] = searchSettings("tile style", pages);
    expect(result).toMatchObject({ page: "layout", target: T.layout.sectionTileStyle });
  });
});

/** The result for `title` among what `query` finds. */
const find = (query: string, title: string) => searchSettings(query, pages).find((r) => r.title === title);

describe("settings search: notifications away from the computer", () => {
  it("finds the Phone page by its old name, Telegram, BotFather, Discord, webhook and phone (#615)", () => {
    const title = t("windows.settings.sessions.phoneTitle");
    for (const query of [title, "Telegram", "botfather", "Discord", "webhook", "phone"]) {
      expect(find(query, title), query).toMatchObject({ page: "phone", expander: undefined });
    }
  });

  it("finds it by voice notes and the phone's commands (#497)", () => {
    const title = t("windows.settings.sessions.phoneTitle");
    for (const query of ["voice note", "/diff", "/mode", "/usage"]) {
      expect(find(query, title)?.page, query).toBe("phone");
    }
  });

  it("finds Telegram's card first by its name", () => {
    const title = t("windows.settings.sessions.phoneTelegramTitle");
    expect(titles("Telegram")[0]).toBe(`phone: ${title}`);
    expect(find("Telegram", title)?.target).toBe(title);
  });

  it("finds Discord's bot by Discord, bot, Developer Portal and Message Content Intent (#497)", () => {
    const title = t("windows.settings.sessions.phoneDiscordTitle");
    for (const query of ["Discord", "Discord bot", "bot", "Developer Portal", "message content intent", "token"]) {
      // It opens the bot's own card.
      expect(find(query, title), query).toMatchObject({ page: "phone", target: title });
    }
    // The bot comes first for its own name and its setup's.
    for (const query of ["Discord", "Developer Portal", "Message Content Intent"]) {
      expect(titles(query)[0], query).toBe(`phone: ${title}`);
    }
  });

  it("finds Screenshots on request by /screen and screenshot", () => {
    const title = t("windows.settings.sessions.phoneScreenshots");
    for (const query of ["/screen", "screenshot", "Telegram screenshot"]) {
      expect(find(query, title), query).toMatchObject({
        page: "phone",
        expander: t("windows.settings.sessions.phoneTelegramTitle"),
      });
    }
  });

  it("finds when to send by its old words", () => {
    const title = t("windows.settings.sessions.phoneWhenTitle");
    expect(find(title, title)?.page).toBe("phone");
    expect(find("whole time", t("windows.settings.sessions.phoneSendAlways"))).toBeUndefined();
    const always = t("windows.settings.sessions.phoneSendAlways");
    expect(find(always, always)).toMatchObject({ page: "phone", expander: title });
  });
});

describe("settings search: session sounds", () => {
  it("finds the sound packs row by sound, pack, ZIP and WAV", () => {
    const title = t("windows.settings.sessions.sounds.packs");
    for (const query of ["sound pack", "Sounds", "zip", "WAV"]) {
      expect(find(query, title), query).toMatchObject({
        page: "sessions",
        target: title,
        expander: t("windows.settings.sessions.sounds.title"),
      });
    }
  });
});

describe("settings search: keep awake while an agent works", () => {
  it("finds the switch by awake, sleep and agent (#443)", () => {
    const title = t("keepAwakeAutomation.agentWorkToggle");
    for (const query of ["awake", "sleep", "agent works"]) {
      expect(find(query, title), query).toMatchObject({
        page: "sessions",
        expander: t("windows.settings.agentPages.keepGoing"),
      });
    }
  });
});

describe("settings search: what moved out of Content › Sessions (#615)", () => {
  const where = t("windows.settings.agentPages.whereTitle");
  const list = t("windows.settings.agentPages.listTitle");
  const going = t("windows.settings.agentPages.keepGoing");
  const voice = t("windows.settings.sessions.voice");
  const S = T.sessions;

  it("finds each option by its own name, in its group on its page", () => {
    const moved: [title: string, page: SettingsPageId, expander?: string][] = [
      [t("windows.settings.sessions.placement"), "sessions", where],
      [t("windows.settings.sessions.trayOpensPanel"), "sessions", where],
      [S.live, "sessions", where],
      [S.autoExpand, "sessions", where],
      [S.grouping, "sessions", list],
      [S.recent, "sessions", list],
      [S.progressStyle, "sessions", list],
      [S.contextUse, "sessions", list],
      [S.limits, "sessions", list],
      [S.buddies, "sessions", list],
      [S.previews, "sessions", list],
      [S.awayCard, "sessions", list],
      [t("windows.settings.sessions.sounds.title"), "sessions"],
      [t("windows.settings.sessions.sounds.volume"), "sessions", t("windows.settings.sessions.sounds.title")],
      [t("windows.settings.sessions.sounds.restoreDefaults"), "sessions", t("windows.settings.sessions.sounds.title")],
      [S.reminders, "sessions"],
      [S.quietFolders, "sessions"],
      [S.quietHours, "sessions"],
      [t("windows.settings.sessions.continueAfterLimit"), "sessions", going],
      [voice, "sessions"],
      [t("windows.settings.sessions.voiceModel"), "sessions", voice],
      [t("windows.settings.sessions.voiceShortcut"), "sessions", voice],
      [t("windows.claudeAccounts.title"), "sessions"],
      [t("windows.settings.codex"), "sessions"],
      [t("windows.settings.sessions.moreAgents"), "sessions"],
      [S.bridge, "sessions"],
      [S.jetbrains, "sessions"],
      [t("windows.settings.sessions.remoteTitle"), "sessions"],
      [t("windows.settings.sessions.containersTitle"), "sessions"],
      [S.rules, "approvals"],
      [S.ruleNew, "approvals", S.rules],
      [S.autoMode, "approvals"],
      [S.alwaysProceed, "approvals"],
      [S.batchApprovals, "approvals"],
    ];
    for (const [title, page, expander] of moved) {
      expect(find(title, title), title).toMatchObject({ page, expander });
      // Its old place is gone: one result, not two.
      expect(
        searchSettings(title, pages).filter((r) => r.title === title),
        title,
      ).toHaveLength(1);
    }
  });

  it("finds limits, rules and voice by the plain words people type", () => {
    expect(titles("limits")).toContain(`sessions: ${S.limits}`);
    expect(titles("rules")[0]).toBe(`approvals: ${S.rules}`);
    expect(titles("voice")[0]).toBe(`sessions: ${voice}`);
    expect(titles("sounds")[0]).toBe(`sessions: ${t("windows.settings.sessions.sounds.title")}`);
    expect(titles("ssh")[0]).toBe(`sessions: ${t("windows.settings.sessions.remoteTitle")}`);
  });

  it("finds Claude Desktop only where it is installed, as its group shows", () => {
    expect(find("desktop", CLAUDE_DESKTOP)).toBeUndefined();
    for (const query of ["Claude Desktop", "Cowork"]) {
      const result = searchSettings(query, pages, true).find((r) => r.title === CLAUDE_DESKTOP);
      expect(result, query).toMatchObject({ page: "sessions", target: CLAUDE_DESKTOP, expander: undefined });
    }
  });

  it("finds an agent's switch by the agent's name", () => {
    for (const agent of ["Gemini", "Cursor", "Trae", "Qoder"]) {
      expect(find(agent, t("windows.settings.sessions.moreAgents"))?.page, agent).toBe("sessions");
    }
  });
});

describe("settings search: the holiday look", () => {
  it("finds its page by Christmas, snow, lights and Santa", () => {
    const festive: { id: SettingsPageId; label: string }[] = [{ id: "festive", label: festiveStrings.title }];
    const found = (query: string) => searchSettings(query, festive).map((result) => result.title);
    expect(found("christmas")).toContain(festiveStrings.look);
    expect(found("snow")).toContain(festiveStrings.snow);
    expect(found("lights")).toContain(festiveStrings.lights);
    expect(found("santa")).toContain(festiveStrings.outfits);
  });

  it("finds WSL only where Windows has a distribution", () => {
    expect(searchSettings("WSL", pages).some((r) => r.title === "WSL")).toBe(false);
    expect(searchSettings("WSL", pages, false, true)[0]).toMatchObject({ title: "WSL", page: "sessions" });
  });
});
