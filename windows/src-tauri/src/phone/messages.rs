// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Phone approvals through a Telegram bot (#214): what needs no network and
//! no window. The settings, when a message may go out, what it says and
//! which buttons it carries, the linking code, and how a tap is read. The
//! Mac follows the same cases in `PhoneApprovalsSupport.swift`; both are
//! checked against `phone_cases.json`.

use std::collections::{BTreeMap, BTreeSet};

use serde_json::{Value, json};

use super::answers::Verdict;
use crate::sessions::background::NewSessionModel;
use crate::sessions::file_diff::{Change, FileDiff, LineKind};
use crate::sessions::models::{Permission, Provider, Question, Session, SessionPhase, Time};
use crate::sessions::plan_modes::PlanMode;

/// What a channel away from the computer can be told of (#214).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Event {
    /// A request that needs a yes or no: a tool, a change, a plan.
    Permission,
    Question,
    Finished,
    Error,
    /// Stopped at a plan's usage limit.
    Limit,
    /// Openbar continued it once its limit reset (#511).
    Continued,
}

impl Event {
    pub const ALL: [Event; 6] = [
        Event::Permission,
        Event::Question,
        Event::Finished,
        Event::Error,
        Event::Limit,
        Event::Continued,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Event::Permission => "permission",
            Event::Question => "question",
            Event::Finished => "finished",
            Event::Error => "error",
            Event::Limit => "limit",
            Event::Continued => "continued",
        }
    }

    pub fn from_name(name: &str) -> Option<Event> {
        Event::ALL.into_iter().find(|e| e.name() == name.trim())
    }

    /// Events written as `permission,question`, as the Mac keeps them;
    /// unknown words are skipped.
    pub fn parse(text: &str) -> BTreeSet<Event> {
        text.split(',').filter_map(Event::from_name).collect()
    }

    /// Events as Windows' prefs keep them: a list of names.
    pub fn from_list(value: Option<&Value>) -> Option<BTreeSet<Event>> {
        let list = value?.as_array()?;
        Some(
            list.iter()
                .filter_map(Value::as_str)
                .filter_map(Event::from_name)
                .collect(),
        )
    }

    /// As the Mac writes them; the shared cases check both ways.
    #[cfg(test)]
    pub fn text(events: &BTreeSet<Event>) -> String {
        events
            .iter()
            .map(|e| e.name())
            .collect::<Vec<_>>()
            .join(",")
    }

    /// The event a request is: a question, or anything else that waits for a yes.
    pub fn of_ask(ask: &Permission) -> Event {
        if ask.asks_questions() {
            Event::Question
        } else {
            Event::Permission
        }
    }

    /// The event a session's end is.
    pub fn of_end(end: End) -> Event {
        match end {
            End::Finished => Event::Finished,
            End::Error => Event::Error,
            End::Limit => Event::Limit,
        }
    }

    /// The same, for the session as it stands: a turn that ended on a question
    /// the agent can't go on without is one (#658), as its sound is.
    pub fn of_turn(end: End, session: &Session) -> Event {
        if end == End::Finished && session.asks && session.needs_answer {
            return Event::Question;
        }
        Event::of_end(end)
    }

    /// What a channel added in Settings starts with.
    pub fn requests() -> BTreeSet<Event> {
        [Event::Permission, Event::Question].into_iter().collect()
    }
}

/// The island's quiet hours (`quiet.ts`, `SessionQuiet.Hours` on the Mac),
/// read from the same prefs.
#[derive(Clone, Debug, PartialEq)]
pub struct Hours {
    pub on: bool,
    /// Minutes after midnight; none for a time that doesn't read.
    pub from: Option<u32>,
    pub to: Option<u32>,
    /// The days a period starts, 0 is Sunday.
    pub days: BTreeSet<u32>,
    /// A permission ask still sounds.
    pub asks_through: bool,
    /// Do Not Disturb counts as quiet hours too.
    pub focus: bool,
}

impl Default for Hours {
    fn default() -> Self {
        Hours {
            on: false,
            from: Some(22 * 60),
            to: Some(8 * 60),
            days: (0..7).collect(),
            asks_through: true,
            focus: false,
        }
    }
}

/// Minutes after midnight of "HH:MM", or none for anything else.
pub fn minutes_of(text: &str) -> Option<u32> {
    let (hours, minutes) = text.trim().split_once(':')?;
    if hours.is_empty() || hours.len() > 2 || minutes.len() != 2 {
        return None;
    }
    if !hours
        .bytes()
        .chain(minutes.bytes())
        .all(|b| b.is_ascii_digit())
    {
        return None;
    }
    let (hours, minutes): (u32, u32) = (hours.parse().ok()?, minutes.parse().ok()?);
    (hours < 24 && minutes < 60).then_some(hours * 60 + minutes)
}

impl Hours {
    pub fn from_prefs(value: &Value) -> Hours {
        let d = Hours::default();
        let at = |name: &str| value.pointer(&format!("/sessions/{name}"));
        Hours {
            on: at("quietHours").and_then(Value::as_bool).unwrap_or(d.on),
            from: at("quietFrom")
                .and_then(Value::as_str)
                .map_or(d.from, minutes_of),
            to: at("quietTo")
                .and_then(Value::as_str)
                .map_or(d.to, minutes_of),
            days: at("quietDays")
                .and_then(Value::as_array)
                .map_or(d.days.clone(), |days| {
                    days.iter()
                        .filter_map(Value::as_u64)
                        .filter(|day| *day <= 6)
                        .map(|day| day as u32)
                        .collect()
                }),
            asks_through: at("quietAsksThrough")
                .and_then(Value::as_bool)
                .unwrap_or(d.asks_through),
            focus: at("quietFocus").and_then(Value::as_bool).unwrap_or(d.focus),
        }
    }

    /// Inside the schedule: from–to on the chosen days, across midnight
    /// when `to` is earlier. A day names the day the period starts.
    /// `weekday` is 0 for Sunday, as the prefs keep it.
    pub fn scheduled(&self, minute: u32, weekday: u32) -> bool {
        let (Some(from), Some(to)) = (self.from, self.to) else {
            return false;
        };
        if !self.on || from == to {
            return false;
        }
        let yesterday = (weekday + 6) % 7;
        if from < to {
            return self.days.contains(&weekday) && minute >= from && minute < to;
        }
        (minute >= from && self.days.contains(&weekday))
            || (minute < to && self.days.contains(&yesterday))
    }

    /// In force now: the schedule says so, or Do Not Disturb does where asked.
    pub fn active(&self, minute: u32, weekday: u32, focus_on: Option<bool>) -> bool {
        self.on && (self.scheduled(minute, weekday) || (self.focus && focus_on == Some(true)))
    }

    /// Whether something may make a sound now.
    pub fn allows(
        &self,
        permission: bool,
        minute: u32,
        weekday: u32,
        focus_on: Option<bool>,
    ) -> bool {
        !self.active(minute, weekday, focus_on) || (permission && self.asks_through)
    }
}

/// How a message about a session goes out.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Delivery {
    /// The person muted or hid the session or its folder.
    Skip,
    Ring,
    /// Quiet hours: it arrives without a sound.
    Silent,
}

impl Delivery {
    /// As the shared cases name it.
    #[cfg(test)]
    pub fn name(self) -> &'static str {
        match self {
            Delivery::Skip => "skip",
            Delivery::Ring => "ring",
            Delivery::Silent => "silent",
        }
    }
}

pub fn delivery(
    session: &Session,
    event: Event,
    hours: &Hours,
    minute: u32,
    weekday: u32,
    focus_on: Option<bool>,
) -> Delivery {
    if session.quiet.is_some() {
        return Delivery::Skip;
    }
    if hours.allows(event == Event::Permission, minute, weekday, focus_on) {
        Delivery::Ring
    } else {
        Delivery::Silent
    }
}

/// How things stand as a look begins, read before it takes its lock: the
/// system may take a while to say, and the sessions must not wait on it.
#[derive(Clone, Copy, Debug)]
pub struct Moment {
    pub locked: bool,
    pub idle: f64,
    /// Minutes since midnight, local time.
    pub minute: u32,
    /// 0 for Sunday, as quiet hours count days.
    pub weekday: u32,
    /// Do Not Disturb, read only where quiet hours count it.
    pub focus_on: Option<bool>,
}

impl Moment {
    /// How a message about this session goes out now.
    pub fn delivery(&self, session: &Session, event: Event, hours: &Hours) -> Delivery {
        let focus = if hours.focus { self.focus_on } else { None };
        delivery(session, event, hours, self.minute, self.weekday, focus)
    }
}

/// What the person set for Telegram under `/sessions/phone*`, and for when
/// anything goes out at all.
#[derive(Clone, Debug, PartialEq)]
pub struct Settings {
    pub enabled: bool,
    /// Minutes without keyboard or mouse input before messages go out, on every channel.
    pub away_minutes: u32,
    /// Messages go out even while the person sits at the computer, on every channel.
    pub send_always: bool,
    /// Messages carry only the agent, the project and the kind of request.
    pub hide_code: bool,
    /// What Telegram is told of.
    pub events: BTreeSet<Event>,
    /// A card per session, kept up to date with what it does.
    pub feed: bool,
    /// /screen sends a screenshot of this computer's screen.
    pub screenshots: bool,
    /// The island's quiet hours, which every channel keeps.
    pub hours: Hours,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            enabled: false,
            away_minutes: 5,
            send_always: false,
            hide_code: false,
            events: Event::ALL.into_iter().collect(),
            feed: true,
            screenshots: true,
            hours: Hours::default(),
        }
    }
}

impl Settings {
    pub fn from_prefs(value: &Value) -> Settings {
        let d = Settings::default();
        let flag = |name: &str, default: bool| {
            value
                .pointer(&format!("/sessions/{name}"))
                .and_then(Value::as_bool)
                .unwrap_or(default)
        };
        let number = |name: &str, default: u32| {
            value
                .pointer(&format!("/sessions/{name}"))
                .and_then(Value::as_u64)
                .map_or(default, |n| n.min(24 * 60 - 1) as u32)
        };
        Settings {
            enabled: flag("phoneEnabled", d.enabled),
            away_minutes: number("phoneAwayMinutes", d.away_minutes).max(1),
            send_always: flag("phoneSendAlways", d.send_always),
            hide_code: flag("phoneHideCode", d.hide_code),
            events: Event::from_list(value.pointer("/sessions/phoneEvents")).unwrap_or(d.events),
            feed: flag("phoneFeed", d.feed),
            screenshots: flag("phoneScreenshots", d.screenshots),
            hours: Hours::from_prefs(value),
        }
    }
}

/// Away: the screen is locked, or nobody touched the keyboard or mouse for
/// the minutes set; or the person asked for messages all the time.
pub fn sends(settings: &Settings, locked: bool, idle: f64) -> bool {
    settings.send_always || locked || idle >= f64::from(settings.away_minutes.max(1)) * 60.0
}

// MARK: Linking

/// Letters and digits that can't be mistaken for one another.
pub const CODE_ALPHABET: &str = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
pub const CODE_LENGTH: usize = 8;
pub const CODE_VALID_FOR: f64 = 10.0 * 60.0;
/// Wrong codes allowed before the code stops working.
pub const CODE_TRIES: u32 = 5;

/// Random bytes from the system, for codes, button runs and notices' ids.
pub(super) fn random_bytes(count: usize) -> Vec<u8> {
    let mut bytes = vec![0u8; count];
    #[cfg(windows)]
    unsafe {
        use windows::Win32::Security::Cryptography::{
            BCRYPT_USE_SYSTEM_PREFERRED_RNG, BCryptGenRandom,
        };
        let _ = BCryptGenRandom(None, &mut bytes, BCRYPT_USE_SYSTEM_PREFERRED_RNG);
    }
    #[cfg(not(windows))]
    {
        use std::io::Read;
        if let Ok(mut file) = std::fs::File::open("/dev/urandom") {
            let _ = file.read_exact(&mut bytes);
        }
    }
    bytes
}

fn random_text(alphabet: &str, length: usize) -> String {
    let letters: Vec<char> = alphabet.chars().collect();
    // Bytes over the largest multiple of the alphabet are drawn again, so
    // every letter is as likely.
    let limit = 256 - 256 % letters.len();
    let mut out = String::new();
    while out.chars().count() < length {
        for byte in random_bytes(length * 2) {
            if (byte as usize) < limit && out.chars().count() < length {
                out.push(letters[byte as usize % letters.len()]);
            }
        }
    }
    out
}

pub fn make_code() -> String {
    random_text(CODE_ALPHABET, CODE_LENGTH)
}

/// The code a message carries, in capitals without spaces or dashes:
/// sent as is, or by the `t.me/<bot>?start=<code>` link as `/start <code>`.
pub fn code_in(text: &str) -> Option<String> {
    let mut body = text.trim().to_owned();
    if body.to_lowercase().starts_with("/start") {
        body = body["/start".len()..].to_owned();
        if body.starts_with('@') {
            body = body
                .split_once(char::is_whitespace)
                .map(|(_, rest)| rest.to_owned())
                .unwrap_or_default();
        }
    }
    let code: String = body
        .to_uppercase()
        .chars()
        .filter(|c| !c.is_whitespace() && *c != '-')
        .collect();
    (code.chars().count() == CODE_LENGTH && code.chars().all(|c| CODE_ALPHABET.contains(c)))
        .then_some(code)
}

/// The link that opens the bot in Telegram with the code filled in.
pub fn link(bot: &str, code: &str) -> String {
    format!("https://t.me/{bot}?start={code}")
}

/// A button's data (at most 64 bytes): which run of Openbar made it and its
/// number in that run, so a tap on a message an earlier run sent can never
/// answer a request of this one.
pub fn new_run() -> String {
    random_text("abcdefghijkmnopqrstuvwxyz23456789", 6)
}

pub fn callback_data(run: &str, number: u64) -> String {
    format!("{run}:{number}")
}

pub fn parse_callback(data: &str) -> Option<(String, u64)> {
    let parts: Vec<&str> = data.split(':').collect();
    if parts.len() != 2 || parts[0].is_empty() {
        return None;
    }
    let number = parts[1].parse::<u64>().ok()?;
    Some((parts[0].to_owned(), number))
}

// MARK: Messages

/// What a button does.
#[derive(Clone, Debug, PartialEq)]
pub enum Action {
    Allow,
    /// Claude Code's rules for next time; for Codex, every request of the turn.
    Always,
    Deny,
    /// A plan approved into this mode, or plainly when it offers none.
    ApprovePlan(Option<PlanMode>),
    KeepPlanning,
    /// Picks (or for several, toggles) one option of one question.
    Pick(usize, usize),
    /// Sends the options picked so far.
    Send,
    Skip,
    /// The next message goes to the card's session.
    Write,
    /// Stops the card's session's turn, as the island's Stop does.
    Stop,
    /// Sends a typed message that waited for its session to be picked.
    Deliver(u64),
    /// New session: the folder picked from the list the message offered.
    NewIn(usize),
    /// New session: the agent.
    NewWith(Provider),
    /// New session: the model, by the step that offered it and its place
    /// in that step's list (#497). A step's buttons answer only while it
    /// is the latest.
    NewModel(u64, usize),
    /// New session: the effort ("" for the model's own), by its step.
    NewEffort(u64, String),
    /// /model: the session's next model, by its step and place.
    Model(u64, usize),
    /// /model: the session's next effort ("" for the model's own).
    Effort(u64, String),
    /// /mode: the session's mode (#497), from the step's buttons only.
    Mode(u64, super::control::Mode),
    /// /resume: a row of the list the step offered.
    Resume(u64, usize),
    /// /resume: how the row picked comes back (true: in the background).
    ResumeHow(u64, bool),
    /// A step of finishing the session's work (#618).
    Finish(super::bridge::Take),
    /// The test message's buttons, which answer nothing.
    Test(bool),
}

#[derive(Clone, Debug, PartialEq)]
pub struct Button {
    pub title: String,
    pub action: Action,
}

/// A message to the phone: HTML text Telegram renders, and rows of buttons.
#[derive(Clone, Debug, PartialEq)]
pub struct Message {
    pub text: String,
    pub buttons: Vec<Vec<Button>>,
}

/// How a request ended, told at the foot of its message.
#[derive(Clone, Debug, PartialEq)]
pub enum Outcome {
    Allowed,
    Always,
    Denied,
    PlanApproved(Option<String>),
    KeptPlanning,
    Answered(Vec<String>),
    Skipped,
    AnsweredElsewhere,
    Gone,
    Changed,
    Failed,
}

impl Outcome {
    /// How a request answered from the phone, through any channel, ended.
    pub fn of_verdict(verdict: Verdict) -> Outcome {
        match verdict {
            Verdict::Allowed => Outcome::Allowed,
            Verdict::Always => Outcome::Always,
            Verdict::Denied => Outcome::Denied,
            Verdict::PlanApproved => Outcome::PlanApproved(None),
            Verdict::KeptPlanning => Outcome::KeptPlanning,
            Verdict::Answered => Outcome::Answered(Vec::new()),
            Verdict::Skipped => Outcome::Skipped,
        }
    }

    /// A request that is no longer waiting: answered from the phone through
    /// another channel, on the computer, or gone with its session.
    pub fn ended(request: &str, session: Option<&Session>) -> Outcome {
        let Some(session) = session else {
            return Outcome::Gone;
        };
        session
            .phone_answers
            .iter()
            .rev()
            .find(|a| a.id == request)
            .map_or(Outcome::AnsweredElsewhere, |a| {
                Outcome::of_verdict(a.verdict)
            })
    }
}

/// Telegram takes 4096 characters; the rest is room for the outcome line.
pub const LIMIT: usize = 3600;
/// The most diff lines a message shows.
pub const DIFF_LINES: usize = 40;
/// The most of a plan, or of a session's last words, a message shows.
pub const PROSE_LIMIT: usize = 1500;
pub const PLAN_TOOL: &str = "ExitPlanMode";

/// An agent's Markdown in Telegram's HTML: **bold**, *italic*, `code`,
/// ~~struck~~, [links](https://…), a link to a file as its label, headings in
/// bold, list items as •, quoted lines as plain lines and fenced code as
/// monospace lines. A mark without its
/// pair stays as typed, so every tag closes (Telegram refuses one that
/// doesn't). Kept in step with PhoneHTML.markdown on the Mac
/// (phone_cases.json "markdown").
pub fn markdown(text: &str) -> String {
    let mut lines = Vec::new();
    let mut fenced = false;
    for line in text.split('\n') {
        if line.trim_start().starts_with("```") {
            fenced = !fenced;
            continue;
        }
        if fenced {
            lines.push(if line.trim().is_empty() {
                String::new()
            } else {
                format!("<code>{}</code>", escape(line))
            });
            continue;
        }
        lines.push(markdown_line(line));
    }
    lines.join("\n")
}

fn markdown_line(line: &str) -> String {
    let rest = line.trim_start();
    let indent = &line[..line.len() - rest.len()];
    let hashes = rest.chars().take_while(|&c| c == '#').count();
    if (1..=6).contains(&hashes) && rest[hashes..].starts_with(' ') {
        let title = rest[hashes..].trim();
        return if title.is_empty() {
            String::new()
        } else {
            format!("<b>{}</b>", inline_markdown(title))
        };
    }
    for bullet in ["- ", "* ", "+ "] {
        if let Some(item) = rest.strip_prefix(bullet) {
            return format!("{indent}• {}", inline_markdown(item));
        }
    }
    if let Some(quoted) = rest.strip_prefix('>') {
        return inline_markdown(quoted.strip_prefix(' ').unwrap_or(quoted));
    }
    inline_markdown(line)
}

fn escape_char(c: char, out: &mut String) {
    match c {
        '&' => out.push_str("&amp;"),
        '<' => out.push_str("&lt;"),
        '>' => out.push_str("&gt;"),
        _ => out.push(c),
    }
}

fn word(c: Option<&char>) -> bool {
    c.is_some_and(|c| c.is_alphanumeric())
}

/// Text between two marks: not empty, and not starting or ending in a space.
fn markable(inner: &[char]) -> bool {
    !inner.is_empty() && !inner[0].is_whitespace() && !inner[inner.len() - 1].is_whitespace()
}

fn inline_markdown(text: &str) -> String {
    let c: Vec<char> = text.chars().collect();
    let mut out = String::new();
    let mut i = 0;
    while i < c.len() {
        let ch = c[i];
        let next = c.get(i + 1).copied();
        if ch == '`'
            && let Some(end) = (i + 1..c.len()).find(|&j| c[j] == '`')
            && end > i + 1
        {
            out.push_str("<code>");
            c[i + 1..end].iter().for_each(|&x| escape_char(x, &mut out));
            out.push_str("</code>");
            i = end + 1;
            continue;
        }
        let pair = match (ch, next) {
            ('*', Some('*')) => Some(("b", '*')),
            ('_', Some('_')) => Some(("b", '_')),
            ('~', Some('~')) => Some(("s", '~')),
            _ => None,
        };
        if let Some((tag, mark)) = pair {
            let closing =
                (i + 2..c.len().saturating_sub(1)).find(|&j| c[j] == mark && c[j + 1] == mark);
            if let Some(end) = closing
                && markable(&c[i + 2..end])
                && (mark != '_'
                    || (!word(i.checked_sub(1).map(|k| &c[k])) && !word(c.get(end + 2))))
            {
                let inner: String = c[i + 2..end].iter().collect();
                out.push_str(&format!("<{tag}>{}</{tag}>", inline_markdown(&inner)));
                i = end + 2;
                continue;
            }
        }
        if (ch == '*' || ch == '_') && next != Some(ch) {
            let closing = (i + 1..c.len()).find(|&j| c[j] == ch && c.get(j + 1) != Some(&ch));
            if let Some(end) = closing
                && markable(&c[i + 1..end])
                && (ch != '_' || (!word(i.checked_sub(1).map(|k| &c[k])) && !word(c.get(end + 1))))
            {
                let inner: String = c[i + 1..end].iter().collect();
                out.push_str(&format!("<i>{}</i>", inline_markdown(&inner)));
                i = end + 1;
                continue;
            }
        }
        // An image of a file on the computer shows its words, as a link to
        // one does below; the picture itself follows the reply.
        if ch == '!'
            && c.get(i + 1) == Some(&'[')
            && !glued(&c, i)
            && let Some(close) = (i + 2..c.len()).find(|&j| c[j] == ']')
            && c.get(close + 1) == Some(&'(')
            && worded(&c[i + 2..close])
            && let Some(end) = local_link(&c, close + 2)
        {
            let alt: String = c[i + 2..close].iter().collect();
            out.push_str(&inline_markdown(&alt));
            i = end + 1;
            continue;
        }
        if ch == '['
            && let Some(close) = (i + 1..c.len()).find(|&j| c[j] == ']')
            && c.get(close + 1) == Some(&'(')
        {
            let label: String = c[i + 1..close].iter().collect();
            if let Some(end) = (close + 2..c.len()).find(|&j| c[j] == ')') {
                let url: String = c[close + 2..end].iter().collect();
                if !label.trim().is_empty()
                    && (url.starts_with("https://") || url.starts_with("http://"))
                    && !url.chars().any(|x| x.is_whitespace() || x == '"')
                {
                    out.push_str(&format!(
                        "<a href=\"{}\">{}</a>",
                        escape(&url),
                        inline_markdown(&label)
                    ));
                    i = end + 1;
                    continue;
                }
            }
            // A link to a file on the computer can't be opened on the phone:
            // its label stays, as Claude Code shows it.
            // After a `!` it is an image the rule above left as typed.
            if !glued(&c, i)
                && (i == 0 || c[i - 1] != '!')
                && worded(&c[i + 1..close])
                && let Some(end) = local_link(&c, close + 2)
            {
                out.push_str(&inline_markdown(&label));
                i = end + 1;
                continue;
            }
        }
        escape_char(ch, &mut out);
        i += 1;
    }
    out
}

/// Code written in prose (`handlers[name](args)`): a bracket right after a
/// letter, a digit or `_` opens no link. The same as PhoneHTML.glued.
fn glued(c: &[char], at: usize) -> bool {
    at > 0 && (c[at - 1].is_alphanumeric() || c[at - 1] == '_')
}

/// A label with something to show: not only spaces.
fn worded(label: &[char]) -> bool {
    label.iter().any(|c| !c.is_whitespace())
}

/// The `)` that closes a link to a file on the computer, its target starting
/// at `start`: `<…>` up to its `>`, or a target with no spaces, its own
/// brackets balanced (`app/(group)/page.tsx`). None for anything else, which
/// then stays as typed. The same as PhoneHTML.localLink on the Mac.
fn local_link(c: &[char], start: usize) -> Option<usize> {
    if *c.get(start)? == '<' {
        let close = (start + 1..c.len()).find(|&j| c[j] == '>' || c[j] == '<')?;
        if c[close] != '>' || c.get(close + 1) != Some(&')') {
            return None;
        }
        let target: String = c[start..=close].iter().collect();
        return local_target(&target).then_some(close + 1);
    }
    let mut depth = 0usize;
    let mut j = start;
    while j < c.len() {
        let ch = c[j];
        if ch.is_whitespace() {
            return None;
        }
        if ch == '(' {
            depth += 1;
        }
        if ch == ')' {
            if depth == 0 {
                break;
            }
            depth -= 1;
        }
        j += 1;
    }
    if j >= c.len() || j == start {
        return None;
    }
    let target: String = c[start..j].iter().collect();
    local_target(&target).then_some(j)
}

/// A link's target that is a file on the computer: a path (absolute, from
/// home, relative with a folder, or a name with an extension), bare or in
/// <angle brackets>, a file:// address or a Windows drive. Not a scheme
/// (mailto:, javascript:, ftp:), a web address written without one (www.…,
/// example.com/…, //cdn…), an #anchor, a bare word or a number such as v1.2.
/// The same as PhoneHTML.localTarget on the Mac.
fn local_target(url: &str) -> bool {
    let mut s: Vec<char> = url.chars().collect();
    while s.first() == Some(&' ') {
        s.remove(0);
    }
    while s.last() == Some(&' ') {
        s.pop();
    }
    if s.len() >= 2 && s[0] == '<' && s[s.len() - 1] == '>' {
        s = s[1..s.len() - 1].to_vec();
    }
    let Some(&first) = s.first() else {
        return false;
    };
    let lower: Vec<char> = s
        .iter()
        .collect::<String>()
        .to_lowercase()
        .chars()
        .collect();
    let starts = |prefix: &str| {
        lower
            .iter()
            .copied()
            .take(prefix.chars().count())
            .eq(prefix.chars())
    };
    if starts("file://") {
        return true;
    }
    // An anchor, a query, or a web address without its scheme (//cdn…).
    if first == '#' || first == '?' || s.starts_with(&['/', '/']) {
        return false;
    }
    if s.len() >= 3 && first.is_ascii_alphabetic() && s[1] == ':' && (s[2] == '\\' || s[2] == '/') {
        return true;
    }
    if starts("www.") {
        return false;
    }
    // A scheme is a letter, then letters, digits, + . or -, then a colon.
    if first.is_ascii_alphabetic()
        && let Some(colon) = s.iter().position(|&c| c == ':')
        && s[1..colon]
            .iter()
            .all(|&c| c.is_ascii_alphanumeric() || matches!(c, '+' | '.' | '-'))
    {
        return false;
    }
    let folder = s
        .iter()
        .position(|&c| c == '/' || c == '\\')
        .unwrap_or(s.len());
    // example.com/page: a first part with a dot is a site, not a folder.
    if folder < s.len() && first != '.' && s[..folder].contains(&'.') {
        return false;
    }
    if matches!(first, '/' | '\\' | '~' | '.') || folder < s.len() {
        return true;
    }
    // A name with an extension that has a letter: not v1.2 or 0.5.
    matches!(s.iter().rposition(|&c| c == '.'), Some(dot) if dot > 0 && s[dot + 1..].iter().any(|c| c.is_ascii_alphabetic()))
}

/// Only &, < and > mean anything in Telegram's HTML.
pub fn escape(text: &str) -> String {
    text.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
}

fn utf16_len(text: &str) -> usize {
    text.encode_utf16().count()
}

/// The text cut to whole characters within a count of UTF-16 units, the
/// length Telegram measures, and how many characters were left out.
pub fn clip(text: &str, limit: usize) -> (String, usize) {
    if utf16_len(text) <= limit {
        return (text.to_owned(), 0);
    }
    let mut used = 0;
    let mut end = 0;
    for (index, c) in text.char_indices() {
        let size = c.len_utf16();
        if used + size > limit {
            break;
        }
        used += size;
        end = index + c.len_utf8();
    }
    let shown = &text[..end];
    (
        shown.to_owned(),
        text.chars().count() - shown.chars().count(),
    )
}

/// The agent's name as the island says it.
pub fn agent_name(provider: Provider) -> &'static str {
    crate::hooks::page::display_name(provider)
}

pub fn header(session: &Session, name: &str) -> String {
    let mut line = format!(
        "<b>{}</b> · {}",
        escape(agent_name(session.provider)),
        escape(&session.project)
    );
    let name = name.trim();
    if !name.is_empty() && name != session.project {
        line.push_str(&format!("\n<i>{}</i>", escape(name)));
    }
    line
}

pub fn is_plan(ask: &Permission) -> bool {
    ask.tool == PLAN_TOOL
}

/// What the request is, in a line that holds no code.
pub fn kind(ask: &Permission) -> String {
    if !ask.questions.is_empty() {
        return if ask.questions.len() == 1 {
            "Asks you a question.".into()
        } else {
            format!("Asks you {} questions.", ask.questions.len())
        };
    }
    if is_plan(ask) {
        return "Has a plan for you to review.".into();
    }
    if !ask.diffs.is_empty() {
        return if ask.diffs.len() == 1 {
            "Wants to change a file.".into()
        } else {
            format!("Wants to change {} files.", ask.diffs.len())
        };
    }
    match ask.tool.as_str() {
        "Bash" | "Command" | "PowerShell" => "Wants to run a command.".into(),
        tool => format!("Wants to use {tool}."),
    }
}

/// Whether one tap on an option answers: one question, one choice.
pub fn answers_on_tap(ask: &Permission) -> bool {
    ask.questions.len() == 1 && !ask.questions[0].multi_select
}

pub type Picked = BTreeMap<usize, BTreeSet<usize>>;

/// The message for one request. `picked` holds the options toggled so far
/// for a question answered in more than one tap.
pub fn ask(
    ask: &Permission,
    session: &Session,
    name: &str,
    hide_code: bool,
    picked: &Picked,
) -> Message {
    let mut parts = vec![header(session, name), kind(ask)];
    if hide_code {
        parts.push(if ask.questions.is_empty() {
            "<i>Hidden because Don’t send code is on.</i>".into()
        } else {
            "<i>Don’t send code is on, so answer this one on the computer.</i>".into()
        });
    } else {
        let used = utf16_len(&parts.join("\n")) + 2;
        parts.push(body(ask, LIMIT.saturating_sub(used).max(200)));
    }
    Message {
        text: parts
            .into_iter()
            .filter(|p| !p.is_empty())
            .collect::<Vec<_>>()
            .join("\n\n"),
        buttons: buttons(ask, session, hide_code, picked),
    }
}

/// What a request asks, in the agent's own words, for its session's thread;
/// none for questions, which speak for themselves.
pub fn chat_line(ask: &Permission) -> Option<String> {
    if !ask.questions.is_empty() {
        return None;
    }
    Some(if is_plan(ask) {
        "<b>Here’s my plan.</b>".into()
    } else if !ask.diffs.is_empty() {
        if ask.diffs.len() == 1 {
            "<b>Can I make this change?</b>".into()
        } else {
            format!("<b>Can I change these {} files?</b>", ask.diffs.len())
        }
    } else {
        match ask.tool.as_str() {
            "Bash" | "Command" | "PowerShell" => "<b>Can I run this?</b>".into(),
            tool => format!("<b>Can I use {}?</b>", escape(tool)),
        }
    })
}

/// A request in its session's own thread: what it asks and the request,
/// with no header and no label; the buttons as anywhere.
pub fn chat_ask(ask: &Permission, session: &Session, hide_code: bool, picked: &Picked) -> Message {
    let line = chat_line(ask);
    let text = match (&line, hide_code) {
        (Some(line), true) => format!("{line}\n\n<i>Hidden because Don’t send code is on.</i>"),
        (None, true) => "<i>Answer this one on the computer: Don’t send code is on.</i>".into(),
        (_, false) => {
            let used = line.as_deref().map_or(0, |l| utf16_len(l) + 2);
            let room = LIMIT.saturating_sub(used).max(200);
            let body = if ask.questions.is_empty() {
                body(ask, room)
            } else {
                questions(&ask.questions, room, true)
            };
            [line.clone().unwrap_or_default(), body]
                .into_iter()
                .filter(|p| !p.is_empty())
                .collect::<Vec<_>>()
                .join("\n\n")
        }
    };
    Message {
        text,
        buttons: buttons(ask, session, hide_code, picked),
    }
}

/// The request itself, cut to the room left.
pub fn body(ask: &Permission, room: usize) -> String {
    if !ask.questions.is_empty() {
        return questions(&ask.questions, room, false);
    }
    if is_plan(ask) {
        let (text, left) = clip(ask.detail.trim(), room.min(PROSE_LIMIT));
        return markdown(&text)
            + &if left > 0 {
                format!("\n{}", more(left, "plan"))
            } else {
                String::new()
            };
    }
    if !ask.diffs.is_empty() {
        return diff(&ask.diffs, room);
    }
    let detail = ask.detail.trim_matches(|c| c == '\n' || c == '\r');
    if detail.is_empty() {
        return String::new();
    }
    // The island's preview already marks what it left out; the phone
    // counts both.
    let (text, cut) = clip(detail, room.saturating_sub(80));
    let left = cut
        + if cut > 0 {
            ask.content
                .as_ref()
                .and_then(|c| c.metadata(ask).remaining)
                .unwrap_or(0)
        } else {
            0
        };
    format!("<pre>{}</pre>", escape(&text))
        + &if left > 0 {
            format!("\n{}", more(left, "request"))
        } else {
            String::new()
        }
}

pub fn more(left: usize, what: &str) -> String {
    format!(
        "<i>… {left} more character{}. The full {what} is on the computer.</i>",
        if left == 1 { "" } else { "s" }
    )
}

/// A request's questions with their options. In a session's own thread
/// (`chat`) the buttons show the options, so only those with a description
/// get a line, and no line asks for a reply.
pub fn questions(questions: &[Question], room: usize, chat: bool) -> String {
    let mut lines = Vec::new();
    for (index, question) in questions.iter().enumerate() {
        let number = if questions.len() > 1 {
            format!("{}. ", index + 1)
        } else {
            String::new()
        };
        lines.push(format!("<b>{number}{}</b>", escape(&question.question)));
        for option in &question.options {
            let description = option.description.as_deref().filter(|d| !d.is_empty());
            if chat {
                if let Some(description) = description {
                    lines.push(format!(
                        "{}: {}",
                        escape(&option.label),
                        escape(description)
                    ));
                }
                continue;
            }
            let mut line = format!("• {}", escape(&option.label));
            if let Some(description) = description {
                line.push_str(&format!(" — {}", escape(description)));
            }
            lines.push(line);
        }
        if question.multi_select {
            lines.push("<i>Pick any, then Send.</i>".into());
        }
    }
    if !chat {
        lines.push("<i>Or reply to this message with your own answer.</i>".into());
    }
    let text = lines.join("\n");
    if utf16_len(&text) <= room {
        return text;
    }
    // Escaped text can't be cut inside an entity or a tag, so the plain
    // questions are shown instead.
    let plain = questions
        .iter()
        .map(|q| q.question.as_str())
        .collect::<Vec<_>>()
        .join("\n");
    let (cut, left) = clip(&plain, room.saturating_sub(80));
    escape(&cut)
        + &if left > 0 {
            format!("\n{}", more(left, "question"))
        } else {
            String::new()
        }
}

pub fn diff(diffs: &[FileDiff], room: usize) -> String {
    let mut lines = Vec::new();
    let mut shown = 0;
    let mut hidden = 0;
    for file in diffs {
        let verb = match file.change {
            Change::Delete => "deleted",
            Change::Add => "new",
            _ => "edit",
        };
        lines.push(format!("{verb} {}", file.path));
        for line in &file.lines {
            if shown >= DIFF_LINES {
                hidden += 1;
                continue;
            }
            shown += 1;
            lines.push(match line.kind {
                LineKind::Added => format!("+ {}", line.text),
                LineKind::Removed => format!("- {}", line.text),
                LineKind::Context => format!("  {}", line.text),
                LineKind::Gap => "  ⋯".into(),
            });
        }
    }
    let (text, left) = clip(&lines.join("\n"), room.saturating_sub(80));
    let note = if hidden > 0 || left > 0 {
        "\n<i>The rest of the change is on the computer.</i>"
    } else {
        ""
    };
    format!("<pre>{}</pre>{note}", escape(&text))
}

pub fn plan_label(mode: PlanMode) -> &'static str {
    match mode {
        PlanMode::Auto => "Auto mode",
        PlanMode::AcceptEdits => "Accept edits",
        PlanMode::Bypass => "Bypass",
        PlanMode::Manual => "Manual",
    }
}

fn button(title: impl Into<String>, action: Action) -> Button {
    Button {
        title: title.into(),
        action,
    }
}

/// The buttons the island offers for the same request.
pub fn buttons(
    ask: &Permission,
    session: &Session,
    hide_code: bool,
    picked: &Picked,
) -> Vec<Vec<Button>> {
    if !ask.questions.is_empty() {
        let skip = button("Skip", Action::Skip);
        if hide_code {
            return vec![vec![skip]];
        }
        let several = ask.questions.len() > 1;
        let mut rows = Vec::new();
        for (q, question) in ask.questions.iter().enumerate() {
            for (o, option) in question.options.iter().enumerate() {
                let mark = if picked.get(&q).is_some_and(|p| p.contains(&o)) {
                    "✓ "
                } else {
                    ""
                };
                let number = if several {
                    format!("{}. ", q + 1)
                } else {
                    String::new()
                };
                rows.push(vec![button(
                    format!("{mark}{number}{}", option.label),
                    Action::Pick(q, o),
                )]);
            }
        }
        if answers_on_tap(ask) {
            rows.push(vec![skip]);
            return rows;
        }
        let complete =
            (0..ask.questions.len()).all(|q| picked.get(&q).is_some_and(|p| !p.is_empty()));
        rows.push(if complete {
            vec![skip, button("Send", Action::Send)]
        } else {
            vec![skip]
        });
        return rows;
    }
    if is_plan(ask) {
        let mut rows = vec![vec![button("Keep planning", Action::KeepPlanning)]];
        if let Some(first) = ask.plan_modes.first() {
            rows.push(vec![button(
                format!("Approve · {}", plan_label(*first)),
                Action::ApprovePlan(Some(*first)),
            )]);
            let others: Vec<Button> = ask.plan_modes[1..]
                .iter()
                .map(|m| button(plan_label(*m), Action::ApprovePlan(Some(*m))))
                .collect();
            if !others.is_empty() {
                rows.push(others);
            }
        } else {
            rows[0].push(button("Approve", Action::ApprovePlan(None)));
        }
        return rows;
    }
    let mut row = vec![button("Deny", Action::Deny)];
    if session.codex_server() || ask.offers_always {
        row.push(button("Always", Action::Always));
    }
    row.push(button("Allow", Action::Allow));
    vec![row]
}

/// The answers picked and typed, keyed by question text, as the island sends them.
pub fn answers(
    ask: &Permission,
    picked: &Picked,
    typed: &BTreeMap<usize, String>,
) -> Option<BTreeMap<String, Vec<String>>> {
    if ask.questions.is_empty() {
        return None;
    }
    let mut out = BTreeMap::new();
    for (q, question) in ask.questions.iter().enumerate() {
        let mut chosen: Vec<String> = question
            .options
            .iter()
            .enumerate()
            .filter(|(o, _)| picked.get(&q).is_some_and(|p| p.contains(o)))
            .map(|(_, option)| option.label.clone())
            .collect();
        let own = typed
            .get(&q)
            .map(|t| t.trim().to_owned())
            .unwrap_or_default();
        if !own.is_empty() {
            if question.multi_select {
                chosen.push(own);
            } else {
                chosen = vec![own];
            }
        }
        if !question.multi_select {
            chosen.truncate(1);
        }
        if chosen.is_empty() {
            return None;
        }
        out.insert(question.question.clone(), chosen);
    }
    Some(out)
}

/// The labels an answer gave, in the questions' order.
pub fn labels(answers: &BTreeMap<String, Vec<String>>, ask: &Permission) -> Vec<String> {
    ask.questions
        .iter()
        .flat_map(|q| answers.get(&q.question).cloned().unwrap_or_default())
        .collect()
}

/// The line a request's message ends with once it is settled.
pub fn outcome(outcome: &Outcome) -> String {
    match outcome {
        Outcome::Allowed => "<i>✓ Allowed</i>".to_owned(),
        Outcome::Always => "<i>✓ Always allowed</i>".to_owned(),
        Outcome::Denied => "<i>✕ Denied</i>".to_owned(),
        Outcome::PlanApproved(mode) => format!(
            "<i>✓ Plan approved{}</i>",
            mode.as_ref()
                .map(|m| format!(" · {}", escape(m)))
                .unwrap_or_default()
        ),
        Outcome::KeptPlanning => "<i>Kept planning</i>".to_owned(),
        Outcome::Answered(answers) => {
            let joined = answers.join(", ");
            if joined.is_empty() {
                "<i>✓ Answered</i>".to_owned()
            } else {
                format!("<i>✓ {}</i>", escape(&clip(&joined, 200).0))
            }
        }
        Outcome::Skipped => "<i>Skipped</i>".to_owned(),
        Outcome::AnsweredElsewhere => "<i>Answered on the computer</i>".to_owned(),
        Outcome::Gone => "<i>No longer waiting</i>".to_owned(),
        Outcome::Changed => "<i>Changed on the computer. Look at it there.</i>".to_owned(),
        Outcome::Failed => {
            "<i>Didn’t reach the session. Look at it on the computer.</i>".to_owned()
        }
    }
}

/// How a turn ended, for its message.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum End {
    Finished,
    Error,
    Limit,
}

/// The end of a session's last turn, as the session sounds tell it
/// (`terminalSound` in sessions/waitingSound.ts): its kind and when.
pub fn terminal(session: &Session) -> Option<(End, Time)> {
    if session.phase.is_working() || session.phase.is_waiting() {
        return None;
    }
    let began = session.turn_started.unwrap_or(f64::NEG_INFINITY);
    if session.phase == SessionPhase::Limited
        && let Some(stop) = session.limit_stop.as_ref().filter(|s| s.at >= began)
    {
        return Some((End::Limit, stop.at));
    }
    if let (Some(failed), Some(ended)) = (session.failed_at, session.turn_ended_at)
        && failed >= began
        && failed <= ended
    {
        return Some((End::Error, failed));
    }
    if session.turn_completed
        && let Some(ended) = session.turn_ended_at.filter(|e| *e >= began)
    {
        return Some((End::Finished, ended));
    }
    None
}

/// A session finished its turn, stopped on an error or hit a usage limit.
pub fn ended(end: End, session: &Session, name: &str, hide_code: bool) -> Message {
    let what = match end {
        End::Error => "Stopped on an error.",
        End::Limit => "Stopped at its usage limit.",
        End::Finished => "Finished.",
    };
    let mut parts = vec![header(session, name), what.to_owned()];
    if !hide_code
        && end == End::Finished
        && let Some(last) = session.turn_text().map(str::trim).filter(|t| !t.is_empty())
    {
        let (text, left) = clip(last, PROSE_LIMIT);
        parts.push(format!(
            "<blockquote>{}{}</blockquote>",
            markdown(&text),
            if left > 0 { "…" } else { "" }
        ));
    }
    parts.push("<i>Reply to this message to send it your next prompt.</i>".into());
    Message {
        text: parts.join("\n\n"),
        buttons: Vec::new(),
    }
}

/// The session Openbar continued after its limit reset, once per reply
/// (#511): the key it is told under, and whether it went late.
pub fn continued_of(session: &Session) -> Option<(String, bool)> {
    use crate::sessions::limit_resume::ResumeState;
    let resume = session.auto_continue.as_ref()?;
    let sent = resume
        .sent_at
        .filter(|_| resume.state == ResumeState::Continued)?;
    Some((format!("{}\u{2}{sent}", session.id), resume.late))
}

/// What the phone is told when Openbar continued a session (#511).
pub fn continued_summary(late: bool) -> &'static str {
    if late {
        "Continued after the limit, late: the computer was asleep at the reset."
    } else {
        "Continued after the limit."
    }
}

/// Openbar continued the session after its limit reset (#511).
pub fn continued(session: &Session, name: &str, late: bool) -> Message {
    Message {
        text: [header(session, name), continued_summary(late).to_owned()].join("\n\n"),
        buttons: Vec::new(),
    }
}

/// The agent's own words as they go to the phone: its Markdown as
/// Telegram's, cut to `WORDS_LIMIT` with an ellipsis.
pub fn agent_words(text: &str) -> String {
    use unicode_segmentation::UnicodeSegmentation;
    // Cut between whole characters as people see them, so no emoji is left
    // half (a family without its last member, a flag of one letter).
    let text = text.trim();
    let mut used = 0;
    let mut end = 0;
    for (index, grapheme) in text.grapheme_indices(true) {
        let size = utf16_len(grapheme);
        if used + size > WORDS_LIMIT {
            break;
        }
        used += size;
        end = index + grapheme.len();
    }
    markdown(&text[..end]) + if end < text.len() { "…" } else { "" }
}

/// The agent's words longest sent at once, in UTF-16 units.
pub const WORDS_LIMIT: usize = 3500;

/// The end of a turn in its session's own thread: the agent's final reply
/// (`last`), or a word for how it ended. None of its words with Don't send code on.
pub fn chat_ended(end: End, last: Option<&str>, hide_code: bool) -> String {
    // Words that come to nothing (a lone code fence) are none.
    let words = last
        .filter(|_| !hide_code)
        .map(agent_words)
        .filter(|w| !w.trim().is_empty());
    match (end, words) {
        (End::Finished, Some(words)) => words,
        (End::Finished, None) => "Done.".into(),
        (End::Error, Some(words)) => format!("Stopped on an error.\n\n{words}"),
        (End::Error, None) => "Stopped on an error.".into(),
        (End::Limit, _) => "Stopped at its usage limit.".into(),
    }
}

/// The longest a step's tool name runs, in UTF-16 units.
pub const STEP_NAME_LIMIT: usize = 40;
/// The longest what a step works on runs, in UTF-16 units.
pub const STEP_LIMIT: usize = 120;

/// One step on the way in a session's own thread: marked as the island
/// marks its tools (◌ running, ✓ done, ✗ failed), the tool, and what it
/// works on (with Show previews on), all on one line.
pub fn step(name: &str, summary: Option<&str>, running: bool, failed: bool) -> String {
    let mark = if running {
        "◌"
    } else if failed {
        "✗"
    } else {
        "✓"
    };
    let name = escape(&clipped(&one_line(name), STEP_NAME_LIMIT));
    match summary.map(one_line).filter(|s| !s.is_empty()) {
        Some(summary) => format!(
            "{mark} {name} <code>{}</code>",
            escape(&clipped(&summary, STEP_LIMIT))
        ),
        None => format!("{mark} {name}"),
    }
}

/// The text on one line: each run of white space, line breaks too, one space.
fn one_line(text: &str) -> String {
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// The figure's caption: who the session is; outside its own thread, how to
/// write to it. Within Telegram's limit: a long name stays out, and with a
/// long project the rest alone.
pub fn figure_caption(session: &Session, name: &str, thread: bool) -> String {
    let tip = if thread {
        ""
    } else {
        "\n\n<i>Reply to its messages to write to it.</i>"
    };
    let name = clip(name, 300).0;
    [header(session, &name), header(session, &session.project)]
        .into_iter()
        .map(|header| header + tip)
        .find(|caption| utf16_len(caption) <= CAPTION_LIMIT)
        .unwrap_or_else(|| tip.trim_start().to_owned())
}

/// Telegram's longest caption, in UTF-16 units.
pub const CAPTION_LIMIT: usize = 1024;

pub fn linked(computer: &str) -> String {
    format!("<b>Connected to {}.</b>\n\n{HELP}", escape(computer))
}

/// What the bot does, for /help and right after linking.
pub const HELP: &str = "While you’re away from the computer, your sessions write to you here, and ask when they need you. Tap a button to answer.\n\nTo write to a session, write in its thread, or reply to one of its messages. A photo or a voice note you send goes to the session too.\n/sessions lists what’s running.\n/new starts a session in a folder you used before.\n/stop stops a session’s turn, in its thread.\n/model picks a session’s model and effort, in its thread or replying to it.\n/diff shows a session’s uncommitted changes, in its thread or replying to it.\n/mode switches a session between Default, Accept edits and Plan, in its thread or replying to it.\n/compact compacts a session’s conversation, in its thread or replying to it.\n/usage shows your plan limits.\n/resume brings back a session that ended.\n/screen sends a screenshot of the computer’s screen.";

/// The test message from Settings, with buttons that answer nothing.
pub const TEST: &str = "<b>Test from Openbar.</b>\n\nThis is how a request looks. The buttons below answer nothing; requests from your sessions come here while you’re away from the computer.";

pub fn test_buttons() -> Vec<Vec<Button>> {
    vec![vec![
        button("Deny", Action::Test(false)),
        button("Allow", Action::Test(true)),
    ]]
}

pub fn test_answered(allow: bool) -> &'static str {
    if allow {
        "Test: Allow works."
    } else {
        "Test: Deny works."
    }
}

/// The commands Telegram lists under the message field.
pub fn commands() -> Value {
    json!([
        {"command": "sessions", "description": "What each session is doing"},
        {"command": "new", "description": "Start a session"},
        {"command": "stop", "description": "Stop the session's turn (in its thread)"},
        {"command": "model", "description": "The session's model and effort (in its thread)"},
        {"command": "diff", "description": "The session's uncommitted changes (in its thread)"},
        {"command": "mode", "description": "The session's mode: default, accept edits, plan (in its thread)"},
        {"command": "compact", "description": "Compact the session's conversation (in its thread)"},
        {"command": "usage", "description": "Your plan limits"},
        {"command": "resume", "description": "Bring back a session that ended"},
        {"command": "screen", "description": "A screenshot of the computer's screen"},
        {"command": "help", "description": "What this bot can do"},
    ])
}

pub const WRONG_CODE: &str = "That code doesn’t match. Check the code Openbar shows in Settings.";
pub const EARLIER_RUN: &str =
    "This button is from before Openbar restarted. Look at the request on the computer.";
pub const SETTLED: &str = "Already settled.";
/// A reply to a message about no session Openbar knows: a question of its
/// own that is over (a prompt it no longer waits for), or one from an earlier run.
pub const UNKNOWN_REPLY: &str = "Openbar can’t tell which session that message is about. Write in a session’s thread, reply to one of its messages, or send /new to start one.";
pub const NO_SESSION: &str = "No session can take a reply right now.";

pub fn writing(name: &str) -> String {
    format!(
        "Writing to <b>{}</b>. Send your message; the next ones go there too until you pick another session.",
        escape(name)
    )
}

pub const WHICH_ONE: &str = "Which session is this for?";
pub const CANT_WRITE: &str = "That session can’t take a message right now.";

pub fn stopped(name: &str) -> String {
    format!("Stopped {}’s turn.", escape(name))
}

/// Why Stop didn't stop it, as the island's Stop says why: "waiting",
/// "idle", or anything else for a session it can't reach.
pub fn stop_refused(refusal: &str, name: &str) -> String {
    match refusal {
        "waiting" => format!(
            "{} is waiting on a request. Answer that instead.",
            escape(name)
        ),
        "idle" => format!("{} isn’t working on anything.", escape(name)),
        _ => format!(
            "Openbar can’t stop {} from here. Look at it on the computer.",
            escape(name)
        ),
    }
}

/// /sessions: every session with what it does.
pub fn session_list(sessions: &[(&Session, String)], computer: &str, hide_code: bool) -> String {
    if sessions.is_empty() {
        return format!("No sessions are running on {}.", escape(computer));
    }
    let mut lines = vec![format!("<b>Sessions on {}</b>", escape(computer))];
    for (index, (session, name)) in sessions.iter().enumerate() {
        let mut line = format!(
            "{}. <b>{}</b> · {} — {}",
            index + 1,
            escape(agent_name(session.provider)),
            escape(name),
            phase_name(session.phase)
        );
        if !hide_code && let Some(doing) = doing(session, name) {
            line.push_str(&format!(" · {}", escape(&clipped(&doing, 120))));
        }
        lines.push(line);
    }
    lines.join("\n")
}

pub const NEW_WHERE: &str = "Start a session in which folder?";
pub const NEW_NO_FOLDERS: &str = "There are no folders to start in yet. Start a session on the computer once, and its folder shows up here.";
pub const NEW_NO_AGENTS: &str = "No agent Openbar can start is installed on this computer.";

pub fn new_which(folder: &str) -> String {
    format!("Which agent, in <b>{}</b>?", escape(folder))
}

pub fn new_prompt(agent: &str, folder: &str) -> String {
    format!(
        "Send the prompt for <b>{}</b> in <b>{}</b>.",
        escape(agent),
        escape(folder)
    )
}

pub fn new_started(agent: &str, folder: &str) -> String {
    format!(
        "Started <b>{}</b> in <b>{}</b>. Its card shows up here once it’s running.",
        escape(agent),
        escape(folder)
    )
}

pub fn new_failed(problem: &str) -> String {
    format!("Couldn’t start it: {}", escape(problem))
}

/// New session's and /model's steps (#497): the model, then the effort.
pub fn which_model(name: &str) -> String {
    format!("Which model for <b>{}</b>?", escape(name))
}

pub fn which_effort(model: &str) -> String {
    format!("Which effort for <b>{}</b>?", escape(model))
}

/// /model outside a session's thread.
pub const MODEL_WHERE: &str =
    "Write /model in a session’s thread, or reply to one of its messages with it.";
pub const MODELS_NONE: &str = "Openbar couldn’t find the models this agent takes.";

pub fn model_cant(name: &str) -> String {
    format!(
        "The model of {} can’t be changed from the phone.",
        escape(name)
    )
}

/// Why a session's model didn't change: Claude Code takes it between turns.
pub fn model_refused(refusal: &str, name: &str) -> String {
    match refusal {
        "working" => format!(
            "{} is working. Change its model once its turn ends.",
            escape(name)
        ),
        other => reply_failed(other, name),
    }
}

pub fn model_unchanged(name: &str) -> String {
    format!("{} didn’t switch. Check it on the computer.", escape(name))
}

pub fn model_only(name: &str, model: &str) -> String {
    format!(
        "{} goes on with <b>{}</b>, but its effort didn’t change. Check it on the computer.",
        escape(name),
        escape(model)
    )
}

/// The name Claude Code gives a model when it switches to it: the listed
/// name, or what the agent's default is.
pub fn model_name(model: &NewSessionModel) -> Option<String> {
    match &model.id {
        Some(_) => Some(model.name.clone()),
        None => model.detail.clone(),
    }
}

/// The model and effort steps of New session and /model on the phone
/// (#497). Each step's buttons carry its number, so a tap on an older
/// message (another agent's list, an earlier /new) answers nothing rather
/// than pick from the list shown now. As `PhonePickSteps` on the Mac.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct PickSteps {
    pub step: u64,
    pub models: Vec<NewSessionModel>,
    pub model: Option<NewSessionModel>,
    pub efforts: Vec<String>,
    pub effort: Option<String>,
}

impl PickSteps {
    /// Every button shown so far stops answering.
    pub fn reset(&mut self) {
        self.step += 1;
        self.models.clear();
        self.model = None;
        self.efforts.clear();
        self.effort = None;
    }

    /// Offers these models as a new step; its number goes on their buttons.
    pub fn offer(&mut self, models: Vec<NewSessionModel>) -> u64 {
        self.reset();
        self.models = models;
        self.step
    }

    /// The model a tap on the latest model step picks; None for any other.
    pub fn pick_model(&mut self, index: usize, step: u64) -> Option<NewSessionModel> {
        if step != self.step || self.model.is_some() {
            return None;
        }
        self.model = Some(self.models.get(index)?.clone());
        self.model.clone()
    }

    /// Offers the picked model's efforts (their ids) as a new step.
    pub fn offer_efforts(&mut self, ids: Vec<String>) -> u64 {
        self.step += 1;
        self.efforts = ids;
        self.step
    }

    /// Whether a tap on the latest effort step picks this effort.
    pub fn pick_effort(&mut self, id: &str, step: u64) -> bool {
        if step != self.step
            || self.model.is_none()
            || self.effort.is_some()
            || !self.efforts.iter().any(|e| e == id)
        {
            return false;
        }
        self.effort = Some(id.to_owned());
        true
    }
}

pub fn model_set(name: &str, choice: &str) -> String {
    format!(
        "{} goes on with <b>{}</b> from its next turn.",
        escape(name),
        escape(choice)
    )
}

/// The mark on the model or effort picked last.
const PICKED: &str = "✓ ";

/// A model as its button names it: the agent's default says what it is.
pub fn model_title(model: &NewSessionModel) -> String {
    match (&model.id, &model.detail) {
        (Some(_), _) => model.name.clone(),
        (None, Some(detail)) => format!("Default ({detail})"),
        (None, None) => "Default".into(),
    }
}

/// The models New session and /model offer (#497): each one's place in
/// `models` with its button's title, `last` (a model's key, "" the default)
/// first and marked. Without `with_default` the agent's default isn't
/// offered. As `PhonePicks.models` on the Mac (phone_cases.json "picks").
pub fn model_picks(
    models: &[NewSessionModel],
    last: Option<&str>,
    with_default: bool,
) -> Vec<(usize, String)> {
    let key = |m: &NewSessionModel| m.id.clone().unwrap_or_default();
    let mut shown: Vec<usize> = (0..models.len())
        .filter(|&i| with_default || models[i].id.is_some())
        .collect();
    if let Some(last) = last
        && let Some(at) = shown.iter().position(|&i| key(&models[i]) == last)
    {
        let picked = shown.remove(at);
        shown.insert(0, picked);
    }
    shown
        .into_iter()
        .map(|i| {
            let mark = if last == Some(key(&models[i]).as_str()) {
                PICKED
            } else {
                ""
            };
            (i, format!("{mark}{}", model_title(&models[i])))
        })
        .collect()
}

/// A model's efforts with their buttons' titles: its own ("", unless left
/// out) and then its levels, `last` first and marked.
pub fn effort_picks(
    model: &NewSessionModel,
    last: Option<&str>,
    with_default: bool,
) -> Vec<(String, String)> {
    let mut shown: Vec<(String, String)> = Vec::new();
    if with_default {
        let own = model
            .default_effort
            .as_deref()
            .and_then(|level| model.efforts.iter().find(|e| e.id == level));
        let title = own.map_or_else(|| "Default".to_owned(), |e| format!("Default ({})", e.name));
        shown.push((String::new(), title));
    }
    shown.extend(model.efforts.iter().map(|e| (e.id.clone(), e.name.clone())));
    if let Some(last) = last
        && let Some(at) = shown.iter().position(|(id, _)| id == last)
    {
        let (id, title) = shown.remove(at);
        shown.insert(0, (id, format!("{PICKED}{title}")));
    }
    shown
}

/// What was picked, as the phone tells it: "Opus 5.5 · High".
pub fn pick_summary(model: &NewSessionModel, effort: Option<&str>) -> String {
    let level = effort.and_then(|id| model.efforts.iter().find(|e| e.id == id));
    match level {
        Some(level) => format!("{} · {}", model_title(model), level.name),
        None => model_title(model),
    }
}

/// The listed model a session runs, for its mark on /model: the id it
/// reports, or the name that id reads as.
pub fn current_model(
    models: &[NewSessionModel],
    running: Option<&str>,
    named: Option<&str>,
) -> Option<String> {
    let running = running.filter(|r| !r.is_empty())?;
    models
        .iter()
        .find(|m| {
            m.id.as_deref()
                .is_some_and(|id| id == running || named == Some(m.name.as_str()))
        })
        .and_then(|m| m.id.clone())
}

/// What a code New session's start gives back means, as the island words
/// it (`problemText` in sessions/format.ts); the agent's own words pass as
/// they are.
pub fn start_problem(code: &str) -> String {
    const WORKTREE: &str = "Couldn’t make a worktree";
    match code {
        "unavailable" => "Claude Code couldn’t do that".into(),
        "needsPrompt" => "In the background, a session needs a first prompt.".into(),
        "codexNotStarted" => "Codex’s background server didn’t start. Try Terminal.".into(),
        "notTrusted" => {
            "Claude Code doesn’t trust this folder yet. Start it in a terminal once and say yes."
                .into()
        }
        "worktreeFailed" => WORKTREE.into(),
        other => match other.strip_prefix("worktreeFailed: ") {
            Some(said) => format!("{WORKTREE}: {said}"),
            None => other.to_owned(),
        },
    }
}
pub const PICK_THE_REST: &str = "Saved. Pick answers for the other questions, then tap Send.";
/// Written in a session's thread while it waits to be allowed something.
pub const ANSWER_ABOVE: &str = "Answer the request above first.";
/// /stop outside a session's thread.
pub const STOP_WHERE: &str = "Write /stop in a session’s thread.";

pub fn sent_to(name: &str) -> String {
    format!("Sent to {}.", escape(name))
}

/// A reply that went with pictures from the phone (`count` of them).
pub fn sent_with_pictures(name: &str, count: usize) -> String {
    if count == 1 {
        format!("Sent to {} with a picture.", escape(name))
    } else {
        format!("Sent to {} with {count} pictures.", escape(name))
    }
}

/// A file from the phone that isn't a picture a session can take.
pub const NOT_PICTURE: &str =
    "Only photos and voice notes reach a session from here. That file stayed in Telegram.";
/// Some of the pictures sent together didn't come; the others go.
pub const PICTURES_MISSING: &str = "Couldn’t get all of those pictures. The rest are on their way.";
pub const PICTURE_FAILED: &str = "Couldn’t get that picture from Telegram.";
/// A voice note becomes words on this computer (src/phone/voice.rs), up to
/// five minutes of it.
pub const VOICE_TOO_LONG: &str =
    "Voice notes up to 5 minutes reach a session. Send a shorter one, or type it.";
/// It couldn't be fetched, isn't Ogg/Opus or wouldn't decode.
pub const VOICE_UNREADABLE: &str = "Couldn’t read that voice note.";
pub const VOICE_EMPTY: &str = "Couldn’t make out any words.";
pub const VOICE_FAILED: &str = "Couldn’t turn that voice note into words.";
/// Voice replies' speech model, which Settings downloads when asked.
pub const VOICE_NO_MODEL: &str = "Voice notes need the speech model: turn on Voice replies in Settings on the computer and download it.";

/// A voice note's words, as the answer to it: what went to the session.
pub fn voice_echo(words: &str, cut: bool) -> String {
    let line = format!(
        "<i>{}</i>",
        escape(&clipped(&super::voice::joined(&[words]), VOICE_ECHO_LIMIT))
    );
    if cut {
        format!("{line}\n{VOICE_CUT}")
    } else {
        line
    }
}

/// The most of a voice note's words its answer shows: one short line.
pub const VOICE_ECHO_LIMIT: usize = 300;
/// Under a voice note's words when only the first 4000 characters went.
pub const VOICE_CUT: &str = "Only the first 4,000 characters went to the session.";
pub const SCREEN_OFF: &str = "Screenshots from the phone are off. Turn on Screenshots on request in Settings on the computer.";
/// A screen can show code: with Don't send code on, none leaves.
pub const SCREEN_HIDDEN: &str = "Screenshots from the phone are off while Don’t send code is on.";
pub const SCREEN_FAILED: &str = "Couldn’t take a screenshot.";
/// On Wayland only a tool can take the picture, and none is installed.
pub const SCREEN_NO_TOOL: &str =
    "Couldn’t take a screenshot. On Wayland Openbar needs grim or Spectacle.";

/// The caption of a screenshot /screen asked for; `minute` is the time it
/// was taken, in minutes since midnight.
pub fn screen_caption(computer: &str, minute: u32) -> String {
    format!(
        "Screen of <b>{}</b> · {:02}:{:02}",
        escape(computer),
        minute / 60 % 24,
        minute % 60
    )
}

pub fn reply_failed(refusal: &str, name: &str) -> String {
    match refusal {
        "waiting" => format!(
            "{} is waiting on a request. Answer that first.",
            escape(name)
        ),
        // The words went in, the Return didn't: a dialog opened meanwhile (#497).
        "asked" => format!(
            "{} started asking something before your words were sent. Answer that first; they may still be typed in its prompt.",
            escape(name)
        ),
        // The words went in, the Return pressed after them failed (#497).
        "notReturned" => format!(
            "Couldn’t press Return for {}. Your words may be typed in its prompt; look at it on the computer.",
            escape(name)
        ),
        "wslTabNotFound" => format!(
            "Couldn’t find the terminal tab of {}. Look at it on the computer; in tmux, replies always reach it.",
            escape(name)
        ),
        _ => format!(
            "Couldn’t reach {}. Look at it on the computer.",
            escape(name)
        ),
    }
}

/// Whether a reply typed into the session could reach it now (`canReply`
/// in sessions/voice.ts).
pub fn can_reply(session: &Session) -> bool {
    session.accepts_replies
        && !session.phase.is_waiting()
        && session.waiting_for.is_none()
        && !session.background.as_ref().is_some_and(|b| b.ended)
}

/// Where a typed message goes: the session whose message it replies to,
/// else the only session that can take a reply.
pub fn reply_target(replying_to: Option<&str>, sessions: &[Session]) -> Option<String> {
    if let Some(id) = replying_to {
        return sessions.iter().any(|s| s.id == id).then(|| id.to_owned());
    }
    let open: Vec<&Session> = sessions
        .iter()
        .filter(|s| s.id != crate::sessions::sample::ID && can_reply(s))
        .collect();
    (open.len() == 1).then(|| open[0].id.clone())
}

// MARK: Threads and pictures

/// Telegram's longest topic name, in UTF-16 units.
pub const TOPIC_NAME_LIMIT: usize = 128;
/// The colors Telegram allows for a topic's icon.
pub const TOPIC_COLORS: [u32; 6] = [7322096, 16766590, 13338331, 9367192, 16749490, 16478047];

/// A session's thread name: its project, and its own name when it has
/// another one.
pub fn topic_name(project: &str, name: &str) -> String {
    let name = name.trim();
    let full = if name.is_empty() || name == project {
        project.to_owned()
    } else {
        format!("{project} · {name}")
    };
    clip(&full, TOPIC_NAME_LIMIT).0
}

/// A session's thread color, the same on every computer for the same session.
pub fn topic_color(session: &str) -> u32 {
    let sum: usize = session.bytes().map(usize::from).sum();
    TOPIC_COLORS[sum % TOPIC_COLORS.len()]
}

/// The pictures one message about a turn carries at most.
pub const IMAGE_LIMIT: usize = 4;
const IMAGE_EXTENSIONS: [&str; 5] = [".png", ".jpg", ".jpeg", ".gif", ".webp"];

/// The pictures an agent's words point at: file paths ending in an image
/// extension, resolved against the session's folder, each once, at most
/// four. What is between backticks is one piece, spaces and all, and so is
/// a Markdown image's address (`![alt](path)`, `![alt](<path>)`) and a
/// picture's path in angle brackets. A `file://` address counts as the file
/// it names; any other address (http, https…) is no file here.
/// Kept in step with PhoneImages.paths (phone_cases.json "images").
pub fn image_paths(text: &str, cwd: &str, home: &str) -> Vec<String> {
    let chars: Vec<char> = text.chars().collect();
    let mut pieces = Vec::new();
    let mut rest = String::new();
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if c == '`' {
            match chars[i + 1..].iter().position(|&c| c == '`') {
                Some(at) => {
                    let inside: String = chars[i + 1..i + 1 + at].iter().collect();
                    pieces.push(inside.trim().to_owned());
                    rest.push(' ');
                    i += at + 2;
                }
                // An unpaired backtick: what follows it is ordinary text.
                None => {
                    rest.push(' ');
                    i += 1;
                }
            }
            continue;
        }
        if c == '!'
            && let Some((address, next)) = markdown_image(&chars, i)
        {
            // The address alone: the alt text describes the picture.
            pieces.push(address);
            rest.push(' ');
            i = next;
            continue;
        }
        if c == '<'
            && let Some(at) = bracketed(&chars, i)
        {
            let inside: String = chars[i + 1..at].iter().collect();
            let inside = inside.trim();
            if is_image(inside) && !inside.contains('"') {
                pieces.push(inside.to_owned());
                rest.push(' ');
                i = at + 1;
                continue;
            }
        }
        rest.push(c);
        i += 1;
    }
    pieces.extend(
        rest.split(|c: char| c.is_whitespace() || "`\"'()[]<>".contains(c))
            .map(str::to_owned),
    );
    let mut found: Vec<String> = Vec::new();
    for piece in &pieces {
        let piece = piece.trim_end_matches(['.', ',', ';', ':', '!', '?']);
        let file;
        let piece = if piece
            .get(..5)
            .is_some_and(|scheme| scheme.eq_ignore_ascii_case("file:"))
        {
            match file_url_path(piece) {
                Some(path) => {
                    file = path;
                    file.as_str()
                }
                None => continue,
            }
        } else {
            piece
        };
        if piece.is_empty() || piece.contains("://") || !is_image(piece) {
            continue;
        }
        let path = resolve_path(piece, cwd, home);
        if !found.contains(&path) {
            found.push(path);
        }
        if found.len() == IMAGE_LIMIT {
            break;
        }
    }
    found
}

/// Whether a path ends in a picture's extension.
fn is_image(path: &str) -> bool {
    let lower = path.to_lowercase();
    IMAGE_EXTENSIONS.iter().any(|e| lower.ends_with(e))
}

/// The closing `>` of the angle bracket at `open`, on the same line, with
/// no other `<` before it.
fn bracketed(chars: &[char], open: usize) -> Option<usize> {
    let at = chars[open + 1..]
        .iter()
        .position(|&c| matches!(c, '>' | '<' | '\n' | '\r'))?;
    (chars[open + 1 + at] == '>').then_some(open + 1 + at)
}

/// A Markdown image starting at `bang` (`![alt](address)`, the address
/// maybe in angle brackets, maybe followed by a title), on one line: its
/// address, and where the text after it starts.
fn markdown_image(chars: &[char], bang: usize) -> Option<(String, usize)> {
    if chars.get(bang + 1) != Some(&'[') {
        return None;
    }
    let close = bang
        + 2
        + chars[bang + 2..]
            .iter()
            .position(|&c| matches!(c, ']' | '\n' | '\r'))?;
    if chars[close] != ']' || chars.get(close + 1) != Some(&'(') {
        return None;
    }
    let start = close + 2;
    let (address, after) = if chars.get(start) == Some(&'<') {
        let end = bracketed(chars, start)?;
        (chars[start + 1..end].iter().collect::<String>(), end + 1)
    } else {
        let end = start
            + chars[start..]
                .iter()
                .position(|&c| c == ')' || c.is_whitespace())
                .unwrap_or(chars.len() - start);
        (chars[start..end].iter().collect::<String>(), end)
    };
    // A title may follow the address; the image ends at its `)`.
    let end = after
        + chars[after..]
            .iter()
            .position(|&c| matches!(c, ')' | '\n' | '\r'))?;
    (chars[end] == ')').then(|| (address.trim().to_owned(), end + 1))
}

/// The file a `file://` address names on this computer: `file:///…` or
/// `file://localhost/…`, its `%xx` escapes decoded, a Windows drive's
/// (`file:///C:/x`) as `C:\x`. None for a file on another computer or an
/// address that doesn't decode.
pub(super) fn file_url_path(url: &str) -> Option<String> {
    let rest = url.get(5..)?.strip_prefix("//")?;
    let slash = rest.find('/')?;
    let host = &rest[..slash];
    if !host.is_empty() && !host.eq_ignore_ascii_case("localhost") {
        return None;
    }
    let path = percent_decoded(&rest[slash..])?;
    let bytes = path.as_bytes();
    let drive = bytes.len() >= 3
        && bytes[1].is_ascii_alphabetic()
        && bytes[2] == b':'
        && bytes.get(3).is_none_or(|&b| b == b'/');
    Some(if drive {
        path[1..].replace('/', "\\")
    } else {
        path
    })
}

/// `%xx` escapes as the bytes they stand for; a `%` without two hex digits
/// after it stays as it is. None when the bytes aren't UTF-8.
fn percent_decoded(text: &str) -> Option<String> {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        let hex = |b: u8| (b as char).to_digit(16);
        if bytes[i] == b'%'
            && let (Some(high), Some(low)) = (
                bytes.get(i + 1).and_then(|&b| hex(b)),
                bytes.get(i + 2).and_then(|&b| hex(b)),
            )
        {
            out.push((high * 16 + low) as u8);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

/// A path as written, from the home folder, or from the session's folder.
/// A Windows path (`C:\…`, `\\server\…`) is whole already.
fn resolve_path(piece: &str, cwd: &str, home: &str) -> String {
    let drive = piece.as_bytes().get(1) == Some(&b':')
        && matches!(piece.as_bytes().get(2), Some(b'\\' | b'/'));
    if piece.starts_with('/') || piece.starts_with("\\\\") || drive {
        return piece.to_owned();
    }
    if let Some(rest) = piece.strip_prefix("~/").or(piece.strip_prefix("~\\")) {
        return format!("{home}/{rest}");
    }
    let rest = piece
        .strip_prefix("./")
        .or(piece.strip_prefix(".\\"))
        .unwrap_or(piece);
    format!("{cwd}/{rest}")
}

// MARK: Cards

/// How a session's card ends: its last line. A card is the one message a
/// session keeps in the chat a turn while the person is away, edited as
/// the session goes on, saying what the island's row says.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Footer {
    /// Kept up to date; the time of the last change.
    Live(Time),
    /// The person came back to the computer, so it stopped changing.
    Paused(Time),
    /// The turn ended and no message about the end went out instead.
    Ended(Time),
    /// The session is gone.
    Closed(Time),
}

impl Footer {
    /// The same kind of footer at another time.
    pub fn at(self, at: Time) -> Footer {
        match self {
            Footer::Live(_) => Footer::Live(at),
            Footer::Paused(_) => Footer::Paused(at),
            Footer::Ended(_) => Footer::Ended(at),
            Footer::Closed(_) => Footer::Closed(at),
        }
    }
}

/// The longest the card quotes of what the session last said.
pub const QUOTE_LIMIT: usize = 600;
/// The longest the line of what it does now runs.
pub const DOING_LIMIT: usize = 300;

/// The phase in words, as the island says it in English.
pub fn phase_name(phase: SessionPhase) -> &'static str {
    match phase {
        SessionPhase::Generating => "Working",
        SessionPhase::RunningTool => "Running",
        SessionPhase::WaitingPermission => "Needs permission",
        SessionPhase::WaitingInput => "Needs you",
        SessionPhase::Background => "In background",
        SessionPhase::Limited => "Limit reached",
        SessionPhase::Finished => "Done",
        SessionPhase::Idle => "Idle",
    }
}

/// What it does now, after its phase, as the island's row has it; the
/// title only where the session isn't already called by it.
pub fn doing(session: &Session, name: &str) -> Option<String> {
    let title = session.title.clone().filter(|t| t != name);
    let ask = session.permission.as_ref();
    let parts: Vec<Option<String>> = match session.phase {
        SessionPhase::RunningTool => {
            vec![
                session
                    .current_tool
                    .as_ref()
                    .map(|tool| match &tool.summary {
                        Some(summary) => format!("{}: {summary}", tool.name),
                        None => tool.name.clone(),
                    }),
            ]
        }
        SessionPhase::WaitingPermission => vec![
            ask.map(|a| a.tool.clone())
                .or_else(|| session.current_tool.as_ref().map(|t| t.name.clone())),
            ask.map(|a| {
                if a.fits_on_a_line() {
                    a.detail.clone()
                } else {
                    a.summary.clone().unwrap_or_default()
                }
            }),
        ],
        SessionPhase::WaitingInput => vec![if ask.is_some_and(Permission::asks_questions) {
            ask.and_then(|a| a.summary.clone())
        } else {
            title
        }],
        SessionPhase::Generating | SessionPhase::Limited => vec![title],
        SessionPhase::Background => vec![session.background_label.clone().or(title)],
        SessionPhase::Finished | SessionPhase::Idle => vec![
            session.stopped_at.map(|_| "Stopped by you".to_owned()),
            title,
        ],
    };
    let line = parts
        .into_iter()
        .flatten()
        .map(|part| part.trim().to_owned())
        .filter(|part| !part.is_empty())
        .collect::<Vec<_>>()
        .join(" · ");
    (!line.is_empty()).then_some(line)
}

/// A time as the card says it; `minute_of` gives a moment's minutes since
/// midnight (local time, or UTC in tests).
pub fn clock(at: Time, minute_of: &dyn Fn(Time) -> u32) -> String {
    let minute = minute_of(at);
    format!("{:02}:{:02}", minute / 60, minute % 60)
}

pub fn footer(footer: Footer, minute_of: &dyn Fn(Time) -> u32) -> String {
    match footer {
        Footer::Live(at) => format!("Live · updated {}", clock(at, minute_of)),
        Footer::Paused(at) => format!(
            "Paused while you’re at the computer · {}",
            clock(at, minute_of)
        ),
        Footer::Ended(at) => format!("Turn ended · {}", clock(at, minute_of)),
        Footer::Closed(at) => format!("Session closed · {}", clock(at, minute_of)),
    }
}

/// The card's text and buttons.
pub fn card(
    session: &Session,
    name: &str,
    hide_code: bool,
    shown: Footer,
    minute_of: &dyn Fn(Time) -> u32,
) -> Message {
    let mut parts = vec![header(session, name)];
    let mut state = format!("<b>{}</b>", phase_name(session.phase));
    if session.phase.is_active() || session.phase.is_waiting() {
        let since = if session.phase.is_working() {
            session.turn_started.unwrap_or(session.phase_since)
        } else {
            session.phase_since
        };
        state.push_str(&format!(" · since {}", clock(since, minute_of)));
    }
    let mut lines = vec![state];
    if !hide_code && let Some(doing) = doing(session, name) {
        lines.push(escape(&clipped(&doing, DOING_LIMIT)));
    }
    if let Some(tasks) = session.tasks.as_ref().filter(|t| t.total > 0) {
        let mut line = format!("Tasks {}/{}", tasks.done, tasks.total);
        if !hide_code
            && let Some(current) = tasks
                .current
                .as_deref()
                .map(str::trim)
                .filter(|c| !c.is_empty())
        {
            line.push_str(&format!(" · {}", escape(&clipped(current, DOING_LIMIT))));
        }
        lines.push(line);
    }
    parts.push(lines.join("\n"));
    if !hide_code
        && let Some(last) = session
            .last_text
            .as_deref()
            .map(str::trim)
            .filter(|t| !t.is_empty())
    {
        parts.push(format!(
            "<blockquote>{}</blockquote>",
            markdown(&clipped(last, QUOTE_LIMIT))
        ));
    }
    parts.push(format!("<i>{}</i>", footer(shown, minute_of)));
    Message {
        text: parts.join("\n\n"),
        buttons: card_buttons(session, shown),
    }
}

/// Write while the card is up; Stop while a turn the island can stop runs.
pub fn card_buttons(session: &Session, shown: Footer) -> Vec<Vec<Button>> {
    if matches!(shown, Footer::Closed(_)) {
        return Vec::new();
    }
    let mut row = Vec::new();
    if session.accepts_replies {
        row.push(button("Write to this session", Action::Write));
    }
    if matches!(shown, Footer::Live(_)) && session.can_stop && session.phase.is_working() {
        row.push(button("Stop", Action::Stop));
    }
    if row.is_empty() {
        Vec::new()
    } else {
        vec![row]
    }
}

/// The text cut to a count of UTF-16 units, with an ellipsis where it was cut.
pub fn clipped(text: &str, limit: usize) -> String {
    let (shown, left) = clip(text, limit);
    if left == 0 {
        return shown;
    }
    format!("{}…", shown.trim_end())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn help_and_the_command_list_as_the_mac_has_them() {
        let cases: Value = serde_json::from_str(include_str!("phone_cases.json")).unwrap();
        let pinned = &cases["botCommands"];
        assert_eq!(HELP, pinned["help"].as_str().unwrap());
        assert_eq!(commands(), pinned["commands"]);
    }
    use crate::sessions::file_diff::Line;
    use crate::sessions::models::{QuestionOption, TaskProgress, ToolUse};
    use serde_json::json;

    fn cases() -> Value {
        serde_json::from_str(include_str!("phone_cases.json")).unwrap()
    }

    /// A model in phone_cases.json "picks": [id, name, detail, efforts,
    /// default effort], an effort [id, name].
    fn picked_model(row: &Value) -> NewSessionModel {
        NewSessionModel {
            id: row[0].as_str().map(str::to_owned),
            // The island words its default; the phone doesn't show the name.
            name: if row[0].is_null() {
                String::new()
            } else {
                row[1].as_str().unwrap_or_default().to_owned()
            },
            detail: row[2].as_str().map(str::to_owned),
            efforts: row[3]
                .as_array()
                .into_iter()
                .flatten()
                .map(|e| crate::sessions::background::NewSessionEffort {
                    id: e[0].as_str().unwrap().to_owned(),
                    name: e[1].as_str().unwrap().to_owned(),
                    detail: None,
                })
                .collect(),
            default_effort: row[4].as_str().map(str::to_owned),
        }
    }

    fn picked_list(cases: &Value, item: &Value) -> Vec<NewSessionModel> {
        cases["picks"]["lists"][item["list"].as_str().unwrap()]
            .as_array()
            .unwrap()
            .iter()
            .map(picked_model)
            .collect()
    }

    fn picked_one(cases: &Value, item: &Value) -> NewSessionModel {
        picked_list(cases, item)[item["model"].as_u64().unwrap() as usize].clone()
    }

    #[test]
    fn a_tap_on_an_older_step_picks_nothing() {
        let cases = cases();
        let claude = picked_list(&cases, &json!({"list": "claude"}));
        let codex = picked_list(&cases, &json!({"list": "codex"}));
        let mut steps = PickSteps::default();
        let first = steps.offer(claude);
        let second = steps.offer(codex);
        assert!(steps.pick_model(1, first).is_none(), "another agent's list");
        assert_eq!(
            steps.pick_model(1, second).and_then(|m| m.id).as_deref(),
            Some("gpt-5.5")
        );
        assert!(steps.pick_model(2, second).is_none(), "the same step twice");
        let efforts = steps.offer_efforts(vec!["low".into(), "high".into()]);
        assert!(!steps.pick_effort("low", second), "not the effort step");
        assert!(!steps.pick_effort("max", efforts), "not offered");
        assert!(steps.pick_effort("high", efforts));
        assert_eq!(steps.effort.as_deref(), Some("high"));
        assert!(!steps.pick_effort("low", efforts), "only once");
        steps.reset();
        assert!(steps.model.is_none() && !steps.pick_effort("high", efforts));
    }

    #[test]
    fn a_reply_that_didnt_go_says_why() {
        assert_eq!(
            reply_failed("waiting", "web"),
            "web is waiting on a request. Answer that first."
        );
        assert_eq!(
            reply_failed("asked", "a&b"),
            "a&amp;b started asking something before your words were sent. Answer that first; they may still be typed in its prompt."
        );
        assert_eq!(
            reply_failed("unreachable", "web"),
            "Couldn’t reach web. Look at it on the computer."
        );
        assert_eq!(
            reply_failed("notReturned", "web"),
            "Couldn’t press Return for web. Your words may be typed in its prompt; look at it on the computer."
        );
    }

    #[test]
    fn a_model_change_refused_says_why() {
        assert_eq!(
            model_refused("working", "a&b"),
            "a&amp;b is working. Change its model once its turn ends."
        );
        assert_eq!(
            model_refused("waiting", "web"),
            "web is waiting on a request. Answer that first."
        );
        assert_eq!(
            model_refused("unreachable", "web"),
            "Couldn’t reach web. Look at it on the computer."
        );
    }

    #[test]
    fn model_and_effort_picks_read_as_on_the_mac() {
        let cases = cases();
        let picks = &cases["picks"];
        assert!(!picks["models"].as_array().unwrap().is_empty());
        for item in picks["models"].as_array().unwrap() {
            let got = model_picks(
                &picked_list(&cases, item),
                item["last"].as_str(),
                item["withDefault"].as_bool().unwrap(),
            );
            let expected: Vec<(usize, String)> = item["expect"]
                .as_array()
                .unwrap()
                .iter()
                .map(|p| {
                    (
                        p[0].as_u64().unwrap() as usize,
                        p[1].as_str().unwrap().to_owned(),
                    )
                })
                .collect();
            assert_eq!(got, expected, "{}", item["name"]);
        }
        for item in picks["efforts"].as_array().unwrap() {
            let got = effort_picks(
                &picked_one(&cases, item),
                item["last"].as_str(),
                item["withDefault"].as_bool().unwrap(),
            );
            let expected: Vec<(String, String)> =
                serde_json::from_value(item["expect"].clone()).unwrap();
            assert_eq!(got, expected, "{}", item["name"]);
        }
        for item in picks["summaries"].as_array().unwrap() {
            assert_eq!(
                pick_summary(&picked_one(&cases, item), item["effort"].as_str()),
                item["expect"].as_str().unwrap(),
                "{item}"
            );
        }
        for item in picks["current"].as_array().unwrap() {
            assert_eq!(
                current_model(
                    &picked_list(&cases, item),
                    item["running"].as_str(),
                    item["named"].as_str()
                )
                .as_deref(),
                item["expect"].as_str(),
                "{item}"
            );
        }
    }

    fn session(json: &Value, asks: Vec<Permission>, last_text: Option<String>) -> Session {
        let mut s = crate::sessions::sample::waiting(1, "/w", 0.0);
        s.id = format!("s-{}", json["project"].as_str().unwrap_or("p"));
        s.provider = match json["provider"].as_str() {
            Some("codex") => Provider::Codex,
            _ => Provider::Claude,
        };
        s.project = json["project"].as_str().unwrap_or("p").to_owned();
        s.name = json["name"].as_str().unwrap_or("").to_owned();
        s.via = None;
        s.permission = asks.first().cloned();
        s.later_asks = asks.into_iter().skip(1).collect();
        s.last_text = last_text;
        s
    }

    fn permission(json: &Value) -> Permission {
        let text = json["detail"]
            .as_str()
            .unwrap_or("")
            .repeat(json["repeat"].as_u64().unwrap_or(1) as usize);
        let mut p = Permission::new(
            "r1",
            json["tool"].as_str().unwrap_or("Bash"),
            None,
            json["offersAlways"].as_bool().unwrap_or(false),
            0.0,
        );
        p.set_content(&text, true, Some(text.chars().count()));
        p.questions = json["questions"]
            .as_array()
            .map(|qs| {
                qs.iter()
                    .map(|q| Question {
                        question: q["question"].as_str().unwrap_or("").into(),
                        header: None,
                        options: q["options"]
                            .as_array()
                            .map(|os| {
                                os.iter()
                                    .map(|o| QuestionOption {
                                        label: o["label"].as_str().unwrap_or("").into(),
                                        description: o["description"].as_str().map(Into::into),
                                        preview: None,
                                    })
                                    .collect()
                            })
                            .unwrap_or_default(),
                        multi_select: q["multiSelect"].as_bool().unwrap_or(false),
                    })
                    .collect()
            })
            .unwrap_or_default();
        p.plan_modes = json["planModes"]
            .as_array()
            .map(|ms| {
                ms.iter()
                    .filter_map(|m| serde_json::from_value(m.clone()).ok())
                    .collect()
            })
            .unwrap_or_default();
        p.diffs = json["diffs"]
            .as_array()
            .map(|ds| {
                ds.iter()
                    .map(|d| FileDiff {
                        path: d["path"].as_str().unwrap_or("").into(),
                        change: match d["change"].as_str() {
                            Some("add") => Change::Add,
                            Some("delete") => Change::Delete,
                            Some("replace") => Change::Replace,
                            _ => Change::Update,
                        },
                        lines: d["lines"]
                            .as_array()
                            .map(|ls| {
                                ls.iter()
                                    .map(|l| Line {
                                        kind: match l[0].as_str() {
                                            Some("added") => LineKind::Added,
                                            Some("removed") => LineKind::Removed,
                                            Some("gap") => LineKind::Gap,
                                            _ => LineKind::Context,
                                        },
                                        text: l[1].as_str().unwrap_or("").into(),
                                        number: None,
                                        gap: None,
                                    })
                                    .collect()
                            })
                            .unwrap_or_default(),
                        ..Default::default()
                    })
                    .collect()
            })
            .unwrap_or_default();
        p
    }

    #[test]
    fn away_quiet_codes_and_callbacks_follow_the_shared_cases() {
        let cases = cases();
        for item in cases["away"].as_array().unwrap() {
            let settings = Settings {
                away_minutes: item["awayMinutes"].as_u64().unwrap() as u32,
                send_always: item["sendAlways"].as_bool().unwrap(),
                ..Default::default()
            };
            assert_eq!(
                sends(
                    &settings,
                    item["locked"].as_bool().unwrap(),
                    item["idle"].as_f64().unwrap()
                ),
                item["expect"].as_bool().unwrap(),
                "{item}"
            );
        }
        for item in cases["events"].as_array().unwrap() {
            let want: BTreeSet<Event> = item["expect"]
                .as_array()
                .unwrap()
                .iter()
                .map(|e| Event::from_name(e.as_str().unwrap()).unwrap())
                .collect();
            assert_eq!(Event::parse(item["text"].as_str().unwrap()), want, "{item}");
            assert_eq!(Event::parse(&Event::text(&want)), want, "round trip {item}");
            let list = json!(want.iter().map(|e| e.name()).collect::<Vec<_>>());
            assert_eq!(Event::from_list(Some(&list)), Some(want), "list {item}");
        }
        for item in cases["delivery"].as_array().unwrap() {
            let hours = Hours::from_prefs(&json!({"sessions": {
                "quietHours": item["hours"]["on"],
                "quietFrom": item["hours"]["from"],
                "quietTo": item["hours"]["to"],
                "quietDays": item["hours"]["days"],
                "quietAsksThrough": item["hours"]["asksThrough"],
                "quietFocus": item["hours"]["focus"],
            }}));
            let mut subject = session(&json!({"project": "web"}), Vec::new(), None);
            subject.quiet = match item["quiet"].as_str() {
                Some("mute") => Some(crate::sessions::quiet::Quiet {
                    mode: crate::sessions::quiet::Mode::Mute,
                    by_folder: true,
                }),
                Some("hide") => Some(crate::sessions::quiet::Quiet {
                    mode: crate::sessions::quiet::Mode::Hide,
                    by_folder: false,
                }),
                _ => None,
            };
            let at = chrono::DateTime::parse_from_rfc3339(item["at"].as_str().unwrap())
                .unwrap()
                .with_timezone(&chrono::Utc);
            use chrono::{Datelike, Timelike};
            let got = delivery(
                &subject,
                Event::from_name(item["event"].as_str().unwrap()).unwrap(),
                &hours,
                at.hour() * 60 + at.minute(),
                at.weekday().num_days_from_sunday(),
                item["focusOn"].as_bool(),
            );
            assert_eq!(
                got.name(),
                item["expect"].as_str().unwrap(),
                "{}",
                item["about"]
            );
        }
        for item in cases["codes"].as_array().unwrap() {
            assert_eq!(
                code_in(item["text"].as_str().unwrap()).as_deref(),
                item["expect"].as_str(),
                "{item}"
            );
        }
        for item in cases["callbacks"].as_array().unwrap() {
            let got = parse_callback(item["data"].as_str().unwrap());
            assert_eq!(
                got.as_ref().map(|g| g.0.as_str()),
                item["run"].as_str(),
                "{item}"
            );
            if let Some((_, number)) = got {
                assert_eq!(Some(number), item["number"].as_u64());
            }
        }
        let code = make_code();
        assert_eq!(code_in(&code), Some(code.clone()));
        assert_ne!(make_code(), make_code());
        let run = new_run();
        assert_eq!(
            parse_callback(&callback_data(&run, 42)),
            Some((run.clone(), 42))
        );
        assert!(callback_data(&run, 999_999).len() <= 64);
    }

    #[test]
    fn escaping_and_clipping_follow_the_shared_cases() {
        let cases = cases();
        for item in cases["escape"].as_array().unwrap() {
            assert_eq!(
                escape(item["text"].as_str().unwrap()),
                item["expect"].as_str().unwrap()
            );
        }
        for item in cases["markdown"].as_array().unwrap() {
            assert_eq!(
                markdown(item["text"].as_str().unwrap()),
                item["expect"].as_str().unwrap(),
                "{item}"
            );
        }
        for item in cases["clip"].as_array().unwrap() {
            let (shown, left) = clip(
                item["text"].as_str().unwrap(),
                item["limit"].as_u64().unwrap() as usize,
            );
            assert_eq!(shown, item["shown"].as_str().unwrap(), "{item}");
            assert_eq!(left as u64, item["left"].as_u64().unwrap(), "{item}");
        }
    }

    #[test]
    fn topics_and_pictures_follow_the_shared_cases() {
        let cases = cases();
        for item in cases["topics"]["names"].as_array().unwrap() {
            assert_eq!(
                topic_name(
                    item["project"].as_str().unwrap(),
                    item["name"].as_str().unwrap()
                ),
                item["expect"].as_str().unwrap(),
                "{item}"
            );
        }
        for item in cases["topics"]["colors"].as_array().unwrap() {
            assert_eq!(
                u64::from(topic_color(item["session"].as_str().unwrap())),
                item["expect"].as_u64().unwrap(),
                "{item}"
            );
        }
        for item in cases["images"].as_array().unwrap() {
            let expected: Vec<String> = serde_json::from_value(item["expect"].clone()).unwrap();
            assert_eq!(
                image_paths(
                    item["text"].as_str().unwrap(),
                    item["cwd"].as_str().unwrap(),
                    item["home"].as_str().unwrap()
                ),
                expected,
                "{item}"
            );
        }
    }

    #[test]
    fn windows_paths_and_unpaired_backticks() {
        assert_eq!(
            image_paths(
                r"Saved C:\Users\x\shot.png and \\nas\s\b.jpg, see .\c.gif",
                r"C:\p",
                r"C:\Users\x"
            ),
            [r"C:\Users\x\shot.png", r"\\nas\s\b.jpg", r"C:\p/c.gif"]
        );
        assert_eq!(
            image_paths("an `open a.png", "/p", "/h"),
            ["/p/a.png"],
            "what follows a lone backtick is plain text"
        );
        // Clipped in UTF-16 units, as Telegram counts, never inside a character.
        let name = topic_name("p", &"😀".repeat(100));
        assert_eq!(name.encode_utf16().count(), TOPIC_NAME_LIMIT);
        assert_eq!(name, format!("p · {}", "😀".repeat(62)));
    }

    #[test]
    fn messages_and_buttons_follow_the_shared_cases() {
        for item in cases()["messages"].as_array().unwrap() {
            let name = item["name"].as_str().unwrap();
            let p = permission(&item["ask"]);
            let s = session(&item["session"], vec![p.clone()], None);
            let mut picked = Picked::new();
            if let Some(map) = item["picked"].as_object() {
                for (key, value) in map {
                    picked.insert(
                        key.parse().unwrap(),
                        value
                            .as_array()
                            .unwrap()
                            .iter()
                            .map(|v| v.as_u64().unwrap() as usize)
                            .collect(),
                    );
                }
            }
            let message = ask(
                &p,
                &s,
                item["session"]["name"].as_str().unwrap_or(""),
                item["hideCode"].as_bool().unwrap_or(false),
                &picked,
            );
            if let Some(text) = item["text"].as_str() {
                assert_eq!(message.text, text, "{name}");
            }
            for part in item["contains"].as_array().into_iter().flatten() {
                assert!(
                    message.text.contains(part.as_str().unwrap()),
                    "{name}: {}",
                    message.text
                );
            }
            if let Some(most) = item["maxLength"].as_u64() {
                assert!(utf16_len(&message.text) as u64 <= most, "{name}");
            }
            if let Some(expected) = item["buttons"].as_array() {
                let titles: Vec<Vec<String>> = message
                    .buttons
                    .iter()
                    .map(|r| r.iter().map(|b| b.title.clone()).collect())
                    .collect();
                let expected: Vec<Vec<String>> = expected
                    .iter()
                    .map(|r| {
                        r.as_array()
                            .unwrap()
                            .iter()
                            .map(|t| t.as_str().unwrap().to_owned())
                            .collect()
                    })
                    .collect();
                assert_eq!(titles, expected, "{name}");
            }
            if let Some(expected) = item["answers"].as_object() {
                let got = answers(&p, &picked, &BTreeMap::new()).unwrap();
                let want: BTreeMap<String, Vec<String>> = expected
                    .iter()
                    .map(|(k, v)| (k.clone(), serde_json::from_value(v.clone()).unwrap()))
                    .collect();
                assert_eq!(got, want, "{name}");
            }
        }
    }

    fn picked_of(item: &Value) -> Picked {
        let mut picked = Picked::new();
        for (key, value) in item["picked"].as_object().into_iter().flatten() {
            picked.insert(
                key.parse().unwrap(),
                value
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|v| v.as_u64().unwrap() as usize)
                    .collect(),
            );
        }
        picked
    }

    fn titles_of(buttons: &[Vec<Button>]) -> Vec<Vec<String>> {
        buttons
            .iter()
            .map(|r| r.iter().map(|b| b.title.clone()).collect())
            .collect()
    }

    fn checks(name: &str, text: &str, item: &Value) {
        if let Some(expected) = item["text"].as_str().or(item["expect"].as_str()) {
            assert_eq!(text, expected, "{name}");
        }
        for part in item["contains"].as_array().into_iter().flatten() {
            assert!(text.contains(part.as_str().unwrap()), "{name}: {text}");
        }
        if let Some(start) = item["startsWith"].as_str() {
            assert!(text.starts_with(start), "{name}: {text}");
        }
        if let Some(end) = item["endsWith"].as_str() {
            assert!(text.ends_with(end), "{name}: {text}");
        }
        if let Some(most) = item["maxLength"].as_u64() {
            assert!(
                utf16_len(text) as u64 <= most,
                "{name}: {}",
                utf16_len(text)
            );
        }
    }

    #[test]
    fn a_sessions_thread_reads_like_a_chat_as_the_shared_cases_say() {
        let cases = cases();
        let chat = &cases["chat"];
        for item in chat["asks"].as_array().unwrap() {
            let name = item["name"].as_str().unwrap();
            let p = permission(&item["ask"]);
            let s = session(&item["session"], vec![p.clone()], None);
            let message = chat_ask(
                &p,
                &s,
                item["hideCode"].as_bool().unwrap_or(false),
                &picked_of(item),
            );
            checks(name, &message.text, item);
            if let Some(expected) = item["buttons"].as_array() {
                let expected: Vec<Vec<String>> =
                    serde_json::from_value(Value::Array(expected.clone())).unwrap();
                assert_eq!(titles_of(&message.buttons), expected, "{name}");
            }
        }
        for item in chat["ended"].as_array().unwrap() {
            let end = match item["kind"].as_str().unwrap() {
                "error" => End::Error,
                "limit" => End::Limit,
                _ => End::Finished,
            };
            let last = item["lastText"].as_str().map(|t| {
                t.repeat(item["repeat"].as_u64().unwrap_or(1) as usize)
                    + item["suffix"].as_str().unwrap_or("")
            });
            let got = chat_ended(end, last.as_deref(), item["hideCode"].as_bool().unwrap());
            checks(&format!("{item}"), &got, item);
        }
        for item in chat["captions"].as_array().unwrap() {
            let s = session(&item["session"], vec![], None);
            let name = item["session"]["name"].as_str().unwrap_or("");
            let got = figure_caption(&s, name, item["threads"].as_bool().unwrap());
            assert_eq!(got, item["expect"].as_str().unwrap(), "{item}");
        }
    }

    #[test]
    fn outcomes_and_ends_follow_the_shared_cases() {
        let cases = cases();
        for item in cases["outcomes"].as_array().unwrap() {
            let o = match item["outcome"].as_str().unwrap() {
                "allowed" => Outcome::Allowed,
                "always" => Outcome::Always,
                "denied" => Outcome::Denied,
                "planApproved" => Outcome::PlanApproved(item["mode"].as_str().map(Into::into)),
                "keptPlanning" => Outcome::KeptPlanning,
                "answered" => {
                    Outcome::Answered(serde_json::from_value(item["answers"].clone()).unwrap())
                }
                "skipped" => Outcome::Skipped,
                "answeredElsewhere" => Outcome::AnsweredElsewhere,
                "gone" => Outcome::Gone,
                "changed" => Outcome::Changed,
                _ => Outcome::Failed,
            };
            assert_eq!(outcome(&o), item["expect"].as_str().unwrap());
        }
        for item in cases["ended"].as_array().unwrap() {
            let end = match item["kind"].as_str().unwrap() {
                "error" => End::Error,
                "limit" => End::Limit,
                _ => End::Finished,
            };
            let s = session(
                &item["session"],
                vec![],
                item["lastText"].as_str().map(Into::into),
            );
            let got = ended(
                end,
                &s,
                item["session"]["name"].as_str().unwrap_or(""),
                item["hideCode"].as_bool().unwrap(),
            );
            assert_eq!(got.text, item["expect"].as_str().unwrap());
            assert!(got.buttons.is_empty());
        }
    }

    #[test]
    fn settings_come_from_the_prefs() {
        let s = Settings::from_prefs(&json!({"sessions": {
            "phoneEnabled": true, "phoneAwayMinutes": 0, "phoneHideCode": true,
            "phoneEvents": ["question", "limit", "nope"], "phoneFeed": false,
            "quietHours": true, "quietFrom": "23:30", "quietTo": "7:5",
            "phoneScreenshots": false}}));
        assert!(s.enabled && s.hide_code && !s.feed && !s.screenshots);
        assert!(Settings::default().screenshots, "/screen works at first");
        assert_eq!(s.away_minutes, 1, "at least a minute");
        assert_eq!(Event::text(&s.events), "question,limit");
        assert!(s.hours.on);
        assert_eq!(s.hours.from, Some(23 * 60 + 30));
        assert_eq!(s.hours.to, None, "a time that doesn't read");
        assert_eq!(Settings::from_prefs(&json!({})), Settings::default());
        assert_eq!(
            Settings::default().events.len(),
            6,
            "Telegram hears of everything at first"
        );
    }

    #[test]
    fn replies_go_only_where_they_point() {
        let a = session(&json!({"project": "a"}), vec![], None);
        let b = session(&json!({"project": "b"}), vec![], None);
        let sessions = vec![a, b];
        assert_eq!(reply_target(Some("s-b"), &sessions).as_deref(), Some("s-b"));
        assert_eq!(reply_target(Some("gone"), &sessions), None);
    }

    #[test]
    fn a_request_no_longer_waiting_says_where_it_was_answered() {
        let bash = Permission::new("b", "Bash", None, false, 0.0);
        let mut answered = session(&json!({"project": "web"}), vec![], None);
        answered.phone_answers = vec![super::super::answers::PhoneAnswer::new(
            Some(&bash),
            "b",
            &crate::sessions::hook_message::Decision::Deny,
            1.0,
        )];
        assert_eq!(
            Outcome::ended("b", Some(&answered)),
            Outcome::Denied,
            "answered through another channel says so"
        );
        assert_eq!(
            Outcome::ended("x", Some(&answered)),
            Outcome::AnsweredElsewhere,
            "else it was the computer"
        );
        assert_eq!(
            Outcome::ended("b", None),
            Outcome::Gone,
            "a session that left"
        );
    }

    /// A card's session from a shared case, as the Mac's test builds it.
    fn card_session(json: &Value) -> Session {
        let date = |value: &Value| {
            value.as_str().map(|text| {
                chrono::DateTime::parse_from_rfc3339(text)
                    .unwrap()
                    .timestamp() as Time
            })
        };
        let asks = json
            .get("permission")
            .map(|p| vec![permission(p)])
            .unwrap_or_default();
        let mut s = session(json, asks, json["lastText"].as_str().map(Into::into));
        s.phase = match json["phase"].as_str() {
            Some("generating") => SessionPhase::Generating,
            Some("runningTool") => SessionPhase::RunningTool,
            Some("waitingPermission") => SessionPhase::WaitingPermission,
            Some("waitingInput") => SessionPhase::WaitingInput,
            Some("background") => SessionPhase::Background,
            Some("limited") => SessionPhase::Limited,
            Some("finished") => SessionPhase::Finished,
            _ => SessionPhase::Idle,
        };
        s.turn_started = date(&json["turnStarted"]);
        s.phase_since = date(&json["phaseSince"]).or(s.turn_started).unwrap_or(0.0);
        s.stopped_at = date(&json["stoppedAt"]);
        s.title = json["title"].as_str().map(Into::into);
        s.can_stop = json["canStop"].as_bool().unwrap_or(false);
        s.accepts_replies = json["replies"].as_bool() == Some(true);
        s.current_tool = json["tool"]
            .as_str()
            .map(|tool| ToolUse::new("t", tool, json["toolSummary"].as_str().map(Into::into), 0.0));
        s.tasks = json.get("tasks").map(|t| TaskProgress {
            done: t["done"].as_i64().unwrap_or(0),
            total: t["total"].as_i64().unwrap_or(0),
            current: t["current"].as_str().map(Into::into),
            ..Default::default()
        });
        s
    }

    #[test]
    fn cards_follow_the_shared_cases() {
        // The cases' times are UTC; the app says them in local time.
        let utc = |t: Time| (t.rem_euclid(86_400.0) / 60.0) as u32;
        let cases = cases();
        let list = cases["cards"].as_array().unwrap();
        assert!(!list.is_empty());
        for item in list {
            let name = item["name"].as_str().unwrap();
            let json = &item["session"];
            let s = card_session(json);
            let at = item["at"]
                .as_str()
                .map(|text| {
                    chrono::DateTime::parse_from_rfc3339(text)
                        .unwrap()
                        .timestamp() as Time
                })
                .unwrap_or(0.0);
            let shown = match item["footer"].as_str() {
                Some("paused") => Footer::Paused(at),
                Some("ended") => Footer::Ended(at),
                Some("closed") => Footer::Closed(at),
                _ => Footer::Live(at),
            };
            let message = card(
                &s,
                json["name"].as_str().unwrap_or(""),
                item["hideCode"].as_bool().unwrap_or(false),
                shown,
                &utc,
            );
            if let Some(text) = item["text"].as_str() {
                assert_eq!(message.text, text, "card {name}");
            }
            for part in item["contains"].as_array().into_iter().flatten() {
                assert!(
                    message.text.contains(part.as_str().unwrap()),
                    "card {name}: {}",
                    message.text
                );
            }
            if let Some(most) = item["maxLength"].as_u64() {
                assert!(utf16_len(&message.text) as u64 <= most, "card {name}");
            }
            if let Some(expected) = item["buttons"].as_array() {
                let titles: Vec<Vec<String>> = message
                    .buttons
                    .iter()
                    .map(|r| r.iter().map(|b| b.title.clone()).collect())
                    .collect();
                let expected: Vec<Vec<String>> =
                    serde_json::from_value(Value::Array(expected.clone())).unwrap();
                assert_eq!(titles, expected, "card {name}");
            }
        }
    }

    #[test]
    fn the_bots_own_texts() {
        assert!(
            linked("PC & co").starts_with("<b>Connected to PC &amp; co.</b>\n\nWhile you’re away")
        );
        assert!(linked("PC").ends_with("/screen sends a screenshot of the computer’s screen."));
        assert_eq!(test_answered(true), "Test: Allow works.");
        assert_eq!(test_answered(false), "Test: Deny works.");
        let buttons = test_buttons();
        let titles: Vec<&str> = buttons[0].iter().map(|b| b.title.as_str()).collect();
        assert_eq!(titles, ["Deny", "Allow"]);
        let listed = commands();
        let names: Vec<&str> = listed
            .as_array()
            .unwrap()
            .iter()
            .map(|c| c["command"].as_str().unwrap())
            .collect();
        assert_eq!(
            names,
            [
                "sessions", "new", "stop", "model", "diff", "mode", "compact", "usage", "resume",
                "screen", "help"
            ]
        );
        assert_eq!(
            sent_with_pictures("a&b", 1),
            "Sent to a&amp;b with a picture."
        );
        assert_eq!(sent_with_pictures("web", 3), "Sent to web with 3 pictures.");
        assert_eq!(
            screen_caption("PC <1>", 9 * 60 + 5),
            "Screen of <b>PC &lt;1&gt;</b> · 09:05"
        );
        assert_eq!(
            stop_refused("waiting", "web"),
            "web is waiting on a request. Answer that instead."
        );
        assert_eq!(
            stop_refused("idle", "web"),
            "web isn’t working on anything."
        );
        assert_eq!(
            stop_refused("unreachable", "web"),
            "Openbar can’t stop web from here. Look at it on the computer."
        );
        assert_eq!(
            start_problem("worktreeFailed: no git"),
            "Couldn’t make a worktree: no git"
        );
        assert_eq!(start_problem("it broke"), "it broke");
        assert_eq!(clipped("ab  cd", 4), "ab…");
        assert_eq!(clipped("abcd", 4), "abcd");
        assert_eq!(
            session_list(&[], "PC", false),
            "No sessions are running on PC."
        );
        let mut s = session(&json!({"project": "web", "name": "fix"}), vec![], None);
        s.phase = SessionPhase::Generating;
        s.title = Some("Add <tests>".into());
        assert_eq!(
            session_list(&[(&s, "fix".into())], "PC", false),
            "<b>Sessions on PC</b>\n1. <b>Claude Code</b> · fix — Working · Add &lt;tests&gt;"
        );
        assert_eq!(
            session_list(&[(&s, "fix".into())], "PC", true),
            "<b>Sessions on PC</b>\n1. <b>Claude Code</b> · fix — Working"
        );
    }
}
