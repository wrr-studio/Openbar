// Openbar Dynamic Island: shows DeepSeek Harness's sessions in the island's Sessions list.
// Installed and removed from the island's settings. __OPENBAR_MARKER__
//
// DeepSeek Harness loads it in every profile (dsh web, the Desktop app,
// headless, acp) from the row the island adds to $DSH_HOME/cordis.patch.yml.
// It tells the island what each session does, lets the island answer its
// approvals and questions, racing the Web UI's own card, and hands replies
// typed in the island to the session.
import { connect } from "node:net";
import { randomUUID } from "node:crypto";

const SOCKET = "__OPENBAR_SOCKET__";
const LIMIT = 4000;
const INSTANCE = Symbol.for("openbar.deepseek:" + SOCKET);

export const name = "openbar-island";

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

// The text parts of a message's content.
function said(content) {
  if (typeof content === "string") return content;
  if (!Array.isArray(content)) return "";
  return content
    .filter((part) => part && part.type === "text" && typeof part.text === "string")
    .map((part) => part.text)
    .join("\n");
}

// What a tool works on, without the whole of what it was given.
function summarize(input) {
  if (!input || typeof input !== "object") return undefined;
  const out = {};
  for (const key of ["command", "path", "file_path", "filePath", "pattern", "url", "query", "description"]) {
    if (typeof input[key] === "string") out[key] = input[key].slice(0, 400);
  }
  return out;
}

function parse(text) {
  if (text && typeof text === "object") return text;
  try {
    return JSON.parse(text);
  } catch {
    return undefined;
  }
}

export function apply(ctx) {
  const previous = globalThis[INSTANCE];
  if (previous) previous.stop();
  const pid = process.pid;
  // The sessions this dsh runs, by id: what the island last heard of each.
  const sessions = new Map();
  // The island's connections waiting on a person's answer, by request.
  const waiting = new Map();
  let stopped = false;

  // One event on its own connection. One that waits gets the island's answer back.
  const send = (event, wait, key) =>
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
      // dsh stops when it is told, whether or not the island answered.
      socket.unref();
      socket.on("error", () => finish(null));
      socket.on("connect", () => {
        const data = JSON.stringify({ openbar: "deepseek", pid, event: { at: Date.now(), ...event } });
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

  const post = (state, event) => {
    if (!state || stopped) return;
    void send({ session: state.id, directory: state.directory, ...event }, false);
  };

  // Where the person sees this dsh's sessions: the Web UI's page, the Desktop
  // app, or the profile that runs them in a terminal (headless, acp, sdk).
  const client = () => {
    let profile;
    try {
      profile = ctx.get("profileContext");
    } catch {}
    const name = profile && typeof profile.name === "string" ? profile.name : undefined;
    if (name === "desktop") return "desktop";
    let web;
    try {
      web = ctx.get("webServer");
    } catch {}
    const port = web && web.listenedPort;
    if (port) {
      let host = (web.config && web.config.host) || "127.0.0.1";
      if (host === "0.0.0.0" || host === "::") host = "127.0.0.1";
      if (host.includes(":")) host = `[${host}]`;
      return `web ${web.tlsConfig ? "https" : "http"}://${host}:${port}/`;
    }
    return name || "cli";
  };

  // A session the island hears of for the first time: ordinary top-level
  // ones only, never a subagent's or a side conversation.
  const track = (agent) => {
    const session = agent && agent.session;
    const id = session && session.id;
    if (typeof id !== "string" || !id) return undefined;
    let state = sessions.get(id);
    if (state) {
      state.agent = agent;
      return state;
    }
    const header = session.header || {};
    if (header.origin === "subagent" || header.origin === "side") return undefined;
    state = {
      id,
      agent,
      directory: typeof header.cwd === "string" && header.cwd ? header.cwd : process.cwd(),
      busy: false,
      tools: new Map(),
      text: undefined,
    };
    sessions.set(id, state);
    if (sessions.size > 200) sessions.delete(sessions.keys().next().value);
    post(state, { kind: "created" });
    post(state, { kind: "client", client: client() });
    return state;
  };

  const known = (session) => (session && typeof session.id === "string" ? sessions.get(session.id) : undefined);

  // What the island needs to list these sessions, told again whenever it is reached anew.
  const announce = () => {
    for (const state of sessions.values()) {
      post(state, { kind: "created" });
      post(state, { kind: "client", client: client() });
      if (state.title) post(state, { kind: "title", title: state.title });
      if (state.model) post(state, { kind: "model", model: state.model });
      if (state.busy) post(state, { kind: "status", status: "busy" });
    }
  };

  const forget = (state) => {
    if (!state || !sessions.has(state.id)) return;
    sessions.delete(state.id);
    post(state, { kind: "deleted" });
  };

  // --- Answers: approvals and questions ------------------------------------

  // Races the island against the rest of dsh's answerers (the Web UI's card):
  // whichever answers first decides, and the other is withdrawn. Where no
  // other answerer is there (headless), dsh's own reply is "unavailable" at
  // once, and the island's answer is waited for.
  const race = async (req, next, event, accept, unavailable) => {
    const state = known(req.agent && req.agent.session) || track(req.agent);
    if (!state || stopped) return next();
    const key = event.id;
    const ours = new AbortController();
    const original = req.signal;
    try {
      req.signal = original ? AbortSignal.any([original, ours.signal]) : ours.signal;
    } catch {}
    const withdraw = () => {
      const socket = waiting.get(key);
      waiting.delete(key);
      if (socket) socket.destroy();
    };
    if (original) original.addEventListener("abort", withdraw, { once: true });
    const island = send({ session: state.id, directory: state.directory, ...event }, true, key).then((answer) => ({
      island: true,
      answer,
    }));
    const rest = Promise.resolve()
      .then(next)
      .then(
        (outcome) => ({ outcome }),
        (error) => ({ error }),
      );
    try {
      let first = await Promise.race([island, rest]);
      if (!first.island && (first.error || unavailable(first.outcome))) {
        // Nobody else can answer: the island's answer is the one, if it's there.
        const second = await island;
        const value = accept(second.answer);
        if (value !== undefined) return value;
        if (first.error) throw first.error;
        return first.outcome;
      }
      if (first.island) {
        const value = accept(first.answer);
        if (value !== undefined) {
          ours.abort();
          void rest.catch(() => {});
          return value;
        }
        // The island isn't running, or let the request go: dsh's own answerers decide.
        first = await rest;
        if (first.error) throw first.error;
        return first.outcome;
      }
      // Answered in the Web UI or by another answerer: the island's card goes.
      withdraw();
      post(state, { kind: "permissionReplied", id: key });
      if (first.error) throw first.error;
      return first.outcome;
    } finally {
      if (original) original.removeEventListener("abort", withdraw);
      withdraw();
    }
  };

  ctx.on(
    "approval/request",
    (req, next) => {
      const state = known(req.agent && req.agent.session);
      const call = state && req.callId ? state.tools.get(req.callId) : undefined;
      const tool = (call && call.name) || req.toolName || "tool";
      const input = (call && call.input) || {};
      const reason = typeof req.reason === "string" ? req.reason : "";
      const command = typeof input.command === "string" ? input.command : "";
      const id = "dsh-" + randomUUID();
      const event = command
        ? {
            kind: "permission",
            id,
            permission: tool,
            permissionContentComplete: true,
            patterns: [],
            metadata: { command, commandComplete: true, commandLength: scalars(command), reason },
            always: [],
          }
        : {
            kind: "permission",
            id,
            permission: tool,
            permissionContentComplete: true,
            permissionDetailLength: scalars(reason),
            patterns: [reason],
            metadata: {},
            always: [],
          };
      return race(
        req,
        next,
        event,
        (answer) => {
          const reply = answer && answer.reply;
          return reply === "once" || reply === "always" ? "allowed-once" : reply === "reject" ? "rejected" : undefined;
        },
        (outcome) => outcome === "unavailable",
      );
    },
    { prepend: true },
  );

  ctx.on(
    "user-questions/request",
    (req, next) => {
      const questions = Array.isArray(req.questions) ? req.questions : [];
      if (!questions.length) return next();
      const id = "dsh-" + randomUUID();
      const event = {
        kind: "ask",
        id,
        questions: questions.map((q) => ({
          question: String(q.question || ""),
          header: typeof q.header === "string" ? q.header : undefined,
          options: Array.isArray(q.options)
            ? q.options.map((o) => ({ label: String(o.label || ""), description: o.description }))
            : [],
          multiSelect: Boolean(q.multiSelect),
        })),
      };
      return race(
        req,
        next,
        event,
        (answer) => {
          if (answer && answer.reply === "reject")
            throw new Error("The person skipped the question from the Dynamic Island.");
          const given = answer && answer.answers;
          if (!given || typeof given !== "object") return undefined;
          return {
            answers: questions.map((q) => {
              const picked = Array.isArray(given[q.question]) ? given[q.question].map(String) : [];
              const labels = new Set((q.options || []).map((o) => o.label));
              const selected = picked.filter((p) => labels.has(p));
              const custom = picked.filter((p) => !labels.has(p)).join(", ");
              return custom ? { id: q.id, selected, custom } : { id: q.id, selected };
            }),
          };
        },
        () => false,
      );
    },
    { prepend: true },
  );

  // --- What the sessions do --------------------------------------------------

  ctx.on("agent/created", ({ agent }) => {
    track(agent);
  });
  ctx.on("agent/disposed", ({ agent }) => {
    forget(known(agent && agent.session));
  });
  ctx.on("agent/status", ({ agent, status }) => {
    const state = track(agent);
    if (!state) return;
    state.busy = status === "running";
    post(state, { kind: "status", status: state.busy ? "busy" : "idle" });
  });
  // The last line the island asks a finished turn for (#658), when it wants one and a person
  // sits here, which it tells by these arguments: put beside the person's words as they enter
  // the turn, which waits for it a second at most.
  ctx.on("agent/pre-step", async (payload, next) => {
    const decision = await next();
    const state = known(payload && payload.agent && payload.agent.session);
    if (!state || stopped || !decision || decision.kind !== "enter" || !Array.isArray(decision.messages))
      return decision;
    const typed = decision.messages.filter((m) => m && m.source && m.source.kind === "user").pop();
    if (!typed) return decision;
    const event = { kind: "line", session: state.id, directory: state.directory, text: clip(said(typed.content)) };
    const answer = await Promise.race([send({ ...event, args: process.argv }, true), sleep(1000)]);
    if (!answer || typeof answer.line !== "string" || !answer.line) return decision;
    const line = {
      id: "openbar-" + randomUUID(),
      role: "user",
      content: [{ type: "text", text: answer.line }],
      source: { kind: "openbar" },
    };
    return { ...decision, messages: [...decision.messages, line] };
  });
  ctx.on("session/event", (session, event) => {
    const state = known(session);
    if (!state || !event) return;
    const data = event.data || {};
    switch (event.type) {
      case "user/message": {
        // The person's own words; dsh's reminders and time notes come as other sources.
        if (!data.source || data.source.kind !== "user") return;
        const text = said(data.content).trim();
        state.text = undefined;
        if (text) post(state, { kind: "prompt", text: clip(text) });
        return;
      }
      case "assistant/message": {
        const text = said(data.message && data.message.content).trim();
        if (text) state.text = text;
        return;
      }
      case "tool/call": {
        const input = parse(data.arguments) || {};
        if (data.callId) {
          state.tools.set(data.callId, { name: data.name, input });
          if (state.tools.size > 100) state.tools.delete(state.tools.keys().next().value);
        }
        post(state, { kind: "tool", call: data.callId, tool: data.name, status: "running", input: summarize(input) });
        return;
      }
      case "tool/result": {
        const message = data.message || {};
        const call = message.toolCallId;
        const tool = call && state.tools.get(call);
        post(state, {
          kind: "tool",
          call,
          tool: tool ? tool.name : undefined,
          status: message.isError ? "error" : "completed",
        });
        return;
      }
      case "request/context":
        if (typeof data.model === "string" && data.model && data.model !== state.model) {
          state.model = data.model;
          post(state, { kind: "model", model: data.model });
        }
        return;
      case "session/title":
        if (typeof data.title === "string" && data.title.trim()) {
          state.title = clip(data.title.trim());
          post(state, { kind: "title", title: state.title });
        }
        return;
      case "turn/end": {
        if (state.text) post(state, { kind: "reply", text: clipReply(state.text) });
        state.text = undefined;
        if (data.reason && data.reason.kind === "error") post(state, { kind: "error" });
        return;
      }
      default:
        return;
    }
  });

  // --- Replies the person types in the island ---------------------------------

  const listen = async () => {
    let fresh = false;
    while (!stopped) {
      if (fresh) announce();
      const answer = await send({ kind: "listen" }, true, "listen");
      if (stopped) return;
      fresh = !answer;
      const prompt = answer && answer.prompt;
      const state = prompt && sessions.get(prompt.session);
      if (state && prompt.text && state.agent) {
        try {
          state.agent.followup({
            role: "user",
            id: randomUUID(),
            content: [{ type: "text", text: String(prompt.text) }],
            source: { kind: "user" },
          });
        } catch {}
        continue;
      }
      await sleep(answer ? 1000 : 5000);
    }
  };

  const stop = () => {
    if (stopped) return;
    for (const state of sessions.values()) post(state, { kind: "deleted" });
    stopped = true;
    sessions.clear();
    for (const socket of waiting.values()) socket.destroy();
    waiting.clear();
    if (globalThis[INSTANCE] === instance) delete globalThis[INSTANCE];
  };
  const instance = { stop };
  globalThis[INSTANCE] = instance;
  void listen();
  // Unloaded with dsh, or when the island's row leaves the patch: its rows go.
  ctx.effect(() => stop);
}
