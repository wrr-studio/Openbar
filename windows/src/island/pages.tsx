// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Every section page and live activity the Windows island has so far.

import { useLocale } from "../i18n";

import { sessionsPage } from "../sessions/SessionsPage";
import { marksWidth, stripWing, readingWidth, stripTextSize, SessionsStrip } from "../sessions/SessionsStrip";
import { subscribeSessions, useSessions } from "../sessions/store";
import { currentStripLimit } from "../sessions/stripLimit";
import { useAgents } from "../agents/store";
import { displayName, finishedDetail, openCount, WAITING_TINT } from "../sessions/format";
import { noticePicture } from "../sessions/agentPictures";
import { asksYou, sentenceFacts } from "../sessions/sentence";
import { S } from "../sessions/strings";
import type { Session, SessionEvent } from "../sessions/types";
import { geometryOf, modulesOf, type Notice, useIsland } from "./store";
import { configuredIdleContent } from "./idle";
import { subscribeBattery } from "./battery";
import { followTrayBattery } from "./trayBattery";
import { activitySideSizes, activityViews } from "./views/Activity";
import { pages } from "./views/Expanded";
import { MusicPage, useMusicHeight } from "../music/MusicPage";
import { MUSIC_WING, MusicStrip, musicSideSize } from "../music/MusicStrip";
import { sessionsSideSize } from "../sessions/SessionsSide";
import { subscribeMusic, useMusic } from "../music/store";
import "../music/music.css";
import { NotificationsPage, NotificationsTrailing } from "../notifications/NotificationsPage";
import { subscribeNotifications } from "../notifications/store";
import { queueNotification } from "../notifications/delivery";
import "../notifications/notifications.css";
import { loadPrefs, onPrefs, type Prefs } from "../shared/prefs";
import { DownloadsLeading, DownloadsPage, DownloadStrip, subscribeDownloads } from "../downloads/Downloads";
import { bridge, inTauri, type AttentionContext } from "../shared/bridge";
import { DeferredSessionAttention, HELD_AFTER_UNLOCK_MS, HeldRequests, reachOf } from "../sessions/attention";
import { closeForApp } from "../sessions/typing";
import {
  inView,
  samePrompt,
  SessionSoundEvents,
  SessionSoundQueue,
  shouldPlay,
  terminalSound,
  type WaitingRequest,
} from "../sessions/waitingSound";
import { soundsMuted } from "../sessions/soundPreferences";
import { subscribeAutoAllow } from "../sessions/autoAllow";
import { awayState, startAwayWatcher } from "../sessions/awayWatcher";
import { answerFigures } from "../sessions/phoneFigure";
import {
  REMINDER_AFTER_UNLOCK_MS,
  REMINDER_CHECK_MS,
  ReminderRunner,
  type ReminderKind,
  type ReminderWait,
} from "../sessions/reminders";
import { hidesAutoApproval, presentedSnapshot } from "../sessions/presentation";
import { isQuiet, mayInterrupt, quietNow, type Attention } from "../sessions/quiet";
import { permissionQueue } from "../sessions/queue";
import { newDenials } from "../sessions/approvalRules";
import { microphoneSideSize, MicrophoneStrip, subscribeMicrophone } from "../microphone/Microphone";
import "../timer/register";
import "../system/register";
import "../calendar/register";
import "../controls/register";
import "../tools/register";
import "../clipboard/register";
import "../captures/register";
import "../camera/register";
import "../updates/register";
import "../files/register";
import "../agents/register";
import "../watch/register";
import "../rss/register";
import "../weather/register";
import "../screenshot-preview/register";
import { startMascot } from "../mascot/register";
import { startFestive } from "../festive/service";
import { followFestivePrefs } from "../festive/store";
import { subscribeVoiceShortcut, watchVoice } from "../sessions/voice";
import { applyPlacement, islandSettings, sessionsFollowed, usePlacement } from "../sessions/placement";
import { followTraySessions, openPanelByItself, panelShows, panelVisible, pulseTray } from "../sessions/traySessions";
import { followComposing } from "../sessions/compose";
import { startSharedState } from "../sessions/sharedState";
import { opensBySelf } from "../sessions/opensBySelf";
import {
  arrivals,
  heading,
  useExternal,
  waitingQuestions,
  withQuestions,
  type ExternalItem,
} from "../sessions/external";
import { externalAttracts, externalSound, isFresh } from "../sessions/externalAttention";

activityViews.microphone = MicrophoneStrip;
activitySideSizes.microphone = microphoneSideSize;
void subscribeMicrophone();
void subscribeBattery();
followTrayBattery();

// MARK: Preferences

function applyPrefs(p: Prefs) {
  // With the sessions in the tray alone, the island leaves out their section (#331).
  applyPlacement(p);
  useIsland.setState({ settings: islandSettings(p) });
  followFestivePrefs(p.island);
  useSessions.setState({ prefs: p.sessions });
}

/** A section the person hid in Settings › Content shows nothing anywhere: no page, strip or notice. */
const shown = (id: "music" | "sessions") => modulesOf(useIsland.getState()).includes(id);
void loadPrefs().then((prefs) => {
  applyPrefs(prefs);
  startMascot();
  startFestive();
});
void onPrefs(applyPrefs);

pages.sessions = sessionsPage;

// Voice replies stop when the session ends or the island leaves its page,
// and the hold-to-talk shortcut speaks to the page on screen or opens one.
const showingSession = () => {
  const island = useIsland.getState();
  return island.expanded && island.selected === "sessions" ? useSessions.getState().focused : null;
};
watchVoice(
  () => showingSession() !== null,
  (fn) => useIsland.subscribe(fn),
);
subscribeVoiceShortcut({
  showing: showingSession,
  openOn: (id) => {
    useSessions.getState().focus(id);
    useIsland.getState().open("sessions");
  },
});
pages.music = {
  Page: function Music() {
    useLocale();
    useMusicHeight();
    return <MusicPage />;
  },
};
activityViews.music = MusicStrip;
activitySideSizes.music = musicSideSize;
pages.notifications = { Page: NotificationsPage, Trailing: NotificationsTrailing };
pages.downloads = { Page: DownloadsPage, Leading: DownloadsLeading };
activityViews.downloads = DownloadStrip;
void subscribeDownloads();
activityViews.sessions = SessionsStrip;
activitySideSizes.sessions = sessionsSideSize;
subscribeAutoAllow();
// Codex's Always tapped on the phone allows the rest of the turn too (#214).
if (inTauri)
  void import("@tauri-apps/api/event").then(({ listen }) =>
    listen<string>("phone://auto-allow", (e) => useSessions.getState().enableAutoAllow(e.payload)),
  );
// A new Telegram thread opens with a picture of its session's figure, drawn here (#214).
answerFigures();
startAwayWatcher();
// The sessions' own tray icon and panel (#331), and what the panel shares with the island.
followTraySessions();
startSharedState("island");
// A screenshot's own window opens New session here, or in the panel (#659).
followComposing();

/** The share the strip was last measured with. */
let lastLimitShare: string | null = null;

/** Sessions show beside the camera while any is working, waiting, stopped by a limit or done, or
 * while a start waits for later (#512). */
function syncSessionsActivity() {
  // A waiting question from a script or an agent counts as waiting (#410).
  const counts = withQuestions(
    presentedSnapshot(useSessions.getState()).counts,
    waitingQuestions(useExternal.getState().items),
  );
  const island = useIsland.getState();
  const empty =
    counts.working +
      counts.waiting +
      (counts.limited ?? 0) +
      counts.finished +
      (counts.asking ?? 0) +
      (counts.scheduled ?? 0) ===
    0;
  if (empty || !shown("sessions") || !useSessions.getState().prefs.live) {
    lastLimitShare = null;
    island.setActivity("sessions", null);
    return;
  }
  const geometry = geometryOf(island);
  const size = stripTextSize(geometry.stripHeight);
  // A limit past the warning threshold widens the counts' wing.
  const limit = currentStripLimit()?.share ?? null;
  lastLimitShare = limit;
  island.setActivity("sessions", {
    wing: stripWing(counts, geometry.stripHeight, limit),
    capsuleContent: marksWidth(counts) + 6 + readingWidth(counts, size, limit),
    opens: "sessions",
    urgent: counts.waiting > 0,
  });
}

// The limits reading or its settings moving the strip's share remeasures it.
useAgents.subscribe((s, prev) => {
  if (s.snapshot !== prev.snapshot && (currentStripLimit()?.share ?? null) !== lastLimitShare) syncSessionsActivity();
});

useSessions.subscribe((s, prev) => {
  if (
    presentedSnapshot(s).counts !== presentedSnapshot(prev).counts ||
    s.prefs.live !== prev.prefs.live ||
    s.prefs.limits !== prev.prefs.limits
  )
    syncSessionsActivity();
  if (s.snapshot !== prev.snapshot || s.autoAllow !== prev.autoAllow) syncPendingSessions();
});
useIsland.subscribe((s, prev) => {
  if (
    s.settings.sections !== prev.settings.sections ||
    s.settings.hiddenModules !== prev.settings.hiddenModules ||
    s.settings.showPlayingMusic !== prev.settings.showPlayingMusic ||
    s.settings.idleContent !== prev.settings.idleContent ||
    s.settings.hiddenSystemMetrics !== prev.settings.hiddenSystemMetrics ||
    s.settings.agentsLimitFocus !== prev.settings.agentsLimitFocus ||
    s.settings.agentsLimitDisplay !== prev.settings.agentsLimitDisplay ||
    s.settings.agentsLimitAlert !== prev.settings.agentsLimitAlert ||
    s.settings.agentsLimitThreshold !== prev.settings.agentsLimitThreshold
  ) {
    syncSessionsActivity();
    syncMusicActivity();
  }
});
syncSessionsActivity();

/**
 * A session that needs the person opens the island on its page, without
 * taking the keyboard and never replacing a page already open; otherwise,
 * and for finished turns, a notice (NotchService.swift:4181-4214). A request
 * a notice has `told` of gets no second one (#594). False when nothing could
 * show, so a request is tried again.
 */
function presentSessionEvent(event: SessionEvent, told: boolean): boolean {
  const sessions = useSessions.getState();
  const session = sessions.snapshot.sessions.find((s) => s.id === event.id);
  if (!session) return true;
  if (hidesAutoApproval(session, sessions.autoAllow)) return true;
  if (
    !mayAttract(
      session,
      event.kind === "needsInput" || (event.kind === "finished" && asksYou(session) && session.needsAnswer)
        ? "question"
        : event.kind === "finished"
          ? "finished"
          : "permission",
    )
  )
    return true;
  const island = useIsland.getState();
  if (!shown("sessions")) {
    // In the tray alone, the icon pulses for the ask (traySessions.ts) and
    // the panel opens on it by itself where the person turned that on.
    if (event.kind !== "finished" && usePlacement.getState().inTray)
      void openPanelByItself(permissionQueue(presentedSnapshot(sessions).sessions).shows ? null : session.id);
    return true;
  }
  // The tray's panel open shows the sessions already, and the island opening
  // on them would close it: the island stays as it is (#331).
  if (panelVisible()) return true;
  if (island.settings.shellMode === "taskbar" && island.activityPickerOpen) return true;
  const autoOpen = opensBySelf();
  if (event.kind !== "finished" && !island.expanded && autoOpen) {
    island.open("sessions", { takeFocus: false, automatic: true });
    // More than one ask waiting opens on the queue, not on one of them (#269).
    sessions.focus(permissionQueue(presentedSnapshot(sessions).sessions).shows ? null : session.id);
    return true;
  }
  if (event.kind === "finished") {
    // Read in its own tab, the turn's end needs no notice (#210).
    void shouldPlay([session.id], (ids) => bridge.sessions.terminalShown(ids)).then((unseen) => {
      // A request's notice still up asks for the person; the turn's end can be read later.
      if (!unseen || stillAsked(useIsland.getState().notice?.asks).length) return;
      // With the first picture the agent made, when it is read in time (#659).
      const pictured = useSessions.getState().snapshot.previews ? noticePicture(session) : Promise.resolve(undefined);
      void pictured.then((image) => {
        if (!stillAsked(useIsland.getState().notice?.asks).length) showSessionNotice(event, session, image);
      });
    });
    return true;
  }
  // Behind the page that shows it, a notice would come back once it closes, the request long answered.
  if (told || inView(island, sessions.focused, session.id)) return true;
  return showAsks([event]);
}

/** What the session waits on the person for now, if anything. */
function askOf(session: Session | undefined): WaitingRequest | undefined {
  if (!session?.phase.startsWith("waiting")) return undefined;
  return {
    session: session.id,
    wait: `${session.phase}:${session.phaseSince}`,
    id: session.permission?.requestId ?? null,
  };
}

/** The sessions still waiting on what a notice named. */
function stillAsked(asks: WaitingRequest[] | undefined): Session[] {
  if (!asks?.length) return [];
  return useSessions.getState().snapshot.sessions.filter((session) => {
    const now = askOf(session);
    return now && asks.some((ask) => ask.session === session.id && samePrompt(ask, now));
  });
}

/**
 * One notice for the sessions' requests, with what the notice up now still
 * asks for, as it takes that one's place. A click opens the session, or all.
 */
function showAsks(events: SessionEvent[]): boolean {
  const { snapshot, names } = useSessions.getState();
  const island = useIsland.getState();
  const ids = new Set([...stillAsked(island.notice?.asks).map((s) => s.id), ...events.map((event) => event.id)]);
  const waiting = snapshot.sessions.filter((session) => ids.has(session.id));
  if (waiting.length === 0) return true;
  const only = waiting.length === 1 && events.find((event) => event.id === waiting[0].id);
  if (only) return showSessionNotice(only, waiting[0]);
  return island.showNotice({
    id: `held:${waiting.map((session) => session.id).join(",")}:${Date.now()}`,
    kind: "sessions",
    title: S.reminderTitle(waiting.length),
    detail: waiting.map((session) => displayName(session, names[session.id])).join(", "),
    priority: 2,
    duration: 6,
    opens: "sessions",
    asks: waiting.flatMap((session) => askOf(session) ?? []),
    onOpen: () => useSessions.getState().focus(null),
  });
}

/** Whether the notice up now names the request already. */
function namesAsk(request: WaitingRequest): boolean {
  // Only the closed island draws it.
  const { expanded, notice } = useIsland.getState();
  return !expanded && !!notice?.asks?.some((ask) => ask.session === request.session && samePrompt(ask, request));
}

/** What the turn did and wants, under its notice (#658), with the figures before a worked-out one. */
function noticeSentence(session: Session): Notice["sentence"] {
  const sentence = session.sentence;
  if (!sentence) return undefined;
  return { facts: sentenceFacts(session) || undefined, said: sentence.said, ask: sentence.ask };
}

/** A session's notice: its name and what it asks for, or how its turn ended. */
export function showSessionNotice(event: SessionEvent, session: Session, image?: string): boolean {
  const finished = event.kind === "finished";
  const open = finished ? openCount(session) : 0;
  const asks = finished && asksYou(session);
  const detail =
    event.kind === "needsPermission"
      ? `${S.permissionNotice} · ${session.permission?.summary ?? event.tool}`
      : event.kind === "needsInput"
        ? `${S.inputNotice} · ${session.permission?.summary ?? ""}`
        : finishedDetail(session, event.duration);
  const ask = event.kind === "finished" ? undefined : askOf(session);
  return useIsland.getState().showNotice({
    id: `${event.kind}:${event.id}:${Date.now()}`,
    kind: "sessions",
    title: displayName(session, useSessions.getState().names[session.id]),
    detail: detail.replace(/ · $/, ""),
    accent: asks
      ? { text: detail, color: WAITING_TINT }
      : open
        ? { text: S.handoffOpen(open), color: WAITING_TINT }
        : undefined,
    sentence: finished ? noticeSentence(session) : undefined,
    priority: 2,
    duration: 6,
    opens: "sessions",
    image,
    session: { id: session.id, provider: session.provider, event: event.kind },
    asks: ask && [ask],
    // A tap lands on this session's page (NotchService.swift:2523).
    onOpen: () => useSessions.getState().focus(session.id),
  });
}

// Quiet hours (#310): Focus or Do Not Disturb is read now and then, only while
// the person asked for it to count.
let focusOn: boolean | null = null;
function readFocus() {
  const prefs = useSessions.getState().prefs;
  if (!prefs.quietHours || !prefs.quietFocus) {
    focusOn = null;
    return;
  }
  void bridge.session
    .quiet()
    .then((q) => {
      focusOn = q?.dnd ?? null;
    })
    .catch(() => {
      focusOn = null;
    });
}
readFocus();
const focusTimer = setInterval(readFocus, 30_000);
useSessions.subscribe((s, prev) => {
  if (s.prefs.quietHours !== prev.prefs.quietHours || s.prefs.quietFocus !== prev.prefs.quietFocus) readFocus();
});
if (import.meta.hot) import.meta.hot.dispose(() => clearInterval(focusTimer));

/** Whether this session may make a sound or open the island by itself now: not muted or hidden, and not in quiet hours. */
function mayAttract(session: Session, kind: Attention): boolean {
  return !isQuiet(session) && mayInterrupt(useSessions.getState().prefs, new Date(), focusOn, kind);
}

const sessionAttention = new DeferredSessionAttention(
  async (id) => {
    const context = await bridge.attention.current();
    const island = useIsland.getState();
    const { settings } = island;
    // A Discord reply being written or sent keeps the island. The island has the
    // keyboard then, which reads as the desktop, where it would open by itself.
    if (island.replyHold) return "hold";
    // Open on something else, the island draws no notice and stays with what
    // the person does in it: a request waits for it to close. In the tray
    // alone, the sessions have a panel of their own (#331).
    const elsewhere = island.expanded && !inView(island, useSessions.getState().focused, id ?? "");
    if (id !== undefined && elsewhere && shown("sessions")) return "hold";
    const reach = reachOf(context, {
      hides: settings.hideInFullscreen,
      // The away card (#215) comes first after an unlock, and names its sessions.
      locked: awayState.locked || awayState.returning,
      hidden: settings.opening === "hiddenUntilHover" && !settings.hiddenShowsActivity,
    });
    // A message held open is being read.
    return reach === "tell" && island.noticeExpanded ? "hold" : reach;
  },
  (event) => {
    const session = useSessions.getState().snapshot.sessions.find((s) => s.id === event.id);
    const ask = askOf(session);
    if (!session || !ask) return undefined;
    if (hidesAutoApproval(session, useSessions.getState().autoAllow)) return undefined;
    if (!mayAttract(session, event.kind === "needsInput" ? "question" : "permission")) return undefined;
    return ask;
  },
  presentSessionEvent,
  (held) => heldRequests.add(held),
);
/** Questions from scripts (#410) that came where nothing could show: presented once something can. */
const heldQuestions = new Set<string>();
/**
 * Requests that came while another app is in use (#594): a notice on the one
 * session, or on all of them, and the island stays closed.
 */
const heldRequests = new HeldRequests(
  sessionAttention,
  (ids) => bridge.sessions.terminalShown(ids),
  (held) => {
    const { focused, away } = useSessions.getState();
    const island = useIsland.getState();
    // The tray's icon tells of them where it alone shows the sessions, and its panel when open.
    if (!shown("sessions") || panelVisible()) return true;
    // A reminder up now, the page in view and the away card (#215) name theirs already.
    const unnamed = held.filter(
      ({ request }) =>
        !namesAsk(request) &&
        !inView(island, focused, request.session) &&
        !away?.lines.some((line) => line.id === request.session),
    );
    return unnamed.length === 0 || showAsks(unnamed.map(({ event }) => event));
  },
);
if (import.meta.hot) import.meta.hot.dispose(() => heldRequests.dispose());
function syncPendingSessions() {
  const events: SessionEvent[] = useSessions
    .getState()
    .snapshot.sessions.filter((session) => session.phase.startsWith("waiting") && !isQuiet(session))
    .map((session) =>
      session.phase === "waitingInput"
        ? { kind: "needsInput", id: session.id }
        : { kind: "needsPermission", id: session.id, tool: session.permission?.tool ?? "" },
    );
  void sessionAttention.sync(events);
  void presentHeldQuestions();
}
// Taskbar panels are opened explicitly and stay open while the person
// works in another app, including when that app asks for approval.
function closeSessions() {
  const island = useIsland.getState();
  if (island.settings.shellMode !== "taskbar" && island.expanded && island.selected === "sessions") island.collapse();
}
function applyAttention(context: AttentionContext) {
  useIsland.setState({ autoPresentAllowed: context.canAutoPresent, attentionFullscreen: context.fullscreen });
  if (context.busy) {
    closeForApp(closeSessions);
  }
  // Re-read current pending requests on both transitions. Relying only on
  // queued events misses prompts that existed before the listener started.
  syncPendingSessions();
}
void bridge.attention.onContext(applyAttention).then(() => bridge.attention.current().then(applyAttention));

// A sound once for each new request, unless its page is already in front
// (#167) or its own terminal tab is (#210).
const waitingSound = new SessionSoundEvents();
const soundQueue = new SessionSoundQueue(
  () => {
    const s = useSessions.getState();
    const island = useIsland.getState();
    return {
      prefs: s.prefs,
      // Wherever the sessions show: the island, the tray, or both (#331).
      enabled: sessionsFollowed(),
      inView: (id: string) => inView(island, s.focused, id) || panelShows(id),
      current: (event) => {
        const session = s.snapshot.sessions.find((row) => row.id === event.session);
        if (!session) return false;
        if (!mayAttract(session, event.kind)) return false;
        if (event.kind === "started") return true;
        if (event.kind === "permission" || event.kind === "question") {
          return (
            !hidesAutoApproval(session, s.autoAllow) &&
            (session.permission?.requestId === event.id || `${session.phase}:${session.phaseSince}` === event.id)
          );
        }
        const terminal = terminalSound(session);
        return terminal?.kind === event.kind && terminal.id === event.id;
      },
    };
  },
  bridge.sessions.terminalShown,
  (sound, volume) => bridge.sound.play(sound, volume),
);
const stopSounds = useSessions.subscribe((s, prev) => {
  if (s.prefs !== prev.prefs && (s.prefs.soundVolume === 0 || soundsMuted(s.prefs))) void bridge.sound.stopSession();
  if (s.snapshot === prev.snapshot && s.autoAllow === prev.autoAllow) return;
  soundQueue.enqueue(waitingSound.arrived(s.snapshot.sessions, s.autoAllow));
});
if (import.meta.hot)
  import.meta.hot.dispose(() => {
    stopSounds();
    soundQueue.dispose();
  });
subscribeSessions((event) => {
  void sessionAttention.handle(event);
});

// MARK: Notices and questions from scripts and agents (#410)

let externalSoundAt = 0;
async function presentHeldQuestions() {
  if (heldQuestions.size === 0 || (await sessionAttention.reach("")) === "hold") return;
  const waiting = useExternal.getState().items.filter((item) => heldQuestions.has(item.id));
  heldQuestions.clear();
  if (waiting.length === 0) return;
  // One stands for them all: the list it opens has every question.
  await presentExternal(waiting[0], false);
  if (heldQuestions.has(waiting[0].id)) for (const { id } of waiting) heldQuestions.add(id);
}

/** A new notice or question: its sound, then a notice in the island, or for a question the island itself. */
async function presentExternal(item: ExternalItem, sounds = true) {
  if (!sessionsFollowed()) return;
  const sessions = useSessions.getState();
  const island = useIsland.getState();
  const now = new Date();
  const listInView = inView(island, sessions.focused, "") || panelVisible();
  const sound = externalSound(item, sessions.prefs, now, focusOn, listInView);
  // One sound for a burst, as the sessions' own (SOUND_BURST_MS).
  if (sounds && sound !== null && Date.now() - externalSoundAt > 1000) {
    externalSoundAt = Date.now();
    void bridge.sound.play(sound, sessions.prefs.soundVolume);
  }
  if (!externalAttracts(item, sessions.prefs, now, focusOn)) return;
  if (!shown("sessions")) {
    if (item.kind === "question" && usePlacement.getState().inTray) void openPanelByItself(null);
    return;
  }
  if (panelVisible()) return;
  if (island.expanded && island.selected === "sessions" && sessions.focused === null) return;
  if (item.kind === "question" && (await sessionAttention.reach("")) === "hold") {
    heldQuestions.add(item.id);
    return;
  }
  if (item.kind === "question" && !island.expanded && opensBySelf()) {
    const allowed = await bridge.attention
      .current()
      .then((context) => context.canAutoPresent)
      .catch(() => false);
    if (allowed) {
      island.open("sessions", { takeFocus: false, automatic: true });
      useSessions.getState().focus(null);
      return;
    }
  }
  const told = island.showNotice({
    id: `external:${item.id}`,
    kind: "sessions",
    title: heading(item),
    detail: item.text.split("\n")[0] || undefined,
    priority: 2,
    duration: 6,
    opens: "sessions",
    onOpen: () => useSessions.getState().focus(null),
  });
  if (item.kind === "question" && !told) heldQuestions.add(item.id);
}
const stopExternal = useExternal.subscribe((s, prev) => {
  if (s.items === prev.items) return;
  if (waitingQuestions(s.items) !== waitingQuestions(prev.items)) syncSessionsActivity();
  const now = Date.now() / 1000;
  for (const item of arrivals(prev.items, s.items)) if (isFresh(item, now)) void presentExternal(item);
});
if (import.meta.hot) import.meta.hot.dispose(stopExternal);

// MARK: Approval rules (#513)

/** A request a rule denied: a short notice, "Denied by rule: rm -rf", so
 * nothing is stopped unseen. Allowed ones stay on the session's page. */
const stopRuleNotices = useSessions.subscribe((s, prev) => {
  if (s.snapshot === prev.snapshot) return;
  if (!shown("sessions") || panelVisible()) return;
  const denials = newDenials(prev.snapshot.sessions, s.snapshot.sessions, Date.now() / 1000);
  for (const { session, entry } of denials) {
    if (isQuiet(session)) continue;
    useIsland.getState().showNotice({
      id: `rule:${session.id}:${entry.id}`,
      kind: "sessions",
      title: displayName(session, s.names[session.id]),
      detail: S.deniedByRule(entry.rule ?? entry.tool),
      priority: 2,
      duration: 4,
      opens: "sessions",
      session: { id: session.id, provider: session.provider, event: "needsPermission" },
      onOpen: () => useSessions.getState().focus(session.id),
    });
  }
});
if (import.meta.hot) import.meta.hot.dispose(stopRuleNotices);

// MARK: Reminders (#231)

const REMINDER_EVENT: Record<ReminderKind, SessionEvent["kind"]> = {
  permission: "needsPermission",
  question: "needsInput",
  finished: "finished",
};

/**
 * One reminder for every session in it, after its sound: the island on the
 * one session, or on the list of them. While another app is in use, or the
 * island is open on something else, a notice instead, as for the request
 * itself (#167). The list or the session's page already in view, or the
 * away card, needs nothing more.
 */
async function presentReminder(waits: ReminderWait[]) {
  const sessions = useSessions.getState();
  const island = useIsland.getState();
  console.info(`[openbar] reminder fired: ${waits.length} session(s) [${waits.map((w) => w.kind).join(",")}]`);
  if (sessions.away) return;
  // A request held through the lock was told of just now (#594): the sound is the reminder.
  if (waits.every((wait) => namesAsk(wait.request))) return;
  const focused = sessions.focused;
  if (
    island.expanded &&
    island.selected === "sessions" &&
    (focused === null || (waits.length === 1 && focused === waits[0].session))
  )
    return;
  // In the tray: the icon pulses, and the panel opens where it may (#331).
  if (usePlacement.getState().inTray) {
    pulseTray();
    // The panel open shows them already.
    if (panelVisible()) return;
    if (!shown("sessions")) {
      void openPanelByItself(waits.length === 1 ? waits[0].session : null);
      return;
    }
  }
  const allowed = await bridge.attention
    .current()
    .then((context) => context.canAutoPresent)
    .catch(() => false);
  const one = waits.length === 1 ? waits[0].session : null;
  const autoOpen = opensBySelf();
  if (allowed && autoOpen && !island.expanded && !useIsland.getState().replyHold) {
    island.open("sessions", { takeFocus: false, automatic: true });
    useSessions.getState().focus(one);
    return;
  }
  const rows = waits
    .map((wait) => sessions.snapshot.sessions.find((session) => session.id === wait.session))
    .filter((session) => session !== undefined);
  const first = rows[0];
  if (!first) return;
  const minutes = Math.max(1, Math.floor((Date.now() / 1000 - waits[0].since) / 60));
  island.showNotice({
    id: `reminder:${waits.map((w) => w.session).join(",")}:${Date.now()}`,
    kind: "sessions",
    title: one ? displayName(first, sessions.names[first.id]) : S.reminderTitle(rows.length),
    detail: one
      ? `${S.reminderStill} · ${S.waitingFor(minutes)}`
      : rows.map((session) => displayName(session, sessions.names[session.id])).join(", "),
    priority: 2,
    duration: 6,
    opens: "sessions",
    session: one ? { id: first.id, provider: first.provider, event: REMINDER_EVENT[waits[0].kind] } : undefined,
    asks: waits.filter((wait) => wait.kind !== "finished").map((wait) => wait.request),
    onOpen: () => useSessions.getState().focus(one),
  });
}

const reminders = new ReminderRunner({
  sessions: () => {
    const s = useSessions.getState();
    return s.snapshot.sessions.filter((session) => !hidesAutoApproval(session, s.autoAllow) && !isQuiet(session));
  },
  prefs: () => useSessions.getState().prefs,
  enabled: sessionsFollowed,
  quiet: () => bridge.session.quiet(),
  // Quiet hours hold reminders back, whatever Do Not Disturb allows (#310).
  held: () => quietNow(useSessions.getState().prefs, new Date(), focusOn),
  locked: () => awayState.locked,
  terminalShown: bridge.sessions.terminalShown,
  play: (sound, volume) => bridge.sound.play(sound, volume),
  present: presentReminder,
  now: () => Date.now() / 1000,
});
const reminderTimer = setInterval(() => void reminders.check(), REMINDER_CHECK_MS);
// Requests that came behind the lock are told of after the unlock, once the
// away card is there, and a reminder held through it comes a moment later.
void bridge.session.onUnlock(() => {
  setTimeout(syncPendingSessions, HELD_AFTER_UNLOCK_MS);
  setTimeout(() => void reminders.check(), REMINDER_AFTER_UNLOCK_MS);
});
if (import.meta.hot) import.meta.hot.dispose(() => clearInterval(reminderTimer));

// MARK: Music

/** Music takes the closed island while it plays (notchShowPlayingMusic). */
function syncMusicActivity() {
  const { playback } = useMusic.getState();
  const island = useIsland.getState();
  if (
    !playback?.isPlaying ||
    !shown("music") ||
    !island.settings.showPlayingMusic ||
    configuredIdleContent(island.settings) === "none"
  ) {
    island.setActivity("music", null);
    return;
  }
  island.setActivity("music", { wing: MUSIC_WING, capsuleContent: 26 + 8 + 22, opens: "music" });
}

/** A new playing song raises the track notice after 0.5 s (NotchService.scheduleTrackNotice). */
let trackTimer: ReturnType<typeof setTimeout> | undefined;
let lastTrack = "";
function noticeTrack() {
  const p = useMusic.getState().playback;
  if (!p?.isPlaying) return;
  const key = `${p.source}|${p.title}|${p.artist}`;
  if (key === lastTrack) return;
  const first = lastTrack === "";
  lastTrack = key;
  if (first) return;
  clearTimeout(trackTimer);
  trackTimer = setTimeout(() => {
    const now = useMusic.getState().playback;
    if (!now || `${now.source}|${now.title}|${now.artist}` !== key) return;
    const { settings } = useIsland.getState();
    if (!settings.trackChange || !shown("music")) return;
    useIsland.getState().showNotice({
      id: `track:${key}`,
      kind: "track",
      title: now.title,
      detail: now.artist,
      priority: 0,
      duration: 3,
      opens: "music",
      image: now.artwork,
    });
  }, 500);
}

useMusic.subscribe((s, prev) => {
  if (s.playback !== prev.playback) {
    syncMusicActivity();
    noticeTrack();
  }
});
subscribeMusic();

// MARK: Notifications

/** Mirror native banners, including the source app and sender, without stealing focus. */
subscribeNotifications((item) => {
  const island = useIsland.getState();
  if (!modulesOf(island).includes("notifications")) return;
  if (!island.settings.enabled) return;
  queueNotification(item);
});
