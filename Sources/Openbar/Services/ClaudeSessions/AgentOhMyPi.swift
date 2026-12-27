// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Oh My Pi (`omp`, #323), a fork of Pi by can1357. Its extensions load from
/// its own folder (`~/.omp/agent/extensions`), not Pi's, and its events are
/// its own, so the island puts an extension of its own there, which every
/// session loads when Oh My Pi starts. The extension runs inside Oh My Pi:
/// it tells the island what the session does, hands Oh My Pi's approvals,
/// plan reviews and questions to the island while Oh My Pi shows its own
/// dialog, gives Oh My Pi whichever answer comes first, and hands replies
/// typed in the island to the session. A question is answered as a message
/// from the person, which closes Oh My Pi's form; a form the island can't
/// show whole, a safety check or a restricted folder is answered in Oh My
/// Pi. The extension's code is the same file as
/// `windows/src-tauri/src/sessions/ohmypi-extension.js`; a Rust test keeps
/// them alike.
enum AgentOhMyPi {
    /// Oh My Pi's agent folder: `.omp/agent` in the home folder, or the
    /// folder `PI_CONFIG_DIR` names in its place (`HOME`, or `USERPROFILE`
    /// on Windows).
    static func folder(home: URL, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let name = environment["PI_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? ".omp"
        return home.appending(path: name).appending(path: "agent")
    }

    /// The island's extension in Oh My Pi's extensions folder, named after
    /// the app so the Developer build and the release each have their own.
    static func extensionFile(home: URL, bundle: String,
                              environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        folder(home: home, environment: environment).appending(path: "extensions/\(AgentHookInstaller.ownName(bundle)).js")
    }

    /// The extension, with the socket written in.
    static func file(socket: String, bundle: String) -> Data {
        Data(AgentHookInstaller.opencodeSource(source, socket: socket, bundle: bundle).utf8)
    }

    /// What the extension hands Oh My Pi for the person's decision: once,
    /// always (Oh My Pi's "for this session") or reject for an approval,
    /// once or reject for a plan, the picked labels by each question's text
    /// for a question, or reject to skip it.
    static func reply(_ decision: ClaudeHookMessage.Decision, questions: [ClaudeQuestion] = []) -> Data? {
        if case .answer = decision { return AgentDeepSeek.reply(decision, questions: questions) }
        return AgentHookMessage.opencodeReply(decision)
    }

    static let source = #"""
// Openbar Dynamic Island: shows Oh My Pi's sessions in the island's Sessions list.
// Installed and removed from the island's settings. __OPENBAR_MARKER__
//
// Oh My Pi loads it from its extensions folder (~/.omp/agent/extensions) when
// it starts. It tells the island what the session does, hands Oh My Pi's
// approvals, plan reviews and questions to the island while Oh My Pi shows
// its own dialog, and gives Oh My Pi whichever answer comes first; replies
// typed in the island go to the session. When the island is not running it
// connects to nothing and tries again a few seconds later, and it never keeps
// Oh My Pi from quitting.
import { connect } from "node:net";

const SOCKET = "__OPENBAR_SOCKET__";
const LIMIT = 4000;
// How much of a file a request to write it carries, for its diff.
const CONTENT = 20000;
const INSTANCE = Symbol.for("openbar.ohmypi:" + SOCKET);
// What the model hears when the person skips a question or turns a plan down on the island.
const SKIPPED = "The user skipped the question from the Dynamic Island without answering.";
const REFINE = "The user did not approve the plan from the Dynamic Island. Stay in plan mode and ask what to change.";

const clip = (text, limit = LIMIT) => (typeof text === "string" ? text.slice(0, limit) : undefined);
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
  for (const key of ["command", "path", "file_path", "pattern", "url", "query", "description", "assignment"]) {
    if (typeof input[key] === "string") out[key] = input[key].slice(0, 400);
  }
  return out;
}

// The text inside an HTML fragment, its tags and entities read.
function plain(html) {
  return String(html || "")
    .replace(/<[^>]*>/g, " ")
    .replace(/&nbsp;/g, " ")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&amp;/g, "&")
    .replace(/\s+/g, " ")
    .trim();
}

const attribute = (tag, name) => {
  const found = new RegExp("\\b" + name + "\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", "i").exec(tag);
  return found ? (found[2] ?? found[3] ?? found[4] ?? "") : undefined;
};

// The questions of an `ask` form: each fieldset of radio buttons or check
// boxes, its legend the question and its labels the options. Undefined for a
// form the island can't show whole (a text field, a select, a card deck).
function questionsOf(html) {
  if (typeof html !== "string" || !html) return undefined;
  if (/<(textarea|select)\b/i.test(html)) return undefined;
  const fieldsets = html.match(/<fieldset\b[\s\S]*?<\/fieldset>/gi) || [];
  if (!fieldsets.length) return undefined;
  const questions = [];
  for (const fieldset of fieldsets) {
    const legend = /<legend\b[^>]*>([\s\S]*?)<\/legend>/i.exec(fieldset);
    const question = legend ? plain(legend[1]) : "";
    if (!question) return undefined;
    const options = [];
    let multiSelect = false;
    let name;
    const labels = fieldset.match(/<label\b[\s\S]*?<\/label>/gi) || [];
    for (const label of labels) {
      const input = /<input\b[^>]*>/i.exec(label);
      if (!input) return undefined;
      const type = (attribute(input[0], "type") || "").toLowerCase();
      if (type !== "radio" && type !== "checkbox") return undefined;
      if (type === "checkbox") multiSelect = true;
      name = name || attribute(input[0], "name");
      const text = plain(label);
      const value = attribute(input[0], "value");
      const shown = text || value;
      if (!shown) return undefined;
      options.push({ label: shown });
    }
    // Inputs outside a label carry no text the island could show.
    const inputs = (fieldset.match(/<input\b[^>]*>/gi) || []).length;
    if (!options.length || inputs !== options.length) return undefined;
    questions.push({ question, options, multiSelect, name });
  }
  // A field outside every fieldset would be left unanswered.
  const outside = html.replace(/<fieldset\b[\s\S]*?<\/fieldset>/gi, "");
  if (/<input\b/i.test(outside)) return undefined;
  return questions;
}

export default function openbarIsland(pi) {
  const pid = process.pid;
  // Oh My Pi runs this for every subagent too; only the session the person
  // works in is shown, by the instance that saw it start.
  let main = false;
  // The session this Oh My Pi runs: what the island last heard of it.
  let state;
  let context;
  let stopped = false;
  let listening = false;
  let messages = 0;
  let lastStop;
  // The island's connections waiting on a person's answer, by request.
  const waiting = new Map();
  // Requests the island shows as a wait answered in Oh My Pi, by tool call or review.
  const shown = new Map();
  // The tools called, by id, for what they were given.
  const calls = new Map();
  // The questions an `ask` call shows the island, by tool call, and the
  // calls the island answered, whose form Oh My Pi closes as interrupted.
  const asks = new Map();
  const answered = new Set();

  // One event on its own connection. One that waits gets the island's answer back;
  // `sent` is told once its event is on the way.
  const send = (event, wait, key, sent) =>
    new Promise((resolve) => {
      let reply = "";
      let done = false;
      let socket;
      const finish = (value) => {
        if (done) return;
        done = true;
        if (key && waiting.get(key) === socket) waiting.delete(key);
        if (sent) sent();
        resolve(value);
      };
      try {
        socket = connect(SOCKET);
      } catch {
        return finish(null);
      }
      if (key) waiting.set(key, socket);
      // Oh My Pi quits when it is told, whether or not the island answered.
      socket.unref();
      socket.on("error", () => finish(null));
      socket.on("connect", () => {
        const data = JSON.stringify({ openbar: "ohmypi", pid, event: { at: Date.now(), ...event } });
        // A Windows pipe closes as a whole on end(), so one that waits for an answer only writes.
        if (wait) socket.write(data, () => sent && setTimeout(sent, 50));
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

  // Events go one after another, each once the island took the one before:
  // on connections of their own they could reach it in any order, and a
  // turn's end read after the plan review that follows it would clear its card.
  let tail = Promise.resolve();
  const enqueue = (step) => {
    const run = tail.then(step, step);
    tail = run.catch(() => {});
    return run;
  };
  const post = (event) => {
    if (!state || stopped) return;
    const full = { session: state.id, directory: state.directory, ...event };
    void enqueue(() => send(full, false));
  };

  // The last line the island asks a finished turn for (#658), when it wants one and a person
  // sits here, which it tells by these arguments. The prompt waits for it a second at most.
  const lastLine = async (text) => {
    if (!state || stopped) return undefined;
    const event = { kind: "line", session: state.id, directory: state.directory, text: clip(text) };
    const answer = await Promise.race([
      send({ ...event, args: process.argv }, true),
      new Promise((resolve) => setTimeout(resolve, 1000)),
    ]);
    return answer && typeof answer.line === "string" && answer.line ? answer.line : undefined;
  };

  const isMain = (ctx) => {
    try {
      return !ctx || !ctx.agent || ctx.agent.kind === "main";
    } catch {
      return true;
    }
  };

  const sessionOf = (ctx) => {
    try {
      const manager = ctx && ctx.sessionManager;
      const id = manager && manager.getSessionId && manager.getSessionId();
      return typeof id === "string" && id ? id : undefined;
    } catch {
      return undefined;
    }
  };

  const titleOf = (ctx) => {
    try {
      const manager = ctx && ctx.sessionManager;
      const name = manager && manager.getSessionName && manager.getSessionName();
      return typeof name === "string" && name.trim() ? clip(name.trim()) : undefined;
    } catch {
      return undefined;
    }
  };

  const modelOf = (ctx) => {
    try {
      const model = ctx && ctx.model;
      return model && typeof model.id === "string" && model.id ? model.id : undefined;
    } catch {
      return undefined;
    }
  };

  const idle = () => {
    try {
      return !context || context.isIdle() !== false;
    } catch {
      return true;
    }
  };

  // What the island needs to list the session, told again whenever it is reached anew.
  const announce = () => {
    if (!state) return;
    post({ kind: "created" });
    if (state.model) post({ kind: "model", model: state.model });
    if (state.title) post({ kind: "title", title: state.title });
    if (!idle()) post({ kind: "status", status: "busy" });
  };

  // The title and model Oh My Pi gives the session as it goes.
  const notice = (ctx) => {
    if (!state || !ctx) return;
    const title = titleOf(ctx);
    if (title && title !== state.title) {
      state.title = title;
      post({ kind: "title", title });
    }
    const model = modelOf(ctx);
    if (model && model !== state.model) {
      state.model = model;
      post({ kind: "model", model });
    }
  };

  // The cards for requests Oh My Pi no longer waits on go.
  // Requests Oh My Pi stopped waiting on before their hold reached the island.
  const gone = new Set();
  const withdraw = (key) => {
    const socket = waiting.get(key);
    if (socket) {
      waiting.delete(key);
      socket.destroy();
    } else {
      gone.add(key);
      if (gone.size > 100) gone.delete(gone.values().next().value);
    }
    post({ kind: "permissionReplied", id: key });
  };
  const withdrawAll = () => {
    for (const key of [...waiting.keys()]) if (key !== "listen") withdraw(key);
    for (const key of shown.values()) post({ kind: "permissionReplied", id: key });
    shown.clear();
    asks.clear();
    answered.clear();
  };

  const begin = (ctx) => {
    const id = sessionOf(ctx);
    if (!id || stopped) return;
    context = ctx;
    if (state && state.id === id) return notice(ctx);
    if (state) {
      withdrawAll();
      post({ kind: "deleted" });
    }
    let directory = process.cwd();
    try {
      if (typeof ctx.cwd === "string" && ctx.cwd) directory = ctx.cwd;
    } catch {}
    state = { id, directory, title: titleOf(ctx), model: modelOf(ctx) };
    announce();
  };

  // A request held for the island's answer: the answer, or null when the
  // island isn't there or let it go. Oh My Pi's own dialog stays open meanwhile.
  const hold = (event) => {
    if (!state || stopped) return Promise.resolve(null);
    const full = { session: state.id, directory: state.directory, ...event };
    return new Promise((resolve) => {
      void enqueue(
        () =>
          new Promise((sent) => {
            if (stopped || gone.delete(event.id)) {
              sent();
              return resolve(null);
            }
            void send(full, true, event.id, sent).then((answer) => resolve(stopped ? null : answer));
          }),
      );
    });
  };

  // --- Approvals ---------------------------------------------------------------

  const permission = (event) => {
    const id = event.approvalId;
    const call = calls.get(event.toolCallId);
    const input = call && call.input && typeof call.input === "object" ? call.input : {};
    const tool = String(event.toolName || "tool");
    const prompt = event.prompt || {};
    // "Approve <tool> for this session" is Oh My Pi's own second choice.
    const always = typeof prompt.session === "string" && prompt.session ? [prompt.session] : [];
    const command = typeof input.command === "string" ? input.command : "";
    if (tool === "bash" && command) {
      return {
        kind: "permission",
        id,
        permission: tool,
        permissionContentComplete: true,
        patterns: [],
        metadata: { command, commandComplete: true, commandLength: scalars(command), reason: event.reason },
        always,
      };
    }
    // The dialog's own lines, but for the first, which names the tool.
    const full = typeof prompt.full === "string" ? prompt.full : "";
    const lines = full.split("\n");
    if (/^Allow tool:/.test(lines[0] || "")) lines.shift();
    const detail = lines.join("\n").trim() || tool;
    const out = {
      kind: "permission",
      id,
      permission: tool,
      permissionContentComplete: true,
      permissionDetailLength: scalars(detail),
      patterns: [detail],
      metadata: {},
      always,
    };
    const path =
      typeof input.path === "string" ? input.path : typeof input.file_path === "string" ? input.file_path : undefined;
    if (tool === "write" && path && typeof input.content === "string") {
      // The file and what it gets, under Claude Code's names, for the card's diff.
      out.input = { file_path: path, content: clip(input.content, CONTENT) };
    }
    return out;
  };

  pi.on("tool_approval_requested", (event, ctx) => {
    if (!main || !state || !isMain(ctx) || !event || !event.approvalId) return;
    context = ctx;
    const id = event.approvalId;
    if (!event.answerable) {
      // A safety check or a restricted folder: Oh My Pi asks it itself.
      shown.set("approval:" + id, id);
      post({ kind: "question", id });
      return;
    }
    // Oh My Pi opens its dialog once this handler returns: the island's answer comes later.
    void hold(permission(event)).then((answer) => {
      if (!answer || stopped) return;
      const reply = answer.reply;
      const choice =
        reply === "always" && event.prompt && event.prompt.session
          ? "session"
          : reply === "reject"
            ? "deny"
            : reply
              ? "once"
              : undefined;
      if (!choice) return;
      try {
        context.resolveToolApproval(id, choice);
      } catch {}
    });
  });

  pi.on("tool_approval_resolved", (event) => {
    if (!event || !event.approvalId) return;
    const key = "approval:" + event.approvalId;
    if (shown.delete(key)) post({ kind: "permissionReplied", id: event.approvalId });
    if (waiting.has(event.approvalId)) withdraw(event.approvalId);
  });

  // --- Plans -----------------------------------------------------------------------

  pi.on("plan_review_requested", (event, ctx) => {
    if (!main || !state || !event || !event.reviewId) return;
    context = ctx;
    const id = event.reviewId;
    const plan = typeof event.planContent === "string" ? event.planContent : "";
    void hold({
      kind: "permission",
      id,
      permission: "plan",
      permissionContentComplete: plan.length <= CONTENT,
      permissionDetailLength: scalars(plan.slice(0, CONTENT)),
      patterns: [plan.slice(0, CONTENT)],
      metadata: {},
      always: [],
    }).then((answer) => {
      if (!answer || stopped) return;
      try {
        if (answer.reply === "reject") context.resolvePlanReview(id, "refine", { feedback: REFINE });
        else if (answer.reply) context.resolvePlanReview(id, "execute");
      } catch {}
    });
  });

  pi.on("plan_review_resolved", (event) => {
    if (event && event.reviewId && waiting.has(event.reviewId)) withdraw(event.reviewId);
  });

  // --- Questions ---------------------------------------------------------------------

  const question = (call, input) => {
    const questions = questionsOf(input && input.html);
    const id = "omp-" + call;
    if (!questions) {
      // A form the island can't show: a wait answered in Oh My Pi.
      shown.set("ask:" + call, id);
      post({ kind: "question", id });
      return;
    }
    asks.set(call, id);
    void hold({
      kind: "ask",
      id,
      questions: questions.map((q) => ({ question: q.question, options: q.options, multiSelect: q.multiSelect })),
    }).then((answer) => {
      if (!answer || stopped || asks.get(call) !== id) return;
      let text;
      if (answer.reply === "reject") text = SKIPPED;
      else if (answer.answers && typeof answer.answers === "object") {
        const lines = questions
          .map((q) => {
            const picked = Array.isArray(answer.answers[q.question])
              ? answer.answers[q.question].map(String).filter(Boolean)
              : [];
            return picked.length ? `${q.question} → ${picked.join(", ")}` : undefined;
          })
          .filter(Boolean);
        if (lines.length) text = lines.join("\n");
      }
      if (!text) return;
      asks.delete(call);
      answered.add(call);
      // A message from the person closes Oh My Pi's form, and the model reads it as their answer.
      try {
        pi.sendUserMessage(text, { deliverAs: "steer" });
      } catch {}
    });
  };

  // --- What the session does -----------------------------------------------------------

  pi.on("session_start", (_event, ctx) => {
    if (!isMain(ctx) || stopped) return;
    if (!main) {
      main = true;
      const previous = globalThis[INSTANCE];
      if (previous && previous !== instance) previous.stop(false);
      globalThis[INSTANCE] = instance;
    }
    begin(ctx);
    if (!listening) {
      listening = true;
      void listen();
    }
  });
  pi.on("session_switch", (_event, ctx) => {
    if (main && isMain(ctx)) begin(ctx);
  });
  pi.on("session_shutdown", (_event, ctx) => {
    if (main && isMain(ctx)) stop(true);
  });
  pi.on("input", (event, ctx) => {
    if (!main || !state || !isMain(ctx)) return;
    const text = event && typeof event.text === "string" ? event.text.trim() : "";
    // The person's own words; slash commands are Oh My Pi's, not a prompt.
    if (text && !text.startsWith("/")) post({ kind: "prompt", text: clip(text) });
  });
  pi.on("before_agent_start", async (event, ctx) => {
    if (!main || !state || !isMain(ctx) || ctx.hasUI === false || (event && event.reason === "revive"))
      return undefined;
    const line = await lastLine(event && event.prompt);
    return line ? { message: { customType: "openbar", content: line, display: false } } : undefined;
  });
  pi.on("agent_start", (_event, ctx) => {
    if (!main || !state || !isMain(ctx)) return;
    context = ctx;
    lastStop = undefined;
    notice(ctx);
    post({ kind: "status", status: "busy" });
  });
  pi.on("agent_end", (_event, ctx) => {
    if (!main || !state || !isMain(ctx)) return;
    context = ctx;
    notice(ctx);
    post(lastStop === "error" ? { kind: "error" } : { kind: "status", status: "idle" });
  });
  pi.on("tool_execution_start", (event, ctx) => {
    if (!main || !state || !isMain(ctx) || !event || event.parentToolCallId) return;
    context = ctx;
    calls.set(event.toolCallId, { tool: event.toolName, input: event.args });
    if (calls.size > 100) calls.delete(calls.keys().next().value);
    post({
      kind: "tool",
      call: event.toolCallId,
      tool: event.toolName,
      status: "running",
      input: summarize(event.args),
    });
    if (event.toolName === "ask") question(event.toolCallId, event.args);
  });
  pi.on("tool_execution_end", (event, ctx) => {
    if (!main || !state || !isMain(ctx) || !event || event.parentToolCallId) return;
    context = ctx;
    calls.delete(event.toolCallId);
    // A question answered, skipped or closed in Oh My Pi: the island's card goes.
    const asked = asks.get(event.toolCallId);
    if (asked) {
      asks.delete(event.toolCallId);
      withdraw(asked);
    }
    const form = shown.get("ask:" + event.toolCallId);
    if (form) {
      shown.delete("ask:" + event.toolCallId);
      post({ kind: "permissionReplied", id: form });
    }
    const failed = event.isError && !answered.delete(event.toolCallId);
    post({ kind: "tool", call: event.toolCallId, tool: event.toolName, status: failed ? "error" : "completed" });
  });
  pi.on("message_end", (event, ctx) => {
    if (!main || !state || !isMain(ctx)) return;
    context = ctx;
    const message = event && event.message;
    if (!message || message.role !== "assistant") return;
    lastStop = message.stopReason;
    const usage = message.usage;
    messages += 1;
    post({
      kind: "message",
      id: `${state.id}:${messages}:${message.timestamp || Date.now()}`,
      model: message.model,
      cost: usage && usage.cost ? usage.cost.total : 0,
      tokens: usage
        ? {
            input: usage.input,
            output: (usage.output || 0) - (usage.reasoning || 0),
            reasoning: usage.reasoning || 0,
            cache: { read: usage.cacheRead, write: usage.cacheWrite },
          }
        : undefined,
    });
    const text = Array.isArray(message.content)
      ? message.content
          .filter((part) => part && part.type === "text" && typeof part.text === "string")
          .map((part) => part.text)
          .join("\n")
          .trim()
      : "";
    if (text) post({ kind: "reply", text: clipReply(text) });
  });

  // --- Replies the person types in the island -------------------------------------------

  const listen = async () => {
    let fresh = false;
    while (!stopped) {
      if (fresh) announce();
      const answer = await send({ kind: "listen" }, true, "listen");
      if (stopped) return;
      fresh = !answer;
      const prompt = answer && answer.prompt;
      if (state && prompt && prompt.session === state.id && prompt.text) {
        const text = String(prompt.text);
        post({ kind: "prompt", text: clip(text) });
        try {
          pi.sendUserMessage(text, idle() ? undefined : { deliverAs: "followUp" });
        } catch {}
        continue;
      }
      await sleep(answer ? 1000 : 5000);
    }
  };

  const stop = (leaving) => {
    if (stopped) return;
    if (leaving) {
      withdrawAll();
      post({ kind: "deleted" });
    }
    stopped = true;
    for (const socket of waiting.values()) socket.destroy();
    waiting.clear();
    if (globalThis[INSTANCE] === instance) delete globalThis[INSTANCE];
  };
  const instance = { stop };
}
"""#
}
