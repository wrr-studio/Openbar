// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Settings › Phone, notifications away from the computer (#214, #615): what
// leaves the PC and when messages go out, then a card per channel with its
// state. The two bots (Telegram's, with a token from BotFather and the
// one-time code that links the phone, and Discord's the same way, #497;
// BotChannel.tsx) open their setup under the one picked; a Discord webhook set
// up before the bot has its own. The same as the Mac's
// PhoneApprovalsSettings.swift and AwayChannelsSettings.swift; the bridges are
// phone/ in the Rust side.

import { Clock, type LucideIcon, MessagesSquare, Send, ShieldAlert } from "lucide-react";
import { t, tf, useLocale } from "../i18n";
import { AwayChannels } from "./AwayChannels";
import { GUIDE, open } from "./awayShared";
import { channelState, channelStateText, whenSummary } from "./agentPages";
import { BOT_PREFS, BotChannel, type BotKind, linkedText, problemText, useBotStatus } from "./BotChannel";
import { Select } from "./Select";
import { SessionsOff } from "./SessionsOff";
import { useSettings } from "./state";
import { Expander, Group, Page, Row, Status, SubRow, Toggle } from "./ui";

const AWAY_CHOICES = [1, 2, 5, 10, 15, 30];

/** When anything goes out, shared by the channels. */
function WhenToSend() {
  useLocale();
  const prefs = useSettings((s) => s.prefs.sessions);
  const set = useSettings((s) => s.sessions);
  return (
    <Expander
      icon={Clock}
      title={t("windows.settings.sessions.phoneWhenTitle")}
      state={whenSummary(prefs)}
      section="when"
    >
      <SubRow
        title={t("windows.settings.sessions.phoneAwayAfter")}
        caption={t("windows.settings.sessions.phoneAwayHint")}
      >
        <Select<string>
          label={t("windows.settings.sessions.phoneAwayAfter")}
          value={String(prefs.phoneAwayMinutes)}
          disabled={prefs.phoneSendAlways}
          options={AWAY_CHOICES.map((m) => ({
            value: String(m),
            label: tf("windows.settings.sessions.phoneMinutes", m),
          }))}
          onChange={(value) => set("phoneAwayMinutes", Number(value))}
        />
      </SubRow>
      <SubRow
        title={t("windows.settings.sessions.phoneSendAlways")}
        caption={t("windows.settings.sessions.phoneQuietHint")}
      >
        <Toggle
          label={t("windows.settings.sessions.phoneSendAlways")}
          checked={prefs.phoneSendAlways}
          onChange={(on) => set("phoneSendAlways", on)}
        />
      </SubRow>
    </Expander>
  );
}

/** One bot: its name and how it stands, with its setup or its choices inside. */
function BotCard({ channel, icon, title }: { channel: BotKind; icon: LucideIcon; title: string }) {
  useLocale();
  const enabled = useSettings((s) => s.prefs.sessions[BOT_PREFS[channel].enabled]);
  const [status, setStatus] = useBotStatus(channel);
  if (status && !status.supported) return null;
  const state = channelState(status, enabled);
  return (
    <Expander
      icon={icon}
      title={title}
      folded={
        status?.problem ? (
          <span className="st-error">{problemText(status.problem, channel)}</span>
        ) : status?.linked ? (
          linkedText(status, channel)
        ) : undefined
      }
      section={channel}
      // The app answers in a moment; until then the card says nothing about the state.
      control={
        status ? (
          <Status tone={status.problem || state === "waiting" ? "warn" : state === "connected" ? "ok" : "off"}>
            {channelStateText(state)}
          </Status>
        ) : undefined
      }
    >
      {status ? <BotChannel channel={channel} status={status} onStatus={setStatus} /> : null}
    </Expander>
  );
}

export function PhoneSettings() {
  useLocale();
  return (
    <Page
      title={t("windows.settings.agentPages.phone")}
      lead={
        <>
          {t("windows.settings.sessions.phoneCaption")}{" "}
          <button type="button" className="st-link" onClick={() => void open(GUIDE)}>
            {t("windows.settings.sessions.phoneHowTo")}
          </button>
        </>
      }
    >
      <SessionsOff />
      <Group dense>
        <Row
          icon={ShieldAlert}
          title={t("windows.settings.agentPages.whatLeaves")}
          caption={t("windows.settings.sessions.phonePrivacy")}
        />
        <WhenToSend />
        <BotCard channel="telegram" icon={Send} title={t("windows.settings.sessions.phoneTelegramTitle")} />
        <BotCard channel="discord" icon={MessagesSquare} title={t("windows.settings.sessions.phoneDiscordTitle")} />
        <AwayChannels />
      </Group>
    </Page>
  );
}
