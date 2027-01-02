// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Settings › Sessions (#615): where sessions show and their list, open, then
// a folded group per topic with a line that says how it stands, and what
// Openbar is connected to: Claude Code, Codex and the agents that report
// through hooks in the island. Claude Code needs Openbar's hooks in its
// settings.json; Codex needs nothing, its app-server already tells the island
// everything (spec 02-sessions, 07-codex-sessions); Gemini CLI, Copilot CLI,
// OpenCode, Cursor, Pi, Mistral Vibe and Devin CLI each get the island's
// hooks or plugin on Install (docs/more-session-agents.md).

import { useLocale, t, tf } from "../i18n";
import { CLAUDE_DESKTOP, type ClaudeAccount, type HookAgent, PROVIDER_NAMES } from "../sessions/types";
import { type HookRow, linkCaption, summary } from "./hooks";
import { openSettingsPage } from "./navigation";
import { ProviderMark } from "../sessions/glyphs";
import type { ClaudeAccountSetting, Grouping, ProgressStyle, SessionPrefs, SessionsPlacement } from "../shared/prefs";
import { RECENT_DAYS } from "../shared/prefs";
import {
  AppWindow,
  Bot,
  CircleUser,
  Eye,
  EyeOff,
  Link2,
  List,
  Mic,
  MinusCircle,
  PanelTop,
  Plug,
  Puzzle,
  RefreshCw,
  Server,
  Terminal,
} from "lucide-react";

import { invoke } from "@tauri-apps/api/core";
import { useCallback, useEffect, useState } from "react";
import { bridge, inTauri, type VoiceModel } from "../shared/bridge";
import { ShortcutField } from "../shared/ui/ShortcutField";
import { formatAccelerator } from "../shared/shortcut";
import { getLanguage } from "../i18n";
import { Select } from "./Select";
import { useClaudeDesktop } from "./claudeDesktop";
import { useSettings } from "./state";
import { Button, Expander, Group, Page, Row, Segmented, Status, SubRow, Toggle } from "./ui";
import {
  AGENT_PREF,
  agentsSummary,
  foundFirst,
  keepGoingSummary,
  listSummary,
  names,
  off,
  placementSummary,
} from "./agentPages";

/** Minutes without input the away card counts as a break (#215). */
const AWAY_MINUTES = [5, 10, 15, 30, 60];

/** Recent's days (#332), with a value set elsewhere kept in the list. */
function recentDayChoices(current: number): number[] {
  return [...new Set<number>([...RECENT_DAYS, current])].sort((a, b) => a - b);
}
import { T } from "./strings";
import { SessionSounds } from "./SessionSounds";
import { SessionsOff } from "./SessionsOff";
import { SessionReminders } from "./SessionReminders";
import { QuietFolders, QuietHours } from "./SessionQuiet";
import { ContinueAfterLimitRows } from "./ContinueAfterLimit";
import { ShortSummaryRow } from "./ShortSummary";
import { restartDone } from "./jetbrains";
import { Containers } from "./Containers";
import { Wsl } from "./Wsl";

/** Accounts for designing the page in a plain browser. */
const DEMO_ACCOUNTS: ClaudeAccount[] = [
  {
    id: "c:\\users\\vors\\.claude",
    path: "C:\\Users\\vors\\.claude",
    name: "Default",
    named: false,
    manual: false,
    hidden: false,
    hooks: "installed",
  },
  {
    id: "c:\\users\\vors\\.claude-side",
    path: "C:\\Users\\vors\\.claude-side",
    name: "Side",
    named: false,
    manual: false,
    hidden: false,
    hooks: "missing",
  },
  {
    id: "c:\\users\\vors\\.claude-work",
    path: "C:\\Users\\vors\\.claude-work",
    name: "Work",
    named: false,
    manual: false,
    hidden: false,
    hooks: "installed",
  },
];

/** `~\…` for a folder in the user's home. */
function shortPath(path: string): string {
  const match = /^[A-Za-z]:\\Users\\[^\\]+(\\.*)$/.exec(path);
  return match ? "~" + match[1] : path;
}

const samePath = (a: string, b: string) =>
  a.toLowerCase().replace(/[\\/]+$/, "") === b.toLowerCase().replace(/[\\/]+$/, "");

/** The Claude Code accounts on this PC (#216): each config folder with its
 * name and a way to hide it; a folder Openbar did not find can be added by
 * hand. Whether each holds the hooks is on the Hooks page (#236). */
function ClaudeAccounts() {
  useLocale();
  const saved = useSettings((s) => s.prefs.sessions.claudeAccounts);
  const set = useSettings((s) => s.sessions);
  const [accounts, setAccounts] = useState<ClaudeAccount[] | null>(null);
  const [notAdded, setNotAdded] = useState(false);
  const refresh = useCallback(async () => {
    if (!inTauri) {
      setAccounts(
        DEMO_ACCOUNTS.map((a) => {
          const setting = saved.find((s) => samePath(s.path, a.path));
          return { ...a, name: setting?.name ?? a.name, named: !!setting?.name, hidden: !!setting?.hidden };
        }),
      );
      return;
    }
    setAccounts((await invoke<ClaudeAccount[]>("claude_accounts_status")) ?? []);
  }, [saved]);
  useEffect(() => {
    void refresh();
    // A folder made while the page shows, as by a first session with a new CLAUDE_CONFIG_DIR, joins the list.
    const timer = window.setInterval(() => void refresh(), 5000);
    const onFocus = () => void refresh();
    window.addEventListener("focus", onFocus);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener("focus", onFocus);
    };
  }, [refresh]);

  const change = (account: ClaudeAccount, patch: Partial<ClaudeAccountSetting>) => {
    const list = [...saved];
    const index = list.findIndex((s) => samePath(s.path, account.path));
    const next = {
      ...(index >= 0 ? list[index] : { path: account.path, ...(account.manual ? { manual: true } : {}) }),
      ...patch,
    };
    if (next.name !== undefined && !next.name.trim()) delete next.name;
    if (!next.hidden) delete next.hidden;
    if (index >= 0) list[index] = next;
    else list.push(next);
    set(
      "claudeAccounts",
      list.filter((s) => s.name || s.hidden || s.manual),
    );
  };
  const add = async () => {
    const path = await bridge.sessions.pickFolder();
    if (!path) return;
    const ok = inTauri ? await invoke<boolean>("claude_accounts_can_add", { path }) : true;
    if (!ok) {
      const hidden = saved.find((s) => samePath(s.path, path) && s.hidden);
      if (hidden)
        set(
          "claudeAccounts",
          saved.map((s) => (s === hidden ? { ...s, hidden: undefined } : s)),
        );
      else setNotAdded(true);
      return;
    }
    setNotAdded(false);
    set("claudeAccounts", [...saved, { path, manual: true }]);
  };

  return (
    <Expander
      icon={CircleUser}
      title={t("windows.claudeAccounts.title")}
      state={accounts ? names(accounts.filter((a) => !a.hidden).map((a) => a.name)) : undefined}
      section="accounts"
    >
      <p className="st-note">{t("windows.claudeAccounts.hint")}</p>
      {(accounts ?? []).map((account) => (
        <div key={account.id} className={`st-account-row${account.hidden ? " is-hidden" : ""}`}>
          <div className="st-account-main">
            <div className="st-account-line">
              <input
                key={account.name}
                className="ag-st-input st-account-name"
                defaultValue={account.name}
                placeholder={t("windows.claudeAccounts.namePlaceholder")}
                aria-label={`${t("windows.claudeAccounts.account")} ${account.name}`}
                maxLength={32}
                onBlur={(event) => {
                  const value = event.currentTarget.value.trim();
                  if (value !== account.name) change(account, { name: value || undefined });
                }}
                onKeyDown={(event) => event.key === "Enter" && event.currentTarget.blur()}
              />
              <span className="st-account-path" title={account.path}>
                {shortPath(account.path)}
              </span>
            </div>
            {/* Where its hooks stand is on the Hooks page (#236). */}
            {account.hidden ? <div className="st-account-state">{t("windows.claudeAccounts.hiddenNote")}</div> : null}
          </div>
          {account.manual ? (
            <button
              type="button"
              className="st-account-icon"
              title={t("windows.claudeAccounts.remove")}
              aria-label={`${t("windows.claudeAccounts.remove")} ${account.name}`}
              onClick={() =>
                set(
                  "claudeAccounts",
                  saved.filter((s) => !samePath(s.path, account.path)),
                )
              }
            >
              <MinusCircle size={14} />
            </button>
          ) : (
            <button
              type="button"
              className="st-account-icon"
              title={account.hidden ? t("windows.claudeAccounts.show") : t("windows.claudeAccounts.hide")}
              aria-label={`${account.hidden ? t("windows.claudeAccounts.show") : t("windows.claudeAccounts.hide")} ${account.name}`}
              aria-pressed={account.hidden}
              onClick={() => change(account, { hidden: !account.hidden })}
            >
              {account.hidden ? <Eye size={14} /> : <EyeOff size={14} />}
            </button>
          )}
        </div>
      ))}
      <div className="st-row-actions">
        <Button onClick={() => void add()}>{t("windows.claudeAccounts.add")}</Button>
        {notAdded ? <div className="st-error">{t("windows.claudeAccounts.notAdded")}</div> : null}
      </div>
    </Expander>
  );
}

interface EditorStatus {
  id: string;
  name: string;
  state: "missing" | "outdated" | "current";
}

/** The IDE bridge in each editor found on this PC. */
function EditorExtensions() {
  useLocale();
  const [editors, setEditors] = useState<EditorStatus[] | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [failure, setFailure] = useState<{ id: string; reason: string } | null>(null);
  const refresh = useCallback(async () => {
    setEditors(inTauri ? await invoke<EditorStatus[]>("ide_bridge_status") : []);
  }, []);
  useEffect(() => {
    void refresh();
    // The person may add an editor or remove the extension while the window is open.
    const onFocus = () => void refresh();
    window.addEventListener("focus", onFocus);
    return () => window.removeEventListener("focus", onFocus);
  }, [refresh]);
  // Remove keeps the extension out of that editor: Openbar no longer puts it back (#510).
  const change = async (id: string, install: boolean) => {
    setBusy(id);
    setFailure(null);
    try {
      await invoke(install ? "ide_bridge_install" : "ide_bridge_remove", { id });
    } catch (e) {
      setFailure({ id, reason: String(e) });
    }
    try {
      await refresh();
    } finally {
      setBusy(null);
    }
  };
  return (
    <Expander
      icon={Puzzle}
      title={T.sessions.bridge}
      state={editors ? bridgeSummary(editors, T.sessions.bridgeNoEditors) : undefined}
      section="editors"
    >
      <p className="st-note">{T.sessions.bridgeCaption}</p>
      {editors?.map((editor) => (
        <SubRow
          key={editor.id}
          title={editor.name}
          caption={
            failure?.id === editor.id ? (
              <div className="st-error">{T.sessions.bridgeFailures[failure.reason] ?? failure.reason}</div>
            ) : undefined
          }
        >
          {editor.state === "current" ? (
            <Status tone="ok">{T.sessions.bridgeOn}</Status>
          ) : editor.state === "outdated" ? (
            <Status tone="warn">{T.sessions.bridgeStale}</Status>
          ) : (
            <Status tone="off">{T.sessions.bridgeOff}</Status>
          )}
          {editor.state !== "current" ? (
            <Button
              accent
              onClick={() => void change(editor.id, true)}
              busy={busy === editor.id}
              disabled={busy !== null}
            >
              {editor.state === "outdated" ? T.sessions.bridgeUpdate : T.sessions.bridgeInstall}
            </Button>
          ) : null}
          {editor.state !== "missing" ? (
            <Button onClick={() => void change(editor.id, false)} disabled={busy !== null}>
              {T.sessions.bridgeRemove}
            </Button>
          ) : null}
        </SubRow>
      ))}
    </Expander>
  );
}

/** The editors or IDEs that have the bridge, or that it isn't in any; one that wants an update says so. */
function bridgeSummary(found: readonly { name: string; state: EditorStatus["state"] }[], empty: string): string {
  if (found.length === 0) return empty;
  const stale = found.filter((f) => f.state === "outdated").map((f) => f.name);
  if (stale.length) return `${T.sessions.bridgeStale}: ${names(stale)}`;
  const on = found.filter((f) => f.state === "current").map((f) => f.name);
  return on.length ? `${T.sessions.bridgeOn}: ${names(on)}` : T.sessions.bridgeOff;
}

interface JetBrainsStatus {
  id: string;
  name: string;
  version: string;
  state: "missing" | "current" | "outdated";
  running: boolean;
  pids: number[];
}

/** What a row says after a change; a restart note waits on the IDE processes in `until`. */
interface Note {
  text: string;
  error: boolean;
  until?: number[];
}

/** "PyCharm 2026.3": the name and the release its settings folder belongs to. */
function release(ide: JetBrainsStatus): string {
  const version = ide.version.split(".").slice(0, 2).join(".");
  return version ? `${ide.name} ${version}` : ide.name;
}

/** One row per JetBrains IDE found, each with its own plugins folder (#329). */
function JetBrainsPlugins() {
  useLocale();
  const [ides, setIdes] = useState<JetBrainsStatus[] | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [notes, setNotes] = useState<Record<string, Note>>({});
  const refresh = useCallback(async () => {
    const found = inTauri ? await invoke<JetBrainsStatus[]>("jetbrains_bridge_status") : [];
    setIdes(found);
    // An IDE that restarted or quit since the change has loaded or dropped the plugin.
    setNotes((all) => {
      const done = found.filter((ide) => restartDone(all[ide.id]?.until, ide.pids));
      if (done.length === 0) return all;
      const next = { ...all };
      for (const ide of done) delete next[ide.id];
      return next;
    });
  }, []);
  useEffect(() => {
    void refresh();
    const onFocus = () => void refresh();
    window.addEventListener("focus", onFocus);
    return () => window.removeEventListener("focus", onFocus);
  }, [refresh]);
  // Looks again now and then while a note waits for a restart.
  const waiting = Object.values(notes).some((note) => note.until !== undefined);
  useEffect(() => {
    if (!waiting) return;
    const timer = window.setInterval(() => void refresh(), 3000);
    return () => window.clearInterval(timer);
  }, [waiting, refresh]);
  const change = async (ide: JetBrainsStatus, install: boolean) => {
    setBusy(ide.id);
    let note: Note | null = null;
    try {
      await invoke("jetbrains_bridge_change", { id: ide.id, install });
      // A running IDE loads or drops the plugin when it restarts.
      if (ide.running)
        note = {
          text: install ? T.sessions.jetbrainsRestart(ide.name) : T.sessions.jetbrainsRestartRemoved(ide.name),
          error: false,
          until: ide.pids,
        };
    } catch (e) {
      const reason = String(e);
      note = {
        text:
          reason === "inUse"
            ? T.sessions.jetbrainsInUse(ide.name)
            : reason === "noFolder"
              ? T.sessions.jetbrainsNoFolder
              : reason === "notFound"
                ? T.sessions.bridgeFailures.notFound
                : reason,
        error: true,
      };
    }
    setNotes((all) => {
      const next = { ...all };
      if (note) next[ide.id] = note;
      else delete next[ide.id];
      return next;
    });
    try {
      await refresh();
    } finally {
      setBusy(null);
    }
  };
  return (
    <Expander
      icon={Plug}
      title={T.sessions.jetbrains}
      state={ides ? bridgeSummary(ides, T.sessions.jetbrainsNone) : undefined}
      section="jetbrains"
    >
      <p className="st-note">{T.sessions.jetbrainsCaption}</p>
      {ides?.map((ide) => {
        const note = notes[ide.id];
        return (
          <SubRow
            key={ide.id}
            title={release(ide)}
            caption={note ? <div className={note.error ? "st-error" : undefined}>{note.text}</div> : undefined}
          >
            {ide.state === "current" ? (
              <Status tone="ok">{T.sessions.bridgeOn}</Status>
            ) : ide.state === "outdated" ? (
              <Status tone="warn">{T.sessions.bridgeStale}</Status>
            ) : (
              <Status tone="off">{T.sessions.bridgeOff}</Status>
            )}
            {ide.state !== "current" ? (
              <Button accent onClick={() => void change(ide, true)} busy={busy === ide.id} disabled={busy !== null}>
                {ide.state === "outdated" ? T.sessions.bridgeUpdate : T.sessions.bridgeInstall}
              </Button>
            ) : null}
            {ide.state !== "missing" ? (
              <Button onClick={() => void change(ide, false)} disabled={busy !== null}>
                {T.sessions.jetbrainsRemove}
              </Button>
            ) : null}
          </SubRow>
        );
      })}
    </Expander>
  );
}

/** Agents a plain browser shows as found. */
const DEMO_FOUND = ["gemini", "opencode", "cursor", "grok"];

/** Which of the agents under More agents are on this PC; none until the app answers. */
function useFoundAgents(): ReadonlySet<string> {
  const [found, setFound] = useState<ReadonlySet<string>>(new Set(inTauri ? [] : DEMO_FOUND));
  useEffect(() => {
    if (!inTauri) return;
    let live = true;
    const check = () => {
      type Presence = { agent: string; present: boolean };
      void Promise.all([
        invoke<Presence[]>("sessions_agent_hooks_status"),
        // Cline, Goose and Aider take no hooks, so the first list leaves them out.
        invoke<Presence[]>("onboarding_hookless_agents"),
      ])
        .then((lists) => {
          if (live)
            setFound(
              new Set(
                lists
                  .flat()
                  .filter((a) => a.present)
                  .map((a) => a.agent),
              ),
            );
        })
        .catch(() => undefined);
    };
    check();
    window.addEventListener("focus", check);
    return () => {
      live = false;
      window.removeEventListener("focus", check);
    };
  }, []);
  return found;
}

/** Gemini CLI, Copilot CLI, OpenCode, Cursor and the rest: each found on this
 * PC is connected by itself, and its switch shows it in the list or takes its
 * hooks out. One row that says how many are on; opened, the ones on this PC
 * come first (#615). Where their hooks stand is on the Hooks page (#236). */
function MoreAgents() {
  useLocale();
  const prefs = useSettings((s) => s.prefs.sessions);
  const set = useSettings((s) => s.sessions);
  const { here, others } = foundFirst(useFoundAgents());
  const row = (agent: HookAgent) => (
    <SubRow
      key={agent}
      title={PROVIDER_NAMES[agent]}
      caption={agent === "hermes" ? <HermesCaption shown={prefs[AGENT_PREF[agent]]} /> : undefined}
    >
      <span className="st-agent-mark" aria-hidden>
        <ProviderMark provider={agent} size={14} />
      </span>
      <Toggle
        label={tf("windows.settings.sessions.showAgent", PROVIDER_NAMES[agent])}
        checked={prefs[AGENT_PREF[agent]]}
        onChange={(on) => set(AGENT_PREF[agent], on)}
      />
    </SubRow>
  );
  return (
    <Expander
      icon={Bot}
      title={t("windows.settings.sessions.moreAgents")}
      state={agentsSummary(prefs)}
      section="agents"
    >
      <p className="st-note">{t("windows.settings.sessions.moreAgentsCaption")}</p>
      {here.length ? (
        <>
          <h3 className="st-subheading">{t("windows.settings.agentPages.foundHere")}</h3>
          {here.map(row)}
          <h3 className="st-subheading">{t("windows.settings.agentPages.notFoundHere")}</h3>
        </>
      ) : null}
      {others.map(row)}
    </Expander>
  );
}

/** Under Hermes's switch (#244): Hermes runs a new hook only once the person
 * allowed it in its terminal, and its app and gateway skip one nobody
 * allowed. Read from Hermes's allowlist, never written. */
function HermesCaption({ shown }: { shown: boolean }) {
  useLocale();
  const [waiting, setWaiting] = useState<number | undefined>(undefined);
  useEffect(() => {
    if (!inTauri || !shown) return;
    let live = true;
    void invoke<{ agent: string; waitingApproval?: number }[]>("sessions_agent_hooks_status")
      .then((statuses) => {
        if (live) setWaiting(statuses.find((s) => s.agent === "hermes")?.waitingApproval);
      })
      .catch(() => undefined);
    return () => {
      live = false;
    };
  }, [shown]);
  if (!shown || waiting === undefined) return <>{t("windows.settings.sessions.hermesOff")}</>;
  if (waiting > 0) return <>{tf("windows.settings.sessions.hermesWaiting", String(waiting))}</>;
  return <>{t("windows.settings.sessions.hermesApproved")}</>;
}

/** The Claude app's two switches (#246): its Code tab's sessions, heard
 * through Claude Code's hooks, and Cowork's, read from its files only once
 * turned on. Shown only where the app is installed. */
function ClaudeDesktopAgent() {
  useLocale();
  const prefs = useSettings((s) => s.prefs.sessions);
  const set = useSettings((s) => s.sessions);
  const installed = useClaudeDesktop();
  if (!installed) return null;
  const shown = [
    prefs.claudeDesktop && t("windows.settings.sessions.claudeDesktopCodeTab"),
    prefs.claudeDesktop && prefs.claudeCowork && t("windows.settings.sessions.claudeDesktopCowork"),
  ].filter((s) => s !== false);
  return (
    <Expander icon={AppWindow} title={CLAUDE_DESKTOP} state={shown.length ? names(shown) : off()} section="desktop">
      <SubRow
        title={t("windows.settings.sessions.claudeDesktopCodeTab")}
        caption={t("windows.settings.sessions.claudeDesktopCodeTabCaption")}
      >
        <Toggle
          label={t("windows.settings.sessions.claudeDesktopCodeTab")}
          checked={prefs.claudeDesktop}
          onChange={(on) => set("claudeDesktop", on)}
        />
      </SubRow>
      <SubRow
        title={t("windows.settings.sessions.claudeDesktopCowork")}
        caption={t("windows.settings.sessions.claudeDesktopCoworkCaption")}
      >
        <Toggle
          label={t("windows.settings.sessions.claudeDesktopCowork")}
          checked={prefs.claudeCowork && prefs.claudeDesktop}
          disabled={!prefs.claudeDesktop}
          onChange={(on) => set("claudeCowork", on)}
        />
      </SubRow>
    </Expander>
  );
}

/** Where every agent's hooks stand, in a line, and the page that checks and
 * fixes them (#236). */
function HooksLink() {
  useLocale();
  const [caption, setCaption] = useState<string | undefined>(undefined);
  useEffect(() => {
    const refresh = async () => {
      if (!inTauri) return setCaption(linkCaption(3, 1));
      const rows = await invoke<HookRow[]>("hooks_page_status").catch(() => null);
      if (rows) {
        const { working, attention } = summary(rows);
        setCaption(linkCaption(working, attention));
      }
    };
    void refresh();
    window.addEventListener("focus", refresh);
    let off: (() => void) | undefined;
    let gone = false;
    if (inTauri) {
      void import("@tauri-apps/api/event").then(({ listen }) =>
        listen("hooks://changed", () => void refresh()).then((f) => (gone ? f() : (off = f))),
      );
    }
    return () => {
      gone = true;
      window.removeEventListener("focus", refresh);
      off?.();
    };
  }, []);
  return (
    <Row icon={Link2} title={t("windows.hooks.title")} caption={caption}>
      <Button onClick={() => openSettingsPage("hooks")}>{t("windows.hooks.open")}</Button>
    </Row>
  );
}

/** How a host stands (sessions/remote.rs `State`). */
type RemoteState =
  | { state: "connecting" }
  | { state: "connected"; hasClient: boolean; hooksInstalled: boolean }
  | { state: "disconnected"; reason: string };

interface RemoteHostStatus {
  alias: string;
  state: RemoteState | null;
  busy: boolean;
  failure: string | null;
}

/** An alias ssh takes as a destination and never as an option (sessions/remote.rs). */
export function isValidAlias(alias: string): boolean {
  return alias.length > 0 && alias.length <= 255 && !alias.startsWith("-") && /^[A-Za-z0-9._\-@:[\]%]+$/.test(alias);
}

export function remoteStateText(state: RemoteState | null): string {
  if (!state || state.state === "connecting") return t("windows.settings.sessions.remoteConnecting");
  if (state.state === "disconnected") return tf("windows.settings.sessions.remoteDisconnected", state.reason);
  if (state.hooksInstalled) return t("windows.settings.sessions.remoteReady");
  return state.hasClient
    ? t("windows.settings.sessions.remoteNotSetUp")
    : t("windows.settings.sessions.remoteNoClient");
}

/** Sessions on machines reached over SSH: the switch, the hosts by their
 * ssh config alias, and setting a host up or taking Openbar off it, each
 * asked first, in place. */
function RemoteHosts() {
  useLocale();
  const prefs = useSettings((s) => s.prefs.sessions);
  const set = useSettings((s) => s.sessions);
  const [statuses, setStatuses] = useState<RemoteHostStatus[]>([]);
  const [draft, setDraft] = useState("");
  const [invalid, setInvalid] = useState(false);
  const [confirming, setConfirming] = useState<{ alias: string; install: boolean } | null>(null);
  const hosts = prefs.remoteHosts;
  const enabled = prefs.remoteHostsEnabled;
  const refresh = useCallback(async () => {
    if (!inTauri) {
      setStatuses(
        hosts.map((alias) => ({
          alias,
          state: { state: "connected", hasClient: true, hooksInstalled: false },
          busy: false,
          failure: null,
        })),
      );
      return;
    }
    setStatuses(await invoke<RemoteHostStatus[]>("sessions_remote_hosts_status", { hosts }));
  }, [hosts]);
  useEffect(() => {
    if (!enabled) return;
    void refresh();
    const timer = window.setInterval(() => void refresh(), 2000);
    let off: (() => void) | undefined;
    if (inTauri) {
      void import("@tauri-apps/api/event").then(({ listen }) =>
        listen("sessions-remote-hosts", () => void refresh()).then((f) => (off = f)),
      );
    }
    return () => {
      window.clearInterval(timer);
      off?.();
    };
  }, [enabled, refresh]);
  const add = () => {
    const alias = draft.trim();
    if (!isValidAlias(alias)) {
      setInvalid(alias.length > 0);
      return;
    }
    setInvalid(false);
    setDraft("");
    if (!hosts.includes(alias)) set("remoteHosts", [...hosts, alias]);
  };
  const change = async (alias: string, install: boolean) => {
    setConfirming(null);
    try {
      if (inTauri) await invoke("sessions_remote_hosts_change", { alias, install });
    } catch {
      // The failure is shown with the host's status.
    }
    void refresh();
  };
  return (
    <Expander
      icon={Server}
      title={t("windows.settings.sessions.remoteTitle")}
      state={enabled ? names(hosts) : undefined}
      section="remote"
      control={
        <Toggle
          label={t("windows.settings.sessions.remoteTitle")}
          checked={enabled}
          onChange={(on) => set("remoteHostsEnabled", on)}
        />
      }
    >
      <p className="st-note">{t("windows.settings.sessions.remoteCaption")}</p>
      {enabled
        ? hosts.map((alias) => {
            const status = statuses.find((s) => s.alias === alias);
            const state = status?.state ?? null;
            const connected = state?.state === "connected" ? state : null;
            const asking = confirming?.alias === alias ? confirming : null;
            return (
              <SubRow
                key={alias}
                title={alias}
                caption={
                  <>
                    {remoteStateText(state)}
                    {status?.failure ? <div className="st-error">{status.failure}</div> : null}
                    {asking ? (
                      <div className="st-remote-confirm">
                        {tf(
                          asking.install
                            ? "windows.settings.sessions.remoteConfirmSetUp"
                            : "windows.settings.sessions.remoteConfirmRemove",
                          alias,
                        )}
                      </div>
                    ) : null}
                  </>
                }
              >
                {asking ? (
                  <>
                    <Button accent onClick={() => void change(alias, asking.install)}>
                      {asking.install
                        ? t("windows.settings.sessions.remoteSetUp")
                        : t("windows.settings.sessions.remoteRemoveHooks")}
                    </Button>
                    <Button onClick={() => setConfirming(null)}>{t("windows.settings.sessions.remoteCancel")}</Button>
                  </>
                ) : connected && (connected.hooksInstalled || connected.hasClient) ? (
                  <Button
                    busy={status?.busy}
                    onClick={() => setConfirming({ alias, install: !connected.hooksInstalled })}
                  >
                    {connected.hooksInstalled
                      ? t("windows.settings.sessions.remoteRemoveHooks")
                      : t("windows.settings.sessions.remoteSetUp")}
                  </Button>
                ) : null}
                {asking ? null : (
                  <Button
                    onClick={() =>
                      set(
                        "remoteHosts",
                        hosts.filter((h) => h !== alias),
                      )
                    }
                  >
                    {t("windows.settings.sessions.remoteDelete")}
                  </Button>
                )}
              </SubRow>
            );
          })
        : null}
      {enabled ? (
        <SubRow
          title={t("windows.settings.sessions.remoteAdd")}
          caption={invalid ? <div className="st-error">{t("windows.settings.sessions.remoteInvalid")}</div> : undefined}
        >
          <input
            className="ag-st-input st-remote-input"
            type="text"
            value={draft}
            placeholder={t("windows.settings.sessions.remotePlaceholder")}
            aria-label={t("windows.settings.sessions.remotePlaceholder")}
            spellCheck={false}
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => e.key === "Enter" && add()}
          />
          <Button onClick={add} disabled={!draft.trim()}>
            {t("windows.settings.sessions.remoteAddButton")}
          </Button>
        </SubRow>
      ) : null}
    </Expander>
  );
}

/** The speech model on this PC; a stand-in outside the app. */
function useVoiceModel() {
  const [model, setModel] = useState<VoiceModel | null>(null);
  useEffect(() => {
    if (!inTauri) {
      setModel({ phase: "missing", downloaded: 0, size: 59_707_625, error: null });
      return;
    }
    void bridge.voice.model().then((m) => m && setModel(m));
    const off = bridge.voice.onModel(setModel);
    return () => void off.then((f) => f());
  }, []);
  const megabytes = (bytes: number) => `${Math.round(bytes / 1_000_000)} MB`;
  return {
    model,
    megabytes,
    download: () => void bridge.voice.downloadModel().then((m) => m && setModel(m)),
    remove: () => void bridge.voice.deleteModel().then((m) => m && setModel(m)),
  };
}

/** Languages whisper's model hears well, named in the app's language. */
const VOICE_LANGUAGES = [
  "en",
  "de",
  "es",
  "fr",
  "it",
  "ja",
  "ko",
  "pt",
  "ru",
  "sk",
  "tr",
  "uk",
  "zh",
  "pl",
  "nl",
  "cs",
  "sv",
];

function VoiceReplies({
  prefs,
  set,
}: {
  prefs: SessionPrefs;
  set: <K extends keyof SessionPrefs>(key: K, value: SessionPrefs[K]) => void;
}) {
  useLocale();
  const voice = useVoiceModel();
  const [shortcutError, setShortcutError] = useState<string | null>(null);
  const names = new Intl.DisplayNames([getLanguage()], { type: "language" });
  const languages = [
    { value: "", label: t("windows.settings.sessions.voiceLanguageApp") },
    { value: "auto", label: t("windows.settings.sessions.voiceLanguageAuto") },
    ...VOICE_LANGUAGES.map((code) => ({ value: code, label: names.of(code) ?? code })).sort((a, b) =>
      a.label.localeCompare(b.label),
    ),
  ];
  const model = voice.model;
  const modelState =
    model &&
    (model.phase === "ready"
      ? t("windows.settings.sessions.voiceModelReady")
      : model.phase === "downloading"
        ? tf(
            "windows.settings.sessions.voiceModelDownloading",
            `${Math.floor((model.downloaded / Math.max(1, model.size)) * 100)}%`,
          )
        : t("windows.settings.sessions.voiceModelMissing"));
  return (
    <Expander
      icon={Mic}
      title={t("windows.settings.sessions.voice")}
      state={
        prefs.voiceReplies && modelState ? `${t("windows.settings.sessions.voiceModel")}: ${modelState}` : undefined
      }
      section="voice"
      control={
        <Toggle
          label={t("windows.settings.sessions.voice")}
          checked={prefs.voiceReplies}
          onChange={(on) => set("voiceReplies", on)}
        />
      }
    >
      <p className="st-note">{t("windows.settings.sessions.voiceCaption")}</p>
      {prefs.voiceReplies ? (
        <>
          <SubRow
            title={t("windows.settings.sessions.voiceModel")}
            caption={
              <>
                {t("windows.settings.sessions.voiceModelCaption")}
                {model?.phase === "failed" && model.error ? (
                  <div className="st-error">{tf("windows.settings.sessions.voiceModelFailed", model.error)}</div>
                ) : null}
              </>
            }
          >
            {model?.phase === "ready" ? (
              <>
                <Status tone="ok">{modelState}</Status>
                <Button onClick={voice.remove}>{t("windows.settings.sessions.voiceModelDelete")}</Button>
              </>
            ) : model?.phase === "downloading" ? (
              <Status tone="warn">{modelState}</Status>
            ) : model ? (
              <>
                <Status tone="off">{modelState}</Status>
                <Button accent onClick={voice.download}>
                  {tf("windows.settings.sessions.voiceModelDownload", voice.megabytes(model.size))}
                </Button>
              </>
            ) : null}
          </SubRow>
          <SubRow title={t("windows.settings.sessions.voiceLanguage")}>
            <Select
              label={t("windows.settings.sessions.voiceLanguage")}
              value={prefs.voiceLanguage}
              options={languages}
              onChange={(value) => set("voiceLanguage", value)}
            />
          </SubRow>
          <SubRow
            title={t("windows.settings.sessions.voiceShortcut")}
            caption={
              <>
                {t("windows.settings.sessions.voiceShortcutCaption")}
                {shortcutError ? <div className="st-error">{shortcutError}</div> : null}
              </>
            }
          >
            {prefs.voiceShortcutEnabled ? (
              <div className="st-island-shortcut">
                <span className="st-keys" aria-label={t("windows.settings.configuredShortcut")}>
                  {formatAccelerator(prefs.voiceShortcut)
                    .split("+")
                    .map((key, i) => (
                      <kbd key={i}>{key}</kbd>
                    ))}
                </span>
                <ShortcutField
                  className="st-button st-shortcut"
                  label={t("windows.settings.sessions.voiceShortcut")}
                  actionLabel={T.behavior.shortcutChange}
                  recordingLabel={T.behavior.shortcutPressKeys}
                  value={prefs.voiceShortcut}
                  onRecording={(on) => {
                    if (on) setShortcutError(null);
                  }}
                  onInvalid={() => setShortcutError(T.behavior.shortcutInvalid)}
                  onError={(e) => setShortcutError(String(e))}
                  onChange={(accelerator) => {
                    if (accelerator === useSettings.getState().prefs.island.shortcut) {
                      setShortcutError(t("windows.settings.sessions.voiceShortcutTaken"));
                      return;
                    }
                    set("voiceShortcut", accelerator);
                  }}
                />
              </div>
            ) : null}
            <Toggle
              label={t("windows.settings.sessions.voiceShortcut")}
              checked={prefs.voiceShortcutEnabled}
              onChange={(on) => set("voiceShortcutEnabled", on)}
            />
          </SubRow>
          <SubRow
            title={t("windows.settings.sessions.voiceSendOnStop")}
            caption={t("windows.settings.sessions.voiceSendOnStopCaption")}
          >
            <Toggle
              label={t("windows.settings.sessions.voiceSendOnStop")}
              checked={prefs.voiceSendOnStop}
              onChange={(on) => set("voiceSendOnStop", on)}
            />
          </SubRow>
        </>
      ) : null}
    </Expander>
  );
}

type CodexStatus = "connected" | "notRunning" | "notFound";

/** Whether the island hears Codex now; checked again when the window comes back. */
function useCodexStatus(): CodexStatus | null {
  const [status, setStatus] = useState<CodexStatus | null>(null);
  useEffect(() => {
    const check = () =>
      inTauri ? void invoke<CodexStatus>("sessions_codex_status").then(setStatus) : setStatus("notRunning");
    check();
    window.addEventListener("focus", check);
    return () => window.removeEventListener("focus", check);
  }, []);
  return status;
}

type Set = <K extends keyof SessionPrefs>(key: K, value: SessionPrefs[K]) => void;

/** The island, the tray or both, and what the island does by itself. First, as on the Mac (#331). */
function WhereSessionsShow({ prefs, set }: { prefs: SessionPrefs; set: Set }) {
  useLocale();
  return (
    <Expander
      icon={PanelTop}
      title={t("windows.settings.agentPages.whereTitle")}
      state={placementSummary(prefs)}
      section="placement"
      defaultOpen
    >
      <SubRow
        title={t("windows.settings.sessions.placement")}
        caption={t("windows.settings.sessions.placementCaption")}
      >
        <Segmented<SessionsPlacement>
          label={t("windows.settings.sessions.placement")}
          value={prefs.placement}
          options={[
            { value: "island", label: t("windows.settings.sessions.placementIsland") },
            { value: "tray", label: t("windows.settings.sessions.placementTray") },
            { value: "both", label: t("windows.settings.sessions.placementBoth") },
          ]}
          onChange={(v) => set("placement", v)}
        />
      </SubRow>
      {prefs.placement !== "island" ? (
        <SubRow
          title={t("windows.settings.sessions.trayOpensPanel")}
          caption={t("windows.settings.sessions.trayOpensPanelCaption")}
        >
          <Toggle
            label={t("windows.settings.sessions.trayOpensPanel")}
            checked={prefs.trayOpensPanel}
            onChange={(on) => set("trayOpensPanel", on)}
          />
        </SubRow>
      ) : null}
      {/* The strip and opening by itself are the island's alone (#331). */}
      {prefs.placement !== "tray" ? (
        <>
          <SubRow title={T.sessions.live} caption={T.sessions.liveCaption}>
            <Toggle label={T.sessions.live} checked={prefs.live} onChange={(on) => set("live", on)} />
          </SubRow>
          <SubRow title={T.sessions.autoExpand} caption={T.sessions.autoExpandCaption}>
            <Toggle label={T.sessions.autoExpand} checked={prefs.autoExpand} onChange={(on) => set("autoExpand", on)} />
          </SubRow>
        </>
      ) : null}
    </Expander>
  );
}

/** What the list holds and what each row shows. */
function SessionList({ prefs, set }: { prefs: SessionPrefs; set: Set }) {
  useLocale();
  return (
    <Expander
      icon={List}
      title={t("windows.settings.agentPages.listTitle")}
      state={listSummary(prefs)}
      section="list"
      defaultOpen
    >
      <SubRow title={T.sessions.grouping} caption={T.sessions.groupingCaption}>
        <Segmented<Grouping>
          label={T.sessions.grouping}
          value={prefs.grouping}
          options={[
            { value: "none", label: T.sessions.groupNone },
            { value: "project", label: T.sessions.groupByProject },
            { value: "agent", label: T.sessions.groupByAgent },
          ]}
          onChange={(v) => set("grouping", v)}
        />
      </SubRow>
      <SubRow title={T.sessions.recent} caption={T.sessions.recentCaption}>
        <Toggle label={T.sessions.recent} checked={prefs.recentEnabled} onChange={(on) => set("recentEnabled", on)} />
      </SubRow>
      {prefs.recentEnabled ? (
        <SubRow title={T.sessions.recentDays}>
          <Select<string>
            label={T.sessions.recentDays}
            value={String(prefs.recentDays)}
            options={recentDayChoices(prefs.recentDays).map((n) => ({
              value: String(n),
              label: T.sessions.recentDaysValue(n),
            }))}
            onChange={(v) => set("recentDays", Number(v))}
          />
        </SubRow>
      ) : null}
      <SubRow title={T.sessions.progressStyle} caption={T.sessions.progressStyleCaption}>
        <Segmented<ProgressStyle>
          label={T.sessions.progressStyle}
          value={prefs.progressStyle}
          options={[
            { value: "ring", label: T.sessions.progressRing },
            { value: "dots", label: T.sessions.progressDots },
            { value: "bar", label: T.sessions.progressBar },
          ]}
          onChange={(v) => set("progressStyle", v)}
        />
      </SubRow>
      <SubRow title={T.sessions.contextUse} caption={T.sessions.contextUseCaption}>
        <Toggle label={T.sessions.contextUse} checked={prefs.contextUse} onChange={(on) => set("contextUse", on)} />
      </SubRow>
      <SubRow title={T.sessions.limits} caption={T.sessions.limitsCaption}>
        <Toggle label={T.sessions.limits} checked={prefs.limits} onChange={(on) => set("limits", on)} />
      </SubRow>
      <SubRow title={T.sessions.buddies} caption={T.sessions.buddiesCaption}>
        <Toggle label={T.sessions.buddies} checked={prefs.buddies} onChange={(on) => set("buddies", on)} />
      </SubRow>
      <SubRow title={T.sessions.previews} caption={T.sessions.previewsCaption}>
        <Toggle label={T.sessions.previews} checked={prefs.previews} onChange={(on) => set("previews", on)} />
      </SubRow>
      <ShortSummaryRow prefs={prefs} set={set} />
      <SubRow title={T.sessions.awayCard} caption={T.sessions.awayCardCaption}>
        <Toggle label={T.sessions.awayCard} checked={prefs.awayCard} onChange={(on) => set("awayCard", on)} />
      </SubRow>
      {prefs.awayCard ? (
        <SubRow title={T.sessions.awayMinutes}>
          <Select<string>
            label={T.sessions.awayMinutes}
            value={String(prefs.awayMinutes)}
            options={AWAY_MINUTES.map((n) => ({ value: String(n), label: T.sessions.awayMinutesValue(n) }))}
            onChange={(v) => set("awayMinutes", Number(v))}
          />
        </SubRow>
      ) : null}
    </Expander>
  );
}

/** Keep the computer awake while an agent works (#443), and continue after the limit resets (#511). */
function KeepGoing({ prefs, set }: { prefs: SessionPrefs; set: Set }) {
  useLocale();
  return (
    <Expander
      icon={RefreshCw}
      title={t("windows.settings.agentPages.keepGoing")}
      state={keepGoingSummary(prefs)}
      section="going"
    >
      <SubRow title={t("keepAwakeAutomation.agentWorkToggle")} caption={t("keepAwakeAutomation.agentWorkCaption")}>
        <Toggle
          label={t("keepAwakeAutomation.agentWorkToggle")}
          checked={prefs.keepAwakeWhileAgentsWork}
          onChange={(on) => set("keepAwakeWhileAgentsWork", on)}
        />
      </SubRow>
      <ContinueAfterLimitRows prefs={prefs} set={set} />
    </Expander>
  );
}

/** Codex needs nothing installed: only whether the island hears it. */
function CodexRow() {
  useLocale();
  const codex = useCodexStatus();
  return (
    <Expander
      icon={Terminal}
      title={t("windows.settings.codex")}
      section="codex"
      control={
        codex === "connected" ? (
          <Status tone="ok">{T.sessions.codexConnected}</Status>
        ) : codex === "notRunning" ? (
          <Status tone="off">{T.sessions.codexNotRunning}</Status>
        ) : codex === "notFound" ? (
          <Status tone="off">{T.sessions.codexNotFound}</Status>
        ) : undefined
      }
    >
      <p className="st-note">{T.sessions.codexCaption}</p>
    </Expander>
  );
}

export function SessionsSettings() {
  useLocale();
  const prefs = useSettings((s) => s.prefs.sessions);
  const set = useSettings((s) => s.sessions);
  return (
    <Page title={t("module.sessions")} lead={T.sessions.lead}>
      <SessionsOff />
      <Group dense>
        <WhereSessionsShow prefs={prefs} set={set} />
        <SessionList prefs={prefs} set={set} />
        <SessionSounds prefs={prefs} set={set} />
        <SessionReminders prefs={prefs} set={set} />
        <QuietFolders prefs={prefs} set={set} />
        <QuietHours prefs={prefs} set={set} />
        <KeepGoing prefs={prefs} set={set} />
        <VoiceReplies prefs={prefs} set={set} />
      </Group>
      <Group title={t("windows.settings.agentPages.connections")} dense>
        <HooksLink />
        <ClaudeAccounts />
        <CodexRow />
        <ClaudeDesktopAgent />
        <MoreAgents />
        <EditorExtensions />
        <JetBrainsPlugins />
        <RemoteHosts />
        <Containers />
        <Wsl />
      </Group>
    </Page>
  );
}

/** Under Content, Sessions keeps its switch and its place in the island; everything else is a click away (#615). */
export function SessionsLink() {
  useLocale();
  return (
    <SubRow
      title={t("windows.settings.agentPages.allOptions")}
      caption={t("windows.settings.agentPages.allOptionsCaption")}
    >
      <Button onClick={() => openSettingsPage("sessions")}>{t("windows.settings.agentPages.openSessions")}</Button>
    </SubRow>
  );
}
