// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// "Send to session" (#659): under a screenshot, a field for a few words
// (typed or spoken) and the sessions it can go to, the likeliest one picked.
// The picture leaves this PC only for the session picked, and only by Enter
// or the button. Whatever stands in the way is said here and nothing is lost.

import { ArrowUp, Check, ImagePlus, Loader2, Plus, Search, TriangleAlert, X } from "lucide-react";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { type KeyboardEvent, type RefObject, useEffect, useId, useMemo, useRef, useState } from "react";
import { t, tf, useLocale } from "../i18n";
import { displayName } from "../sessions/format";
import { ProviderMark } from "../sessions/glyphs";
import { IMAGE_LIMIT } from "../sessions/paste";
import { filterTargets, pickedInAdvance, sendTargets, step } from "../sessions/sendTargets";
import { REPLY_LIMIT, useSessions } from "../sessions/store";
import { S } from "../sessions/strings";
import { leftTyped, PROVIDER_NAMES } from "../sessions/types";
import { isActive, useVoice, type VoiceField, voiceWanted } from "../sessions/voice";
import { VoiceButton, VoiceProblem } from "../sessions/VoiceReply";
import { bridge } from "../shared/bridge";
import { type Aside, type Draft, type Kept, onAside, thumbOf } from "./aside";
import { type Mark, pictureToSend } from "./marks";
import "../sessions/sessions.css";
import "./send.css";

/** The list's last entry: a session of its own for the picture. */
const NEW = "new-session";
const VOICE = "screenshot";

export interface Likely {
  open: string | null;
  captured: string[];
}

export function SendPanel({
  picture,
  marks,
  draft,
  hidden,
  likely,
  setBusy,
  onAnother,
  onSetAside,
  onSent,
  onNew,
}: {
  picture: RefObject<HTMLImageElement | null>;
  marks: Mark[];
  draft: Draft | null;
  /** The picture is being drawn on and takes the room. */
  hidden: boolean;
  likely(): Promise<Likely>;
  setBusy(busy: boolean): void;
  /** Takes another screenshot to go with this one. */
  onAnother(): void;
  /** Hands over what is being sent before another capture. */
  onSetAside(next: Draft, back: Draft): Promise<Aside | null>;
  onSent(name: string): void;
  onNew(pictures: Kept[], words: string): Promise<void>;
}) {
  useLocale();
  const reduce = useReducedMotion();
  const listId = useId();
  const sessions = useSessions((s) => s.snapshot.sessions);
  const names = useSessions((s) => s.names);
  const canStart = useSessions(
    (s) => !!(s.snapshot.canStart || s.snapshot.canStartCodex || s.snapshot.startableAgents?.length),
  );
  const voiceOn = useSessions((s) => voiceWanted(s.prefs));
  const targets = useMemo(() => sendTargets(sessions), [sessions]);

  const [pictures, setPictures] = useState<Kept[]>(draft?.pictures ?? []);
  const [words, setWords] = useState(draft?.words ?? "");
  const [typed, setTyped] = useState("");
  const [found, setFound] = useState<Likely>({ open: null, captured: [] });
  const [chosen, setChosen] = useState<string | null>(draft?.pick ?? null);
  const [problem, setProblem] = useState<string | null>(null);
  const [working, setWorking] = useState(false);
  const [sent, setSent] = useState<string | null>(null);
  /** The session whose prompt already holds the words, unsent: again, and they'd go in twice. */
  const [typedInto, setTypedInto] = useState<string | null>(null);
  const field = useRef<HTMLInputElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const extra = canStart ? [NEW] : [];

  // Picked in advance once, as the list opens: work going on elsewhere never moves it afterwards.
  const [advance, setAdvance] = useState<string | null>(null);
  const known = targets.length > 0;
  useEffect(() => {
    if (!known) return;
    const now = sendTargets(useSessions.getState().snapshot.sessions);
    setAdvance(pickedInAdvance(now, found.open, found.captured) ?? null);
  }, [known, found]);
  const pick = chosen ?? advance ?? (known ? null : (extra[0] ?? null));

  useEffect(() => {
    let gone = false;
    void likely().then((value) => !gone && setFound(value));
    return () => {
      gone = true;
    };
  }, []);

  const shown = filterTargets(targets, typed, names);
  const room = pictures.length < IMAGE_LIMIT;
  const recording = useVoice((s) => s.machine.sessionId === VOICE && isActive(s.machine));

  const current = useRef({ words, pictures, pick, marks });
  current.current = { words, pictures, pick, marks };

  /** The picture as it goes, kept once however often it is tried. */
  const kept = useRef<{ marks: Mark[]; picture: Kept } | null>(null);
  const prepare = async (): Promise<Kept[]> => {
    const { pictures, marks } = current.current;
    if (pictures.length >= IMAGE_LIMIT) return pictures;
    if (kept.current?.marks !== marks) {
      const image = picture.current;
      if (!image?.naturalWidth) throw new Error(t("windows.sessions.cannotReadImage"));
      const saved = await bridge.sessions.attachImage(pictureToSend(image, marks));
      if (!saved) throw new Error(t("windows.sessions.cannotAttachImage"));
      kept.current = { marks, picture: { path: saved.path, thumb: thumbOf(image, marks) } };
    }
    return [...pictures, kept.current.picture];
  };

  const reason = (error: unknown) => {
    const text = error instanceof Error ? error.message : String(error);
    // The attachments' own refusals are in English.
    return text === "Image must be smaller than 20 MB"
      ? t("windows.sessions.imageMustBeSmallerThan20MB")
      : text.startsWith("Cannot save") || text === "Invalid image"
        ? t("windows.sessions.cannotAttachImage")
        : text;
  };

  const act = async (work: () => Promise<void>) => {
    setWorking(true);
    setBusy(true);
    setProblem(null);
    try {
      await work();
    } catch (error) {
      setProblem(reason(error));
    } finally {
      setWorking(false);
      setBusy(false);
    }
  };

  const send = (text = current.current.words) => {
    if (working || sent) return;
    if (pick === NEW) return void act(async () => onNew(await prepare(), text.trim()));
    const target = sendTargets(useSessions.getState().snapshot.sessions).find((x) => x.session.id === pick);
    if (!pick) return setProblem(t("windows.send.pickFirst"));
    if (!target) return setProblem(t("windows.send.ended"));
    if (target.block === "asking") return setProblem(S.replyFailure("waiting"));
    if (target.block === "textOnly") return setProblem(t("windows.send.textOnly"));
    void act(async () => {
      const paths = (await prepare()).map((x) => x.path);
      const answer = await bridge.sessions.reply(target.session.id, text.trim().slice(0, REPLY_LIMIT), paths);
      const failure = answer === undefined ? "unreachable" : answer;
      if (failure === null) {
        setSent(target.session.id);
        onSent(displayName(target.session, names[target.session.id]));
        return;
      }
      if (leftTyped(failure)) setTypedInto(target.session.id);
      setProblem(S.replyFailure(failure, target.session.hostName));
    });
  };
  const sendNow = useRef(send);
  sendNow.current = send;

  const voice = useRef<VoiceField>({
    id: VOICE,
    get: () => current.current.words,
    set: (text) => setWords(text.slice(0, REPLY_LIMIT)),
    send: (text) => sendNow.current(text),
  }).current;
  // The microphone closes with the panel.
  useEffect(
    () => () => {
      const now = useVoice.getState();
      if (now.machine.sessionId === VOICE) now.cancel();
      if (now.problem?.sessionId === VOICE) now.clearProblem();
    },
    [],
  );

  // Another capture, from the button or the shortcut, takes the message along.
  const stepAside = useRef<() => Promise<Aside | null>>(async () => null);
  stepAside.current = async () => {
    const { words, pictures, pick, marks } = current.current;
    const back: Draft = { pictures, words, pick, marks };
    return onSetAside({ pictures: await prepare(), words, pick }, back);
  };
  useEffect(() => onAside(() => stepAside.current()), []);

  useEffect(() => {
    if (!hidden) field.current?.focus({ preventScroll: true });
  }, [hidden]);
  useEffect(() => {
    list.current?.querySelector('[aria-selected="true"]')?.scrollIntoView({ block: "nearest" });
  }, [pick, typed]);
  // What was wrong with one session says nothing of the next.
  useEffect(() => setProblem(null), [pick]);

  const move = (by: 1 | -1) => {
    const next = step(shown, pick, by, extra);
    if (next) setChosen(next);
  };
  const keys = (event: KeyboardEvent) => {
    if (event.nativeEvent.isComposing) return;
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      move(event.key === "ArrowDown" ? 1 : -1);
    } else if (event.key === "Enter") {
      event.preventDefault();
      event.stopPropagation();
      send();
    }
  };
  const filter = (text: string) => {
    setTyped(text);
    const left = filterTargets(targets, text, names).filter((x) => x.block !== "textOnly");
    // The pick follows what is left of the list, so Enter never goes to one out of sight.
    if (text.trim() && left.length && !left.some((x) => x.session.id === pick)) setChosen(left[0]!.session.id);
  };

  const ready = !working && !sent && !recording && !!pick && typedInto !== pick;
  const option = (id: string) => `${listId}-${id}`;
  const pickedName =
    pick === NEW
      ? t("windows.send.newWithPicture")
      : targets.flatMap((x) => (x.session.id === pick ? [displayName(x.session, names[x.session.id])] : []))[0];

  return (
    <section className="shot-send" aria-label={t("windows.send.sendToSession")} hidden={hidden}>
      {pictures.length ? (
        <div className="shot-send-pictures" aria-label={t("windows.sessions.attachedImages")}>
          {pictures.map((item, index) => (
            <span className="shot-send-picture" key={item.path}>
              <img src={item.thumb} alt={tf("windows.sessions.attachmentValue", index + 1)} />
              <button
                type="button"
                aria-label={`${S.removeImage} ${index + 1}`}
                title={S.removeImage}
                disabled={working}
                onClick={() => setPictures((now) => now.filter((x) => x !== item))}
              >
                <X size={11} />
              </button>
            </span>
          ))}
          {room ? null : <span className="shot-send-full">{t("windows.sessions.upTo5ImagesPerMessage")}</span>}
        </div>
      ) : null}
      <div className={`shot-send-row${voiceOn ? " has-mic" : ""}`}>
        <button
          type="button"
          className="shot-send-more"
          aria-label={t("windows.send.addAnother")}
          title={t("windows.send.addAnother")}
          disabled={working || recording || pictures.length + 1 >= IMAGE_LIMIT}
          onClick={onAnother}
        >
          <ImagePlus size={15} />
        </button>
        <input
          ref={field}
          className="shot-send-field"
          value={words}
          maxLength={REPLY_LIMIT}
          readOnly={recording || working}
          placeholder={recording ? t("windows.sessions.voiceListening") : t("windows.send.words")}
          aria-label={t("windows.send.words")}
          role="combobox"
          aria-expanded
          aria-controls={listId}
          aria-activedescendant={pick ? option(pick) : undefined}
          onChange={(event) => {
            setWords(event.target.value);
            setProblem(null);
          }}
          onKeyDown={keys}
        />
        {voiceOn ? <VoiceButton session={voice} disabled={working || !!sent} large /> : null}
        <button
          type="button"
          className={`shot-send-go${ready ? " is-ready" : ""}`}
          aria-label={pickedName ? tf("windows.send.sendTo", pickedName) : t("windows.send.sendToSession")}
          title={pickedName ? tf("windows.send.sendTo", pickedName) : t("windows.send.sendToSession")}
          disabled={!ready}
          onClick={() => send()}
        >
          {working ? (
            <Loader2 size={15} className="s-mic-spin" />
          ) : sent ? (
            <Check size={15} strokeWidth={3} />
          ) : (
            <ArrowUp size={15} strokeWidth={3} />
          )}
        </button>
      </div>
      <AnimatePresence initial={false}>
        {problem ? (
          <motion.p
            key={problem}
            className="shot-send-problem"
            role="alert"
            initial={reduce ? { opacity: 0 } : { opacity: 0, height: 0 }}
            animate={reduce ? { opacity: 1 } : { opacity: 1, height: "auto" }}
            exit={reduce ? { opacity: 0 } : { opacity: 0, height: 0 }}
            transition={{ duration: 0.18, ease: "easeOut" }}
          >
            <TriangleAlert size={12} aria-hidden />
            <span>{problem}</span>
          </motion.p>
        ) : null}
      </AnimatePresence>
      <VoiceProblem session={voice} />
      {targets.length > 1 ? (
        <label className="shot-send-find">
          <Search size={12} aria-hidden />
          <input
            value={typed}
            placeholder={t("windows.send.find")}
            aria-label={t("windows.send.find")}
            aria-controls={listId}
            onChange={(event) => filter(event.target.value)}
            onKeyDown={keys}
          />
        </label>
      ) : null}
      <div
        ref={list}
        id={listId}
        className="shot-send-list"
        role="listbox"
        aria-label={t("windows.send.sessions")}
        tabIndex={-1}
      >
        {shown.map(({ session, block }) => {
          const id = session.id;
          const name = displayName(session, names[id]);
          const off = block === "textOnly";
          const detail = off
            ? t("windows.send.textOnly")
            : block === "asking"
              ? t("windows.send.asking")
              : session.project !== name
                ? session.project
                : "";
          return (
            <button
              key={id}
              id={option(id)}
              type="button"
              role="option"
              tabIndex={-1}
              aria-selected={pick === id}
              aria-disabled={off}
              className={`shot-send-session${pick === id ? " is-picked" : ""}${sent === id ? " is-lit" : ""}`}
              title={`${PROVIDER_NAMES[session.provider] ?? ""} · ${name}`}
              onClick={() => {
                if (off) return;
                setChosen(id);
                field.current?.focus({ preventScroll: true });
              }}
              onDoubleClick={() => {
                if (!off && pick === id) send();
              }}
            >
              <ProviderMark provider={session.provider} size={16} />
              <span className="shot-send-name">{name}</span>
              <span className={`shot-send-detail${block ? " is-reason" : ""}`}>{detail}</span>
              <Check size={13} strokeWidth={3} className="shot-send-check" aria-hidden />
            </button>
          );
        })}
        {typed.trim() && !shown.length ? <p className="shot-send-none">{t("windows.send.noMatch")}</p> : null}
        {canStart ? (
          <button
            id={option(NEW)}
            type="button"
            role="option"
            tabIndex={-1}
            aria-selected={pick === NEW}
            className={`shot-send-session is-new${pick === NEW ? " is-picked" : ""}`}
            disabled={working}
            onClick={() => {
              setChosen(NEW);
              void act(async () => onNew(await prepare(), words.trim()));
            }}
          >
            <Plus size={15} aria-hidden />
            <span className="shot-send-name">{t("windows.send.newWithPicture")}</span>
          </button>
        ) : null}
      </div>
    </section>
  );
}
