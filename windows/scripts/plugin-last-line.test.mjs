// The request for a last line (#658) in the island's nine plugins, against a
// stand-in island socket and stand-in agents: each hands the island's words to
// its agent's model in the form that agent takes, asks for the main session
// only, and goes on without them when the island has none or is slow.
import { EventEmitter } from "node:events";
import { readFileSync } from "node:fs";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

const LINE = "End with one line.";
const { sent, island } = vi.hoisted(() => ({ sent: [], island: { line: undefined, silent: false } }));
vi.mock("node:net", () => ({
  connect() {
    const socket = new EventEmitter();
    socket.write = (data) => {
      const payload = JSON.parse(data);
      sent.push(payload);
      const { kind } = payload.event;
      if (kind === "listen" || (kind === "line" && island.silent)) return;
      queueMicrotask(() => {
        if (kind === "line" && island.line) socket.emit("data", JSON.stringify({ line: island.line }));
        socket.emit("close");
      });
    };
    socket.end = socket.write;
    socket.setTimeout = () => socket;
    socket.unref = () => socket;
    socket.destroy = () => socket.emit("close");
    queueMicrotask(() => socket.emit("connect"));
    return socket;
  },
}));

import amp from "../src-tauri/src/sessions/amp-plugin.js";
import commandCode from "../src-tauri/src/sessions/commandcode-mod.ts";
import { apply as deepSeek } from "../src-tauri/src/sessions/deepseek-plugin.mjs";
import { OpenbarIsland as kilo } from "../src-tauri/src/sessions/kilo-plugin.js";
import { OpenbarIsland as mimo } from "../src-tauri/src/sessions/mimo-plugin.js";
import ohMyPi from "../src-tauri/src/sessions/ohmypi-extension.js";
import openClaw from "../src-tauri/src/sessions/openclaw-plugin.js";
import { OpenbarIsland as openCode } from "../src-tauri/src/sessions/opencode-plugin.js";
import pi from "../src-tauri/src/sessions/pi-extension.js";

const title = process.title;
beforeEach(() => {
  sent.length = 0;
  island.line = LINE;
  island.silent = false;
});
afterEach(() => {
  vi.useRealTimers();
  process.title = title;
});

const asked = () => sent.filter((p) => p.event.kind === "line");

/** An agent whose hooks are taken with `on`, as most of them have. */
function agent(extra = {}) {
  const hooks = new Map();
  return {
    ...extra,
    on: (name, run) => void hooks.set(name, [...(hooks.get(name) ?? []), run]),
    run: async (name, ...args) => {
      let answer;
      for (const run of hooks.get(name) ?? []) answer = (await run(...args)) ?? answer;
      return answer;
    },
  };
}

const manager = { getSessionId: () => "s1", getSessionName: () => "", getCwd: () => "/w", getEntries: () => [] };

/** Each agent's prompt, and what its model is handed beside it. */
const AGENTS = {
  pi: async () => {
    const it = agent();
    pi(it);
    const ctx = { sessionManager: manager, cwd: "/w", hasUI: true, isIdle: () => true };
    await it.run("session_start", {}, ctx);
    return {
      prompt: async (text) =>
        (await it.run("before_agent_start", { prompt: text, messageType: "user" }, ctx))?.message?.content,
      helper: () => it.run("before_agent_start", { prompt: "go on", messageType: "custom" }, ctx),
    };
  },
  ohmypi: async () => {
    const it = agent();
    ohMyPi(it);
    const ctx = { sessionManager: manager, cwd: "/w", hasUI: true, agent: { kind: "main" } };
    await it.run("session_start", {}, ctx);
    return {
      prompt: async (text) => {
        const { message } = (await it.run("before_agent_start", { prompt: text, reason: "prompt" }, ctx)) ?? {};
        if (message) expect(message.display).toBe(false);
        return message?.content;
      },
      helper: () => it.run("before_agent_start", { prompt: "look" }, { ...ctx, agent: { kind: "sub" } }),
    };
  },
  amp: async () => {
    const handle = { state: { subscribe: () => ({}) }, title: { subscribe: () => ({}) } };
    const it = agent({
      system: { workspaceRoot: "file:///w" },
      helpers: { filePathFromURI: () => "/w" },
      configuration: { get: async () => ({}), subscribe: () => ({}) },
      activeThread: { current: undefined },
      threads: { get: () => handle },
      onDispose: () => {},
    });
    amp(it);
    return {
      prompt: async (text) => (await it.run("agent.start", { message: text, thread: { id: "T-1" } }))?.message?.content,
    };
  },
  openclaw: async () => {
    process.title = "openclaw-gateway";
    const it = agent({ config: {}, logger: { info() {}, warn() {}, error() {} } });
    openClaw.register(it);
    const ctx = { sessionKey: "agent:main:main", workspaceDir: "/w", messageProvider: "webchat", trigger: "user" };
    return {
      prompt: async (text) => (await it.run("before_prompt_build", { prompt: text }, ctx))?.appendContext,
      // A chat app's reply goes to the chat, and nobody reads a scheduled run's.
      helper: async () => {
        const chat = { ...ctx, sessionKey: "agent:main:telegram", messageProvider: "telegram" };
        expect(await it.run("before_prompt_build", { prompt: "hi" }, chat)).toBeUndefined();
        return it.run("before_prompt_build", { prompt: "hi" }, { ...ctx, trigger: "cron" });
      },
    };
  },
  deepseek: async () => {
    const it = agent({ effect: () => {}, inject: () => {}, get: () => undefined });
    deepSeek(it);
    const session = { id: "s1", header: { cwd: "/w" } };
    const enter = (content, who = session) => {
      const messages = content ? [{ id: "m1", role: "user", content, source: { kind: "user" } }] : [];
      return it.run("agent/pre-step", { agent: { session: who }, messages }, async () => ({ kind: "enter", messages }));
    };
    await it.run("agent/created", { agent: { session }, source: "startup" });
    return {
      prompt: async (text) => {
        const { messages } = await enter([{ type: "text", text }]);
        expect(messages[0].content[0].text).toBe(text);
        if (messages[1]) expect(messages[1].source.kind).not.toBe("user");
        return messages[1]?.content[0].text;
      },
      // A step that only carries tool results on.
      helper: async () => (await enter(undefined)).messages[0],
    };
  },
  commandcode: async () => {
    let hooks = {};
    const it = agent({ cwd: () => "/w", getModel: () => "m", hooks: (h) => void (hooks = { ...hooks, ...h }) });
    commandCode(it);
    hooks.onSessionStart({ sessionId: "s1" });
    return {
      prompt: async (text) => {
        hooks.transformInput({ text, source: "user" });
        const [first, next] = [await hooks.appendSystemPrompt({}), await hooks.appendSystemPrompt({})];
        // Every round of a run gets the same words, or its prompt cache goes.
        expect(next).toBe(first);
        return first;
      },
    };
  },
};
const parts = (make) => async () => {
  const client = {
    _client: { get: async () => ({}), post: async () => ({}) },
    session: {},
    postSessionIdPermissionsPermissionId() {},
  };
  const hooks = await make({ client, directory: "/w", worktree: "/w" });
  const chat = async (text, session) => {
    const typed = { id: "prt_1", sessionID: session, messageID: "msg_1", type: "text", text };
    const output = { message: {}, parts: [typed] };
    await hooks["chat.message"]({ sessionID: session }, output);
    expect(output.parts[0]).toBe(typed);
    const added = output.parts[1];
    // After the person's words, and hidden from them.
    if (added) expect([added.synthetic, added.id > typed.id, added.messageID]).toEqual([true, true, "msg_1"]);
    return added?.text;
  };
  return {
    prompt: (text) => chat(text, "ses_1"),
    helper: async () => {
      await hooks.event({
        event: { type: "session.created", properties: { info: { id: "ses_2", parentID: "ses_1" } } },
      });
      return chat("look", "ses_2");
    },
  };
};
AGENTS.opencode = parts(openCode);
AGENTS.kilo = parts(kilo);
AGENTS.mimo = parts(mimo);

it.each(Object.keys(AGENTS))("%s hands its model the island's words", async (name) => {
  const { prompt, helper } = await AGENTS[name]();
  expect(await prompt("fix the login")).toBe(LINE);
  const [{ openbar, event }] = asked();
  expect([openbar, event.text]).toEqual([name, "fix the login"]);
  // Amp's plugin runs beside Amp, whose arguments the island reads itself.
  expect(Array.isArray(event.args)).toBe(name !== "amp");
  if (helper) {
    sent.length = 0;
    expect(await helper()).toBeUndefined();
    expect(asked()).toEqual([]);
  }
});

it.each(Object.keys(AGENTS))("%s goes on when the island has no words", async (name) => {
  island.line = undefined;
  const { prompt } = await AGENTS[name]();
  expect(await prompt("fix the login")).toBeUndefined();
});

it.each(Object.keys(AGENTS))("%s waits a second for them at most", async (name) => {
  const { prompt } = await AGENTS[name]();
  island.silent = true;
  const start = performance.now();
  expect(await prompt("fix the login")).toBeUndefined();
  expect(performance.now() - start).toBeLessThan(1900);
});

const SOURCES = [
  "amp-plugin.js",
  "commandcode-mod.ts",
  "deepseek-plugin.mjs",
  "kilo-plugin.js",
  "mimo-plugin.js",
  "ohmypi-extension.js",
  "openclaw-plugin.js",
  "opencode-plugin.js",
  "pi-extension.js",
];

it("a long reply keeps its last paragraph, in every plugin the same", async () => {
  const cut = SOURCES.map((name) => {
    const text = readFileSync(new URL("../src-tauri/src/sessions/" + name, import.meta.url), "utf8");
    return /const clipReply = [\s\S]*?\n *\};/.exec(text)[0].replace(/\s+/g, " ");
  });
  expect(new Set(cut).size).toBe(1);

  const hooks = await openCode({ client: { session: {} }, directory: "/w" });
  const said = async (text) => {
    sent.length = 0;
    const part = { id: "p" + text.length, type: "text", text, time: { start: 1, end: 2 }, messageID: "m1" };
    const info = { id: "m1", role: "assistant", sessionID: "ses_9" };
    await hooks.event({ event: { type: "message.updated", properties: { sessionID: "ses_9", info } } });
    await hooks.event({ event: { type: "message.part.updated", properties: { sessionID: "ses_9", part } } });
    await new Promise((resolve) => setTimeout(resolve, 0));
    return sent.find((p) => p.event.kind === "reply")?.event.text;
  };
  expect(await said("Done.\n\nTL;DR: done")).toBe("Done.\n\nTL;DR: done");
  const long = await said("word ".repeat(2000) + "\n\nTL;DR: all of it is done");
  expect(long.length).toBeLessThanOrEqual(4000);
  expect(long.endsWith("…\n\nTL;DR: all of it is done")).toBe(true);
  // A code block cut in the middle is closed, so what follows isn't code.
  const code = await said("Look:\n\n```js\n" + "let a = 1;\n".repeat(900) + "```\n\nShould I go on?");
  expect(code.match(/```/g).length).toBe(2);
  expect(code.endsWith("```\n…\n\nShould I go on?")).toBe(true);
  // One long paragraph has no last one to keep.
  expect(await said("a".repeat(5000))).toBe("a".repeat(4000));
});
