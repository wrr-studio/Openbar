// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { useLocale, t } from "../../i18n";

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { type CSSProperties, useContext, useId, useRef } from "react";

import {
  activityPickerLayout,
  activitySize,
  sideFrame,
  sidePickerLayout,
  type SidePickerLayout,
  sideStripSize,
  stripEnds,
  type Geometry,
} from "../geometry";
import { type ModuleId, moduleInfo } from "../modules";
import type { Size } from "../motion";
import { compactActivities, useIsland, visibleActivity, type ActivityId } from "../store";
import { DrawnOffset, DrawnSize, RestPlace } from "../surface/DrawnSize";
import { gridLength, onGrid } from "../surface/grid";
import { activitySideSizes, ActivityStrip } from "./Activity";
import { MascotActivityVisit } from "../../mascot/MascotActivityVisit";

/** Compact activities keep their own controls while stacking them along a side edge. */
export function fitPortraitSize(size: Size, screen: Size): Size {
  const height = Math.max(1, Math.min(size.height, screen.height - 24));
  return { width: Math.max(1, Math.min(size.width, screen.width - 24, height - 8)), height };
}

/** An activity's strip standing on a side edge: as long as what its side view stacks; an
 * activity without one is at least as long as its landscape strip is wide. */
export function portraitActivitySize(size: Size, screen: Size, id: ActivityId | undefined, geometry: Geometry): Size {
  const own = id ? activitySideSizes[id]?.(geometry) : undefined;
  const least = sideStripSize(geometry, 0);
  return fitPortraitSize(own ?? { width: least.width, height: Math.max(least.height, size.width) }, screen);
}

const CHOICE_FONT = "500 12px 'Inter Variable', Inter, sans-serif";
let measureCanvas: HTMLCanvasElement | undefined;
/** The widest of the choices' names, as drawn. */
export function choiceLabelWidth(labels: string[]): number {
  if (typeof document === "undefined") return Math.max(0, ...labels.map((label) => label.length * 7));
  measureCanvas ??= document.createElement("canvas");
  const ctx = measureCanvas.getContext("2d")!;
  ctx.font = CHOICE_FONT;
  return Math.max(0, ...labels.map((label) => Math.ceil(ctx.measureText(label).width) + 1));
}

/** The name a choice reads. */
export function choiceLabel(id: ActivityId, module: ModuleId): string {
  return id === "music" ? t("activity.music") : t(`module.${module}`);
}

/** The chooser on a side edge: the tallest strip against the edge, the choices beside it (sidePickerLayout). */
export function portraitPicker(strips: Size[], ids: ActivityId[], geometry: Geometry): SidePickerLayout {
  const stripHeight = Math.max(
    0,
    ...strips.map((size, i) => portraitActivitySize(size, geometry.screen, ids[i], geometry).height),
  );
  const state = useIsland.getState();
  const labels = ids.map((id) => choiceLabel(id, state.activities[id]!.opens));
  return sidePickerLayout(
    geometry,
    { width: geometry.stripHeight, height: stripHeight },
    ids.length,
    choiceLabelWidth(labels),
  );
}

/** The chooser is deeper than it is long at times; only the screen bounds it. */
const fitPickerSize = (size: Size, screen: Size): Size => ({
  width: Math.max(1, Math.min(size.width, screen.width - 24)),
  height: Math.max(1, Math.min(size.height, screen.height - 24)),
});

export function portraitPickerSize(strips: Size[], screen: Size, ids: ActivityId[], geometry: Geometry): Size {
  return fitPickerSize(portraitPicker(strips, ids, geometry).size, screen);
}

/** Keep one strip mounted while the choices and the surrounding surface open or close. */
export function ActivityPicker({
  geometry,
  size,
  visible,
  vertical = false,
  edge = "left",
  openOnReselect = false,
}: {
  geometry: Geometry;
  size: Size;
  visible: boolean;
  vertical?: boolean;
  edge?: "top" | "bottom" | "left" | "right";
  openOnReselect?: boolean;
}) {
  useLocale();
  const state = useIsland();
  const choices = compactActivities(state);
  const active = visibleActivity(state);
  const selected = visible ? (active && choices.includes(active) ? active : choices[0]) : active;
  const highlight = useId();
  const buttons = useRef(new Map<ActivityId, HTMLButtonElement>());
  const clickedChoice = useRef<ActivityId | null>(null);
  const reduce = useReducedMotion();
  const drawn = useContext(DrawnSize) ?? size;
  const surface = useContext(DrawnOffset)?.(drawn).at;
  const placeOf = useContext(RestPlace);
  const closingPicker = useRef(false);
  if (!selected) return null;
  const strips = choices.map((id) =>
    activitySize(geometry, state.activities[id]!.wing, state.activities[id]!.capsuleContent),
  );
  const activity = state.activities[selected]!;
  const strip = vertical
    ? portraitActivitySize(
        activitySize(geometry, activity.wing, activity.capsuleContent),
        geometry.screen,
        selected,
        geometry,
      )
    : activitySize(geometry, activity.wing, activity.capsuleContent);
  // The side strip must follow the surface's drawn size, not the menu's final
  // width. A flex row at the final width pushed it outside the growing capsule.
  const picker = vertical ? portraitPicker(strips, choices, geometry) : null;
  const pickerSize = picker ? fitPickerSize(picker.size, geometry.screen) : size;
  // An edge notch's ears take its ends: what the strip shows lies between them.
  // Upright, the strip keeps them clear itself (sideFrame).
  const ends = vertical ? 0 : stripEnds(geometry);
  const content = vertical ? strip : { width: Math.max(0, strip.width - 2 * ends), height: strip.height };
  const frame = vertical ? sideFrame(geometry, strip) : null;
  const expansion = vertical
    ? Math.max(0, Math.min(1, (drawn.width - strip.width) / Math.max(1, pickerSize.width - strip.width)))
    : 1;
  const layout = vertical
    ? { size: drawn, headerHeight: drawn.height, horizontal: 0, columns: 1 }
    : activityPickerLayout(geometry, strips);
  const menuOpacity = Math.max(0, Math.min(1, (expansion - 0.82) / 0.18));
  // The strip stays against the edge where it stood; the choices open beside it.
  const choiceWidth = picker?.choiceWidth ?? 0;
  const menuHeight = Math.min(picker?.menuHeight ?? 0, Math.max(1, pickerSize.height - 24));
  const menuLeft =
    edge === "right" ? drawn.width - (picker?.choicesFromEdge ?? 0) - choiceWidth : (picker?.choicesFromEdge ?? 0);
  // The strip stays as it is while the taller chooser closes. Hover, however,
  // rides the surface's actual spring instead of running a second animation
  // toward its destination size.
  if (visible) closingPicker.current = true;
  else if (Math.abs(drawn.width - size.width) < 0.5 && Math.abs(drawn.height - size.height) < 0.5)
    closingPicker.current = false;
  const naturalSize = visible || closingPicker.current;
  // Hover grows the drawn strip a little; what it shows moves out with its
  // ends, upright strips on a side edge too, or the black would swell around
  // still icons. It is moved and never scaled (island.css, `--swell`).
  const swell = naturalSize ? 0 : (vertical ? drawn.height - strip.height : drawn.width - strip.width) / 2;
  // The strip itself keeps its place on the screen meanwhile. In a corner the
  // island grows to one side, and what it shows drifts there with it: moving
  // the strip one way and its ends the other had the icons shake.
  const rest = naturalSize ? undefined : placeOf?.(strip);
  const held = surface && rest;
  const pixel = 1 / geometry.input.devicePixelRatio;
  // Off the half pixel, where text went up or down as it began to move.
  const hair = pixel / 16;
  const middle = Math.max(0, (drawn.height - strip.height) / 2);
  const headerTop = surface
    ? gridLength(onGrid(Math.round((rest?.top ?? surface.y + middle) / pixel) * pixel + hair) - onGrid(surface.y))
    : middle;
  const drift = !held
    ? 0
    : vertical
      ? surface.y + middle - rest.top
      : surface.x + (drawn.width - strip.width) / 2 - rest.left;
  return (
    <div
      className={`n-compact-activity${visible ? " is-choosing" : ""}${vertical ? " is-vertical" : ""}${edge === "bottom" ? " is-bottom" : ""}`}
      style={{
        width: held && !vertical ? drawn.width : layout.size.width,
        height: layout.size.height,
        ...(held && !vertical ? { left: 0, transform: "none" } : {}),
      }}
    >
      <div
        className="n-activity-picker-header"
        style={
          vertical
            ? {
                width: strip.width,
                height: strip.height,
                ...(edge === "right" ? { right: 0 } : { left: 0 }),
                top: headerTop,
              }
            : { height: layout.headerHeight }
        }
        onClick={(event) => {
          if (!visible && !(event.target as Element).closest(".n-activity-picker-strip,button,[role=button]"))
            useIsland.getState().clickClosed();
        }}
      >
        <AnimatePresence mode="wait" initial={false}>
          <motion.div
            key={selected}
            className="n-activity-picker-strip"
            style={{
              width: strip.width,
              height: strip.height,
              left: vertical
                ? 0
                : held
                  ? gridLength(onGrid(rest.left) - onGrid(surface.x))
                  : `calc(50% - ${strip.width / 2}px)`,
              top: vertical ? 0 : hair,
            }}
            initial={{ opacity: 0, filter: reduce ? "blur(0px)" : "blur(4px)" }}
            animate={{ opacity: 1, filter: "blur(0px)" }}
            exit={{ opacity: 0, filter: reduce ? "blur(0px)" : "blur(4px)" }}
            transition={{ duration: reduce ? 0 : 0.12 }}
          >
            <div
              style={
                {
                  position: "relative",
                  width: strip.width,
                  height: strip.height,
                  "--swell": `${swell}px`,
                  "--drift": `${drift}px`,
                  "--pixel": `${pixel}px`,
                } as CSSProperties
              }
            >
              <DrawnSize.Provider value={content}>
                <MascotActivityVisit geometry={geometry} strip={strip}>
                  <div
                    className={vertical ? "n-activity-portrait" : undefined}
                    style={
                      {
                        position: "absolute",
                        left: vertical ? 0 : ends,
                        top: vertical ? ends : 0,
                        "--side-end": frame ? `${frame.end}px` : undefined,
                        "--side-gap": frame ? `${frame.gap}px` : undefined,
                        "--side-inner": frame ? `${frame.inner}px` : undefined,
                      } as CSSProperties
                    }
                  >
                    <ActivityStrip id={selected} geometry={geometry} size={content} />
                  </div>
                </MascotActivityVisit>
              </DrawnSize.Provider>
            </div>
          </motion.div>
        </AnimatePresence>
      </div>
      <AnimatePresence initial={false}>
        {visible || vertical ? (
          <motion.div
            className="n-activity-picker"
            key="choices"
            initial={vertical ? false : { opacity: 0, y: reduce ? 0 : edge === "bottom" ? 4 : -4 }}
            animate={vertical ? { opacity: menuOpacity, x: 0, y: 0 } : { opacity: 1, y: 0 }}
            exit={vertical ? undefined : { opacity: 0, y: reduce ? 0 : edge === "bottom" ? 4 : -4 }}
            transition={{ duration: vertical || reduce ? 0 : 0.12 }}
            style={
              vertical
                ? {
                    width: choiceWidth,
                    height: menuHeight,
                    left: menuLeft,
                    top: (drawn.height - menuHeight) / 2,
                    pointerEvents: visible && expansion > 0.82 ? "auto" : "none",
                  }
                : undefined
            }
          >
            <div
              className="n-activity-picker-choices"
              role="group"
              aria-label={t("island.activities")}
              style={{
                paddingInline: layout.horizontal,
                gridTemplateColumns: `repeat(${layout.columns},minmax(0,1fr))`,
              }}
              onKeyDown={(event) => {
                let next = choices.indexOf(selected);
                if (event.key === "ArrowRight") next = (next + 1) % choices.length;
                else if (event.key === "ArrowLeft") next = (next + choices.length - 1) % choices.length;
                else if (event.key === "Home") next = 0;
                else if (event.key === "End") next = choices.length - 1;
                else return;
                event.preventDefault();
                const choice = choices[next]!;
                if (openOnReselect) clickedChoice.current = choice;
                state.selectCompactActivity(choice);
                buttons.current.get(choice)?.focus({ preventScroll: true });
              }}
            >
              {choices.map((id) => {
                const module = state.activities[id]!.opens;
                const Icon = moduleInfo(module).icon;
                const label = choiceLabel(id, module);
                return (
                  <button
                    key={id}
                    type="button"
                    className={`n-activity-choice${id === selected ? " is-selected" : ""}`}
                    aria-pressed={id === selected}
                    aria-label={label}
                    ref={(element) => {
                      if (element) buttons.current.set(id, element);
                      else buttons.current.delete(id);
                    }}
                    // A choice only picks what the strip shows, as on the Mac;
                    // the strip itself opens its page. In the taskbar panel a
                    // second click on the same choice opens its page.
                    onClick={() => {
                      if (openOnReselect && clickedChoice.current === id) {
                        useIsland.getState().open(module);
                        return;
                      }
                      clickedChoice.current = id;
                      state.selectCompactActivity(id);
                    }}
                  >
                    {id === selected ? (
                      <motion.span
                        className="n-activity-choice-highlight"
                        layoutId={vertical ? undefined : highlight}
                        transition={{ duration: reduce ? 0 : 0.22, ease: [0.16, 1, 0.3, 1] }}
                      />
                    ) : null}
                    <Icon size={14} strokeWidth={1.8} aria-hidden="true" />
                    <span>{label}</span>
                  </button>
                );
              })}
            </div>
          </motion.div>
        ) : null}
      </AnimatePresence>
    </div>
  );
}
