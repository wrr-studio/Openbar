// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { renderToStaticMarkup } from "react-dom/server";
import { afterEach, describe, expect, it, vi } from "vitest";
import { type AwayChannel, resolve } from "../shared/prefs";
import { AwayChannels, WebhookChannel } from "./AwayChannels";
import {
  BotChannel,
  type BotKind,
  DEMO,
  demoStep,
  type PhoneStatus,
  THREADS_CHECK_MIN_GAP_MS,
  createThreadsPoller,
  threadsHintShown,
} from "./BotChannel";
import { resetSettings } from "./state";

// Server rendering asks Zustand for its initial snapshot; read the test state.
vi.mock("./state", async (importOriginal) => {
  const actual = await importOriginal<typeof import("./state")>();
  const store = actual.useSettings;
  return {
    ...actual,
    useSettings: Object.assign(
      (select: (state: ReturnType<typeof store.getState>) => unknown) => select(store.getState()),
      store,
    ),
  };
});

const INVITE = "https://discord.com/oauth2/authorize?client_id=1311111111111110999&scope=bot";
const base: PhoneStatus = { ...DEMO };
const linked: PhoneStatus = { ...base, bot: "Openbar", linked: "#sessions", threads: true, invite: INVITE, members: 1 };

function render(status: PhoneStatus, channel: BotKind = "discord") {
  return renderToStaticMarkup(<BotChannel channel={channel} status={status} onStatus={() => {}} />);
}
/** What a person reads, without the markup. */
function words(html: string) {
  return html
    .replace(/<[^>]+>/g, " ")
    .replaceAll("&#x27;", "'")
    .replaceAll("&quot;", '"')
    .replaceAll("&amp;", "&")
    .replace(/\s+/g, " ");
}
/** The buttons' names, in order. */
function buttons(html: string) {
  return [...html.matchAll(/<button[^>]*>(.*?)<\/button>/g)].map((m) => words(m[1]).trim());
}
/** Whether the switch or toggle labelled `label` is checked, and whether it can be changed. */
function toggle(html: string, label: string) {
  const escaped = label.replace(/[()]/g, "\\$&").replaceAll("'", "&#x27;");
  const input = html.match(new RegExp(`<input[^>]*aria-label="${escaped}"[^>]*>`))?.[0];
  if (!input) return undefined;
  return { checked: / checked=""/.test(input), disabled: / disabled=""/.test(input) };
}

afterEach(() => resetSettings());

describe("Discord's bot in Settings (#497)", () => {
  it("walks through setting the bot up: the Developer Portal, Message Content Intent and the token", () => {
    const html = render(base);
    const text = words(html);
    expect(text).toContain("Discord");
    expect(text).toContain("In Discord’s Developer Portal, make a New Application, open Bot and press Reset Token.");
    expect(text).toContain("On the same page, turn on Message Content Intent.");
    expect(text).toContain("Paste the token here");
    expect(buttons(html)).toEqual(["Open the Developer Portal", "How to set it up", "Connect"]);
    expect(html).toContain('aria-label="Bot token"');
    expect(html).toContain('type="password"');
    expect(text).not.toContain("BotFather");
    expect(text).not.toContain("Add to server");
  });

  it("names its group after the bot, so its token field and buttons have a context", () => {
    // Its title is on the card around it (#615).
    expect(render(base)).toContain('role="group" aria-label="Discord"');
    expect(render({ ...DEMO }, "telegram")).toContain('role="group" aria-label="Telegram"');
  });

  it("asks for the bot on a server before linking, once the bot is known", () => {
    const html = render({ ...base, bot: "Openbar", invite: INVITE });
    expect(words(html)).toContain("Bot Openbar is ready to link. Add it to your server first.");
    expect(buttons(html)).toEqual(["Add to server", "Link a channel", "Forget bot"]);
    // Without the application's id there is no invite to open yet.
    expect(buttons(render({ ...base, bot: "Openbar" }))).toEqual(["Link a channel", "Forget bot"]);
  });

  it("shows the code to send in the channel or a DM, with no QR code", () => {
    const html = render({
      ...base,
      bot: "Openbar",
      invite: INVITE,
      linking: { code: "K7PX2MQA", link: INVITE, expires: 0 },
    });
    const text = words(html);
    expect(text).toContain("K7PX2MQA");
    expect(text).toContain(
      "Add Openbar to your server, then send this code in the channel where your sessions should go, or in a DM to the bot.",
    );
    expect(text).toContain("The code works for 10 minutes.");
    expect(html).not.toContain("st-phone-qr");
    expect(buttons(html)).toEqual(["Add to server", "Copy code", "Cancel"]);
    expect(html).toMatch(/<button[^>]*class="st-button is-accent"[^>]*>Add to server<\/button>/);
    expect(text).not.toContain("Open in Telegram");
  });

  it("once linked, has its switch, the threads note, its own toggles and Add to server for a missing permission", () => {
    resetSettings(resolve({ sessions: { discordEnabled: true } }));
    const html = render(linked);
    const text = words(html);
    expect(text).toContain("Send requests to Discord");
    expect(text).toContain("Linked to #sessions through Openbar.");
    expect(text).toContain("Each session gets its own private thread in the linked channel.");
    expect(text).not.toContain("Other people on this server");
    expect(text).not.toContain("BotFather");
    expect(buttons(html)).toEqual([
      "Needs permission",
      "Asks a question",
      "Finishes a turn",
      "Stops on an error",
      "Hits a plan limit",
      "Continued after the limit",
      "Send a test message",
      "Add to server",
      "Unlink",
    ]);
    expect(toggle(html, "Send requests to Discord")).toEqual({ checked: true, disabled: false });
    for (const label of ["Screenshots on request (/screen)", "Don't send code"]) {
      expect(toggle(html, label), label).toBeDefined();
    }
  });

  it("warns that others on the server see the channel only when someone besides you is there", () => {
    expect(words(render({ ...linked, members: 1 }))).not.toContain("Other people on this server");
    expect(words(render({ ...linked, members: undefined }))).not.toContain("Other people on this server");
    const shared = render({ ...linked, members: 4 });
    expect(words(shared)).toContain(
      "Other people on this server can see the linked channel. Session threads are private, but the bot’s other messages aren’t.",
    );
    expect(shared).toContain("st-phone-privacy");
  });

  it("says a DM has no threads", () => {
    const text = words(render({ ...linked, linked: "ada", threads: false }));
    expect(text).toContain("Linked in a DM, which has no threads: sessions share the chat.");
    expect(text).not.toContain("private thread");
  });

  it("puts its setup problems into one plain line, in every state", () => {
    const lines: [string, string][] = [
      ["intentOff", "Turn on Message Content Intent on your application’s Bot page in the Developer Portal."],
      ["missingAccess", "The bot is missing a permission in the linked channel. Press Add to server again"],
      ["sharedChannel", "Another computer posts to this channel with the same bot."],
      ["invalidToken", "Copy the token from your application’s Bot page in the Developer Portal."],
    ];
    for (const [problem, line] of lines) {
      for (const status of [
        linked,
        { ...base, bot: "Openbar", invite: INVITE },
        { ...base, bot: "Openbar", invite: INVITE, linking: { code: "K7PX2MQA", link: INVITE, expires: 0 } },
        base,
      ]) {
        const html = render({ ...status, problem });
        expect(words(html), problem).toContain(line);
        expect(html).toContain('class="st-error"');
      }
    }
  });

  it("keeps its choices apart from Telegram's", () => {
    resetSettings(
      resolve({ sessions: { phoneEnabled: true, phoneFeed: true, discordEnabled: false, discordFeed: false } }),
    );
    const telegram = render({ ...linked, bot: "openbar_bot", linked: "Ada", invite: undefined }, "telegram");
    const discord = render(linked);
    expect(toggle(telegram, "Send requests to my phone")).toEqual({ checked: true, disabled: false });
    expect(toggle(discord, "Send requests to Discord")).toEqual({ checked: false, disabled: false });
    const feed = "Keep me posted on what each session is doing (its words in its thread, or a card without threads)";
    expect(toggle(telegram, feed)).toEqual({ checked: true, disabled: false });
    expect(toggle(discord, feed)).toEqual({ checked: false, disabled: true });
  });

  it("leaves Telegram's section as it was", () => {
    resetSettings(resolve({ sessions: { phoneEnabled: true } }));
    const threadsOff = render({ ...base, bot: "openbar_bot", linked: "Ada", threads: false }, "telegram");
    const text = words(threadsOff);
    expect(threadsOff).toContain('aria-label="Telegram"');
    expect(text).toContain("Linked to Ada through @openbar_bot.");
    expect(text).toContain("Turn on Threaded Mode in BotFather’s app");
    expect(buttons(threadsOff)).toContain("Open BotFather");
    expect(buttons(threadsOff)).not.toContain("Add to server");
    const linking = render(
      {
        ...base,
        bot: "openbar_bot",
        linking: { code: "K7PX2MQA", link: "https://t.me/openbar_bot?start=K7PX2MQA", expires: 0, qr: "<svg></svg>" },
      },
      "telegram",
    );
    expect(linking).toContain("st-phone-qr");
    expect(buttons(linking)).toEqual(["Open in Telegram", "Copy code", "Cancel"]);
    const setup = render(base, "telegram");
    expect(buttons(setup)).toEqual(["Open BotFather", "How to set it up", "Connect"]);
    expect(buttons(render({ ...base, bot: "openbar_bot" }, "telegram"))).toEqual(["Link a phone", "Forget bot"]);
  });
});

describe("rechecking Threaded Mode while the Settings › Phone hint shows (#688)", () => {
  const tg = (over: Partial<PhoneStatus> = {}): PhoneStatus => ({
    ...base,
    bot: "openbar_bot",
    linked: "Ada",
    threads: false,
    ...over,
  });

  it("runs only while Telegram is linked and its threads hint is showing", () => {
    expect(threadsHintShown("telegram", tg())).toBe(true);
    expect(threadsHintShown("telegram", tg({ threads: true }))).toBe(false);
    expect(threadsHintShown("telegram", tg({ linked: null }))).toBe(false);
    expect(threadsHintShown("discord", tg())).toBe(false);
  });

  it("spaces out timer and focus asks, never doubles an in-flight ask, and stops for good on stop", async () => {
    let clock = 10_000;
    const pending: Array<() => void> = [];
    let calls = 0;
    const poller = createThreadsPoller(
      () => {
        calls += 1;
        return new Promise<void>((resolve) => pending.push(resolve));
      },
      () => clock,
    );

    poller.tick();
    expect(calls).toBe(1);
    // Timer and focus landing close together ask once; an unfinished ask isn't doubled.
    clock += THREADS_CHECK_MIN_GAP_MS - 100;
    poller.focus();
    poller.tick();
    expect(calls).toBe(1);

    // Past the gap, a finished ask lets the next one go.
    clock += 200;
    pending.shift()!();
    await Promise.resolve();
    poller.focus();
    expect(calls).toBe(2);

    // A failed ask doesn't wedge the poller.
    poller.stop();
    pending.shift()!();
    await Promise.resolve();
    clock += 60_000;
    poller.tick();
    poller.focus();
    expect(calls).toBe(2);

    // A throwing ask also recovers on the next tick after the gap.
    let thrown = 0;
    let t = 100_000;
    const flaky = createThreadsPoller(
      () => {
        thrown += 1;
        throw new Error("offline");
      },
      () => t,
    );
    flaky.tick();
    t += THREADS_CHECK_MIN_GAP_MS;
    flaky.tick();
    expect(thrown).toBe(2);
    flaky.stop();
  });
});

describe("the stand-in outside the app", () => {
  it("walks Discord through the invite before the code, and back", () => {
    const ready = demoStep("discord", "phone_use_token", DEMO);
    expect(ready.bot).toBeTruthy();
    expect(ready.invite).toMatch(/^https:\/\/discord\.com\/oauth2\/authorize\?/);
    expect(ready.linking).toBeNull();
    const linking = demoStep("discord", "phone_start_link", ready);
    expect(linking.linking?.link).toBe(ready.invite);
    expect(linking.linking?.qr).toBeUndefined();
    expect(demoStep("discord", "phone_cancel_link", linking).linking).toBeNull();
    expect(demoStep("discord", "phone_unlink", linking)).toEqual(DEMO);
    // Telegram goes straight to its code, as before.
    expect(demoStep("telegram", "phone_use_token", DEMO).linking?.link).toMatch(/^https:\/\/t\.me\//);
  });
});

describe("Discord's old webhook (#214, #497)", () => {
  const webhook: AwayChannel = { kind: "discord", enabled: true, events: ["permission", "question"], hideCode: false };
  const row = (held?: boolean) =>
    renderToStaticMarkup(
      <WebhookChannel
        channel={webhook}
        live={{ kind: "discord", hasSecret: true, problem: null, busy: false, held }}
        onChange={() => {}}
        onRemove={() => {}}
        onTest={() => {}}
      />,
    );

  it("says the bot replaces it while the bot holds it", () => {
    expect(words(row(true))).toContain(
      "The Discord bot above replaces this webhook: while the bot is linked, nothing is posted here.",
    );
    expect(words(row(false))).not.toContain("replaces this webhook");
    expect(words(row(undefined))).not.toContain("replaces this webhook");
  });

  it("keeps Remove and its test, and offers no way to add another", () => {
    expect(buttons(row(true))).toEqual(expect.arrayContaining(["Send a test message", "Remove", "How to set it up"]));
    resetSettings(resolve({ sessions: { awayChannels: [webhook] } }));
    const section = words(renderToStaticMarkup(<AwayChannels />));
    expect(section).toContain("Discord webhook");
    expect(section).not.toContain("Add a channel");
    expect(section).not.toContain("Webhook address");
  });

  it("shows nothing where no webhook was set up", () => {
    resetSettings(resolve({ sessions: { awayChannels: [] } }));
    expect(renderToStaticMarkup(<AwayChannels />)).toBe("");
  });
});
