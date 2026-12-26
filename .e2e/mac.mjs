// Drives the real app on a Mac: a screenshot of the page a real Claude Code
// serves goes to it with words, and its pictures are looked at and answered.
// node mac.mjs <app> <hand> <repo> <out>
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { cpSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const [app, handPath, repo, out] = process.argv.slice(2).map((p) => resolve(p));
const BUNDLE = "com.openbar.app.dev";
mkdirSync(out, { recursive: true });
const pause = (ms) => new Promise((done) => setTimeout(done, ms));
async function until(test, what, ms = 20000) {
  const end = Date.now() + ms;
  for (;;) {
    const got = await Promise.resolve().then(test).catch(() => null);
    if (got) return got;
    if (Date.now() > end) throw new Error(`never happened: ${what}`);
    await pause(150);
  }
}
const hand = spawn(handPath, [BUNDLE], { stdio: ["pipe", "pipe", "inherit"] });
const waiting = [];
createInterface({ input: hand.stdout }).on("line", (line) => waiting.shift()?.(line));
const act = (command) => new Promise((done) => { waiting.push(done); hand.stdin.write(command + "\n"); });
let count = 0;
const shot = async (name) => {
  const file = join(out, `${String(++count).padStart(2, "0")}-${name}.png`);
  execFileSync("screencapture", ["-x", file]);
  console.log("shot", name, await act("front"));
};
const find = async (label) => {
  const said = await act(`find ${label}`);
  return said.startsWith("ok ") ? said.slice(3).split(" ").map(Number) : null;
};
async function click(x, y) {
  await act(`move ${x} ${y}`); await pause(150); await act("down"); await pause(60); await act("up"); await pause(350);
}
const press = async (label, ms) => {
  await until(() => find(label), `there is "${label}"`, ms);
  await pause(350);
  const [x, y, w, h] = await find(label);
  await click(x + w / 2, y + h / 2);
};
async function drag(from, to, steps = 20) {
  await act(`move ${from[0]} ${from[1]}`); await pause(200); await act("down"); await pause(80);
  for (let i = 1; i <= steps; i++) {
    await act(`move ${from[0] + ((to[0] - from[0]) * i) / steps} ${from[1] + ((to[1] - from[1]) * i) / steps}`);
    await pause(25);
  }
  await act("up"); await pause(250);
}

// A real Claude Code on a stand-in model, in tmux.
const shop = join(homedir(), "code", "fern-shop");
mkdirSync(shop, { recursive: true });
execFileSync("git", ["init", "-q", shop]);
const page = readFileSync(join(here, "page.html"), "utf8").replaceAll('"Segoe UI",', "");
writeFileSync(join(shop, "index.html"), page.replace("PAD", "1px 4px").replace("RAD", "1px"));
writeFileSync(join(shop, "after.html"), page.replace("PAD", "12px 26px").replace("RAD", "9px"));
cpSync(join(here, "server.mjs"), join(shop, "server.mjs"));
const chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
for (const [name, file] of [["before", "index.html"], ["after", "after.html"]])
  try {
    execFileSync(chrome, ["--headless=new", `--user-data-dir=${join(tmpdir(), "chrome-shots")}`, "--no-first-run", "--hide-scrollbars", "--window-size=760,400", `--screenshot=${join(out, `cart-${name}.png`)}`, `file://${join(shop, file)}`], { stdio: "ignore", timeout: 15000 });
  } catch { /* It may not quit by itself; the picture is what counts. */ }
assert(existsSync(join(out, "cart-after.png")), "the pictures of the cart");
spawn("python3", [join(here, "model.py"), repo, out], { stdio: "inherit" });
const key = "sk-ant-openbar-mock-0000000000";
mkdirSync(join(homedir(), ".claude"), { recursive: true });
writeFileSync(join(homedir(), ".claude.json"), JSON.stringify({ hasCompletedOnboarding: true, lastOnboardingVersion: "9.9.9", theme: "dark", customApiKeyResponses: { approved: [key.slice(-20)], rejected: [] }, projects: { [shop]: { hasTrustDialogAccepted: true, hasCompletedProjectOnboarding: true } } }));
writeFileSync(join(homedir(), ".claude", "settings.json"), JSON.stringify({ permissions: { allow: ["Bash"], defaultMode: "acceptEdits" } }));
await pause(1200);
execFileSync("tmux", ["new-session", "-d", "-s", "shop", "-x", "110", "-y", "34", "-c", shop, "-e", "ANTHROPIC_BASE_URL=http://127.0.0.1:18630", "-e", `ANTHROPIC_API_KEY=${key}`, "-e", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1", "-e", "DISABLE_AUTOUPDATER=1", "claude 'Start the page'"]);
const terminal = () => execFileSync("tmux", ["capture-pane", "-p", "-t", "shop"], { encoding: "utf8" });
await until(() => fetch("http://127.0.0.1:5173/").then((r) => r.ok), "the page is served", 60000).catch((e) => { console.log(terminal()); throw e; });
await pause(6000);
console.log(terminal());
execFileSync("tmux", ["send-keys", "-t", "shop", "Escape"]);
await pause(1000);
console.log(terminal());
// Two more, newer at work, so only the captured page can pick the shop's.
for (const [name, id] of [["rate-limits", 2], ["release-notes", 3]]) {
  const folder = join(homedir(), "code", name);
  mkdirSync(folder, { recursive: true });
  execFileSync("tmux", ["new-session", "-d", "-s", name, "-c", folder, `exec -a claude node '${join(here, "claude.mjs")}' '${homedir()}' '${folder}' 5d0c7a52-0000-4000-8000-00000000000${id} ${name} '${out}'`]);
}
spawn(chrome, ["--no-first-run", "--no-default-browser-check", `--user-data-dir=${join(tmpdir(), "chrome-page")}`, "--window-position=330,230", "--window-size=1100,700", "http://localhost:5173/"], { detached: true, stdio: "ignore" });

const set = (name, kind, value) => execFileSync("defaults", ["write", BUNDLE, name, `-${kind}`, value]);
for (const name of ["hasOnboarded", "notchEnabled", "notchSessionsEnabled", "notchSessionsContentPreview", "screenshotShortcutEnabled"]) set(name, "bool", "true");
set("shareUsageStats", "bool", "false");
set("screenshotPreviewDuration", "float", "60");
execFileSync("open", ["-n", app]);
let failed = null;
const heard = () => (existsSync(join(out, "heard.jsonl")) ? readFileSync(join(out, "heard.jsonl"), "utf8").trim().split("\n").map(JSON.parse) : []).filter((x) => x.pictures.length);
const film = spawn("screencapture", ["-v", "-V", "150", "-x", join(out, "film.mov")], { stdio: "ignore" });
try {
  await pause(9000);
  console.log("trusted:", await act("trusted"), "screen:", await act("screen"), await act("front"));
  await act(`tree ${join(out, "tree-0.txt")}`);
  await shot("desktop");

  await act("key ctrl+alt+cmd+4");
  await pause(2500);
  await shot("selecting");
  await drag([350, 320], [1410, 900]);
  await until(() => find("Send to session"), "the preview has Send to session", 15000);
  await pause(700);
  await shot("preview");
  await press("Send to session");
  await until(() => find("Add a few words"), "the field shows");
  await pause(900);
  await act(`tree ${join(out, "tree-send.txt")}`);
  await shot("send-list");
  await act("type The button lost its padding");
  await pause(500);
  await shot("words");
  await act("key return");
  await pause(700);
  await shot("sent");
  const first = await until(() => heard()[0], "Claude Code got the picture", 25000);
  console.log("heard:", first);
  assert(first.words.includes("The button lost its padding") && first.pictures.length === 1);

  await until(() => existsSync(join(shop, "cart-after.png")), "it made its pictures", 20000);
  for (let i = 0; i < 5; i++) { await pause(700); await shot(`notice-${i}`); }
  await act(`tree ${join(out, "tree-notice.txt")}`);
  const [w] = (await act("screen")).split(" ").slice(1).map(Number);
  await click(w / 2, 12);
  await pause(1500);
  await shot("page");
  await act(`tree ${join(out, "tree-page.txt")}`);
  await press("cart-after.png");
  await pause(900);
  await shot("large");
  await act(`tree ${join(out, "tree-large.txt")}`);
  await press("Compare before and after");
  await shot("compare");
  await press("Compare before and after");
  await press("Reply about this");
  await pause(700);
  await act("type A little wider, please");
  await pause(400);
  await shot("reply");
  await act("key return");
  const second = await until(() => heard()[1], "Claude Code got the answer", 25000);
  console.log("heard:", second);
  assert(second.words.includes("A little wider, please") && second.pictures.length === 1);
  await pause(1500);
  await shot("answered");
  console.log("ALL OF IT WORKED");
} catch (error) {
  failed = error;
  console.log("FAILED:", error.stack);
  await shot("failed");
  await act(`tree ${join(out, "tree-failed.txt")}`);
}
writeFileSync(join(out, "terminal.txt"), terminal());
console.log(terminal());
film.kill("SIGINT");
await pause(3000);
process.exit(failed ? 1 : 0);
