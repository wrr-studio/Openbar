// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { EyeOff } from "lucide-react";
import { t, tf, useLocale } from "../i18n";
import { sessionsSwitchedOn } from "../sessions/placement";
import { openSettingsPage } from "./navigation";
import { useSettings } from "./state";
import { T } from "./strings";
import { Button, Group, Row } from "./ui";

/**
 * Over the Sessions, Approvals and Phone pages while sessions are switched
 * off (#615). Their switch stayed with their place in the island, under
 * Content, so the pages say so and lead there. The same as on the Mac.
 */
export function SessionsOff() {
  useLocale();
  const on = useSettings((s) => sessionsSwitchedOn(s.prefs.island));
  if (on) return null;
  return (
    <Group dense>
      <Row icon={EyeOff} title={tf("windows.settings.agentPages.showSessions", t("module.sessions"))}>
        <Button onClick={() => openSettingsPage("content", "sessions")}>{T.nav.content}</Button>
      </Row>
    </Group>
  );
}
