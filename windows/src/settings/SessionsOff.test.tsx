// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// The Sessions section is switched off under Content, away from its options (#615).

import { renderToStaticMarkup } from "react-dom/server";
import { afterEach, describe, expect, it } from "vitest";
import { ApprovalsSettings } from "./ApprovalsSettings";
import { PhoneSettings } from "./PhoneSettings";
import { SessionsSettings } from "./SessionsSettings";
import { useSettings } from "./state";

const state = useSettings.getInitialState();
const saved = state.prefs;
afterEach(() => {
  state.prefs = saved;
});

describe("with sessions switched off", () => {
  it.each([
    ["Sessions", SessionsSettings],
    ["Approvals", ApprovalsSettings],
    ["Phone", PhoneSettings],
  ])("%s says where to switch them on and keeps its options", (_, Page) => {
    const notice = "Show “Sessions” on the Content page.";
    const on = renderToStaticMarkup(<Page />);
    expect(on).not.toContain(notice);

    state.prefs = { ...saved, island: { ...saved.island, hiddenModules: ["sessions"] } };
    const off = renderToStaticMarkup(<Page />);
    expect(off).toContain(notice);
    const groups = (html: string) => html.match(/data-section="[a-z]+"/g);
    expect(groups(off)).toEqual(groups(on));
  });
});
