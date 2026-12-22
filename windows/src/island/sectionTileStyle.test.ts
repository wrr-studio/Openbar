// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { describe, expect, it } from "vitest";
import { resolve } from "../shared/prefs";

describe("section tile style preference", () => {
  it("defaults to Edge Light and keeps Classic", () => {
    expect(resolve({}).island.sectionTileStyle).toBe("glass");
    expect(resolve({ island: { sectionTileStyle: "classic" } }).island.sectionTileStyle).toBe("classic");
  });

  it("reads an unknown or mistyped style as the default", () => {
    expect(resolve({ island: { sectionTileStyle: "liquid" as never } }).island.sectionTileStyle).toBe("glass");
    expect(resolve({ island: { sectionTileStyle: 1 as never } }).island.sectionTileStyle).toBe("glass");
    expect(resolve({ island: { sectionTileStyle: null as never } }).island.sectionTileStyle).toBe("glass");
  });

  it("shows names and shortcuts only when switched on", () => {
    expect(resolve({}).island.showSectionTileLabels).toBe(false);
    expect(resolve({ island: { showSectionTileLabels: true } }).island.showSectionTileLabels).toBe(true);
    expect(resolve({ island: { showSectionTileLabels: "yes" as never } }).island.showSectionTileLabels).toBe(false);
  });
});
