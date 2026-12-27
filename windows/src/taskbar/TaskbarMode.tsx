// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import {
  BatteryLow,
  Bot,
  CircleCheck,
  Music2,
  Pause,
  Play,
  SkipBack,
  SkipForward,
  Sparkles,
  Timer,
} from "lucide-react";
import { useEffect, useLayoutEffect, useMemo, useRef, useState, type MouseEvent, type ReactNode } from "react";
import { useLocale, t } from "../i18n";
import { bridge } from "../shared/bridge";
import {
  useIsland,
  geometryOf,
  galleryColumns,
  modulesOf,
  compactActivities,
  showsTaskbarActivityPicker,
} from "../island/store";
import { headerMetrics, activityPickerLayout, activitySize } from "../island/geometry";
import { moduleInfo } from "../island/modules";
import { AgentFace } from "../shared/ui/AgentFace";
import { Expanded } from "../island/views/Expanded";
import { ActivityPicker } from "../island/views/ActivityPicker";
import { useSessions } from "../sessions/store";
import { presentedSnapshot } from "../sessions/presentation";
import { useMusic } from "../music/store";
import { Cover } from "../music/MusicPage";
import { useBattery } from "../island/battery";
import { batteryWarning } from "../island/lowBattery";
import { clearAreas } from "../island/surface/hits";
import { pageStyles } from "../island/MirrorSource";
import { placeWidget, probeTaskbar, TASKBAR_MIN_ROOM, unsupportedLayout, type TaskbarLayout } from "./probe";
import { taskbarShows } from "./shows";
import { ProviderMark, QuestionFill } from "../sessions/glyphs";
import { asksYou, sentenceText } from "../sessions/sentence";
import { SentenceWords } from "../sessions/SentenceLine";
import { S } from "../sessions/strings";
import { NoticeDetail } from "../island/NoticeDetail";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { onLinux } from "../shared/platform";
import "./taskbar.css";

/** Whether apps use the light theme (the page's prefers-color-scheme). */
function useAppsLight() {
  const query = "(prefers-color-scheme: light)";
  const [light, setLight] = useState(() => window.matchMedia(query).matches);
  useEffect(() => {
    const list = window.matchMedia(query);
    const change = () => setLight(list.matches);
    list.addEventListener("change", change);
    return () => list.removeEventListener("change", change);
  }, []);
  return light;
}

/** Text room of a sessions widget, whatever its lines say right now. */
const SESSION_TEXT = 150;

/** Each further mark of several agents' makes: a 20 px disc overlapping 5 px. */
const STACK_STEP = 15;

/** Room above the chooser's strip, which on the island sits against the screen edge. */
const PICKER_TOP = 8;
/** The chooser strip's thickness in the panel, the Mac's compact strip. */
const PICKER_STRIP = 32;

export function TaskbarMode({
  contextMenu,
}: {
  contextMenu?: { onContextMenu: (event: MouseEvent) => void; menu: ReactNode };
}) {
  useLocale();
  const state = useIsland();
  const widget = useRef<HTMLDivElement>(null);
  const reduce = useReducedMotion();
  const linux = onLinux();
  const appsLight = useAppsLight();
  const [layout, setLayout] = useState<TaskbarLayout>(unsupportedLayout);
  const sessions = useSessions((s) => presentedSnapshot(s));
  const sessionsLive = useSessions((s) => s.prefs.live);
  const sessionGrouping = useSessions((s) => s.prefs.grouping);
  const focusedSession = useSessions((s) => s.focused);
  const composingSession = useSessions((s) => s.composing);
  const awaySession = useSessions((s) => s.away !== null);
  const playback = useMusic((s) => s.playback);
  const battery = useBattery((s) => s.battery);
  // Notices and foreground changes may arrive while a permission is waiting.
  // They must not replace a chooser the person explicitly opened on the taskbar.
  const pickerVisible = showsTaskbarActivityPicker(state);
  const [panelMounted, setPanelMounted] = useState(false);
  const [panelOpen, setPanelOpen] = useState(false);
  const [showTooltip, setShowTooltip] = useState(false);
  const lastPanelWasPicker = useRef(false);
  const previousPanelHit = useRef<{
    x: number;
    y: number;
    width: number;
    height: number;
    topRadius: number;
    bottomRadius: number;
  } | null>(null);
  if (state.expanded || pickerVisible) lastPanelWasPicker.current = pickerVisible;
  const displayPicker = pickerVisible || (!state.expanded && panelMounted && lastPanelWasPicker.current);

  useEffect(() => {
    if (state.expanded || pickerVisible) {
      setPanelMounted(true);
      const frame = requestAnimationFrame(() => setPanelOpen(true));
      return () => cancelAnimationFrame(frame);
    }
    setPanelOpen(false);
    const timeout = window.setTimeout(() => setPanelMounted(false), 170);
    return () => window.clearTimeout(timeout);
  }, [state.expanded, pickerVisible]);

  useEffect(() => {
    clearAreas();
    let live = true;
    let busy = false;
    const update = () => {
      if (busy) return;
      busy = true;
      void probeTaskbar()
        .then((next) => {
          if (live) setLayout((old) => (JSON.stringify(old) === JSON.stringify(next) ? old : next));
        })
        .finally(() => {
          busy = false;
        });
    };
    update();
    const timer = window.setInterval(update, 1000);
    return () => {
      live = false;
      window.clearInterval(timer);
    };
  }, []);

  const scale = state.devicePixelRatio || 1;
  // The taskbar's theme where the shell tells it (Windows), else the apps'.
  const lightTaskbar = layout.lightTaskbar ?? appsLight;
  const y = layout.y / scale;
  const barHeight = layout.height / scale;
  const height = Math.max(24, barHeight - 8);
  const showSessions = sessionsLive && modulesOf(state).includes("sessions");
  const waiting = showSessions ? sessions.counts.waiting : 0;
  const working = showSessions ? sessions.counts.working : 0;
  // A finished turn shows for as long as its notice would on the island.
  const finished = state.notice?.session?.event === "finished" ? state.notice : null;
  const shown = taskbarShows({
    waiting,
    working,
    finished: showSessions && !!finished,
    picked: state.pickedActivity && state.activities[state.pickedActivity] ? state.pickedActivity : null,
    agents: !!state.activities.agents,
    music: playback ? (playback.isPlaying ? "playing" : "paused") : null,
    timer: !!state.activities.timer,
    batteryLow: batteryWarning(battery, state.settings) === "low",
  });
  const musicTop = shown.kind === "music";
  const otherModule = shown.kind === "activity" ? state.activities[shown.id]?.opens : undefined;
  // The session the widget speaks for: the one asking, else the one working.
  const lead =
    shown.kind === "waiting"
      ? sessions.sessions.find((x) => x.phase === "waitingPermission" || x.phase === "waitingInput")
      : shown.kind === "sessions"
        ? sessions.sessions.find((x) => x.phase === "runningTool" || x.phase === "generating")
        : shown.kind === "done"
          ? sessions.sessions.find((x) => x.id === finished?.session?.id)
          : undefined;
  // Several agents of different makes: up to three of their marks, the lead's first.
  const inPhase = (x: (typeof sessions.sessions)[number]) =>
    shown.kind === "waiting"
      ? x.phase === "waitingPermission" || x.phase === "waitingInput"
      : x.phase === "runningTool" || x.phase === "generating";
  const brands =
    shown.kind === "waiting" || shown.kind === "sessions"
      ? [...new Set([lead?.provider, ...sessions.sessions.filter(inPhase).map((x) => x.provider)])]
          .filter((x): x is NonNullable<typeof x> => !!x)
          .slice(0, 3)
      : [];
  const label =
    shown.kind === "waiting"
      ? waiting > 1
        ? `${waiting} ${t("windows.taskbar.waiting")}`
        : lead?.phase === "waitingInput"
          ? S.waitingInput
          : S.waitingPermission
      : shown.kind === "sessions"
        ? working
          ? `${working} ${t("windows.taskbar.working")}`
          : t("module.sessions")
        : shown.kind === "done"
          ? finished?.title || S.finishedNotice
          : shown.kind === "agents"
            ? t("notchAgents.title")
            : shown.kind === "music"
              ? playback?.title || t("activity.music")
              : shown.kind === "timer"
                ? t("notchActivities.timer")
                : shown.kind === "battery"
                  ? t("notch.lowBattery")
                  : shown.kind === "activity" && otherModule
                    ? shown.id === "music"
                      ? t("activity.music")
                      : t(`module.${otherModule}`)
                    : t("windows.taskbar.brand");
  // The second line: the artist, what the asking or working session does, or
  // how long the finished turn took.
  // An ask handed back to the terminal (Qwen's hook lets go after 60 s) keeps
  // waiting with no request of its own: the running tool, else the session.
  const toolLine = (use?: { tool?: string; name?: string; summary?: string }) =>
    use ? [use.tool ?? use.name, use.summary].filter(Boolean).join(" · ") : "";
  const subtitle = musicTop
    ? playback?.artist || playback?.album || playback?.sourceName || ""
    : shown.kind === "waiting"
      ? toolLine(lead?.permission) || toolLine(lead?.currentTool) || (lead?.name ?? "")
      : shown.kind === "sessions"
        ? lead?.currentTool
          ? [lead.currentTool.name, lead.currentTool.summary].filter(Boolean).join(" · ")
          : (lead?.name ?? "")
        : shown.kind === "done"
          ? // The session's name above, "Done after 4m 24s" (or "Done") below.
            finished?.detail || S.finishedNotice
          : "";
  // A new state slides in; a new song does too, a changing count does not.
  const stateKey = musicTop ? `music:${playback?.title ?? ""}` : shown.kind;
  const OtherIcon = otherModule ? moduleInfo(otherModule).icon : Sparkles;
  const textWidth = Array.from(label).reduce((sum, char) => sum + (char.codePointAt(0)! > 0x2e80 ? 12 : 7), 0);
  const artist = subtitle;
  const artistWidth = Array.from(artist).reduce((sum, char) => sum + (char.codePointAt(0)! > 0x2e80 ? 11 : 6), 0);
  const room = placeWidget(layout, scale, state.settings.taskbarSide, "apps", 0, 0).room;
  const sessionLike = shown.kind === "waiting" || shown.kind === "sessions" || shown.kind === "done";
  const roomy = room - 12 >= 104 + Math.max(textWidth, artistWidth) + 64;
  // Previous and next join Play/Pause when the free space allows all three.
  const skipButtons = musicTop && roomy;
  const preferred = Math.min(
    skipButtons ? 384 : 320,
    musicTop
      ? 104 + Math.max(textWidth, artistWidth) + (skipButtons ? 64 : 0)
      : sessionLike
        ? // The running tool changes every few seconds: a width that followed
          // it moved the widget and the panel above it. Sessions and asks keep
          // one width (three marks' worth); a longer line is cut.
          46 + STACK_STEP * 2 + SESSION_TEXT
        : 46 + Math.max(textWidth, Math.min(artistWidth, 220)),
  );
  const availableWidth = Math.min(preferred, Math.max(0, room - 12));
  const compact = availableWidth < 90;
  const width = compact ? 40 : availableWidth;
  // Too tight for "2 waiting": the count alone beside the marks.
  const stackRoom = brands.length > 1 && !compact ? STACK_STEP * (brands.length - 1) : 0;
  const shortLabel =
    (shown.kind === "waiting" || shown.kind === "sessions") &&
    !compact &&
    availableWidth < 46 + stackRoom + textWidth &&
    (shown.kind === "waiting" ? waiting : working) > 0;
  const widgetLabel = shortLabel ? String(shown.kind === "waiting" ? waiting : working) : label;
  const visible =
    state.settings.enabled &&
    layout.supported &&
    room >= TASKBAR_MIN_ROOM &&
    width >= 40 &&
    y >= 0 &&
    y + barHeight <= state.screen.height;
  const { left } = placeWidget(
    layout,
    scale,
    state.settings.taskbarSide,
    state.settings.taskbarAlign,
    state.settings.taskbarOffset,
    width,
  );
  const top = y + Math.max(2, (barHeight - height) / 2);
  const naturalWidth = moduleInfo(state.selected).naturalWidth;
  // The chooser floats in the panel with no capsule outline around its strip:
  // give the strip the Mac's 32 pt thickness with no outline inset, so marks
  // reach the Mac's share of it (20 of 32) beside the counts.
  const pickerGeometry = {
    ...geometryOf({
      ...state,
      settings: { ...state.settings, silhouette: "capsule", layout: "custom", customWidth: 500 },
    }),
    stripHeight: PICKER_STRIP,
    floatingGap: 0,
  };
  const pickerLayout = activityPickerLayout(
    pickerGeometry,
    compactActivities(state).map((id) => {
      const activity = state.activities[id]!;
      return activitySize(pickerGeometry, activity.wing, activity.capsuleContent);
    }),
  );
  const preferredPanelWidth =
    state.selected === "music" && !state.showingSections
      ? 440
      : state.sessionsEnlarged && state.selected === "sessions"
        ? 920
        : Math.max(500, naturalWidth ? naturalWidth + 56 : 500);
  const panelWidth = Math.min(
    displayPicker ? pickerLayout.size.width : preferredPanelWidth + (state.showingSections ? 24 : 0),
    state.screen.width - 24,
  );
  const geometry = useMemo(
    () =>
      geometryOf({
        ...state,
        settings: { ...state.settings, silhouette: "capsule", layout: "custom", customWidth: panelWidth },
      }),
    [state.settings, state.screen, state.devicePixelRatio, panelWidth],
  );
  const groupCount =
    sessionGrouping === "none"
      ? 0
      : new Set(sessions.sessions.map((s) => (sessionGrouping === "agent" ? s.provider : s.project))).size;
  const compactSessionList =
    state.selected === "sessions" && !focusedSession && !composingSession && !awaySession && waiting === 0;
  const listHeight = Math.min(264, Math.max(82, sessions.sessions.length * 52 + groupCount * 30 + 10));
  const galleryRows = Math.min(3, Math.max(1, Math.ceil(modulesOf(state).length / galleryColumns(panelWidth - 56))));
  const contentHeight = state.showingSections
    ? galleryRows * 100 + (galleryRows - 1) * 10
    : compactSessionList
      ? listHeight
      : (state.pageContent[state.selected] ?? (state.selected === "sessions" ? 300 : 220));
  const header = headerMetrics(geometry, true);
  const panelHeight = Math.min(
    displayPicker
      ? pickerLayout.size.height + PICKER_TOP
      : header.headerTopInset + header.headerChromeHeight + contentHeight,
    Math.max(120, y - 20),
  );
  const fittedContentHeight = Math.min(
    contentHeight,
    Math.max(72, panelHeight - header.headerTopInset - header.headerChromeHeight),
  );
  // The panel stays where it opened while it is open, even if the widget
  // under it changes width (a new song, an ask arriving).
  const anchor = useRef<number | null>(null);
  if (!panelMounted) anchor.current = null;
  else anchor.current ??= left + width / 2;
  const center = anchor.current ?? left + width / 2;
  const panelLeft = Math.max(12, Math.min(state.screen.width - panelWidth - 12, center - panelWidth / 2));
  const panelTop = Math.max(8, y - panelHeight - 8);
  const panelVisible = visible && panelMounted && panelHeight >= (displayPicker ? 80 : 120);
  // The turn that just ended says in full what it did and wants (#658).
  const said = shown.kind === "done" && lead ? sentenceText(lead) : "";
  const asks = shown.kind === "done" && !!lead && asksYou(lead);
  const tooltipText = [label, subtitle, said].filter(Boolean).join(" — ");
  const tooltipWidth = Math.min(320, Math.max(80, Array.from(tooltipText).length * 7 + 24));
  const tooltipLeft = Math.max(8, Math.min(state.screen.width - tooltipWidth - 8, left + width / 2 - tooltipWidth / 2));
  const activeModule =
    shown.kind === "waiting" || shown.kind === "sessions"
      ? "sessions"
      : shown.kind === "agents"
        ? "agents"
        : shown.kind === "music"
          ? "music"
          : shown.kind === "timer"
            ? "timer"
            : shown.kind === "battery"
              ? "system"
              : otherModule;

  const mirrorInfo = useRef({
    enabled: false,
    width: 0,
    height: 0,
    side: state.settings.taskbarSide,
    align: state.settings.taskbarAlign,
    offset: state.settings.taskbarOffset,
  });
  mirrorInfo.current = {
    enabled: visible && state.settings.taskbarDisplay === "all",
    width,
    height,
    side: state.settings.taskbarSide,
    align: state.settings.taskbarAlign,
    offset: state.settings.taskbarOffset,
  };
  useEffect(() => {
    let last = "";
    const send = () => {
      const info = mirrorInfo.current;
      const frame =
        info.enabled && widget.current
          ? {
              html: widget.current.outerHTML,
              ...pageStyles(),
              width: info.width,
              height: info.height,
              hit: {
                x: 0,
                y: 0,
                width: info.width,
                height: info.height,
                topRadius: 8,
                bottomRadius: 8,
              },
              taskbar: true,
              taskbarSide: info.side,
              taskbarAlign: info.align,
              taskbarOffset: info.offset,
            }
          : null;
      const key = JSON.stringify(frame);
      if (key !== last) {
        last = key;
        void bridge.setMirrorFrame(frame);
      }
    };
    send();
    const timer = window.setInterval(send, 250);
    return () => {
      window.clearInterval(timer);
      void bridge.setMirrorFrame(null);
    };
  }, []);

  useLayoutEffect(() => {
    let gap: (typeof rects)[number] | null = null;
    const rects = visible ? [{ x: left, y: top, width, height, topRadius: 8, bottomRadius: 8 }] : [];
    if (panelVisible) {
      const panelHit = {
        x: panelLeft,
        y: panelTop,
        width: panelWidth,
        height: panelHeight,
        topRadius: 24,
        bottomRadius: 24,
      };
      rects.push(panelHit);
      const previous = previousPanelHit.current;
      if (
        previous &&
        (previous.x !== panelHit.x ||
          previous.y !== panelHit.y ||
          previous.width !== panelHit.width ||
          previous.height !== panelHit.height)
      ) {
        // CSS animates the old and new bounds for 200ms. Keep both interactive
        // until the drawn panel catches up with its final hit rectangle.
        rects.push(previous);
      }
      previousPanelHit.current = panelHit;
      // The visible 8px gap belongs to the same interaction. Crossing it must
      // not briefly hand pointer input to the window behind the panel.
      gap = {
        x: left,
        y: panelTop + panelHeight,
        width,
        height: Math.max(0, top - panelTop - panelHeight),
        topRadius: 0,
        bottomRadius: 0,
      };
      rects.push(gap);
    } else previousPanelHit.current = null;
    // On X11 the window is cut to what is drawn, and the transparent gap would
    // show as a band (black without a compositor): it answers to the pointer
    // but is not drawn.
    const drawn = (list: typeof rects) => (linux ? list.filter((rect) => rect !== gap) : list);
    void bridge.setHitRects(rects, drawn(rects));
    if (rects.length < 4) return;
    const settledRects = [rects[0]!, rects[1]!, rects[3]!];
    const settled = window.setTimeout(() => void bridge.setHitRects(settledRects, drawn(settledRects)), 220);
    return () => window.clearTimeout(settled);
  }, [visible, left, top, width, height, panelVisible, panelLeft, panelTop, panelWidth, panelHeight]);

  if (!visible) return null;
  return (
    <div className={`tb-root${linux ? " is-linux" : ""}`} onContextMenu={contextMenu?.onContextMenu}>
      <div
        ref={widget}
        className={`tb-widget is-${shown.kind}${lightTaskbar ? " is-light" : ""}`}
        style={{ left, top, width, height }}
        onMouseEnter={() => setShowTooltip(true)}
        onMouseLeave={() => setShowTooltip(false)}
        onFocus={() => setShowTooltip(true)}
        onBlur={(event) => {
          if (!event.currentTarget.contains(event.relatedTarget)) setShowTooltip(false);
        }}
      >
        <button
          type="button"
          className="tb-open"
          aria-label={`${t("windows.taskbar.openPanel")}: ${tooltipText}`}
          onClick={() => {
            if (state.expanded) state.collapse();
            // An ask goes straight to its card, as the island's notice does.
            else if (shown.kind === "waiting") state.open("sessions");
            else {
              const choices = compactActivities(state);
              if (choices.length > 1)
                state.selectCompactActivity(
                  state.pickedActivity && choices.includes(state.pickedActivity) ? state.pickedActivity : choices[0]!,
                );
              else state.open(activeModule);
            }
          }}
        >
          <AnimatePresence mode="popLayout" initial={false}>
            <motion.span
              key={stateKey}
              className="tb-state"
              initial={reduce ? { opacity: 0 } : { opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              exit={reduce ? { opacity: 0 } : { opacity: 0, y: -8 }}
              transition={{ duration: reduce ? 0 : 0.2, ease: [0.2, 0.8, 0.2, 1] }}
            >
              <span
                className={`tb-icon is-${shown.kind}${asks ? " is-asking" : ""}${brands.length > 1 && !compact ? " is-stack" : ""}`}
              >
                {brands.length > 1 && !compact ? (
                  <>
                    {shown.kind === "waiting" ? <span className="tb-halo" aria-hidden /> : null}
                    <span className="tb-stack">
                      {brands.map((provider, index) => (
                        <span
                          key={provider}
                          className="tb-stack-mark"
                          // The lead's mark on top, each next one beneath it.
                          style={{ zIndex: brands.length - index }}
                        >
                          <ProviderMark provider={provider} size={13} working={shown.kind === "sessions"} />
                        </span>
                      ))}
                    </span>
                  </>
                ) : shown.kind === "waiting" ? (
                  <>
                    <span className="tb-halo" aria-hidden />
                    <ProviderMark provider={lead?.provider ?? "claude"} size={17} />
                  </>
                ) : shown.kind === "sessions" ? (
                  lead ? (
                    <ProviderMark provider={lead.provider} size={17} working />
                  ) : (
                    <AgentFace size={18} aria-hidden />
                  )
                ) : shown.kind === "done" ? (
                  asks ? (
                    <QuestionFill size={18} aria-hidden />
                  ) : (
                    <CircleCheck size={18} aria-hidden />
                  )
                ) : shown.kind === "agents" ? (
                  <Bot size={18} aria-hidden />
                ) : shown.kind === "music" ? (
                  playback?.artwork ? (
                    <Cover src={playback.artwork} size={compact ? 18 : Math.min(28, height - 8)} radius={5} />
                  ) : (
                    <Music2 size={18} aria-hidden />
                  )
                ) : shown.kind === "timer" ? (
                  <Timer size={18} aria-hidden />
                ) : shown.kind === "battery" ? (
                  <BatteryLow size={18} aria-hidden />
                ) : (
                  <OtherIcon size={18} aria-hidden />
                )}
              </span>
              {!compact ? (
                subtitle && width >= 150 && height >= 34 ? (
                  <span className="tb-music-meta">
                    <span className="tb-music-title">{widgetLabel}</span>
                    <span className="tb-music-artist">
                      {shown.kind === "done" && finished?.detail ? <NoticeDetail notice={finished} /> : subtitle}
                    </span>
                  </span>
                ) : (
                  <span className="tb-label">{widgetLabel}</span>
                )
              ) : null}
            </motion.span>
          </AnimatePresence>
        </button>
        {musicTop && width >= 130 ? (
          <span className="tb-controls">
            {skipButtons ? (
              <button
                type="button"
                className="tb-play"
                data-music-command="previous"
                data-source={playback?.source}
                aria-label={t("windows.taskbar.previous")}
                onClick={() => void useMusic.getState().command("previous")}
              >
                <SkipBack size={14} fill="currentColor" aria-hidden />
              </button>
            ) : null}
            <button
              type="button"
              className="tb-play"
              data-music-command="toggle"
              data-source={playback?.source}
              aria-label={playback?.isPlaying ? t("windows.taskbar.pause") : t("windows.taskbar.play")}
              onClick={() => void useMusic.getState().command("toggle")}
            >
              {playback?.isPlaying ? (
                <Pause size={15} fill="currentColor" aria-hidden />
              ) : (
                <Play size={15} fill="currentColor" aria-hidden />
              )}
            </button>
            {skipButtons ? (
              <button
                type="button"
                className="tb-play"
                data-music-command="next"
                data-source={playback?.source}
                aria-label={t("windows.taskbar.next")}
                onClick={() => void useMusic.getState().command("next")}
              >
                <SkipForward size={14} fill="currentColor" aria-hidden />
              </button>
            ) : null}
          </span>
        ) : null}
      </div>
      {showTooltip && !state.expanded && !state.activityPickerOpen && !panelMounted ? (
        <div className="tb-tooltip" role="tooltip" style={{ left: tooltipLeft, top: top - 12, width: tooltipWidth }}>
          <div className="tb-tooltip-line">{[label, subtitle].filter(Boolean).join(" — ")}</div>
          {said ? <SentenceWords said={lead?.sentence?.said} ask={lead?.sentence?.ask} lines={3} /> : null}
        </div>
      ) : null}
      {panelVisible ? (
        <div
          className={`tb-panel${panelOpen ? " tb-panel-open" : ""}`}
          style={{ left: panelLeft, top: panelTop, width: panelWidth, height: panelHeight }}
        >
          <div
            className="tb-panel-content"
            key={displayPicker ? "picker" : state.showingSections ? "sections" : state.selected}
          >
            {displayPicker ? (
              <ActivityPicker
                geometry={pickerGeometry}
                size={{ width: panelWidth, height: panelHeight }}
                visible
                openOnReselect
              />
            ) : (
              <Expanded
                geometry={geometry}
                size={{ width: panelWidth, height: panelHeight }}
                hasRow
                contentHeightOverride={fittedContentHeight}
              />
            )}
          </div>
        </div>
      ) : null}
      {contextMenu?.menu}
    </div>
  );
}
