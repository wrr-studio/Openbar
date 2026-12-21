// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The sections gallery (NotchSectionsView.swift; spec 01-shell §5): tiles
// 92 × 86 at least, 8 apart, radius 16, three rows in view, whole-row paging
// with a dot column on the right.

import { useLocale, t } from "../../i18n";

import { useEffect, useMemo, useRef, useState } from "react";
import { moduleInfo, type ModuleId } from "../modules";
import type { IslandSettings } from "../settings";
import { galleryColumns, modulesOf, useIsland } from "../store";
import { usePixelSnap } from "./pixelSnap";
import { SectionTileFace } from "./SectionTileFace";

const ROW = 86;
const GAP = 8;
/**
 * Room past the rows before the viewport clips. At 125% with the island scaled
 * to fit, the row edge falls inside a device pixel, and a clip right on it
 * shaves a Classic tile's 1 px border off (Glass draws 3 px inside its tile).
 * It stays well under the gap, so no neighbouring row shows.
 */
const SLACK = 2;

export function SectionsGallery(props: { width: number; height: number; large?: boolean }) {
  const rowHeight = props.large ? 100 : ROW;
  const gap = props.large ? 10 : GAP;
  const language = useLocale();
  const settings = useIsland((s) => s.settings);
  const selected = useIsland((s) => s.selected);
  const query = useIsland((s) => s.sectionQuery);
  const select = useIsland((s) => s.select);
  const modules = useMemo(() => modulesOf({ settings }), [settings]);
  const shown = useMemo(() => {
    const q = query.trim().toLocaleLowerCase(language);
    return q ? modules.filter((id) => t(`module.${id}`).toLocaleLowerCase(language).includes(q)) : modules;
  }, [modules, query, language]);
  const columns = galleryColumns(props.width - (props.large ? 24 : 0));
  const visibleRows = Math.max(1, Math.min(3, Math.floor((props.height + gap) / (rowHeight + gap))));
  const rows = Math.ceil(shown.length / columns);
  const [row, setRow] = useState(0);
  const [highlight, setHighlight] = useState(0);
  // The highlight shows only while the keyboard (or a search) drives it: shown
  // from the start it lit the first tile as if that section were open, next
  // to the open section's own mark.
  const [keyboard, setKeyboard] = useState(false);
  const pages = Math.max(1, rows - visibleRows + 1);
  const grid = useRef<HTMLDivElement>(null);
  usePixelSnap(grid, ".n-tile-icon", [shown, columns, row, props.width, props.height, props.large, settings]);

  useEffect(() => {
    setHighlight(0);
    setRow(0);
  }, [query]);

  useEffect(() => setRow((current) => Math.min(current, pages - 1)), [pages]);

  // Arrows move the highlight in grid order, Return opens it (spec §2.6).
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.ctrlKey || e.altKey || e.metaKey) return;
      let next = highlight;
      if (e.key === "ArrowRight" || (e.key === "Tab" && !e.shiftKey)) next += 1;
      else if (e.key === "ArrowLeft" || (e.key === "Tab" && e.shiftKey)) next -= 1;
      else if (e.key === "ArrowDown") next += columns;
      else if (e.key === "ArrowUp") next -= columns;
      else if (e.key === "Enter") {
        const id = shown[highlight];
        if (id) select(id);
        e.preventDefault();
        return;
      } else return;
      e.preventDefault();
      if (!keyboard && !query.trim()) {
        // The first arrow shows where the keyboard stands, on the open section.
        setKeyboard(true);
        const open = shown.indexOf(selected);
        next = open >= 0 ? open : 0;
      }
      next = Math.max(0, Math.min(shown.length - 1, next));
      setHighlight(next);
      const r = Math.floor(next / columns);
      setRow((current) => (r < current ? r : r >= current + visibleRows ? r - visibleRows + 1 : current));
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [highlight, columns, shown, select, visibleRows, keyboard, query, selected]);

  // A wheel notch steps one whole row.
  const onWheel = (e: React.WheelEvent) => {
    if (Math.abs(e.deltaY) < 4) return;
    setRow((r) => Math.max(0, Math.min(pages - 1, r + (e.deltaY > 0 ? 1 : -1))));
  };

  return (
    <div className="n-gallery" onWheel={onWheel} onPointerMove={() => keyboard && setKeyboard(false)}>
      <div
        className="n-gallery-viewport"
        style={{
          height:
            Math.min(props.height, Math.max(0, Math.min(rows, visibleRows) * (rowHeight + gap) - gap)) + 2 * SLACK,
          boxSizing: "border-box",
          paddingBlock: SLACK,
          marginBlock: -SLACK,
        }}
        // Rows move by transform alone: a tile taking focus must not scroll the viewport under them.
        onScroll={(e) => {
          e.currentTarget.scrollTop = 0;
        }}
      >
        <div
          ref={grid}
          className="n-gallery-grid"
          style={{
            gridTemplateColumns: `repeat(${columns}, minmax(0, 1fr))`,
            gridAutoRows: rowHeight,
            gap,
            // A page moves by transform, not scrollTop: a scroll offset lands on a device
            // pixel, and at 125% with the island scaled to fit the last row then ends up to a
            // pixel past the page, which cuts a Classic tile's bottom edge off (Glass draws
            // 3 px inside its tile, so it never showed).
            transform: `translateY(${-row * (rowHeight + gap)}px)`,
          }}
        >
          {shown.map((id, index) => (
            <Tile
              key={id}
              id={id}
              current={id === selected}
              highlighted={index === highlight && (keyboard || query.trim() !== "")}
              onSelect={select}
              showLabels={settings.showSectionTileLabels}
              style={settings.sectionTileStyle}
              large={props.large}
            />
          ))}
        </div>
      </div>
      {pages > 1 ? (
        <div className="n-gallery-dots">
          {Array.from({ length: pages }, (_, i) => (
            <button
              key={i}
              type="button"
              className={`n-gallery-dot${i === row ? " is-current" : ""}`}
              aria-label={`${i + 1}`}
              onClick={() => setRow(i)}
            />
          ))}
        </div>
      ) : null}
    </div>
  );
}

/**
 * Glass lights its rim near the pointer (section-tiles.css): hand it the
 * pointer in the glass's own pixels, which sit 5 px and 3 px inside the tile,
 * undoing the island's fit zoom. Set straight on the element, so moving the
 * pointer never re-renders the gallery.
 */
function followPointer(e: React.PointerEvent<HTMLButtonElement>) {
  const tile = e.currentTarget;
  const box = tile.getBoundingClientRect();
  const zoom = (tile as HTMLElement & { currentCSSZoom?: number }).currentCSSZoom || 1;
  tile.style.setProperty("--n-ring-x", `${(e.clientX - box.left) / zoom - 5}px`);
  tile.style.setProperty("--n-ring-y", `${(e.clientY - box.top) / zoom - 3}px`);
}

function Tile(props: {
  id: ModuleId;
  current: boolean;
  highlighted: boolean;
  onSelect: (id: ModuleId) => void;
  showLabels: boolean;
  style: IslandSettings["sectionTileStyle"];
  large?: boolean;
}) {
  useLocale();
  const info = moduleInfo(props.id);
  const name = t(`module.${props.id}`);
  const shortcut = info.shortcutKey.toUpperCase();
  return (
    <button
      type="button"
      className={`n-tile is-${props.style}${props.highlighted ? " is-highlighted" : ""}`}
      aria-label={name}
      aria-current={props.current ? "true" : undefined}
      aria-keyshortcuts={`Control+Alt+${shortcut}`}
      title={props.showLabels ? undefined : `${name}  ${t("windows.island.ctrlAlt")}${shortcut}`}
      onClick={() => props.onSelect(props.id)}
      onPointerMove={props.style === "glass" ? followPointer : undefined}
    >
      <SectionTileFace
        info={info}
        name={name}
        showLabels={props.showLabels}
        classic={props.style === "classic"}
        current={props.current}
        large={props.large}
      />
    </button>
  );
}
