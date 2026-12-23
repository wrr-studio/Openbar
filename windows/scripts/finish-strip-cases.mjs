// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// The strip that finishes a session's work (#618), clicked through on a sample checkout.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";

const pause = (ms) => new Promise((done) => setTimeout(done, ms));

/** `part` runs one half alone (--part=flow or --part=places), so both can go at once. */
export async function checkFinishStrip({ send, evaluate, base, part }) {
  await mkdir("../build", { recursive: true });
  await send("Emulation.setLocaleOverride", { locale: "en-US" });
  await send("Emulation.setUserAgentOverride", { userAgent: "Openbar tests", acceptLanguage: "en-US" });
  const motion = (value) =>
    send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value }] });
  const until = async (expression, what) => {
    for (let i = 0; i < 100; i++) {
      if (await evaluate(expression)) return;
      await pause(50);
    }
    assert.fail(`Never happened: ${what}`);
  };
  const open = async (query) => {
    await send("Page.navigate", { url: `${base}island.html?sessions&handoff&case=clean&${query}` });
    await pause(300);
    await until(`!!document.querySelector(".s-finish-content")`, `the strip shows (${query})`);
    await pause(900);
  };
  const text = () => evaluate(`document.querySelector(".s-finish")?.innerText ?? ""`);
  const press = async (label) => {
    const click = () =>
      evaluate(`(() => {
      const button = [...document.querySelectorAll(".s-finish button")].find((b) => b.innerText.trim() === ${JSON.stringify(label)});
      button?.click();
      return !!button;
    })()`);
    // A busy computer draws the next page later.
    let found = await click();
    for (let i = 0; i < 60 && !found; i++) {
      await pause(50);
      found = await click();
    }
    assert(found, `No “${label}” button in: ${await text()}`);
  };
  const shot = async (name) => {
    const clip = await evaluate(`(() => {
      const strip = document.querySelector(".s-finish") ?? document.querySelector(".s-turn-diff");
      const box = (strip.closest(".s-detail-page") ?? strip).getBoundingClientRect();
      return { x: Math.max(0, box.x - 16), y: Math.max(0, box.y - 50), width: box.width + 32, height: box.height + 66, scale: 1.5 };
    })()`);
    const { data } = await send("Page.captureScreenshot", { format: "png", clip });
    await writeFile(`../build/finish-${name}.png`, Buffer.from(data, "base64"));
  };
  /** Nothing cut, small or doubled in what shows. */
  const sound = async (name, whole = false) => {
    const read = () =>
      evaluate(`(() => {
      const wrong = [];
      const card = document.querySelector(".s-finish-card").getBoundingClientRect();
      const page = document.querySelector(".s-scroll").getBoundingClientRect();
      const forms = ${whole} || !!document.querySelector(".s-finish-form");
      const last = [...document.querySelectorAll(".s-detail-body > *")].at(-1);
      const strip = document.querySelector(".s-finish").getBoundingClientRect();
      if (!last.contains(document.querySelector(".s-finish")) && last.getBoundingClientRect().top < strip.bottom)
        wrong.push("over what is below");
      // The page fades over its last 16 px.
      const tall = card.height + 16 > page.height;
      if (${whole} && !tall && card.bottom > page.bottom - 15)
        wrong.push("the card ends under the page's edge: " + JSON.stringify([card.top, card.bottom, page.top, page.bottom, document.querySelector(".s-scroll").scrollTop, document.querySelector(".s-scroll").scrollHeight, document.querySelector(".s-scroll").clientHeight]));
      for (const b of document.querySelectorAll(".s-finish button")) {
        const box = b.getBoundingClientRect();
        if (forms && (box.bottom > page.bottom || box.top < page.top)) wrong.push("past the page: " + b.innerText);
        if (box.left < card.left + 2 || box.right > card.right - 2 || box.bottom > card.bottom || box.top < card.top)
          wrong.push("outside the card: " + b.innerText);
        if (b.scrollWidth > b.clientWidth + 1) wrong.push("words cut: " + b.innerText);
      }
      for (const n of document.querySelectorAll(".s-finish *"))
        if (n.children.length === 0 && n.innerText?.trim() && parseFloat(getComputedStyle(n).fontSize) < 10.5)
          wrong.push("small: " + n.innerText);
      if (document.querySelectorAll(".s-finish-button.is-primary").length > 1) wrong.push("two white buttons");
      return wrong;
    })()`);
    // What is still moving gets up to three seconds to rest.
    let wrong = await read();
    for (let i = 0; i < 30 && wrong.length; i++) {
      await pause(100);
      wrong = await read();
    }
    assert.deepEqual(wrong, [], name);
  };
  const seen = async (name, whole) => {
    await sound(name, whole);
    await shot(name);
  };

  await motion("no-preference");
  if (part !== "places") await flow();
  if (part !== "flow") await places();

  async function flow() {
    await open("finish&slow=700");
    assert.match(await text(), /4 files not committed/);
    await seen("ready");
    await press("Commit");
    await until(`document.activeElement?.tagName === "TEXTAREA"`, "the message has the focus");
    await pause(500);
    await seen("form");

    // Frame by frame: never two pages of words at once, and the strip never jumps.
    await evaluate(`(() => {
    window.__frames = [];
    const read = () => {
      const pages = [...document.querySelectorAll(".s-finish-content")];
      window.__frames.push([pages.length, document.querySelector(".s-finish-card")?.offsetHeight ?? 0]);
      if (window.__frames.length < 600) requestAnimationFrame(read);
    };
    requestAnimationFrame(read);
  })()`);
    await press("Commit and open PR");
    // A second click while the first is at work changes nothing.
    await press("Commit and open PR");
    await pause(450);
    assert(await evaluate(`!!document.querySelector(".s-finish-button.is-slow")`), "a slow button turns");
    await shot("busy");
    await until(`document.querySelector(".s-finish")?.innerText.includes("Draft PR #128 is open")`, "the draft opens");
    await pause(900);
    await seen("open");
    assert.equal(await evaluate(`document.querySelectorAll(".s-finish-steps .is-done").length`), 2);
    const frames = await evaluate(`window.__frames`);
    assert(
      frames.every(([pages]) => pages <= 1),
      "old words are gone before the new ones come",
    );
    const jumps = frames.slice(1).map(([, height], i) => Math.abs(height - frames[i][1]));
    assert(Math.max(...jumps) < 45, `the strip moves, not jumps (${Math.max(...jumps)} px in a frame)`);

    await open("finish=open");
    assert.equal(await evaluate(`document.querySelectorAll(".s-finish-steps .is-done").length`), 2);
    await open("finish=push&slow=200");
    assert.match(await text(), /1 commit not pushed/);
    await seen("push");
    await open("finish=hook&slow=100");
    await press("Commit");
    await pause(400);
    await press("Commit only");
    await until(`!!document.querySelector(".s-finish-problem")`, "the hook's words show");
    await pause(500);
    assert.match(await text(), /2 problems/);
    await seen("hook");
    await press("Send to Claude Code");
    await pause(600);
    assert.match(await text(), /line too long/);
    await seen("send");
    // The whole way, checks and merge included.
    await open("finish&story&slow=100");
    await press("Commit");
    await press("Commit and open PR");
    const says = (words) => `document.querySelector(".s-finish")?.innerText.includes(${JSON.stringify(words)})`;
    await until(says("Draft PR #128 is open"), "the draft opens");
    await until(`!!document.querySelector(".s-finish-ring")`, "a running check turns");
    await pause(500);
    await seen("checks");
    await until(says("All checks passed"), "the checks pass");
    await pause(700);
    assert.equal(await evaluate(`document.querySelectorAll(".s-finish-steps .is-done").length`), 3);
    await seen("passed");
    await until(says("PR #128 is merged"), "the merge is noticed");
    await pause(600);
    await seen("merged");
    await press("Clean up");
    await until(says("All done"), "the worktree goes");
    await pause(700);
    assert.equal(await evaluate(`document.querySelectorAll(".s-finish-steps .is-done").length`), 4);
    await seen("all-done");
    await until(`!document.querySelector(".s-finish")`, "and the strip folds away");
    // A failed check: its log, then the words before they are sent.
    await open("finish=failed&slow=100");
    assert.match(await text(), /Tests failed on GitHub/);
    await seen("failed");
    await press("Show log");
    await until(says("ThemeTests: 1 of 48"), "the log shows");
    await pause(600);
    await seen("log");
    await press("Let Claude Code fix it");
    await until(says("The check “Tests” failed"), "the words to send show first");
    await pause(600);
    await seen("fix");
    // A host without a page of its own: nothing to open.
    await open("finish=other&slow=100");
    await press("Commit");
    await press("Commit and open PR");
    await until(`document.querySelector(".s-finish")?.innerText.includes("Branch pushed")`, "the push is done");
    assert.doesNotMatch(await text(), /Open PR/);
    await seen("pushed");
    await open("finish=rejected&slow=100");
    await press("Commit");
    await pause(400);
    await press("Commit and open PR");
    await until(`!!document.querySelector(".s-finish-problem")`, "the rejection shows");
    await pause(700);
    assert.match(await text(), /1 commit not in a PR[^]*push was rejected/);
    await seen("rejected");
  }

  async function places() {
    // In a worktree, as the page opens: its bar takes room, the strip still shows whole.
    await open("finish&tree&slow=100");
    await pause(700);
    await seen("worktree", true);
    await press("Commit");
    await pause(1300);
    await seen("worktree-form", true);
    // The page is short here: the files or a log give way before the buttons do.
    const under = () =>
      evaluate(`(() => {
      const page = document.querySelector(".s-scroll").getBoundingClientRect();
      return [...document.querySelectorAll(".s-finish-actions button")].every(
        (b) => b.getBoundingClientRect().bottom <= page.bottom - 15 && b.getBoundingClientRect().top >= page.top,
      );
    })()`);
    await evaluate(`document.querySelector(".s-finish-toggle").click()`);
    await pause(1300);
    assert(await under(), "the buttons show under an open list of files");
    await shot("worktree-files");
    await press("Cancel");
    await pause(500);
    await press("See changes");
    await until(`!!document.querySelector(".s-turn-diff .s-diff")`, "the changes show");
    const ring = await evaluate(`(() => {
      const back = document.querySelector(".s-turn-diff-back");
      back.focus();
      const cut = document.querySelector(".s-turn-diff").getBoundingClientRect();
      return parseFloat(getComputedStyle(back).outlineOffset) <= 0 && back.getBoundingClientRect().left >= cut.left;
    })()`);
    assert(ring, "the back button's ring stays inside the page");
    await open("finish=main&slow=100");
    assert.equal(
      await evaluate(`document.querySelectorAll(".s-finish-steps li").length`),
      3,
      "no Clean up in the main checkout",
    );
    await press("Commit");
    await pause(600);
    await seen("new-branch");
    await open("finish=untouched");
    await press("Commit");
    await pause(700);
    assert.equal(await evaluate(`document.querySelectorAll(".s-finish-files input:checked").length`), 0);
    await seen("files");
    for (const kind of ["cancelled", "nochecks", "many"]) {
      await open(`finish=${kind}`);
      await seen(kind);
    }
    await open("finish=unsaved&tree&slow=100");
    await seen("merged-worktree", true);
    // It asks where Clean up was: the second click of a double click isn't a yes.
    await evaluate(`new Promise((done) => {
      const again = new MutationObserver(() => {
        const yes = [...document.querySelectorAll(".s-finish button")].find((b) => b.innerText.trim() === "Remove anyway");
        if (!yes) return;
        again.disconnect();
        yes.click();
        done();
      });
      again.observe(document.querySelector(".s-finish"), { childList: true, subtree: true });
      [...document.querySelectorAll(".s-finish button")].find((b) => b.innerText.trim() === "Clean up").click();
    })`);
    await until(`document.querySelector(".s-finish")?.innerText.includes("Remove anyway")`, "it asks first");
    await pause(600);
    await seen("unsaved", true);
    // A real log is long and comes a while after its panel: its end shows, and the buttons under it.
    await open("finish=failed&tree&long&slow=900");
    await press("Show log");
    await until(`document.querySelector(".s-finish")?.innerText.includes("ThemeTests: 1 of 48")`, "the long log shows");
    await pause(1200);
    await seen("worktree-log");
    assert(
      await evaluate(`(() => {
      const log = document.querySelector(".s-finish-words.is-log");
      return log.scrollHeight > log.clientHeight && log.scrollTop + log.clientHeight >= log.scrollHeight - 1;
    })()`),
      "the log opens at its end",
    );
    await press("Let Claude Code fix it");
    await pause(1200);
    await seen("worktree-fix");
    await open("finish=failed&tree&slow=100");
    await press("Show log");
    await pause(1300);
    assert(await under(), "the buttons show under a log");
    // Enlarged, it keeps its distance; a turn that ended without an answer has it too.
    await open("finish&slow=100");
    await evaluate(`(async () => {
      (await import("/src/island/store.ts")).useIsland.setState({ pinned: true, sessionsEnlarged: true });
    })()`);
    await until(`!!document.querySelector(".s-message .s-finish-card")`, "the strip shows enlarged");
    await pause(900);
    const gap = await evaluate(`(() => {
      const card = document.querySelector(".s-finish-card").getBoundingClientRect();
      return [
        card.top - document.querySelector(".s-message .s-handoff").getBoundingClientRect().bottom,
        document.querySelector(".s-message .s-answer-rule").getBoundingClientRect().top - card.bottom,
      ];
    })()`);
    assert(gap[0] >= 10 && gap[1] >= 6, `the enlarged strip keeps its distance (${gap})`);
    await shot("enlarged");
    await evaluate(`(async () => {
      const snapshot = (await import("/src/sessions/demo.ts")).demoSnapshot();
      const chat = [
        { id: 1, role: "user", text: "Add dark mode", at: 1766500000 },
        { id: 2, role: "assistant", text: "Editing the colors.", at: 1766500060 },
      ];
      snapshot.sessions = snapshot.sessions.map((s) => (s.id === "d4" ? { ...s, chat } : s));
      (await import("/src/sessions/store.ts")).useSessions.getState().receive(snapshot);
    })()`);
    await until(`!!document.querySelector(".s-messages > .s-finish-place .s-finish-card")`, "no answer, still a strip");
    await open("finish=merged&slow=100");
    await press("Keep");
    await until(`!document.querySelector(".s-finish")`, "kept, the strip leaves");
    await open("finish=merging");
    await seen("merging");
    await open("finish=none&slow=100");
    await press("Commit");
    await pause(400);
    await press("Commit");
    await until(`document.querySelector(".s-finish")?.innerText.includes("Committed")`, "it says so");
    await pause(400);
    await seen("goodbye");
    await until(`!document.querySelector(".s-finish")`, "and folds away");
    await open("finish&branch=feat/a-very-long-branch-name-that-says-everything-about-dark-mode-on-every-screen");
    await seen("long-branch");
    await motion("reduce");
    await open("finish&slow=100");
    await press("Commit");
    await pause(300);
    await seen("reduced");
    await press("Cancel");
    await pause(400);
    await press("See changes");
    await until(`!!document.querySelector(".s-turn-diff .s-diff")`, "the whole checkout shows");
    await shot("changes");
  }
}
