// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! An xAI API team's money (#602, AgentXAITeam.swift): the prepaid credit it
//! has left and what it was invoiced of its monthly spending limit, asked of
//! xAI's Management API with a management key the person made and pasted.
//! The bill of `api.x.ai`, apart from a SuperGrok plan, which Grok CLI
//! answers for itself (`grok_plan`).
//!
//! The key names its team (`/auth/management-keys/validation`), so nobody
//! has to look an id up. The balance is a ledger that xAI settles when a
//! month closes (`prepaid/balance`): what this month has taken from it is in
//! the preview of its invoice, along with the limit. Both keep what the team
//! has as a negative number of cents. See
//! https://docs.x.ai/developers/rest-api-reference/management/billing.
//!
//! The key is kept by the system's own store, never in settings.json, and is
//! sent to `management-api.x.ai` alone.

use super::model::{LimitWindow, Time};
use chrono::{TimeZone, Utc};
use serde_json::Value;
#[cfg(any(windows, target_os = "linux"))]
use std::time::Duration;

const API: &str = "https://management-api.x.ai";
/// The window of what the team is invoiced, of its spending limit.
pub const SPENDING: &str = "grok.spending";
/// Longer than any key xAI makes; what is longer was not a key.
const KEY_MAXIMUM: usize = 512;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    /// Added once, and not in the system's store any more.
    NoKey,
    /// xAI does not know the key: mistyped, deleted, or one for the models.
    InvalidKey,
    /// The key may not read the team's billing.
    NotAllowed,
    /// The key is for a whole organization, which names no team.
    Organization,
    Refused,
    Unreachable,
    /// Linux without a Secret Service to keep the key in.
    NoKeyring,
    /// The system's store would not keep the key.
    NotStored,
    /// The system's store did not open, so whether it has the key is unknown.
    Locked,
    /// The system's store would not give the key up.
    NotRemoved,
}

impl Failure {
    pub fn key(self) -> &'static str {
        match self {
            Failure::NoKey => "noKey",
            Failure::InvalidKey => "invalidKey",
            Failure::NotAllowed => "notAllowed",
            Failure::Organization => "organization",
            Failure::Refused => "refused",
            Failure::Unreachable => "unreachable",
            Failure::NoKeyring => "noKeyring",
            Failure::NotStored => "notStored",
            Failure::Locked => "locked",
            Failure::NotRemoved => "notRemoved",
        }
    }

    /// One that a later check may not meet again, so the last reading stands.
    pub fn passing(self) -> bool {
        matches!(
            self,
            Failure::Refused | Failure::Unreachable | Failure::NoKeyring | Failure::Locked
        )
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Reading {
    /// Prepaid credit left, in US dollars.
    pub credit: f64,
    /// The balance without what this month took from it: xAI did not tell.
    pub credit_is_posted: bool,
    /// What the team was invoiced this month, of its spending limit.
    pub spending: Option<LimitWindow>,
    pub observed_at: Time,
}

/// What a GET brought back: its status and JSON, or none when nothing came.
pub type Get<'a> = &'a dyn Fn(&str) -> Option<(u16, Value)>;

/// Money moves slowly and nobody says how often xAI may be asked: every five
/// minutes while the page shows, every half hour otherwise, and less often
/// after failures. One that only the person can fix waits for them, looking
/// again twice a day in case they fixed it at xAI.
pub fn interval(failure: Option<Failure>, streak: u32, page_visible: bool) -> f64 {
    match failure {
        None if page_visible => 300.0,
        None => 1800.0,
        // Looked at without asking the person to open it.
        Some(Failure::Locked | Failure::NoKeyring) => 300.0,
        Some(f) if f.passing() => {
            (300.0 * 2f64.powi(streak.saturating_sub(1).min(3) as i32)).min(1800.0)
        }
        Some(_) => 43_200.0,
    }
}

/// The key in what was pasted, or none when it can't be one: it goes in a
/// header, so nothing but visible ASCII.
pub fn clean_key(pasted: &str) -> Option<String> {
    let key = pasted.trim();
    (!key.is_empty() && key.len() <= KEY_MAXIMUM && key.bytes().all(|b| b.is_ascii_graphic()))
        .then(|| key.to_owned())
}

/// Whole cents, as text or a number; none for anything else, so an answer
/// that can't be read is never told as $0.00.
fn cents(value: Option<&Value>) -> Option<f64> {
    let value = value?;
    let value = value.get("val").unwrap_or(value);
    let number = match value {
        Value::String(text) => text.trim().parse::<f64>().ok()?,
        other => other.as_f64()?,
    };
    number.is_finite().then_some(number)
}

fn failure(status: u16) -> Option<Failure> {
    match status {
        200..=299 => None,
        401 => Some(Failure::InvalidKey),
        403 | 404 => Some(Failure::NotAllowed),
        _ => Some(Failure::Refused),
    }
}

fn ask(get: Get, path: &str) -> Result<Value, Failure> {
    let (status, body) = get(path).ok_or(Failure::Unreachable)?;
    match failure(status) {
        Some(failure) => Err(failure),
        None => Ok(body),
    }
}

/// The team a key is for. Its id goes into a path, so it is made of nothing
/// that would change one.
pub fn team(answer: &Value) -> Result<String, Failure> {
    let text = |key: &str| {
        answer
            .get(key)
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|t| !t.is_empty())
    };
    if text("scope") == Some("SCOPE_ORGANIZATION") {
        return Err(Failure::Organization);
    }
    text("scopeId")
        .or_else(|| text("teamId"))
        .filter(|id| {
            id.bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
        })
        .map(str::to_owned)
        .ok_or(Failure::Refused)
}

/// The first moment of the month after the invoice's, in UTC.
fn month_end(cycle: Option<&Value>) -> Option<Time> {
    let number = |key: &str| cycle?.get(key)?.as_i64();
    let year = i32::try_from(number("year")?).ok()?;
    let month = u32::try_from(number("month")?)
        .ok()
        .filter(|m| (1..=12).contains(m))?;
    let (year, month) = if month == 12 {
        (year + 1, 1)
    } else {
        (year, month + 1)
    };
    Utc.with_ymd_and_hms(year, month, 1, 0, 0, 0)
        .single()
        .map(|d| d.timestamp() as f64)
}

/// The balance, less what this month took from it, and what the month was
/// invoiced of the limit. The limit counts use, so tax stays out of it.
pub fn reading(balance: &Value, invoice: Option<&Value>, now: Time) -> Result<Reading, Failure> {
    let posted = -cents(balance.get("total")).ok_or(Failure::Refused)?;
    let core = invoice.and_then(|i| i.get("coreInvoice"));
    let used = core.map(|c| match c.get("prepaidCreditsUsed") {
        // Left out while the month took none.
        None | Some(Value::Null) => Some(0.0),
        some => cents(some).map(f64::abs),
    });
    let used = used.flatten();
    let invoiced = core.and_then(|c| {
        ["amountBeforeVat", "amountAfterVat"]
            .iter()
            .find_map(|key| cents(c.get(*key)))
    });
    let limit = invoice.and_then(|i| cents(i.get("effectiveSpendingLimit")));
    let spending = invoiced
        .zip(limit)
        .and_then(|(used, limit)| {
            LimitWindow::spending(SPENDING, used / 100.0, limit / 100.0, None)
        })
        .map(|window| LimitWindow {
            // xAI names the month, not the hour it turns: an estimate.
            estimated_resets_at: month_end(invoice.and_then(|i| i.get("billingCycle")))
                .filter(|end| *end > now),
            ..window
        });
    Ok(Reading {
        credit: (posted - used.unwrap_or(0.0)).max(0.0) / 100.0,
        credit_is_posted: used.is_none(),
        spending,
        observed_at: now,
    })
}

/// The key's team, its balance, and this month's invoice so far. Without the
/// right to see the invoice the balance still counts, as it was posted; an
/// invoice that did not come at all would overstate it, so that check failed.
pub fn check_with(get: Get, now: &dyn Fn() -> Time) -> Result<Reading, Failure> {
    let team = team(&ask(get, "/auth/management-keys/validation")?)?;
    let billing = format!("/v1/billing/teams/{team}");
    let balance = ask(get, &format!("{billing}/prepaid/balance"))?;
    let invoice = match ask(get, &format!("{billing}/postpaid/invoice/preview")) {
        Ok(invoice) => Some(invoice),
        Err(failure) if failure.passing() => return Err(failure),
        Err(_) => None,
    };
    reading(&balance, invoice.as_ref(), now())
}

/// Development builds only: a stand-in Management API for tests
/// (`OPENBAR_XAI_TEST_API`), on this computer alone.
#[cfg(any(windows, target_os = "linux"))]
fn api() -> String {
    std::env::var("OPENBAR_XAI_TEST_API")
        .ok()
        .filter(|url| cfg!(debug_assertions) && url.starts_with("http://127.0.0.1:"))
        .unwrap_or_else(|| API.to_owned())
}

#[cfg(any(windows, target_os = "linux"))]
pub fn check(key: &str, now: &dyn Fn() -> Time) -> Result<Reading, Failure> {
    let api = api();
    let authorization = format!("Bearer {key}");
    let get = |path: &str| {
        let reply = crate::phone::http::send_with(
            "GET",
            &format!("{api}{path}"),
            &[("Authorization", &authorization)],
            None,
            &[],
            Duration::from_secs(20),
        )?;
        Some((
            reply.status,
            serde_json::from_slice(&reply.body).unwrap_or(Value::Null),
        ))
    };
    check_with(&get, now)
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn check(_key: &str, _now: &dyn Fn() -> Time) -> Result<Reading, Failure> {
    let _ = API;
    Err(Failure::Unreachable)
}

// MARK: The key

/// How the key is named in the system's store, as the Mac's keychain names it.
#[cfg(any(windows, target_os = "linux"))]
const ITEM: crate::phone::secret::Item<'static> = crate::phone::secret::Item {
    name: "xai-management",
    label: "Openbar xAI management key",
};

/// Development builds only: a stand-in key, which never reaches the store.
#[cfg(any(windows, target_os = "linux"))]
fn stand_in_key() -> Option<String> {
    cfg!(debug_assertions)
        .then(|| std::env::var("OPENBAR_XAI_TEST_KEY").ok())
        .flatten()
        .and_then(|key| clean_key(&key))
}

/// The key, or None where the store has none. With `ask`, reading it may bring
/// up the keyring's own window, so never on a thread that others wait for.
#[cfg(any(windows, target_os = "linux"))]
pub fn stored_key(identifier: &str, ask: bool) -> Result<Option<String>, Failure> {
    if let Some(key) = stand_in_key() {
        return Ok(Some(key));
    }
    crate::phone::secret::look(identifier, &ITEM, ask)
        .map(|key| key.and_then(|key| clean_key(&key)))
        .map_err(closed)
}

/// Why the store did not open.
#[cfg(any(windows, target_os = "linux"))]
fn closed(failure: crate::phone::secret::Failure) -> Failure {
    match failure {
        crate::phone::secret::Failure::NoKeyring => Failure::NoKeyring,
        crate::phone::secret::Failure::Failed => Failure::Locked,
    }
}

#[cfg(any(windows, target_os = "linux"))]
pub fn store_key(identifier: &str, key: &str) -> Result<(), Failure> {
    use crate::phone::secret;
    secret::write(identifier, &ITEM, key).map_err(|failure| match failure {
        secret::Failure::NoKeyring => Failure::NoKeyring,
        secret::Failure::Failed => Failure::NotStored,
    })
}

/// Takes the key out of the store: done only once it is not there.
#[cfg(any(windows, target_os = "linux"))]
pub fn forget_key(identifier: &str) -> Result<(), Failure> {
    use crate::phone::secret;
    if secret::delete(identifier, &ITEM) {
        return Ok(());
    }
    match secret::look(identifier, &ITEM, false) {
        Ok(None) => Ok(()),
        Err(secret::Failure::NoKeyring) => Err(Failure::NoKeyring),
        _ => Err(Failure::NotRemoved),
    }
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn stored_key(_identifier: &str, _ask: bool) -> Result<Option<String>, Failure> {
    Ok(None)
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn store_key(_identifier: &str, _key: &str) -> Result<(), Failure> {
    Err(Failure::NotStored)
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn forget_key(_identifier: &str) -> Result<(), Failure> {
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::cell::RefCell;

    // 22 December 2026.
    const NOW: Time = 1_797_926_400.0;
    const TEAM: &str = "65c1e471-205f-4566-9c5a-07198badf4ce";

    fn invoice(used: Value, invoiced: &str, limit: &str) -> Value {
        json!({
            "coreInvoice": {
                "lines": [],
                "amountBeforeVat": invoiced,
                "vatCost": "0",
                "amountAfterVat": invoiced,
                "prepaidCredits": {"val": "-4500"},
                "prepaidCreditsUsed": used,
            },
            "effectiveSpendingLimit": limit,
            "billingCycle": {"year": 2026, "month": 12},
        })
    }

    #[test]
    fn the_credit_left_is_the_balance_less_what_this_month_took() {
        let balance = json!({"changes": [], "total": {"val": "-4500"}});
        let r = reading(
            &balance,
            Some(&invoice(json!({"val": "-1216"}), "0", "20000")),
            NOW,
        )
        .unwrap();
        assert_eq!((r.credit, r.credit_is_posted), (32.84, false));
        assert_eq!(r.observed_at, NOW);
        // Left out while the month took none.
        let none = reading(&balance, Some(&invoice(Value::Null, "0", "0")), NOW).unwrap();
        assert_eq!((none.credit, none.credit_is_posted), (45.0, false));
        assert_eq!(none.spending, None, "no limit, nothing to measure");
        // Without the invoice it is what was posted, and says so.
        let posted = reading(&balance, None, NOW).unwrap();
        assert_eq!((posted.credit, posted.credit_is_posted), (45.0, true));
        // More taken than is posted is no debt of the credit.
        let spent = invoice(json!({"val": "-5000"}), "500", "20000");
        assert_eq!(reading(&balance, Some(&spent), NOW).unwrap().credit, 0.0);
    }

    #[test]
    fn the_month_is_measured_against_the_spending_limit() {
        let balance = json!({"total": {"val": "0"}});
        let r = reading(
            &balance,
            Some(&invoice(json!({"val": "0"}), "4210", "20000")),
            NOW,
        )
        .unwrap();
        assert_eq!(r.credit, 0.0);
        let w = r.spending.unwrap();
        assert_eq!(w.id, SPENDING);
        let spend = w.spend.unwrap();
        assert_eq!((spend.used, spend.limit), (42.1, 200.0));
        assert!((w.used_percent - 21.05).abs() < 1e-9);
        assert_eq!(w.resets_at, None, "a month's end is only estimated");
        // 1 January 2027, UTC.
        assert_eq!(w.estimated_resets_at, Some(1_798_761_600.0));
        // Tax is not use, so it takes nothing of the limit.
        let taxed = json!({
            "coreInvoice": {"amountBeforeVat": "1000", "vatCost": "230", "amountAfterVat": "1230"},
            "effectiveSpendingLimit": "2000",
        });
        let w = reading(&balance, Some(&taxed), NOW)
            .unwrap()
            .spending
            .unwrap();
        assert_eq!(w.spend.unwrap().used, 10.0);
        assert_eq!(w.estimated_resets_at, None);
        // A preview of a month gone by does not renew in the past.
        let mut old = invoice(json!({"val": "0"}), "1", "2");
        old["billingCycle"] = json!({"year": 2026, "month": 11});
        let w = reading(&balance, Some(&old), NOW)
            .unwrap()
            .spending
            .unwrap();
        assert_eq!(w.estimated_resets_at, None);
    }

    #[test]
    fn a_balance_that_cant_be_read_is_never_nothing() {
        for answer in [
            json!({}),
            json!({"total": {}}),
            json!({"total": {"val": "soon"}}),
            json!({"total": {"val": null}}),
            Value::Null,
        ] {
            assert_eq!(
                reading(&answer, None, NOW),
                Err(Failure::Refused),
                "{answer}"
            );
        }
        // A number does as well as the text xAI sends.
        assert_eq!(
            reading(&json!({"total": {"val": -250}}), None, NOW)
                .unwrap()
                .credit,
            2.5
        );
    }

    #[test]
    fn a_key_names_its_team_or_says_why_it_cant() {
        assert_eq!(
            team(&json!({"scope": "SCOPE_TEAM", "scopeId": TEAM, "teamId": "old"})),
            Ok(TEAM.to_owned())
        );
        assert_eq!(team(&json!({"teamId": TEAM})), Ok(TEAM.to_owned()));
        assert_eq!(
            team(&json!({"scope": "SCOPE_ORGANIZATION", "scopeId": "org"})),
            Err(Failure::Organization)
        );
        for odd in ["", " ", "../../auth", "a/b", "a?b", "ą"] {
            assert_eq!(
                team(&json!({"scopeId": odd})),
                Err(Failure::Refused),
                "{odd}"
            );
        }
    }

    #[test]
    fn a_check_asks_for_the_team_then_its_balance_and_invoice() {
        let asked = RefCell::new(Vec::new());
        let answers = |path: &str| {
            asked.borrow_mut().push(path.to_owned());
            Some(match path {
                "/auth/management-keys/validation" => {
                    (200, json!({"scope": "SCOPE_TEAM", "scopeId": TEAM}))
                }
                p if p.ends_with("/prepaid/balance") => (200, json!({"total": {"val": "-1000"}})),
                p if p.ends_with("/postpaid/invoice/preview") => {
                    (200, invoice(json!({"val": "-100"}), "0", "5000"))
                }
                _ => panic!("{path}"),
            })
        };
        let r = check_with(&answers, &|| NOW).unwrap();
        assert_eq!(r.credit, 9.0);
        assert!(r.spending.is_some());
        assert_eq!(
            *asked.borrow(),
            [
                "/auth/management-keys/validation".to_owned(),
                format!("/v1/billing/teams/{TEAM}/prepaid/balance"),
                format!("/v1/billing/teams/{TEAM}/postpaid/invoice/preview"),
            ]
        );
    }

    #[test]
    fn a_check_says_what_went_wrong_and_asks_no_further() {
        let with = |validation: u16, balance: u16, preview: Option<u16>| {
            check_with(
                &|path| {
                    if path.starts_with("/auth/") {
                        Some((validation, json!({"scopeId": TEAM})))
                    } else if path.ends_with("/balance") {
                        assert_eq!(validation, 200, "asked past a refused key");
                        Some((balance, json!({"total": {"val": "-1000"}})))
                    } else {
                        assert_eq!(balance, 200, "asked past a refused balance");
                        preview.map(|s| (s, json!({})))
                    }
                },
                &|| NOW,
            )
        };
        assert_eq!(with(401, 200, Some(200)), Err(Failure::InvalidKey));
        assert_eq!(with(503, 200, Some(200)), Err(Failure::Refused));
        assert_eq!(with(200, 403, Some(200)), Err(Failure::NotAllowed));
        assert_eq!(with(200, 429, Some(200)), Err(Failure::Refused));
        // An invoice the key may not see leaves the posted balance.
        let posted = with(200, 200, Some(403)).unwrap();
        assert_eq!((posted.credit, posted.credit_is_posted), (10.0, true));
        // One that did not come this time would overstate it.
        assert_eq!(with(200, 200, Some(500)), Err(Failure::Refused));
        assert_eq!(with(200, 200, None), Err(Failure::Unreachable));
        assert_eq!(check_with(&|_| None, &|| NOW), Err(Failure::Unreachable));
    }

    #[test]
    fn only_what_can_be_a_key_is_taken_for_one() {
        assert_eq!(
            clean_key("  xai-token-abc123\n").as_deref(),
            Some("xai-token-abc123")
        );
        for odd in ["", "   ", "two words", "line\nbreak", "klucz-ą"] {
            assert_eq!(clean_key(odd), None, "{odd:?}");
        }
        assert_eq!(clean_key(&"x".repeat(KEY_MAXIMUM + 1)), None);
    }

    #[test]
    fn checks_are_rare_and_rarer_after_failures() {
        assert_eq!(interval(None, 0, true), 300.0);
        assert_eq!(interval(None, 0, false), 1800.0);
        assert_eq!(interval(Some(Failure::Unreachable), 1, true), 300.0);
        assert_eq!(interval(Some(Failure::Refused), 9, true), 1800.0);
        assert_eq!(interval(Some(Failure::InvalidKey), 0, true), 43_200.0);
    }
}
