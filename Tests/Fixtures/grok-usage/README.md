# Grok `grok usage` fixtures

Test input for `GrokReader` (Mac) and `grok.rs` (Windows and Linux).

## Captured

Real output of Grok CLI 1.0.112 on macOS 27.0.1 (arm64), model `grok-4.7-build`,
with the session and request ids replaced and the paths and text redacted.

- `grok-usage-one-turn.json`, `grok-usage-two-turns.json`, `grok-usage-turn2-only.json`:
  `grok usage <session-id>` and `grok usage <session-id> 2`.
- `grok-usage-no-usage.stderr.txt`: what a session with no model turn prints, exit status 1.
- `grok-headless-*.json`: `grok -p ... --output-format json` for the same prompts, which
  report `input_tokens` without cache reads. The tests check the two outputs against each other.
  `grok-headless-cancelled-turn.json` is a turn that stopped on an edit headless mode cannot
  approve; it still reports tokens and cost.

## Synthetic

Written by hand, because the CLI could not be made to produce them with Grok models
(the Responses API path reports no cache writes, and every call reports a cost).
Their shape comes from `SessionUsageFile`, `UsageSummary` and `TurnUsage` in
`xai-grok-shell/src/session/usage_file.rs` of xai-org/grok-build, where `costUsdTicks` is
left out when no call reported a cost, and `costIsPartial` and `usageIsIncomplete` are
written only when true.

- `synthetic-grok-usage-cache-write.json`: a turn with a cache write.
- `synthetic-grok-usage-unreported-costs.json`: five turns: a cost, a partial cost, no cost,
  incomplete usage with a cost, and a cost of zero.
