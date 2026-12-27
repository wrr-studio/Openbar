// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The island page: wires the store to the surface, the pointer and keyboard
// to the store, and the window's focus to whether the island is open.

import { useLocale } from "../i18n";

import { useContext, useEffect, useLayoutEffect, useMemo, useRef } from "react";
import { bridge, inTauri } from "../shared/bridge";
import { roomHeight } from "./room";
import { constrainIslandPosition, insetUsableEdge, islandEdge, placeIsland, usableDisplayArea } from "./placement";
import { activitySize, alongInset, hoverPulse, outlineGeometry, restingSize, stripEnds } from "./geometry";
import { arrivalTime, type Size } from "./motion";
import { MODULES } from "./modules";
import { closeTopLayer } from "./pageLayer";
import {
  type ContentTransition,
  edgeGeometryOf,
  modulesOf,
  type Presentation,
  presentation,
  compactActivities,
  visibleActivity,
  showsActivityPicker,
  transitionBetween,
  useIsland,
} from "./store";
import { ContentStage } from "./surface/ContentStage";
import { IslandSurface } from "./surface/IslandSurface";
import { DrawnSize, RestPlace } from "./surface/DrawnSize";
import { clearAreas } from "./surface/hits";
import {
  NoticeColumn,
  noticeColumnLayout,
  NoticeTile,
  NoticeView,
  noticeTileLayout,
  noticeLayout,
  Peek,
  Resting,
} from "./views/Closed";
import { restingSideSize } from "./views/SideStack";
import { activitySideSizes } from "./views/Activity";
import { DiscordIsland, discordIslandLayout } from "../notifications/DiscordIsland";
import { NotificationPreview, previewSize } from "../notifications/NotificationPreview";
import { useNotifications } from "../notifications/store";
import { Expanded } from "./views/Expanded";
import { QuickAccess } from "./views/QuickAccess";
import { ActivityPicker, fitPortraitSize, portraitActivitySize, portraitPickerSize } from "./views/ActivityPicker";
import { useAgents } from "../agents/store";
import { useSessions } from "../sessions/store";
import { useVoice } from "../sessions/voice";
import { presentedSnapshot } from "../sessions/presentation";
import { DropHint } from "../files/DropHint";
import { useBattery } from "./battery";
import { visibleIdleContent } from "./idle";
import { useMusic } from "../music/store";
import { CapturePresentation } from "../screenshot-preview/CapturePresentation";
import { useIslandContextMenu } from "./contextMenu";
import { mascotShows, useMascot } from "../mascot/service";
import { MirrorSource } from "./MirrorSource";
import { useGestures } from "./useGestures";
import { TaskbarMode } from "../taskbar/TaskbarMode";

function useWindowScreen() {
  const setScreen = useIsland((s) => s.setScreen);
  useEffect(() => {
    // The native canvas spans the selected monitor, including its taskbar.
    const update = () =>
      setScreen({ width: window.innerWidth, height: window.innerHeight }, window.devicePixelRatio || 1);
    update();
    window.addEventListener("resize", update);
    const changed = bridge.onDisplayChanged(update);
    return () => {
      window.removeEventListener("resize", update);
      void changed.then((f) => f());
    };
  }, [setScreen]);
}

function usePointer(frame: React.RefObject<HTMLDivElement | null>) {
  useEffect(() => {
    const { pointerEnter, pointerExit } = useIsland.getState();
    if (inTauri) {
      // The Rust pointer watcher knows when the pointer crosses the island's shape.
      const unlisten = bridge.onPointer((e) => {
        if (useIsland.getState().settings.shellMode !== "taskbar") e.inside ? pointerEnter() : pointerExit();
      });
      const toggle = bridge.onToggle(() => useIsland.getState().toggle());
      const openHere = bridge.onOpenHere(() => {
        const s = useIsland.getState();
        if (!s.expanded) {
          if (s.settings.shellMode === "taskbar") {
            const choices = compactActivities(s);
            if (choices.length > 1)
              s.selectCompactActivity(
                s.pickedActivity && choices.includes(s.pickedActivity) ? s.pickedActivity : choices[0]!,
              );
            else s.open(choices[0] ? s.activities[choices[0]]?.opens : undefined);
          } else s.clickClosed();
        }
      });
      const outside = bridge.onOutsideClick(() => {
        const s = useIsland.getState();
        if (s.expanded && !s.capturePreview && !s.pinned && !s.held) s.collapse();
        else if (s.replyHold === "writing") s.dismissNotice();
        else if (s.activityPickerOpen) s.dismissActivityPicker();
      });
      return () => {
        void unlisten.then((f) => f());
        void outside.then((f) => f());
        void toggle.then((f) => f());
        void openHere.then((f) => f());
      };
    }
    // In a plain browser the frame's own events stand in.
    const el = frame.current?.querySelector<HTMLElement>(".island-frame");
    if (!el) return;
    const onDown = (e: MouseEvent) => {
      const s = useIsland.getState();
      if (s.held) return;
      if (
        s.expanded &&
        !s.capturePreview &&
        !s.pinned &&
        !(e.target as Element).closest(".island-frame, .n-quick, .u-menu, .u-menu-backdrop")
      )
        s.collapse();
      else if ((e.target as Element).closest(".island-frame")) return;
      else if (s.replyHold === "writing") s.dismissNotice();
      else if (s.activityPickerOpen) s.dismissActivityPicker();
    };
    el.addEventListener("mouseenter", pointerEnter);
    el.addEventListener("mouseleave", pointerExit);
    document.addEventListener("mousedown", onDown);
    return () => {
      el.removeEventListener("mouseenter", pointerEnter);
      el.removeEventListener("mouseleave", pointerExit);
      document.removeEventListener("mousedown", onDown);
    };
  }, [frame]);
}

/** Island shortcuts while it has the keyboard (spec 01-shell §2.6). */
function useKeyboard() {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const s = useIsland.getState();
      if (e.defaultPrevented) return;
      // Escape while a reply is spoken cancels it and gives the field back.
      if (e.key === "Escape" && !e.isComposing && useVoice.getState().cancel()) {
        e.preventDefault();
        return;
      }
      if (e.key === "Escape" && !e.isComposing && closeTopLayer()) {
        e.preventDefault();
        return;
      }
      if (!s.expanded) {
        if (
          e.key === "Escape" &&
          !e.isComposing &&
          (s.settings.shellMode === "taskbar" ? s.activityPickerOpen : showsActivityPicker(s))
        ) {
          e.preventDefault();
          s.dismissActivityPicker();
        }
        return;
      }
      if (e.key === "Escape" && !e.isComposing) {
        e.preventDefault();
        if (s.settings.shellMode === "taskbar") s.collapse();
        else s.stepBack();
        return;
      }
      if (e.ctrlKey && !e.altKey && e.key.toLowerCase() === "k") {
        e.preventDefault();
        s.toggleSections();
        return;
      }
      if (e.ctrlKey && !e.altKey && e.key === ",") {
        e.preventDefault();
        s.collapse();
        void bridge.openSettings();
        return;
      }
      if (e.ctrlKey && e.key === "Tab") {
        e.preventDefault();
        const modules = modulesOf(s);
        const i = modules.indexOf(s.selected);
        const next = modules[(i + (e.shiftKey ? -1 : 1) + modules.length) % modules.length];
        if (next) s.select(next);
        return;
      }
      if (e.ctrlKey && e.altKey && !e.shiftKey) {
        const target = MODULES.find((m) => m.shortcutKey === e.key.toLowerCase());
        if (target && modulesOf(s).includes(target.id)) {
          e.preventDefault();
          s.select(target.id);
        }
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);
}

/** The window takes the keyboard while the island is open, and gives it back when it closes. */
function useFocus(menuOpen: boolean) {
  const expanded = useIsland((s) => s.expanded || s.activityPickerOpen);
  const focusRequest = useIsland((s) => s.focusRequest);
  const previousRequest = useRef(focusRequest);
  useEffect(() => {
    const take = menuOpen || (expanded && focusRequest !== previousRequest.current);
    previousRequest.current = focusRequest;
    void bridge.setFocusable(expanded || menuOpen, take);
  }, [expanded, focusRequest, menuOpen]);
}

/** Turned off in Settings › General: nothing drawn, and nothing left to catch the pointer. */
function Disabled() {
  useLocale();
  useEffect(() => {
    useIsland.getState().collapse();
    clearAreas();
    void bridge.setCapture(false);
  }, []);
  return null;
}

const inner = (size: Size, along: number, vertical = true): Size =>
  vertical
    ? { width: size.width, height: Math.max(0, size.height - 2 * along) }
    : { width: Math.max(0, size.width - 2 * along), height: size.height };

/** Lays content out between the ears at the ends of a side panel, or along a bottom strip (`vertical` false). */
function AlongInset(props: { inset: number; vertical?: boolean; children: React.ReactNode }) {
  const drawn = useContext(DrawnSize);
  const vertical = props.vertical ?? true;
  const within = drawn ? inner(drawn, props.inset, vertical) : drawn;
  return (
    <div
      style={{
        position: "absolute",
        left: vertical ? 0 : props.inset,
        top: vertical ? props.inset : 0,
        width: within?.width,
        height: within?.height,
      }}
    >
      <DrawnSize.Provider value={within}>{props.children}</DrawnSize.Provider>
    </div>
  );
}

export function Island() {
  useLocale();
  useWindowScreen();
  useKeyboard();
  useGestures();
  const contextMenu = useIslandContextMenu();
  useFocus(contextMenu.isOpen);
  const frame = useRef<HTMLDivElement>(null);
  usePointer(frame);

  const state = useIsland();
  const usable = usableDisplayArea(state.screen);
  const position = constrainIslandPosition(state.settings.position, state.screen, usable);
  const edge = islandEdge(position, state.screen, usable);
  const side = edge === "left" || edge === "right";
  // Content lays out without a camera strip beside it away from the top edge;
  // the outline keeps the chosen silhouette, turned onto the edge.
  const geometry = useMemo(
    () =>
      edgeGeometryOf(
        { ...state, screen: { width: usable.right - usable.left, height: usable.bottom - usable.top } },
        edge,
      ),
    [
      state.settings,
      state.screen.width,
      state.screen.height,
      state.devicePixelRatio,
      usable.left,
      usable.right,
      usable.top,
      usable.bottom,
      edge,
    ],
  );
  const outline = useMemo(
    () => (edge === "top" ? geometry : outlineGeometry(geometry, state.settings.silhouette)),
    [geometry, edge, state.settings.silhouette],
  );
  // The Discord island grows with the reply and makes room for what went wrong with it.
  const message = state.noticeExpanded ? state.notice?.notification : undefined;
  const draft = useNotifications((s) => (message?.discord && s.replyDrafts[message.id]) || "");
  const replyError = useNotifications((s) => (message?.discord && s.replyErrors[message.id]) || "");
  const measured: Size | undefined = state.notice
    ? message
      ? message.discord
        ? discordIslandLayout(message, geometry, draft, replyError).size
        : previewSize(message, geometry)
      : side
        ? state.settings.sideNotices === "card"
          ? noticeTileLayout(state.notice, geometry).size
          : noticeColumnLayout(state.notice, geometry).size
        : noticeLayout(state.notice, geometry, edge).size
    : undefined;
  const battery = useBattery((s) => s.battery);
  const playing = useMusic((s) => s.playback?.isPlaying ?? false);
  const idleContent = visibleIdleContent(state.settings, battery, playing);
  const mascot = useMascot();
  const mascotShown = mascotShows(state, geometry, mascot);
  const vertical = side;
  // The upright sessions strip is as tall as its counts and limit: follow both.
  useSessions(() => (vertical ? (activitySideSizes.sessions?.(geometry).height ?? 0) : 0));
  useAgents(() => (vertical ? (activitySideSizes.agents?.(geometry).height ?? 0) : 0));
  let shown = presentation(state, geometry, measured, idleContent, mascotShown);
  if (vertical) {
    const workHeight = usable.bottom - usable.top;
    const workWidth = usable.right - usable.left;
    const work = { width: workWidth, height: workHeight };
    switch (shown.kind) {
      case "resting": {
        const resting = restingSize(geometry, idleContent !== "none" || mascotShown);
        shown = { ...shown, size: fitPortraitSize(restingSideSize(geometry, idleContent, resting), work) };
        // The pointer on the closed island swells it a little, upright as well (hoverPulse).
        if (state.hoverEmphasized) shown = { ...shown, size: hoverPulse(geometry, shown.size) };
        break;
      }
      case "activity": {
        const activity = visibleActivity(state);
        if (activity) shown = { ...shown, size: portraitActivitySize(shown.size, work, activity, geometry) };
        if (activity && state.hoverEmphasized) shown = { ...shown, size: hoverPulse(geometry, shown.size) };
        break;
      }
      case "picker":
        shown = {
          ...shown,
          size: portraitPickerSize(
            compactActivities(state).map((id) => {
              const spec = state.activities[id]!;
              return activitySize(geometry, spec.wing, spec.capsuleContent);
            }),
            work,
            compactActivities(state),
            geometry,
          ),
        };
        break;
    }
  }
  // Only the closed strips stand upright on a side edge. Panels, notices and
  // previews keep their landscape layout and grow out of the edge, their ends
  // lengthened by the outline's ears so the content clears them.
  // On the bottom edge a notch is the top's turned over, at the same sizes.
  const landscape = side && !["resting", "activity", "picker"].includes(shown.kind);
  let along = 0;
  if (landscape) {
    const grown = { width: shown.size.width, height: shown.size.height + 28 };
    along = alongInset(outline, grown, edge);
    const height = Math.min(shown.size.height + 2 * along, usable.bottom - usable.top - 16);
    shown = { ...shown, size: { width: Math.min(shown.size.width, usable.right - usable.left - 72), height } };
  }
  const previousPlacement = useRef({ edge, size: shown.size, kind: shown.kind });
  const smoothPosition =
    shown.kind === "resting" &&
    previousPlacement.current.kind === "resting" &&
    previousPlacement.current.edge === edge &&
    previousPlacement.current.size.width === shown.size.width &&
    previousPlacement.current.size.height === shown.size.height;
  // Record what was committed, not what a render (or React's second dev
  // render) only proposed, or a jump to a new place would animate as a glide.
  useLayoutEffect(() => {
    previousPlacement.current = { edge, size: shown.size, kind: shown.kind };
  });
  const resting = restingSize(geometry, idleContent !== "none");
  const closedAnchorSize = vertical
    ? fitPortraitSize(restingSideSize(geometry, idleContent, resting), geometry.screen)
    : resting;
  const placeOf = (size: Size, bubbles = false) =>
    placeIsland(
      position,
      state.screen,
      size,
      insetUsableEdge(usable, edge, geometry.floatingDrop, state.screen),
      bubbles,
      closedAnchorSize.height,
      closedAnchorSize.width,
    );
  const placement = placeOf(shown.size, shown.kind === "expanded");
  const top = placement.top;
  const waiting = useSessions((s) => presentedSnapshot(s).counts.waiting);
  useEffect(() => {
    void bridge.attention.compactSessions(
      state.settings.enabled && !state.expanded && waiting > 0 && shown.key === "activity:sessions",
    );
  }, [state.settings.enabled, state.expanded, waiting, shown.key]);

  // The transition is decided when the presented content changes.
  const previous = useRef<Presentation>(shown);
  const transition = useRef<ContentTransition>("none");
  if (previous.current.key !== shown.key) {
    transition.current = transitionBetween(previous.current, shown);
    previous.current = shown;
  } else {
    previous.current = shown;
  }

  const contentKey = shown.kind === "activity" || shown.kind === "picker" ? "compact:activity" : shown.key;

  // Bubbles slide out once the island has arrived at its open size.
  const closedSize = useRef<Size>(shown.size);
  useLayoutEffect(() => {
    if (shown.kind !== "expanded") closedSize.current = shown.size;
  });
  const bubbleDelay = shown.kind === "expanded" ? arrivalTime(closedSize.current, shown.size) : 0;

  // Maximized windows start below the closed island (Settings › Behavior, Linux).
  const room = state.settings.shellMode === "taskbar" ? 0 : roomHeight(state.settings, geometry);
  useEffect(() => {
    void bridge.setRoom(room);
  }, [room]);

  if (!state.settings.enabled) return <Disabled />;
  if (state.settings.shellMode === "taskbar") return <TaskbarMode contextMenu={contextMenu} />;

  let content;
  switch (shown.kind) {
    case "picker":
      content = <ActivityPicker geometry={geometry} size={shown.size} visible vertical={vertical} edge={edge} />;
      break;
    case "expanded":
      content = state.capturePreview ? (
        <CapturePresentation id={state.capturePreview} geometry={geometry} size={inner(shown.size, along, side)} />
      ) : (
        <Expanded geometry={geometry} size={inner(shown.size, along, side)} hasRow={shown.hasRow} edge={edge} />
      );
      break;
    case "notice":
      content = !side ? (
        <NoticeView notice={state.notice!} geometry={geometry} size={inner(shown.size, along, side)} edge={edge} />
      ) : state.settings.sideNotices === "card" ? (
        <NoticeTile notice={state.notice!} geometry={geometry} size={inner(shown.size, along, side)} edge={edge} />
      ) : (
        <NoticeColumn notice={state.notice!} geometry={geometry} size={inner(shown.size, along, side)} edge={edge} />
      );
      break;
    case "noticePreview":
      content = state.notice!.notification!.discord ? (
        <DiscordIsland notice={state.notice!} geometry={geometry} size={inner(shown.size, along, side)} />
      ) : (
        <NotificationPreview notice={state.notice!} geometry={geometry} size={inner(shown.size, along, side)} />
      );
      break;
    case "peek":
      content = <Peek geometry={geometry} size={inner(shown.size, along, side)} edge={edge} />;
      break;
    case "dropHint":
      content = <DropHint geometry={geometry} size={inner(shown.size, along, side)} />;
      break;
    case "activity":
      content = (
        <ActivityPicker geometry={geometry} size={shown.size} visible={false} vertical={vertical} edge={edge} />
      );
      break;
    default: {
      // An edge notch keeps what rests in it between its ears too; upright,
      // the resting strip keeps clear of them itself (sideFrame).
      const ends = vertical ? 0 : stripEnds(geometry);
      content = (
        <Resting
          size={inner(shown.size, ends, vertical)}
          geometry={geometry}
          idleContent={idleContent}
          vertical={vertical}
        />
      );
      if (ends > 0)
        content = (
          <AlongInset inset={ends} vertical={vertical}>
            {content}
          </AlongInset>
        );
    }
  }

  // Hidden until hover: the closed island stays where it is (the pointer
  // still finds it) but shows nothing, unless an activity or indicator may
  // show (Settings › Behavior › Show activity and indicators).
  const hidden =
    !contextMenu.isOpen &&
    state.settings.opening === "hiddenUntilHover" &&
    !state.inside &&
    (shown.kind === "resting" ||
      ((shown.kind === "activity" || shown.kind === "notice") && !state.settings.hiddenShowsActivity));

  if (along > 0)
    content = (
      <AlongInset inset={along} vertical={side}>
        {content}
      </AlongInset>
    );

  return (
    <div className={`island-root${hidden ? " is-hidden" : ""}`} ref={frame} onContextMenu={contextMenu.onContextMenu}>
      <IslandSurface
        geometry={geometry}
        outline={outline}
        target={shown.size}
        left={placement.left}
        top={top}
        edge={edge}
        position={position}
        smoothPosition={smoothPosition}
        contentKey={contentKey}
        transition={transition.current}
      >
        <ContentStage
          contentKey={contentKey}
          transition={transition.current}
          width={shown.size.width}
          height={shown.size.height}
          edge={edge}
          position={position}
        >
          <RestPlace.Provider value={placeOf}>{content}</RestPlace.Provider>
        </ContentStage>
      </IslandSurface>
      <QuickAccess
        geometry={side ? outline : geometry}
        size={shown.size}
        visible={shown.kind === "expanded"}
        delay={bubbleDelay}
        left={placement.left}
        top={top}
        edge={edge}
        smoothPosition={smoothPosition}
      />
      {contextMenu.menu}
      {state.settings.display === "all" ? (
        <MirrorSource geometry={geometry} outline={outline} idleContent={idleContent} />
      ) : null}
    </div>
  );
}
