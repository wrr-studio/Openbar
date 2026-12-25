// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { t } from "../i18n";

import {
  Bell,
  BellOff,
  ChevronUp,
  Download,
  LayoutGrid,
  Pin,
  PinOff,
  RectangleHorizontal,
  Settings,
  Snowflake,
} from "lucide-react";
import { useEffect, useRef, useState, type MouseEvent } from "react";

import { inSeason } from "../festive/season";
import { useFestive } from "../festive/store";
import { festiveStrings } from "../festive/strings";
import { bridge } from "../shared/bridge";
import { setPrefs } from "../shared/prefs";
import { useSessions } from "../sessions/store";
import { muteUntil, soundsMuted } from "../sessions/soundPreferences";
import { soundText, useSoundMute } from "../settings/SessionSounds";
import { Menu, type MenuAnchor, type MenuEntry } from "../shared/ui/Menu";
import { openPrompt } from "../updates/open";
import { useUpdates } from "../updates/store";
import type { IslandSettings } from "./settings";
import { modulesOf, useIsland } from "./store";
import { holdWindow, windowKeepsPixels } from "./surface/hits";

/** Hides the holiday look, or brings it back while the season lasts (NotchView.festiveMenuItem). */
function festiveEntry(settings: IslandSettings): MenuEntry[] {
  const { on } = useFestive.getState();
  if (!on && !(settings.festive === "never" && inSeason(new Date()))) return [];
  return [
    {
      label: on ? festiveStrings.hide : festiveStrings.show,
      icon: Snowflake,
      onSelect: () => {
        void setPrefs({ island: { festive: on ? "never" : "season" } }).catch((error: unknown) =>
          console.error("Could not change the holiday look", error),
        );
      },
    },
  ];
}

/** Matches NotchView.islandMenu: Sections opens the gallery, rather than a submenu.
 * The Mac's conditional Update action opens the release page here, as Openbar's builds are not signed to install themselves.
 */
export function islandMenuEntries(): MenuEntry[] {
  const state = useIsland.getState();
  const update = useUpdates.getState().latest;
  const prefs = useSessions.getState().prefs;
  const mute = (until: number) => {
    void setPrefs({ sessions: { soundMutedUntil: until } })
      .then(() => {
        if (until > Date.now() / 1000) void bridge.sound.stopSession();
      })
      .catch((error: unknown) => console.error("Could not save session mute", error));
  };
  return [
    ...(modulesOf(state).length
      ? [
          {
            label: t(state.showingSections ? "island.back" : "island.sections"),
            icon: LayoutGrid,
            onSelect: () => useIsland.getState().toggleSections(),
          },
        ]
      : []),
    {
      label: t(state.pinned ? "island.unpin" : "island.pin"),
      icon: state.pinned ? PinOff : Pin,
      onSelect: () => {
        const current = useIsland.getState();
        current.setPinned(!current.pinned);
      },
    },
    ...(state.settings.shellMode === "taskbar"
      ? [
          {
            label: t("windows.taskbar.showAsIsland"),
            icon: RectangleHorizontal,
            onSelect: () => {
              useIsland.getState().collapse();
              void setPrefs({ island: { shellMode: "island" } }).catch((error: unknown) =>
                console.error("Could not switch to the island", error),
              );
            },
          },
        ]
      : []),
    {
      label: t("island.settings"),
      icon: Settings,
      onSelect: () => {
        useIsland.getState().collapse();
        void bridge.openSettings();
      },
    },
    ...festiveEntry(state.settings),
    { kind: "separator" },
    ...(soundsMuted(prefs)
      ? [
          {
            kind: "header" as const,
            label: `${soundText("muted")} ${new Date(prefs.soundMutedUntil * 1000).toLocaleString()}`,
          },
          { label: soundText("unmute"), icon: Bell, onSelect: () => mute(0) },
        ]
      : []),
    { label: soundText("hour"), icon: BellOff, onSelect: () => mute(muteUntil("hour")) },
    { label: soundText("tomorrow"), icon: BellOff, onSelect: () => mute(muteUntil("tomorrow")) },
    ...(update
      ? [
          {
            label: `${t("s.updateAvailablePrefix")} ${update.version}`,
            icon: Download,
            onSelect: () => openPrompt(update),
          },
        ]
      : []),
    // On the taskbar there is nothing to collapse while the panel is closed.
    ...(state.settings.shellMode !== "taskbar" || state.expanded
      ? [
          { kind: "separator" as const },
          { label: t("island.collapse"), icon: ChevronUp, onSelect: () => useIsland.getState().collapse() },
        ]
      : []),
  ];
}

export function useIslandContextMenu() {
  useSoundMute(useSessions((s) => s.prefs.soundMutedUntil));
  const [anchor, setAnchor] = useState<MenuAnchor | null>(null);
  const previousHeld = useRef(false);
  const opened = useRef(false);
  const enabled = useIsland((s) => s.settings.enabled);
  // Rebuild labels when the state changes while the menu is visible.
  useIsland((s) => s.pinned);
  useIsland((s) => s.showingSections);
  useIsland((s) => s.settings);
  useFestive((s) => s.on);
  useUpdates((s) => s.latest);

  const close = () => {
    if (opened.current) useIsland.getState().setHeld(previousHeld.current);
    opened.current = false;
    setAnchor(null);
  };

  useEffect(() => {
    if (!anchor) return;
    // The transparent native window normally passes clicks outside the island through.
    // Take them while the menu's backdrop is present, without resizing the island.
    const release = holdWindow(document.querySelector<HTMLElement>(".n-context-menu"), close);
    // Where the window stays cut, a click beside it takes the focus away before the island hears of the
    // click: hold the island open until then, so that click closes the menu alone, as elsewhere.
    let left: ReturnType<typeof setTimeout> | undefined;
    const blur = () => {
      if (windowKeepsPixels) left = setTimeout(close, 150);
      else close();
    };
    window.addEventListener("resize", close);
    window.addEventListener("blur", blur);
    return () => {
      release();
      clearTimeout(left);
      window.removeEventListener("resize", close);
      window.removeEventListener("blur", blur);
    };
  }, [anchor]);

  useEffect(() => {
    if (!enabled) close();
  }, [enabled]);

  useEffect(
    () => () => {
      if (opened.current) useIsland.getState().setHeld(previousHeld.current);
    },
    [],
  );

  return {
    isOpen: anchor !== null,
    onContextMenu(event: MouseEvent) {
      // Page-specific menus (files, mixer, etc.) keep precedence.
      if (
        event.defaultPrevented ||
        !(event.target as Element).closest(".island-frame, .n-bubble, .tb-widget, .tb-panel")
      )
        return;
      event.preventDefault();
      event.stopPropagation();
      if (!opened.current) previousHeld.current = useIsland.getState().held;
      opened.current = true;
      useIsland.getState().setHeld(true);
      // On the taskbar the menu opens above the bar, as the system's own menus do.
      const widget = (event.target as Element).closest(".tb-widget");
      setAnchor({
        x: event.clientX,
        y: event.clientY,
        above: widget ? widget.getBoundingClientRect().top - 4 : undefined,
      });
    },
    menu:
      anchor && enabled ? (
        <Menu
          anchor={anchor}
          entries={islandMenuEntries()}
          onClose={close}
          bounds="viewport"
          className="n-context-menu"
        />
      ) : null,
  };
}
