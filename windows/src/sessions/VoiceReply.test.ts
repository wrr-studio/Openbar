// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { afterEach, describe, expect, it, vi } from "vitest";

const open = vi.fn();
const openBridgeSettings = vi.fn();
const openSettings = vi.fn();
vi.mock("../shared/bridge", async (importOriginal) => {
  const actual = await importOriginal<typeof import("../shared/bridge")>();
  return {
    ...actual,
    bridge: {
      ...actual.bridge,
      openSettings,
      voice: { ...actual.bridge.voice, openWindowsSettings: open },
      sessions: { ...actual.bridge.sessions, openBridgeSettings },
    },
  };
});

const { fix } = await import("./VoiceReply");

const LINUX = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/605.1.15 (KHTML, like Gecko)";

afterEach(() => {
  vi.unstubAllGlobals();
  open.mockClear();
  openBridgeSettings.mockClear();
  openSettings.mockClear();
});

describe("the microphone problem's Open Settings (#190)", () => {
  it("opens Windows' privacy switch or sound page", () => {
    fix("microphoneDenied")?.();
    fix("noMicrophone")?.();
    expect(open.mock.calls).toEqual([["microphone"], ["sound"]]);
  });

  it("opens the desktop's sound settings on Linux, which has no privacy switch", () => {
    vi.stubGlobal("navigator", { userAgent: LINUX });
    fix("noMicrophone")?.();
    fix("microphoneDenied")?.();
    expect(open.mock.calls).toEqual([["sound"], ["sound"]]);
    expect(fix("modelMissing")).not.toBeNull();
    expect(fix("busy")).toBeNull();
  });
});

it("leads a missing speech model to Settings › Sessions › Voice replies (#615)", () => {
  fix("modelMissing")?.();
  expect(openSettings.mock.calls).toEqual([["sessions", "voice"]]);
});

it("leads a voice reply that found no terminal bridge to Settings › Sessions (#510)", () => {
  fix({ sendFailed: "noBridge" })?.();
  expect(openBridgeSettings).toHaveBeenCalledTimes(1);
  expect(fix({ sendFailed: "unreachable" })).toBeNull();
});
