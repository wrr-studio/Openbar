// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { useEffect, useState } from "react";
import { SETTLE_DELAY } from "./store";

/**
 * Whether an ask's buttons have been on screen long enough to answer it. They
 * wait a moment each time they appear, so a click meant for what was there
 * before cannot answer the ask that took its place.
 */
export function useSettled(key: string | undefined): boolean {
  const [ready, setReady] = useState(false);
  useEffect(() => {
    setReady(false);
    const timer = setTimeout(() => setReady(true), SETTLE_DELAY * 1000);
    return () => clearTimeout(timer);
  }, [key]);
  return ready;
}
