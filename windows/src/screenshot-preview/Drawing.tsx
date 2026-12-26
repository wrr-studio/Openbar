// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Drawing on a picture (#659): the layer over it that takes the pointer and
// shows the marks, and the row of tools. The marks are kept by whoever shows
// the picture (marks.ts), so they stay as the picture changes size.

import { ArrowUpRight, Check, Pen, Square, Undo2 } from "lucide-react";
import { type PointerEvent, type RefObject, useEffect, useLayoutEffect, useRef, useState } from "react";
import { t, useLocale } from "../i18n";
import { boxOnScreen } from "../shared/cssZoom";
import { begin, COLOR, counts, drawMarks, EDGE, extend, type Mark, type Point, toPicture, type Tool } from "./marks";
import "./drawing.css";

const cursor = (svg: string, x: number, y: number, fallback: string) =>
  `url("data:image/svg+xml,${encodeURIComponent(
    `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" fill="none" stroke-linecap="round" stroke-linejoin="round">${svg}</svg>`,
  )}") ${x} ${y}, ${fallback}`;
const twice = (path: string) =>
  `<path d="${path}" stroke="${EDGE}" stroke-width="4.5"/><path d="${path}" stroke="${COLOR}" stroke-width="2"/>`;
const CROSS = "M8 2v12M2 8h12";

/** Each tool's own pointer: a pen's tip, or a cross with the shape it draws. */
const CURSORS: Record<Tool, string> = {
  pen: cursor(twice("M3 21l1.5-5L16 4.5l3.5 3.5L8 19.5z"), 3, 21, "crosshair"),
  arrow: cursor(twice(CROSS) + twice("M14 22l7-7M16 15h5v5"), 8, 8, "crosshair"),
  box: cursor(twice(CROSS) + twice("M14 15h8v7h-8z"), 8, 8, "crosshair"),
  number: cursor(twice(CROSS) + twice("M16.5 16.5l2-1.5v7"), 8, 8, "crosshair"),
};

/** The layer over `image`: draws the marks, and with a tool chosen takes the pointer. */
export function DrawingLayer({
  image,
  marks,
  tool,
  onMark,
}: {
  image: RefObject<HTMLImageElement | null>;
  marks: Mark[];
  tool: Tool | null;
  onMark(mark: Mark): void;
}) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const [drawing, setDrawing] = useState<Mark | null>(null);
  const current = useRef<Mark | null>(null);
  /** Where the picture stands in its box, in the page's own pixels. */
  const [place, setPlace] = useState({ left: 0, top: 0, width: 0, height: 0, dpr: 1 });

  useLayoutEffect(() => {
    const img = image.current;
    if (!img) return;
    const measure = () => {
      const next = {
        left: img.offsetLeft,
        top: img.offsetTop,
        width: img.offsetWidth,
        height: img.offsetHeight,
        dpr: window.devicePixelRatio || 1,
      };
      setPlace((now) =>
        Object.keys(next).every((k) => next[k as keyof typeof next] === now[k as keyof typeof now]) ? now : next,
      );
    };
    measure();
    img.addEventListener("load", measure);
    window.addEventListener("resize", measure);
    const watcher = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(measure);
    watcher?.observe(img);
    if (img.parentElement) watcher?.observe(img.parentElement);
    return () => {
      img.removeEventListener("load", measure);
      window.removeEventListener("resize", measure);
      watcher?.disconnect();
    };
  }, [image]);

  useEffect(() => {
    const target = canvas.current;
    const img = image.current;
    const ctx = target?.getContext("2d");
    if (!target || !img?.naturalWidth || !ctx || !place.width) return;
    // The island may be drawn larger than its layout: two dots a pixel keep the lines sharp.
    const sharp = Math.max(2, place.dpr);
    target.width = Math.round(place.width * sharp);
    target.height = Math.round(place.height * sharp);
    ctx.scale(target.width / img.naturalWidth, target.height / img.naturalHeight);
    drawMarks(ctx, drawing ? [...marks, drawing] : marks, { width: img.naturalWidth, height: img.naturalHeight });
  }, [marks, drawing, place, image]);

  // Leaving the drawing drops a line that was never finished.
  useEffect(() => {
    if (tool) return;
    current.current = null;
    setDrawing(null);
  }, [tool]);

  const at = (event: PointerEvent): Point | null => {
    const img = image.current;
    if (!img?.naturalWidth) return null;
    return toPicture({ x: event.clientX, y: event.clientY }, boxOnScreen(img), {
      width: img.naturalWidth,
      height: img.naturalHeight,
    });
  };
  const show = (mark: Mark | null) => {
    current.current = mark;
    setDrawing(mark);
  };

  return (
    <canvas
      ref={canvas}
      className={`shot-drawing${tool ? " is-active" : ""}`}
      style={{
        left: place.left,
        top: place.top,
        width: place.width,
        height: place.height,
        cursor: tool ? CURSORS[tool] : undefined,
      }}
      aria-hidden
      onPointerDown={(event) => {
        if (!tool || event.button !== 0) return;
        const point = at(event);
        if (!point) return;
        event.preventDefault();
        event.stopPropagation();
        event.currentTarget.setPointerCapture(event.pointerId);
        show(begin(tool, point, marks));
      }}
      onPointerMove={(event) => {
        const mark = current.current;
        const img = image.current;
        if (!mark || !img) return;
        const size = { width: img.naturalWidth, height: img.naturalHeight };
        // Every point the pointer passed, not only the last of the frame.
        const passed = event.nativeEvent.getCoalescedEvents?.() ?? [];
        let next = mark;
        const box = boxOnScreen(img);
        for (const step of passed.length ? passed : [event.nativeEvent])
          next = extend(next, toPicture({ x: step.clientX, y: step.clientY }, box, size), size);
        if (next !== mark) show(next);
      }}
      onPointerUp={() => {
        const mark = current.current;
        const img = image.current;
        show(null);
        if (mark && img && counts(mark, { width: img.naturalWidth, height: img.naturalHeight })) onMark(mark);
      }}
      onPointerCancel={() => show(null)}
    />
  );
}

const ICONS: Record<Tool, typeof Pen | null> = { pen: Pen, arrow: ArrowUpRight, box: Square, number: null };

export const toolName = (tool: Tool) =>
  tool === "pen"
    ? t("windows.send.pen")
    : tool === "arrow"
      ? t("windows.send.arrow")
      : tool === "box"
        ? t("windows.send.box")
        : t("windows.send.number");

/** The tools under the picture. The chosen one has a line under it as well as its color. */
export function DrawingTools({
  tool,
  marks,
  disabled,
  onTool,
  onUndo,
}: {
  tool: Tool | null;
  marks: Mark[];
  disabled?: boolean;
  onTool(tool: Tool | null): void;
  onUndo(): void;
}) {
  useLocale();
  return (
    <div className="shot-tools" role="toolbar" aria-label={t("windows.send.drawOn")}>
      {(["pen", "arrow", "box", "number"] as const).map((item) => {
        const Icon = ICONS[item];
        const name = toolName(item);
        return (
          <button
            key={item}
            type="button"
            className={`shot-tool${tool === item ? " is-chosen" : ""}`}
            aria-pressed={tool === item}
            aria-label={name}
            title={name}
            disabled={disabled}
            onClick={() => onTool(tool === item ? null : item)}
          >
            {Icon ? <Icon size={16} strokeWidth={2.2} /> : <span className="shot-tool-number">1</span>}
          </button>
        );
      })}
      <span className="shot-tools-gap" aria-hidden />
      <button
        type="button"
        className="shot-tool"
        aria-label={t("windows.send.undo")}
        title={t("windows.send.undoKeys")}
        disabled={disabled || !marks.length}
        onClick={onUndo}
      >
        <Undo2 size={16} />
      </button>
      {tool ? (
        <button
          type="button"
          className="shot-tool"
          aria-label={t("windows.send.doneDrawing")}
          title={t("windows.send.doneDrawing")}
          onClick={() => onTool(null)}
        >
          <Check size={16} />
        </button>
      ) : null}
    </div>
  );
}
