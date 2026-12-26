// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// The agent's pictures (#659): what the page asks for and what it can tell
// from their names and sizes. Which files count is the backend's to say
// (sessions/pictures.rs).

import { t } from "../i18n";
import { thumbOf } from "../screenshot-preview/aside";
import { bridge } from "../shared/bridge";
import type { Session, TurnPicture } from "./types";

export interface Shown extends TurnPicture {
  /** A data URL, or null when it can't be shown. */
  image: string | null;
  /** The file isn't the one the turn ended with. */
  changed: boolean;
}

/** Whether a session's page may have pictures: it rests, on this computer. */
export const mayHavePictures = (session: Session) =>
  !session.remote && (session.phase === "finished" || session.phase === "idle") && !!session.turnStarted;

async function read(sessionId: string, picture: TurnPicture): Promise<Shown> {
  const shown = await bridge.sessions.turnPicture(sessionId, picture.path).catch(() => null);
  return { ...picture, image: shown?.image ?? null, changed: !!shown?.changed };
}

const rest = (ms: number) => new Promise((done) => setTimeout(done, ms));
/** What was still being written as the turn ended is tried once more. */
const AGAIN = 1500;

/** The turn's pictures, all read before the first shows, so the page makes room for them once. */
export async function readPictures(sessionId: string, again = AGAIN): Promise<Shown[]> {
  const list = (await bridge.sessions.turnPictures(sessionId).catch(() => [])) ?? [];
  const pictures = await Promise.all(list.map((picture) => read(sessionId, picture)));
  if (!pictures.some((picture) => !picture.image) || !again) return pictures;
  await rest(again);
  return Promise.all(pictures.map((picture) => (picture.image ? picture : read(sessionId, picture))));
}

/** As a picture opens: whether its file has changed since it was read. The one shown stays. */
export async function checkPicture(sessionId: string, picture: Shown): Promise<Shown> {
  if (!picture.image) return read(sessionId, picture);
  const now = await read(sessionId, picture);
  return now.image === picture.image ? { ...picture, changed: now.changed } : { ...picture, changed: true };
}

export function loadImage(source: string): Promise<HTMLImageElement> {
  return new Promise((done, failed) => {
    const image = new Image();
    image.onload = () => done(image);
    image.onerror = () => failed(new Error(t("windows.sessions.cannotReadImage")));
    image.src = source;
  });
}

/** The turn's first picture, small and still, for its notice; undefined when there is none in time. */
export async function noticePicture(session: Session, within = 700): Promise<string | undefined> {
  if (!mayHavePictures(session)) return undefined;
  const first = async () => {
    const [shown] = await readPictures(session.id, 0);
    return shown?.image ? thumbOf(await loadImage(shown.image), [], 96) : undefined;
  };
  return Promise.race([first().catch(() => undefined), rest(within).then(() => undefined)]);
}

/** Formats that may move. A still one looks the same held still. */
export const mayMove = (image: string) => /^data:image\/(gif|webp)[;,]/.test(image);

const PARTS = /[^\p{L}\p{N}]+|(?<=\p{Ll})(?=\p{Lu})/u;
/** "home-before.png" is "before" and "home.png"; null for a name that says neither. */
function side(name: string): { side: "before" | "after"; rest: string } | null {
  const parts = name.split(PARTS).map((part) => part.toLowerCase());
  const at = parts.findIndex((part) => part === "before" || part === "after");
  if (at < 0) return null;
  return { side: parts[at] as "before" | "after", rest: parts.filter((_, i) => i !== at).join(" ") };
}

/** Two pictures of one size whose names say before and after: their places in the list. */
export function beforeAfter(
  pictures: { name: string; width: number; height: number }[],
): { before: number; after: number } | null {
  for (const [before, a] of pictures.entries()) {
    const from = side(a.name);
    if (from?.side !== "before" || !a.width) continue;
    const after = pictures.findIndex((b) => {
      const to = side(b.name);
      return to?.side === "after" && to.rest === from.rest && b.width === a.width && b.height === a.height;
    });
    if (after >= 0) return { before, after };
  }
  return null;
}
