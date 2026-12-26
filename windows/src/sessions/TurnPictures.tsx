// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// The pictures the agent made in the turn that ended (#659), in a row on the
// finish card: all at one height, one after another. A click opens one large;
// "Reply about this" puts it in the reply box with the marks drawn on it.

import { ImageOff } from "lucide-react";
import { type CSSProperties, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { t, useLocale } from "../i18n";
import { type Mark, picturePng, pictureToSend } from "../screenshot-preview/marks";
import { bridge } from "../shared/bridge";
import { attachPicture } from "./attach";
import { reducesMotion } from "./imageDialog";
import { firstFrame, type PictureAction, PictureView, showLarge } from "./PictureView";
import { useSessions } from "./store";
import { beforeAfter, checkPicture, mayHavePictures, mayMove, readPictures, type Shown } from "./agentPictures";
import type { Session } from "./types";
import "./pictures.css";

export function TurnPictures({ session }: { session: Session }) {
  useLocale();
  const previews = useSessions((s) => s.snapshot.previews);
  const shows = previews && mayHavePictures(session);
  const [pictures, setPictures] = useState<Shown[]>([]);
  const [open, setOpen] = useState<number | null>(null);
  const [marks, setMarks] = useState<Record<string, Mark[]>>({});
  const [sizes, setSizes] = useState<Record<string, { width: number; height: number }>>({});
  const thumbs = useRef<(HTMLButtonElement | null)[]>([]);
  const row = useRef<HTMLDivElement>(null);

  useEffect(() => {
    setPictures([]);
    setOpen(null);
    setMarks({});
    if (!shows) return;
    let gone = false;
    void readPictures(session.id).then((found) => !gone && setPictures(found));
    return () => {
      gone = true;
    };
  }, [shows, session.id, session.turnStarted]);

  if (!shows || !pictures.length) return null;

  const show = (index: number) => {
    setOpen(index);
    const picture = pictures[index]!;
    void checkPicture(session.id, picture).then((now) =>
      setPictures((all) => all.map((one) => (one.path === now.path ? now : one))),
    );
  };
  const current = open === null ? null : pictures[open];

  return (
    <div className="s-section s-turn-pictures" ref={row}>
      <div className="s-section-title">{t("windows.turnPictures.title")}</div>
      <div className="s-turn-pictures-row">
        {pictures.map((picture, i) => (
          <button
            key={picture.path}
            ref={(element) => {
              thumbs.current[i] = element;
            }}
            type="button"
            className={`s-turn-picture${picture.image ? "" : " is-gone"}`}
            style={{ "--i": i } as CSSProperties}
            aria-label={picture.image ? showLarge(picture.name) : `${picture.name}: ${t("windows.turnPictures.gone")}`}
            title={picture.image ? picture.name : `${picture.name}\n${t("windows.turnPictures.gone")}`}
            onClick={() => show(i)}
          >
            {picture.image ? (
              <Thumb
                image={picture.image}
                onSize={(size) => setSizes((all) => ({ ...all, [picture.path]: size }))}
                onFailed={() =>
                  setPictures((all) => all.map((one) => (one.path === picture.path ? { ...one, image: null } : one)))
                }
              />
            ) : (
              <ImageOff size={18} aria-hidden />
            )}
          </button>
        ))}
      </div>
      {open !== null && current
        ? createPortal(
            <PictureView
              items={pictures.map((picture) => ({ ...picture, key: picture.path }))}
              index={open}
              marks={marks[current.path] ?? []}
              from={(index) => thumbs.current[index] ?? null}
              pair={beforeAfter(
                pictures.map(({ name, path }) => ({ name, ...(sizes[path] ?? { width: 0, height: 0 }) })),
              )}
              onIndex={show}
              onMarks={(next) => setMarks((all) => ({ ...all, [current.path]: next }))}
              onClose={() => setOpen(null)}
              onAct={async (action: PictureAction, image) => {
                const png = action === "copy" ? picturePng(image, marks[current.path] ?? []) : null;
                return !!(await bridge.sessions.turnPictureAct(session.id, current.path, action, png));
              }}
              onReply={async (image) => {
                const drawn = marks[current.path] ?? [];
                return attachPicture(session.id, pictureToSend(image, drawn), { source: image.src, marks: drawn });
              }}
              focusAfter={() =>
                row.current?.closest(".s-detail-page")?.querySelector<HTMLElement>(".s-reply-field") ?? null
              }
            />,
            document.body,
          )
        : null}
    </div>
  );
}

/** A thumbnail; one that moves does so only on the screen, and never with reduced motion. */
function Thumb({
  image,
  onSize,
  onFailed,
}: {
  image: string;
  onSize(size: { width: number; height: number }): void;
  onFailed(): void;
}) {
  const element = useRef<HTMLImageElement>(null);
  const moves = mayMove(image);
  const [still, setStill] = useState<string | null>(null);
  const [seen, setSeen] = useState(false);
  useEffect(() => {
    if (!moves) return;
    let gone = false;
    void firstFrame(image).then(
      (frame) => !gone && setStill(frame),
      () => !gone && onFailed(),
    );
    return () => {
      gone = true;
    };
  }, [image]);
  useEffect(() => {
    if (!moves || !still || !element.current || typeof IntersectionObserver === "undefined") return;
    const watcher = new IntersectionObserver(([entry]) => setSeen(!!entry?.isIntersecting));
    watcher.observe(element.current);
    return () => watcher.disconnect();
  }, [moves, still]);
  const source = !moves ? image : seen && !reducesMotion() ? image : still;
  if (!source) return null;
  return (
    <img
      ref={element}
      src={source}
      alt=""
      draggable={false}
      onLoad={(event) => {
        const { naturalWidth: width, naturalHeight: height } = event.currentTarget;
        onSize({ width, height });
      }}
      onError={onFailed}
    />
  );
}
