// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar contributors

import { t } from "../i18n";
import { MODULES, type ModuleId } from "../island/modules";
import { S as mixer } from "../mixer/strings";
import { festiveStrings as F } from "../festive/strings";
import { T } from "./strings";

export type SettingsPageId =
  "general" | "hooks" | "layout" | "content" | "activity" | "behavior" | "mascot" | "festive" | "about";

export interface SettingsResult {
  page: SettingsPageId;
  pageLabel: string;
  title: string;
  target?: string;
  expander?: string;
}

type Setting = [title: string, keywords?: string, expander?: string];
const moduleTitle = (id: ModuleId) => t(`module.${id}`);

function settingsByPage(): Record<SettingsPageId, Setting[]> {
  const { general, layout, content, activity, behavior, calendar, system, clipboard, controls, sessions } = T;
  const layoutSettings: Setting[] = [
    [layout.restorePosition, layout.positionHint],
    [layout.screenEdge, `${layout.edgeTop} ${layout.edgeBottom} ${layout.edgeLeft} ${layout.edgeRight}`],
    [layout.showMeHow, layout.coachBody],
    [layout.shape, layout.shapeCaption],
    [layout.notchFit, layout.notchFitCaption],
    [layout.shoulderWidth, layout.shoulderWidthCaption, layout.notchFit],
    [layout.shoulderHeight, layout.shoulderHeightCaption, layout.notchFit],
    [layout.capsuleFit, layout.capsuleFitCaption],
    [layout.corners, layout.cornersCaption],
    [layout.resetShape],
    [layout.size, layout.sizeCaption],
    [layout.maxHeight, layout.customCaption, layout.size],
    [layout.outline, layout.outlineCaption],
    [layout.sideFigures, layout.sideFiguresCaption],
    [layout.sideNotices, layout.sideNoticesCaption, `${layout.sideNoticesCompact} ${layout.sideNoticesCard}`],
  ];
  layoutSettings.push(
    [layout.sectionTileStyle, `${layout.classicSectionTiles} ${layout.glassSectionTiles} Classic Glass`],
    [
      content.showSectionTileLabels,
      `${layout.sectionTileStyle} ${layout.classicSectionTiles} ${layout.glassSectionTiles}`,
    ],
  );
  return {
    general: [
      [t("s.languageLabel"), t("windows.settings.languageCaption")],
      [general.island, general.islandCaption],
      [t("windows.taskbar.showAs")],
      [t("windows.taskbar.position")],
      [t("windows.taskbar.offset"), t("windows.taskbar.offsetCaption")],
      [general.login, general.loginCaption],
      [t("s.updatesSection")],
      [t("s.autoCheckToggle")],
      [t("s.includeBetaUpdatesToggle"), t("s.includeBetaUpdatesCaption")],
    ],
    hooks: [[t("windows.hooks.repairTitle"), t("windows.hooks.repairHint")]],
    layout: layoutSettings,
    content: [
      [content.idleContent, content.idleContentCaption],
      [content.quickAccess],
      [content.defaultShortcuts, content.defaultShortcutsCaption],
      [content.sections],
      ...MODULES.map(({ id }): Setting => [moduleTitle(id), T.summaries[id]]),
      [content.downloadFolders, content.downloadFoldersCaption, moduleTitle("downloads")],
      [t("windows.settings.preferredPlayer"), undefined, moduleTitle("music")],
      [t("windows.settings.includeOtherPlayers"), undefined, moduleTitle("music")],
      [content.showPlayingMusic, content.showPlayingMusicCaption, moduleTitle("music")],
      [content.lyricsOnline, content.lyricsOnlineCaption, moduleTitle("music")],
      [content.hideTimerCountdown, content.hideTimerCountdownCaption, moduleTitle("timer")],
      [content.timerSound, content.timerSoundCaption, moduleTitle("timer")],
      [content.dragReveal, content.dragRevealCaption, moduleTitle("files")],
      [content.shelfRemoveAfterDrop, content.shelfRemoveAfterDropCaption, moduleTitle("files")],
      [content.shelfCloseAfterDrop, content.shelfCloseAfterDropCaption, moduleTitle("files")],
      [content.captureControls, content.captureControlsCaption, moduleTitle("tools")],
      [t("windows.settings.screenshotPreviewDuration"), undefined, moduleTitle("tools")],
      [t("windows.settings.dismissScreenshotPreviewOnFocusLoss"), undefined, moduleTitle("tools")],
      [content.quickToggles, content.quickTogglesCaption, moduleTitle("tools")],
      [content.colorFormat, content.colorFormatCaption, moduleTitle("tools")],
      [controls.brightnessSliders, controls.brightnessSlidersCaption, moduleTitle("controls")],
      [controls.keepAwakeFor, controls.keepAwakeForCaption, moduleTitle("controls")],
      [controls.shortcuts, controls.shortcutsCaption, moduleTitle("controls")],
      [mixer.lowerOnHeadphonesDisconnect, mixer.lowerOnHeadphonesDisconnectCaption, moduleTitle("mixer")],
      [mixer.switcher, mixer.switcherCaption, moduleTitle("mixer")],
      [clipboard.enable, clipboard.enableCaption, moduleTitle("clipboard")],
      [clipboard.includeImagesFiles, clipboard.includeImagesFilesCaption, moduleTitle("clipboard")],
      [clipboard.skipSensitive, clipboard.skipSensitiveCaption, moduleTitle("clipboard")],
      [clipboard.limit, undefined, moduleTitle("clipboard")],
      [clipboard.retention, clipboard.retentionCaption, moduleTitle("clipboard")],
      [clipboard.entrySize, clipboard.entrySizeCaption, moduleTitle("clipboard")],
      [clipboard.notice, clipboard.noticeCaption, moduleTitle("clipboard")],
      [system.interval, system.intervalCaption, moduleTitle("system")],
      [system.speedUnit, undefined, moduleTitle("system")],
      ...Object.values(system.metrics).map((title): Setting => [title, undefined, moduleTitle("system")]),
      [calendar.access, undefined, moduleTitle("calendar")],
      [calendar.countdown, calendar.countdownHint, moduleTitle("calendar")],
      [calendar.timeLeft, calendar.timeLeftHint, moduleTitle("calendar")],
      [calendar.weekNumbers, undefined, moduleTitle("calendar")],
      // An xAI API team's credit (#602): found by what its key and the money are called too.
      [
        t("grokAccount.teamCredit"),
        `Grok xAI management key prepaid balance billing ${t("grokAccount.teamExplanation")}`,
        moduleTitle("agents"),
      ],
      [sessions.bridge, sessions.bridgeCaption, moduleTitle("sessions")],
      [t("windows.settings.sessions.voice"), t("windows.settings.sessions.voiceCaption"), moduleTitle("sessions")],
      [sessions.previews, sessions.previewsCaption, moduleTitle("sessions")],
      [sessions.limits, sessions.limitsCaption, moduleTitle("sessions")],
      // Keep the computer awake while an agent works (#443): found by "sleep" too.
      [
        t("keepAwakeAutomation.agentWorkToggle"),
        `sleep ${t("keepAwakeAutomation.agentWorkCaption")}`,
        moduleTitle("sessions"),
      ],
      // Continue after the limit resets (#511): found by "limit", "continue" and "resume" too.
      [
        t("windows.settings.sessions.continueAfterLimit"),
        `limit continue resume ${t("windows.settings.sessions.continueAfterLimitCaption")}`,
        moduleTitle("sessions"),
      ],
      // Notifications away from the computer (#214): found by the channels' and the bot maker's
      // names too, and by its threads (BotFather's Threaded Mode).
      [
        t("windows.settings.sessions.phoneTitle"),
        `Telegram BotFather bot phone Discord webhook thread Threaded Mode voice note /diff /mode /usage ${t("windows.settings.sessions.phoneCaption")}`,
        moduleTitle("sessions"),
      ],
      // Discord's bot (#497): found by the names its setup uses too, the Developer Portal and
      // Message Content Intent among them. It lands on its own part of the section.
      [
        t("windows.settings.sessions.phoneDiscordTitle"),
        `Discord bot token Developer Portal Message Content Intent server channel thread ${t("windows.settings.sessions.phoneDiscordHint")}`,
        moduleTitle("sessions"),
      ],
      // /screen from the phone (#214): found by "screenshot" and "Telegram" too.
      [
        t("windows.settings.sessions.phoneScreenshots"),
        `Telegram screenshot ${t("windows.settings.sessions.phoneScreenshotsHint")}`,
        moduleTitle("sessions"),
      ],
      // Session sounds and their packs (#409): found by "sound", "pack", "ZIP" or "WAV".
      [
        t("windows.settings.sessions.sounds.packs"),
        `${t("windows.settings.sessions.sounds.title")} sound ZIP WAV ${t("windows.settings.sessions.sounds.caption")}`,
        moduleTitle("sessions"),
      ],
      [t("windows.settings.sessions.sounds.volume"), undefined, moduleTitle("sessions")],
      [content.watchSound, content.watchSoundCaption, moduleTitle("watch")],
      ["Place", "city location", moduleTitle("weather")],
      ["Temperature", "Celsius Fahrenheit", moduleTitle("weather")],
      ["Time format", "12-hour 24-hour", moduleTitle("weather")],
    ],
    activity: [
      [t("notchVoice.title")],
      [activity.timerCountdown, activity.timerCountdownCaption],
      [activity.downloadProgress],
      [activity.agents, activity.agentsCaption],
      [activity.trackChange, activity.trackChangeCaption],
      [activity.keepAwake, activity.keepAwakeCaption],
      [activity.volume, activity.volumeCaption],
    ],
    behavior: [
      [behavior.opening, behavior.openingCaption],
      [behavior.showActivity, behavior.showActivityCaption],
      [behavior.activation, behavior.activationCaption],
      [behavior.closing, behavior.closingCaption],
      [behavior.gestures, behavior.gesturesCaption],
      [behavior.reopening, behavior.reopeningCaption],
      [behavior.where, behavior.whereCaption],
      [behavior.hideFullscreen, behavior.hideFullscreenCaption],
      [behavior.makeRoom, behavior.makeRoomCaption],
      [behavior.captures, behavior.capturesCaption],
    ],
    festive: [
      [F.look, `${F.lookCaption} ${F.intro} Christmas`],
      [F.snow, F.snowCaption],
      [F.lights, F.lightsCaption],
      [F.outfits, `${F.outfitsCaption} ${t("notchClaudeSessions.hats.santaHat")}`],
      [F.visits, F.visitsCaption],
    ],
    mascot: [
      [T.mascot.hidesWhenIdle, T.mascot.hidesWhenIdleHint],
      [T.mascot.visits, T.mascot.visitsHint],
      [T.mascot.frequency],
      [T.mascot.reactions, T.mascot.reactionsHint],
    ],
    about: [
      [t("feedback.commandBug"), t("feedback.sectionCaption")],
      [t("diagnostics.attachTitle"), t("diagnostics.attachCaption")],
      [t("diagnostics.statsTitle"), t("diagnostics.statsCaption")],
      [t("feedback.commandFeature")],
      [t("diagnostics.windowTitle"), t("diagnostics.settingsCaption")],
      [t("s.viewOnGitHub")],
    ],
  };
}

function normalize(text: string): string {
  return text.toLowerCase().normalize("NFKD").replace(/\p{M}/gu, "").trim();
}

export function searchSettings(
  query: string,
  pages: readonly { id: SettingsPageId; label: string }[],
): SettingsResult[] {
  const phrase = normalize(query);
  if (!phrase) return [];
  const words = phrase.split(/\s+/);
  const catalog = settingsByPage();
  const results: { result: SettingsResult; rank: number }[] = [];

  for (const { id, label } of pages) {
    const entries: Setting[] = [[label], ...catalog[id]];
    for (const [index, [title, keywords = "", expander]] of entries.entries()) {
      if (index && title === label) continue;
      const name = normalize(title);
      const details = normalize(`${name} ${keywords} ${expander ?? ""}`);
      if (!words.every((word) => details.includes(word))) continue;
      const rank =
        name === phrase ? 0 : name.startsWith(phrase) ? 1 : words.every((word) => name.includes(word)) ? 2 : 3;
      results.push({
        result: { page: id, pageLabel: label, title, target: index ? title : undefined, expander },
        rank,
      });
    }
  }
  return results
    .sort((a, b) => a.rank - b.rank)
    .slice(0, 8)
    .map(({ result }) => result);
}
