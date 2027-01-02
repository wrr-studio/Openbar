// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { describe, expect, it } from "vitest";
import { addable, hooksIn, type WslState, wslStateText } from "../settings/Wsl";
import { hostTitle, isContainer } from "./containers";
import { demoSnapshot } from "./demo";
import { groupSessions } from "./groups";
import { folderOf } from "./quiet";
import type { Session } from "./types";
import { isWsl, wslAlias, wslShare, wslTitle } from "./wsl";

const base = demoSnapshot().sessions[0]!;
const at = (over: Partial<Session> & Pick<Session, "id">): Session => ({
  ...base,
  permission: undefined,
  phase: "idle",
  remote: undefined,
  ...over,
});

describe("WSL distributions (#657)", () => {
  it("are named as Windows names them, with a user that isn't the default one", () => {
    expect(wslAlias({ name: "Ubuntu" })).toBe("wsl::Ubuntu");
    expect(wslTitle("wsl::Ubuntu")).toBe("Ubuntu");
    expect(wslTitle(wslAlias({ name: "Ubuntu", user: "ada" }))).toBe("Ubuntu (ada)");
    expect(wslTitle("wsl::Zażółć gęślą: 2")).toBe("Zażółć gęślą: 2");
    expect(hostTitle("wsl::Ubuntu-24.04")).toBe("Ubuntu-24.04");
    expect(hostTitle("devbox")).toBe("devbox");
    expect(isWsl("devbox") || isWsl("container:name:x") || isContainer("wsl::Ubuntu")).toBe(false);
  });

  it("group one folder seen from both sides as one project", () => {
    const groups = groupSessions(
      [
        at({ id: "1", project: "app", cwd: "C:\\code\\app" }),
        at({ id: "2", project: "app", cwd: "/mnt/c/code/app", remote: "wsl::Ubuntu", windowsFolder: "C:\\code\\app" }),
        at({ id: "3", project: "app", cwd: "/home/ada/app", remote: "wsl::Ubuntu" }),
        at({ id: "4", project: "app", cwd: "\\\\wsl.localhost\\Ubuntu\\home\\ada\\app" }),
      ],
      "project",
    );
    expect(groups.map((g) => [g.remote ?? "", g.sessions.map((s) => s.id)])).toEqual([
      ["", ["1", "2"]],
      ["wsl::Ubuntu", ["3", "4"]],
    ]);
  });

  it("group a distribution's folder whichever user its sessions run as", () => {
    const groups = groupSessions(
      [
        at({ id: "1", project: "app", cwd: "/home/ada/app", remote: "wsl:ada:Ubuntu" }),
        at({ id: "2", project: "app", cwd: "\\\\wsl$\\ubuntu\\home\\ada\\app" }),
      ],
      "project",
    );
    expect(groups.map((g) => g.sessions.map((s) => s.id))).toEqual([["1", "2"]]);
  });

  it("read the distribution out of a share's path", () => {
    expect(wslShare("\\\\wsl$\\Debian\\root")).toBe("Debian");
    expect(wslShare("//wsl.localhost/Ubuntu/home")).toBe("Ubuntu");
    expect(wslShare("C:\\wsl$\\x")).toBeNull();
    expect(wslShare("\\\\server\\share")).toBeNull();
  });

  it("quiet a folder on a Windows drive for both sides", () => {
    expect(folderOf({ cwd: "/mnt/c/app", remote: "wsl::Ubuntu", windowsFolder: "C:\\app" })).not.toHaveProperty(
      "remote",
    );
    expect(folderOf({ cwd: "/home/ada/app", remote: "wsl::Ubuntu" })).toMatchObject({ remote: "wsl::Ubuntu" });
  });

  it("offer each distribution once, and the other users seen there", () => {
    const installed = [
      { name: "Ubuntu", version: 2, default: true },
      { name: "Debian", version: 1, default: false },
    ];
    expect(addable(installed, [], [])).toEqual([{ name: "Ubuntu" }, { name: "Debian" }]);
    const added = [{ name: "Ubuntu" }, { name: "Gone" }];
    const statuses = [
      { alias: "wsl::Ubuntu", users: ["ada", "ada"] },
      { alias: "wsl::Gone", users: ["bob"] },
    ];
    expect(addable(installed, added, statuses)).toEqual([{ name: "Debian" }, { name: "Ubuntu", user: "ada" }]);
    expect(addable([], added, statuses)).toEqual([]);
    // Seen from a named user, the default one is the plain entry, not a third.
    const ada = [{ name: "Ubuntu", user: "ada" }];
    expect(addable(installed, ada, [{ alias: "wsl:ada:Ubuntu", users: ["me"] }])).toEqual([
      { name: "Ubuntu" },
      { name: "Debian" },
    ]);
  });

  it("say how a distribution stands, by what was last seen while it isn't connected", () => {
    const connected: WslState = { state: "connected", hooksInstalled: false };
    expect(hooksIn(connected, { name: "U", setUp: true })).toBe(false);
    expect(hooksIn({ state: "notRunning" }, { name: "U", setUp: true })).toBe(true);
    expect(hooksIn({ state: "resting", hooksInstalled: false }, { name: "U", setUp: true })).toBe(false);
    expect(hooksIn(null, { name: "U" })).toBe(false);
    const texts = [
      wslStateText(connected, { name: "U" }),
      wslStateText(connected, { name: "U", setUp: true }),
      wslStateText({ state: "connected", hooksInstalled: true }, { name: "U" }),
      wslStateText({ state: "notRunning" }, { name: "U" }),
      wslStateText({ state: "resting" }, { name: "U" }),
      wslStateText({ state: "connecting" }, { name: "U" }),
    ];
    expect(new Set(texts).size).toBe(texts.length);
    expect(wslStateText({ state: "disconnected", reason: "no sh" }, { name: "U" })).toContain("no sh");
  });
});
