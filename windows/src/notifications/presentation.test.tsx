// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { renderToStaticMarkup } from "react-dom/server";
import { afterEach, expect, it, vi } from "vitest";
import { geometryOf, useIsland } from "../island/store";
import { NoticeView } from "../island/views/Closed";
import { NotificationsPage } from "./NotificationsPage";
import {
  canReplyInDiscord,
  discordConversation,
  discordImageUrl,
  notificationNotice,
  notificationPresentation,
  notificationSource,
} from "./presentation";
import { useNotifications } from "./store";
import type { Item } from "./types";

// SSR reads Zustand's initial snapshot; render the current test inbox instead.
vi.mock("./store", async (importOriginal) => {
  const actual = await importOriginal<typeof import("./store")>();
  const store = actual.useNotifications;
  return {
    ...actual,
    useNotifications: Object.assign(
      (select: (state: ReturnType<typeof store.getState>) => unknown) => select(store.getState()),
      store,
    ),
  };
});

const discord: Item = {
  id: 1,
  app: "Discord",
  aumid: "com.squirrel.Discord.Discord",
  time: 100,
  title: "Alicja (#general, Friends)",
  body: "Hej!\nDruga linia",
};

afterEach(() => useNotifications.setState({ access: "unavailable", items: [] }));

it("shows Discord and the sender without message text anywhere in the compact island", () => {
  const notice = notificationNotice(discord);
  expect(notice.title).toBe("Discord · Alicja (#general, Friends)");
  expect(notice.detail).toBeUndefined();
  expect(notificationPresentation(discord).message).toBe("Hej!\nDruga linia");
  expect(notice.image).toBeTruthy();
  expect(notice.opens).toBe("notifications");
  const html = renderToStaticMarkup(
    <NoticeView notice={notice} geometry={geometryOf(useIsland.getState())} size={{ width: 500, height: 32 }} />,
  );
  expect(html).toContain("Discord · Alicja (#general, Friends)");
  expect(html).toContain("n-notice-image");
  expect(html).not.toContain("Hej!");
  expect(html).not.toContain("Druga linia");
});

it("uses the branded Discord icon and keeps native icons for other apps", () => {
  const icon = "data:image/png;base64,native";
  expect(notificationPresentation({ ...discord, icon }).icon).not.toBe(icon);
  expect(notificationPresentation({ ...discord, app: "Slack", aumid: "com.slack", icon }).icon).toBe(icon);
  expect(notificationNotice({ ...discord, icon }).imageFallback).toBeTruthy();
});

it("shows only direct Discord CDN image links included in notification text", () => {
  const image = "https://cdn.discordapp.com/attachments/123/456/photo.png?ex=abc";
  expect(discordImageUrl(`Photo: ${image}`)).toBe(image);
  expect(notificationNotice({ ...discord, body: `Photo: ${image}` }).notification?.image).toBe(image);
  expect(discordImageUrl("https://evil.example/attachments/123/photo.png")).toBeUndefined();
  expect(discordImageUrl("https://cdn.discordapp.com.evil.example/attachments/123/photo.png")).toBeUndefined();
  expect(discordImageUrl("https://cdn.discordapp.com/attachments/123/456/secret.txt")).toBeUndefined();
  expect(discordImageUrl("sent an image")).toBeUndefined();
});

it.each([
  { app: "Messenger", aumid: "messenger" },
  { app: "", aumid: "FACEBOOK.317180B0BB486_8xx8rvfyw5nnt!App" },
])("recognizes Messenger identity and supplies its icon", (source) => {
  const item = { ...discord, ...source, title: "Marek" };
  expect(notificationPresentation(item)).toMatchObject({ app: "Messenger", sender: "Marek" });
  expect(notificationNotice(item).image).toBeTruthy();
});

it("does not reveal or guess a sender when the app hides notification details", () => {
  const notice = notificationNotice({ ...discord, title: "Discord", body: "New message" });
  expect(notice.title).toBe("Discord");
  expect(notice.detail).toBeUndefined();
  expect(notificationPresentation({ ...discord, title: "" }).sender).toBeUndefined();
});

it("keeps other app identities even when a message mentions Discord or Messenger", () => {
  const item = { ...discord, app: "Slack", aumid: "com.slack", title: "Discord", body: "Messenger" };
  expect(notificationNotice(item).title).toBe("Slack · Discord");
  expect(notificationSource(item).fallbackIcon).toBeUndefined();
  expect(notificationSource({ app: "Discord Tools", aumid: "org.example.discord" }).fallbackIcon).toBeUndefined();
});

it("shows the source icon, sender and Windows message in history", () => {
  useNotifications.setState({ access: "allowed", items: [discord] });
  const html = renderToStaticMarkup(<NotificationsPage />);
  expect(html).toContain("nt-icon");
  expect(html).toContain("Discord");
  expect(html).toContain("Alicja (#general, Friends)");
  expect(html).toContain("Hej!");
  expect(html).toContain("Druga linia");
});

it("removes a visible message when the native inbox is cleared on lock or disable", () => {
  useIsland.setState({ notice: notificationNotice(discord) });
  useNotifications.getState().receive({ access: "allowed", items: [] });
  expect(useIsland.getState().notice).toBeNull();
});

it("reads who wrote and where from Discord's title", () => {
  expect(discordConversation("Alicja (#general, Friends)")).toEqual({ name: "Alicja", place: "#general · Friends" });
  expect(discordConversation('OpenBarW ("Openbar · openbar-21", ogólny)')).toEqual({
    name: "OpenBarW",
    place: "Openbar · openbar-21 · #ogólny",
  });
  // Names come wrapped in direction isolates.
  expect(discordConversation("\u2068Alicja\u2069 (\u2068#general\u2069, \u2068Friends\u2069)")).toEqual({
    name: "Alicja",
    place: "#general · Friends",
  });
  expect(discordConversation('Bot ("a, b", dev)')).toEqual({ name: "Bot", place: "a, b · #dev" });
  for (const title of ["Alicja", "Alicja (work)", "Alicja (#general)", "Alicja (#general, Friends"])
    expect(discordConversation(title)).toEqual({ name: title });
});

it("opens the Discord island for Discord only, with a reply where one can be sent", () => {
  const of = (item: Partial<Item>) => notificationNotice({ ...discord, ...item }).notification?.discord;
  expect(of({})).toEqual({ name: "Alicja", place: "#general · Friends", canReply: true });
  expect(of({ title: "Discord" })).toEqual({ name: "Discord", canReply: false });
  expect(of({ aumid: "com.squirrel.DiscordCanary.DiscordCanary" })).toMatchObject({ canReply: false });
  expect(of({ app: "Slack", aumid: "com.slack" })).toBeUndefined();
});

it("offers Reply for the stable Discord client only, which is all the backend types into", () => {
  for (const aumid of ["com.squirrel.Discord.Discord", "discord", "com.discordapp.Discord"])
    expect(canReplyInDiscord({ aumid })).toBe(true);
  for (const build of ["DiscordCanary", "DiscordPTB", "DiscordDevelopment"])
    expect(canReplyInDiscord({ aumid: `com.squirrel.${build}.${build}` })).toBe(false);
  for (const aumid of ["discord-canary", "discord-ptb", "com.discordapp.DiscordCanary", "com.slack"])
    expect(canReplyInDiscord({ aumid })).toBe(false);
});
