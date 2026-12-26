// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// A picture opened large to be looked at, drawn on and answered (#659): the
// agent's from the finish card, and those already in the reply box. It grows
// from its thumbnail and goes back there. The marks stay with whoever opened
// it, so closing and opening again loses none.

import {
  Check,
  ChevronLeft,
  ChevronRight,
  Copy,
  ExternalLink,
  FolderOpen,
  ImageOff,
  MessageSquareReply,
  SquareSplitHorizontal,
  TriangleAlert,
  X,
} from "lucide-react";
import { type CSSProperties, useEffect, useRef, useState } from "react";
import { t, tf, useLocale } from "../i18n";
import { windowKeepsPixels } from "../island/surface/hits";
import { DrawingLayer, DrawingTools } from "../screenshot-preview/Drawing";
import type { Mark, Tool } from "../screenshot-preview/marks";
import { boxOnScreen } from "../shared/cssZoom";
import { CLOSES_IN, reducesMotion, useImageDialog } from "./imageDialog";
import { loadImage, mayMove } from "./agentPictures";
import "./pictures.css";

export interface Viewed {
  key: string;
  name: string;
  image: string | null;
  changed?: boolean;
}

export type PictureAction = "open" | "copy" | "reveal";

/** The first frame of a picture that may move, at its own size; the picture itself when it can't. */
export async function firstFrame(source: string): Promise<string> {
  const image = await loadImage(source);
  const canvas = document.createElement("canvas");
  canvas.width = image.naturalWidth;
  canvas.height = image.naturalHeight;
  const ctx = canvas.getContext("2d");
  if (!ctx) return source;
  ctx.drawImage(image, 0, 0);
  return canvas.toDataURL("image/png");
}

export function PictureView({
  items,
  index,
  marks,
  from,
  pair,
  onIndex,
  onMarks,
  onClose,
  onAct,
  onReply,
  onLeave,
  focusAfter,
}: {
  items: Viewed[];
  index: number;
  marks: Mark[];
  /** The thumbnail of a picture: where it grows from and goes back to. */
  from(index: number): HTMLElement | null;
  /** Two of them that can lie on top of each other. */
  pair?: { before: number; after: number } | null;
  onIndex?(index: number): void;
  onMarks(marks: Mark[]): void;
  onClose(): void;
  /** Whether it could be done. */
  onAct?(action: PictureAction, image: HTMLImageElement): Promise<boolean>;
  /** Puts the picture in the reply box; the reason when it can't. */
  onReply?(image: HTMLImageElement): Promise<string | null>;
  /** Runs as it closes; a reason keeps it open. */
  onLeave?(image: HTMLImageElement | null): Promise<string | null>;
  focusAfter?(): HTMLElement | null;
}) {
  useLocale();
  const item = items[index]!;
  const [tool, setTool] = useState<Tool | null>(null);
  const [comparing, setComparing] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [working, setWorking] = useState(false);
  const [copied, setCopied] = useState(false);
  const [still, setStill] = useState<{ of: string; image: string } | null>(null);
  const picture = useRef<HTMLImageElement>(null);
  const closeButton = useRef<HTMLButtonElement>(null);
  const answered = useRef(false);
  const showing = useRef(index);
  showing.current = index;
  const moves = !!item.image && mayMove(item.image);
  // What moves holds still under reduced motion, and while it is drawn on: the first frame is what is sent.
  const held = moves && (reducesMotion() || tool !== null || marks.length > 0);
  const shown = held ? (still?.of === item.image ? still.image : null) : item.image;

  useEffect(() => {
    const source = item.image;
    if (!held || !source || still?.of === source) return;
    let gone = false;
    void firstFrame(source)
      .catch(() => source)
      .then((image) => !gone && setStill({ of: source, image }));
    return () => {
      gone = true;
    };
  }, [held, item.image]);

  const { dialog, closing, requestClose, handlers } = useImageDialog(onClose, {
    first: closeButton,
    fades: true,
    escape: () => {
      if (!tool) return false;
      setTool(null);
      return true;
    },
    leave: async () => {
      if (answered.current || !onLeave) return true;
      const reason = await onLeave(picture.current);
      setProblem(reason);
      return reason === null;
    },
    after: () => (answered.current ? (focusAfter?.() ?? null) : from(showing.current)),
  });

  /** The dialog's place when its picture lies on the thumbnail; null when there is none to go to. */
  const onThumb = (): string | null => {
    const popup = dialog.current;
    const large = picture.current;
    const small = from(showing.current);
    if (!popup || !large || !small?.isConnected) return null;
    const [a, b, box] = [boxOnScreen(small), boxOnScreen(large), popup.getBoundingClientRect()];
    if (!a.height || !b.height) return null;
    const scale = a.height / b.height;
    // From the dialog's own corner: the middle of its picture comes to the middle of the thumbnail.
    const x = a.left + a.width / 2 - box.left - (b.left + b.width / 2 - box.left) * scale;
    const y = a.top + a.height / 2 - box.top - (b.top + b.height / 2 - box.top) * scale;
    return `translate(${x}px, ${y}px) scale(${scale})`;
  };
  // It shows once its picture has a size, so it opens at its last size and only once.
  const opened = useRef(false);
  const open = () => {
    const popup = dialog.current;
    if (opened.current || !popup) return;
    opened.current = true;
    // Not a class: React writes those anew as a tool is chosen.
    popup.dataset.shown = "";
    if (windowKeepsPixels) return;
    const place = reducesMotion() ? null : onThumb();
    popup.animate?.(
      place
        ? [
            { transform: place, opacity: 0.4 },
            { opacity: 1, offset: 0.35 },
            { transform: "none", opacity: 1 },
          ]
        : [{ opacity: 0 }, { opacity: 1 }],
      { duration: place ? 280 : 140, easing: "cubic-bezier(0.22, 1, 0.36, 1)" },
    );
  };
  useEffect(() => {
    if (!closing || windowKeepsPixels) return;
    const place = reducesMotion() || answered.current ? null : onThumb();
    dialog.current?.animate?.(
      place
        ? [
            { transform: "none", opacity: 1 },
            { opacity: 1, offset: 0.6 },
            { transform: place, opacity: 0 },
          ]
        : [{ opacity: 1 }, { opacity: 0 }],
      { duration: CLOSES_IN, easing: "cubic-bezier(0.4, 0, 0.8, 0.4)", fill: "forwards" },
    );
  }, [closing]);
  // One that can't be shown has no picture to wait for.
  useEffect(() => {
    if (!item.image) open();
  }, [item.image]);

  // A button that went away with the last picture, or stopped working on this one, gives the keyboard back.
  useEffect(() => {
    const has = document.activeElement;
    if (!opened.current || (dialog.current?.contains(has) && !(has instanceof HTMLButtonElement && has.disabled)))
      return;
    closeButton.current?.focus();
  }, [index, comparing, tool]);

  const go = (by: 1 | -1) => {
    const next = index + by;
    if (!onIndex || tool || next < 0 || next >= items.length) return;
    setProblem(null);
    setCopied(false);
    setComparing(false);
    onIndex(next);
  };
  const act = async (action: PictureAction) => {
    if (!onAct || !picture.current) return;
    setProblem(null);
    const done = await onAct(action, picture.current).catch(() => false);
    if (!done) setProblem(t("windows.turnPictures.failed"));
    else if (action === "copy") {
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1600);
    } else void requestClose();
  };
  const reply = async () => {
    if (!onReply || !picture.current || working) return;
    setWorking(true);
    setProblem(null);
    const reason = await onReply(picture.current).catch((error) =>
      error instanceof Error ? error.message : `${error}`,
    );
    setWorking(false);
    if (reason) return setProblem(reason);
    answered.current = true;
    void requestClose();
  };
  const both = pair && (pair.before === index || pair.after === index) ? pair : null;
  const many = !!onIndex && items.length > 1;

  return (
    <dialog
      ref={dialog}
      className={`s-image-preview s-picture-view${tool ? " is-drawing" : ""}`}
      aria-label={item.name}
      {...handlers}
      onKeyDown={(event) => {
        if (event.nativeEvent.isComposing) return;
        if ((event.key === "ArrowLeft" || event.key === "ArrowRight") && !(event.target instanceof HTMLInputElement)) {
          event.preventDefault();
          go(event.key === "ArrowRight" ? 1 : -1);
        }
        if (event.ctrlKey && event.key.toLowerCase() === "z" && marks.length) {
          event.preventDefault();
          event.stopPropagation();
          onMarks(marks.slice(0, -1));
        }
      }}
    >
      <div className="s-picture-bar">
        <span className="s-picture-name">{item.name}</span>
        {many ? (
          <span className="s-picture-count" aria-hidden>
            {index + 1} / {items.length}
          </span>
        ) : null}
        <button
          ref={closeButton}
          type="button"
          className="s-picture-button is-icon"
          aria-label={t("windows.sessions.closeImagePreview")}
          title={t("windows.sessions.closeImagePreview")}
          onClick={() => void requestClose()}
        >
          <X size={16} />
        </button>
      </div>
      <div className="s-picture-stage">
        {both && comparing ? (
          <Compare
            before={items[both.before]!.image!}
            after={items[both.after]!.image!}
            picture={picture}
            onShown={open}
          />
        ) : shown ? (
          <div className="s-picture-large">
            <img key={item.key} ref={picture} src={shown} alt={item.name} draggable={false} onLoad={open} />
            <DrawingLayer
              key={`marks:${item.key}`}
              image={picture}
              marks={marks}
              tool={tool}
              onMark={(mark) => onMarks([...marks, mark])}
            />
          </div>
        ) : item.image ? null : (
          <p className="s-picture-gone">
            <ImageOff size={20} aria-hidden />
            {t("windows.turnPictures.gone")}
          </p>
        )}
        {many && !tool ? (
          <>
            <button
              type="button"
              className="s-picture-button is-icon s-picture-step is-back"
              aria-label={t("windows.turnPictures.previous")}
              title={t("windows.turnPictures.previous")}
              disabled={index === 0}
              onClick={() => go(-1)}
            >
              <ChevronLeft size={18} />
            </button>
            <button
              type="button"
              className="s-picture-button is-icon s-picture-step is-on"
              aria-label={t("windows.turnPictures.next")}
              title={t("windows.turnPictures.next")}
              disabled={index === items.length - 1}
              onClick={() => go(1)}
            >
              <ChevronRight size={18} />
            </button>
          </>
        ) : null}
      </div>
      {problem || item.changed ? (
        <p className={`s-picture-note${problem ? " is-problem" : ""}`} role={problem ? "alert" : "status"}>
          <TriangleAlert size={12} aria-hidden />
          <span>{problem ?? t("windows.turnPictures.changed")}</span>
        </p>
      ) : null}
      {item.image ? (
        <div className="s-picture-foot">
          {comparing && both ? null : (
            <DrawingTools
              tool={tool}
              marks={marks}
              disabled={working}
              onTool={(next) => {
                setProblem(null);
                setTool(next);
              }}
              onUndo={() => onMarks(marks.slice(0, -1))}
            />
          )}
          {both ? (
            <button
              type="button"
              className={`s-picture-button is-icon${comparing ? " is-on-now" : ""}`}
              aria-pressed={comparing}
              aria-label={t("windows.turnPictures.compare")}
              title={t("windows.turnPictures.compare")}
              onClick={() => {
                setTool(null);
                setComparing(!comparing);
              }}
            >
              <SquareSplitHorizontal size={16} />
            </button>
          ) : null}
          <span className="s-picture-gap" />
          {onAct ? (
            <>
              <button type="button" className="s-picture-button" onClick={() => void act("open")}>
                <ExternalLink size={14} aria-hidden />
                {t("windows.turnPictures.open")}
              </button>
              <button type="button" className="s-picture-button" onClick={() => void act("copy")}>
                {copied ? <Check size={14} aria-hidden /> : <Copy size={14} aria-hidden />}
                {t("windows.turnPictures.copy")}
              </button>
              <button type="button" className="s-picture-button" onClick={() => void act("reveal")}>
                <FolderOpen size={14} aria-hidden />
                {t("windows.turnPictures.reveal")}
              </button>
            </>
          ) : null}
          {onReply ? (
            <button
              type="button"
              className="s-picture-button is-main"
              disabled={working || comparing}
              onClick={() => void reply()}
            >
              <MessageSquareReply size={14} aria-hidden />
              {t("windows.turnPictures.reply")}
            </button>
          ) : null}
        </div>
      ) : null}
    </dialog>
  );
}

/** Two pictures on top of each other, with a line to drag between them. */
function Compare({
  before,
  after,
  picture,
  onShown,
}: {
  before: string;
  after: string;
  picture: React.RefObject<HTMLImageElement | null>;
  onShown(): void;
}) {
  const [at, setAt] = useState(50);
  return (
    <div className="s-picture-large s-picture-compare" style={{ "--at": `${at}%` } as CSSProperties}>
      <img ref={picture} src={after} alt={t("windows.turnPictures.after")} draggable={false} onLoad={onShown} />
      <img className="is-before" src={before} alt={t("windows.turnPictures.before")} draggable={false} />
      <span className="s-picture-side is-before" aria-hidden>
        {t("windows.turnPictures.before")}
      </span>
      <span className="s-picture-side is-after" aria-hidden>
        {t("windows.turnPictures.after")}
      </span>
      <span className="s-picture-line" aria-hidden />
      <input
        type="range"
        min={0}
        max={100}
        value={at}
        aria-label={t("windows.turnPictures.compare")}
        onChange={(event) => setAt(Number(event.target.value))}
      />
    </div>
  );
}

/** "Show home.png large". */
export const showLarge = (name: string) => tf("windows.turnPictures.show", name);
