// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Discord's old webhook (#214), which only tells. Discord's bot (#497,
// BotChannel.tsx) took its place: one set up before keeps working and shows
// here with Remove, but a new one can't be added, and while the bot is linked
// it stays quiet. The same as the Mac's AwayChannelsSettings.swift; its
// address lives in the system's credential store through phone/ in Rust,
// never in the prefs.

import { Webhook } from "lucide-react";
import { invoke } from "@tauri-apps/api/core";
import { useEffect, useState } from "react";
import { t, tf, useLocale } from "../i18n";
import { inTauri } from "../shared/bridge";
import { AWAY_KINDS, type AwayChannel, type AwayKind } from "../shared/prefs";
import { AwayEventPicker, GUIDE, open } from "./awayShared";
import { useSettings } from "./state";
import { Button, Expander, Status, SubRow, Toggle } from "./ui";
import { channelStateText } from "./agentPages";

export interface AwayChannelStatus {
  kind: AwayKind;
  hasSecret: boolean;
  problem: string | null;
  busy: boolean;
  /** Its bot took over (Discord's, on, linked and able to send): the webhook stays quiet. */
  held?: boolean;
}

export interface AwayStatus {
  channels: AwayChannelStatus[];
}

export const KIND_TITLES: Record<AwayKind, string> = {
  discord: "Discord",
};

export function hintText(kind: AwayKind): string {
  switch (kind) {
    case "discord":
      return t("windows.settings.sessions.awayHintDiscord");
  }
}

export function incompleteText(kind: AwayKind): string {
  switch (kind) {
    case "discord":
      return t("windows.settings.sessions.awayIncompleteDiscord");
  }
}

/** A problem code from the app (phone/channels.rs) in the user's words; anything else as it came. */
export function problemText(kind: AwayKind, problem: string): string {
  switch (problem) {
    case "incomplete":
      return incompleteText(kind);
    case "failed":
      return tf("windows.settings.sessions.awayFailed", KIND_TITLES[kind]);
    case "storeFailed":
      return t("windows.settings.sessions.awayStoreFailed");
    case "noKeyring":
      return t("windows.settings.sessions.awayNoKeyring");
    default:
      return problem;
  }
}

const EMPTY: AwayStatus = {
  channels: AWAY_KINDS.map((kind) => ({
    kind,
    hasSecret: false,
    problem: null,
    busy: false,
  })),
};

export function AwayChannels() {
  useLocale();
  const channels = useSettings((s) => s.prefs.sessions.awayChannels);
  const set = useSettings((s) => s.sessions);
  const [status, setStatus] = useState<AwayStatus>(EMPTY);

  useEffect(() => {
    if (!inTauri) return;
    let off: (() => void) | undefined;
    let gone = false;
    void invoke<AwayStatus>("away_status").then((s) => !gone && setStatus(s));
    void import("@tauri-apps/api/event").then(({ listen }) =>
      listen<AwayStatus>("away://status", (e) => setStatus(e.payload)).then((f) => {
        if (gone) f();
        else off = f;
      }),
    );
    return () => {
      gone = true;
      off?.();
    };
  }, []);

  // The bot took the webhook's place: a webhook shows only once one was set up.
  if (channels.length === 0) return null;

  const change = (kind: AwayKind, next: Partial<AwayChannel>) =>
    set(
      "awayChannels",
      channels.map((c) => (c.kind === kind ? { ...c, ...next } : c)),
    );
  const remove = async (kind: AwayKind) => {
    if (inTauri) setStatus(await invoke<AwayStatus>("away_remove", { kind }));
    set(
      "awayChannels",
      channels.filter((c) => c.kind !== kind),
    );
  };
  const test = (kind: AwayKind) => void (inTauri ? invoke<AwayStatus>("away_test", { kind }).then(setStatus) : null);

  const on = channels.some((c) => c.enabled);
  return (
    <Expander
      icon={Webhook}
      title={t("windows.settings.sessions.awayChannelsTitle")}
      section="webhook"
      control={<Status tone={on ? "ok" : "off"}>{channelStateText(on ? "connected" : "off")}</Status>}
    >
      {channels.map((channel) => (
        <WebhookChannel
          key={channel.kind}
          channel={channel}
          live={status.channels.find((c) => c.kind === channel.kind)}
          onChange={(next) => change(channel.kind, next)}
          onRemove={() => void remove(channel.kind)}
          onTest={() => test(channel.kind)}
        />
      ))}
    </Expander>
  );
}

/** One webhook: its switch, whether the bot holds it, what it hears of, Don't send code, a test and Remove. */
export function WebhookChannel(props: {
  channel: AwayChannel;
  /** How it stands in the app; none until the app answers. */
  live?: AwayChannelStatus;
  onChange: (next: Partial<AwayChannel>) => void;
  onRemove: () => void;
  onTest: () => void;
}) {
  useLocale();
  const { channel, live } = props;
  const [removing, setRemoving] = useState(false);
  const title = KIND_TITLES[channel.kind];
  return (
    <div className="st-session-sounds">
      <SubRow title={title} caption={hintText(channel.kind)}>
        <Toggle label={title} checked={channel.enabled} onChange={(on) => props.onChange({ enabled: on })} />
      </SubRow>
      {live?.held ? (
        // Nothing comes twice: the bot speaks instead.
        <p className="st-card-caption">{t("windows.settings.sessions.awayWebhookReplaced")}</p>
      ) : null}
      {live && !live.hasSecret && inTauri ? (
        // Added, but its address isn't in the store (another computer's settings, a keyring that said no).
        <div className="st-error st-away-missing">{incompleteText(channel.kind)}</div>
      ) : null}
      {live?.problem ? <div className="st-error">{problemText(channel.kind, live.problem)}</div> : null}
      <AwayEventPicker
        events={channel.events}
        disabled={!channel.enabled}
        onChange={(events) => props.onChange({ events })}
      />
      <SubRow title={t("windows.settings.sessions.phoneHideCode")} disabled={!channel.enabled}>
        <Toggle
          label={t("windows.settings.sessions.phoneHideCode")}
          checked={channel.hideCode}
          disabled={!channel.enabled}
          onChange={(on) => props.onChange({ hideCode: on })}
        />
      </SubRow>
      {removing ? (
        <div
          className="st-confirm"
          role="alertdialog"
          aria-label={tf("windows.settings.sessions.awayRemoveTitle", title)}
        >
          <div className="st-card-title">{tf("windows.settings.sessions.awayRemoveTitle", title)}</div>
          <p className="st-card-caption">{t("windows.settings.sessions.awayRemoveMessage")}</p>
          <div className="st-confirm-buttons">
            <Button onClick={() => setRemoving(false)}>{t("windows.settings.sessions.remoteCancel")}</Button>
            <Button
              accent
              onClick={() => {
                setRemoving(false);
                props.onRemove();
              }}
            >
              {t("windows.settings.sessions.awayRemove")}
            </Button>
          </div>
        </div>
      ) : (
        <div className="st-row-actions">
          <Button busy={live?.busy} disabled={!channel.enabled || (inTauri && !live?.hasSecret)} onClick={props.onTest}>
            {t("windows.settings.sessions.phoneSendTest")}
          </Button>
          <Button onClick={() => setRemoving(true)}>{t("windows.settings.sessions.awayRemove")}</Button>
          <button type="button" className="st-link" onClick={() => void open(`${GUIDE}#${channel.kind}`)}>
            {t("windows.settings.sessions.phoneHowTo")}
          </button>
        </div>
      )}
    </div>
  );
}
