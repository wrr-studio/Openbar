// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The floating buttons beside the open island (NotchQuickAccessView.swift;
// spec 01-shell §1.7): 44 pt black circles 12 pt off the island's sides and
// bottom, at most three a side, sliding out once the island has arrived.

import { useLocale, t } from "../../i18n";

import { Pin, PinOff, Settings, LayoutGrid, Undo2, type LucideIcon } from "lucide-react";
import { AnimatePresence, cancelFrame, frame, motion, useReducedMotion, type Transition } from "motion/react";
import { useEffect, useRef } from "react";

import { bridge } from "../../shared/bridge";
import { type Geometry } from "../geometry";
import { moduleInfo } from "../modules";
import type { Size } from "../motion";
import { placeButtons, QUICK_LAYOUT, type PlacedQuickButton as Placed } from "../quickAccessLayout";
import type { IslandEdge } from "../placement";
import { modulesOf, useIsland } from "../store";
import { setCircles, setPaintedCircles, windowIsCut } from "../surface/hits";
import { SnowCap } from "../../festive/SnowCap";

const DIAMETER = QUICK_LAYOUT.diameter;
/** Each button's holiday snow lies its own way. */
const capSeed = (id: string) => [...id].reduce((sum, letter) => sum + letter.charCodeAt(0), 0) % 17;
// Match the easing used when section tiles return to their resting size.
const REVEAL: Transition = { type: "tween", duration: 0.32, ease: [0.22, 0.74, 0.28, 1] };

const WITHDRAWAL = 0.16;
/** How long the circles may glide to where another page puts them (motion's own layout transition), in ms. */
const GLIDE_MS = 500;
/** Where the window is cut to what is drawn the circles do not fade as well: they grow from nothing and shrink to it. */
const GONE = windowIsCut ? 0 : 0.4;

function reveal(delay: number) {
  const scale = { ...REVEAL, delay };
  const transition = windowIsCut ? { "--n-quick-bubble-scale": scale, opacity: { duration: 0, delay } } : scale;
  return { "--n-quick-bubble-scale": 1, opacity: 1, transition };
}

function withdraw(reducedMotion: boolean) {
  // The island closes at once then, and would leave them standing beside nothing.
  if (reducedMotion) return { "--n-quick-bubble-scale": 1, opacity: 0, transition: { duration: 0 } };
  const scale = { duration: WITHDRAWAL, ease: "easeIn" as const };
  const transition = windowIsCut
    ? { "--n-quick-bubble-scale": scale, opacity: { duration: 0, delay: WITHDRAWAL } }
    : scale;
  return { "--n-quick-bubble-scale": GONE, opacity: 0, transition };
}

export function QuickAccess(props: {
  geometry: Geometry;
  size: Size;
  visible: boolean;
  delay: number;
  left?: number;
  top?: number;
  edge?: IslandEdge;
  smoothPosition?: boolean;
}) {
  useLocale();
  const container = useRef<HTMLDivElement>(null);
  const settings = useIsland((s) => s.settings);
  const modules = modulesOf({ settings });
  const shown = settings.quickAccess.filter((b) => b.action.kind !== "module" || modules.includes(b.action.module));
  // Closing, the buttons shrink where they were instead of following the
  // island's closed size into the panel.
  const open = useRef({ size: props.size, left: props.left, top: props.top });
  if (props.visible) open.current = { size: props.size, left: props.left, top: props.top };
  const { size, left, top } = props.visible ? props : open.current;
  const placed = placeButtons(shown, size, props.geometry, props.edge);

  // The window is cut to what is drawn. Closing, the circles are drawn a while after they stop taking the pointer,
  // and on the way to another page's places they are not there yet: say where they are, not where they belong.
  const measure = useRef(() => {
    const bubbles = container.current?.querySelectorAll<HTMLElement>(".n-quick-bubble") ?? [];
    setPaintedCircles(
      [...bubbles].flatMap((bubble) => {
        const { left: x, top: y, width, height } = bubble.getBoundingClientRect();
        if (!(width > 0) || Number(bubble.style.opacity) <= 0.01) return [];
        return [{ x, y, width, height, topRadius: width / 2, bottomRadius: width / 2 }];
      }),
    );
  }).current;
  useEffect(
    () => () => {
      cancelFrame(measure);
      setPaintedCircles([]);
    },
    [measure],
  );

  // The circles take the pointer while they show; the gaps between them do not.
  useEffect(() => {
    if (!props.visible) {
      setCircles([]);
      return;
    }
    const started = performance.now();
    const follow = () => {
      const bounds = container.current?.getBoundingClientRect();
      const frameLeft = bounds?.left ?? left ?? (window.innerWidth - size.width) / 2;
      const frameTop = bounds?.top ?? top ?? props.geometry.floatingDrop;
      setCircles(
        placed.map((p) => ({
          x: frameLeft + p.cx - DIAMETER / 2,
          y: frameTop + p.cy - DIAMETER / 2,
          width: DIAMETER,
          height: DIAMETER,
          topRadius: DIAMETER / 2,
          bottomRadius: DIAMETER / 2,
        })),
      );
      measure();
      if (performance.now() - started > GLIDE_MS) cancelFrame(follow);
    };
    follow();
    frame.postRender(follow, true);
    return () => {
      cancelFrame(follow);
      setCircles([]);
    };
  }, [
    props.visible,
    props.size.width,
    props.size.height,
    props.geometry,
    props.edge,
    props.left,
    props.top,
    settings.quickAccess,
    settings.hiddenModules,
    settings.sections,
  ]);

  return (
    <div
      ref={container}
      className={`n-quick${props.smoothPosition ? " is-position-moving" : ""}`}
      style={{
        width: size.width,
        height: size.height,
        left,
        top: top ?? props.geometry.floatingDrop,
        transform: left === undefined ? undefined : "none",
      }}
    >
      <AnimatePresence>
        {placed.map((p) => (
          <Bubble key={p.button.id} placed={p} visible={props.visible} delay={props.delay} onMoved={measure} />
        ))}
      </AnimatePresence>
    </div>
  );
}

function Bubble({
  placed,
  visible,
  delay,
  onMoved,
}: {
  placed: Placed;
  visible: boolean;
  delay: number;
  onMoved: () => void;
}) {
  useLocale();
  const reducedMotion = useReducedMotion() ?? false;
  const showingSections = useIsland((s) => s.showingSections);
  const pinned = useIsland((s) => s.pinned);
  const selected = useIsland((s) => s.selected);
  const { action } = placed.button;

  let icon: LucideIcon;
  let title: string;
  let isSelected = false;
  let run: () => void;
  switch (action.kind) {
    case "explore":
      icon = showingSections ? Undo2 : LayoutGrid;
      title = showingSections ? t("island.back") : t("island.sections");
      isSelected = showingSections;
      run = () => useIsland.getState().toggleSections();
      break;
    case "settings":
      icon = Settings;
      title = t("island.settings");
      run = () => {
        useIsland.getState().collapse();
        void bridge.openSettings();
      };
      break;
    case "pin":
      icon = pinned ? PinOff : Pin;
      title = pinned ? t("island.unpin") : t("island.pin");
      isSelected = pinned;
      run = () => useIsland.getState().setPinned(!pinned);
      break;
    case "module": {
      const module = action.module;
      icon = moduleInfo(module).icon;
      title = t(`module.${module}`);
      isSelected = !showingSections && selected === module;
      run = () => useIsland.getState().select(module);
      break;
    }
  }
  const Icon = icon;
  const label = placed.button.label || title;
  const id = placed.button.id;
  const hide = withdraw(reducedMotion);

  return (
    <motion.div
      layout={reducedMotion ? false : "position"}
      style={{
        position: "absolute",
        left: placed.cx - DIAMETER / 2,
        top: placed.cy - DIAMETER / 2,
        width: DIAMETER,
        height: DIAMETER,
      }}
    >
      <motion.div
        className="n-quick-bubble"
        onUpdate={() => frame.postRender(onMoved)}
        initial={{ "--n-quick-bubble-scale": reducedMotion ? 1 : GONE, opacity: 0 }}
        animate={visible ? reveal(delay) : hide}
        exit={hide}
      >
        <motion.button
          type="button"
          className={`n-bubble${isSelected ? " is-selected" : ""}`}
          aria-label={label}
          title={label}
          style={{ left: 0, top: 0, pointerEvents: visible ? "auto" : "none" }}
          initial={false}
          animate={{ opacity: 1, backgroundColor: "#000000" }}
          transition={reducedMotion ? { duration: 0 } : { type: "spring", stiffness: 385.53, damping: 29.45 }}
          // Keep the glyph fixed on the pixel grid; animate only the wash and opacity.
          whileHover={{ backgroundColor: "#171717" }}
          whileTap={{
            opacity: 0.8,
            transition: reducedMotion ? { duration: 0 } : { type: "spring", stiffness: 503.55, damping: 31.42 },
          }}
          onClick={run}
          tabIndex={visible ? 0 : -1}
        >
          <SnowCap size={DIAMETER} seed={capSeed(id)} />
          <Icon size={19} strokeWidth={1.75} />
        </motion.button>
      </motion.div>
    </motion.div>
  );
}
