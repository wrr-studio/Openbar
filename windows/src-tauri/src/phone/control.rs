// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Session control from the phone (#497): /mode, /compact, /usage and
//! /resume. Kept in step with PhoneControlSupport.swift on the Mac, both
//! checked against `control_cases.json`.

use serde_json::{Value, json};

use super::bridge::ModeSwitch;
use super::messages::escape;

/// A mode the phone can put a session in. Never bypass, never auto: those
/// stay the person's to turn on at the computer.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Default,
    AcceptEdits,
    Plan,
}

impl Mode {
    pub const ALL: [Mode; 3] = [Mode::Default, Mode::AcceptEdits, Mode::Plan];

    pub fn key(self) -> &'static str {
        match self {
            Mode::Default => "default",
            Mode::AcceptEdits => "acceptEdits",
            Mode::Plan => "plan",
        }
    }

    #[cfg(test)]
    pub fn from_key(key: &str) -> Option<Mode> {
        Mode::ALL.into_iter().find(|m| m.key() == key)
    }

    pub fn title(self) -> &'static str {
        match self {
            Mode::Default => "Default",
            Mode::AcceptEdits => "Accept edits",
            Mode::Plan => "Plan",
        }
    }

    /// Its name for a session: Codex's second mode runs commands without
    /// asking too, not edits alone, so it's "Auto-accept" there.
    pub fn title_for(self, codex: bool) -> &'static str {
        if codex && self == Mode::AcceptEdits {
            "Auto-accept"
        } else {
            self.title()
        }
    }
}

/// The mode Claude Code's footer shows under its prompt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Footer {
    Default,
    AcceptEdits,
    Plan,
    Bypass,
    Auto,
}

impl Footer {
    pub fn key(self) -> &'static str {
        match self {
            Footer::Default => "default",
            Footer::AcceptEdits => "acceptEdits",
            Footer::Plan => "plan",
            Footer::Bypass => "bypass",
            Footer::Auto => "auto",
        }
    }

    pub fn title(self) -> &'static str {
        match self {
            Footer::Default => "Default",
            Footer::AcceptEdits => "Accept edits",
            Footer::Plan => "Plan",
            Footer::Bypass => "Bypass permissions",
            Footer::Auto => "Auto",
        }
    }

    /// A mode the phone never leaves a session in: only the person turns
    /// these on, at the computer.
    pub fn risky(self) -> bool {
        matches!(self, Footer::Bypass | Footer::Auto)
    }
}

/// Shift+Tab goes default → accept edits → plan → (bypass) → (auto) →
/// default, so this many presses always come back around.
pub const CYCLE_LIMIT: usize = 5;

/// A line that closes Claude Code's prompt box: its rounded corner or a
/// rule of box-drawing dashes.
fn is_box_edge(line: &str) -> bool {
    if line.starts_with('╰') {
        return true;
    }
    let count = line.chars().count();
    let dashes = line.chars().filter(|c| *c == '─' || *c == '━').count();
    dashes >= 20 && dashes * 10 >= count * 9
}

/// Claude Code's mode from its screen: what the footer under the prompt box
/// says ("plan mode on", "accept edits on"), default when it shows its plain
/// footer ("? for shortcuts") and none of them. None when the screen shows
/// no prompt box to read, so nothing can be told.
pub fn claude_mode(lines: &[String]) -> Option<Footer> {
    let trimmed: Vec<&str> = lines.iter().map(|l| l.trim()).collect();
    // The footer is what comes after the prompt box's last edge, which keeps
    // the agent's own words (that may say "plan mode on") out.
    let edge = trimmed.iter().rposition(|l| is_box_edge(l))?;
    let footer: Vec<String> = trimmed[edge + 1..]
        .iter()
        .map(|l| l.to_lowercase())
        .filter(|l| !l.is_empty())
        .collect();
    for line in &footer {
        if line.contains("plan mode on") {
            return Some(Footer::Plan);
        }
        if line.contains("accept edits on") {
            return Some(Footer::AcceptEdits);
        }
        if line.contains("bypass permissions on") {
            return Some(Footer::Bypass);
        }
        if line.contains("auto mode on") {
            return Some(Footer::Auto);
        }
        // Claude Code 2.1.3 names its default "manual mode".
        if line.contains("manual mode on") {
            return Some(Footer::Default);
        }
    }
    (footer.is_empty()
        || footer
            .iter()
            .any(|l| l.contains("for shortcuts") || l.contains("shift+tab")))
    .then_some(Footer::Default)
}

/// How often an unreadable screen is read again before giving up on it.
pub const READ_TRIES: usize = 3;

/// Shift+Tab until the footer shows the target. The screen is read before
/// every press (again, up to READ_TRIES times, while it can't be read) and
/// the session checked right before it, so no key goes blind or lands on a
/// dialog. A run cut short after a press says where it stopped; one cut short
/// in bypass or auto, or past the cycle's length there, presses on to a safe
/// mode while it may, else says it was left there.
pub fn drive(
    target: Mode,
    mut read: impl FnMut() -> Option<Footer>,
    mut refusal: impl FnMut() -> Option<&'static str>,
    mut press: impl FnMut() -> bool,
    mut wait: impl FnMut(),
) -> ModeSwitch {
    let mut presses = 0;
    loop {
        let mut current = read();
        for _ in 1..READ_TRIES {
            if current.is_some() {
                break;
            }
            wait();
            current = read();
        }
        let Some(current) = current else {
            return if presses == 0 {
                ModeSwitch::Unchanged
            } else {
                ModeSwitch::Lost
            };
        };
        if current.key() == target.key() {
            return if presses == 0 {
                ModeSwitch::Already
            } else {
                ModeSwitch::Switched
            };
        }
        if presses >= CYCLE_LIMIT && (!current.risky() || presses >= 2 * CYCLE_LIMIT) {
            return ModeSwitch::Stopped(current);
        }
        if let Some(why) = refusal() {
            return if presses == 0 {
                ModeSwitch::Refused(why)
            } else {
                ModeSwitch::Stopped(current)
            };
        }
        if !press() {
            return if presses == 0 {
                ModeSwitch::Refused("unreachable")
            } else {
                ModeSwitch::Stopped(current)
            };
        }
        presses += 1;
        wait();
    }
}

/// Whether `/plan`, typed, turned plan mode on: Claude Code writes the
/// command and what it answered to its transcript.
pub fn plan_outcome(tail: &str) -> Option<bool> {
    let command = tail.find("<command-name>/plan</command-name>")?;
    let after = &tail[command..];
    let output = after.find("<local-command-stdout>")?;
    Some(after[output..].to_lowercase().contains("plan mode"))
}

/// A Codex thread's settings for a mode, from its next turn: Default asks
/// before what it may not do alone, Accept edits never asks; both write in
/// the workspace only, never with full access. None for a mode Codex
/// doesn't take from the phone.
pub fn codex_settings(thread: &str, mode: Mode) -> Option<Value> {
    let policy = match mode {
        Mode::Default => "on-request",
        Mode::AcceptEdits => "never",
        Mode::Plan => return None,
    };
    Some(json!({
        "threadId": thread,
        "approvalPolicy": policy,
        "sandboxPolicy": {"type": "workspaceWrite"},
    }))
}

/// The modes offered for a session: all three where they can be cycled,
/// Plan alone where `/plan` can only be typed; Codex's two.
pub fn offered(claude_cycles: Option<bool>, codex: bool) -> Vec<Mode> {
    if codex {
        return vec![Mode::Default, Mode::AcceptEdits];
    }
    match claude_cycles {
        Some(true) => Mode::ALL.to_vec(),
        Some(false) => vec![Mode::Plan],
        None => Vec::new(),
    }
}

// MARK: /usage

#[derive(Clone, Debug, PartialEq)]
pub struct UsageWindow {
    /// "session", "weekly" or "other".
    pub kind: String,
    pub minutes: Option<i64>,
    pub scope: Option<String>,
    pub used_percent: f64,
    /// Seconds since 1970.
    pub resets_at: Option<f64>,
    /// What a limit in money is for, which has no length of its own (#602).
    pub name: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct UsageEntry {
    pub agent: String,
    pub account: Option<String>,
    pub plan: Option<String>,
    /// Seconds since 1970.
    pub observed_at: f64,
    pub windows: Vec<UsageWindow>,
}

/// A reading older than this may no longer hold.
pub const STALE_AFTER: f64 = 30.0 * 60.0;

pub const USAGE_NONE: &str = "No plan limits read yet. They come once Claude Code, Codex or Grok CLI is signed in, or with a Codex turn.";
/// Nothing reads plan limits: the island is off, or the AI section and
/// Sessions' plan limits both are (the same rule on the Mac).
pub const USAGE_OFF: &str = "Plan limits aren’t read on the computer now: they need the island on, with its AI section or Sessions’ plan limits, in Settings.";

/// One block per reading: the agent, its account and plan and when it was
/// read, then a line per window, as used or as left. `offset` is the local
/// time's distance from UTC, in seconds. `reads`: limits are read at all;
/// with none to show, the answer says which of the two it is.
pub fn usage_message(
    entries: &[UsageEntry],
    now: f64,
    used: bool,
    offset: i64,
    reads: bool,
) -> String {
    if entries.is_empty() {
        return if reads { USAGE_NONE } else { USAGE_OFF }.to_owned();
    }
    // As many readings as fit one message, well under Telegram's 4096; the rest counted.
    let mut blocks: Vec<String> = Vec::new();
    let mut size = 0;
    for (index, entry) in entries.iter().enumerate() {
        let block = usage_block(entry, now, used, offset);
        let more = entries.len() - index - 1;
        let tail = if more > 0 {
            format!("\n\n… and {more} more").encode_utf16().count()
        } else {
            0
        };
        let length = block.encode_utf16().count();
        if !blocks.is_empty() && size + 2 + length + tail > USAGE_LIMIT {
            blocks.push(format!("… and {} more", entries.len() - index));
            break;
        }
        size += if blocks.is_empty() { 0 } else { 2 } + length;
        blocks.push(block);
    }
    blocks.join("\n\n")
}

/// The longest /usage message: Telegram takes 4096 characters.
pub const USAGE_LIMIT: usize = 3600;

fn usage_block(entry: &UsageEntry, now: f64, used: bool, offset: i64) -> String {
    let mut head = format!("<b>{}</b>", escape(&entry.agent));
    for part in [&entry.account, &entry.plan].into_iter().flatten() {
        if !part.is_empty() {
            head += &format!(" · {}", escape(part));
        }
    }
    let age = now - entry.observed_at;
    head += &format!(" · checked {}", ago(age));
    if age > STALE_AFTER {
        head += " (old)";
    }
    let mut lines = vec![head];
    for window in &entry.windows {
        let label = escape(&window_label(window));
        if let Some(resets) = window.resets_at
            && resets <= now
        {
            lines.push(format!("{label} · renewed since"));
            continue;
        }
        let share = if used {
            window.used_percent
        } else {
            100.0 - window.used_percent
        };
        let percent = share.clamp(0.0, 100.0).round() as i64;
        let mut line = format!("{label} {percent}% {}", if used { "used" } else { "left" });
        if let Some(resets) = window.resets_at {
            line += &format!(" · resets {}", reset_text(resets, now, offset));
        }
        lines.push(line);
    }
    lines.join("\n")
}

/// "5 h", "Week", "Week · Opus".
pub fn window_label(window: &UsageWindow) -> String {
    if let Some(name) = &window.name {
        return name.clone();
    }
    let base = match window.kind.as_str() {
        "session" => span(window.minutes.unwrap_or(300)),
        "weekly" => "Week".to_owned(),
        _ => window.minutes.map(span).unwrap_or_else(|| "Other".into()),
    };
    match window
        .scope
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(scope) => format!("{base} · {scope}"),
        None => base,
    }
}

fn span(minutes: i64) -> String {
    if minutes >= 1440 && minutes % 1440 == 0 {
        format!("{} d", minutes / 1440)
    } else if minutes >= 60 && minutes % 60 == 0 {
        format!("{} h", minutes / 60)
    } else {
        format!("{minutes} min")
    }
}

pub fn ago(seconds: f64) -> String {
    let minutes = (seconds.max(0.0) / 60.0) as i64;
    if minutes < 1 {
        return "just now".into();
    }
    if minutes < 60 {
        return format!("{minutes} min ago");
    }
    let hours = minutes / 60;
    if hours < 48 {
        format!("{hours} h ago")
    } else {
        format!("{} days ago", hours / 24)
    }
}

/// A reset as short as it can be told, in English as the phone speaks:
/// "17:30" today, "Thu 09:00" within the week, "20 Dec 09:00" after.
pub fn reset_text(at: f64, now: f64, offset: i64) -> String {
    const DAY: i64 = 86_400;
    let local = at as i64 + offset;
    let day = local.div_euclid(DAY);
    let today = (now as i64 + offset).div_euclid(DAY);
    let seconds = local.rem_euclid(DAY);
    let time = format!("{:02}:{:02}", seconds / 3600, seconds % 3600 / 60);
    let days = day - today;
    if days == 0 {
        return time;
    }
    if days > 0 && days < 7 {
        // 1970-01-01 was a Thursday.
        const WEEK: [&str; 7] = ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"];
        return format!("{} {time}", WEEK[day.rem_euclid(7) as usize]);
    }
    let (_, month, date) = civil(day);
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    format!("{date} {} {time}", MONTHS[(month - 1) as usize])
}

/// Year, month and day of a day count since 1970 (Howard Hinnant's).
fn civil(days: i64) -> (i64, i64, i64) {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    (year, month, day)
}

/// The readings in the AI section's snapshot (its times in milliseconds):
/// Claude's, Codex's and Grok's, then the other Claude accounts and the Codex homes
/// the person added. `several`: more than one Claude account is in use, so
/// the main reading is named too.
pub fn usage_entries(snapshot: &Value) -> Vec<UsageEntry> {
    fn windows(limits: &Value) -> Vec<UsageWindow> {
        limits["windows"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|w| UsageWindow {
                kind: w["kind"].as_str().unwrap_or("other").to_owned(),
                minutes: w["minutes"].as_i64(),
                scope: w["scope"].as_str().map(str::to_owned),
                used_percent: w["usedPercent"].as_f64().unwrap_or(0.0),
                resets_at: w["resetsAt"]
                    .as_f64()
                    .or_else(|| w["estimatedResetsAt"].as_f64())
                    .map(|ms| ms / 1000.0),
                name: w["spend"].is_object().then(|| {
                    if w["id"] == "grok.payg" {
                        "Pay as you go"
                    } else {
                        "API spending limit"
                    }
                    .to_owned()
                }),
            })
            .collect()
    }
    let entry = |agent: &str, account: Option<String>, plan: Option<String>, limits: &Value| {
        limits["observedAt"].as_f64().map(|ms| UsageEntry {
            agent: agent.to_owned(),
            account,
            plan,
            observed_at: ms / 1000.0,
            windows: windows(limits),
        })
    };
    let others = snapshot["claudeAccounts"]
        .as_array()
        .is_some_and(|a| !a.is_empty());
    let mut entries = Vec::new();
    for (key, agent) in [("claude", "Claude"), ("codex", "Codex"), ("grok", "Grok")] {
        let account = (key == "claude" && others)
            .then(|| snapshot["claudeAccountName"].as_str().map(str::to_owned))
            .flatten();
        let plan = snapshot["plans"][key]["name"].as_str().map(str::to_owned);
        entries.extend(entry(agent, account, plan, &snapshot["limits"][key]));
    }
    for (field, agent) in [("claudeAccounts", "Claude"), ("codexAccounts", "Codex")] {
        let mut accounts: Vec<&Value> = snapshot[field].as_array().into_iter().flatten().collect();
        // Other Claude accounts by name, as the Mac lists them; Codex's as Settings orders them.
        if field == "claudeAccounts" {
            accounts.sort_by(|a, b| a["name"].as_str().cmp(&b["name"].as_str()));
        }
        for account in accounts {
            entries.extend(entry(
                agent,
                account["name"].as_str().map(str::to_owned),
                account["plan"].as_str().map(str::to_owned),
                &account["limits"],
            ));
        }
    }
    entries
}

// MARK: /resume

/// A row Recent lists, as the phone offers it.
#[derive(Clone, Debug, PartialEq)]
pub struct RecentRow {
    pub key: String,
    pub name: String,
    pub agent: crate::sessions::models::Provider,
    pub project: String,
    /// It can come back in the background.
    pub background: bool,
}

/// The most rows one message offers.
pub const RESUME_LIMIT: usize = 8;

/// A row's button: its number and name, clipped.
pub fn resume_button(index: usize, name: &str) -> String {
    let name = name.trim();
    let clipped = if name.chars().count() > 48 {
        format!("{}…", name.chars().take(47).collect::<String>())
    } else {
        name.to_owned()
    };
    format!("{}. {clipped}", index + 1)
}

/// What the list says of a row: agent, name and project.
pub fn resume_line(index: usize, agent: &str, name: &str, project: &str) -> String {
    let mut line = format!("{}. <b>{}</b> · {}", index + 1, escape(agent), escape(name));
    if !project.is_empty() && project != name {
        line += &format!(" · {}", escape(project));
    }
    line
}

/// What Recent lists on the phone: not hidden, not cleared, as the island
/// shows it (`hidden` and `cleared_at` are its prefs), named as it names
/// them: the agent's title, else the project.
pub fn visible_recent(
    rows: Vec<crate::sessions::recent::Recent>,
    hidden: &Value,
    cleared_at: Option<f64>,
) -> Vec<RecentRow> {
    use crate::sessions::models::Provider;
    use crate::sessions::recent::Agent;
    let hidden: std::collections::HashSet<&str> = hidden
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .collect();
    let cleared_at = cleared_at.unwrap_or(0.0);
    rows.into_iter()
        .filter(|row| !hidden.contains(row.key.as_str()) && row.ended_at > cleared_at)
        .map(|row| RecentRow {
            name: row
                .title
                .as_deref()
                .map(str::trim)
                .filter(|t| !t.is_empty())
                .map(str::to_owned)
                .unwrap_or_else(|| row.project.clone()),
            agent: match row.provider {
                Agent::Claude => Provider::Claude,
                Agent::Codex => Provider::Codex,
                Agent::Grok => Provider::Grok,
            },
            project: row.project,
            background: row.can_background,
            key: row.key,
        })
        .collect()
}

/// Whether resuming in the background needs a prompt first: Codex goes on
/// only with one; Claude Code picks up where it stopped.
pub fn needs_prompt(codex: bool, background: bool) -> bool {
    codex && background
}

// MARK: What the phone says

pub fn which_mode(name: &str) -> String {
    format!("Which mode for <b>{}</b>?", escape(name))
}
pub const MODE_WHERE: &str =
    "Write /mode in a session’s thread, or reply to one of its messages with it.";
pub fn mode_cant(name: &str) -> String {
    format!(
        "The mode of {} can’t be changed from the phone.",
        escape(name)
    )
}
pub fn mode_set(name: &str, mode: Mode, next_turn: bool) -> String {
    if next_turn {
        format!(
            "{} goes on in <b>{}</b> mode from its next turn.",
            escape(name),
            mode.title_for(true)
        )
    } else {
        format!("{} is in <b>{}</b> mode now.", escape(name), mode.title())
    }
}
pub fn mode_already(name: &str, mode: Mode) -> String {
    format!(
        "{} is already in <b>{}</b> mode.",
        escape(name),
        mode.title()
    )
}
/// A run of Shift+Tab cut short: where the session is now.
pub fn mode_stopped(name: &str, at: Footer, target: Mode) -> String {
    if at.risky() {
        format!(
            "{} was left in <b>{}</b> mode. Check it on the computer.",
            escape(name),
            at.title()
        )
    } else {
        format!(
            "{} stopped in <b>{}</b> mode, not <b>{}</b>.",
            escape(name),
            at.title(),
            target.title()
        )
    }
}
pub fn mode_lost(name: &str) -> String {
    format!(
        "{} may be in another mode now. Check it on the computer.",
        escape(name)
    )
}
pub fn mode_unchanged(name: &str) -> String {
    format!(
        "{} didn’t switch. Check its mode on the computer.",
        escape(name)
    )
}
pub fn mode_refused(why: &str, name: &str) -> String {
    match why {
        "working" => format!(
            "{} is working. Change its mode once its turn ends.",
            escape(name)
        ),
        "waiting" => format!(
            "{} is waiting on a request. Answer that first.",
            escape(name)
        ),
        // A reply's words that went in but weren't sent (#497): the same
        // words as any reply's.
        "asked" | "notReturned" => crate::phone::messages::reply_failed(why, name),
        _ => format!(
            "Couldn’t reach {}. Look at it on the computer.",
            escape(name)
        ),
    }
}

pub const COMPACT_WHERE: &str =
    "Write /compact in a session’s thread, or reply to one of its messages with it.";
pub fn compacting(name: &str) -> String {
    format!("Compacting {}’s conversation.", escape(name))
}
pub fn compact_cant(name: &str) -> String {
    format!(
        "{}’s conversation can’t be compacted from the phone.",
        escape(name)
    )
}
pub fn compact_refused(why: &str, name: &str) -> String {
    match why {
        "working" => format!(
            "{} is working. Compact it once its turn ends.",
            escape(name)
        ),
        "waiting" => format!(
            "{} is waiting on a request. Answer that first.",
            escape(name)
        ),
        // A reply's words that went in but weren't sent (#497): the same
        // words as any reply's.
        "asked" | "notReturned" => crate::phone::messages::reply_failed(why, name),
        _ => format!(
            "Couldn’t reach {}. Look at it on the computer.",
            escape(name)
        ),
    }
}

pub const RESUME_WHICH: &str = "Resume which session?";
pub const RESUME_NONE: &str = "There’s nothing to resume. Sessions that ended show up here.";
pub fn resume_how(name: &str) -> String {
    format!("Resume <b>{}</b> how?", escape(name))
}
pub const RESUME_BACKGROUND: &str = "In the background";
pub const RESUME_TERMINAL: &str = "In a terminal";
pub fn resume_prompt(name: &str) -> String {
    format!("Send the prompt <b>{}</b> goes on with.", escape(name))
}
pub fn resumed(name: &str, background: bool) -> String {
    if background {
        format!(
            "Resumed <b>{}</b> in the background. Its thread shows up here once it’s running.",
            escape(name)
        )
    } else {
        format!(
            "Resumed <b>{}</b> in a terminal on the computer. Its thread shows up here once it’s running.",
            escape(name)
        )
    }
}
pub fn resume_failed(problem: &str) -> String {
    format!("Couldn’t resume it: {}", escape(problem))
}

/// What went wrong with a resume, in words: Recent's own codes, else the
/// agent's.
pub fn resume_problem(code: &str) -> String {
    match code {
        "folderGone" => "Its folder is gone.".into(),
        other => super::messages::start_problem(other),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_windows_terminal_footer_is_only_read_below_the_cursor() {
        let edge = "\u{2500}".repeat(97);
        // Up to the cursor, Claude Code's prompt row ends the read: no footer.
        let to_cursor = vec![
            "\u{25cf} Got it: relink ping".to_owned(),
            String::new(),
            edge.clone(),
            "\u{276f}\u{a0}".to_owned(),
        ];
        assert_eq!(claude_mode(&to_cursor), None);
        // Down to the window's bottom: the lower edge, then the footer.
        let mut to_bottom = to_cursor.clone();
        to_bottom.push(edge);
        to_bottom.push("  \u{23f8} manual mode on \u{b7} ? for shortcuts".to_owned());
        assert_eq!(claude_mode(&to_bottom), Some(Footer::Default));
        let last = to_bottom.len() - 1;
        to_bottom[last] = "  \u{23f5}\u{23f5} accept edits on (shift+tab to cycle)".to_owned();
        assert_eq!(claude_mode(&to_bottom), Some(Footer::AcceptEdits));
    }

    fn cases() -> Value {
        serde_json::from_str(include_str!("control_cases.json")).unwrap()
    }

    fn lines(value: &Value) -> Vec<String> {
        value
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|l| l.as_str().map(str::to_owned))
            .collect()
    }

    #[test]
    fn the_cases_say_what_they_are() {
        assert!(!cases()["about"].as_str().unwrap_or("").is_empty());
    }

    #[test]
    fn claude_codes_mode_comes_from_its_footer() {
        let cases = cases();
        let items = cases["footers"].as_array().unwrap();
        assert!(items.len() >= 8);
        for item in items {
            let got = claude_mode(&lines(&item["lines"])).map(Footer::key);
            assert_eq!(got, item["mode"].as_str(), "{}", item["name"]);
        }
    }

    fn footer(key: &str) -> Option<Footer> {
        [
            Footer::Default,
            Footer::AcceptEdits,
            Footer::Plan,
            Footer::Bypass,
            Footer::Auto,
        ]
        .into_iter()
        .find(|f| f.key() == key)
    }

    fn outcome(switch: ModeSwitch) -> String {
        match switch {
            ModeSwitch::Switched => "switched".into(),
            ModeSwitch::Already => "already".into(),
            ModeSwitch::Unchanged => "unchanged".into(),
            ModeSwitch::Lost => "lost".into(),
            ModeSwitch::Refused(why) => format!("refused:{why}"),
            ModeSwitch::Stopped(at) => format!("stopped:{}", at.key()),
        }
    }

    /// Plays a script: the screens read, the refusals and the presses.
    fn play(item: &Value) -> (ModeSwitch, usize) {
        let target = Mode::from_key(item["target"].as_str().unwrap()).unwrap();
        let reads: Vec<Option<Footer>> = item["reads"]
            .as_array()
            .unwrap()
            .iter()
            .map(|r| r.as_str().and_then(footer))
            .collect();
        let refuse: Vec<Option<&'static str>> = item["refuse"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|r| match r.as_str() {
                Some("working") => Some("working"),
                Some("waiting") => Some("waiting"),
                Some(_) => Some("unreachable"),
                None => None,
            })
            .collect();
        let goes: Vec<bool> = item["presses"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|p| p.as_bool().unwrap())
            .collect();
        let (mut read, mut checked, mut pressed) = (0, 0, 0);
        let got = drive(
            target,
            || {
                read += 1;
                reads.get(read - 1).copied().flatten()
            },
            || {
                checked += 1;
                refuse.get(checked - 1).copied().flatten()
            },
            || {
                let goes = goes.get(pressed).copied().unwrap_or(true);
                if goes {
                    pressed += 1;
                }
                goes
            },
            || {},
        );
        (got, pressed)
    }

    #[test]
    fn shift_tab_goes_until_the_footer_shows_the_mode() {
        let cases = cases();
        let items = cases["drives"]["cases"].as_array().unwrap();
        assert!(items.len() >= 12);
        for item in items {
            let (got, pressed) = play(item);
            assert_eq!(
                Some(outcome(got).as_str()),
                item["outcome"].as_str(),
                "{}",
                item["name"]
            );
            assert_eq!(
                pressed as u64,
                item["pressed"].as_u64().unwrap(),
                "{}",
                item["name"]
            );
        }
        // Round the whole cycle from every mode to every target, the cycle
        // with and without bypass and auto: always there, within the limit.
        let full = [
            Footer::Default,
            Footer::AcceptEdits,
            Footer::Plan,
            Footer::Bypass,
            Footer::Auto,
        ];
        for cycle in [&full[..], &full[..3], &full[..4]] {
            for start in 0..cycle.len() {
                for target in Mode::ALL {
                    let at = std::cell::Cell::new(start);
                    let presses = std::cell::Cell::new(0);
                    let got = drive(
                        target,
                        || Some(cycle[at.get()]),
                        || None,
                        || {
                            at.set((at.get() + 1) % cycle.len());
                            presses.set(presses.get() + 1);
                            true
                        },
                        || {},
                    );
                    assert!(matches!(got, ModeSwitch::Switched | ModeSwitch::Already));
                    assert!(presses.get() <= CYCLE_LIMIT);
                }
            }
        }
    }

    #[test]
    fn usage_stays_one_message_and_other_claude_accounts_go_by_name() {
        let window = |kind: &str| UsageWindow {
            kind: kind.into(),
            minutes: None,
            scope: Some("A rather long scope name for the window".into()),
            used_percent: 40.0,
            resets_at: Some(2_000_000_000.0),
            name: None,
        };
        let entries: Vec<UsageEntry> = (0..40)
            .map(|i| UsageEntry {
                agent: "Claude".into(),
                account: Some(format!("account number {i} with a long name")),
                plan: Some("Max 20x".into()),
                observed_at: 1_797_242_400.0,
                windows: vec![window("session"), window("weekly"), window("other")],
            })
            .collect();
        let message = usage_message(&entries, 1_797_242_400.0, true, 0, true);
        assert!(
            message.encode_utf16().count() <= USAGE_LIMIT,
            "{}",
            message.len()
        );
        assert!(message.ends_with(" more"), "{message}");
        let shown = message.matches("<b>Claude</b>").count();
        assert!(message.ends_with(&format!("… and {} more", 40 - shown)));
        // A few fit whole, with nothing counted.
        let few = usage_message(&entries[..2], 1_797_242_400.0, true, 0, true);
        assert!(!few.contains("more") && few.matches("<b>Claude</b>").count() == 2);

        let snapshot = json!({"claudeAccounts": [
            {"name": "Zed", "limits": {"observedAt": 1.0, "windows": []}},
            {"name": "Ann", "limits": {"observedAt": 1.0, "windows": []}}
        ]});
        let names: Vec<Option<String>> = usage_entries(&snapshot)
            .into_iter()
            .map(|e| e.account)
            .collect();
        assert_eq!(names, [Some("Ann".to_owned()), Some("Zed".to_owned())]);
    }

    #[test]
    fn modes_are_named_for_the_agent() {
        for item in cases()["titles"].as_array().unwrap() {
            let mode = Mode::from_key(item["mode"].as_str().unwrap()).unwrap();
            assert_eq!(
                mode.title_for(item["codex"].as_bool().unwrap()),
                item["title"].as_str().unwrap()
            );
        }
        assert_eq!(
            mode_set("api", Mode::AcceptEdits, true),
            "api goes on in <b>Auto-accept</b> mode from its next turn."
        );
    }

    #[test]
    fn a_run_cut_short_says_where_it_stopped() {
        assert_eq!(
            mode_stopped("web", Footer::Bypass, Mode::Default),
            "web was left in <b>Bypass permissions</b> mode. Check it on the computer."
        );
        assert_eq!(
            mode_stopped("web", Footer::AcceptEdits, Mode::Plan),
            "web stopped in <b>Accept edits</b> mode, not <b>Plan</b>."
        );
        assert!(mode_lost("a<b").starts_with("a&lt;b may be"));
    }

    #[test]
    fn codex_modes_and_what_is_offered() {
        let cases = cases();
        for item in cases["codex"].as_array().unwrap() {
            let mode = Mode::from_key(item["mode"].as_str().unwrap()).unwrap();
            let got = codex_settings("t1", mode).unwrap_or(Value::Null);
            assert_eq!(got, item["params"], "{mode:?}");
        }
        for mode in Mode::ALL {
            let text = codex_settings("t1", mode).unwrap_or_default().to_string();
            assert!(!text.contains("dangerFullAccess") && !text.contains("bypass"));
        }
        for item in cases["offered"].as_array().unwrap() {
            let modes: Vec<&str> = offered(item["cycles"].as_bool(), item["codex"] == true)
                .into_iter()
                .map(Mode::key)
                .collect();
            let want: Vec<&str> = item["modes"]
                .as_array()
                .unwrap()
                .iter()
                .filter_map(Value::as_str)
                .collect();
            assert_eq!(modes, want, "{item}");
        }
    }

    #[test]
    fn plans_answer_in_the_transcript() {
        for item in cases()["plan"].as_array().unwrap() {
            assert_eq!(
                plan_outcome(item["tail"].as_str().unwrap()),
                item["on"].as_bool(),
                "{}",
                item["tail"]
            );
        }
    }

    #[test]
    fn a_limit_in_money_has_a_name_of_its_own() {
        let entries = usage_entries(
            &json!({"limits": {"grok": {"observedAt": 1_000_000.0, "windows": [
                {"id": "grok.weekly", "kind": "weekly", "minutes": 10080, "usedPercent": 40.0},
                {"id": "grok.payg", "kind": "other", "usedPercent": 10.0, "spend": {"used": 5.0, "limit": 50.0}},
                {"id": "grok.spending", "kind": "other", "usedPercent": 7.0, "spend": {"used": 7.0, "limit": 100.0}},
            ]}}}),
        );
        let labels: Vec<String> = entries[0].windows.iter().map(window_label).collect();
        assert_eq!(labels, ["Week", "Pay as you go", "API spending limit"]);
    }

    #[test]
    fn usage_reads_as_on_the_mac() {
        let cases = cases();
        let usage = &cases["usage"];
        assert_eq!(usage["timeZone"], "UTC");
        let now = usage["now"].as_f64().unwrap();
        for item in usage["cases"].as_array().unwrap() {
            let entries: Vec<UsageEntry> = item["entries"]
                .as_array()
                .unwrap()
                .iter()
                .map(|e| UsageEntry {
                    agent: e["agent"].as_str().unwrap().to_owned(),
                    account: e["account"].as_str().map(str::to_owned),
                    plan: e["plan"].as_str().map(str::to_owned),
                    observed_at: e["observedAt"].as_f64().unwrap(),
                    windows: e["windows"]
                        .as_array()
                        .unwrap()
                        .iter()
                        .map(|w| UsageWindow {
                            kind: w["kind"].as_str().unwrap().to_owned(),
                            minutes: w["minutes"].as_i64(),
                            scope: w["scope"].as_str().map(str::to_owned),
                            used_percent: w["usedPercent"].as_f64().unwrap(),
                            resets_at: w["resetsAt"].as_f64(),
                            name: None,
                        })
                        .collect(),
                })
                .collect();
            let got = usage_message(
                &entries,
                now,
                item["used"] == true,
                0,
                item["reads"] != false,
            );
            assert_eq!(
                Some(got.as_str()),
                item["message"].as_str(),
                "{}",
                item["name"]
            );
        }
    }

    #[test]
    fn usage_comes_from_the_snapshot() {
        let snapshot = json!({
            "limits": {
                "claude": {"observedAt": 1_000_000.0, "windows": [
                    {"kind": "session", "minutes": 300, "scope": null, "usedPercent": 10.0, "resetsAt": 2_000_000.0}
                ]},
                "codex": {"observedAt": 1_500_000.0, "windows": [
                    {"kind": "weekly", "minutes": null, "scope": null, "usedPercent": 20.0, "resetsAt": null,
                     "estimatedResetsAt": 3_000_000.0}
                ]},
                "grok": {"observedAt": 1_600_000.0, "windows": [
                    {"kind": "weekly", "minutes": 10080, "scope": null, "usedPercent": 64.0, "resetsAt": 3_100_000.0}
                ]}
            },
            "plans": {"claude": {"name": "Max"}, "grok": {"name": "SuperGrok"}},
            "claudeAccounts": [{"name": "Work", "plan": "Pro", "limits": {"observedAt": 4_000.0, "windows": []}},
                               {"name": "Unread", "limits": null}],
            "claudeAccountName": "Home",
            "codexAccounts": [{"name": "Team", "plan": null, "limits": {"observedAt": 5_000.0, "windows": []}}]
        });
        let entries = usage_entries(&snapshot);
        let heads: Vec<(String, Option<String>, Option<String>, f64)> = entries
            .iter()
            .map(|e| {
                (
                    e.agent.clone(),
                    e.account.clone(),
                    e.plan.clone(),
                    e.observed_at,
                )
            })
            .collect();
        assert_eq!(
            heads,
            [
                (
                    "Claude".into(),
                    Some("Home".into()),
                    Some("Max".into()),
                    1000.0
                ),
                ("Codex".into(), None, None, 1500.0),
                ("Grok".into(), None, Some("SuperGrok".into()), 1600.0),
                (
                    "Claude".into(),
                    Some("Work".into()),
                    Some("Pro".into()),
                    4.0
                ),
                ("Codex".into(), Some("Team".into()), None, 5.0),
            ]
        );
        assert_eq!(entries[0].windows[0].resets_at, Some(2000.0));
        assert_eq!(
            entries[1].windows[0].resets_at,
            Some(3000.0),
            "the estimate, when that's all"
        );
        assert!(usage_entries(&json!({})).is_empty());
        // One account alone isn't named.
        let alone = usage_entries(
            &json!({"limits": {"claude": {"observedAt": 1.0, "windows": []}},
                                          "claudeAccountName": "Home", "claudeAccounts": []}),
        );
        assert_eq!(alone[0].account, None);
    }

    #[test]
    fn resets_read_in_the_local_day() {
        // 2026-12-14 23:30 UTC is already the 15th two hours east.
        let now = 1_797_291_000.0;
        assert_eq!(reset_text(now + 1800.0, now, 0), "Tue 00:00");
        assert_eq!(reset_text(now + 1800.0, now, 7200), "02:00");
        assert_eq!(reset_text(now - 86_400.0 * 30.0, now, 0), "14 Nov 23:30");
    }

    #[test]
    fn resume_rows_read_as_on_the_mac() {
        for item in cases()["resume"].as_array().unwrap() {
            let index = item["index"].as_u64().unwrap() as usize;
            let name = item["name"].as_str().unwrap();
            assert_eq!(
                Some(resume_button(index, name).as_str()),
                item["button"].as_str()
            );
            let line = resume_line(
                index,
                item["agent"].as_str().unwrap(),
                name,
                item["project"].as_str().unwrap(),
            );
            assert_eq!(Some(line.as_str()), item["line"].as_str());
        }
        assert!(needs_prompt(true, true));
        assert!(!needs_prompt(false, true));
        assert!(!needs_prompt(true, false));
    }

    #[test]
    fn a_typed_command_that_wasnt_sent_says_so_not_couldnt_reach() {
        // /plan, and Claude's /compact, go as typed replies: a dialog that
        // opened while they went in keeps their Return back (#497).
        for refused in [
            mode_refused("asked", "web"),
            compact_refused("asked", "web"),
        ] {
            assert!(
                refused.starts_with("web started asking something"),
                "{refused}"
            );
        }
        for refused in [
            mode_refused("notReturned", "web"),
            compact_refused("notReturned", "web"),
        ] {
            assert!(
                refused.starts_with("Couldn’t press Return for web"),
                "{refused}"
            );
        }
        assert!(mode_refused("unreachable", "web").starts_with("Couldn’t reach web"));
    }

    #[test]
    fn messages_escape_names() {
        assert!(mode_refused("working", "a<b").contains("a&lt;b"));
        assert!(mode_set("web", Mode::AcceptEdits, true).contains("next turn"));
        assert!(compact_refused("working", "web").contains("once its turn ends"));
        assert!(resume_failed("<x>").contains("&lt;x&gt;"));
        assert_eq!(resume_problem("folderGone"), "Its folder is gone.");
        assert!(resume_problem("notTrusted").contains("trust"));
        assert_eq!(resume_problem("Codex said no"), "Codex said no");
    }
}
