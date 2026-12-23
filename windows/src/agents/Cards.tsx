// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The AI page's cards (NotchAgentsView.swift:186-835; spec 03 §10.3):
// limits per agent, spending, the turns at work, the trend, models,
// projects and thirteen weeks of activity.

import { dateTimeFormat, t, useLocale } from "../i18n";

import {
  ArrowUpRight,
  ChartColumn,
  Clock3,
  CircleDollarSign,
  Cpu,
  Flame,
  Folder,
  Grid3x3,
  LoaderCircle,
  RotateCw,
  Waves,
} from "lucide-react";
import { type ReactNode, useState } from "react";
import { bridge } from "../shared/bridge";
import {
  cacheHitRate,
  clock,
  cost,
  countdown,
  dateTime,
  modelName,
  percent,
  PROVIDER_NAMES,
  PROVIDER_TINTS,
  LIMIT_ORANGE,
  LIMIT_RED,
  relative,
  resetTime,
  shortDate,
  tokens,
  tokenTotal,
  USAGE_DOTS,
  USAGE_TINTS,
  usageTint,
} from "./format";
import {
  accountNotes,
  CHART_HEIGHT,
  cardWindows,
  displayedReset,
  firstWeekday,
  focusedLimit,
  fullyPriced,
  heatLevels,
  heatOpacity,
  limitsAreStale,
  pace,
  shownBalances,
  spendText,
  streak,
  sumTotals,
  usedFraction,
  weekColumns,
  weight,
  windowLabel,
} from "./model";
import { Card, CardHeader, Chip, Glyph, Mark, Meter, Pulse } from "./Parts";
import { A, periodName } from "./strings";
import type {
  AgentPeriod,
  AgentSnapshot,
  Balance,
  Bucket,
  ClaudeAccountFailure,
  ClaudeAccountLimits,
  CodexAccount,
  CodexAccountFailure,
  GrokFailure,
  LimitDisplay,
  LimitFocus,
  LimitWindow,
  LiveSession,
  Provider,
  Share,
  Totals,
} from "./types";
import { NAME_FITS, TITLE_FITS, UsageBar, UsageRing, useLineFit } from "./UsageParts";
import { useClock } from "./useClock";

// MARK: Limits

export function LimitsCard(props: {
  provider: Provider;
  snapshot: AgentSnapshot;
  now: number;
  display: LimitDisplay;
  focus: LimitFocus;
  account?: CodexAccount;
  /** Another Claude account in use, with its own card (#216). */
  claudeAccount?: ClaudeAccountLimits;
  /** The Claude account the usual card reads, while others have cards. */
  accountName?: string;
}) {
  useLocale();
  const { provider, snapshot, now, display, focus, account, claudeAccount, accountName } = props;
  if (account) return <AccountLimitsCard account={account} now={now} display={display} focus={focus} />;
  if (claudeAccount)
    return (
      <AccountLimitsCard
        provider="claude"
        account={claudeAccount}
        now={now}
        display={display}
        focus={focus}
        failureText={claudeFailureText}
        refresh={() => void bridge.agents.refreshClaudeAccount(claudeAccount.id)}
      />
    );
  const limits = snapshot.limits[provider];
  const windows = cardWindows(limits, now, focus);
  const headline = focusedLimit(limits, focus, now);
  const stale = limitsAreStale(limits, provider, now);
  const plan = snapshot.plans[provider];
  const working = snapshot.live.some((s) => s.provider === provider);
  const old = limits && now - limits.observedAt > 600_000 ? A.updated(relative(limits.observedAt, now)) : null;
  return (
    <UsageCard
      provider={provider}
      headline={headline}
      display={display}
      stale={stale}
      working={working}
      title={accountName ? `${PROVIDER_NAMES[provider]} · ${accountName}` : A.usageTitle(PROVIDER_NAMES[provider])}
      short={accountName ?? PROVIDER_NAMES[provider]}
      accessory={
        <>
          {working ? <Pulse tint={PROVIDER_TINTS[provider]} /> : null}
          {plan ? (
            <span className="ag-u-plan">
              <Chip tint={USAGE_TINTS[provider]}>{plan.name}</Chip>
            </span>
          ) : null}
        </>
      }
    >
      {windows.length === 0 ? (
        <Estimate provider={provider} snapshot={snapshot} now={now} />
      ) : (
        <>
          <div className="ag-u-rows" style={{ opacity: stale ? 0.6 : 1 }}>
            {windows.map((w) => (
              <UsageRow
                key={w.id}
                provider={provider}
                window={w}
                now={now}
                display={display}
                old={old}
                rank={rowRank(w, windows, headline)}
              />
            ))}
          </div>
          {windows.length === 1 && old ? <div className="ag-caption is-tertiary">{old}</div> : null}
        </>
      )}
    </UsageCard>
  );
}

/**
 * The usage card's frame (NotchAgentUsageCard): the ring on the leading
 * side, filled by the limit the closed island shows too (#619), and the
 * title above the rows.
 */
function UsageCard(props: {
  provider: Provider;
  headline: LimitWindow | null;
  display: LimitDisplay;
  stale: boolean;
  working: boolean;
  title: string;
  /** What the title says where there is no room for all of it. */
  short: string;
  accessory: ReactNode;
  children: ReactNode;
}) {
  useLocale();
  const { provider, headline, display } = props;
  const used = headline ? usedFraction(headline) : 0;
  const value = display === "remaining" ? 1 - used : used;
  const share = display === "remaining" ? A.left(percent(value)) : A.used(percent(value));
  const header = useLineFit(TITLE_FITS, `${props.title}|${props.short}|${props.working}`);
  return (
    <Card className="ag-usage">
      <UsageRing
        value={headline ? value : null}
        label={headline ? `${usageLabel(provider, headline)}: ${share}` : undefined}
        tint={usageTint(provider, used)}
        dots={USAGE_DOTS[provider]}
        working={props.working}
        dimmed={props.stale}
      />
      <div className="ag-u-body">
        <div className="ag-u-header" ref={header}>
          <span className="ag-u-mark">
            <Mark provider={provider} size={16} />
          </span>
          <span className="ag-u-title">
            <span className="ag-u-title-long">{props.title}</span>
            <span className="ag-u-title-short">{props.short}</span>
          </span>
          <span className="ag-u-accessory">{props.accessory}</span>
        </div>
        {props.children}
      </div>
    </Card>
  );
}

function accountFailureText(failure: CodexAccountFailure): string {
  switch (failure) {
    case "missing":
      return A.resetsNeedCodex;
    case "invalidProfile":
      return A.accountFolderProblem;
    case "needsSignIn":
      return A.accountSignIn;
    case "outdated":
      return A.accountUpdate;
    case "unavailable":
    case "cancelled":
      return A.accountFailed;
  }
}

/**
 * An added Codex home's card: only its own checks, never the reading the
 * logs give the provider's other account, even when its check failed.
 */
/** Why another Claude account's check failed, on its card (#216). */
function claudeFailureText(failure: ClaudeAccountFailure): string {
  switch (failure) {
    case "missing":
      return t("windows.claudeAccounts.needsClaude");
    case "needsSignIn":
      return t("windows.claudeAccounts.signIn");
    case "outdated":
      return t("windows.claudeAccounts.updateClaude");
    case "unreachable":
      return t("windows.claudeAccounts.unreachable");
  }
}

/** An account's own card: an added Codex home, or another Claude account in use. */
function AccountLimitsCard<F extends string>(props: {
  account: {
    id: string;
    name: string;
    limits: CodexAccount["limits"];
    plan: string | null;
    checking: boolean;
    failure: F | null;
  };
  now: number;
  display: LimitDisplay;
  focus: LimitFocus;
  provider?: Provider;
  failureText?: (failure: F) => string;
  refresh?: () => void;
}) {
  useLocale();
  const { account, now, display, focus } = props;
  const provider = props.provider ?? "codex";
  // An expired window is unknown until the account is checked again, not a full allowance.
  const limits = account.limits && {
    ...account.limits,
    windows: account.limits.windows.filter((w) => w.resetsAt === null || w.resetsAt > now),
  };
  const windows = cardWindows(limits ?? undefined, now, focus);
  const headline = focusedLimit(limits ?? undefined, focus, now);
  const stale = limitsAreStale(limits, provider, now, true);
  const failure = account.failure
    ? (props.failureText ?? (accountFailureText as unknown as (f: F) => string))(account.failure)
    : null;
  const notes = accountNotes(
    windows.length > 0,
    account.checking,
    failure,
    limits ? A.updated(relative(limits.observedAt, now)) : null,
  );
  return (
    <UsageCard
      provider={provider}
      headline={headline}
      display={display}
      stale={stale}
      working={false}
      title={`${PROVIDER_NAMES[provider]} · ${account.name}`}
      short={account.name}
      accessory={
        <>
          {account.plan ? (
            <span className="ag-u-plan">
              <Chip tint={USAGE_TINTS[provider]}>{account.plan}</Chip>
            </span>
          ) : null}
          {/* A check waiting its turn shows as one under way. */}
          {account.checking ? (
            <LoaderCircle className="ag-spin ag-account-busy" size={11} aria-label={A.loading} />
          ) : (
            <button
              type="button"
              className="ag-account-refresh"
              aria-label={`${A.accountCheck}: ${account.name}`}
              title={A.accountCheck}
              onClick={() => (props.refresh ? props.refresh() : void bridge.agents.refreshCodexAccount(account.id))}
            >
              <RotateCw size={10} strokeWidth={2.25} aria-hidden />
            </button>
          )}
        </>
      }
    >
      {notes.placeholder ? <div className="ag-note is-two-lines">{notes.placeholder}</div> : null}
      {windows.length > 0 ? (
        <div className="ag-u-rows" style={{ opacity: stale ? 0.6 : 1 }}>
          {windows.map((w) => (
            <UsageRow
              key={w.id}
              provider={provider}
              window={w}
              now={now}
              display={display}
              old={null}
              rank={rowRank(w, windows, headline)}
            />
          ))}
        </div>
      ) : null}
      {/* What went wrong since the reading shown, or how old it is. */}
      {notes.caption ? (
        <div
          className="ag-caption ag-account-caption"
          style={account.failure || stale ? { color: LIMIT_ORANGE } : undefined}
        >
          {notes.caption}
        </div>
      ) : null}
    </UsageCard>
  );
}

/** "Current session" and "All models" for Claude, "5-hour limit" and "Weekly limit" for Codex, "Weekly limit" for Grok. */
export function usageLabel(provider: Provider, window: LimitWindow): string {
  if (window.kind === "session") {
    if (provider === "claude") return A.currentSession;
    if (provider === "codex" && window.minutes === 300) return A.fiveHourLimit;
  }
  if (window.kind === "weekly" && window.scope === null) {
    if (provider === "claude") return A.allModels;
    if (provider === "codex" || provider === "grok") return A.weeklyLimit;
  }
  return windowLabel(window);
}

/** Beside another row, whether this one is the limit in the ring; a row alone needs no telling apart. */
function rowRank(window: LimitWindow, windows: LimitWindow[], headline: LimitWindow | null) {
  if (windows.length < 2 || !headline) return undefined;
  return window.id === headline.id ? "headline" : "other";
}

/** A window: its name and when it renews, the bar, and the share under it. */
function UsageRow(props: {
  provider: Provider;
  window: LimitWindow;
  now: number;
  display: LimitDisplay;
  old: string | null;
  rank?: "headline" | "other";
}) {
  useLocale();
  const { provider, window, now, display } = props;
  const used = usedFraction(window);
  const remaining = display === "remaining";
  const fraction = remaining ? 1 - used : used;
  const tint = usageTint(provider, used);
  const elapsed = pace(window, now);
  const resets = displayedReset(window, now);
  const label = usageLabel(provider, window);
  const help = [label];
  if (window.spend) help.push(spendText(window.spend));
  help.push(A.used(percent(used)), A.left(percent(1 - used)));
  if (resets !== null) {
    help.push(`${dateTime(resets)} (${countdown(resets, now)})`);
    if (window.estimatedResetsAt !== null) help.push(A.estimated);
  }
  if (props.old) help.push(props.old);
  const long = resets === null ? "" : (window.estimatedResetsAt !== null ? "≈ " : "") + resetTime(resets, now);
  const short = resets === null ? "" : (window.estimatedResetsAt !== null ? "≈ " : "") + resetTime(resets, now, true);
  const line = useLineFit(NAME_FITS, `${label}|${long}|${short}`);
  return (
    <div className={`ag-u-row${props.rank === "other" ? " is-other" : ""}`} title={help.join(" · ")}>
      <div className="ag-u-line" ref={line}>
        <span className="ag-u-label">{label}</span>
        {resets !== null ? (
          <span className="ag-u-reset">
            <Clock3 size={10} strokeWidth={2.25} aria-hidden />
            <span className="ag-u-reset-long">{long}</span>
            <span className="ag-u-reset-short">{short}</span>
          </span>
        ) : null}
      </div>
      <UsageBar value={fraction} pace={elapsed === null ? null : remaining ? 1 - elapsed : elapsed} tint={tint} />
      <span
        className={`ag-u-used${window.spend ? " has-spend" : ""}`}
        style={tint === LIMIT_RED ? { color: LIMIT_RED } : undefined}
      >
        <span>
          {/* A small ring in the big one's color: this share is the number under it. */}
          {props.rank === "headline" ? <span className="ag-u-key" style={{ borderColor: tint }} aria-hidden /> : null}
          {remaining ? A.left(percent(fraction)) : A.used(percent(fraction))}
        </span>
        {window.spend ? <span className="ag-u-spend">{spendText(window.spend)}</span> : null}
      </span>
    </div>
  );
}

/** Why Grok's card has no window, once its CLI said (#602). */
export function grokFailureText(failure: GrokFailure): string {
  switch (failure) {
    case "missing":
      return t("grokAccount.missing");
    case "needsSignIn":
      return t("grokAccount.signedOut");
    case "noPlan":
      return t("grokAccount.noPlan");
    case "outdated":
      return t("grokAccount.outdated");
    case "refused":
    case "unreachable":
      return t("grokAccount.unreachable");
  }
}

/** Without a reading: Claude's 5-hour block from this PC's use, OpenCode's day, or Codex's wait. */
function Estimate({ provider, snapshot, now }: { provider: Provider; snapshot: AgentSnapshot; now: number }) {
  useLocale();
  const tint = PROVIDER_TINTS[provider];
  const block = snapshot.claudeBlock;
  if (provider === "claude") {
    return (
      <>
        {block ? (
          <div className="ag-limit" title={A.estimated}>
            <div className="ag-limit-line">
              <span className="ag-limit-label">{A.session}</span>
              <span className="ag-countdown">
                <RotateCw size={8} strokeWidth={2.5} aria-hidden />
                {countdown(block.end, now)}
              </span>
              <span className="ag-spacer" />
              <span className="ag-percent">{cost(block.totals.cost)}</span>
            </div>
            <Meter
              value={block.end > block.start ? (now - block.start) / (block.end - block.start) : 0}
              tint={tint}
              dimmed
            />
          </div>
        ) : (
          <div className="ag-note">{A.noSession}</div>
        )}
        <button
          type="button"
          className="ag-link"
          style={{ color: tint }}
          onClick={() => void bridge.openSettings()}
          title={A.claudeLimitsHint}
        >
          {A.claudeLimitsHint}
          <ArrowUpRight size={10} strokeWidth={2.5} aria-hidden />
        </button>
      </>
    );
  }
  const last = snapshot.lastActivity[provider];
  const lastUsed = last ? <span className="ag-caption is-tertiary">{relative(last, now)}</span> : null;
  if (provider === "opencode") {
    const today = snapshot.periods.today.byProvider.opencode;
    if (today && (tokenTotal(today.tokens) > 0 || today.requests > 0 || today.cost > 0)) {
      const value = today.unpriced > 0 ? (today.cost > 0 ? `≥ ${cost(today.cost)}` : "—") : cost(today.cost);
      const rate = cacheHitRate(today.tokens);
      return (
        <div className="ag-limit">
          <div className="ag-limit-line" title={today.unpriced > 0 ? A.unpriced : A.valueNote}>
            <span className="ag-limit-label">{A.today}</span>
            <span className="ag-spacer" />
            <span className="ag-percent">{value}</span>
          </div>
          <div className="ag-limit-line">
            <span className="ag-caption">{tokens(tokenTotal(today.tokens))}</span>
            {rate && rate > 0 ? <span className="ag-caption is-tertiary">· {A.cached(percent(rate))}</span> : null}
            <span className="ag-spacer" />
            {lastUsed}
          </div>
        </div>
      );
    }
    return (
      <>
        <div className="ag-note">{A.noSession}</div>
        {lastUsed}
      </>
    );
  }
  return (
    <>
      {/* Grok's limit is asked of its CLI, not copied from a reply. */}
      <div className="ag-note is-two-lines">
        {provider !== "grok"
          ? A.waitingForLimits
          : snapshot.grok?.failure
            ? grokFailureText(snapshot.grok.failure)
            : A.grokWaitingForLimits}
      </div>
      {lastUsed}
    </>
  );
}

// MARK: Spending

export function SpendCard(props: { snapshot: AgentSnapshot; providers: Provider[]; period: AgentPeriod }) {
  useLocale();
  const { snapshot, providers, period } = props;
  const usage = snapshot.periods[period];
  const priced = fullyPriced(usage);
  const rate = cacheHitRate(usage.total.tokens);
  const footer = [A.tokens(tokens(tokenTotal(usage.total.tokens)))];
  if (rate && rate > 0) footer.push(A.cached(percent(rate)));
  return (
    <Card>
      <CardHeader title={A.spendCard} icon={CircleDollarSign}>
        {period === "month"
          ? providers.map((provider) => {
              const plan = snapshot.plans[provider];
              const spent = usage.byProvider[provider]?.cost ?? 0;
              if (!plan?.monthlyPrice || plan.monthlyPrice <= 0 || spent <= 0) return null;
              const ratio = spent / plan.monthlyPrice;
              const multiple = `${ratio.toFixed(ratio < 10 ? 1 : 0)}×`;
              return (
                <Chip
                  key={provider}
                  tint={PROVIDER_TINTS[provider]}
                  title={A.planMultiple(multiple, `${PROVIDER_NAMES[provider]} ${plan.name}`)}
                >
                  {multiple}
                </Chip>
              );
            })
          : null}
      </CardHeader>
      <div className="ag-spend-line" title={priced ? A.valueNote : A.unpriced}>
        <span className="ag-spend-value">{(priced ? "" : "≥ ") + cost(usage.total.cost)}</span>
        <span className="ag-caption">{A.apiValue}</span>
      </div>
      <SplitBar usage={usage.byProvider} providers={providers} byCost={priced} />
      <div className="ag-footer" title={A.saved(cost(usage.total.savings))}>
        {footer.join(" · ")}
      </div>
      {shownBalances(snapshot, providers).map((balance) => (
        <BalanceRow key={balance.id} balance={balance} />
      ))}
    </Card>
  );
}

/** Prepaid credit left, under the spending it pays for (#602). */
function BalanceRow({ balance }: { balance: Balance }) {
  useLocale();
  const name = balance.id === "grok.plan" ? A.planCredit : A.teamCredit;
  const amount = `${balance.estimated ? "≈ " : ""}${cost(balance.amount)}`;
  return (
    <div
      className="ag-balance"
      title={`${name} · ${A.left(amount)}${balance.estimated ? ` · ${A.creditEstimated}` : ""}`}
    >
      <Mark provider={balance.provider} size={9} />
      <span className="ag-balance-name">{name}</span>
      <span className="ag-balance-amount">{amount}</span>
    </div>
  );
}

/** Every agent keeps a 4 pt sliver; the rest shares what is left, with 2 pt gaps. */
function SplitBar(props: { usage: Partial<Record<Provider, Totals>>; providers: Provider[]; byCost: boolean }) {
  useLocale();
  const parts = props.providers.map((p) => ({ provider: p, value: weight(props.usage[p], props.byCost) }));
  const shown = parts.filter((p) => p.value > 0);
  const total = shown.reduce((sum, p) => sum + p.value, 0);
  if (total <= 0) return <div className="ag-split is-empty" aria-hidden />;
  const fixed = 4 * shown.length + 2 * (shown.length - 1);
  return (
    <div className="ag-split" aria-hidden>
      {shown.map((p) => (
        <span
          key={p.provider}
          style={{
            background: PROVIDER_TINTS[p.provider],
            width: `calc(4px + (100% - ${fixed}px) * ${p.value / total})`,
          }}
        />
      ))}
    </div>
  );
}

// MARK: Now

export function LiveCard(props: { snapshot: AgentSnapshot; providers: Provider[]; now: number }) {
  useLocale();
  const live = props.snapshot.live.filter((s) => props.providers.includes(s.provider));
  const first = live[0];
  return (
    <Card>
      <CardHeader title={A.liveCard} icon={Waves} tint={first ? PROVIDER_TINTS[first.provider] : undefined}>
        {live.length > 2 ? <Chip>+{live.length - 2}</Chip> : null}
        {first ? <Pulse tint={PROVIDER_TINTS[first.provider]} /> : null}
      </CardHeader>
      {live.length === 0 ? (
        <div className="ag-rows">
          {props.providers.map((provider) => {
            const last = props.snapshot.lastActivity[provider];
            return (
              <div key={provider} className="ag-idle-row">
                <Glyph provider={provider} size={9} working={false} />
                <span className="ag-idle-name">{PROVIDER_NAMES[provider]}</span>
                <span className="ag-spacer" />
                <span className="ag-caption">{last ? relative(last, props.now) : A.idle}</span>
              </div>
            );
          })}
        </div>
      ) : (
        <LiveRows live={live.slice(0, 2)} />
      )}
    </Card>
  );
}

/** Ticks every second for the elapsed clocks. */
function LiveRows({ live }: { live: LiveSession[] }) {
  useLocale();
  const now = useClock(1000);
  return (
    <div className="ag-rows">
      {live.map((session) => {
        const sub = [
          modelName(session.model),
          session.tokens.output > 0 ? A.written(tokens(session.tokens.output)) : "",
          session.cost > 0 ? cost(session.cost) : "",
        ].filter(Boolean);
        return (
          <div
            key={session.id}
            className="ag-live-row"
            title={`${A.tokens(tokens(tokenTotal(session.tokens)))} · ${A.cached(percent(cacheHitRate(session.tokens) ?? 0))}`}
          >
            <div className="ag-limit-line">
              <Glyph provider={session.provider} size={9} />
              <span className="ag-live-name">
                {middleTruncate(session.project || PROVIDER_NAMES[session.provider])}
              </span>
              <span className="ag-spacer" />
              <span className="ag-live-clock" style={{ color: PROVIDER_TINTS[session.provider] }}>
                {clock((now - session.started) / 1000)}
              </span>
            </div>
            <div className="ag-caption">{sub.join(" · ")}</div>
          </div>
        );
      })}
    </div>
  );
}

/** Long project names lose their middle, so both ends still read. */
export function middleTruncate(text: string, max = 28): string {
  if (text.length <= max) return text;
  const head = Math.ceil((max - 1) / 2);
  return `${text.slice(0, head)}…${text.slice(text.length - (max - 1 - head))}`;
}

// MARK: Trend

export function TrendCard(props: { snapshot: AgentSnapshot; providers: Provider[]; period: AgentPeriod }) {
  useLocale();
  const { snapshot, providers, period } = props;
  const [hovered, setHovered] = useState<number | null>(null);
  const buckets = period === "today" ? snapshot.hours : snapshot.days.slice(-(period === "week" ? 7 : 30));
  const byCost = fullyPriced(snapshot.periods[period]);
  const value = (t: Totals, inCost: boolean) => (inCost ? cost(t.cost) : A.tokens(tokens(tokenTotal(t.tokens))));
  const label = (ms: number, long: boolean) => {
    const date = new Date(ms);
    if (period === "today") return dateTimeFormat({ hour: "numeric" }).format(date);
    if (period === "week" && !long) return dateTimeFormat({ weekday: "narrow" }).format(date);
    return shortDate(ms);
  };
  const pointed = hovered !== null ? buckets.find((b) => b.start === hovered) : undefined;
  const caption = pointed
    ? [
        label(pointed.start, true),
        value(total(pointed), byCost),
        ...(byCost ? [value(total(pointed), false)] : []),
      ].join(" · ")
    : `${periodName(period)} · ${value(snapshot.periods[period].total, byCost)}`;
  const marks =
    period === "week"
      ? buckets.map((_, i) => i)
      : buckets.length
        ? [0, Math.floor(buckets.length / 2), buckets.length - 1]
        : [];
  return (
    <Card>
      <CardHeader title={A.trendCard} icon={ChartColumn}>
        <span className="ag-caption is-medium">{caption}</span>
      </CardHeader>
      <Bars buckets={buckets} providers={providers} byCost={byCost} hovered={hovered} onHover={setHovered} />
      <div className={`ag-axis${period === "week" ? " is-even" : ""}`} aria-hidden>
        {marks.map((i) => (
          <span key={i}>{label(buckets[i]!.start, false)}</span>
        ))}
      </div>
    </Card>
  );
}

const total = (bucket: Bucket) => sumTotals(Object.values(bucket.byProvider));

/** Stacked bars, one per bucket; hovering one dims the rest to half. */
function Bars(props: {
  buckets: Bucket[];
  providers: Provider[];
  byCost: boolean;
  hovered: number | null;
  onHover(start: number | null): void;
}) {
  useLocale();
  const values = props.buckets.map((b) => props.providers.map((p) => weight(b.byProvider[p], props.byCost)));
  const peak = Math.max(...values.map((v) => v.reduce((a, b) => a + b, 0)), Number.MIN_VALUE);
  const gap = props.buckets.length > 24 ? 2 : 4;
  return (
    <div className="ag-bars" style={{ gap }} onPointerLeave={() => props.onHover(null)} aria-hidden>
      {props.buckets.map((bucket, index) => {
        const parts = values[index]!;
        const sum = parts.reduce((a, b) => a + b, 0);
        const dim = props.hovered !== null && props.hovered !== bucket.start;
        return (
          <span key={bucket.start} className="ag-bar" onPointerEnter={() => props.onHover(bucket.start)}>
            {sum <= 0 ? (
              <span className="ag-bar-empty" />
            ) : (
              <span className="ag-bar-stack" style={{ height: `${(sum / peak) * 100}%` }}>
                {props.providers.map((p, slot) =>
                  parts[slot]! > 0 ? (
                    <span
                      key={p}
                      style={{
                        flexGrow: parts[slot]!,
                        background: PROVIDER_TINTS[p],
                        opacity: dim ? 0.5 : 0.95,
                      }}
                    />
                  ) : null,
                )}
              </span>
            )}
          </span>
        );
      })}
    </div>
  );
}

// MARK: Models and projects

export function ShareCard(props: { title: string; kind: "models" | "projects"; shares: Share[]; byCost: boolean }) {
  useLocale();
  const shown = props.shares.slice(0, 3);
  const peak = Math.max(...shown.map((s) => weight(s.totals, props.byCost)), Number.MIN_VALUE);
  return (
    <Card>
      <CardHeader title={props.title} icon={props.kind === "models" ? Cpu : Folder} />
      {shown.length === 0 ? (
        <div className="ag-note">{A.noActivity}</div>
      ) : (
        <div className="ag-rows">
          {shown.map((share) => {
            const tint = share.provider ? PROVIDER_TINTS[share.provider] : "#ffffff";
            return (
              <div
                key={share.id}
                className="ag-share"
                title={[share.name, A.tokens(tokens(tokenTotal(share.totals.tokens))), cost(share.totals.cost)].join(
                  " · ",
                )}
              >
                <span className="ag-share-name">{middleTruncate(share.name, 24)}</span>
                <span className="ag-share-track">
                  <span
                    style={{
                      width: Math.max(3, (44 * weight(share.totals, props.byCost)) / peak),
                      background: tint,
                    }}
                  />
                </span>
                <span className="ag-share-value">
                  {props.byCost ? cost(share.totals.cost) : tokens(tokenTotal(share.totals.tokens))}
                </span>
              </div>
            );
          })}
        </div>
      )}
    </Card>
  );
}

// MARK: Activity

/** The heatmap's height inside a 118 pt card: padding, the 17 pt header and its 6 pt gap. */
const MAP_HEIGHT = CHART_HEIGHT - 20 - 17 - 6;
const CELL_GAP = 2.5;

export function ActivityCard({ snapshot }: { snapshot: AgentSnapshot }) {
  useLocale();
  const [hovered, setHovered] = useState<number | null>(null);
  const days = snapshot.days;
  const totals = days.map(total);
  const byCost = totals.every((t) => t.unpriced === 0);
  const values = totals.map((t) => weight(t, byCost));
  const levels = heatLevels(values);
  const columns = weekColumns(
    days.map((d, i) => ({ start: d.start, index: i })),
    firstWeekday(),
  );
  const cell = Math.max(1, (MAP_HEIGHT - CELL_GAP * 6) / 7);
  const mapWidth = columns.length * cell + Math.max(0, columns.length - 1) * CELL_GAP;
  const value = (t: Totals) => (byCost ? cost(t.cost) : tokens(tokenTotal(t.tokens)));
  const active = totals.filter((t) => t.requests > 0).length;
  let busiest = -1;
  totals.forEach((t, i) => {
    if (t.requests > 0 && (busiest < 0 || values[i]! > values[busiest]!)) busiest = i;
  });
  const pointedIndex = hovered !== null ? days.findIndex((d) => d.start === hovered) : -1;
  const shownIndex = pointedIndex >= 0 ? pointedIndex : busiest;
  const streakDays = streak(snapshot);
  const todayStart = days[days.length - 1]?.start;
  return (
    <Card>
      <CardHeader title={A.activityCard} icon={Grid3x3}>
        {streakDays > 1 ? (
          <span className="ag-streak" title={A.streak} aria-label={`${A.streak}: ${streakDays}`}>
            <Flame size={10} fill="currentColor" strokeWidth={2} aria-hidden />
            {streakDays}
          </span>
        ) : null}
      </CardHeader>
      <div className="ag-activity">
        <div
          className="ag-heatmap"
          style={{ width: mapWidth, height: MAP_HEIGHT, gap: CELL_GAP }}
          onPointerLeave={() => setHovered(null)}
          aria-hidden
        >
          {columns.map((week, w) => (
            <div key={w} className="ag-heat-week" style={{ gap: CELL_GAP }}>
              {week.map((day, row) =>
                day ? (
                  <span
                    key={row}
                    className="ag-heat-cell"
                    onPointerEnter={() => setHovered(day.start)}
                    style={{
                      width: cell,
                      height: cell,
                      borderRadius: Math.min(2.5, cell / 3),
                      background: `rgba(255,255,255,${heatOpacity(values[day.index]!, levels)})`,
                      boxShadow:
                        hovered === day.start
                          ? "inset 0 0 0 1px rgba(255,255,255,0.9)"
                          : day.start === todayStart
                            ? "inset 0 0 0 1px rgba(255,255,255,0.45)"
                            : undefined,
                    }}
                  />
                ) : (
                  <span key={row} style={{ width: cell, height: cell }} />
                ),
              )}
            </div>
          ))}
        </div>
        <div className="ag-figures">
          <span className="ag-figures-total">{value(sumTotals(totals))}</span>
          <span className="ag-caption">{A.weeks(Math.floor(days.length / 7))}</span>
          <span className="ag-spacer-v" />
          <Figure label={A.activeDays} value={String(active)} />
          {shownIndex >= 0 ? (
            <Figure
              label={
                pointedIndex >= 0
                  ? dateTimeFormat({ weekday: "long" }).format(new Date(days[shownIndex]!.start))
                  : A.busiestDay
              }
              value={`${shortDate(days[shownIndex]!.start)} · ${value(totals[shownIndex]!)}`}
            />
          ) : null}
        </div>
      </div>
    </Card>
  );
}

function Figure({ label, value }: { label: string; value: string }) {
  useLocale();
  return (
    <span className="ag-figure">
      <span className="ag-figure-label">{label}</span>
      <span className="ag-figure-value">{value}</span>
    </span>
  );
}
