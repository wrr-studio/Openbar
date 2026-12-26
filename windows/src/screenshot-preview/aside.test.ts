// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { expect, it, vi } from "vitest";
import { type Aside, onAside, setAside } from "./aside";

// Another capture takes the message being written along, or none (#659).
it("sets aside only what is being sent, and never holds a capture back", async () => {
  expect(await setAside(), "nothing is being sent").toBeNull();
  const back = vi.fn<Aside>(async () => {});
  const forget = onAside(async () => back);
  expect(await setAside()).toBe(back);
  forget();
  expect(await setAside(), "the preview is closed").toBeNull();
  onAside(() => Promise.reject(new Error("the picture can't be kept")));
  expect(await setAside()).toBeNull();
});

it("a closing preview doesn't forget the one that took over", async () => {
  const next = vi.fn<Aside>(async () => {});
  const forgetFirst = onAside(async () => null);
  onAside(async () => next);
  forgetFirst();
  expect(await setAside()).toBe(next);
});
