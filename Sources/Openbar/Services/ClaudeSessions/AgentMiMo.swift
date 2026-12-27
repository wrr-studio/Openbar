// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Xiaomi's MiMo Code (`mimo`, #322) and the Xiaomi MiMo desktop app, whose
/// engine is MiMo Code. MiMo Code is a fork of OpenCode, and both load every
/// plugin file in the `plugins` folder of MiMo's config: `$MIMOCODE_HOME/config`,
/// else `$XDG_CONFIG_HOME/mimocode`, else `~/.config/mimocode`. The island
/// writes its own file there, as it does for OpenCode. The plugin tells the
/// island what each session does, answers MiMo's permission requests and
/// questions from the island, whichever of the island and MiMo's own dialog
/// answers first, and hands replies to the session. MiMo reads its plugins
/// when its engine starts, so a `mimo` or app already running picks it up
/// once restarted. Its code is the same file as
/// `windows/src-tauri/src/sessions/mimo-plugin.js`; a Rust test keeps them alike.
enum AgentMiMo {
    // MARK: Places

    /// MiMo's config folder, which `mimo` and the app's engine both read.
    static func folder(home: URL, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let root = environment["MIMOCODE_HOME"], !root.isEmpty, (root as NSString).isAbsolutePath {
            return URL(fileURLWithPath: root).appending(path: "config")
        }
        let config = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appending(path: ".config")
        return config.appending(path: "mimocode")
    }

    /// The island's plugin, named after the app so the Developer build and
    /// the release each have their own.
    static func plugin(folder: URL, bundle: String) -> URL {
        folder.appending(path: "plugins/\(AgentHookInstaller.ownName(bundle)).js")
    }

    static func plugin(home: URL, bundle: String,
                       environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        plugin(folder: folder(home: home, environment: environment), bundle: bundle)
    }

    /// Where MiMo's installer puts `mimo`: `~/.mimocode/bin`.
    static func installed(home: URL) -> URL { home.appending(path: ".mimocode/bin/mimo") }

    /// The Xiaomi MiMo app: its global edition and its edition for China.
    static let apps = ["Xiaomi MiMo AI.app", "Xiaomi MiMo.app"]
    static let bundles = ["com.xiaomi.mimo.desktop-ai", "com.xiaomi.mimo.desktop"]

    /// Whether a `mimo` found on the `PATH` is MiMo Code's: other tools take
    /// that name too. Its installer's, Homebrew's (`mimo-code`) and npm's
    /// (`@mimo-ai/cli`) say so by where the command really lives.
    static func isMiMo(_ command: String, home: URL) -> Bool {
        if command == installed(home: home).path { return true }
        let real = URL(fileURLWithPath: command).resolvingSymlinksInPath().path
        return real.contains("/.mimocode/") || real.contains("/mimo-code/") || real.contains("/@mimo-ai/")
    }

    // MARK: Files

    /// The plugin, with the socket written in.
    static func file(socket: String, bundle: String) -> Data {
        Data(AgentHookInstaller.opencodeSource(source, socket: socket, bundle: bundle).utf8)
    }

    // MARK: Answers

    /// What the plugin hands MiMo for the person's decision: once, always or
    /// reject for a permission, as OpenCode's; the picked labels by each
    /// question's text for a question, or reject to dismiss it.
    static func reply(_ decision: ClaudeHookMessage.Decision, questions: [ClaudeQuestion] = []) -> Data? {
        guard !questions.isEmpty else { return AgentHookMessage.opencodeReply(decision) }
        let reply: [String: Any]
        switch decision {
        case .allow, .allowAlways, .approvePlan: return nil
        case .deny: reply = ["reply": "reject"]
        case .answer(let answers):
            let given = questions.reduce(into: [String: [String]]()) { given, question in
                if let picked = answers[question.question], !picked.isEmpty { given[question.question] = picked }
            }
            guard !given.isEmpty, given.count == questions.count else { return nil }
            reply = ["answers": given]
        }
        return try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys])
    }

    static let source = #"""
// Openbar Dynamic Island: shows MiMo Code's sessions in the island's Sessions list,
// from `mimo` and from the Xiaomi MiMo app, whose engine is MiMo Code.
// Installed and removed from the island's settings. __OPENBAR_MARKER__
import { connect } from "node:net";
import { createHash } from "node:crypto";

const SOCKET = "__OPENBAR_SOCKET__";
const LIMIT = 4000;
// A file change's patch, shown as a diff on the permission card.
const PATCH_LIMIT = 200000;

export const OpenbarIsland = async ({ client, directory }) => {
  const pid = process.pid;
  const children = new Set();
  const roles = new Map();
  const sent = new Map();
  const waiting = new Map();
  const permissionVersions = new Map();
  // The questions waiting on an answer, by request: the one asked last of each is answered.
  const questionVersions = new Map();
  // Each shell call's whole command, by its call: MiMo's own permission request
  // names the call but carries only the command's parts.
  const commands = new Map();
  const withCommand = (p) => {
    const call = p.tool && p.tool.callID;
    const command = call ? commands.get(call) : undefined;
    const metadata = p.metadata && typeof p.metadata === "object" && !Array.isArray(p.metadata) ? p.metadata : {};
    if (typeof command !== "string" || typeof metadata.command === "string") return p;
    if (!/^bash/.test(p.permission ?? p.type ?? "")) return p;
    return { ...p, metadata: { ...metadata, command } };
  };
  // What the island was told of each session, told again after it restarts.
  const known = new Map();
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
  const clipPatch = (text) => (typeof text === "string" ? text.slice(0, PATCH_LIMIT) : undefined);
  const scalarCount = (text) => {
    let count = 0;
    for (const _ of text) count++;
    return count;
  };
  const scalarPrefix = (text, limit = 8000) => {
    let out = "",
      count = 0;
    for (const c of text) {
      if (count++ === limit) break;
      out += c;
    }
    return out;
  };
  const patternPreview = (values) => {
    let out = "",
      count = 0;
    outer: for (let i = 0; i < values.length; i++) {
      if (i) {
        if (count++ === 8000) break;
        out += "\n";
      }
      if (typeof values[i] !== "string") continue;
      for (const c of values[i]) {
        if (count++ === 8000) break outer;
        out += c;
      }
    }
    return out;
  };
  const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

  // One event on its own connection. One that waits gets the island's answer back.
  const send = (event, wait, key) =>
    new Promise((resolve) => {
      let reply = "";
      let done = false;
      const finish = (value) => {
        if (done) return;
        done = true;
        if (key && waiting.get(key) === socket) waiting.delete(key);
        resolve(value);
      };
      let socket;
      try {
        socket = connect(SOCKET);
      } catch {
        return finish(null);
      }
      if (key) waiting.set(key, socket);
      socket.on("error", () => finish(null));
      socket.on("connect", () => {
        const data = JSON.stringify({ openbar: "mimo", pid, event: { directory, at: Date.now(), ...event } });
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

  // Sends what changed only: OpenCode repeats a part with every streamed word.
  const post = (event, dedupe) => {
    if (dedupe) {
      const value = JSON.stringify(event);
      if (sent.get(dedupe) === value) return;
      sent.set(dedupe, value);
      if (sent.size > 2000) sent.clear();
    }
    void send(event, false);
  };

  // The last line the island asks a finished turn for (#658), when it wants one and a person
  // sits here, which it tells by these arguments. The prompt waits for it a second at most.
  const lastLine = async (session, text) => {
    const answer = await Promise.race([
      send({ kind: "line", session, text: clip(text), args: process.argv }, true),
      sleep(1000),
    ]);
    return answer && typeof answer.line === "string" && answer.line ? answer.line : undefined;
  };

  const announce = () => {
    for (const [session, state] of known) {
      void send({ kind: "created", session, directory: state.directory }, false);
      if (state.status) void send({ kind: "status", session, status: state.status }, false);
      if (state.title) void send({ kind: "title", session, title: state.title }, false);
    }
    // What still waits on an answer is asked again: the island that heard it may be gone.
    for (const [id, pending] of permissionVersions) {
      if (waiting.has(id) || !pending.asked) continue;
      pending.version = Symbol();
      void ask(pending.asked, pending.version);
    }
    for (const [id, pending] of questionVersions) {
      if (waiting.has(id) || !pending.asked) continue;
      pending.version = Symbol();
      void askQuestion(pending.asked, pending.version);
    }
  };

  // Replies the person types in the island, for this MiMo Code's sessions.
  // Each time the island is reached anew, as after it restarts, it hears of them again.
  const listen = async () => {
    let fresh = true;
    for (;;) {
      if (fresh) announce();
      const answer = await send({ kind: "listen" }, true);
      fresh = !answer;
      const prompt = answer && answer.prompt;
      if (prompt && prompt.session && prompt.text) {
        try {
          await client.session.promptAsync({
            path: { id: prompt.session },
            body: { parts: [{ type: "text", text: prompt.text }] },
          });
        } catch {}
        continue;
      }
      await sleep(answer ? 1000 : 5000);
    }
  };
  void listen();

  const ask = async (p, version) => {
    const budget = 1048576;
    const validMetadata = p.metadata == null || (typeof p.metadata === "object" && !Array.isArray(p.metadata));
    const metadata = validMetadata ? (p.metadata ?? {}) : {};
    const command = metadata.command;
    const commandComplete =
      typeof command === "string" &&
      command.length > 0 &&
      Buffer.byteLength(command, "utf8") <= budget &&
      Buffer.byteLength(JSON.stringify(command), "utf8") <= 3 * budget;
    const originalPatterns = Array.isArray(p.patterns) ? p.patterns : p.pattern != null ? [].concat(p.pattern) : [];
    const validPatterns =
      (p.patterns == null || Array.isArray(p.patterns)) && originalPatterns.every((value) => typeof value === "string");
    const patternBytes = originalPatterns.reduce(
      (n, value) => n + (typeof value === "string" ? Buffer.byteLength(value, "utf8") + 1 : 0),
      0,
    );
    const patternsComplete =
      validPatterns && patternBytes <= budget && Buffer.byteLength(JSON.stringify(originalPatterns), "utf8") <= budget;
    // Fallback metadata must be kept whole, including fields unknown to this plugin.
    // Otherwise it cannot be declared complete merely because its projection is short.
    let fullMetadata = null;
    if (!Object.hasOwn(metadata, "command") && !originalPatterns.length && Object.keys(metadata).length) {
      try {
        if (
          Buffer.byteLength(JSON.stringify(metadata), "utf8") <= budget &&
          !Object.hasOwn(metadata, "commandComplete") &&
          !Object.hasOwn(metadata, "commandLength")
        )
          fullMetadata = metadata;
      } catch {
        /* Malformed data is explicitly incomplete below. */
      }
    }
    const permissionContentComplete =
      validMetadata &&
      validPatterns &&
      (Object.hasOwn(metadata, "command")
        ? commandComplete
        : originalPatterns.length
          ? patternsComplete
          : fullMetadata !== null);
    const answer = await send(
      {
        kind: "permission",
        session: p.sessionID,
        id: p.id,
        permission: p.permission ?? p.type,
        permissionContentComplete,
        permissionDetailLength:
          originalPatterns.length && validPatterns
            ? originalPatterns.reduce((n, value) => n + scalarCount(value), originalPatterns.length - 1)
            : undefined,
        patterns: patternsComplete ? originalPatterns : [patternPreview(originalPatterns)],
        metadata: {
          ...(fullMetadata ?? {
            filepath: clip(metadata.filepath ?? metadata.filePath),
            diff: clipPatch(metadata.diff),
            files: Array.isArray(metadata.files)
              ? metadata.files.slice(0, 50).map((f) => ({
                  filePath: clip(f && (f.filePath ?? f.relativePath)),
                  type: clip(f && f.type),
                  patch: clipPatch(f && f.patch),
                  movePath: clip(f && f.movePath),
                }))
              : undefined,
          }),
          // Permission commands bypass the summary clip. Oversized data is explicitly incomplete.
          command: typeof command === "string" ? (commandComplete ? command : scalarPrefix(command)) : undefined,
          commandComplete,
          commandLength: typeof command === "string" ? scalarCount(command) : undefined,
        },
        always: Array.isArray(p.always) ? p.always.map(clip) : [],
      },
      true,
      p.id,
    );
    if (permissionVersions.get(p.id)?.version !== version || !answer || !answer.reply) return;
    try {
      await client.postSessionIdPermissionsPermissionId({
        path: { id: p.sessionID, permissionID: p.id },
        body: { response: answer.reply },
      });
    } catch {}
  };

  // MiMo Code's own HTTP routes, reached in process through the client it hands
  // its plugins: its question routes have no method of their own there.
  const call = (url, id, body) => {
    const api = client && client._client;
    if (!api || typeof api.post !== "function") return Promise.resolve();
    return api.post({ url, path: { requestID: id }, body, headers: { "Content-Type": "application/json" } });
  };

  // A question MiMo Code asks (its question tool, or plan_exit's yes or no),
  // held open until the island or MiMo answers it: whichever comes first.
  const askQuestion = async (q, version) => {
    const questions = (Array.isArray(q.questions) ? q.questions : []).slice(0, 20).map((item) => ({
      question: clip(item && item.question) ?? "",
      header: clip(item && item.header),
      multiSelect: !!(item && item.multiple),
      options: (Array.isArray(item && item.options) ? item.options : []).slice(0, 50).map((option) => ({
        label: clip(option && option.label) ?? "",
        description: clip(option && option.description),
      })),
    }));
    const answer = await send({ kind: "ask", session: q.sessionID, id: q.id, questions }, true, q.id);
    if (questionVersions.get(q.id)?.version !== version || !answer) return;
    questionVersions.delete(q.id);
    try {
      if (answer.answers && typeof answer.answers === "object") {
        const answers = questions.map((item) => {
          const picked = answer.answers[item.question];
          return (Array.isArray(picked) ? picked : picked == null ? [] : [picked]).filter(
            (label) => typeof label === "string",
          );
        });
        await call("/question/{requestID}/reply", q.id, { answers });
      } else if (answer.reply === "reject") await call("/question/{requestID}/reject", q.id);
    } catch {}
  };

  const onEvent = async ({ event }) => {
    let p = event.properties ?? {};
    const info = p.info ?? {};
    const session = p.sessionID ?? info.sessionID ?? (event.type.startsWith("session.") ? info.id : undefined);
    if (event.type === "session.created" && info.parentID) children.add(info.id);
    if (!session || children.has(session)) return;
    const state = known.get(session) ?? { directory: info.directory ?? directory };
    if (event.type === "session.deleted") known.delete(session);
    else {
      if (event.type === "session.status") state.status = p.status && p.status.type;
      if (event.type === "session.idle") state.status = "idle";
      if (event.type === "session.updated" && named(info)) state.title = clip(info.title);
      known.set(session, state);
      if (known.size > 200) known.delete(known.keys().next().value);
    }
    switch (event.type) {
      case "session.created":
        return post({ kind: "created", session, directory: info.directory ?? directory });
      case "session.deleted":
        for (const versions of [permissionVersions, questionVersions])
          for (const [id, pending] of versions) {
            if (pending.session !== session) continue;
            versions.delete(id);
            waiting.get(id)?.destroy();
          }
        return post({ kind: "deleted", session });
      case "session.status":
        return post({ kind: "status", session, status: p.status && p.status.type }, "status:" + session);
      case "session.idle":
        return post({ kind: "status", session, status: "idle" }, "status:" + session);
      case "session.error":
        return post({ kind: "error", session });
      case "session.updated":
        if (named(info)) post({ kind: "title", session, title: clip(info.title) }, "title:" + session);
        return;
      case "message.updated":
        roles.set(info.id, info.role);
        if (roles.size > 2000) roles.clear();
        if (info.role === "assistant")
          post(
            { kind: "message", session, id: info.id, model: info.modelID, cost: info.cost, tokens: info.tokens },
            "message:" + info.id,
          );
        return;
      case "message.part.updated": {
        const part = p.part ?? {};
        const input = part.type === "tool" && part.state && part.state.input;
        if (part.callID && input && typeof input.command === "string" && commands.get(part.callID) !== input.command) {
          commands.set(part.callID, input.command);
          if (commands.size > 500) commands.delete(commands.keys().next().value);
          // A request that came before its command is asked again, now whole.
          for (const [id, pending] of permissionVersions) {
            if (pending.asked?.tool?.callID !== part.callID || typeof pending.asked.metadata?.command === "string")
              continue;
            void onEvent({ event: { type: "permission.updated", properties: pending.asked } });
            break;
          }
        }
        if (part.type === "tool" && part.state && part.state.status !== "pending") {
          return post(
            {
              kind: "tool",
              session,
              call: part.callID,
              tool: part.tool,
              status: part.state.status,
              input: part.state.status === "running" ? summarize(part.state.input) : undefined,
            },
            "tool:" + part.callID + ":" + part.state.status,
          );
        }
        if (part.type === "text" && !part.synthetic) {
          const role = roles.get(part.messageID);
          if (role === "user") return post({ kind: "prompt", session, text: clip(part.text) }, "text:" + part.id);
          if (role === "assistant" && part.time && part.time.end)
            return post({ kind: "reply", session, text: clipReply(part.text) }, "text:" + part.id);
        }
        return;
      }
      case "permission.asked":
      case "permission.updated": {
        if (!p.id) return;
        p = withCommand(p);
        let fingerprint;
        try {
          fingerprint = createHash("sha256")
            .update(
              JSON.stringify({
                session,
                permission: p.permission ?? p.type,
                metadata: p.metadata,
                patterns: p.patterns,
                pattern: p.pattern,
                always: p.always,
              }),
            )
            .digest("hex");
        } catch {
          permissionVersions.delete(p.id);
          waiting.get(p.id)?.destroy();
          return;
        }
        if (permissionVersions.get(p.id)?.fingerprint === fingerprint && waiting.has(p.id)) return;
        const version = Symbol();
        permissionVersions.set(p.id, { fingerprint, version, session, asked: p });
        waiting.get(p.id)?.destroy();
        void ask(p, version);
        return;
      }
      case "permission.replied": {
        const id = p.requestID ?? p.permissionID ?? p.id;
        permissionVersions.delete(id);
        const socket = waiting.get(id);
        if (socket) socket.destroy();
        return post({ kind: "permissionReplied", session, id });
      }
      case "question.asked": {
        if (!p.id) return post({ kind: "question", session });
        const version = Symbol();
        questionVersions.set(p.id, { version, session, asked: p });
        waiting.get(p.id)?.destroy();
        void askQuestion(p, version);
        return;
      }
      case "question.replied":
      case "question.rejected": {
        // Answered or dismissed, here or in MiMo: the island's card goes.
        const id = p.requestID ?? p.id;
        questionVersions.delete(id);
        waiting.get(id)?.destroy();
        return post({ kind: "permissionReplied", session, id });
      }
    }
  };

  return {
    "chat.message": async (input, output) => {
      const session = input && input.sessionID;
      const parts = output && output.parts;
      if (!session || children.has(session) || !Array.isArray(parts)) return;
      const typed = parts.find((part) => part && part.type === "text" && !part.synthetic);
      const last = parts[parts.length - 1];
      if (!typed || typeof last.id !== "string") return;
      const text = await lastLine(session, typed.text);
      // After the person's own parts, which are kept in the order of their ids.
      if (text)
        parts.push({
          id: last.id + "0",
          sessionID: session,
          messageID: last.messageID,
          type: "text",
          text,
          synthetic: true,
        });
    },
    event: onEvent,
  };
};

// A title MiMo gave the session: not its "Untitled" or the prompt it stands in with
// (`titleSource` "fallback") until one is made.
function named(info) {
  return !!info.title && info.titleSource !== "fallback" && !/^New session - /.test(info.title);
}

// What a tool works on, without the whole of what it was given.
function summarize(input) {
  if (!input || typeof input !== "object") return undefined;
  const out = {};
  for (const key of ["command", "filePath", "path", "pattern", "url", "query", "description"]) {
    if (typeof input[key] === "string") out[key] = input[key].slice(0, 400);
  }
  return out;
}
"""#
}
