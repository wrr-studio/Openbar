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
  CircleSlash,
  CircleX,
  GitBranch,
  GitMerge,
  GitPullRequest,
  LoaderCircle,
  Trash2,
  Wrench,
} from "lucide-react";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { type ReactNode, useCallback, useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { openUrl } from "@tauri-apps/plugin-opener";
import { useLocale } from "../i18n";
import { bridge, inTauri } from "../shared/bridge";
import { FileDiffView } from "./FileDiffView";
import {
  allPassed,
  asProblem,
  brokenCheck,
  cutInMiddle,
  endOf,
  finishCalls,
  type FinishCheckState,
  type FinishPr,
  type FinishProblem,
  type FinishStatus,
  type FinishView,
  firstMessage,
  isRunning,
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
/** GitHub is asked at most every 30 s, and only while a check runs. */
const FOLLOW = 31_000;
/** More checks than this show as one count. */
const CHECKS_SHOWN = 3;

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
  lead,
  onClick,
  children,
  autoFocus,
}: {
  kind?: "primary" | "plain" | "quiet";
  busy?: boolean;
  disabled?: boolean;
  icon?: ReactNode;
  /** An icon before the words. */
  lead?: ReactNode;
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
        {lead}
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

/** Words that change in place: the old ones are gone before the new ones come. */
function Swap({ children }: { children: string }) {
  return (
    <AnimatePresence initial={false} mode="wait">
      <motion.span
        key={children}
        initial={{ opacity: 0 }}
        animate={{ opacity: 1 }}
        exit={{ opacity: 0 }}
        transition={FADE}
      >
        {children}
      </motion.span>
    </AnimatePresence>
  );
}

/** A check's ring, which becomes its mark where it is. */
function Mark({ state }: { state: FinishCheckState }) {
  const reduce = useReducedMotion();
  return (
    <span className={`s-finish-mark is-${state}`} aria-hidden>
      <AnimatePresence initial={false}>
        <motion.span
          key={state}
          initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.4 }}
          animate={reduce ? { opacity: 1 } : { opacity: 1, scale: 1 }}
          exit={{ opacity: 0, transition: FADE }}
          transition={reduce ? FADE : POP}
        >
          {state === "running" ? (
            <svg className="s-finish-ring" width={12} height={12} viewBox="0 0 12 12">
              <circle
                cx={6}
                cy={6}
                r={5}
                fill="none"
                stroke="currentColor"
                strokeWidth={1.6}
                strokeDasharray="3.3 1.94"
              />
            </svg>
          ) : state === "passed" ? (
            <CircleCheck size={12} strokeWidth={2.4} />
          ) : state === "failed" ? (
            <CircleX size={12} strokeWidth={2.4} />
          ) : (
            <CircleSlash size={12} strokeWidth={2.4} />
          )}
        </motion.span>
      </AnimatePresence>
    </span>
  );
}

function Checks({ pr }: { pr: FinishPr }) {
  if (!pr.checks.length)
    return pr.waiting ? (
      <span className="s-finish-check">
        <Mark state="running" />
        {S.finishWaiting}
      </span>
    ) : (
      <span>{S.finishNoChecks}</span>
    );
  if (pr.checks.length > CHECKS_SHOWN) {
    const passed = pr.checks.filter((c) => c.state === "passed" || c.state === "skipped").length;
    return (
      <span
        className="s-finish-check"
        title={pr.checks.map((c) => `${c.name}: ${S.finishCheckState(c.state)}`).join("\n")}
      >
        <Mark state={isRunning(pr) ? "running" : "passed"} />
        {S.finishChecksOf(passed, pr.checks.length)}
      </span>
    );
  }
  return (
    <span className="s-finish-checks">
      {pr.checks.map((check, i) => (
        <span
          key={`${i}:${check.name}`}
          className="s-finish-check"
          role="img"
          title={check.name}
          aria-label={`${check.name}: ${S.finishCheckState(check.state)}`}
        >
          <Mark state={check.state} />
          <span aria-hidden>{check.name}</span>
        </span>
      ))}
    </span>
  );
}

/** The four steps, in the same place in every state; three outside a worktree. */
function Steps({
  done,
  current,
  failed,
  cleanUp,
}: {
  done: number;
  current: number | null;
  failed: boolean;
  cleanUp: boolean;
}) {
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
            className={isDone ? "is-done" : isCurrent ? `is-current${failed ? " is-failed" : ""}` : ""}
            aria-current={isCurrent ? "step" : undefined}
            aria-label={
              isDone ? S.finishStepDone(name) : isCurrent && failed ? `${name}: ${S.finishCheckState("failed")}` : name
            }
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

/** Scrolls the page along until the whole card shows. Where it doesn't fit, its top stays, or with `toButtons` its end. */
function followInto(card: HTMLElement, reduce: boolean, toButtons = false): () => void {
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
    const room = toButtons ? page.scrollHeight - page.clientHeight - page.scrollTop : box.top - seen.top;
    const hidden = Math.min(box.bottom + 16 - seen.bottom, Math.max(0, room));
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

/** A log opens at its end, where what went wrong is. */
const toEnd = (node: HTMLElement | null) => {
  if (node) node.scrollTop = node.scrollHeight;
};

// MARK: The strip

type Panel = "form" | "branch" | "send" | "log" | "fix" | "unsaved" | null;
type Busy = "commit" | "commitPr" | "pr" | "send" | "clean" | "keep" | null;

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
  const [goodbye, setGoodbye] = useState<"committed" | "allDone" | null>(null);
  /** The failed check's log: null when it has none that can be read. */
  const [log, setLog] = useState<{ check: string; text: string | null } | null>(null);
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
    let later: ReturnType<typeof setTimeout> | undefined;
    const again = (online: boolean) => {
      if (!acting.current && document.visibilityState === "visible") void look(online);
    };
    // Back in sight: merged meanwhile, perhaps. GitHub asked a moment before
    // isn't asked now, so once more when it may be.
    const back = () => {
      again(true);
      clearTimeout(later);
      later = setTimeout(() => again(true), FOLLOW);
    };
    void look(false).then((found) => {
      if (!gone && found) back();
    });
    const timer = setInterval(() => again(false), LOOK_AGAIN);
    document.addEventListener("visibilitychange", back);
    const stop = finishCalls.listen(() => again(false));
    return () => {
      gone = true;
      latest.current++;
      clearInterval(timer);
      clearTimeout(later);
      document.removeEventListener("visibilitychange", back);
      stop();
    };
  }, [shown, look, session.turnEndedAt]);

  // GitHub is asked again only while a check runs and the strip can be seen.
  const running = shown && status?.step === "open" && isRunning(status.pr);
  useEffect(() => {
    if (!running) return;
    const timer = setInterval(() => {
      if (!acting.current && document.visibilityState === "visible") void look(true);
    }, FOLLOW);
    return () => clearInterval(timer);
  }, [running, look]);

  useEffect(() => {
    if (!goodbye) return;
    const timer = setTimeout(() => setGoodbye(null), GOODBYE);
    return () => clearTimeout(timer);
  }, [goodbye]);

  // The page's own gap opens with the strip, not before it.
  useLayoutEffect(() => {
    const parent = root.current?.parentElement;
    if (parent) setGap(parseFloat(getComputedStyle(parent).rowGap) || 0);
    // How tall the page is, so a list or a log leaves the buttons under it in sight.
    const place = root.current;
    const page = place?.closest<HTMLElement>(".s-conversation.is-large, .s-scroll");
    if (!place || !page) return;
    const read = () => place.style.setProperty("--finish-room", `${page.clientHeight}px`);
    read();
    const observer = new ResizeObserver(read);
    observer.observe(page);
    return () => observer.disconnect();
  }, []);

  const view = shown ? viewOf(status, pushedHead) : null;
  const page: FinishView | Exclude<Panel, null> | "committed" | "allDone" | null = goodbye
    ? goodbye
    : (view && panel) || view;

  // What the person opened, or an answer to it, is never left under the page's edge.
  const card = useRef<HTMLDivElement>(null);
  useEffect(() => {
    // Words to read end at their buttons; a form starts at its field.
    const words = panel === "log" || panel === "fix" || panel === "send";
    if ((panel || problem) && card.current) return followInto(card.current, !!reduce, words);
    // `log` too: it comes a moment after its panel, and is taller than the words it replaces.
  }, [panel, problem, listing, log, reduce]);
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
  const act = async (what: Busy, run: (at: FinishStatus) => Promise<void>, bye?: "committed" | "allDone") => {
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
    if (failure?.kind === "unsaved") return setPanel("unsaved");
    if (failure) {
      setProblem(failure);
      // The commit went in before the push failed: its form is behind us.
      if (found && found.step !== "commit") setPanel((p) => (p === "form" ? null : p));
      return;
    }
    setPanel(null);
    drafts.delete(key);
    setDraft({});
    if (bye === "allDone" || (bye && found === null)) setGoodbye(bye);
  };

  const openPr = async (head: string, on: string | null) => {
    const opened = await finishCalls.openPr(session.id, head, on);
    if (opened.kind === "pushed") setPushedHead(head);
  };
  const commit = (withPr: boolean) =>
    act(
      withPr ? "commitPr" : "commit",
      async (at) => {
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
      },
      "committed",
    );
  const cleanUp = async (anyway: boolean) => {
    // "Remove anyway" comes where "Clean up" was: a second click on that one,
    // before the question can be read, isn't a yes.
    const question = card.current?.querySelector(".s-finish-content");
    if (anyway && question && Number(getComputedStyle(question).opacity) < 0.95) return;
    await act("clean", (at) => finishCalls.cleanUp(session.id, at.head, anyway), "allDone");
  };
  const keep = () => act("keep", (at) => finishCalls.keep(session.id, at.head));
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
  const agent = PROVIDER_NAMES[session.provider];
  const pr = status?.pr;
  const broken = brokenCheck(pr);
  // The step bar keeps its four steps while "All done" shows.
  const made = useRef(false);
  if (status) made.current = status.worktree;
  // The log is read when it is asked for.
  const reading = (panel === "log" || panel === "fix") && broken?.log ? broken.name : null;
  useEffect(() => {
    if (!reading) return;
    let gone = false;
    setLog((before) => (before?.check === reading ? before : null));
    void finishCalls
      .log(session.id, reading)
      .catch(() => null)
      .then((text) => !gone && setLog({ check: reading, text }));
    return () => {
      gone = true;
    };
  }, [reading, session.id]);
  const logReady = !broken?.log || log?.check === broken.name;
  const handover =
    panel === "fix" && broken
      ? S.finishCheckPrompt(broken.name, endOf((logReady && log?.text) || (pr?.url ?? "")))
      : S.finishHookPrompt(endOf(hook.current));
  const visit = () => pr && inTauri && void openUrl(pr.url);
  const see = onChanges ? <Button onClick={onChanges}>{S.finishSeeChanges}</Button> : null;
  const place = status?.branch ? <BranchName name={status.branch} /> : <span>{S.finishNoBranch}</span>;

  const row = (icon: ReactNode, title: string, under: ReactNode, buttons?: ReactNode, look = "") => (
    <div className="s-finish-row">
      <span className={`s-finish-icon ${look}`} aria-hidden>
        {icon}
      </span>
      <div className="s-finish-text">
        <span className="s-finish-title" role="status">
          <Swap>{title}</Swap>
        </span>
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
          page === "push"
            ? S.finishUnpushed(status!.unpushed)
            : allPassed(pr)
              ? S.finishChecksPassed
              : S.finishPrOpen(pr!.number, pr!.draft),
          page === "push" ? place : <Checks pr={pr!} />,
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
      case "failed": {
        const more = pr!.checks.filter((c) => c.state === "failed" && c !== broken).length;
        const cancelled = broken!.state === "cancelled";
        const fix = session.acceptsReplies && !cancelled;
        return row(
          <CircleX size={15} />,
          S.finishCheckEnded(broken!.name, cancelled),
          more ? S.finishMoreFailed(more) : place,
          <>
            {broken!.log && !cancelled ? <Button onClick={() => show("log")}>{S.finishShowLog}</Button> : null}
            {broken!.log && fix ? null : (
              <Button icon={<ArrowUpRight size={12} strokeWidth={2.6} />} onClick={visit}>
                {S.finishViewPr}
              </Button>
            )}
            {fix ? (
              <Button kind="primary" lead={<Wrench size={12} strokeWidth={2.4} />} onClick={() => show("fix")}>
                {S.finishFix(agent)}
              </Button>
            ) : null}
          </>,
          "is-failed",
        );
      }
      case "merged":
        return row(
          <Check size={15} strokeWidth={2.6} />,
          S.finishMerged(pr!.number),
          S.finishMergedNote,
          <>
            <Button busy={busy === "keep"} disabled={busy !== null} onClick={() => void keep()}>
              {S.finishKeep}
            </Button>
            <Button
              kind="primary"
              lead={<Trash2 size={12} strokeWidth={2.4} />}
              busy={busy === "clean"}
              disabled={busy !== null}
              onClick={() => void cleanUp(false)}
            >
              {S.finishStepCleanUp}
            </Button>
          </>,
          "is-done",
        );
      case "unsaved":
        return row(
          <CircleAlert size={14} />,
          S.finishMerged(pr!.number),
          S.finishProblem({ kind: "unsaved" }),
          <>
            <Button disabled={busy !== null} onClick={() => show(null)}>
              {S.finishCancel}
            </Button>
            <Button kind="primary" busy={busy === "clean"} onClick={() => void cleanUp(true)}>
              {S.removeAnyway}
            </Button>
          </>,
        );
      case "log":
        return (
          <div
            className="s-finish-form"
            onKeyDown={(e) => {
              if (e.key !== "Escape") return;
              e.stopPropagation();
              show(null);
            }}
          >
            <div className="s-finish-field">
              <span>{S.finishLogOf(broken?.name ?? "")}</span>
              <pre
                className="s-finish-words is-mono is-log"
                tabIndex={0}
                aria-busy={!logReady}
                ref={logReady ? toEnd : null}
              >
                {logReady ? (log?.text ?? S.finishProblem({ kind: "noLog" })) : S.finishReadingLog}
              </pre>
            </div>
            <div className="s-finish-actions">
              <Button kind="quiet" onClick={() => show(null)} autoFocus>
                {S.back}
              </Button>
              <span className="s-finish-gap" />
              <Button icon={<ArrowUpRight size={12} strokeWidth={2.6} />} onClick={visit}>
                {S.finishViewPr}
              </Button>
              {session.acceptsReplies ? (
                <Button
                  kind="primary"
                  lead={<Wrench size={12} strokeWidth={2.4} />}
                  disabled={!logReady}
                  onClick={() => show("fix")}
                >
                  {S.finishFix(agent)}
                </Button>
              ) : null}
            </div>
          </div>
        );
      case "send":
      case "fix":
        return (
          <div className="s-finish-form">
            <div className="s-finish-field">
              <span>{S.finishSendTo(agent)}</span>
              <pre className="s-finish-words is-mono" tabIndex={0} aria-busy={!logReady}>
                {page === "send" || logReady ? handover : S.finishReadingLog}
              </pre>
            </div>
            <div className="s-finish-actions">
              <Button kind="quiet" disabled={busy !== null} onClick={() => show(null)}>
                {S.finishCancel}
              </Button>
              <span className="s-finish-gap" />
              <Button
                kind="primary"
                busy={busy === "send"}
                disabled={page === "fix" && !logReady}
                onClick={() => void send()}
                autoFocus
              >
                {S.finishSend}
              </Button>
            </div>
          </div>
        );
      case "committed":
        return row(<CircleCheck size={14} />, S.finishCommitted, name);
      case "allDone":
        return row(<Check size={15} strokeWidth={2.6} />, S.finishAllDone, name, undefined, "is-done");
      default:
        return null;
    }
  };

  const done = goodbye === "allDone" ? 4 : goodbye || committed ? 1 : view ? stepsDone(view, pr) : 0;
  const resting = goodbye || (view === "open" && !running);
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
                    {problem && page !== "send" && page !== "fix" ? (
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
                current={resting ? null : view === "push" ? 1 : done}
                failed={view === "failed"}
                cleanUp={made.current}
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
