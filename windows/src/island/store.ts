// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The island's state machine (NotchService.swift; spec 01-shell §2). The
// store holds what the island presents; `presentation` turns that into the
// one thing drawn and its size, and the surface animates between them.

import type { LucideIcon } from "lucide-react";
import { create } from "zustand";
import {
  activitySize,
  activityPickerLayout,
  contentInsets,
  type Edge,
  edgeLayoutGeometry,
  expandedHeight,
  expandedWidth,
  type Geometry,
  type GeometryInput,
  hoverPulse,
  makeGeometry,
  notificationPreviewSize,
  peekSize,
  restingSize,
} from "./geometry";
import type { Size } from "./motion";
import { type ModuleId, moduleInfo, visibleModules } from "./modules";
import { noteSectionOpened } from "./usageStats";
import {
  DEFAULT_SETTINGS,
  hoverExpands,
  type IdleContent,
  type IslandSettings,
  opensOnHover,
  sectionEnabled,
} from "./settings";
import type { Provider, SessionEvent } from "../sessions/types";
import type { WaitingRequest } from "../sessions/waitingSound";
import type { MascotReaction } from "../mascot/model";

export interface Notice {
  id: string;
  /** Same-kind notices replace each other without a new resize (value bursts). */
  kind: string;
  title: string;
  detail?: string;
  /** What a finished turn did and wants, under the line (#658). */
  sentence?: { facts?: string; said?: string; ask?: string };
  /** The end of `detail` drawn in a colour of its own, as "2 open" after "Done after 4m" (#404). */
  accent?: { text: string; color: string };
  /** 3 levels · 2 timer, watch, sessions · 1 battery, notifications, agents · 0 clipboard, downloads, track. */
  priority: number;
  /** Seconds on screen. */
  duration: number;
  opens?: ModuleId;
  /** A picture in the symbol slot (a song's cover). */
  image?: string;
  /** A local source-app icon if Windows' supplied image cannot be decoded. */
  imageFallback?: string;
  /** Downloads: 0..1 for known totals; null for an unknown size. */
  progress?: number | null;
  audio?: { muted: boolean; deafened: boolean; level: number };
  /** A glyph in the symbol slot, and a colour for it and the title (the timer's orange). */
  icon?: LucideIcon;
  tint?: string;
  /** The session a sessions notice is about: its Clawd stands in the symbol slot (NotchNotice.sessionID). */
  session?: { id: string; provider: Provider; event: SessionEvent["kind"] };
  /** The sessions' requests this notice names, so none is named twice while it is up (NotchNotice.asks). */
  asks?: WaitingRequest[];
  /** What a mirrored notification preview shows: the pointer holds the banner and opens it (NotchNotice.notification). */
  notification?: {
    id: number;
    app: string;
    sender?: string;
    body?: string;
    image?: string;
    aumid: string;
    time: number;
    /** A Discord message opens the Discord island: who wrote, where, and whether it can be answered there. */
    discord?: { name: string; place?: string; canReply: boolean };
  };
  /** Runs once a tap has opened `opens`: a session notice focuses its session. */
  onOpen?: () => void;
  /** A tap does this and leaves the island closed (an update opens its release page). */
  onTap?: () => void;
  /** With the companion on, it stands in the symbol slot and plays this (NotchNotice.mascot). */
  mascot?: MascotReaction;
}

/** Live activities in the Mac's priority order (NotchSupport.swift:1791-1799). */
export const ACTIVITY_ORDER = [
  "recording",
  "timer",
  "watch",
  "microphone",
  "downloads",
  "sessions",
  "agents",
  "calendar",
  "music",
  "keepAwake",
] as const;
export type ActivityId = (typeof ACTIVITY_ORDER)[number];

export interface ActivitySpec {
  urgent?: boolean;
  /** Width each wing needs beside the camera, before the section's clamp. */
  wing: number;
  /** The capsule's one-row content width. */
  capsuleContent?: number;
  /** Clicking the strip opens this section. */
  opens: ModuleId;
}

/** What keeps an opened Discord message up once the pointer has left it: a reply being written, or on its way. */
export type ReplyHold = "writing" | "sending";

export interface IslandState {
  autoPresentAllowed: boolean;
  attentionFullscreen: boolean;
  settings: IslandSettings;
  screen: Size;
  devicePixelRatio: number;

  expanded: boolean;
  /** Temporary screenshot presentation; not a navigable section. */
  capturePreview: string | null;
  /** The rows of the list the preview shows under its picture, which make it taller; 0 while it shows none (#659). */
  captureSending: number;
  /** A preview kept while another screenshot is taken to go with its picture. */
  captureAside: string | null;
  showCapturePreview(id: string): void;
  dismissCapturePreview(id: string): void;
  openedByHover: boolean;
  clickedSinceOpening: boolean;
  pinned: boolean;
  peeking: boolean;
  showingSections: boolean;
  sectionQuery: string;
  selected: ModuleId;
  sessionsEnlarged: boolean;
  /** The pointer is over the island. */
  inside: boolean;
  hoverEmphasized: boolean;
  /** Closed with the pointer inside: hover cannot open again until it leaves. */
  hoverSuppressed: boolean;
  notice: Notice | null;
  noticeExpanded: boolean;
  replyHold: ReplyHold | null;
  setReplyHold(hold: ReplyHold | null): void;
  activities: Partial<Record<ActivityId, ActivitySpec>>;
  /** The activity the person picked from the picker, while it lasts. */
  pickedActivity: ActivityId | null;
  activityPickerOpen: boolean;
  /** Bumped by each open so the window asks for keyboard focus. */
  focusRequest: number;
  /** Pages with a height of their own (music, timer, controls) report it here. */
  pageContent: Partial<Record<ModuleId, number>>;
  pageFitsWidth: Partial<Record<ModuleId, boolean>>;
  setPageContent(module: ModuleId, height: number | null, fitWidth?: boolean): void;
  /** A drag is over the closed island: it shows where to drop (notchDragReveal). */
  dropHint: boolean;
  setDropHint(on: boolean): void;
  /** A dialog of the island's is up: a click outside must not close it (keepFileInteractionOpen). */
  held: boolean;
  setHeld(held: boolean): void;

  setScreen(screen: Size, devicePixelRatio: number): void;
  /** `automatic` marks the island opening by itself (a session asking): the usage stats count only the person's visits. */
  open(
    module?: ModuleId,
    opts?: { takeFocus?: boolean; sections?: boolean; byHover?: boolean; automatic?: boolean },
  ): void;
  collapse(): void;
  toggle(): void;
  clickClosed(): void;
  activateActivity(id: ActivityId): boolean;
  selectCompactActivity(id: ActivityId): void;
  dismissActivityPicker(): void;
  pointerEnter(): void;
  pointerExit(): void;
  select(module: ModuleId): void;
  toggleSections(): void;
  setSectionQuery(query: string): void;
  stepBack(): void;
  setPinned(pinned: boolean): void;
  showNotice(notice: Notice): boolean;
  dismissNotice(id?: string): void;
  /** A preview's control acted: its notice goes, and the pointer left there must not open the island. */
  settleNotice(id: string): void;
  setActivity(id: ActivityId, spec: ActivitySpec | null): void;
}

let hoverTimer: ReturnType<typeof setTimeout> | undefined;
let exitTimer: ReturnType<typeof setTimeout> | undefined;
let noticeTimer: ReturnType<typeof setTimeout> | undefined;

/** Opens the activity choices on the strip that shows now, keeping the pointer's island where it is. */
function showChoices() {
  const s = useIsland.getState();
  const choices = compactActivities(s);
  const shown = visibleActivity(s);
  useIsland.setState({
    activityPickerOpen: true,
    pickedActivity: shown && choices.includes(shown) ? shown : (choices[0] ?? null),
    peeking: false,
    hoverEmphasized: false,
  });
}

function clearHoverTimers() {
  clearTimeout(hoverTimer);
  clearTimeout(exitTimer);
  hoverTimer = exitTimer = undefined;
}

function scheduleNoticeDismissal(notice: Notice) {
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => useIsland.getState().dismissNotice(notice.id), notice.duration * 1000);
}

/** A mirrored banner the pointer can hold: on screen and not hidden until hover (NotchService.holdsNotification). */
function holdsNotification(s: IslandState): boolean {
  return !!s.notice?.notification && !s.expanded && !s.dropHint && s.settings.opening !== "hiddenUntilHover";
}

/**
 * The banner waits under the pointer, and a deliberate hover opens it in place (NotchService.holdNotification).
 * A Discord message opens this way with opening set to click as well: the banner names no text, and it is
 * gone before a click could lead anywhere but the inbox.
 */
function holdNotification() {
  const s = useIsland.getState();
  clearTimeout(noticeTimer);
  clearTimeout(hoverTimer);
  noticeTimer = hoverTimer = undefined;
  if (s.noticeExpanded || s.hoverSuppressed || s.attentionFullscreen) return;
  if (!opensOnHover(s.settings) && !s.notice?.notification?.discord) return;
  const id = s.notice?.id;
  hoverTimer = setTimeout(() => {
    const now = useIsland.getState();
    if (!now.inside || now.pinned || now.held || now.notice?.id !== id || !holdsNotification(now)) return;
    useIsland.setState({ peeking: false, noticeExpanded: true });
  }, s.settings.hoverDelay * 1000);
}

/**
 * Leaving closes an opened preview, unless a reply is being written in it; a banner only held gets its full
 * time again (NotchService.releaseNotification).
 */
function releaseNotification() {
  const s = useIsland.getState();
  if (!s.notice?.notification) return;
  if (s.noticeExpanded) {
    if (!s.replyHold) s.dismissNotice();
  } else if (noticeTimer === undefined) scheduleNoticeDismissal(s.notice);
}

export function modulesOf(state: Pick<IslandState, "settings">): ModuleId[] {
  const s = state.settings;
  return visibleModules(s.moduleOrder, s.hiddenModules, (id) => sectionEnabled(s, id));
}

export const useIsland = create<IslandState>()((set, get) => ({
  autoPresentAllowed: false,
  attentionFullscreen: false,
  settings: DEFAULT_SETTINGS,
  screen: { width: 1920, height: 1080 },
  devicePixelRatio: 1,

  expanded: false,
  capturePreview: null,
  captureSending: 0,
  captureAside: null,
  showCapturePreview(id) {
    get().open("tools", { takeFocus: false });
    set({ capturePreview: id, captureSending: 0 });
  },
  dismissCapturePreview(id) {
    if (get().capturePreview === id) get().collapse();
  },
  openedByHover: false,
  clickedSinceOpening: false,
  pinned: false,
  peeking: false,
  showingSections: false,
  sectionQuery: "",
  selected: "sessions",
  sessionsEnlarged: false,
  inside: false,
  hoverEmphasized: false,
  hoverSuppressed: false,
  notice: null,
  noticeExpanded: false,
  replyHold: null,
  activities: {},
  pickedActivity: null,
  activityPickerOpen: false,
  focusRequest: 0,
  pageContent: {},
  pageFitsWidth: {},
  dropHint: false,
  held: false,

  setPageContent: (module, height, fitWidth = false) =>
    set((s) => {
      if (s.pageContent[module] === (height ?? undefined) && !!s.pageFitsWidth[module] === fitWidth) return s;
      const pageContent = { ...s.pageContent };
      if (height === null) delete pageContent[module];
      else pageContent[module] = height;
      return { pageContent, pageFitsWidth: { ...s.pageFitsWidth, [module]: height !== null && fitWidth } };
    }),

  setScreen: (screen, devicePixelRatio) => set({ screen, devicePixelRatio }),

  setDropHint: (dropHint) => set({ dropHint }),
  setHeld: (held) => {
    if (held) clearHoverTimers();
    set({ held });
  },

  setReplyHold(replyHold) {
    const s = get();
    if (s.replyHold === replyHold) return;
    set({ replyHold });
    if (replyHold || s.inside || !s.noticeExpanded) return;
    // Nothing keeps it any more and the pointer left before: it closes as if it left now.
    clearTimeout(exitTimer);
    exitTimer = setTimeout(() => {
      if (!get().inside) releaseNotification();
    }, s.settings.closeDelay * 1000);
  },

  open(module, opts = {}) {
    const s = get();
    if (!s.settings.enabled) return;
    clearHoverTimers();
    const modules = modulesOf(s);
    let selected = module ?? s.selected;
    if (!module && !s.expanded && s.settings.returnHome && s.settings.homeModule !== "explore") {
      selected = s.settings.homeModule;
    }
    if (!modules.includes(selected)) selected = modules[0] ?? "controls";
    const sections =
      opts.sections ?? (!module && !s.expanded && s.settings.returnHome && s.settings.homeModule === "explore");
    const visits = !opts.automatic && !sections && (!s.expanded || s.selected !== selected || s.showingSections);
    set({
      expanded: true,
      capturePreview: null,
      activityPickerOpen: false,
      peeking: false,
      selected,
      showingSections: sections,
      sectionQuery: sections ? s.sectionQuery : "",
      openedByHover: s.expanded ? s.openedByHover : (opts.byHover ?? false),
      clickedSinceOpening: s.expanded ? s.clickedSinceOpening : false,
      hoverEmphasized: false,
      dropHint: false,
      notice: null,
      noticeExpanded: false,
      replyHold: null,
      sessionsEnlarged: selected === "sessions" ? s.sessionsEnlarged : false,
      focusRequest: opts.takeFocus === false ? s.focusRequest : s.focusRequest + 1,
    });
    if (visits) noteSectionOpened(selected);
  },

  collapse() {
    clearHoverTimers();
    const s = get();
    if (s.noticeExpanded) {
      clearTimeout(noticeTimer);
      noticeTimer = undefined;
    }
    set({
      expanded: false,
      capturePreview: null,
      held: false,
      activityPickerOpen: false,
      peeking: false,
      pinned: false,
      showingSections: false,
      sectionQuery: "",
      sessionsEnlarged: false,
      notice: s.noticeExpanded ? null : s.notice,
      noticeExpanded: false,
      replyHold: null,
      hoverEmphasized: false,
      hoverSuppressed: s.inside,
    });
  },

  toggle() {
    if (get().expanded) get().collapse();
    else get().open();
  },

  clickClosed() {
    const s = get();
    if (s.expanded) {
      set({ clickedSinceOpening: true });
      return;
    }
    if (s.notice) {
      const { opens, onOpen, onTap } = s.notice;
      s.dismissNotice();
      if (onTap) {
        onTap();
        return;
      }
      get().open(opens);
      // Only once its section is really shown: a hidden one opens another.
      if (get().expanded && get().selected === opens) onOpen?.();
      return;
    }
    const choices = compactActivities(s);
    if (choices.length > 1) {
      get().activateActivity(s.pickedActivity && choices.includes(s.pickedActivity) ? s.pickedActivity : choices[0]!);
      return;
    }
    get().open();
  },

  activateActivity(id) {
    const s = get();
    if (!s.settings.enabled) return false;
    const available = compactActivities(s);
    if (available.length > 1 && !s.expanded) {
      const chosen = available.includes(id) ? id : available[0]!;
      if (!s.activityPickerOpen) {
        clearHoverTimers();
        set({
          activityPickerOpen: true,
          pickedActivity: chosen,
          peeking: false,
          hoverEmphasized: false,
          hoverSuppressed: false,
          focusRequest: s.focusRequest + 1,
        });
        return false;
      }
      const current = s.pickedActivity && available.includes(s.pickedActivity) ? s.pickedActivity : chosen;
      get().open(s.activities[current]?.opens);
      return true;
    }
    get().open(s.activities[id]?.opens);
    return true;
  },

  selectCompactActivity(id) {
    const s = get();
    if (!compactActivities(s).includes(id)) return;
    clearHoverTimers();
    set({
      pickedActivity: id,
      activityPickerOpen: true,
      peeking: false,
      hoverEmphasized: false,
      hoverSuppressed: false,
      focusRequest: s.focusRequest + 1,
    });
  },

  dismissActivityPicker() {
    clearHoverTimers();
    set((s) => ({ activityPickerOpen: false, hoverSuppressed: s.inside }));
  },

  pointerEnter() {
    const s = get();
    clearTimeout(exitTimer);
    exitTimer = undefined;
    if (s.inside) return;
    set({ inside: true });
    if (s.expanded || s.pinned || s.held) return;
    if (holdsNotification(s)) {
      holdNotification();
      return;
    }
    if (s.hoverSuppressed) return;
    if (s.attentionFullscreen) return;
    if (showsActivityPicker(get())) return;
    // Two or more live activities: the pointer on the island shows the
    // choices at once, as on the Mac (NotchService.showsCompactActivityPicker).
    if (!s.notice && compactActivities(get()).length > 1) {
      showChoices();
      return;
    }
    if (!opensOnHover(s.settings)) {
      // Click to open: the closed island only answers with a small pulse. It
      // opens nothing, so it comes before the checks that hold an opening back.
      if (!s.notice) set({ hoverEmphasized: true });
      return;
    }
    if (!s.autoPresentAllowed && visibleActivity(s) === "sessions") return;
    // Download details are opened explicitly by clicking the compact strip.
    if (!s.notice && visibleActivity(s) === "downloads") return;
    if (s.notice && s.settings.opening !== "hiddenUntilHover") return;
    clearTimeout(hoverTimer);
    hoverTimer = setTimeout(() => {
      const now = get();
      if (!now.inside || now.expanded || now.dropHint || now.held) return;
      if (showsActivityPicker(now)) return;
      if (!now.notice && compactActivities(now).length > 1) {
        showChoices();
        return;
      }
      if (now.attentionFullscreen || (!now.autoPresentAllowed && visibleActivity(now) === "sessions")) return;
      if (!now.notice && visibleActivity(now) === "downloads") return;
      if (hoverExpands(now.settings)) now.open(undefined, { takeFocus: false, byHover: true });
      else set({ peeking: true });
    }, s.settings.hoverDelay * 1000);
  },

  pointerExit() {
    const s = get();
    clearTimeout(hoverTimer);
    hoverTimer = undefined;
    if (s.held) {
      set({ inside: false });
      // A menu keeps the island, not a banner the pointer left.
      releaseNotification();
      return;
    }
    set({ inside: false, activityPickerOpen: false, hoverEmphasized: false, hoverSuppressed: false });
    const closesOnExit = s.peeking || (s.expanded && s.openedByHover && !s.clickedSinceOpening && !s.pinned);
    const holdsBanner = !!s.notice?.notification && (s.noticeExpanded || noticeTimer === undefined);
    if (!closesOnExit && !holdsBanner) return;
    const delay = s.expanded || s.noticeExpanded ? s.settings.closeDelay : 0.12;
    clearTimeout(exitTimer);
    exitTimer = setTimeout(() => {
      const now = get();
      if (now.inside) return;
      releaseNotification();
      if (now.peeking) set({ peeking: false });
      else if (closesOnExit) now.collapse();
    }, delay * 1000);
  },

  select(module) {
    const s = get();
    if (s.expanded && (s.selected !== module || s.showingSections)) noteSectionOpened(module);
    set({
      selected: module,
      capturePreview: null,
      held: false,
      showingSections: false,
      sectionQuery: "",
      sessionsEnlarged: false,
    });
  },

  toggleSections() {
    const s = get();
    if (!s.expanded) s.open(undefined, { sections: true });
    else set({ capturePreview: null, held: false, showingSections: !s.showingSections, sectionQuery: "" });
  },

  setSectionQuery: (sectionQuery) => set({ sectionQuery }),

  stepBack() {
    const s = get();
    if (s.showingSections) set({ showingSections: false, sectionQuery: "" });
    else if (s.sessionsEnlarged) set({ sessionsEnlarged: false });
    else s.collapse();
  },

  setPinned: (pinned) => set({ pinned }),

  showNotice(incoming) {
    const s = get();
    if (s.notice && incoming.priority < s.notice.priority) return false;
    // Nothing takes the field away from under the words being typed.
    if (s.replyHold && incoming.id !== s.notice?.id) return false;
    if (s.noticeExpanded && s.notice && incoming.kind !== s.notice.kind && incoming.priority <= s.notice.priority)
      return false;
    // A new message under the pointer stays open; anything else closes the preview.
    set({ notice: incoming, noticeExpanded: s.noticeExpanded && s.inside && !!incoming.notification });
    // A banner arriving under the pointer is held at once.
    if (s.inside && !s.held && !s.pinned && holdsNotification(get())) holdNotification();
    else scheduleNoticeDismissal(incoming);
    return true;
  },

  setActivity(id, spec) {
    set((s) => {
      const activities = { ...s.activities };
      if (spec) activities[id] = spec;
      else delete activities[id];
      const left = Object.keys(activities).length > 0;
      const available = compactActivities({ ...s, activities });
      return {
        activities,
        pickedActivity: left && s.pickedActivity && activities[s.pickedActivity] ? s.pickedActivity : null,
        activityPickerOpen: available.length > 1 && s.activityPickerOpen,
      };
    });
  },

  dismissNotice(id) {
    const s = get();
    if (!s.notice || (id && s.notice.id !== id)) return;
    clearTimeout(noticeTimer);
    noticeTimer = undefined;
    set({ notice: null, noticeExpanded: false, replyHold: null });
  },

  settleNotice(id) {
    if (get().notice?.id !== id) return;
    clearHoverTimers();
    get().dismissNotice(id);
    set((s) => ({ hoverSuppressed: s.inside }));
  },
}));

// MARK: Presentation

export type PresentationKind =
  "resting" | "activity" | "notice" | "noticePreview" | "peek" | "dropHint" | "expanded" | "picker";

/** Microphone status is an indicator, rather than a competing activity on the Mac. */
export function compactActivities(s: Pick<IslandState, "activities" | "settings">): ActivityId[] {
  const modules = modulesOf(s);
  return ACTIVITY_ORDER.filter(
    (id) => id !== "microphone" && s.activities[id] && modules.includes(s.activities[id]!.opens),
  );
}

export function showsActivityPicker(s: IslandState): boolean {
  return (
    !s.expanded &&
    !s.peeking &&
    !s.notice &&
    !s.attentionFullscreen &&
    !s.hoverSuppressed &&
    s.activityPickerOpen &&
    compactActivities(s).length > 1
  );
}

/** Taskbar menus remain explicit even while a notice or focus update arrives. */
export function showsTaskbarActivityPicker(s: IslandState): boolean {
  return !s.expanded && s.activityPickerOpen && compactActivities(s).length > 1;
}

/** The picked activity if it still runs, else the first in priority order. */
export function visibleActivity(s: Pick<IslandState, "activities" | "pickedActivity">): ActivityId | null {
  if (s.pickedActivity && s.activities[s.pickedActivity]) return s.pickedActivity;
  if (s.activities.sessions?.urgent && !s.activities.timer && !s.activities.watch) return "sessions";
  return ACTIVITY_ORDER.find((id) => s.activities[id]) ?? null;
}

export interface Presentation {
  kind: PresentationKind;
  /** Changes whenever different content is drawn. */
  key: string;
  size: Size;
  hasRow: boolean;
}

export function geometryOf(s: Pick<IslandState, "settings" | "screen" | "devicePixelRatio">): Geometry {
  return makeGeometry(geometryInputOf(s));
}

/** The geometry content lays out with on `edge` (`edgeLayoutGeometry`). */
export function edgeGeometryOf(s: Pick<IslandState, "settings" | "screen" | "devicePixelRatio">, edge: Edge): Geometry {
  return edgeLayoutGeometry(geometryInputOf(s), edge);
}

function geometryInputOf(s: Pick<IslandState, "settings" | "screen" | "devicePixelRatio">): GeometryInput {
  return {
    screen: s.screen,
    devicePixelRatio: s.devicePixelRatio,
    silhouette: s.settings.silhouette,
    layout: s.settings.layout,
    customWidth: s.settings.customWidth,
    customHeight: s.settings.customHeight,
    capsuleFit: s.settings.capsuleFit,
    notchWidth: s.settings.notchWidth,
    notchHeight: s.settings.notchHeight,
    roundness: s.settings.roundness,
    shoulderWidth: s.settings.shoulderWidth,
    shoulderHeight: s.settings.shoulderHeight,
  };
}

/** The screenshot preview's height. */
export const CAPTURE_CONTENT = 264;
/** What the list of sessions adds under it (#659), as far as the screen has room. A longer list scrolls. */
export const captureList = (rows: number) => Math.min(292, 40 + rows * 36);

/** The height the preview opens at, and how much the list adds to it, whatever size the person gave the island. */
export function captureHeight(geometry: Geometry, quickAccess: IslandSettings["quickAccess"], rows: number) {
  const bottomBubbles = quickAccess.some((b) => b.side === "bottom");
  const height = expandedHeight(geometry, { hasRow: true, content: CAPTURE_CONTENT, bottomBubbles });
  if (!rows) return { height, added: 0 };
  const most = expandedHeight(
    { ...geometry, input: { ...geometry.input, layout: "spacious" } },
    { hasRow: true, content: 100_000, bottomBubbles },
  );
  const grown = Math.max(height, Math.min(most, height + captureList(rows)));
  return { height: grown, added: grown - height };
}

/** What the island draws, first match wins (NotchView.surface, spec §2.2). */
export function presentation(
  s: IslandState,
  geometry: Geometry,
  measuredNotice?: Size,
  idleContent: IdleContent = "none",
  mascotShown = false,
): Presentation {
  if (s.expanded) {
    if (s.capturePreview) {
      return {
        kind: "expanded",
        key: `expanded:capture:${s.capturePreview}`,
        size: {
          width: expandedWidth(geometry),
          height: captureHeight(geometry, s.settings.quickAccess, s.captureSending).height,
        },
        hasRow: true,
      };
    }
    const enlarged = s.selected === "sessions" && s.sessionsEnlarged && !s.showingSections;
    const info = moduleInfo(s.selected);
    const hasRow = s.showingSections || info.pageTop === "row";
    const bottomBubbles = s.settings.quickAccess.some((b) => b.side === "bottom");
    const natural = s.showingSections ? undefined : info.naturalWidth;
    const width = expandedWidth(geometry, { natural, enlarged });
    const height = s.showingSections
      ? expandedHeight(geometry, {
          hasRow: true,
          content: galleryHeight(
            modulesOf(s).length,
            width - 2 * (contentInsets(geometry, { width, height: 328 }).horizontal - 28),
          ),
          bottomBubbles,
        })
      : expandedHeight(geometry, {
          hasRow,
          enlarged,
          bottomBubbles,
          content: s.pageContent[s.selected],
          fitWidth: s.pageFitsWidth[s.selected] ? natural : undefined,
        });
    return {
      kind: "expanded",
      key: s.showingSections ? "expanded:sections" : `expanded:${s.selected}${enlarged ? ":large" : ""}`,
      size: { width, height },
      hasRow,
    };
  }
  // A drag over the closed island wins over everything closed (NotchView.surface).
  if (s.dropHint) {
    const peek = peekSize(geometry);
    return {
      kind: "dropHint",
      key: "dropHint",
      size: { width: peek.width, height: geometry.safeContentTop + 66 },
      hasRow: false,
    };
  }
  if (s.notice && s.noticeExpanded && s.notice.notification) {
    return {
      kind: "noticePreview",
      key: `notice:preview:${s.notice.id}`,
      size: measuredNotice ?? notificationPreviewSize(geometry, 64),
      hasRow: false,
    };
  }
  if (s.notice) {
    const rest = restingSize(geometry);
    const size = measuredNotice ?? { width: Math.max(rest.width, 260), height: rest.height };
    // One session's notice fades into the next, as their sentences differ in
    // size. A volume or a timer only changes its reading.
    const which = s.notice.kind === "sessions" ? `:${s.notice.id}` : "";
    return { kind: "notice", key: `notice:${s.notice.kind}${which}`, size, hasRow: false };
  }
  if (s.peeking) return { kind: "peek", key: "peek", size: peekSize(geometry), hasRow: false };
  if (showsActivityPicker(s)) {
    const choices = compactActivities(s);
    const strips = choices.map((id) =>
      activitySize(geometry, s.activities[id]!.wing, s.activities[id]!.capsuleContent),
    );
    return { kind: "picker", key: "picker", size: activityPickerLayout(geometry, strips).size, hasRow: false };
  }
  const activity = visibleActivity(s);
  if (activity) {
    const spec = s.activities[activity]!;
    const size = activitySize(geometry, spec.wing, spec.capsuleContent);
    return {
      kind: "activity",
      key: `activity:${activity}`,
      size: s.hoverEmphasized ? hoverPulse(geometry, size) : size,
      hasRow: false,
    };
  }
  const rest = restingSize(geometry, idleContent !== "none" || mascotShown);
  return {
    kind: "resting",
    key: "resting",
    size: s.hoverEmphasized ? hoverPulse(geometry, rest) : rest,
    hasRow: false,
  };
}

/**
 * What another display's mirror shows: the closed island whatever this one is
 * doing, with no notice, hover or menu (NotchMirrorView). Null when the closed
 * island shows nothing there (hidden until hover).
 */
export function mirrorSurface(
  s: IslandState,
  geometry: Geometry,
  idleContent: IdleContent,
  mascotShown: boolean,
): { activity: ActivityId | null; size: Size } | null {
  const activity = visibleActivity(s);
  const hiding = s.settings.opening === "hiddenUntilHover";
  if (hiding && (!activity || !s.settings.hiddenShowsActivity)) return null;
  if (activity) {
    const spec = s.activities[activity]!;
    return { activity, size: activitySize(geometry, spec.wing, spec.capsuleContent) };
  }
  return { activity: null, size: restingSize(geometry, idleContent !== "none" || mascotShown) };
}

/** Tiles 86 tall with 8 between rows, at most three rows in view (spec §5). */
export function galleryColumns(width: number): number {
  const content = width - 56 - 12;
  return Math.max(1, Math.floor((content + 8) / (92 + 8)));
}

/** Only the rows that fit the 320 pt budget count; more rows page (NotchGeometry.sectionRows). */
export function galleryHeight(count: number, width: number): number {
  const rows = Math.min(Math.ceil(count / galleryColumns(width)), Math.floor((320 + 8) / (86 + 8)));
  return Math.min(320, rows * 86 + (rows - 1) * 8);
}

export type ContentTransition = "reveal" | "dismiss" | "replace" | "depart" | "none";

/** The content transition between two presentations (spec §3.2). */
export function transitionBetween(from: Presentation, to: Presentation): ContentTransition {
  if (from.key === to.key) return "none";
  if (to.kind === "expanded") return from.kind === "expanded" ? "replace" : "reveal";
  if (from.kind === "expanded") return "dismiss";
  if (from.kind === "noticePreview") return to.kind === "noticePreview" || to.kind === "notice" ? "replace" : "dismiss";
  if (to.kind === "noticePreview") return "reveal";
  if (from.kind === "notice") return to.kind === "notice" ? "replace" : "depart";
  if (to.kind === "notice" || to.kind === "peek" || to.kind === "dropHint") return "reveal";
  if (from.kind === "peek" || from.kind === "dropHint") return "dismiss";
  return "replace";
}
