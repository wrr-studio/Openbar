// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { invoke } from "@tauri-apps/api/core";
import { inTauri } from "./bridge";

let on = false;

/** Whether DO_NOT_TRACK keeps the usage ping off, whatever its switch says (#542). */
export const doNotTrack = () => on;

/** Asked once, before a window's first render: the app keeps the environment it was started with. */
export async function loadDoNotTrack(): Promise<void> {
  if (!inTauri) return;
  try {
    on = (await invoke<boolean>("stats_do_not_track")) === true;
  } catch {
    /* The switch shows the setting, as before. */
  }
}
