// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Grok's plan limit, asked of Grok CLI's own agent server (AgentGrokServer.swift).
//! `grok agent stdio` speaks the Agent Client Protocol over stdio, and its
//! `x.ai/billing` method is what Grok's own `/usage` shows: the share of the
//! plan's weekly or monthly allowance used and when that period ends
//! (`xai-grok-shell/src/extensions/billing.rs` and `credit_balance_from_config`
//! in `xai-grok-pager` in xai-org/grok-build). Grok signs in with its own
//! credentials, which Openbar never reads, and hears only these questions.

use super::cli::{self, Conversation};
use super::model::{LimitSource, LimitWindow, Limits, Provider, Time, WindowKind};
use super::parse::{timestamp, window_kind};
use serde_json::{Value, json};
use std::path::Path;
use std::time::Duration;

const CHECK_TIMEOUT: Duration = Duration::from_secs(20);
const SERVER_ARGS: [&str; 2] = ["agent", "stdio"];
/// The Agent Client Protocol's version, as `initialize` names it.
const PROTOCOL_VERSION: i64 = 1;
/// An extension method goes over the wire with a leading underscore.
pub const BILLING: &str = "_x.ai/billing";
const WEEK_MINUTES: i64 = 7 * 24 * 60;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    Missing,
    /// Signed out, or signed in with an API key, which has no plan.
    NeedsSignIn,
    /// Signed in, with no allowance to show.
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
    pub limits: Limits,
    /// The plan's name, as Grok shows it ("SuperGrok").
    pub plan: Option<String>,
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

/// The allowance in an `x.ai/billing` answer, read as Grok reads it: the
/// newer `creditUsagePercent` and `currentPeriod` first, then the older
/// `used` of `monthlyLimit` and `billingPeriodEnd`. Grok leaves out a field
/// that is zero, so an allowance with nothing used yet has no percent.
pub fn limits(answer: &Value, observed: Time) -> Option<Limits> {
    let config = answer.get("config").filter(|c| c.is_object())?;
    let cents = |key: &str| {
        config
            .get(key)
            .and_then(|c| c.get("val"))
            .and_then(Value::as_f64)
            .unwrap_or(0.0)
            .abs()
    };
    let period = config.get("currentPeriod").filter(|p| p.is_object());
    let end = period
        .and_then(|p| timestamp(p.get("end")))
        .or_else(|| timestamp(config.get("billingPeriodEnd")));
    let start = period
        .and_then(|p| timestamp(p.get("start")))
        .or_else(|| timestamp(config.get("billingPeriodStart")));
    let limit = cents("monthlyLimit");
    let percent = config
        .get("creditUsagePercent")
        .and_then(Value::as_f64)
        .filter(|p| p.is_finite());
    if percent.is_none() && limit <= 0.0 && period.is_none() && end.is_none() {
        return None;
    }
    let used = percent.unwrap_or(if limit > 0.0 {
        cents("used") / limit * 100.0
    } else {
        0.0
    });
    let named = period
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
    Some(Limits {
        provider: Provider::Grok,
        windows: vec![LimitWindow::new(id, kind, minutes, None, used, end)],
        observed_at: observed,
        source: LimitSource::Account,
    })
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
    let limits = limits(answer, observed).ok_or(Failure::NoPlan)?;
    Ok(Reading {
        limits,
        plan: plan(answer),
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
    let env = vec![("PATH".to_string(), cli::child_path(executable))];
    let mut channel = Conversation::start(executable, &SERVER_ARGS, &env, &[], CHECK_TIMEOUT)
        .ok_or(Failure::Unreachable)?;
    let result = ask(
        &mut channel,
        1,
        "initialize",
        json!({
            "protocolVersion": PROTOCOL_VERSION,
            "clientCapabilities": {"fs": {"readTextFile": false, "writeTextFile": false}, "terminal": false},
            "clientInfo": {"name": "openbar", "title": "Openbar", "version": env!("CARGO_PKG_VERSION")},
        }),
    )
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

    #[test]
    fn a_weekly_allowance_is_a_weekly_window_that_resets_at_the_period_end() {
        let a = answer(
            r#"{"config":{"creditUsagePercent":37.5,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-12-14T00:00:00Z","end":"2026-12-21T00:00:00Z"},"history":[]},"subscription_tier":"SuperGrok"}"#,
        );
        let r = reading(&a, OBSERVED).unwrap();
        assert_eq!(r.plan.as_deref(), Some("SuperGrok"));
        assert_eq!(r.limits.provider, Provider::Grok);
        assert_eq!(r.limits.source, LimitSource::Account);
        let w = &r.limits.windows[0];
        assert_eq!(r.limits.windows.len(), 1);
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
        let a = answer(
            r#"{"config":{"monthlyLimit":{"val":-5000},"used":{"val":-1250},"billingPeriodStart":"2026-12-01T00:00:00Z","billingPeriodEnd":"2026-12-31T00:00:00Z"}}"#,
        );
        let w = &limits(&a, OBSERVED).unwrap().windows[0];
        assert_eq!((w.id.as_str(), w.kind), ("grok.period", WindowKind::Other));
        assert_eq!(w.minutes, Some(30 * 24 * 60));
        assert_eq!(w.used_percent, 25.0);
        assert!(w.resets_at.is_some());
        let monthly = answer(
            r#"{"config":{"creditUsagePercent":120,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_MONTHLY","end":"2026-12-31T00:00:00Z"}}}"#,
        );
        let w = &limits(&monthly, OBSERVED).unwrap().windows[0];
        assert_eq!(
            (w.id.as_str(), w.kind, w.minutes),
            ("grok.monthly", WindowKind::Other, None)
        );
        assert_eq!(w.used_percent, 100.0);
    }

    #[test]
    fn nothing_used_yet_is_zero_and_no_allowance_is_no_plan() {
        // Grok leaves out a zero, so a fresh week has no percent at all.
        let fresh = answer(
            r#"{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-12-21T00:00:00Z"}}}"#,
        );
        assert_eq!(
            limits(&fresh, OBSERVED).unwrap().windows[0].used_percent,
            0.0
        );
        for none in [
            r#"{}"#,
            r#"{"config":null}"#,
            r#"{"config":{"history":[]}}"#,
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
        assert_eq!(r.limits.windows[0].used_percent, 61.0);
        assert_eq!(r.limits.observed_at, OBSERVED);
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
