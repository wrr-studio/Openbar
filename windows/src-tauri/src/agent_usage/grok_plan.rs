// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Grok's plan limit, asked of Grok CLI's own agent server (AgentGrokServer.swift).
//! `grok agent stdio` speaks the Agent Client Protocol over stdio, and its
//! `x.ai/billing` method is what Grok's own `/usage` shows: the share of the
//! plan's weekly or monthly allowance used and when that period ends, the
//! credit bought on top of it, and what was spent of a pay-as-you-go limit
//! (`xai-grok-shell/src/extensions/billing.rs` and `credit_balance_from_config`
//! in `xai-grok-pager` in xai-org/grok-build). Grok signs in with its own
//! credentials, which Openbar never reads, and hears only these questions.

use super::cli::{self, Conversation};
use super::model::{LimitWindow, Time, WindowKind};
use super::parse::{timestamp, window_kind};
use serde_json::{Value, json};
use std::path::Path;
use std::sync::Mutex;
use std::time::{Duration, Instant};

const CHECK_TIMEOUT: Duration = Duration::from_secs(20);
const SERVER_ARGS: [&str; 2] = ["agent", "stdio"];
/// The Agent Client Protocol's version, as `initialize` names it.
const PROTOCOL_VERSION: i64 = 1;
/// An extension method goes over the wire with a leading underscore.
pub const BILLING: &str = "_x.ai/billing";
/// The window of what is spent past the plan's allowance.
pub const PAY_AS_YOU_GO: &str = "grok.payg";
const WEEK_MINUTES: i64 = 7 * 24 * 60;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    Missing,
    /// Signed out, or signed in with an API key, which has no plan.
    NeedsSignIn,
    /// Signed in, with no allowance, credit or limit to show.
    NoPlan,
    /// A Grok from before `x.ai/billing`.
    Outdated,
    Refused,
    Unreachable,
}

impl Failure {
    pub fn key(self) -> &'static str {
        match self {
            Failure::Missing => "missing",
            Failure::NeedsSignIn => "needsSignIn",
            Failure::NoPlan => "noPlan",
            Failure::Outdated => "outdated",
            Failure::Refused => "refused",
            Failure::Unreachable => "unreachable",
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Reading {
    /// The plan's allowance, then the pay-as-you-go limit.
    pub windows: Vec<LimitWindow>,
    /// Credit bought beside the plan and not spent yet, in US dollars; None
    /// without any, as Grok's `/usage` leaves it out.
    pub credit: Option<f64>,
    /// The plan's name, as Grok shows it ("SuperGrok").
    pub plan: Option<String>,
    pub observed_at: Time,
}

impl Reading {
    /// When the plan lets Grok work again: the latest reset among its spent
    /// windows. None while something else pays: Grok goes on with prepaid
    /// credit, or as pay as you go up to its limit.
    pub fn spent_until(&self) -> Option<Time> {
        const SPENT: f64 = 99.5;
        let paid = self.credit.is_some_and(|c| c > 0.0)
            || self
                .windows
                .iter()
                .any(|w| w.spend.is_some() && w.used_percent < SPENT);
        self.windows
            .iter()
            .filter(|w| !paid && w.spend.is_none() && w.used_percent >= SPENT)
            .filter_map(|w| w.resets_at)
            .reduce(f64::max)
    }
}

/// Every minute while the page shows, every five otherwise, as Claude's; a
/// failure only the person can fix waits half an hour.
pub fn interval(failure: Option<Failure>, unreachable_streak: u32, page_visible: bool) -> f64 {
    match failure {
        None if page_visible => 60.0,
        None => 300.0,
        Some(Failure::Unreachable | Failure::Refused) => {
            (300.0 * 2f64.powi(unreachable_streak.saturating_sub(1).min(3) as i32)).min(1800.0)
        }
        Some(_) => 1800.0,
    }
}

/// ACP's errors: -32000 asks for authentication, -32601 is a method this Grok
/// does not have.
pub fn failure(error: Option<&Value>) -> Failure {
    let code = error.and_then(|e| e.get("code")).and_then(Value::as_i64);
    let message = error
        .and_then(|e| e.get("message"))
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_lowercase();
    let data = error
        .and_then(|e| e.get("data"))
        .map(|d| d.to_string().to_lowercase())
        .unwrap_or_default();
    if code == Some(-32601) || message.contains("method not found") {
        Failure::Outdated
    } else if code == Some(-32000)
        || message.contains("auth")
        || data.contains("grok login")
        || data.contains("authentication")
    {
        Failure::NeedsSignIn
    } else {
        Failure::Refused
    }
}

/// An amount in the answer's `config`, in cents. Grok keeps what the person
/// has as a negative number, so only its size counts, and leaves out a zero.
fn cents(config: &Value, key: &str) -> f64 {
    config
        .get(key)
        .and_then(|c| c.get("val"))
        .and_then(Value::as_f64)
        .filter(|v| v.is_finite())
        .unwrap_or(0.0)
        .abs()
}

/// When the answer's period began and ends: the newer `currentPeriod` first.
fn period(config: &Value) -> (Option<Time>, Option<Time>) {
    let current = config.get("currentPeriod").filter(|p| p.is_object());
    let edge = |key: &str, older: &str| {
        current
            .and_then(|p| timestamp(p.get(key)))
            .or_else(|| timestamp(config.get(older)))
    };
    (
        edge("start", "billingPeriodStart"),
        edge("end", "billingPeriodEnd"),
    )
}

/// The allowance in an `x.ai/billing` answer, read as Grok reads it: the
/// newer `creditUsagePercent` and `currentPeriod` first, then the older
/// `used` of `monthlyLimit` and `billingPeriodEnd`. Grok leaves out a field
/// that is zero, so an allowance with nothing used yet has no percent.
fn allowance(config: &Value) -> Option<LimitWindow> {
    let current = config.get("currentPeriod").filter(|p| p.is_object());
    let (start, end) = period(config);
    let limit = cents(config, "monthlyLimit");
    let percent = config
        .get("creditUsagePercent")
        .and_then(Value::as_f64)
        .filter(|p| p.is_finite());
    if percent.is_none() && limit <= 0.0 && current.is_none() && end.is_none() {
        return None;
    }
    let used = percent.unwrap_or(if limit > 0.0 {
        cents(config, "used") / limit * 100.0
    } else {
        0.0
    });
    let named = current
        .and_then(|p| p.get("type"))
        .and_then(Value::as_str)
        .unwrap_or("");
    let span = start
        .zip(end)
        .map(|(s, e)| ((e - s) / 60.0).round() as i64)
        .filter(|m| *m > 0);
    let (id, kind, minutes) = if named.contains("WEEKLY") {
        (
            "grok.weekly",
            WindowKind::Weekly,
            span.or(Some(WEEK_MINUTES)),
        )
    } else if named.contains("MONTHLY") {
        ("grok.monthly", WindowKind::Other, span)
    } else {
        ("grok.period", window_kind(span), span)
    };
    Some(LimitWindow::new(id, kind, minutes, None, used, end))
}

/// What was spent past the allowance, of the limit the person set for it:
/// `onDemandUsed` of `onDemandCap`. An older answer has no `onDemandUsed`,
/// only a `used` past the `monthlyLimit`. None while it is off.
fn pay_as_you_go(answer: &Value, config: &Value) -> Option<LimitWindow> {
    if answer.get("on_demand_enabled").and_then(Value::as_bool) == Some(false) {
        return None;
    }
    let used = if config.get("onDemandUsed").is_some_and(Value::is_object) {
        cents(config, "onDemandUsed")
    } else {
        (cents(config, "used") - cents(config, "monthlyLimit")).max(0.0)
    };
    LimitWindow::spending(
        PAY_AS_YOU_GO,
        used / 100.0,
        cents(config, "onDemandCap") / 100.0,
        period(config).1,
    )
}

/// The plan's name Grok shows beside the allowance.
pub fn plan(answer: &Value) -> Option<String> {
    ["subscription_tier", "subscriptionTier"]
        .iter()
        .find_map(|k| answer.get(*k).and_then(Value::as_str))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
}

pub fn reading(answer: &Value, observed: Time) -> Result<Reading, Failure> {
    let config = answer
        .get("config")
        .filter(|c| c.is_object())
        .ok_or(Failure::NoPlan)?;
    let windows: Vec<LimitWindow> = [allowance(config), pay_as_you_go(answer, config)]
        .into_iter()
        .flatten()
        .collect();
    let credit = Some(cents(config, "prepaidBalance") / 100.0).filter(|c| *c > 0.0);
    if windows.is_empty() && credit.is_none() {
        return Err(Failure::NoPlan);
    }
    Ok(Reading {
        windows,
        credit,
        plan: plan(answer),
        observed_at: observed,
    })
}

/// The answer to `id`; notifications and the server's own requests are skipped.
pub fn response(next: &mut dyn FnMut() -> Option<Value>, id: i64) -> Result<Value, Failure> {
    while let Some(message) = next() {
        if message.get("method").is_some() || message.get("id").and_then(Value::as_i64) != Some(id)
        {
            continue;
        }
        if let Some(result) = message.get("result").filter(|r| r.is_object()) {
            return Ok(result.clone());
        }
        return Err(failure(message.get("error")));
    }
    Err(Failure::Unreachable)
}

/// The models `initialize` listed (`_meta.modelState`), and when, for New
/// session: a check of the plan keeps them, so most often nothing more is asked.
static MODELS: Mutex<Option<(Instant, Value)>> = Mutex::new(None);
const MODELS_FRESH: Duration = Duration::from_secs(6 * 60 * 60);

fn keep_models(hello: &Value) {
    if let Some(state) = hello.pointer("/_meta/modelState").filter(|s| s.is_object()) {
        *MODELS.lock().unwrap() = Some((Instant::now(), state.clone()));
    }
}

/// Grok's models as it last listed them, asked for when that was long ago.
pub fn models() -> Option<Value> {
    let kept = MODELS.lock().unwrap().clone();
    if let Some((at, state)) = &kept
        && at.elapsed() < MODELS_FRESH
    {
        return Some(state.clone());
    }
    if let Some(executable) = super::grok::executable()
        && let Some(mut channel) = open(&executable)
    {
        let hello = initialize(&mut channel);
        channel.end(Duration::from_secs(2));
        if let Ok(hello) = hello {
            keep_models(&hello);
        }
    }
    MODELS.lock().unwrap().as_ref().map(|(_, s)| s.clone())
}

fn open(executable: &Path) -> Option<Conversation> {
    let env = vec![("PATH".to_string(), cli::child_path(executable))];
    Conversation::start(executable, &SERVER_ARGS, &env, &[], CHECK_TIMEOUT)
}

fn initialize(channel: &mut Conversation) -> Result<Value, Failure> {
    ask(
        channel,
        1,
        "initialize",
        json!({
            "protocolVersion": PROTOCOL_VERSION,
            "clientCapabilities": {"fs": {"readTextFile": false, "writeTextFile": false}, "terminal": false},
            "clientInfo": {"name": "openbar", "title": "Openbar", "version": env!("CARGO_PKG_VERSION")},
        }),
    )
}

fn ask(channel: &mut Conversation, id: i64, method: &str, params: Value) -> Result<Value, Failure> {
    if !channel.send(&json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params})) {
        return Err(Failure::Unreachable);
    }
    response(&mut || channel.next(), id)
}

/// `initialize`, then `x.ai/billing`, in one short conversation with the
/// `grok` the usage is read with.
pub fn check(now: &dyn Fn() -> Time) -> Result<Reading, Failure> {
    check_with(&super::grok::executable().ok_or(Failure::Missing)?, now)
}

pub fn check_with(executable: &Path, now: &dyn Fn() -> Time) -> Result<Reading, Failure> {
    let mut channel = open(executable).ok_or(Failure::Unreachable)?;
    let result = initialize(&mut channel)
        .inspect(keep_models)
        .and_then(|_| ask(&mut channel, 2, BILLING, json!({})))
        .and_then(|answer| reading(&answer, now()));
    channel.end(Duration::from_secs(2));
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    const OBSERVED: Time = 1_797_000_000.0;

    fn answer(json: &str) -> Value {
        serde_json::from_str(json).unwrap()
    }

    fn windows(json: &str) -> Vec<LimitWindow> {
        reading(&answer(json), OBSERVED).unwrap().windows
    }

    #[test]
    fn a_weekly_allowance_is_a_weekly_window_that_resets_at_the_period_end() {
        let a = answer(
            r#"{"config":{"creditUsagePercent":37.5,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-12-14T00:00:00Z","end":"2026-12-21T00:00:00Z"},"history":[]},"subscription_tier":"SuperGrok"}"#,
        );
        let r = reading(&a, OBSERVED).unwrap();
        assert_eq!(r.plan.as_deref(), Some("SuperGrok"));
        assert_eq!(r.observed_at, OBSERVED);
        assert_eq!(r.credit, None);
        let w = &r.windows[0];
        assert_eq!(r.windows.len(), 1);
        assert_eq!(
            (w.id.as_str(), w.kind, w.minutes),
            ("grok.weekly", WindowKind::Weekly, Some(WEEK_MINUTES))
        );
        assert_eq!(w.used_percent, 37.5);
        assert_eq!(w.resets_at, Some(1_797_811_200.0));
        assert_eq!(w.scope, None);
    }

    #[test]
    fn a_monthly_allowance_keeps_its_length_and_the_older_fields_still_count() {
        let w = &windows(
            r#"{"config":{"monthlyLimit":{"val":-5000},"used":{"val":-1250},"billingPeriodStart":"2026-12-01T00:00:00Z","billingPeriodEnd":"2026-12-31T00:00:00Z"}}"#,
        )[0];
        assert_eq!((w.id.as_str(), w.kind), ("grok.period", WindowKind::Other));
        assert_eq!(w.minutes, Some(30 * 24 * 60));
        assert_eq!(w.used_percent, 25.0);
        assert!(w.resets_at.is_some());
        let w = &windows(
            r#"{"config":{"creditUsagePercent":120,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_MONTHLY","end":"2026-12-31T00:00:00Z"}}}"#,
        )[0];
        assert_eq!(
            (w.id.as_str(), w.kind, w.minutes),
            ("grok.monthly", WindowKind::Other, None)
        );
        assert_eq!(w.used_percent, 100.0);
    }

    #[test]
    fn nothing_used_yet_is_zero_and_no_allowance_is_no_plan() {
        // Grok leaves out a zero, so a fresh week has no percent at all.
        let fresh = windows(
            r#"{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-12-21T00:00:00Z"}}}"#,
        );
        assert_eq!(fresh[0].used_percent, 0.0);
        for none in [
            r#"{}"#,
            r#"{"config":null}"#,
            r#"{"config":{"history":[]}}"#,
            // A zero amount arrives as an empty object.
            r#"{"config":{"prepaidBalance":{},"onDemandCap":{},"onDemandUsed":{}}}"#,
        ] {
            assert_eq!(
                reading(&answer(none), OBSERVED),
                Err(Failure::NoPlan),
                "{none}"
            );
        }
        assert_eq!(plan(&answer(r#"{"subscription_tier":"  "}"#)), None);
    }

    #[test]
    fn credit_and_a_pay_as_you_go_limit_come_beside_the_allowance() {
        let r = reading(
            &answer(
                r#"{"config":{"creditUsagePercent":100,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-12-21T00:00:00Z"},"prepaidBalance":{"val":-1234},"onDemandCap":{"val":5000},"onDemandUsed":{"val":355}},"on_demand_enabled":true}"#,
            ),
            OBSERVED,
        )
        .unwrap();
        assert_eq!(r.credit, Some(12.34));
        assert_eq!(r.windows.len(), 2);
        let w = &r.windows[1];
        assert_eq!((w.id.as_str(), w.kind), (PAY_AS_YOU_GO, WindowKind::Other));
        let spend = w.spend.unwrap();
        assert_eq!((spend.used, spend.limit), (3.55, 50.0));
        assert!((w.used_percent - 7.1).abs() < 1e-9);
        assert_eq!(w.resets_at, Some(1_797_811_200.0));
        // Nothing spent of it yet, which Grok leaves out.
        let unused = windows(r#"{"config":{"onDemandCap":{"val":5000},"onDemandUsed":{}}}"#);
        assert_eq!(unused.len(), 1);
        assert_eq!(unused[0].spend.unwrap().used, 0.0);
        // Off, or without a limit: nothing to measure.
        for off in [
            r#"{"config":{"creditUsagePercent":5,"onDemandCap":{"val":5000}},"on_demand_enabled":false}"#,
            r#"{"config":{"creditUsagePercent":5,"onDemandUsed":{"val":355}}}"#,
        ] {
            assert_eq!(windows(off).len(), 1, "{off}");
        }
        // An older answer tells it only as use past the plan's own limit.
        let older = windows(
            r#"{"config":{"monthlyLimit":{"val":2000},"used":{"val":2600},"onDemandCap":{"val":1000}}}"#,
        );
        assert_eq!(older[1].spend.unwrap().used, 6.0);
        // Credit alone, with no plan, is still a reading.
        let credit = reading(
            &answer(r#"{"config":{"prepaidBalance":{"val":500}}}"#),
            OBSERVED,
        )
        .unwrap();
        assert_eq!((credit.credit, credit.windows.len()), (Some(5.0), 0));
    }

    #[test]
    fn errors_say_whether_to_sign_in_update_or_wait() {
        let e = |j: &str| failure(Some(&answer(j)));
        assert_eq!(
            e(
                r#"{"code":-32000,"message":"Authentication required","data":"Billing data requires auth with grok.com. Run `grok login` to authenticate."}"#
            ),
            Failure::NeedsSignIn
        );
        assert_eq!(
            e(r#"{"code":-32601,"message":"Method not found"}"#),
            Failure::Outdated
        );
        assert_eq!(
            e(
                r#"{"code":-32603,"message":"Internal error","data":"Billing service error: HTTP 503"}"#
            ),
            Failure::Refused
        );
        assert_eq!(failure(None), Failure::Refused);
    }

    #[test]
    fn the_answer_to_the_question_is_picked_out_of_what_else_is_said() {
        let mut lines = vec![
            json!({"jsonrpc": "2.0", "method": "session/update", "params": {}}),
            json!({"jsonrpc": "2.0", "id": 1, "result": {"old": true}}),
            json!({"jsonrpc": "2.0", "id": 2, "result": {"config": null}}),
        ]
        .into_iter();
        assert_eq!(
            response(&mut || lines.next(), 2),
            Ok(json!({"config": null}))
        );
        let mut refused =
            vec![json!({"id": 2, "error": {"code": -32601, "message": "Method not found"}})]
                .into_iter();
        assert_eq!(response(&mut || refused.next(), 2), Err(Failure::Outdated));
        assert_eq!(response(&mut || None, 2), Err(Failure::Unreachable));
    }

    /// A stand-in for `grok agent stdio` that answers as Grok does.
    #[cfg(unix)]
    fn server(name: &str, billing: &str) -> std::path::PathBuf {
        use std::os::unix::fs::PermissionsExt;
        let dir =
            std::env::temp_dir().join(format!("openbar-grok-plan-{}-{name}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("grok");
        std::fs::write(
            &path,
            format!(
                "#!/bin/sh\n[ \"$1 $2\" = 'agent stdio' ] || exit 2\necho 'not json'\nwhile IFS= read -r line; do\n  case \"$line\" in\n    *'\"initialize\"'*) echo '{{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{{\"protocolVersion\":1}}}}' ;;\n    *'\"_x.ai/billing\"'*) echo '{{\"jsonrpc\":\"2.0\",\"method\":\"_x.ai/notice\",\"params\":{{}}}}'; echo '{billing}' ;;\n  esac\ndone\n"
            ),
        )
        .unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
        path
    }

    #[cfg(unix)]
    #[test]
    fn a_real_conversation_brings_the_allowance() {
        let grok = server(
            "plan",
            r#"{"jsonrpc":"2.0","id":2,"result":{"config":{"creditUsagePercent":61,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-12-21T00:00:00Z"}},"subscription_tier":"SuperGrok Heavy"}}"#,
        );
        let r = check_with(&grok, &|| OBSERVED).unwrap();
        assert_eq!(r.plan.as_deref(), Some("SuperGrok Heavy"));
        assert_eq!(r.windows[0].used_percent, 61.0);
        assert_eq!(r.observed_at, OBSERVED);
        let signed_out = server(
            "signed-out",
            r#"{"jsonrpc":"2.0","id":2,"error":{"code":-32000,"message":"Authentication required","data":"Run `grok login` to authenticate."}}"#,
        );
        assert_eq!(
            check_with(&signed_out, &|| OBSERVED),
            Err(Failure::NeedsSignIn)
        );
        for path in [grok, signed_out] {
            let _ = std::fs::remove_dir_all(path.parent().unwrap());
        }
        assert_eq!(
            check_with(Path::new("/nonexistent/grok"), &|| OBSERVED),
            Err(Failure::Unreachable)
        );
    }

    #[test]
    fn checks_back_off_after_failures() {
        assert_eq!(interval(None, 0, true), 60.0);
        assert_eq!(interval(None, 0, false), 300.0);
        assert_eq!(interval(Some(Failure::Unreachable), 1, true), 300.0);
        assert_eq!(interval(Some(Failure::Unreachable), 9, true), 1800.0);
        assert_eq!(interval(Some(Failure::NeedsSignIn), 0, true), 1800.0);
        assert_eq!(interval(Some(Failure::NoPlan), 0, false), 1800.0);
    }
}
