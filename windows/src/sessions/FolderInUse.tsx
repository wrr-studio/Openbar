// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// New session, while another agent uses the folder picked (#686): the start
// gets a copy of its own by itself, so this only says so. What the copy gets
// is a tap away, and so is sharing the folder for this one start
// (NotchFolderInUse.swift on the Mac).

import { SlidersHorizontal } from "lucide-react";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { useEffect, useState, type ReactNode } from "react";

import { t } from "../i18n";
import { bridge } from "../shared/bridge";
import { SPRING_DISCLOSURE } from "../shared/ui/motionKit";
import { ProviderMark } from "./glyphs";
import { useSessions } from "./store";
import { S } from "./strings";
import { type FolderUse, isActive, isWaiting, type Provider, SHORT_NAMES } from "./types";

const QUICK_FADE = { duration: 0.15 };

/** What the folder is to a session about to start there; null while it's asked. */
export function useFolderUse(folder: string | null): FolderUse | null {
  const [use, setUse] = useState<FolderUse | null>(null);
  // Asked again when an agent begins or ends its work, not on every tool.
  const stirred = useSessions((s) =>
    s.snapshot.sessions.map((x) => `${x.id}:${isActive(x.phase) || isWaiting(x.phase)}`).join(" "),
  );
  useEffect(() => setUse(null), [folder]);
  useEffect(() => {
    if (!folder) return;
    let gone = false;
    // An answer for a folder no longer picked is old news.
    void bridge.sessions.folderUse(folder).then((found) => !gone && setUse(found ?? { repository: false }));
    return () => {
      gone = true;
    };
  }, [folder, stirred]);
  return use;
}

/** The line, with the copy's own settings, `children`, under it once opened. */
export function FolderInUse({
  by,
  agent,
  shared,
  onShare,
  children,
}: {
  /** The agent that uses the folder; null when it is free. */
  by: Provider | null;
  /** The agent about to start. */
  agent: Provider;
  shared: boolean;
  onShare: (share: boolean) => void;
  children?: ReactNode;
}) {
  const reduce = useReducedMotion();
  const [open, setOpen] = useState(false);
  const settings = `${t("windows.sessions.copyFiles")}, ${t("windows.sessions.setupCommand")}`;
  const reveal = {
    initial: reduce ? { opacity: 0 } : { height: 0, opacity: 0 },
    animate: reduce ? { opacity: 1 } : { height: "auto", opacity: 1 },
    exit: reduce ? { opacity: 0 } : { height: 0, opacity: 0 },
    transition: reduce ? QUICK_FADE : SPRING_DISCLOSURE,
  };
  return (
    <AnimatePresence initial={false}>
      {by ? (
        <motion.div key="line" className="s-apart-wrap" {...reveal}>
          <div className={`s-new-option s-apart${shared ? " is-shared" : ""}`} title={S.folderInUseHelp}>
            {/* The two agents, side by side or together. */}
            <span className="s-apart-pair" aria-hidden>
              <span className="s-apart-mark">
                <ProviderMark provider={by} size={12} />
              </span>
              <span className="s-apart-mark">
                <ProviderMark provider={agent} size={12} />
              </span>
            </span>
            <span className="s-apart-text" role="status">
              {shared ? S.folderShared(SHORT_NAMES[by]) : S.folderInUse(SHORT_NAMES[by])}
            </span>
            {!shared && children ? (
              <button
                type="button"
                className={`s-apart-settings${open ? " is-open" : ""}`}
                aria-expanded={open}
                aria-label={settings}
                title={settings}
                onClick={() => setOpen(!open)}
              >
                <SlidersHorizontal size={12} aria-hidden />
              </button>
            ) : null}
            <button type="button" className="n-pill-button s-later-pill" onClick={() => onShare(!shared)}>
              {shared ? S.separateFolder : S.shareFolder}
            </button>
          </div>
        </motion.div>
      ) : null}
      {by && !shared && open && children ? (
        <motion.div key="setup" className="s-apart-wrap" {...reveal}>
          {children}
        </motion.div>
      ) : null}
    </AnimatePresence>
  );
}
