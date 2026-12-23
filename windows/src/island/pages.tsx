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
import { S } from "../sessions/strings";
import type { Session, SessionEvent } from "../sessions/types";
import { geometryOf, modulesOf, useIsland } from "./store";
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
import { DeferredSessionAttention, HeldRequests, reachOf } from "../sessions/attention";
import { inView, SessionSoundEvents, SessionSoundQueue, terminalSound } from "../sessions/waitingSound";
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
import { subscribeVoiceShortcut, watchVoice } from "../sessions/voice";
import { applyPlacement, islandSettings, sessionsFollowed, usePlacement } from "../sessions/placement";
import { followTraySessions, openPanelByItself, panelShows, panelVisible, pulseTray } from "../sessions/traySessions";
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
  useSessions.setState({ prefs: p.sessions });
}

/** A section the person hid in Settings › Content shows nothing anywhere: no page, strip or notice. */
const shown = (id: "music" | "sessions") => modulesOf(useIsland.getState()).includes(id);
void loadPrefs().then((prefs) => {
  applyPrefs(prefs);
  startMascot();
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
    counts.working + counts.waiting + (counts.limited ?? 0) + counts.finished + (counts.scheduled ?? 0) === 0;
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
 * and for finished turns, a notice (NotchService.swift:4181-4214).
 */
function presentSessionEvent(event: SessionEvent) {
  const sessions = useSessions.getState();
  const session = sessions.snapshot.sessions.find((s) => s.id === event.id);
  if (!session) return;
  if (hidesAutoApproval(session, sessions.autoAllow)) return;
  if (
    !mayAttract(
      session,
      event.kind === "needsInput" ? "question" : event.kind === "finished" ? "finished" : "permission",
    )
  )
    return;
  const island = useIsland.getState();
  if (!shown("sessions")) {
    // In the tray alone, the icon pulses for the ask (traySessions.ts) and
    // the panel opens on it by itself where the person turned that on.
    if (event.kind !== "finished" && usePlacement.getState().inTray)
      void openPanelByItself(permissionQueue(presentedSnapshot(sessions).sessions).shows ? null : session.id);
    return;
  }
  // The tray's panel open shows the sessions already, and the island opening
  // on them would close it: the island stays as it is (#331).
  if (panelVisible()) return;
  if (island.settings.shellMode === "taskbar" && island.activityPickerOpen) return;
  const autoOpen = opensBySelf();
  if (event.kind !== "finished" && !island.expanded && autoOpen) {
    island.open("sessions", { takeFocus: false, automatic: true });
    // More than one ask waiting opens on the queue, not on one of them (#269).
    sessions.focus(permissionQueue(presentedSnapshot(sessions).sessions).shows ? null : session.id);
    return;
  }
  showSessionNotice(event, session);
}

/** A session's notice: its name and what it asks for, or how its turn ended. */
function showSessionNotice(event: SessionEvent, session: Session): boolean {
  const open = event.kind === "finished" ? openCount(session) : 0;
  const detail =
    event.kind === "needsPermission"
      ? `${S.permissionNotice} · ${session.permission?.summary ?? event.tool}`
      : event.kind === "needsInput"
        ? `${S.inputNotice} · ${session.permission?.summary ?? ""}`
        : finishedDetail(session, event.duration);
  return useIsland.getState().showNotice({
    id: `${event.kind}:${event.id}:${Date.now()}`,
    kind: "sessions",
    title: displayName(session, useSessions.getState().names[session.id]),
    detail: detail.replace(/ · $/, ""),
    accent: open ? { text: S.handoffOpen(open), color: WAITING_TINT } : undefined,
    priority: 2,
    duration: 6,
    opens: "sessions",
    session: { id: session.id, provider: session.provider, event: event.kind },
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
  async () =>
    reachOf(await bridge.attention.current(), {
      hides: useIsland.getState().settings.hideInFullscreen,
      locked: awayState.locked,
    }),
  (event) => {
    const session = useSessions.getState().snapshot.sessions.find((s) => s.id === event.id);
    if (!session || !session.phase.startsWith("waiting")) return undefined;
    if (hidesAutoApproval(session, useSessions.getState().autoAllow)) return undefined;
    if (!mayAttract(session, event.kind === "needsInput" ? "question" : "permission")) return undefined;
    return {
      session: session.id,
      wait: `${session.phase}:${session.phaseSince}`,
      id: session.permission?.requestId ?? null,
    };
  },
  presentSessionEvent,
  (held) => heldRequests.add(held),
);
/**
 * Requests that came while another app is in use (#594): a notice on the one
 * session, or on all of them, and the island stays closed. A click opens them.
 */
const heldRequests = new HeldRequests(
  sessionAttention,
  (ids) => bridge.sessions.terminalShown(ids),
  (events) => {
    const { snapshot, focused, names } = useSessions.getState();
    const island = useIsland.getState();
    // The tray's icon tells of them where it alone shows the sessions, and its panel when open.
    if (!shown("sessions") || panelVisible()) return true;
    const waiting = events.flatMap((event) => {
      const session = snapshot.sessions.find((s) => s.id === event.id);
      return session && !inView(island, focused, session.id) ? [{ event, session }] : [];
    });
    if (waiting.length === 0) return true;
    if (waiting.length === 1) return showSessionNotice(waiting[0].event, waiting[0].session);
    return island.showNotice({
      id: `held:${waiting.map(({ session }) => session.id).join(",")}:${Date.now()}`,
      kind: "sessions",
      title: S.reminderTitle(waiting.length),
      detail: waiting.map(({ session }) => displayName(session, names[session.id])).join(", "),
      priority: 2,
      duration: 6,
      opens: "sessions",
      onOpen: () => useSessions.getState().focus(null),
    });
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
}
function applyAttention(context: AttentionContext) {
  const island = useIsland.getState();
  useIsland.setState({ autoPresentAllowed: context.canAutoPresent, attentionFullscreen: context.fullscreen });
  if (context.busy) {
    // Taskbar panels are opened explicitly and stay open while the person
    // works in another app, including when that app asks for approval.
    if (island.settings.shellMode !== "taskbar" && island.expanded && island.selected === "sessions") island.collapse();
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
/** A new notice or question: its sound, then a notice in the island, or for a question the island itself. */
async function presentExternal(item: ExternalItem) {
  if (!sessionsFollowed()) return;
  const sessions = useSessions.getState();
  const island = useIsland.getState();
  const now = new Date();
  const listInView = inView(island, sessions.focused, "") || panelVisible();
  const sound = externalSound(item, sessions.prefs, now, focusOn, listInView);
  // One sound for a burst, as the sessions' own (SOUND_BURST_MS).
  if (sound !== null && Date.now() - externalSoundAt > 1000) {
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
  island.showNotice({
    id: `external:${item.id}`,
    kind: "sessions",
    title: heading(item),
    detail: item.text.split("\n")[0] || undefined,
    priority: 2,
    duration: 6,
    opens: "sessions",
    onOpen: () => useSessions.getState().focus(null),
  });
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
  if (allowed && autoOpen && !island.expanded) {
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
// A reminder held through the lock comes a moment after the unlock.
void bridge.session.onUnlock(() => {
  setTimeout(() => {
    // Requests that came behind the lock are told of now.
    syncPendingSessions();
    void reminders.check();
  }, REMINDER_AFTER_UNLOCK_MS);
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
