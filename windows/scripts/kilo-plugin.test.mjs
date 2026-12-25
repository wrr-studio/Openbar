// Kilo Code's plugin (#315): its envelope, its permissions answered as a person
// through Kilo's own route, its questions and plan held for the island, the race
// with Kilo's dialog, subagents' requests, and a terminal's one session at a time.
// Payloads as Kilo CLI 7.8.40 sends its plugins.
import { EventEmitter } from "node:events";
import { mkdtempSync, readFileSync, rmSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

const { sent, sockets } = vi.hoisted(() => ({ sent: [], sockets: [] }));
vi.mock("node:net", () => ({
  connect() {
    const socket = new EventEmitter();
    socket.destroyed = false;
    socket.write = (data) => {
      const payload = JSON.parse(data);
      sent.push(payload);
      sockets.push({ socket, event: payload.event });
      // Listen, permissions and questions wait for the test's answer; the rest close at once.
      if (!["listen", "permission", "ask"].includes(payload.event.kind)) queueMicrotask(() => socket.emit("close"));
    };
    socket.end = socket.write;
    socket.setTimeout = () => socket;
    socket.destroy = () => {
      socket.destroyed = true;
      socket.emit("close");
    };
    queueMicrotask(() => socket.emit("connect"));
    return socket;
  },
}));

import { OpenbarIsland } from "../src-tauri/src/sessions/kilo-plugin.js";

const SHARED = Symbol.for("openbar.island.kilo __OPENBAR_SOCKET__");

beforeEach(() => {
  sent.length = 0;
  sockets.length = 0;
  delete process.env.KILO_CLIENT;
  delete process.env.KILO_APP_NAME;
  // The copies of the plugin one process runs share this; each test is a process of its own.
  delete globalThis[SHARED];
});
afterEach(() => {
  delete process.env.KILO_CLIENT;
  delete process.env.KILO_APP_NAME;
});

const answer = (kind, reply) => {
  const { socket } = sockets.findLast((s) => s.event.kind === kind);
  socket.emit("data", JSON.stringify(reply));
  socket.emit("close");
};
const kinds = () => sent.map((p) => p.event.kind);
const of = (kind) => sent.filter((p) => p.event.kind === kind).map((p) => p.event);

const bashAsk = {
  type: "permission.asked",
  properties: {
    id: "per_1",
    sessionID: "ses_1",
    permission: "bash",
    patterns: ["echo hello-kilo"],
    metadata: { command: "echo hello-kilo", description: "Run the command" },
    always: ["echo *"],
    tool: { messageID: "msg_1", callID: "call_1" },
  },
};
const question = {
  type: "question.asked",
  properties: {
    id: "que_1",
    sessionID: "ses_1",
    questions: [
      {
        question: "Which color should the button be?",
        header: "Color",
        multiple: false,
        options: [
          { label: "Blue", description: "Calm" },
          { label: "Green", description: "Fresh" },
        ],
      },
      { question: "Which size?", header: "Size", multiple: true, options: [{ label: "S" }, { label: "L" }] },
    ],
  },
};
const created = (id, parentID) => ({ type: "session.created", properties: { sessionID: id, info: { id, parentID } } });
const status = (id, type) => ({ type: "session.status", properties: { sessionID: id, status: { type } } });
const userMessage = (session, message) => ({
  type: "message.updated",
  properties: { sessionID: session, info: { id: message, role: "user", sessionID: session } },
});
const userText = (session, message, text) => ({
  type: "message.part.updated",
  properties: {
    sessionID: session,
    part: { id: "prt_" + message, type: "text", text, messageID: message, sessionID: session },
  },
});

it("names itself Kilo Code in every envelope, and tells where its sessions are", async () => {
  process.env.KILO_CLIENT = "vscode";
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: created("ses_1") });
  await vi.waitFor(() => expect(kinds()).toContain("client"));
  expect(sent.every((p) => p.openbar === "kilo")).toBe(true);
  expect(of("client")[0]).toMatchObject({ session: "ses_1", client: "vscode" });
});

it("answers a permission through Kilo's own route, as a person", async () => {
  const post = vi.fn(async () => ({ data: true }));
  const old = vi.fn(async () => ({}));
  const plugin = await OpenbarIsland({
    client: { _client: { post }, postSessionIdPermissionsPermissionId: old },
    directory: "/fixture",
  });
  await plugin.event({ event: bashAsk });
  await vi.waitFor(() => expect(kinds()).toContain("permission"));
  expect(of("permission")[0]).toMatchObject({
    session: "ses_1",
    id: "per_1",
    permission: "bash",
    permissionContentComplete: true,
    always: ["echo *"],
  });
  expect(of("permission")[0].metadata).toMatchObject({ command: "echo hello-kilo", commandComplete: true });
  answer("permission", { reply: "always" });
  await vi.waitFor(() => expect(post).toHaveBeenCalledTimes(1));
  expect(post.mock.calls[0][0]).toMatchObject({
    url: "/permission/{requestID}/reply",
    path: { requestID: "per_1" },
    body: { reply: "always", interactive: true },
  });
  expect(old).not.toHaveBeenCalled();
});

it("falls back to the session's permission route where the newer one fails", async () => {
  const post = vi.fn(async () => ({ error: { name: "NotFound" } }));
  const old = vi.fn(async () => ({}));
  const plugin = await OpenbarIsland({
    client: { _client: { post }, postSessionIdPermissionsPermissionId: old },
    directory: "/fixture",
  });
  await plugin.event({ event: bashAsk });
  await vi.waitFor(() => expect(kinds()).toContain("permission"));
  answer("permission", { reply: "once" });
  await vi.waitFor(() => expect(old).toHaveBeenCalledTimes(1));
  expect(old.mock.calls[0][0]).toEqual({ path: { id: "ses_1", permissionID: "per_1" }, body: { response: "once" } });
});

it("lets go of the card when Kilo's own dialog answers first", async () => {
  const post = vi.fn(async () => ({ data: true }));
  const plugin = await OpenbarIsland({ client: { _client: { post } }, directory: "/fixture" });
  await plugin.event({ event: bashAsk });
  await vi.waitFor(() => expect(kinds()).toContain("permission"));
  const held = sockets.find((s) => s.event.kind === "permission").socket;
  await plugin.event({
    event: { type: "permission.replied", properties: { sessionID: "ses_1", requestID: "per_1", reply: "once" } },
  });
  expect(held.destroyed).toBe(true);
  await vi.waitFor(() => expect(kinds()).toContain("permissionReplied"));
  await new Promise((resolve) => setTimeout(resolve, 10));
  expect(post).not.toHaveBeenCalled();
});

it("holds questions for the island and answers them through Kilo's question route", async () => {
  const post = vi.fn(async () => ({ data: true }));
  const plugin = await OpenbarIsland({ client: { _client: { post } }, directory: "/fixture" });
  await plugin.event({ event: question });
  await vi.waitFor(() => expect(kinds()).toContain("ask"));
  const ask = of("ask")[0];
  expect(ask).toMatchObject({ session: "ses_1", id: "que_1" });
  expect(ask.questions[0]).toEqual({
    question: "Which color should the button be?",
    header: "Color",
    multiSelect: false,
    options: [
      { label: "Blue", description: "Calm" },
      { label: "Green", description: "Fresh" },
    ],
  });
  expect(ask.questions[1].multiSelect).toBe(true);
  answer("ask", { answers: { "Which color should the button be?": ["Green"], "Which size?": ["S", "L"] } });
  await vi.waitFor(() => expect(post).toHaveBeenCalledTimes(1));
  expect(post.mock.calls[0][0]).toMatchObject({
    url: "/question/{requestID}/reply",
    path: { requestID: "que_1" },
    body: { answers: [["Green"], ["S", "L"]] },
  });
});

it("dismisses questions the island skipped", async () => {
  const post = vi.fn(async () => ({ data: true }));
  const plugin = await OpenbarIsland({ client: { _client: { post } }, directory: "/fixture" });
  await plugin.event({ event: question });
  await vi.waitFor(() => expect(kinds()).toContain("ask"));
  answer("ask", { reply: "reject" });
  await vi.waitFor(() => expect(post).toHaveBeenCalledTimes(1));
  expect(post.mock.calls[0][0]).toMatchObject({ url: "/question/{requestID}/reject", path: { requestID: "que_1" } });
});

it("shows Kilo's question after a plan as the plan's card, and answers it with Kilo's own choices", async () => {
  const root = mkdtempSync(join(tmpdir(), "ob-kilo-"));
  try {
    mkdirSync(join(root, ".kilo", "plans"), { recursive: true });
    const plan = "# Retry failed webhooks\n\n1. Add a backoff helper\n2. Test it\n";
    writeFileSync(join(root, ".kilo", "plans", "retry.md"), plan);
    const post = vi.fn(async () => ({ data: true }));
    const plugin = await OpenbarIsland({ client: { _client: { post } }, directory: root, worktree: root });
    const followup = (id) => ({
      type: "question.asked",
      properties: {
        id,
        sessionID: "ses_1",
        questions: [
          {
            question: "Ready to implement?",
            questionKey: "plan.followup.question",
            header: "Implement",
            custom: true,
            options: [{ label: "Start new session" }, { label: "Continue here" }, { label: "Keep refining" }],
          },
        ],
      },
    });
    await plugin.event({
      event: {
        type: "message.part.updated",
        properties: {
          sessionID: "ses_1",
          part: {
            type: "tool",
            tool: "plan_exit",
            callID: "call_9",
            state: {
              status: "completed",
              input: { path: ".kilo/plans/retry.md" },
              metadata: { plan: ".kilo/plans/retry.md" },
            },
          },
        },
      },
    });
    await plugin.event({ event: followup("que_9") });
    await vi.waitFor(() => expect(kinds()).toContain("permission"));
    const card = of("permission")[0];
    expect(card).toMatchObject({
      session: "ses_1",
      id: "que_9",
      permission: "plan",
      patterns: [plan],
      permissionContentComplete: true,
      permissionDetailLength: [...plan].length,
      always: [],
    });
    expect(kinds()).not.toContain("ask");
    answer("permission", { reply: "once" });
    await vi.waitFor(() => expect(post).toHaveBeenCalledTimes(1));
    expect(post.mock.calls[0][0]).toMatchObject({
      url: "/question/{requestID}/reply",
      path: { requestID: "que_9" },
      body: { answers: [["Continue here"]] },
    });
    await plugin.event({ event: followup("que_10") });
    await vi.waitFor(() => expect(of("permission")).toHaveLength(2));
    answer("permission", { reply: "reject" });
    await vi.waitFor(() => expect(post).toHaveBeenCalledTimes(2));
    expect(post.mock.calls[1][0].body).toEqual({ answers: [["Keep refining"]] });
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

it("asks Kilo's question after a plan as a question when the plan can't be read", async () => {
  const plugin = await OpenbarIsland({ client: {}, directory: "/nowhere", worktree: "/nowhere" });
  await plugin.event({
    event: {
      type: "question.asked",
      properties: {
        id: "que_2",
        sessionID: "ses_1",
        questions: [
          {
            question: "Ready to implement?",
            questionKey: "plan.followup.question",
            options: [{ label: "Continue here" }],
          },
        ],
      },
    },
  });
  await vi.waitFor(() => expect(kinds()).toContain("ask"));
  expect(of("ask")[0].questions[0].question).toBe("Ready to implement?");
});

it("asks a subagent's requests in the name of the session it works for, and keeps its own work in Kilo", async () => {
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: created("ses_1") });
  await plugin.event({ event: created("ses_child", "ses_1") });
  await plugin.event({ event: status("ses_child", "busy") });
  await plugin.event({
    event: { ...bashAsk, properties: { ...bashAsk.properties, sessionID: "ses_child", id: "per_c" } },
  });
  await vi.waitFor(() => expect(kinds()).toContain("permission"));
  expect(of("permission")[0]).toMatchObject({ session: "ses_1", id: "per_c" });
  expect(sent.some((p) => p.event.session === "ses_child")).toBe(false);
});

it("in a terminal, takes the other sessions off the island once the person works in one, and brings one back", async () => {
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: created("ses_a") });
  await plugin.event({ event: status("ses_a", "idle") });
  await plugin.event({ event: created("ses_b") });
  await plugin.event({ event: userMessage("ses_b", "msg_b") });
  await plugin.event({ event: userText("ses_b", "msg_b", "fresh start") });
  await vi.waitFor(() => expect(kinds()).toContain("deleted"));
  expect(of("deleted")).toEqual([expect.objectContaining({ session: "ses_a" })]);
  // What the hidden one says next stays in Kilo, until the person works in it again.
  await plugin.event({
    event: { type: "session.updated", properties: { sessionID: "ses_a", info: { id: "ses_a", title: "Old" } } },
  });
  expect(of("title")).toHaveLength(0);
  sent.length = 0;
  await plugin.event({ event: userMessage("ses_a", "msg_a2") });
  await plugin.event({ event: userText("ses_a", "msg_a2", "back to the first") });
  await vi.waitFor(() => expect(kinds()).toContain("prompt"));
  expect(of("created")).toEqual([expect.objectContaining({ session: "ses_a" })]);
  expect(of("deleted")).toEqual([expect.objectContaining({ session: "ses_b" })]);
  expect(of("prompt")[0]).toMatchObject({ session: "ses_a", text: "back to the first" });
});

it("keeps a session that still works or waits on the person", async () => {
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: created("ses_a") });
  await plugin.event({ event: status("ses_a", "busy") });
  await plugin.event({ event: created("ses_b") });
  await plugin.event({ event: userMessage("ses_b", "msg_b") });
  await plugin.event({ event: userText("ses_b", "msg_b", "second") });
  await vi.waitFor(() => expect(kinds()).toContain("prompt"));
  expect(kinds()).not.toContain("deleted");
});

it("leaves every session of an editor's engine on the island", async () => {
  process.env.KILO_CLIENT = "vscode";
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: created("ses_a") });
  await plugin.event({ event: status("ses_a", "idle") });
  await plugin.event({ event: created("ses_b") });
  await plugin.event({ event: userMessage("ses_b", "msg_b") });
  await plugin.event({ event: userText("ses_b", "msg_b", "in the editor") });
  await vi.waitFor(() => expect(kinds()).toContain("prompt"));
  expect(kinds()).not.toContain("deleted");
});

it("knows Kilo Desktop by its app's name, and keeps all of its sessions on the island (#640)", async () => {
  // Kilo Desktop's `kilo serve` carries no KILO_CLIENT.
  process.env.KILO_APP_NAME = "kilo-desktop";
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: created("ses_a") });
  await plugin.event({ event: status("ses_a", "idle") });
  await plugin.event({ event: created("ses_b") });
  await plugin.event({ event: userMessage("ses_b", "msg_b") });
  await plugin.event({ event: userText("ses_b", "msg_b", "in the app") });
  await vi.waitFor(() => expect(kinds()).toContain("prompt"));
  expect(of("client").map((e) => e.client)).toEqual(["desktop", "desktop"]);
  expect(kinds()).not.toContain("deleted");
});

it("keeps one line for replies for all the projects of a process, and sends each to the project it is for (#640)", async () => {
  const alpha = vi.fn(async () => ({}));
  const beta = vi.fn(async () => ({}));
  const first = await OpenbarIsland({ client: { session: { promptAsync: alpha } }, directory: "/alpha" });
  const second = await OpenbarIsland({ client: { session: { promptAsync: beta } }, directory: "/beta" });
  await first.event({ event: created("ses_a") });
  await second.event({ event: created("ses_b") });
  await vi.waitFor(() => expect(kinds()).toContain("listen"));
  expect(of("listen")).toHaveLength(1);
  answer("listen", { prompt: { session: "ses_b", text: "for beta" } });
  await vi.waitFor(() => expect(beta).toHaveBeenCalledTimes(1));
  await vi.waitFor(() => expect(of("listen")).toHaveLength(2));
  answer("listen", { prompt: { session: "ses_a", text: "for alpha" } });
  await vi.waitFor(() => expect(alpha).toHaveBeenCalledTimes(1));
  expect(beta).toHaveBeenCalledTimes(1);
  // Alpha is closed: the line stays, for beta and for alpha's sessions still on the island.
  await first.dispose();
  await vi.waitFor(() => expect(of("listen")).toHaveLength(3));
  answer("listen", { prompt: { session: "ses_b", text: "still here" } });
  await vi.waitFor(() => expect(beta).toHaveBeenCalledTimes(2));
  await vi.waitFor(() => expect(of("listen")).toHaveLength(4));
  answer("listen", { prompt: { session: "ses_a", text: "open again" } });
  await vi.waitFor(() => expect(alpha).toHaveBeenCalledTimes(2));
});

it("says nothing old of a project Kilo closed, and lets go of what it asked (#640)", async () => {
  vi.useFakeTimers();
  try {
    const closed = await OpenbarIsland({ client: {}, directory: "/alpha" });
    await closed.event({ event: created("ses_1") });
    await closed.event({ event: status("ses_1", "idle") });
    await closed.event({ event: bashAsk });
    await vi.waitFor(() => expect(kinds()).toContain("permission"));
    const held = sockets.find((s) => s.event.kind === "permission").socket;
    await closed.dispose();
    expect(held.destroyed).toBe(true);
    await vi.waitFor(() => expect(of("permissionReplied")).toHaveLength(1));
    // Opened again, its session works; then the island restarts and hears of it once, as it is now.
    const open = await OpenbarIsland({ client: {}, directory: "/alpha" });
    await open.event({ event: status("ses_1", "busy") });
    sent.length = 0;
    sockets.findLast((s) => s.event.kind === "listen").socket.emit("close");
    await vi.advanceTimersByTimeAsync(5000);
    await vi.waitFor(() => expect(kinds()).toContain("listen"));
    expect(of("status").map((e) => e.status)).toEqual(["busy"]);
    expect(kinds()).not.toContain("permission");
  } finally {
    vi.useRealTimers();
  }
});

it("ends the turn of a project Kilo closes, and doesn't let one slow project hold the others' replies (#640)", async () => {
  vi.useFakeTimers();
  try {
    const opening = vi.fn(() => new Promise(() => {}));
    const beta = vi.fn(async () => ({}));
    const slow = await OpenbarIsland({ client: { session: { promptAsync: opening } }, directory: "/alpha" });
    const quick = await OpenbarIsland({ client: { session: { promptAsync: beta } }, directory: "/beta" });
    await slow.event({ event: created("ses_a") });
    await quick.event({ event: created("ses_b") });
    answer("listen", { prompt: { session: "ses_a", text: "one" } });
    await vi.waitFor(() => expect(opening).toHaveBeenCalledTimes(1));
    await vi.advanceTimersByTimeAsync(1100);
    await vi.waitFor(() => expect(of("listen")).toHaveLength(2));
    answer("listen", { prompt: { session: "ses_b", text: "two" } });
    await vi.waitFor(() => expect(beta).toHaveBeenCalledTimes(1));

    await slow.event({ event: status("ses_a", "busy") });
    await quick.event({ event: status("ses_b", "idle") });
    sent.length = 0;
    await slow.dispose();
    await quick.dispose();
    expect(of("status").map((e) => [e.session, e.status])).toEqual([["ses_a", "idle"]]);
  } finally {
    vi.useRealTimers();
  }
});

it("brings back the session the terminal shows when Kilo moves it there", async () => {
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: created("ses_a") });
  await plugin.event({ event: status("ses_a", "idle") });
  await plugin.event({ event: created("ses_b") });
  await plugin.event({ event: userMessage("ses_b", "msg_b") });
  await plugin.event({ event: userText("ses_b", "msg_b", "fresh") });
  await plugin.event({ event: status("ses_b", "idle") });
  await vi.waitFor(() => expect(of("deleted")).toHaveLength(1));
  await plugin.event({ event: { type: "tui.session.select", properties: { sessionID: "ses_a" } } });
  await vi.waitFor(() => expect(of("deleted")).toHaveLength(2));
  expect(of("deleted")[1].session).toBe("ses_b");
  expect(of("created").map((e) => e.session)).toEqual(["ses_a", "ses_b", "ses_a"]);
});

it("tells a title Kilo made, not its stand-in", async () => {
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  const update = (title) =>
    plugin.event({ event: { type: "session.updated", properties: { info: { id: "ses_1", title } } } });
  await update("New session - 2026-12-04T21:49:01.944Z");
  await update("Retry failed webhooks");
  await vi.waitFor(() => expect(kinds()).toContain("title"));
  expect(of("title").map((e) => e.title)).toEqual(["Retry failed webhooks"]);
});

it("asks again what still waits once the island is back", async () => {
  vi.useFakeTimers();
  try {
    const post = vi.fn(async () => ({ data: true }));
    const plugin = await OpenbarIsland({ client: { _client: { post } }, directory: "/f" });
    await plugin.event({ event: bashAsk });
    await vi.waitFor(() => expect(sockets.filter((s) => s.event.kind === "permission")).toHaveLength(1));
    // The island quits: both its connections close with nothing said.
    for (const { socket, event } of [...sockets])
      if (event.kind === "permission" || event.kind === "listen") socket.emit("close");
    await vi.advanceTimersByTimeAsync(5000);
    await vi.waitFor(() => expect(sockets.filter((s) => s.event.kind === "permission")).toHaveLength(2));
    answer("permission", { reply: "once" });
    await vi.waitFor(() => expect(post).toHaveBeenCalledTimes(1));
    expect(post.mock.calls[0][0].body).toEqual({ reply: "once", interactive: true });
  } finally {
    vi.useRealTimers();
  }
});

it("lets go of the island's question card when Kilo's own dialog answers it first", async () => {
  const post = vi.fn(async () => ({ data: true }));
  const plugin = await OpenbarIsland({ client: { _client: { post } }, directory: "/fixture" });
  await plugin.event({ event: question });
  await vi.waitFor(() => expect(kinds()).toContain("ask"));
  const held = sockets.find((s) => s.event.kind === "ask").socket;
  await plugin.event({
    event: { type: "question.replied", properties: { sessionID: "ses_1", requestID: "que_1", answers: [["Blue"]] } },
  });
  expect(held.destroyed).toBe(true);
  await vi.waitFor(() => expect(of("permissionReplied")[0]).toMatchObject({ session: "ses_1", id: "que_1" }));
  expect(post).not.toHaveBeenCalled();
});

it("hands a reply typed in the island to its session", async () => {
  const promptAsync = vi.fn(async () => ({}));
  await OpenbarIsland({ client: { session: { promptAsync } }, directory: "/fixture" });
  await vi.waitFor(() => expect(kinds()).toContain("listen"));
  answer("listen", { prompt: { session: "ses_1", text: "Cap the backoff at 30 seconds" } });
  await vi.waitFor(() => expect(promptAsync).toHaveBeenCalledTimes(1));
  expect(promptAsync.mock.calls[0][0]).toEqual({
    path: { id: "ses_1" },
    body: { parts: [{ type: "text", text: "Cap the backoff at 30 seconds" }] },
  });
});

it("shows the start of a long plan, with the length of the whole", async () => {
  const root = mkdtempSync(join(tmpdir(), "ob-kilo-"));
  try {
    const plan = "# Big plan\n" + "x".repeat(70000);
    writeFileSync(join(root, "big.md"), plan);
    const plugin = await OpenbarIsland({ client: {}, directory: root, worktree: root });
    await plugin.event({
      event: {
        type: "message.part.updated",
        properties: {
          sessionID: "ses_1",
          part: {
            type: "tool",
            tool: "plan_exit",
            callID: "c",
            state: { status: "completed", input: { path: "elsewhere.md" }, metadata: { plan: "big.md" } },
          },
        },
      },
    });
    await plugin.event({
      event: {
        type: "question.asked",
        properties: {
          id: "que_big",
          sessionID: "ses_1",
          questions: [{ question: "Ready to implement?", questionKey: "plan.followup.question", options: [] }],
        },
      },
    });
    await vi.waitFor(() => expect(kinds()).toContain("permission"));
    const card = of("permission")[0];
    expect(card.permissionContentComplete).toBe(false);
    expect(card.patterns[0]).toHaveLength(64000);
    expect(card.permissionDetailLength).toBe(plan.length);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

it("never cuts a text inside a character, which would spoil the envelope", async () => {
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({
    event: {
      type: "message.updated",
      properties: { sessionID: "ses_1", info: { id: "msg_a", role: "assistant", sessionID: "ses_1" } },
    },
  });
  const text = "a".repeat(3999) + "\u{1F600}";
  await plugin.event({
    event: {
      type: "message.part.updated",
      properties: { sessionID: "ses_1", part: { id: "p1", type: "text", text, messageID: "msg_a", time: { end: 1 } } },
    },
  });
  await vi.waitFor(() => expect(kinds()).toContain("reply"));
  expect(of("reply")[0].text).toBe("a".repeat(3999));
});

it("introduces a session it first hears of later, as one opened from Kilo's history", async () => {
  process.env.KILO_CLIENT = "vscode";
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: status("ses_old", "busy") });
  await vi.waitFor(() => expect(kinds()).toContain("client"));
  expect(of("created")[0]).toMatchObject({ session: "ses_old" });
  expect(of("client")[0]).toMatchObject({ session: "ses_old", client: "vscode" });
});

it("keeps the session the terminal shows when the island replies to another", async () => {
  const promptAsync = vi.fn(async () => ({}));
  const plugin = await OpenbarIsland({ client: { session: { promptAsync } }, directory: "/fixture" });
  await plugin.event({ event: created("ses_a") });
  await plugin.event({ event: status("ses_a", "idle") });
  await plugin.event({ event: created("ses_b") });
  await plugin.event({ event: status("ses_b", "idle") });
  await vi.waitFor(() => expect(kinds()).toContain("listen"));
  answer("listen", { prompt: { session: "ses_a", text: "and the docs" } });
  await vi.waitFor(() => expect(promptAsync).toHaveBeenCalledTimes(1));
  await plugin.event({ event: userMessage("ses_a", "msg_r") });
  await plugin.event({ event: userText("ses_a", "msg_r", "and the docs") });
  await vi.waitFor(() => expect(kinds()).toContain("prompt"));
  expect(kinds()).not.toContain("deleted");
});

it("lets go of a request Kilo dropped when its turn stopped", async () => {
  const plugin = await OpenbarIsland({ client: {}, directory: "/fixture" });
  await plugin.event({ event: created("ses_1") });
  await plugin.event({ event: status("ses_1", "busy") });
  await plugin.event({ event: bashAsk });
  await vi.waitFor(() => expect(kinds()).toContain("permission"));
  const held = sockets.find((s) => s.event.kind === "permission").socket;
  await plugin.event({ event: status("ses_1", "idle") });
  expect(held.destroyed).toBe(true);
  await vi.waitFor(() => expect(of("permissionReplied")[0]).toMatchObject({ session: "ses_1", id: "per_1" }));
});

it("macOS embeds exactly the same tested Kilo plugin", () => {
  const windows = readFileSync(new URL("../src-tauri/src/sessions/kilo-plugin.js", import.meta.url), "utf8").replaceAll(
    "\r\n",
    "\n",
  );
  const mac = readFileSync(
    new URL("../../Sources/Openbar/Services/ClaudeSessions/AgentKilo.swift", import.meta.url),
    "utf8",
  ).replaceAll("\r\n", "\n");
  expect(mac).toContain(windows.trimEnd());
});
