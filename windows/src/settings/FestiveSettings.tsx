// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

// Settings › Holidays: the snow, the lights and the rest of the holiday look,
// with a small open island to try them in (FestiveSettings.swift).

import { CalendarDays, CloudSnow, Lightbulb, PartyPopper, Shirt } from "lucide-react";
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { FairyLights } from "../festive/FairyLights";
import { paintLandscape } from "../festive/landscape";
import { SceneCanvas } from "../festive/Scene";
import { FESTIVE_MODES, type FestiveMode } from "../festive/season";
import { festiveStrings as S } from "../festive/strings";
import { useLocale } from "../i18n";
import { islandPath, makeGeometry } from "../island/geometry";
import type { IslandSettings } from "../island/settings";
import { MascotFace } from "../mascot/MascotView";
import { STANDARD_LOOK } from "../mascot/model";
import { Clawd, useReducedMotion } from "../sessions/clawd/Clawd";
import type { ClawdCostume } from "../sessions/clawd/costume";
import type { ClawdMotion } from "../sessions/clawd/sprite";
import { useSettings } from "./state";
import { Group, Page, Row, Select, Toggle } from "./ui";
import "./festive-settings.css";

export function FestiveSettings() {
  useLocale();
  const island = useSettings((s) => s.prefs.island);
  const set = useSettings((s) => s.island);
  const still = useReducedMotion();
  const never = island.festive === "never";
  const part = (key: "festiveSnow" | "festiveLights" | "festiveOutfits" | "festiveVisits", title: string) => (
    <Toggle label={title} checked={island[key]} disabled={never} onChange={(on) => set(key, on)} />
  );
  return (
    <Page title={S.title} lead={S.intro}>
      <Stage island={island} />
      {still ? <p className="st-festive-note">{S.stillNote}</p> : null}
      <Group>
        <Row icon={CalendarDays} title={S.look} caption={S.lookCaption}>
          <Select<FestiveMode>
            label={S.look}
            value={island.festive}
            options={FESTIVE_MODES.map((value) => ({ value, label: S.mode(value) }))}
            onChange={(value) => set("festive", value)}
          />
        </Row>
      </Group>
      <Group>
        <Row icon={CloudSnow} title={S.snow} caption={S.snowCaption} disabled={never}>
          {part("festiveSnow", S.snow)}
        </Row>
        <Row icon={Lightbulb} title={S.lights} caption={S.lightsCaption} disabled={never}>
          {part("festiveLights", S.lights)}
        </Row>
        <Row icon={Shirt} title={S.outfits} caption={S.outfitsCaption} disabled={never}>
          {part("festiveOutfits", S.outfits)}
        </Row>
        <Row icon={PartyPopper} title={S.visits} caption={S.visitsCaption} disabled={never || !island.festiveSnow}>
          <Toggle
            label={S.visits}
            checked={island.festiveVisits}
            disabled={never || !island.festiveSnow}
            onChange={(on) => set("festiveVisits", on)}
          />
        </Row>
      </Group>
    </Page>
  );
}

// MARK: Stage

const STAGE = { height: 244, island: 152, widest: 560 };
/** Under this width the words make way for the snowman. */
const NARROW = 340;
/** Enough finished turns for the tree and every present. */
const DRESSED_FOR = 12;

/** Who poses for the picture, and in what when the winter outfits are on. */
const POSING: { shell: ClawdCostume["shell"]; winter: Omit<ClawdCostume, "shell">; motion: ClawdMotion }[] = [
  { shell: "clay", winter: { hat: "santaHat", eyewear: "none", extra: "candyCane" }, motion: "content" },
  { shell: "moss", winter: { hat: "elfHat", eyewear: "none", extra: "giftBox" }, motion: "rest" },
  { shell: "sky", winter: { hat: "earmuffs", eyewear: "none", extra: "cocoa" }, motion: "work" },
  { shell: "amber", winter: { hat: "antlers", eyewear: "redNose", extra: "none" }, motion: "content" },
  { shell: "rose", winter: { hat: "beanie", eyewear: "none", extra: "scarf" }, motion: "rest" },
  { shell: "teal", winter: { hat: "santaHat", eyewear: "whiteBeard", extra: "none" }, motion: "think" },
];
const PLAIN = { hat: "none", eyewear: "none", extra: "none" } as const;
const FIGURE = { width: 48, height: 42, room: 66 };

/** A small open island over a winter night, with exactly what is switched on. */
function Stage({ island }: { island: IslandSettings }) {
  useLocale();
  const [width, setWidth] = useState(0);
  const measure = useCallback((element: HTMLDivElement | null) => {
    if (!element) return undefined;
    const observer = new ResizeObserver(([entry]) => setWidth(Math.floor(entry!.contentRect.width)));
    observer.observe(element);
    setWidth(Math.floor(element.clientWidth));
    return () => observer.disconnect();
  }, []);
  return (
    <div ref={measure} className="st-festive-stage" style={{ height: STAGE.height }}>
      {width > 0 ? <Scenery width={width} /> : null}
      {width > 0 ? <SmallIsland width={width} island={island} /> : null}
    </div>
  );
}

function Scenery({ width }: { width: number }) {
  const canvas = useRef<HTMLCanvasElement>(null);
  useLayoutEffect(() => {
    const context = canvas.current?.getContext("2d");
    if (context) paintLandscape(context, width, STAGE.height);
  }, [width]);
  return <canvas ref={canvas} className="st-festive-night" width={width} height={STAGE.height} aria-hidden />;
}

const STILL = { x: 0, y: 0 };

function SmallIsland({ width, island }: { width: number; island: IslandSettings }) {
  useLocale();
  const on = island.festive !== "never";
  const { silhouette, layout, roundness, shoulderWidth, shoulderHeight } = island;
  const geometry = useMemo(
    () =>
      makeGeometry({
        screen: { width: 1920, height: 1080 },
        devicePixelRatio: 1,
        silhouette,
        layout,
        roundness,
        shoulderWidth,
        shoulderHeight,
      }),
    [silhouette, layout, roundness, shoulderWidth, shoulderHeight],
  );
  const wide = Math.min(STAGE.widest, width - (width < NARROW ? 16 : 40));
  const size = useMemo(() => ({ width: wide, height: STAGE.island }), [wide]);
  const path = useMemo(() => islandPath(geometry, size), [geometry, size]);
  const figures = Math.max(1, Math.min(POSING.length, Math.floor((wide - 60) / FIGURE.room)));

  // Switched on, the sleigh comes at once.
  const visits = on && island.festiveVisits;
  const [shows, setShows] = useState(0);
  const before = useRef(visits);
  useEffect(() => {
    if (visits && !before.current) setShows((count) => count + 1);
    before.current = visits;
  }, [visits]);

  return (
    <div className="st-festive-island" style={{ width: size.width, height: size.height }}>
      <svg width={size.width} height={size.height} aria-hidden>
        <path d={path} fill="#000" />
      </svg>
      {on && island.festiveLights ? (
        <FairyLights geometry={geometry} size={size} offset={STILL} edge="top" picture />
      ) : null}
      <div className="st-festive-content" style={{ clipPath: `path("${path}")` }}>
        {on && island.festiveSnow ? (
          <SceneCanvas geometry={geometry} size={size} edge="top" picture={{ finished: DRESSED_FOR, visits, shows }} />
        ) : null}
        <div className="n-row">
          <div className="n-row-leading">
            <MascotFace look={{ ...STANDARD_LOOK, santa: on && island.festiveOutfits }} size={24} idles />
            <span className="st-festive-words">
              <strong>{S.tryIt}</strong>
              {on && island.festiveSnow && width >= NARROW ? <span>{S.tryItCaption}</span> : null}
            </span>
          </div>
          <div className="n-row-trailing" />
        </div>
        <div className="n-page">
          <div className="st-festive-card">
            {POSING.slice(0, figures).map(({ shell, winter, motion }) => (
              <Clawd
                key={shell}
                costume={{ shell, ...(on && island.festiveOutfits ? winter : PLAIN) }}
                motion={motion}
                seed={shell}
                bubbles={false}
                width={FIGURE.width}
                height={FIGURE.height}
              />
            ))}
          </div>
        </div>
      </div>
    </div>
  );
}
