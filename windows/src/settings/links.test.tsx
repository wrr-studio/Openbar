// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

/// <reference types="node" />

// The ways into Settings from elsewhere in the app (#615): each lands on a
// page there is, on a group that page has. Read from the code itself, so a
// group renamed on either side fails here.

import { readFileSync } from "node:fs";
import type { JSX } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { ApprovalsSettings } from "./ApprovalsSettings";
import { ContentSettings } from "./ContentSettings";
import { PhoneSettings } from "./PhoneSettings";
import { SessionsSettings } from "./SessionsSettings";

const PAGES: Record<string, () => JSX.Element> = {
  sessions: SessionsSettings,
  approvals: ApprovalsSettings,
  phone: PhoneSettings,
  content: ContentSettings,
};

const source = (path: string) => readFileSync(new URL(`../../${path}`, import.meta.url), "utf8");
/** The page and group each call in a file asks for, in order. */
function linksIn(path: string): string[] {
  return [...source(path).matchAll(/(?:openSettings\(|open_section\(&?app, )"([a-z]+)", "([a-z]+)"\)/g)].map(
    ([, page, section]) => `${page}/${section}`,
  );
}
/** The groups a page has a name for. */
function sections(page: string): string[] {
  const Page = PAGES[page];
  return [...renderToStaticMarkup(<Page />).matchAll(/data-section="([a-z]+)"/g)].map((m) => m[1]);
}

const LINKS: [from: string, links: string[]][] = [
  ["src/sessions/PermissionCard.tsx", ["approvals/rules"]],
  ["src/sessions/VoiceReply.tsx", ["sessions/voice"]],
  ["src-tauri/src/tray.rs", ["sessions/placement"]],
  ["src-tauri/src/hosts/jetbrains.rs", ["sessions/jetbrains"]],
];

describe("links into Settings", () => {
  it.each(LINKS)("%s opens the page and group it is about", (path, links) => {
    expect(linksIn(path)).toEqual(links);
    for (const link of links) {
      const [page, section] = link.split("/") as [string, string];
      expect(sections(page), link).toContain(section);
    }
  });

  it("name each group of a page once, in letters the app passes on", () => {
    for (const page of ["sessions", "approvals", "phone"]) {
      const all = sections(page);
      expect(new Set(all).size, page).toBe(all.length);
    }
    expect(sections("sessions")).toEqual([
      "placement",
      "list",
      "sounds",
      "reminders",
      "folders",
      "quiet",
      "going",
      "voice",
      "accounts",
      "codex",
      "desktop",
      "agents",
      "editors",
      "jetbrains",
      "remote",
      "containers",
    ]);
    expect(sections("approvals")).toEqual(["rules", "auto", "always", "batch"]);
    expect(sections("phone")).toEqual(["when", "telegram", "discord"]);
  });

  it("still open Content › Sessions, which leads on to the page", () => {
    // A stored page or an older link may still ask for it.
    expect(sections("content")).toContain("sessions");
  });
});
