// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// A picture in the reply box: a click opens it large, to be drawn on before
// it is sent (#659). The marks are drawn into a copy as it closes.

import { useRef, useState } from "react";
import { createPortal } from "react-dom";
import { t, tf, useLocale } from "../i18n";
import { type Mark, pictureToSend } from "../screenshot-preview/marks";
import { attachPicture } from "./attach";
import { PictureView } from "./PictureView";
import type { ReplyAttachment } from "./types";
import "./pictures.css";

export function ReplyPicture({
  sessionId,
  image,
  index,
  disabled,
}: {
  sessionId: string;
  image: ReplyAttachment;
  index: number;
  disabled: boolean;
}) {
  useLocale();
  const button = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const [marks, setMarks] = useState<Mark[]>([]);
  const source = image.drawn?.source ?? image.preview;
  const name = tf("windows.sessions.attachmentValue", index + 1);
  return (
    <>
      <button
        ref={button}
        type="button"
        className="s-reply-image-draw"
        disabled={disabled}
        aria-label={`${name}: ${t("windows.send.drawOn")}`}
        title={t("windows.send.drawOn")}
        onClick={() => {
          setMarks(image.drawn?.marks ?? []);
          setOpen(true);
        }}
      >
        <img src={image.preview} alt={name} />
      </button>
      {open
        ? createPortal(
            <PictureView
              items={[{ key: image.path, name, image: source }]}
              index={0}
              marks={marks}
              from={() => button.current}
              onMarks={setMarks}
              onClose={() => setOpen(false)}
              onLeave={async (picture) => {
                const had = image.drawn?.marks ?? [];
                const same = marks.length === had.length && marks.every((mark, i) => mark === had[i]);
                if (same || !picture) return null;
                return attachPicture(sessionId, pictureToSend(picture, marks), { source, marks }, image.path);
              }}
            />,
            document.body,
          )
        : null}
    </>
  );
}
