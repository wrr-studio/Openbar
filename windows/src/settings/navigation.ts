// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Moving to another page of the settings window from inside one, as the
// Sessions options' "Open Hooks" does (#236).

import type { SettingsResult } from "./search";

export const OPEN_PAGE_EVENT = "openbar:settings-page";

/** Another page, and with `section` one group of it, open and in view. */
export function openSettingsPage(id: string, section?: string): void {
  window.__openbarSection = section;
  window.dispatchEvent(new CustomEvent<string>(OPEN_PAGE_EVENT, { detail: id }));
}

// A section of a page brought into view from outside the window, as the
// sessions' tray menu does for theirs (#331). The app sets
// `window.__openbarSection` before the page is drawn, or sends the event to a
// page already shown; either is taken once.
export const OPEN_SECTION_EVENT = "openbar:settings-section";

declare global {
  interface Window {
    __openbarSection?: string;
  }
}

/** True once for the section asked for before its page was drawn. */
export function takeSection(id: string): boolean {
  if (window.__openbarSection !== id) return false;
  window.__openbarSection = undefined;
  return true;
}

/** Calls `reveal` when the section is asked for while its page shows. */
export function onSection(id: string, reveal: () => void): () => void {
  const handler = (event: Event) => {
    if ((event as CustomEvent<string>).detail !== id) return;
    window.__openbarSection = undefined;
    reveal();
  };
  window.addEventListener(OPEN_SECTION_EVENT, handler);
  return () => window.removeEventListener(OPEN_SECTION_EVENT, handler);
}

export function revealSearchResult(main: HTMLElement, result: SettingsResult): () => void {
  const find = (title: string) =>
    [
      ...main.querySelectorAll<HTMLElement>(
        ".st-card-title, .st-group-title, .st-subheading, .st-download-folders label, .st-island-position-footer button",
      ),
    ].find((element) => element.textContent?.trim() === title);
  const header = result.expander ? find(result.expander) : undefined;
  const initial = result.target ? find(result.target) : undefined;
  const toggle = (header ?? initial)?.closest(".st-expander")?.querySelector<HTMLButtonElement>(".st-expander-toggle");
  const reveal = () => {
    const title = (result.target && find(result.target)) || header || main.querySelector<HTMLElement>(".st-page-title");
    const target = title?.closest<HTMLElement>(".st-card, .st-subrow") ?? title;
    if (!target) return;
    if (!target.matches("button, input, select")) target.tabIndex = -1;
    target.focus({ preventScroll: true });
    const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
    target.scrollIntoView({ block: result.target ? "center" : "start", behavior: still ? "auto" : "smooth" });
    if (!still && result.target) {
      target.animate([{ outline: "1px solid var(--st-accent)" }, { outline: "1px solid transparent" }], {
        duration: 900,
        easing: "ease-out",
      });
    }
  };
  let delayed: number | undefined;
  const request = requestAnimationFrame(() => {
    if (toggle?.getAttribute("aria-expanded") === "false") {
      toggle.click();
      delayed = window.setTimeout(reveal, 280);
    } else {
      reveal();
    }
  });
  return () => {
    cancelAnimationFrame(request);
    clearTimeout(delayed);
  };
}
