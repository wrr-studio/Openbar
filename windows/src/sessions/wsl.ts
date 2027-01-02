// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

/** WSL distributions (issue #657; sessions/wsl.rs). Their sessions carry
 * `wsl:<user>:<distribution>` where an SSH host's carry its alias, the user
 * empty for the distribution's default one. */

export const WSL_PREFIX = "wsl:";

/** A distribution added in Settings, as the prefs keep it. */
export interface WslTarget {
  name: string;
  /** Another user than the distribution's default one. */
  user?: string;
  /** Set up went in and Remove hasn't since: what to say while it isn't connected. */
  setUp?: boolean;
}

/** A distribution Windows has, as sessions_wsl_list gives it. */
export interface WslDistribution {
  name: string;
  version: number;
  default: boolean;
}

export function isWsl(alias: string): boolean {
  return alias.startsWith(WSL_PREFIX);
}

export function wslAlias(target: Pick<WslTarget, "name" | "user">): string {
  return `${WSL_PREFIX}${target.user ?? ""}:${target.name}`;
}

/** The distribution's name, with the user when it isn't the default one. */
export function wslTitle(alias: string): string {
  const rest = alias.slice(WSL_PREFIX.length);
  const at = rest.indexOf(":");
  if (!isWsl(alias) || at < 0) return alias;
  const user = rest.slice(0, at);
  const name = rest.slice(at + 1);
  return user ? `${name} (${user})` : name;
}

/** The distribution in a key, without the user. */
export function wslDistribution(alias: string): string {
  return wslTitle(wslAlias({ name: alias.slice(alias.indexOf(":", WSL_PREFIX.length) + 1) }));
}

/** The distribution whose own files a Windows path names: `\\wsl.localhost\Ubuntu\home\me`. */
export function wslShare(path: string): string | null {
  return /^[\\/]{2}wsl(?:\.localhost|\$)[\\/]([^\\/]+)/i.exec(path)?.[1] ?? null;
}
