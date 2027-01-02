// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

// Settings > Sessions > WSL (issue #657): the switch, the distributions
// Windows has to add, how each added one stands, and setting one up or taking
// Openbar out of it, asked first in place. Shown only where there is one.

import { SquareTerminal } from "lucide-react";
import { invoke } from "@tauri-apps/api/core";
import { useCallback, useEffect, useState } from "react";
import { t, tf, useLocale } from "../i18n";
import { inTauri } from "../shared/bridge";
import { type WslDistribution, type WslTarget, wslAlias, wslTitle } from "../sessions/wsl";
import { useSettings } from "./state";
import { Button, Expander, SubRow, Toggle } from "./ui";
import { names } from "./agentPages";

/** How a distribution's link stands (sessions/remote.rs `State`). */
export type WslState =
  | { state: "connecting" }
  | { state: "connected"; hooksInstalled: boolean }
  | { state: "disconnected"; reason: string }
  | { state: "notRunning"; hooksInstalled?: boolean }
  | { state: "resting"; hooksInstalled?: boolean };

interface WslStatus {
  alias: string;
  state: WslState | null;
  busy: boolean;
  failure: string | null;
  /** Other users Claude Code or Codex runs as there. */
  users?: string[];
}

/** Whether Openbar's hooks are in, as last seen; by what Settings remembers before that. */
export function hooksIn(state: WslState | null, target: WslTarget): boolean {
  const seen = state && "hooksInstalled" in state ? state.hooksInstalled : undefined;
  return seen ?? target.setUp ?? false;
}

export function wslStateText(state: WslState | null, target: WslTarget): string {
  switch (state?.state) {
    case "connected":
      if (state.hooksInstalled) return t("windows.settings.sessions.remoteReady");
      return target.setUp ? t("windows.settings.sessions.wslHooksGone") : t("windows.settings.sessions.remoteNotSetUp");
    case "notRunning":
      return t("windows.settings.sessions.wslNotRunning");
    case "resting":
      return t("windows.settings.sessions.wslResting");
    case "disconnected":
      return tf("windows.settings.sessions.remoteDisconnected", state.reason);
    default:
      return t("windows.settings.sessions.remoteConnecting");
  }
}

/** What can be added: each distribution, and each other user an agent was seen running as. */
export function addable(
  installed: readonly WslDistribution[],
  targets: readonly WslTarget[],
  statuses: readonly { alias: string; users?: string[] }[],
): WslTarget[] {
  const taken = new Set(targets.map(wslAlias));
  const found: WslTarget[] = installed.map(({ name }) => ({ name }));
  for (const target of targets) {
    // Only the default user's look tells who the others are.
    if (target.user || !installed.some((d) => d.name === target.name)) continue;
    const users = statuses.find((s) => s.alias === wslAlias(target))?.users ?? [];
    for (const user of users) found.push({ name: target.name, user });
  }
  return found.filter((target) => {
    const alias = wslAlias(target);
    if (taken.has(alias)) return false;
    taken.add(alias);
    return true;
  });
}

export function Wsl() {
  useLocale();
  const prefs = useSettings((s) => s.prefs.sessions);
  const set = useSettings((s) => s.sessions);
  const [installed, setInstalled] = useState<WslDistribution[]>([]);
  const [statuses, setStatuses] = useState<WslStatus[]>([]);
  const [confirming, setConfirming] = useState<{ alias: string; install: boolean } | null>(null);
  const enabled = prefs.wslEnabled;
  const targets = prefs.wslDistributions;
  // One removed from Windows leaves the page, and comes back if it does.
  const shown = targets.filter((target) => installed.some((d) => d.name === target.name));
  const key = targets.map(wslAlias).join("\n");
  const refresh = useCallback(async () => {
    if (!inTauri) return;
    const hosts = key ? key.split("\n") : [];
    setInstalled(await invoke<WslDistribution[]>("sessions_wsl_list"));
    setStatuses(hosts.length ? await invoke<WslStatus[]>("sessions_remote_hosts_status", { hosts }) : []);
  }, [key]);
  useEffect(() => {
    void refresh();
    if (!enabled) return;
    const timer = window.setInterval(() => void refresh(), 2000);
    let off: (() => void) | undefined;
    let gone = false;
    if (inTauri) {
      void import("@tauri-apps/api/event").then(({ listen }) =>
        listen("sessions-remote-hosts", () => void refresh()).then((f) => (gone ? f() : (off = f))),
      );
    }
    return () => {
      gone = true;
      window.clearInterval(timer);
      off?.();
    };
  }, [enabled, refresh]);
  const change = async (target: WslTarget, install: boolean) => {
    setConfirming(null);
    const alias = wslAlias(target);
    try {
      await invoke("sessions_remote_hosts_change", { alias, install });
      set(
        "wslDistributions",
        useSettings
          .getState()
          .prefs.sessions.wslDistributions.map((t) =>
            wslAlias(t) === alias ? { ...t, setUp: install || undefined } : t,
          ),
      );
    } catch {
      // The failure is shown with the distribution's status.
    }
    void refresh();
  };
  if (!installed.length) return null;
  return (
    <Expander
      icon={SquareTerminal}
      title={t("windows.settings.sessions.wslTitle")}
      state={enabled ? names(shown.map((target) => wslTitle(wslAlias(target)))) : undefined}
      section="wsl"
      control={
        <Toggle
          label={t("windows.settings.sessions.wslTitle")}
          checked={enabled}
          onChange={(on) => set("wslEnabled", on)}
        />
      }
    >
      <p className="st-note">{t("windows.settings.sessions.wslCaption")}</p>
      {enabled
        ? shown.map((target) => {
            const alias = wslAlias(target);
            const title = wslTitle(alias);
            const status = statuses.find((s) => s.alias === alias);
            const state = status?.state ?? null;
            const asking = confirming?.alias === alias ? confirming : null;
            const hooks = hooksIn(state, target);
            const gone = state?.state === "connected" && !state.hooksInstalled && !!target.setUp;
            const settled = state !== null && state.state !== "connecting";
            return (
              <SubRow
                key={alias}
                title={title}
                caption={
                  <>
                    <span className={gone ? "st-warning" : undefined}>{wslStateText(state, target)}</span>
                    {status?.failure ? <div className="st-error">{status.failure}</div> : null}
                    {asking ? (
                      <div className="st-remote-confirm">
                        {tf(
                          asking.install
                            ? "windows.settings.sessions.wslConfirmSetUp"
                            : "windows.settings.sessions.containersConfirmRemove",
                          title,
                        )}
                        {state?.state === "notRunning" ? ` ${t("windows.settings.sessions.wslStarts")}` : null}
                      </div>
                    ) : null}
                  </>
                }
              >
                {asking ? (
                  <>
                    <Button accent onClick={() => void change(target, asking.install)}>
                      {asking.install
                        ? t("windows.settings.sessions.remoteSetUp")
                        : t("windows.settings.sessions.wslRemoveHooks")}
                    </Button>
                    <Button onClick={() => setConfirming(null)}>{t("windows.settings.sessions.remoteCancel")}</Button>
                  </>
                ) : (
                  <>
                    {settled ? (
                      <Button busy={status?.busy} onClick={() => setConfirming({ alias, install: !hooks })}>
                        {hooks
                          ? t("windows.settings.sessions.wslRemoveHooks")
                          : gone
                            ? t("windows.settings.sessions.containersSetUpAgain")
                            : t("windows.settings.sessions.remoteSetUp")}
                      </Button>
                    ) : null}
                    <Button
                      once
                      onClick={() =>
                        set(
                          "wslDistributions",
                          targets.filter((t) => wslAlias(t) !== alias),
                        )
                      }
                    >
                      {t("windows.settings.sessions.containersDelete")}
                    </Button>
                  </>
                )}
              </SubRow>
            );
          })
        : null}
      {enabled
        ? addable(installed, targets, statuses).map((target) => {
            const distribution = installed.find((d) => d.name === target.name);
            const kind = `WSL ${distribution?.version ?? 2}`;
            return (
              <SubRow
                key={`add ${wslAlias(target)}`}
                title={wslTitle(wslAlias(target))}
                caption={
                  target.user
                    ? t("windows.settings.sessions.wslOtherUser")
                    : distribution?.default
                      ? `${kind} · ${t("windows.settings.sessions.wslDefault")}`
                      : kind
                }
              >
                <Button once onClick={() => set("wslDistributions", [...targets, target])}>
                  {t("windows.settings.sessions.containersAdd")}
                </Button>
              </SubRow>
            );
          })
        : null}
    </Expander>
  );
}
