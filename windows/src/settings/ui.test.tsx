// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import { renderToStaticMarkup } from "react-dom/server";
import { expect, it } from "vitest";
import { Button } from "./ui";

it("keeps a busy button focusable, and says it takes no press", () => {
  const busy = renderToStaticMarkup(
    <Button busy onClick={() => {}}>
      Check now
    </Button>,
  );
  expect(busy).toContain('aria-disabled="true"');
  expect(busy).toContain('aria-busy="true"');
  expect(busy).not.toContain('disabled=""');
  const off = renderToStaticMarkup(
    <Button disabled onClick={() => {}}>
      Check now
    </Button>,
  );
  expect(off).toContain('disabled=""');
});
