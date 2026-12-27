// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! One sentence for a turn that ended (#658): what the session did, and what
//! it wants from the person. The best source wins: the line the agent wrote
//! for the island (`TL;DR: …`), Claude Code's own recap, else what the reply
//! itself says first, or asks last. Read on the machine, with no AI call. The
//! rules are shared with the Mac (SessionSentence.swift); both run
//! `Tests/Fixtures/session-sentences.json`.

use std::collections::HashMap;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::sync::{LazyLock, Mutex};

use serde::Serialize;

use super::models::{ChatRole, Session, SessionPhase, Time};

/// A reply up to this long is shown as it is.
const SHORT: usize = 140;
/// Characters kept of a sentence.
const LIMIT: usize = 400;
/// An opener narrower than this ("Done.") brings the next sentence along.
const LEAD: usize = 20;
/// Replies whose reading is kept, as every snapshot asks again.
const KEPT: usize = 128;
/// How long a question nobody looked at keeps its session marked, in seconds.
const ASKED_FOR: f64 = 24.0 * 60.0 * 60.0;

/// What Ask the agent adds to a prompt, out of the person's sight. The
/// agent's `?` marks a question it can't go on without: only those ring.
pub const REQUEST: &str = "The user follows many sessions at once in Openbar, which shows only the last line of your final reply. End every final reply with one line that starts with 'TL;DR:' followed by at most 140 characters, in the language the user writes in: the result, and an open question only if your reply already asks it; when there is none, don't say so and don't make one up. Only when you can't go on without their answer, start it with 'TL;DR?:' instead and ask for what you need; an offer or an optional next step doesn't count. Leave the line out only when the user wants the reply to be exactly one thing, such as only JSON or a single word.";

/// Settings › Sessions › Short summary.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Mode {
    Off,
    /// What is there already: Claude Code's recap and the reply itself.
    #[default]
    Found,
    /// Each prompt also asks the agent for the line.
    Ask,
}

impl Mode {
    pub fn parse(value: Option<&str>) -> Self {
        match value {
            Some("off") => Self::Off,
            Some("ask") => Self::Ask,
            _ => Self::Found,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Source {
    /// The line the agent wrote for the island.
    Agent,
    /// Claude Code's own recap.
    Recap,
    /// Worked out from the reply.
    Reply,
}

/// The sentence as the island shows it, in two parts: what was done, and
/// what the session wants from the person.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Sentence {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub said: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub ask: Option<String>,
    pub source: Source,
    /// It says all the reply does: the reply isn't shown again below it.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub whole: bool,
    /// The agent's lines for the island as they stand in the reply, left
    /// out of it where the sentence shows above.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub lines: Vec<String>,
}

/// What a reply says of itself.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Reading {
    pub said: Option<String>,
    pub ask: Option<String>,
    /// The reply ends on a question to the person.
    pub asks: bool,
    /// The agent marked it as one it can't go on without.
    pub needs: bool,
    pub whole: bool,
    /// The sentence is the agent's own line for the island.
    pub own: bool,
    pub lines: Vec<String>,
}

// MARK: Sessions

/// Gives each session whose turn ended well its sentence, and says whether
/// that turn ended on a question. `stopped`: the person stopped it.
pub fn decorate(sessions: &mut [Session], mode: Mode, now: Time, stopped: impl Fn(&str) -> bool) {
    for session in sessions {
        session.sentence = None;
        session.asks = false;
        session.needs_answer = false;
        if !ended_well(session) || stopped(&session.id) {
            continue;
        }
        let reading = session
            .turn_text()
            .filter(|_| spoke(session))
            .map(cached)
            .unwrap_or_default();
        session.asks = reading.asks;
        session.needs_answer = reading.needs;
        // A question still waits once a finished turn would read as idle.
        if let Some(ended) = session.turn_ended_at
            && session.asks
            && session.phase == SessionPhase::Idle
            && now - ended < ASKED_FOR
            && session.looked_at.is_none_or(|looked| looked < ended)
        {
            session.phase = SessionPhase::Finished;
            session.phase_since = ended;
        }
        if mode != Mode::Off {
            session.sentence = best(reading, session.recap.as_deref());
        }
    }
}

/// The turn said something of its own. An agent that doesn't tell when its
/// words were said keeps those of the turn before through one that only ran
/// tools: its chat then ends on the person's prompt.
fn spoke(session: &Session) -> bool {
    session.last_text_at.is_some()
        || session
            .chat
            .last()
            .is_none_or(|message| message.role != ChatRole::User)
}

/// The turn ended by itself: not stopped, not on an error or a limit, and
/// nothing of it still runs.
fn ended_well(session: &Session) -> bool {
    let began = session.turn_started.unwrap_or(f64::NEG_INFINITY);
    matches!(
        session.phase,
        SessionPhase::Finished | SessionPhase::Idle | SessionPhase::Background
    ) && session.ended.is_none()
        && session.turn_done
        && session.turn_ended_at.is_some_and(|ended| ended >= began)
        && session.failed_at.is_none_or(|failed| failed < began)
}

/// A recap is of the turn it came after: one that arrives once the next
/// prompt was written is nobody's.
pub fn recap_holds(at: Time, started: Option<Time>, ended: Option<Time>) -> bool {
    started.is_none_or(|started| started <= at) && ended.is_some_and(|ended| ended <= at)
}

/// The best sentence there is: the agent's line, the recap, the reply.
pub fn best(reading: Reading, recap: Option<&str>) -> Option<Sentence> {
    if !reading.own
        && let Some((said, ask)) = recap.map(split_recap)
        && (said.is_some() || ask.is_some())
    {
        return Some(Sentence {
            said,
            // The question itself, when the recap doesn't put one.
            ask: ask.or(reading.ask.filter(|_| reading.asks)),
            source: Source::Recap,
            whole: false,
            lines: reading.lines,
        });
    }
    (reading.said.is_some() || reading.ask.is_some()).then_some(Sentence {
        said: reading.said,
        ask: reading.ask,
        source: if reading.own {
            Source::Agent
        } else {
            Source::Reply
        },
        whole: reading.whole,
        lines: reading.lines,
    })
}

/// `read`, kept for the replies asked about last.
fn cached(reply: &str) -> Reading {
    static CACHE: LazyLock<Mutex<HashMap<(u64, usize), Reading>>> = LazyLock::new(Mutex::default);
    let mut hasher = DefaultHasher::new();
    reply.hash(&mut hasher);
    let key = (hasher.finish(), reply.len());
    let mut cache = CACHE.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(known) = cache.get(&key) {
        return known.clone();
    }
    if cache.len() >= KEPT {
        cache.clear();
    }
    let reading = read(reply);
    cache.insert(key, reading.clone());
    reading
}

// MARK: Asking the agent

/// Whether a person sits at the Claude Code session, by how it was started:
/// `claude -p` and the SDK say `sdk-…`, and an extra line would break
/// whatever reads their output. One that doesn't say is left alone.
pub fn attended(entrypoint: Option<&str>) -> bool {
    entrypoint.is_some_and(|e| {
        matches!(e, "cli" | "claude-vscode") || super::claude_desktop::is_code_tab(Some(e))
    })
}

/// Whether a prompt takes the request: a slash command such as `/compact`
/// doesn't, a path at its start does.
pub fn takes_request(prompt: &str) -> bool {
    let prompt = prompt.trim();
    let Some(rest) = prompt.strip_prefix('/') else {
        return !prompt.is_empty();
    };
    let name = rest.split(char::is_whitespace).next().unwrap_or("");
    !(name.starts_with(char::is_alphanumeric)
        && name
            .chars()
            .all(|c| c.is_alphanumeric() || matches!(c, '-' | '_' | ':' | '.')))
}

/// The prompt a Claude Code hook tells of, when it takes the request: the
/// main session's own, never a subagent's.
pub fn asks_for(payload: &[u8]) -> bool {
    let Ok(json) = serde_json::from_slice::<serde_json::Value>(payload) else {
        return false;
    };
    let field = |key: &str| json.get(key).and_then(serde_json::Value::as_str);
    field("hook_event_name") == Some("UserPromptSubmit")
        && field("agent_id").is_none_or(str::is_empty)
        && field("prompt").is_some_and(takes_request)
}

// MARK: Recap

/// Claude Code's recap without the hint it ends on ("(turn off recaps in
/// /config)"), or None when nothing is left.
pub fn recap_text(content: &str) -> Option<String> {
    let mut text = plain(content);
    if text.ends_with(')')
        && let Some(open) = text.rfind('(')
        && text[open..].contains("/config")
    {
        text.truncate(open);
    }
    let text = clip(text.trim());
    (!text.is_empty()).then_some(text)
}

fn split_recap(text: &str) -> (Option<String>, Option<String>) {
    split(text, asks(text))
}

// MARK: Replies

/// A reply's blocks, in the agent's Markdown.
#[derive(Clone, Debug, PartialEq)]
enum Block {
    Text(String),
    Item(String),
    Heading(String),
    /// Code, a quote or a table: nothing the agent says to the person.
    Gap,
}

/// What a reply says: the agent's own line for the island if it wrote one,
/// a short reply as it is, else the question it ends on or its first sentence.
pub fn read(reply: &str) -> Reading {
    let mut rows: Vec<&str> = reply.split('\n').collect();
    let mut lines = Vec::new();
    let mut line: Option<(String, bool)> = None;
    // The last line counts; an earlier one is left out of the reply too.
    while let Some((range, words, needs)) = own_line(&rows) {
        lines.insert(0, rows[range.clone()].join("\n"));
        if !words.is_empty() {
            line.get_or_insert((words, needs));
        }
        rows.drain(range);
    }
    let blocks = blocks(&rows);
    let question = question(&blocks);
    if let Some((words, needs)) = line {
        let (said, ask) = split(&words, asks(&words));
        let (said, ask) = match ask {
            Some(ask) => (said, Some(ask)),
            // Marked, and it doesn't end on the question: what it needs starts
            // at its last question, else at its last sentence.
            None if needs => wanted(&words),
            None => (said, question.clone()),
        };
        return Reading {
            asks: ask.is_some(),
            said,
            ask,
            needs,
            whole: !blocks.iter().any(|b| *b != Block::Gap),
            own: true,
            lines,
        };
    }
    if let Some((text, bare)) = short(&blocks, &rows) {
        let (said, ask) = split(&text, question.is_some());
        return Reading {
            said,
            ask,
            asks: question.is_some(),
            whole: bare,
            lines,
            ..Default::default()
        };
    }
    Reading {
        said: if question.is_some() {
            None
        } else {
            opening(&blocks).map(|t| clip(&t))
        },
        asks: question.is_some(),
        ask: question,
        lines,
        ..Default::default()
    }
}

/// A reply of a few words, in plain text, and whether that is all it is.
fn short(blocks: &[Block], rows: &[&str]) -> Option<(String, bool)> {
    let mut words = Vec::new();
    for block in blocks {
        match block {
            Block::Text(text) => words.push(plain(text)),
            _ => return None,
        }
    }
    let text = words.join(" ");
    let bare = text == squeeze(&rows.join(" "));
    let text = undecorated(&text).to_owned();
    (!text.is_empty() && text.chars().count() <= SHORT).then_some((text, bare))
}

/// The question the reply ends on: its last paragraph's last sentence, or
/// the one a closing list of choices answers.
fn question(blocks: &[Block]) -> Option<String> {
    let mut said = blocks.iter().rev().filter(|b| **b != Block::Gap);
    let last = said.next()?;
    let asked = match last {
        Block::Item(text) if !asks(text) => {
            said.find(|b| !matches!(b, Block::Item(_)))
                .and_then(|b| match b {
                    Block::Text(text) | Block::Heading(text) => Some(text),
                    _ => None,
                })?
        }
        Block::Text(text) | Block::Item(text) | Block::Heading(text) => text,
        Block::Gap => return None,
    };
    if !asks(asked) {
        return None;
    }
    let text = plain(asked);
    let text = undecorated(&text);
    let parts = sentences(text);
    // "OK?" says little without the sentence before it.
    let mut from = parts.last()?.0;
    for part in parts.iter().rev().skip(1) {
        if width(&text[from..]) >= LEAD {
            break;
        }
        from = part.0;
    }
    Some(clip(text[from..].trim()))
}

/// What a longer reply says first.
fn opening(blocks: &[Block]) -> Option<String> {
    let mut rest = blocks.iter().filter_map(|b| match b {
        Block::Text(text) | Block::Item(text) => Some(undecorated(&plain(text)).to_owned()),
        _ => None,
    });
    let Some(text) = rest.find(|t| !t.is_empty()) else {
        return blocks.iter().find_map(|b| match b {
            Block::Heading(text) => {
                let text = plain(text);
                let text = undecorated(&text).trim_end_matches([':', '：']).trim();
                (!text.is_empty()).then(|| text.to_owned())
            }
            _ => None,
        });
    };
    let parts = sentences(&text);
    let mut to = parts.first()?.1;
    for part in &parts[1..] {
        if width(&text[..to]) >= LEAD {
            break;
        }
        to = part.1;
    }
    let mut out = text[..to].trim().to_owned();
    let introduces = out.ends_with([':', '：']);
    if introduces || width(&out) < LEAD {
        match rest.find(|t| !t.is_empty()) {
            Some(next) => {
                let end = sentences(&next).first().map_or(next.len(), |p| p.1);
                out = format!("{out} {}", next[..end].trim());
            }
            None if introduces => {
                out.pop();
            }
            None => {}
        }
    }
    let out = out.trim().to_owned();
    (!out.is_empty()).then_some(out)
}

/// Words as what was done and, for ones that ask, their last sentence.
fn split(text: &str, asks: bool) -> (Option<String>, Option<String>) {
    let some = |t: &str| Some(clip(t.trim())).filter(|t| !t.is_empty());
    let text = undecorated(text);
    if !asks {
        return (some(text), None);
    }
    let from = sentences(text).last().map_or(0, |p| p.0);
    (some(&text[..from]), some(&text[from..]))
}

/// A marked line's words, from its last question on.
fn wanted(text: &str) -> (Option<String>, Option<String>) {
    let some = |t: &str| Some(clip(t.trim())).filter(|t| !t.is_empty());
    let text = undecorated(text);
    let parts = sentences(text);
    let from = parts
        .iter()
        .rfind(|p| asks(&text[p.0..p.1]))
        .or(parts.last())
        .map_or(0, |p| p.0);
    (some(&text[..from]), some(&text[from..]))
}

/// Whether Markdown words end on a question to the person: not one inside
/// code, a link, an address or quotation marks.
fn asks(text: &str) -> bool {
    let text = inline(text, true);
    let text = text.trim_end_matches(|c: char| {
        c.is_whitespace() || matches!(c, '*' | '_' | '~' | ')' | '）' | '!' | '！') || decor(c)
    });
    let Some(before) = text.strip_suffix(['?', '？']) else {
        return false;
    };
    let word = before.split_whitespace().last().unwrap_or("");
    let address = word.contains("://") || word.starts_with("www.");
    !(address && before.ends_with(['/', '=', '&'])) && before.chars().any(char::is_alphanumeric)
}

// MARK: The agent's line

/// The last line the agent wrote for the island: its rows, its words, and
/// whether it is marked as one it can't go on without.
fn own_line(rows: &[&str]) -> Option<(std::ops::Range<usize>, String, bool)> {
    let last = rows.iter().rposition(|r| !r.trim().is_empty())?;
    let mut fence: Option<(usize, &str)> = None;
    let mut found = None;
    for (at, row) in rows.iter().enumerate() {
        let trimmed = row.trim();
        if let Some((open, mark)) = fence {
            if trimmed.starts_with(mark) {
                fence = None;
                // A block that holds the line alone; code that shows one is code.
                let inside: Vec<&&str> = rows[open + 1..at]
                    .iter()
                    .filter(|r| !r.trim().is_empty())
                    .collect();
                if let [only] = inside[..]
                    && let Some((words, needs)) = labelled(only, false)
                    && !words.is_empty()
                {
                    found = Some((open..at + 1, words, needs));
                }
            }
            continue;
        }
        if let Some(mark) = fence_mark(trimmed) {
            fence = Some((at, mark));
            continue;
        }
        let Some((words, needs)) = labelled(row, at == last) else {
            continue;
        };
        if !words.is_empty() {
            found = Some((at..at + 1, words, needs));
        } else if let Some(next) = (at + 1..rows.len()).find(|&i| !rows[i].trim().is_empty())
            && fence_mark(rows[next].trim()).is_none()
        {
            // The label stands on a line of its own.
            let words = item(rows[next]).unwrap_or(rows[next]);
            found = Some((at..next + 1, plain(words), needs));
        } else {
            // Nothing after it: it goes, and says nothing.
            found = Some((at..at + 1, words, needs));
        }
    }
    found
}

/// The label as agents write it when they keep it, and, for a reply's last
/// line alone, as they translate it.
const LABELS: [&str; 6] = ["tl;dr", "tl; dr", "tldr", "tl:dr", "tl/dr", "tl,dr"];
const TRANSLATED: &[&str] = &[
    "in short",
    "summary",
    "em resumo",
    "resumo",
    "en resumen",
    "resumen",
    "en bref",
    "en résumé",
    "résumé",
    "kurz gesagt",
    "kurzfassung",
    "zusammenfassung",
    "in breve",
    "in sintesi",
    "riassunto",
    "кратко",
    "вкратце",
    "коротко",
    "итог",
    "підсумок",
    "стисло",
    "v skratke",
    "skrátka",
    "zhrnutie",
    "kısaca",
    "özet",
    "w skrócie",
    "podsumowanie",
    "要約",
    "まとめ",
    "요약",
    "总结",
    "摘要",
    "简而言之",
    "總結",
    "簡而言之",
];

/// The words after the label, for a row that starts with one: bold, in a
/// list, quoted or as a heading. A `?` after the label is the agent's mark.
fn labelled(row: &str, last: bool) -> Option<(String, bool)> {
    let marks = |c: char| c.is_whitespace() || matches!(c, '*' | '_' | '`');
    let whole = row.trim();
    let row = whole.trim_start_matches(|c: char| {
        marks(c) || matches!(c, '>' | '#' | '-' | '+' | '•') || decor(c)
    });
    // Marks that stand before the label may close right after its colon.
    let opened = whole[..whole.len() - row.len()].contains(['*', '_', '`']);
    let known = LABELS.iter().find_map(|label| after(row, label));
    let (rest, kept) = match known {
        Some(rest) => (rest, true),
        None if last => (
            TRANSLATED.iter().find_map(|label| after(row, label))?,
            false,
        ),
        None => return None,
    };
    let rest = rest.trim_start_matches(marks);
    let marked = ["(?)", "[?]", "?", "？"]
        .iter()
        .find_map(|mark| rest.strip_prefix(mark));
    let rest = marked.unwrap_or(rest).trim_start_matches(marks);
    let words = match rest.strip_prefix([':', '：', '-', '–', '—']) {
        Some(words) => words,
        // `## TL;DR` alone names the line below.
        None if rest.is_empty() && kept => rest,
        None => return None,
    };
    if words.trim().is_empty() && !kept {
        return None;
    }
    let mut words = match opened {
        true => words.trim_start_matches(['*', '_', '`']).trim(),
        false => words.trim(),
    };
    // What closes around the whole line opened before the label.
    for mark in ["**", "__", "`", "*", "_"] {
        if words.matches(mark).count() % 2 == 1
            && let Some(inner) = words.strip_suffix(mark)
        {
            words = inner.trim_end();
        }
    }
    Some((plain(words), marked.is_some()))
}

/// What follows `label` at the start of `row`, whatever the case.
fn after<'a>(row: &'a str, label: &str) -> Option<&'a str> {
    let mut rest = row.chars();
    for wanted in label.chars() {
        let c = rest.next()?;
        if c != wanted && !c.to_lowercase().eq(std::iter::once(wanted)) {
            return None;
        }
    }
    Some(rest.as_str())
}

// MARK: Markdown

fn fence_mark(row: &str) -> Option<&'static str> {
    ["```", "~~~"].into_iter().find(|m| row.starts_with(m))
}

/// A list item's words, its box left out.
fn item(row: &str) -> Option<&str> {
    let row = row.trim_start();
    let rest = match row.strip_prefix(['-', '*', '+', '•']) {
        Some(rest) => rest,
        None => {
            let digits = row.chars().take_while(char::is_ascii_digit).count();
            if digits == 0 {
                return None;
            }
            row[digits..].strip_prefix(['.', ')'])?
        }
    };
    let words = rest.strip_prefix([' ', '\t'])?.trim_start();
    let boxed = ["[ ]", "[x]", "[X]"]
        .iter()
        .find_map(|b| words.strip_prefix(b));
    Some(boxed.unwrap_or(words).trim())
}

/// A heading's words: `## Done`, or a line all in bold that ends no sentence.
fn heading(row: &str) -> Option<&str> {
    let hashes = row.chars().take_while(|c| *c == '#').count();
    if (1..=6).contains(&hashes) && row[hashes..].starts_with(char::is_whitespace) {
        return Some(row[hashes..].trim().trim_end_matches('#').trim_end());
    }
    let inner = row.strip_suffix([':', '：']).unwrap_or(row);
    let inner = inner.strip_prefix("**")?.strip_suffix("**")?.trim();
    (!inner.is_empty()
        && !inner.contains("**")
        && !inner.ends_with(['.', '!', '?', '。', '！', '？', '…']))
    .then_some(inner)
}

fn is_break(row: &str) -> bool {
    let marks: Vec<char> = row.chars().filter(|c| !c.is_whitespace()).collect();
    marks.len() >= 3 && ['*', '-', '_'].iter().any(|m| marks.iter().all(|c| c == m))
}

fn blocks(rows: &[&str]) -> Vec<Block> {
    let mut out: Vec<Block> = Vec::new();
    let mut fence: Option<&str> = None;
    // A blank row ends a paragraph or an item.
    let mut open = false;
    for row in rows {
        let trimmed = row.trim();
        if let Some(mark) = fence {
            if trimmed.starts_with(mark) {
                fence = None;
            }
            continue;
        }
        if let Some(mark) = fence_mark(trimmed) {
            fence = Some(mark);
            out.push(Block::Gap);
            open = false;
            continue;
        }
        if trimmed.is_empty() || is_break(trimmed) {
            open = false;
            continue;
        }
        let indented = row.starts_with("    ") || row.starts_with('\t');
        let code = indented && !open && !matches!(out.last(), Some(Block::Item(_)));
        if trimmed.starts_with('>') || trimmed.starts_with('|') || code {
            if out.last() != Some(&Block::Gap) {
                out.push(Block::Gap);
            }
            open = false;
        } else if let Some(words) = item(row) {
            out.push(Block::Item(words.to_owned()));
            open = true;
        } else if let Some(words) = heading(trimmed) {
            out.push(Block::Heading(words.to_owned()));
            open = false;
        } else if open && let Some(Block::Text(text) | Block::Item(text)) = out.last_mut() {
            text.push(' ');
            text.push_str(trimmed);
        } else {
            out.push(Block::Text(trimmed.to_owned()));
            open = true;
        }
    }
    out
}

/// Markdown words as they read: no emphasis, code marks or addresses behind
/// words, on one line.
pub fn plain(text: &str) -> String {
    squeeze(&inline(text, false))
}

/// Stands for code and links where only the words around them matter.
const OBJECT: char = '\u{FFFC}';

fn inline(text: &str, hidden: bool) -> String {
    let chars: Vec<char> = text.chars().collect();
    let find = |from: usize, wanted: char| (from..chars.len()).find(|&i| chars[i] == wanted);
    let mut out: Vec<char> = Vec::new();
    // Where a lone `*` or `_` that may open emphasis stands in `out`.
    let mut opened: Vec<(char, usize)> = Vec::new();
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        let next = chars.get(i + 1).copied();
        if c == '`' {
            let run = chars[i..].iter().take_while(|c| **c == '`').count();
            let close = (i + run..chars.len()).find(|&at| {
                chars[at..].iter().take_while(|c| **c == '`').count() == run && chars[at - 1] != '`'
            });
            if let Some(close) = close {
                if hidden {
                    out.push(OBJECT);
                } else {
                    out.extend(&chars[i + run..close]);
                }
                i = close + run;
                continue;
            }
        }
        let image = c == '!' && next == Some('[');
        if c == '[' || image {
            let from = if image { i + 2 } else { i + 1 };
            if let Some(close) = find(from, ']')
                && chars.get(close + 1) == Some(&'(')
                && let Some(end) = find(close + 2, ')')
            {
                if hidden {
                    out.push(OBJECT);
                } else if !image {
                    out.extend(inline(&String::from_iter(&chars[from..close]), false).chars());
                }
                i = end + 1;
                continue;
            }
        }
        if (matches!(c, '*' | '_') || c == '~') && next == Some(c) {
            // Two underscores inside a name (`__init__`) are its own.
            let word = |at: Option<&char>| at.is_some_and(|c| c.is_alphanumeric());
            let named = c == '_' && word(chars.get(i + 2)) && i > 0 && word(chars.get(i - 1));
            if !named {
                i += 2;
                continue;
            }
        }
        if matches!(c, '*' | '_') {
            let before = i.checked_sub(1).map(|at| chars[at]);
            let word = |c: Option<char>| c.is_some_and(char::is_alphanumeric);
            let space = |c: Option<char>| c.is_none_or(char::is_whitespace);
            if let Some(at) = opened.iter().rposition(|(mark, _)| *mark == c)
                && !space(before)
                && !word(next)
            {
                let (_, place) = opened[at];
                out.remove(place);
                opened.truncate(at);
                i += 1;
                continue;
            }
            if !word(before) && !space(next) {
                opened.push((c, out.len()));
            }
        }
        out.push(c);
        i += 1;
    }
    out.into_iter().collect()
}

/// Words with every run of spaces and line breaks as one space.
fn squeeze(text: &str) -> String {
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

// MARK: Words

/// Emoji, arrows and the like: they carry no words.
fn decor(c: char) -> bool {
    let at = c as u32;
    c != OBJECT && matches!(at, 0x200D | 0x2190..=0x2BFF | 0xFE00..=0xFE0F | 0x1F000..=0x1FFFF)
}

/// Without the emoji it starts or ends with.
fn undecorated(text: &str) -> &str {
    text.trim_matches(|c: char| c.is_whitespace() || decor(c))
}

/// How wide words are: a CJK character says about as much as two letters.
fn width(text: &str) -> usize {
    text.trim()
        .chars()
        .map(|c| if c as u32 >= 0x2E80 { 2 } else { 1 })
        .sum()
}

/// Shortened words whose dot ends no sentence.
const ABBREVIATIONS: &[&str] = &[
    "e.g",
    "i.e",
    "vs",
    "cf",
    "approx",
    "mr",
    "mrs",
    "dr",
    "np",
    "tzn",
    "tj",
    "m.in",
    "nr",
    "ca",
    "z.b",
    "d.h",
    "u.a",
    "bzw",
    "ggf",
    "inkl",
    "p.ex",
    "c.-à-d",
    "p.ej",
    "aprox",
    "ej",
    "т.е",
    "напр",
    "тобто",
    "napr",
    "tzv",
    "t.j",
    "örn",
];

/// Where each sentence starts and ends in plain words.
fn sentences(text: &str) -> Vec<(usize, usize)> {
    let chars: Vec<(usize, char)> = text.char_indices().collect();
    let at = |i: usize| chars.get(i).map_or(text.len(), |(at, _)| *at);
    let is = |i: usize, set: &str| chars.get(i).is_some_and(|(_, c)| set.contains(*c));
    let space = |i: usize| chars.get(i).is_none_or(|(_, c)| c.is_whitespace());
    let mut parts: Vec<(usize, usize)> = Vec::new();
    let mut start = 0;
    let mut i = 0;
    while i < chars.len() {
        let wide = is(i, "。！？");
        if !wide && !is(i, ".!?…") {
            i += 1;
            continue;
        }
        let first = i;
        while is(i, "。！？.!?…") {
            i += 1;
        }
        let dots = (first..i).all(|k| is(k, ".…"));
        let mut end = i;
        while is(end, ")\"”»’'」』）") {
            end += 1;
        }
        let ends = wide || (space(end) && !(dots && carries_on(&chars, start, first, i, end)));
        if ends {
            parts.push((at(start), at(end)));
            start = end;
            while start < chars.len() && space(start) {
                start += 1;
            }
            i = start;
        }
    }
    if start < chars.len() {
        // An emoji after the last sentence belongs to it.
        match parts.last_mut() {
            Some(last) if undecorated(&text[at(start)..]).is_empty() => last.1 = text.len(),
            _ => parts.push((at(start), text.len())),
        }
    }
    parts
}

/// Whether the dot at `dot` ends no sentence: a small letter follows, or it
/// closes an abbreviation, an initial or a number ("am 3. Mai").
fn carries_on(
    chars: &[(usize, char)],
    start: usize,
    dot: usize,
    dots_end: usize,
    end: usize,
) -> bool {
    let next = chars[end..].iter().find(|(_, c)| !c.is_whitespace());
    let Some((_, next)) = next else {
        return false;
    };
    if next.is_lowercase() {
        return true;
    }
    if dots_end - dot != 1 {
        return false;
    }
    let from = (start..dot)
        .rev()
        .find(|&k| chars[k].1.is_whitespace())
        .map_or(start, |k| k + 1);
    let word: String = chars[from..dot]
        .iter()
        .map(|(_, c)| *c)
        .skip_while(|c| !c.is_alphanumeric())
        .collect::<String>()
        .to_lowercase();
    let count = word.chars().count();
    // Polish "ok. 5" is "about 5"; any other "ok." ends what it says.
    (word == "ok" && next.is_ascii_digit())
        || ABBREVIATIONS.contains(&word.as_str())
        || (count == 1 && word.chars().all(char::is_alphabetic))
        || ((1..=2).contains(&count) && word.chars().all(|c| c.is_ascii_digit()))
}

/// Cut at a word, with an ellipsis.
fn clip(text: &str) -> String {
    if text.chars().count() <= LIMIT {
        return text.to_owned();
    }
    let cut: String = text.chars().take(LIMIT - 1).collect();
    let whole = text.chars().nth(LIMIT - 1).is_some_and(char::is_whitespace);
    let end = if whole {
        cut.len()
    } else {
        cut.rfind(char::is_whitespace)
            .filter(|at| cut[*at..].chars().count() <= 40)
            .unwrap_or(cut.len())
    };
    let kept = cut[..end].trim_end_matches(|c: char| c.is_whitespace() || ",;:–—-".contains(c));
    format!("{kept}…")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sessions::models::tests::session;
    use serde_json::{Value, json};

    fn cases() -> Value {
        serde_json::from_str(include_str!(
            "../../../../Tests/Fixtures/session-sentences.json"
        ))
        .unwrap()
    }

    #[test]
    fn every_shared_reply_reads_as_on_the_mac() {
        let cases = cases();
        let cases = cases["cases"].as_array().unwrap();
        assert!(cases.len() > 100);
        let wrong: Vec<String> = cases
            .iter()
            .filter_map(|case| {
                let read = read(case["reply"].as_str().unwrap());
                let got = json!({
                    "said": read.said, "ask": read.ask, "asks": read.asks,
                    "needs": read.needs, "whole": read.whole, "lines": read.lines,
                });
                let same = ["said", "ask", "asks", "needs", "whole", "lines"]
                    .iter()
                    .all(|key| got[key] == case[key]);
                (!same).then(|| format!("{}: {got}", case["name"]))
            })
            .collect();
        assert!(wrong.is_empty(), "{wrong:#?}");
    }

    #[test]
    fn every_language_has_a_reply_that_says_and_one_that_asks() {
        let cases = cases();
        for language in [
            "en", "pt-BR", "es", "fr", "de", "it", "ru", "uk", "sk", "tr", "pl", "ja", "ko",
            "zh-Hans", "zh-TW", "zh-HK",
        ] {
            let of = |asks: bool| {
                cases["cases"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .filter(|c| {
                        c["name"]
                            .as_str()
                            .unwrap()
                            .starts_with(&format!("{language}: "))
                    })
                    .filter(|c| c["asks"] == asks)
                    .count()
            };
            assert!(of(true) >= 2 && of(false) >= 1, "{language}");
        }
    }

    #[test]
    fn the_request_and_the_prompts_that_take_it_are_the_macs() {
        let cases = cases();
        assert_eq!(cases["request"].as_str(), Some(REQUEST));
        for case in cases["prompts"].as_array().unwrap() {
            let prompt = case["prompt"].as_str().unwrap();
            assert_eq!(takes_request(prompt), case["asked"] == true, "{prompt:?}");
        }
    }

    #[test]
    fn recaps_lose_their_hint() {
        for case in cases()["recaps"].as_array().unwrap() {
            assert_eq!(
                recap_text(case["content"].as_str().unwrap()).as_deref(),
                case["text"].as_str(),
                "{}",
                case["name"]
            );
        }
    }

    #[test]
    fn only_a_session_a_person_sits_in_is_asked() {
        for (entrypoint, sits) in [
            (Some("cli"), true),
            (Some("claude-vscode"), true),
            (Some("claude-desktop"), true),
            // What `claude -p` and the SDKs say; the registry calls these
            // interactive all the same.
            (Some("sdk-cli"), false),
            (Some("sdk-ts"), false),
            (Some("sdk-py"), false),
            (Some("claude-code-github-action"), false),
            (None, false),
        ] {
            assert_eq!(attended(entrypoint), sits, "{entrypoint:?}");
        }
        let hook = |event: &str, extra: Value| {
            let mut json =
                json!({"hook_event_name": event, "session_id": "s1", "prompt": "fix it"});
            json.as_object_mut()
                .unwrap()
                .extend(extra.as_object().unwrap().clone());
            asks_for(&serde_json::to_vec(&json).unwrap())
        };
        assert!(hook("UserPromptSubmit", json!({})));
        assert!(!hook("Stop", json!({})), "only the prompt hook");
        assert!(
            !hook("UserPromptSubmit", json!({"agent_id": "a1"})),
            "not a subagent's"
        );
        assert!(!hook("UserPromptSubmit", json!({"prompt": "/compact"})));
        assert!(!asks_for(b"not json"));
    }

    fn ended(reply: Option<&str>) -> Session {
        let mut session = session("s1", SessionPhase::Finished, 20.0, "web");
        session.turn_started = Some(10.0);
        session.turn_ended_at = Some(20.0);
        session.turn_done = true;
        session.last_text = reply.map(str::to_owned);
        session
    }

    fn decorated(session: Session, mode: Mode, now: f64) -> Session {
        let mut sessions = [session];
        decorate(&mut sessions, mode, now, |_| false);
        let [session] = sessions;
        session
    }

    const ASKING: &str = "Fixed the login redirect. Should the old links redirect too?";

    #[test]
    fn a_turn_that_ended_well_gets_its_sentence() {
        let shown = decorated(ended(Some(ASKING)), Mode::Found, 30.0);
        let sentence = shown.sentence.clone().unwrap();
        assert_eq!(sentence.said.as_deref(), Some("Fixed the login redirect."));
        assert_eq!(
            sentence.ask.as_deref(),
            Some("Should the old links redirect too?")
        );
        assert_eq!(sentence.source, Source::Reply);
        assert!(shown.asks && !shown.needs_answer, "an offer doesn't ring");
        let marked = decorated(
            ended(Some("Two ways.\n\nTL;DR?: Which table do I drop?")),
            Mode::Found,
            30.0,
        );
        assert!(marked.asks && marked.needs_answer);
        assert_eq!(marked.sentence.unwrap().source, Source::Agent);
    }

    #[test]
    fn off_keeps_the_question_and_drops_the_sentence() {
        let shown = decorated(ended(Some(ASKING)), Mode::Off, 30.0);
        assert!(shown.sentence.is_none() && shown.asks);
    }

    #[test]
    fn a_turn_that_did_not_end_well_gets_none() {
        let bare = |session: Session| {
            let shown = decorated(session, Mode::Ask, 30.0);
            shown.sentence.is_none() && !shown.asks
        };
        assert!(bare(ended(None)), "previews off: no words, no sentence");
        assert!(bare(ended(Some("  "))), "never an empty line");
        assert!(bare(ended(Some("```\nx\n```"))));
        let mut stopped = ended(Some(ASKING));
        stopped.turn_done = false;
        assert!(bare(stopped), "stopped in the terminal");
        let mut failed = ended(Some(ASKING));
        failed.failed_at = Some(19.0);
        assert!(bare(failed), "ended on an error");
        let mut earlier = ended(Some(ASKING));
        earlier.failed_at = Some(5.0);
        assert!(!bare(earlier), "an error in a turn before is over");
        for phase in [
            SessionPhase::Limited,
            SessionPhase::Generating,
            SessionPhase::WaitingInput,
        ] {
            let mut other = ended(Some(ASKING));
            other.phase = phase;
            assert!(bare(other), "{phase:?}");
        }
        let mut before = ended(Some(ASKING));
        before.last_text_at = Some(5.0);
        assert!(
            bare(before),
            "words from the turn before are not this one's"
        );
        let mut sessions = [ended(Some(ASKING))];
        decorate(&mut sessions, Mode::Found, 30.0, |id| id == "s1");
        assert!(sessions[0].sentence.is_none(), "stopped from the island");
    }

    #[test]
    fn the_agents_line_wins_over_the_recap_and_the_recap_over_the_reply() {
        let recap = "Fixing the login. Next: check the old links.";
        let mut session = ended(Some("Done with it.\n\nTL;DR: Login fixed."));
        session.recap = Some(recap.into());
        let own = decorated(session, Mode::Found, 30.0).sentence.unwrap();
        assert_eq!(
            (own.said.as_deref(), own.source),
            (Some("Login fixed."), Source::Agent)
        );
        assert_eq!(own.lines, ["TL;DR: Login fixed."]);
        let mut session = ended(Some(ASKING));
        session.recap = Some(recap.into());
        let shown = decorated(session, Mode::Found, 30.0);
        let sentence = shown.sentence.unwrap();
        assert_eq!(
            (sentence.said.as_deref(), sentence.source),
            (Some(recap), Source::Recap)
        );
        assert_eq!(
            sentence.ask.as_deref(),
            Some("Should the old links redirect too?"),
            "the reply's question stays with a recap that puts none"
        );
        let mut session = ended(None);
        session.recap = Some(recap.into());
        assert!(decorated(session, Mode::Found, 30.0).sentence.is_some());
    }

    #[test]
    fn a_recap_is_of_the_turn_it_followed() {
        assert!(recap_holds(30.0, Some(10.0), Some(20.0)));
        assert!(
            !recap_holds(30.0, Some(40.0), Some(20.0)),
            "the next prompt came first"
        );
        assert!(
            !recap_holds(30.0, Some(25.0), Some(50.0)),
            "written while the next turn ran"
        );
        assert!(!recap_holds(30.0, Some(10.0), None));
    }

    #[test]
    fn a_question_nobody_saw_outlasts_a_finished_turn() {
        let mut idle = ended(Some(ASKING));
        idle.phase = SessionPhase::Idle;
        let later = decorated(idle.clone(), Mode::Found, 20.0 + 3600.0);
        assert_eq!(
            (later.phase, later.phase_since),
            (SessionPhase::Finished, 20.0)
        );
        let mut seen = idle.clone();
        seen.looked_at = Some(25.0);
        let seen = decorated(seen, Mode::Found, 20.0 + 3600.0);
        assert_eq!(seen.phase, SessionPhase::Idle);
        assert!(
            seen.sentence.is_some(),
            "its sentence stays until the next turn"
        );
        assert_eq!(
            decorated(idle.clone(), Mode::Found, 20.0 + 90_000.0).phase,
            SessionPhase::Idle
        );
        idle.last_text = Some("Fixed the login redirect.".into());
        assert_eq!(decorated(idle, Mode::Found, 30.0).phase, SessionPhase::Idle);
    }

    #[test]
    fn a_question_sorts_below_requests_and_above_finished_turns() {
        let mut asking = ended(Some(ASKING));
        asking.id = "asks".into();
        let mut done = ended(Some("Fixed it."));
        done.id = "done".into();
        let mut sessions = vec![
            done,
            session("works", SessionPhase::Generating, 20.0, "web"),
            asking,
            session("waits", SessionPhase::WaitingPermission, 20.0, "web"),
        ];
        decorate(&mut sessions, Mode::Found, 30.0, |_| false);
        let order: Vec<String> = crate::sessions::models::sorted(sessions)
            .into_iter()
            .map(|s| s.id)
            .collect();
        assert_eq!(order, ["waits", "asks", "works", "done"]);
    }

    #[test]
    fn long_words_are_cut_at_a_word() {
        let cut = clip(&"word ".repeat(200));
        assert!(
            cut.ends_with("word…") && cut.chars().count() <= LIMIT,
            "{cut}"
        );
        let run = clip(&"語".repeat(900));
        assert_eq!(run.chars().count(), LIMIT, "no word to cut at");
    }
}
