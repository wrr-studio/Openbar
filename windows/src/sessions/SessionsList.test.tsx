// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// <reference types="node" />

import { readFileSync } from "node:fs";
import { renderToStaticMarkup } from "react-dom/server";
import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { SessionsList } from "./SessionsList";
import { DOZING_OPACITY } from "./clawd/sprite";
import { demoSnapshot } from "./demo";
import { useSessions } from "./store";
import type { Permission, Session } from "./types";
import { useExternal } from "./external";
import type { ExternalItem } from "./externalTypes";

// Server rendering asks Zustand for its initial snapshot; read the test state.
vi.mock("./store", async (importOriginal) => {
  const actual = await importOriginal<typeof import("./store")>();
  const store = actual.useSessions;
  return {
    ...actual,
    useSessions: Object.assign(
      (select: (state: ReturnType<typeof store.getState>) => unknown) => select(store.getState()),
      store,
    ),
  };
});

vi.mock("./external", async (importOriginal) => {
  const actual = await importOriginal<typeof import("./external")>();
  const store = actual.useExternal;
  return {
    ...actual,
    useExternal: Object.assign(
      (select: (state: ReturnType<typeof store.getState>) => unknown) => select(store.getState()),
      store,
    ),
  };
});

const now = Date.now() / 1000;
const quiet: Session = {
  ...demoSnapshot().sessions[0]!,
  id: "quiet",
  phase: "idle",
  permission: undefined,
  phaseSince: now - 900,
  lastActive: now - 900,
};

function rows(sessions: Session[], buddies = true): string {
  useSessions.setState((s) => ({
    snapshot: { ...demoSnapshot(), sessions },
    prefs: { ...s.prefs, buddies },
    lookedAt: {},
    autoAllow: {},
  }));
  return renderToStaticMarkup(<SessionsList />);
}

beforeEach(() => useSessions.setState({ lookedAt: {} }));
afterEach(() => vi.unstubAllGlobals());

it("dims the whole row of a sleeping session, not its avatar alone", () => {
  const html = rows([quiet]);
  expect(html).toContain('class="s-row is-dozing"');
  expect(html).not.toContain("opacity:0.65");
});

it("keeps a row whole while its session works, was just looked at, or has no Clawd", () => {
  expect(rows([{ ...quiet, phase: "finished" }])).not.toContain("is-dozing");
  expect(rows([{ ...quiet, lastActive: now - 60 }])).not.toContain("is-dozing");
  expect(rows([quiet], false)).not.toContain("is-dozing");
  expect(rows([{ ...quiet, lookedAt: now - 10 }])).not.toContain("is-dozing");
  useSessions.setState({ lookedAt: { quiet: now - 10 } });
  expect(renderToStaticMarkup(<SessionsList />)).not.toContain("is-dozing");
});

it("starts fading at five idle minutes, and fades nothing with Clawds off", () => {
  expect(rows([{ ...quiet, lastActive: now - 300 }])).toContain("is-dozing");
  expect(rows([{ ...quiet, lastActive: now - 290 }])).not.toContain("is-dozing");
  expect(rows([quiet], false)).not.toContain("opacity:0.65");
});

it("fades a sleeping row to DOZING_OPACITY in the stylesheet", () => {
  const css = readFileSync(new URL("./sessions.css", import.meta.url), "utf8");
  expect(css).toMatch(
    new RegExp(`\\.s-row\\.is-dozing:not\\(:hover, :focus-visible\\)[^{]*\\{\\s*opacity: ${DOZING_OPACITY};`),
  );
});

it("pins each row's Clawd with its agent's mark and names the agent", () => {
  const html = rows([
    { ...quiet, id: "c", provider: "claude", title: "Crab" },
    { ...quiet, id: "x", provider: "codex", title: "Robot" },
  ]);
  expect(html).toContain('class="s-agent-mark" data-provider="claude"');
  expect(html).toContain('class="s-agent-mark" data-provider="codex"');
  expect(html).toMatch(/aria-label="Crab, Claude Code, /);
  expect(html).toMatch(/aria-label="Robot, Codex, /);
});

it("leaves the mark off without Clawds, where the badge already shows the agent at work", () => {
  expect(rows([{ ...quiet, provider: "codex" }], false)).not.toContain("s-agent-mark");
});

it("names the SSH host of a remote session beside its name, and only then", () => {
  const remote = rows([
    { ...quiet, id: "far", host: "remote", remote: "openbar-linux", hostName: "tmux on openbar-linux" },
  ]);
  expect(remote).toContain('class="s-remote-mark"');
  expect(remote).toContain("openbar-linux");
  expect(rows([quiet])).not.toContain("s-remote-mark");
  const long = rows([{ ...quiet, id: "far", host: "remote", remote: "a-very-long-host-alias.example.com" }]);
  expect(long).toContain("a-very-long-host-alia…");
});

it("names the tmux or zellij a local session's pane belongs to (#235)", () => {
  const zellij = rows([{ ...quiet, id: "z", host: "zellij", hostName: "zellij" }]);
  expect(zellij).toContain('class="s-multiplexer-mark"');
  expect(zellij).toContain("In a zellij pane");
  expect(rows([{ ...quiet, id: "t", host: "tmux", hostName: "tmux" }])).toContain(">tmux</span>");
  // #328: Herdr's pane, named as Herdr names itself.
  const herdr = rows([{ ...quiet, id: "h", host: "herdr", hostName: "Herdr" }]);
  expect(herdr).toContain("In a Herdr pane");
  expect(herdr).toContain(">Herdr</span>");
  // #570: a terminal of Orca, whose tabs split into panes.
  const orca = rows([{ ...quiet, id: "o", host: "orca", hostName: "Orca" }]);
  expect(orca).toContain("In an Orca pane");
  expect(orca).toContain(">Orca</span>");
  // #630: its agent chat has no pane.
  const chat = rows([{ ...quiet, id: "c", host: "orcaChat", hostName: "Orca" }]);
  expect(chat).toContain("Claude Code in Orca");
  expect(chat).not.toContain("pane");
  expect(rows([quiet])).not.toContain("s-multiplexer-mark");
  // A remote host's row names the host instead.
  expect(rows([{ ...quiet, id: "far", host: "remote", remote: "box" }])).not.toContain("s-multiplexer-mark");
});

it("names the terminals and editors of the platform in the empty list", () => {
  expect(rows([])).toContain("Windows Terminal or VS Code");
  vi.stubGlobal("navigator", { userAgent: "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/605.1.15 (KHTML, like Gecko)" });
  const html = rows([]);
  expect(html).toContain("in a terminal or an editor");
  expect(html).not.toContain("Windows Terminal");
});

function grouped(sessions: Session[], grouping: "none" | "project" | "agent", collapsedGroups: string[] = []): string {
  useSessions.setState((s) => ({
    snapshot: { ...demoSnapshot(), sessions },
    prefs: { ...s.prefs, grouping, collapsedGroups },
    lookedAt: {},
    autoAllow: {},
  }));
  const html = renderToStaticMarkup(<SessionsList />);
  useSessions.setState((s) => ({ prefs: { ...s.prefs, grouping: "none", collapsedGroups: [] } }));
  return html;
}

it("keeps today's single list under None (#233)", () => {
  const html = grouped(demoSnapshot().sessions, "none");
  expect(html).not.toContain("s-group");
  // The two that wait are in the queue on top, not here again (#616).
  expect(html.match(/class="s-queue-row"/g)).toHaveLength(2);
  expect(html.match(/class="s-row[ "]/g)).toHaveLength(demoSnapshot().sessions.length - 2);
});

it("heads each project's group and drops the repeated project tag from its rows (#233)", () => {
  const sessions = demoSnapshot().sessions;
  const html = grouped(sessions, "project");
  const listed = sessions.filter((s) => !s.permission);
  expect(html.match(/class="s-group-head/g)).toHaveLength(new Set(listed.map((s) => s.project)).size);
  expect(html.slice(html.indexOf('<section class="s-group'))).not.toContain('class="s-tag"');
  expect(html).toContain('aria-expanded="true"');
});

it("folds a group to its header, which still says someone waits (#233)", () => {
  const sessions = demoSnapshot().sessions;
  // It waits on something only its own terminal can answer, so it is not in the queue (#616).
  const waiting: Session = {
    ...sessions[0]!,
    id: "own",
    project: "mobile-app",
    title: "Share sheet",
    permission: undefined,
  };
  const html = grouped([waiting, ...sessions], "project", [`project::${waiting.project}`]);
  expect(html).toContain('class="s-group-head is-collapsed has-waiting"');
  expect(html).toContain('aria-expanded="false"');
  expect(html).toContain("s-group-faces");
  expect(html).not.toContain(waiting.title!);
});

it("puts every waiting ask in one queue above the rows, without row buttons (#269)", () => {
  const sessions = demoSnapshot().sessions;
  const html = grouped(sessions, "project");
  expect(html.indexOf('class="s-queue"')).toBeGreaterThan(-1);
  expect(html.indexOf('class="s-queue"')).toBeLessThan(html.indexOf('<section class="s-group'));
  // Only the queue answers them.
  expect(html.slice(html.indexOf('<section class="s-group')).includes('class="s-quick"')).toBe(false);
});

it("groups by agent and keeps the project tag on rows (#233)", () => {
  const html = grouped(demoSnapshot().sessions, "agent");
  expect(html).toContain(">Claude Code<");
  expect(html).toContain(">Codex<");
  expect(html).toContain('class="s-tag"');
});

it("shows the branch beside the project, cut in the middle, whole on hover (#233)", () => {
  const long = "fix/currency-rounding-for-the-new-checkout-totals";
  const html = rows([{ ...quiet, branch: long }]);
  expect(html).toContain(`title="${long}"`);
  expect(html).toContain("…");
  expect(html.indexOf("s-tag")).toBeLessThan(html.indexOf("s-branch-chip"));
  expect(rows([{ ...quiet, branch: undefined }])).not.toContain("s-branch-chip");
});

// #616: a session with an ask in the queue is not listed again below it.

const ask = (requestId: string, waited = 12): Permission => ({
  ...demoSnapshot().sessions[0]!.permission!,
  requestId,
  since: Date.now() / 1000 - waited,
});
const asking = (id: string, project: string, asks: Permission[], extra: Partial<Session> = {}): Session => ({
  ...quiet,
  id,
  project,
  title: `Session ${id}`,
  branch: undefined,
  phase: "waitingPermission",
  permission: asks[0],
  laterAsks: asks.slice(1),
  ...extra,
});
const calm = (id: string, project: string): Session => ({
  ...quiet,
  id,
  project,
  title: `Session ${id}`,
  branch: undefined,
});
/** The queue's part of the page and the list's below it. */
function parts(html: string): [string, string] {
  const from = html.indexOf('<section class="s-queue"');
  if (from < 0) return ["", html];
  const to = html.indexOf("</section>", from);
  return [html.slice(from, to), html.slice(0, from) + html.slice(to)];
}

it("shows each session with an ask in the queue once, and the others below it (#616)", () => {
  const sessions = [asking("a", "api", [ask("1")]), asking("b", "web", [ask("2")]), calm("c", "docs")];
  for (const by of ["none", "project", "agent"] as const) {
    const [queue, list] = parts(grouped(sessions, by));
    expect(queue).toContain("Session a");
    expect(queue).toContain("Session b");
    expect(list).not.toContain("Session a");
    expect(list).not.toContain("Session b");
    expect(list).toContain("Session c");
  }
});

it("lists a session with several asks on several queue rows and nowhere else (#616)", () => {
  const [queue, list] = parts(grouped([asking("a", "api", [ask("1"), ask("2")]), calm("c", "docs")], "none"));
  expect(queue.match(/class="s-queue-row"/g)).toHaveLength(2);
  expect(list).not.toContain("Session a");
});

it("keeps a session the queue can't answer in the list (#616)", () => {
  const own = asking("own", "app", [], { permission: undefined });
  const [queue, list] = parts(grouped([asking("a", "api", [ask("1"), ask("2")]), own], "none"));
  expect(queue).not.toContain("Session own");
  expect(list).toContain("Session own");
});

it("leaves one ask in the list with its buttons, which wait before they work (#616)", () => {
  const html = grouped([asking("a", "api", [ask("1")]), calm("c", "docs")], "none");
  expect(html).not.toContain('class="s-queue"');
  expect(html).toContain("Session a");
  expect(html).toMatch(/class="s-quick-button is-allow"[^>]*disabled=""/);
});

it("says the project, the branch and the wait of each ask in the queue (#616)", () => {
  const one = asking("a", "api", [ask("1", 43), ask("2", 185)], { branch: "feat/login" });
  const [queue] = parts(grouped([one], "none"));
  expect(queue.match(/class="s-tag"/g)).toHaveLength(2);
  expect(queue).toContain("waiting 3 min");
  expect(queue).toMatch(/class="s-clock">0:4[34]</);
  expect(queue).toContain('title="feat/login\n');
  expect(queue).toMatch(/aria-label="Session a, api, feat\/login, /);
  expect(queue.match(/aria-haspopup="menu"/g)).toHaveLength(2);
});

it("shows a waiting team once, under its lead's first ask (#616)", () => {
  const lead = asking("a", "api", [ask("1", 60), ask("2", 5)], {
    team: { name: "crew", members: [{ name: "reviewer", state: "working", since: now }] } as unknown as Session["team"],
  });
  const [queue, list] = parts(grouped([lead, calm("c", "docs")], "none"));
  expect(queue.match(/class="tm-name"/g)).toHaveLength(1);
  expect(queue.indexOf("tm-name")).toBeLessThan(queue.lastIndexOf('class="s-queue-row"'));
  expect(list).not.toContain("tm-name");
});

it("draws no group for sessions that are all in the queue, and counts the rest (#616)", () => {
  const sessions = [asking("a", "api", [ask("1")]), asking("b", "web", [ask("2")]), calm("c", "web")];
  const [, list] = parts(grouped(sessions, "project"));
  expect(list.match(/class="s-group-head/g)).toHaveLength(1);
  expect(list).toContain('class="s-group-count">1<');
  expect(list).not.toContain("has-waiting");
});

it("moves a script's notice to the top when its group is all in the queue (#616)", () => {
  const notice = {
    id: "n",
    kind: "notice",
    source: "deploy",
    title: "Deploy finished",
    projectName: "api",
    at: now,
  } as unknown as ExternalItem;
  useExternal.setState({ items: [notice] });
  try {
    const waiting = [asking("a", "api", [ask("1")]), asking("b", "web", [ask("2")])];
    const html = grouped([...waiting, calm("c", "docs")], "project");
    expect(html).toContain("Deploy finished");
    expect(html.indexOf("Deploy finished")).toBeLessThan(html.indexOf('class="s-queue"'));
    const kept = grouped([...waiting, calm("c", "api")], "project");
    expect(kept.indexOf("Deploy finished")).toBeGreaterThan(kept.indexOf('class="s-group-head'));
  } finally {
    useExternal.setState({ items: [] });
  }
});

it("shows only the queue when every session waits, not the empty page (#616)", () => {
  const html = grouped([asking("a", "api", [ask("1")]), asking("b", "web", [ask("2")])], "none");
  expect(html).toContain('class="s-queue"');
  expect(html).not.toMatch(/class="s-row[ "]/);
  expect(html).not.toContain("n-empty");
});
