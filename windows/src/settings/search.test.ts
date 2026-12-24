// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar contributors

import { describe, expect, it } from "vitest";
import { festiveStrings } from "../festive/strings";
import { t } from "../i18n";
import { searchSettings, type SettingsPageId } from "./search";
import { T } from "./strings";

const pages: { id: SettingsPageId; label: string }[] = [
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

describe("settings search: notifications away from the computer", () => {
  it("finds the section by Telegram, BotFather, Discord, webhook and phone", () => {
    const title = t("windows.settings.sessions.phoneTitle");
    for (const query of ["Telegram", "botfather", "Discord", "webhook", "phone"]) {
      const hit = searchSettings(query, pages).find((r) => r.title === title);
      expect(hit, query).toBeDefined();
      expect(hit?.page, query).toBe("content");
      // It opens the Sessions part of Content and lands on the section's own title.
      expect(hit?.target, query).toBe(title);
      expect(hit?.expander, query).toBe(t("module.sessions"));
    }
  });

  it("finds the section by voice notes and the phone's commands (#497)", () => {
    const title = t("windows.settings.sessions.phoneTitle");
    for (const query of ["voice note", "/diff", "/mode", "/usage"]) {
      const hit = searchSettings(query, pages).find((r) => r.title === title);
      expect(hit, query).toBeDefined();
      expect(hit?.page, query).toBe("content");
      expect(hit?.expander, query).toBe(t("module.sessions"));
    }
  });

  it("finds Discord's bot by Discord, bot, Developer Portal and Message Content Intent (#497)", () => {
    const title = t("windows.settings.sessions.phoneDiscordTitle");
    for (const query of ["Discord", "Discord bot", "bot", "Developer Portal", "message content intent", "token"]) {
      const hit = searchSettings(query, pages).find((r) => r.title === title);
      expect(hit, query).toBeDefined();
      expect(hit?.page, query).toBe("content");
      // It opens the Sessions part of Content and lands on the bot's own heading.
      expect(hit?.target, query).toBe(title);
      expect(hit?.expander, query).toBe(t("module.sessions"));
    }
    // The bot comes first for its own name and its setup's.
    for (const query of ["Discord", "Developer Portal", "Message Content Intent"]) {
      expect(titles(query)[0], query).toBe(`content: ${title}`);
    }
  });

  it("finds Screenshots on request by /screen and screenshot", () => {
    const title = t("windows.settings.sessions.phoneScreenshots");
    for (const query of ["/screen", "screenshot", "Telegram screenshot"]) {
      const hit = searchSettings(query, pages).find((r) => r.title === title);
      expect(hit, query).toBeDefined();
      expect(hit?.page, query).toBe("content");
      expect(hit?.expander, query).toBe(t("module.sessions"));
    }
  });
});

describe("settings search: session sounds", () => {
  it("finds the sound packs row by sound, pack, ZIP and WAV", () => {
    const title = t("windows.settings.sessions.sounds.packs");
    for (const query of ["sound pack", "Sounds", "zip", "WAV"]) {
      const hit = searchSettings(query, pages).find((r) => r.title === title);
      expect(hit, query).toBeDefined();
      expect(hit?.page, query).toBe("content");
      expect(hit?.target, query).toBe(title);
      expect(hit?.expander, query).toBe(t("module.sessions"));
    }
  });
});

describe("settings search: keep awake while an agent works", () => {
  it("finds the Sessions switch by awake, sleep and agent (#443)", () => {
    const title = t("keepAwakeAutomation.agentWorkToggle");
    for (const query of ["awake", "sleep", "agent works"]) {
      const hit = searchSettings(query, pages).find((r) => r.title === title);
      expect(hit, query).toBeDefined();
      expect(hit?.page, query).toBe("content");
      expect(hit?.expander, query).toBe(t("module.sessions"));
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
});
