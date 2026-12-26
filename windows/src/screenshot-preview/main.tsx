// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { initializeLocalization } from "../i18n/start";
import "@fontsource-variable/inter";
import { createRoot } from "react-dom/client";
import { applyPlacement } from "../sessions/placement";
import { readSharedState } from "../sessions/sharedState";
import { useSessions } from "../sessions/store";
import { loadPrefs, onPrefs, type Prefs } from "../shared/prefs";
import { Preview } from "./Preview";
import "./standalone.css";

const applyPrefs = (prefs: Prefs) => {
  applyPlacement(prefs);
  useSessions.setState({ prefs: prefs.sessions });
};
void loadPrefs().then(applyPrefs);
void onPrefs(applyPrefs);
readSharedState();

void initializeLocalization().then(() => {
  createRoot(document.getElementById("root")!).render(<Preview />);
});
