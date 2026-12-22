// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { expect, it } from "vitest";
import { S } from "./strings";
import { PROVIDERS } from "./types";

it("names the agent that asks a question", () => {
  expect(S.questionFor("claude")).toBe("Claude asks");
  expect(S.questionFor("grok")).toBe("Grok CLI asks");
  for (const provider of PROVIDERS.filter((p) => p !== "claude" && p !== "codex")) {
    expect(S.questionFor(provider)).not.toMatch(/Claude asks|Codex asks/);
  }
});
