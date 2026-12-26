// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Several screenshots in one message (#659): while a preview asks which
// session its picture goes to, another capture sets it aside, with its marks,
// words and session, and the next preview goes on from there. Called off, the
// first one is back as it was. The backend carries what was set aside, since
// the next preview may open in another window.

import { drawMarks, type Mark } from "./marks";

/** A picture of the message being written, already kept for the agent to read. */
export interface Kept {
  path: string;
  /** A small copy for the row under the picture. */
  thumb: string;
}

export interface Draft {
  pictures: Kept[];
  words: string;
  /** The session picked, which the next picture doesn't change; null when none was. */
  pick: string | null;
  /** The marks on the preview's own picture, when it goes on with itself. */
  marks?: Mark[];
}

/** Told whether a new preview took over; brings this one back if not. */
export type Aside = (taken: boolean) => Promise<void>;

let waiting: (() => Promise<Aside | null>) | null = null;

/** The preview being sent says how it steps aside; the returned function forgets it. */
export function onAside(step: () => Promise<Aside | null>): () => void {
  waiting = step;
  return () => {
    if (waiting === step) waiting = null;
  };
}

/** Sets aside what is being sent, before another capture; null when nothing is. */
export async function setAside(): Promise<Aside | null> {
  try {
    return (await waiting?.()) ?? null;
  } catch {
    return null;
  }
}

/** A small copy of a picture with its marks, its proportions kept. */
export function thumbOf(image: HTMLImageElement, marks: Mark[], height = 88): string {
  const size = { width: image.naturalWidth, height: image.naturalHeight };
  const scale = Math.min(1, height / Math.max(1, size.height), (height * 4) / Math.max(1, size.width));
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.round(size.width * scale));
  canvas.height = Math.max(1, Math.round(size.height * scale));
  const ctx = canvas.getContext("2d");
  if (!ctx) return "";
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(image, 0, 0, canvas.width, canvas.height);
  ctx.scale(canvas.width / size.width, canvas.height / size.height);
  drawMarks(ctx, marks, size);
  return canvas.toDataURL("image/png");
}
