// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Recent (#332): sessions that ended, newest first, and what brings one back.
// A row is the agent's mark, the name and where it worked; its tray holds
// Resume, Resume in background, Fork, Open folder, Copy and Hide.

import { useLocale } from "../i18n";

import {
  ArrowUp,
  Check,
  ChevronRight,
  Copy,
  Ellipsis,
  EyeOff,
  FolderOpen,
  GitFork,
  History,
  House,
  LoaderCircle,
  Play,
  RotateCcw,
  Search,
  Trash2,
  TriangleAlert,
  X,
} from "lucide-react";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { useEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import { AgentFace } from "../shared/ui/AgentFace";
import { Collapse } from "../shared/ui/motionKit";
import { useMenu } from "../shared/ui/Menu";
import { EmptyState } from "../island/views/Controls";
import { bridge, inTauri } from "../shared/bridge";
import { BranchChip } from "./SessionGroups";
import { AccountMark } from "./Background";
import { FINISHED_TINT, IDLE_TINT, LIMITED_TINT, problemText, projectColor, providerTint } from "./format";
import { CheckCircleFill, GaugeFill, markOf, ProviderMark } from "./glyphs";
import { ago, clockAt, groupRecent, orderRecent, recentName, searchRecent, type RecentSession } from "./recent";
import {
  clearRecent,
  hideRecent,
  refreshRecent,
  undoHide,
  useRecent,
  visibleRecent,
  type RecentAction,
} from "./recentStore";
import { S } from "./strings";
import { useSessions } from "./store";
import { useNow } from "./useNow";
import { demoCommand } from "./recentDemo";
import { PROVIDER_NAMES, type Provider } from "./types";
import "./recent.css";

/** Springs: the tray's, and the rows' when the list changes. */
const TRAY = { type: "spring", stiffness: 420, damping: 34 } as const;
const LIST = { type: "spring", stiffness: 322.3, damping: 30.5 } as const;

function useVisibleRecent(): RecentSession[] {
  const list = useRecent((s) => s.list);
  const hidden = useSessions((s) => s.prefs.recentHidden);
  const clearedAt = useSessions((s) => s.prefs.recentClearedAt);
  const enabled = useSessions((s) => s.prefs.recentEnabled);
  return useMemo(
    () => (enabled ? orderRecent(visibleRecent(list, { recentHidden: hidden, recentClearedAt: clearedAt })) : []),
    [list, hidden, clearedAt, enabled],
  );
}

export function useRecentCount(): number {
  return useVisibleRecent().length;
}

function useShownName(now: number) {
  const names = useSessions((s) => s.names);
  return (session: RecentSession) => recentName(session, names[session.id] ?? names[session.key], now);
}

/**
 * Keeps Recent's list fresh while the Sessions section shows: when it opens,
 * when Recent opens, when a running session ends, and when what Recent reads
 * changes (days, previews, on or off).
 */
export function useRecentFeed() {
  const open = useRecent((s) => s.open);
  const ids = useSessions((s) => s.snapshot.sessions.map((x) => x.id).join("\n"));
  const days = useSessions((s) => s.prefs.recentDays);
  const previews = useSessions((s) => s.prefs.previews);
  const enabled = useSessions((s) => s.prefs.recentEnabled);
  const before = useRef<string[]>([]);
  useEffect(() => {
    void refreshRecent();
  }, [open, days, previews, enabled]);
  useEffect(() => {
    const now = ids ? ids.split("\n") : [];
    const ended = before.current.some((id) => !now.includes(id));
    before.current = now;
    // A session that ends takes a moment to finish writing its file.
    if (!ended) return;
    const t = setTimeout(() => void refreshRecent(), 1500);
    return () => clearTimeout(t);
  }, [ids]);
}

// ———————————————————————————————————————— actions

const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** What a press asks the app to do; null once done, else why not. */
async function perform(
  session: RecentSession,
  action: Exclude<RecentAction, "hide">,
  options: { folder?: "recreate" | "root"; prompt?: string },
): Promise<string | null> {
  if (!inTauri) {
    if (action === "copy") await navigator.clipboard?.writeText(demoCommand(session)).catch(() => undefined);
    else await pause(action === "folder" ? 250 : 750);
    return null;
  }
  switch (action) {
    case "resume":
      return (await bridge.sessions.recentResume(session.key, "terminal", options.folder)) ?? null;
    case "background":
      return (await bridge.sessions.recentResume(session.key, "background", options.folder, options.prompt)) ?? null;
    case "fork":
      return (await bridge.sessions.recentResume(session.key, "fork", options.folder)) ?? null;
    case "folder":
      return (await bridge.sessions.recentOpenFolder(session.key)) ? null : "unavailable";
    case "copy": {
      const line = await bridge.sessions.recentCommand(session.key);
      if (!line) return "unavailable";
      return (await bridge.clipboard.copyText(line)) ? null : "unavailable";
    }
  }
}

export async function act(
  session: RecentSession,
  action: RecentAction,
  options: { folder?: "recreate" | "root"; prompt?: string } = {},
) {
  const store = useRecent.getState();
  if (action === "hide") {
    hideRecent(session.key);
    return;
  }
  // Codex goes on in the background only with something to do: the tray asks first.
  if (action === "background" && session.provider === "codex" && !options.prompt?.trim()) {
    store.ask(session.key);
    return;
  }
  store.setBusy({ key: session.key, action, phase: "working" });
  let failure: string | null;
  try {
    failure = await perform(session, action, options);
  } catch {
    failure = "unavailable";
  }
  const problem = failure === null ? undefined : (problemText(failure) ?? undefined);
  useRecent.getState().setBusy({ key: session.key, action, phase: failure === null ? "done" : "failed", problem });
  if (failure === null && action === "background") useRecent.getState().ask(null);
  await pause(failure === null ? (action === "copy" ? 1400 : 700) : 4000);
  const now = useRecent.getState();
  if (now.busy?.key === session.key && now.busy.action === action) now.setBusy(null);
  // Running again: it leaves Recent for the live list.
  if (failure === null && (action === "resume" || action === "background")) {
    useRecent.getState().drop(session.key);
    if (action === "background") useRecent.getState().setOpen(false);
  }
}

// ———————————————————————————————————————— band

/** The band's clock: Recent in place of the running sessions, and back. */
export function RecentToggle() {
  useLocale();
  const open = useRecent((s) => s.open);
  const count = useRecentCount();
  if (count === 0 && !open) return null;
  const label = open ? S.recentBack : S.recentShow;
  return (
    <div className="s-grouping r-toggle">
      <button
        type="button"
        aria-pressed={open}
        aria-label={label}
        title={label}
        className={open ? "is-on" : ""}
        onClick={() => useRecent.getState().setOpen(!open)}
      >
        {open ? <motion.span layoutId="r-toggle-pill" className="s-grouping-pill" transition={TRAY} /> : null}
        <History size={12} strokeWidth={2.2} />
      </button>
    </div>
  );
}

/** Clear, in two presses: the bin, then "Clear 8" to be sure. */
export function RecentClear() {
  useLocale();
  const count = useRecentCount();
  const [asking, setAsking] = useState(false);
  const reduce = useReducedMotion();
  useEffect(() => {
    if (!asking) return;
    const t = setTimeout(() => setAsking(false), 3500);
    return () => clearTimeout(t);
  }, [asking]);
  if (count === 0) return null;
  return (
    <AnimatePresence mode="popLayout" initial={false}>
      {asking ? (
        <motion.button
          key="ask"
          type="button"
          className="r-clear-ask"
          initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.85 }}
          animate={{ opacity: 1, scale: 1 }}
          exit={{ opacity: 0, scale: 0.9 }}
          transition={TRAY}
          onClick={() => {
            setAsking(false);
            clearRecent(Date.now() / 1000);
          }}
        >
          <Trash2 size={12} strokeWidth={2.2} aria-hidden />
          {S.recentClearConfirm(count)}
        </motion.button>
      ) : (
        <motion.button
          key="bin"
          type="button"
          className="n-icon-button"
          aria-label={S.recentClear}
          title={S.recentClear}
          initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.85 }}
          animate={{ opacity: 1, scale: 1 }}
          exit={{ opacity: 0, scale: 0.9 }}
          transition={TRAY}
          onClick={() => setAsking(true)}
        >
          <Trash2 size={12} />
        </motion.button>
      )}
    </AnimatePresence>
  );
}

// ———————————————————————————————————————— pieces

/** The agent's mark on a dim disc, with how the session ended at its foot. */
function RecentFace({ session, size = 30 }: { session: RecentSession; size?: number }) {
  return (
    <span className="r-face" style={{ width: size, height: size, color: providerTint(session.provider) }}>
      <ProviderMark provider={session.provider} size={Math.round(size * 0.46)} working={false} />
      <EndingBadge session={session} />
    </span>
  );
}

function endingLabel(session: RecentSession, now: number): string | null {
  switch (session.ending) {
    case "finished":
      return S.recentFinished;
    case "stopped":
      return S.recentStopped;
    case "limit":
      return session.resetsAt && session.resetsAt > now
        ? S.recentLimitResets(clockAt(session.resetsAt, now))
        : S.recentLimit;
    default:
      return null;
  }
}

function EndingBadge({ session }: { session: RecentSession }) {
  if (session.ending === "unknown") return null;
  const now = Date.now() / 1000;
  const label = endingLabel(session, now) ?? undefined;
  return (
    <span className={`r-ending is-${session.ending}`} title={label} aria-label={label}>
      {session.ending === "finished" ? (
        <CheckCircleFill size={11} style={{ color: FINISHED_TINT }} />
      ) : session.ending === "limit" ? (
        <GaugeFill size={11} style={{ color: LIMITED_TINT }} />
      ) : (
        <span className="r-stop" style={{ background: IDLE_TINT }} />
      )}
    </span>
  );
}

/** ▶: a press turns it into a spinner, then a check, and the row leaves. */
function ResumeButton({ session, big = false }: { session: RecentSession; big?: boolean }) {
  useLocale();
  const busy = useRecent((s) => (s.busy?.key === session.key && s.busy.action === "resume" ? s.busy.phase : null));
  const failedWhy = useRecent((s) =>
    s.busy?.key === session.key && s.busy.action === "resume" && s.busy.phase === "failed" ? s.busy.problem : undefined,
  );
  const blocked = session.folder === "missing";
  const reduce = useReducedMotion();
  const icon =
    busy === "working" ? (
      <LoaderCircle key="spin" size={big ? 13 : 12} className="r-spin" />
    ) : busy === "done" ? (
      <Check key="done" size={big ? 13 : 12} strokeWidth={3} />
    ) : busy === "failed" ? (
      <X key="failed" size={big ? 13 : 12} strokeWidth={3} />
    ) : (
      <Play key="play" size={big ? 12 : 11} fill="currentColor" strokeWidth={0} className="r-play" />
    );
  return (
    <button
      type="button"
      className={`r-resume${big ? " is-big" : ""}${busy === "done" ? " is-done" : ""}${busy === "failed" ? " is-failed" : ""}`}
      aria-label={S.recentResume}
      title={blocked ? S.recentFolderGone : (failedWhy ?? S.recentResume)}
      disabled={blocked || busy === "working" || busy === "done"}
      onClick={(e) => {
        e.stopPropagation();
        if (session.folder === "worktreeGone") {
          useRecent.getState().expand(session.key);
          return;
        }
        void act(session, "resume");
      }}
    >
      <AnimatePresence mode="popLayout" initial={false}>
        <motion.span
          key={busy ?? "idle"}
          className="r-resume-icon"
          initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.4, rotate: -30 }}
          animate={{ opacity: 1, scale: 1, rotate: 0 }}
          exit={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.4 }}
          transition={{ type: "spring", stiffness: 600, damping: 30 }}
        >
          {icon}
        </motion.span>
      </AnimatePresence>
      {big ? <span>{S.recentResume}</span> : null}
    </button>
  );
}

const ACTIONS: {
  action: RecentAction;
  Icon: typeof Play;
  label: () => string;
  when?: (s: RecentSession) => boolean;
}[] = [
  {
    action: "background",
    Icon: AgentFace as typeof Play,
    label: () => S.recentBackground,
    when: (s) => s.canBackground,
  },
  { action: "fork", Icon: GitFork, label: () => S.recentFork, when: (s) => s.canFork },
  { action: "folder", Icon: FolderOpen, label: () => S.recentFolder },
  { action: "copy", Icon: Copy, label: () => S.recentCopy },
  { action: "hide", Icon: EyeOff, label: () => S.recentHide },
];

/** The row's tray: one icon per action, its name shown for the one under the pointer. */
function RecentTray({ session }: { session: RecentSession }) {
  useLocale();
  const busy = useRecent((s) => (s.busy?.key === session.key ? s.busy : null));
  const [hover, setHover] = useState<RecentAction | null>(null);
  const reduce = useReducedMotion();
  const now = Date.now() / 1000;
  const asking = useRecent((s) => s.asking === session.key);
  if (session.folder === "worktreeGone") return <WorktreeGone session={session} />;
  if (asking) return <BackgroundPrompt session={session} />;
  const actions = ACTIONS.filter((a) => !a.when || a.when(session));
  const failed = busy?.phase === "failed" ? (busy.problem ?? S.recentFailed) : null;
  const shown = failed ? "failed" : busy && busy.action === "copy" && busy.phase === "done" ? "copied" : hover;
  const caption =
    shown === "failed"
      ? failed!
      : shown === "copied"
        ? S.recentCopied
        : shown
          ? ACTIONS.find((a) => a.action === shown)!.label()
          : (endingLabel(session, now) ?? PROVIDER_NAMES[session.provider]);
  return (
    <div className="r-tray" onClick={(e) => e.stopPropagation()}>
      <div className="r-tray-buttons" onMouseLeave={() => setHover(null)}>
        {actions.map(({ action, Icon, label }, i) => {
          const mine = busy?.action === action ? busy.phase : null;
          return (
            <motion.button
              key={action}
              type="button"
              className={`r-tray-button${mine === "done" ? " is-done" : ""}${action === "hide" ? " is-quiet" : ""}`}
              aria-label={label()}
              title={label()}
              disabled={mine === "working"}
              initial={reduce ? { opacity: 0 } : { opacity: 0, y: 6, scale: 0.8 }}
              animate={{ opacity: 1, y: 0, scale: 1 }}
              transition={reduce ? { duration: 0.12 } : { ...TRAY, delay: 0.03 * i }}
              whileTap={reduce ? undefined : { scale: 0.88 }}
              onMouseEnter={() => setHover(action)}
              onFocus={() => setHover(action)}
              onClick={() => void act(session, action)}
            >
              {mine === "working" ? (
                <LoaderCircle size={13} className="r-spin" />
              ) : mine === "done" ? (
                <Check size={13} strokeWidth={3} />
              ) : (
                <Icon size={13} strokeWidth={2.1} />
              )}
            </motion.button>
          );
        })}
      </div>
      <AnimatePresence mode="wait" initial={false}>
        <motion.span
          key={caption}
          className={`r-tray-caption${shown === "copied" ? " is-done" : ""}${shown === "failed" ? " is-failed" : ""}`}
          role={shown === "failed" ? "alert" : undefined}
          initial={reduce ? { opacity: 0 } : { opacity: 0, y: 4 }}
          animate={{ opacity: 1, y: 0 }}
          exit={reduce ? { opacity: 0 } : { opacity: 0, y: -4 }}
          transition={{ duration: 0.14 }}
        >
          {caption}
        </motion.span>
      </AnimatePresence>
    </div>
  );
}

/** Codex goes on in the background only with something to do: one line for it, sent with Return. */
function BackgroundPrompt({ session }: { session: RecentSession }) {
  useLocale();
  const [text, setText] = useState("");
  const busy = useRecent((s) => (s.busy?.key === session.key ? s.busy : null));
  const reduce = useReducedMotion();
  const send = () => {
    if (text.trim()) void act(session, "background", { prompt: text.trim() });
  };
  return (
    <motion.div
      className="r-tray r-ask"
      onClick={(e) => e.stopPropagation()}
      initial={reduce ? { opacity: 0 } : { opacity: 0, y: 4 }}
      animate={{ opacity: 1, y: 0 }}
      transition={TRAY}
    >
      <label className="r-search r-ask-field">
        <AgentFace size={12} strokeWidth={2.1} aria-hidden />
        <input
          autoFocus
          value={text}
          placeholder={S.recentAskPlaceholder}
          aria-label={S.recentBackground}
          onChange={(e) => setText(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter") send();
            if (e.key === "Escape") {
              e.stopPropagation();
              useRecent.getState().ask(null);
            }
          }}
        />
      </label>
      <button
        type="button"
        className={`r-resume${text.trim() ? " is-ready" : ""}`}
        aria-label={S.recentBackground}
        title={busy?.phase === "failed" ? busy.problem : S.recentBackground}
        disabled={!text.trim() || busy?.phase === "working"}
        onClick={send}
      >
        {busy?.phase === "working" ? (
          <LoaderCircle size={12} className="r-spin" />
        ) : (
          <ArrowUp size={12} strokeWidth={2.6} />
        )}
      </button>
    </motion.div>
  );
}

/** A worktree the island removed (#162): make it again, or go on in the repository's own folder. */
function WorktreeGone({ session }: { session: RecentSession }) {
  useLocale();
  const busy = useRecent((s) => (s.busy?.key === session.key ? s.busy : null));
  return (
    <div className="r-tray is-warning" onClick={(e) => e.stopPropagation()}>
      {busy?.phase === "failed" ? (
        <span className="r-tray-caption is-failed" role="alert">
          {busy.problem ?? S.recentFailed}
        </span>
      ) : (
        <span className="r-warning">
          {busy?.phase === "working" ? <LoaderCircle size={12} className="r-spin" /> : <TriangleAlert size={12} />}
          {S.recentWorktreeGone}
        </span>
      )}
      <span className="s-group-fill" />
      <button
        type="button"
        className="r-pill"
        disabled={busy?.phase === "working"}
        onClick={() => void act(session, "resume", { folder: "recreate" })}
      >
        <RotateCcw size={11} strokeWidth={2.4} aria-hidden />
        {S.recentRecreate}
      </button>
      <button
        type="button"
        className="r-pill"
        disabled={busy?.phase === "working"}
        onClick={() => void act(session, "resume", { folder: "root" })}
      >
        <House size={11} strokeWidth={2.4} aria-hidden />
        {S.recentMainFolder}
      </button>
    </div>
  );
}

// ———————————————————————————————————————— rows

function RecentRow({
  session,
  now,
  inProject,
  index,
}: {
  session: RecentSession;
  now: number;
  inProject: boolean;
  index: number;
}) {
  useLocale();
  const shownName = useShownName(now);
  const name = shownName(session);
  const open = useRecent((s) => s.expanded === session.key);
  const reduce = useReducedMotion();
  const menu = useMenu();
  const color = projectColor(session.project);
  const ending = endingLabel(session, now);
  const menuEntries = () =>
    ACTIONS.filter((a) => !a.when || a.when(session)).map((a) => ({
      label: a.label(),
      icon: a.Icon,
      destructive: a.action === "hide",
      onSelect: () => void act(session, a.action),
    }));
  const toggle = () => useRecent.getState().expand(session.key);
  return (
    <motion.div
      layout="position"
      className={`r-card${open ? " is-open" : ""}`}
      initial={reduce ? { opacity: 0 } : { opacity: 0, y: 8 }}
      animate={{ opacity: 1, y: 0 }}
      exit={reduce ? { opacity: 0 } : { opacity: 0, height: 0, marginTop: -6, transition: { duration: 0.22 } }}
      transition={reduce ? { duration: 0.15 } : { ...LIST, delay: Math.min(index, 8) * 0.03 }}
    >
      <div
        role="button"
        tabIndex={0}
        aria-expanded={open}
        className={`s-row r-row${session.folder !== "ok" ? " is-gone" : ""}`}
        aria-label={[
          name,
          PROVIDER_NAMES[session.provider],
          session.project,
          session.branch,
          ending,
          ago(session.endedAt, now),
        ]
          .filter(Boolean)
          .join(", ")}
        onClick={toggle}
        onKeyDown={(e) => (e.key === "Enter" || e.key === " ") && (e.preventDefault(), toggle())}
        onContextMenu={(e) => {
          e.preventDefault();
          menu.open({ x: e.clientX, y: e.clientY }, menuEntries());
        }}
      >
        <RecentFace session={session} />
        <div className="s-row-text">
          <div className="s-row-line1">
            <span className="s-row-title">
              <span className="s-row-name">{name}</span>
            </span>
            <span className="r-ago" title={new Date(session.endedAt * 1000).toLocaleString()}>
              {ago(session.endedAt, now)}
            </span>
          </div>
          <div className="s-row-line2">
            {inProject ? null : (
              <span className="s-tag" style={{ color, background: `color-mix(in srgb, ${color} 16%, transparent)` }}>
                {session.project}
              </span>
            )}
            <BranchChip session={session} />
            {session.accountLabel ? <AccountMark name={session.accountLabel} /> : null}
            {session.folder === "worktreeGone" ? <TriangleAlert size={10} className="r-gone-mark" /> : null}
          </div>
        </div>
        <ResumeButton session={session} />
      </div>
      <Collapse open={open}>
        <RecentTray session={session} />
      </Collapse>
      {menu.menu}
    </motion.div>
  );
}

/** Groups by project or agent, as the live list does (#233), or one list. */
function RecentRows({ sessions, now }: { sessions: RecentSession[]; now: number }) {
  const grouping = useSessions((s) => s.prefs.grouping);
  const [folded, setFolded] = useState<string[]>([]);
  if (grouping === "none") {
    return (
      <AnimatePresence initial={false}>
        {sessions.map((session, i) => (
          <RecentRow key={session.key} session={session} now={now} inProject={false} index={i} />
        ))}
      </AnimatePresence>
    );
  }
  let index = 0;
  return (
    <AnimatePresence initial={false}>
      {groupRecent(sessions, grouping).map((group) => {
        const closed = folded.includes(group.key);
        const tint =
          group.kind === "agent" && group.provider ? providerTint(group.provider) : projectColor(group.title);
        return (
          <motion.section
            key={group.key}
            layout="position"
            className={`s-group${closed ? " is-collapsed" : ""}`}
            style={{ "--s-group-tint": tint } as CSSProperties}
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={LIST}
          >
            <button
              type="button"
              className={`s-group-head${closed ? " is-collapsed" : ""}`}
              aria-expanded={!closed}
              onClick={() =>
                setFolded((f) => (f.includes(group.key) ? f.filter((k) => k !== group.key) : [...f, group.key]))
              }
            >
              <ChevronRight className="s-group-chevron" size={11} strokeWidth={2.6} aria-hidden />
              <GroupMark title={group.title} provider={group.kind === "agent" ? group.provider : undefined} />
              <span className="s-group-title" style={{ color: tint }}>
                {group.title}
              </span>
              <span className="s-group-count">{group.sessions.length}</span>
              <span className="s-group-fill" />
              {closed ? <MiniFaces sessions={group.sessions} /> : null}
            </button>
            <Collapse open={!closed}>
              <div className="s-group-rows">
                <AnimatePresence initial={false}>
                  {group.sessions.map((session) => (
                    <RecentRow
                      key={session.key}
                      session={session}
                      now={now}
                      inProject={group.kind === "project"}
                      index={index++}
                    />
                  ))}
                </AnimatePresence>
              </div>
            </Collapse>
          </motion.section>
        );
      })}
    </AnimatePresence>
  );
}

function GroupMark({ title, provider }: { title: string; provider?: Provider }) {
  if (provider) {
    return (
      <span className="s-group-mark is-agent" style={{ color: providerTint(provider) }}>
        <ProviderMark provider={provider} size={11} />
      </span>
    );
  }
  const color = projectColor(title);
  return (
    <span
      className="s-group-mark"
      style={{ color, background: `color-mix(in srgb, ${color} 22%, transparent)` }}
      aria-hidden
    >
      {[...title.trim()][0]?.toUpperCase() ?? "?"}
    </span>
  );
}

function MiniFaces({ sessions }: { sessions: RecentSession[] }) {
  const shown = sessions.slice(0, 4);
  return (
    <span className="s-group-faces" aria-hidden>
      {shown.map((s) => {
        const Mark = markOf(s.provider);
        return (
          <span key={s.key} className="s-group-face" style={{ color: "rgba(255,255,255,0.35)" }}>
            <Mark size={9} />
          </span>
        );
      })}
      {sessions.length > shown.length ? <span className="s-group-more">+{sessions.length - shown.length}</span> : null}
    </span>
  );
}

// ———————————————————————————————————————— search, undo, empty

function RecentSearch() {
  useLocale();
  const query = useRecent((s) => s.query);
  const ref = useRef<HTMLInputElement>(null);
  return (
    <label className={`r-search${query ? " has-text" : ""}`}>
      <Search size={12} strokeWidth={2.3} aria-hidden />
      <input
        ref={ref}
        value={query}
        placeholder={S.recentSearch}
        aria-label={S.recentSearch}
        spellCheck={false}
        onChange={(e) => useRecent.getState().setQuery(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Escape" && query) {
            e.stopPropagation();
            useRecent.getState().setQuery("");
          }
        }}
      />
      <AnimatePresence initial={false}>
        {query ? (
          <motion.button
            type="button"
            className="r-search-clear"
            aria-label={S.recentSearch}
            initial={{ opacity: 0, scale: 0.6 }}
            animate={{ opacity: 1, scale: 1 }}
            exit={{ opacity: 0, scale: 0.6 }}
            onClick={() => {
              useRecent.getState().setQuery("");
              ref.current?.focus();
            }}
          >
            <X size={10} strokeWidth={3} />
          </motion.button>
        ) : null}
      </AnimatePresence>
    </label>
  );
}

function UndoPill() {
  useLocale();
  const undo = useRecent((s) => s.undo);
  const reduce = useReducedMotion();
  useEffect(() => {
    if (!undo) return;
    const t = setTimeout(() => useRecent.setState({ undo: null }), Math.max(0, undo.until - Date.now()));
    return () => clearTimeout(t);
  }, [undo]);
  return (
    <div className="r-undo-wrap">
      <AnimatePresence>
        {undo ? (
          <motion.div
            key="undo"
            className="r-undo"
            initial={reduce ? { opacity: 0 } : { opacity: 0, y: 14, scale: 0.92 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={reduce ? { opacity: 0 } : { opacity: 0, y: 10, scale: 0.95 }}
            transition={TRAY}
          >
            <EyeOff size={11} />
            <span>{S.recentHidden}</span>
            <button type="button" onClick={undoHide}>
              {S.recentUndo}
            </button>
          </motion.div>
        ) : null}
      </AnimatePresence>
    </div>
  );
}

function NoMatches() {
  useLocale();
  return (
    <motion.div className="r-nomatch" initial={{ opacity: 0 }} animate={{ opacity: 1 }}>
      <Search size={16} strokeWidth={1.6} />
      {S.recentNoMatches}
    </motion.div>
  );
}

// ———————————————————————————————————————— the views

/** Recent in place of the live list, the newest session large on top. */
export function RecentPage() {
  useLocale();
  const now = useNow();
  const all = useVisibleRecent();
  const query = useRecent((s) => s.query);
  const shownName = useShownName(now);
  const found = useMemo(() => searchRecent(all, query, shownName), [all, query, shownName]);
  if (all.length === 0) {
    return (
      <motion.div className="r-page" initial={{ opacity: 0 }} animate={{ opacity: 1 }}>
        <EmptyState icon={History} title={S.recentEmptyTitle} detail={S.recentEmptyDetail} />
      </motion.div>
    );
  }
  const hero = !query ? found[0] : undefined;
  const rest = hero ? found.slice(1) : found;
  return (
    <div className="r-page">
      <RecentSearch />
      <div className="s-list is-grouped r-list">
        {hero ? <Hero session={hero} now={now} /> : null}
        {found.length === 0 ? <NoMatches /> : <RecentRows sessions={rest} now={now} />}
      </div>
      <UndoPill />
    </div>
  );
}

/** The last session, large, with Resume first. */
function Hero({ session, now }: { session: RecentSession; now: number }) {
  useLocale();
  const shownName = useShownName(now);
  const reduce = useReducedMotion();
  const ending = endingLabel(session, now);
  const color = projectColor(session.project);
  const actions = ACTIONS.filter(
    (a) => (a.action === "background" || a.action === "fork") && (!a.when || a.when(session)),
  );
  const menu = useMenu();
  const asking = useRecent((s) => s.asking === session.key);
  const busy = useRecent((s) => (s.busy?.key === session.key ? s.busy : null));
  return (
    <motion.div
      layout="position"
      key={session.key}
      className="r-hero"
      initial={reduce ? { opacity: 0 } : { opacity: 0, y: 10, scale: 0.98 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      exit={{ opacity: 0 }}
      transition={LIST}
      style={{ "--r-tint": providerTint(session.provider) } as CSSProperties}
    >
      <RecentFace session={session} size={42} />
      <div className="r-hero-text">
        <div className="r-hero-name">{shownName(session)}</div>
        <div className="s-row-line2">
          <span className="s-tag" style={{ color, background: `color-mix(in srgb, ${color} 16%, transparent)` }}>
            {session.project}
          </span>
          <BranchChip session={session} />
          <span className="r-ago">{[ending, ago(session.endedAt, now)].filter(Boolean).join(" · ")}</span>
        </div>
      </div>
      {session.folder === "worktreeGone" ? (
        <div className="r-hero-wide">
          <WorktreeGone session={session} />
        </div>
      ) : asking ? (
        <div className="r-hero-wide">
          <BackgroundPrompt session={session} />
        </div>
      ) : (
        <div className="r-hero-actions">
          <ResumeButton session={session} big />
          {actions.map(({ action, Icon, label }) => {
            const mine = busy?.action === action ? busy.phase : null;
            return (
              <button
                key={action}
                type="button"
                className={`r-tray-button${mine === "done" ? " is-done" : ""}`}
                aria-label={label()}
                title={label()}
                disabled={mine === "working"}
                onClick={() => void act(session, action)}
              >
                {mine === "working" ? (
                  <LoaderCircle size={13} className="r-spin" />
                ) : mine === "done" ? (
                  <Check size={13} strokeWidth={3} />
                ) : mine === "failed" ? (
                  <X size={13} strokeWidth={3} />
                ) : (
                  <Icon size={13} strokeWidth={2.1} />
                )}
              </button>
            );
          })}
          <button
            type="button"
            className="r-tray-button"
            aria-label={S.recentMore}
            title={S.recentMore}
            onClick={(e) =>
              menu.openBelow(
                e.currentTarget,
                ACTIONS.filter((a) => a.action !== "background" && a.action !== "fork").map((a) => ({
                  label: a.label(),
                  icon: a.Icon,
                  destructive: a.action === "hide",
                  onSelect: () => void act(session, a.action),
                })),
              )
            }
          >
            <Ellipsis size={13} />
          </button>
          {busy && busy.phase !== "working" && (busy.phase === "failed" || busy.action === "copy") ? (
            <span className={`r-tray-caption${busy.phase === "failed" ? " is-failed" : " is-done"}`} role="alert">
              {busy.phase === "failed" ? (busy.problem ?? S.recentFailed) : S.recentCopied}
            </span>
          ) : null}
        </div>
      )}
      {menu.menu}
    </motion.div>
  );
}
