// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// One sentence for a turn that ended (#658): in the row, the notice, on the
// session's page and on the away card, cut at a word and never empty.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";

const pause = (ms) => new Promise((done) => setTimeout(done, ms));

/** `part` runs one of them alone (--part=rows, page, notice or away), so they can go at once. */
export async function checkSessionSentence({ send, evaluate, base, part }) {
  const runs = (name) => !part || part === name;
  await mkdir("../build", { recursive: true });
  await send("Emulation.setLocaleOverride", { locale: "en-US" });
  await send("Emulation.setUserAgentOverride", { userAgent: "Openbar tests", acceptLanguage: "en-US" });
  const until = async (expression, what) => {
    for (let i = 0; i < 100; i++) {
      if (await evaluate(expression)) return;
      await pause(50);
    }
    assert.fail(`Never happened: ${what}`);
  };
  const open = async (query = "") => {
    await send("Page.navigate", { url: `${base}island.html?sessions&sentence${query}` });
    await pause(300);
    await until(`!!document.querySelector(".island-frame")`, "the island shows");
    await evaluate(`(async()=>{
      window.island=(await import('/src/island/store.ts')).useIsland;
      window.sessions=(await import('/src/sessions/store.ts')).useSessions;
      await document.fonts.ready;
      sessions.setState((s) => ({ focused: null, prefs: { ...s.prefs, autoExpand: ${query.includes("away")} } }));
    })()`);
    await until(`sessions.getState().snapshot.sessions.length > 0`, "the samples are in");
    // The sample request opens the island by itself; the closed one is looked at first.
    if (!query.includes("away"))
      await evaluate(
        `island.getState().dismissNotice(); island.getState().collapse(); sessions.getState().focus(null)`,
      );
    await pause(400);
  };
  const shot = async (name, bottom = 24) => {
    await pause(350);
    const clip = await evaluate(`(() => {
      const b = document.querySelector(".island-frame").getBoundingClientRect();
      return { x: Math.max(0, b.x - 24), y: 0, width: b.width + 48, height: b.bottom + ${bottom}, scale: 2 };
    })()`);
    const { data } = await send("Page.captureScreenshot", { format: "png", clip });
    await writeFile(`../build/sentence-${name}.png`, Buffer.from(data, "base64"));
  };
  /** No sentence is empty, too small, taller than its lines, or cut inside a word; a question stays readable. */
  const sound = async (where, lines) => {
    const wrong = await evaluate(`(() => {
      const wrong = [];
      const all = [...document.querySelectorAll(".s-sentence")].filter((s) => s.getBoundingClientRect().width > 0);
      if (!all.length) wrong.push("no sentence");
      const known = sessions.getState().snapshot.sessions.flatMap((s) => s.sentence ? [s.sentence.said, s.sentence.ask] : []).filter(Boolean);
      for (const s of all) {
        const style = getComputedStyle(s);
        const drawn = [...s.childNodes].filter((n) => !n.classList?.contains("s-sentence-copy"));
        const text = drawn.map((n) => n.textContent).join("");
        if (!text.trim()) wrong.push("empty");
        if (parseFloat(style.fontSize) < 10.5) wrong.push("small: " + style.fontSize);
        if (s.getBoundingClientRect().height > parseFloat(style.lineHeight) * ${lines} + 1) wrong.push("too tall: " + text);
        if (s.scrollWidth > s.clientWidth + 1) wrong.push("too wide: " + text);
        for (const node of drawn) {
          const part = node.textContent.trim();
          if (!part.endsWith("…")) continue;
          const start = part.slice(0, -1);
          const from = known.find((k) => k.startsWith(start));
          if (!from || /^\\w/.test(from.slice(start.length))) wrong.push("cut inside a word: " + part);
        }
      }
      return wrong;
    })()`);
    assert.deepEqual(wrong, [], where);
  };

  if (runs("rows")) {
    // The closed island: the question has its own mark, in words too.
    await open();
    await pause(500);
    await shot("closed", 12);
    assert.equal(
      await evaluate(`document.querySelectorAll(".s-strip-count").length`),
      5,
      "waiting, asking, working, done, open",
    );
    await evaluate(`sessions.getState().receive({...sessions.getState().snapshot,
    sessions: sessions.getState().snapshot.sessions.filter((s) => s.phase === "finished"),
    counts: { waiting: 0, asking: 2, working: 0, workingCodex: 0, finished: 1 }})`);
    await until(`/question/i.test(document.querySelector(".s-strip")?.ariaLabel ?? "")`, "the strip says it asks");
    await shot("closed-asks", 12);

    // The rows.
    await open();
    await evaluate(`island.getState().open("sessions"); sessions.getState().focus(null)`);
    await until(`document.querySelectorAll(".s-row").length >= 4`, "the rows show");
    await sound("rows", 1);
    const rows = await evaluate(`[...document.querySelectorAll(".s-row")].map((r) => ({
    height: Math.round(r.getBoundingClientRect().height), text: r.innerText.replace(/\\s+/g, " "),
    title: r.querySelector(".s-sentence-slot")?.title ?? "",
    ask: r.querySelector(".s-sentence-ask")?.getBoundingClientRect().width ?? 0 }))`);
    assert(
      rows.every((r) => r.height === rows[0].height),
      "a row with a sentence is as tall as one without",
    );
    const asks = rows.find((r) => r.title.includes("old links"));
    assert(asks?.ask > 60 && asks.text.includes("Has a question"), JSON.stringify(asks));
    await shot("rows");

    // A later recap fades over the first sentence, and the row stays as it is.
    await evaluate(`sessions.getState().receive({...sessions.getState().snapshot,
    sessions: sessions.getState().snapshot.sessions.map((s) => s.id === "w3"
      ? {...s, sentence: { said: "Backfilling events in batches: done and tested. Next: run it on production.", source: "recap" }} : s)})`);
    await pause(400);
    await sound("rows with a recap", 1);
    assert.equal(
      await evaluate(`document.querySelectorAll('.s-sentence-slot[title*="Backfilling"] .s-sentence').length`),
      1,
    );
  }

  if (runs("page")) {
    // Its page: the sentence, the handoff, then the reply without the agent's line.
    await open();
    await evaluate(`island.getState().open("sessions"); sessions.getState().focus("w1")`);
    await until(`!!document.querySelector(".s-page-sentence .s-sentence")`, "the page's sentence");
    await sound("page", 2);
    const page = await evaluate(`(() => {
    const top = (q) => document.querySelector(q)?.getBoundingClientRect().top ?? -1;
    return { sentence: top(".s-page-sentence"), handoff: top(".s-handoff"), reply: top(".s-last-reply"),
      text: document.querySelector(".s-last-reply").innerText };
  })()`);
    assert(page.sentence < page.handoff && page.handoff < page.reply, JSON.stringify(page));
    assert(!page.text.includes("TL;DR"), "the line shows above, not again below");
    await shot("page");
    await evaluate(`island.setState({ sessionsEnlarged: true })`);
    await until(`!!document.querySelector(".s-conversation .s-page-sentence")`, "the enlarged page's sentence");
    assert(!(await evaluate(`document.querySelector(".s-conversation").innerText.includes("TL;DR")`)));
    await shot("page-large");
    await evaluate(`island.setState({ sessionsEnlarged: false })`);
  }

  if (runs("notice")) {
    // The notice when the turn ends: "Has a question" or "Done after 4m", and the sentence.
    for (const [id, name] of [
      ["w1", "notice-asks"],
      ["w3", "notice"],
    ]) {
      await open();
      await evaluate(`(async()=>{
        const { showSessionNotice } = await import('/src/island/pages.tsx');
        const session = sessions.getState().snapshot.sessions.find((s) => s.id === "${id}");
        showSessionNotice({ kind: "finished", id: "${id}", duration: 244 }, session);
      })()`);
      await until(`!!document.querySelector(".n-notice-sentence .s-sentence")`, `the ${name}`);
      await pause(500);
      await sound(name, 2);
      await shot(name, 12);
    }
    // With the sentence the island is taller, and its ears and corners larger:
    // every text keeps clear of them, on both edges and in every shape.
    await open();
    for (const y of [0, 1])
      for (const silhouette of ["notch", "capsule"])
        for (const [roundness, ears] of [
          [100, 100],
          [200, 300],
          [0, 300],
        ])
          for (const [id, title] of [
            ["w1", "Fix"],
            ["w3", "Fixing the login on slow networks"],
          ]) {
            const near = await evaluate(`(async () => {
              const { showSessionNotice } = await import('/src/island/pages.tsx');
              island.getState().dismissNotice();
              island.setState((s) => ({ settings: { ...s.settings, silhouette: "${silhouette}", roundness: ${roundness},
                shoulderWidth: ${ears}, shoulderHeight: ${ears}, position: { x: 0.5, y: ${y} } } }));
              const session = sessions.getState().snapshot.sessions.find((s) => s.id === "${id}");
              showSessionNotice({ kind: "finished", id: "${id}", duration: 244 }, { ...session, title: "${title}", name: "${title}" });
              await new Promise((done) => setTimeout(done, 900));
              const outline = document.querySelector(".island-backdrop path[id]");
              const toOutline = outline.getScreenCTM().inverse();
              const inside = (x, y) => outline.isPointInFill(new DOMPoint(x, y).matrixTransform(toOutline));
              const near = [];
              for (const q of [".n-notice-title > span:last-child", ".n-notice-detail", ".n-notice-sentence .s-sentence"]) {
                const e = document.querySelector(q);
                if (!e) { near.push(q + " is missing"); continue; }
                if (q === ".n-notice-detail" && e.scrollWidth > e.clientWidth + 1) near.push(q + " is cut");
                const texts = document.createRange();
                texts.selectNodeContents(e);
                const copy = e.querySelector(".s-sentence-copy");
                if (copy) texts.setEndBefore(copy);
                for (const r of texts.getClientRects())
                  if (r.width > 1)
                    for (const y of [r.top + 2, r.bottom - 2])
                      if (!inside(r.left - 6, y) || !inside(r.right + 6, y)) near.push(q + " at " + Math.round(r.left) + "-" + Math.round(r.right));
              }
              return near;
            })()`);
            assert.deepEqual(
              near,
              [],
              `${silhouette}, ${y ? "bottom" : "top"} edge, roundness ${roundness}, ears ${ears}, "${title}"`,
            );
          }
  }

  if (runs("away")) {
    // The away card, and back again from the Sessions page.
    await open("&away");
    await until(`document.querySelectorAll(".p-away-tile .s-sentence").length === 3`, "the away tiles");
    await pause(700);
    await sound("away", 2);
    await shot("away");
    await evaluate(`document.querySelector(".p-away-close").click()`);
    await until(`!document.querySelector(".p-away-tile")`, "the card closes");
    await evaluate(`island.getState().open("sessions"); sessions.getState().focus(null)`);
    await until(`!!document.querySelector(".p-away-again")`, "the way back to the card");
    await shot("away-again");
    await evaluate(`document.querySelector(".p-away-again").click()`);
    await until(`document.querySelectorAll(".p-away-tile .s-sentence").length === 3`, "the card is back");
    await evaluate(`document.querySelector(".p-away-close").click()`);
    await until(
      `document.querySelectorAll(".s-row").length > 0 && !document.querySelector(".p-away-tile")`,
      "the list again",
    );
  }
}
