// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import { t, tf } from "../i18n";
import type { FestiveMode } from "./season";

/** The holiday look's own words (FestiveStrings.swift). */
export const festiveStrings = {
  get title() {
    return t("windows.festive.title");
  },
  get intro() {
    return t("windows.festive.intro");
  },
  get look() {
    return t("windows.festive.look");
  },
  get lookCaption() {
    return t("windows.festive.lookCaption");
  },
  get snow() {
    return t("windows.festive.snow");
  },
  get snowCaption() {
    return t("windows.festive.snowCaption");
  },
  get lights() {
    return t("windows.festive.lights");
  },
  get lightsCaption() {
    return t("windows.festive.lightsCaption");
  },
  get outfits() {
    return t("windows.festive.outfits");
  },
  get outfitsCaption() {
    return t("windows.festive.outfitsCaption");
  },
  get visits() {
    return t("windows.festive.visits");
  },
  get visitsCaption() {
    return t("windows.festive.visitsCaption");
  },
  get tryIt() {
    return t("windows.festive.tryIt");
  },
  get tryItCaption() {
    return t("windows.festive.tryItCaption");
  },
  get stillNote() {
    return t("windows.festive.stillNote");
  },
  get hide() {
    return t("windows.festive.hide");
  },
  get show() {
    return t("windows.festive.show");
  },
  get greeting() {
    return t("windows.festive.greeting");
  },
  get greetingDetail() {
    return t("windows.festive.greetingDetail");
  },
  get happyNewYear() {
    return t("windows.festive.happyNewYear");
  },
  mode(mode: FestiveMode) {
    if (mode === "always") return t("windows.festive.always");
    return mode === "never" ? t("windows.festive.never") : t("windows.festive.inSeason");
  },
  snowmanTip: (count: number) => tf("windows.festive.snowmanTip", String(count)),
  newYearIn: (seconds: number) => tf("windows.festive.newYearIn", String(seconds)),
};
