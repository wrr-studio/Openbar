// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Command Code (`cmd`, `commandcode`, #324), by Langbase. Its shell hooks
/// hear only of tools, a turn's end and a session's start, and none of them
/// runs in plan mode, so the island puts a mod of its own in Command Code's
/// mods folder (`~/.commandcode/mods`), which every session loads when it
/// starts: its terminal UI, `cmd -p` and `cmd acp`. The mod runs inside
/// Command Code; it tells the island what the session does, holds its
/// approvals and questions until the island answers them, before Command
/// Code asks in its own dialog, and hands replies typed in the island to the
/// session. A plan's approval and Command Code's safety questions are only
/// ever answered in its dialog. The mod's code is the same file as
/// `windows/src-tauri/src/sessions/commandcode-mod.ts`; a Rust test keeps
/// them alike.
enum AgentCommandCode {
    /// Command Code's folder: `.commandcode` in the home folder, as it reads
    /// it on every system (`HOME`, or `USERPROFILE` on Windows).
    static func folder(home: URL) -> URL { home.appending(path: ".commandcode") }

    /// The island's mod in Command Code's personal mods folder, named after
    /// the app so the Developer build and the release each have their own.
    static func mod(home: URL, bundle: String) -> URL {
        folder(home: home).appending(path: "mods/\(AgentHookInstaller.ownName(bundle)).ts")
    }

    /// The mod, with the socket written in.
    static func file(socket: String, bundle: String) -> Data {
        Data(AgentHookInstaller.opencodeSource(source, socket: socket, bundle: bundle).utf8)
    }

    /// How long the island holds a request before it lets Command Code ask
    /// in its own dialog, as long as the island holds any other agent's.
    static let holdLimit = TimeInterval(ClaudeHookInstaller.permissionTimeout - 15)

    /// What the mod hands Command Code for the person's decision: once or
    /// reject for an approval (its "don't ask again" is its dialog's own),
    /// the picked labels by each question's text for a question, or reject
    /// to decline it.
    static func reply(_ decision: ClaudeHookMessage.Decision, questions: [ClaudeQuestion] = []) -> Data? {
        AgentDeepSeek.reply(decision, questions: questions)
    }

    static let source = #"""
// Openbar Dynamic Island: shows Command Code's sessions in the island's Sessions list.
// Installed and removed from the island's settings. __OPENBAR_MARKER__
//
// Command Code loads it from ~/.commandcode/mods at the start of each
// session, in its terminal UI, `cmd -p` and `cmd acp`. It tells the island
// what the session does, lets the island answer its approvals and questions
// before Command Code asks in its own dialog, and hands replies typed in the
// island to the session. When the island lets a request go, Command Code
// asks in its dialog as it always does.
import { connect } from "node:net";
import { randomUUID } from "node:crypto";

const SOCKET = "__OPENBAR_SOCKET__";
const LIMIT = 4000;
// How much of a file a request to write or edit it carries, for its diff.
const CONTENT = 20000;
const INSTANCE = Symbol.for("openbar.commandcode:" + SOCKET);
// The tools that ask the person in a dialog of their own, which the island
// shows as a wait answered in Command Code: a plan to approve, or plan mode to enter.
const PLANS = new Set(["exit_plan_mode", "plan_review", "enter_plan_mode"]);
// What Command Code's question tool hands the model after the person's answers.
const ANSWERED = "Continue with the user's answers in mind.";
const DECLINED = "User declined to answer questions";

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

// The text parts of a message's content.
function said(content) {
  if (typeof content === "string") return content;
  if (!Array.isArray(content)) return "";
  return content
    .filter((part) => part && part.type === "text" && typeof part.text === "string")
    .map((part) => part.text)
    .join("\n");
}

// A shell call's whole command line.
function commandOf(input) {
  if (!input || typeof input.command !== "string") return "";
  const args = Array.isArray(input.args) ? input.args.join(" ") : typeof input.args === "string" ? input.args : "";
  return args ? `${input.command} ${args}` : input.command;
}

// What a tool works on, without the whole of what it was given, under the
// names Claude Code gives the same arguments.
function summarize(input) {
  if (!input || typeof input !== "object") return undefined;
  const out = {};
  const command = commandOf(input);
  if (command) out.command = command.slice(0, 400);
  if (typeof input.absolute_path === "string") out.file_path = input.absolute_path.slice(0, 400);
  for (const key of ["file_path", "path", "pattern", "url", "query", "description", "directory"]) {
    if (typeof input[key] === "string") out[key] = input[key].slice(0, 400);
  }
  return out;
}

export default function openbarIsland(cmd) {
  const previous = globalThis[INSTANCE];
  if (previous) previous.stop(false);
  const pid = process.pid;
  // The session this Command Code runs: what the island last heard of it.
  let state;
  // The island's connections waiting on a person's answer, by request.
  const waiting = new Map();
  // Requests let go to Command Code's own dialog, cleared once it moves on:
  // a tool's approval until the tool runs or is refused, a question's or a
  // plan's until its call ends.
  const asked = new Set();
  const dialogs = new Map();
  const planned = new Set();
  // Held requests Command Code stopped waiting on, withdrawn from the island.
  const withdrawn = new Set();
  // The tools called, by id, for what they work on.
  const calls = new Map();
  let stopped = false;
  let listening = false;

  const directory = () => {
    try {
      const cwd = typeof cmd.cwd === "function" ? cmd.cwd() : cmd.cwd;
      if (typeof cwd === "string" && cwd) return cwd;
    } catch {}
    return process.cwd();
  };

  const modelOf = () => {
    try {
      const model = typeof cmd.getModel === "function" ? cmd.getModel() : undefined;
      if (typeof model === "string" && model) return model;
      if (model && typeof model.id === "string" && model.id) return model.id;
    } catch {}
    return undefined;
  };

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
      // Command Code quits when it is told, whether or not the island answered.
      socket.unref();
      socket.on("error", () => finish(null));
      socket.on("connect", () => {
        const data = JSON.stringify({ openbar: "commandcode", pid, event: { at: Date.now(), ...event } });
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

  const post = (event) => {
    if (!state || stopped) return;
    void send({ session: state.id, directory: state.directory, ...event }, false);
  };

  // The last line the island asks a finished turn for (#658), when it wants one and a person
  // sits here, which it tells by these arguments. A run's prompt waits for it a second at
  // most, and every round of the run gets the same words.
  let line = Promise.resolve(undefined);
  const lastLine = async (text) => {
    if (!state || stopped) return undefined;
    const event = { kind: "line", session: state.id, directory: state.directory, text: clip(text) };
    const answer = await Promise.race([send({ ...event, args: process.argv }, true), sleep(1000)]);
    return answer && typeof answer.line === "string" && answer.line ? answer.line : undefined;
  };

  // What the island needs to list the session, told again whenever it is reached anew.
  const announce = () => {
    if (!state) return;
    post({ kind: "created" });
    if (state.title) post({ kind: "title", title: state.title });
    if (state.model) post({ kind: "model", model: state.model });
    if (state.busy) post({ kind: "status", status: "busy" });
  };

  const begin = (id) => {
    if (typeof id !== "string" || !id || stopped) return;
    if (state && state.id === id) return;
    if (state) post({ kind: "deleted" });
    state = { id, directory: directory(), busy: false, text: undefined, title: undefined, model: modelOf() };
    announce();
  };

  const noteModel = () => {
    const model = modelOf();
    if (state && model && model !== state.model) {
      state.model = model;
      post({ kind: "model", model });
    }
  };

  // The island's cards for requests Command Code no longer waits on go.
  const settle = (ids) => {
    for (const id of ids) post({ kind: "permissionReplied", id });
  };
  const withdraw = () => {
    for (const [key, socket] of waiting) {
      if (key === "listen") continue;
      waiting.delete(key);
      withdrawn.add(key);
      socket.destroy();
      post({ kind: "permissionReplied", id: key });
    }
  };
  const settleAsked = () => {
    settle(asked);
    asked.clear();
  };
  const settleDialog = (call) => {
    const id = dialogs.get(call);
    if (!id) return;
    dialogs.delete(call);
    settle([id]);
  };

  // A request held for the island's answer; null when the island isn't
  // there or let it go.
  const hold = async (event) => {
    if (!state || stopped) return null;
    const id = event.id;
    const answer = await send({ session: state.id, directory: state.directory, ...event }, true, id);
    // Withdrawn because Command Code stopped waiting: nothing is left to ask.
    if (withdrawn.delete(id)) return undefined;
    return stopped ? null : answer;
  };

  // --- Answers: approvals ---------------------------------------------------

  const permission = (request) => {
    const tool = String(request.toolName || "tool");
    const input = request.input && typeof request.input === "object" ? request.input : {};
    const description = typeof request.description === "string" ? request.description : "";
    const id = "cc-" + randomUUID();
    const command = commandOf(input);
    if (command) {
      return {
        kind: "permission",
        id,
        permission: tool,
        permissionContentComplete: true,
        patterns: [],
        metadata: { command, commandComplete: true, commandLength: scalars(command), reason: description },
        always: [],
      };
    }
    const path = typeof input.file_path === "string" ? input.file_path : undefined;
    const detail = path || description || tool;
    const event = {
      kind: "permission",
      id,
      permission: tool,
      permissionContentComplete: true,
      permissionDetailLength: scalars(detail),
      patterns: [detail],
      metadata: {},
      always: [],
    };
    if (path) {
      // The file and the change, under Claude Code's names, for the card's diff.
      const change = { file_path: path };
      if (typeof input.content === "string") change.content = clip(input.content, CONTENT);
      if (typeof input.old_value === "string") change.old_string = clip(input.old_value, CONTENT);
      if (typeof input.new_value === "string") change.new_string = clip(input.new_value, CONTENT);
      if (input.replace_all === true) change.replace_all = true;
      event.input = change;
    }
    return event;
  };

  const onPermissionRequest = async (request) => {
    if (!state || stopped) return undefined;
    // Command Code asks its safety questions itself, whatever a mod says: a wait answered there.
    if (request.isSafetyPrompt) {
      const id = "cc-" + randomUUID();
      asked.add(id);
      post({ kind: "question", id });
      return undefined;
    }
    const event = permission(request);
    const answer = await hold(event);
    if (answer === undefined) return undefined;
    const reply = answer && answer.reply;
    if (reply === "once" || reply === "always") return "allow";
    if (reply === "reject") return "deny";
    // Let go: Command Code asks in its own dialog, which the island shows as a wait there.
    if (!stopped) asked.add(event.id);
    return undefined;
  };

  // --- Answers: questions and plans -------------------------------------------

  const question = async (call, input) => {
    const questions = Array.isArray(input && input.questions) ? input.questions : [];
    if (!questions.length) return undefined;
    const id = "cc-" + randomUUID();
    const answer = await hold({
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
    });
    if (answer === undefined) return undefined;
    if (answer && answer.reply === "reject") return { result: [{ type: "text", text: DECLINED }] };
    const given = answer && answer.answers;
    if (!given || typeof given !== "object") {
      // Let go: the question goes to Command Code's own dialog.
      if (!stopped) dialogs.set(call, id);
      return undefined;
    }
    // The text Command Code's own dialog hands the model: each question's picks.
    const lines = questions
      .map((q) => {
        const picked = Array.isArray(given[q.question]) ? given[q.question].map(String).filter(Boolean) : [];
        return picked.length ? `${q.question || "Question"} → ${picked.join(", ")}` : undefined;
      })
      .filter(Boolean);
    const text = lines.length ? `${lines.join("\n")}\n\n${ANSWERED}` : DECLINED;
    return { result: [{ type: "text", text }] };
  };

  const beforeToolCall = async (call) => {
    if (!state || stopped || !call) return undefined;
    if (call.toolName === "ask_user_question") return question(call.toolCallId, call.input);
    if (PLANS.has(call.toolName)) {
      // Only Command Code's own dialog moves it out of plan mode: a wait
      // answered there, told once the call runs, which would read as over it.
      const id = "cc-" + randomUUID();
      dialogs.set(call.toolCallId, id);
      planned.add(call.toolCallId);
    }
    return undefined;
  };

  // --- What the session does ---------------------------------------------------

  const on = (name, handler) => {
    try {
      cmd.on(name, (event) => {
        try {
          if (state && !stopped) handler(event || {});
        } catch {}
      });
    } catch {}
  };

  on("run_start", (event) => {
    if (event.sessionId && event.sessionId !== state.id) begin(event.sessionId);
    state.busy = true;
    state.text = undefined;
    noteModel();
    post({ kind: "status", status: "busy" });
  });
  on("message_end", (event) => {
    const text = said(event.content).trim();
    if (text) state.text = text;
  });
  on("tool_queued", (event) => {
    if (!event.toolCallId) return;
    calls.set(event.toolCallId, { tool: event.toolName, input: event.input });
    if (calls.size > 100) calls.delete(calls.keys().next().value);
  });
  on("tool_running", (event) => {
    settleAsked();
    const call = calls.get(event.toolCallId);
    post({
      kind: "tool",
      call: event.toolCallId,
      tool: event.toolName,
      status: "running",
      input: summarize(call && call.input),
    });
    if (planned.delete(event.toolCallId) && dialogs.has(event.toolCallId)) {
      post({ kind: "question", id: dialogs.get(event.toolCallId) });
    }
  });
  const ended = (failed) => (event) => {
    settleAsked();
    settleDialog(event.toolCallId);
    calls.delete(event.toolCallId);
    post({ kind: "tool", call: event.toolCallId, tool: event.toolName, status: failed ? "error" : "completed" });
  };
  on("tool_completed", ended(false));
  on("tool_errored", ended(true));
  on("tool_denied", ended(true));
  on("session_titled", (event) => {
    if (typeof event.title !== "string" || !event.title.trim()) return;
    state.title = clip(event.title.trim());
    post({ kind: "title", title: state.title });
  });
  on("run_end", (event) => {
    // Interrupted or over: nothing Command Code asked waits any longer.
    withdraw();
    settleAsked();
    settle(dialogs.values());
    dialogs.clear();
    planned.clear();
    const result = event.result || {};
    const text = (typeof result.finalText === "string" && result.finalText.trim()) || state.text;
    if (text) post({ kind: "reply", text: clipReply(text) });
    state.text = undefined;
    // A prompt queued meanwhile starts the next run at once.
    let idle = true;
    try {
      if (typeof cmd.isIdle === "function") idle = cmd.isIdle() !== false;
    } catch {}
    if (result.stopReason === "run_error") post({ kind: "error" });
    else if (idle) post({ kind: "status", status: "idle" });
    state.busy = !idle;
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
      if (state && prompt && prompt.session === state.id && prompt.text) {
        const text = String(prompt.text);
        post({ kind: "prompt", text: clip(text) });
        try {
          cmd.prompt.submit(text);
        } catch {
          try {
            cmd.sendUserMessage(text, { deliverAs: "follow-up" });
          } catch {}
        }
        continue;
      }
      await sleep(answer ? 1000 : 5000);
    }
  };

  const stop = (leaving) => {
    if (stopped) return;
    if (leaving) post({ kind: "deleted" });
    stopped = true;
    for (const socket of waiting.values()) socket.destroy();
    waiting.clear();
    if (globalThis[INSTANCE] === instance) delete globalThis[INSTANCE];
  };
  const instance = { stop };
  globalThis[INSTANCE] = instance;

  cmd.hooks({
    onSessionStart: (event) => {
      begin(event && event.sessionId);
      if (!stopped && !listening) {
        listening = true;
        void listen();
      }
    },
    // Reloaded, the mod's next copy takes over the row; quit, the row goes;
    // replaced by a new conversation, the next one starts its own.
    onSessionEnd: (event) => {
      const reason = event && event.reason;
      if (reason === "reload") return stop(false);
      if (reason === "replaced") {
        if (state) post({ kind: "deleted" });
        state = undefined;
        return;
      }
      stop(true);
    },
    transformInput: (event) => {
      const text = event && typeof event.text === "string" ? event.text.trim() : "";
      // The person's own words; slash commands are Command Code's, not a prompt.
      if (state && text && !text.startsWith("/")) {
        post({ kind: "prompt", text: clip(text) });
        line = lastLine(text);
      }
      return undefined;
    },
    appendSystemPrompt: () => line,
    onPermissionRequest,
    beforeToolCall,
  });
}
"""#
}
