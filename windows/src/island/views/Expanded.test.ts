// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { expect, it } from "vitest";
import type { Geometry } from "../geometry";
import { sameExpandedProps } from "./Expanded";

const geometry = {} as Geometry;
const props = { geometry, size: { width: 400, height: 300 }, hasRow: true };

it("takes a new size of the same value for the same page", () => {
  expect(sameExpandedProps(props, { ...props, size: { width: 400, height: 300 } })).toBe(true);
});

it("draws the page again for any change to its layout", () => {
  for (const next of [
    { ...props, size: { width: 401, height: 300 } },
    { ...props, size: { width: 400, height: 299 } },
    { ...props, geometry: {} as Geometry },
    { ...props, hasRow: false },
    { ...props, contentHeightOverride: 200 },
  ]) {
    expect(sameExpandedProps(props, next)).toBe(false);
  }
});
