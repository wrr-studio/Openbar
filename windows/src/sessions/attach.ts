// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// A picture put in a session's reply box, with the marks drawn on it kept
// apart (#659), so it can be drawn on again before it is sent.

import { t } from "../i18n";
import type { Mark } from "../screenshot-preview/marks";
import { bridge } from "../shared/bridge";
import { IMAGE_LIMIT } from "./paste";
import { useSessions } from "./store";

/** The attachments' refusals come in English from the backend. */
export function attachProblem(error: unknown): string {
  const text = error instanceof Error ? error.message : String(error);
  if (text === "Image must be smaller than 20 MB") return t("windows.sessions.imageMustBeSmallerThan20MB");
  return text.startsWith("Cannot save") || text === "Invalid image" || text === "Unsupported image"
    ? t("windows.sessions.cannotAttachImage")
    : text;
}

/** Adds the picture to the reply, or puts it in `instead`'s place; the reason when it can't. */
export async function attachPicture(
  session: string,
  image: string,
  drawn: { source: string; marks: Mark[] },
  instead?: string,
): Promise<string | null> {
  const full = () => !instead && (useSessions.getState().attachments[session]?.length ?? 0) >= IMAGE_LIMIT;
  if (full()) return t("windows.sessions.upTo5ImagesPerMessage");
  try {
    const kept = await bridge.sessions.attachImage(image);
    if (!kept) return t("windows.sessions.cannotAttachImage");
    if (full()) return t("windows.sessions.upTo5ImagesPerMessage");
    const next = { ...kept, drawn };
    if (instead) useSessions.getState().replaceAttachment(session, instead, next);
    else useSessions.getState().addAttachments(session, [next]);
    return null;
  } catch (error) {
    return attachProblem(error);
  }
}
