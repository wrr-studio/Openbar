// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// A picture opened large over the island: it keeps the island open and the
// keyboard, closes on Escape or a click beside it, and gives both back.

import { type MouseEvent, type RefObject, type SyntheticEvent, useEffect, useRef, useState } from "react";
import { useIsland } from "../island/store";
import { holdWindow, windowKeepsPixels } from "../island/surface/hits";
import { bridge } from "../shared/bridge";

/** How long the dialog takes to leave. */
export const CLOSES_IN = 180;

export const reducesMotion = () => !!window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;

export function useImageDialog(
  onClose: () => void,
  options: {
    /** Focused as it opens. */
    first?: RefObject<HTMLElement | null>;
    /** Escape's own step before closing; true when there was one. */
    escape?: () => boolean;
    /** Runs before it closes; false keeps it open. */
    leave?: () => boolean | Promise<boolean>;
    /** What has the keyboard after, instead of what had it before. */
    after?: () => HTMLElement | null;
    /** The dialog plays its own way out under reduced motion as well. */
    fades?: boolean;
  } = {},
) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [closing, setClosing] = useState(false);
  const now = useRef(options);
  now.current = options;
  const requestClose = useRef(async () => {
    if ((await now.current.leave?.()) !== false) setClosing(true);
  }).current;
  useEffect(() => {
    if (!closing) return;
    const still = windowKeepsPixels || (!options.fades && reducesMotion());
    const timer = window.setTimeout(onClose, still ? 0 : CLOSES_IN);
    return () => window.clearTimeout(timer);
  }, [closing, onClose]);
  useEffect(() => {
    const previousFocus = document.activeElement;
    const popup = dialog.current;
    const wasPinned = useIsland.getState().pinned;
    useIsland.getState().setPinned(true);
    const release = holdWindow(popup, () => void requestClose());
    // A click beside the last picture gave the keyboard to another window: Escape is this one's again.
    if (windowKeepsPixels) void bridge.setFocusable(true, true);
    const key = (event: KeyboardEvent) => {
      if (event.key !== "Escape" || event.isComposing) return;
      event.preventDefault();
      event.stopImmediatePropagation();
      if (!now.current.escape?.()) void requestClose();
    };
    window.addEventListener("keydown", key, true);
    popup?.showModal();
    now.current.first?.current?.focus();
    return () => {
      window.removeEventListener("keydown", key, true);
      popup?.close();
      useIsland.getState().setPinned(wasPinned);
      release();
      const next = now.current.after?.() ?? previousFocus;
      if (next instanceof HTMLElement && next.isConnected) next.focus();
    };
  }, [requestClose]);
  return {
    dialog,
    closing,
    requestClose,
    /** For the dialog element: the system's cancel, and a click beside it. */
    handlers: {
      onCancel: (event: SyntheticEvent) => {
        event.preventDefault();
        void requestClose();
      },
      onClick: (event: MouseEvent<HTMLDialogElement>) => {
        event.stopPropagation();
        const rect = event.currentTarget.getBoundingClientRect();
        if (
          event.target === event.currentTarget &&
          (event.clientX < rect.left ||
            event.clientX > rect.right ||
            event.clientY < rect.top ||
            event.clientY > rect.bottom)
        )
          void requestClose();
      },
    },
  };
}
