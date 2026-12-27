// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The Sessions page: one row per running Claude Code session, the ones
// waiting on the person first (NotchClaudeSessionsView.swift; spec §4.3).

import { OpenMark } from "./Handoff";
import { ModelLabel } from "./progress/ModelLabel";
import { ContextRing } from "./progress/ContextRing";
import { RowBar, TaskCount } from "./progress/TaskProgress";
import { useLocale } from "../i18n";

import { Check, ChevronRight, X } from "lucide-react";
import { AgentFace } from "../shared/ui/AgentFace";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import type { CSSProperties, ReactNode } from "react";
import { Collapse } from "../shared/ui/motionKit";
import { BranchChip, GroupHeader } from "./SessionGroups";
import { branchLabel, groupSessions } from "./groups";
import { EmptyState } from "../island/views/Controls";
import { SessionAvatar } from "./SessionAvatar";
import {
  activityText,
  displayName,
  dozing,
  phaseClock,
  projectColor,
  providerTint,
  sessionPhaseLabel,
  sessionTint,
} from "./format";
import { asksYou, sentenceText } from "./sentence";
import { SessionSentence } from "./SentenceLine";
import { useNow } from "./useNow";
import {
  AccountMark,
  BackgroundMark,
  EditorMark,
  OrcaChatMark,
  OriginMark,
  RemoteHostMark,
  MultiplexerMark,
  multiplexerOf,
} from "./Background";
import { AutoMark } from "./AutoMode";
import { HiddenFooter, QuietButton, QuietMark, quietEntries } from "./QuietMenu";
import { RunningMark } from "./Running";
import { useMenu } from "../shared/ui/Menu";
import { isQuiet } from "./quiet";
import { S } from "./strings";
import { useSessions } from "./store";
import { isWaiting, PROVIDER_NAMES, type Session } from "./types";
import { presentedSnapshot } from "./presentation";
import { useAgents } from "../agents/store";
import { limitReset, resetText } from "./limits";
import { ContinueMark } from "./LimitResume";
import { PermissionQueue } from "./PermissionQueue";
import { outsideQueue, permissionQueue } from "./queue";
import { useSettled } from "./useSettled";
import { TeamRows } from "./team/TeamRows";
import { teamActivity } from "./team/team";
import { placeExternal, useExternal } from "./external";
import { ExternalRows } from "./ExternalRows";
import { LaterSection } from "./Later";
import { unsent } from "./schedule";

/** waitingPermission 0 · waitingInput 1 · working 2 · limited 3 · background 4 · finished 5 · idle 6 (§3.6). */
const RANK: Record<Session["phase"], number> = {
  waitingPermission: 0,
  waitingInput: 1,
  generating: 2,
  runningTool: 2,
  limited: 3,
  background: 4,
  finished: 5,
  idle: 6,
};

export function orderSessions(sessions: Session[]): Session[] {
  return [...sessions].sort((a, b) => {
    const ra = RANK[a.phase];
    const rb = RANK[b.phase];
    if (ra !== rb) return ra - rb;
    let d = 0;
    if (ra <= 1) d = a.phaseSince - b.phaseSince;
    else if (ra === 2) d = (a.turnStarted ?? a.phaseSince) - (b.turnStarted ?? b.phaseSince);
    else if (ra <= 5) d = b.phaseSince - a.phaseSince;
    else d = (b.lastActive ?? 0) - (a.lastActive ?? 0);
    if (d !== 0) return d;
    return a.project.localeCompare(b.project) || a.pid - b.pid;
  });
}

/** Spring(response 0.35, damping 0.85) for reordering rows. */
const REORDER = { type: "spring", stiffness: 322.3, damping: 30.5 } as const;

export function SessionsList() {
  useLocale();
  const reduce = useReducedMotion();
  const sessions = useSessions((s) => presentedSnapshot(s).sessions);
  const grouping = useSessions((s) => s.prefs.grouping);
  const hiddenCount = useSessions((s) => s.snapshot.sessions.filter((x) => x.quiet?.mode === "hide").length);
  const now = useNow();
  // Notices and questions from scripts and agents (#410).
  const external = useExternal((s) => s.items);
  // Starts scheduled for later and prompts left unsent list even with no session running (#512).
  const later = useSessions((s) => (s.snapshot.scheduled?.length ?? 0) > 0 || unsent(s.snapshot.queued).length > 0);
  if (sessions.length === 0 && external.length === 0 && later) {
    return (
      <div className="s-list">
        <LaterSection />
        <HiddenFooter />
      </div>
    );
  }
  if (sessions.length === 0 && external.length === 0) {
    return (
      <>
        <EmptyState icon={AgentFace} title={S.emptyTitle} detail={S.emptyDetail} />
        {hiddenCount > 0 ? <HiddenFooter /> : null}
      </>
    );
  }
  // More than one ask waiting: all of them first, in one queue (#269).
  const queue = permissionQueue(sessions);
  // Its sessions show there and not again below (#616).
  const listed = outsideQueue(sessions, queue);
  const top = (
    <AnimatePresence initial={false} mode="popLayout">
      {queue.shows ? <PermissionQueue key="queue" queue={queue} now={now} /> : null}
    </AnimatePresence>
  );
  if (grouping !== "none")
    return (
      <GroupedList
        sessions={listed}
        by={grouping}
        now={now}
        top={
          <>
            {top}
            <LaterSection />
          </>
        }
        footer={<HiddenFooter />}
      />
    );
  return (
    <div className="s-list">
      <ExternalRows items={placeExternal(external, grouping, []).top} now={now} />
      {top}
      <LaterSection />
      <AnimatePresence initial={false} mode="popLayout">
        {orderSessions(listed).map((session) => (
          <motion.div
            key={session.id}
            layout={!reduce}
            transition={REORDER}
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
          >
            <Row session={session} now={now} />
            <TeamRows session={session} />
          </motion.div>
        ))}
      </AnimatePresence>
      <HiddenFooter />
    </div>
  );
}

/** The list in groups (#233): groups with someone waiting on top, each folding its rows away. */
function GroupedList({
  sessions,
  by,
  now,
  top,
  footer,
}: {
  sessions: Session[];
  by: "project" | "agent";
  now: number;
  top: ReactNode;
  footer: ReactNode;
}) {
  const reduce = useReducedMotion();
  const collapsed = useSessions((s) => s.prefs.collapsedGroups);
  const groups = groupSessions(orderSessions(sessions), by);
  // A notice or question goes in its project's group, else on top (#410).
  // A folded group files none, so a question never waits out of sight; nor
  // does a group whose sessions are all in the queue, which isn't drawn (#616).
  const external = placeExternal(
    useExternal((s) => s.items),
    by,
    groups.map((g) => g.key).filter((key) => !collapsed.includes(key)),
  );
  return (
    <div className="s-list is-grouped">
      <ExternalRows items={external.top} now={now} />
      {top}
      <AnimatePresence initial={false} mode="popLayout">
        {groups.map((group) => {
          const folded = collapsed.includes(group.key);
          const tint =
            group.kind === "agent" && group.provider ? providerTint(group.provider) : projectColor(group.title);
          return (
            <motion.section
              key={group.key}
              layout={reduce ? false : "position"}
              transition={REORDER}
              className={`s-group${folded ? " is-collapsed" : ""}`}
              style={{ "--s-group-tint": tint } as CSSProperties}
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
            >
              <GroupHeader group={group} collapsed={folded} />
              <Collapse open={!folded}>
                <div className="s-group-rows">
                  <ExternalRows items={external.inGroup.get(group.key) ?? []} now={now} inProject={by === "project"} />
                  <AnimatePresence initial={false} mode="popLayout">
                    {group.sessions.map((session) => (
                      <motion.div
                        key={session.id}
                        layout={reduce ? false : "position"}
                        transition={REORDER}
                        initial={{ opacity: 0 }}
                        animate={{ opacity: 1 }}
                        exit={{ opacity: 0 }}
                      >
                        <Row session={session} now={now} inProject={by === "project"} />
                        <TeamRows session={session} />
                      </motion.div>
                    ))}
                  </AnimatePresence>
                </div>
              </Collapse>
            </motion.section>
          );
        })}
      </AnimatePresence>
      {footer}
    </div>
  );
}

function Row({ session, now, inProject = false }: { session: Session; now: number; inProject?: boolean }) {
  useLocale();
  const custom = useSessions((s) => s.names[session.id]);
  const lookedAt = useSessions((s) => s.lookedAt[session.id]);
  const buddies = useSessions((s) => s.prefs.buddies);
  const name = displayName(session, custom);
  const tint = sessionTint(session);
  const time = phaseClock(session, now);
  // When a session the plan's limit stopped goes on: as the agent said, or as the limits reading has it.
  const agents = useAgents((s) => s.snapshot);
  const locale = useLocale();
  const resumes = session.phase === "limited" ? limitReset(session, agents, now) : null;
  const activity =
    teamActivity(session, sessionPhaseLabel(session)) ??
    activityText(session, name, resumes ? resetText(resumes, now, locale) : null);
  const limited = session.phase === "limited";
  const quick = session.permission?.fitsOnALine && session.permission.questions.length === 0;
  const color = projectColor(session.project);
  const waiting = isWaiting(session.phase);
  const asks = asksYou(session);
  const sentence = session.sentence && (session.phase === "finished" || session.phase === "idle");
  // A session whose Clawd sleeps fades back a little; sessions.css brings it
  // forward under the pointer or the keyboard, and keeps it whole with more
  // contrast asked for.
  const asleep = buddies && dozing(session, now, lookedAt);
  const menu = useMenu();

  return (
    <>
      <div
        role="button"
        tabIndex={0}
        className={`s-row${waiting ? " is-waiting" : ""}${limited ? " is-limited" : ""}${asleep ? " is-dozing" : ""}${isQuiet(session) ? " is-quiet" : ""}`}
        aria-label={[
          name,
          PROVIDER_NAMES[session.provider],
          session.project,
          branchLabel(session)?.full,
          sessionPhaseLabel(session),
          sentenceText(session),
        ]
          .filter(Boolean)
          .join(", ")}
        onClick={() => useSessions.getState().focus(session.id)}
        onKeyDown={(e) => e.key === "Enter" && useSessions.getState().focus(session.id)}
        onContextMenu={(e) => {
          e.preventDefault();
          menu.open({ x: e.clientX, y: e.clientY }, quietEntries(session));
        }}
      >
        <SessionAvatar session={session} now={now} lookedAt={lookedAt} size="row" agentMark ring />
        <div className="s-row-text">
          <div className="s-row-line1">
            {/* The mute or hide mark hugs the name: it says something about the session, not its timing. */}
            <span className="s-row-title">
              <span className="s-row-name">{name}</span>
              <QuietMark session={session} />
            </span>
            {session.background ? <BackgroundMark /> : null}
            {session.remote ? <RemoteHostMark alias={session.remote} /> : null}
            {session.origin ? <OriginMark origin={session.origin} /> : null}
            {multiplexerOf(session) ? <MultiplexerMark name={multiplexerOf(session)!} /> : null}
            {session.host === "orcaChat" ? <OrcaChatMark agent={PROVIDER_NAMES[session.provider]} /> : null}
            {session.editor ? <EditorMark agent={PROVIDER_NAMES[session.provider]} editor={session.editor} /> : null}
            {session.accountLabel ? <AccountMark name={session.accountLabel} /> : null}
            {session.autoMode ? <AutoMark provider={session.provider} /> : null}
            <ContinueMark session={session} now={now} />
            <ModelLabel session={session} />
            <ContextRing session={session} />
            <TaskCount session={session} />
            <RunningMark session={session} />
            {/* The ⋯ takes the clock's place under the pointer or the keyboard, so no row keeps an empty
                column for it and the clocks of all rows end on one line. */}
            {sentence ? (
              <span className="s-row-state" style={asks ? { color: tint } : undefined}>
                <ActivityWithOpen session={session} activity={activity} />
              </span>
            ) : null}
            <span className="s-row-end">
              {time ? (
                <span className="s-clock" style={{ color: tint }}>
                  {time}
                </span>
              ) : null}
              <span className="s-more-slot" onClick={(e) => e.stopPropagation()} onKeyDown={(e) => e.stopPropagation()}>
                <QuietButton session={session} />
              </span>
            </span>
          </div>
          <div className="s-row-line2">
            {/* In a project's group the header names the project; the row keeps its branch. */}
            {inProject ? null : (
              <span className="s-tag" style={{ color, background: `color-mix(in srgb, ${color} 16%, transparent)` }}>
                {session.project}
              </span>
            )}
            <BranchChip session={session} />
            {sentence ? (
              // What the turn did and wants (#658); its state is at the end of the line above.
              <SessionSentence session={session} lines={1} className="s-row-sentence" />
            ) : (
              <span className="s-activity" style={waiting || limited || asks ? { color: tint } : undefined}>
                <ActivityWithOpen session={session} activity={activity} />
              </span>
            )}
          </div>
        </div>
        <RowBar session={session} />
        {quick ? (
          <QuickDecision session={session} />
        ) : (
          <ChevronRight className="s-chevron" size={11} strokeWidth={2.5} />
        )}
      </div>
      {/* Outside the row: a click in a portaled menu bubbles through React's tree, and would open the page. */}
      {menu.menu}
    </>
  );
}

function QuickDecision({ session }: { session: Session }) {
  useLocale();
  // Counted from when the buttons show, not the ask: as the queue closes, this
  // row can take the place of the button being clicked (#616).
  const ready = useSettled(session.permission?.requestId);
  const decide = useSessions((s) => s.decide);
  return (
    <div className="s-quick" onClick={(e) => e.stopPropagation()}>
      <button
        type="button"
        className="s-quick-button is-deny"
        aria-label={S.deny}
        title={S.deny}
        disabled={!ready}
        onClick={() => void decide(session, "deny")}
      >
        <X size={12} strokeWidth={3} />
      </button>
      <button
        type="button"
        className="s-quick-button is-allow"
        aria-label={S.allow}
        title={S.allow}
        disabled={!ready}
        onClick={() => void decide(session, "allow")}
      >
        <Check size={12} strokeWidth={3} />
      </button>
    </div>
  );
}

/** The row's words with the turn's open count after the phase, in its own color (#404). */
function ActivityWithOpen({ session, activity }: { session: Session; activity: string }) {
  const label = sessionPhaseLabel(session);
  if (session.phase !== "finished" || !session.handoff?.openCount || !activity.startsWith(label))
    return <>{activity}</>;
  return (
    <>
      {label}
      <OpenMark session={session} />
      {activity.slice(label.length)}
    </>
  );
}
