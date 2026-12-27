// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { createContext } from "react";
import type { Size } from "../motion";

/** The visible surface size, shared with compact content that follows its edges. */
export const DrawnSize = createContext<Size | null>(null);

/** A place inside the surface's frame, on the layout's grid, and the same place on the island's canvas (`at`). */
export type DrawnPlace = { x: number; y: number; at: { x: number; y: number } };

/** Where the surface draws a shape of a given size inside its frame, so compact content moves with the outline. */
export const DrawnOffset = createContext<((size: Size) => DrawnPlace) | null>(null);

/** Where a closed island of a given size rests on that canvas, whatever moves at the moment. */
export const RestPlace = createContext<((size: Size) => { left: number; top: number }) | null>(null);
