// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Goose, Block's open-source agent (#313): its CLI (`goose session`, `goose
//! run`), its desktop app (which runs `goose serve`) and `goose acp` for
//! editors keep every session in one store, `sessions/sessions.db` in
//! Goose's data folder, a message at a time. A tool Goose asks about is a
//! message of its own there (`toolConfirmation`, under the tool call's id)
//! until the person's answer lands beside it. So the island reads the store
//! and puts nothing into Goose: its hooks run through `sh` on every system
//! (missing on most Windows computers), fire before Goose decides to ask,
//! and say nothing when the person stops a turn either. As AgentGoose.swift.
//!
//! The store names no process, so a session is matched to the `goose`
//! process that runs it: a CLI by its folder and when it started (or the
//! session it was told to resume), the app's and an editor's sessions to
//! their `goose serve` or `goose acp`.
//!
//! The CLI's dialog is a menu whose first choice, Allow, is picked: Return
//! allows, arrows down reach Always Allow and Deny. Its prompt takes a reply
//! and Return. The app and editors ask in their own windows.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

use serde_json::{Map, Value};

use super::hook_agents::{AgentEvent, Kind};
use super::hook_message::Decision;
use super::models::{ContentPolicy, Permission, Provider, Time, ToolUse};
use crate::hosts::Key;

/// Where a session is answered.
pub const CLI_CLIENT: &str = "cli";
pub const DESKTOP_CLIENT: &str = "desktop";
pub const EDITOR_CLIENT: &str = "acp";

/// A turn the store shows open but that wrote nothing for this long, with
/// no command running under Goose, was stopped by the person: Goose writes
/// nothing then.
pub const STOPPED_AFTER: f64 = 5.0 * 60.0;
/// The app and an editor keep many sessions open: one quiet this long
/// leaves the list, as Cursor's conversations do.
pub const QUIET_FOR: f64 = 30.0 * 60.0;

// MARK: Places

fn non_empty(value: Option<String>) -> Option<String> {
    value.filter(|v| !v.is_empty())
}

/// Goose's data folder: `<GOOSE_PATH_ROOT>/data`, else `Block\goose\data` in
/// `%APPDATA%` on Windows and `goose` in the XDG data folder elsewhere.
pub fn data_folder(home: &Path, env: &dyn Fn(&str) -> Option<String>) -> PathBuf {
    if let Some(root) = non_empty(env("GOOSE_PATH_ROOT")).filter(|r| Path::new(r).is_absolute()) {
        return PathBuf::from(root).join("data");
    }
    if cfg!(windows) {
        let roaming = non_empty(env("APPDATA"))
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join("AppData").join("Roaming"));
        return roaming.join("Block").join("goose").join("data");
    }
    if let Some(xdg) = non_empty(env("XDG_DATA_HOME")).filter(|x| Path::new(x).is_absolute()) {
        return PathBuf::from(xdg).join("goose");
    }
    home.join(".local").join("share").join("goose")
}

pub fn database(home: &Path, env: &dyn Fn(&str) -> Option<String>) -> PathBuf {
    data_folder(home, env).join("sessions").join("sessions.db")
}

pub fn process_env(name: &str) -> Option<String> {
    std::env::var(name).ok()
}

// MARK: Store

/// A session as Goose's store has it.
#[derive(Clone, Debug, PartialEq)]
pub struct Record {
    pub id: String,
    pub name: Option<String>,
    /// `user` for the CLI's, `acp` for the app's and editors'.
    pub kind: String,
    pub cwd: String,
    pub model: Option<String>,
    pub created: Option<Time>,
    pub updated: Option<Time>,
}

impl Record {
    pub fn is_cli(&self) -> bool {
        self.kind == "user"
    }

    /// The name worth showing: not one of Goose's placeholders.
    pub fn title(&self) -> Option<String> {
        let name = self.name.as_deref()?.trim();
        (!name.is_empty()
            && ![
                "CLI Session",
                "ACP Session",
                "New Chat",
                "New session",
                "New Session",
            ]
            .contains(&name))
        .then(|| name.to_owned())
    }
}

/// A row of the store's `messages`.
#[derive(Clone, Debug, PartialEq)]
pub struct Message {
    pub row: i64,
    pub role: String,
    pub content: String,
    pub metadata: Option<String>,
    pub at: Option<Time>,
}

/// Goose's ids (`20261202_3`, a UUID for some): letters, digits, `_` and
/// `-` only, so one can sit in a query as it is.
pub fn is_session_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 128
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

/// The store's times: SQLite's `YYYY-MM-DD HH:MM:SS` in UTC, or RFC 3339.
pub fn date(text: &str) -> Option<Time> {
    let text = text.trim();
    let (day, clock) = text.split_once([' ', 'T'])?;
    let mut parts = day.split('-').map(|p| p.parse::<i64>().ok());
    let (y, m, d) = (parts.next()??, parts.next()??, parts.next()??);
    let clock = clock.trim_end_matches('Z');
    let clock = clock.split(['+']).next()?;
    let mut parts = clock.split(':');
    let h: i64 = parts.next()?.parse().ok()?;
    let min: i64 = parts.next()?.parse().ok()?;
    let sec: f64 = parts.next().unwrap_or("0").parse().ok()?;
    // Days from the civil date (Howard Hinnant's algorithm).
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    Some((days * 86_400 + h * 3600 + min * 60) as f64 + sec)
}

/// The sessions used last, the person's own (not a subagent's, a
/// schedule's or the terminal integration's).
pub fn records(database: &Path) -> Vec<Record> {
    let sql = "SELECT id, name, session_type, working_dir, created_at, updated_at, model_config_json \
               FROM sessions WHERE session_type IN ('user', 'acp') AND archived_at IS NULL \
               ORDER BY updated_at DESC LIMIT 100";
    db::rows(database, sql, &|row| {
        let id = row.text(0)?;
        let model = row
            .text(6)
            .and_then(|m| serde_json::from_str::<Value>(&m).ok())
            .and_then(|m| m.get("model_name")?.as_str().map(str::to_owned))
            .filter(|m| !m.is_empty());
        Some(Record {
            id,
            name: row.text(1),
            kind: row.text(2).unwrap_or_else(|| "user".into()),
            cwd: row.text(3).unwrap_or_default(),
            model,
            created: row.text(4).and_then(|t| date(&t)),
            updated: row.text(5).and_then(|t| date(&t)),
        })
    })
}

/// The session's last messages, oldest first.
pub fn messages(database: &Path, session: &str) -> Vec<Message> {
    if !is_session_id(session) {
        return Vec::new();
    }
    let sql = format!(
        "SELECT id, role, content_json, metadata_json, created_timestamp FROM messages \
         WHERE session_id = '{session}' ORDER BY id DESC LIMIT 400"
    );
    let mut out = db::rows(database, &sql, &|row| {
        let seconds = row.int(4);
        Some(Message {
            row: row.int(0),
            role: row.text(1).unwrap_or_default(),
            content: row.text(2).unwrap_or_else(|| "[]".into()),
            metadata: row.text(3),
            at: (seconds > 0).then_some(seconds as f64),
        })
    });
    out.reverse();
    out
}

/// Each listed session's newest message, so a session is read again only
/// once it changed.
pub fn newest(database: &Path, sessions: &[String]) -> HashMap<String, i64> {
    let ids: Vec<String> = sessions
        .iter()
        .filter(|s| is_session_id(s))
        .map(|s| format!("'{s}'"))
        .collect();
    if ids.is_empty() {
        return HashMap::new();
    }
    let sql = format!(
        "SELECT session_id, MAX(id) FROM messages WHERE session_id IN ({}) GROUP BY session_id",
        ids.join(",")
    );
    db::rows(database, &sql, &|row| Some((row.text(0)?, row.int(1))))
        .into_iter()
        .collect()
}

#[cfg(any(windows, target_os = "linux"))]
pub(crate) mod db {
    #[cfg(target_os = "linux")]
    use crate::linux::sqlite::{
        sqlite3_busy_timeout, sqlite3_close, sqlite3_column_int64, sqlite3_column_text,
        sqlite3_finalize, sqlite3_open_v2, sqlite3_prepare_v2, sqlite3_step,
    };
    #[cfg_attr(target_os = "linux", allow(unused_imports))]
    use std::ffi::{CStr, CString, c_char, c_int, c_void};
    use std::path::Path;
    #[cfg(windows)]
    #[link(name = "winsqlite3")]
    unsafe extern "C" {
        fn sqlite3_open_v2(
            path: *const c_char,
            db: *mut *mut c_void,
            flags: c_int,
            vfs: *const c_char,
        ) -> c_int;
        fn sqlite3_close(db: *mut c_void) -> c_int;
        fn sqlite3_busy_timeout(db: *mut c_void, ms: c_int) -> c_int;
        fn sqlite3_prepare_v2(
            db: *mut c_void,
            sql: *const c_char,
            len: c_int,
            statement: *mut *mut c_void,
            tail: *mut *const c_char,
        ) -> c_int;
        fn sqlite3_step(statement: *mut c_void) -> c_int;
        fn sqlite3_finalize(statement: *mut c_void) -> c_int;
        fn sqlite3_column_text(statement: *mut c_void, column: c_int) -> *const c_char;
        fn sqlite3_column_int64(statement: *mut c_void, column: c_int) -> i64;
    }
    struct Db(*mut c_void);
    impl Drop for Db {
        fn drop(&mut self) {
            unsafe {
                sqlite3_close(self.0);
            }
        }
    }
    struct Statement(*mut c_void);
    impl Drop for Statement {
        fn drop(&mut self) {
            unsafe {
                sqlite3_finalize(self.0);
            }
        }
    }

    /// One row of a query.
    pub struct Row(*mut c_void);
    impl Row {
        pub fn text(&self, column: c_int) -> Option<String> {
            unsafe {
                let value = sqlite3_column_text(self.0, column);
                if value.is_null() {
                    return None;
                }
                let value = CStr::from_ptr(value).to_string_lossy().into_owned();
                (!value.is_empty()).then_some(value)
            }
        }
        pub fn int(&self, column: c_int) -> i64 {
            unsafe { sqlite3_column_int64(self.0, column) }
        }
    }

    pub fn rows<T>(database: &Path, sql: &str, row: &dyn Fn(&Row) -> Option<T>) -> Vec<T> {
        let mut out = Vec::new();
        if !database.is_file() {
            return out;
        }
        let (Ok(path), Ok(sql)) = (
            CString::new(database.to_string_lossy().as_bytes()),
            CString::new(sql),
        ) else {
            return out;
        };
        unsafe {
            let mut pointer = std::ptr::null_mut();
            // READONLY: Goose's own writes are never in the way.
            let result = sqlite3_open_v2(path.as_ptr(), &mut pointer, 1, std::ptr::null());
            if pointer.is_null() {
                return out;
            }
            let db = Db(pointer);
            if result != 0 {
                return out;
            }
            sqlite3_busy_timeout(db.0, 300);
            let mut pointer = std::ptr::null_mut();
            let result =
                sqlite3_prepare_v2(db.0, sql.as_ptr(), -1, &mut pointer, std::ptr::null_mut());
            if pointer.is_null() {
                return out;
            }
            let statement = Statement(pointer);
            if result != 0 {
                return out;
            }
            // SQLITE_ROW is 100.
            while sqlite3_step(statement.0) == 100 {
                if let Some(value) = row(&Row(statement.0)) {
                    out.push(value);
                }
            }
        }
        out
    }
}

/// The Mac build is only for designing: it reads no store.
#[cfg(not(any(windows, target_os = "linux")))]
pub(crate) mod db {
    use std::path::Path;
    pub struct Row;
    impl Row {
        pub fn text(&self, _column: i32) -> Option<String> {
            None
        }
        pub fn int(&self, _column: i32) -> i64 {
            0
        }
    }
    pub fn rows<T>(_database: &Path, _sql: &str, _row: &dyn Fn(&Row) -> Option<T>) -> Vec<T> {
        Vec::new()
    }
}

// MARK: Conversation

/// A tool call in the conversation.
#[derive(Clone, Debug, PartialEq)]
pub struct Call {
    pub id: String,
    pub name: String,
    pub input: Map<String, Value>,
    pub at: Option<Time>,
}

/// A tool call Goose asks the person about.
#[derive(Clone, Debug, PartialEq)]
pub struct Confirmation {
    pub id: String,
    pub tool: String,
    pub input: Map<String, Value>,
    /// Goose's own warning, when its security check flagged the call; its
    /// dialog then offers no Always Allow.
    pub warning: Option<String>,
    pub at: Option<Time>,
}

/// What the conversation's last messages say.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Transcript {
    pub calls: Vec<Call>,
    pub finished: HashSet<String>,
    pub failed: HashSet<String>,
    /// Asked about, and not answered yet.
    pub asked: Option<Confirmation>,
    /// An extension asks the person for something only Goose can show.
    pub elicitation: Option<String>,
    /// The row of the person's last message, and what it said.
    pub prompt_row: i64,
    pub last_user: Option<String>,
    pub last_text: Option<String>,
    /// A turn the person started that hasn't ended with the agent's answer.
    pub turn_open: bool,
    /// When the conversation last changed.
    pub last_at: Option<Time>,
    pub newest: i64,
}

fn arguments(value: Option<&Value>) -> Map<String, Value> {
    match value {
        Some(Value::Object(map)) => map.clone(),
        Some(Value::String(text)) => serde_json::from_str(text).unwrap_or_default(),
        _ => Map::new(),
    }
}

pub fn transcript(messages: &[Message]) -> Transcript {
    let mut out = Transcript::default();
    let mut confirmations: HashMap<String, Confirmation> = HashMap::new();
    let mut answered: HashSet<String> = HashSet::new();
    let mut elicitations: Vec<String> = Vec::new();
    let mut elicited: HashSet<String> = HashSet::new();
    for message in messages {
        out.newest = out.newest.max(message.row);
        if let Some(at) = message.at {
            out.last_at = Some(out.last_at.map_or(at, |l| l.max(at)));
        }
        let Ok(Value::Array(parts)) = serde_json::from_str::<Value>(&message.content) else {
            continue;
        };
        if parts.is_empty() {
            continue;
        }
        let metadata = message
            .metadata
            .as_deref()
            .and_then(|m| serde_json::from_str::<Value>(m).ok());
        let visible = metadata
            .as_ref()
            .and_then(|m| m.get("userVisible")?.as_bool())
            .unwrap_or(true);
        let turn_context = metadata
            .as_ref()
            .and_then(|m| m.get("turnContext")?.as_bool())
            .unwrap_or(false);
        let mut texts: Vec<String> = Vec::new();
        let mut acts = false;
        for part in &parts {
            match part.get("type").and_then(Value::as_str) {
                Some("text") => {
                    if let Some(text) = part.get("text").and_then(Value::as_str) {
                        let text = text.trim();
                        if !text.is_empty() {
                            texts.push(text.to_owned());
                        }
                    }
                }
                Some("toolRequest") => {
                    acts = true;
                    let id = part.get("id").and_then(Value::as_str);
                    let value = part.get("toolCall").and_then(|c| c.get("value"));
                    let name = value.and_then(|v| v.get("name")).and_then(Value::as_str);
                    if let (Some(id), Some(name)) = (id, name) {
                        out.calls.push(Call {
                            id: id.to_owned(),
                            name: name.to_owned(),
                            input: arguments(value.and_then(|v| v.get("arguments"))),
                            at: message.at,
                        });
                    }
                }
                Some("toolResponse") => {
                    acts = true;
                    let Some(id) = part.get("id").and_then(Value::as_str) else {
                        continue;
                    };
                    out.finished.insert(id.to_owned());
                    let result = part.get("toolResult");
                    let error = result.and_then(|r| r.get("status")).and_then(Value::as_str)
                        == Some("error")
                        || result
                            .and_then(|r| r.get("value"))
                            .and_then(|v| v.get("isError"))
                            .and_then(Value::as_bool)
                            == Some(true);
                    if error {
                        out.failed.insert(id.to_owned());
                    }
                }
                Some("actionRequired") => {
                    acts = true;
                    let Some(data) = part.get("data") else {
                        continue;
                    };
                    let Some(id) = data.get("id").and_then(Value::as_str) else {
                        continue;
                    };
                    match data.get("actionType").and_then(Value::as_str) {
                        Some("toolConfirmation") => {
                            confirmations.insert(
                                id.to_owned(),
                                Confirmation {
                                    id: id.to_owned(),
                                    tool: data
                                        .get("toolName")
                                        .and_then(Value::as_str)
                                        .unwrap_or_default()
                                        .to_owned(),
                                    input: arguments(data.get("arguments")),
                                    warning: data
                                        .get("prompt")
                                        .and_then(Value::as_str)
                                        .filter(|p| !p.is_empty())
                                        .map(str::to_owned),
                                    at: message.at,
                                },
                            );
                        }
                        Some("toolConfirmationResponse") => {
                            answered.insert(id.to_owned());
                        }
                        Some("elicitation") => elicitations.push(id.to_owned()),
                        Some("elicitationResponse") => {
                            elicited.insert(id.to_owned());
                        }
                        _ => {}
                    }
                }
                _ => {}
            }
        }
        if message.role == "user" {
            // The person's words; Goose's own notes to the model aren't shown to them.
            if !acts && visible && !turn_context && !texts.is_empty() {
                out.prompt_row = message.row;
                out.last_user = Some(texts.join("\n"));
                out.turn_open = true;
            } else if acts {
                out.turn_open = true;
            }
        } else if message.role == "assistant" {
            if !texts.is_empty() && visible {
                out.last_text = Some(texts.join("\n"));
            }
            // An answer with nothing more to do ends the turn; a call keeps it going.
            if acts {
                out.turn_open = true;
            } else if !texts.is_empty() && out.prompt_row > 0 {
                out.turn_open = false;
            }
        }
    }
    out.asked = confirmations
        .into_values()
        .filter(|c| !answered.contains(&c.id) && !out.finished.contains(&c.id))
        .max_by(|a, b| {
            a.at.unwrap_or(f64::MIN)
                .total_cmp(&b.at.unwrap_or(f64::MIN))
        });
    out.elicitation = elicitations
        .into_iter()
        .rev()
        .find(|e| !elicited.contains(e));
    if out.asked.is_some() || out.elicitation.is_some() {
        out.turn_open = true;
    }
    out
}

// MARK: Processes

/// What a `goose` process runs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Run {
    /// `goose session`, `goose run` or plain `goose`: one session, in a
    /// terminal. `id` and `name` are the session it was told to use.
    Cli {
        resume: bool,
        id: Option<String>,
        name: Option<String>,
    },
    /// `goose serve`: the desktop app's server.
    Serve,
    /// `goose acp`: an editor's agent.
    Acp,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Process {
    pub pid: i32,
    pub run: Run,
    pub cwd: Option<String>,
    pub started: Option<Time>,
}

/// The kind of a `goose` process, from its command line (its first
/// argument the program); None for one that runs no session.
pub fn run_of(arguments: &[String]) -> Option<Run> {
    let mut command: Option<&str> = None;
    let (mut resume, mut id, mut name) = (false, None, None);
    let mut index = 1;
    let value = |flag: &str, arg: &str, index: &mut usize| -> Option<String> {
        if let Some(rest) = arg.strip_prefix(flag).and_then(|r| r.strip_prefix('=')) {
            return Some(rest.to_owned());
        }
        *index += 1;
        arguments.get(*index).cloned()
    };
    while index < arguments.len() {
        let arg = arguments[index].as_str();
        if arg == "--" {
            break;
        }
        if !arg.starts_with('-') {
            match command {
                None => command = Some(arg),
                Some("session" | "s" | "run") => {}
                Some(_) => break,
            }
        } else if arg == "-r" || arg == "--resume" {
            resume = true;
        } else if arg == "--session-id" || arg.starts_with("--session-id=") {
            id = value("--session-id", arg, &mut index);
        } else if arg == "--id" || arg.starts_with("--id=") {
            id = value("--id", arg, &mut index);
        } else if arg == "-n" || arg == "--name" || arg.starts_with("--name=") {
            name = value(if arg == "-n" { "-n" } else { "--name" }, arg, &mut index);
        } else if arg == "--path" || arg.starts_with("--path=") {
            id = value("--path", arg, &mut index).and_then(|p| {
                Path::new(&p)
                    .file_stem()
                    .map(|s| s.to_string_lossy().into_owned())
            });
        }
        index += 1;
    }
    match command {
        None | Some("session" | "s" | "run") => Some(Run::Cli { resume, id, name }),
        Some("serve") => Some(Run::Serve),
        Some("acp") => Some(Run::Acp),
        _ => None,
    }
}

/// A Windows command line split as programs split theirs: spaces outside
/// quotes part arguments; backslashes escape only quotes.
pub fn split_command_line(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut current = String::new();
    let mut quoted = false;
    let mut started = false;
    let mut chars = line.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '\\' => {
                let mut slashes = 1;
                while chars.peek() == Some(&'\\') {
                    chars.next();
                    slashes += 1;
                }
                if chars.peek() == Some(&'"') {
                    current.extend(std::iter::repeat_n('\\', slashes / 2));
                    if slashes % 2 == 1 {
                        current.push('"');
                        chars.next();
                    }
                } else {
                    current.extend(std::iter::repeat_n('\\', slashes));
                }
                started = true;
            }
            '"' => {
                quoted = !quoted;
                started = true;
            }
            ' ' | '\t' if !quoted => {
                if started {
                    out.push(std::mem::take(&mut current));
                    started = false;
                }
            }
            _ => {
                current.push(c);
                started = true;
            }
        }
    }
    if started {
        out.push(current);
    }
    out
}

/// The command line a process started with.
fn arguments_of(pid: u32) -> Vec<String> {
    #[cfg(target_os = "linux")]
    {
        std::fs::read(format!("/proc/{pid}/cmdline"))
            .map(|raw| {
                raw.split(|b| *b == 0)
                    .filter(|a| !a.is_empty())
                    .map(|a| String::from_utf8_lossy(a).into_owned())
                    .collect()
            })
            .unwrap_or_default()
    }
    #[cfg(not(target_os = "linux"))]
    {
        crate::hosts::process::metadata(pid)
            .map(|m| split_command_line(&m.command_line))
            .unwrap_or_default()
    }
}

/// Goose's processes now: those named `goose` that run sessions.
pub fn processes() -> Vec<Process> {
    let image = if cfg!(windows) { "goose.exe" } else { "goose" };
    crate::hosts::process::pids_named(image)
        .into_iter()
        .filter_map(|pid| {
            let run = run_of(&arguments_of(pid))?;
            Some(Process {
                pid: pid as i32,
                run,
                cwd: crate::hosts::process::metadata(pid)
                    .map(|m| m.cwd)
                    .filter(|c| !c.is_empty()),
                started: crate::hosts::process::started_at(pid),
            })
        })
        .collect()
}

/// The processes `pid` started.
fn children(pid: u32) -> Vec<u32> {
    #[cfg(target_os = "linux")]
    {
        let Ok(entries) = std::fs::read_dir("/proc") else {
            return Vec::new();
        };
        entries
            .filter_map(|e| e.ok()?.file_name().to_str()?.parse::<u32>().ok())
            .filter(|child| {
                std::fs::read_to_string(format!("/proc/{child}/stat"))
                    .ok()
                    .and_then(|stat| {
                        // The name in parentheses may hold spaces: the parent is the second field after it.
                        let rest = &stat[stat.rfind(')')? + 1..];
                        rest.split_whitespace().nth(1)?.parse::<u32>().ok()
                    })
                    == Some(pid)
            })
            .collect()
    }
    #[cfg(windows)]
    {
        use windows::Win32::Foundation::CloseHandle;
        use windows::Win32::System::Diagnostics::ToolHelp::{
            CreateToolhelp32Snapshot, PROCESSENTRY32W, Process32FirstW, Process32NextW,
            TH32CS_SNAPPROCESS,
        };
        let mut out = Vec::new();
        unsafe {
            let Ok(snapshot) = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) else {
                return out;
            };
            let mut entry = PROCESSENTRY32W {
                dwSize: size_of::<PROCESSENTRY32W>() as u32,
                ..Default::default()
            };
            if Process32FirstW(snapshot, &mut entry).is_ok() {
                loop {
                    if entry.th32ParentProcessID == pid {
                        out.push(entry.th32ProcessID);
                    }
                    if Process32NextW(snapshot, &mut entry).is_err() {
                        break;
                    }
                }
            }
            let _ = CloseHandle(snapshot);
        }
        out
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    {
        let _ = pid;
        Vec::new()
    }
}

/// Whether a process started a child since `since`: Goose runs a shell
/// command as one, and writes nothing until it ends. Extensions it started
/// with the session are older.
pub fn runs_child(pid: i32, since: Time) -> bool {
    children(pid as u32).into_iter().any(|child| {
        crate::hosts::process::started_at(child).is_some_and(|started| started >= since - 1.0)
    })
}

/// A folder as compared: on Windows without case or a trailing slash.
pub fn standard_path(path: &str) -> String {
    let trimmed = path.trim_end_matches(['/', '\\']);
    let trimmed = if trimmed.is_empty() { path } else { trimmed };
    if cfg!(windows) {
        trimmed.replace('/', "\\").to_lowercase()
    } else {
        std::fs::canonicalize(trimmed)
            .map(|p| p.to_string_lossy().into_owned())
            .unwrap_or_else(|_| trimmed.to_owned())
    }
}

/// Which process runs each session, and where it is answered: a CLI its
/// session (named by its command line, or the one it made in its folder as
/// it started), an editor's `goose acp` those in its folder, the app's
/// `goose serve` the rest of the app's used since it started.
pub fn owners(
    processes: &[Process],
    records: &[Record],
    now: Time,
    standard: &dyn Fn(&str) -> String,
) -> HashMap<String, (i32, &'static str)> {
    let mut out: HashMap<String, (i32, &'static str)> = HashMap::new();
    let mut by_start: Vec<&Process> = processes.iter().collect();
    by_start.sort_by(|a, b| {
        a.started
            .unwrap_or(f64::MIN)
            .total_cmp(&b.started.unwrap_or(f64::MIN))
    });
    let updated = |r: &Record| r.updated.unwrap_or(f64::MIN);
    for process in &by_start {
        let Run::Cli { resume, id, name } = &process.run else {
            continue;
        };
        let free: Vec<&Record> = records
            .iter()
            .filter(|r| r.is_cli() && !out.contains_key(&r.id))
            .collect();
        let here = process.cwd.as_deref().map(standard);
        let started = process.started.unwrap_or(f64::MIN);
        let picked = if let Some(id) = id {
            free.iter().find(|r| &r.id == id).copied()
        } else if let (Some(name), true) = (name, *resume) {
            free.iter()
                .filter(|r| r.name.as_ref() == Some(name))
                .max_by(|a, b| updated(a).total_cmp(&updated(b)))
                .copied()
        } else if *resume {
            // Goose resumes the session used last, and goes back to its folder.
            let mut recent = free.clone();
            recent.sort_by(|a, b| updated(b).total_cmp(&updated(a)));
            recent
                .iter()
                .find(|r| here.as_deref() == Some(standard(&r.cwd).as_str()))
                .or(recent.first())
                .copied()
        } else {
            // A new session is made as Goose starts, in its folder.
            free.iter()
                .filter(|r| {
                    here.as_deref() == Some(standard(&r.cwd).as_str())
                        && r.created
                            .is_some_and(|c| c >= started - 5.0 && c <= started + 120.0)
                        && (name.is_none() || r.name.as_ref() == name.as_ref())
                })
                .min_by(|a, b| {
                    a.created
                        .unwrap_or(f64::MAX)
                        .total_cmp(&b.created.unwrap_or(f64::MAX))
                })
                .copied()
        };
        if let Some(record) = picked {
            out.insert(record.id.clone(), (process.pid, CLI_CLIENT));
        }
    }
    let editors: Vec<&&Process> = by_start.iter().filter(|p| p.run == Run::Acp).collect();
    let apps: Vec<&&Process> = by_start.iter().filter(|p| p.run == Run::Serve).collect();
    for record in records {
        if record.is_cli() || out.contains_key(&record.id) {
            continue;
        }
        let used = updated(record);
        if now - used >= QUIET_FOR {
            continue;
        }
        let since = |p: &Process| used >= p.started.unwrap_or(f64::MIN) - 5.0;
        let folder = standard(&record.cwd);
        if let Some(editor) = editors
            .iter()
            .rev()
            .find(|p| p.cwd.as_deref().map(standard) == Some(folder.clone()) && since(p))
        {
            out.insert(record.id.clone(), (editor.pid, EDITOR_CLIENT));
        } else if let Some(app) = apps.iter().rev().find(|p| since(p)) {
            out.insert(record.id.clone(), (app.pid, DESKTOP_CLIENT));
        } else if editors.len() == 1 && since(editors[0]) {
            out.insert(record.id.clone(), (editors[0].pid, EDITOR_CLIENT));
        }
    }
    out
}

// MARK: Tools

fn text_of(input: &Map<String, Value>, key: &str) -> Value {
    Value::String(
        input
            .get(key)
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned(),
    )
}

/// A call under the name Claude Code gives the same tool, with Claude
/// Code's arguments, so it reads and sums up alike. Goose's own tools come
/// bare (`shell`); an extension's as `<extension>__<tool>`.
pub fn claude_tool(name: &str, input: &Map<String, Value>) -> (String, Map<String, Value>) {
    let map = |pairs: &[(&str, Value)]| -> Map<String, Value> {
        pairs
            .iter()
            .map(|(k, v)| ((*k).to_owned(), v.clone()))
            .collect()
    };
    match name {
        "shell" | "developer__shell" => (
            "Bash".into(),
            map(&[("command", text_of(input, "command"))]),
        ),
        "write" => (
            "Write".into(),
            map(&[
                ("file_path", text_of(input, "path")),
                ("content", text_of(input, "content")),
            ]),
        ),
        "edit" => (
            "Edit".into(),
            map(&[
                ("file_path", text_of(input, "path")),
                ("old_string", text_of(input, "before")),
                ("new_string", text_of(input, "after")),
            ]),
        ),
        "developer__text_editor" => {
            let path = text_of(input, "path");
            match input.get("command").and_then(Value::as_str) {
                Some("view") => ("Read".into(), map(&[("file_path", path)])),
                Some("write") => (
                    "Write".into(),
                    map(&[
                        ("file_path", path),
                        ("content", text_of(input, "file_text")),
                    ]),
                ),
                _ => (
                    "Edit".into(),
                    map(&[
                        ("file_path", path),
                        ("old_string", text_of(input, "old_str")),
                        ("new_string", text_of(input, "new_str")),
                    ]),
                ),
            }
        }
        "tree" => ("LS".into(), map(&[("path", text_of(input, "path"))])),
        "read_image" => (
            "Read".into(),
            map(&[("file_path", text_of(input, "source"))]),
        ),
        _ => (
            super::hook_agents::name(Provider::Goose, name),
            input.clone(),
        ),
    }
}

/// The call as the timeline shows it.
pub fn tool_use(call: &Call, at: Time, policy: ContentPolicy) -> ToolUse {
    let (name, input) = claude_tool(&call.name, &call.input);
    let mut tool =
        super::hook_agents::tool_use(&name, &input, call.at.map_or(at, |c| c.min(at)), policy);
    tool.id = call.id.clone();
    tool
}

// MARK: Asks

/// What Goose asks about: the command or change it waits to run. Shown
/// whatever the previews, since the person decides on it. Always Allow is
/// offered as Goose's dialog offers it: not for a flagged call.
pub fn ask(asked: &Confirmation, cwd: Option<&str>, at: Time) -> Permission {
    let (tool, input) = claude_tool(&asked.tool, &asked.input);
    let mut permission = super::hook_agents::grok_ask(&tool, &input, cwd, false, at);
    permission.request_id = asked.id.clone();
    permission.tool_id = Some(asked.id.clone());
    permission.offers_always = asked.warning.is_none();
    permission
}

// MARK: Keys

/// The keys that answer the CLI's dialog: Return takes Allow, picked first;
/// Always Allow and Deny lie one and two rows down (one for Deny when Goose
/// flagged the call and left Always Allow out).
pub fn keys(decision: &Decision, asked: &Permission) -> Option<Vec<Key>> {
    match decision {
        Decision::Allow => Some(vec![Key::Enter]),
        Decision::AllowAlways if asked.offers_always => Some(vec![Key::Down, Key::Enter]),
        Decision::Deny => {
            let mut keys = vec![Key::Down; if asked.offers_always { 2 } else { 1 }];
            keys.push(Key::Enter);
            Some(keys)
        }
        _ => None,
    }
}

// MARK: Watching the store

#[derive(Clone, Debug, Default)]
struct Seen {
    pid: i32,
    turn_open: bool,
    prompt_row: i64,
    told: HashSet<String>,
    finished: HashSet<String>,
    asked: Option<String>,
    elicitation: Option<String>,
    model: Option<String>,
    title: Option<String>,
    client: Option<String>,
}

/// Turns what Goose's store says into the events hooks would have told,
/// for the island's list of hook agents.
#[derive(Default)]
pub struct Watcher {
    seen: HashMap<String, Seen>,
    read: HashMap<String, Transcript>,
}

impl Watcher {
    pub fn is_empty(&self) -> bool {
        self.seen.is_empty()
    }

    /// Forgets the titles told, so they are told again once previews are back on.
    pub fn forget_content(&mut self) {
        for seen in self.seen.values_mut() {
            seen.title = None;
        }
    }

    /// The events since the last scan. `owners` gives the process that runs
    /// each session and where it is answered; `newest` each session's
    /// newest message, read again only when it moved.
    #[allow(clippy::too_many_arguments)]
    pub fn scan(
        &mut self,
        records: &[Record],
        owners: &HashMap<String, (i32, &'static str)>,
        newest: &HashMap<String, i64>,
        now: Time,
        policy: ContentPolicy,
        alive: &dyn Fn(i32) -> bool,
        messages: &dyn Fn(&str) -> Vec<Message>,
        runs_child: &dyn Fn(i32, Time) -> bool,
    ) -> Vec<AgentEvent> {
        let mut events = Vec::new();
        let mut live = HashSet::new();
        for record in records {
            let Some(&(pid, client)) = owners.get(&record.id).filter(|(p, _)| *p > 0 && alive(*p))
            else {
                continue;
            };
            live.insert(record.id.clone());
            let fresh = !self.seen.contains_key(&record.id);
            let mut state = self.seen.remove(&record.id).unwrap_or_default();
            state.pid = pid;
            let stale = self
                .read
                .get(&record.id)
                .is_none_or(|t| newest.get(&record.id).copied().unwrap_or(0) != t.newest);
            if stale {
                self.read
                    .insert(record.id.clone(), transcript(&messages(&record.id)));
            }
            let talk = self.read.get(&record.id).cloned().unwrap_or_default();
            let cwd = (!record.cwd.is_empty()).then(|| record.cwd.clone());
            let mut add = |kind: Kind| {
                events.push(AgentEvent {
                    provider: Provider::Goose,
                    session_id: record.id.clone(),
                    pid,
                    cwd: cwd.clone(),
                    date: now,
                    kind,
                });
            };
            // A turn that went quiet with nothing running was stopped.
            let mut turn_open = talk.turn_open;
            let mut interrupted = false;
            if turn_open && talk.asked.is_none() && talk.elicitation.is_none() {
                let last = [talk.last_at, record.updated]
                    .into_iter()
                    .flatten()
                    .fold(f64::MIN, f64::max);
                let last = if last == f64::MIN { now } else { last };
                if now - last > STOPPED_AFTER && !runs_child(pid, last) {
                    turn_open = false;
                    interrupted = true;
                }
            }
            if fresh {
                add(Kind::Started);
                // What ended before the island looked isn't told again; a call still open is.
                state.told = talk
                    .calls
                    .iter()
                    .map(|c| c.id.clone())
                    .filter(|id| talk.finished.contains(id))
                    .collect();
                state.finished = talk.finished.clone();
                state.prompt_row = if turn_open { 0 } else { talk.prompt_row };
            }
            if state.client.as_deref() != Some(client) {
                state.client = Some(client.to_owned());
                add(Kind::Client(client.to_owned()));
            }
            if let Some(model) = &record.model
                && state.model.as_ref() != Some(model)
            {
                state.model = Some(model.clone());
                add(Kind::Model(model.clone()));
            }
            if policy.previews
                && let Some(title) = record.title()
                && state.title.as_ref() != Some(&title)
            {
                state.title = Some(title.clone());
                add(Kind::Title(title));
            }
            let preview = |text: Option<&str>| {
                policy
                    .previews
                    .then(|| super::models::reply(text, super::transcript::REPLY_LIMIT))
                    .flatten()
            };
            // A turn opens once the person wrote: while it runs, or when it
            // already ended between two readings.
            if talk.prompt_row > state.prompt_row {
                state.prompt_row = talk.prompt_row;
                state.turn_open = true;
                add(Kind::Prompt(preview(talk.last_user.as_deref())));
            } else if !state.turn_open && turn_open {
                state.turn_open = true;
                add(Kind::Prompt(None));
            }
            for call in &talk.calls {
                if state.told.insert(call.id.clone()) {
                    add(Kind::ToolStarted(tool_use(call, now, policy)));
                }
            }
            for call in &talk.calls {
                if talk.finished.contains(&call.id) && state.finished.insert(call.id.clone()) {
                    let (name, input) = claude_tool(&call.name, &call.input);
                    add(Kind::ToolFinished {
                        id: Some(call.id.clone()),
                        input_key: Some(super::models::tool_summary::input_key(&name, &input)),
                        name,
                        failed: talk.failed.contains(&call.id),
                        started: call.at,
                    });
                }
            }
            match &talk.asked {
                Some(asked) if state.asked.as_deref() != Some(asked.id.as_str()) => {
                    if let Some(before) = state.asked.take() {
                        add(Kind::PermissionSettled(Some(before)));
                    }
                    state.asked = Some(asked.id.clone());
                    add(Kind::Permission(ask(asked, cwd.as_deref(), now)));
                }
                None => {
                    if let Some(before) = state.asked.take() {
                        add(Kind::PermissionSettled(Some(before)));
                    }
                }
                _ => {}
            }
            match &talk.elicitation {
                Some(id) if state.elicitation.as_ref() != Some(id) => {
                    state.elicitation = Some(id.clone());
                    add(Kind::Question);
                }
                None => state.elicitation = None,
                _ => {}
            }
            if !turn_open && state.turn_open {
                state.turn_open = false;
                // A turn the person stopped didn't finish: the row goes idle, with no "done".
                add(Kind::Stopped {
                    last_text: if interrupted {
                        None
                    } else {
                        preview(talk.last_text.as_deref())
                    },
                    failed: interrupted,
                });
            }
            self.seen.insert(record.id.clone(), state);
        }
        let gone: Vec<String> = self
            .seen
            .keys()
            .filter(|id| !live.contains(*id))
            .cloned()
            .collect();
        for id in gone {
            if let Some(state) = self.seen.remove(&id) {
                events.push(AgentEvent {
                    provider: Provider::Goose,
                    session_id: id,
                    pid: state.pid,
                    cwd: None,
                    date: now,
                    kind: Kind::Ended,
                });
            }
        }
        self.read.retain(|id, _| live.contains(id));
        events
    }
}

#[cfg(test)]
mod tests;
