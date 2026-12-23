// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { renderToStaticMarkup } from "react-dom/server";
import { beforeEach, describe, expect, it, vi } from "vitest";

const env = { doNotTrack: false };
vi.mock("../shared/doNotTrack", () => ({ doNotTrack: () => env.doNotTrack }));

const { AboutSettings } = await import("./AboutSettings");

const SENDS = "Sends an anonymous ID";
const NOTHING = "DO_NOT_TRACK is set, so Openbar sends no usage stats.";

/** The usage stats switch, as drawn. */
function stats() {
  const html = renderToStaticMarkup(<AboutSettings />);
  const input = html.match(/<input[^>]*aria-label="Share anonymous usage stats"[^>]*>/)?.[0] ?? "";
  return { html, checked: / checked=""/.test(input), disabled: / disabled=""/.test(input) };
}

beforeEach(() => {
  env.doNotTrack = false;
});

describe("the usage stats switch (#542)", () => {
  it("is off and can't be turned on while DO_NOT_TRACK is set", () => {
    env.doNotTrack = true;
    const { html, checked, disabled } = stats();
    expect({ checked, disabled }).toEqual({ checked: false, disabled: true });
    expect(html).toContain(NOTHING);
    expect(html).not.toContain(SENDS);
  });

  it("shows the setting without it", () => {
    const { html, checked, disabled } = stats();
    expect({ checked, disabled }).toEqual({ checked: true, disabled: false });
    expect(html).toContain(SENDS);
    expect(html).not.toContain(NOTHING);
  });
});
