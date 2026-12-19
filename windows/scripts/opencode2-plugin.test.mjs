// OpenCode 2's half of the island's OpenCode plugin (#424), against a stand-in
// OpenCode 2 context and a stand-in island socket. Nothing connects anywhere.
import { EventEmitter } from "node:events";
import { join } from "node:path";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

const { sent, sockets, transport } = vi.hoisted(() => ({ sent: [], sockets: [], transport: { hold: false } }));
vi.mock("node:net", () => ({
  connect() {
    const socket = new EventEmitter();
    socket.write = (data) => {
      const payload = JSON.parse(data);
      sent.push(payload);
      sockets.push({ socket, payload });
      // Listen stays open, as the island holds it; a held permission waits for the test's answer.
      if (payload.event.kind !== "listen" && !(transport.hold && payload.event.kind === "permission"))
        queueMicrotask(() => socket.emit("close"));
    };
    socket.end = socket.write;
    socket.setTimeout = () => socket;
    socket.destroy = () => socket.emit("close");
    queueMicrotask(() => socket.emit("connect"));
    return socket;
  },
}));

import plugin, { OpenbarIsland } from "../src-tauri/src/sessions/opencode-plugin.js";

const SHARED = Symbol.for("openbar.island.opencode2 __OPENBAR_SOCKET__");
const WORK = "/fixture/work";
const OTHER = "/fixture/other";

// OpenCode 2's server: every copy of the plugin hears every folder's events.
class Server {
  constructor() {
    this.subscribers = new Set();
    this.subscriptions = 0;
  }
  emit(type, data, directory) {
    const event = { type, data, ...(directory ? { location: { directory } } : {}) };
    for (const push of this.subscribers) push(event);
  }
  copy(directory, version = "2.4.6") {
    const server = this;
    return {
      app: { name: "opencode", version, channel: "latest" },
      location: { directory },
      event: {
        subscribe({ signal }) {
          server.subscriptions++;
          const queue = [];
          let wake = null;
          const push = (event) => {
            queue.push(event);
            wake?.();
          };
          server.subscribers.add(push);
          signal.addEventListener("abort", () => {
            server.subscribers.delete(push);
            wake?.();
          });
          return (async function* () {
            while (!signal.aborted) {
              if (queue.length) yield queue.shift();
              else await new Promise((resolve) => (wake = resolve));
            }
          })();
        },
      },
      permission: { reply: vi.fn(async () => {}) },
      session: { prompt: vi.fn(async () => {}), get: vi.fn(async () => undefined) },
    };
  }
}

const events = () => sent.map((p) => p.event).filter((e) => e.kind !== "listen");
const kinds = () => events().map((e) => e.kind);
const settle = () => new Promise((resolve) => setTimeout(resolve, 0));
const cleanups = [];
const start = async (ctx) => {
  const cleanup = await plugin.setup(ctx);
  if (cleanup) cleanups.push(cleanup);
  await settle();
  return cleanup;
};

beforeEach(() => {
  sent.length = 0;
  sockets.length = 0;
  transport.hold = false;
  delete globalThis[SHARED];
});

afterEach(async () => {
  for (const cleanup of cleanups.splice(0)) await cleanup();
  delete globalThis[SHARED];
});

it("serves both versions from one file", () => {
  expect(plugin.id).toBe("openbar.island");
  expect(plugin.server).toBe(OpenbarIsland);
  expect(typeof plugin.setup).toBe("function");
});

it("does nothing in OpenCode 1, which calls setup without events", async () => {
  // OpenCode 1.18.29 and newer hand setup a context of their own, and run `server` too.
  const cleanup = await plugin.setup({ options: {}, agent: {}, plugin: {} });
  expect(cleanup).toBeUndefined();
  await settle();
  expect(sent).toHaveLength(0);
  expect(globalThis[SHARED]).toBeUndefined();
});

it("tells the island of a whole turn in OpenCode 1's words", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  const s = "ses_1";
  server.emit(
    "session.inbox.enqueued",
    { sessionID: s, inboxID: "msg_u", item: { type: "user", payload: { text: "Write it" } } },
    WORK,
  );
  server.emit("session.execution.started", { sessionID: s });
  server.emit("session.renamed", { sessionID: s, title: "Writing a file" }, WORK);
  server.emit(
    "session.step.started",
    { sessionID: s, assistantMessageID: "msg_a", model: { id: "m", providerID: "mock" } },
    WORK,
  );
  server.emit("session.tool.input.started", { sessionID: s, id: "call_1", name: "shell" }, WORK);
  server.emit("session.tool.called", { sessionID: s, id: "call_1", input: { command: "echo hi > a.txt" } }, WORK);
  server.emit("session.tool.success", { sessionID: s, id: "call_1" }, WORK);
  server.emit(
    "session.step.ended",
    {
      sessionID: s,
      assistantMessageID: "msg_a",
      cost: 0.5,
      tokens: { input: 10, output: 5, reasoning: 0, cache: { read: 1, write: 2 } },
    },
    WORK,
  );
  server.emit("session.text.ended", { sessionID: s, assistantMessageID: "msg_b", ordinal: 0, text: "done" }, WORK);
  server.emit("session.execution.succeeded", { sessionID: s });
  await vi.waitFor(() => expect(kinds()).toContain("reply"));
  await settle();
  expect(kinds()).toEqual([
    "created",
    "prompt",
    "status",
    "title",
    "model",
    "tool",
    "tool",
    "message",
    "reply",
    "status",
  ]);
  const [created, prompt, busy, title, model, running, done, message, reply, idle] = events();
  expect(created).toMatchObject({ session: s, directory: WORK });
  expect(prompt).toMatchObject({ session: s, text: "Write it", directory: WORK });
  expect(busy.status).toBe("busy");
  expect(title.title).toBe("Writing a file");
  expect(model.model).toBe("m");
  expect(running).toMatchObject({
    call: "call_1",
    tool: "shell",
    status: "running",
    input: { command: "echo hi > a.txt" },
  });
  expect(done).toMatchObject({ call: "call_1", tool: "shell", status: "completed" });
  expect(message).toMatchObject({ id: "msg_a", model: "m", cost: 0.5, tokens: { input: 10, output: 5 } });
  expect(reply.text).toBe("done");
  expect(idle.status).toBe("idle");
  // The island tells OpenCode 2's server pid from a terminal's by the release.
  for (const envelope of sent) expect(envelope).toMatchObject({ openbar: "opencode", version: "2.4.6" });
});

it("tells of a session once, however many folders' copies hear it", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  await start(server.copy(OTHER));
  expect(server.subscriptions).toBe(1);
  server.emit("session.created", { sessionID: "ses_o", location: { directory: OTHER }, title: "Other" }, OTHER);
  server.emit("session.execution.started", { sessionID: "ses_o" });
  await vi.waitFor(() => expect(kinds()).toContain("status"));
  await settle();
  // The turn tells its title again.
  expect(kinds()).toEqual(["created", "title", "title", "status"]);
  expect(events()[0].directory).toBe(OTHER);
  // One copy listens for replies typed in the island.
  expect(sent.filter((p) => p.event.kind === "listen")).toHaveLength(1);
});

it("hands the reading over when the reading copy goes", async () => {
  const server = new Server();
  const first = await start(server.copy(WORK));
  await start(server.copy(OTHER));
  await first();
  await settle();
  expect(server.subscriptions).toBe(2);
  server.emit("session.execution.started", { sessionID: "ses_2" });
  await vi.waitFor(() => expect(kinds()).toEqual(["created", "status"]));
});

it("lets go of the island when OpenCode stops the last copy", async () => {
  const server = new Server();
  const cleanup = await start(server.copy(WORK));
  const listen = sockets.find((s) => s.payload.event.kind === "listen").socket;
  const closed = vi.fn();
  listen.on("close", closed);
  await cleanup();
  expect(closed).toHaveBeenCalled();
  expect(server.subscribers.size).toBe(0);
  expect(globalThis[SHARED].island).toBeNull();
});

it("finds the folder of a session whose first event names none", async () => {
  const server = new Server();
  const ctx = server.copy(WORK);
  ctx.session.get.mockImplementation(async ({ sessionID }) => ({ id: sessionID, location: { directory: OTHER } }));
  await start(ctx);
  server.emit("session.execution.started", { sessionID: "ses_x" });
  await vi.waitFor(() => expect(kinds()).toEqual(["created", "status", "created"]));
  expect(ctx.session.get).toHaveBeenCalledWith({ sessionID: "ses_x" });
  expect(events()[0].directory).toBeUndefined();
  expect(events()[2]).toMatchObject({ session: "ses_x", directory: OTHER });
  // Its later events carry the folder.
  server.emit("session.execution.succeeded", { sessionID: "ses_x" });
  await vi.waitFor(() => expect(events()).toHaveLength(4));
  expect(events()[3]).toMatchObject({ status: "idle", directory: OTHER });
});

it("says 2 for a beta or dev build, whose release names no major", async () => {
  const server = new Server();
  await start(server.copy(WORK, "0.0.0-beta-19507"));
  server.emit("session.execution.started", { sessionID: "ses_b" }, WORK);
  await vi.waitFor(() => expect(kinds()).toEqual(["created", "status"]));
  for (const envelope of sent) expect(envelope.version).toBe("2");
});

it("a session deleted while its folder is looked up stays gone", async () => {
  const server = new Server();
  const ctx = server.copy(WORK);
  let found;
  ctx.session.get.mockImplementation(() => new Promise((resolve) => (found = resolve)));
  await start(ctx);
  server.emit("session.execution.started", { sessionID: "ses_g" });
  server.emit("session.deleted", { sessionID: "ses_g" });
  await vi.waitFor(() => expect(kinds()).toEqual(["created", "status", "deleted"]));
  found({ id: "ses_g", location: { directory: WORK } });
  await settle();
  expect(kinds()).toEqual(["created", "status", "deleted"]);
});

it("a turn tells the title again, for an island that let the quiet session go", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  server.emit("session.execution.started", { sessionID: "ses_t" });
  server.emit("session.renamed", { sessionID: "ses_t", title: "Fix the build" }, WORK);
  server.emit("session.execution.succeeded", { sessionID: "ses_t" });
  server.emit("session.execution.started", { sessionID: "ses_t" });
  await vi.waitFor(() => expect(kinds().filter((k) => k === "title")).toHaveLength(2));
});

it("what OpenCode settles for a deleted session doesn't bring it back", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  server.emit("session.execution.started", { sessionID: "ses_d" });
  server.emit("permission.asked", { id: "per_d", sessionID: "ses_d", action: "shell", resources: ["ls"] }, WORK);
  server.emit("session.deleted", { sessionID: "ses_d" });
  server.emit("permission.replied", { sessionID: "ses_d", requestID: "per_d", reply: "reject" });
  server.emit("form.cancelled", { id: "frm_d", sessionID: "ses_d" }, WORK);
  await vi.waitFor(() => expect(kinds()).toContain("deleted"));
  await settle();
  expect([...kinds()].sort()).toEqual(["created", "deleted", "permission", "status"]);
  expect(kinds().at(-1)).toBe("deleted");
});

it("an archived session comes back once unarchived and at work again", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  server.emit("session.execution.started", { sessionID: "ses_u" });
  server.emit("session.archived", { sessionID: "ses_u" });
  server.emit("session.unarchived", { sessionID: "ses_u" });
  server.emit("session.execution.started", { sessionID: "ses_u" });
  await vi.waitFor(() => expect(kinds()).toEqual(["created", "status", "deleted", "created", "status"]));
});

it.each(["session.viewed", "session.usage.updated", "session.model.selected", "session.renamed", "permission.replied"])(
  "%s of a session not at work lists nothing",
  async (type) => {
    const server = new Server();
    await start(server.copy(WORK));
    server.emit(type, { sessionID: "ses_old", title: "Old", requestID: "per_x" }, WORK);
    await settle();
    expect(kinds()).toEqual([]);
  },
);

it("leaves subagents' sessions out", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  server.emit("session.created", { sessionID: "ses_child", parentID: "ses_1", location: { directory: WORK } }, WORK);
  server.emit("session.execution.started", { sessionID: "ses_child" });
  server.emit("session.tool.called", { sessionID: "ses_child", id: "c", input: {} }, WORK);
  await settle();
  expect(kinds()).toEqual([]);
});

it("ends a deleted or archived session", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  server.emit("session.execution.started", { sessionID: "ses_d" });
  server.emit("session.deleted", { sessionID: "ses_d" });
  server.emit("session.archived", { sessionID: "ses_a" });
  await vi.waitFor(() => expect(kinds()).toEqual(["created", "status", "deleted", "deleted"]));
  expect(globalThis[SHARED].island.known.has("ses_d")).toBe(false);
});

it("a failed turn ends in error, and the next turn still shows busy", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  server.emit("session.execution.started", { sessionID: "ses_f" });
  server.emit("session.execution.failed", { sessionID: "ses_f", error: { type: "unknown" } });
  server.emit("session.execution.started", { sessionID: "ses_f" });
  await vi.waitFor(() => expect(kinds()).toEqual(["created", "status", "error", "status", "status"]));
  expect(
    events()
      .map((e) => e.status)
      .filter(Boolean),
  ).toEqual(["busy", "idle", "busy"]);
});

it("the question tool's form waits on the person, in OpenCode", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  server.emit(
    "form.created",
    { form: { id: "frm_1", sessionID: "ses_q", metadata: { kind: "question" }, fields: [] } },
    WORK,
  );
  server.emit("form.replied", { id: "frm_1", sessionID: "ses_q", answer: {} }, WORK);
  await vi.waitFor(() => expect(kinds()).toEqual(["created", "question", "permissionReplied"]));
});

it("sends a reply typed in the island to the session", async () => {
  const server = new Server();
  const ctx = server.copy(WORK);
  await start(ctx);
  const listen = sockets.find((s) => s.payload.event.kind === "listen").socket;
  listen.emit("data", JSON.stringify({ prompt: { session: "ses_1", text: "and now this" } }));
  listen.emit("close");
  await vi.waitFor(() => expect(ctx.session.prompt).toHaveBeenCalledWith({ sessionID: "ses_1", text: "and now this" }));
});

it.each([
  ["allow", "once"],
  ["always", "always"],
  ["deny", "reject"],
])("%s from the island answers through the copy of the session's folder", async (_, decision) => {
  transport.hold = true;
  const server = new Server();
  const work = server.copy(WORK);
  const other = server.copy(OTHER);
  await start(other);
  await start(work);
  server.emit(
    "permission.asked",
    {
      id: "per_1",
      sessionID: "ses_p",
      action: "shell",
      resources: ["echo openbar > a.txt"],
      save: ["echo *"],
      source: { type: "tool" },
    },
    WORK,
  );
  await vi.waitFor(() => expect(sockets.some((s) => s.payload.event.kind === "permission")).toBe(true));
  const held = sockets.find((s) => s.payload.event.kind === "permission");
  expect(held.payload.event).toMatchObject({
    session: "ses_p",
    id: "per_1",
    permission: "shell",
    patterns: ["echo openbar > a.txt"],
    always: ["echo *"],
    permissionContentComplete: true,
    metadata: { command: "echo openbar > a.txt", commandComplete: true, commandLength: 20 },
  });
  held.socket.emit("data", JSON.stringify({ reply: decision }));
  held.socket.emit("close");
  await vi.waitFor(() =>
    expect(work.permission.reply).toHaveBeenCalledWith({ sessionID: "ses_p", requestID: "per_1", decision }),
  );
  expect(other.permission.reply).not.toHaveBeenCalled();
});

it("an answer OpenCode no longer takes is dropped quietly", async () => {
  transport.hold = true;
  const server = new Server();
  const work = server.copy(WORK);
  const other = server.copy(OTHER);
  work.permission.reply.mockRejectedValue(new Error("Permission request not found: per_1"));
  other.permission.reply.mockRejectedValue(new Error("Permission request not found: per_1"));
  await start(work);
  await start(other);
  server.emit("permission.asked", { id: "per_1", sessionID: "ses_p", action: "shell", resources: ["ls"] }, WORK);
  await vi.waitFor(() => expect(sockets.some((s) => s.payload.event.kind === "permission")).toBe(true));
  const held = sockets.find((s) => s.payload.event.kind === "permission").socket;
  held.emit("data", JSON.stringify({ reply: "once" }));
  held.emit("close");
  await vi.waitFor(() => expect(other.permission.reply).toHaveBeenCalled());
  expect(work.permission.reply).toHaveBeenCalledTimes(1);
});

it("never passes on an answer OpenCode 2 doesn't know", async () => {
  transport.hold = true;
  const server = new Server();
  const work = server.copy(WORK);
  await start(work);
  server.emit("permission.asked", { id: "per_1", sessionID: "ses_p", action: "shell", resources: ["ls"] }, WORK);
  await vi.waitFor(() => expect(sockets.some((s) => s.payload.event.kind === "permission")).toBe(true));
  const held = sockets.find((s) => s.payload.event.kind === "permission").socket;
  held.emit("data", JSON.stringify({ reply: "sure" }));
  held.emit("close");
  await settle();
  expect(work.permission.reply).not.toHaveBeenCalled();
});

it("answered in OpenCode first, the island's card goes and its late answer is dropped", async () => {
  transport.hold = true;
  const server = new Server();
  const work = server.copy(WORK);
  await start(work);
  server.emit("permission.asked", { id: "per_1", sessionID: "ses_p", action: "shell", resources: ["ls"] }, WORK);
  await vi.waitFor(() => expect(sockets.some((s) => s.payload.event.kind === "permission")).toBe(true));
  const held = sockets.find((s) => s.payload.event.kind === "permission").socket;
  held.emit("data", JSON.stringify({ reply: "once" }));
  server.emit("permission.replied", { sessionID: "ses_p", requestID: "per_1", reply: "reject" });
  await vi.waitFor(() => expect(kinds()).toContain("permissionReplied"));
  await settle();
  expect(work.permission.reply).not.toHaveBeenCalled();
  expect(events().find((e) => e.kind === "permissionReplied")).toMatchObject({ session: "ses_p", id: "per_1" });
});

it.each([[["echo a", "echo b"]], [[]], [[42]], ["echo a"]])(
  "a shell request that isn't one whole command (%j) can't be allowed from the island",
  async (resources) => {
    const server = new Server();
    await start(server.copy(WORK));
    server.emit(
      "permission.asked",
      { id: "per_x", sessionID: "ses_p", action: "shell", resources, metadata: { command: "echo a" } },
      WORK,
    );
    await vi.waitFor(() => expect(kinds()).toContain("permission"));
    const permission = events().find((e) => e.kind === "permission");
    expect(permission.metadata.command).toBeUndefined();
    expect(permission.metadata.commandComplete).toBe(false);
  },
);

it("a long shell command reaches the island whole", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  const command = `  ${"x".repeat(9000)}\n# HIDDEN_SUFFIX_FIXTURE 🦀  `;
  server.emit("permission.asked", { id: "per_l", sessionID: "ses_p", action: "shell", resources: [command] }, WORK);
  await vi.waitFor(() => expect(kinds()).toContain("permission"));
  const permission = events().find((e) => e.kind === "permission");
  expect(permission.metadata.command).toBe(command);
  expect(permission.metadata.commandComplete).toBe(true);
  expect(permission.metadata.commandLength).toBe(Array.from(command).length);
});

it("an edit's request carries its patch, by the file's full path", async () => {
  const server = new Server();
  await start(server.copy(WORK));
  const patch = "--- a.txt\n+++ a.txt\n@@ -1,1 +1,1 @@\n-hello\n+world\n";
  server.emit(
    "permission.asked",
    {
      id: "per_e",
      sessionID: "ses_p",
      action: "edit",
      resources: ["a.txt"],
      save: ["*"],
      metadata: {
        files: [
          { file: "a.txt", patch, status: "modified", additions: 1, deletions: 1 },
          { file: "/abs/b.txt", patch: "@@ -0,0 +1 @@\n+new\n", status: "added" },
          { file: "c.txt", patch: "@@ -1 +0,0 @@\n-old\n", status: "deleted" },
        ],
      },
    },
    WORK,
  );
  await vi.waitFor(() => expect(kinds()).toContain("permission"));
  const permission = events().find((e) => e.kind === "permission");
  expect(permission).toMatchObject({ permission: "edit", patterns: ["a.txt"], permissionContentComplete: true });
  expect(permission.metadata.files).toEqual([
    { filePath: join(WORK, "a.txt"), type: "update", patch },
    { filePath: "/abs/b.txt", type: "add", patch: "@@ -0,0 +1 @@\n+new\n" },
    { filePath: join(WORK, "c.txt"), type: "delete", patch: "@@ -1 +0,0 @@\n-old\n" },
  ]);
});

it("OpenCode 1's envelopes still carry no release", async () => {
  const plugin1 = await OpenbarIsland({ client: {}, directory: WORK });
  await plugin1.event({ event: { type: "session.created", properties: { info: { id: "s1", directory: WORK } } } });
  await vi.waitFor(() => expect(kinds()).toContain("created"));
  for (const envelope of sent) expect(envelope).not.toHaveProperty("version");
});
