// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { useLocale, t, tf } from "../i18n";

import { invoke } from "@tauri-apps/api/core";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { Check, Copy, Grip, Move, Pin, QrCode, Save, Send, Share2, TextSelect, Trash2, X } from "lucide-react";
import { useEffect, useRef, useState, type PointerEvent } from "react";
import { composeWith } from "../sessions/compose";
import { usePlacement } from "../sessions/placement";
import { sendTargets } from "../sessions/sendTargets";
import { useSessions } from "../sessions/store";
import { useVoice } from "../sessions/voice";
import { bridge, inTauri } from "../shared/bridge";
import { onLinux } from "../shared/platform";
import { usePageLayer } from "../island/pageLayer";
import { captureList, useIsland } from "../island/store";
import { runCapture } from "../tools/capture";
import type { Aside, Draft } from "./aside";
import { PreviewCountdown } from "./countdown";
import { DrawingLayer, DrawingTools } from "./Drawing";
import type { Mark, Tool } from "./marks";
import { statusText, type PreviewStatus } from "./messages";
import { type Likely, SendPanel } from "./SendPanel";
import "./preview.css";

export interface Info {
  image: string;
  saved: string | null;
  copied: boolean;
  duration: number;
  dismissOnBlur: boolean;
  pinned: boolean;
  /** The message this screenshot was taken for (#659). */
  draft?: Draft | null;
}

/** The rows its list of sessions opens with: the field that filters them, New session, and the pictures already kept. */
function listRows(pictures: number): number {
  const { sessions, canStart, canStartCodex, startableAgents } = useSessions.getState().snapshot;
  const listed = sendTargets(sessions).length;
  const starts = canStart || canStartCodex || !!startableAgents?.length;
  return listed + (listed > 1 ? 1 : 0) + (starts ? 1 : 0) + (pictures ? 1.5 : 0);
}

/** How long "Sent to …" stays before the preview closes. */
const SENT_FOR = 1100;

export function Preview({
  id,
  embedded = false,
  initialInfo,
  onClosed,
}: {
  id?: string;
  embedded?: boolean;
  initialInfo?: Info;
  onClosed?(): void;
}) {
  useLocale();
  const native = inTauri ? getCurrentWindow() : null;
  const request = <T,>(command: string, args: Record<string, unknown> = {}): Promise<T> => {
    if (inTauri) return invoke<T>(command, { id, ...args });
    if (command === "preview_ready" || command === "preview_close") return Promise.resolve(undefined as T);
    return Promise.reject(t("windows.screenshot-preview.thisActionIsAvailableInTheWindowsApp"));
  };
  const [info, setInfo] = useState<Info | null>(initialInfo ?? null);
  const [pinned, setPinned] = useState(initialInfo?.pinned ?? false);
  const [hovered, setHovered] = useState(false);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState<PreviewStatus>("");
  const displayedStatus = statusText(status);
  const [error, setError] = useState(false);
  const [qr, setQr] = useState<string | null>(null);
  const [ready, setReady] = useState(false);
  // "Send to session" (#659): the list under the picture, and the marks on it.
  const [sending, setSending] = useState(false);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [marks, setMarks] = useState<Mark[]>([]);
  const [tool, setTool] = useState<Tool | null>(null);
  const [sentTo, setSentTo] = useState<string | null>(null);
  const picture = useRef<HTMLImageElement>(null);
  const offers = usePlacement((s) => s.inIsland || s.inTray);
  const running = useSessions((s) => sendTargets(s.snapshot.sessions).length > 0);
  const canStart = useSessions(
    (s) => !!(s.snapshot.canStart || s.snapshot.canStartCodex || s.snapshot.startableAgents?.length),
  );
  const sendable = offers && (running || canStart);
  const state = useRef({ pinned, busy, sending });
  state.current = { pinned, busy, sending };
  const countdown = useRef<PreviewCountdown | null>(null);
  const dragStart = useRef<{ x: number; y: number } | null>(null);

  const report = (e: unknown) => {
    setError(true);
    setStatus(String(e));
  };
  const close = () =>
    request("preview_close")
      .then(() => onClosed?.())
      .catch(report);
  /** Escape steps back: the spoken words, the drawing, the list, then the preview. */
  const back = () => {
    if (useVoice.getState().cancel()) return;
    if (qr !== null) setQr(null);
    else if (state.current.busy || sentTo) return;
    else if (tool) setTool(null);
    else if (sending) leaveSending();
    else void close();
  };
  // Each step back is a layer of its own: the island takes the newest off, then closes.
  usePageLayer(embedded, back);
  usePageLayer(embedded && sending, back);
  usePageLayer(embedded && tool !== null, back);

  // The island opens a preview without the keyboard, and on Linux a click doesn't bring it.
  const takeKeyboard = () => {
    if (embedded) void bridge.setFocusable(true, true);
  };
  const openSending = () => {
    takeKeyboard();
    setError(false);
    setStatus("");
    setSending(true);
    void request("preview_sending", { sending: true }).catch(() => {});
    const rows = listRows(info?.draft?.pictures.length ?? 0);
    if (embedded) useIsland.setState({ captureSending: rows });
    else void request("preview_grow", { added: captureList(rows) }).catch(report);
  };
  const leaveSending = () => {
    setSending(false);
    setTool(null);
    void request("preview_sending", { sending: false }).catch(() => {});
    if (embedded) useIsland.setState({ captureSending: 0 });
    else void request("preview_grow", { added: 0 }).catch(report);
  };
  // A screenshot taken to go with others opens on their message.
  useEffect(() => {
    if (!info?.draft) return;
    setDraft(info.draft);
    setMarks(info.draft.marks ?? []);
    openSending();
  }, [info]);

  const likely = () =>
    inTauri
      ? request<Likely>("preview_sessions").catch(() => ({ open: null, captured: [] }))
      : Promise.resolve({ open: null, captured: [] });

  /** Hands the message to the next preview; the one returned brings it back when none came. */
  const setAside = async (next: Draft, before: Draft): Promise<Aside | null> => {
    if (!inTauri) return null;
    if (embedded) useIsland.setState({ captureAside: id ?? null });
    await request("preview_draft", { draft: next, back: false });
    return async (taken) => {
      if (taken) {
        if (embedded) useIsland.setState({ captureAside: null });
        await request("preview_close").catch(() => {});
        return;
      }
      // The island let go of this preview's page: it opens again on the message as it was.
      await request("preview_draft", { draft: embedded ? before : null, back: true }).catch(report);
      if (embedded && id) useIsland.getState().showCapturePreview(id);
      if (embedded) useIsland.setState({ captureAside: null });
    };
  };
  const another = () => {
    if (state.current.busy) return;
    void runCapture("screenshot");
  };

  const sent = (name: string) => {
    setSentTo(name);
    setTool(null);
    window.setTimeout(() => void close(), SENT_FOR);
  };

  useEffect(() => {
    if (!embedded || useIsland.getState().capturePreview !== id) return;
    useIsland.getState().setHeld(busy || sending);
    return () => {
      if (useIsland.getState().capturePreview === id) useIsland.getState().setHeld(false);
    };
  }, [busy, embedded, id]);

  useEffect(() => {
    let disposed = false;
    if (initialInfo) return;
    request<Info>("preview_info")
      .then((value) => {
        if (!disposed) {
          setInfo(value);
          setPinned(value.pinned);
        }
      })
      .catch(report);
    return () => {
      disposed = true;
    };
  }, []);

  useEffect(() => {
    if (!info || !ready) return;
    const timer = new PreviewCountdown(info.duration, () => {
      void close();
    });
    countdown.current = timer;
    let disposed = false;
    let unlisten: (() => void) | undefined;
    let hadFocus = false;
    native
      ?.onFocusChanged(({ payload: focused }) => {
        if (disposed) return;
        if (focused) hadFocus = true;
        else if (
          hadFocus &&
          info.dismissOnBlur &&
          !state.current.pinned &&
          !state.current.busy &&
          !state.current.sending
        )
          void close();
      })
      .then((off) => {
        if (disposed) off();
        else unlisten = off;
      })
      .catch(report);
    return () => {
      disposed = true;
      timer.dispose();
      countdown.current = null;
      unlisten?.();
    };
  }, [info, ready]);

  useEffect(() => {
    countdown.current?.update(hovered || busy || sending || qr !== null, pinned);
  }, [hovered, busy, sending, pinned, qr, ready]);

  useEffect(() => {
    if (!embedded || useIsland.getState().capturePreview !== id) return;
    useIsland.getState().setHeld(busy || sending);
  }, [sending]);

  const togglePin = async () => {
    if (state.current.busy) return;
    const next = embedded || !state.current.pinned;
    state.current.busy = true;
    setBusy(true);
    countdown.current?.update(true, state.current.pinned);
    try {
      await request("preview_pin", { pinned: next });
      state.current.pinned = next;
      setPinned(next);
      if (embedded) onClosed?.();
    } catch (e) {
      report(e);
    } finally {
      state.current.busy = false;
      setBusy(false);
    }
  };

  const action = async (name: string) => {
    if (state.current.busy) return;
    state.current.busy = true;
    setBusy(true);
    countdown.current?.update(true, state.current.pinned);
    setError(false);
    setStatus(
      name === "qr"
        ? { key: "windows.screenshot-preview.lookingForQRCodes" }
        : name === "text"
          ? { key: "windows.screenshot-preview.readingText" }
          : "",
    );
    try {
      if (name === "share") {
        state.current.pinned = true;
        setPinned(true);
      }
      const result = await request<string>("preview_action", { action: name });
      if (name === "discard") {
        await close();
        return;
      }
      if (name === "qr") {
        setQr(result);
        setStatus({ key: "windows.preview.qRCodeDetected" });
      } else setStatus(result);
    } catch (e) {
      report(e);
    } finally {
      state.current.busy = false;
      setBusy(false);
    }
  };

  const pointerDown = (event: PointerEvent) => {
    if (event.button === 0 && !state.current.busy && !tool) dragStart.current = { x: event.clientX, y: event.clientY };
  };
  const pointerMove = async (event: PointerEvent) => {
    const start = dragStart.current;
    if (!start || !(event.buttons & 1) || state.current.busy) return;
    if (Math.hypot(event.clientX - start.x, event.clientY - start.y) < 5) return;
    dragStart.current = null;
    state.current.busy = true;
    setBusy(true);
    countdown.current?.update(true, state.current.pinned);
    try {
      const accepted = await request<boolean>("preview_drag");
      setError(false);
      setStatus(
        accepted
          ? { key: "windows.screenshot-preview.screenshotDropped" }
          : { key: "windows.screenshot-preview.dragCancelledOrDestinationDidNotAcceptThe" },
      );
    } catch (e) {
      report(e);
    } finally {
      state.current.busy = false;
      setBusy(false);
      // Native OLE takes the mouse, so a DOM pointerleave may never arrive.
      setHovered(false);
    }
  };

  return (
    <main
      className={`shot-preview${embedded ? " shot-preview--embedded" : ""}${sending ? " is-sending" : ""}${tool ? " is-drawing" : ""}${sentTo ? " is-sent" : ""}`}
      onPointerDownCapture={sending ? takeKeyboard : undefined}
      onPointerEnter={() => setHovered(true)}
      onPointerLeave={() => {
        setHovered(false);
      }}
      onKeyDown={(event) => {
        if (busy) return;
        if (event.key === "Escape") {
          event.stopPropagation();
          back();
          return;
        }
        // In the field the keys are the words' own.
        const inField = event.target instanceof HTMLInputElement;
        if (event.ctrlKey && event.key.toLowerCase() === "z" && marks.length && (tool || !inField)) {
          event.preventDefault();
          event.stopPropagation();
          setMarks((now) => now.slice(0, -1));
        }
        if (event.ctrlKey && event.key.toLowerCase() === "c" && qr === null && !inField) {
          event.preventDefault();
          event.stopPropagation();
          void action("copy");
        }
        if (event.ctrlKey && event.key.toLowerCase() === "s") {
          event.preventDefault();
          event.stopPropagation();
          void action("save");
        }
      }}
    >
      {!embedded && (
        <header>
          <button
            className="move"
            title={t("windows.screenshot-preview.movePreview")}
            aria-label={t("windows.screenshot-preview.movePreview")}
            onPointerDown={(e) => {
              if (e.button === 0 && !busy) void native?.startDragging().catch(report);
            }}
          >
            <Move size={14} />
            <span>{pinned ? t("windows.screenshot-preview.pinnedScreenshot") : t("screenshot.editorTitle")}</span>
          </button>
          <button
            title={t("windows.screenshot-preview.closePreviewKeepsSavedFiles")}
            aria-label={t("s.dockPreviewClosePanel")}
            disabled={busy}
            onClick={() => void close()}
          >
            <X size={16} />
          </button>
        </header>
      )}
      {info && (
        <div className="shot-canvas">
          <div
            className="shot-picture"
            onPointerDown={pointerDown}
            onPointerMove={(e) => void pointerMove(e)}
            onPointerUp={() => {
              dragStart.current = null;
            }}
          >
            <img
              ref={picture}
              src={info.image}
              alt={t("windows.screenshot-preview.capturedScreenshotDragToAnotherApplication")}
              draggable={false}
              onLoad={() => {
                request("preview_ready")
                  .then(() => setReady(true))
                  .catch(report);
              }}
            />
            {sending ? (
              <DrawingLayer
                image={picture}
                marks={marks}
                tool={tool}
                onMark={(mark) => setMarks((now) => [...now, mark])}
              />
            ) : null}
          </div>
          {sending ? (
            <p className="shot-sent" role="status">
              {sentTo ? (
                <>
                  <Check size={15} strokeWidth={2.5} aria-hidden />
                  <span>{tf("windows.send.sentTo", sentTo)}</span>
                </>
              ) : null}
            </p>
          ) : null}
        </div>
      )}
      {sending ? (
        <>
          <DrawingTools
            tool={tool}
            marks={marks}
            disabled={busy || !!sentTo}
            onTool={setTool}
            onUndo={() => setMarks((now) => now.slice(0, -1))}
          />
          <SendPanel
            key={draft ? "draft" : "new"}
            picture={picture}
            marks={marks}
            draft={draft}
            hidden={tool !== null}
            likely={likely}
            setBusy={setBusy}
            onAnother={another}
            onSetAside={setAside}
            onSent={sent}
            onNew={async (pictures, words) => {
              await composeWith(
                { pictures: pictures.map(({ path, thumb }) => ({ path, preview: thumb })), words },
                embedded ? "island" : "elsewhere",
              );
              if (!embedded) await close();
            }}
          />
        </>
      ) : null}
      <nav className="shot-toolbar" aria-label={t("windows.screenshot-preview.screenshotActions")}>
        {sendable ? (
          <button
            className="shot-send-open"
            title={running ? t("windows.send.sendToSession") : t("windows.send.newWithPicture")}
            aria-label={running ? t("windows.send.sendToSession") : t("windows.send.newWithPicture")}
            aria-expanded={sending}
            disabled={busy || !ready || !!sentTo}
            onClick={() => (sending ? leaveSending() : openSending())}
          >
            <Send size={16} />
            <span>{running ? t("windows.send.sendToSession") : t("windows.send.newWithPicture")}</span>
          </button>
        ) : null}
        <button
          title={t("windows.screenshot-preview.discardScreenshotMoveAutomaticSaveToRecycleBin")}
          aria-label={t("windows.screenshot-preview.discardScreenshot")}
          disabled={busy}
          onClick={() => void action("discard")}
        >
          <Trash2 size={17} />
        </button>
        <button
          title={t("windows.screenshot-preview.detectQRCodes")}
          aria-label={t("windows.screenshot-preview.detectQRCodes")}
          disabled={busy || !ready}
          onClick={() => void action("qr")}
        >
          <QrCode size={17} />
        </button>
        <button
          title={t("windows.screenshot-preview.copyTextOCR")}
          aria-label={t("s.mediaCopyText")}
          disabled={busy || !ready}
          onClick={() => void action("text")}
        >
          <TextSelect size={17} />
        </button>
        <button
          title={t("windows.screenshot-preview.saveAsCtrlS")}
          aria-label={t("windows.screenshot-preview.saveAs")}
          disabled={busy || !ready}
          onClick={() => void action("save")}
        >
          <Save size={17} />
        </button>
        <button
          title={t("windows.screenshot-preview.copyImageCtrlC")}
          aria-label={t("windows.screenshot-preview.copyImage")}
          disabled={busy || !ready}
          onClick={() => void action("copy")}
        >
          <Copy size={17} />
        </button>
        {/* Linux has no Share sheet. */}
        {onLinux() ? null : (
          <button
            title={t("windows.screenshot-preview.windowsSharePinsPreview")}
            aria-label={t("s.shelfActionShare")}
            disabled={busy || !ready}
            onClick={() => void action("share")}
          >
            <Share2 size={17} />
          </button>
        )}
        <button
          title={!embedded && pinned ? t("s.shelfActionUnpin") : t("windows.screenshot-preview.pinOnScreen")}
          aria-label={!embedded && pinned ? t("s.shelfActionUnpin") : t("windows.screenshot-preview.pinOnScreen")}
          aria-pressed={!embedded && pinned}
          disabled={busy}
          onClick={() => void togglePin()}
        >
          <Pin size={17} />
        </button>
        <button
          title={t("windows.screenshot-preview.dragScreenshotIntoAnotherApplication")}
          aria-label={t("windows.screenshot-preview.dragScreenshot")}
          disabled={busy || !ready}
          onPointerDown={pointerDown}
          onPointerMove={(e) => void pointerMove(e)}
          onPointerUp={() => {
            dragStart.current = null;
          }}
        >
          <Grip size={17} />
        </button>
        {embedded && (
          <button
            title={t("windows.screenshot-preview.closePreviewKeepsSavedFiles")}
            aria-label={t("s.dockPreviewClosePanel")}
            disabled={busy}
            onClick={() => void close()}
          >
            <X size={17} />
          </button>
        )}
      </nav>
      <p
        className={`shot-status${error ? " error" : ""}${embedded && !status ? " is-quiet" : ""}`}
        role="status"
        title={displayedStatus || info?.saved || undefined}
      >
        {displayedStatus ||
          (info
            ? `${info.saved ? t("notchFiles.saved") : t("windows.screenshot-preview.automaticSaveFailed")} · ${info.copied ? t("scratchpad.copied") : t("windows.screenshot-preview.clipboardCopyFailed")}`
            : t("windows.screenshot-preview.loadingScreenshot"))}
      </p>
      {qr !== null && (
        <section className="shot-qr-result" aria-label={t("windows.screenshot-preview.qRCodeContents")}>
          <header>
            <strong>{t("windows.screenshot-preview.qRCodeContents")}</strong>
            <button aria-label={t("windows.screenshot-preview.closeQRResult")} onClick={() => setQr(null)}>
              <X size={16} />
            </button>
          </header>
          <textarea readOnly value={qr} aria-label={t("windows.screenshot-preview.detectedQRContents")} />
          <button
            onClick={() => {
              invoke("tools_copy_text", { text: qr })
                .then(() => {
                  setError(false);
                  setStatus({ key: "windows.preview.qRContentsCopied" });
                })
                .catch(report);
            }}
          >
            {t("windows.screenshot-preview.copyContents")}
          </button>
        </section>
      )}
    </main>
  );
}
