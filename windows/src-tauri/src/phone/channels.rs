// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Notifications away from the computer through Discord (#214), next to
//! Telegram: it only tells, and its message is edited to say how a request
//! ended. What needs no network lives here: the settings, the secret's
//! shape and what Discord is sent. The Mac follows the same cases in
//! `AwayChannels.swift`; both are checked against `phone_cases.json`.

use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use super::messages::{self, End, Event, Outcome};
use crate::sessions::file_diff::Change;
use crate::sessions::models::{Permission, Session};

/// The channels besides Telegram. Discord is the one left; the prefs and
/// the commands still name it, so another could come back.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Kind {
    Discord,
}

impl Kind {
    pub const ALL: [Kind; 1] = [Kind::Discord];

    pub fn name(self) -> &'static str {
        match self {
            Kind::Discord => "discord",
        }
    }

    pub fn from_name(name: &str) -> Option<Kind> {
        Kind::ALL.into_iter().find(|k| k.name() == name.trim())
    }

    pub fn title(self) -> &'static str {
        match self {
            Kind::Discord => "Discord",
        }
    }

    /// The name of the item that holds its secret.
    pub fn secret_name(self) -> String {
        format!("away-{}", self.name())
    }

    /// What the secret store shows the item as.
    pub fn secret_label(self) -> String {
        format!("Openbar {}", self.title())
    }
}

/// One channel as Settings keeps it; its address is in the secret store.
#[derive(Clone, Debug, PartialEq)]
pub struct ChannelSettings {
    pub kind: Kind,
    pub enabled: bool,
    pub events: BTreeSet<Event>,
    /// Messages carry only the agent, the project and the kind of request.
    pub hide_code: bool,
}

impl ChannelSettings {
    pub fn new(kind: Kind) -> Self {
        ChannelSettings {
            kind,
            enabled: true,
            events: Event::requests(),
            hide_code: false,
        }
    }

    /// The channels in Settings (`/sessions/awayChannels`), one of each kind
    /// at most, in the order added; kinds Openbar no longer has are passed over.
    pub fn from_prefs(value: &Value) -> Vec<ChannelSettings> {
        let Some(found) = value.pointer("/sessions/awayChannels") else {
            return Vec::new();
        };
        // A list, or the list as text, as the Mac keeps it.
        let parsed;
        let list = match found {
            Value::String(text) => {
                parsed = serde_json::from_str::<Value>(text).unwrap_or(Value::Null);
                &parsed
            }
            other => other,
        };
        let mut out: Vec<ChannelSettings> = Vec::new();
        for item in list.as_array().into_iter().flatten() {
            let Some(kind) = item["kind"].as_str().and_then(Kind::from_name) else {
                continue;
            };
            if out.iter().any(|c| c.kind == kind) {
                continue;
            }
            let d = ChannelSettings::new(kind);
            out.push(ChannelSettings {
                kind,
                enabled: item["enabled"].as_bool().unwrap_or(d.enabled),
                events: match &item["events"] {
                    Value::String(text) => Event::parse(text),
                    other => Event::from_list(Some(other)).unwrap_or(d.events),
                },
                hide_code: item["hideCode"].as_bool().unwrap_or(d.hide_code),
            });
        }
        out
    }
}

/// What reaches the channel, kept in the secret store as JSON.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Secret {
    /// The webhook's address to post to.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub url: Option<String>,
}

impl Secret {
    pub fn decode(text: &str) -> Option<Secret> {
        serde_json::from_str(text).ok()
    }

    /// Everything the kind needs is there and reads.
    pub fn complete(&self, kind: Kind) -> bool {
        match kind {
            Kind::Discord => web_url(self.url.as_deref().unwrap_or("")).is_some(),
        }
    }
}

/// An http or https address with a host, trimmed; nothing else is posted to.
pub fn web_url(text: &str) -> Option<String> {
    let trimmed = text.trim();
    let lower = trimmed.to_ascii_lowercase();
    if !(lower.starts_with("https://") || lower.starts_with("http://")) {
        return None;
    }
    let url = url::Url::parse(trimmed).ok()?;
    if !matches!(url.scheme(), "http" | "https") || url.host_str().is_none_or(str::is_empty) {
        return None;
    }
    Some(trimmed.to_owned())
}

// MARK: Notices

/// What a channel is told about one thing, in plain words.
#[derive(Clone, Debug, PartialEq)]
pub struct Notice {
    pub event: Option<Event>,
    pub agent: String,
    pub project: String,
    pub session: String,
    /// "Wants to run a command.", "Finished.", …
    pub summary: String,
    /// The command, the change, the question or the last reply, cut short;
    /// none with Don't send code on.
    pub detail: Option<String>,
    /// How a request ended, once it has.
    pub outcome: Option<String>,
    /// In quiet hours: delivered without a sound.
    pub silent: bool,
}

impl Notice {
    pub fn title(&self) -> String {
        if self.session.is_empty() || self.session == self.project {
            format!("{} · {}", self.agent, self.project)
        } else {
            format!("{} · {} · {}", self.agent, self.project, self.session)
        }
    }
}

/// The longest detail a notice carries; the rest is on the computer.
pub const DETAIL_LIMIT: usize = 500;
pub const MORE: &str = "The full request is on the computer.";

fn is_line_break(c: char) -> bool {
    matches!(
        c,
        '\n' | '\r' | '\u{0B}' | '\u{0C}' | '\u{85}' | '\u{2028}' | '\u{2029}'
    )
}

/// The request in plain text: the questions with their options, the plan,
/// the files a change touches, or the command.
pub fn plain(ask: &Permission) -> String {
    if ask.asks_questions() {
        return ask
            .questions
            .iter()
            .map(|q| {
                std::iter::once(q.question.clone())
                    .chain(q.options.iter().map(|o| format!("• {}", o.label)))
                    .collect::<Vec<_>>()
                    .join("\n")
            })
            .collect::<Vec<_>>()
            .join("\n\n");
    }
    if messages::is_plan(ask) {
        return ask.detail.trim().to_owned();
    }
    if !ask.diffs.is_empty() {
        return ask
            .diffs
            .iter()
            .map(|d| {
                let what = match d.change {
                    Change::Delete => "deleted",
                    Change::Add => "new",
                    _ => "edit",
                };
                format!("{what} {}", d.path)
            })
            .collect::<Vec<_>>()
            .join("\n");
    }
    ask.detail.trim_matches(is_line_break).to_owned()
}

/// The text cut to the limit, saying so where it was cut.
pub fn cut(text: &str, note: &str) -> String {
    let (shown, left) = messages::clip(text, DETAIL_LIMIT);
    if left == 0 {
        return shown;
    }
    let shown = shown.trim_matches(|c: char| c.is_whitespace() && !is_line_break(c));
    format!("{shown}…\n{note}")
}

pub fn request(
    ask: &Permission,
    session: &Session,
    name: &str,
    hide_code: bool,
    silent: bool,
) -> Notice {
    let detail = plain(ask);
    Notice {
        event: Some(Event::of_ask(ask)),
        agent: messages::agent_name(session.provider).to_owned(),
        project: session.project.clone(),
        session: name.to_owned(),
        summary: messages::kind(ask),
        detail: (!hide_code && !detail.is_empty()).then(|| cut(&detail, MORE)),
        outcome: None,
        silent,
    }
}

pub fn ended(end: End, session: &Session, name: &str, hide_code: bool, silent: bool) -> Notice {
    let summary = match end {
        End::Error => "Stopped on an error.",
        End::Limit => "Stopped at its usage limit.",
        End::Finished => "Finished.",
    };
    let last = session.turn_text().unwrap_or("").trim();
    Notice {
        event: Some(Event::of_turn(end, session)),
        agent: messages::agent_name(session.provider).to_owned(),
        project: session.project.clone(),
        session: name.to_owned(),
        summary: summary.to_owned(),
        detail: (!hide_code && end == End::Finished && !last.is_empty())
            .then(|| cut(last, "The rest is on the computer.")),
        outcome: None,
        silent,
    }
}

/// Openbar continued the session after its limit reset (#511).
pub fn continued(session: &Session, name: &str, late: bool, silent: bool) -> Notice {
    Notice {
        event: Some(Event::Continued),
        agent: messages::agent_name(session.provider).to_owned(),
        project: session.project.clone(),
        session: name.to_owned(),
        summary: messages::continued_summary(late).to_owned(),
        detail: None,
        outcome: None,
        silent,
    }
}

/// Send a test message, from Settings.
pub fn test() -> Notice {
    Notice {
        event: None,
        agent: "Openbar".into(),
        project: "Test".into(),
        session: String::new(),
        summary: "Test from Openbar. Requests from your sessions come here while you’re away from the computer.".into(),
        detail: None,
        outcome: None,
        silent: false,
    }
}

/// How a request ended, in Discord's own words (Telegram ends with a short mark).
pub fn outcome(outcome: &Outcome) -> &'static str {
    match outcome {
        Outcome::Allowed => "Allowed from your phone",
        Outcome::Always => "Always allowed from your phone",
        Outcome::Denied => "Denied from your phone",
        Outcome::PlanApproved(_) => "Plan approved from your phone",
        Outcome::KeptPlanning => "Kept planning, from your phone",
        Outcome::Answered(_) => "Answered from your phone",
        Outcome::Skipped => "Skipped from your phone",
        Outcome::AnsweredElsewhere => "Answered on the computer",
        Outcome::Gone => "No longer waiting",
        Outcome::Changed => "The request changed",
        Outcome::Failed => "That didn’t reach the session",
    }
}

// MARK: Problems Settings shows

// Codes; Settings puts them into words in the user's language.

/// The last message to a channel didn't go through.
pub const FAILED: &str = "failed";
/// The secret store refused to keep it.
pub const STORE_FAILED: &str = "storeFailed";
/// Linux without a Secret Service.
pub const NO_KEYRING: &str = "noKeyring";

// MARK: Discord

/// Discord's markdown, at most 2,000 characters, never pinging anyone.
pub fn discord(notice: &Notice) -> Value {
    let mut lines = vec![
        format!("**{}**", discord_escape(&notice.title())),
        discord_escape(&notice.summary),
    ];
    if let Some(detail) = &notice.detail {
        lines.push(format!(
            "```\n{}\n```",
            detail.replace("```", "`\u{200B}``")
        ));
    }
    if let Some(outcome) = &notice.outcome {
        lines.push(format!("*{}*", discord_escape(outcome)));
    }
    let mut body = json!({
        "content": messages::clip(&lines.join("\n"), 1990).0,
        "allowed_mentions": {"parse": []},
    });
    // Discord's @silent: delivered without a push.
    if notice.silent {
        body["flags"] = json!(4096);
    }
    body
}

pub fn discord_escape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        if "\\*_~`|>[]".contains(c) {
            out.push('\\');
        }
        out.push(c);
    }
    out
}

/// Discord's webhook with `wait=true`, so it answers with the message it made.
pub fn discord_waiting(url: &str) -> Option<String> {
    let mut url = url::Url::parse(&web_url(url)?).ok()?;
    let kept: Vec<(String, String)> = url
        .query_pairs()
        .filter(|(name, _)| name != "wait")
        .map(|(name, value)| (name.into_owned(), value.into_owned()))
        .collect();
    url.query_pairs_mut()
        .clear()
        .extend_pairs(kept)
        .append_pair("wait", "true");
    Some(url.into())
}

/// The address that edits a message the webhook made, in the thread the
/// webhook posts to, if it names one.
pub fn discord_message(url: &str, message: &str) -> Option<String> {
    let mut url = url::Url::parse(&web_url(url)?).ok()?;
    let thread: Vec<(String, String)> = url
        .query_pairs()
        .filter(|(name, _)| name == "thread_id")
        .map(|(name, value)| (name.into_owned(), value.into_owned()))
        .collect();
    url.set_query(None);
    if !thread.is_empty() {
        url.query_pairs_mut().extend_pairs(thread);
    }
    url.path_segments_mut()
        .ok()?
        .pop_if_empty()
        .push("messages")
        .push(message);
    Some(url.into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sessions::file_diff::FileDiff;
    use crate::sessions::models::{Provider, Question, QuestionOption};

    fn cases() -> Value {
        serde_json::from_str(include_str!("phone_cases.json")).unwrap()
    }

    fn notice(json: &Value) -> Notice {
        Notice {
            event: json["event"].as_str().and_then(Event::from_name),
            agent: json["agent"].as_str().unwrap_or("").into(),
            project: json["project"].as_str().unwrap_or("").into(),
            session: json["session"].as_str().unwrap_or("").into(),
            summary: json["summary"].as_str().unwrap_or("").into(),
            detail: json["detail"].as_str().map(Into::into),
            outcome: json["outcome"].as_str().map(Into::into),
            silent: json["silent"].as_bool().unwrap_or(false),
        }
    }

    #[test]
    fn discords_payloads_follow_the_shared_cases() {
        let cases = cases();
        let mut checked = 0;
        // Discord's cases; Telegram's are checked in messages.rs.
        for item in cases["channelPayloads"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|item| item["channel"] == "discord")
        {
            let name = item["name"].as_str().unwrap();
            assert_eq!(
                discord(&notice(&item["notice"])),
                item["expect"],
                "payload {name}"
            );
            checked += 1;
        }
        assert!(checked >= 3, "Discord's cases: {checked}");
    }

    #[test]
    fn a_secret_is_complete_with_a_web_address() {
        let hook = |url: &str| Secret {
            url: Some(url.into()),
        };
        assert!(!Secret::default().complete(Kind::Discord));
        assert!(!hook("ftp://x.y/z").complete(Kind::Discord));
        assert!(!hook("https:discord.com/api/webhooks/1/a").complete(Kind::Discord));
        assert!(!hook("https://").complete(Kind::Discord));
        assert!(hook("https://discord.com/api/webhooks/1/a").complete(Kind::Discord));
        assert!(hook(" http://127.0.0.1:8080/hook ").complete(Kind::Discord));
        // Kept as the Mac keeps it.
        assert_eq!(
            Secret::decode(r#"{"url":"https://discord.com/api/webhooks/1/a"}"#),
            Some(hook("https://discord.com/api/webhooks/1/a"))
        );
        assert_eq!(Secret::decode("not json"), None);
        // Fields it doesn't know are passed over.
        assert_eq!(
            Secret::decode(r#"{"key":"k","url":"https://a.b/c"}"#)
                .and_then(|s| s.url)
                .as_deref(),
            Some("https://a.b/c")
        );
    }

    #[test]
    fn discords_addresses_wait_and_edit() {
        let hook = "https://discord.com/api/webhooks/1/abc?thread_id=9&wait=false";
        assert_eq!(
            discord_waiting(hook).as_deref(),
            Some("https://discord.com/api/webhooks/1/abc?thread_id=9&wait=true")
        );
        assert_eq!(
            discord_message(hook, "42").as_deref(),
            Some("https://discord.com/api/webhooks/1/abc/messages/42?thread_id=9")
        );
        assert_eq!(
            discord_message("https://discord.com/api/webhooks/1/abc/", "42").as_deref(),
            Some("https://discord.com/api/webhooks/1/abc/messages/42")
        );
        assert_eq!(discord_waiting("not an address"), None);
    }

    #[test]
    fn settings_come_from_the_prefs() {
        let prefs = json!({"sessions": {"awayChannels": [
            {"kind": "bark", "enabled": true},
            {"kind": "discord", "enabled": true, "events": ["permission", "finished", "nope"], "hideCode": true},
            {"kind": "discord", "enabled": false},
            {"kind": "webhook"}
        ]}});
        let channels = ChannelSettings::from_prefs(&prefs);
        assert_eq!(channels.len(), 1, "one of each kind, known kinds only");
        assert_eq!(channels[0].kind, Kind::Discord);
        assert!(channels[0].enabled && channels[0].hide_code);
        assert_eq!(
            channels[0].events,
            [Event::Permission, Event::Finished].into_iter().collect()
        );
        let plain = json!({"sessions": {"awayChannels": [{"kind": "discord"}]}});
        let channels = ChannelSettings::from_prefs(&plain);
        assert!(channels[0].enabled && !channels[0].hide_code);
        assert_eq!(channels[0].events, Event::requests(), "requests by default");
        // As the Mac keeps them: the list as text.
        let text = json!({"sessions": {"awayChannels": r#"[{"kind":"discord","enabled":true,"events":["error"],"hideCode":false}]"#}});
        let channels = ChannelSettings::from_prefs(&text);
        assert_eq!(channels.len(), 1);
        assert_eq!(channels[0].events, [Event::Error].into_iter().collect());
        assert!(ChannelSettings::from_prefs(&json!({})).is_empty());
        assert!(
            ChannelSettings::from_prefs(&json!({"sessions": {"awayChannels": "nope"}})).is_empty()
        );
    }

    fn session() -> Session {
        let mut s = crate::sessions::sample::waiting(1, "/w", 0.0);
        s.provider = Provider::Claude;
        s.project = "web".into();
        s.name = "fix login".into();
        s
    }

    #[test]
    fn notices_say_what_waits_in_plain_words() {
        let s = session();
        let mut bash = Permission::new("r", "Bash", None, false, 0.0);
        bash.set_content("\nrm -rf build\n", true, Some(14));
        bash.detail = "\nrm -rf build\n".into();
        let n = request(&bash, &s, "fix login", false, false);
        assert_eq!(n.title(), "Claude Code · web · fix login");
        assert_eq!(n.summary, "Wants to run a command.");
        assert_eq!(n.detail.as_deref(), Some("rm -rf build"));
        assert_eq!(n.event, Some(Event::Permission));
        assert_eq!(
            request(&bash, &s, "fix login", true, false).detail,
            None,
            "Don't send code"
        );
        let mut long = bash.clone();
        long.detail = "a".repeat(600);
        let cut_short = request(&long, &s, "web", false, false);
        assert_eq!(cut_short.title(), "Claude Code · web");
        assert_eq!(
            cut_short.detail.unwrap(),
            format!("{}…\n{MORE}", "a".repeat(DETAIL_LIMIT))
        );
        let mut question = Permission::new("q", "AskUserQuestion", None, false, 0.0);
        question.questions = vec![Question {
            question: "Which?".into(),
            header: None,
            options: ["A", "B"]
                .iter()
                .map(|l| QuestionOption {
                    label: (*l).into(),
                    description: None,
                    preview: None,
                })
                .collect(),
            multi_select: false,
        }];
        let n = request(&question, &s, "web", false, true);
        assert_eq!(n.detail.as_deref(), Some("Which?\n• A\n• B"));
        assert_eq!(n.event, Some(Event::Question));
        // A turn that ended on a question the agent can't go on without is one
        // too (#658); an offer stays the end of a turn.
        let mut asking = session();
        asking.asks = true;
        let end = |s: &Session| ended(End::Finished, s, "web", false, false).event;
        assert_eq!(end(&asking), Some(Event::Finished));
        asking.needs_answer = true;
        assert_eq!(end(&asking), Some(Event::Question));
        assert!(n.silent);
        let mut edit = Permission::new("e", "Edit", None, false, 0.0);
        edit.diffs = vec![
            FileDiff {
                path: "a.rs".into(),
                change: Change::Add,
                ..Default::default()
            },
            FileDiff {
                path: "b.rs".into(),
                ..Default::default()
            },
        ];
        assert_eq!(plain(&edit), "new a.rs\nedit b.rs");
        let mut done = s.clone();
        done.last_text = Some("  All done.  ".into());
        let n = ended(End::Finished, &done, "web", false, false);
        assert_eq!(
            (n.summary.as_str(), n.detail.as_deref()),
            ("Finished.", Some("All done."))
        );
        assert_eq!(ended(End::Error, &done, "web", false, false).detail, None);
        assert_eq!(test().title(), "Openbar · Test");
        assert_eq!(
            outcome(&Outcome::Answered(vec![])),
            "Answered from your phone"
        );
        // Discord's own markdown is escaped outside the code block, never in it.
        let mut marked = bash.clone();
        marked.detail = "a*b".into();
        let mut n = request(&marked, &s, "fix_login", false, false);
        n.outcome = Some("Allowed".into());
        assert_eq!(
            discord(&n)["content"],
            "**Claude Code · web · fix\\_login**\nWants to run a command.\n```\na*b\n```\n*Allowed*"
        );
    }
}
