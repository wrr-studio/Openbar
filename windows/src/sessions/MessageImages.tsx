// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { useLocale, t, tf } from "../i18n";

import { invoke } from "@tauri-apps/api/core";
import { X } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { useImageDialog } from "./imageDialog";

export function ImagePreview({ image, label, onClose }: { image: string; label: string; onClose(): void }) {
  useLocale();
  const closeButton = useRef<HTMLButtonElement>(null);
  const [dimensions, setDimensions] = useState<{ width: number; height: number }>();
  const { dialog, closing, requestClose, handlers } = useImageDialog(onClose, { first: closeButton });
  return (
    <dialog ref={dialog} className={`s-image-preview${closing ? " is-closing" : ""}`} aria-label={label} {...handlers}>
      <button
        ref={closeButton}
        type="button"
        className="s-image-preview-close"
        aria-label={t("windows.sessions.closeImagePreview")}
        onClick={() => void requestClose()}
      >
        <X size={18} />
      </button>
      <div className="s-image-preview-viewport">
        <img
          src={image}
          alt={label}
          onLoad={(event) => {
            const { naturalWidth: width, naturalHeight: height } = event.currentTarget;
            setDimensions({ width, height });
          }}
        />
      </div>
      {dimensions ? (
        <span className="s-image-preview-dimensions">
          {dimensions.width} × {dimensions.height}
        </span>
      ) : null}
    </dialog>
  );
}

function Thumbnail({ sessionId, source, index }: { sessionId: string; source: string; index: number }) {
  useLocale();
  const [image, setImage] = useState<string>();
  const [failed, setFailed] = useState(false);
  const [preview, setPreview] = useState(false);
  const closePreview = useRef(() => setPreview(false)).current;
  useEffect(() => {
    let active = true;
    setImage(undefined);
    setFailed(false);
    void invoke<string>("sessions_image", { sessionId, source }).then(
      (value) => {
        if (active) setImage(value);
      },
      () => {
        if (active) setFailed(true);
      },
    );
    return () => {
      active = false;
    };
  }, [sessionId, source]);
  return (
    <span className="s-image-attachment">
      <button
        type="button"
        className="s-image-thumbnail"
        disabled={!image}
        aria-label={tf("windows.sessions.openImageValue", index + 1)}
        title={tf("windows.sessions.openImageValue", index + 1)}
        onClick={(event) => {
          event.stopPropagation();
          setPreview(true);
        }}
      >
        {image ? (
          <img
            src={image}
            alt={tf("windows.sessions.attachmentValue", index + 1)}
            onError={() => {
              setImage(undefined);
              setFailed(true);
            }}
          />
        ) : (
          <span>{failed ? t("notchClaudeSessions.imageUnavailable") : t("windows.sessions.loadingImage")}</span>
        )}
      </button>
      {preview && image
        ? createPortal(
            <ImagePreview
              image={image}
              label={tf("notchClaudeSessions.imageFormat", index + 1)}
              onClose={closePreview}
            />,
            document.body,
          )
        : null}
    </span>
  );
}

export function MessageImages({
  text,
  images = [],
  sessionId,
}: {
  text: string;
  images?: string[];
  sessionId: string;
}) {
  useLocale();
  // Preserve labels when an attachment is missing instead of silently removing content.
  const clean = text
    .replace(/\[Image\s*#(\d+)\]/gi, (label, number: string) => (images[Number(number) - 1] ? "" : label))
    .trim();
  return (
    <>
      {clean ? <span className="s-attachment-text">{clean}</span> : null}
      {images.length ? (
        <span className="s-image-attachments">
          {images.map((source, index) => (
            <Thumbnail key={`${index}:${source}`} sessionId={sessionId} source={source} index={index} />
          ))}
        </span>
      ) : null}
    </>
  );
}
