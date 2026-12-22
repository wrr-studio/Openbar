// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";
import { moduleInfo } from "../modules";
import { useIsland } from "../store";
import { SectionTileFace } from "./SectionTileFace";
import { SectionsGallery } from "./Sections";

// A server render reads a store's first state; the gallery reads the live one.
vi.mock("../store", async (original) => {
  const actual = await original<typeof import("../store")>();
  const store = actual.useIsland;
  return {
    ...actual,
    useIsland: Object.assign(
      (select: (s: ReturnType<typeof store.getState>) => unknown) => select(store.getState()),
      store,
    ),
  };
});

const face = (classic: boolean, current: boolean, showLabels = false) =>
  renderToStaticMarkup(
    <SectionTileFace
      info={moduleInfo("agents")}
      name="AI Agents"
      showLabels={showLabels}
      classic={classic}
      current={current}
    />,
  );

describe("the open section's mark", () => {
  it("is a bar under the content in Edge Light, never the corner check", () => {
    for (const labels of [false, true]) {
      const html = face(false, true, labels);
      expect(html).toContain("n-tile-mark");
      expect(html).not.toContain("n-tile-check");
    }
  });

  it("stays the corner check in Classic", () => {
    const html = face(true, true);
    expect(html).toContain("n-tile-check");
    expect(html).not.toContain("n-tile-mark");
  });

  it("is absent from the other sections", () => {
    for (const classic of [false, true]) {
      const html = face(classic, false);
      expect(html).not.toContain("n-tile-mark");
      expect(html).not.toContain("n-tile-check");
    }
  });

  it("tells screen readers which tile is open", () => {
    for (const sectionTileStyle of ["glass", "classic"] as const) {
      useIsland.setState((s) => ({ selected: "music", settings: { ...s.settings, sectionTileStyle } }));
      const html = renderToStaticMarkup(<SectionsGallery width={440} height={330} />);
      const current = [...html.matchAll(/<button[^>]*aria-current="true"[^>]*>/g)].map((m) => m[0]);
      expect(current).toHaveLength(1);
      expect(current[0]).toContain(`aria-keyshortcuts="Control+Alt+${moduleInfo("music").shortcutKey.toUpperCase()}"`);
    }
  });
});
