// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Settings › Approvals (#615): the rules, open, then what runs without the
// island, what always proceeds and what Allow all let through, each folded
// with a line that says how it stands.

import { t, useLocale } from "../i18n";
import { BatchApprovals } from "./BatchApprovals";
import { AlwaysProceed, AutoMode } from "./SessionAutoMode";
import { SessionRules } from "./SessionRules";
import { SessionsOff } from "./SessionsOff";
import { useSettings } from "./state";
import { Group, Page } from "./ui";

export function ApprovalsSettings() {
  useLocale();
  const prefs = useSettings((s) => s.prefs.sessions);
  const set = useSettings((s) => s.sessions);
  return (
    <Page title={t("windows.settings.agentPages.approvals")} lead={t("windows.settings.agentPages.approvalsLead")}>
      <SessionsOff />
      <Group dense>
        <SessionRules prefs={prefs} set={set} />
        <AutoMode prefs={prefs} set={set} />
        <AlwaysProceed prefs={prefs} set={set} />
        <BatchApprovals />
      </Group>
    </Page>
  );
}
