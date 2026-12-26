// A stand-in for Claude Code in a terminal: it registers its session, writes a
// transcript as Claude Code does, and notes every byte typed into it.
// node claude.mjs <home> <folder> <id> <name> <pictures> [serve]
import { spawn } from "node:child_process";
import { appendFileSync, copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";

const [home, cwd, id, name, pictures, serve] = process.argv.slice(2);
process.chdir(cwd);
const log = join(pictures, `typed-${name}.log`);
const claude = join(home, ".claude");
const project = join(claude, "projects", cwd.replace(/[^a-z0-9]/gi, "-"));
mkdirSync(project, { recursive: true });
mkdirSync(join(claude, "sessions"), { recursive: true });
const transcript = join(project, `${id}.jsonl`);
const started = Date.now();
const status = (status) =>
  writeFileSync(
    join(claude, "sessions", `${process.pid}.json`),
    JSON.stringify({
      pid: process.pid, sessionId: id, cwd, startedAt: started, version: "2.1.330", kind: "interactive",
      ...(process.platform === "win32" ? { pidDomain: "win32" } : {}), name, nameSource: "user", status, updatedAt: Date.now(), statusUpdatedAt: Date.now(),
    }),
  );
const line = (entry) =>
  appendFileSync(transcript, JSON.stringify({ isSidechain: false, timestamp: new Date().toISOString(), cwd, sessionId: id, gitBranch: "fix/cart-button", ...entry }) + "\n");
const user = (content) => line({ type: "user", origin: { kind: "human" }, message: { role: "user", content } });
let n = 0;
const says = (content, stop) =>
  line({
    type: "assistant", requestId: `req_${++n}`,
    message: { model: "claude-opus-5-6", id: `msg_${n}`, type: "message", role: "assistant", content, stop_reason: stop,
      usage: { input_tokens: 900, cache_creation_input_tokens: 0, cache_read_input_tokens: 21000, output_tokens: 240 } },
  });
const text = (words) => [{ type: "text", text: words }];

// On Linux Node's main thread names the process after itself.
process.title = "claude";
console.clear();
console.log(`${name}  (stand-in agent, ${basename(cwd)})\n`);
if (serve) spawn(process.platform === "win32" ? "cmd.exe" : "/bin/sh", process.platform === "win32" ? ["/c", "node server.mjs"] : ["-c", "node server.mjs & wait"], { stdio: "ignore" });
status("busy");
user("Build the cart page.");
says(text("The cart page is up on localhost:5173."), "end_turn");
status("idle");
process.stdout.write("> ");

let typed = "";
const submit = () => {
  const paths = typed.match(/[^\s"'~]*[\\/][^\r\n"']*?\.(?:png|jpe?g)/gi) ?? [];
  const words = typed.replace(/\x1b\[20[01]~/g, "").split(/\s+/).filter((w) => !/\.(png|jpe?g)$/i.test(w)).join(" ").trim();
  appendFileSync(log, `SUBMIT ${JSON.stringify({ words, paths })}\n`);
  paths.forEach((path, i) => {
    const clean = path.replace(/\\ /g, " ");
    if (existsSync(clean)) copyFileSync(clean, join(pictures, `received-${name}-${n}-${i}.png`));
  });
  typed = "";
  console.log("\n");
  status("busy");
  user([...paths.filter((p) => existsSync(p)).map((p) => ({ type: "image", source: { type: "base64", media_type: "image/png", data: readFileSync(p).toString("base64") } })), ...text(words)]);
  setTimeout(() => says([{ type: "tool_use", id: `toolu_${n}`, name: "Bash", input: { command: "node shot.mjs cart-after.png", description: "Take a picture of the cart" } }], "tool_use"), 900);
  setTimeout(() => {
    for (const file of ["cart-before.png", "cart-after.png"])
      if (existsSync(join(pictures, file))) copyFileSync(join(pictures, file), join(cwd, file));
    line({ type: "user", message: { role: "user", content: [{ tool_use_id: `toolu_${n}`, type: "tool_result", content: "ok" }] } });
    const reply = "The button has its padding back. The cart as it was is in cart-before.png, and as it is now in cart-after.png.";
    says(text(reply), "end_turn");
    status("idle");
    console.log(reply + "\n");
    process.stdout.write("> ");
  }, 3200);
};
process.stdin.setRawMode?.(true);
process.stdin.on("data", (data) => {
  const got = data.toString("utf8");
  appendFileSync(log, `${Date.now() - started} ${JSON.stringify(got)}\n`);
  if (got === "\x03") process.exit(0);
  // A return inside a paste is a line of it, as in Claude Code.
  const ends = got.endsWith("\r") && !got.includes("\x1b[200~");
  typed += ends ? got.slice(0, -1) : got;
  process.stdout.write(got.replace(/\x1b\[20[01]~/g, "").replace(/\r/g, ""));
  if (ends) submit();
});
setInterval(() => {}, 1000);
