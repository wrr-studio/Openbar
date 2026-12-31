// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// What a new worktree gets before its session starts (#639): the ignored
// files copied into it and the setup command, on New session's options, and
// the setup's output and answers on its row in the Scheduled list. The
// service copies and runs (worktree_setup.rs); this shows and asks. Kept in
// step with NotchWorktreeSetupViews.swift on the Mac.

import { Files, FileText, Play, Plus, RotateCw, Wrench, X } from "lucide-react";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { t, tf } from "../i18n";
import { bridge, inTauri } from "../shared/bridge";
import { problemText } from "./format";
import { inSetup, namesLine } from "./schedule";
import type { ScheduledStart, WorktreeSetupOverview } from "./types";

/** For designing the page in a plain browser. */
const DEMO: WorktreeSetupOverview = {
  root: "/code/shop",
  shared: [".env"],
  copy: ["config/*.local.json"],
  suggested: [".env.local"],
  files: [".env", "config/dev.local.json"],
  command: "",
  commands: [
    { command: "npm ci && npm run db:migrate", source: "orca.yaml" },
    { command: "npm ci", source: "package-lock.json" },
  ],
  claudeHook: false,
};

/** A repository's worktree setup, read when `folder` is picked and saved as it changes. */
export function useWorktreeSetup(folder: string | null, configHome: string | null) {
  const [overview, setOverview] = useState<WorktreeSetupOverview | null>(null);
  const [command, setCommand] = useState("");
  /** Answers come in the order they were asked; only the last one counts. */
  const asked = useRef(0);
  /** Closes the field being typed in, when one is open: Escape goes there first. */
  const escape = useRef<(() => void) | null>(null);

  useEffect(() => {
    const turn = ++asked.current;
    setOverview(null);
    setCommand("");
    if (!folder) return;
    void bridge.sessions.worktreeSetup(folder, configHome).then((found) => {
      if (turn !== asked.current) return;
      const shown = found ?? (inTauri ? null : DEMO);
      setOverview(shown);
      setCommand(shown?.command ?? "");
    });
  }, [folder, configHome]);

  const save = async (copy: string[], next: string) => {
    if (!overview) return;
    const turn = ++asked.current;
    setCommand(next);
    // At once on the page; the files it matches follow with the answer.
    setOverview({
      ...overview,
      copy,
      command: next.trim(),
      suggested: overview.suggested.filter((s) => !copy.includes(s)),
    });
    const saved = await bridge.sessions.worktreeSetupSave(overview.root, copy, next, configHome);
    if (saved && turn === asked.current) setOverview(saved);
  };

  return {
    overview,
    command,
    setCommand,
    escape,
    save,
    /** Saves a command still being typed: Start uses what the page shows. */
    settle: async () => {
      if (overview && command.trim() !== overview.command) await save(overview.copy, command);
    },
  };
}

export type WorktreeSetupState = ReturnType<typeof useWorktreeSetup>;

function CopyCard({ setup, overview }: { setup: WorktreeSetupState; overview: WorktreeSetupOverview }) {
  const [adding, setAdding] = useState(false);
  const [text, setText] = useState("");
  const [refused, setRefused] = useState(false);
  const { shared, copy, suggested, files } = overview;
  const listed = shared.length + copy.length > 0;

  const close = () => {
    setAdding(false);
    setText("");
    setRefused(false);
  };
  const { escape } = setup;
  useEffect(() => {
    escape.current = adding ? close : null;
    return () => {
      escape.current = null;
    };
  }, [adding, escape]);
  const add = () => {
    const pattern = cleanedPattern(text);
    if (!text.trim()) return close();
    if (!pattern) {
      setRefused(false);
      requestAnimationFrame(() => setRefused(true));
      return;
    }
    if (!copy.includes(pattern)) void setup.save([...copy, pattern], setup.command);
    close();
  };

  return (
    <div className="s-new-option s-setup-card" title={t("windows.sessions.copyFilesHelp")}>
      <div className="s-new-option-head">
        <span key={listed ? "on" : "off"} className={`s-new-option-icon${listed ? " is-on" : ""}`} aria-hidden>
          <Files size={13} />
        </span>
        <span className="s-new-option-title">{t("windows.sessions.copyFiles")}</span>
        <span className="s-new-option-gap" />
        {files.length > 0 ? (
          <span key={files.length} className="s-safe-count" title={files.slice(0, 30).join("\n")}>
            {files.length}
          </span>
        ) : null}
      </div>
      <div className="s-safe-chips">
        {shared.map((pattern, i) => (
          <span
            key={`${pattern}${i}`}
            className="s-safe-chip is-on is-shared"
            title={`${pattern}\n${t("windows.sessions.copyShared")}`}
          >
            <FileText size={10} className="s-safe-icon" aria-hidden />
            <span>{pattern}</span>
          </span>
        ))}
        {copy.map((pattern) => (
          <button
            key={pattern}
            type="button"
            className="s-safe-chip is-on is-custom"
            title={tf("windows.sessions.copyRemove", pattern)}
            aria-label={tf("windows.sessions.copyRemove", pattern)}
            onClick={() =>
              void setup.save(
                copy.filter((c) => c !== pattern),
                setup.command,
              )
            }
          >
            <X size={10} className="s-safe-icon" aria-hidden />
            <span>{pattern}</span>
          </button>
        ))}
        {suggested.map((pattern) => (
          <button
            key={pattern}
            type="button"
            aria-pressed={false}
            className="s-safe-chip is-offer"
            title={`${t("windows.sessions.copyAdd")}: ${pattern}`}
            onClick={() => void setup.save([...copy, pattern], setup.command)}
          >
            <Plus size={10} className="s-safe-icon" aria-hidden />
            <span>{pattern}</span>
          </button>
        ))}
        {adding ? (
          <input
            autoFocus
            className={`s-safe-add-field${refused ? " is-refused" : ""}`}
            value={text}
            placeholder="config/*.local.json"
            aria-label={t("windows.sessions.copyAdd")}
            aria-invalid={refused}
            spellCheck={false}
            onBlur={add}
            onChange={(event) => {
              setText(event.target.value);
              setRefused(false);
            }}
            onKeyDown={(event) => {
              if (event.key === "Enter") add();
            }}
          />
        ) : (
          <button
            type="button"
            className="s-safe-add"
            title={t("windows.sessions.copyAdd")}
            aria-label={t("windows.sessions.copyAdd")}
            onClick={() => setAdding(true)}
          >
            <Plus size={11} />
          </button>
        )}
      </div>
      <span className={`s-new-option-note s-setup-note${refused ? " is-problem" : ""}`} role="status">
        {refused
          ? t("windows.sessions.copyRefused")
          : files.length > 0
            ? namesLine(files, files.length)
            : listed
              ? t("windows.sessions.copyFilesNoMatch")
              : t("windows.sessions.copyFilesNone")}
      </span>
    </div>
  );
}

function CommandCard({ setup, overview }: { setup: WorktreeSetupState; overview: WorktreeSetupOverview }) {
  const { command, setCommand, save } = setup;
  const on = command.trim() !== "";
  const offers = overview.commands.filter((c) => c.command !== command.trim()).slice(0, 3);
  return (
    <div className="s-new-option s-setup-card" title={t("windows.sessions.setupCommandHelp")}>
      <div className="s-new-option-head">
        <span key={on ? "on" : "off"} className={`s-new-option-icon${on ? " is-on" : ""}`} aria-hidden>
          <Wrench size={13} />
        </span>
        <input
          className="s-worktree-input s-setup-field"
          value={command}
          placeholder={t("windows.sessions.setupCommand")}
          aria-label={t("windows.sessions.setupCommand")}
          maxLength={1000}
          spellCheck={false}
          onChange={(event) => setCommand(event.target.value)}
          onBlur={() => void setup.settle()}
          onKeyDown={(event) => {
            if (event.key === "Enter") event.currentTarget.blur();
          }}
        />
      </div>
      {offers.length > 0 ? (
        <div className="s-safe-chips">
          {offers.map((offer) => (
            <button
              key={offer.command}
              type="button"
              aria-pressed={false}
              className="s-safe-chip is-offer"
              title={`${offer.command}\n${tf("windows.sessions.setupFrom", offer.source)}`}
              // The field's blur would save what it held first.
              onMouseDown={(event) => event.preventDefault()}
              onClick={() => void save(overview.copy, offer.command)}
            >
              <Plus size={10} className="s-safe-icon" aria-hidden />
              <span>{offer.command}</span>
            </button>
          ))}
        </div>
      ) : (
        <span className="s-new-option-note s-setup-note">{t("windows.sessions.setupCommandHelp")}</span>
      )}
    </div>
  );
}

/** Both cards, under the line that says a session gets a copy. `claude` when Claude Code is picked. */
export function WorktreeSetupOptions({ setup, claude }: { setup: WorktreeSetupState; claude: boolean }) {
  const { overview } = setup;
  if (!overview) return null;
  if (claude && overview.claudeHook)
    return <span className="s-new-option-note s-setup-hook">{t("windows.sessions.setupClaudeHook")}</span>;
  return (
    <div className="s-new-option-row">
      <CopyCard key={overview.root} setup={setup} overview={overview} />
      <CommandCard setup={setup} overview={overview} />
    </div>
  );
}

/** A pattern the service takes, checked here so the field can say no (worktree_setup.rs `cleaned_pattern`). */
export function cleanedPattern(text: string): string | null {
  let pattern = text.trim().replaceAll("\\", "/");
  while (pattern.startsWith("./")) pattern = pattern.slice(2);
  const path = pattern.replace(/^!/, "");
  const refused =
    path.replace(/^\/+|\/+$/g, "") === "" ||
    pattern.startsWith("#") ||
    [...pattern].length > 200 ||
    path.split("/").some((part) => part === ".." || part === ".git") ||
    path.startsWith("~") ||
    path[1] === ":";
  return refused ? null : pattern;
}

/** What a setup's row says on its second line. */
export function setupNote(start: ScheduledStart): string {
  const setup = start.setup;
  if (start.state === "settingUp") return tf("windows.sessions.settingUp", setup?.command ?? "");
  switch (start.reason) {
    case "copy":
      return t("windows.sessions.setupCopyFailed");
    case "notRun":
      return t("windows.sessions.setupNotRun");
    case "interrupted":
      return t("windows.sessions.setupInterrupted");
    default:
      return typeof setup?.code === "number"
        ? tf("windows.sessions.setupFailedCode", String(setup.code))
        : t("windows.sessions.setupFailed");
  }
}

/** Under a setup's row: what was copied, the command's output, and, once it failed, what to do. */
export function SetupPanel({ start }: { start: ScheduledStart }) {
  const setup = start.setup;
  const failed = start.state === "setupFailed";
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const log = useRef<HTMLPreElement>(null);
  // Follows the output, unless the person scrolled up to read it.
  const following = useRef(true);
  useLayoutEffect(() => {
    if (log.current && following.current) log.current.scrollTop = log.current.scrollHeight;
  }, [setup?.output, failed]);
  if (!setup || !inSetup(start)) return null;

  const answer = async (act: () => Promise<unknown>) => {
    setBusy(true);
    setProblem(null);
    const said = await act();
    setBusy(false);
    if (typeof said === "string" && said !== "missing") setProblem(problemText(said));
  };

  return (
    <div className={`s-setup-panel${failed ? " is-failed" : ""}`}>
      {setup.copiedCount > 0 ? (
        <span className="s-setup-files" title={setup.copied.join("\n")}>
          {tf("windows.sessions.setupCopied", namesLine(setup.copied, setup.copiedCount))}
        </span>
      ) : null}
      {setup.missed.length > 0 ? (
        <span className="s-setup-files is-missed" title={setup.missed.join("\n")}>
          {tf("windows.sessions.setupMissed", namesLine(setup.missed, setup.missed.length))}
        </span>
      ) : null}
      {setup.output ? (
        <pre
          ref={log}
          className="s-setup-log"
          tabIndex={0}
          role="log"
          // Read out only once it failed: an install prints far too much.
          aria-live="off"
          aria-label={t("windows.sessions.setupOutput")}
          onScroll={(event) => {
            const at = event.currentTarget;
            following.current = at.scrollHeight - at.scrollTop - at.clientHeight < 12;
          }}
        >
          {setup.output}
        </pre>
      ) : null}
      {problem ? (
        <div className="s-error" role="alert">
          {problem}
        </div>
      ) : null}
      {failed ? (
        <div className="s-setup-answers">
          <button
            type="button"
            className="n-pill-button is-prominent s-later-pill"
            disabled={busy}
            onClick={() => void answer(() => bridge.sessions.scheduleSetUpAgain(start.id))}
          >
            <RotateCw size={10} strokeWidth={2.5} aria-hidden />
            {t("windows.sessions.setupTryAgain")}
          </button>
          <button
            type="button"
            className="n-pill-button s-later-pill"
            disabled={busy}
            onClick={() => void answer(() => bridge.sessions.scheduleStartNow(start.id))}
          >
            <Play size={9} fill="currentColor" aria-hidden />
            {t("windows.sessions.setupStartAnyway")}
          </button>
          <span className="s-new-option-gap" />
          <button
            type="button"
            className="n-pill-button s-later-pill"
            disabled={busy}
            onClick={() => void bridge.sessions.scheduleCancel(start.id)}
          >
            {t("windows.sessions.laterCancel")}
          </button>
        </div>
      ) : null}
    </div>
  );
}
