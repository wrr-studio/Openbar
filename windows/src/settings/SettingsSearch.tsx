// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar contributors

import { Search } from "lucide-react";
import { type KeyboardEvent, useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { t, useLocale } from "../i18n";
import { useClaudeDesktop } from "./claudeDesktop";
import { useWsl } from "./wslInstalled";
import { searchSettings, type SettingsPageId, type SettingsResult } from "./search";

export function SettingsSearch(props: {
  pages: readonly { id: SettingsPageId; label: string }[];
  onPick: (result: SettingsResult) => void;
}) {
  useLocale();
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  const [position, setPosition] = useState({ top: 0, left: 0, width: 0, maxHeight: 0 });
  const trigger = useRef<HTMLButtonElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const list = useId();
  const label = t("windows.settings.search");
  const claudeDesktop = useClaudeDesktop();
  const wsl = useWsl();
  const results = open ? searchSettings(query, props.pages, claudeDesktop, wsl) : [];
  const showResults = Boolean(query.trim());

  const dismiss = (restoreFocus = false) => {
    setOpen(false);
    setQuery("");
    setActive(0);
    if (restoreFocus) trigger.current?.focus();
  };

  useLayoutEffect(() => {
    if (!open) return;
    const place = () => {
      const rect = trigger.current?.getBoundingClientRect();
      if (!rect) return;
      const width = Math.min(360, window.innerWidth - 16);
      setPosition({
        width,
        top: Math.max(8, rect.top),
        left: Math.max(8, Math.min(rect.left, window.innerWidth - width - 8)),
        maxHeight: Math.max(108, window.innerHeight - Math.max(8, rect.top) - 8),
      });
    };
    place();
    input.current?.focus();
    window.addEventListener("resize", place);
    window.addEventListener("scroll", place, true);
    return () => {
      window.removeEventListener("resize", place);
      window.removeEventListener("scroll", place, true);
    };
  }, [open]);

  useEffect(() => {
    const shortcut = (event: globalThis.KeyboardEvent) => {
      if ((event.ctrlKey || event.metaKey) && !event.altKey && event.key.toLowerCase() === "f") {
        event.preventDefault();
        if (open) input.current?.select();
        else setOpen(true);
      }
    };
    const outside = (event: PointerEvent) => {
      const target = event.target as Node;
      if (!panel.current?.contains(target) && !trigger.current?.contains(target)) dismiss();
    };
    window.addEventListener("keydown", shortcut);
    if (open) document.addEventListener("pointerdown", outside);
    return () => {
      window.removeEventListener("keydown", shortcut);
      document.removeEventListener("pointerdown", outside);
    };
  }, [open]);

  const select = (result: SettingsResult) => {
    dismiss();
    props.onPick(result);
  };

  const onKey = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.nativeEvent.isComposing) return;
    if (event.key === "Escape") {
      event.preventDefault();
      dismiss(true);
    } else if (results.length && (event.key === "ArrowDown" || event.key === "ArrowUp")) {
      event.preventDefault();
      const step = event.key === "ArrowDown" ? 1 : -1;
      const next = (active + step + results.length) % results.length;
      setActive(next);
      document.getElementById(`${list}-${next}`)?.scrollIntoView({ block: "nearest" });
    } else if (event.key === "Enter" && results[active]) {
      event.preventDefault();
      select(results[active]);
    }
  };

  return (
    <>
      <button
        ref={trigger}
        type="button"
        className="st-settings-search-trigger"
        aria-label={label}
        title={label}
        aria-expanded={open}
        onClick={() => setOpen(true)}
      >
        <Search size={16} aria-hidden />
        <span>{label}</span>
      </button>
      {open &&
        createPortal(
          <div
            ref={panel}
            className="st-settings-search"
            style={position}
            onBlur={(event) => {
              if (!event.currentTarget.contains(event.relatedTarget)) dismiss();
            }}
          >
            <label className="st-settings-search-field">
              <Search size={16} aria-hidden />
              <input
                ref={input}
                type="text"
                role="combobox"
                aria-label={label}
                aria-autocomplete="list"
                aria-expanded={showResults}
                aria-controls={showResults ? list : undefined}
                aria-activedescendant={results[active] ? `${list}-${active}` : undefined}
                placeholder={label}
                value={query}
                onChange={(event) => {
                  setQuery(event.target.value);
                  setActive(0);
                }}
                onKeyDown={onKey}
              />
            </label>
            {showResults && (
              <>
                <div id={list} role="listbox" aria-label={label} className="st-settings-search-results">
                  {results.map((result, index) => (
                    <button
                      key={`${result.page}/${result.expander ?? ""}/${result.title}`}
                      id={`${list}-${index}`}
                      type="button"
                      role="option"
                      tabIndex={-1}
                      aria-selected={index === active}
                      onMouseDown={(event) => event.preventDefault()}
                      onPointerMove={() => setActive(index)}
                      onClick={() => select(result)}
                    >
                      <span>{result.title}</span>
                      {result.target && (
                        <small>{result.expander ? `${result.pageLabel} › ${result.expander}` : result.pageLabel}</small>
                      )}
                    </button>
                  ))}
                </div>
                {results.length === 0 && <p role="status">{t("windows.settings.searchNoResults")}</p>}
              </>
            )}
          </div>,
          document.body,
        )}
    </>
  );
}
