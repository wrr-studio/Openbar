// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The AI page's pure logic: which cards show and how they pair into rows
// (NotchAgentSupport.swift:253-331), how a limit window reads now
// (AgentLimitSupport in AgentUsageSummary.swift:406-469), and what the closed
// island shows beside the camera (NotchAgentSupport.stripReading).

import { clock, cost, duration, percent, reportsLimits, tokens } from "./format";
import { A } from "./strings";
import {
  AGENT_CARDS,
  type AgentCard,
  type AgentReadout,
  type AgentSnapshot,
  type Balance,
  type LimitDisplay,
  type LimitFocus,
  type LimitWindow,
  type Limits,
  type PeriodUsage,
  PROVIDERS,
  type Provider,
  type Totals,
} from "./types";

// MARK: Cards and rows

export const SPACING = 10;
export const CARD_HEIGHT = 96;
export const CHART_HEIGHT = 118;
/** Each balance the Spend card tells: a line, and the gap above it. */
export const BALANCE_HEIGHT = 20;
/** An account card also says when it was checked, and the Resets card beside account cards names its account. */
export const ACCOUNT_CARD_HEIGHT = 116;
/** A usage card: the ring and its share beside the title and two windows. */
export const LIMITS_CARD_HEIGHT = 136;
/** An account's usage card adds the line that says when it was checked. */
export const ACCOUNT_LIMITS_CARD_HEIGHT = 156;
/** An account card's reading, checked every five minutes, has missed two. */
export const ACCOUNT_STALENESS = 10 * 60_000;
/** Below this width every card takes a row of its own. */
export const PAIR_WIDTH = 390;
/** The page's height while it says it is empty (NotchLayout.emptyHeight). */
export const EMPTY_HEIGHT = 140;

/** Charts need the island's width; everything else pairs up. */
export const fullWidth = (card: AgentCard) => card === "trend" || card === "activity";
/** Cards that cover the period chosen in the island's top row. */
export const followsPeriod = (card: AgentCard) =>
  card === "spend" || card === "trend" || card === "models" || card === "projects";

export interface Tile {
  card: AgentCard;
  /** The agent a limits card belongs to. */
  provider: Provider | null;
  /** The added Codex home, or the Claude account (#216), a limits card belongs to. */
  account?: string;
  /** The Resets card beside added Codex homes, which says whose resets they are. */
  namesDefaultAccount?: boolean;
  /** How many balances the Spend card tells under its bar (#602). */
  balances?: number;
  id: string;
}

/** Every card in the saved order; cards added later join at the end. */
export function orderedCards(order: readonly AgentCard[]): AgentCard[] {
  return [...new Set([...order.filter((c) => AGENT_CARDS.includes(c)), ...AGENT_CARDS])];
}

export function shownCards(order: readonly AgentCard[], hidden: readonly AgentCard[]): AgentCard[] {
  return orderedCards(order).filter((c) => !hidden.includes(c));
}

/**
 * One limits card per agent that reports limits; Codex homes the person
 * added take the place of Codex's one card. Resets only while Codex is read:
 * banked resets belong to the default account, which the card names once
 * others have cards.
 */
export function tiles(
  cards: readonly AgentCard[],
  providers: readonly Provider[],
  accounts: readonly string[] = [],
  claudeAccounts: readonly string[] = [],
  balances = 0,
  limited: readonly Provider[] = providers.filter(reportsLimits),
): Tile[] {
  return cards.flatMap((card): Tile[] => {
    if (card === "limits")
      return limited.flatMap((provider): Tile[] =>
        provider === "codex" && accounts.length > 0
          ? accounts.map((account) => ({ card, provider, account, id: `limits.codex.${account}` }))
          : // Claude accounts in use side by side each get a card, the one the reading follows first (#216).
            provider === "claude" && claudeAccounts.length > 1
            ? claudeAccounts.map((account) => ({ card, provider, account, id: `limits.claude.${account}` }))
            : [{ card, provider, id: `limits.${provider}` }],
      );
    if (card === "resets")
      return providers.includes("codex")
        ? [{ card, provider: "codex", namesDefaultAccount: accounts.length > 0, id: "resets.codex" }]
        : [];
    if (card === "spend" && balances > 0) return [{ card, provider: null, balances, id: card }];
    return [{ card, provider: null, id: card }];
  });
}

/** Cards pair up in reading order; a chart, or a card left without a partner, takes the whole row. */
export function rows(list: readonly Tile[], width: number): Tile[][] {
  const pairs = width >= PAIR_WIDTH;
  const out: Tile[][] = [];
  let waiting: Tile | null = null;
  for (const tile of list) {
    if (fullWidth(tile.card) || !pairs) {
      if (waiting) out.push([waiting]);
      waiting = null;
      out.push([tile]);
    } else if (waiting) {
      out.push([waiting, tile]);
      waiting = null;
    } else waiting = tile;
  }
  if (waiting) out.push([waiting]);
  return out;
}

/** How tall a card asks to be; a row is as tall as its tallest card. */
export function tileHeight(tile: Tile): number {
  if (fullWidth(tile.card)) return CHART_HEIGHT;
  if (tile.card === "limits") return tile.account !== undefined ? ACCOUNT_LIMITS_CARD_HEIGHT : LIMITS_CARD_HEIGHT;
  if (tile.namesDefaultAccount) return ACCOUNT_CARD_HEIGHT;
  return CARD_HEIGHT + BALANCE_HEIGHT * (tile.balances ?? 0);
}

export function rowHeight(row: readonly Tile[]): number {
  return Math.max(0, ...row.map(tileHeight));
}

export function contentHeight(list: readonly Tile[][]): number {
  if (list.length === 0) return 0;
  return list.reduce((sum, row) => sum + rowHeight(row), 0) + SPACING * (list.length - 1);
}

/** Agents switched on in Settings that left something on this PC, or whose accounts were added: only they get cards. */
export function pageProviders(
  snapshot: AgentSnapshot,
  enabled: Record<Provider, boolean>,
  hasAccounts = false,
): Provider[] {
  return PROVIDERS.filter(
    (p) =>
      enabled[p] &&
      (snapshot.seen.includes(p) ||
        (p === "codex" && hasAccounts) ||
        (p === "claude" && (snapshot.claudeAccounts?.length ?? 0) > 0)),
  );
}

/** The balances the Spend card tells, of the agents on the page. */
export function shownBalances(snapshot: AgentSnapshot, providers: readonly Provider[]): Balance[] {
  return (snapshot.balances ?? []).filter((b) => providers.includes(b.provider));
}

/**
 * The agents with a limits card. Someone who only has an xAI API team, and no
 * Grok CLI to ask for a plan, gets Grok's card once the team has a limit.
 */
export function limitsProviders(snapshot: AgentSnapshot, providers: readonly Provider[]): Provider[] {
  const grok = snapshot.grok;
  const teamAlone = grok?.team.added && grok.failure === "missing" && !snapshot.limits.grok;
  return providers.filter((p) => reportsLimits(p) && !(p === "grok" && teamAlone));
}

/** The Claude accounts with cards: the one the reading follows, then the others in use (#216). */
export function claudeAccountTiles(snapshot: AgentSnapshot): string[] {
  const others = snapshot.claudeAccounts ?? [];
  if (others.length === 0) return [];
  return [snapshot.claudeAccountId ?? "", ...others.map((a) => a.id)];
}

/** Added Codex homes have cards only in the Limits card's place (NotchAgentSupport.showsCodexAccounts). */
export const showsCodexAccounts = (codexOn: boolean, hidden: readonly AgentCard[]) =>
  codexOn && !hidden.includes("limits");

/**
 * An account card's line in place of its windows while it has none, or
 * under them: a failure takes one of the two, never both.
 */
export function accountNotes(
  hasWindows: boolean,
  checking: boolean,
  failure: string | null,
  updated: string | null,
): { placeholder: string | null; caption: string | null } {
  if (!hasWindows) return { placeholder: checking ? A.loading : (failure ?? A.accountRefreshHint), caption: null };
  return { placeholder: null, caption: failure ?? updated };
}

// MARK: Limits

/** A window that renewed since it was read has nothing spent on it yet. */
export function current(window: LimitWindow, now: number): LimitWindow {
  if (window.resetsAt === null || window.resetsAt > now) return window;
  return { ...window, usedPercent: 0, resetsAt: null, estimatedResetsAt: null };
}

/** Once an estimate passed, the countdown is unknown until another reading places it. */
export function displayedReset(window: LimitWindow, now: number): number | null {
  const reset = window.estimatedResetsAt ?? window.resetsAt;
  return reset !== null && reset > now ? reset : null;
}

/** How much of the window's time has passed, 0…1. */
export function pace(window: LimitWindow, now: number): number | null {
  const resets = displayedReset(window, now);
  if (!window.minutes || window.minutes <= 0 || resets === null) return null;
  const length = window.minutes * 60_000;
  const elapsed = now - (resets - length);
  return elapsed > 0 ? Math.min(1, elapsed / length) : null;
}

export const usedFraction = (w: LimitWindow) => Math.min(1, Math.max(0, w.usedPercent / 100));

/**
 * The window that stops work first: the most spent, and on a tie the one
 * renewing last. A limit in money counts only for an agent with no plan
 * window, as an xAI API team alone (#602).
 */
export function binding(limits: Limits | undefined, now: number): LimitWindow | null {
  let best: LimitWindow | null = null;
  const all = limits?.windows ?? [];
  const shares = all.filter((w) => !w.spend);
  for (const raw of shares.length > 0 ? shares : all) {
    const w = current(raw, now);
    if (
      !best ||
      w.usedPercent > best.usedPercent ||
      (w.usedPercent === best.usedPercent && (w.resetsAt ?? 0) > (best.resetsAt ?? 0))
    )
      best = w;
  }
  return best;
}

/** The window the person chose, or the one closest to running out; never a model's own allowance. */
export function focusedLimit(limits: Limits | undefined, focus: LimitFocus, now: number): LimitWindow | null {
  if (focus !== "mostUsed") {
    const kind = focus === "session" ? "session" : "weekly";
    const chosen = limits?.windows.find((w) => w.kind === kind && w.scope === null);
    if (chosen) return current(chosen, now);
  }
  return binding(limits, now);
}

/** Most spent chosen window across accounts; binding windows if none reports that kind. */
export function restingLimit(snapshot: AgentSnapshot, focus: LimitFocus, now: number) {
  const limits = [
    ...Object.values(snapshot.limits),
    ...snapshot.codexAccounts.flatMap((account) => (account.limits ? [account.limits] : [])),
    ...(snapshot.claudeAccounts ?? []).flatMap((account) => (account.limits ? [account.limits] : [])),
  ];
  const closest = (chosen: boolean) =>
    limits
      .flatMap((limits) => {
        const raw =
          chosen && focus !== "mostUsed"
            ? limits.windows.find((window) => window.kind === focus && window.scope === null)
            : binding(limits, now);
        return raw ? [{ provider: limits.provider, window: current(raw, now) }] : [];
      })
      .sort((a, b) => b.window.usedPercent - a.window.usedPercent || a.provider.localeCompare(b.provider))[0] ?? null;
  return closest(true) ?? closest(false);
}

/** The window with the most spent of it. */
function mostSpent(windows: readonly LimitWindow[]): LimitWindow | undefined {
  let most: LimitWindow | undefined;
  for (const w of windows) if (!most || w.usedPercent > most.usedPercent) most = w;
  return most;
}

/**
 * Two rows fit: the session and whichever longer window binds first. Grok has
 * no session, which leaves the second row for the limit in money closest to
 * running out (#602). The limit the ring shows always keeps its row (#619).
 */
export function cardWindows(limits: Limits | undefined, now: number, focus: LimitFocus = "mostUsed"): LimitWindow[] {
  const all = (limits?.windows ?? []).map((w) => current(w, now));
  const headline = focusedLimit(limits, focus, now)?.id;
  const shown = (windows: LimitWindow[]) => windows.find((w) => w.id === headline);
  const shares = all.filter((w) => !w.spend);
  const sessions = shares.filter((w) => w.kind === "session");
  const others = shares.filter((w) => w.kind !== "session");
  const spending = all.filter((w) => w.spend);
  return [shown(sessions) ?? sessions[0], shown(others) ?? mostSpent(others), shown(spending) ?? mostSpent(spending)]
    .filter((w): w is LimitWindow => w !== undefined)
    .slice(0, 2);
}

/** Dollars with their cents only below $10: a card's line has room for little more. */
const shortCost = (value: number) => (value >= 10 ? cost(Math.floor(value)).replace(/[.,]00$/, "") : cost(value));

/** "$3.55 / $50", "$41 / $100": what was spent of a limit in money, never rounded up. */
export const spendText = (spend: { used: number; limit: number }) =>
  `${shortCost(spend.used)} / ${shortCost(spend.limit)}`;

/** The window of what is spent past a Grok plan's allowance (agent_usage/grok_plan.rs). */
const PAY_AS_YOU_GO = "grok.payg";

/** "Session", "Week", "Week · Opus", the window's length, or what a limit in money is for. */
export function windowLabel(window: LimitWindow): string {
  if (window.spend) return window.id === PAY_AS_YOU_GO ? A.payAsYouGo : A.spendingLimit;
  if (window.kind === "session") return A.session;
  if (window.kind === "weekly") return window.scope ? `${A.weekly} · ${window.scope}` : A.weekly;
  if (window.minutes === null) return window.scope ?? A.readoutLimit;
  return duration(window.minutes * 60, 1);
}

/**
 * A reading old enough to have missed use elsewhere shows quieter: an
 * account card's after missed checks, and among the others Claude's and
 * Grok's, which their CLIs (or the Claude app) took a while ago.
 */
export const CLAUDE_FRESHNESS = 30 * 60_000;
export function limitsAreStale(
  limits: Limits | null | undefined,
  provider: Provider,
  now: number,
  account = false,
): boolean {
  if (!limits) return false;
  const age = now - limits.observedAt;
  return account ? age >= ACCOUNT_STALENESS : (provider === "claude" || provider === "grok") && age >= CLAUDE_FRESHNESS;
}

/** "20% left" or "80% used". */
export function limitShare(window: LimitWindow, display: LimitDisplay): string {
  const used = usedFraction(window);
  return display === "used" ? A.used(percent(used)) : A.left(percent(1 - used));
}

// MARK: Totals

/** Cost when every response had a price, tokens otherwise. */
export function weight(totals: Totals | undefined, byCost: boolean): number {
  if (!totals) return 0;
  return byCost
    ? totals.cost
    : totals.tokens.input + totals.tokens.cacheWrite + totals.tokens.cacheRead + totals.tokens.output;
}

export const fullyPriced = (usage: PeriodUsage) => usage.total.unpriced === 0;

export function sumTotals(list: readonly (Totals | undefined)[]): Totals {
  const out: Totals = {
    tokens: { input: 0, cacheWrite: 0, cacheRead: 0, output: 0, reasoning: 0 },
    cost: 0,
    savings: 0,
    requests: 0,
    unpriced: 0,
  };
  for (const t of list) {
    if (!t) continue;
    out.tokens.input += t.tokens.input;
    out.tokens.cacheWrite += t.tokens.cacheWrite;
    out.tokens.cacheRead += t.tokens.cacheRead;
    out.tokens.output += t.tokens.output;
    out.tokens.reasoning += t.tokens.reasoning;
    out.cost += t.cost;
    out.savings += t.savings;
    out.requests += t.requests;
    out.unpriced += t.unpriced;
  }
  return out;
}

// MARK: Strip

/** Agents at work now, in provider order. */
export function workingProviders(snapshot: AgentSnapshot): Provider[] {
  return PROVIDERS.filter((p) => snapshot.live.some((s) => s.provider === p));
}

/** The reading beside the camera: the chosen one, or the time elapsed while that one is unknown. */
export function stripReading(
  snapshot: AgentSnapshot,
  readout: AgentReadout,
  display: LimitDisplay,
  focus: LimitFocus,
  now: number,
): string {
  const live = snapshot.live;
  const elapsed = () => clock((now - Math.min(now, ...live.map((s) => s.started))) / 1000);
  switch (readout) {
    case "elapsed":
      return elapsed();
    case "tokens":
      return tokens(live.reduce((sum, s) => sum + s.tokens.output, 0));
    case "cost":
      return cost(live.reduce((sum, s) => sum + s.cost, 0));
    case "limit": {
      const provider = workingProviders(snapshot)[0];
      const window = provider ? focusedLimit(snapshot.limits[provider], focus, now) : null;
      if (!window) return elapsed();
      const used = usedFraction(window);
      return percent(display === "used" ? used : 1 - used);
    }
  }
}

/** Every digit the same width, so the shape, not the value, sets the strip's width. */
export const readingShape = (reading: string) => reading.replace(/[0-9]/g, "0");

/** Tokens and cost change only with a snapshot; time and limits need the clock. */
export const advancesWithClock = (readout: AgentReadout) => readout === "elapsed" || readout === "limit";

/** Days in a row with any use, counting today only once it has some. */
export function streak(snapshot: AgentSnapshot): number {
  let count = 0;
  const days = snapshot.days;
  for (let i = days.length - 1; i >= 0; i--) {
    const requests = sumTotals(Object.values(days[i]!.byProvider)).requests;
    if (requests > 0) count++;
    else if (count > 0 || i !== days.length - 1) break;
  }
  return count;
}

/** Quartiles of the active days, so one heavy day does not wash out the rest. */
export function heatLevels(values: readonly number[]): number[] {
  const active = values.filter((v) => v > 0).sort((a, b) => a - b);
  if (active.length === 0) return [];
  return [0.25, 0.5, 0.75].map((q) => active[Math.min(active.length - 1, Math.floor(active.length * q))]!);
}

export function heatOpacity(value: number, levels: readonly number[]): number {
  if (value <= 0) return 0.07;
  const level = levels.filter((l) => value > l).length;
  return [0.28, 0.45, 0.65, 0.9][Math.min(3, level)]!;
}

/** Days laid into week columns that start on the reader's first weekday (0 = Sunday). */
export function weekColumns<T extends { start: number }>(days: readonly T[], firstWeekday: number): (T | null)[][] {
  const weeks: (T | null)[][] = [];
  let currentWeek: (T | null)[] = Array(7).fill(null);
  for (const day of days) {
    const weekday = (new Date(day.start).getDay() - firstWeekday + 7) % 7;
    if (weekday === 0 && currentWeek.some((d) => d !== null)) {
      weeks.push(currentWeek);
      currentWeek = Array(7).fill(null);
    }
    currentWeek[weekday] = day;
  }
  if (currentWeek.some((d) => d !== null)) weeks.push(currentWeek);
  return weeks;
}

/** The locale's first weekday (0 = Sunday), Monday where Intl cannot say. */
export function firstWeekday(locale = navigator.language): number {
  try {
    const info =
      (
        new Intl.Locale(locale) as Intl.Locale & {
          getWeekInfo?: () => { firstDay: number };
          weekInfo?: { firstDay: number };
        }
      ).getWeekInfo?.() ?? (new Intl.Locale(locale) as Intl.Locale & { weekInfo?: { firstDay: number } }).weekInfo;
    if (info) return info.firstDay % 7;
  } catch {
    // An unknown locale falls through.
  }
  return 1;
}
