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

// A picture put into the reply on the island reaches a real Gemini CLI, which
// is typed into, and a real OpenCode, which has Openbar's plugin (#655).
const win = process.platform === "win32";
const work = win ? "C:\\work" : join(homedir(), "code");
mkdirSync(work, { recursive: true });
const picture = join(out, "cart.png");
writeFileSync(join(work, "cart.html"), readFileSync(join(here, "page.html"), "utf8").replace("PAD", "1px 4px").replace("RAD", "1px"));
const browser = win ? ["C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe", "C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe"].find(existsSync) : "google-chrome";
execFileSync(browser, ["--headless=new", `--user-data-dir=${join(tmpdir(), "browser-shots")}`, "--hide-scrollbars", "--window-size=760,400", `--screenshot=${picture}`, `file:///${join(work, "cart.html").replaceAll("\\", "/").replace(/^\//, "")}`], { stdio: "ignore" });

const base = "http://127.0.0.1:18407";
spawn(win ? "python" : "python3", [join(here, "..", ".github", "agent-compat", "mock_model.py"), "--port", "18407", "--log", join(out, "model.jsonl")], { stdio: "inherit" });
mkdirSync(join(homedir(), ".gemini"), { recursive: true });
writeFileSync(join(homedir(), ".gemini", "settings.json"), JSON.stringify({ security: { auth: { selectedType: "gemini-api-key" } }, general: { enableAutoUpdate: false } }));
mkdirSync(join(homedir(), ".config", "opencode"), { recursive: true });
writeFileSync(join(homedir(), ".config", "opencode", "opencode.json"), JSON.stringify({
  provider: { mock: { npm: "@ai-sdk/openai-compatible", name: "Stand-in", options: { baseURL: `${base}/v1`, apiKey: "openbar-mock" }, models: { m: { name: "m", tool_call: true } } } },
  model: "mock/m", permission: { bash: "allow", edit: "allow" }, autoupdate: false, share: "disabled",
}));
const env = { ...process.env, GEMINI_API_KEY: "openbar-mock", GOOGLE_GEMINI_BASE_URL: base, GEMINI_CLI_TRUST_WORKSPACE: "true" };
for (const name of ["CI", "GITHUB_ACTIONS"]) delete env[name];
/** A terminal window of its own, under the island. */
const terminal = async (folder, title, command) => {
  if (win) {
    const file = join(work, `${title}.cmd`);
    writeFileSync(file, `@echo off\r\nmode con: cols=110 lines=30\r\ntitle ${title}\r\ncd /d ${folder}\r\n${command}\r\n`);
    spawn("cmd.exe", ["/d", "/c", "start", "", "conhost.exe", "cmd.exe", "/k", file], { env, stdio: "ignore", windowsVerbatimArguments: true });
    await pause(1500);
    console.log("placed:", await act(`place ${title}|360|400`));
  } else spawn("xterm", ["-T", title, "-fa", "DejaVu Sans Mono", "-fs", "11", "-bg", "#16161a", "-fg", "#d8d8de", "-geometry", "110x30+400+400", "-e", "tmux", "new-session", "-s", title, "-c", folder, command], { env, cwd: folder, detached: true, stdio: "ignore" });
};
const copy = () => win
  ? execFileSync("powershell.exe", ["-NoProfile", "-STA", "-Command", `Add-Type -AssemblyName System.Windows.Forms, System.Drawing; [System.Windows.Forms.Clipboard]::SetImage([System.Drawing.Image]::FromFile('${picture}'))`], { stdio: "inherit" })
  : execFileSync("xclip", ["-selection", "clipboard", "-t", "image/png", "-i", picture], { stdio: "ignore" });
const chord = async (letter, mod) => (win ? act(`keys ${mod === "alt" ? "%" : "^"}${letter}`) : x("key", "--clearmodifiers", `${mod}+${letter}`));
if (win) execFileSync("powershell.exe", ["-NoProfile", "-Command", "(New-Object -ComObject Shell.Application).MinimizeAll()"], { stdio: "ignore" });
await pause(1000);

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
setTimeout(async () => { console.log("FAILED: it hangs"); await Promise.race([shot("hangs"), pause(5000)]); process.exit(1); }, 280000).unref();
/** The last thing the person said in each request to the model. */
const asked = () => (existsSync(join(out, "model.jsonl")) ? readFileSync(join(out, "model.jsonl"), "utf8").trim().split("\n") : []).map((line) => {
  const { body } = JSON.parse(line);
  const said = (body.contents ?? body.messages ?? []).filter((m) => m.role === "user").at(-1);
  const parts = said?.parts ?? said?.content ?? "";
  return typeof parts === "string" ? parts : parts.map((p) => p.text ?? "").join("\n");
});
const attached = () => has(".s-reply-image img", "e.complete");
const paste = async () => {
  copy();
  await press(".s-reply-field");
  await pause(300);
  await chord("v", "ctrl");
  const pasted = await until(attached, "Ctrl+V attaches the picture", 6000).then(() => true, () => false);
  console.log("Ctrl+V attaches the picture:", pasted, pasted ? "" : await island.evaluate(`document.querySelector('.s-reply')?.innerText`));
  if (pasted) return;
  await chord("v", "alt");
  await until(attached, "Alt+V attaches the picture", 6000);
  console.log("Alt+V does");
};
try {
  await until(() => island.evaluate(`document.body.innerText.length > 0 || !!document.querySelector('[class*="island"]')`), "the island draws");
  await pause(8000);
  console.log("gemini hooks:", /openbar/i.test(readFileSync(join(homedir(), ".gemini", "settings.json"), "utf8")));
  for (const [agent, folder, command] of [["gemini", "fern-shop", 'gemini --yolo -i "Write the file"'], ["opencode", "notes-site", 'opencode --prompt "Write the file"']]) {
    const place = join(work, folder);
    mkdirSync(place, { recursive: true });
    execFileSync("git", ["init", "-q", place]);
    await act(`move ${Math.round(W * 0.9)} ${Math.round(H * 0.9)}`);
    await terminal(place, agent, command);
    const wrote = join(place, "openbar-compat.txt");
    await until(() => existsSync(wrote), `${agent} takes its first turn`, 60000).catch((e) => console.log("!", e.message));
    await shot(`${agent}-first`);
    await until(() => has('[class*="n-notice"]'), `the notice of ${agent}`, 25000).catch((e) => console.log("!", e.message));
    await shot(`${agent}-notice`);
    if (await has('[class*="n-notice"]')) await click(...(await at('[class*="n-notice"]')));
    await until(() => has(".s-reply-field"), "its page is open", 6000).catch(async () => {
      console.log("the island:", await island.evaluate(`document.body.innerText.slice(0, 500)`));
      await click(W / 2, 10);
      await pause(1200);
      await shot(`${agent}-list`);
      const row = await island.evaluate(`(() => { const r = [...document.querySelectorAll('[class*="s-row"], [class*="s-session"]')].find((r) => r.innerText.includes(${JSON.stringify(folder)})); if (r) r.id = 'e2e-row'; return document.body.innerText.slice(0, 700); })()`);
      console.log("list:", row);
      await press("#e2e-row");
      await until(() => has(".s-reply-field"), "its page is open now", 8000);
    });
    await pause(800);
    if (process.env.ONLY_PASTE) {
      await island.evaluate(`(() => { window.__p = [];
        for (const kind of ['keydown', 'beforeinput', 'paste', 'input']) document.addEventListener(kind, (e) => { const d = e.clipboardData;
          window.__p.push(kind + ' ' + (e.key ?? '') + (e.ctrlKey ? ' ctrl' : '') + (e.inputType ?? '') + (d ? ' types=' + [...d.types] + ' files=' + d.files.length + ' items=' + [...d.items].map((i) => i.kind + ':' + i.type) + ' text=' + JSON.stringify(d.getData('text/plain')) + ' html=' + d.getData('text/html').slice(0, 80) : '')); }, true); return 1; })()`);
      const tell = async (what) => { await pause(1500); console.log(what, "=>", JSON.stringify(await island.evaluate("window.__p.splice(0)"), null, 1), "attached:", await attached()); };
      await press(".s-reply-field"); await pause(300);
      copy(); await pause(400); await chord("v", "ctrl"); await tell("a picture");
      execFileSync("sh", ["-c", "printf 'some words' | xclip -selection clipboard -i"], { stdio: "ignore" });
      await pause(400); await chord("v", "ctrl"); await tell("words");
      execFileSync("sh", ["-c", "printf '' | xclip -selection clipboard -i"], { stdio: "ignore" });
      await pause(400); await chord("v", "ctrl"); await tell("nothing");
      execFileSync("sh", ["-c", `printf 'file://${picture}\\r\\n' | xclip -selection clipboard -t text/uri-list -i`], { stdio: "ignore" });
      await pause(400); await chord("v", "ctrl"); await tell("a copied file");
      break;
    }
    await paste();
    await act("keys Make it look like this");
    await pause(500);
    await shot(`${agent}-box`);
    await act("keys {ENTER}");
    const said = await until(() => asked().findLast((t) => t.includes("Make it look like this")), `${agent} hands the model the words`, 25000);
    console.log(`${agent} was told:`, JSON.stringify(said.slice(-300)));
    const path = said.match(/Make it look like this\s+(\S[^\n]*\.(?:png|jpe?g))/)?.[1];
    assert(path && existsSync(path.trim().replace(/^@/, "")), "and the picture's path, which is there");
    await until(async () => !(await has(".s-reply-image")), "the box is empty once it was sent");
    await pause(2500);
    await shot(`${agent}-answered`);
    // No words at all.
    await paste();
    await act("keys {ENTER}");
    const bare = await until(() => asked().findLast((t) => /Look at this picture:\s+\S[^\n]*\.(png|jpe?g)/.test(t)), `${agent} gets a picture without words`, 25000);
    console.log(`${agent} was told:`, JSON.stringify(bare.slice(-300)));
    await pause(2500);
    await act(`move ${Math.round(W * 0.9)} ${Math.round(H * 0.9)}`);
    await until(async () => !(await has(".s-reply-field")), "the island closes", 12000).catch(async (e) => { console.log("!", e.message); await click(W * 0.95, H * 0.95); });
    await pause(1500);
    await shot(`${agent}-side`);
    if (!win) console.log(execFileSync("tmux", ["capture-pane", "-p", "-t", agent], { encoding: "utf8" }).replace(/\n\s*\n+/g, "\n"));
  }
  console.log("ALL OF IT WORKED");
} catch (error) {
  failed = error;
  console.log("FAILED:", error.stack);
  await shot("failed");
  console.log("the island:", await island.evaluate(`document.body.innerText.slice(0, 1200)`).catch(String));
  console.log("asked:", asked().map((t) => t.slice(-160)).slice(-6));
  console.log("app.log:", readFileSync(join(out, "app.log"), "utf8").slice(-2000));
}
film.stdin?.write("q");
await Promise.race([new Promise((done) => film.on("exit", done)), pause(8000)]);
app.kill();
process.exit(failed ? 1 : 0);
