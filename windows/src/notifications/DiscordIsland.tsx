// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The Discord island: a Discord message opened by the pointer on its banner.
// Laid out like the Music page, a large mark with who wrote and where beside
// it, then the message and a field to answer in. Hovering never takes the
// keyboard from the app in use; a click in the field does.

import { useLocale, t, tf } from "../i18n";

import { AppWindow, Inbox, LoaderCircle, Send, X } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { contentInsets, type Geometry, notificationPreviewSize } from "../island/geometry";
import type { Size } from "../island/motion";
import { type Notice, useIsland } from "../island/store";
import { measureContext } from "../island/views/Closed";
import { wrappedLines } from "../island/wrapText";
import { bridge } from "../shared/bridge";
import { clock, NotificationIcon } from "./NotificationPreview";
import { replyErrorText, useDiscordReply } from "./reply";
import { useNotifications } from "./store";

const FONT = "'Inter Variable', Inter, sans-serif";
const HEAD = 48;
const GAP = 12;
const BODY_LINE = 19;
const BODY_LINES = 6;
const IMAGE = 120;
const FIELD_LINE = 18;
const FIELD_LINES = 4;
/** The field's padding and border, above and below its lines. */
const FIELD_CHROME = 22;
/** What the field's row holds beside the text: padding, border, the gap and the send button. */
const FIELD_BESIDE = 12 + 6 + 2 + 8 + 28;
const STATUS_GAP = 6;
const STATUS_LINE = 14;

type Message = NonNullable<Notice["notification"]>;

/** Lines `text` takes with its own line breaks kept, at most `max`. */
function linesOf(font: string, text: string, width: number, max: number): number {
  const ctx = measureContext();
  ctx.font = `${font} ${FONT}`;
  let lines = 0;
  for (const line of text.split(/\r?\n/)) {
    lines += wrappedLines(ctx, line, Math.max(1, width), max);
    if (lines >= max) return max;
  }
  return lines;
}

export interface DiscordIslandLayout {
  size: Size;
  bodyHeight: number;
  fieldHeight: number;
  statusHeight: number;
}

/** Measured before it is drawn, so the island opens at the size its message needs. */
export function discordIslandLayout(message: Message, geometry: Geometry, draft = "", error = ""): DiscordIslandLayout {
  const fit = (guess: number): DiscordIslandLayout => {
    const { width } = notificationPreviewSize(geometry, guess);
    // Two pixels spare: the canvas and the page can round a line apart.
    const available = width - 2 * contentInsets(geometry, { width, height: guess }).horizontal - 2;
    const bodyHeight = message.body ? linesOf("400 13px", message.body, available, BODY_LINES) * BODY_LINE : 0;
    let fieldHeight = 0;
    let statusHeight = 0;
    let height = HEAD;
    if (bodyHeight) height += GAP + bodyHeight;
    if (message.image) height += GAP + IMAGE;
    if (message.discord?.canReply) {
      fieldHeight = linesOf("400 13px", draft, available - FIELD_BESIDE, FIELD_LINES) * FIELD_LINE + FIELD_CHROME;
      statusHeight = (error ? linesOf("400 11px", replyErrorText(error), available, 3) : 1) * STATUS_LINE;
      height += GAP + fieldHeight + STATUS_GAP + statusHeight;
    }
    return { size: notificationPreviewSize(geometry, height), bodyHeight, fieldHeight, statusHeight };
  };
  // The side insets follow the corners, and those the height: the second pass has the real one.
  return fit(fit(HEAD).size.height);
}

export function DiscordIsland(props: { notice: Notice; geometry: Geometry; size: Size }) {
  useLocale();
  const { notice, geometry, size } = props;
  const message = notice.notification!;
  const { name, place, canReply } = message.discord!;
  const count = useNotifications((s) => s.items.length);
  const error = useNotifications((s) => s.replyErrors[message.id] ?? "");
  const reply = useDiscordReply(message.id);
  const { draft, busy } = reply;
  const layout = discordIslandLayout(message, geometry, draft, error);
  const field = useRef<HTMLTextAreaElement>(null);
  const [focused, setFocused] = useState(false);
  /** A draft left from before keeps nothing open until the person goes back to it. */
  const [touched, setTouched] = useState(false);
  const tookKeyboard = useRef(false);

  const hold = busy ? "sending" : focused || (touched && draft.trim()) ? "writing" : null;
  useEffect(() => {
    if (useIsland.getState().notice?.id === notice.id) useIsland.getState().setReplyHold(hold);
  }, [hold, notice.id]);

  useEffect(
    () => () => {
      if (tookKeyboard.current && !useIsland.getState().expanded) void bridge.setFocusable(false, false);
    },
    [],
  );

  const takeKeyboard = async () => {
    if (busy || document.activeElement === field.current) return;
    tookKeyboard.current = true;
    await bridge.setFocusable(true, true);
    field.current?.focus({ preventScroll: true });
  };
  const send = async () => {
    if (await reply.send()) useIsland.getState().settleNotice(notice.id);
  };
  const open = async () => {
    const opened = await bridge.notifications.open(message.aumid).catch(() => false);
    if (opened) useIsland.getState().settleNotice(notice.id);
    else useIsland.getState().open("notifications");
  };
  const dismiss = () => {
    useIsland.getState().settleNotice(notice.id);
    void useNotifications.getState().dismiss(message.id);
  };

  return (
    <div
      className="nt-discord"
      role="group"
      aria-label={notice.title}
      style={{
        width: size.width,
        height: size.height,
        paddingTop: geometry.safeContentTop,
        paddingInline: contentInsets(geometry, size).horizontal,
        gap: GAP,
      }}
    >
      <div className="nt-discord-head" style={{ height: HEAD }}>
        <NotificationIcon src={notice.image} fallback={notice.imageFallback} />
        <div className="nt-discord-titles">
          <span className="nt-discord-name" title={name}>
            {name}
          </span>
          <span className="nt-discord-place" title={place}>
            {place ?? message.app}
          </span>
        </div>
        <div className="nt-discord-side">
          <span className="nt-time">{clock(message.time)}</span>
          <div className="nt-discord-actions">
            {count > 1 ? (
              <button
                type="button"
                className="nt-mini"
                aria-label={tf("windows.notifications.notificationsValue", count)}
                title={t("notchNotifications.title")}
                onClick={() => useIsland.getState().open("notifications")}
              >
                <Inbox size={13} />
              </button>
            ) : null}
            <button
              type="button"
              className="nt-mini"
              aria-label={t("notchNotifications.open")}
              title={t("notchNotifications.open")}
              onClick={() => void open()}
            >
              <AppWindow size={13} />
            </button>
            <button
              type="button"
              className="nt-mini"
              aria-label={t("notchNotifications.dismiss")}
              title={t("notchNotifications.dismiss")}
              onClick={dismiss}
            >
              <X size={13} />
            </button>
          </div>
        </div>
      </div>
      {message.body ? (
        <div className="nt-discord-body" style={{ height: layout.bodyHeight, lineHeight: `${BODY_LINE}px` }}>
          {message.body}
        </div>
      ) : null}
      {message.image ? (
        <img
          className="nt-discord-image"
          style={{ height: IMAGE }}
          src={message.image}
          alt={t("windows.notifications.discordImageAlt")}
        />
      ) : null}
      {canReply ? (
        <div className="nt-discord-reply" style={{ gap: STATUS_GAP }}>
          <div
            className="nt-discord-field"
            style={{ height: layout.fieldHeight }}
            onPointerDown={(event) => {
              if (!(event.target as Element).closest("button")) void takeKeyboard();
            }}
          >
            <textarea
              ref={field}
              value={draft}
              readOnly={busy}
              rows={1}
              style={{ lineHeight: `${FIELD_LINE}px` }}
              placeholder={tf("windows.notifications.replyTo", name)}
              aria-label={t("windows.notifications.writeReplyLabel")}
              onChange={(event) => reply.setDraft(event.target.value)}
              onFocus={() => {
                setFocused(true);
                setTouched(true);
              }}
              onBlur={() => {
                setFocused(false);
                // Another app took the keyboard: the next click in the field asks for it again.
                if (!document.hasFocus()) void bridge.setFocusable(false, false);
              }}
              onKeyDown={(event) => {
                if (event.nativeEvent.isComposing) return;
                if (event.key === "Escape") {
                  event.preventDefault();
                  useIsland.getState().settleNotice(notice.id);
                } else if (event.key === "Enter" && !event.shiftKey) {
                  event.preventDefault();
                  void send();
                }
              }}
            />
            <button
              type="button"
              className="nt-discord-send"
              disabled={!draft.trim() || busy}
              aria-busy={busy}
              aria-label={t("windows.notifications.sendReplyLabel")}
              title={t("windows.notifications.sendReplyLabel")}
              onClick={() => void send()}
            >
              {busy ? <LoaderCircle size={14} className="nt-discord-sending" /> : <Send size={14} />}
            </button>
          </div>
          <span
            className={`nt-discord-status${reply.failed ? " is-failed" : ""}`}
            role="status"
            style={{ height: layout.statusHeight, lineHeight: `${STATUS_LINE}px` }}
          >
            {reply.status}
          </span>
        </div>
      ) : null}
    </div>
  );
}
