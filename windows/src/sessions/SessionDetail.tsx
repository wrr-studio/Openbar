// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// One session's page (NotchClaudeSessionDetailView.swift; spec §4.4): who
// it is and what it does, what it asks, its recent tools, subagents and
// last reply, and a field that types a reply into its terminal.

import { TeamSection } from "./team/TeamSection";
import { teamOf } from "./team/team";
import { ModelLabel, shortModel } from "./progress/ModelLabel";
import { BranchChip } from "./SessionGroups";
import { ContextNote } from "./progress/ContextRing";
import { Checklist } from "./progress/TaskProgress";
import { CompactControl, StopButton, StopNote, StoppedMark, stopShows } from "./StopCompact";
import { characterOf } from "./clawd/costume";
import { useLocale, t, tf } from "../i18n";

import {
  ArrowUp,
  ChevronDown,
  ChevronRight,
  CircleCheck,
  CircleDashed,
  CircleX,
  Pencil,
  PanelRight,
  Settings,
  TriangleAlert,
  X,
} from "lucide-react";
import { useEffect, useRef, useState, type CSSProperties } from "react";
import { AnimatePresence, motion, useIsPresent, useReducedMotion } from "motion/react";
import { PermissionCard } from "./PermissionCard";
import { ContinueCard } from "./LimitResume";
import { QueuedPrompts, SendWhenDoneButton } from "./Later";
import { offersSendWhenDone } from "./schedule";
import { AutoAllowButton } from "./AutoAllowButton";
import { SessionAvatar, SubagentAvatar } from "./SessionAvatar";
import { Wardrobe } from "./clawd/Wardrobe";
import { useWinterOutfits } from "./clawd/Clawd";
import { resolvedCostume } from "./clawd/costume";
import { motionForPhase } from "./clawd/sprite";
import { ThinkingRow } from "./ThinkingRow";
import {
  clock,
  compactNumber,
  cost,
  displayName,
  phaseClock,
  projectColor,
  providerTint,
  totalTokens,
  sessionPhaseLabel,
  sessionTint,
} from "./format";
import { overReply, withoutLines } from "./sentence";
import { SessionSentence } from "./SentenceLine";
import { answerMarks, messageTime } from "./conversation";
import { RichText } from "./RichText";
import { CheckoutDiffPage, FinishStrip } from "./FinishStrip";
import { HandoffBlock, OpenMark, TurnDiffPage } from "./Handoff";
import { MessageImages } from "./MessageImages";
import { useNow } from "./useNow";
import { RunningSection } from "./Running";
import {
  AccountMark,
  OriginMark,
  BackgroundBar,
  BackgroundLogs,
  RemoteHostMark,
  MultiplexerMark,
  EditorMark,
  OrcaChatMark,
  multiplexerOf,
  WorktreeBar,
} from "./Background";
import { AutoMark, LetThroughList } from "./AutoMode";
import { QuietMark } from "./QuietMenu";
import { PhoneAnswerList } from "./PhoneAnswers";
import { ReplyPicture } from "./ReplyPicture";
import { S } from "./strings";
import { TurnPictures } from "./TurnPictures";
import { useSessions } from "./store";
import { setPrefs } from "../shared/prefs";
import { bridge } from "../shared/bridge";
import { IMAGE_LIMIT, imageDataUrl, imageFiles, isImagePasteShortcut, pastedImages } from "./paste";
import {
  CLAUDE_DESKTOP,
  codexServer,
  isWaiting,
  isWorking,
  PROVIDER_NAMES,
  type ReplyFailure,
  type Session,
} from "./types";
import { VoiceButton, VoiceProblem } from "./VoiceReply";
import { isContainer } from "./containers";
import { isWsl, wslTitle } from "./wsl";
import { isActive as voiceActive, showsMicrophone, useVoice, voiceWanted } from "./voice";

function storedNumber(key: string, fallback: number) {
  try {
    const value = localStorage.getItem(key);
    return value === null ? fallback : Number(value);
  } catch {
    return fallback;
  }
}

export function SessionDetail({ session, enlarged = false }: { session: Session; enlarged?: boolean }) {
  useLocale();
  useWinterOutfits();
  const reduceMotion = useReducedMotion();
  const [sidebarHidden, setSidebarHidden] = useState(() => storedNumber("sessions.sidebarHidden", 0) === 1);
  const [layoutHidden, setLayoutHidden] = useState(sidebarHidden);
  const [textSettling, setTextSettling] = useState(false);
  const showingLogs = useSessions((s) => s.logsFor === session.id);
  const sidebarFrame = useRef(0);
  useEffect(() => () => cancelAnimationFrame(sidebarFrame.current), []);
  const [textSize, setTextSize] = useState(() =>
    Math.min(24, Math.max(12, storedNumber("sessions.textSize", 15) || 15)),
  );
  const toggleSidebar = () => {
    const hiding = !layoutHidden;
    try {
      localStorage.setItem("sessions.sidebarHidden", hiding ? "1" : "0");
    } catch {
      /* Memory only. */
    }
    cancelAnimationFrame(sidebarFrame.current);
    setLayoutHidden(hiding);
    if (window.matchMedia?.("(prefers-reduced-motion: reduce)").matches) {
      setSidebarHidden(hiding);
      setTextSettling(false);
      return;
    }
    // Match macOS: reflow once under dimmed text, then slide the details
    // independently and restore the conversation's opacity.
    setTextSettling(true);
    sidebarFrame.current = requestAnimationFrame(() => {
      sidebarFrame.current = requestAnimationFrame(() => {
        setSidebarHidden(hiding);
        setTextSettling(false);
      });
    });
  };
  const resize = (step: number) =>
    setTextSize((size) => {
      const next = Math.min(24, Math.max(12, size + step));
      try {
        localStorage.setItem("sessions.textSize", String(next));
      } catch {
        /* Memory only. */
      }
      return next;
    });
  useEffect(() => {
    if (!enlarged) return;
    const key = (event: KeyboardEvent) => {
      if (!(event.ctrlKey || event.metaKey) || !["+", "=", "-"].includes(event.key)) return;
      event.preventDefault();
      resize(event.key === "-" ? -1 : 1);
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [enlarged]);
  const now = useNow();
  const custom = useSessions((s) => s.names[session.id]);
  const lookedAt = useSessions((s) => s.lookedAt[session.id]);
  const previews = useSessions((s) => s.snapshot.previews);
  const name = displayName(session, custom);
  const tint = sessionTint(session);
  const time = phaseClock(session, now);
  const color = projectColor(session.project);
  const renaming = useSessions((s) => s.renaming);
  const detached = useSessions((s) => s.detached);
  const wardrobe = useSessions((s) => s.wardrobe);
  const buddies = useSessions((s) => s.prefs.buddies);
  const kept = useSessions((s) => s.costumes[session.id]);
  // The turn whose changes are shown: another session or the next turn closes them.
  const turnKey = `${session.id}:${session.turnEndedAt ?? ""}`;
  const [diffFor, setDiffFor] = useState<string | null>(null);
  const diffing = diffFor === turnKey;
  const setDiffing = (on: boolean) => setDiffFor(on ? turnKey : null);
  // Everything uncommitted, opened from the strip (#618).
  const [checkoutFor, setCheckoutFor] = useState<string | null>(null);
  const onChanges = () => setCheckoutFor(turnKey);
  const character = characterOf(session.provider);

  // Escape closes the wardrobe before it reaches the island.
  useEffect(() => {
    if (!wardrobe) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.stopImmediatePropagation();
      useSessions.setState({ wardrobe: false });
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [wardrobe]);

  if (diffing && session.handoff?.diffs?.length) {
    return <TurnDiffPage handoff={session.handoff} onBack={() => setDiffing(false)} />;
  }
  if (checkoutFor === turnKey) {
    return <CheckoutDiffPage session={session} onBack={() => setCheckoutFor(null)} />;
  }
  if (wardrobe) {
    return (
      <Wardrobe
        sessionId={session.id}
        character={character}
        costume={resolvedCostume(session.id, kept, null, character)}
        name={name}
        project={session.project}
        motion={motionForPhase(session.phase)}
        since={session.phaseSince * 1000}
        onBack={() => useSessions.setState({ wardrobe: false })}
        onChange={(_, code) => useSessions.getState().setCostume(session.id, code)}
      />
    );
  }
  const open = () => useSessions.getState().openWindow(session);

  const meta = [
    // The chip beside the tag names the model (#215).
    shortModel(session) ? undefined : (session.modelName ?? session.model),
    totalTokens(session.tokens) > 0 ? compactNumber(totalTokens(session.tokens)) : undefined,
    session.cost > 0 ? cost(session.cost) : undefined,
    enlarged ? session.cwd : undefined,
  ].filter(Boolean);

  return (
    <div
      className={`s-detail-page${enlarged ? " is-large" : ""}`}
      style={{ "--chat-size": `${textSize}px`, "--agent-tint": providerTint(session.provider) } as CSSProperties}
    >
      <AnimatePresence initial={false}>
        {renaming ? (
          <motion.div
            key={session.id}
            className="s-rename-slot"
            initial={{ height: 0, opacity: 0, marginBottom: -8 }}
            animate={{ height: "auto", opacity: 1, marginBottom: 0 }}
            exit={{ height: 0, opacity: 0, marginBottom: -8 }}
            transition={{ duration: reduceMotion ? 0 : 0.24, ease: [0.22, 1, 0.36, 1] }}
          >
            <RenameField session={session} name={name} />
          </motion.div>
        ) : null}
      </AnimatePresence>
      {session.background ? (
        <BackgroundBar
          session={session}
          showingLogs={showingLogs}
          onLogs={(on) => useSessions.setState({ logsFor: on ? session.id : null })}
        />
      ) : null}
      <WorktreeBar session={session} />
      {showingLogs && session.background ? <BackgroundLogs session={session} /> : null}
      <div
        className={`s-scroll${enlarged ? " is-large" : ""}`}
        style={showingLogs && session.background ? { display: "none" } : undefined}
      >
        <div className="s-header">
          <button
            type="button"
            className="s-dress"
            disabled={!buddies}
            aria-label={t("notchClaudeSessions.dressUp")}
            title={t("notchClaudeSessions.dressUp")}
            onClick={() => useSessions.setState({ wardrobe: true })}
          >
            <SessionAvatar session={session} now={now} lookedAt={lookedAt} size="page" />
          </button>
          <div className="s-header-text">
            <div className="s-header-line1">
              <span className="s-phase" style={{ color: tint }}>
                {sessionPhaseLabel(session)}
                <OpenMark session={session} />
              </span>
              {time ? <span className="s-clock is-page">{time}</span> : null}
              {session.phase === "runningTool" && session.currentTool ? (
                <span className="s-tool">
                  {session.currentTool.summary
                    ? `${session.currentTool.name}: ${session.currentTool.summary}`
                    : session.currentTool.name}
                </span>
              ) : null}
              <StopNote session={session} />
              <StoppedMark session={session} />
            </div>
            <div className="s-row-line2">
              {session.remote ? <RemoteHostMark alias={session.remote} /> : null}
              {session.origin ? <OriginMark origin={session.origin} /> : null}
              {multiplexerOf(session) ? (
                <MultiplexerMark
                  name={multiplexerOf(session)!}
                  detached={detached !== null && detached.id === session.id && Date.now() / 1000 < detached.until}
                />
              ) : null}
              {session.host === "orcaChat" ? <OrcaChatMark agent={PROVIDER_NAMES[session.provider]} /> : null}
              {session.editor ? <EditorMark agent={PROVIDER_NAMES[session.provider]} editor={session.editor} /> : null}
              {session.accountLabel ? <AccountMark name={session.accountLabel} /> : null}
              {session.autoMode ? <AutoMark provider={session.provider} /> : null}
              <QuietMark session={session} />
              <span className="s-tag" style={{ color, background: `color-mix(in srgb, ${color} 16%, transparent)` }}>
                {session.project}
              </span>
              {/* The branch beside the project, as on the row (#233); whole while there's room. */}
              <BranchChip session={session} max={enlarged ? 60 : 32} />
              <ModelLabel session={session} />
              <span className="s-secondary">{meta.join(" · ")}</span>
            </div>
          </div>
          {enlarged ? (
            <div className="s-reading-controls">
              <button
                type="button"
                className="n-icon-button"
                aria-label={S.smallerText}
                title={S.smallerText}
                disabled={textSize <= 12}
                onClick={() => resize(-1)}
              >
                <span className="s-small-a">{t("windows.sessions.a")}</span>
              </button>
              <button
                type="button"
                className="n-icon-button"
                aria-label={S.largerText}
                title={S.largerText}
                disabled={textSize >= 24}
                onClick={() => resize(1)}
              >
                {t("windows.sessions.a")}
              </button>
              <button
                type="button"
                className="n-icon-button"
                aria-label={sidebarHidden ? S.showDetails : S.hideDetails}
                title={sidebarHidden ? S.showDetails : S.hideDetails}
                aria-expanded={!sidebarHidden}
                onClick={toggleSidebar}
              >
                <PanelRight size={14} />
              </button>
            </div>
          ) : null}
        </div>

        {codexServer(session) &&
        (!isWaiting(session.phase) || !session.permission || session.permission.questions.length > 0) ? (
          <AutoAllowButton session={session} activeOnly />
        ) : null}
        {isWaiting(session.phase) ? <PermissionCard session={session} onOpen={() => void open()} /> : null}
        <ContinueCard session={session} />

        <div
          className={
            enlarged
              ? `s-large-body${sidebarHidden ? " is-folded" : ""}${layoutHidden ? " is-layout-folded" : ""}${textSettling ? " is-text-settling" : ""}`
              : "s-detail-body"
          }
        >
          {enlarged ? (
            <Conversation
              session={session}
              previews={previews}
              enlarged
              layoutKey={`${layoutHidden}:${textSize}`}
              onDiff={() => setDiffing(true)}
              onChanges={onChanges}
            />
          ) : null}
          <div className={enlarged ? "s-sidebar-layer" : "s-details-wrapper"}>
            {enlarged ? (
              <button
                type="button"
                className="s-sidebar-handle"
                onClick={toggleSidebar}
                aria-label={sidebarHidden ? S.showDetails : S.hideDetails}
                aria-expanded={!sidebarHidden}
              >
                <ChevronRight size={10} />
              </button>
            ) : null}
            <aside
              className={enlarged ? "s-details-sidebar" : "s-details-inline"}
              aria-hidden={enlarged && sidebarHidden}
              inert={enlarged && sidebarHidden}
              aria-label={S.details}
            >
              {session.title && previews ? (
                <div className="s-title">
                  <MessageImages
                    text={session.title}
                    sessionId={session.id}
                    images={
                      /\[Image\s*#\d+\]/i.test(session.title)
                        ? session.chat.find(
                            (m) =>
                              m.role === "user" &&
                              m.images?.length &&
                              (m.text.startsWith(session.title!) ||
                                (!m.text.trim() && /^\s*\[Image\s*#\d+\]\s*$/i.test(session.title!))),
                          )?.images
                        : undefined
                    }
                  />
                </div>
              ) : null}

              <ContextNote session={session} />
              {/* Compact beside how full the context is (#309). */}
              <CompactControl session={session} />

              {teamOf(session) ? (
                <TeamSection session={session} now={now} />
              ) : session.tasks?.items?.length ? (
                <Checklist session={session} />
              ) : session.tasks && session.tasks.total > 0 ? (
                <div className="s-tasks">
                  <div>
                    <span className="s-tasks-count">{S.tasks(session.tasks.done, session.tasks.total)}</span>
                    {session.tasks.current ? <span className="s-secondary"> {session.tasks.current}</span> : null}
                  </div>
                  <div className="s-progress">
                    <div style={{ width: `max(4px, ${(session.tasks.done / session.tasks.total) * 100}%)` }} />
                  </div>
                </div>
              ) : null}

              <RunningSection session={session} now={now} />
              {enlarged ? (
                <HandoffBlock key={`${session.id}:${session.turnEndedAt ?? ""}`} session={session} whole />
              ) : null}
              {session.timeline.length > 0 ? (
                <Recent key={`${session.id}:tools`} session={session} enlarged={enlarged} />
              ) : null}
              {session.subagents.length > 0 ? (
                <Subagents key={`${session.id}:agents`} session={session} now={now} enlarged={enlarged} />
              ) : null}
              {session.letThrough?.length ? (
                <LetThroughList key={`${session.id}:let`} session={session} enlarged={enlarged} />
              ) : null}
              {session.phoneAnswers?.length ? <PhoneAnswerList key={`${session.id}:phone`} session={session} /> : null}
            </aside>
          </div>

          {!enlarged && previews ? <PageSentence session={session} /> : null}
          {!enlarged ? (
            <HandoffBlock
              key={`${session.id}:${session.turnEndedAt ?? ""}`}
              session={session}
              onDiff={() => setDiffing(true)}
            />
          ) : null}
          {!enlarged ? <TurnPictures key={`${session.id}:pictures`} session={session} /> : null}
          {!enlarged ? <FinishStrip key={session.id} session={session} onChanges={onChanges} /> : null}
          {!enlarged ? (
            previews ? (
              // A reply that is the sentence above whole isn't said twice.
              session.lastText && !session.sentence?.whole ? (
                <div className="s-section">
                  <div className="s-section-title">{S.lastReply}</div>
                  <div className="s-last-reply">
                    <RichText text={withoutLines(session.lastText, session.sentence?.lines)} />
                  </div>
                </div>
              ) : null
            ) : (
              <Conversation session={session} previews={false} />
            )
          ) : null}
        </div>
      </div>

      {!enlarged && isWorking(session.phase) ? <ThinkingRow session={session} size={13} now={now} /> : null}
      <ReplyField session={session} enlarged={enlarged} />
    </div>
  );
}

function Conversation({
  session,
  previews,
  enlarged = false,
  layoutKey,
  onDiff,
  onChanges,
}: {
  session: Session;
  previews: boolean;
  enlarged?: boolean;
  layoutKey?: string;
  onDiff?: () => void;
  onChanges?: () => void;
}) {
  useLocale();
  const marks = answerMarks(session.chat);
  // The turn's handoff sits above its answer, the last one (#404).
  const lastAnswer = session.chat.findLast((m) => marks.answers.has(m.id))?.id;
  const now = useNow();
  const [enabling, setEnabling] = useState(false);
  const [failed, setFailed] = useState(false);
  const section = useRef<HTMLDivElement>(null);
  const following = useRef(true);
  const last = session.chat.at(-1);
  // A waiting ask's card sits above the conversation in the compact page and
  // keeps itself in sight; following the conversation down would push its
  // buttons out of the island.
  const asking = !enlarged && isWaiting(session.phase);
  const asked = useRef(false);
  useEffect(() => {
    const scroll = enlarged ? section.current : section.current?.closest(".s-scroll");
    if (!scroll) return;
    const track = () => {
      following.current = scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight < 60;
    };
    scroll.addEventListener("scroll", track);
    return () => scroll.removeEventListener("scroll", track);
  }, [enlarged]);
  useEffect(() => {
    following.current = true;
  }, [session.id, previews]);
  useEffect(() => {
    if (asking) {
      asked.current = true;
      return;
    }
    // Answered: the page follows the conversation again.
    if (asked.current) {
      asked.current = false;
      following.current = true;
    }
    const scroll = enlarged ? section.current : section.current?.closest(".s-scroll");
    if (scroll && following.current) scroll.scrollTop = scroll.scrollHeight;
  }, [session.id, previews, last?.id, last?.text, enlarged, session.phase, layoutKey, asking]);

  const enable = async () => {
    setEnabling(true);
    setFailed(false);
    try {
      await setPrefs({ sessions: { previews: true } });
    } catch {
      setFailed(true);
    } finally {
      setEnabling(false);
    }
  };
  return (
    <div className={`s-section s-conversation${enlarged ? " is-large" : ""}`} ref={section}>
      {!previews ? (
        <>
          {enlarged ? <HandoffBlock key={`${session.id}:${session.turnEndedAt ?? ""}`} session={session} /> : null}
          {enlarged ? <FinishStrip key={session.id} session={session} onChanges={onChanges} /> : null}
          <div className="s-tertiary">{S.previewsOffFor(session.provider)}</div>
          <button type="button" className="s-enable-previews" disabled={enabling} onClick={() => void enable()}>
            {S.enablePreviews}
          </button>
          {failed ? <div className="s-error">{S.previewsFailed}</div> : null}
        </>
      ) : session.chat.length ? (
        <div className="s-messages" role="log" aria-label={S.conversation}>
          {session.chat.map((message) => (
            <div
              key={message.id}
              className={`s-message is-${message.role}${marks.answers.has(message.id) ? " is-answer" : ""}${marks.onTheWay.has(message.id) ? " is-on-the-way" : ""}`}
            >
              {enlarged && message.id === lastAnswer ? (
                <>
                  {overReply(session) ? <PageSentence session={session} /> : null}
                  <HandoffBlock key={`${session.id}:${session.turnEndedAt ?? ""}`} session={session} onDiff={onDiff} />
                  <TurnPictures key={`${session.id}:pictures`} session={session} />
                  <FinishStrip key={session.id} session={session} onChanges={onChanges} />
                </>
              ) : null}
              {marks.answers.has(message.id) ? (
                <div className="s-answer-rule">
                  <span>{S.answer}</span>
                  <time dateTime={new Date(message.at * 1000).toISOString()}>{messageTime(message.at)}</time>
                  <i />
                </div>
              ) : null}
              {message.role === "user" ? (
                <>
                  <div className="s-message-text">
                    <MessageImages text={message.text} images={message.images} sessionId={session.id} />
                  </div>
                  <time className="s-message-time">{messageTime(message.at)}</time>
                </>
              ) : (
                <RichText
                  text={
                    message.id === lastAnswer && overReply(session)
                      ? withoutLines(message.text, session.sentence?.lines)
                      : message.text
                  }
                />
              )}
            </div>
          ))}
          {/* A turn that ended on no words of its own has its steps last (#618). */}
          {enlarged && lastAnswer === undefined ? (
            <>
              <TurnPictures key={`${session.id}:pictures`} session={session} />
              <FinishStrip key={session.id} session={session} onChanges={onChanges} />
            </>
          ) : null}
        </div>
      ) : session.lastText ? (
        <div className="s-message is-assistant is-answer">
          {enlarged ? (
            <>
              {overReply(session) ? <PageSentence session={session} /> : null}
              <HandoffBlock key={`${session.id}:${session.turnEndedAt ?? ""}`} session={session} onDiff={onDiff} />
              <TurnPictures key={`${session.id}:pictures`} session={session} />
              <FinishStrip key={session.id} session={session} onChanges={onChanges} />
            </>
          ) : null}
          <div className="s-answer-rule">
            <span>{S.answer}</span>
            <i />
          </div>
          <RichText
            text={overReply(session) ? withoutLines(session.lastText, session.sentence?.lines) : session.lastText}
          />
        </div>
      ) : (
        <>
          {enlarged ? <FinishStrip key={session.id} session={session} onChanges={onChanges} /> : null}
          <div className="s-tertiary">{S.noMessages}</div>
        </>
      )}
      {enlarged && previews && isWorking(session.phase) ? <ThinkingRow session={session} size={15} now={now} /> : null}
    </div>
  );
}

/** What the turn did and wants (#658), above its handoff and the reply; the handoff's chips have the figures. */
function PageSentence({ session }: { session: Session }) {
  if (!session.sentence) return null;
  return <SessionSentence session={session} facts={false} className="s-page-sentence" />;
}

/** Takes its own space above the session; an empty name restores its original name. */
function RenameField({ session, name }: { session: Session; name: string }) {
  useLocale();
  const isPresent = useIsPresent();
  const finished = useRef(false);
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!isPresent) return;
    finished.current = false;
    input.current?.focus();
  }, [isPresent]);
  const [draft, setDraft] = useState(() => useSessions.getState().names[session.id] ?? "");
  const finish = (save: boolean) => {
    if (finished.current) return;
    finished.current = true;
    if (save) useSessions.getState().rename(session.id, draft);
    useSessions.setState({ renaming: false });
  };
  return (
    <label className="s-rename-editor" inert={!isPresent}>
      <Pencil size={14} aria-hidden="true" />
      <span className="s-rename-content">
        <span className="s-rename-label">{S.renamePlaceholder}</span>
        <input
          className="s-rename"
          ref={input}
          autoFocus
          aria-label={S.renamePlaceholder}
          value={draft}
          maxLength={60}
          placeholder={session.name || name || S.renamePlaceholder}
          onChange={(e) => setDraft(e.target.value)}
          onBlur={() => finish(true)}
          onKeyDown={(e) => {
            if (e.nativeEvent.isComposing) return;
            if (e.key === "Enter") {
              e.preventDefault();
              finish(true);
            } else if (e.key === "Escape") {
              e.stopPropagation();
              finish(false);
            }
          }}
        />
      </span>
    </label>
  );
}

function Recent({ session, enlarged = false }: { session: Session; enlarged?: boolean }) {
  useLocale();
  const [all, setAll] = useState(false);
  const strip = useRef<HTMLDivElement>(null);
  const newest = session.timeline.at(-1)?.id;
  useEffect(() => {
    strip.current?.scrollTo({ left: strip.current.scrollWidth, behavior: "smooth" });
  }, [newest]);
  if (enlarged) {
    const tools = [...session.timeline].reverse();
    return (
      <div className="s-section">
        <div className="s-section-title">{S.recentTools}</div>
        {tools.slice(0, all ? tools.length : 4).map((tool) => {
          const Icon = tool.finished === undefined ? CircleDashed : tool.failed ? CircleX : CircleCheck;
          return (
            <div key={tool.id} className="s-sidebar-tool">
              <Icon
                size={10}
                style={{
                  color:
                    tool.finished === undefined
                      ? providerTint(session.provider)
                      : tool.failed
                        ? "#ff453a"
                        : "rgba(255,255,255,.4)",
                }}
              />
              <strong>{tool.name}</strong>
              <span className="s-sidebar-command" title={tool.summary}>
                {tool.summary}
              </span>
              {tool.finished !== undefined ? <time>{clock(tool.finished - tool.started)}</time> : null}
            </div>
          );
        })}
        {tools.length > 4 ? (
          <button type="button" className="s-fold-list" onClick={() => setAll(!all)} aria-expanded={all}>
            <ChevronDown size={10} className={all ? "is-open" : ""} />
            {all ? S.showLess : S.showAll(tools.length)}
          </button>
        ) : null}
      </div>
    );
  }
  return (
    <div className="s-section">
      <div className="s-section-title">{S.recentTools}</div>
      <div className="s-chips" ref={strip}>
        {session.timeline.map((tool) => {
          const running = tool.finished === undefined;
          const Icon = running ? CircleDashed : tool.failed ? CircleX : CircleCheck;
          return (
            <span key={tool.id} className={`s-tool-chip${running ? " is-running" : ""}`}>
              <Icon
                size={9}
                strokeWidth={3}
                style={{ color: running ? "#D97857" : tool.failed ? "#ff453a" : "rgba(255,255,255,0.45)" }}
              />
              <span className={tool.summary ? "is-mono" : undefined}>
                {tool.name}
                {tool.summary ? ` ${tool.summary}` : ""}
              </span>
            </span>
          );
        })}
      </div>
    </div>
  );
}

function Subagents({ session, now, enlarged = false }: { session: Session; now: number; enlarged?: boolean }) {
  useLocale();
  const [expanded, setExpanded] = useState(false);
  const running = session.subagents.filter((a) => a.finished === undefined).sort((a, b) => a.started - b.started);
  const done = session.subagents
    .filter((a) => a.finished !== undefined)
    .sort((a, b) => (b.finished ?? 0) - (a.finished ?? 0));
  const all = [...running, ...done];
  const shown = all.slice(0, enlarged && expanded ? all.length : 4);
  return (
    <div className="s-section">
      <div className="s-section-title">{S.subagents}</div>
      {shown.map((a) => (
        <div key={a.id} className="s-subagent">
          <SubagentAvatar session={session} agent={a} />
          <span className="s-subagent-type" style={{ opacity: a.finished === undefined ? 1 : 0.5 }}>
            {a.type}
          </span>
          {a.description ? <span className="s-secondary s-subagent-description">{a.description}</span> : null}
          <span className="s-clock is-small">{clock((a.finished ?? now) - a.started)}</span>
        </div>
      ))}
      {all.length > 4 ? (
        enlarged ? (
          <button type="button" className="s-fold-list" onClick={() => setExpanded(!expanded)} aria-expanded={expanded}>
            <ChevronDown size={10} className={expanded ? "is-open" : ""} />
            {expanded ? S.showLess : S.showAll(all.length)}
          </button>
        ) : (
          <div className="s-tertiary">{S.moreSubagents(all.length - 4)}</div>
        )
      ) : null}
    </div>
  );
}

function unavailable(session: Session): string | null {
  if (session.ended !== undefined) return t("windows.sessions.endedReply");
  if (isWaiting(session.phase)) return S.replyWhileWaiting;
  if (session.waitingFor) return S.replyWhileDialog;
  if (session.background?.ended) return S.replyEnded;
  if (!session.acceptsReplies) {
    // Their own windows take a reply only there, as on the Mac (#247).
    if (session.provider === "cursor" || session.provider === "antigravity") return S.replyIn(session.provider);
    // Cline's extension takes a reply only in its own panel (#241).
    if (session.editor) return S.replyIn(session.provider);
    // The Claude app has no terminal to type into (#246).
    if (session.origin) return tf("windows.sessions.replyInAgent", CLAUDE_DESKTOP);
    if (session.remote && isWsl(session.remote)) {
      // An editor by its name; else it has no terminal at all.
      const editor = session.hostName !== wslTitle(session.remote) ? session.hostName : undefined;
      return editor ? S.wslReplyIn(editor) : S.replyUnavailable;
    }
    if (session.remote) return isContainer(session.remote) ? S.containerReplyNeedsTmux : S.replyNeedsTmux;
    // A JetBrains IDE takes replies through its bridge plugin (#329).
    if (session.host === "jetbrains") return S.replyJetBrainsBridge;
    // A Warp that names no tab is reached through tmux or zellij (#325).
    if (session.host === "app" && session.hostName === "Warp") return S.replyWarpMultiplexer;
    return session.hostName ? S.replyUnavailableIn(session.hostName) : S.replyUnavailable;
  }
  return null;
}

/** A host can't open this PC's files, so its sessions take text only; a WSL distribution can (#657). */
const textOnly = (session: Session) => !!session.remote && !isWsl(session.remote);

function ReplyField({ session, enlarged = false }: { session: Session; enlarged?: boolean }) {
  useLocale();
  const draft = useSessions((s) => s.drafts[session.id] ?? "");
  const images = useSessions((s) => s.attachments[session.id]);
  const [failure, setFailure] = useState<ReplyFailure | null>(null);
  const [pasteFailure, setPasteFailure] = useState<string | null>(null);
  const [pasting, setPasting] = useState(false);
  const pastingNow = useRef(false);
  const [sending, setSending] = useState(false);
  const reason = unavailable(session);
  const voiceOn = useSessions((s) => voiceWanted(s.prefs));
  const mic = showsMicrophone(session, voiceOn);
  const recording = useVoice((s) => s.machine.sessionId === session.id && voiceActive(s.machine));
  const listening = useVoice((s) => s.machine.sessionId === session.id && s.machine.phase.kind === "recording");
  const placeholder = recording
    ? t("windows.sessions.voiceListening")
    : (reason ?? S.replyPlaceholderFor(session.provider));
  const sendable = !reason && !sending && !pasting && !recording && (draft.trim().length > 0 || !!images?.length);
  // Stop stands where Send was while the session works and nothing is written (#309).
  const stopping = stopShows(session) && !sending && !pasting && !recording && !draft && !images?.length;
  // Send when done waits for the turn to end (#512).
  const queueable =
    !reason &&
    !sending &&
    !pasting &&
    !recording &&
    offersSendWhenDone(session.phase, draft.trim().length > 0, !!images?.length);
  const [stopFailed, setStopFailed] = useState(false);

  const paste = async (files?: File[]) => {
    if (reason || sending || pastingNow.current) return;
    const room = IMAGE_LIMIT - (useSessions.getState().attachments[session.id]?.length ?? 0);
    if (room <= 0) {
      setPasteFailure(t("windows.sessions.upTo5ImagesPerMessage"));
      return;
    }
    pastingNow.current = true;
    setPasting(true);
    setPasteFailure(null);
    try {
      const attached = files
        ? await Promise.all(
            files.slice(0, room).map(async (file) => {
              const image = await bridge.sessions.attachImage(await imageDataUrl(file));
              if (!image) throw new Error(t("windows.sessions.cannotAttachImage"));
              return image;
            }),
          )
        : ((await bridge.sessions.clipboardImages()) ?? []).slice(0, room);
      if (!attached.length) {
        setPasteFailure(t("windows.sessions.noImageOnClipboard"));
        return;
      }
      useSessions.getState().addAttachments(session.id, attached);
    } catch (error) {
      setPasteFailure(error instanceof Error ? error.message : String(error));
    } finally {
      pastingNow.current = false;
      setPasting(false);
    }
  };

  const send = async () => {
    if (!sendable || pastingNow.current) return;
    setSending(true);
    try {
      setFailure(
        await useSessions.getState().reply(
          session,
          draft,
          (images ?? []).map((image) => image.path),
        ),
      );
    } catch {
      setFailure("unreachable");
    } finally {
      setSending(false);
    }
  };

  const queue = async () => {
    if (!queueable) return;
    setSending(true);
    try {
      const id = await bridge.sessions.queuePrompt(session.id, draft);
      if (id === null) setFailure("unreachable");
      else {
        setFailure(null);
        useSessions.getState().setDraft(session.id, "");
      }
    } finally {
      setSending(false);
    }
  };

  return (
    <div
      className="s-reply"
      onPaste={(event) => {
        const pasted = pastedImages(event.clipboardData);
        // Plain text keeps the input's normal Ctrl+V behavior.
        if (!pasted || textOnly(session)) return;
        event.preventDefault();
        void paste(pasted === "clipboard" ? undefined : pasted);
      }}
      onKeyDown={(event) => {
        if (!isImagePasteShortcut(event.nativeEvent) || textOnly(session)) return;
        event.preventDefault();
        event.stopPropagation();
        void paste();
      }}
      onDragOver={(event) => {
        if (textOnly(session)) return;
        if (Array.from(event.dataTransfer.items).some((item) => item.type.startsWith("image/"))) event.preventDefault();
      }}
      onDrop={(event) => {
        const files = imageFiles(event.dataTransfer);
        if (!files.length || textOnly(session)) return;
        event.preventDefault();
        void paste(files);
      }}
    >
      {images?.length ? (
        <div className="s-reply-images" aria-label={t("windows.sessions.attachedImages")}>
          {images.map((image, index) => (
            // By place: a picture drawn on has a new path, and its large view is still closing.
            <div className="s-reply-image" key={index}>
              <ReplyPicture sessionId={session.id} image={image} index={index} disabled={sending} />
              <button
                type="button"
                disabled={sending}
                aria-label={`${S.removeImage} ${index + 1}`}
                title={S.removeImage}
                onClick={() => useSessions.getState().removeAttachment(session.id, image.path)}
              >
                <X size={12} />
              </button>
            </div>
          ))}
        </div>
      ) : null}
      <div
        className={`s-reply-row${mic ? " has-mic" : ""}${listening ? " is-listening" : ""}${queueable ? " has-later" : ""}`}
      >
        {enlarged ? (
          <textarea
            className="s-reply-field s-composer"
            title={S.pasteImages}
            aria-label={S.replyPlaceholderFor(session.provider)}
            value={draft}
            disabled={!!reason || sending || recording}
            maxLength={4000}
            placeholder={placeholder}
            onChange={(e) => {
              setFailure(null);
              useSessions.getState().setDraft(session.id, e.target.value);
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter" && e.altKey && queueable && !e.nativeEvent.isComposing) {
                e.preventDefault();
                void queue();
              } else if (e.key === "Enter" && (e.ctrlKey || e.metaKey) && !e.nativeEvent.isComposing) {
                e.preventDefault();
                void send();
              }
            }}
          />
        ) : (
          <input
            className="s-reply-field"
            title={S.pasteImages}
            aria-label={S.replyPlaceholderFor(session.provider)}
            value={draft}
            disabled={!!reason || sending || recording}
            maxLength={4000}
            placeholder={placeholder}
            onChange={(e) => {
              setFailure(null);
              useSessions.getState().setDraft(session.id, e.target.value);
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter" && !e.nativeEvent.isComposing) {
                e.preventDefault();
                // Alt+Enter waits for the turn only where Send when done is offered; elsewhere it sends.
                void (e.altKey && queueable ? queue() : send());
              }
            }}
          />
        )}
        {mic ? <VoiceButton session={session} disabled={!!reason || sending} large={enlarged} /> : null}
        <AnimatePresence initial={false}>
          {queueable ? <SendWhenDoneButton key="later" onQueue={() => void queue()} /> : null}
        </AnimatePresence>
        {stopping ? (
          // While it works and nothing is written, Send makes way for Stop (#309).
          <StopButton session={session} large={enlarged} onFailed={setStopFailed} />
        ) : (
          <button
            type="button"
            className={`s-send${sendable ? " is-ready" : ""}`}
            aria-label={S.send}
            disabled={!sendable}
            onClick={() => void send()}
          >
            <ArrowUp size={13} strokeWidth={3} />
          </button>
        )}
      </div>
      <QueuedPrompts sessionId={session.id} />
      {stopFailed && stopping ? (
        <div className="s-error" role="status">
          <TriangleAlert size={10} />
          {S.stopFailed}
        </div>
      ) : null}
      {enlarged ? <div className="s-composer-hint">{S.sendShortcut}</div> : null}
      {pasting ? (
        <div className="s-composer-hint" role="status">
          {t("windows.sessions.addingImage")}
        </div>
      ) : null}
      {pasteFailure ? (
        <div className="s-error" role="status">
          {pasteFailure}
        </div>
      ) : null}
      {failure ? (
        <div className="s-error">
          <TriangleAlert size={10} />
          {S.replyFailure(failure, session.hostName)}
        </div>
      ) : null}
      {failure === "noBridge" ? (
        <button type="button" className="s-bridge-link" onClick={() => void bridge.sessions.openBridgeSettings()}>
          <Settings size={10} />
          {S.openBridgeSettings}
        </button>
      ) : null}
      <VoiceProblem session={session} />
      {session.host === "jetbrains" && reason === S.replyJetBrainsBridge ? (
        <button type="button" className="s-bridge-link" onClick={() => void bridge.sessions.openBridgeSettings()}>
          <Settings size={10} />
          {S.openBridgeSettings}
        </button>
      ) : null}
    </div>
  );
}
