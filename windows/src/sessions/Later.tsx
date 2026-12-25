// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Start a session later, and queue a prompt for when a turn ends (#512): the
// time picker on New session's last step, the Scheduled list in Sessions,
// the prompts waiting under a working session's reply box, and the prompts
// left unsent. The service keeps, starts and sends them (scheduled.rs);
// this only shows them and asks it. Kept in step with
// NotchSessionScheduleViews.swift on the Mac.

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { Check, Clock, Copy, CornerDownRight, ListEnd, Pencil, Play, RotateCw, Wrench, X } from "lucide-react";
import { type KeyboardEvent, type WheelEvent, useEffect, useRef, useState } from "react";
import { t, tf, useLocale } from "../i18n";
import { useAgents } from "../agents/store";
import { usePageLayer } from "../island/pageLayer";
import { bridge } from "../shared/bridge";
import { SPRING_DISCLOSURE } from "../shared/ui/motionKit";
import { countdown } from "./LimitResume";
import { problemText, projectColor, WAITING_TINT, LIMITED_TINT } from "./format";
import { ProviderMark } from "./glyphs";
import {
  accountReset,
  AFTER_RESET,
  asksFor,
  atFor,
  type Clock as ClockTime,
  firstPick,
  inSetup,
  type LaterDay,
  orderStarts,
  pickOf,
  promptLine,
  two,
  typed,
  unsent,
  wrap,
} from "./schedule";
import { preferredAccount } from "./Background";
import { resetText } from "./limits";
import { useSessions } from "./store";
import { type ClaudeAccount, PROVIDERS, type Provider, type QueuedPrompt, type ScheduledStart } from "./types";
import { useNow } from "./useNow";
import { SetupPanel, setupNote } from "./WorktreeSetup";

const QUICK_FADE = { duration: 0.12 };

/** What the picker hands back: when, and whether it was "when my limit resets". */
export interface LaterPick {
  at: number;
  limitReset: boolean;
}

type Choice = LaterDay | "reset";

/** Grows in on the island's disclosure spring; with reduced motion only fades. */
function useReveal() {
  const reduce = useReducedMotion();
  return {
    initial: reduce ? { opacity: 0 } : { height: 0, opacity: 0 },
    animate: reduce ? { opacity: 1 } : { height: "auto", opacity: 1 },
    exit: reduce ? { opacity: 0 } : { height: 0, opacity: 0 },
    transition: reduce ? QUICK_FADE : SPRING_DISCLOSURE,
  };
}

// MARK: Picker

/** One clock field: digits typed, arrows and the wheel step it, wrapping like a clock. */
function ClockField({
  value,
  size,
  label,
  onChange,
}: {
  value: number;
  size: number;
  label: string;
  onChange: (value: number) => void;
}) {
  const [text, setText] = useState<string | null>(null);
  const step = (by: number) => {
    setText(null);
    onChange(wrap(value + by, size));
  };
  return (
    <input
      className="s-later-field"
      inputMode="numeric"
      aria-label={label}
      title={label}
      value={text ?? two(value)}
      maxLength={2}
      onFocus={(e) => e.currentTarget.select()}
      onChange={(e) => {
        setText(e.target.value.replace(/\D/g, "").slice(0, 2));
        const read = typed(e.target.value, size);
        if (read !== null) onChange(read);
      }}
      onBlur={() => setText(null)}
      onKeyDown={(e: KeyboardEvent<HTMLInputElement>) => {
        if (e.key === "ArrowUp") {
          e.preventDefault();
          step(e.shiftKey && size === 60 ? 15 : 1);
        } else if (e.key === "ArrowDown") {
          e.preventDefault();
          step(e.shiftKey && size === 60 ? -15 : -1);
        }
      }}
      onWheel={(e: WheelEvent<HTMLInputElement>) => {
        if (document.activeElement !== e.currentTarget) return;
        step(e.deltaY < 0 ? 1 : -1);
      }}
    />
  );
}

/**
 * The picker that takes the footer's place on New session's last step:
 * today or tomorrow at a time, or when the agent's limit resets, and the
 * button that schedules it.
 */
export function LaterPicker({
  agent,
  accountId,
  confirm,
  busy = false,
  initial,
  onPick,
  onCancel,
}: {
  agent: Provider;
  accountId?: string | null;
  /** The button's words for a time: "Start at 14:30", or "Save" on Edit. */
  confirm: (time: string) => string;
  busy?: boolean;
  initial?: LaterPick;
  onPick: (pick: LaterPick) => void;
  onCancel: () => void;
}) {
  const locale = useLocale();
  const now = useNow();
  const agents = useAgents((s) => s.snapshot);
  const reset = accountReset(agent, accountId, agents, now);
  const [choice, setChoice] = useState<Choice>(() => {
    if (initial?.limitReset) return "reset";
    return initial ? pickOf(initial.at, now).day : firstPick(now).day;
  });
  const [clock, setClock] = useState<ClockTime>(() => (initial ? pickOf(initial.at, now) : firstPick(now)).clock);
  const [past, setPast] = useState(false);
  // The reset went away (the reading moved on): back to a time.
  const shown: Choice = choice === "reset" && reset === null ? "today" : choice;
  const at = shown === "reset" ? reset! + AFTER_RESET : atFor(shown, clock, now);
  const time = resetText(at, now, locale);
  const options: { id: Choice; label: string; title?: string }[] = [
    { id: "today", label: t("windows.sessions.laterToday") },
    { id: "tomorrow", label: t("windows.sessions.laterTomorrow") },
    ...(reset !== null
      ? [
          {
            id: "reset" as const,
            label: resetText(reset, now, locale),
            title: `${t("windows.sessions.laterLimitReset")}, ${resetText(reset, now, locale)}`,
          },
        ]
      : []),
  ];
  const pick = () => {
    if (busy) return;
    if (at <= Date.now() / 1000) {
      setPast(true);
      return;
    }
    onPick({ at, limitReset: shown === "reset" });
  };
  const days = useRef<HTMLDivElement>(null);
  return (
    <div
      className="s-later-picker"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.stopPropagation();
          onCancel();
        } else if (e.key === "Enter" && !(e.target instanceof HTMLButtonElement)) {
          e.preventDefault();
          pick();
        }
      }}
    >
      <button
        type="button"
        className="s-step-arrow"
        aria-label={t("windows.sessions.laterCancel")}
        title={t("windows.sessions.laterCancel")}
        onClick={onCancel}
      >
        <X size={13} strokeWidth={2.5} />
      </button>
      <div
        ref={days}
        className="s-run-modes s-later-days"
        role="radiogroup"
        aria-label={t("windows.sessions.startAt")}
        onKeyDown={(e) => {
          const at = options.findIndex((o) => o.id === shown);
          const by = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
          if (!by) return;
          e.preventDefault();
          const next = options[(at + by + options.length) % options.length]!;
          setChoice(next.id);
          setPast(false);
          days.current?.querySelectorAll<HTMLButtonElement>("button")[options.indexOf(next)]?.focus();
        }}
      >
        {options.map((option) => (
          <button
            key={option.id}
            type="button"
            role="radio"
            aria-checked={shown === option.id}
            tabIndex={shown === option.id ? 0 : -1}
            aria-label={option.title ?? option.label}
            title={option.title ?? option.label}
            className={`s-run-mode s-later-day${shown === option.id ? " is-selected" : ""}`}
            onClick={() => {
              setChoice(option.id);
              setPast(false);
            }}
          >
            {option.id === "reset" ? <RotateCw size={10} strokeWidth={2.5} aria-hidden /> : null}
            <span>{option.label}</span>
          </button>
        ))}
      </div>
      <AnimatePresence initial={false} mode="popLayout">
        {shown !== "reset" ? (
          <motion.span
            key="clock"
            className="s-later-clock"
            initial={{ opacity: 0, scale: 0.92 }}
            animate={{ opacity: 1, scale: 1 }}
            exit={{ opacity: 0, scale: 0.92 }}
            transition={SPRING_DISCLOSURE}
          >
            <ClockField
              value={clock.hour}
              size={24}
              label={t("windows.sessions.laterHour")}
              onChange={(hour) => {
                setClock({ ...clock, hour });
                setPast(false);
              }}
            />
            <span aria-hidden>:</span>
            <ClockField
              value={clock.minute}
              size={60}
              label={t("windows.sessions.laterMinute")}
              onChange={(minute) => {
                setClock({ ...clock, minute });
                setPast(false);
              }}
            />
          </motion.span>
        ) : null}
      </AnimatePresence>
      {past ? (
        <span key="past" className="s-new-message s-background-problem" role="alert">
          {t("windows.sessions.laterPast")}
        </span>
      ) : null}
      <button
        type="button"
        className={`s-new-start s-later-confirm${busy ? " is-starting" : ""}`}
        disabled={busy}
        aria-busy={busy}
        onClick={pick}
      >
        <span className="s-new-start-text">
          <Clock size={11} strokeWidth={2.5} aria-hidden />
          {confirm(time)}
        </span>
        <span className="s-new-spinner" aria-hidden />
      </button>
    </div>
  );
}

// MARK: Scheduled list

/** Scheduled starts and unsent prompts, above the running sessions. */
export function LaterSection() {
  useLocale();
  const starts = useSessions((s) => s.snapshot.scheduled);
  const queued = useSessions((s) => s.snapshot.queued);
  const left = unsent(queued);
  const listed = orderStarts(starts ?? []);
  const reveal = useReveal();
  return (
    <>
      <AnimatePresence initial={false}>
        {listed.length > 0 ? (
          <motion.section key="scheduled" className="s-later-section" {...reveal}>
            <div className="s-section-title s-later-title">
              {listed.every(inSetup) ? (
                <Wrench size={9} strokeWidth={3} aria-hidden />
              ) : (
                <Clock size={9} strokeWidth={3} aria-hidden />
              )}
              {listed.every(inSetup) ? t("windows.sessions.settingUpTitle") : t("windows.sessions.scheduledTitle")}
            </div>
            <AnimatePresence initial={false}>
              {listed.map((start) => (
                <motion.div key={start.id} className="s-later-item" {...reveal}>
                  <ScheduledRow start={start} />
                </motion.div>
              ))}
            </AnimatePresence>
          </motion.section>
        ) : null}
      </AnimatePresence>
      <AnimatePresence initial={false}>
        {left.length > 0 ? (
          <motion.section key="unsent" className="s-later-section" {...reveal}>
            <div className="s-section-title s-later-title">
              <CornerDownRight size={9} strokeWidth={3} aria-hidden />
              {t("windows.sessions.unsentTitle")}
            </div>
            <AnimatePresence initial={false}>
              {left.map((prompt) => (
                <motion.div key={prompt.id} className="s-later-item" {...reveal}>
                  <UnsentRow prompt={prompt} />
                </motion.div>
              ))}
            </AnimatePresence>
          </motion.section>
        ) : null}
      </AnimatePresence>
    </>
  );
}

const providerOf = (agent: string): Provider =>
  (PROVIDERS as readonly string[]).includes(agent) ? (agent as Provider) : "claude";

/** What a start's second line says, by state. */
export function startNote(start: ScheduledStart, now: number, locale: string): string {
  switch (start.state) {
    case "missed":
      return tf("windows.sessions.scheduledMissed", resetText(start.at, now, locale));
    case "failed":
      return tf("windows.sessions.scheduledFailed", problemText(start.reason) ?? "");
    case "settingUp":
    case "setupFailed":
      return setupNote(start);
    case "starting":
      return t("windows.sessions.scheduledStarting");
    case "waiting":
      return start.limitReset
        ? tf("windows.sessions.scheduledAtReset", tf("windows.sessions.scheduledIn", countdownText(start.at - now)))
        : tf("windows.sessions.scheduledIn", countdownText(start.at - now));
  }
}

/** Time left: the clock's countdown, as the continue card has it. */
const countdownText = (seconds: number) => countdown(seconds);

function ScheduledRow({ start }: { start: ScheduledStart }) {
  const locale = useLocale();
  const now = useNow();
  const [editing, setEditing] = useState(false);
  // Escape closes Edit before it reaches the island.
  usePageLayer(editing, () => setEditing(false));
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const reveal = useReveal();
  const agent = providerOf(start.request.agent);
  const color = projectColor(start.project);
  const setup = inSetup(start);
  const asks = asksFor(start);
  const tint = start.state === "missed" ? WAITING_TINT : asks ? LIMITED_TINT : undefined;
  const prompt = promptLine(start.request.prompt);
  const note = startNote(start, now, locale);
  // A setup shows how long it has run.
  const when =
    start.state === "settingUp"
      ? countdownText(Math.max(0, now - (start.setup?.began ?? now)))
      : setup
        ? ""
        : resetText(start.at, now, locale);

  const startNow = async () => {
    setBusy(true);
    setProblem(null);
    const failure = await bridge.sessions.scheduleStartNow(start.id);
    setBusy(false);
    if (failure && failure !== "missing") setProblem(problemText(failure));
  };

  return (
    <div
      className={`s-later-card${asks ? " is-asking" : ""}`}
      style={tint ? { boxShadow: `inset 0 0 0 1px color-mix(in srgb, ${tint} 55%, transparent)` } : undefined}
    >
      <div
        className="s-row s-later-row"
        aria-label={[prompt || t("windows.sessions.scheduledNoPrompt"), start.project, when, note]
          .filter(Boolean)
          .join(", ")}
      >
        <span className="s-later-face" aria-hidden>
          <ProviderMark provider={agent} size={agent === "claude" ? 17 : 15} />
          <span className="s-later-badge">
            {setup || start.setup ? <Wrench size={8} strokeWidth={3} /> : <Clock size={8} strokeWidth={3} />}
          </span>
        </span>
        <div className="s-row-text">
          <div className="s-row-line1">
            <span className={`s-row-name${prompt ? "" : " is-empty"}`}>
              {prompt || t("windows.sessions.scheduledNoPrompt")}
            </span>
            <span className="s-clock s-later-when" style={tint ? { color: tint } : undefined}>
              {when}
            </span>
          </div>
          <div className="s-row-line2">
            <span className="s-tag" style={{ color, background: `color-mix(in srgb, ${color} 16%, transparent)` }}>
              {start.project}
            </span>
            <AnimatePresence initial={false} mode="popLayout">
              <motion.span
                key={start.state}
                className="s-activity s-later-note"
                style={tint ? { color: tint } : undefined}
                initial={{ opacity: 0, y: -3 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0 }}
                transition={SPRING_DISCLOSURE}
                title={start.state === "missed" ? t("windows.sessions.scheduledMissedHelp") : note}
              >
                {note}
              </motion.span>
            </AnimatePresence>
          </div>
        </div>
        <span className="s-later-actions">
          {setup ? (
            // A failed one is answered under its output.
            asks ? null : (
              <button
                type="button"
                className="n-icon-button s-later-icon"
                aria-label={t("windows.sessions.laterCancel")}
                title={t("windows.sessions.laterCancel")}
                onClick={() => void bridge.sessions.scheduleCancel(start.id)}
              >
                <X size={12} />
              </button>
            )
          ) : asks ? (
            <>
              <button
                type="button"
                className="n-pill-button is-prominent s-later-pill"
                disabled={busy}
                onClick={() => void startNow()}
              >
                <Play size={9} fill="currentColor" aria-hidden />
                {t("windows.sessions.startNow")}
              </button>
              <button
                type="button"
                className="n-pill-button s-later-pill"
                disabled={busy}
                onClick={() => void bridge.sessions.scheduleCancel(start.id)}
              >
                {start.state === "missed" ? t("windows.sessions.scheduledSkip") : t("windows.sessions.laterCancel")}
              </button>
            </>
          ) : (
            <>
              <button
                type="button"
                className="n-icon-button s-later-icon"
                disabled={busy || start.state === "starting"}
                aria-label={t("windows.sessions.startNow")}
                title={t("windows.sessions.startNow")}
                onClick={() => void startNow()}
              >
                <Play size={11} fill="currentColor" />
              </button>
              <button
                type="button"
                className={`n-icon-button s-later-icon${editing ? " is-selected" : ""}`}
                disabled={start.state === "starting"}
                aria-label={t("windows.sessions.scheduledEdit")}
                aria-expanded={editing}
                title={t("windows.sessions.scheduledEdit")}
                onClick={() => setEditing(!editing)}
              >
                <Pencil size={11} />
              </button>
              <button
                type="button"
                className="n-icon-button s-later-icon"
                disabled={start.state === "starting"}
                aria-label={t("windows.sessions.laterCancel")}
                title={t("windows.sessions.laterCancel")}
                onClick={() => void bridge.sessions.scheduleCancel(start.id)}
              >
                <X size={12} />
              </button>
            </>
          )}
        </span>
      </div>
      <SetupPanel start={start} />
      {problem ? (
        <div className="s-error s-later-error" role="alert">
          {problem}
        </div>
      ) : null}
      <AnimatePresence initial={false}>
        {editing ? (
          <motion.div key="edit" className="s-later-edit-wrap" {...reveal}>
            <ScheduledEdit start={start} agent={agent} onDone={() => setEditing(false)} />
          </motion.div>
        ) : null}
      </AnimatePresence>
    </div>
  );
}

/** Edit: the first prompt and the time, saved together. */
function ScheduledEdit({ start, agent, onDone }: { start: ScheduledStart; agent: Provider; onDone: () => void }) {
  const [prompt, setPrompt] = useState(start.request.prompt);
  const [busy, setBusy] = useState(false);
  const [needsPrompt, setNeedsPrompt] = useState(false);
  const field = useRef<HTMLTextAreaElement>(null);
  useEffect(() => field.current?.focus(), []);
  // The start's own Claude account, so the limit reset offered is that account's, as on New session.
  const [accounts, setAccounts] = useState<ClaudeAccount[]>([]);
  useEffect(() => {
    if (agent !== "claude") return;
    void bridge.sessions.accounts().then((found) => setAccounts(found ?? []));
  }, [agent]);
  const accountId =
    agent === "claude" ? preferredAccount(accounts, start.request.configHome ?? "", undefined)?.id : null;
  return (
    <div className="s-later-edit">
      <textarea
        ref={field}
        className="s-step-prompt s-later-prompt"
        value={prompt}
        rows={2}
        maxLength={4000}
        aria-label={t("windows.sessions.firstPrompt")}
        placeholder={t("windows.sessions.firstPrompt")}
        onChange={(e) => {
          setPrompt(e.target.value);
          setNeedsPrompt(false);
        }}
        onKeyDown={(e) => {
          if (e.key === "Escape") {
            e.stopPropagation();
            onDone();
          }
        }}
      />
      {needsPrompt ? (
        <div className="s-error s-later-error" role="alert">
          {t("windows.sessions.backgroundNeedsPrompt")}
        </div>
      ) : null}
      <LaterPicker
        agent={agent}
        accountId={accountId}
        initial={{ at: start.at, limitReset: start.limitReset }}
        confirm={() => t("windows.sessions.scheduledSave")}
        busy={busy}
        onCancel={onDone}
        onPick={async (pick) => {
          // A background session needs words to start with, as New session says.
          if (start.request.background && !prompt.trim()) {
            setNeedsPrompt(true);
            return;
          }
          setBusy(true);
          const saved = await bridge.sessions.scheduleUpdate(start.id, pick.at, pick.limitReset, prompt);
          setBusy(false);
          if (saved !== false) onDone();
        }}
      />
    </div>
  );
}

/** A prompt whose session ended before it went: copy it, or let it go. */
function UnsentRow({ prompt }: { prompt: QueuedPrompt }) {
  useLocale();
  const [copied, setCopied] = useState(false);
  const agent = providerOf(prompt.provider);
  const color = projectColor(prompt.project);
  const line = promptLine(prompt.text);
  const why = prompt.reason === "ended" ? t("windows.sessions.unsentEnded") : t("windows.sessions.unsentFailed");
  useEffect(() => {
    if (!copied) return;
    const timer = setTimeout(() => setCopied(false), 1500);
    return () => clearTimeout(timer);
  }, [copied]);
  return (
    <div className="s-later-card">
      <div className="s-row s-later-row" aria-label={[line, prompt.project, why].join(", ")}>
        <span className="s-later-face" aria-hidden>
          <ProviderMark provider={agent} size={agent === "claude" ? 17 : 15} />
          <span className="s-later-badge">
            <CornerDownRight size={8} strokeWidth={3} />
          </span>
        </span>
        <div className="s-row-text">
          <div className="s-row-line1">
            <span className="s-row-name" title={prompt.text}>
              {line}
            </span>
          </div>
          <div className="s-row-line2">
            {prompt.project ? (
              <span className="s-tag" style={{ color, background: `color-mix(in srgb, ${color} 16%, transparent)` }}>
                {prompt.project}
              </span>
            ) : null}
            <span className="s-activity" title={why}>
              {why}
            </span>
          </div>
        </div>
        <span className="s-later-actions">
          <button
            type="button"
            className="n-icon-button s-later-icon"
            aria-label={copied ? t("windows.sessions.unsentCopied") : t("windows.sessions.unsentCopy")}
            title={copied ? t("windows.sessions.unsentCopied") : t("windows.sessions.unsentCopy")}
            onClick={() =>
              void navigator.clipboard
                ?.writeText(prompt.text)
                .then(() => setCopied(true))
                .catch(() => undefined)
            }
          >
            <AnimatePresence initial={false} mode="popLayout">
              <motion.span
                key={copied ? "copied" : "copy"}
                className="s-later-swap"
                initial={{ opacity: 0, scale: 0.6 }}
                animate={{ opacity: 1, scale: 1 }}
                exit={{ opacity: 0, scale: 0.6 }}
                transition={SPRING_DISCLOSURE}
              >
                {copied ? <Check size={12} /> : <Copy size={11} />}
              </motion.span>
            </AnimatePresence>
          </button>
          <button
            type="button"
            className="n-icon-button s-later-icon"
            aria-label={t("windows.sessions.queuedRemove")}
            title={t("windows.sessions.queuedRemove")}
            onClick={() => void bridge.sessions.queuedRemove(prompt.id)}
          >
            <X size={12} />
          </button>
        </span>
      </div>
    </div>
  );
}

// MARK: Queued on a session

/** The prompts waiting under a session's reply box, in the order they go. */
export function QueuedPrompts({ sessionId }: { sessionId: string }) {
  useLocale();
  const queued = useSessions((s) => s.snapshot.queued);
  const waiting = (queued ?? []).filter((p) => p.session === sessionId && p.state !== "unsent");
  const reveal = useReveal();
  return (
    <AnimatePresence initial={false}>
      {waiting.length > 0 ? (
        <motion.div key="queued" className="s-queued" {...reveal}>
          <div className="s-composer-hint s-queued-title">
            <ListEnd size={10} strokeWidth={2.5} aria-hidden />
            {t("windows.sessions.queuedTitle")}
          </div>
          <AnimatePresence initial={false}>
            {waiting.map((prompt, index) => (
              <motion.div key={prompt.id} className="s-queued-item" {...reveal}>
                <QueuedRow prompt={prompt} index={index} />
              </motion.div>
            ))}
          </AnimatePresence>
        </motion.div>
      ) : null}
    </AnimatePresence>
  );
}

function QueuedRow({ prompt, index }: { prompt: QueuedPrompt; index: number }) {
  const [text, setText] = useState<string | null>(null);
  // Escape drops the edit before it reaches the island.
  usePageLayer(text !== null, () => setText(null));
  const sending = prompt.state === "sending";
  const save = async () => {
    if (text === null) return;
    if (text.trim() && text.trim() !== prompt.text) await bridge.sessions.queuedEdit(prompt.id, text);
    setText(null);
  };
  return (
    <div className={`s-queued-row${sending ? " is-sending" : ""}`}>
      <span className="s-queued-index" aria-hidden>
        {index + 1}
      </span>
      {text !== null ? (
        <input
          autoFocus
          className="s-queued-field"
          value={text}
          maxLength={4000}
          aria-label={t("windows.sessions.scheduledEdit")}
          onChange={(e) => setText(e.target.value)}
          onBlur={() => void save()}
          onKeyDown={(e) => {
            if (e.key === "Enter" && !e.nativeEvent.isComposing) {
              e.preventDefault();
              void save();
            } else if (e.key === "Escape") {
              e.stopPropagation();
              setText(null);
            }
          }}
        />
      ) : (
        <span className="s-queued-text" title={prompt.text}>
          {sending ? t("windows.sessions.queuedSending") : promptLine(prompt.text)}
        </span>
      )}
      {sending ? null : (
        <>
          <button
            type="button"
            className="s-queued-button"
            aria-label={t("windows.sessions.scheduledEdit")}
            title={t("windows.sessions.scheduledEdit")}
            onMouseDown={(e) => text !== null && e.preventDefault()}
            onClick={() => (text === null ? setText(prompt.text) : void save())}
          >
            {text === null ? <Pencil size={10} /> : <Check size={11} />}
          </button>
          <button
            type="button"
            className="s-queued-button"
            aria-label={t("windows.sessions.queuedRemove")}
            title={t("windows.sessions.queuedRemove")}
            onClick={() => void bridge.sessions.queuedRemove(prompt.id)}
          >
            <X size={11} />
          </button>
        </>
      )}
    </div>
  );
}

/** Send when done, beside Send while the session works. */
export function SendWhenDoneButton({ onQueue, disabled }: { onQueue: () => void; disabled?: boolean }) {
  const label = t("windows.sessions.sendWhenDone");
  return (
    <motion.button
      type="button"
      className="s-send s-send-later"
      aria-label={`${label} (Alt+Enter)`}
      title={`${label} (Alt+Enter)`}
      disabled={disabled}
      initial={{ opacity: 0, scale: 0.6 }}
      animate={{ opacity: 1, scale: 1 }}
      exit={{ opacity: 0, scale: 0.6 }}
      transition={SPRING_DISCLOSURE}
      onClick={onQueue}
    >
      <ListEnd size={12} strokeWidth={2.5} />
    </motion.button>
  );
}
