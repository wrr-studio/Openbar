// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The one place the pages talk to the Rust side. Outside Tauri (the page
// opened in a plain browser while designing) every call is a no-op, so the
// island can be developed and screenshotted without the app around it.

import { Channel, invoke } from "@tauri-apps/api/core";
import { emit, listen, type UnlistenFn } from "@tauri-apps/api/event";
import { unregister, type ShortcutEvent } from "@tauri-apps/plugin-global-shortcut";
import type {
  BatchClick,
  Decision,
  PlanMode,
  RecentFolder,
  ReplyAttachment,
  TurnPicture,
  ReplyFailure,
  SessionEvent,
  Snapshot,
} from "../sessions/types";
import type { MusicCommand, NowPlaying } from "../music/types";
import type { RecentSession } from "../sessions/recent";
import type { ExternalItem } from "../sessions/externalTypes";
import type { Access, Inbox, Item } from "../notifications/types";
import type { DownloadSnapshot } from "../downloads/types";
import type { MicrophoneSnapshot } from "../microphone/model";
import type { BatteryReading, MetricKind, SpeedTestState, SystemSnapshot } from "../system/types";
import type {
  CalendarAccess,
  CalendarImportSource,
  CalendarSnapshot,
  EventDraft,
  ImportedCalendar,
  ImportedEvent,
} from "../calendar/types";
import type { AudioState, BrightnessDisplay, KeepAwakeState } from "../audio/types";
import type { CaptureOutcome, CapturePurpose, ToggleState } from "../tools/types";
import type { CaptureSession, Pick } from "../capture/types";
import type { RecentCapture } from "../captures/types";
import type { ScratchpadDocument } from "../scratchpad/types";
import type { ClipboardSnapshot, PasteResult } from "../clipboard/types";
import type { DragPhase, FilesSnapshot, OpenWithApp, ZipStatus } from "../files/types";
import type { AgentEvent, AgentSnapshot, CodexProfile, GrokTeamFailure, RedeemOutcome } from "../agents/types";
import type { WatchCondition, WatchFinished, WatchSnapshot } from "../watch/types";
import type { RSSAddProblem, RSSSnapshot } from "../rss/types";
import { typed } from "../sessions/typing";

/** Not the plugin's own `register`: on X11 it can stop the whole app (see `hold_shortcut`). */
async function holdShortcut(accelerator: string, handler: (event: ShortcutEvent) => void) {
  const heard = new Channel<ShortcutEvent>();
  heard.onmessage = handler;
  await invoke("hold_shortcut", { accelerator, handler: heard });
}

export interface MirrorFrame {
  html: string;
  styles: string[];
  css: string;
  width: number;
  height?: number;
  edgeGap?: number;
  position?: { x: number; y: number };
  hit: HitRect;
  taskbar?: boolean;
  taskbarSide?: "left" | "right";
  taskbarAlign?: "apps" | "edge";
  taskbarOffset?: number;
}
export const inTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

/** The `--shortcut` listeners of the permission keys held now. */
const permissionKeyListeners = new Map<string, UnlistenFn>();

/** One waiting ask as the sessions' tray menu lists it (#331). */
export interface TrayAsk {
  session: string;
  request: string;
  /** The session's name, then what it asks. */
  title: string;
  /** Allow and Deny in the menu where the island's queue answers in place; Open otherwise. */
  decides: boolean;
}

/** What the sessions' own tray icon shows (#331; tray.rs TraySessions). */
export interface TraySessionsModel {
  visible: boolean;
  waiting: number;
  /** The icon's name, the tooltip it is made with. */
  name: string;
  /**
   * What the pointer reads, and Narrator after the icon's name: the name at
   * rest, the state otherwise. Linux has no tooltip, so the menu's first line says it.
   */
  tooltip: string;
  /** Beside the icon where the desktop shows it (Linux): the count from two. */
  label: string;
  header: string;
  asks: TrayAsk[];
  openSessions: string;
  settings: string;
  allow: string;
  deny: string;
  openAsk: string;
}

/** A choice made in the sessions' tray menu, handed to the island (#331). */
export type TraySessionsAction =
  { kind: "open" } | { kind: "allow" | "deny" | "openAsk"; session: string; request: string };

/**
 * The panel's own size in a window larger than it, and the edge it hangs
 * from: a Wayland layer surface keeps one size (sessions_panel.rs).
 */
export interface SessionsPanelFrame {
  width: number;
  height: number;
  bottom: boolean;
}

/** The tray panel shown or hidden, and the session its page shows, for the island (#331). */
export interface SessionsPanelState {
  visible: boolean;
  focused: string | null;
}

export interface AttentionContext {
  canAutoPresent: boolean;
  fullscreen: boolean;
  busy: boolean;
}

/** A rect in window CSS pixels; radii round its top and bottom corners. */
export interface HitRect {
  x: number;
  y: number;
  width: number;
  height: number;
  topRadius: number;
  bottomRadius: number;
  /** A notch's top corners flare out of the rect; only a window cut to the drawing (X11) needs them. */
  ears?: { width: number; rise: number };
  /** Each corner's radius, in place of the two above: an island on a side edge is rounded away from it only. */
  corners?: Corners;
}

export interface Corners {
  topLeft: number;
  topRight: number;
  bottomRight: number;
  bottomLeft: number;
}

export interface PointerEvent {
  inside: boolean;
  x: number;
  y: number;
}

async function call<T>(command: string, args?: Record<string, unknown>): Promise<T | undefined> {
  if (!inTauri) return undefined;
  return invoke<T>(command, args);
}

/** Why a voice reply could not start or went wrong (voice/mod.rs Problem). */
export type VoiceProblem = "noMicrophone" | "microphoneDenied" | "modelMissing" | "failed" | "busy";

/** The speech model on this PC (voice/model.rs Status). */
export interface VoiceModel {
  phase: "missing" | "downloading" | "ready" | "failed";
  downloaded: number;
  size: number;
  error: string | null;
}

/** How a recording finished (recorder/mod.rs Ended). */
export interface RecordingEnded {
  path: string | null;
  folder: string | null;
  seconds: number;
  missingSound: boolean;
  error: string | null;
}

/** A system sound that can stand in for the chime (sound.rs). */
export interface SoundChoice {
  id: string;
  name: string;
}

export interface SoundPack {
  id: string;
  name: string;
  events: import("../sessions/soundPreferences").SoundEventKind[];
}

export const bridge = {
  /** Voice replies: speech recognized on this PC (src-tauri/src/voice). */
  voice: {
    /** The recording's id; rejects with a VoiceProblem. */
    start: (language: string) => call<number>("voice_start", { language }),
    stop: (id: number) => call<void>("voice_stop", { id }),
    cancel: (id: number) => call<void>("voice_cancel", { id }),
    onLevel(handler: (e: { id: number; level: number }) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<{ id: number; level: number }>("voice://level", (e) => handler(e.payload));
    },
    onPartial(handler: (e: { id: number; text: string }) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<{ id: number; text: string }>("voice://partial", (e) => handler(e.payload));
    },
    onFinal(handler: (e: { id: number; text: string }) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<{ id: number; text: string }>("voice://final", (e) => handler(e.payload));
    },
    onError(handler: (e: { id: number; problem: VoiceProblem }) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<{ id: number; problem: VoiceProblem }>("voice://error", (e) => handler(e.payload));
    },
    /** Windows' microphone privacy page, or its sound page for input devices. */
    openWindowsSettings: (page: "microphone" | "sound") => call<boolean>("voice_open_settings", { page }),
    model: () => call<VoiceModel>("voice_model_status"),
    downloadModel: () => call<VoiceModel>("voice_model_download"),
    deleteModel: () => call<VoiceModel>("voice_model_delete"),
    onModel(handler: (model: VoiceModel) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<VoiceModel>("voice://model", (e) => handler(e.payload));
    },
    /** The hold-to-talk shortcut; the handler hears it go down and up. */
    registerKey: async (accelerator: string, handler: (event: ShortcutEvent) => void) => {
      if (inTauri) await holdShortcut(accelerator, handler);
    },
    unregisterKey: async (accelerator: string) => {
      if (inTauri) await unregister(accelerator);
    },
  },
  microphone: {
    snapshot: () => call<MicrophoneSnapshot>("microphone_snapshot"),
    onSnapshot(handler: (snapshot: MicrophoneSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<MicrophoneSnapshot>("microphone://snapshot", (event) => handler(event.payload));
    },
  },
  attention: {
    current: async (): Promise<AttentionContext> =>
      (await call<AttentionContext>("attention_context")) ?? {
        canAutoPresent: !inTauri,
        fullscreen: false,
        busy: inTauri,
      },
    compactSessions: (on: boolean) => call("attention_compact_sessions", { on }),
    onContext(handler: (context: AttentionContext) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<AttentionContext>("island://attention-context", (event) => handler(event.payload));
    },
  },
  /** `rects` take the pointer. `drawn` is what is on screen now when that is less (the window is cut to it on X11). */
  setHitRects: (rects: HitRect[], drawn?: HitRect[]) => call("island_set_hit_rects", { rects, drawn: drawn ?? null }),
  setCapture: (capture: boolean) => call("island_set_capture", { capture }),
  /** Whether the page hears of a pointer that only passes close by the island (`onBrushed`). */
  setBrushed: (brushed: boolean) => call("island_set_brushed", { brushed }),
  /** The strip maximized windows leave free for the closed island, in CSS pixels; null for none (Linux). */
  setRoom: (height: number | null) => call("island_set_room", { height }),
  /** What the other displays' mirrors draw; null draws nothing. */
  setMirrorFrame: (frame: MirrorFrame | null) => call("island_mirror_update", { frame }),
  mirroring: () => call<boolean>("island_mirroring"),
  onMirroring(handler: (on: boolean) => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen<boolean>("island://mirroring", (e) => handler(e.payload));
  },
  /** A mirror on another display was clicked, and the island has moved there. */
  onOpenHere(handler: () => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen("island://open-here", () => handler());
  },
  /** A monitor, resolution or scale changed and the window was placed again. */
  onDisplayChanged(handler: () => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen("island://display-changed", () => handler());
  },
  /** Opens Settings, on `page` when given ("about"). */
  /** A page of Settings, and one of its sections brought into view. */
  openSettings: (page?: string, section?: string) => call("open_settings", { page, section }),
  /** Lets the window take the keyboard (and takes it now when `take`), or gives it back. */
  setFocusable: (focusable: boolean, take: boolean) => call("island_set_focusable", { focusable, take }),
  /** `openbar notify` and `openbar ask` (#410; external/island.rs). */
  external: {
    items: () => call<ExternalItem[]>("external_items"),
    onItems(handler: (items: ExternalItem[]) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<ExternalItem[]>("external://items", (e) => handler(e.payload));
    },
    /** A question's choice, or none to close it; a notice clicked away. */
    answer: (id: string, answer: string | null) => call<boolean>("external_answer", { id, answer }),
  },
  sessions: {
    registerPermissionKey: async (key: "y" | "n" | "always", handler: (event: ShortcutEvent) => void) => {
      if (!inTauri) return;
      const accelerator = key === "always" ? "Control+T" : `Control+${key.toUpperCase()}`;
      // `openbar --shortcut Ctrl+Y`, bound in a Wayland compositor that keeps the keys to itself.
      const outside = await listen<string>("sessions://permission-key", (e) => {
        if (e.payload === key) handler({ shortcut: accelerator, id: 0, state: "Pressed" });
      });
      permissionKeyListeners.get(key)?.();
      permissionKeyListeners.set(key, outside);
      await holdShortcut(accelerator, handler);
    },
    unregisterPermissionKey: async (key: "y" | "n" | "always") => {
      if (!inTauri) return;
      permissionKeyListeners.get(key)?.();
      permissionKeyListeners.delete(key);
      await unregister(key === "always" ? "Control+T" : `Control+${key.toUpperCase()}`);
    },
    onSnapshot(handler: (s: Snapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<Snapshot>("sessions://snapshot", (e) => handler(e.payload));
    },
    onEvent(handler: (e: SessionEvent) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<SessionEvent>("sessions://event", (e) => handler(e.payload));
    },
    acknowledge: (sessionId: string) => call("sessions_acknowledge", { sessionId }),
    /** Sessions that ended in the last `days` days (#332). */
    recent: (days: number) => call<RecentSession[]>("sessions_recent", { days }),
    /** Brings one back; None once started, else why not (service.rs sessions_recent_resume). */
    recentResume: (
      key: string,
      mode: "terminal" | "background" | "fork",
      folder?: "recreate" | "root",
      prompt?: string,
    ) => call<string | null>("sessions_recent_resume", { key, mode, folder: folder ?? null, prompt: prompt ?? null }),
    recentOpenFolder: (key: string) => call<boolean>("sessions_recent_open_folder", { key }),
    recentCommand: (key: string) => call<string | null>("sessions_recent_command", { key }),
    /**
     * The open session page (null for the list), so Codex keeps that thread
     * joined and the snapshots carry that session's conversation to this page.
     */
    focus: (sessionId: string | null) => call("sessions_focus", { sessionId }),
    /** A plan's allow can name the mode it is approved into. */
    decide: (
      sessionId: string,
      requestId: string,
      decision: Decision,
      planMode?: PlanMode,
      revision?: string,
      inspectionToken?: string,
      /** Allow all's click and the row's name, so the app lists the ask once it went through (#281). */
      batch?: BatchClick,
    ) =>
      call<boolean>("sessions_decide", {
        sessionId,
        requestId,
        decision,
        planMode: planMode ?? null,
        revision: revision ?? null,
        inspectionToken: inspectionToken ?? null,
        batch: batch ?? null,
      }),
    /** The asks Allow all answered, newest first (#281). */
    batchApprovals: () => call<import("../sessions/types").BatchApproval[]>("sessions_batch_approvals"),
    clearBatchApprovals: () => call("sessions_clear_batch_approvals"),
    onBatchApprovals(handler: () => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen("sessions://batch-approvals", () => handler());
    },
    inspectCommand: (sessionId: string, requestId: string, revision: string) =>
      call<import("../sessions/types").CommandInspection | null>("sessions_inspect_command", {
        sessionId,
        requestId,
        revision,
      }),
    closeInspection: (token: string) => call("sessions_close_inspection", { token }),
    answer: (sessionId: string, requestId: string, answers: Record<string, string | string[]>) =>
      call<boolean>("sessions_answer", { sessionId, requestId, answers }),
    /** The page's switch on a session the limit stopped (#511). */
    setAutoContinue: (sessionId: string, on: boolean) => call<boolean>("sessions_set_auto_continue", { sessionId, on }),
    /** null when delivered. */
    reply: (sessionId: string, text: string, images: string[]) =>
      typed(call<ReplyFailure | null>("sessions_reply", { sessionId, text, images })),
    /** null when Escape was sent: why not otherwise (#309). */
    stop: (sessionId: string) => typed(call<"waiting" | "unreachable" | "idle" | null>("sessions_stop", { sessionId })),
    /** Ends a command the session left running (#440); null when done, else why not. */
    stopRunning: (sessionId: string, taskId: string) =>
      typed(call<"missing" | "unreachable" | null>("sessions_stop_running", { sessionId, taskId })),
    compact: (sessionId: string, instructions: string) =>
      typed(call<ReplyFailure | "working" | null>("sessions_compact", { sessionId, instructions })),
    attachImage: (dataUrl: string) => call<ReplyAttachment>("sessions_attach_image", { dataUrl }),
    clipboardImages: () => call<ReplyAttachment[]>("sessions_clipboard_images"),
    /** The pictures the agent made in the last turn, while the session rests (#659). */
    turnPictures: (sessionId: string) => call<TurnPicture[]>("sessions_turn_pictures", { sessionId }),
    /** One of them, read now; null when it is gone or is no picture. */
    turnPicture: (sessionId: string, path: string) =>
      call<{ image: string; changed: boolean } | null>("sessions_turn_picture", { sessionId, path }),
    /** Whether it could be: `png` is the picture to copy, as a data URL. */
    turnPictureAct: (sessionId: string, path: string, action: "open" | "copy" | "reveal", png: string | null = null) =>
      call<boolean>("sessions_turn_picture_act", { sessionId, path, action, png }),
    /** Settings › Sessions, where the JetBrains bridge plugin goes in (#329). */
    openBridgeSettings: () => call("sessions_open_bridge_settings"),
    /** What Open came to: "detached" when the session's tmux, zellij or Herdr has no terminal attached (#235, #328). */
    open: (sessionId: string) => call<"opened" | "missing" | "detached">("sessions_open", { sessionId }),
    /** An agent team's teammate: its own pane, or its lead (#311). */
    teammateOpen: (sessionId: string, name: string) =>
      call<"opened" | "missing" | "detached">("sessions_teammate_open", { sessionId, name }),
    /** Types into a teammate's own pane (#311); null when sent, else why not. */
    teammateReply: (sessionId: string, name: string, text: string) =>
      typed(call<string | null>("sessions_teammate_reply", { sessionId, name, text })),
    /** Attaches that tmux, zellij or Herdr in a new terminal window. */
    attach: (sessionId: string) => call<boolean>("sessions_attach", { sessionId }),
    /** Mutes or hides one session, or with null lets it be heard again (#310). */
    quiet: (sessionId: string, mode: "mute" | "hide" | null) => call<void>("sessions_quiet", { sessionId, mode }),
    /** Whether every one of these sessions shows in front in its own terminal tab (#210). */
    terminalShown: (sessionIds: string[]) => call<boolean>("sessions_terminal_shown", { sessionIds }),
    /** What went wrong, or null. */
    stopBackground: (sessionId: string) => call<string | null>("sessions_background_stop", { sessionId }),
    removeBackground: (sessionId: string, anyway = false) =>
      call<import("../sessions/types").WorktreeRemoval>("sessions_background_remove", { sessionId, anyway }),
    /** What new worktrees of a folder's repository get (#639); null outside one. */
    worktreeSetup: (folder: string, configHome: string | null) =>
      call<import("../sessions/types").WorktreeSetupOverview | null>("sessions_worktree_setup", { folder, configHome }),
    worktreeSetupSave: (root: string, copy: string[], command: string, configHome: string | null) =>
      call<import("../sessions/types").WorktreeSetupOverview | null>("sessions_worktree_setup_save", {
        root,
        copy,
        command,
        configHome,
      }),
    /** Whether an agent already uses the folder, so a new session gets its own copy (#686). */
    folderUse: (folder: string) => call<import("../sessions/types").FolderUse>("sessions_folder_use", { folder }),
    removeWorktree: (sessionId: string, anyway = false) =>
      call<import("../sessions/types").WorktreeRemoval>("sessions_worktree_remove", { sessionId, anyway }),
    worktreeBranch: (sessionId: string) => call<string | null>("sessions_worktree_branch", { sessionId }),
    openWorktree: (sessionId: string) => call<boolean>("sessions_worktree_open", { sessionId }),
    /** Which step finishing the work is at (#618); `online` asks GitHub for its pull request. */
    finishStatus: (sessionId: string, name: string, online: boolean) =>
      call<import("../sessions/finish").FinishStatus | null>("sessions_finish_status", { sessionId, name, online }),
    finishChanges: (sessionId: string) =>
      call<import("../sessions/types").FileDiff[] | null>("sessions_finish_changes", { sessionId }),
    /** The new commit; rejects with a FinishProblem. */
    finishCommit: (sessionId: string, head: string, files: string[], message: string, branch: string | null) =>
      invoke<string>("sessions_finish_commit", { sessionId, head, files, message, branch }),
    finishOpenPr: (sessionId: string, head: string, branch: string | null) =>
      invoke<import("../sessions/finish").FinishOpened>("sessions_finish_open_pr", { sessionId, head, branch }),
    /** The end of a failed check's log. */
    finishLog: (sessionId: string, check: string) => invoke<string>("sessions_finish_log", { sessionId, check }),
    finishCleanUp: (sessionId: string, head: string, anyway: boolean) =>
      invoke<null>("sessions_finish_clean_up", { sessionId, head, anyway }),
    finishKeep: (sessionId: string, head: string) => invoke<null>("sessions_finish_keep", { sessionId, head }),
    /** A step was taken, here or on the phone. */
    onFinish(handler: () => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<string>("sessions://finish", () => handler());
    },
    /** null when a stopped session keeps no output. */
    backgroundLogs: (sessionId: string) => call<string | null>("sessions_background_logs", { sessionId }),
    recentFolders: () => call<RecentFolder[]>("sessions_recent_folders"),
    /** The Claude accounts on this PC and whether each holds the hooks (#216). */
    accounts: () => call<import("../sessions/types").ClaudeAccount[]>("claude_accounts_status"),
    pickFolder: () => call<string | null>("sessions_pick_folder"),
    /** What went wrong, or null. */
    start: (
      folder: string,
      configHome: string | undefined,
      prompt: string,
      background: boolean,
      agent: import("../sessions/types").Provider = "claude",
      model: string | null = null,
      sameFolder = false,
      safeCommands: string[] = [],
      effort: string | null = null,
      images: string[] = [],
    ) =>
      call<string | null>("sessions_start", {
        folder,
        configHome: configHome ?? null,
        prompt,
        background,
        agent,
        model,
        effort,
        sameFolder,
        safeCommands,
        images,
      }),
    /** Start later (#512): the id, or null when the time passed or the list is full. `at` in seconds. */
    schedule: (request: import("../sessions/types").StartRequest, at: number, limitReset: boolean) =>
      call<string | null>("sessions_schedule_start", { request, at, limitReset }),
    scheduleUpdate: (id: string, at: number, limitReset: boolean, prompt: string) =>
      call<boolean>("sessions_schedule_update", { id, at, limitReset, prompt }),
    /** Cancel, or Skip on a missed start. */
    scheduleCancel: (id: string) => call<boolean>("sessions_schedule_cancel", { id }),
    /** What went wrong, as `start` says, or null once started. */
    scheduleStartNow: (id: string) => call<string | null>("sessions_schedule_start_now", { id }),
    /** Try again on a start whose setup failed (#639). */
    scheduleSetUpAgain: (id: string) => call<boolean>("sessions_schedule_set_up_again", { id }),
    /** Send when done (#512): the id, or null when it couldn't be queued. */
    queuePrompt: (sessionId: string, text: string) => call<string | null>("sessions_queue_prompt", { sessionId, text }),
    queuedEdit: (id: string, text: string) => call<boolean>("sessions_queued_edit", { id, text }),
    queuedRemove: (id: string) => call<boolean>("sessions_queued_remove", { id }),
    /** The safe commands a folder suggests for New session (#270). */
    safeCommands: (folder: string) =>
      call<import("../sessions/newSessionChoices").SafeEntry[]>("sessions_safe_commands", { folder }),
    /** Grok CLI's models, as it lists them; empty while it doesn't say (#602). */
    grokModels: () => call<import("../sessions/types").NewSessionModel[]>("sessions_grok_models"),
    newModels: (configHome: string | undefined) =>
      call<import("../sessions/types").NewSessionModels>("sessions_new_models", { configHome: configHome ?? null }),
  },
  music: {
    queueAlbum: (albumId: number) => call<unknown>("music_queue_album", { albumId }),
    queueArtwork: (title: string, artist: string) => call<unknown>("music_queue_artwork", { title, artist }),
    queue: (source: string, title: string, open: boolean) =>
      call<import("../music/queueStore").QueueSnapshot>("music_queue", { source, title, open }),
    selectSource: (source: string | null) => call<void>("music_select_source", { source }),
    players: () => call<import("../music/types").Source[]>("music_players"),
    watchLevels: (on: boolean) => call<void>("music_watch_levels", { on }),
    onLevels(handler: (frame: import("../music/audioLevels").AudioLevels) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<import("../music/audioLevels").AudioLevels>("music://levels", (e) => handler(e.payload));
    },
    now: () => call<NowPlaying | null>("music_now"),
    onNowPlaying(handler: (n: NowPlaying) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<NowPlaying>("music://now-playing", (e) => handler(e.payload));
    },
    command: (command: MusicCommand, source?: string) => call<boolean>("music_command", { command, source }),
    seek: (seconds: number, source?: string) => call<boolean>("music_seek", { seconds, source }),
    shuffle: (on: boolean, source?: string) => call<boolean>("music_shuffle", { on, source }),
    volume: (source: string, level?: number) => call<number>("music_volume", { source, level: level ?? null }),
    openPlayer: (source: string) => call<boolean>("music_open_player", { source }),
  },
  notifications: {
    openPrivacySettings: () => call<boolean>("notifications_open_privacy_settings"),
    inbox: () => call<Inbox>("notifications_inbox"),
    onInbox(handler: (i: Inbox) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<Inbox>("notifications://inbox", (e) => handler(e.payload));
    },
    onNew(handler: (i: Item) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<Item>("notifications://new", (e) => handler(e.payload));
    },
    requestAccess: () => call<Access>("notifications_request_access"),
    dismiss: (id: number) => call<Inbox>("notifications_dismiss", { id }),
    clear: () => call<Inbox>("notifications_clear"),
    open: (aumid: string) => call<boolean>("notifications_open", { aumid }),
    sendDiscord: (id: number, text: string) => call<void>("notifications_send_discord", { id, text }),
  },
  downloads: {
    snapshot: () => call<DownloadSnapshot>("downloads_snapshot"),
    open: (id: string) => call<boolean>("downloads_open", { id }),
    reveal: (id: string) => call<boolean>("downloads_reveal", { id }),
    /** False when the file is gone or the shelf is off or full. */
    addToShelf: (id: string) => call<boolean>("downloads_add_to_shelf", { id }),
    openFolder: (folder: string) => call<boolean>("downloads_open_folder", { folder }),
    /** A folder the person picks; null when they cancel. */
    chooseFolder: (title: string) => call<string | null>("downloads_choose_folder", { title }),
    onSnapshot(handler: (snapshot: DownloadSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<DownloadSnapshot>("downloads://snapshot", (event) => handler(event.payload));
    },
  },
  system: {
    /** Null until the monitor has probed what the PC can read. */
    snapshot: () => call<SystemSnapshot | null>("system_monitor_snapshot"),
    /** Samples run only while the page is open; `detail` adds its process list. */
    watch: (visible: boolean, detail: MetricKind | null) => call("system_monitor_watch", { visible, detail }),
    onSnapshot(handler: (snapshot: SystemSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<SystemSnapshot>("system://snapshot", (event) => handler(event.payload));
    },
    /** Asks Windows once for the per-app network list (system_monitor.rs Approval). */
    approveNetwork: () => call<"approved" | "declined" | "busy">("system_network_approve"),
    speedTest: () => call<SpeedTestState>("speed_test_state"),
    /** Starts the network detail's speed test unless one is running. */
    startSpeedTest: () => call<SpeedTestState>("speed_test_start"),
    onSpeedTest(handler: (state: SpeedTestState) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<SpeedTestState>("speedtest://state", (event) => handler(event.payload));
    },
  },
  calendar: {
    downloadGoogle: (address: string) => call<string>("calendar_download_google", { address }),
    importEvents: (events: ImportedEvent[], source: CalendarImportSource) =>
      call<CalendarSnapshot>("calendar_import_events", { events, source }),
    listImports: () => call<ImportedCalendar[]>("calendar_list_imports"),
    deleteImport: (id: string) => call<CalendarSnapshot>("calendar_delete_import", { id }),
    saveEvent: (draft: EventDraft) => call<CalendarSnapshot>("calendar_save_event", { draft }),
    deleteEvent: (id: string) => call<CalendarSnapshot>("calendar_delete_event", { id }),
    snapshot: () => call<CalendarSnapshot>("calendar_snapshot"),
    onSnapshot(handler: (snapshot: CalendarSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<CalendarSnapshot>("calendar://events", (event) => handler(event.payload));
    },
    /** The month grid's days to read besides the coming week, or null for the week alone; answers once read. */
    showRange: (range: { start: number; end: number } | null) =>
      call<CalendarSnapshot>("calendar_show_range", { start: range?.start ?? null, end: range?.end ?? null }),
    /** Windows' consent prompt, asked off the UI thread. */
    requestAccess: () => call<CalendarAccess>("calendar_request_access"),
    /** The appointment in the default calendar app, or the app itself without one. */
    open: (localId: string | null, instanceStart: number | null) =>
      call<boolean>("calendar_open", { localId, instanceStart }),
    openPrivacySettings: () => call<boolean>("calendar_open_privacy_settings"),
  },
  files: {
    snapshot: () => call<FilesSnapshot>("files_snapshot"),
    onShelf(handler: (snapshot: FilesSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<FilesSnapshot>("files://shelf", (e) => handler(e.payload));
    },
    onZip(handler: (zip: ZipStatus) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<ZipStatus>("files://zip", (e) => handler(e.payload));
    },
    /** A drag over the island: entering, leaving, or dropped (and whether it landed). */
    onDrag(handler: (drag: DragPhase) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<DragPhase>("files://drag", (e) => handler(e.payload));
    },
    /** Every file an action reached for is gone. */
    onMissing(handler: () => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen("files://missing", () => handler());
    },
    remove: (ids: string[]) => call("files_remove", { ids }),
    createFolder: (title: string) => call<boolean>("files_create_folder", { title }),
    moveItems: (ids: string[], folderId: string | null) => call<boolean>("files_move_items", { ids, folderId }),
    dissolveFolder: (id: string) => call("files_dissolve_folder", { id }),
    clear: () => call("files_clear"),
    togglePin: (id: string) => call("files_toggle_pin", { id }),
    open: (ids: string[]) => call("files_open", { ids }),
    openWithApps: (ids: string[]) => call<OpenWithApp[]>("files_open_with_apps", { ids }),
    openWith: (ids: string[], handler: string) => call("files_open_with", { ids, handler }),
    reveal: (ids: string[]) => call("files_reveal", { ids }),
    revealOutputs: () => call("files_reveal_outputs"),
    share: (ids: string[]) => call<boolean>("files_share", { ids }),
    /** A native drag of these tiles; resolves once dropped, true when a destination took them. */
    dragOut: (ids: string[]) => call<boolean>("files_drag_out", { ids }),
    /** Asks where to save, then starts the job; true when it started. */
    zip: (ids: string[], title: string) => call<boolean>("files_zip", { ids, title }),
    cancelZip: () => call("files_zip_cancel"),
    kind: (path: string) => call<string | null>("files_kind", { path }),
  },
  agents: {
    snapshot: () => call<AgentSnapshot>("agents_snapshot"),
    onSnapshot(handler: (snapshot: AgentSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<AgentSnapshot>("agents://snapshot", (event) => handler(event.payload));
    },
    onEvent(handler: (event: AgentEvent) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<AgentEvent>("agents://event", (event) => handler(event.payload));
    },
    /** The AI page is on screen: Claude's limits are checked every minute instead of five. */
    pageVisible: (visible: boolean) => call("agents_page_visible", { visible }),
    /** Codex's banked resets, read again when stale (or now when `force`). */
    refreshResets: (force: boolean) => call("agents_resets_refresh", { force }),
    /** Spends one banked reset. Only ever behind the Resets card's confirmation. */
    redeemReset: () => call<RedeemOutcome>("agents_resets_redeem"),
    /** Checks an added Codex home now, or every one. */
    refreshCodexAccount: (id: string | null) => call("agents_codex_refresh", { id }),
    refreshClaudeAccount: (id: string) => call("agents_claude_account_refresh", { id }),
    /** Checks Grok's plan and the xAI API team now (#602). */
    refreshGrok: () => call("agents_grok_refresh"),
    /** Keeps an xAI management key once xAI answered it; why it could not, or null. */
    addXaiKey: (key: string) => call<GrokTeamFailure | null>("agents_xai_key_add", { key }),
    removeXaiKey: () => call<GrokTeamFailure | null>("agents_xai_key_remove"),
    /** The usual Codex home and the `.codex-<name>` homes beside it, with new ids. */
    discoverCodexHomes: (defaultName: string) => call<CodexProfile[]>("agents_codex_discover", { defaultName }),
    /** A folder the person picks; null when they cancel. */
    chooseCodexHome: (title: string, defaultName: string) =>
      call<{ name: string; directory: string } | { invalid: true } | null>("agents_codex_choose_folder", {
        title,
        defaultName,
      }),
  },
  shell: {
    /** A PNG data URL: the file's icon, or its thumbnail when `thumbnail`. */
    icon: (path: string, size: number, thumbnail = false) =>
      call<string | null>("shell_icon", { path, size, thumbnail }),
    /** Task Manager, or the running one brought forward; false when it couldn't be started. */
    openTaskManager: () => call<boolean>("shell_open_task_manager"),
  },
  sound: {
    /** Plays a system sound from `list`, or Openbar's chime. */
    play: (sound?: string, volume?: number) =>
      call<boolean>("sound_play", { sound: sound || null, volume: volume ?? null }),
    stopSession: () => call("sound_session_stop"),
    /** The system's sounds that can stand in for the chime. */
    list: () => call<SoundChoice[]>("sound_list"),
    packs: () => call<SoundPack[]>("sound_pack_list"),
    importPack: (folder: boolean) => call<SoundPack | null>("sound_pack_import", { folder }),
    removePack: (id: string) => call<void>("sound_pack_remove", { id }),
    /** The chime every 2 s for up to 5 min, until turned off (timer, watch). */
    alarm: (key: string, on: boolean) => call("sound_alarm", { key, on }),
  },
  timer: {
    /** Windows' interrupt time in ms: monotonic, and it counts sleep. */
    now: () => call<number>("timer_now_ms"),
    /** Raises `timer://due` after `delayMs` of interrupt time (null cancels), however the webview throttles. */
    wake: (delayMs: number | null) => call("timer_wake", { delayMs }),
    onDue(handler: () => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen("timer://due", () => handler());
    },
  },
  audio: {
    state: () => call<AudioState>("audio_state"),
    onState(handler: (state: AudioState) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<AudioState>("audio://state", (e) => handler(e.payload));
    },
    /** The output level moved without the island (keys, the system flyout, another app). */
    onVolumeChanged(handler: (level: { volume: number; muted: boolean }) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<{ volume: number; muted: boolean }>("audio://volume-changed", (e) => handler(e.payload));
    },
    setOutput: (volume?: number, muted?: boolean) =>
      call("audio_set_output", { volume: volume ?? null, muted: muted ?? null }),
    setInput: (volume?: number, muted?: boolean) =>
      call("audio_set_input", { volume: volume ?? null, muted: muted ?? null }),
    /** Makes the device the default for every role. */
    setDefault: (id: string) => call("audio_set_default", { id }),
    setApp: (key: string, volume?: number, muted?: boolean) =>
      call("audio_set_app", { key, volume: volume ?? null, muted: muted ?? null }),
    /** The mixer page shows: apps and their peaks are read four times a second. */
    watchApps: (on: boolean) => call("audio_watch_apps", { on }),
    /** Mic Mute on every microphone; undefined toggles. Resolves to the new state. */
    micMute: (muted?: boolean) => call<boolean>("mic_mute_set", { muted: muted ?? null }),
    /** Audio priority: a list's automatic switching, or its new order (outputs, else microphones). */
    setPriority: (output: boolean, change: { enabled?: boolean; ids?: string[] }) =>
      call("audio_priority_set", { output, enabled: change.enabled ?? null, ids: change.ids ?? null }),
    /** A shortcut field records: the output switcher lets go of its shortcut meanwhile. */
    switcherRecording: (on: boolean) => call("audio_switcher_recording", { on }),
  },
  keepAwake: {
    state: () => call<KeepAwakeState>("keep_awake_state"),
    onState(handler: (state: KeepAwakeState) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<KeepAwakeState>("keepawake://state", (e) => handler(e.payload));
    },
    /** On for the duration picked in Settings, or off. */
    toggle: () => call<KeepAwakeState>("keep_awake_toggle"),
    /** Minutes starts a session (0 = until turned off); null ends it. */
    set: (minutes: number | null) => call<KeepAwakeState>("keep_awake_set", { minutes }),
  },
  tray: {
    batteryWarning: (level: "none" | "early" | "low", percent: number | null) =>
      call<void>("tray_battery_warning", { level, percent }),
    /** A Santa hat on the icon by the clock, in the holidays. */
    hat: (on: boolean) => call<void>("tray_hat", { on }),
    /** The sessions' own icon (#331): shown or not, its tooltip and its menu. */
    sessions: (model: TraySessionsModel) => call<void>("tray_sessions_update", { model }),
    /** Its pictures, as PNG: the face with or without the dot, and the dot swollen for the pulse. */
    sessionsIcon: (icon: number[], pulse: number[] | null) => call<void>("tray_sessions_icon", { icon, pulse }),
    /** The dot breathes a few times for a new ask. */
    sessionsPulse: () => call<void>("tray_sessions_pulse"),
    onSessionsAction(handler: (action: TraySessionsAction) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<TraySessionsAction>("tray://sessions-action", (e) => handler(e.payload));
    },
  },
  /** The panel the sessions' tray icon opens (#331; sessions_panel.rs). */
  sessionsPanel: {
    /** Whether it shows and on which session, asked as its page loads after the window's first showing. */
    current: () =>
      call<{
        visible: boolean;
        focus: { session: string; request: string | null } | null;
        frame: SessionsPanelFrame | null;
      }>("sessions_panel_current"),
    /** Opens it, on a session's page when `focus` names one. */
    show: (focus: { session: string; request: string | null } | null, takeFocus = true) =>
      call<void>("sessions_panel_show", { focus, takeFocus }),
    hide: () => call<void>("sessions_panel_hide"),
    /** Its height around a list this tall, or the full panel for null. */
    fit: (height: number | null) => call<void>("sessions_panel_fit", { height }),
    setEnlarged: (on: boolean) => call<void>("sessions_panel_set_enlarged", { on }),
    /** Kept open while a dialog of its own (a file picker) has the keyboard. */
    setPinned: (on: boolean) => call<void>("sessions_panel_set_pinned", { on }),
    onVisible(handler: (visible: boolean) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<boolean>("sessions-panel://visible", (e) => handler(e.payload));
    },
    /** The session to open on, sent with the panel's showing. */
    onFocus(handler: (focus: { session: string; request: string | null } | null) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<{ session: string; request: string | null } | null>("sessions-panel://focus", (e) =>
        handler(e.payload),
      );
    },
    /** Where the panel draws itself in a window larger than it (Wayland). */
    onFrame(handler: (frame: SessionsPanelFrame | null) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<SessionsPanelFrame | null>("sessions-panel://frame", (e) => handler(e.payload));
    },
    /** The panel tells the island what it shows. */
    report: (state: SessionsPanelState) => (inTauri ? emit("sessions-panel://state", state) : Promise.resolve()),
    onState(handler: (state: SessionsPanelState) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<SessionsPanelState>("sessions-panel://state", (e) => handler(e.payload));
    },
  },
  power: {
    battery: () => call<BatteryReading | null>("battery_status"),
    onBattery(handler: (battery: BatteryReading | null) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<BatteryReading | null>("power://battery", (e) => handler(e.payload));
    },
    /** Battery Saver (Energy saver), the Mac's Low Power Mode. */
    saver: () => call<boolean>("power_saver_on"),
    onSaver(handler: (on: boolean) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<boolean>("power://saver", (e) => handler(e.payload));
    },
  },
  session: {
    /** The session was unlocked (WTS_SESSION_UNLOCK). */
    onUnlock(handler: () => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen("session://unlocked", () => handler());
    },
    /** The session was locked (WTS_SESSION_LOCK). */
    onLock(handler: () => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen("session://locked", () => handler());
    },
    /** Seconds since the last keyboard or mouse input; null where unknown. */
    idleSeconds: () => call<number | null>("session_idle_seconds"),
    /** Whether a reminder (#231) waits: locked or display off, and Do Not Disturb (null where unknown). */
    quiet: () => call<{ locked: boolean; dnd: boolean | null }>("session_quiet"),
  },
  mascot: {
    /** Settings asks the island's companion to say hello; answers whether it had room to. */
    async greet(): Promise<boolean> {
      if (!inTauri) return false;
      const answered = new Promise<boolean>((resolve) => {
        const off = listen<boolean>("mascot://greeted", (e) => {
          void off.then((f) => f());
          resolve(e.payload);
        });
        setTimeout(() => {
          void off.then((f) => f());
          resolve(false);
        }, 400);
        void off.then(() => emit("mascot://greet"));
      });
      return answered;
    },
    onGreet(handler: () => boolean): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen("mascot://greet", () => void emit("mascot://greeted", handler()));
    },
  },
  brightness: {
    displays: () => call<BrightnessDisplay[]>("brightness_displays"),
    set: (id: string, value: number) => call("brightness_set", { id, value }),
  },
  capture: {
    list: () => (inTauri ? invoke<RecentCapture[]>("captures_list") : Promise.resolve([])),
    syncSystem: () => call<void>("captures_sync_system"),
    open: (id: string) => call<void>("captures_open", { id }),
    remove: (id: string) => call<void>("captures_remove", { id }),
    clear: () => call<void>("captures_clear"),
    onChanged: (fn: () => void) => (inTauri ? listen("captures://changed", fn) : Promise.resolve(() => {})),
    /** Collapse the island first: the frozen picture is taken right away. */
    /** `page` is the session whose page is open, which a screenshot is offered to first (#659). */
    run: (purpose: CapturePurpose, name: string, page: string | null = null) =>
      call<CaptureOutcome>("capture_run", { purpose, name, page }),
    // The overlay window's side (capture.html).
    session: () => call<CaptureSession | null>("capture_session"),
    pixels: (id: number) => call<ArrayBuffer>("capture_pixels", { id }),
    ready: (id: number) => call("capture_ready", { id }),
    commit: (
      id: number,
      pick: Pick | null,
      purpose?: import("../capture/types").CaptureTool,
      audio?: { system: boolean; microphone: boolean },
    ) => call("capture_commit", { id, pick, purpose: purpose ?? null, audio: audio ?? null }),
    recorder: {
      stop: () => call<void>("recorder_stop"),
      running: () => call<boolean>("recorder_running"),
      reveal: (path: string) => call<void>("recorder_reveal", { path }),
      onStarted: (fn: () => void) => (inTauri ? listen("recorder://started", fn) : Promise.resolve(() => {})),
      onEnded: (fn: (ended: RecordingEnded) => void) =>
        inTauri ? listen<RecordingEnded>("recorder://ended", (e) => fn(e.payload)) : Promise.resolve(() => {}),
    },
  },
  tools: {
    copyText: (text: string) => call("tools_copy_text", { text }),
  },
  toggles: {
    state: () => call<ToggleState>("toggles_state"),
    run: (action: string) => call<void>("toggles_run", { action }),
  },
  scratchpad: {
    load: () => call<ScratchpadDocument | null>("scratchpad_load"),
    save: (document: ScratchpadDocument) => call("scratchpad_save", { document }),
    /** The saved path, or null when the person cancels. */
    export: (name: string, text: string) => call<string | null>("scratchpad_export", { name, text }),
  },
  clipboard: {
    snapshot: () => call<ClipboardSnapshot>("clipboard_snapshot"),
    onHistory(handler: (snapshot: ClipboardSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<ClipboardSnapshot>("clipboard://history", (event) => handler(event.payload));
    },
    /** Puts the entry back on the clipboard; false when Windows wouldn't take it. */
    copy: (id: string) => call<boolean>("clipboard_copy", { id }),
    paste: (id: string) => call<PasteResult>("clipboard_paste", { id }),
    togglePin: (id: string) => call("clipboard_toggle_pin", { id }),
    remove: (id: string) => call("clipboard_remove", { id }),
    move: (id: string, up: boolean) => call("clipboard_move", { id, up }),
    /** Each unpinned entry the confirmation counted, with its copy time. */
    clearRecent: (confirmed: Record<string, number>) => call("clipboard_clear_recent", { confirmed }),
    copyText: (text: string) => call<boolean>("clipboard_copy_text", { text }),
    copyImage: (dataUrl: string) => call<boolean>("clipboard_copy_image", { dataUrl }),
    beep: () => call("clipboard_beep"),
  },
  rss: {
    snapshot: () => call<RSSSnapshot>("rss_snapshot"),
    onSnapshot(handler: (snapshot: RSSSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<RSSSnapshot>("rss://snapshot", (event) => handler(event.payload));
    },
    /** The section is on: feeds are checked every `minutes` (15, 30 or 60). */
    setActive: (active: boolean, minutes: number) => call("rss_set_active", { active, minutes }),
    refresh: () => call("rss_refresh"),
    /** Undefined when added; otherwise why not. */
    add: (url: string) =>
      call("rss_add", { url }).then(
        () => undefined,
        (problem: unknown) => problem as RSSAddProblem,
      ),
    remove: (id: string) => call("rss_remove", { id }),
    rename: (id: string, name: string) => call("rss_rename", { id, name }),
    move: (id: string, by: -1 | 1) => call("rss_move", { id, by }),
    setRead: (ids: string[], read: boolean) => call("rss_set_read", { ids, read }),
    /** Null when the person cancels; the number of feeds added; a problem when the file names none. */
    importOpml: (title: string) =>
      call<number | null>("rss_import_opml", { title }).then(
        (added) => added ?? null,
        (problem: unknown) => problem as RSSAddProblem,
      ),
    exportOpml: (title: string) => call<boolean>("rss_export_opml", { title }),
  },
  watch: {
    snapshot: () => call<WatchSnapshot>("watch_snapshot"),
    onState(handler: (snapshot: WatchSnapshot) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<WatchSnapshot>("watch://state", (event) => handler(event.payload));
    },
    onFinished(handler: (event: WatchFinished) => void): Promise<UnlistenFn> {
      if (!inTauri) return Promise.resolve(() => {});
      return listen<WatchFinished>("watch://finished", (event) => handler(event.payload));
    },
    /** Collapse the island first: the overlay takes the screen at once. True when a watch started. */
    choose: () => call<boolean>("watch_choose"),
    stop: () => call("watch_stop"),
    again: () => call<boolean>("watch_again"),
    /** Only what is given changes; text and numbers as typed, read by Rust in the person's number format. */
    setRule: (rule: { condition?: WatchCondition; text?: string; number?: string }) =>
      call("watch_set_rule", {
        condition: rule.condition ?? null,
        text: rule.text ?? null,
        number: rule.number ?? null,
      }),
    pinLine: (line: number | null) => call("watch_pin_line", { line }),
    /** The page is open: the area is read every second instead of two. */
    pageVisible: (visible: boolean) => call("watch_page_visible", { visible }),
    /** A Windows notification; false when the app has no identity to post it. */
    notify: (title: string, body: string) => call<boolean>("watch_notify", { title, body }),
  },
  onForegroundApp(handler: (name: string) => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen<string>("bar://foreground-app", (e) => handler(e.payload));
  },
  /** The configured global island shortcut. */
  onToggle(handler: () => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen("island://toggle", () => handler());
  },
  onOutsideClick(handler: () => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen("island://outside-click", () => handler());
  },
  onFullscreen(handler: (hidden: boolean) => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen<boolean>("island://fullscreen", (event) => handler(event.payload));
  },
  onPointer(handler: (event: PointerEvent) => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen<PointerEvent>("island://pointer", (e) => handler(e.payload));
  },
  /** Where on the page the pointer passes close by the island; null once it is over the island or away. */
  onBrushed(handler: (at: [x: number, y: number] | null) => void): Promise<UnlistenFn> {
    if (!inTauri) return Promise.resolve(() => {});
    return listen<[number, number] | null>("island://brushed", (e) => handler(e.payload));
  },
};
