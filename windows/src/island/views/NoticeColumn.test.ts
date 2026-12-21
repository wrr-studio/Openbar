// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { describe, expect, it } from "vitest";
import { resolve } from "../../shared/prefs";
import { DEFAULT_SETTINGS, SIDE_NOTICES } from "../settings";
import type { Notice } from "../store";
import { noticeColumnText } from "./Closed";

const banner = (sender?: string, body?: string): Notice => ({
  id: "notification:7",
  kind: "systemNotification",
  title: sender ? `Discord · ${sender}` : "Discord",
  priority: 1,
  duration: 5,
  notification: { id: 7, app: "Discord", sender, body, aumid: "com.squirrel.Discord.Discord", time: 0 },
});

describe("noticeColumnText", () => {
  it("reads a banner's sender and the start of its message, without the app the icon shows", () => {
    expect(noticeColumnText(banner("Kacper", "  Map takes ages to load  "))).toEqual({
      title: "Kacper",
      detail: "Map takes ages to load",
    });
  });

  it("names the app when the banner hides its sender", () => {
    expect(noticeColumnText(banner(undefined, "New message"))).toEqual({ title: "Discord", detail: "New message" });
    expect(noticeColumnText(banner("   ", undefined))).toEqual({ title: "Discord", detail: "" });
  });

  it("keeps any other notice's own title and detail", () => {
    const track: Notice = {
      id: "t",
      kind: "track",
      title: "Canal St.",
      detail: "A$AP Rocky",
      priority: 0,
      duration: 3,
    };
    expect(noticeColumnText(track)).toEqual({ title: "Canal St.", detail: "A$AP Rocky" });
    expect(noticeColumnText({ ...track, detail: undefined })).toEqual({ title: "Canal St.", detail: "" });
  });
});

describe("sideNotices", () => {
  it("is compact by default, and settings.json holds only compact or card", () => {
    expect(DEFAULT_SETTINGS.sideNotices).toBe("compact");
    expect(SIDE_NOTICES).toEqual(["compact", "card"]);
    expect(resolve({ island: { sideNotices: "card" } } as never).island.sideNotices).toBe("card");
    expect(resolve({ island: { sideNotices: "banner" } } as never).island.sideNotices).toBe("compact");
    expect(resolve({ island: {} } as never).island.sideNotices).toBe("compact");
  });
});
