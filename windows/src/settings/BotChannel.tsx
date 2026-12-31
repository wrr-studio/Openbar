// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// One bot's card in Settings › Phone, opened: Telegram's (#214) or Discord's
// (#497). How to set the bot up, its token, the code that links a chat, and
// once linked its switch, what it tells of, its feed, screenshots and Don't
// send code. The same as the Mac's PhoneChannelSection in
// PhoneApprovalsSettings.swift; the bridges are phone/ in the Rust side, one
// per channel.

import { invoke } from "@tauri-apps/api/core";
import { useEffect, useRef, useState } from "react";
import { t, tf, useLocale } from "../i18n";
import { inTauri } from "../shared/bridge";
import type { SessionPrefs } from "../shared/prefs";
import { AwayEventPicker, GUIDE, open } from "./awayShared";
import { useSettings } from "./state";
import { Button, SubRow, Toggle } from "./ui";

/** The bots, as the app's phone commands name them. */
export type BotKind = "telegram" | "discord";

export interface PhoneStatus {
  supported: boolean;
  bot: string | null;
  linked: string | null;
  linking: { code: string; link: string; expires: number; qr?: string } | null;
  problem: string | null;
  checking: boolean;
  /** Each session gets its own thread: Telegram's Threaded Mode, or a Discord server's channel (not a DM). */
  threads?: boolean;
  /** Discord: the link that adds the bot to a server, once its token is known. */
  invite?: string;
  /** Discord: the people on the linked channel's server, the bot left out. */
  members?: number;
}

export const DEVELOPER_PORTAL = "https://discord.com/developers/applications";
const BOT_FATHER = "https://t.me/BotFather";

/** Each bot's own choices under `sessions`; when anything goes out is shared. */
export const BOT_PREFS = {
  telegram: {
    enabled: "phoneEnabled",
    hideCode: "phoneHideCode",
    events: "phoneEvents",
    feed: "phoneFeed",
    screenshots: "phoneScreenshots",
  },
  discord: {
    enabled: "discordEnabled",
    hideCode: "discordHideCode",
    events: "discordEvents",
    feed: "discordFeed",
    screenshots: "discordScreenshots",
  },
} as const satisfies Record<BotKind, Record<string, keyof SessionPrefs>>;

/** What the app sends when a bot's status changes (Channel::status_event in channel.rs). */
const STATUS_EVENT: Record<BotKind, string> = {
  telegram: "phone://status",
  discord: "discord://status",
};

/** Outside the app (designing in a browser), a stand-in that walks through the steps. */
export const DEMO: PhoneStatus = {
  supported: true,
  bot: null,
  linked: null,
  linking: null,
  problem: null,
  checking: false,
  threads: false,
};
const DEMO_CODE = "K7PX2MQA";
const DEMO_INVITE =
  "https://discord.com/oauth2/authorize?client_id=1311111111111110999&scope=bot%20applications.commands&permissions=377957239872";

/** The stand-in's next step for a command, as the app would answer it. */
export function demoStep(channel: BotKind, command: string, status: PhoneStatus): PhoneStatus {
  const discord = channel === "discord";
  switch (command) {
    case "phone_use_token":
      // Telegram goes straight to its code; Discord first asks for the bot to be added to a server.
      return discord
        ? { ...DEMO, bot: "Openbar", invite: DEMO_INVITE }
        : {
            ...DEMO,
            bot: "openbar_bot",
            linking: { code: DEMO_CODE, link: `https://t.me/openbar_bot?start=${DEMO_CODE}`, expires: 0 },
          };
    case "phone_start_link":
      return {
        ...status,
        problem: null,
        linking: {
          code: DEMO_CODE,
          link: discord ? DEMO_INVITE : `https://t.me/${status.bot ?? "openbar_bot"}?start=${DEMO_CODE}`,
          expires: 0,
        },
      };
    case "phone_cancel_link":
      return { ...status, linking: null };
    case "phone_unlink":
      return DEMO;
    default:
      return status;
  }
}

/** A bot's status from the app, kept up to date; null until it answers. */
export function useBotStatus(channel: BotKind) {
  const [status, setStatus] = useState<PhoneStatus | null>(inTauri ? null : DEMO);
  useEffect(() => {
    if (!inTauri) return;
    let off: (() => void) | undefined;
    let gone = false;
    void invoke<PhoneStatus>("phone_status", { channel }).then((s) => !gone && setStatus(s));
    void import("@tauri-apps/api/event").then(({ listen }) =>
      listen<PhoneStatus>(STATUS_EVENT[channel], (e) => setStatus(e.payload)).then((f) => {
        if (gone) f();
        else off = f;
      }),
    );
    return () => {
      gone = true;
      off?.();
    };
  }, [channel]);
  return [status, setStatus] as const;
}

/** How often the bot is asked about Threaded Mode while the hint is on screen (#688). */
export const THREADS_CHECK_EVERY_MS = 5000;
/** Timer and focus return close together don't ask twice within this gap. */
export const THREADS_CHECK_MIN_GAP_MS = 3000;

/** True only while Telegram's "turn Threaded Mode on" hint is showing (#688). */
export function threadsHintShown(channel: BotKind, status: Pick<PhoneStatus, "linked" | "threads">): boolean {
  return channel === "telegram" && !!status.linked && !status.threads;
}

export interface ThreadsPoller {
  tick(): void;
  focus(): void;
  stop(): void;
}

/**
 * One scheduler for Settings › Phone's Threaded Mode check (#688): `stop`
 * silences it for good (when the hint goes or the page closes), a check still
 * in flight isn't doubled, and `minGapMs` keeps a focus return from landing
 * right on top of a timer ask. Pure of timers and DOM so tests drive it.
 */
export function createThreadsPoller(
  ask: () => Promise<unknown> | void,
  now: () => number = () => Date.now(),
  minGapMs = THREADS_CHECK_MIN_GAP_MS,
): ThreadsPoller {
  let stopped = false;
  let busy = false;
  let last = Number.NEGATIVE_INFINITY;
  const run = () => {
    if (stopped || busy) return;
    const at = now();
    if (at - last < minGapMs) return;
    last = at;
    busy = true;
    const settle = () => {
      busy = false;
    };
    try {
      Promise.resolve(ask()).then(settle, settle);
    } catch {
      settle();
    }
  };
  return {
    tick: run,
    focus: run,
    stop: () => {
      stopped = true;
    },
  };
}

/** A problem code from the app (phone/bridge.rs) in the user's words, in the channel's own where they differ. */
export function problemText(problem: string, channel: BotKind = "telegram"): string {
  const discord = channel === "discord";
  switch (problem) {
    case "invalidToken":
      return discord
        ? t("windows.settings.sessions.phoneDiscordProblemInvalidToken")
        : t("windows.settings.sessions.phoneProblemInvalidToken");
    case "credentialFailed":
      return t("windows.settings.sessions.phoneProblemCredentialFailed");
    case "offline":
      return discord
        ? t("windows.settings.sessions.phoneDiscordProblemOffline")
        : t("windows.settings.sessions.phoneProblemOffline");
    case "conflict":
      return t("windows.settings.sessions.phoneProblemConflict");
    case "revoked":
      return discord
        ? t("windows.settings.sessions.phoneDiscordProblemRevoked")
        : t("windows.settings.sessions.phoneProblemRevoked");
    case "codeExpired":
      return t("windows.settings.sessions.phoneProblemCodeExpired");
    case "tooManyTries":
      return t("windows.settings.sessions.phoneProblemTooManyTries");
    case "tokenUnreadable":
      return t("windows.settings.sessions.phoneProblemTokenUnreadable");
    case "blocked":
      return discord
        ? t("windows.settings.sessions.phoneDiscordProblemBlocked")
        : t("windows.settings.sessions.phoneProblemBlocked");
    case "intentOff":
      return t("windows.settings.sessions.phoneProblemIntentOff");
    case "missingAccess":
      return t("windows.settings.sessions.phoneProblemMissingAccess");
    case "sharedChannel":
      return t("windows.settings.sessions.phoneProblemSharedChannel");
    default:
      return tf("windows.settings.sessions.phoneProblemUnknown", problem);
  }
}

/** "Linked to Ada through @openbar_bot." */
export function linkedText(status: Pick<PhoneStatus, "linked" | "bot">, channel: BotKind): string {
  return tf(
    channel === "discord" ? "windows.settings.sessions.phoneDiscordLinked" : "windows.settings.sessions.phoneLinked",
    status.linked ?? "",
    status.bot ?? "bot",
  );
}

/** The words that differ between the bots. */
function words(discord: boolean) {
  return discord
    ? {
        title: t("windows.settings.sessions.phoneDiscordTitle"),
        hint: t("windows.settings.sessions.phoneDiscordHint"),
        step1: t("windows.settings.sessions.phoneDiscordStep1"),
        step2: t("windows.settings.sessions.phoneDiscordStep2"),
        enable: t("windows.settings.sessions.phoneDiscordEnable"),
        link: t("windows.settings.sessions.phoneDiscordLink"),
        unlinkTitle: t("windows.settings.sessions.phoneDiscordUnlinkTitle"),
        unlinkMessage: t("windows.settings.sessions.phoneDiscordUnlinkMessage"),
      }
    : {
        title: t("windows.settings.sessions.phoneTelegramTitle"),
        hint: t("windows.settings.sessions.phoneTelegramHint"),
        step1: t("windows.settings.sessions.phoneStep1"),
        step2: t("windows.settings.sessions.phoneStep2"),
        enable: t("windows.settings.sessions.phoneEnable"),
        link: t("windows.settings.sessions.phoneLinkPhone"),
        unlinkTitle: t("windows.settings.sessions.phoneUnlinkTitle"),
        unlinkMessage: t("windows.settings.sessions.phoneUnlinkMessage"),
      };
}

export function BotChannel(props: { channel: BotKind; status: PhoneStatus; onStatus: (status: PhoneStatus) => void }) {
  useLocale();
  const { channel, status, onStatus: setStatus } = props;
  const discord = channel === "discord";
  const keys = BOT_PREFS[channel];
  const prefs = useSettings((s) => s.prefs.sessions);
  const set = useSettings((s) => s.sessions);
  const [draft, setDraft] = useState("");
  const [confirming, setConfirming] = useState(false);
  const w = words(discord);
  const enabled = prefs[keys.enabled];
  const invite = discord ? status.invite : undefined;

  const setStatusRef = useRef(setStatus);
  setStatusRef.current = setStatus;
  const hintShown = threadsHintShown(channel, status);
  useEffect(() => {
    if (!hintShown || !inTauri) return;
    // Settings › Phone is open on this expanded card's hint (#688): ask once
    // now, then every few seconds and when the window gets focus back from
    // BotFather. Cleanup stops all of it as soon as the hint goes, the card
    // folds or the page closes, and nothing is sent to the chat.
    const poller = createThreadsPoller(() =>
      invoke<PhoneStatus>("phone_check_threads", { channel }).then((next) => setStatusRef.current(next)),
    );
    // A minimized window shows no hint: the timer waits until it is back.
    const timer = window.setInterval(() => {
      if (!document.hidden) poller.tick();
    }, THREADS_CHECK_EVERY_MS);
    const onFocus = () => poller.focus();
    const onVisible = () => {
      if (!document.hidden) poller.focus();
    };
    window.addEventListener("focus", onFocus);
    document.addEventListener("visibilitychange", onVisible);
    poller.tick();
    return () => {
      poller.stop();
      window.clearInterval(timer);
      window.removeEventListener("focus", onFocus);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }, [hintShown, channel]);

  const call = async (command: string) => {
    if (!inTauri) {
      setStatus(demoStep(channel, command, status));
      return;
    }
    setStatus(await invoke<PhoneStatus>(command, { channel }));
  };
  const submitToken = async () => {
    const token = draft.trim();
    if (!token) return;
    if (!inTauri) {
      setStatus(demoStep(channel, "phone_use_token", status));
      setDraft("");
      return;
    }
    setStatus({ ...status, checking: true, problem: null });
    const next = await invoke<PhoneStatus>("phone_use_token", { token, channel });
    setStatus(next);
    if (next.bot && !next.problem) setDraft("");
  };

  const problem = status.problem ? <div className="st-error">{problemText(status.problem, channel)}</div> : null;
  // Discord: adding the bot to a server, before linking and again when a permission is missing.
  const addToServer = (accent?: boolean) =>
    invite ? (
      <Button accent={accent} onClick={() => void open(invite)}>
        {t("windows.settings.sessions.phoneAddToServer")}
      </Button>
    ) : null;

  let body;
  if (status.linked) {
    body = (
      <>
        <SubRow title={w.enable} caption={linkedText(status, channel)}>
          <Toggle label={w.enable} checked={enabled} onChange={(on) => set(keys.enabled, on)} />
        </SubRow>
        {discord ? (
          <p className="st-card-caption">
            {status.threads
              ? t("windows.settings.sessions.phoneDiscordThreadsOn")
              : t("windows.settings.sessions.phoneDiscordThreadsOff")}
          </p>
        ) : status.threads ? (
          <p className="st-card-caption">{t("windows.settings.sessions.phoneThreadsOn")}</p>
        ) : (
          <p className="st-card-caption">
            {t("windows.settings.sessions.phoneThreadsOff")}{" "}
            <button type="button" className="st-link" onClick={() => void open(BOT_FATHER)}>
              {t("windows.settings.sessions.phoneOpenBotFather")}
            </button>
          </p>
        )}
        {discord && (status.members ?? 0) > 1 ? (
          // Others on the server see the linked channel, if not the sessions' private threads.
          <p className="st-card-caption st-phone-privacy">{t("windows.settings.sessions.phoneDiscordShared")}</p>
        ) : null}
        {problem}
        <AwayEventPicker
          events={prefs[keys.events]}
          disabled={!enabled}
          onChange={(events) => set(keys.events, events)}
        />
        <SubRow title={t("windows.settings.sessions.phoneFeed")} disabled={!enabled}>
          <Toggle
            label={t("windows.settings.sessions.phoneFeed")}
            checked={prefs[keys.feed]}
            disabled={!enabled}
            onChange={(on) => set(keys.feed, on)}
          />
        </SubRow>
        <SubRow
          title={t("windows.settings.sessions.phoneHideCode")}
          caption={t("windows.settings.sessions.phoneHideCodeHint")}
        >
          <Toggle
            label={t("windows.settings.sessions.phoneHideCode")}
            checked={prefs[keys.hideCode]}
            onChange={(on) => set(keys.hideCode, on)}
          />
        </SubRow>
        <SubRow
          title={t("windows.settings.sessions.phoneScreenshots")}
          caption={t("windows.settings.sessions.phoneScreenshotsHint")}
          disabled={!enabled}
        >
          <Toggle
            label={t("windows.settings.sessions.phoneScreenshots")}
            checked={prefs[keys.screenshots]}
            disabled={!enabled}
            onChange={(on) => set(keys.screenshots, on)}
          />
        </SubRow>
        {confirming ? (
          <div className="st-confirm" role="alertdialog" aria-label={w.unlinkTitle}>
            <div className="st-card-title">{w.unlinkTitle}</div>
            <p className="st-card-caption">{w.unlinkMessage}</p>
            <div className="st-confirm-buttons">
              <Button onClick={() => setConfirming(false)}>{t("windows.settings.sessions.remoteCancel")}</Button>
              <Button
                accent
                onClick={() => {
                  setConfirming(false);
                  void call("phone_unlink");
                }}
              >
                {t("windows.settings.sessions.phoneUnlink")}
              </Button>
            </div>
          </div>
        ) : (
          <div className="st-row-actions">
            <Button onClick={() => void (inTauri ? invoke("phone_test", { channel }) : null)}>
              {t("windows.settings.sessions.phoneSendTest")}
            </Button>
            {addToServer()}
            <Button onClick={() => setConfirming(true)}>{t("windows.settings.sessions.phoneUnlink")}</Button>
          </div>
        )}
      </>
    );
  } else if (status.linking && status.bot) {
    const linking = status.linking;
    body = (
      <div className="st-phone-link">
        {linking.qr ? (
          <div
            className="st-phone-qr"
            role="img"
            aria-label={t("windows.settings.sessions.phoneOpenInTelegram")}
            dangerouslySetInnerHTML={{ __html: linking.qr }}
          />
        ) : null}
        <div className="st-phone-code-side">
          <p className="st-card-caption">
            {discord
              ? tf("windows.settings.sessions.phoneDiscordCodeIntro", status.bot)
              : tf("windows.settings.sessions.phoneCodeIntro", status.bot)}
          </p>
          <div className="st-phone-code" aria-live="polite">
            {linking.code}
          </div>
          <p className="st-card-caption">{t("windows.settings.sessions.phoneCodeExpires")}</p>
          {problem}
          <div className="st-phone-actions">
            {discord ? (
              // Discord has no link that fills the code in: the code is sent by hand once the bot is on a server.
              addToServer(true)
            ) : (
              <Button accent onClick={() => void open(linking.link)}>
                {t("windows.settings.sessions.phoneOpenInTelegram")}
              </Button>
            )}
            <Button onClick={() => void navigator.clipboard?.writeText(linking.code)}>
              {t("windows.settings.sessions.phoneCopyCode")}
            </Button>
            <Button onClick={() => void call("phone_cancel_link")}>
              {t("windows.settings.sessions.remoteCancel")}
            </Button>
          </div>
        </div>
      </div>
    );
  } else if (status.bot) {
    body = (
      <SubRow
        title={
          discord
            ? tf("windows.settings.sessions.phoneDiscordBotReady", status.bot)
            : tf("windows.settings.sessions.phoneBotReady", status.bot)
        }
        caption={problem ?? undefined}
      >
        {addToServer()}
        <Button accent onClick={() => void call("phone_start_link")}>
          {w.link}
        </Button>
        <Button onClick={() => void call("phone_unlink")}>{t("windows.settings.sessions.phoneForgetBot")}</Button>
      </SubRow>
    );
  } else {
    body = (
      <>
        <ol className="st-phone-steps">
          <li>
            {w.step1}{" "}
            <button
              type="button"
              className="st-link"
              onClick={() => void open(discord ? DEVELOPER_PORTAL : BOT_FATHER)}
            >
              {discord
                ? t("windows.settings.sessions.phoneOpenDeveloperPortal")
                : t("windows.settings.sessions.phoneOpenBotFather")}
            </button>{" "}
            <button type="button" className="st-link" onClick={() => void open(`${GUIDE}#${channel}`)}>
              {t("windows.settings.sessions.phoneHowTo")}
            </button>
          </li>
          <li>{w.step2}</li>
          <li>{t("windows.settings.sessions.phoneStep3")}</li>
        </ol>
        <SubRow title={t("windows.settings.sessions.phoneToken")} caption={problem ?? undefined}>
          <input
            className="ag-st-input st-phone-token"
            type="password"
            value={draft}
            placeholder={t("windows.settings.sessions.phoneToken")}
            aria-label={t("windows.settings.sessions.phoneToken")}
            spellCheck={false}
            autoComplete="off"
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => e.key === "Enter" && void submitToken()}
          />
          <Button accent busy={status.checking} disabled={!draft.trim()} onClick={() => void submitToken()}>
            {t("windows.settings.sessions.phoneUseToken")}
          </Button>
        </SubRow>
      </>
    );
  }

  return (
    <div className={`st-session-sounds st-bot st-bot-${channel}`} role="group" aria-label={w.title}>
      <p className="st-note">{w.hint}</p>
      {body}
    </div>
  );
}
