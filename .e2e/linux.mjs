// Drives the real app on a Windows desktop: a screenshot of a page a stand-in
// agent serves goes to that agent with an arrow and words, and the pictures
// the agent answers with are looked at, compared and answered.
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { cpSync, existsSync, mkdirSync, openSync, readFileSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const exe = resolve(process.argv[2]);
const out = resolve(process.argv[3] ?? "shots");
mkdirSync(out, { recursive: true });
const pause = (ms) => new Promise((done) => setTimeout(done, ms));
async function until(test, what, ms = 20000) {
  const end = Date.now() + ms;
  for (;;) {
    const got = await Promise.resolve().then(test).catch(() => null);
    if (got) return got;
    if (Date.now() > end) throw new Error(`never happened: ${what}`);
    await pause(100);
  }
}

// The hand on the mouse: xdotool on Xvfb.
const x = (...args) => execFileSync("xdotool", args.map(String), { encoding: "utf8" }).trim();
const act = async (command) => {
  const [verb, ...rest] = command.split(" ");
  const all = rest.join(" ");
  if (verb === "move") x("mousemove", ...rest);
  else if (verb === "down") x("mousedown", 1);
  else if (verb === "up") x("mouseup", 1);
  else if (verb === "keys") {
    const named = { "{ENTER}": "Return", "{ESC}": "Escape", "{LEFT}": "Left", "{RIGHT}": "Right" }[all];
    if (named) x("key", "--clearmodifiers", named);
    else x("type", "--delay", "14", all);
  } else if (verb === "front") return "ok " + x("getactivewindow", "getwindowname");
  else if (verb === "shot") {
    execFileSync("import", ["-window", "root", all]);
    return "ok " + x("getdisplaygeometry").replace(" ", "x");
  }
  return "ok";
};
let count = 0;
const shot = async (name) => console.log("shot", name, await act(`shot ${join(out, `${String(++count).padStart(2, "0")}-${name}.png`)}`));
async function click(x, y) {
  await act(`move ${Math.round(x)} ${Math.round(y)}`); await pause(120);
  await act("down"); await pause(50); await act("up"); await pause(250);
}
async function drag(from, to, steps = 14) {
  await act(`move ${Math.round(from[0])} ${Math.round(from[1])}`); await pause(120); await act("down"); await pause(60);
  for (let i = 1; i <= steps; i++) {
    await act(`move ${Math.round(from[0] + ((to[0] - from[0]) * i) / steps)} ${Math.round(from[1] + ((to[1] - from[1]) * i) / steps)}`);
    await pause(22);
  }
  await act("up"); await pause(200);
}

const [W, H] = (await act(`shot ${join(out, "00-start.png")}`)).split(" ")[1].split("x").map(Number);
console.log("the screen:", W, H);

// The agents' folders, their page, and the pictures the agent will "make".
const work = join(homedir(), "code");
const shop = join(work, "fern-shop");
for (const folder of [shop, join(work, "api"), join(work, "docs")]) {
  mkdirSync(folder, { recursive: true });
  execFileSync("git", ["init", "-q", folder]);
}
const page = readFileSync(join(here, "page.html"), "utf8");
writeFileSync(join(shop, "index.html"), page.replace("PAD", "1px 4px").replace("RAD", "1px"));
writeFileSync(join(shop, "after.html"), page.replace("PAD", "12px 26px").replace("RAD", "9px"));
cpSync(join(here, "server.mjs"), join(shop, "server.mjs"));
const edge = "google-chrome";
for (const [name, file] of [["before", "index.html"], ["after", "after.html"]])
  execFileSync(edge, ["--headless=new", `--user-data-dir=${join(tmpdir(), "edge-shots")}`, "--hide-scrollbars", "--window-size=760,400", `--screenshot=${join(out, `cart-${name}.png`)}`, `file://${join(shop, file)}`], { stdio: "ignore" });

// A real Claude Code on a stand-in model serves the page.
spawn("python3", [join(here, "model.py"), process.cwd().replaceAll("\\", "/"), out], { stdio: "inherit" });
const key = "sk-ant-openbar-mock-0000000000";
const trusted = { hasTrustDialogAccepted: true, hasCompletedProjectOnboarding: true };
mkdirSync(join(homedir(), ".claude"), { recursive: true });
writeFileSync(join(homedir(), ".claude.json"), JSON.stringify({ hasCompletedOnboarding: true, lastOnboardingVersion: "9.9.9", theme: "dark", customApiKeyResponses: { approved: [key.slice(-20)], rejected: [] }, projects: { [shop]: trusted, [shop.replaceAll("\\", "/")]: trusted } }));
writeFileSync(join(homedir(), ".claude", "settings.json"), JSON.stringify({ permissions: { allow: ["Bash"], defaultMode: "acceptEdits" } }));
const env = { ...process.env, ANTHROPIC_BASE_URL: "http://127.0.0.1:18630", ANTHROPIC_API_KEY: key, CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: "1", DISABLE_AUTOUPDATER: "1" };
for (const name of ["CI", "GITHUB_ACTIONS"]) delete env[name];
const terminal = (folder, title, command) =>
  spawn("xterm", ["-T", title, "-geometry", "90x24+40+60", "-e", "tmux", "new-session", "-s", title, "-c", folder, command], { env, cwd: folder, detached: true, stdio: "ignore" });
await pause(1500);
terminal(shop, "shop", 'claude "Start the page"');
await until(() => fetch("http://127.0.0.1:5173/").then((r) => r.ok), "the page is served", 60000).catch(async (e) => { await shot("no-page"); console.log(e.message); process.exit(1); });
// Whatever it asks as it starts is left unanswered.
await pause(6000);
await shot("claude-code");
await act("keys {ESC}");
await pause(1200);
await shot("claude-code-ready");
// Two more, newer at work, so only the captured page can pick the shop's session.
const standIn = join(work, "claude");
cpSync(process.execPath, standIn);
for (const [folder, id, name] of [["api", 2, "rate-limits"], ["docs", 3, "release-notes"]]) {
  terminal(join(work, folder), name, `"${standIn}" "${join(here, "claude.mjs")}" "${homedir()}" "${join(work, folder)}" 5d0c7a52-0000-4000-8000-00000000000${id} ${name} "${out}"`);
  await pause(900);
}
spawn(edge, ["--no-first-run", "--no-default-browser-check", `--user-data-dir=${join(tmpdir(), "edge-page")}`, `--window-position=${Math.round(W * 0.2)},${Math.round(H * 0.21)}`, `--window-size=${Math.round(W * 0.57)},${Math.round(H * 0.67)}`, "http://localhost:5173/"], { detached: true, stdio: "ignore" });

// The app, with a settings file of its own.
const settings = join(homedir(), ".config", "com.openbar.island");
mkdirSync(settings, { recursive: true });
writeFileSync(join(settings, "settings.json"), JSON.stringify({
  onboarded: true,
  island: { language: "en-US", shareUsageStats: false, checkUpdates: false, sections: { agents: true, sessions: true }, festive: "never" },
  sessions: { previews: true },
}));
const app = spawn(exe, [], { env: { ...process.env, WEBKIT_INSPECTOR_HTTP_SERVER: "127.0.0.1:9333", WEBKIT_DISABLE_DMABUF_RENDERER: "1", NO_AT_BRIDGE: "1" }, stdio: ["ignore", openSync(join(out, "app.log"), "a"), openSync(join(out, "app.log"), "a")] });
app.on("exit", (code) => console.log("the app left with", code));

/** The island's page through WebKit's inspector, which wraps each message in one for its target. */
async function attach(part, ms = 60000) {
  const tryOne = (path) =>
    new Promise((done) => {
      const ws = new WebSocket("ws://127.0.0.1:9333" + path);
      let seq = 0, target = null;
      const open = new Map();
      const send = (method, params) => {
        const id = ++seq;
        ws.send(JSON.stringify({ id: id + 1e6, method: "Target.sendMessageToTarget", params: { targetId: target, message: JSON.stringify({ id, method, params }) } }));
        return new Promise((ok) => open.set(id, ok));
      };
      const one = async (expression) => {
        const { result } = await send("Runtime.evaluate", { expression, returnByValue: true });
        if (result?.wasThrown) throw new Error(JSON.stringify(result).slice(0, 600));
        return result?.result?.value;
      };
      ws.onerror = () => done(null);
      ws.onmessage = async ({ data }) => {
        const m = JSON.parse(data);
        if (m.method === "Target.targetCreated" && !target) {
          target = m.params.targetInfo.targetId;
          const page = { evaluate: one, close: () => ws.close() };
          if (String(await one("location.href")).includes(part)) done(page);
          else { ws.close(); done(null); }
        } else if (m.method === "Target.dispatchMessageFromTarget") {
          const inner = JSON.parse(m.params.message);
          open.get(inner.id)?.(inner);
          open.delete(inner.id);
        }
      };
      setTimeout(() => done(null), 5000);
    });
  return until(async () => {
    const html = await (await fetch("http://127.0.0.1:9333/")).text();
    for (const path of new Set(html.match(/\/socket\/\d+\/\d+\/\w+/g) ?? [])) {
      const page = await tryOne(path);
      if (page) return page;
    }
    return null;
  }, `a page with ${part}`, ms);
}
const island = await attach("island").catch(async (error) => {
  console.log(error.message, "| app:", app.pid, app.exitCode);
  await shot("no-island");
  console.log(await fetch("http://127.0.0.1:9333/").then((r) => r.text()).catch((e) => String(e.cause ?? e)));
  console.log(readFileSync(join(out, "app.log"), "utf8").slice(-3000));
  process.exit(1);
});
const has = (selector, extra = "true") => island.evaluate(`(() => { const e = document.querySelector(${JSON.stringify(selector)}); return !!e && (${extra}); })()`);
/** The middle of an element, in pixels of the screen. */
const at = (selector, dx = 0.5, dy = 0.5) => until(() => island.evaluate(`(() => {
  const e = document.querySelector(${JSON.stringify(selector)}); if (!e) return null;
  e.scrollIntoView?.({ block: "nearest" });
  const r = e.getBoundingClientRect(); if (!r.width) return null;
  return [(window.screenX + r.x + r.width * ${dx}) * devicePixelRatio, (window.screenY + r.y + r.height * ${dy}) * devicePixelRatio]; })()`), `${selector} is there`);
const press = async (selector) => click(...(await at(selector)));

const film = spawn("ffmpeg", ["-hide_banner", "-loglevel", "error", "-f", "x11grab", "-framerate", "15", "-video_size", `${W}x${H}`, "-i", process.env.DISPLAY, "-c:v", "libx264", "-preset", "ultrafast", "-crf", "18", "-pix_fmt", "yuv420p", "-y", join(out, "film.mp4")], { stdio: ["pipe", "ignore", "inherit"] });
film.on("error", () => console.log("no ffmpeg"));
let failed = null;
const heard = () => (existsSync(join(out, "heard.jsonl")) ? readFileSync(join(out, "heard.jsonl"), "utf8").trim().split("\n").map((l) => JSON.parse(l)) : []).filter((x) => x.pictures.length);
try {
  await until(() => island.evaluate(`document.body.innerText.length > 0 || !!document.querySelector('[class*="island"]')`), "the island draws");
  await pause(6000);
  // The page in front, by a click on it, past the terminals.
  await click(W * 0.68, H * 0.8);
  await pause(700);
  console.log("in front:", await act("front"));
  await shot("desktop");

  // 1. A screenshot of the page, from the app's own tool.
  await island.evaluate(`(() => { const t = window.__TAURI_INTERNALS__, was = t.invoke; window.__log = []; t.invoke = (name, ...rest) => { const p = was(name, ...rest); if (/capture|reply|attach|preview/.test(name)) p.then((r) => window.__log.push(name + ' -> ' + JSON.stringify(r)?.slice(0, 300)), (e) => window.__log.push(name + ' !! ' + JSON.stringify(e)?.slice(0, 300))); return p; }; return 1; })()`);
  await island.evaluate(`window.dispatchEvent(new Event("openbar:screenshot")), 1`);
  await pause(2500);
  const overlay = await attach("capture.html", 6000).catch(() => null);
  if (overlay) {
    await overlay.evaluate("(window.__raf = 0, window.__t = 0, requestAnimationFrame(() => (window.__raf = 1)), setTimeout(() => (window.__t = 1), 0), 1)");
    await pause(1000);
    console.log("overlay:", await overlay.evaluate("JSON.stringify({ state: document.visibilityState, raf: window.__raf, timer: window.__t, text: document.body.innerText.slice(0, 80), canvas: document.querySelectorAll('canvas').length, w: innerWidth, h: innerHeight })"));
  } else console.log("no overlay page");
  await shot("selecting");
  await drag([W * 0.215, H * 0.305], [W * 0.75, H * 0.83], 24);
  await until(() => has(".shot-preview img", "e.complete"), "the preview shows", 15000);
  await pause(900);
  await shot("preview");

  // 2. Send to session: the shop's is picked, as its server was captured.
  console.log("buttons:", await island.evaluate(`[...document.querySelectorAll('.shot-toolbar button, .shot-preview button')].map((b) => b.ariaLabel || b.innerText).join(' | ')`));
  const send = await island.evaluate(`(() => { const b = [...document.querySelectorAll('button')].find((b) => (b.ariaLabel || b.innerText).trim() === 'Send to session'); if (b) b.id = 'e2e-send'; return !!b; })()`);
  assert(send, "the preview has Send to session");
  await press("#e2e-send");
  await until(() => has(".shot-send-session"), "the sessions are listed");
  await pause(700);
  const list = await island.evaluate(`[...document.querySelectorAll('.shot-send-session')].map((s) => (s.classList.contains('is-picked') ? '* ' : '  ') + s.innerText.replaceAll('\\n', ' / '))`);
  console.log("listed:", list);
  await shot("send-list");
  assert(list.some((s) => s.startsWith("* ") && s.includes("fern-shop")), "the captured server's session is picked in advance");

  // 3. An arrow at the button, a few words, Enter.
  const tools = await island.evaluate(`[...document.querySelectorAll('.shot-tool')].map((b, i) => (b.id = 'e2e-tool-' + i, b.ariaLabel || b.title))`);
  console.log("tools:", tools);
  const arrow = tools.findIndex((t) => /arrow/i.test(t));
  await press(`#e2e-tool-${arrow}`);
  await pause(500);
  const image = ".shot-picture img";
  await drag(await at(image, 0.6, 0.38), await at(image, 0.79, 0.62));
  await shot("arrow");
  await press(`#e2e-tool-${arrow}`);
  await pause(400);
  await press(".shot-send-field");
  await act("keys The button lost its padding");
  await pause(500);
  await shot("words");
  // One more goes with it; the first waits with its arrow and the words.
  await press(".shot-send-more");
  await pause(3000);
  await drag([W * 0.3, H * 0.36], [W * 0.66, H * 0.5], 16);
  await until(() => has(".shot-send-picture img", "document.querySelector('.shot-send-field')?.value === 'The button lost its padding'"), "the first picture and the words are kept", 15000);
  await pause(900);
  await shot("two-pictures");
  assert((await island.evaluate(`document.querySelector('.shot-send-session.is-picked')?.innerText ?? ''`)).includes("fern-shop"), "and the session picked");
  await press(".shot-send-field");
  await act("keys {ENTER}");
  await until(() => has(".is-sent, .is-lit, .shot-sent"), "it says it was sent");
  await pause(350);
  await shot("sent");
  const got = await until(() => heard()[0], "Claude Code hands the model the picture", 25000);
  console.log("heard:", got);
  assert(got.words.includes("The button lost its padding") && got.pictures.length === 2, "the words and both pictures");

  // 4. The agent answers with pictures: the notice, then its page.
  await until(() => existsSync(join(shop, "cart-after.png")), "the agent makes its pictures", 20000);
  await until(() => has(".n-notice-image.is-agents"), "the notice has the picture", 8000).then(() => shot("notice"), (e) => { console.log("!", e.message); return shot("no-notice"); });
  await click(...(await at('[class*="notice"]')));
  await pause(900);
  if (!(await has(".s-turn-pictures"))) {
    await shot("after-notice");
    console.log("page:", await island.evaluate(`document.body.innerText.slice(0, 600)`));
  }
  await until(() => has(".s-turn-picture img", "e.complete"), "the page shows the pictures", 10000);
  await pause(700);
  await shot("page");
  await island.evaluate(`document.querySelectorAll('.s-turn-picture').forEach((b, i) => (b.id = 'e2e-picture-' + i)), 1`);
  await press("#e2e-picture-1");
  await pause(700);
  await shot("large");
  await act("keys {LEFT}");
  await pause(500);
  await shot("large-before");
  const named = (name) => island.evaluate(`(() => { const b = [...document.querySelectorAll('.s-picture-view button')].find((b) => (b.ariaLabel || b.innerText).trim() === ${JSON.stringify(name)}); if (b) b.id = 'e2e-now'; else return false; document.querySelectorAll('#e2e-now').forEach((o) => o !== b && o.removeAttribute('id')); return true; })()`);
  assert(await named("Compare before and after"));
  await press("#e2e-now");
  await pause(500);
  await shot("compare");
  await press("#e2e-now");
  await act("keys {RIGHT}");
  await pause(400);

  // 5. Reply about this, with a box on it.
  const pens = await island.evaluate(`[...document.querySelectorAll('.s-picture-view .shot-tool')].map((b, i) => (b.id = 'e2e-pen-' + i, b.ariaLabel || b.title))`);
  await press(`#e2e-pen-${pens.findIndex((t) => /box/i.test(t))}`);
  await drag(await at(".s-picture-large img", 0.64, 0.66), await at(".s-picture-large img", 0.95, 0.88));
  await shot("large-box");
  assert(await named("Reply about this"));
  await press("#e2e-now");
  await until(() => has(".s-reply-image"), "it is in the reply box");
  await pause(500);
  await act("keys A little wider, please");
  await pause(400);
  await shot("reply");
  await act("keys {ENTER}");
  const answer = await until(() => heard()[1], "Claude Code gets the answer", 25000);
  console.log("answer:", answer);
  assert(answer.words.includes("A little wider, please") && answer.pictures.length === 1, "the marked picture and the words");
  await pause(1200);
  await shot("answered");
  console.log("ALL OF IT WORKED");
} catch (error) {
  failed = error;
  console.log("FAILED:", error.stack);
  await shot("failed");
  console.log(await island.evaluate(`(window.__log ?? []).join("\\n")`).catch(String));
  if (!(await has(".shot-preview").catch(() => true))) {
    await island.evaluate(`(window.__got = "waiting", window.__TAURI_INTERNALS__.invoke("capture_run", { purpose: "screenshot", name: "check", page: null }).then((r) => (window.__got = JSON.stringify(r)), (e) => (window.__got = "!! " + JSON.stringify(e))), 1)`);
    for (let i = 0; i < 12; i++) { await pause(1000); if (i === 3) await shot("asked-directly"); }
    console.log("capture_run:", await island.evaluate("window.__got"));
  }
  console.log("app.log:", readFileSync(join(out, "app.log"), "utf8").slice(-3000));
  console.log(await island.evaluate(`document.body.innerText.slice(0, 1500)`).catch(() => ""));
}
film.stdin?.write("q");
await Promise.race([new Promise((done) => film.on("exit", done)), pause(8000)]);
app.kill();
process.exit(failed ? 1 : 0);
