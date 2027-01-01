// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// What the closed island shows: configured idle content, a notice, or the hover
// preview row (NotchView.surface; spec 01-shell §2.2).

import { dateTimeFormat, useLocale, t } from "../../i18n";

import {
  Battery,
  BatteryCharging,
  BatteryFull,
  BatteryLow,
  BatteryMedium,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  ChevronUp,
  LayoutGrid,
} from "lucide-react";
import { useContext, useEffect, useState } from "react";
import {
  alongInset,
  contentInsets,
  edgeInset,
  capsuleBody,
  capsuleRadius,
  type Geometry,
  rowInset,
  sideFrame,
} from "../geometry";
import { fittedSize, RESTING_SIDE_BARS, restingSideCover, restingSideIcon, SIDE_LINE } from "./SideStack";
import type { Size } from "../motion";
import { type Notice, useIsland } from "../store";
import { NoticeDetail } from "../NoticeDetail";
import { SentenceWords } from "../../sessions/SentenceLine";
import { IconButton } from "./Controls";
import { DrawnSize } from "../surface/DrawnSize";
import { AudioIcons } from "../../microphone/Microphone";
import { SessionNoticeMark } from "../../sessions/SessionAvatar";
import { CLAWD_SIZES } from "../../sessions/clawd/sprite";
import type { IdleContent } from "../settings";
import type { IslandEdge } from "../placement";
import { useBattery } from "../battery";
import { BATTERY_WARNING_COLORS, batteryWarning } from "../lowBattery";
import { IdleAgents } from "./IdleAgents";
import { useMusic } from "../../music/store";
import { EqualizerBars } from "../../music/EqualizerBars";
import {
  mascotAtRest,
  mascotEnabled,
  mascotLook,
  mascotShows,
  reactsOn,
  restingMood,
  useMascot,
} from "../../mascot/service";
import { restingTrack, takesOnlyItsWing } from "../../mascot/motion";
import { MascotFace, MascotTrackView } from "../../mascot/MascotView";
import { NOTICE_SIZE } from "../../mascot/model";
import { wrappedLines } from "../wrapText";

function Clock() {
  useLocale();
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    let timer: number | undefined;
    const tick = () => {
      setNow(new Date());
      timer = window.setTimeout(tick, 1000 - (Date.now() % 1000) + 5);
    };
    tick();
    return () => window.clearTimeout(timer);
  }, []);
  return (
    <span className="n-idle-clock" aria-hidden="true">
      {dateTimeFormat({ hour: "numeric", minute: "2-digit", hourCycle: "h23" }).format(now)}
    </span>
  );
}

export function Resting(props: { size: Size; geometry: Geometry; idleContent: IdleContent; vertical?: boolean }) {
  useLocale();
  const size = useContext(DrawnSize) ?? props.size;
  const { geometry, idleContent } = props;
  const battery = useBattery((s) => s.battery);
  const playback = useMusic((s) => s.playback);
  const tint = useMusic((s) => s.tint) ?? "#fff";
  const mascot = useMascot();
  const island = useIsland();
  const showsMascot = mascotShows(island, geometry, mascot);
  const rests = mascotAtRest(island, mascot);
  // Upright on a side edge, it stands across the strip's middle with its whole length around it.
  const track = restingTrack(geometry, props.size.width, mascot.side, props.vertical ? props.size.height : undefined);
  // What it walks over steps aside; reacting beside a camera, it takes only its own wing.
  const ownWing = mascot.visit !== null && takesOnlyItsWing(mascot.visit.kind) && track.hidden !== null;
  const aside = (leading: boolean) =>
    mascot.stepsAside && !rests && (!ownWing || leading === (mascot.side === "left")) ? 0 : 1;
  const capsule = geometry.floatingGap !== null;
  const hasWings = capsule || props.vertical || (size.width - geometry.cameraWidth) / 2 >= 44;
  // Standing on a side edge, what rests keeps the side strip's room from the outline (sideFrame).
  const frame = props.vertical ? sideFrame(geometry, size) : null;
  const side = frame ? restingSideCover(frame.inner) : Math.max(0, Math.min(22, geometry.stripHeight - 6));
  const icon = frame ? restingSideIcon(frame.inner) : 14;
  const BatteryIcon =
    battery?.charging || battery?.pluggedIn
      ? BatteryCharging
      : battery?.percent === null
        ? Battery
        : (battery?.percent ?? 0) <= 20
          ? BatteryLow
          : (battery?.percent ?? 100) < 85
            ? BatteryMedium
            : BatteryFull;
  const warningColor = BATTERY_WARNING_COLORS[batteryWarning(battery, island.settings)];
  const inset = frame ? 0 : capsule ? 12 : Math.min(16, edgeInset(size, 12, 0, 4, geometry.input));
  const readingWidth = frame
    ? frame.inner
    : capsule
      ? (size.width - 2 * inset - 5) / 2
      : (size.width - geometry.cameraWidth) / 2 - inset;
  const label =
    idleContent === "clock"
      ? t("snippets.dateTimeKindTime")
      : idleContent === "battery" && battery
        ? `${battery.percent == null ? t("s.batteryLabel") : `${battery.percent}%`}${battery.charging ? t("windows.island.charging") : battery.pluggedIn ? t("windows.island.pluggedIn") : t("windows.island.onBattery")}`
        : idleContent === "agents"
          ? t("notchAgents.title")
          : idleContent === "music" && playback
            ? `${playback.title}, ${playback.artist}`
            : undefined;
  return (
    <button
      type="button"
      className={`n-activation${idleContent !== "none" && hasWings ? " n-idle" : ""}${capsule ? " is-capsule" : ""}${props.vertical ? " is-vertical" : ""}`}
      style={{
        width: size.width,
        height: size.height,
        columnGap: props.vertical ? 0 : capsule ? 5 : geometry.cameraWidth,
        paddingInline: inset,
        ...(frame ? { paddingBlock: frame.end, rowGap: frame.gap } : null),
      }}
      aria-label={[t("island.open"), label].filter(Boolean).join(": ")}
      title={label}
      onClick={() => useIsland.getState().clickClosed()}
    >
      {idleContent === "clock" && hasWings ? (
        <>
          {!capsule && !props.vertical ? (
            <>
              <span className="n-idle-wing is-leading">{mascot.side === "right" ? <Clock /> : null}</span>
              <span className="n-idle-wing">{mascot.side === "right" ? null : <Clock />}</span>
            </>
          ) : (
            <span className="n-idle-wing is-clock">
              <Clock />
            </span>
          )}
        </>
      ) : idleContent !== "none" && hasWings ? (
        <>
          <span className="n-idle-wing is-leading" style={{ opacity: aside(true) }}>
            {idleContent === "battery" && battery ? <BatteryIcon size={icon} color={warningColor} aria-hidden /> : null}
            {idleContent === "agents" ? <IdleAgents leading width={readingWidth} /> : null}
            {idleContent === "music" && playback?.artwork ? (
              <img
                key={playback.artwork}
                src={playback.artwork}
                alt=""
                style={{ width: side, height: side, borderRadius: frame ? Math.round(side * 0.27) : 5 }}
                onError={(event) => {
                  event.currentTarget.style.visibility = "hidden";
                }}
              />
            ) : null}
          </span>
          <span className="n-idle-wing" style={{ opacity: aside(false) }}>
            {idleContent === "battery" && battery?.percent != null ? (
              frame ? (
                // Upright, the number alone, as large as fits across; the label says it is a percentage.
                <span
                  style={{
                    color: warningColor,
                    fontSize: fittedSize(String(battery.percent), frame.text, frame.inner),
                    lineHeight: SIDE_LINE,
                  }}
                >
                  {battery.percent}
                </span>
              ) : (
                <span style={{ color: warningColor }}>{battery.percent}%</span>
              )
            ) : null}
            {idleContent === "agents" ? <IdleAgents leading={false} width={readingWidth} /> : null}
            {idleContent === "music" && playback?.isPlaying ? (
              <EqualizerBars
                count={frame ? 4 : 3}
                width={frame ? 2.5 : 2}
                height={frame ? RESTING_SIDE_BARS : 11}
                color={tint}
                moving
              />
            ) : null}
          </span>
        </>
      ) : null}
      {showsMascot ? (
        <span className="mr-track" style={{ left: (size.width - track.width) / 2 }}>
          <MascotTrackView
            look={mascotLook(island.settings)}
            track={track}
            rests={rests}
            visit={mascot.visit}
            mood={restingMood(mascot)}
            reaction={mascot.reaction}
          />
        </span>
      ) : null}
    </button>
  );
}

/** Match the notice to the strip while leaving space around the curved ends. */
function noticeMetrics(geometry: Geometry, size: Size) {
  const body = geometry.floatingGap !== null ? capsuleBody(size.width, size.height, geometry.floatingGap) : null;
  const height = body?.height ?? size.height;
  const imageSize = Math.min(22, Math.max(12, height - 10));
  const fontSize = Math.min(12, Math.max(10, height * 0.44));
  const padding = body
    ? Math.max(20, body.x + 10 + capsuleRadius(height) * 0.3)
    : Math.max(20, edgeInset(size, imageSize, 4, 8, geometry.input) + 4);
  return { imageSize, fontSize, padding, bodyHeight: height };
}

/** The sentence under a finished turn's notice (#658): up to two lines below the strip's own. */
const SENTENCE = {
  size: 11,
  line: 15,
  weight: 500,
  lines: 2,
  width: 420,
  padInline: 24,
  padBottom: 10,
  mark: 16,
} as const;

const noticeWords = (notice: Notice) =>
  [notice.sentence?.facts, notice.sentence?.said, notice.sentence?.ask].filter(Boolean).join(" ");

/**
 * How far in the strip's line and the sentence start in a notice `lines` of
 * sentence tall. The taller island has larger ears and corners than the strip
 * its line is sized for, and on the bottom edge that line is the one beside
 * the rounded corners.
 */
function sentencePadding(geometry: Geometry, lines: number, edge: IslandEdge) {
  const strip = geometry.stripHeight;
  const text = lines * SENTENCE.line;
  const size = { width: geometry.screen.width - 24, height: strip + text + SENTENCE.padBottom };
  const { imageSize, padding } = noticeMetrics(geometry, { width: size.width, height: strip });
  const row = (top: number, height: number) =>
    edge === "bottom" ? { from: size.height - top - height, to: size.height - top } : { from: top, to: top + height };
  const line = rowInset(geometry, size, row((strip - imageSize) / 2, imageSize), 8, 4) + 4;
  const sentence = rowInset(geometry, size, row(strip, text), 8);
  return { line: Math.ceil(Math.max(padding, line)), sentence: Math.ceil(Math.max(SENTENCE.padInline, sentence)) };
}

/** The notice on the top or bottom edge: the strip, and the sentence's lines below it. */
export function noticeLayout(notice: Notice, geometry: Geometry, edge: IslandEdge) {
  const words = noticeWords(notice);
  if (!words) return { size: { width: noticeWidth(notice, geometry), height: geometry.stripHeight }, padding: null };
  const ctx = measureContext();
  // The question is drawn bolder: measured as wide as it may be.
  ctx.font = tileFont({ ...SENTENCE, weight: notice.sentence?.ask ? 650 : SENTENCE.weight });
  const natural = ctx.measureText(words).width + (notice.sentence?.ask ? SENTENCE.mark : 0) + 1;
  for (let lines = 1; ; lines++) {
    const padding = sentencePadding(geometry, lines, edge);
    const width = noticeWidth(notice, geometry, padding.line);
    const widest = SENTENCE.width + 2 * (padding.sentence - SENTENCE.padInline);
    const wide = Math.min(Math.max(width, widest), geometry.screen.width - 24);
    const full = Math.ceil(Math.min(wide, Math.max(width, natural + 2 * padding.sentence)));
    if (lines < SENTENCE.lines && natural > full - 2 * padding.sentence) continue;
    return {
      size: { width: full, height: geometry.stripHeight + lines * SENTENCE.line + SENTENCE.padBottom },
      padding,
    };
  }
}

/** A notice with the sentence below its line, or the line alone. */
export function NoticeView(props: { notice: Notice; geometry: Geometry; size: Size; edge?: IslandEdge }) {
  const { notice, geometry, edge = "top" } = props;
  const size = useContext(DrawnSize) ?? props.size;
  const padding = notice.sentence ? noticeLayout(notice, geometry, edge).padding : null;
  if (!notice.sentence || !padding) return <NoticeLine {...props} />;
  const words = noticeWords(notice);
  return (
    <span className="n-notice-spoken" style={{ width: size.width, height: size.height }} title={words}>
      <NoticeLine {...props} height={geometry.stripHeight} padding={padding.line} />
      <span
        className="n-notice-sentence"
        style={{
          fontSize: SENTENCE.size,
          lineHeight: `${SENTENCE.line}px`,
          fontWeight: SENTENCE.weight,
          paddingInline: padding.sentence,
        }}
        onClick={() => useIsland.getState().clickClosed()}
      >
        <SentenceWords {...notice.sentence} />
      </span>
    </span>
  );
}

/** One line of text either side of the camera: title left, detail right. */
function NoticeLine(props: { notice: Notice; geometry: Geometry; size: Size; height?: number; padding?: number }) {
  useLocale();
  const { notice, geometry } = props;
  const drawn = useContext(DrawnSize) ?? props.size;
  const size = props.height === undefined ? drawn : { width: drawn.width, height: props.height };
  const camera = geometry.floatingGap === null ? geometry.cameraWidth : 0;
  const metrics = noticeMetrics(geometry, size);
  const settings = useIsland((s) => s.settings);
  const keepAwake = useMascot((s) => s.keepAwake);
  // With the companion on, it stands in for the symbol and reacts, unless its reactions are off.
  const mascot = mascotEnabled(settings) ? notice.mascot : undefined;
  return (
    <button
      type="button"
      className="n-notice"
      aria-label={[notice.title, notice.detail, noticeWords(notice)].filter(Boolean).join(": ")}
      title={[notice.title, notice.detail].filter(Boolean).join("\n")}
      style={{
        width: size.width,
        height: size.height,
        columnGap: camera,
        paddingInline: props.padding ?? metrics.padding,
        fontSize: metrics.fontSize,
        lineHeight: "1.25",
      }}
      onClick={() => useIsland.getState().clickClosed()}
    >
      <span className="n-notice-title" style={{ color: notice.tint }}>
        {mascot ? (
          <MascotFace
            key={notice.id}
            look={mascotLook(settings)}
            size={Math.min(NOTICE_SIZE, metrics.imageSize)}
            mood={restingMood({ keepAwake })}
            reaction={reactsOn(settings) ? mascot : undefined}
            room={metrics.bodyHeight}
          />
        ) : null}
        {notice.audio && !mascot ? <AudioIcons muted={notice.audio.muted} deafened={notice.audio.deafened} /> : null}
        {notice.icon && !mascot ? <notice.icon size={14} strokeWidth={2} aria-hidden="true" /> : null}
        {notice.session ? (
          <SessionNoticeMark key={notice.session.id} session={notice.session} height={metrics.imageSize + 4} />
        ) : null}
        {notice.image && !mascot ? (
          <img
            key={notice.image}
            className={`n-notice-image${notice.session ? " is-agents" : ""}`}
            src={notice.image}
            alt=""
            onError={(event) => {
              const image = event.currentTarget;
              if (notice.imageFallback && image.getAttribute("src") !== notice.imageFallback) {
                image.src = notice.imageFallback;
              } else {
                image.style.visibility = "hidden";
              }
            }}
            style={{ width: metrics.imageSize, height: metrics.imageSize }}
          />
        ) : null}
        <span>{notice.title}</span>
      </span>
      {notice.detail ? (
        <span
          className="n-notice-detail"
          // A capsule is sized to fit both texts; 32% of a short one cuts a time like 00:30.
          style={{
            fontSize: Math.max(9, metrics.fontSize - 1),
            color: notice.audio?.muted ? "#ff453a" : undefined,
            // Its own side of the camera, and what a short title leaves of the other.
            maxWidth: `max((100% - ${camera}px) / 2, 100% - ${Math.ceil(noticeTitleWidth(notice, metrics)) + Math.max(camera, 12)}px)`,
          }}
        >
          <NoticeDetail notice={notice} />
        </span>
      ) : null}
      {notice.progress !== undefined ? (
        <span
          className={`n-download-progress${notice.progress === null ? " is-indeterminate" : ""}`}
          aria-hidden="true"
        >
          <span style={notice.progress === null ? undefined : { width: `${notice.progress * 100}%` }} />
        </span>
      ) : null}
    </button>
  );
}

/** An accent is drawn bolder (NoticeDetail): the detail is measured as wide as it may be. */
const detailWeight = (notice: Notice) => (notice.accent ? 600 : 500);

/** The line's digits are all drawn as wide as a 0 (tabular-nums), which a canvas doesn't measure. */
const evenDigits = (text: string) => text.replace(/\d/g, "0");

/** The title's natural width with the marks before it. */
function noticeTitleWidth(notice: Notice, metrics: { fontSize: number; imageSize: number }): number {
  const ctx = measureContext();
  ctx.font = `500 ${metrics.fontSize}px 'Inter Variable', Inter, sans-serif`;
  // The companion takes the symbol slot, whatever mark the notice would show.
  const marks =
    notice.mascot && mascotEnabled(useIsland.getState().settings)
      ? NOTICE_SIZE + 8
      : (notice.image ? metrics.imageSize + 8 : 0) +
        (notice.icon ? 14 + 8 : 0) +
        (notice.audio ? (notice.audio.deafened ? 47 : 24) : 0);
  return ctx.measureText(evenDigits(notice.title)).width + marks + (notice.session ? CLAWD_SIZES.notice.width + 8 : 0);
}

/** Measures a notice's natural width so the island fits it (NotchNotice.preferredWings), its ends `inset` from the outline's. */
export function noticeWidth(notice: Notice, geometry: Geometry, inset = 0): number {
  const ctx = measureContext();
  const metrics = noticeMetrics(geometry, { width: geometry.screen.width - 24, height: geometry.stripHeight });
  const padding = Math.max(metrics.padding, inset);
  // Room the outline takes is not taken from the texts.
  const more = padding - metrics.padding;
  const title = noticeTitleWidth(notice, metrics);
  ctx.font = `${detailWeight(notice)} ${Math.max(9, metrics.fontSize - 1)}px 'Inter Variable', Inter, sans-serif`;
  const detail = notice.detail ? ctx.measureText(evenDigits(notice.detail)).width : 0;
  const maxWing = (geometry.screen.width - 24 - geometry.cameraWidth) / 2;
  if (geometry.floatingGap !== null) {
    return Math.min(
      368 + 2 * more,
      geometry.screen.width - 24,
      Math.ceil(2 * padding + title + (detail ? 12 + detail : 0)),
    );
  }
  const widest = Math.min(240 + more, maxWing);
  const leading = Math.min(Math.max(Math.ceil(title + padding + 10), 36), widest);
  const trailing = Math.min(Math.max(Math.ceil(detail + padding + 10), 36), widest);
  return geometry.cameraWidth + 2 * Math.max(leading, trailing);
}

/**
 * On a left or right edge a notice is a small card: its symbol beside a title
 * and detail that wrap onto a second line, instead of one long line pushed
 * out of the edge with no room above or below it.
 */
const TILE = {
  padBlock: 14,
  padInline: 16,
  gap: 10,
  minWidth: 132,
  maxWidth: 240,
  art: 36,
  title: { size: 12, line: 16, weight: 600 },
  detail: { size: 11, line: 15, weight: 500 },
  lines: 2,
  progress: 9,
  /** Lines of a finished turn's sentence under the detail (#658). */
  sentence: 3,
} as const;

/** The symbol's box: a cover, the companion, a session's Clawd, a glyph or the microphone icons. */
function tileMark(notice: Notice): Size | null {
  if (notice.mascot && mascotEnabled(useIsland.getState().settings)) return { width: 26, height: 26 };
  const marks: Size[] = [];
  if (notice.audio) marks.push({ width: notice.audio.deafened ? 39 : 16, height: 16 });
  if (notice.icon) marks.push({ width: 18, height: 18 });
  if (notice.session) marks.push({ width: CLAWD_SIZES.notice.width + 6, height: CLAWD_SIZES.notice.height + 6 });
  if (notice.image) marks.push({ width: TILE.art, height: TILE.art });
  if (marks.length === 0) return null;
  return {
    width: marks.reduce((sum, mark) => sum + mark.width, 0) + 6 * (marks.length - 1),
    height: Math.max(...marks.map((mark) => mark.height)),
  };
}

function tileFont(text: { size: number; weight: number }) {
  return `${text.weight} ${text.size}px 'Inter Variable', Inter, sans-serif`;
}

export interface NoticeTileLayout {
  size: Size;
  textWidth: number;
  titleLines: number;
  detailLines: number;
  sentenceLines: number;
}

/** The card's size on a side edge; `gap` is the capsule's distance from the screen edge. */
export function noticeTileLayout(notice: Notice, geometry: Geometry): NoticeTileLayout {
  const ctx = measureContext();
  const mark = tileMark(notice);
  const gap = geometry.floatingGap ?? 0;
  const chrome = 2 * TILE.padInline + gap + (mark ? mark.width + TILE.gap : 0);
  const room = Math.max(60, Math.min(TILE.maxWidth, geometry.screen.width / 3) - chrome);
  ctx.font = tileFont(TILE.title);
  const titleNatural = ctx.measureText(notice.title).width;
  const detailFont = tileFont({ ...TILE.detail, weight: detailWeight(notice) });
  ctx.font = detailFont;
  const detailNatural = notice.detail ? ctx.measureText(notice.detail).width : 0;
  const words = noticeWords(notice);
  ctx.font = tileFont({ ...TILE.detail, weight: notice.sentence?.ask ? 650 : TILE.detail.weight });
  const sentenceNatural = words ? ctx.measureText(words).width + (notice.sentence?.ask ? SENTENCE.mark : 0) : 0;
  // A pixel over the measure, so subpixel layout never wraps a line that fits.
  const textWidth = Math.ceil(
    Math.min(room, Math.max(titleNatural + 1, detailNatural + 1, sentenceNatural + 1, TILE.minWidth - chrome)),
  );
  ctx.font = tileFont(TILE.title);
  const titleLines = wrappedLines(ctx, notice.title, textWidth, TILE.lines);
  ctx.font = detailFont;
  const detailLines = notice.detail ? wrappedLines(ctx, notice.detail, textWidth, TILE.lines) : 0;
  ctx.font = tileFont({ ...TILE.detail, weight: notice.sentence?.ask ? 650 : TILE.detail.weight });
  const sentenceLines = words
    ? wrappedLines(ctx, notice.sentence?.ask ? `${words}xxx` : words, textWidth, TILE.sentence)
    : 0;
  const text =
    titleLines * TILE.title.line +
    (sentenceLines ? 2 + sentenceLines * TILE.detail.line : 0) +
    (detailLines ? 2 + detailLines * TILE.detail.line : 0) +
    (notice.progress !== undefined ? TILE.progress : 0);
  return {
    size: {
      width: chrome + textWidth,
      height: 2 * TILE.padBlock + Math.max(text, mark?.height ?? 0),
    },
    textWidth,
    titleLines,
    detailLines,
    sentenceLines,
  };
}

/** A notice on a left or right edge (see TILE). */
export function NoticeTile(props: { notice: Notice; geometry: Geometry; size: Size; edge: IslandEdge }) {
  useLocale();
  const { notice, geometry, edge } = props;
  const size = useContext(DrawnSize) ?? props.size;
  const settings = useIsland((s) => s.settings);
  const keepAwake = useMascot((s) => s.keepAwake);
  const mascot = mascotEnabled(settings) ? notice.mascot : undefined;
  const layout = noticeTileLayout(notice, geometry);
  const gap = geometry.floatingGap ?? 0;
  return (
    <button
      type="button"
      className="n-notice n-notice-tile"
      aria-label={[notice.title, notice.detail].filter(Boolean).join(": ")}
      title={[notice.title, notice.detail].filter(Boolean).join("\n")}
      style={{
        width: size.width,
        height: size.height,
        paddingBlock: TILE.padBlock,
        paddingLeft: TILE.padInline + (edge === "left" ? gap : 0),
        paddingRight: TILE.padInline + (edge === "right" ? gap : 0),
        columnGap: TILE.gap,
      }}
      onClick={() => useIsland.getState().clickClosed()}
    >
      {tileMark(notice) ? (
        <span className="n-notice-tile-mark" style={{ color: notice.tint }}>
          {mascot ? (
            <MascotFace
              key={notice.id}
              look={mascotLook(settings)}
              size={26}
              mood={restingMood({ keepAwake })}
              reaction={reactsOn(settings) ? mascot : undefined}
            />
          ) : null}
          {notice.audio && !mascot ? <AudioIcons muted={notice.audio.muted} deafened={notice.audio.deafened} /> : null}
          {notice.icon && !mascot ? <notice.icon size={18} strokeWidth={2} aria-hidden="true" /> : null}
          {notice.session && !mascot ? (
            <SessionNoticeMark
              key={notice.session.id}
              session={notice.session}
              height={CLAWD_SIZES.notice.height + 6}
            />
          ) : null}
          {notice.image && !mascot ? (
            <img
              key={notice.image}
              className={`n-notice-image${notice.session ? " is-agents" : ""}`}
              src={notice.image}
              alt=""
              onError={(event) => {
                const image = event.currentTarget;
                if (notice.imageFallback && image.getAttribute("src") !== notice.imageFallback) {
                  image.src = notice.imageFallback;
                } else {
                  image.style.visibility = "hidden";
                }
              }}
              style={{ width: TILE.art, height: TILE.art, borderRadius: 7 }}
            />
          ) : null}
        </span>
      ) : null}
      <span className="n-notice-tile-text" style={{ width: layout.textWidth }}>
        <span
          className="n-notice-tile-title"
          style={{
            color: notice.tint,
            fontSize: TILE.title.size,
            lineHeight: `${TILE.title.line}px`,
            fontWeight: TILE.title.weight,
          }}
        >
          {notice.title}
        </span>
        {notice.detail ? (
          <span
            className="n-notice-tile-detail"
            style={{
              fontSize: TILE.detail.size,
              lineHeight: `${TILE.detail.line}px`,
              fontWeight: TILE.detail.weight,
              color: notice.audio?.muted ? "#ff453a" : undefined,
            }}
          >
            <NoticeDetail notice={notice} />
          </span>
        ) : null}
        {layout.sentenceLines && notice.sentence ? (
          <span
            className="n-notice-tile-sentence"
            title={noticeWords(notice)}
            style={{
              fontSize: TILE.detail.size,
              lineHeight: `${TILE.detail.line}px`,
              fontWeight: TILE.detail.weight,
              height: layout.sentenceLines * TILE.detail.line,
            }}
          >
            <SentenceWords {...notice.sentence} lines={3} />
          </span>
        ) : null}
        {notice.progress !== undefined ? (
          <span
            className={`n-download-progress${notice.progress === null ? " is-indeterminate" : ""}`}
            aria-hidden="true"
          >
            <span style={notice.progress === null ? undefined : { width: `${notice.progress * 100}%` }} />
          </span>
        ) : null}
      </span>
    </button>
  );
}

/**
 * The compact notice on a left or right edge (Settings › Layout › Notices on
 * the side, "Compact"): a slim column along the strip, its symbol over a
 * one-line title and two short lines of detail, so a notice reaches only a
 * little further into the screen than the strip does. A mirrored banner reads
 * its sender and the start of its message; hovering it still opens the
 * whole preview.
 */
const COLUMN = {
  width: 64,
  padBlock: 12,
  padInline: 6,
  gap: 5,
  mark: 20,
  art: 28,
  title: { size: 10, line: 12, weight: 600 },
  detail: { size: 9, line: 11, weight: 500 },
  lines: 2,
  progress: 7,
} as const;

/** What the column reads: a banner's sender and message, or the notice's own title and detail. */
export function noticeColumnText(notice: Notice): { title: string; detail: string } {
  const banner = notice.notification;
  if (banner) {
    const sender = banner.sender?.trim();
    const body = banner.body?.trim() ?? "";
    return sender ? { title: sender, detail: body } : { title: banner.app, detail: body };
  }
  // A detail of nothing but spaces takes no line.
  return { title: notice.title, detail: notice.detail?.trim() ? notice.detail : "" };
}

/** The symbol's box over the text, or null for none. */
function columnMark(notice: Notice): Size | null {
  if (notice.mascot && mascotEnabled(useIsland.getState().settings)) return { width: 22, height: 22 };
  if (notice.image) {
    const art = notice.notification ? COLUMN.mark : COLUMN.art;
    return { width: art, height: art };
  }
  if (notice.session) return { width: CLAWD_SIZES.notice.width + 4, height: CLAWD_SIZES.notice.height + 4 };
  if (notice.audio) return { width: notice.audio.deafened ? 39 : 16, height: 16 };
  if (notice.icon) return { width: 16, height: 16 };
  return null;
}

/** The column's room at either end: its lines run nearly its whole width, into round corners. */
function columnPadding(geometry: Geometry) {
  const from = COLUMN.padInline + (geometry.floatingGap ?? 0);
  // As seen from its edge; the corners don't depend on how long the column is.
  const size = { width: geometry.screen.height, height: COLUMN.width + (geometry.floatingGap ?? 0) };
  const ends = rowInset(geometry, size, { from, to: from + COLUMN.width - 2 * COLUMN.padInline }, 3);
  return Math.ceil(Math.max(COLUMN.padBlock, ends - alongInset(geometry, size, "top")));
}

export interface NoticeColumnLayout {
  size: Size;
  padBlock: number;
  textWidth: number;
  detailLines: number;
  mark: Size | null;
}

/** The column's size on a side edge; a capsule's float adds its distance from the screen edge. */
export function noticeColumnLayout(notice: Notice, geometry: Geometry): NoticeColumnLayout {
  const ctx = measureContext();
  const gap = geometry.floatingGap ?? 0;
  const mark = columnMark(notice);
  const textWidth = COLUMN.width - 2 * COLUMN.padInline;
  const text = noticeColumnText(notice);
  ctx.font = tileFont({ ...COLUMN.detail, weight: notice.notification ? 500 : detailWeight(notice) });
  const detailLines = text.detail ? wrappedLines(ctx, text.detail, textWidth, COLUMN.lines) : 0;
  const padBlock = columnPadding(geometry);
  const height =
    2 * padBlock +
    (mark ? mark.height + COLUMN.gap : 0) +
    (text.title ? COLUMN.title.line : 0) +
    (detailLines ? 2 + detailLines * COLUMN.detail.line : 0) +
    (notice.progress !== undefined ? COLUMN.progress : 0);
  return { size: { width: COLUMN.width + gap, height }, padBlock, textWidth, detailLines, mark };
}

/** A notice on a left or right edge as a slim column (see COLUMN). */
export function NoticeColumn(props: { notice: Notice; geometry: Geometry; size: Size; edge: IslandEdge }) {
  useLocale();
  const { notice, geometry, edge } = props;
  const size = useContext(DrawnSize) ?? props.size;
  const settings = useIsland((s) => s.settings);
  const keepAwake = useMascot((s) => s.keepAwake);
  const mascot = mascotEnabled(settings) ? notice.mascot : undefined;
  const layout = noticeColumnLayout(notice, geometry);
  const gap = geometry.floatingGap ?? 0;
  const text = noticeColumnText(notice);
  // A banner with no sender reads its app's name once.
  const label = notice.notification
    ? [...new Set([notice.notification.app, text.title, text.detail].filter(Boolean))].join(": ")
    : [notice.title, notice.detail, noticeWords(notice)].filter(Boolean).join(": ");
  return (
    <button
      type="button"
      className="n-notice n-notice-column"
      aria-label={label}
      // Too slim for a sentence at a size one can read (#658): the tooltip has it whole.
      title={[text.title, text.detail, noticeWords(notice)].filter(Boolean).join("\n")}
      style={{
        width: size.width,
        height: size.height,
        paddingBlock: layout.padBlock,
        paddingLeft: COLUMN.padInline + (edge === "left" ? gap : 0),
        paddingRight: COLUMN.padInline + (edge === "right" ? gap : 0),
        rowGap: COLUMN.gap,
      }}
      onClick={() => useIsland.getState().clickClosed()}
    >
      {layout.mark ? (
        <span
          className="n-notice-column-mark"
          style={{ color: notice.tint, width: layout.mark.width, height: layout.mark.height }}
        >
          {mascot ? (
            <MascotFace
              key={notice.id}
              look={mascotLook(settings)}
              size={22}
              mood={restingMood({ keepAwake })}
              reaction={reactsOn(settings) ? mascot : undefined}
            />
          ) : notice.image ? (
            <img
              key={notice.image}
              className={`n-notice-image${notice.session ? " is-agents" : ""}`}
              src={notice.image}
              alt=""
              onError={(event) => {
                const image = event.currentTarget;
                if (notice.imageFallback && image.getAttribute("src") !== notice.imageFallback) {
                  image.src = notice.imageFallback;
                } else {
                  image.style.visibility = "hidden";
                }
              }}
              style={{
                width: layout.mark.width,
                height: layout.mark.height,
                borderRadius: notice.notification ? 5 : 6,
              }}
            />
          ) : notice.session ? (
            <SessionNoticeMark
              key={notice.session.id}
              session={notice.session}
              height={CLAWD_SIZES.notice.height + 4}
            />
          ) : notice.audio ? (
            <AudioIcons muted={notice.audio.muted} deafened={notice.audio.deafened} />
          ) : notice.icon ? (
            <notice.icon size={16} strokeWidth={2} aria-hidden="true" />
          ) : null}
        </span>
      ) : null}
      <span className="n-notice-column-text" style={{ width: layout.textWidth }}>
        {text.title ? (
          <span
            className="n-notice-column-title"
            dir="auto"
            style={{
              color: notice.notification ? undefined : notice.tint,
              fontSize: COLUMN.title.size,
              lineHeight: `${COLUMN.title.line}px`,
              fontWeight: COLUMN.title.weight,
            }}
          >
            {text.title}
          </span>
        ) : null}
        {layout.detailLines ? (
          <span
            className="n-notice-column-detail"
            dir="auto"
            style={{
              fontSize: COLUMN.detail.size,
              lineHeight: `${COLUMN.detail.line}px`,
              fontWeight: COLUMN.detail.weight,
              color: notice.audio?.muted ? "#ff453a" : undefined,
            }}
          >
            {notice.notification ? text.detail : <NoticeDetail notice={notice} />}
          </span>
        ) : null}
        {notice.progress !== undefined ? (
          <span
            className={`n-download-progress${notice.progress === null ? " is-indeterminate" : ""}`}
            aria-hidden="true"
          >
            <span style={notice.progress === null ? undefined : { width: `${notice.progress * 100}%` }} />
          </span>
        ) : null}
      </span>
    </button>
  );
}

let canvas: HTMLCanvasElement | undefined;
export function measureContext(): CanvasRenderingContext2D {
  canvas ??= document.createElement("canvas");
  return canvas.getContext("2d")!;
}

/** The hover preview: where opening leads, and a chevron to open. */
export function Peek(props: { geometry: Geometry; size: Size; edge?: IslandEdge }) {
  useLocale();
  const size = useContext(DrawnSize) ?? props.size;
  const selected = useIsland((s) => s.selected);
  // The chevron points the way the island opens.
  const OpenIcon =
    props.edge === "left"
      ? ChevronRight
      : props.edge === "right"
        ? ChevronLeft
        : props.edge === "bottom"
          ? ChevronUp
          : ChevronDown;
  return (
    <div
      className="n-peek"
      onClick={(event) => {
        if (event.target === event.currentTarget) useIsland.getState().open();
      }}
      style={{
        width: size.width,
        height: size.height,
        paddingTop: props.geometry.safeContentTop,
        paddingInline: contentInsets(props.geometry, size).horizontal,
      }}
    >
      <button
        type="button"
        className="n-peek-nav"
        onClick={() => useIsland.getState().open(undefined, { sections: true })}
      >
        <LayoutGrid size={14} strokeWidth={2} />
        <span>{t(`module.${selected}`)}</span>
      </button>
      <IconButton icon={OpenIcon} label={t("island.open")} onClick={() => useIsland.getState().open()} />
    </div>
  );
}
