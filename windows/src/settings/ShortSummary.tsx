// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Settings › Sessions › Short summary (#658), as SessionSentenceSettings.swift
// on the Mac: Off, When there is one, or Ask the agent, which adds a request
// for a last line to each prompt. Previews off, there is nothing to read.

import { t, tf, useLocale } from "../i18n";
import type { SessionPrefs, ShortSummary } from "../shared/prefs";
import { Select } from "./Select";
import { SubRow } from "./ui";

export function ShortSummaryRow({
  prefs,
  set,
}: {
  prefs: SessionPrefs;
  set: <K extends keyof SessionPrefs>(key: K, value: SessionPrefs[K]) => void;
}) {
  useLocale();
  const title = t("windows.settings.sessions.shortSummary");
  return (
    <SubRow
      title={title}
      caption={
        !prefs.previews
          ? tf("windows.settings.sessions.shortSummaryPreviews", t("notchClaudeSessions.contentPreview"))
          : prefs.shortSummary === "ask"
            ? t("windows.settings.sessions.shortSummaryAskCaption")
            : t("windows.settings.sessions.shortSummaryCaption")
      }
    >
      <Select<ShortSummary>
        label={title}
        value={prefs.shortSummary}
        disabled={!prefs.previews}
        options={[
          { value: "off", label: t("windows.settings.sessions.continueAfterLimitOff") },
          { value: "found", label: t("windows.settings.sessions.shortSummaryFound") },
          { value: "ask", label: t("windows.settings.sessions.shortSummaryAsk") },
        ]}
        onChange={(v) => set("shortSummary", v)}
      />
    </SubRow>
  );
}
