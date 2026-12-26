// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// New session with a picture (#659). A screenshot's preview may be a window
// of its own, and the sessions may show in the island or in the tray's
// panel: the island is told, and opens the page where the sessions are. The
// panel asks for what is waiting for it each time it shows, since its page
// may only just have loaded.

import { emit, listen } from "@tauri-apps/api/event";
import { useIsland } from "../island/store";
import { bridge, inTauri } from "../shared/bridge";
import { usePlacement } from "./placement";
import { type NewStart, useSessions } from "./store";

const TOLD = "sessions-ui://compose";
const ASKED = "sessions-ui://compose-ask";
interface Told {
  to: "island" | "panel";
  start: NewStart;
}

/** Opens the New session page with the pictures and words, from any window. */
export async function composeWith(start: NewStart, here: "island" | "elsewhere") {
  if (here === "island" || !inTauri) openWith(start);
  else await emit(TOLD, { to: "island", start } satisfies Told);
}

let waiting: NewStart | null = null;

function openWith(start: NewStart) {
  if (usePlacement.getState().inIsland || !inTauri) {
    useIsland.getState().open("sessions");
    useSessions.getState().compose(start);
    return;
  }
  waiting = start;
  void bridge.sessionsPanel.show(null, true);
}

/** The island opens the page a preview's own window asks for, and hands the panel its part. */
export function followComposing() {
  if (!inTauri) return;
  void listen<Told>(TOLD, ({ payload }) => {
    if (payload.to === "island") openWith(payload.start);
  });
  void listen(ASKED, () => {
    if (!waiting) return;
    void emit(TOLD, { to: "panel", start: waiting } satisfies Told);
    waiting = null;
  });
}

/** The panel's side: `ask` as it shows. */
export function composeInPanel(): { ask(): void } {
  if (!inTauri) return { ask() {} };
  const listening = listen<Told>(TOLD, ({ payload }) => {
    if (payload.to === "panel") useSessions.getState().compose(payload.start);
  });
  return { ask: () => void listening.then(() => emit(ASKED)) };
}
