// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The open island (NotchView.expanded; spec 01-shell §1.5): a 36 pt top row,
// then the page, 28 pt in from each side and 16 pt from the bottom.

import { useLocale, t } from "../../i18n";

import { ChevronLeft, LayoutGrid, Pin, Search } from "lucide-react";
import { type ComponentType, memo, type ReactNode, useEffect, useRef, useState } from "react";

import {
  type Edge,
  type Geometry,
  headerMetrics,
  contentInsets,
  expandedWidth,
  fitContent,
  outlineGeometry,
} from "../geometry";
import { SnowScene } from "../../festive/Scene";
import { type ModuleId, moduleInfo } from "../modules";
import type { Size } from "../motion";
import { galleryHeight, modulesOf, useIsland } from "../store";
import { EmptyState, IconButton } from "./Controls";
import { SectionsGallery } from "./Sections";

export interface PageProps {
  width: number;
  height: number;
}

export interface PageDefinition {
  Page: ComponentType<PageProps>;
  /** Lay out the page in the available space at the display's CSS pixel size. */
  responsive?: boolean;
  /** Items on the left of the top row, in place of the sections button. */
  Leading?: ComponentType;
  /** Items on the right of the top row. */
  Trailing?: ComponentType;
}

/** Section pages register here as they are built. */
export const pages: Partial<Record<ModuleId, PageDefinition>> = {};

/** The taskbar panel's round corner, which the holiday snow lies along. */
const TASKBAR_CORNER = 12;

interface ExpandedProps {
  geometry: Geometry;
  size: Size;
  hasRow: boolean;
  contentHeightOverride?: number;
  /** The display's edge the island hangs from; the holiday snow lies by it. */
  edge?: Edge;
}

/**
 * The island draws again whenever anything in its store changes (the pointer
 * coming in, a notice, each step of an opening), each time with a new `size`
 * of the same value. The page under it draws again only for its own props
 * and the stores it reads.
 */
export const Expanded = memo(ExpandedView, sameExpandedProps);

export function sameExpandedProps(a: ExpandedProps, b: ExpandedProps) {
  return (
    a.geometry === b.geometry &&
    a.hasRow === b.hasRow &&
    a.contentHeightOverride === b.contentHeightOverride &&
    a.edge === b.edge &&
    a.size.width === b.size.width &&
    a.size.height === b.size.height
  );
}

function ExpandedView(props: ExpandedProps) {
  useLocale();
  const { geometry, size, hasRow, edge = "top" } = props;
  // Each layer keeps the page it opened with: its content key names that
  // page, and while it fades out it must not draw a second copy of the
  // page replacing it (whose effects would then run twice).
  const [showingSections] = useState(() => useIsland.getState().showingSections);
  const [selected] = useState(() => useIsland.getState().selected);
  const pinned = useIsland((s) => s.pinned);
  const silhouette = useIsland((s) => s.settings.silhouette);
  const taskbarMode = useIsland((s) => s.settings.shellMode === "taskbar");
  const hasExploreBubble = useIsland(
    (s) => s.settings.shellMode !== "taskbar" && s.settings.quickAccess.some((b) => b.action.kind === "explore"),
  );
  const pageHeight = useIsland((s) => s.pageContent[selected]);
  const moduleCount = useIsland((s) => modulesOf(s).length);
  const enlarged = useIsland((s) => selected === "sessions" && s.sessionsEnlarged && !s.showingSections);
  const header = headerMetrics(geometry, hasRow);
  const baseInsets = contentInsets(geometry, size);
  const insets = taskbarMode ? { horizontal: 16, bottom: 12 } : baseInsets;
  const page = pages[selected];
  const responsivePage = !showingSections && page?.responsive;
  const availableWidth = Math.max(0, size.width - 2 * insets.horizontal);
  // Pages and header share one coordinate system. Fit that whole layout into
  // the usable contour, so fixed-size glyphs, gaps and controls scale together.
  const reference = { ...geometry, input: { ...geometry.input, layout: "spacious" as const } };
  const referenceWidth = expandedWidth(reference, {
    natural: showingSections ? undefined : moduleInfo(selected).naturalWidth,
  });
  const contentWidth =
    taskbarMode || responsivePage
      ? Math.max(1, availableWidth)
      : enlarged
        ? Math.max(344, size.width - 2 * insets.horizontal)
        : referenceWidth - 56;
  // Move the whole page's scrollable edge inward. A wider scrollbar with a
  // transparent border gets clipped by n-page and also eats into its content.
  const pageWidth = taskbarMode && !showingSections ? Math.max(1, contentWidth - 8) : contentWidth;
  const contentHeight = responsivePage
    ? Math.max(0, size.height - header.pageTopInset - insets.bottom)
    : (props.contentHeightOverride ??
      (enlarged
        ? Math.max(264, size.height - header.pageTopInset - insets.bottom)
        : showingSections
          ? galleryHeight(moduleCount, contentWidth + 56)
          : (pageHeight ?? 264)));
  const layoutHeight = header.pageTopInset - header.headerTopInset + contentHeight;
  const fit = responsivePage
    ? { scale: 1, x: 0, y: 0 }
    : fitContent(
        {
          width: availableWidth,
          height: Math.max(0, size.height - header.headerTopInset - insets.bottom),
        },
        { width: contentWidth, height: layoutHeight },
      );
  // Fit by zoom, not a scale transform: WebView lays the page out at its display
  // size and paints text and icons there. Under a scale (even 0.994) every
  // animated card was redrawn from a stretched bitmap and stayed soft until its
  // animation ended.
  const layoutZoom = responsivePage || fit.scale <= 0 ? 1 : fit.scale;
  // A page's fixed-position parts are placed against the layout, as they were
  // under the scale; an identity transform keeps it their containing block.
  const layoutTransform = responsivePage ? undefined : fit.scale <= 0 ? "scale(0)" : "translate(0px)";

  let leading: ReactNode = null;
  if (showingSections) {
    leading = (
      <>
        <IconButton icon={ChevronLeft} label={t("island.back")} onClick={() => useIsland.getState().toggleSections()} />
        <SectionSearch />
      </>
    );
  } else if (page?.Leading) {
    leading = <page.Leading />;
  } else if (!hasExploreBubble && !taskbarMode) {
    leading = (
      <IconButton
        icon={LayoutGrid}
        label={t("island.sections")}
        onClick={() => useIsland.getState().toggleSections()}
      />
    );
  }
  const Trailing = !showingSections ? page?.Trailing : undefined;

  return (
    <div className="n-expanded" style={{ width: size.width, height: size.height }}>
      <SnowScene
        // Away from the top a page is laid out as a capsule's, whatever the outline.
        geometry={edge === "top" ? geometry : outlineGeometry(geometry, silhouette)}
        size={size}
        edge={edge}
        corner={taskbarMode ? TASKBAR_CORNER : undefined}
      />
      <div
        className="n-expanded-layout"
        style={{
          width: contentWidth,
          height: layoutHeight,
          left: (insets.horizontal + fit.x) / layoutZoom,
          top: (header.headerTopInset + fit.y) / layoutZoom,
          zoom: layoutZoom === 1 ? undefined : layoutZoom,
          transform: layoutTransform,
        }}
      >
        {header.headerRowHeight > 0 ? (
          <div
            className="n-row"
            style={{
              top: 0,
              height: header.headerRowHeight,
              left: 0,
              right: 0,
            }}
          >
            <div className="n-row-leading">
              {taskbarMode && !showingSections ? (
                <IconButton
                  icon={LayoutGrid}
                  label={t("island.sections")}
                  onClick={() => useIsland.getState().toggleSections()}
                />
              ) : null}
              {leading}
            </div>
            <div className="n-row-trailing">
              {Trailing ? <Trailing /> : null}
              {pinned ? <Pin className="n-pin-mark" size={11} /> : null}
            </div>
          </div>
        ) : null}
        <div
          className="n-page"
          style={{
            top: header.pageTopInset - header.headerTopInset,
            left: 0,
            width: pageWidth,
            height: contentHeight,
          }}
        >
          {showingSections ? (
            <SectionsGallery
              width={taskbarMode ? contentWidth : contentWidth + 56}
              height={contentHeight}
              large={taskbarMode}
            />
          ) : page ? (
            <page.Page width={pageWidth} height={contentHeight} />
          ) : (
            <PlaceholderPage module={selected} />
          )}
        </div>
      </div>
    </div>
  );
}

function PlaceholderPage({ module }: { module: ModuleId }) {
  useLocale();
  return <EmptyState icon={moduleInfo(module).icon} title={t(`module.${module}`)} detail={t("island.comingSoon")} />;
}

/** A magnifier that unfolds into a field on hover or typing (ease-out 150 ms, up to 150 pt). */
function SectionSearch() {
  useLocale();
  const query = useIsland((s) => s.sectionQuery);
  const setQuery = useIsland((s) => s.setSectionQuery);
  const [open, setOpen] = useState(false);
  const input = useRef<HTMLInputElement>(null);
  const unfolded = open || query.length > 0;

  // Typing anywhere on the gallery starts a search.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.ctrlKey || e.altKey || e.metaKey || e.key.length !== 1 || document.activeElement === input.current) return;
      setOpen(true);
      input.current?.focus();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  return (
    <label
      className={`n-search${unfolded ? " is-open" : ""}`}
      onMouseEnter={() => setOpen(true)}
      onMouseLeave={() => setOpen(query.length > 0 || document.activeElement === input.current)}
    >
      <Search size={13} strokeWidth={2} />
      <input
        ref={input}
        value={query}
        placeholder={t("island.search")}
        aria-label={t("island.search")}
        onChange={(e) => setQuery(e.target.value)}
        onBlur={() => setOpen(query.length > 0)}
      />
    </label>
  );
}
