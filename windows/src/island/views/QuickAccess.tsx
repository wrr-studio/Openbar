// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The floating buttons beside the open island (NotchQuickAccessView.swift;
// spec 01-shell §1.7): 44 pt black circles 12 pt off the island's sides and
// bottom, at most three a side, sliding out once the island has arrived.

import { useLocale, t } from "../../i18n";

import { Pin, PinOff, Settings, LayoutGrid, Undo2, type LucideIcon } from "lucide-react";
import { AnimatePresence, motion, useReducedMotion, type Transition } from "motion/react";
import { useEffect, useRef } from "react";

import { bridge } from "../../shared/bridge";
import { type Geometry } from "../geometry";
import { moduleInfo } from "../modules";
import type { Size } from "../motion";
import { placeButtons, QUICK_LAYOUT, type PlacedQuickButton as Placed } from "../quickAccessLayout";
import type { IslandEdge } from "../placement";
import { modulesOf, useIsland } from "../store";
import { setCircles, setCircleScale, windowIsCut } from "../surface/hits";
import { SnowCap } from "../../festive/SnowCap";

const DIAMETER = QUICK_LAYOUT.diameter;
/** Each button's holiday snow lies its own way. */
const capSeed = (id: string) => [...id].reduce((sum, letter) => sum + letter.charCodeAt(0), 0) % 17;
// Match the easing used when section tiles return to their resting size.
const REVEAL: Transition = { type: "tween", duration: 0.32, ease: [0.22, 0.74, 0.28, 1] };

/** The circles grow in; where the window is cut to what is drawn they do not fade as well. */
function reveal(delay: number) {
  const scale = { ...REVEAL, delay };
  const transition = windowIsCut ? { "--n-quick-bubble-scale": scale, opacity: { duration: 0, delay } } : scale;
  return { "--n-quick-bubble-scale": 1, opacity: 1, transition };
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

  // The circles take the pointer while they show; the gaps between them do not.
  useEffect(() => {
    if (!props.visible) {
      setCircles([]);
      return;
    }
    let raf = 0;
    const started = performance.now();
    const follow = () => {
      const bounds = container.current?.getBoundingClientRect();
      const frameLeft = bounds?.left ?? left ?? (window.innerWidth - size.width) / 2;
      const frameTop = bounds?.top ?? top ?? props.geometry.floatingDrop;
      setCircles(
        placed.map((p) => ({
          id: p.button.id,
          reach: {
            x: frameLeft + p.cx - DIAMETER / 2,
            y: frameTop + p.cy - DIAMETER / 2,
            width: DIAMETER,
            height: DIAMETER,
            topRadius: DIAMETER / 2,
            bottomRadius: DIAMETER / 2,
          },
        })),
      );
      if (performance.now() - started < 220) raf = requestAnimationFrame(follow);
    };
    follow();
    return () => {
      cancelAnimationFrame(raf);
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
          <Bubble key={p.button.id} placed={p} visible={props.visible} delay={props.delay} />
        ))}
      </AnimatePresence>
    </div>
  );
}

function Bubble({ placed, visible, delay }: { placed: Placed; visible: boolean; delay: number }) {
  useLocale();
  const reducedMotion = useReducedMotion();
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
  const hidden = { "--n-quick-bubble-scale": reducedMotion ? 1 : 0.4, opacity: 0 };
  const hide = { ...hidden, transition: { duration: 0.16, ease: "easeIn" as const } };

  // The window is cut to what is drawn, so the circle is only cut out at the size it has now.
  useEffect(() => () => setCircleScale(id, 0), [id]);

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
        onUpdate={(latest) => {
          const scale = Number(latest["--n-quick-bubble-scale"]);
          setCircleScale(id, Number(latest.opacity) > 0.01 && scale > 0 ? scale : 0);
        }}
        initial={hidden}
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
