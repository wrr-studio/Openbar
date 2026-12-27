// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Sourcegraph's Amp (`amp`, #312). Amp asks nothing of hooks: it runs
/// plugins, each a Bun process of its own under the `amp` that loads it, so
/// the island puts a plugin of its own into Amp's plugins folder
/// (`~/.config/amp/plugins`, or under `XDG_CONFIG_HOME`). The plugin tells
/// the island what each thread does, in the fields OpenCode's plugin and
/// Pi's extension write, and hands replies the person types in the island
/// to the thread. Amp asks no approval unless the person's own rules or
/// plugins do; those it shows as a wait, answered in Amp. The plugin's code
/// is the same file as `windows/src-tauri/src/sessions/amp-plugin.js`; a
/// Rust test keeps them alike.
enum AgentAmp {
    /// Amp's config folder: `amp` in `XDG_CONFIG_HOME`, or in `~/.config`,
    /// as on every system Amp runs on.
    static func folder(home: URL, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let config = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appending(path: ".config")
        return config.appending(path: "amp")
    }

    /// The island's plugin in Amp's plugins folder, named after the app so
    /// the Developer build and the release each have their own.
    static func plugin(home: URL, bundle: String,
                       environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        folder(home: home, environment: environment).appending(path: "plugins/\(AgentHookInstaller.ownName(bundle)).js")
    }

    /// The folders Amp makes once it ran, which say the `amp` found is Amp's.
    static func traces(home: URL, environment: [String: String] = ProcessInfo.processInfo.environment) -> [URL] {
        let cache = environment["XDG_CACHE_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appending(path: ".cache")
        return [folder(home: home, environment: environment), cache.appending(path: "amp"), home.appending(path: ".amp")]
    }

    /// The plugin, with the socket written in.
    static func file(socket: String, bundle: String) -> Data {
        Data(AgentHookInstaller.opencodeSource(source, socket: socket, bundle: bundle).utf8)
    }

    static let source = #"""
// Openbar Dynamic Island: shows Amp's threads in the island's Sessions list.
// Installed and removed from the island's settings. __OPENBAR_MARKER__
import { execFile } from "node:child_process";
import { connect } from "node:net";

const SOCKET = "__OPENBAR_SOCKET__";
const LIMIT = 4000;
// How long a thread that isn't the one shown rests before it leaves the list.
const REST = 30 * 60 * 1000;

export const description = "Shows this Amp's threads in Openbar's Dynamic Island and sends its replies.";

// Amp runs each plugin as a process of its own, whose output is how it talks
// to Amp: nothing here may print.
export default function openbarIsland(amp) {
  // The Amp that runs this plugin: its terminal is where its threads show.
  const pid = process.ppid;
  let directory = process.env.PWD || undefined;
  try {
    const root = amp.system.workspaceRoot;
    if (root) directory = amp.helpers.filePathFromURI(root) || directory;
  } catch {}
  // The threads this Amp told of, by id: what the island last heard of each.
  const threads = new Map();
  // The person's permission rules (amp.permissions, the workspace's first).
  // Amp checks them after this plugin hears a tool call, and shows its own
  // prompt for one that says "ask", without telling plugins: the rule is how
  // the island knows Amp waits on the person.
  // With rules of the person's own, Amp checks its built-in ones after them;
  // without any it asks nothing. The built-in ones come from this Amp itself.
  let rules = [];
  let builtin = null;
  const takeRules = (config) => {
    if (config && Array.isArray(config.permissions)) rules = config.permissions;
    if (rules.length && builtin === null) {
      builtin = [];
      try {
        execFile(
          process.execPath,
          ["permissions", "list", "--builtin", "--json"],
          { timeout: 30000, maxBuffer: 4 << 20, windowsHide: true },
          (error, stdout) => {
            try {
              const list = JSON.parse(stdout);
              if (Array.isArray(list)) builtin = list;
            } catch {}
          },
        );
      } catch {}
    }
  };
  try {
    amp.configuration.get().then(takeRules, () => {});
    amp.configuration.subscribe(takeRules);
  } catch {}
  const asks = (event) => {
    const input = event.input && typeof event.input === "object" ? event.input : {};
    let shell = null;
    try {
      shell = amp.helpers.shellCommandFromToolCall(event);
    } catch {}
    if (!rules.length) return false;
    const rule = rules.concat(builtin || []).find((rule) => {
      if (!rule || typeof rule !== "object" || !glob(rule.tool ?? "*", event.tool)) return false;
      const matches = rule.matches && typeof rule.matches === "object" ? rule.matches : {};
      return Object.entries(matches).every(([key, wanted]) => {
        let value = input[key];
        if (value === undefined && (key === "cmd" || key === "command") && shell) value = shell.command;
        if (value === undefined) return false;
        const text = typeof value === "string" ? value : JSON.stringify(value);
        return (Array.isArray(wanted) ? wanted : [wanted]).some((pattern) => glob(pattern, text));
      });
    });
    return Boolean(rule) && rule.action === "ask";
  };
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
  const sleep = (ms) =>
    new Promise((resolve) => {
      const timer = setTimeout(resolve, ms);
      if (timer.unref) timer.unref();
    });

  // One event on its own connection. One that waits gets the island's answer back.
  const send = (event, wait) =>
    new Promise((resolve) => {
      let reply = "";
      let done = false;
      const finish = (value) => {
        if (done) return;
        done = true;
        resolve(value);
      };
      let socket;
      try {
        socket = connect(SOCKET);
      } catch {
        return finish(null);
      }
      // Amp stops its plugins when it quits, whether or not the island answered.
      socket.unref();
      socket.on("error", () => finish(null));
      socket.on("connect", () => {
        const data = JSON.stringify({ openbar: "amp", pid, event: { at: Date.now(), ...event } });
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

  // The last line the island asks a finished turn for (#658), when it wants one and a person
  // sits at this Amp. The prompt waits for it a second at most.
  const lastLine = async (thread, text) => {
    const event = { kind: "line", session: thread.id, directory, text: clip(text) };
    const answer = await Promise.race([send(event, true), sleep(1000)]);
    return answer && typeof answer.line === "string" && answer.line ? answer.line : undefined;
  };

  const post = (thread, event) => {
    void send({ session: thread.id, directory, ...event }, false);
  };

  // What Amp's state for a thread says to the island: working, waiting on
  // the person in Amp (an approval), done, or stopped by an error.
  const status = (thread, state) => {
    const before = thread.state;
    thread.state = state;
    if (thread.asking && (state === "idle" || state === "error")) {
      thread.asking = undefined;
      post(thread, { kind: "permissionReplied" });
    }
    if (before === "awaiting-approval" && state !== "awaiting-approval") post(thread, { kind: "permissionReplied" });
    if (state === "running") post(thread, { kind: "status", status: "busy" });
    else if (state === "awaiting-approval") post(thread, { kind: "question" });
    else if (state === "error") post(thread, { kind: "error" });
    else if (state === "idle" && before && before !== "idle") post(thread, { kind: "status", status: "idle" });
    // A runner serves many threads: one nobody looks at leaves the list after resting a while.
    clearTimeout(thread.rest);
    if (state === "idle") {
      thread.rest = setTimeout(() => {
        const active = amp.activeThread.current;
        if (threads.get(thread.id) === thread && thread.state === "idle" && (!active || active.id !== thread.id))
          forget(thread);
      }, REST);
      if (thread.rest.unref) thread.rest.unref();
    }
  };

  // A thread the island hears of from here on, with its state and title as Amp streams them.
  const track = (id) => {
    if (typeof id !== "string" || !id) return undefined;
    let thread = threads.get(id);
    if (thread) return thread;
    thread = { id, state: undefined, title: undefined, subscriptions: [] };
    threads.set(id, thread);
    post(thread, { kind: "created" });
    try {
      const handle = amp.threads.get(id);
      thread.subscriptions.push(handle.state.subscribe((state) => status(thread, state)));
      thread.subscriptions.push(
        handle.title.subscribe((title) => {
          thread.title = clip(title || undefined);
          if (thread.title) post(thread, { kind: "title", title: thread.title });
        }),
      );
    } catch {}
    return thread;
  };

  const forget = (thread) => {
    threads.delete(thread.id);
    clearTimeout(thread.rest);
    for (const subscription of thread.subscriptions) {
      try {
        subscription.unsubscribe();
      } catch {}
    }
    post(thread, { kind: "deleted" });
  };

  // What the island needs to list these threads, told again whenever it is reached anew.
  const announce = () => {
    for (const thread of threads.values()) {
      post(thread, { kind: "created" });
      if (thread.title) post(thread, { kind: "title", title: thread.title });
      if (thread.model) post(thread, { kind: "model", model: thread.model });
      if (thread.state === "running") post(thread, { kind: "status", status: "busy" });
      if (thread.state === "awaiting-approval") post(thread, { kind: "question" });
    }
  };

  // Replies the person types in the island, for this Amp's threads.
  const listen = async () => {
    let fresh = false;
    for (;;) {
      if (fresh) announce();
      const answer = await send({ kind: "listen" }, true);
      fresh = !answer;
      const prompt = answer && answer.prompt;
      if (prompt && prompt.text && threads.has(prompt.session)) {
        try {
          await amp.threads.get(prompt.session).appendUserMessage({ type: "user-message", content: prompt.text });
        } catch {}
        continue;
      }
      await sleep(answer ? 1000 : 5000);
    }
  };
  void listen();

  amp.on("session.start", (event) => {
    const thread = track(event.thread && event.thread.id);
    if (!thread) return;
    // In the terminal UI, the thread opened replaces the one shown before once that one rests.
    const active = amp.activeThread.current;
    if (!active || active.id !== thread.id) return;
    for (const other of [...threads.values()]) {
      if (other !== thread && (!other.state || other.state === "idle")) forget(other);
    }
  });

  amp.on("agent.start", async (event) => {
    const thread = track(event.thread && event.thread.id);
    if (!thread) return {};
    post(thread, { kind: "prompt", text: clip(event.message) });
    post(thread, { kind: "status", status: "busy" });
    const line = await lastLine(thread, event.message);
    return line ? { message: { content: line, display: false } } : {};
  });

  amp.on("tool.call", (event) => {
    const thread = track(event.thread && event.thread.id);
    if (thread) {
      let shell = null;
      try {
        shell = amp.helpers.shellCommandFromToolCall(event);
      } catch {}
      const input =
        shell && typeof shell.command === "string" ? { command: shell.command.slice(0, 400) } : summarize(event.input);
      const told = send(
        {
          session: thread.id,
          directory,
          kind: "tool",
          call: event.toolUseID,
          tool: event.tool,
          status: "running",
          input,
        },
        false,
      );
      // Amp asks the person in its own prompt now; the tool's result says it was answered.
      // The wait is told after the tool, which would otherwise read as running over it.
      if (asks(event)) {
        thread.asking = event.toolUseID;
        void told.then(() => {
          if (thread.asking === event.toolUseID) post(thread, { kind: "question" });
        });
      }
    }
    // The island only watches: Amp, and the person's own rules and plugins, decide.
    return { action: "allow" };
  });

  amp.on("tool.result", (event) => {
    const thread = track(event.thread && event.thread.id);
    if (thread && thread.asking === event.toolUseID) {
      thread.asking = undefined;
      post(thread, { kind: "permissionReplied" });
    }
    if (thread)
      post(thread, {
        kind: "tool",
        call: event.toolUseID,
        tool: event.tool,
        status: event.status === "done" ? "completed" : "error",
      });
  });

  amp.on("agent.end", (event) => {
    const thread = track(event.thread && event.thread.id);
    if (!thread) return;
    const messages = Array.isArray(event.messages) ? event.messages : [];
    let text = "";
    for (const message of messages) {
      if (!message || message.role !== "assistant") continue;
      const usage = message.usage;
      if (usage) {
        if (usage.model) thread.model = usage.model;
        post(thread, {
          kind: "message",
          id: `${thread.id}:${message.id}`,
          model: usage.model,
          tokens: {
            input: usage.inputTokens || 0,
            output: usage.outputTokens || 0,
            cache: { read: usage.cacheReadInputTokens || 0, write: usage.cacheCreationInputTokens || 0 },
          },
        });
      }
      const said = Array.isArray(message.content)
        ? message.content
            .filter((part) => part && part.type === "text" && typeof part.text === "string")
            .map((part) => part.text)
            .join("\n")
            .trim()
        : "";
      if (said) text = said;
    }
    if (text) post(thread, { kind: "reply", text: clipReply(text) });
    if (event.status === "error") post(thread, { kind: "error" });
    else post(thread, { kind: "status", status: "idle" });
  });

  // Amp stops its plugins when it quits or reloads them: the threads go with it.
  amp.onDispose(async () => {
    await Promise.all(
      [...threads.values()].map((thread) => send({ session: thread.id, directory, kind: "deleted" }, false)),
    );
  });
}

// Whether a permission rule's pattern takes the whole text: `*` stands for
// anything, and a pattern written as /.../ is a regular expression.
function glob(pattern, text) {
  if (typeof pattern !== "string" || typeof text !== "string") return false;
  if (pattern.length > 2 && pattern.startsWith("/") && pattern.endsWith("/")) {
    try {
      return new RegExp(pattern.slice(1, -1)).test(text);
    } catch {
      return false;
    }
  }
  const source = pattern
    .split("*")
    .map((part) => part.replace(/[.+?^${}()|[\]\\]/g, "\\$&"))
    .join(".*");
  return new RegExp("^" + source + "$", "s").test(text);
}

// What a tool works on, without the whole of what it was given.
function summarize(input) {
  if (!input || typeof input !== "object") return undefined;
  const out = {};
  for (const key of ["path", "filePath", "file_path", "pattern", "url", "query", "description"]) {
    if (typeof input[key] === "string") out[key] = input[key].slice(0, 400);
  }
  return out;
}
"""#
}
