// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors
// The agent's pictures on the finish card (#659), opened, compared, drawn on and answered on a sample session.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";

const pause = (ms) => new Promise((done) => setTimeout(done, ms));
// Two frames, red then blue, 100 ms each, for ever.
const GIF =
  "data:image/gif;base64,R0lGODlhAgACAPAAAP8AAAAA/yH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAAgACAAACAoRRACH5BAAKAAAALAAAAAACAAIAAAICjFMAOw==";

/** `part` runs one half alone (--part=view or --part=quiet), so both can go at once. */
export async function checkTurnPictures({ send, evaluate, base, part }) {
  await mkdir("../build", { recursive: true });
  await send("Emulation.setLocaleOverride", { locale: "en-US" });
  await send("Emulation.setUserAgentOverride", { userAgent: "Openbar tests", acceptLanguage: "en-US" });
  await send("Emulation.setDeviceMetricsOverride", {
    width: 1440,
    height: 900,
    screenWidth: 1440,
    screenHeight: 900,
    deviceScaleFactor: 1,
    mobile: false,
  });
  const motion = (value) =>
    send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value }] });
  const until = async (expression, what) => {
    for (let i = 0; i < 120; i++) {
      if (await evaluate(expression)) return;
      await pause(50);
    }
    assert.fail(`Never happened: ${what}`);
  };
  const shot = async (name) => {
    const { data } = await send("Page.captureScreenshot", { format: "png" });
    await writeFile(`../build/turn-pictures-${name}.png`, Buffer.from(data, "base64"));
  };
  const key = async (name, code, modifiers = 0) => {
    const event = { key: name, code: name, windowsVirtualKeyCode: code, modifiers };
    await send("Input.dispatchKeyEvent", { type: "keyDown", ...event });
    await send("Input.dispatchKeyEvent", { type: "keyUp", ...event });
    await pause(80);
  };
  const mouse = (type, x, y, buttons = 1) =>
    send("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons, clickCount: 1 });
  const middle = (find) =>
    evaluate(
      `(() => { const e = ${find}; if (!e) return null; const r = e.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2, r.width, r.height]; })()`,
    );
  const click = async (find) => {
    const at = await middle(find);
    assert(at, `there is ${find}`);
    await mouse("mousePressed", at[0], at[1]);
    await mouse("mouseReleased", at[0], at[1], 0);
    await pause(100);
  };
  const css = (selector) => `document.querySelector(${JSON.stringify(selector)})`;
  const named = (words) =>
    `[...document.querySelectorAll('.s-picture-view button')].find((b) => (b.getAttribute('aria-label') ?? b.innerText).trim() === ${JSON.stringify(words)})`;
  const large = async (x, y) => {
    const r = await middle(css(".s-picture-large img"));
    return [r[0] + r[2] * (x - 0.5), r[1] + r[3] * (y - 0.5)];
  };

  const open = async (which) => {
    await send("Page.navigate", { url: `${base}island.html?desktop&sessions&handoff&case=clean` });
    await pause(300);
    await until(`!!document.querySelector('.s-handoff')`, "the finish card shows");
    await evaluate(`(async () => {
      const { bridge } = await import('/src/shared/bridge.ts');
      window.sessions = (await import('/src/sessions/store.ts')).useSessions;
      const draw = (width, height, back, button) => {
        const c = Object.assign(document.createElement('canvas'), { width, height });
        const x = c.getContext('2d');
        x.fillStyle = back; x.fillRect(0, 0, width, height);
        x.fillStyle = '#8b8b93'; x.fillRect(width * 0.08, height * 0.1, width * 0.4, height * 0.06);
        x.fillStyle = button; x.fillRect(width * 0.08, height * 0.7, width * 0.25, height * 0.14);
        return c.toDataURL('image/png');
      };
      const files = {
        'home-before.png': draw(1200, 800, '#ffffff', '#c9c9cf'),
        'home-after.png': draw(1200, 800, '#17171c', '#7d6bff'),
        'wide.png': draw(2400, 300, '#20303a', '#4ad295'),
        'spinner.gif': ${JSON.stringify(GIF)},
        'broken.png': null,
      };
      const list = ${JSON.stringify(which)};
      window.files = files;
      window.changed = {};
      window.acts = []; window.kept = []; window.sent = [];
      bridge.sessions.turnPictures = async () => list.map((name) => ({ name, path: '/shop/' + name }));
      bridge.sessions.turnPicture = async (_, path) => { const name = path.slice(6); return files[name] ? { image: files[name], changed: !!window.changed[name] } : null; };
      bridge.sessions.turnPictureAct = async (...act) => { window.acts.push(act); return act[2] !== 'reveal'; };
      bridge.sessions.attachImage = async (image) => { window.kept.push(image); return { path: '/kept/' + window.kept.length + '.png', preview: image }; };
      bridge.sessions.reply = async (...reply) => { window.sent.push(reply); return null; };
      const { snapshot } = window.sessions.getState();
      window.heights = [];
      const page = document.querySelector('.s-detail-page');
      const card = () => { const s = document.querySelector('.s-turn-pictures'); window.heights.push(s ? s.offsetHeight : 0); window.frame = requestAnimationFrame(card); };
      card();
      window.sessions.getState().receive({ ...snapshot, previews: true, sessions: snapshot.sessions.map((s) => s.id === 'd4' ? { ...s, phase: 'finished', turnStarted: 50, acceptsReplies: true, remote: undefined } : s) });
      await document.fonts.ready;
    })()`);
    await until(`!!document.querySelector('.s-turn-picture')`, "the pictures show");
    await pause(900);
    await evaluate(`document.querySelector('.s-turn-pictures').scrollIntoView({ block: 'center' })`);
    await pause(200);
  };

  if (part !== "quiet") {
    await motion("no-preference");
    await open(["home-before.png", "home-after.png", "wide.png", "spinner.gif"]);
    const row = await evaluate(`(() => {
      cancelAnimationFrame(window.frame);
      const thumbs = [...document.querySelectorAll('.s-turn-picture')];
      const section = document.querySelector('.s-turn-pictures').getBoundingClientRect();
      return {
        heights: [...new Set(window.heights)].length,
        same: new Set(thumbs.map((t) => Math.round(t.getBoundingClientRect().height))).size,
        size: thumbs.map((t) => [t.offsetWidth, t.offsetHeight]),
        inside: thumbs.every((t) => t.getBoundingClientRect().right <= section.right + 1),
        delays: thumbs.map((t) => getComputedStyle(t).animationDelay),
        after: !!(document.querySelector('.s-handoff').compareDocumentPosition(document.querySelector('.s-turn-pictures')) & 4),
      };
    })()`);
    assert.equal(row.heights, 2, "the card's height changes once");
    assert(row.same === 1 && row.inside && row.after, JSON.stringify(row));
    assert(
      row.size.every(([w, h]) => w >= 32 && h >= 32),
      JSON.stringify(row.size),
    );
    assert.deepEqual(row.delays, ["0s", "0.04s", "0.08s", "0.12s"]);
    // It moves: another frame shows while it is on the screen.
    assert.match(await evaluate(`document.querySelectorAll('.s-turn-picture img')[3].src`), /^data:image\/gif/);
    await shot("1-card");

    // It grows from its own place, and the arrows go through the turn's pictures.
    await click(css(".s-turn-picture"));
    await until(`!!document.querySelector('.s-picture-view[data-shown]')`, "it opens large");
    const from = await evaluate(
      `(() => { const [a] = document.querySelector('.s-picture-view').getAnimations(); return a?.effect.getKeyframes()[0].transform ?? null; })()`,
    );
    assert.match(from ?? "", /translate\(.*scale\(0\.\d+\)/, "from the thumbnail");
    await pause(400);
    await shot("2-large");
    const view = await evaluate(`(() => {
      const d = document.querySelector('.s-picture-view');
      const r = d.getBoundingClientRect();
      return { fits: r.left >= 0 && r.top >= 0 && r.right <= innerWidth && r.bottom <= innerHeight,
        small: [...d.querySelectorAll('button')].filter((b) => b.offsetHeight < 32 || b.offsetWidth < 32).length,
        focus: d.contains(document.activeElement) };
    })()`);
    assert.deepEqual(view, { fits: true, small: 0, focus: true });
    await key("ArrowRight", 39);
    await until(`document.querySelector('.s-picture-name').innerText === 'home-after.png'`, "the next picture");

    // Before and after, on top of each other.
    await click(named("Compare before and after"));
    await until(`!!document.querySelector('.s-picture-compare input')`, "they lie on top of each other");
    await click(css(".s-picture-compare input"));
    await key("ArrowLeft", 37);
    assert.equal(await evaluate(`document.querySelector('.s-picture-name').innerText`), "home-after.png");
    await pause(150);
    await shot("3-compare");
    await click(named("Compare before and after"));
    await key("ArrowRight", 39);
    await key("ArrowRight", 39);
    await until(`document.querySelector('.s-picture-name').innerText === 'spinner.gif'`, "the last picture");
    assert.equal(await evaluate(`!!${named("Compare before and after")}`), false, "only for the pair");
    await key("ArrowRight", 39);
    await key("ArrowLeft", 37);
    await key("ArrowLeft", 37);
    await until(`document.querySelector('.s-picture-name').innerText === 'home-after.png'`, "back again");

    // Copied as it is shown; what can't be done is said.
    await click(named("Copy"));
    await click(named("Show in folder"));
    await until(`!!document.querySelector('.s-picture-note.is-problem')`, "it says it didn't work");
    assert.deepEqual(
      await evaluate(`window.acts.map(([id, path, action, png]) => [id, path, action, png?.slice(0, 15) ?? null])`),
      [
        ["d4", "/shop/home-after.png", "copy", "data:image/png;"],
        ["d4", "/shop/home-after.png", "reveal", null],
      ],
    );

    // Drawn on and answered: it is in the reply box with its marks.
    await click(named("Arrow"));
    await mouse("mousePressed", ...(await large(0.7, 0.3)));
    await mouse("mouseMoved", ...(await large(0.5, 0.5)));
    await mouse("mouseMoved", ...(await large(0.35, 0.7)));
    await mouse("mouseReleased", ...(await large(0.35, 0.7)), 0);
    await pause(100);
    assert.equal(
      await evaluate("getComputedStyle(document.querySelector('.s-picture-view.is-drawing')).opacity"),
      "1",
      "it stays on the screen",
    );
    await shot("4-drawn");
    await key("Escape", 27);
    assert(await evaluate(`!!document.querySelector('.s-picture-view') && !document.querySelector('.is-drawing')`));
    await click(named("Reply about this"));
    await until(
      `!document.querySelector('.s-picture-view') && !!document.querySelector('.s-reply-image img')`,
      "it goes to the reply box",
    );
    assert(await evaluate(`document.activeElement.classList.contains('s-reply-field')`), "ready for the words");
    await pause(200);
    await shot("5-reply");

    // Opened from the reply box the marks can still be changed.
    await click(css(".s-reply-image-draw"));
    await until(`!!document.querySelector('.s-picture-view[data-shown]')`, "it opens from the reply box");
    await pause(350);
    await key("z", 90, 2);
    await click(named("Box"));
    await mouse("mousePressed", ...(await large(0.05, 0.65)));
    await mouse("mouseMoved", ...(await large(0.36, 0.88)));
    await mouse("mouseReleased", ...(await large(0.36, 0.88)), 0);
    await key("Escape", 27);
    await key("Escape", 27);
    await until(`!document.querySelector('.s-picture-view')`, "it closes");
    await evaluate(`document.querySelector('.s-reply-field').focus()`);
    await send("Input.insertText", { text: "Too bright" });
    await key("Enter", 13);
    await until(`window.sent.length === 1`, "it is sent");
    const marks = await evaluate(`(async () => {
      const [id, words, paths] = window.sent[0];
      const image = new Image(); image.src = window.kept.at(-1); await image.decode();
      const c = Object.assign(document.createElement('canvas'), { width: image.naturalWidth, height: image.naturalHeight });
      const x = c.getContext('2d'); x.drawImage(image, 0, 0);
      const red = (u, v) => { for (let d = -8; d <= 8; d += 2) { const [r, g, b] = x.getImageData(Math.round(u * c.width) + d, Math.round(v * c.height), 1, 1).data; if (r > 200 && g < 120 && b < 120) return true; } return false; };
      return { id, words, paths, kept: window.kept.length, size: [c.width, c.height], box: red(0.05, 0.75) && red(0.36, 0.75), arrow: red(0.5, 0.5) };
    })()`);
    assert.deepEqual(marks, {
      id: "d4",
      words: "Too bright",
      paths: ["/kept/2.png"],
      kept: 2,
      size: [1200, 800],
      box: true,
      arrow: false,
    });
    console.log("Turn pictures: view passed.");
  }

  if (part !== "view") {
    // One that can't be shown says so, one written over says it changed, and nothing moves.
    await motion("reduce");
    await open(["spinner.gif", "broken.png", "home-after.png"]);
    await until(
      `document.querySelectorAll('.s-turn-picture').length === 3 && !!document.querySelector('.s-turn-picture img')`,
      "they show",
    );
    assert.match(await evaluate(`document.querySelector('.s-turn-picture img').src`), /^data:image\/png/, "held still");
    await shot("6-reduced");
    await click(css(".s-turn-picture.is-gone"));
    await until(`!!document.querySelector('.s-picture-view[data-shown] .s-picture-gone')`, "it says it can't be shown");
    await pause(250);
    await shot("7-gone");
    await evaluate(`window.changed['home-after.png'] = true`);
    await key("ArrowRight", 39);
    await until(`/has changed/.test(document.querySelector('.s-picture-note')?.innerText ?? '')`, "it says it changed");
    await shot("8-changed");
    await key("Escape", 27);
    await until(`!document.querySelector('.s-picture-view')`, "it closes");
    // Previews off: no pictures at all.
    await evaluate(
      `(() => { const { snapshot, receive } = window.sessions.getState(); receive({ ...snapshot, previews: false }); })()`,
    );
    await until(`!document.querySelector('.s-turn-pictures')`, "previews off shows none");
    console.log("Turn pictures: quiet passed.");
  }
}
