// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Kilo Code (#315): its CLI (`kilo`), its VS Code and JetBrains extensions
/// and its own app, Kilo Desktop (#640), which run that same CLI as their
/// engine (`kilo serve`). Kilo is a fork of OpenCode and loads every plugin
/// file in the `plugins` folder of its config: `$XDG_CONFIG_HOME/kilo`, else
/// `~/.config/kilo`. The island writes its own file there, as it does for
/// OpenCode, or, where Kilo would first have to install a package for that
/// folder, names it in Kilo's settings (`AgentKiloConfig`). The plugin tells the
/// island what each session does, answers Kilo's permission requests,
/// questions and its question after a plan from the island, whichever of
/// the island and Kilo's own dialog answers first, and hands replies to the
/// session. Kilo reads its plugins when its engine starts, so a `kilo` or an
/// editor already running picks it up once restarted. Its code is the same
/// file as `windows/src-tauri/src/sessions/kilo-plugin.js`; a test keeps them alike.
enum AgentKilo {
    // MARK: Places

    /// Kilo's config folder, which `kilo` and the extensions' engine both read.
    static func folder(home: URL, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let config = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appending(path: ".config")
        return config.appending(path: "kilo")
    }

    /// The island's plugin, named after the app so the Developer build and
    /// the release each have their own: in the folder Kilo loads by itself,
    /// unless it is the one Kilo's settings name (#640).
    static func plugin(folder: URL, bundle: String) -> URL {
        let loaded = loaded(folder: folder, bundle: bundle), named = named(folder: folder, bundle: bundle)
        let exists = FileManager.default.fileExists(atPath:)
        return exists(named.path) && !exists(loaded.path) ? named : loaded
    }

    /// Where Kilo finds it by itself, once it has its package (`AgentKiloConfig`).
    private static func loaded(folder: URL, bundle: String) -> URL {
        folder.appending(path: "plugins/\(AgentHookInstaller.ownName(bundle)).js")
    }

    /// Where Kilo finds it only by its settings.
    private static func named(folder: URL, bundle: String) -> URL {
        folder.appending(path: "openbar/\(AgentHookInstaller.ownName(bundle)).js")
    }

    /// What the settings call it, from the folder they're in.
    private static func entry(_ bundle: String) -> String { "./openbar/\(AgentHookInstaller.ownName(bundle)).js" }

    /// Whether Kilo has its plugins' package here, or installs it anyway for
    /// a plugin of the person's own: then its `plugins` folder costs no wait.
    private static func hasPackage(folder: URL, bundle: String) -> Bool {
        let manager = FileManager.default
        if manager.fileExists(atPath: folder.appending(path: "node_modules/@kilocode/plugin").path) { return true }
        return ["plugin", "plugins"].contains { name in
            let inside = folder.appending(path: name)
            return ((try? manager.contentsOfDirectory(atPath: inside.path)) ?? []).contains { file in
                (file.hasSuffix(".js") || file.hasSuffix(".ts"))
                    && !isOwn(inside.appending(path: file))
            }
        }
    }

    /// A plugin of the island's, this build's or another one's.
    private static func isOwn(_ url: URL) -> Bool {
        (try? AgentHookInstaller.vibeText(url))?.contains("openbar-hook ") == true
    }

    /// The settings file whose `plugin` list counts, or the one to start a
    /// list in; nil when one of them can't be read.
    private static func settings(folder: URL) -> URL? {
        var found: [(name: String, lists: Bool)] = []
        for name in AgentKiloConfig.files {
            do {
                guard let text = try AgentHookInstaller.vibeText(folder.appending(path: name)) else { continue }
                guard let settings = AgentKiloConfig.parse(text) else { return nil }
                found.append((name, settings[AgentKiloConfig.key] != nil))
            } catch { return nil }
        }
        // With no list yet, the file Kilo itself would write to.
        let name = found.last { $0.lists }?.name
            ?? found.first { $0.name == AgentKiloConfig.newFile }?.name
            ?? found.first { $0.name == "kilo.json" }?.name
            ?? found.last?.name ?? AgentKiloConfig.newFile
        return folder.appending(path: name)
    }

    /// Whether Kilo's settings name the island's plugin where it counts.
    private static func isNamed(folder: URL, bundle: String) -> Bool {
        guard let url = settings(folder: folder), let text = try? AgentHookInstaller.vibeText(url),
              let settings = AgentKiloConfig.parse(text) else { return false }
        return AgentKiloConfig.plugins(settings)?.contains(entry(bundle)) == true
    }

    static func state(folder: URL, socket: String, bundle: String) throws -> AgentHookInstaller.State {
        let wanted = file(socket: socket, bundle: bundle)
        if let data = try ClaudeHookInstaller.contents(loaded(folder: folder, bundle: bundle)) {
            return data == wanted ? .installed : .outdated
        }
        if unreadable(folder: folder, bundle: bundle) { return .unreadable }
        guard let data = try ClaudeHookInstaller.contents(named(folder: folder, bundle: bundle)) else { return .missing }
        // Without its entry the person took it out of their settings.
        guard isNamed(folder: folder, bundle: bundle) else { return .missing }
        return data == wanted ? .installed : .outdated
    }

    /// Puts the plugin where Kilo loads it without a wait: named in its
    /// settings while Kilo has no package for its `plugins` folder, else in
    /// that folder, as also when their `plugin` is no list. A folder
    /// the person named (`KILO_CONFIG_DIR`) has the same wait either way.
    static func install(folder: URL, socket: String, bundle: String, byHand: Bool) throws {
        let data = file(socket: socket, bundle: bundle)
        if !byHand, unreadable(folder: folder, bundle: bundle) { throw AgentHookInstaller.Failure.unreadable }
        if !byHand, !hasPackage(folder: folder, bundle: bundle), nameIt(folder: folder, data: data, bundle: bundle) {
            return try dropOld(loaded(folder: folder, bundle: bundle), bundle: bundle)
        }
        try AgentHookInstaller.writeOwn(data, to: loaded(folder: folder, bundle: bundle), bundle: bundle)
        try unname(folder: folder, bundle: bundle)
        try dropOld(named(folder: folder, bundle: bundle), bundle: bundle)
    }

    /// Whether the settings the plugin's place depends on can't be read, as
    /// while the person edits them. Then it waits: moved, it would leave an
    /// entry without its file, and put in `plugins`, it would bring Kilo's package.
    private static func unreadable(folder: URL, bundle: String) -> Bool {
        guard settings(folder: folder) == nil else { return false }
        let exists = FileManager.default.fileExists(atPath:)
        return exists(named(folder: folder, bundle: bundle).path)
            || (!exists(loaded(folder: folder, bundle: bundle).path) && !hasPackage(folder: folder, bundle: bundle))
    }

    /// The plugin moved: nothing of it stays in the place it left.
    private static func dropOld(_ url: URL, bundle: String) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try AgentHookInstaller.removeOwn(url, bundle: bundle)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try HookMaintenance.restoreOriginal(url, now: Date())
        HookMaintenance.dropOwnCopies(of: url)
    }

    private static func nameIt(folder: URL, data: Data, bundle: String) -> Bool {
        let entry = entry(bundle)
        guard let settings = settings(folder: folder) else { return false }
        do {
            guard AgentKiloConfig.adding(try AgentHookInstaller.vibeText(settings) ?? "", entry: entry) != nil else { return false }
            try AgentHookInstaller.writeOwn(data, to: named(folder: folder, bundle: bundle), bundle: bundle)
            try AgentHookInstaller.updateVibe(settings) { AgentKiloConfig.adding($0 ?? "", entry: entry) }
        } catch { return false }
        return isNamed(folder: folder, bundle: bundle)
    }

    private static func unname(folder: URL, bundle: String) throws {
        let entry = entry(bundle)
        for name in AgentKiloConfig.files {
            let url = folder.appending(path: name)
            // A list the person had, even an empty one, stays.
            let copy = ClaudeHookInstaller.originalCopy(of: url.resolvingSymlinksInPath())
            let before = (try? AgentHookInstaller.vibeText(copy)).flatMap(AgentKiloConfig.parse)
            let hadList = before?[AgentKiloConfig.key] != nil
            func without(_ text: String) -> String? { AgentKiloConfig.removing(text, entry: entry, keepList: hadList) }
            guard let text = try? AgentHookInstaller.vibeText(url), without(text) != nil else { continue }
            try AgentHookInstaller.updateVibe(url) { $0.flatMap(without) }
            // A file made for the entry alone goes with it, once no other build's is in it.
            let left = (try? AgentHookInstaller.vibeText(url)).flatMap(AgentKiloConfig.parse).flatMap(AgentKiloConfig.plugins)
            if left?.contains(where: { $0.hasPrefix("./openbar/openbar-") }) == true { continue }
            try HookMaintenance.restoreOriginal(url.resolvingSymlinksInPath(), now: Date())
        }
    }

    static func remove(folder: URL, bundle: String) throws {
        if FileManager.default.fileExists(atPath: named(folder: folder, bundle: bundle).path), settings(folder: folder) == nil {
            throw AgentHookInstaller.Failure.unreadable
        }
        try unname(folder: folder, bundle: bundle)
        try AgentHookInstaller.removeOwn(named(folder: folder, bundle: bundle), bundle: bundle)
        try AgentHookInstaller.removeOwn(loaded(folder: folder, bundle: bundle), bundle: bundle)
    }

    static func plugin(home: URL, bundle: String,
                       environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        plugin(folder: folder(home: home, environment: environment), bundle: bundle)
    }

    /// Where Kilo's install script puts `kilo`: `~/.kilo/bin`.
    static func installed(home: URL) -> URL { home.appending(path: ".kilo/bin/kilo") }

    /// Whether a `kilo` found on the `PATH` is Kilo Code's: other tools take
    /// that name too (antirez's little editor is one). Its install script's,
    /// npm's (`@kilocode/cli`) and Homebrew's (`Kilo-Org/tap/kilo`) say so
    /// by where the command really lives.
    static func isKilo(_ command: String, home: URL) -> Bool {
        if command == installed(home: home).path { return true }
        let real = URL(fileURLWithPath: command).resolvingSymlinksInPath().path
        return real.contains("/.kilo/bin/") || real.contains("/@kilocode/") || real.contains("/Cellar/kilo/")
    }

    // MARK: Where its sessions are

    /// What Kilo's engine tells it runs for (`KILO_CLIENT`): its terminal,
    /// or its VS Code or JetBrains extension. Kilo Desktop's sets none and
    /// names the app in `KILO_APP_NAME`, which the plugin tells as `desktop` (#640).
    static let cliClient = "cli"
    static let editorClients: Set<String> = ["vscode", "jetbrains"]
    static let desktopClient = "desktop"

    static let desktopName = "Kilo Desktop"

    /// What a session's row says it runs in: the editor, or Kilo Desktop (#640).
    static func shownIn(_ client: String?, host: ClaudeSessionHost) -> String? {
        if client == desktopClient { return desktopName }
        return inEditor(client) ? AgentCline.editorName(host) : nil
    }

    /// Kilo Desktop, as installed: "Kilo.app".
    static let apps = ["Kilo.app"]

    /// Whether a session is one of an editor's.
    static func inEditor(_ client: String?) -> Bool { client.map(editorClients.contains) ?? false }

    /// What a session started in Kilo Desktop without a workspace is called: it
    /// runs in a folder the app makes for it, `Kilo Desktop/chats/session-Ab12Cd`,
    /// or in its engine's, `kilo.core/agent/runtime` (#640).
    static let desktopTask = "Kilo task"

    /// What a Kilo session's folder is called.
    static func project(_ cwd: String) -> String {
        let last = cwd.split(separator: "/").suffix(3).map(String.init)
        let ownFolder = last == ["kilo.core", "agent", "runtime"]
            || (last.count == 3 && last[0].hasPrefix(desktopName) && last[1] == "chats" && last[2].hasPrefix("session-"))
        return ownFolder ? desktopTask : AgentLogParser.projectName(cwd)
    }

    /// Whether a session's engine outlives it: an editor's and Kilo Desktop's
    /// run for every session there, until the editor or the app quits.
    static func outlived(_ client: String?) -> Bool { inEditor(client) || client == desktopClient }

    // MARK: Files

    /// The plugin, with the socket written in.
    static func file(socket: String, bundle: String) -> Data {
        Data(AgentHookInstaller.opencodeSource(source, socket: socket, bundle: bundle).utf8)
    }

    // MARK: Answers

    /// What the plugin hands Kilo for the person's decision: once, always or
    /// reject for a permission, as OpenCode's (the plugin turns a plan's into
    /// Kilo's "Continue here" or "Keep refining"); the picked labels by each
    /// question's text for a question, or reject to dismiss it.
    static func reply(_ decision: ClaudeHookMessage.Decision, questions: [ClaudeQuestion] = []) -> Data? {
        AgentMiMo.reply(decision, questions: questions)
    }

    static let source = #"""
// Openbar Dynamic Island: shows Kilo Code's sessions in the island's Sessions list,
// from `kilo`, from Kilo Desktop and from Kilo Code's VS Code and JetBrains extensions, whose engine is Kilo's CLI.
// Installed and removed from the island's settings. __OPENBAR_MARKER__
import { connect } from "node:net";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { isAbsolute, resolve } from "node:path";

const SOCKET = "__OPENBAR_SOCKET__";
const LIMIT = 4000;
// A file change's patch, shown as a diff on the permission card.
const PATCH_LIMIT = 200000;
// A plan's text, shown on the island's plan card.
const PLAN_LIMIT = 64000;
// Kilo's question once a plan is written, and its answers the island's plan card gives.
const PLAN_QUESTION = "plan.followup.question";
const PLAN_GO = "Continue here";
const PLAN_REFINE = "Keep refining";
// Kilo runs a copy of this plugin for every project one process has open, as Kilo Desktop and the
// editors do, and the island keeps one line for replies per process: the copies share it (#640).
const SHARED = Symbol.for("openbar.island.kilo " + SOCKET);

export const OpenbarIsland = async ({ client, directory, worktree }) => {
  const pid = process.pid;
  // Where the person works with these sessions: Kilo's terminal ("cli"), its VS Code or JetBrains
  // extension, or Kilo Desktop, which names itself only as the app (#640).
  const where = process.env.KILO_CLIENT || (process.env.KILO_APP_NAME === "kilo-desktop" ? "desktop" : "cli");
  // Subagents' sessions, by the session they work for: their requests are asked in that one's name.
  const parents = new Map();
  const roles = new Map();
  const sent = new Map();
  const waiting = new Map();
  const permissionVersions = new Map();
  // The questions waiting on an answer, by request: the one asked last of each is answered.
  const questionVersions = new Map();
  // The plan each session's plan_exit named, read when Kilo asks whether to implement it.
  const plans = new Map();
  // What the island was told of each session, told again after it restarts.
  const known = new Map();
  // A terminal shows one session at a time: the others, done, leave the island until they work again.
  const hidden = new Set();
  // Sessions the island just replied to: their prompt is not the person moving the terminal there.
  const replied = new Set();
  const clip = (text) => (typeof text === "string" ? cut(text, LIMIT) : undefined);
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
  const clipPatch = (text) => (typeof text === "string" ? cut(text, PATCH_LIMIT) : undefined);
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
  const root = (session) => {
    let id = session;
    for (let hops = 0; parents.has(id) && hops < 20; hops++) id = parents.get(id);
    return id;
  };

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
        const data = JSON.stringify({ openbar: "kilo", pid, event: { directory, at: Date.now(), ...event } });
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

  // Sends what changed only: Kilo repeats a part with every streamed word.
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
  // sits here, which it tells by these arguments: an editor's Kilo is a server of the editor's
  // own. The prompt waits for it a second at most.
  const lastLine = async (session, text) => {
    const args = where === "cli" ? process.argv : ["kilo"];
    const answer = await Promise.race([send({ kind: "line", session, text: clip(text), args }, true), sleep(1000)]);
    return answer && typeof answer.line === "string" && answer.line ? answer.line : undefined;
  };

  // A session as the island first hears of it: where it is, what shows it, what it's called.
  const introduce = (session, state) => {
    void send({ kind: "created", session, directory: state.directory }, false);
    void send({ kind: "client", session, client: where }, false);
    if (state.title) void send({ kind: "title", session, title: state.title }, false);
  };

  const announce = () => {
    for (const [session, state] of known) {
      if (hidden.has(session)) continue;
      introduce(session, state);
      if (state.status) void send({ kind: "status", session, status: state.status }, false);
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

  const waitsOn = (session) =>
    [permissionVersions, questionVersions].some((versions) =>
      [...versions.values()].some((pending) => pending.session === session),
    );

  // The person is in this session now: in a terminal, the others that are done leave the island.
  const focus = (session) => {
    if (where !== "cli") return;
    for (const [id, state] of known) {
      if (id === session || hidden.has(id) || state.status === "busy" || state.status === "retry" || waitsOn(id))
        continue;
      hidden.add(id);
      for (const key of ["status:", "title:"]) sent.delete(key + id);
      void send({ kind: "deleted", session: id }, false);
    }
  };

  // A session that left the island comes back once it works again.
  const reveal = (session) => {
    if (!hidden.delete(session)) return;
    const state = known.get(session);
    if (state) introduce(session, state);
  };

  const prompt = async (session, text) => {
    replied.add(session);
    try {
      await client.session.promptAsync({ path: { id: session }, body: { parts: [{ type: "text", text }] } });
    } catch {
      replied.delete(session);
    }
  };

  // Replies the person types in the island, for this Kilo's sessions, whichever copy has them.
  // Each time the island is reached anew, as after it restarts, it hears of them again.
  const hub = (globalThis[SHARED] ??= { copies: new Set(), listening: false });
  const copy = { announce, prompt, has: (session) => known.has(session) };
  const listen = async () => {
    hub.listening = true;
    let fresh = true;
    for (;;) {
      if (fresh) for (const each of hub.copies) each.announce();
      const answer = await send({ kind: "listen" }, true);
      fresh = !answer;
      const asked = answer && answer.prompt;
      if (asked && asked.session && asked.text) {
        // A session of a project Kilo closed is reached all the same: Kilo opens its project again.
        const holder = [...hub.copies].find((each) => each.has(asked.session)) ?? copy;
        // A project Kilo takes long to open doesn't keep the other sessions' replies waiting.
        await Promise.race([holder.prompt(asked.session, asked.text), sleep(1000)]);
        continue;
      }
      await sleep(answer ? 1000 : 5000);
    }
  };
  hub.copies.add(copy);
  if (!hub.listening) void listen();

  // Kilo closed this project, or opens it anew with another copy: this one has nothing more to
  // tell, as what it knew of its sessions grows old, and what it asked is gone.
  const dispose = async () => {
    hub.copies.delete(copy);
    for (const versions of [permissionVersions, questionVersions])
      for (const [id, pending] of versions) {
        versions.delete(id);
        waiting.get(id)?.destroy();
        post({ kind: "permissionReplied", session: pending.session, id });
      }
    // A turn doesn't outlive its project here; one that goes on after all says so through the next copy.
    for (const [session, state] of known)
      if (!hidden.has(session) && (state.status === "busy" || state.status === "retry"))
        post({ kind: "status", session, status: "idle" });
  };

  // Kilo's own HTTP routes, reached in process through the client it hands
  // its plugins: its newer routes have no method of their own there.
  const call = (url, id, body) => {
    const api = client && client._client;
    if (!api || typeof api.post !== "function") return Promise.resolve(null);
    return api.post({ url, path: { requestID: id }, body, headers: { "Content-Type": "application/json" } });
  };

  // The person's answer to a permission. It comes from a person on the island, so Kilo
  // takes it as one: its requests that only a person may approve take it too.
  const respond = async (p, reply) => {
    try {
      const done = await call("/permission/{requestID}/reply", p.id, { reply, interactive: true });
      if (done && !done.error) return;
    } catch {}
    try {
      await client.postSessionIdPermissionsPermissionId({
        path: { id: p.sessionID, permissionID: p.id },
        body: { response: reply },
      });
    } catch {}
  };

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
        session: root(p.sessionID),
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
    await respond(p, answer.reply);
  };

  // The plan a session's plan_exit named, as Kilo wrote it.
  const planText = (session) => {
    const file = plans.get(session);
    if (typeof file !== "string" || !file) return undefined;
    const base = worktree && worktree !== "/" ? worktree : directory;
    try {
      const text = readFileSync(isAbsolute(file) ? file : resolve(base, file), "utf8");
      return text.trim() ? text : undefined;
    } catch {
      return undefined;
    }
  };

  // A question Kilo asks (its question tool, or whether to implement a plan),
  // held open until the island or Kilo answers it: whichever comes first.
  const askQuestion = async (q, version) => {
    const items = Array.isArray(q.questions) ? q.questions : [];
    const plan =
      items.length === 1 && items[0] && items[0].questionKey === PLAN_QUESTION ? planText(q.sessionID) : undefined;
    if (plan !== undefined) {
      // The plan shows on the island's plan card: approved, Kilo implements it here; else it keeps refining.
      const shown = cut(plan, PLAN_LIMIT);
      const answer = await send(
        {
          kind: "permission",
          session: root(q.sessionID),
          id: q.id,
          permission: "plan",
          permissionContentComplete: shown.length === plan.length,
          permissionDetailLength: scalarCount(plan),
          patterns: [shown],
          metadata: {},
          always: [],
        },
        true,
        q.id,
      );
      if (questionVersions.get(q.id)?.version !== version || !answer || !answer.reply) return;
      questionVersions.delete(q.id);
      try {
        await call("/question/{requestID}/reply", q.id, {
          answers: [[answer.reply === "reject" ? PLAN_REFINE : PLAN_GO]],
        });
      } catch {}
      return;
    }
    const questions = items.slice(0, 20).map((item) => ({
      question: clip(item && item.question) ?? "",
      header: clip(item && item.header),
      multiSelect: !!(item && item.multiple),
      options: (Array.isArray(item && item.options) ? item.options : []).slice(0, 50).map((option) => ({
        label: clip(option && option.label) ?? "",
        description: clip(option && option.description),
      })),
    }));
    const answer = await send({ kind: "ask", session: root(q.sessionID), id: q.id, questions }, true, q.id);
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
    const p = event.properties ?? {};
    const info = p.info ?? {};
    const own = p.sessionID ?? info.sessionID ?? (event.type.startsWith("session.") ? info.id : undefined);
    if (event.type === "session.created" && info.parentID) parents.set(info.id, info.parentID);
    if (!own) return;
    // A subagent's requests wait on the person in the session it works for; the rest of its work stays in Kilo.
    const asks = event.type.startsWith("permission.") || event.type.startsWith("question.");
    if (parents.has(own) && !asks) return;
    const session = root(own);
    // A session back at work, or the one the terminal shows now, returns to the island.
    if (
      event.type === "tui.session.select" ||
      (event.type === "session.status" && p.status && p.status.type !== "idle") ||
      event.type === "permission.asked" ||
      event.type === "question.asked"
    )
      reveal(session);
    if (event.type === "message.updated") {
      roles.set(info.id, info.role);
      if (roles.size > 2000) roles.clear();
    }
    // A session first heard of after Kilo started (one opened from its history) is introduced too.
    const fresh = !known.has(session);
    const state = known.get(session) ?? { directory: info.directory ?? directory };
    if (event.type === "session.deleted") {
      known.delete(session);
      hidden.delete(session);
    } else {
      if (event.type === "session.status") state.status = p.status && p.status.type;
      if (event.type === "session.idle") state.status = "idle";
      if (event.type === "session.updated" && named(info)) state.title = clip(info.title);
      known.set(session, state);
      if (known.size > 200) known.delete(known.keys().next().value);
      if (fresh && event.type !== "session.created" && !hidden.has(session)) introduce(session, state);
    }
    // A turn that stopped drops what it asked without a word: Kilo forgets an aborted run's permission.
    const settled =
      (event.type === "session.status" && p.status && p.status.type === "idle") || event.type === "session.idle";
    if (settled)
      for (const [id, pending] of permissionVersions) {
        if (pending.session !== session) continue;
        permissionVersions.delete(id);
        waiting.get(id)?.destroy();
        post({ kind: "permissionReplied", session, id });
      }
    if (event.type === "tui.session.select") return focus(session);
    if (hidden.has(session)) {
      // Its prompt brings it back: what it says next belongs to the island again.
      if (event.type !== "message.part.updated" || p.part?.type !== "text" || roles.get(p.part.messageID) !== "user")
        return;
      reveal(session);
    }
    switch (event.type) {
      case "session.created":
        return introduce(session, state);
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
        if (info.role === "assistant")
          post(
            { kind: "message", session, id: info.id, model: info.modelID, cost: info.cost, tokens: info.tokens },
            "message:" + info.id,
          );
        return;
      case "message.part.updated": {
        const part = p.part ?? {};
        if (part.type === "tool" && part.tool === "plan_exit" && part.state && part.state.status === "completed") {
          const file = (part.state.metadata && part.state.metadata.plan) ?? (part.state.input && part.state.input.path);
          if (typeof file === "string") plans.set(session, file);
          if (plans.size > 200) plans.delete(plans.keys().next().value);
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
          if (role === "user") {
            if (!replied.delete(session)) focus(session);
            return post({ kind: "prompt", session, text: clip(part.text) }, "text:" + part.id);
          }
          if (role === "assistant" && part.time && part.time.end)
            return post({ kind: "reply", session, text: clipReply(part.text) }, "text:" + part.id);
        }
        return;
      }
      case "permission.asked":
      case "permission.updated": {
        if (!p.id) return;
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
        // Answered or dismissed, here or in Kilo: the island's card goes.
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
      if (!session || parents.has(session) || !Array.isArray(parts)) return;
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
    dispose,
  };
};

// A title Kilo gave the session: not the "New session - <time>" it stands in with until one is made.
function named(info) {
  return !!info.title && info.titleSource !== "fallback" && !/^New session - /.test(info.title);
}

// The start of a text, never ending inside a character that takes two UTF-16 units.
function cut(text, limit) {
  const out = text.slice(0, limit);
  const last = out.charCodeAt(out.length - 1);
  return last >= 0xd800 && last <= 0xdbff ? out.slice(0, -1) : out;
}

// What a tool works on, without the whole of what it was given.
function summarize(input) {
  if (!input || typeof input !== "object") return undefined;
  const out = {};
  for (const key of ["command", "filePath", "path", "pattern", "url", "query", "description"]) {
    if (typeof input[key] === "string") out[key] = cut(input[key], 400);
  }
  return out;
}
"""#
}
