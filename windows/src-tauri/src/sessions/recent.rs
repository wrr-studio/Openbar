// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Recent (#332): sessions that ended in the last days, read from the
//! agents' own files, and what brings one back.
//!
//! Claude Code keeps a transcript per session in
//! `<config folder>/projects/<folder>/<session id>.jsonl`; Codex a rollout in
//! `$CODEX_HOME/sessions/YYYY/MM/DD/rollout-…-<thread id>.jsonl` and thread
//! names in `$CODEX_HOME/session_index.jsonl`. Grok CLI keeps a folder per
//! session in `~/.grok/sessions/<folder>/<session id>/`, whose `summary.json`
//! says it all (#602). Only the start and the end of
//! each file are read (transcripts reach hundreds of megabytes), and nothing
//! in those folders is ever written: the island only opens them to read.
//!
//! Privacy is the island's own: without previews, no prompt text and no
//! title an agent made from one (Claude Code's `ai-title`, Codex's thread
//! names) is even taken from the file. A name the person gave a session
//! (`claude -n`, `/rename`: `custom-title`) shows either way.

use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::time::SystemTime;

use serde::Serialize;
use serde_json::{Map, Value};

use super::models::Time;

/// How much of a file's start is read: where it worked and its first prompt.
pub const HEAD_BYTES: u64 = 64 * 1024;
/// How much of a file's end is read: when and how it ended, and its names.
pub const TAIL_BYTES: u64 = 256 * 1024;
/// The longest a first prompt shown as a title runs.
pub const TITLE_LIMIT: usize = 120;
/// Days Recent can reach back, and its default.
pub const MAX_DAYS: u32 = 90;
pub const DEFAULT_DAYS: u32 = 14;
/// What a Codex thread the island ran through Codex's app server says it came from.
pub const ISLAND_ORIGINATOR: &str = "openbar";

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Agent {
    Claude,
    Codex,
    Grok,
}

impl Agent {
    pub fn key(self) -> &'static str {
        match self {
            Agent::Claude => "claude",
            Agent::Codex => "codex",
            Agent::Grok => "grok",
        }
    }
}

/// How a session ended, as its own file tells it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Ending {
    /// Its last turn came to an end.
    Finished,
    /// The person stopped its last turn.
    Stopped,
    /// The plan's usage limit stopped it.
    Limit,
    /// Closed mid-turn, or nothing says.
    #[default]
    Unknown,
}

/// Whether the folder it worked in is still there.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Folder {
    Ok,
    /// A worktree inside a repository that is still there (#162): it can be made again.
    WorktreeGone,
    Missing,
}

/// What one session's file says.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Facts {
    pub id: String,
    /// Where it worked last: a resumed session moves to the folder it was resumed in.
    pub cwd: Option<String>,
    pub branch: Option<String>,
    pub started: Option<Time>,
    pub ended: Option<Time>,
    /// A name the person gave it.
    pub user_title: Option<String>,
    /// A title the agent made from the conversation (previews only).
    pub agent_title: Option<String>,
    /// The first thing the person said (previews only).
    pub first_prompt: Option<String>,
    /// The person said something: sessions only opened and closed again are left out.
    pub prompted: bool,
    /// Someone typed to it, rather than a script (`claude -p`, `codex exec`).
    pub interactive: bool,
    /// A subagent's or a side conversation's file.
    pub side: bool,
    pub ending: Ending,
    pub resets_at: Option<Time>,
    /// Codex: the client that started it (`codex-tui`, the island's `openbar`).
    pub originator: Option<String>,
}

/// A row of Recent, as the island shows it.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Recent {
    pub key: String,
    pub id: String,
    pub provider: Agent,
    /// The Claude Code config folder, or `CODEX_HOME`.
    pub home: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub account_label: Option<String>,
    pub cwd: String,
    pub project: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub branch: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    pub started_at: Time,
    pub ended_at: Time,
    pub ending: Ending,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub resets_at: Option<Time>,
    pub folder: Folder,
    pub can_background: bool,
    pub can_fork: bool,
}

// MARK: Reading a file

/// The file's first `HEAD_BYTES` and, when it is longer, its last
/// `TAIL_BYTES` (never overlapping the head), each cut to whole lines.
pub fn head_and_tail(path: &Path) -> std::io::Result<(Vec<u8>, Vec<u8>)> {
    let mut file = File::open(path)?;
    let length = file.metadata()?.len();
    let mut head = Vec::new();
    (&mut file).take(HEAD_BYTES).read_to_end(&mut head)?;
    if length <= HEAD_BYTES {
        return Ok((head, Vec::new()));
    }
    // A line the head cut is read again whole by neither: it is dropped.
    if let Some(end) = head.iter().rposition(|b| *b == b'\n') {
        head.truncate(end + 1);
    }
    let start = length.saturating_sub(TAIL_BYTES).max(HEAD_BYTES);
    file.seek(SeekFrom::Start(start))?;
    let mut tail = Vec::new();
    file.take(length - start).read_to_end(&mut tail)?;
    // The tail starts mid-line unless it starts where the head ended.
    if let Some(first) = tail.iter().position(|b| *b == b'\n') {
        tail.drain(..=first);
    } else {
        tail.clear();
    }
    Ok((head, tail))
}

/// The JSON objects of whole lines, in order; anything else is skipped.
pub fn records(data: &[u8]) -> impl Iterator<Item = Map<String, Value>> + '_ {
    data.split(|b| *b == b'\n').filter_map(|line| {
        let line = line.strip_suffix(b"\r").unwrap_or(line);
        if line.is_empty() {
            return None;
        }
        match serde_json::from_slice::<Value>(line) {
            Ok(Value::Object(map)) => Some(map),
            _ => None,
        }
    })
}

fn text(value: Option<&Value>) -> Option<&str> {
    value
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|t| !t.is_empty())
}

/// A prompt as a one-line title.
pub fn one_line(text: &str) -> String {
    let joined = text.split_whitespace().collect::<Vec<_>>().join(" ");
    if joined.chars().count() <= TITLE_LIMIT {
        return joined;
    }
    let mut cut: String = joined.chars().take(TITLE_LIMIT - 1).collect();
    cut.push('…');
    cut
}

/// Words the person typed, not what a tool or Claude Code itself put in the
/// person's turn: tags (`<command-name>`, `<local-command-stdout>`,
/// `<system-reminder>`), caveats, or the mark of a stopped turn.
fn typed(text: &str) -> bool {
    let t = text.trim_start();
    !t.is_empty() && !t.starts_with('<') && !t.starts_with("Caveat:") && !is_interruption(t)
}

fn is_interruption(text: &str) -> bool {
    text.trim_start()
        .starts_with("[Request interrupted by user")
}

// MARK: Claude Code

/// What a Claude Code transcript's start and end say. `previews` decides
/// whether prompt text and the agent's own title are taken at all.
pub fn claude_facts(id: &str, head: &[u8], tail: &[u8], previews: bool) -> Facts {
    let mut facts = Facts {
        id: id.to_owned(),
        ..Facts::default()
    };
    let mut entry_points = 0;
    let mut scripted = 0;
    let mut first_turn_seen = false;
    for record in records(head).chain(records(tail)) {
        let at = super::transcript::timestamp(record.get("timestamp"));
        if let Some(at) = at {
            facts.started = Some(facts.started.map_or(at, |s| s.min(at)));
            facts.ended = Some(facts.ended.map_or(at, |e| e.max(at)));
        }
        if let Some(cwd) = text(record.get("cwd")) {
            facts.cwd = Some(cwd.to_owned());
        }
        if let Some(branch) = text(record.get("gitBranch")).filter(|b| *b != "HEAD") {
            facts.branch = Some(branch.to_owned());
        }
        if let Some(point) = text(record.get("entrypoint")) {
            entry_points += 1;
            if point.starts_with("sdk") {
                scripted += 1;
            }
        }
        match text(record.get("type")).unwrap_or("") {
            "custom-title" => {
                if let Some(name) = text(record.get("customTitle")) {
                    facts.user_title = Some(one_line(name));
                }
            }
            "ai-title" if previews => {
                if let Some(title) = text(record.get("aiTitle")) {
                    facts.agent_title = Some(one_line(title));
                }
            }
            "user" => {
                if record.get("isMeta").and_then(Value::as_bool) == Some(true) {
                    continue;
                }
                if !first_turn_seen {
                    first_turn_seen = true;
                    facts.side = record.get("isSidechain").and_then(Value::as_bool) == Some(true);
                }
                claude_user(&record, previews, &mut facts);
            }
            "assistant" => {
                if !first_turn_seen {
                    first_turn_seen = true;
                    facts.side = record.get("isSidechain").and_then(Value::as_bool) == Some(true);
                }
                if let Some(stop) = super::transcript::limit_stop(&record, at.unwrap_or(0.0)) {
                    facts.ending = Ending::Limit;
                    facts.resets_at = stop.resets_at;
                } else if record.get("isApiErrorMessage").and_then(Value::as_bool) == Some(true) {
                    facts.ending = Ending::Unknown;
                } else {
                    let reason = record
                        .get("message")
                        .and_then(|m| m.get("stop_reason"))
                        .and_then(Value::as_str);
                    facts.ending = match reason {
                        Some("end_turn") | Some("stop_sequence") | Some("max_tokens") => {
                            Ending::Finished
                        }
                        _ => Ending::Unknown,
                    };
                }
            }
            _ => {}
        }
    }
    // Files from before entry points were written count as typed in.
    facts.interactive = entry_points == 0 || scripted < entry_points;
    facts
}

fn claude_user(record: &Map<String, Value>, previews: bool, facts: &mut Facts) {
    let content = record.get("message").and_then(|m| m.get("content"));
    let mut said: Vec<&str> = Vec::new();
    let mut results = false;
    match content {
        Some(Value::String(s)) => said.push(s),
        Some(Value::Array(items)) => {
            for item in items {
                match item.get("type").and_then(Value::as_str) {
                    Some("text") => {
                        if let Some(t) = item.get("text").and_then(Value::as_str) {
                            said.push(t);
                        }
                    }
                    Some("tool_result") => results = true,
                    _ => {}
                }
            }
        }
        _ => {}
    }
    if said.iter().any(|t| is_interruption(t)) {
        facts.ending = Ending::Stopped;
        return;
    }
    if results {
        // A tool's answer: the turn goes on.
        facts.ending = Ending::Unknown;
        return;
    }
    if let Some(prompt) = said.into_iter().find(|t| typed(t)) {
        facts.prompted = true;
        facts.ending = Ending::Unknown;
        facts.resets_at = None;
        if previews && facts.first_prompt.is_none() {
            facts.first_prompt = Some(one_line(prompt));
        }
    }
}

// MARK: Codex

/// What a Codex rollout's start and end say.
pub fn codex_facts(head: &[u8], tail: &[u8], previews: bool) -> Facts {
    let mut facts = Facts::default();
    let mut meta_seen = false;
    for record in records(head).chain(records(tail)) {
        let at = super::transcript::timestamp(record.get("timestamp"));
        if let Some(at) = at {
            facts.started = Some(facts.started.map_or(at, |s| s.min(at)));
            facts.ended = Some(facts.ended.map_or(at, |e| e.max(at)));
        }
        let payload = record.get("payload").and_then(Value::as_object);
        match text(record.get("type")).unwrap_or("") {
            "session_meta" if !meta_seen => {
                meta_seen = true;
                let Some(meta) = payload else { continue };
                facts.id = text(meta.get("id")).unwrap_or("").to_owned();
                facts.cwd = text(meta.get("cwd")).map(str::to_owned);
                facts.branch = meta
                    .get("git")
                    .and_then(|g| text(g.get("branch")))
                    .map(str::to_owned);
                facts.originator = text(meta.get("originator")).map(str::to_owned);
                if let Some(start) = super::transcript::timestamp(meta.get("timestamp")) {
                    facts.started = Some(start);
                }
                // `codex exec` and subagents' threads are no one's conversation to pick up.
                let source = meta.get("source");
                let scripted = match source {
                    Some(Value::String(s)) => s == "exec" || s == "mcp",
                    Some(Value::Object(_)) => true,
                    _ => false,
                } || facts.originator.as_deref() == Some("codex_exec");
                facts.interactive = !scripted;
                facts.side = text(meta.get("thread_source")).is_some_and(|s| s != "user")
                    || meta.get("parent_thread_id").is_some_and(|p| !p.is_null());
            }
            "turn_context" => {
                if let Some(cwd) = payload.and_then(|p| text(p.get("cwd"))) {
                    facts.cwd = Some(cwd.to_owned());
                }
            }
            "response_item" => {
                let Some(item) = payload else { continue };
                if text(item.get("type")) != Some("message")
                    || text(item.get("role")) != Some("user")
                {
                    continue;
                }
                let content = item.get("content").and_then(Value::as_array);
                // Pictures alone are a prompt too (#597), one with no words for a title.
                if content
                    .into_iter()
                    .flatten()
                    .any(|c| text(c.get("type")) == Some("input_image"))
                {
                    facts.prompted = true;
                    facts.ending = Ending::Unknown;
                }
                // The hint about pictures (#497) is Openbar's, never the person's words.
                let prompt = content
                    .into_iter()
                    .flatten()
                    .filter_map(|c| c.get("text").and_then(Value::as_str))
                    .find(|t| {
                        typed(t)
                            && !t.trim_start().starts_with("# AGENTS.md")
                            && !super::phone_hint::is_hint(t)
                    });
                if let Some(prompt) = prompt {
                    facts.prompted = true;
                    facts.ending = Ending::Unknown;
                    if previews && facts.first_prompt.is_none() {
                        facts.first_prompt = Some(one_line(prompt));
                    }
                }
            }
            "event_msg" => {
                let Some(event) = payload else { continue };
                match text(event.get("type")).unwrap_or("") {
                    // The prompt again, its pictures by path: the line above can be
                    // too long to read, with a photo in it.
                    "item_completed"
                        if event.get("item").and_then(|item| text(item.get("type")))
                            == Some("UserMessage") =>
                    {
                        facts.prompted = true;
                        facts.ending = Ending::Unknown;
                    }
                    "task_complete" => {
                        let error = event.get("error").filter(|e| !e.is_null());
                        let limit = error
                            .and_then(|e| text(e.get("codex_error_info")))
                            .is_some_and(|info| info == "usage_limit_exceeded");
                        facts.ending = if limit {
                            Ending::Limit
                        } else if error.is_some() {
                            Ending::Unknown
                        } else {
                            Ending::Finished
                        };
                    }
                    "turn_aborted" => facts.ending = Ending::Stopped,
                    "task_started" => facts.ending = Ending::Unknown,
                    _ => {}
                }
            }
            _ => {}
        }
    }
    facts
}

/// Codex's thread names by thread id, the last one written winning.
pub fn codex_names(index: &[u8]) -> HashMap<String, String> {
    let mut names = HashMap::new();
    for record in records(index) {
        if let (Some(id), Some(name)) = (text(record.get("id")), text(record.get("thread_name"))) {
            names.insert(id.to_owned(), one_line(name));
        }
    }
    names
}

/// The thread id at the end of a rollout's file name.
pub fn rollout_id(file: &str) -> Option<&str> {
    let stem = file.strip_prefix("rollout-")?.strip_suffix(".jsonl")?;
    // rollout-YYYY-MM-DDThh-mm-ss-<uuid>: a UUID is the last 36 characters.
    let id = stem.get(stem.len().checked_sub(36)?..)?;
    (id.len() == 36 && id.chars().filter(|c| *c == '-').count() == 4).then_some(id)
}

// MARK: Rows

/// Whether a session's folder is still there, or a worktree that can be made again.
pub fn folder_state(cwd: &str, exists: impl Fn(&Path) -> bool) -> Folder {
    if exists(Path::new(cwd)) {
        return Folder::Ok;
    }
    if super::worktree::worktree_name(cwd).is_some() {
        let root = super::worktree::repository_of(cwd);
        if !root.is_empty() && exists(Path::new(root)) {
            return Folder::WorktreeGone;
        }
    }
    Folder::Missing
}

/// The row a file's facts make, or none when Recent leaves it out.
#[allow(clippy::too_many_arguments)]
pub fn row(
    agent: Agent,
    facts: Facts,
    home: &str,
    modified: Time,
    agent_title: Option<String>,
    exists: impl Fn(&Path) -> bool,
) -> Option<Recent> {
    if facts.id.is_empty() || !facts.prompted || !facts.interactive || facts.side {
        return None;
    }
    let cwd = facts.cwd.clone()?;
    let ended = facts.ended.unwrap_or(modified).max(0.0);
    let started = facts.started.unwrap_or(ended).min(ended);
    let title = facts
        .user_title
        .clone()
        .or(facts.agent_title.clone())
        .or(agent_title)
        .or(facts.first_prompt.clone());
    let can_background = match agent {
        Agent::Claude => true,
        Agent::Codex => facts.originator.as_deref() == Some(ISLAND_ORIGINATOR),
        // Grok goes on in a terminal only.
        Agent::Grok => false,
    };
    Some(Recent {
        key: format!("{}:{}", agent.key(), facts.id),
        id: facts.id.clone(),
        provider: agent,
        home: home.to_owned(),
        account_label: None,
        project: super::models::project_name(&cwd),
        folder: folder_state(&cwd, &exists),
        cwd,
        branch: facts.branch.clone(),
        title,
        started_at: started,
        ended_at: ended,
        ending: facts.ending,
        resets_at: facts.resets_at.filter(|_| facts.ending == Ending::Limit),
        can_background,
        can_fork: true,
    })
}

/// Rows newest first; a session in two folders (an account's copy) once, the newer.
pub fn settle(rows: Vec<Recent>, live: &HashSet<String>) -> Vec<Recent> {
    let mut best: HashMap<String, Recent> = HashMap::new();
    for row in rows {
        // A hook agent's session is listed by its agent and id together.
        if live.contains(&row.id) || live.contains(&row.key) {
            continue;
        }
        match best.get(&row.key) {
            Some(kept) if kept.ended_at >= row.ended_at => {}
            _ => {
                best.insert(row.key.clone(), row);
            }
        }
    }
    let mut rows: Vec<Recent> = best.into_values().collect();
    rows.sort_by(|a, b| {
        b.ended_at
            .partial_cmp(&a.ended_at)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.key.cmp(&b.key))
    });
    rows
}

pub fn clamp_days(days: Option<f64>) -> u32 {
    match days {
        Some(d) if d.is_finite() => (d.round() as i64).clamp(1, MAX_DAYS as i64) as u32,
        _ => DEFAULT_DAYS,
    }
}

// MARK: Scanning

/// A file read before, kept while it doesn't change.
#[derive(Clone)]
struct Cached {
    length: u64,
    modified: SystemTime,
    previews: bool,
    facts: Facts,
}

/// The facts of files already read, by path.
#[derive(Default)]
pub struct Cache {
    files: HashMap<PathBuf, Cached>,
}

impl Cache {
    /// The file's facts, read again only when its length or time changed.
    fn facts(
        &mut self,
        path: &Path,
        previews: bool,
        read: impl FnOnce(&[u8], &[u8]) -> Facts,
    ) -> Option<(Facts, SystemTime)> {
        let meta = std::fs::metadata(path).ok()?;
        let modified = meta.modified().ok()?;
        if let Some(c) = self.files.get(path)
            && c.length == meta.len()
            && c.modified == modified
            && c.previews == previews
        {
            return Some((c.facts.clone(), modified));
        }
        let (head, tail) = head_and_tail(path).ok()?;
        let facts = read(&head, &tail);
        self.files.insert(
            path.to_owned(),
            Cached {
                length: meta.len(),
                modified,
                previews,
                facts: facts.clone(),
            },
        );
        Some((facts, modified))
    }

    /// Forgets files no longer in the window, so the cache stays small.
    fn keep_only(&mut self, seen: &HashSet<PathBuf>) {
        self.files.retain(|path, _| seen.contains(path));
    }
}

fn seconds(time: SystemTime) -> Time {
    time.duration_since(SystemTime::UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

/// Files under `folder` (`depth` levels down) whose names end in `.jsonl`
/// and that changed since `since`.
fn recent_files(folder: &Path, depth: usize, since: SystemTime, out: &mut Vec<PathBuf>) {
    let Ok(entries) = std::fs::read_dir(folder) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        let Ok(kind) = entry.file_type() else {
            continue;
        };
        if depth > 0 {
            if kind.is_dir() {
                recent_files(&path, depth - 1, since, out);
            }
            continue;
        }
        if !path.extension().is_some_and(|e| e == "jsonl") {
            continue;
        }
        let changed = entry.metadata().and_then(|m| m.modified());
        if changed.is_ok_and(|m| m >= since) {
            out.push(path);
        }
    }
}

/// Every Claude Code session in these config folders that changed since `since`.
pub fn scan_claude(
    homes: &[PathBuf],
    since: SystemTime,
    previews: bool,
    cache: &mut Cache,
    seen: &mut HashSet<PathBuf>,
) -> Vec<Recent> {
    let mut rows = Vec::new();
    for home in homes {
        let mut files = Vec::new();
        // projects/<folder>/<id>.jsonl; subagents sit a level deeper and are left out.
        recent_files(&home.join("projects"), 1, since, &mut files);
        for path in files {
            seen.insert(path.clone());
            let Some(id) = path.file_stem().and_then(|s| s.to_str()).map(str::to_owned) else {
                continue;
            };
            let read = |head: &[u8], tail: &[u8]| claude_facts(&id, head, tail, previews);
            let Some((facts, modified)) = cache.facts(&path, previews, read) else {
                continue;
            };
            if let Some(row) = row(
                Agent::Claude,
                facts,
                &home.to_string_lossy(),
                seconds(modified),
                None,
                |p| p.is_dir(),
            ) {
                rows.push(row);
            }
        }
    }
    rows
}

/// Every Codex thread in these homes that changed since `since`.
pub fn scan_codex(
    homes: &[PathBuf],
    since: SystemTime,
    previews: bool,
    cache: &mut Cache,
    seen: &mut HashSet<PathBuf>,
) -> Vec<Recent> {
    let mut rows = Vec::new();
    for home in homes {
        let names = if previews {
            std::fs::read(home.join("session_index.jsonl"))
                .map(|data| codex_names(&data))
                .unwrap_or_default()
        } else {
            HashMap::new()
        };
        let mut files = Vec::new();
        // sessions/YYYY/MM/DD/rollout-*.jsonl; a resumed thread's old file changes too.
        recent_files(&home.join("sessions"), 3, since, &mut files);
        for path in files {
            seen.insert(path.clone());
            let named = path
                .file_name()
                .and_then(|n| n.to_str())
                .and_then(rollout_id)
                .map(str::to_owned);
            let read = |head: &[u8], tail: &[u8]| codex_facts(head, tail, previews);
            let Some((mut facts, modified)) = cache.facts(&path, previews, read) else {
                continue;
            };
            if facts.id.is_empty()
                && let Some(id) = named
            {
                facts.id = id;
            }
            let name = names.get(&facts.id).cloned();
            if let Some(row) = row(
                Agent::Codex,
                facts,
                &home.to_string_lossy(),
                seconds(modified),
                name,
                |p| p.is_dir(),
            ) {
                rows.push(row);
            }
        }
    }
    rows
}

/// What a Grok CLI session's `summary.json` says (user guide, "Session
/// Metadata"). It keeps no first prompt and not how the session ended.
pub fn grok_facts(id: &str, data: &[u8], previews: bool) -> Facts {
    let json: Value = serde_json::from_slice(data).unwrap_or_default();
    let string = |key: &str| text(json.get(key)).map(one_line).filter(|t| !t.is_empty());
    let time = |key: &str| {
        text(json.get(key))
            .and_then(|t| chrono::DateTime::parse_from_rfc3339(t).ok())
            .map(|t| t.timestamp_millis() as f64 / 1000.0)
    };
    let kind = text(json.get("session_kind")).unwrap_or_default();
    let named = json.get("title_is_manual") == Some(&Value::Bool(true));
    let title = string("generated_title");
    Facts {
        id: id.to_owned(),
        cwd: json
            .get("info")
            .and_then(|info| text(info.get("cwd")))
            .map(str::to_owned),
        branch: string("head_branch"),
        started: time("created_at"),
        // As Grok's picker: a rename or another model bumps `updated_at` too.
        ended: time("last_active_at").or_else(|| time("updated_at")),
        user_title: title.clone().filter(|_| named),
        agent_title: title
            .or_else(|| string("session_summary"))
            .filter(|_| previews && !named),
        // `num_chat_messages` counts Grok's own opening messages too.
        prompted: json
            .get("num_messages")
            .and_then(Value::as_i64)
            .is_some_and(|n| n > 0),
        // As in Grok's own picker (`Summary::is_headless`, `is_hidden`): no
        // `grok -p` run and no subagent's session.
        interactive: kind != "headless",
        side: json
            .get("hidden")
            .and_then(Value::as_bool)
            .unwrap_or(kind.starts_with("subagent")),
        ..Default::default()
    }
}

/// Every Grok CLI session in this folder that changed since `since`.
pub fn scan_grok(
    home: &Path,
    since: SystemTime,
    previews: bool,
    cache: &mut Cache,
    seen: &mut HashSet<PathBuf>,
) -> Vec<Recent> {
    let mut rows = Vec::new();
    let folders = |path: &Path| -> Vec<PathBuf> {
        std::fs::read_dir(path)
            .into_iter()
            .flatten()
            .flatten()
            .filter(|e| e.file_type().is_ok_and(|t| t.is_dir()))
            .map(|e| e.path())
            .collect()
    };
    for project in folders(&home.join("sessions")) {
        for session in folders(&project) {
            let summary = session.join("summary.json");
            let changed = std::fs::metadata(&summary).and_then(|m| m.modified());
            if !changed.is_ok_and(|m| m >= since) {
                continue;
            }
            let Some(id) = session.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            seen.insert(summary.clone());
            // Small enough to be the head whole; a longer one is not read.
            let read = |head: &[u8], tail: &[u8]| {
                if tail.is_empty() {
                    grok_facts(id, head, previews)
                } else {
                    Facts::default()
                }
            };
            let Some((facts, modified)) = cache.facts(&summary, previews, read) else {
                continue;
            };
            rows.extend(row(
                Agent::Grok,
                facts,
                &home.to_string_lossy(),
                seconds(modified),
                None,
                |p| p.is_dir(),
            ));
        }
    }
    rows
}

/// Everything Recent lists: sessions of these folders that ended in the last
/// `days` days and aren't running now (`live`).
#[allow(clippy::too_many_arguments)]
pub fn scan(
    claude_homes: &[PathBuf],
    codex_homes: &[PathBuf],
    grok_home: &Path,
    days: u32,
    previews: bool,
    live: &HashSet<String>,
    cache: &mut Cache,
    now: SystemTime,
) -> Vec<Recent> {
    let window = std::time::Duration::from_secs(u64::from(days.clamp(1, MAX_DAYS)) * 86_400);
    let since = now.checked_sub(window).unwrap_or(SystemTime::UNIX_EPOCH);
    let mut seen = HashSet::new();
    let mut rows = scan_claude(claude_homes, since, previews, cache, &mut seen);
    rows.extend(scan_codex(codex_homes, since, previews, cache, &mut seen));
    rows.extend(scan_grok(grok_home, since, previews, cache, &mut seen));
    cache.keep_only(&seen);
    let floor = seconds(since);
    settle(
        rows.into_iter().filter(|r| r.ended_at >= floor).collect(),
        live,
    )
}

// MARK: Bringing one back

/// What a press asks for.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    /// In the person's terminal.
    Terminal,
    /// With no terminal: `claude --bg`, or Codex's app server.
    Background,
    /// A new session from this one's history.
    Fork,
}

impl Mode {
    pub fn from_key(key: &str) -> Option<Self> {
        match key {
            "terminal" => Some(Mode::Terminal),
            "background" => Some(Mode::Background),
            "fork" => Some(Mode::Fork),
            _ => None,
        }
    }
}

/// The agent's arguments for a mode. `fork_worktree` names the new worktree
/// a Claude Code fork gets when the session had one of its own.
pub fn arguments(
    agent: Agent,
    id: &str,
    mode: Mode,
    fork_worktree: Option<&str>,
    prompt: Option<&str>,
) -> Vec<String> {
    let mut list: Vec<String> = Vec::new();
    match (agent, mode) {
        (Agent::Claude, Mode::Terminal) => list.extend(["--resume".into(), id.into()]),
        // No other flag: a session that ran in the background before keeps its
        // saved options, and any flag makes Claude Code start a copy instead.
        (Agent::Claude, Mode::Background) => {
            list.extend(["--bg".into(), "--resume".into(), id.into()]);
            if let Some(prompt) = prompt.map(str::trim).filter(|p| !p.is_empty()) {
                list.extend(["--".into(), prompt.into()]);
            }
        }
        (Agent::Claude, Mode::Fork) => {
            list.extend(["--resume".into(), id.into(), "--fork-session".into()]);
            if let Some(name) = fork_worktree {
                list.extend(["--worktree".into(), name.into()]);
            }
        }
        (Agent::Codex, Mode::Terminal) => list.extend(["resume".into(), id.into()]),
        (Agent::Codex, Mode::Fork) => list.extend(["fork".into(), id.into()]),
        // Codex's background goes through its app server, not a command line.
        (Agent::Codex, Mode::Background) => {}
        (Agent::Grok, Mode::Terminal) => list.push(format!("--resume={id}")),
        (Agent::Grok, Mode::Fork) => {
            list.extend([format!("--resume={id}"), "--fork-session".into()]);
        }
        (Agent::Grok, Mode::Background) => {}
    }
    list
}

/// Text quoted for a POSIX shell.
pub fn posix_quote(text: &str) -> String {
    if !text.is_empty()
        && text
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || "-_./:=@%+,".contains(c))
    {
        return text.to_owned();
    }
    format!("'{}'", text.replace('\'', r"'\''"))
}

/// Text quoted for PowerShell: single quotes, a quote doubled.
pub fn powershell_quote(text: &str) -> String {
    format!("'{}'", text.replace('\'', "''"))
}

/// What a person types to bring it back by hand: into the folder, the
/// account's folder when it isn't the usual one, then the agent.
pub fn command_line(
    agent: Agent,
    id: &str,
    folder: &str,
    variable: Option<(&str, &str)>,
    windows: bool,
) -> String {
    let program = agent.key();
    let arguments = arguments(agent, id, Mode::Terminal, None, None);
    if windows {
        let mut line = format!("Set-Location -LiteralPath {}; ", powershell_quote(folder));
        if let Some((name, value)) = variable {
            line.push_str(&format!("$env:{name} = {}; ", powershell_quote(value)));
        }
        line.push_str(program);
        for a in &arguments {
            line.push(' ');
            line.push_str(&powershell_quote(a));
        }
        return line;
    }
    let mut line = format!("cd {} && ", posix_quote(folder));
    if let Some((name, value)) = variable {
        line.push_str(&format!("{name}={} ", posix_quote(value)));
    }
    line.push_str(program);
    for a in &arguments {
        line.push(' ');
        line.push_str(&posix_quote(a));
    }
    line
}

/// The usual Codex home, `~/.codex`, which needs no variable.
pub fn is_usual_codex_home(home: &Path, user: &Path) -> bool {
    super::accounts::canonical(home) == super::accounts::canonical(&user.join(".codex"))
}

#[cfg(test)]
#[path = "recent/tests.rs"]
mod tests;
