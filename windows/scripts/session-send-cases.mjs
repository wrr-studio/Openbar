// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors
// "Send to session" on the screenshot preview (#659), clicked and typed through on sample sessions.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";

const pause = (ms) => new Promise((done) => setTimeout(done, ms));

/** `scale` runs one display scale alone, so several can go at once. */
export async function checkSessionSend({ send, evaluate, base, scale }) {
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
  const shot = async (name) => {
    const { data } = await send("Page.captureScreenshot", { format: "png" });
    await writeFile(`../build/session-send-${name}.png`, Buffer.from(data, "base64"));
  };
  const key = async (name, code, modifiers = 0) => {
    const base = { key: name, code: name, windowsVirtualKeyCode: code, modifiers };
    await send("Input.dispatchKeyEvent", { type: "keyDown", ...base });
    await send("Input.dispatchKeyEvent", { type: "keyUp", ...base });
    await pause(80);
  };
  const mouse = (type, x, y, buttons = 1) =>
    send("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons, clickCount: 1 });
  const click = async (selector) => {
    const at = await evaluate(
      `(() => { const e = document.querySelector(${JSON.stringify(selector)}); if (!e) return null; const r = e.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()`,
    );
    assert(at, `there is a ${selector}`);
    await mouse("mousePressed", ...at);
    await mouse("mouseReleased", ...at, 0);
    await pause(120);
  };
  const picked = () => evaluate(`document.querySelector('.shot-send [aria-selected="true"]')?.innerText ?? null`);
  const box = (selector) =>
    evaluate(
      `(() => { const r = document.querySelector(${JSON.stringify(selector)}).getBoundingClientRect(); return { x: r.x, y: r.y, width: r.width, height: r.height, right: r.right, bottom: r.bottom }; })()`,
    );

  const motion = (value) =>
    send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value }] });
  await motion("no-preference");
  const open = async (count = 0) => {
    await send("Page.navigate", { url: `${base}island.html?desktop&sessions&screenshot-preview` });
    await pause(300);
    await until(`document.querySelector('.shot-preview--embedded img')?.complete === true`, "the preview shows");
    await evaluate(`(async () => {
      window.island = (await import('/src/island/store.ts')).useIsland;
      window.sessions = (await import('/src/sessions/store.ts')).useSessions;
      const { bridge } = await import('/src/shared/bridge.ts');
      window.sent = [];
      window.kept = [];
      window.answer = null;
      bridge.sessions.attachImage = async (image) => { window.kept.push(image); return { path: 'C:/pictures/' + window.kept.length + '.png', preview: image }; };
      window.keyboard = 0;
      bridge.setFocusable = async (focusable, take) => { if (focusable && take) window.keyboard += 1; };
      bridge.sessions.reply = async (...reply) => { window.sent.push(reply); return window.answer; };
      const count = ${count};
      if (count) {
        const { snapshot } = window.sessions.getState();
        const like = snapshot.sessions.find((s) => s.acceptsReplies && s.phase === 'idle') ?? snapshot.sessions.find((s) => s.acceptsReplies);
        window.sessions.getState().receive({ ...snapshot, canStart: true, sessions: Array.from({ length: count }, (_, i) => ({ ...like, id: 'many' + i, title: 'Session ' + (i + 1), project: 'shop', phase: 'idle', waitingFor: undefined, permission: undefined, lastActive: 1000 - i, remote: i === 2 ? 'box' : undefined })) });
      }
      await document.fonts.ready;
    })()`);
    await until(`!!document.querySelector('.shot-send-open:not(:disabled)')`, "the button is there and ready");
    // The island settles in its open size.
    await pause(900);
  };

  await send("Emulation.setDeviceMetricsOverride", {
    width: 1440,
    height: 900,
    screenWidth: 1440,
    screenHeight: 900,
    deviceScaleFactor: scale,
    mobile: false,
  });
  // Three sessions: the island grows as far as they need, a reason under the words included.
  await open(3);
  await click(".shot-send-open");
  await until(`!!document.querySelector('.shot-send-list')`, "the short list opens");
  assert.equal(await evaluate("window.keyboard"), 1, "the island takes the keyboard for the words");
  await click(".shot-send-field");
  assert.equal(await evaluate("window.keyboard"), 2, "and again on a click, as on Linux that alone doesn't");
  await pause(900);
  await shot(`0-short-${scale}`);
  const spare = () =>
    evaluate(`(() => {
      const list = document.querySelector('.shot-send-list');
      const last = [...list.children].at(-1).getBoundingClientRect();
      const root = document.querySelector('.n-capture-preview').getBoundingClientRect();
      return { left: root.bottom - last.bottom, hidden: list.scrollHeight - list.clientHeight };
    })()`);
  const short = await spare();
  assert(short.left >= 8 && short.left < 60 && short.hidden <= 1, `a short list: ${JSON.stringify(short)}`);
  await evaluate(`window.answer = 'unreachable'`);
  await click(".shot-send-go");
  await until(`!!document.querySelector('.shot-send-problem')`, "the reason shows");
  await pause(200);
  const told = await spare();
  assert(told.left >= 0 && told.hidden <= 1, `with a reason: ${JSON.stringify(told)}`);

  await open(20);
  assert.equal(
    await evaluate(`document.querySelector('.shot-toolbar button').className`),
    "shot-send-open",
    "the first button",
  );
  if (scale === 1) await shot("1-preview");
  const before = await box(".shot-picture img");
  await click(".shot-send-open");
  await until(`!!document.querySelector('.shot-send-list')`, "the list opens");
  await pause(900);
  const after = await box(".shot-picture img");
  await shot(`2-list-${scale}`);
  assert(
    Math.abs(before.x - after.x) < 1.5 &&
      Math.abs(before.y - after.y) < 1.5 &&
      Math.abs(before.width - after.width) < 1.5,
    `the picture stays where it is: ${JSON.stringify({ before, after })}`,
  );

  // Twenty sessions scroll inside the list; nothing covers the picture or leaves the island.
  const layout = await evaluate(`(() => {
    const list = document.querySelector('.shot-send-list');
    const parts = [...document.querySelectorAll('.shot-send, .shot-tools, .shot-send-row, .shot-send-find, .shot-send-list')];
    const picture = document.querySelector('.shot-picture').getBoundingClientRect();
    const root = document.querySelector('.n-capture-preview').getBoundingClientRect();
    return {
      scrolls: list.scrollHeight > list.clientHeight + 20,
      listHeight: list.clientHeight,
      under: parts.every((p) => p.getBoundingClientRect().top >= picture.bottom - 1),
      inside: parts.every((p) => p.getBoundingClientRect().bottom <= root.bottom + 1),
      small: [...document.querySelectorAll('.shot-send button, .shot-tools button, .shot-send-open')].filter((b) => b.offsetHeight < 32 || b.offsetWidth < 32).map((b) => b.className),
      focused: document.activeElement?.className,
    };
  })()`);
  assert(layout.scrolls && layout.under && layout.inside && layout.listHeight > 90, JSON.stringify(layout));
  assert.deepEqual(layout.small, [], "every target is at least 32 px");
  assert.equal(layout.focused, "shot-send-field", "the words come first");

  // Arrows pass the session that takes text only; typing filters; Enter sends.
  assert.match(await picked(), /Session 1\b/);
  await key("ArrowDown", 40);
  await key("ArrowDown", 40);
  assert.match(await picked(), /Session 4\b/, "the one on a host is passed over");
  await click(".shot-send-find input");
  await send("Input.insertText", { text: "session 17" });
  await pause(100);
  assert.match(await picked(), /Session 17\b/);
  assert.equal(await evaluate(`document.querySelectorAll('.shot-send-session:not(.is-new)').length`), 1);
  await click(".shot-send-field");
  await send("Input.insertText", { text: "This button is off" });

  // An arrow and a number land where they were drawn, whatever the display's scale.
  const place = async (x, y) => {
    const r = await box(".shot-picture img");
    return [r.x + r.width * x, r.y + r.height * y];
  };
  await click(".shot-tool:nth-of-type(2)");
  await pause(700);
  const large = await box(".shot-picture img");
  assert(large.width > after.width * 1.2, `drawn on, the picture is larger: ${after.width} to ${large.width}`);
  const [from, to] = [await place(0.25, 0.25), await place(0.75, 0.75)];
  await mouse("mousePressed", ...from);
  await mouse("mouseMoved", (from[0] + to[0]) / 2, (from[1] + to[1]) / 2);
  await mouse("mouseMoved", ...to);
  await mouse("mouseReleased", ...to, 0);
  await click(".shot-tool:nth-of-type(4)");
  await mouse("mousePressed", ...(await place(0.1, 0.8)));
  await mouse("mouseReleased", ...(await place(0.1, 0.8)), 0);
  await pause(150);
  await shot(`3-drawing-${scale}`);
  await key("z", 90, 2);
  await mouse("mousePressed", ...(await place(0.1, 0.8)));
  await mouse("mouseReleased", ...(await place(0.1, 0.8)), 0);
  await key("Escape", 27);
  await until(`!document.querySelector('.shot-preview.is-drawing')`, "Escape leaves the drawing");
  assert(await evaluate(`!!document.querySelector('.shot-send-list')`), "and only the drawing");
  await pause(500);
  await shot(`4-marked-${scale}`);

  // It can't go: the reason shows, and everything stays.
  await evaluate(`window.answer = 'unreachable'`);
  await click(".shot-send-field");
  await key("Enter", 13);
  await until(`!!document.querySelector('.shot-send-problem')`, "the reason shows");
  await pause(250);
  await shot(`5-problem-${scale}`);
  await evaluate(`window.answer = null`);
  await key("Enter", 13);
  await until(`window.sent.length === 2`, "it is sent");
  await until(
    `(() => { const e = document.querySelector('.shot-sent span'); return !!e && /Sent to Session 17/.test(e.innerText) && e.checkVisibility() && +getComputedStyle(e).opacity === 1; })()`,
    "it says where, for all to see",
  );
  await shot(`6-sent-${scale}`);
  const result = await evaluate(`(async () => {
    const [id, words, paths] = window.sent[1];
    const image = new Image();
    image.src = window.kept.at(-1);
    await image.decode();
    const canvas = Object.assign(document.createElement('canvas'), { width: image.naturalWidth, height: image.naturalHeight });
    const ctx = canvas.getContext('2d');
    ctx.drawImage(image, 0, 0);
    const red = (x, y) => { const [r, g, b] = ctx.getImageData(Math.round(x * canvas.width), Math.round(y * canvas.height), 1, 1).data; return r > 200 && g < 120 && b < 120; };
    const near = (x, y) => [-6, -3, 0, 3, 6].some((d) => red(x + d / canvas.width, y - d / canvas.height));
    return { id, words, paths, kept: window.kept.length, size: [canvas.width, canvas.height], line: near(0.5, 0.5), start: near(0.255, 0.26), clear: !near(0.5, 0.2), number: red(0.1, 0.77) || red(0.09, 0.8) };
  })()`);
  assert.deepEqual(
    result,
    {
      id: "many16",
      words: "This button is off",
      paths: ["C:/pictures/1.png"],
      kept: 1,
      size: [1280, 720],
      line: true,
      start: true,
      clear: true,
      number: true,
    },
    "the words and the marked picture, kept once for both tries",
  );
  await until(`!document.querySelector('.shot-preview')`, "and the preview closes");

  if (scale === 1) {
    // The last entry opens New session on the prompt, with the picture and the words.
    await open(3);
    await click(".shot-send-open");
    await until(`!!document.querySelector('.shot-send-field')`, "the list opens again");
    await pause(700);
    await send("Input.insertText", { text: "Make it like this" });
    await click(".shot-send-session.is-new");
    await until(`!!document.querySelector('.s-new-pictures img')`, "New session opens with the picture");
    await pause(900);
    assert.equal(await evaluate(`document.querySelector('.s-step-prompt').value`), "Make it like this");
    await shot("7-new-session");
    // Reduced motion: nothing moves, it only fades.
    await motion("reduce");
    await open(2);
    await click(".shot-send-open");
    await until(`!!document.querySelector('.shot-send')`, "the list opens without motion");
    assert.equal(
      await evaluate(`getComputedStyle(document.querySelector('.shot-send')).animationName`),
      "shot-send-fade",
    );
    await motion("no-preference");
  }
  console.log(`Session send: ${scale * 100} % passed.`);
}
