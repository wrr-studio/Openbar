// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { invoke } from "@tauri-apps/api/core";
import { useEffect, useState } from "react";
import { inTauri } from "../shared/bridge";

/** Whether Claude Desktop is on this PC: its options, and the search result for them, show only then. */
export function useClaudeDesktop(): boolean {
  const [installed, setInstalled] = useState(!inTauri);
  useEffect(() => {
    if (!inTauri) return;
    void invoke<boolean>("sessions_claude_desktop_installed")
      .then(setInstalled)
      .catch(() => setInstalled(false));
  }, []);
  return installed;
}
