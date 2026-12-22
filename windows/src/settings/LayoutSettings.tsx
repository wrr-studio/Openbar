// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Settings › Layout (NotchSettings.swift:225-301): size, shape, capsule fit
// and outline. Every Windows display is one without a notch, so the shape
// and fit always apply; the notched-Mac cards have no place here.

import { t, useLocale } from "../i18n";

import { useLayoutEffect, useRef, useState } from "react";
import { BellRing, ChevronLeft, Maximize2, PersonStanding, Search, Shapes, Square, SquareDashed } from "lucide-react";
import { moduleInfo } from "../island/modules";
import { galleryColumns, modulesOf } from "../island/store";
import { SectionTileFace } from "../island/views/SectionTileFace";
import {
  edgeLayoutGeometry,
  restingSize,
  edgePath,
  notchPath,
  notchMetrics,
  type LayoutPreset,
  type Silhouette,
} from "../island/geometry";
import { useSettings } from "./state";
import type { IslandSettings, SideFigures, SideNotices } from "../island/settings";
import { restingSideSize } from "../island/views/SideStack";
import { constrainIslandPosition, islandEdge, usableDisplayArea } from "../island/placement";
import { T } from "./strings";
import { PositionPreview } from "./PositionPreview";
import { Button, Expander, Group, Page, Row, Segmented, Slider, SubRow, Toggle } from "./ui";

const signed = (v: number) => (v > 0 ? `+${v}` : `${v}`);

const SECTION_PREVIEW_WIDTH = 560;

function SectionStylePreview({ island, style }: { island: IslandSettings; style: IslandSettings["sectionTileStyle"] }) {
  const scene = useRef<HTMLSpanElement>(null);
  const [scale, setScale] = useState(0.45);
  useLayoutEffect(() => {
    const element = scene.current;
    if (!element) return;
    const fit = () => setScale(Math.min(1, element.clientWidth / SECTION_PREVIEW_WIDTH));
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(element);
    return () => observer.disconnect();
  }, []);

  const columns = galleryColumns(SECTION_PREVIEW_WIDTH);
  const modules = modulesOf({ settings: island });
  const pages = Math.ceil(modules.length / columns) - 2;
  return (
    <span ref={scene} className="st-section-style-scene" aria-hidden="true">
      <span className="st-section-style-preview" style={{ width: SECTION_PREVIEW_WIDTH, zoom: scale }}>
        <span className="st-section-style-toolbar">
          <ChevronLeft size={16} />
          <Search size={16} />
        </span>
        <span className="st-section-style-gallery">
          <span className="st-section-style-grid" style={{ gridTemplateColumns: `repeat(${columns}, minmax(0, 1fr))` }}>
            {/* At rest, as the gallery opens: no tile lit, since nothing points at one. */}
            {modules.slice(0, columns * 3).map((id) => (
              <span key={id} className={`n-tile is-${style}`}>
                <SectionTileFace
                  info={moduleInfo(id)}
                  name={t(`module.${id}`)}
                  showLabels={island.showSectionTileLabels}
                  classic={style === "classic"}
                />
              </span>
            ))}
          </span>
          <span className="st-section-style-pages">
            {pages > 1 && Array.from({ length: pages }, (_, page) => <span key={page} />)}
          </span>
        </span>
      </span>
    </span>
  );
}

export function LayoutSettings() {
  useLocale();
  const island = useSettings((s) => s.prefs.island);
  const set = useSettings((s) => s.island);
  const custom = island.layout === "custom";
  const fit = island.capsuleFit;
  const screen = { width: window.screen.width || 1920, height: window.screen.height || 1080 };
  const usable = usableDisplayArea(screen);
  const edge = islandEdge(constrainIslandPosition(island.position, screen, usable), screen, usable);
  const side = edge === "left" || edge === "right";
  const distanceLabel = {
    top: T.layout.fromTop,
    bottom: T.layout.fromBottom,
    left: T.layout.fromLeft,
    right: T.layout.fromRight,
  }[edge];
  const ears = notchMetrics(island.notchWidth, island.notchHeight, island);
  const capsuleGeometry = edgeLayoutGeometry(
    {
      screen: { width: 1920, height: 1080 },
      devicePixelRatio: window.devicePixelRatio || 1,
      silhouette: "capsule",
      layout: island.layout,
      capsuleFit: fit,
      roundness: island.roundness,
    },
    edge,
  );
  const capsuleSize = restingSize(capsuleGeometry);
  const previewSize = side ? restingSideSize(capsuleGeometry, island.idleContent, capsuleSize) : capsuleSize;
  const previewScale = side ? 0.36 : 1;
  const previewX =
    edge === "left"
      ? 8 + fit.drop * previewScale
      : edge === "right"
        ? 192 - fit.drop * previewScale - previewSize.width * previewScale
        : (200 - previewSize.width) / 2;
  const previewY =
    edge === "top"
      ? 8 + fit.drop * previewScale
      : edge === "bottom"
        ? 56 - fit.drop - previewSize.height
        : (96 - previewSize.height * previewScale) / 2;

  return (
    <Page title={T.nav.layout}>
      <Group>
        <PositionPreview island={island} set={set} />
      </Group>
      <Group title={T.layout.sectionTileStyle}>
        <div className="st-section-style-options" role="radiogroup" aria-label={T.layout.sectionTileStyle}>
          {(
            [
              { value: "classic", label: T.layout.classicSectionTiles },
              { value: "glass", label: T.layout.glassSectionTiles },
            ] as const
          ).map(({ value, label }) => (
            <label key={value} className="st-section-style-option">
              <SectionStylePreview island={island} style={value} />
              <span className="st-section-style-label">
                <input
                  type="radio"
                  name="section-tile-style"
                  value={value}
                  checked={island.sectionTileStyle === value}
                  onChange={() => set("sectionTileStyle", value)}
                />
                {label}
              </span>
            </label>
          ))}
        </div>
        <Row title={T.content.showSectionTileLabels}>
          <Toggle
            label={T.content.showSectionTileLabels}
            checked={island.showSectionTileLabels}
            onChange={(on) => set("showSectionTileLabels", on)}
          />
        </Row>
      </Group>
      <Group>
        <Row icon={Shapes} title={T.layout.shape} caption={T.layout.shapeCaption}>
          <Segmented<Silhouette>
            label={T.layout.shape}
            value={island.silhouette}
            onChange={(v) => set("silhouette", v)}
            options={[
              { value: "notch", label: T.layout.notch },
              { value: "capsule", label: T.layout.capsule },
            ]}
          />
        </Row>

        {island.silhouette === "notch" ? (
          <Expander icon={SquareDashed} title={T.layout.notchFit} caption={T.layout.notchFitCaption} defaultOpen>
            <div className="st-notch-preview">
              <svg
                viewBox={`-12 -8 ${island.notchWidth + 24} ${island.notchHeight + 20}`}
                role="img"
                aria-label={T.layout.notchPreview}
              >
                <path d={notchPath(island.notchWidth, island.notchHeight, island)} fill="#000" />
                <path
                  d={`M0 0 C${ears.s * 0.55228475} 0 ${ears.s} ${ears.rise * (1 - 0.55228475)} ${ears.s} ${ears.rise}`}
                />
                <path
                  d={`M${island.notchWidth} 0 C${island.notchWidth - ears.s * 0.55228475} 0 ${island.notchWidth - ears.s} ${ears.rise * (1 - 0.55228475)} ${island.notchWidth - ears.s} ${ears.rise}`}
                />
              </svg>
              <span>{T.layout.notchPreviewCaption}</span>
            </div>
            <SubRow title={T.layout.shoulderWidth} caption={T.layout.shoulderWidthCaption}>
              <Slider
                label={T.layout.shoulderWidth}
                min={0}
                max={300}
                step={5}
                value={island.shoulderWidth}
                format={(v) => v + "%"}
                onChange={(v) => set("shoulderWidth", v)}
              />
            </SubRow>
            <SubRow title={T.layout.shoulderHeight} caption={T.layout.shoulderHeightCaption}>
              <Slider
                label={T.layout.shoulderHeight}
                min={0}
                max={300}
                step={5}
                value={island.shoulderHeight}
                format={(v) => v + "%"}
                onChange={(v) => set("shoulderHeight", v)}
              />
            </SubRow>
            <SubRow title={T.layout.width}>
              <Slider
                label={T.layout.notchFit + ", " + T.layout.width}
                min={100}
                max={400}
                step={5}
                value={island.notchWidth}
                format={(v) => v + " px"}
                onChange={(v) => set("notchWidth", v)}
              />
            </SubRow>
            <SubRow title={T.layout.height}>
              <Slider
                label={T.layout.notchFit + ", " + T.layout.height}
                min={20}
                max={64}
                step={1}
                value={island.notchHeight}
                format={(v) => v + " px"}
                onChange={(v) => set("notchHeight", v)}
              />
            </SubRow>
          </Expander>
        ) : null}

        {island.silhouette === "capsule" ? (
          <Expander
            icon={SquareDashed}
            title={T.layout.capsuleFit}
            caption={
              edge === "top"
                ? T.layout.capsuleFitCaption
                : edge === "bottom"
                  ? T.layout.capsuleFitCaptionBottom
                  : T.layout.capsuleFitCaptionSide
            }
            defaultOpen
          >
            <div className="st-notch-preview">
              <svg viewBox={`0 0 200 ${side ? 96 : 64}`} role="img" aria-label={T.layout.capsulePreview}>
                {side ? (
                  <line
                    x1={edge === "left" ? 8 : 192}
                    x2={edge === "left" ? 8 : 192}
                    y1="0"
                    y2="96"
                    stroke="#777"
                    strokeWidth="0.5"
                  />
                ) : (
                  <line
                    x1="0"
                    x2="200"
                    y1={edge === "top" ? 8 : 56}
                    y2={edge === "top" ? 8 : 56}
                    stroke="#777"
                    strokeWidth="0.5"
                  />
                )}
                <g transform={`translate(${previewX} ${previewY}) scale(${previewScale})`}>
                  <path d={edgePath(capsuleGeometry, previewSize, edge)} fill="#000" />
                </g>
              </svg>
              <span>{edge === "top" ? T.layout.capsulePreviewCaption : T.layout.capsulePreviewCaptionEdge}</span>
            </div>
            <SubRow title={T.layout.width}>
              <Slider
                label={`${T.layout.capsuleFit}, ${T.layout.width}`}
                min={side ? -4 : -40}
                max={side ? 4 : 40}
                step={side ? 1 : 2}
                value={side ? fit.height : fit.width}
                format={signed}
                onChange={(v) => set("capsuleFit", { ...fit, [side ? "height" : "width"]: v })}
              />
            </SubRow>
            <SubRow title={T.layout.height}>
              <Slider
                label={`${T.layout.capsuleFit}, ${T.layout.height}`}
                min={side ? -40 : -4}
                max={side ? 40 : 4}
                step={side ? 2 : 1}
                value={side ? fit.width : fit.height}
                format={signed}
                onChange={(v) => set("capsuleFit", { ...fit, [side ? "width" : "height"]: v })}
              />
            </SubRow>
            <SubRow title={distanceLabel}>
              <Slider
                label={`${T.layout.capsuleFit}, ${distanceLabel}`}
                min={0}
                max={20}
                step={1}
                value={fit.drop}
                onChange={(v) => set("capsuleFit", { ...fit, drop: v })}
              />
            </SubRow>
          </Expander>
        ) : null}

        <Row icon={Shapes} title={T.layout.corners} caption={T.layout.cornersCaption}>
          <Slider
            label={T.layout.corners}
            min={0}
            max={200}
            step={5}
            value={island.roundness}
            format={(v) => v + "%"}
            onChange={(v) => set("roundness", v)}
          />
        </Row>

        <Row title={T.layout.resetShape}>
          <Button
            onClick={() =>
              useSettings.getState().patch({
                island: {
                  notchWidth: null,
                  notchHeight: null,
                  roundness: null,
                  shoulderWidth: null,
                  shoulderHeight: null,
                  capsuleFit: null,
                },
              })
            }
          >
            {T.layout.resetShape}
          </Button>
        </Row>

        <Expander
          icon={Maximize2}
          title={T.layout.size}
          caption={T.layout.sizeCaption}
          defaultOpen={false}
          control={
            <Segmented<LayoutPreset>
              label={T.layout.size}
              value={island.layout}
              onChange={(v) => set("layout", v)}
              options={[
                { value: "compact", label: T.layout.compact },
                { value: "spacious", label: T.layout.spacious },
                { value: "custom", label: T.layout.custom },
              ]}
            />
          }
        >
          <SubRow title={T.layout.width} disabled={!custom}>
            <Slider
              label={T.layout.width}
              min={360}
              max={600}
              step={10}
              value={island.customWidth}
              disabled={!custom}
              format={(v) => `${v} px`}
              onChange={(v) => set("customWidth", v)}
            />
          </SubRow>
          <SubRow title={T.layout.maxHeight} caption={T.layout.customCaption} disabled={!custom}>
            <Slider
              label={T.layout.maxHeight}
              min={260}
              max={640}
              step={10}
              value={island.customHeight}
              disabled={!custom}
              format={(v) => `${v} px`}
              onChange={(v) => set("customHeight", v)}
            />
          </SubRow>
        </Expander>

        <Row icon={Square} title={T.layout.outline} caption={T.layout.outlineCaption}>
          <Toggle label={T.layout.outline} checked={island.outline} onChange={(on) => set("outline", on)} />
        </Row>

        <Row icon={PersonStanding} title={T.layout.sideFigures} caption={T.layout.sideFiguresCaption}>
          <Segmented<SideFigures>
            label={T.layout.sideFigures}
            value={island.sideFigures}
            onChange={(v) => set("sideFigures", v)}
            options={[
              { value: "moving", label: T.layout.sideFiguresMoving },
              { value: "still", label: T.layout.sideFiguresStill },
              { value: "off", label: T.layout.sideFiguresOff },
            ]}
          />
        </Row>

        <Row icon={BellRing} title={T.layout.sideNotices} caption={T.layout.sideNoticesCaption}>
          <Segmented<SideNotices>
            label={T.layout.sideNotices}
            value={island.sideNotices}
            onChange={(v) => set("sideNotices", v)}
            options={[
              { value: "compact", label: T.layout.sideNoticesCompact },
              { value: "card", label: T.layout.sideNoticesCard },
            ]}
          />
        </Row>
      </Group>
    </Page>
  );
}
