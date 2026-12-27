// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The plugin the island puts into OpenClaw's gateway (#316). Its hooks tell
/// the island's socket what each session does, in the same few fields
/// OpenCode's plugin writes. While the island runs, the plugin also joins
/// the gateway as an approval client with the gateway's own token: each exec
/// or plugin approval OpenClaw asks for is held open on the island's socket
/// until the person answers, then resolved with `approval.resolve`; a reply
/// typed in the island goes in with `chat.send`. It runs only in the gateway,
/// never in the `openclaw` command, and never keeps the gateway from
/// stopping. The same file as `windows/src-tauri/src/sessions/openclaw-plugin.js`;
/// a Rust test keeps them alike.
enum AgentOpenClawPlugin {
    static let source = #"""
// Openbar Dynamic Island: shows OpenClaw's sessions in the island's Sessions list.
// Installed and removed from the island's settings. __OPENBAR_MARKER__
//
// It runs inside OpenClaw's gateway. Its hooks tell the island what each
// session does; a connection to the gateway of its own, as the gateway's
// owner, lets the island answer OpenClaw's approvals and send replies.
import { connect } from "node:net";
import { randomUUID } from "node:crypto";

const SOCKET = "__OPENBAR_SOCKET__";
const LIMIT = 4000;
const INSTANCE = Symbol.for("openbar.openclaw:" + SOCKET);

const clip = (text) => (typeof text === "string" ? text.slice(0, LIMIT) : undefined);
// A long reply keeps its last paragraph too, where its one line or its question is (#658).
const clipReply = (text) => {
  if (typeof text !== "string" || text.length <= LIMIT) return clip(text);
  const whole = text.trimEnd();
  const at = whole.lastIndexOf("\n\n");
  const end = whole.slice(at + 2).trim();
  if (at < 0 || end.length > 600 || end.includes("```")) return clip(text);
  const start = clip(text).slice(0, LIMIT - end.length - 8);
  const open = (start.match(/^[ \t]*```/gm) || []).length % 2;
  return start + (open ? "\n```\n" : "") + "…\n\n" + end;
};
const scalars = (text) => [...text].length;
const sleep = (ms) =>
  new Promise((resolve) => {
    const timer = setTimeout(resolve, ms);
    if (timer.unref) timer.unref();
  });

// What a tool works on, without the whole of what it was given.
function summarize(input) {
  if (!input || typeof input !== "object") return undefined;
  const out = {};
  for (const key of ["command", "path", "filePath", "file_path", "pattern", "url", "query", "description"]) {
    if (typeof input[key] === "string") out[key] = input[key].slice(0, 400);
  }
  return out;
}

// The text of the last thing the assistant said in a turn.
function lastReply(messages) {
  if (!Array.isArray(messages)) return undefined;
  for (let i = messages.length - 1; i >= 0; i -= 1) {
    const message = messages[i];
    if (!message || message.role !== "assistant") continue;
    const content = message.content;
    const text =
      typeof content === "string"
        ? content
        : Array.isArray(content)
          ? content
              .filter((part) => part && part.type === "text" && typeof part.text === "string")
              .map((part) => part.text)
              .join("\n")
          : "";
    if (text.trim()) return clipReply(text.trim());
  }
  return undefined;
}

// The gateway's secret, written in the config or named there by an environment variable.
function secret(value) {
  if (typeof value === "string") return value || undefined;
  if (value && typeof value === "object" && value.source === "env" && typeof value.id === "string")
    return process.env[value.id] || undefined;
  return undefined;
}

function start(api) {
  const pid = process.pid;
  // Sessions this gateway ran a turn for, by their key.
  const known = new Map();
  // The island's connections waiting on a person's answer, by approval id.
  const waiting = new Map();
  // Approvals the gateway still waits on, asked again when the island comes back.
  const asking = new Map();
  let stopped = false;
  let gateway;
  let config = api.config;

  // One event on its own connection. One that waits gets the island's answer back.
  const send = (event, wait, key, connected) =>
    new Promise((resolve) => {
      let reply = "";
      let done = false;
      let socket;
      const finish = (value) => {
        if (done) return;
        done = true;
        if (key && waiting.get(key) === socket) waiting.delete(key);
        resolve(value);
      };
      try {
        socket = connect(SOCKET);
      } catch {
        return finish(null);
      }
      if (key) waiting.set(key, socket);
      // The gateway stops when it is told, whether or not the island answered.
      socket.unref();
      socket.on("error", () => finish(null));
      socket.on("connect", () => {
        if (connected) connected();
        const data = JSON.stringify({ openbar: "openclaw", pid, event: { at: Date.now(), ...event } });
        // A Windows pipe closes as a whole on end(), so one that waits for an answer only writes.
        if (wait) socket.write(data);
        else socket.end(data);
      });
      socket.on("data", (chunk) => {
        reply += chunk;
      });
      socket.on("close", () => {
        try {
          finish(reply ? JSON.parse(reply) : null);
        } catch {
          finish(null);
        }
      });
      if (!wait) socket.setTimeout(3000, () => socket.destroy());
    });

  const post = (session, event) => {
    if (!session) return;
    const state = known.get(session) || {};
    void send({ session, directory: state.directory, channel: state.channel, ...event }, false);
  };

  // A session the island hears of for the first time, or again after the island restarted.
  const note = (ctx) => {
    const session = ctx && ctx.sessionKey;
    if (!session) return undefined;
    let state = known.get(session);
    const fresh = !state;
    if (!state) {
      state = {};
      known.set(session, state);
      if (known.size > 200) known.delete(known.keys().next().value);
    }
    if (typeof ctx.workspaceDir === "string" && ctx.workspaceDir) state.directory = ctx.workspaceDir;
    // A chat app's name; a terminal's or the Control UI's turn names its session or "webchat".
    const channel = ctx.messageProvider || ctx.channelId;
    if (typeof channel === "string" && channel && !channel.startsWith("agent:") && channel !== "webchat")
      state.channel = channel;
    if (fresh) post(session, { kind: "created" });
    return session;
  };

  // --- The gateway, as its owner: approvals and replies ---------------------

  let requests = 0;
  const pending = new Map();
  const request = (method, params) =>
    new Promise((resolve) => {
      if (!gateway || gateway.readyState !== 1 || !gateway.ready) return resolve(null);
      const id = "openbar-" + ++requests;
      pending.set(id, resolve);
      try {
        gateway.send(JSON.stringify({ type: "req", id, method, params }));
      } catch {
        pending.delete(id);
        resolve(null);
      }
    });

  const approval = async (kind, payload) => {
    const id = payload && payload.id;
    if (!id || waiting.has(id)) return;
    asking.set(id, { kind, payload });
    if (asking.size > 50) asking.delete(asking.keys().next().value);
    const asked = payload.request || payload;
    const session = asked.sessionKey;
    if (!session) return;
    const allowed = Array.isArray(asked.allowedDecisions)
      ? asked.allowedDecisions
      : ["allow-once", "allow-always", "deny"];
    const always = allowed.includes("allow-always") ? ["*"] : [];
    let event;
    if (kind === "exec") {
      const command = typeof asked.command === "string" ? asked.command : "";
      event = {
        kind: "permission",
        id,
        permission: "exec",
        permissionContentComplete: true,
        patterns: [],
        metadata: { command, commandComplete: true, commandLength: scalars(command) },
        always,
      };
      if (typeof asked.cwd === "string" && asked.cwd) {
        const state = known.get(session) || {};
        if (!state.directory) state.directory = asked.cwd;
        known.set(session, state);
      }
    } else {
      const detail = [asked.title, asked.description].filter((t) => typeof t === "string" && t).join("\n");
      event = {
        kind: "permission",
        id,
        permission: asked.toolName || "tool",
        permissionContentComplete: true,
        permissionDetailLength: scalars(detail),
        patterns: [detail],
        metadata: {},
        always,
      };
    }
    if (!known.has(session)) note({ sessionKey: session });
    const state = known.get(session) || {};
    const answer = await send({ session, directory: state.directory, channel: state.channel, ...event }, true, id);
    const reply = answer && answer.reply;
    const decision =
      reply === "once" ? "allow-once" : reply === "always" ? "allow-always" : reply === "reject" ? "deny" : null;
    if (!decision || !allowed.includes(decision)) return;
    asking.delete(id);
    await request("approval.resolve", { id, decision, kind });
  };

  const settled = (payload) => {
    const id = payload && payload.id;
    if (!id) return;
    asking.delete(id);
    const socket = waiting.get(id);
    waiting.delete(id);
    if (socket) socket.destroy();
    const session = payload.request && payload.request.sessionKey;
    if (session) post(session, { kind: "permissionReplied", id });
  };

  // The gateway asks an approval client to wait for its answer, so the
  // island is one only while it runs: without it OpenClaw answers as before.
  let islandUp = false;
  const open = () => {
    if (stopped || !islandUp || gateway) return;
    const settings = (config && config.gateway) || {};
    const port = Number(process.env.OPENCLAW_GATEWAY_PORT) || settings.port || 18789;
    const auth = settings.auth || {};
    const token = process.env.OPENCLAW_GATEWAY_TOKEN || secret(auth.token);
    const password = process.env.OPENCLAW_GATEWAY_PASSWORD || secret(auth.password);
    let socket;
    try {
      socket = new WebSocket(`ws://127.0.0.1:${port}`);
    } catch {
      return;
    }
    gateway = socket;
    socket.ready = false;
    socket.onmessage = (message) => {
      let frame;
      try {
        frame = JSON.parse(typeof message.data === "string" ? message.data : String(message.data));
      } catch {
        return;
      }
      if (frame.type === "event" && frame.event === "connect.challenge") {
        socket.send(
          JSON.stringify({
            type: "req",
            id: "openbar-connect",
            method: "connect",
            params: {
              minProtocol: 4,
              maxProtocol: 4,
              client: {
                id: "gateway-client",
                version: "1.0.0",
                platform: process.platform,
                mode: "backend",
                displayName: "Openbar",
              },
              role: "operator",
              // Approvals a terminal asked for are shown only to it or to the gateway's owner.
              scopes: ["operator.read", "operator.write", "operator.approvals", "operator.admin"],
              caps: ["approvals"],
              auth: password && !token ? { password } : { token },
            },
          }),
        );
        return;
      }
      if (frame.type === "res" && frame.id === "openbar-connect") {
        if (!frame.ok) return socket.close();
        socket.ready = true;
        return;
      }
      if (frame.type === "res") {
        const resolve = pending.get(frame.id);
        pending.delete(frame.id);
        if (resolve) resolve(frame.ok ? frame.payload : null);
        return;
      }
      if (frame.type !== "event") return;
      switch (frame.event) {
        case "exec.approval.requested":
          return void approval("exec", frame.payload);
        case "plugin.approval.requested":
          return void approval("plugin", frame.payload);
        case "exec.approval.resolved":
        case "plugin.approval.resolved":
          return settled(frame.payload);
        default:
          return;
      }
    };
    socket.onclose = () => {
      if (gateway === socket) gateway = undefined;
      for (const [id, resolve] of pending) {
        pending.delete(id);
        resolve(null);
      }
      if (!stopped && islandUp) void sleep(3000).then(open);
    };
    socket.onerror = () => {};
  };

  // Replies the person types in the island, for one of this gateway's sessions.
  const listen = async () => {
    let fresh = false;
    while (!stopped) {
      if (fresh) {
        for (const session of known.keys()) post(session, { kind: "created" });
        for (const [id, { kind, payload }] of asking) {
          if (payload.expiresAtMs && payload.expiresAtMs < Date.now()) asking.delete(id);
          else void approval(kind, payload);
        }
      }
      const answer = await send({ kind: "listen" }, true, undefined, () => {
        islandUp = true;
        open();
      });
      if (stopped) return;
      fresh = !answer;
      if (!answer) {
        islandUp = false;
        if (gateway) gateway.close();
      }
      const prompt = answer && answer.prompt;
      if (prompt && prompt.session && prompt.text) {
        await request("chat.send", {
          sessionKey: prompt.session,
          message: String(prompt.text),
          idempotencyKey: "openbar-" + randomUUID(),
        });
        continue;
      }
      await sleep(answer ? 1000 : 5000);
    }
  };

  // --- The gateway's hooks ---------------------------------------------------

  api.on("before_agent_run", (event, ctx) => {
    const session = note(ctx);
    if (!session) return;
    if (ctx.modelId) post(session, { kind: "model", model: ctx.modelId });
    post(session, { kind: "status", status: "busy" });
    if (typeof event.prompt === "string" && event.prompt) post(session, { kind: "prompt", text: clip(event.prompt) });
  });
  // The last line the island asks a finished turn for (#658), when it wants one: only of a
  // prompt a person typed in OpenClaw's terminal or Control UI, never of a chat app's, whose
  // reply goes there, nor of a scheduled run's. The prompt waits for it a second at most.
  api.on("before_prompt_build", async (event, ctx) => {
    const session = note(ctx);
    const state = session && known.get(session);
    if (!state || state.channel || (ctx.trigger && ctx.trigger !== "user")) return undefined;
    const asked = { kind: "line", session, directory: state.directory, args: ["openclaw"] };
    const text = clip(event.currentUserMessage || event.prompt);
    const answer = await Promise.race([send({ ...asked, text }, true), sleep(1000)]);
    return answer && typeof answer.line === "string" && answer.line ? { appendContext: answer.line } : undefined;
  });
  api.on("model_call_started", (event, ctx) => {
    const session = note(ctx);
    if (session && event.model) post(session, { kind: "model", model: event.model });
  });
  api.on("before_tool_call", (event, ctx) => {
    const session = note(ctx);
    if (!session) return;
    post(session, {
      kind: "tool",
      call: event.toolCallId,
      tool: event.toolName,
      status: "running",
      input: summarize(event.params),
    });
  });
  api.on("after_tool_call", (event, ctx) => {
    const session = note(ctx);
    if (!session) return;
    const details = event.result && event.result.details;
    const failed = Boolean(event.error) || (details && details.status === "error");
    post(session, {
      kind: "tool",
      call: event.toolCallId,
      tool: event.toolName,
      status: failed ? "error" : "completed",
    });
  });
  api.on("agent_end", (event, ctx) => {
    const session = note(ctx);
    if (!session) return;
    const text = lastReply(event.messages);
    if (text) post(session, { kind: "reply", text });
    post(session, event.success === false ? { kind: "error" } : { kind: "status", status: "idle" });
  });
  api.on("session_end", (_event, ctx) => {
    const session = ctx && ctx.sessionKey;
    if (!session || !known.has(session)) return;
    post(session, { kind: "deleted" });
    known.delete(session);
  });
  api.on("gateway_start", (_event, ctx) => {
    if (ctx && ctx.config) config = ctx.config;
    begin();
  });
  api.on("gateway_stop", () => stop());

  // The gateway runs this once it is up; a plugin loaded later starts at once.
  let begun = false;
  const begin = () => {
    if (begun || stopped) return;
    begun = true;
    void listen();
  };

  const stop = () => {
    if (stopped) return;
    stopped = true;
    for (const session of known.keys()) post(session, { kind: "deleted" });
    known.clear();
    for (const socket of waiting.values()) socket.destroy();
    waiting.clear();
    if (gateway) gateway.close();
  };

  return { begin, stop };
}

export default {
  id: "__OPENBAR_ID__",
  name: "Openbar",
  description: "Shows OpenClaw's sessions in Openbar's Dynamic Island.",
  register(api) {
    // Only the gateway runs sessions; the CLI loads plugins too, to list them.
    const argv = process.argv;
    if (process.title !== "openclaw-gateway" && !(argv.includes("gateway") && argv.includes("run"))) return;
    const previous = globalThis[INSTANCE];
    if (previous) previous.stop();
    const instance = start(api);
    globalThis[INSTANCE] = instance;
    // Loaded into a gateway that is already up: gateway_start came before this plugin.
    setTimeout(() => {
      if (globalThis[INSTANCE] === instance) instance.begin();
    }, 1000).unref();
  },
};
"""#
}
