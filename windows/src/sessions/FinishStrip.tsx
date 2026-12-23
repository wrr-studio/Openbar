// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// One strip under the Handoff chips that takes a finished session from its
// changes to a pull request (#618): one next step at a time, over the steps
// that stay where they are. NotchSessionFinishStrip.swift on the Mac.

import {
  ArrowUpRight,
  Check,
  ChevronDown,
  ChevronLeft,
  CircleAlert,
  CircleCheck,
  GitBranch,
  GitMerge,
  GitPullRequest,
  LoaderCircle,
} from "lucide-react";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { type ReactNode, useCallback, useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { openUrl } from "@tauri-apps/plugin-opener";
import { useLocale } from "../i18n";
import { bridge, inTauri } from "../shared/bridge";
import { FileDiffView } from "./FileDiffView";
import {
  asProblem,
  cutInMiddle,
  finishCalls,
  type FinishProblem,
  type FinishStatus,
  type FinishView,
  firstMessage,
  stepsDone,
  viewOf,
} from "./finish";
import { displayName } from "./format";
import { useSessions } from "./store";
import { S } from "./strings";
import { type FileDiff, PROVIDER_NAMES, type Session } from "./types";
import "./finish.css";

const SPRING = { type: "spring", stiffness: 380, damping: 32 } as const;
const POP = { type: "spring", stiffness: 520, damping: 22 } as const;
const FADE = { duration: 0.12 } as const;
/** How long "Committed" stays when there is nothing after it. */
const GOODBYE = 2000;
/** The person may commit in a terminal meanwhile; this reads the checkout alone. */
const LOOK_AGAIN = 15_000;

/** What was typed and picked, kept while the island is closed. */
interface Draft {
  message?: string;
  branch?: string;
  picked?: Record<string, boolean>;
}
const drafts = new Map<string, Draft>();

const finished = (session: Session) => (session.phase === "finished" || session.phase === "idle") && !session.remote;

// MARK: Parts

/** True once `on` has lasted 300 ms. */
function useSlow(on: boolean): boolean {
  const [slow, setSlow] = useState(false);
  useEffect(() => {
    if (!on) return setSlow(false);
    const timer = setTimeout(() => setSlow(true), 300);
    return () => clearTimeout(timer);
  }, [on]);
  return slow && on;
}

function Button({
  kind = "plain",
  busy = false,
  disabled = false,
  icon,
  onClick,
  children,
  autoFocus,
}: {
  kind?: "primary" | "plain" | "quiet";
  busy?: boolean;
  disabled?: boolean;
  icon?: ReactNode;
  onClick: () => void;
  children: ReactNode;
  autoFocus?: boolean;
}) {
  const slow = useSlow(busy);
  // aria-disabled, not disabled: the keyboard stays where it was.
  const off = busy || disabled;
  return (
    <button
      type="button"
      className={`s-finish-button is-${kind}${slow ? " is-slow" : ""}`}
      aria-disabled={off || undefined}
      aria-busy={busy || undefined}
      autoFocus={autoFocus}
      onClick={() => !off && onClick()}
    >
      <span className="s-finish-button-label">
        {children}
        {icon}
      </span>
      {slow ? <LoaderCircle className="s-finish-spinner" size={13} strokeWidth={2.6} aria-hidden /> : null}
    </button>
  );
}

function BranchName({ name }: { name: string }) {
  const [start, end] = cutInMiddle(name);
  return (
    <span className="s-finish-branch is-mono" title={name} aria-label={name}>
      <span>{start}</span>
      {end ? <span>{end}</span> : null}
    </span>
  );
}

function Problem({ problem, children }: { problem: FinishProblem; children?: ReactNode }) {
  return (
    <div className="s-finish-problem" role="alert">
      <CircleAlert size={12} strokeWidth={2.4} aria-hidden />
      <span>{S.finishProblem(problem)}</span>
      {children}
    </div>
  );
}

/** The four steps, in the same place in every state; three outside a worktree. */
function Steps({ done, current, cleanUp }: { done: number; current: number | null; cleanUp: boolean }) {
  const reduce = useReducedMotion();
  const before = useRef(done);
  const from = before.current;
  useEffect(() => {
    before.current = done;
  }, [done]);
  const names = [S.finishCommit, S.finishStepPr, S.finishStepChecks, ...(cleanUp ? [S.finishStepCleanUp] : [])];
  return (
    <ol className="s-finish-steps" aria-label={S.finishSteps}>
      {names.map((name, i) => {
        const isDone = i < done;
        const isCurrent = i === current;
        // Two steps done at once: the second starts a little later.
        const delay = isDone && !reduce ? Math.max(0, i - from) * 0.07 : 0;
        return (
          <li
            key={i}
            className={isDone ? "is-done" : isCurrent ? "is-current" : ""}
            aria-current={isCurrent ? "step" : undefined}
            aria-label={isDone ? S.finishStepDone(name) : name}
          >
            <span className="s-finish-bar" aria-hidden>
              <motion.i
                initial={false}
                animate={{ scaleX: isDone ? 1 : 0 }}
                transition={reduce ? { duration: 0 } : { duration: 0.32, ease: [0.22, 1, 0.36, 1], delay }}
              />
            </span>
            <span className="s-finish-step" aria-hidden>
              <AnimatePresence initial={false}>
                {isDone ? (
                  <motion.span
                    className="s-finish-tick"
                    initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.4 }}
                    animate={reduce ? { opacity: 1 } : { opacity: 1, scale: 1 }}
                    exit={{ opacity: 0 }}
                    transition={reduce ? FADE : { ...POP, delay: delay + 0.32 }}
                  >
                    <Check size={11} strokeWidth={3} />
                  </motion.span>
                ) : null}
              </AnimatePresence>
              {name}
            </span>
          </li>
        );
      })}
    </ol>
  );
}

/** A box as tall as what is in it, which gets there on the strip's spring. */
function Tall({ children }: { children: ReactNode }) {
  const reduce = useReducedMotion();
  const inner = useRef<HTMLDivElement>(null);
  const [height, setHeight] = useState<number | "auto">("auto");
  useLayoutEffect(() => {
    const node = inner.current;
    if (!node) return;
    const read = () => setHeight(node.offsetHeight);
    read();
    const observer = new ResizeObserver(read);
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  return (
    <motion.div initial={false} animate={{ height }} transition={reduce ? { duration: 0 } : SPRING}>
      <div ref={inner}>{children}</div>
    </motion.div>
  );
}

/** Scrolls the page along until the whole card shows, its buttons before its top. */
function followInto(card: HTMLElement, reduce: boolean): () => void {
  const page = card.closest<HTMLElement>(".s-conversation.is-large, .s-scroll");
  if (!page) return () => {};
  // Until it has rested in view a moment, however slow the frames come; the person's own scroll ends it.
  const until = performance.now() + 5000;
  let last = performance.now();
  let rested = 0;
  let height = 0;
  let frame = 0;
  const stop = () => {
    cancelAnimationFrame(frame);
    page.removeEventListener("wheel", stop);
    page.removeEventListener("pointerdown", stop);
  };
  const step = (now: number) => {
    const passed = Math.max(0, now - last);
    last = now;
    const box = card.getBoundingClientRect();
    const seen = page.getBoundingClientRect();
    // The page fades out over its last lines.
    const hidden = Math.min(box.bottom + 16 - seen.bottom, Math.max(0, box.top - seen.top));
    // Still growing: not at rest, nor is one long frame a rest.
    if (Math.abs(box.height - height) > 0.5) rested = 0;
    height = box.height;
    if (hidden > 0.5) {
      rested = 0;
      page.scrollTop += reduce ? hidden : Math.max(1, hidden * (1 - Math.exp(-passed / 55)));
    } else rested += Math.min(passed, 34);
    if (rested < 500 && now < until) frame = requestAnimationFrame(step);
    else stop();
  };
  page.addEventListener("wheel", stop, { passive: true });
  page.addEventListener("pointerdown", stop);
  frame = requestAnimationFrame(step);
  return stop;
}

// MARK: The strip

type Panel = "form" | "branch" | "send" | null;
type Busy = "commit" | "commitPr" | "pr" | "send" | null;

export function FinishStrip({ session, onChanges }: { session: Session; onChanges?: () => void }) {
  useLocale();
  const reduce = useReducedMotion();
  const custom = useSessions((s) => s.names[session.id]);
  const name = displayName(session, custom);
  const key = `${session.id}:${session.turnEndedAt ?? ""}`;
  const [status, setStatus] = useState<FinishStatus | null>(null);
  const [panel, setPanel] = useState<Panel>(null);
  const [busy, setBusy] = useState<Busy>(null);
  const [problem, setProblem] = useState<FinishProblem | null>(null);
  const [goodbye, setGoodbye] = useState(false);
  /** Pushed, with its pull request left to the browser. */
  const [pushedHead, setPushedHead] = useState<string | null>(null);
  /** The commit of "Commit and open PR" is in, the pull request on its way. */
  const [committed, setCommitted] = useState(false);
  const [draft, setDraft] = useState<Draft>(() => drafts.get(key) ?? {});
  /** The list of files is open. */
  const [listing, setListing] = useState(false);
  const messageId = useId();
  const root = useRef<HTMLDivElement>(null);
  const [gap, setGap] = useState(0);
  const latest = useRef(0);
  const acting = useRef(false);
  const shown = finished(session);

  const edit = (change: Draft) =>
    setDraft((before) => {
      const next = { ...before, ...change };
      drafts.set(key, next);
      return next;
    });

  /** Reads the step again; an answer older than the latest question is dropped. */
  const look = useCallback(
    async (online: boolean): Promise<FinishStatus | null | undefined> => {
      const mine = ++latest.current;
      try {
        const found = await finishCalls.status(session.id, name, online);
        if (mine !== latest.current) return undefined;
        // Unknown until GitHub answers: what shows stays.
        if (found?.step !== "checking") setStatus(found);
        return found;
      } catch {
        return undefined;
      }
    },
    [session.id, name],
  );

  useEffect(() => {
    if (!shown) {
      latest.current++;
      setStatus(null);
      setPanel(null);
      setProblem(null);
      return;
    }
    let gone = false;
    void look(false).then((found) => {
      if (!gone && found) void look(true);
    });
    const timer = setInterval(() => {
      if (!acting.current && document.visibilityState === "visible") void look(false);
    }, LOOK_AGAIN);
    return () => {
      gone = true;
      latest.current++;
      clearInterval(timer);
    };
  }, [shown, look, session.turnEndedAt]);

  useEffect(() => {
    if (!goodbye) return;
    const timer = setTimeout(() => setGoodbye(false), GOODBYE);
    return () => clearTimeout(timer);
  }, [goodbye]);

  // The page's own gap opens with the strip, not before it.
  useLayoutEffect(() => {
    const parent = root.current?.parentElement;
    if (parent) setGap(parseFloat(getComputedStyle(parent).rowGap) || 0);
  }, []);

  const view = shown ? viewOf(status, pushedHead) : null;
  const page: FinishView | "form" | "branch" | "send" | "goodbye" | null = goodbye
    ? "goodbye"
    : (view && panel) || view;

  // What the person opened, or an answer to it, is never left under the page's edge.
  const card = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if ((panel || problem) && card.current) return followInto(card.current, !!reduce);
  }, [panel, problem, listing, reduce]);
  // Nor is it cut in half when the page opens on it; a page already scrolled stays put.
  const showing = !!view;
  useEffect(() => {
    const at = card.current?.closest<HTMLElement>(".s-conversation.is-large, .s-scroll");
    if (showing && card.current && at && at.scrollTop < 1) return followInto(card.current, !!reduce);
  }, [showing, reduce]);

  const picks = (file: { path: string; touched: boolean }) => draft.picked?.[file.path] ?? file.touched;
  const picked = status?.files.filter(picks) ?? [];
  const message = draft.message ?? firstMessage(name);
  const branch = status?.needsBranch ? (draft.branch ?? status.branchIdea ?? "").trim() : null;

  /** One action at a time, and the step read again after it. */
  const act = async (what: Busy, run: (at: FinishStatus) => Promise<void>) => {
    if (acting.current || !status) return;
    acting.current = true;
    latest.current++;
    setBusy(what);
    setProblem(null);
    let failure: FinishProblem | null = null;
    try {
      await run(status);
    } catch (error) {
      failure = asProblem(error);
    }
    const found = await look(true);
    acting.current = false;
    setBusy(null);
    setCommitted(false);
    if (failure) {
      setProblem(failure);
      // The commit went in before the push failed: its form is behind us.
      if (found && found.step !== "commit") setPanel((p) => (p === "form" ? null : p));
      return;
    }
    setPanel(null);
    drafts.delete(key);
    setDraft({});
    if (found === null) setGoodbye(true);
  };

  const openPr = async (head: string, on: string | null) => {
    const opened = await finishCalls.openPr(session.id, head, on);
    if (opened.kind === "pushed") setPushedHead(head);
  };
  const commit = (withPr: boolean) =>
    act(withPr ? "commitPr" : "commit", async (at) => {
      const head = await finishCalls.commit(
        session.id,
        at.head,
        picked.map((file) => file.path),
        message,
        branch,
      );
      if (!withPr) return;
      setCommitted(true);
      // The new branch is checked out by now.
      await openPr(head, null);
    });
  const pullRequest = () =>
    status?.needsBranch && panel !== "branch"
      ? (setProblem(null), setPanel("branch"))
      : void act("pr", (at) => openPr(at.head, branch));
  const send = () =>
    act("send", async () => {
      const failure = await bridge.sessions.reply(session.id, handover, []);
      if (failure) throw { kind: "failed", message: S.finishNotSent };
    });

  const show = (next: Panel) => {
    if (acting.current) return;
    setProblem(null);
    setPanel(next);
  };
  const hook = useRef("");
  if (problem?.kind === "hook") hook.current = problem.output;
  const handover = S.finishHookPrompt(hook.current);
  const agent = PROVIDER_NAMES[session.provider];
  const pr = status?.pr;
  const visit = () => pr && inTauri && void openUrl(pr.url);
  const see = onChanges ? <Button onClick={onChanges}>{S.finishSeeChanges}</Button> : null;
  const place = status?.branch ? <BranchName name={status.branch} /> : <span>{S.finishNoBranch}</span>;

  const row = (icon: ReactNode, title: string, under: ReactNode, buttons?: ReactNode) => (
    <div className="s-finish-row">
      <span className="s-finish-icon" aria-hidden>
        {icon}
      </span>
      <div className="s-finish-text">
        <span className="s-finish-title">{title}</span>
        <span className="s-finish-under">{under}</span>
      </div>
      {buttons ? <div className="s-finish-buttons">{buttons}</div> : null}
    </div>
  );

  const field = (
    <label className="s-finish-field is-line">
      <span>{S.finishNewBranch}</span>
      <input
        className="is-mono"
        value={draft.branch ?? status?.branchIdea ?? ""}
        spellCheck={false}
        readOnly={busy !== null}
        maxLength={120}
        autoFocus={panel === "branch"}
        onChange={(e) => edit({ branch: e.target.value })}
      />
    </label>
  );

  const content = () => {
    switch (page) {
      case "merging":
        return row(<GitMerge size={14} />, S.finishMerging, S.finishMergingNote, see);
      case "commit":
        return row(
          <GitBranch size={14} />,
          S.finishFiles(status!.fileCount),
          place,
          <>
            {see}
            <Button
              kind="primary"
              onClick={() => {
                // Nothing the session is known to have changed: the person picks.
                setListing(picked.length === 0);
                show("form");
              }}
            >
              {S.finishCommit}
            </Button>
          </>,
        );
      case "form":
        return (
          <div
            className="s-finish-form"
            onKeyDown={(e) => {
              if (e.key !== "Escape") return;
              e.stopPropagation();
              show(null);
            }}
          >
            {status?.needsBranch ? field : null}
            <div className="s-finish-field">
              <span className="s-finish-labels">
                <label htmlFor={messageId}>{S.finishMessage}</label>
                <button
                  type="button"
                  className="s-finish-toggle"
                  aria-expanded={listing}
                  onClick={() => setListing(!listing)}
                >
                  {S.finishPicked(picked.length, status!.fileCount)}
                  <ChevronDown size={11} strokeWidth={2.4} className={listing ? "is-open" : ""} aria-hidden />
                </button>
              </span>
              <Message
                id={messageId}
                value={message}
                readOnly={busy !== null}
                onChange={(text) => edit({ message: text })}
              />
            </div>
            {listing ? <Files status={status!} picks={picks} locked={busy !== null} onPick={edit} /> : null}
            <div className="s-finish-actions">
              <Button kind="quiet" disabled={busy !== null} onClick={() => show(null)}>
                {S.finishCancel}
              </Button>
              <span className="s-finish-gap" />
              {status?.host === "none" ? null : (
                <Button busy={busy === "commit"} disabled={busy !== null} onClick={() => void commit(false)}>
                  {S.finishCommitOnly}
                </Button>
              )}
              {status?.host === "none" ? (
                <Button kind="primary" busy={busy === "commit"} onClick={() => void commit(false)}>
                  {S.finishCommit}
                </Button>
              ) : (
                <Button
                  kind="primary"
                  busy={busy === "commitPr"}
                  disabled={busy !== null}
                  onClick={() => void commit(true)}
                >
                  {pr ? S.finishCommitAndPush : S.finishCommitAndPr}
                </Button>
              )}
            </div>
          </div>
        );
      case "openPr":
        return row(
          <GitPullRequest size={14} />,
          S.finishCommits(status!.ahead),
          place,
          <Button kind="primary" busy={busy === "pr"} onClick={pullRequest}>
            {S.finishOpenDraft}
          </Button>,
        );
      case "branch":
        return (
          <div
            className="s-finish-form"
            onKeyDown={(e) => {
              if (e.key !== "Escape") return;
              e.stopPropagation();
              show(null);
            }}
          >
            {field}
            <div className="s-finish-actions">
              <Button kind="quiet" disabled={busy !== null} onClick={() => show(null)}>
                {S.finishCancel}
              </Button>
              <span className="s-finish-gap" />
              <Button kind="primary" busy={busy === "pr"} onClick={pullRequest}>
                {S.finishOpenDraft}
              </Button>
            </div>
          </div>
        );
      case "pushed":
        return row(
          <GitBranch size={14} />,
          S.finishPushed,
          S.finishPushedNote,
          status!.hasPage ? (
            <Button busy={busy === "pr"} icon={<ArrowUpRight size={12} strokeWidth={2.6} />} onClick={pullRequest}>
              {S.finishViewPr}
            </Button>
          ) : null,
        );
      case "push":
      case "open":
        return row(
          <GitPullRequest size={14} />,
          page === "push" ? S.finishUnpushed(status!.unpushed) : S.finishPrOpen(pr!.number, pr!.draft),
          place,
          <>
            <Button icon={<ArrowUpRight size={12} strokeWidth={2.6} />} onClick={visit}>
              {S.finishViewPr}
            </Button>
            {page === "push" ? (
              <Button kind="primary" busy={busy === "pr"} onClick={pullRequest}>
                {S.finishPush}
              </Button>
            ) : null}
          </>,
        );
      case "send":
        return (
          <div className="s-finish-form">
            <div className="s-finish-field">
              <span>{S.finishSendTo(agent)}</span>
              <pre className="s-finish-words is-mono" tabIndex={0}>
                {handover}
              </pre>
            </div>
            <div className="s-finish-actions">
              <Button kind="quiet" disabled={busy !== null} onClick={() => show(null)}>
                {S.finishCancel}
              </Button>
              <span className="s-finish-gap" />
              <Button kind="primary" busy={busy === "send"} onClick={() => void send()} autoFocus>
                {S.finishSend}
              </Button>
            </div>
          </div>
        );
      case "goodbye":
        return row(<CircleCheck size={14} />, S.finishCommitted, name);
      default:
        return null;
    }
  };

  const done = page === "goodbye" || committed ? 1 : view ? stepsDone(view) : 0;
  return (
    <div ref={root} className="s-finish-place">
      <AnimatePresence>
        {page ? (
          <motion.section
            key="strip"
            className="s-finish"
            aria-label={S.finishSteps}
            initial={reduce ? { opacity: 0 } : { opacity: 0, y: 8, height: 0, marginTop: -gap }}
            animate={reduce ? { opacity: 1 } : { opacity: 1, y: 0, height: "auto", marginTop: 0 }}
            exit={reduce ? { opacity: 0 } : { opacity: 0, height: 0, marginTop: -gap }}
            transition={reduce ? FADE : { ...SPRING, delay: 0.18 }}
          >
            <div ref={card} className="s-finish-card">
              <Tall>
                <AnimatePresence initial={false} mode="wait">
                  <motion.div
                    key={page}
                    className="s-finish-content"
                    initial={reduce ? { opacity: 0 } : { opacity: 0, x: 14 }}
                    animate={reduce ? { opacity: 1 } : { opacity: 1, x: 0 }}
                    exit={reduce ? { opacity: 0, transition: FADE } : { opacity: 0, x: -14, transition: FADE }}
                    transition={reduce ? FADE : SPRING}
                  >
                    {content()}
                    {problem && page !== "send" ? (
                      <Problem problem={problem}>
                        {problem.kind === "hook" && session.acceptsReplies ? (
                          <Button onClick={() => show("send")}>{S.finishSendTo(agent)}</Button>
                        ) : null}
                      </Problem>
                    ) : problem ? (
                      <Problem problem={problem} />
                    ) : null}
                  </motion.div>
                </AnimatePresence>
              </Tall>
              <Steps
                done={done}
                current={page === "goodbye" || view === "open" ? null : view === "push" ? 1 : done}
                cleanUp={status?.worktree ?? false}
              />
            </div>
          </motion.section>
        ) : null}
      </AnimatePresence>
    </div>
  );
}

/** The commit message: one line that grows with what is written. */
function Message({
  id,
  value,
  readOnly,
  onChange,
}: {
  id: string;
  value: string;
  readOnly: boolean;
  onChange: (text: string) => void;
}) {
  const field = useRef<HTMLTextAreaElement>(null);
  useLayoutEffect(() => {
    const node = field.current;
    if (!node) return;
    node.style.height = "0";
    node.style.height = `${Math.min(node.scrollHeight, 96)}px`;
  }, [value]);
  useEffect(() => {
    const node = field.current;
    node?.focus({ preventScroll: true });
    node?.setSelectionRange(node.value.length, node.value.length);
  }, []);
  return (
    <textarea
      id={id}
      ref={field}
      rows={1}
      value={value}
      readOnly={readOnly}
      onChange={(e) => onChange(e.target.value)}
    />
  );
}

/** The files that can go in, with those the session changed picked. */
function Files({
  status,
  picks,
  locked,
  onPick,
}: {
  status: FinishStatus;
  picks: (file: { path: string; touched: boolean }) => boolean;
  locked: boolean;
  onPick: (change: Draft) => void;
}) {
  const pick = (path: string, on: boolean) =>
    onPick({ picked: { ...Object.fromEntries(status.files.map((f) => [f.path, picks(f)])), [path]: on } });
  return (
    <div className="s-finish-files">
      <ul>
        {status.files.map((file) => (
          <li key={file.path}>
            <label title={file.path}>
              <input
                type="checkbox"
                checked={picks(file)}
                disabled={locked}
                onChange={(e) => pick(file.path, e.target.checked)}
              />
              <BranchName name={file.path} />
            </label>
          </li>
        ))}
        {status.leftOut ? <li className="s-finish-left-out">{S.finishLeftOut(status.leftOut)}</li> : null}
      </ul>
    </div>
  );
}

/** Everything uncommitted in the checkout; Escape or the back button returns. */
export function CheckoutDiffPage({ session, onBack }: { session: Session; onBack: () => void }) {
  useLocale();
  const reduce = useReducedMotion();
  const [diffs, setDiffs] = useState<FileDiff[] | null | undefined>(undefined);
  useEffect(() => {
    let gone = false;
    void finishCalls
      .changes(session.id)
      .catch(() => null)
      .then((found) => !gone && setDiffs(found));
    return () => {
      gone = true;
    };
  }, [session.id, session.turnEndedAt]);
  const sum = (key: "added" | "removed") => (diffs ?? []).reduce((n, diff) => n + diff[key], 0);
  return (
    <motion.div
      className="s-turn-diff"
      onKeyDown={(e) => {
        if (e.key !== "Escape") return;
        e.stopPropagation();
        onBack();
      }}
      initial={reduce ? { opacity: 0 } : { opacity: 0, x: 24 }}
      animate={reduce ? { opacity: 1 } : { opacity: 1, x: 0 }}
      transition={reduce ? FADE : { type: "spring", stiffness: 420, damping: 36 }}
    >
      <div className="s-turn-diff-band">
        <button type="button" className="s-turn-diff-back" onClick={onBack} aria-label={S.back} autoFocus>
          <ChevronLeft size={14} strokeWidth={2.5} />
          <span>{S.finishChanges}</span>
        </button>
        {diffs?.length ? (
          <span className="s-turn-diff-counts">
            <span>{S.handoffFiles(diffs.length)}</span>
            <span className="p-plus">+{sum("added")}</span>
            <span className="p-minus">−{sum("removed")}</span>
          </span>
        ) : null}
      </div>
      {diffs?.length ? (
        <FileDiffView diffs={diffs} />
      ) : diffs === undefined ? null : (
        <div className="s-tertiary" role="status">
          {S.finishNoChanges}
        </div>
      )}
    </motion.div>
  );
}
