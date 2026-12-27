// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The sentence a finished turn shows (#658; NotchSessionSentenceView.swift):
// one line in a session's row, two on its page, its away tile and its notice.
// The part that wants an answer stands apart by its weight and its icon.

import { MessageCircleQuestion } from "lucide-react";
import { AnimatePresence, motion } from "motion/react";
import { useLayoutEffect, useRef, useState } from "react";
import { useLocale } from "../i18n";
import { fitWords, type Words } from "./fitWords";
import { sentenceFacts, sentenceText } from "./sentence";
import type { Session } from "./types";
import "./sentence.css";

/** Only a cross-fade, with reduced motion too: the words never move. */
const FADE = { duration: 0.16, ease: "easeOut" } as const;

/** The question's first word, which its mark stays beside, and the rest. */
function askParts(ask: string): [string, string] {
  const end = ask.search(/\s/);
  return end < 0 ? [ask, ""] : [ask.slice(0, end), ask.slice(end)];
}

function Pieces({ words: { facts, said, ask } }: { words: Words }) {
  return (
    <>
      {facts ? <span className="s-sentence-facts">{said || ask ? `${facts} · ` : facts}</span> : null}
      {said}
      {said && ask ? " " : null}
      {ask ? (
        <span className="s-sentence-ask">
          <span className="s-sentence-ask-start">
            <MessageCircleQuestion className="s-sentence-mark" size={12} strokeWidth={2.4} aria-hidden />
            {askParts(ask)[0]}
          </span>
          {askParts(ask)[1]}
        </span>
      ) : null}
    </>
  );
}

/** Fills the unseen copy with some words, as Pieces draws them, and tells whether they stay in their lines. */
function measure(copy: HTMLElement, words: Words, lines: number): boolean {
  const part = (name: string) => copy.querySelector<HTMLElement>(`[data-part="${name}"]`)!;
  part("facts").textContent = words.facts ? `${words.facts} · ` : "";
  part("said").textContent = words.said ? `${words.said} ` : "";
  part("ask").hidden = !words.ask;
  const [start, rest] = askParts(words.ask ?? "");
  part("ask-start").textContent = start;
  part("ask-rest").textContent = rest;
  return copy.scrollHeight <= Math.ceil(parseFloat(getComputedStyle(copy).lineHeight) * lines) + 1;
}

/** The words in at most `lines` lines, cut at a word (fitWords.ts). */
export function SentenceWords({ facts, said, ask, lines = 2 }: Words & { lines?: 1 | 2 | 3 }) {
  const whole = { facts: facts || undefined, said, ask };
  const box = useRef<HTMLSpanElement>(null);
  const copy = useRef<HTMLSpanElement>(null);
  const [fitted, setFitted] = useState<Words>(whole);
  useLayoutEffect(() => {
    let width = -1;
    const fit = () => {
      const room = box.current?.clientWidth ?? 0;
      if (!copy.current || room === 0 || room === width) return;
      width = room;
      setFitted(fitWords({ facts: facts || undefined, said, ask }, (words) => measure(copy.current!, words, lines)));
    };
    fit();
    // The font may come after the first draw.
    void document.fonts?.ready.then(() => {
      width = -1;
      fit();
    });
    if (typeof ResizeObserver !== "function" || !box.current) return;
    const watch = new ResizeObserver(fit);
    watch.observe(box.current);
    return () => watch.disconnect();
  }, [facts, said, ask, lines]);
  return (
    <span className="s-sentence" ref={box}>
      <Pieces words={fitted} />
      <span className="s-sentence-copy" ref={copy} aria-hidden>
        <span className="s-sentence-facts" data-part="facts" />
        <span data-part="said" />
        <span className="s-sentence-ask" data-part="ask">
          <span className="s-sentence-ask-start">
            <MessageCircleQuestion className="s-sentence-mark" size={12} strokeWidth={2.4} />
            <span data-part="ask-start" />
          </span>
          <span data-part="ask-rest" />
        </span>
      </span>
    </span>
  );
}

/** The sentence in its place, a later one (Claude Code's recap) fading over the first. */
export function SessionSentence({
  session,
  lines = 2,
  facts = true,
  className = "",
}: {
  session: Session;
  lines?: 1 | 2;
  facts?: boolean;
  className?: string;
}) {
  useLocale();
  const text = sentenceText(session);
  const { sentence } = session;
  return (
    <span className={`s-sentence-slot ${className}`} title={text || undefined}>
      <AnimatePresence initial={false} mode="popLayout">
        {sentence ? (
          <motion.span
            key={text}
            className="s-sentence-fade"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={FADE}
          >
            <SentenceWords
              facts={facts ? sentenceFacts(session) : ""}
              said={sentence.said}
              ask={sentence.ask}
              lines={lines}
            />
          </motion.span>
        ) : null}
      </AnimatePresence>
    </span>
  );
}
