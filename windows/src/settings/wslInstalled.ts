// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { invoke } from "@tauri-apps/api/core";
import { useEffect, useState } from "react";
import type { WslDistribution } from "../sessions/wsl";
import { inTauri } from "../shared/bridge";

/** Whether Windows has a WSL distribution to add: the search finds the group only then. */
export function useWsl(): boolean {
  const [installed, setInstalled] = useState(false);
  useEffect(() => {
    if (!inTauri) return;
    void invoke<WslDistribution[]>("sessions_wsl_list")
      .then((list) => setInstalled(list.length > 0))
      .catch(() => setInstalled(false));
  }, []);
  return installed;
}
