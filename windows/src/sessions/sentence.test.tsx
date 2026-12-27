// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// One sentence for a turn that ended (#658): what shows, where, and what
// a question at its end changes.

import { renderToStaticMarkup } from "react-dom/server";
import { afterEach, describe, expect, it } from "vitest";
import { resolve } from "../shared/prefs";
import { awayLines, awayMark, canReopen } from "./away";
import { fitWords, wordEnds, type Words } from "./fitWords";
import { activityText, finishedDetail, sessionPhaseLabel, sessionTint, WAITING_TINT } from "./format";
import { QuestionFill } from "./glyphs";
import { closeAway, reopenAway } from "./progress/AwayCard";
import { asksYou, lookOf, overReply, sentenceFacts, sentenceText, withoutLines } from "./sentence";
import { SessionSentence } from "./SentenceLine";
import { countItems } from "./SessionsStrip";
import { sideSessions } from "./SessionsSide";
import { useSessions } from "./store";
import { SessionSoundEvents, terminalSound } from "./waitingSound";
import { demoSnapshot } from "./demo";
import type { Handoff, Session } from "./types";

const base = (over: Partial<Session> = {}): Session => ({
  ...demoSnapshot().sessions.find((s) => s.id === "d4")!,
  phase: "finished",
  turnStarted: 100,
  turnEndedAt: 200,
  turnCompleted: true,
  sentence: { said: "Fixed the login redirect.", ask: "Should the old links redirect too?", source: "reply" },
  asks: true,
  ...over,
});

const handoff = (over: Partial<Handoff> = {}): Handoff => ({
  changed: [],
  changedCount: 4,
  added: 1,
  removed: 1,
  checks: [
    { kind: "test", label: "npm test", outcome: "passed", exitCode: 0 },
    { kind: "build", label: "npm run build", outcome: "passed", exitCode: 0 },
  ],
  open: [],
  openCount: 2,
  replyRead: true,
  ...over,
});

describe("a turn that ended on a question", () => {
  it("looks like one that waits for an answer, in words, tint and mark", () => {
    const session = base({ handoff: handoff() });
    expect(asksYou(session)).toBe(true);
    expect(lookOf(session)).toBe("waitingInput");
    expect(sessionPhaseLabel(session)).toBe("Has a question");
    expect(sessionTint(session)).toBe(WAITING_TINT);
    expect(finishedDetail(session, 240)).toBe("Has a question · 2 open");
    expect(countItems({ working: 0, workingCodex: 0, waiting: 0, finished: 0, asking: 2 })).toEqual([
      { n: 2, Icon: QuestionFill, tint: WAITING_TINT },
    ]);
  });

  it("is calm once the person looked at it, and the sentence stays", () => {
    const session = base({ phase: "idle" });
    expect(asksYou(session)).toBe(false);
    expect(lookOf(session)).toBe("idle");
    expect(renderToStaticMarkup(<SessionSentence session={session} lines={1} />)).toContain("old links");
  });

  it("comes after the sessions that wait and before the ones at work on a side edge", () => {
    const at = (id: string, over: Partial<Session>) => base({ id, asks: undefined, ...over });
    const order = sideSessions([
      at("done", {}),
      at("work", { phase: "generating" }),
      at("asks", { asks: true }),
      at("wait", { phase: "waitingPermission" }),
    ]);
    expect(order.map((s) => s.id)).toEqual(["wait", "asks", "work", "done"]);
  });

  it("comes after the sessions that wait on the away card", () => {
    const before = ["done", "asks", "wait"].map((id) => base({ id, asks: undefined, phase: "generating" }));
    const after = [
      base({ id: "done", asks: undefined, phaseSince: 1050, lastActive: 1050 }),
      base({ id: "asks", phaseSince: 1050, lastActive: 1050, handoff: handoff() }),
      base({ id: "wait", asks: undefined, phase: "waitingInput", phaseSince: 1050 }),
    ];
    const lines = awayLines(awayMark(before, 1000), after);
    expect(lines.map((l) => [l.id, l.outcome, l.open])).toEqual([
      ["wait", "waiting", undefined],
      ["asks", "asking", 2],
      ["done", "finished", undefined],
    ]);
  });
});

describe("the sound at the end of a turn", () => {
  it("is the question's only when the agent can't go on without the answer", () => {
    expect(terminalSound(base())?.kind).toBe("finished");
    expect(terminalSound(base({ needsAnswer: true }))?.kind).toBe("question");
  });

  it("plays once, though the words come a moment after the end", () => {
    const events = new SessionSoundEvents(0);
    events.arrived([base({ phase: "generating", turnEndedAt: undefined, turnCompleted: false })], {});
    const heard = [
      ...events.arrived([base({ asks: undefined, sentence: undefined })], {}),
      ...events.arrived([base({ needsAnswer: true })], {}),
    ].filter((e) => e.kind !== "started");
    expect(heard.map((e) => e.kind)).toEqual(["finished"]);
  });
});

describe("the sentence", () => {
  it("has the turn's figures before it only when it was worked out from the reply", () => {
    expect(sentenceFacts(base({ handoff: handoff() }))).toBe("4 files · Tests passed");
    const failed = handoff({
      checks: [{ kind: "lint", label: "x", outcome: "failed", exitCode: 1 }, ...handoff().checks],
    });
    expect(sentenceFacts(base({ handoff: failed }))).toBe("4 files · Lint failed");
    expect(sentenceFacts(base({ handoff: handoff(), sentence: { said: "Done.", source: "agent" } }))).toBe("");
    expect(sentenceFacts(base({ handoff: handoff({ changedCount: 0, checks: [] }) }))).toBe("");
  });

  it("takes the title's place in the row, and leaves the cost", () => {
    const session = base({ title: "Login", cost: 1.5 });
    expect(activityText(session, "web")).toBe("Has a question · $1.50");
    expect(activityText({ ...session, asks: false, sentence: undefined }, "web")).toBe("Done · Login · $1.50");
  });

  it("is whole in the tooltip, with the question apart", () => {
    expect(sentenceText(base())).toBe("Fixed the login redirect. Should the old links redirect too?");
    const html = renderToStaticMarkup(<SessionSentence session={base()} />);
    expect(html).toContain('title="Fixed the login redirect. Should the old links redirect too?"');
    expect(html).toMatch(/s-sentence-ask"[^>]*><span class="s-sentence-ask-start"><svg/);
    expect(renderToStaticMarkup(<SessionSentence session={base({ sentence: undefined })} />)).not.toContain("title");
  });

  it("leaves the agent's own line out of the reply below, and a reply it is whole isn't said twice", () => {
    const line = "**TL;DR:** Fixed it.";
    expect(withoutLines(`Long reply.\n\n${line}\n\nMore.`, [line])).toBe("Long reply.\n\nMore.");
    expect(withoutLines("Long reply.", undefined)).toBe("Long reply.");
    expect(overReply(base())).toBe(true);
    expect(overReply(base({ sentence: { said: "Fixed it.", source: "reply", whole: true } }))).toBe(false);
    expect(overReply(base({ phase: "generating" }))).toBe(false);
  });
});

describe("cut at a word", () => {
  const text = ({ facts, said, ask }: Words) => [facts && `${facts} ·`, said, ask].filter(Boolean).join(" ");
  const within = (n: number) => (words: Words) => text(words).length <= n;
  const words = { said: "Fixed the login redirect and the tests pass.", ask: "Should the old links redirect too?" };

  it("keeps whole what fits", () => expect(fitWords(words, within(200))).toEqual(words));

  it("cuts what was done before the question", () => {
    expect(fitWords(words, within(56))).toEqual({ said: "Fixed the login…", ask: words.ask, facts: undefined });
    expect(fitWords(words, within(36))).toEqual({ ask: words.ask });
    expect(fitWords(words, within(24))).toEqual({ ask: "Should the old links…" });
  });

  it("drops the figures before the question's room", () => {
    expect(fitWords({ facts: "4 files", ...words }, within(80))).toEqual(words);
    expect(fitWords({ facts: "4 files", said: words.said }, within(40))).toEqual({
      facts: "4 files",
      said: "Fixed the login redirect and…",
      ask: undefined,
    });
    // With no question too, once they leave less than half of the sentence.
    expect(fitWords({ facts: "4 files", said: words.said }, within(30))).toEqual({
      said: "Fixed the login redirect and…",
    });
    expect(fitWords({ facts: "4 files", said: words.said }, within(45))).toEqual({
      facts: "4 files",
      said: "Fixed the login redirect and the…",
    });
  });

  it("knows words in every script and never cuts a file's name", () => {
    const cuts = (value: string) => wordEnds(value).map((end) => value.slice(0, end));
    expect(cuts("Fix auth.ts, it's done.")).toEqual([
      "Fix",
      "Fix auth.ts",
      "Fix auth.ts, it's",
      "Fix auth.ts, it's done",
    ]);
    expect(cuts("ログインを直し、テストも通りました。").length).toBeGreaterThan(3);
    expect(cuts("로그인을 고쳤고 통과합니다.")).toEqual(["로그인을", "로그인을 고쳤고", "로그인을 고쳤고 통과합니다"]);
  });
});

describe("the away card, again", () => {
  afterEach(() => useSessions.setState({ away: null, lastAway: null }));
  it("comes back from the Sessions page and goes back there", () => {
    const snapshot = demoSnapshot();
    const lines = [{ id: "d4", outcome: "finished" as const, files: 0, added: 0, removed: 0 }];
    useSessions.setState({ snapshot, lastAway: { lines, since: 0, until: 60 } });
    expect(canReopen(useSessions.getState().lastAway, snapshot.sessions)).toBe(true);
    reopenAway();
    expect(useSessions.getState().away).toEqual({ lines, since: 0, until: 60, again: true });
    closeAway();
    expect(useSessions.getState().away).toBeNull();
    expect(useSessions.getState().lastAway).not.toBeNull();
    // None of its sessions is listed any more: there is nothing to bring back.
    expect(canReopen(useSessions.getState().lastAway, [])).toBe(false);
    expect(canReopen(null, snapshot.sessions)).toBe(false);
  });
});

describe("the setting", () => {
  it("starts at what there is, and anything unknown reads as that", () => {
    expect(resolve({}).sessions.shortSummary).toBe("found");
    expect(resolve({ sessions: { shortSummary: "ask" } } as never).sessions.shortSummary).toBe("ask");
    expect(resolve({ sessions: { shortSummary: "loud" } } as never).sessions.shortSummary).toBe("found");
  });
});
