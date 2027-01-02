// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Claude Code sessions running in the background, with no terminal, ported
//! from `ClaudeBackgroundSessions.swift`. Everything read from what
//! `claude agents`, `claude logs` and the config files say is plain code; the
//! commands themselves, and the private console a reply is typed through,
//! are at the end.

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use serde::Serialize;
use serde_json::Value;

use super::models::{self, HostKind, Session, SessionPhase, Time, Tokens, int_of, str_of};

/// The switch that turns Agent View off.
pub const DISABLE_VARIABLE: &str = "CLAUDE_CODE_DISABLE_AGENT_VIEW";
/// How long a finished session stays listed, and how many at most.
pub const KEPT_FOR: Time = 24.0 * 60.0 * 60.0;
pub const KEPT_AT_MOST: usize = 6;
pub const FOLDERS_AT_MOST: usize = 12;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum BackgroundState {
    Working,
    Blocked,
    Done,
    Failed,
    Stopped,
}

impl BackgroundState {
    pub fn from_raw(raw: &str) -> Option<Self> {
        match raw {
            "working" => Some(Self::Working),
            "blocked" => Some(Self::Blocked),
            "done" => Some(Self::Done),
            "failed" => Some(Self::Failed),
            "stopped" => Some(Self::Stopped),
            _ => None,
        }
    }
}

/// What makes a session a background one: the job `claude attach`, `logs`,
/// `stop` and `rm` know it by.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BackgroundDetails {
    pub job: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub state: Option<BackgroundState>,
    /// Its process is gone; `claude attach` brings it back.
    pub ended: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub config_home: Option<String>,
}

/// One background session as `claude agents --json --all` lists it.
#[derive(Clone, Debug, PartialEq)]
pub struct Job {
    pub id: String,
    pub session_id: String,
    pub cwd: String,
    pub name: String,
    pub state: Option<BackgroundState>,
    /// None once its process has ended.
    pub pid: Option<i32>,
    pub started: Option<Time>,
    pub config_home: Option<String>,
}

impl Job {
    pub fn ended(&self) -> bool {
        self.pid.is_none()
    }
}

/// Registry records say "bg", Agent View's list says "background".
pub fn is_background(kind: Option<&str>) -> bool {
    matches!(kind, Some("bg" | "background"))
}

/// The job a registry record names, for a background session. The job's short
/// id starts the session's id, should the record not say.
pub fn job_of_record(json: &serde_json::Map<String, Value>, session: &str) -> Option<String> {
    if !is_background(str_of(json.get("kind"))) {
        return None;
    }
    Some(
        str_of(json.get("jobId"))
            .filter(|job| !job.is_empty())
            .map_or_else(|| session.chars().take(8).collect(), str::to_owned),
    )
}

/// The list's background sessions; None when the output isn't that list, as
/// when Agent View is off or this Claude Code has none.
pub fn decode(data: &[u8], config_home: Option<&str>) -> Option<Vec<Job>> {
    let value: Value = serde_json::from_slice(data).ok()?;
    let list = value.as_array()?;
    Some(
        list.iter()
            .filter_map(|item| {
                let item = item.as_object()?;
                if !is_background(str_of(item.get("kind"))) {
                    return None;
                }
                let id = str_of(item.get("id")).filter(|s| !s.is_empty())?;
                let session = str_of(item.get("sessionId")).filter(|s| !s.is_empty())?;
                let cwd = str_of(item.get("cwd")).filter(|s| !s.is_empty())?;
                Some(Job {
                    id: id.to_owned(),
                    session_id: session.to_owned(),
                    cwd: cwd.to_owned(),
                    name: str_of(item.get("name"))
                        .map_or_else(|| models::last_path_component(cwd), str::to_owned),
                    state: str_of(item.get("state")).and_then(BackgroundState::from_raw),
                    pid: int_of(item.get("pid"))
                        .filter(|pid| *pid > 0 && *pid <= i64::from(i32::MAX))
                        .map(|pid| pid as i32),
                    started: item
                        .get("startedAt")
                        .and_then(Value::as_f64)
                        .map(|ms| ms / 1000.0),
                    config_home: config_home.map(str::to_owned),
                })
            })
            .collect(),
    )
}

/// When each ended job ended, as near as can be told: now for one seen alive
/// before, else when it started. Keeps only the jobs still ended.
pub fn endings(
    jobs: &[Job],
    known: &HashMap<String, Time>,
    alive: &[String],
    now: Time,
) -> HashMap<String, Time> {
    jobs.iter()
        .filter(|job| job.ended())
        .map(|job| {
            let at = known.get(&job.id).copied().unwrap_or_else(|| {
                if alive.contains(&job.id) {
                    now
                } else {
                    job.started.unwrap_or(now)
                }
            });
            (job.id.clone(), at)
        })
        .collect()
}

/// The ended jobs still worth listing, newest first.
pub fn kept<'a>(jobs: &'a [Job], endings: &HashMap<String, Time>, now: Time) -> Vec<&'a Job> {
    let mut recent: Vec<&Job> = jobs
        .iter()
        .filter(|job| {
            job.ended()
                && endings
                    .get(&job.id)
                    .is_some_and(|ended| now - ended < KEPT_FOR)
        })
        .collect();
    recent.sort_by(|a, b| {
        let at = |job: &Job| endings.get(&job.id).copied().unwrap_or(0.0);
        at(b).total_cmp(&at(a))
    });
    recent.truncate(KEPT_AT_MOST);
    recent
}

/// A row for a session whose process has ended. Quiet: it counts as no work
/// and asks for nothing.
pub fn ended_session(job: &Job, ended: Time, branch: Option<String>) -> Session {
    Session {
        id: job.session_id.clone(),
        provider: models::Provider::Claude,
        pid: 0,
        cwd: job.cwd.clone(),
        project: models::project_name(&job.cwd),
        name: job.name.clone(),
        name_source: Some("user".into()),
        branch,
        model: None,
        model_name: None,
        effort: None,
        edits: None,
        handoff: None,
        session_handoff: None,
        failed_at: None,
        started_at: None,
        turn_ended_at: None,
        turn_completed: false,
        host: HostKind::Background,
        accepts_replies: false,
        host_name: None,
        remote: None,
        windows_folder: None,
        phase: SessionPhase::Idle,
        phase_since: ended,
        wait_seen: None,
        turn_started: None,
        last_active: Some(ended),
        looked_at: None,
        waiting_for: None,
        current_tool: None,
        permission: None,
        waiting_diffs: Vec::new(),
        timeline: vec![],
        subagents: vec![],
        tasks: None,
        tokens: Tokens::default(),
        cost: 0.0,
        context: None,
        can_stop: false,
        can_compact: false,
        stopped_at: None,
        auto_continue: None,
        title: None,
        last_text: None,
        last_text_at: None,
        sentence: None,
        asks: false,
        needs_answer: false,
        recap: None,
        turn_done: false,
        hooked: false,
        chat: vec![],
        background_label: None,
        services: 0,
        running: Vec::new(),
        ended: None,
        background: Some(BackgroundDetails {
            job: job.id.clone(),
            state: job.state,
            ended: true,
            config_home: job.config_home.clone(),
        }),
        limit_stop: None,
        account: None,
        account_label: None,
        account_id: None,
        auto_mode: false,
        let_through: Vec::new(),
        phone_answers: Vec::new(),
        via: None,
        later_asks: Vec::new(),
        origin: None,
        editor: None,
        served: false,
        page: None,
        quiet: None,
    }
}

pub fn is_on(value: Option<&str>) -> bool {
    let Some(value) = value.map(|v| v.trim().to_lowercase()) else {
        return false;
    };
    !value.is_empty() && !["0", "false", "no", "off"].contains(&value.as_str())
}

/// Whether settings turn Agent View off, as `disableAgentView` or the variable
/// in their `env`.
pub fn settings_disable(data: &[u8]) -> bool {
    let Ok(value) = serde_json::from_slice::<Value>(data) else {
        return false;
    };
    if value.get("disableAgentView").and_then(Value::as_bool) == Some(true) {
        return true;
    }
    match value.get("env").and_then(|env| env.get(DISABLE_VARIABLE)) {
        Some(Value::String(text)) => is_on(Some(text)),
        Some(Value::Number(number)) => is_on(Some(&number.to_string())),
        Some(Value::Bool(flag)) => *flag,
        _ => false,
    }
}

/// The arguments that start a session; `--` keeps a prompt that begins with a
/// dash from reading as an option. A worktree name has Claude Code make the
/// session its own worktree, which `claude rm` removes again. `allowed`
/// rules hold for the session only (#270); `--allowedTools` takes one or
/// more, and `--` ends them before the prompt. `effort` holds for the
/// session only too (#289), as `/effort` would.
pub fn start_arguments(
    prompt: &str,
    background: bool,
    model: Option<&str>,
    effort: Option<&str>,
    worktree: Option<&str>,
    allowed: &[String],
) -> Vec<String> {
    let mut arguments = Vec::new();
    if background {
        arguments.push("--bg".to_owned());
    }
    if let Some(model) = model.filter(|m| !m.is_empty()) {
        arguments.push("--model".to_owned());
        arguments.push(model.to_owned());
    }
    if let Some(effort) = effort.filter(|e| is_effort(e)) {
        arguments.push("--effort".to_owned());
        arguments.push(effort.to_owned());
    }
    if let Some(worktree) = worktree.filter(|w| !w.is_empty()) {
        arguments.push("--worktree".to_owned());
        arguments.push(worktree.to_owned());
    }
    if !allowed.is_empty() {
        arguments.push("--allowedTools".to_owned());
        arguments.extend(allowed.iter().cloned());
    }
    let prompt = prompt.trim();
    if !prompt.is_empty() {
        arguments.push("--".to_owned());
        arguments.push(prompt.to_owned());
    }
    arguments
}

/// A first prompt with pictures as Claude Code takes them on its command
/// line: a path alone is only words to it, `@path` puts the picture itself in
/// the prompt, quoted when it holds a space (a Windows user's folder, say).
/// Spaces between them, not line breaks: with a break in an argument, Rust
/// refuses to start the `claude.cmd` npm installs on Windows.
pub fn with_pictures(prompt: &str, images: &[String]) -> String {
    let named = images.iter().map(|path| {
        if path.contains(char::is_whitespace) {
            format!("@\"{path}\"")
        } else {
            format!("@{path}")
        }
    });
    Some(prompt.trim().to_owned())
        .filter(|words| !words.is_empty())
        .into_iter()
        .chain(named)
        .collect::<Vec<_>>()
        .join(" ")
}

/// Only what a job's id can be goes on a command line built by hand.
pub fn is_job_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 64
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

// MARK: Recent folders

/// A folder Claude Code has worked in, for starting a new session there.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RecentFolder {
    pub path: String,
    pub name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub config_home: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub used: Option<Time>,
}

/// `~/.claude.json` belongs to the standard folder; a moved config folder
/// keeps its own inside.
pub fn config_file(folder: &Path, user: &Path) -> PathBuf {
    if folder == user.join(".claude") {
        user.join(".claude.json")
    } else {
        folder.join(".claude.json")
    }
}

/// The name of a folder's transcripts under `projects/`.
pub fn transcript_folder(path: &str) -> String {
    path.chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
        .collect()
}

pub fn projects(data: &[u8]) -> Vec<String> {
    serde_json::from_slice::<Value>(data)
        .ok()
        .and_then(|value| {
            value
                .get("projects")?
                .as_object()
                .map(|projects| projects.keys().cloned().collect())
        })
        .unwrap_or_default()
}

/// Folders still on disk across the config folders, the one worked in last
/// first; where one is named twice, the latest use wins.
pub fn recent_folders(homes: &[PathBuf], user: &Path) -> Vec<RecentFolder> {
    let mut found: HashMap<String, RecentFolder> = HashMap::new();
    for home in homes {
        let Ok(data) = std::fs::read(config_file(home, user)) else {
            continue;
        };
        for path in projects(&data) {
            // Claude Code writes these with forward slashes on Windows too.
            let shown = path.replace('/', std::path::MAIN_SEPARATOR_STR);
            if !Path::new(&shown).is_dir() {
                continue;
            }
            let used = std::fs::metadata(home.join("projects").join(transcript_folder(&path)))
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                .map(|d| d.as_secs_f64());
            if let Some(known) = found.get(&shown)
                && known.used.unwrap_or(0.0) >= used.unwrap_or(0.0)
            {
                continue;
            }
            let name = models::last_path_component(&shown);
            found.insert(
                shown.clone(),
                RecentFolder {
                    path: shown,
                    name,
                    config_home: Some(home.to_string_lossy().into_owned()),
                    used,
                },
            );
        }
    }
    ordered(found.into_values().collect())
}

pub fn ordered(mut folders: Vec<RecentFolder>) -> Vec<RecentFolder> {
    folders.sort_by(|a, b| {
        b.used
            .unwrap_or(0.0)
            .total_cmp(&a.used.unwrap_or(0.0))
            .then_with(|| a.path.cmp(&b.path))
    });
    folders.truncate(FOLDERS_AT_MOST);
    folders
}

// MARK: Reading a terminal's output

/// How many lines with words in them make output worth reading. A session that
/// only animates a spinner fills `claude logs` with that alone.
const READABLE_LINES: usize = 3;

pub fn is_readable(text: &str) -> bool {
    text.lines()
        .filter(|line| line.chars().any(char::is_alphabetic))
        .count()
        >= READABLE_LINES
}

/// Reads what `claude logs` prints: the last stretch of a terminal's stream,
/// its text placed with cursor moves, which simply removing the codes would
/// run together.
pub fn screen_text(data: &[u8]) -> String {
    use std::collections::BTreeMap;
    let chars: Vec<char> = String::from_utf8_lossy(data).chars().collect();
    let mut rows: BTreeMap<usize, BTreeMap<usize, char>> = BTreeMap::new();
    let (mut row, mut column) = (0usize, 0usize);
    let mut saved = (0usize, 0usize);
    let mut index = 0;
    while index < chars.len() {
        let c = chars[index];
        index += 1;
        match c {
            '\u{1b}' => {
                let Some(&kind) = chars.get(index) else { break };
                index += 1;
                match kind {
                    '[' => {
                        let start = index;
                        while index < chars.len() && !('\u{40}'..='\u{7e}').contains(&chars[index])
                        {
                            index += 1;
                        }
                        let Some(&last) = chars.get(index) else { break };
                        let parameters: String = chars[start..index].iter().collect();
                        index += 1;
                        // A private sequence (`?`, `<`, `>`) sets modes; it moves nothing.
                        if parameters.starts_with(['?', '<', '>']) {
                            continue;
                        }
                        let numbers: Vec<Option<usize>> =
                            parameters.split(';').map(|n| n.parse().ok()).collect();
                        let first = numbers.first().copied().flatten();
                        let step = first.unwrap_or(1).max(1);
                        match last {
                            'A' => row = row.saturating_sub(step),
                            'B' => row += step,
                            'C' => column += step,
                            'D' => column = column.saturating_sub(step),
                            'G' => column = first.unwrap_or(1).saturating_sub(1),
                            'H' | 'f' => {
                                row = first.unwrap_or(1).saturating_sub(1);
                                column = numbers
                                    .get(1)
                                    .copied()
                                    .flatten()
                                    .unwrap_or(1)
                                    .saturating_sub(1);
                            }
                            'J' => match first {
                                Some(2 | 3) => rows.clear(),
                                None | Some(0) => {
                                    rows.retain(|number, _| *number <= row);
                                    if let Some(cells) = rows.get_mut(&row) {
                                        cells.retain(|cell, _| *cell < column);
                                    }
                                }
                                _ => {}
                            },
                            'K' => match first {
                                None | Some(0) => {
                                    if let Some(cells) = rows.get_mut(&row) {
                                        cells.retain(|cell, _| *cell < column);
                                    }
                                }
                                Some(2) => {
                                    rows.remove(&row);
                                }
                                _ => {}
                            },
                            _ => {}
                        }
                    }
                    ']' | 'P' | '_' | '^' => {
                        // A title or similar, up to its terminator.
                        while index < chars.len() && chars[index] != '\u{7}' {
                            if chars[index] == '\u{1b}' {
                                index += 1;
                                break;
                            }
                            index += 1;
                        }
                        index += 1;
                    }
                    '7' => saved = (row, column),
                    '8' => (row, column) = saved,
                    '(' | ')' => index += 1,
                    _ => {}
                }
            }
            '\r' => column = 0,
            '\n' => {
                row += 1;
                column = 0;
            }
            '\u{8}' => column = column.saturating_sub(1),
            c if (c as u32) < 0x20 || c == '\u{7f}' => {}
            // A mark combining with the letter before it takes no cell.
            '\u{300}'..='\u{36f}' => {}
            c => {
                rows.entry(row).or_default().insert(column, c);
                column += 1;
            }
        }
    }
    let Some(&last) = rows.keys().next_back() else {
        return String::new();
    };
    let mut lines: Vec<String> = Vec::new();
    for number in 0..=last {
        let text = rows.get(&number).map_or_else(String::new, |cells| {
            let end = cells.keys().next_back().copied().unwrap_or(0);
            let line: String = (0..=end)
                .map(|cell| cells.get(&cell).copied().unwrap_or(' '))
                .collect();
            line.trim_end().to_owned()
        });
        // Without the blank stretches a full-screen layout leaves between its parts.
        if text.is_empty() && lines.last().is_none_or(String::is_empty) {
            continue;
        }
        lines.push(text);
    }
    while lines.last().is_some_and(String::is_empty) {
        lines.pop();
    }
    lines.join("\n")
}

/// Ctrl+Z, the documented way out of `claude attach`.
pub const DETACH: u8 = 0x1a;

/// What goes to the session's prompt, in order, with the milliseconds each
/// needs: images are pasted as their paths, which Claude Code takes a moment to
/// read, then the text; the return alone at the end sends it.
pub fn keystrokes(text: &str, images: &[String]) -> Vec<(Vec<u8>, u64)> {
    // A terminal pastes line breaks as returns, which is what a console's
    // input carries for the Enter key.
    let paste = |value: &str| {
        let value = value.replace("\r\n", "\r").replace('\n', "\r");
        format!("\u{1b}[200~{value}\u{1b}[201~").into_bytes()
    };
    let mut steps: Vec<(Vec<u8>, u64)> = images.iter().map(|i| (paste(i), 200)).collect();
    if let Some(last) = steps.last_mut() {
        last.1 = 1200 + 300 * images.len() as u64;
    }
    if !text.is_empty() {
        steps.push((paste(text), 400));
    }
    steps.push((vec![b'\r'], 500));
    steps
}

/// The `claude` a person's `PATH` finds, then where its installers put it. The
/// native installer makes an `.exe`, npm a `.cmd`.
pub fn locate(path: Option<&str>, home: &Path, exists: impl Fn(&Path) -> bool) -> Option<PathBuf> {
    let names = ["claude.exe", "claude.cmd", "claude.bat"];
    let on_path = path
        .unwrap_or("")
        .split(';')
        .filter(|dir| !dir.is_empty())
        .flat_map(|dir| names.iter().map(move |name| Path::new(dir).join(name)));
    let usual = [
        home.join(".local").join("bin").join("claude.exe"),
        home.join(".claude").join("local").join("claude.exe"),
        home.join("AppData")
            .join("Roaming")
            .join("npm")
            .join("claude.cmd"),
    ];
    on_path.chain(usual).find(|candidate| exists(candidate))
}

/// Drops what marks this environment as a session's. The switches stay: they
/// are the person's.
pub fn keeps_variable(name: &str) -> bool {
    let upper = name.to_uppercase();
    upper == DISABLE_VARIABLE
        || upper == super::registry::CONFIG_VARIABLE
        || !upper.starts_with("CLAUDE")
}

/// The `CLAUDE_CONFIG_DIR` a config folder needs; None for the standard one.
pub fn config_variable(config_home: Option<&str>, user: &Path) -> Option<String> {
    let config_home = config_home?;
    (Path::new(config_home) != user.join(".claude")).then(|| config_home.to_owned())
}

// MARK: Running Claude Code

pub struct Output {
    pub ok: bool,
    pub out: Vec<u8>,
    pub error: String,
}

#[cfg(windows)]
mod platform {
    use std::os::windows::process::CommandExt;
    use std::path::{Path, PathBuf};
    use std::process::{Command, Stdio};
    use std::sync::{Arc, Mutex};
    use std::time::{Duration, Instant};

    use windows::Win32::Foundation::{
        CloseHandle, HANDLE, HANDLE_FLAG_INHERIT, SetHandleInformation, WAIT_OBJECT_0,
    };
    use windows::Win32::Storage::FileSystem::{ReadFile, WriteFile};
    use windows::Win32::System::Console::{COORD, ClosePseudoConsole, CreatePseudoConsole, HPCON};
    use windows::Win32::System::Pipes::CreatePipe;
    use windows::Win32::System::Threading::{
        CREATE_UNICODE_ENVIRONMENT, CreateProcessW, DeleteProcThreadAttributeList,
        EXTENDED_STARTUPINFO_PRESENT, GetExitCodeProcess, InitializeProcThreadAttributeList,
        LPPROC_THREAD_ATTRIBUTE_LIST, PROCESS_INFORMATION, STARTUPINFOEXW, TerminateProcess,
        UpdateProcThreadAttribute, WaitForSingleObject,
    };
    use windows::core::{PCWSTR, PWSTR};

    use super::{Output, config_variable, keeps_variable, keystrokes, locate};

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const CREATE_NEW_CONSOLE: u32 = 0x0000_0010;
    const PSEUDOCONSOLE_ATTRIBUTE: usize = 0x0002_0016;
    const STILL_ACTIVE: u32 = 259;

    fn user() -> Option<PathBuf> {
        crate::hooks::installer::home_dir()
    }

    pub fn executable() -> Option<PathBuf> {
        locate(
            std::env::var("PATH").ok().as_deref(),
            &user()?,
            |candidate| candidate.is_file(),
        )
    }

    /// The environment a command gets: the app's, without a session's marks,
    /// with the config folder it acts in.
    fn environment(config_home: Option<&str>) -> Vec<(String, String)> {
        let setting = user().and_then(|user| config_variable(config_home, &user));
        let mut list: Vec<(String, String)> = std::env::vars()
            .filter(|(name, _)| {
                keeps_variable(name)
                    && !name.eq_ignore_ascii_case(super::super::registry::CONFIG_VARIABLE)
            })
            .collect();
        if let Some(setting) = setting {
            list.push((super::super::registry::CONFIG_VARIABLE.to_owned(), setting));
        }
        list
    }

    fn command(
        executable: &Path,
        arguments: &[String],
        config_home: Option<&str>,
        folder: Option<&str>,
    ) -> Command {
        let mut command = Command::new(executable);
        command
            .args(arguments)
            .env_clear()
            .envs(environment(config_home));
        if let Some(folder) = folder {
            command.current_dir(folder);
        }
        command
    }

    /// One `claude` command, with no window. None when it can't be run or
    /// doesn't finish in time.
    pub fn claude(
        arguments: &[String],
        config_home: Option<&str>,
        folder: Option<&str>,
        timeout: Duration,
    ) -> Option<Output> {
        let executable = executable()?;
        let child = command(&executable, arguments, config_home, folder)
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .ok()?;
        collect(child, timeout)
    }

    /// `codex` with these arguments and no window, in the app's environment.
    pub fn codex(arguments: &[String], timeout: Duration) -> Option<Output> {
        let executable = crate::agent_usage::codex_executable()?;
        let child = Command::new(executable)
            .args(arguments)
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .ok()?;
        collect(child, timeout)
    }

    /// Codex's terminal UI in a console of its own, in a folder.
    /// Another agent's command in a console of its own. A `.cmd` shim, as
    /// npm installs, is run by the standard library, which quotes each
    /// argument for cmd and refuses one it cannot pass safely.
    pub fn agent_in_terminal(
        executable: &std::path::Path,
        arguments: &[String],
        folder: Option<&str>,
    ) -> bool {
        let mut command = Command::new(executable);
        command.args(arguments).creation_flags(CREATE_NEW_CONSOLE);
        if let Some(folder) = folder {
            command.current_dir(folder);
        }
        command.spawn().is_ok()
    }

    pub fn codex_in_terminal(arguments: &[String], folder: Option<&str>) -> bool {
        codex_in_terminal_with(arguments, folder, &[])
    }

    /// Codex in a console, with variables of its own (`CODEX_HOME`, #332).
    pub fn codex_in_terminal_with(
        arguments: &[String],
        folder: Option<&str>,
        variables: &[(String, String)],
    ) -> bool {
        let Some(executable) = crate::agent_usage::codex_executable() else {
            return false;
        };
        let mut command = Command::new(executable);
        command
            .args(arguments)
            .envs(variables.iter().map(|(k, v)| (k, v)))
            .creation_flags(CREATE_NEW_CONSOLE);
        if let Some(folder) = folder {
            command.current_dir(folder);
        }
        command.spawn().is_ok()
    }

    /// Waits for a command and takes what it printed. None when it doesn't
    /// finish in time.
    fn collect(mut child: std::process::Child, timeout: Duration) -> Option<Output> {
        let read = |mut pipe: Box<dyn std::io::Read + Send>| {
            let (sender, receiver) = std::sync::mpsc::channel();
            std::thread::spawn(move || {
                let mut data = Vec::new();
                let _ = pipe.read_to_end(&mut data);
                let _ = sender.send(data);
            });
            receiver
        };
        let out = read(Box::new(child.stdout.take()?));
        let error = read(Box::new(child.stderr.take()?));
        let started = Instant::now();
        let status = loop {
            if let Ok(Some(status)) = child.try_wait() {
                break status;
            }
            if started.elapsed() > timeout {
                let _ = child.kill();
                return None;
            }
            std::thread::sleep(Duration::from_millis(40));
        };
        // A service it left running may hold the pipes open.
        let wait = Duration::from_millis(500);
        Some(Output {
            ok: status.success(),
            out: out.recv_timeout(wait).unwrap_or_default(),
            error: String::from_utf8_lossy(&error.recv_timeout(wait).unwrap_or_default())
                .trim()
                .to_owned(),
        })
    }

    /// `claude` in a console of its own, which opens in the person's default
    /// terminal, Windows Terminal or the classic one, with this environment.
    pub fn in_terminal(
        arguments: &[String],
        config_home: Option<&str>,
        folder: Option<&str>,
    ) -> bool {
        let Some(executable) = executable() else {
            return false;
        };
        command(&executable, arguments, config_home, folder)
            .creation_flags(CREATE_NEW_CONSOLE)
            .spawn()
            .is_ok()
    }

    struct Owned(HANDLE);
    unsafe impl Send for Owned {}
    impl Drop for Owned {
        fn drop(&mut self) {
            if !self.0.is_invalid() {
                let _ = unsafe { CloseHandle(self.0) };
            }
        }
    }

    fn pipe() -> Option<(Owned, Owned)> {
        let (mut read, mut write) = (HANDLE::default(), HANDLE::default());
        unsafe { CreatePipe(&mut read, &mut write, None, 0) }.ok()?;
        let pair = (Owned(read), Owned(write));
        // Only the console gets these, never by inheritance.
        for handle in [pair.0.0, pair.1.0] {
            let _ = unsafe {
                SetHandleInformation(
                    handle,
                    HANDLE_FLAG_INHERIT.0,
                    windows::Win32::Foundation::HANDLE_FLAGS(0),
                )
            };
        }
        Some(pair)
    }

    fn wide(text: &str) -> Vec<u16> {
        text.encode_utf16().chain(std::iter::once(0)).collect()
    }

    /// Attaches through `claude attach` in a console of the app's own that
    /// nobody sees, once its screen has settled does `work`, and leaves. None
    /// when it could not attach; else whether the work went through, and the
    /// screen as it first painted.
    fn attached(
        job: &str,
        config_home: Option<&str>,
        work: impl FnOnce(&mut dyn FnMut(&[u8]) -> bool) -> bool,
    ) -> Option<(bool, Vec<u8>)> {
        if !super::is_job_id(job) {
            return None;
        }
        let executable = executable()?;
        let (input_read, input_write) = pipe()?;
        let (output_read, output_write) = pipe()?;
        let console: HPCON = unsafe {
            CreatePseudoConsole(COORD { X: 200, Y: 50 }, input_read.0, output_write.0, 0)
        }
        .ok()?;
        drop(input_read);
        drop(output_write);
        struct Console(HPCON);
        unsafe impl Send for Console {}
        impl Drop for Console {
            fn drop(&mut self) {
                unsafe { ClosePseudoConsole(self.0) };
            }
        }
        let console = Console(console);

        let mut size = 0usize;
        let _ = unsafe { InitializeProcThreadAttributeList(None, 1, None, &mut size) };
        let mut attributes = vec![0u8; size];
        let list = LPPROC_THREAD_ATTRIBUTE_LIST(attributes.as_mut_ptr().cast());
        unsafe { InitializeProcThreadAttributeList(Some(list), 1, None, &mut size) }.ok()?;
        struct List(LPPROC_THREAD_ATTRIBUTE_LIST);
        impl Drop for List {
            fn drop(&mut self) {
                unsafe { DeleteProcThreadAttributeList(self.0) };
            }
        }
        let guard = List(list);
        unsafe {
            UpdateProcThreadAttribute(
                list,
                0,
                PSEUDOCONSOLE_ATTRIBUTE,
                Some(console.0.0 as *const core::ffi::c_void),
                std::mem::size_of::<HPCON>(),
                None,
                None,
            )
        }
        .ok()?;

        let mut startup = STARTUPINFOEXW::default();
        startup.StartupInfo.cb = std::mem::size_of::<STARTUPINFOEXW>() as u32;
        startup.lpAttributeList = list;
        let program = executable.to_string_lossy().into_owned();
        // A `.cmd` from npm runs through its interpreter. The id was checked above.
        let line = if program.to_lowercase().ends_with(".exe") {
            format!("\"{program}\" attach {job}")
        } else {
            format!("cmd.exe /c \"\"{program}\" attach {job}\"")
        };
        let mut line = wide(&line);
        let mut block: Vec<u16> = Vec::new();
        for (name, value) in environment(config_home) {
            block.extend(format!("{name}={value}").encode_utf16());
            block.push(0);
        }
        block.push(0);
        let mut information = PROCESS_INFORMATION::default();
        unsafe {
            CreateProcessW(
                PCWSTR::null(),
                Some(PWSTR(line.as_mut_ptr())),
                None,
                None,
                false,
                EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT,
                Some(block.as_ptr().cast()),
                PCWSTR::null(),
                &startup.StartupInfo,
                &mut information,
            )
        }
        .ok()?;
        let process = Owned(information.hProcess);
        drop(Owned(information.hThread));

        // Its output must be read for it to go on, and tells when it is ready.
        let seen: Arc<Mutex<(Vec<u8>, Option<Instant>)>> = Arc::new(Mutex::new((Vec::new(), None)));
        let reader = seen.clone();
        std::thread::spawn(move || {
            let output_read = output_read;
            let mut buffer = [0u8; 1 << 15];
            loop {
                let mut count = 0u32;
                let read =
                    unsafe { ReadFile(output_read.0, Some(&mut buffer), Some(&mut count), None) };
                if read.is_err() || count == 0 {
                    break;
                }
                let mut state = reader.lock().unwrap();
                if state.0.len() < 1 << 21 {
                    state.0.extend_from_slice(&buffer[..count as usize]);
                }
                state.1 = Some(Instant::now());
            }
        });
        let running = |process: &Owned| {
            let mut code = 0u32;
            unsafe { GetExitCodeProcess(process.0, &mut code) }.is_ok() && code == STILL_ACTIVE
        };
        // The first output and then a quiet moment. A screen that keeps moving,
        // as a working session's does, counts as ready when the time is up.
        let limit = Instant::now() + Duration::from_secs(6);
        let mut printed = false;
        while Instant::now() < limit {
            std::thread::sleep(Duration::from_millis(100));
            let last = seen.lock().unwrap().1;
            printed = last.is_some();
            if last.is_some_and(|at| at.elapsed() >= Duration::from_millis(500)) {
                break;
            }
        }
        let leave = |process: &Owned| {
            let _ = unsafe { TerminateProcess(process.0, 1) };
        };
        if !printed || !running(&process) {
            leave(&process);
            return None;
        }
        let screen = seen.lock().unwrap().0.clone();
        let mut send = |bytes: &[u8]| {
            let mut written = 0u32;
            running(&process)
                && unsafe { WriteFile(input_write.0, Some(bytes), Some(&mut written), None) }
                    .is_ok()
                && written as usize == bytes.len()
        };
        let done = work(&mut send);
        let _ = send(&[super::DETACH]);
        if unsafe { WaitForSingleObject(process.0, 3000) } != WAIT_OBJECT_0 {
            leave(&process);
        }
        drop(guard);
        drop(console);
        Some((done, screen))
    }

    pub fn reply(text: &str, images: &[String], job: &str, config_home: Option<&str>) -> bool {
        attached(job, config_home, |send| {
            keystrokes(text, images).into_iter().all(|(bytes, pause)| {
                let sent = send(&bytes);
                if sent {
                    std::thread::sleep(Duration::from_millis(pause));
                }
                sent
            })
        })
        .is_some_and(|(done, _)| done)
    }

    /// Presses one key in the session, nothing pasted and no return:
    /// Shift+Tab for its next mode (#497).
    pub fn press(bytes: &[u8], job: &str, config_home: Option<&str>) -> bool {
        attached(job, config_home, |send| {
            let sent = send(bytes);
            // Its footer repaints a moment after.
            std::thread::sleep(Duration::from_millis(300));
            sent
        })
        .is_some_and(|(done, _)| done)
    }

    pub fn screen(job: &str, config_home: Option<&str>) -> Option<String> {
        attached(job, config_home, |_| true).map(|(_, screen)| super::screen_text(&screen))
    }
}

#[cfg(target_os = "linux")]
#[path = "../linux/background.rs"]
mod platform;

#[cfg(not(any(windows, target_os = "linux")))]
mod platform {
    use std::path::PathBuf;
    use std::time::Duration;

    use super::Output;

    pub fn executable() -> Option<PathBuf> {
        None
    }
    pub fn claude(_: &[String], _: Option<&str>, _: Option<&str>, _: Duration) -> Option<Output> {
        None
    }
    pub fn in_terminal(_: &[String], _: Option<&str>, _: Option<&str>) -> bool {
        false
    }
    pub fn codex(_: &[String], _: Duration) -> Option<Output> {
        None
    }
    pub fn codex_in_terminal(_: &[String], _: Option<&str>) -> bool {
        false
    }
    pub fn codex_in_terminal_with(_: &[String], _: Option<&str>, _: &[(String, String)]) -> bool {
        false
    }
    pub fn agent_in_terminal(_: &std::path::Path, _: &[String], _: Option<&str>) -> bool {
        false
    }
    pub fn reply(_: &str, _: &[String], _: &str, _: Option<&str>) -> bool {
        false
    }
    pub fn press(_: &[u8], _: &str, _: Option<&str>) -> bool {
        false
    }
    pub fn screen(_: &str, _: Option<&str>) -> Option<String> {
        None
    }
}

pub use platform::{
    agent_in_terminal, claude, codex, codex_in_terminal, codex_in_terminal_with, executable,
    in_terminal, press, reply, screen,
};

/// A model a new session can start with. `id` None keeps the agent's own
/// default; `detail` names that default when it can be told.
#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct NewSessionModel {
    pub id: Option<String>,
    pub name: String,
    pub detail: Option<String>,
    /// How hard the model can think (#289), in the agent's order; empty when
    /// it takes no effort or the agent doesn't say.
    pub efforts: Vec<NewSessionEffort>,
    /// The level it starts at when none is picked: what the agent's settings
    /// say, else the model's own default.
    pub default_effort: Option<String>,
}

impl NewSessionModel {
    fn named(id: &str, name: &str) -> NewSessionModel {
        NewSessionModel {
            id: Some(id.to_owned()),
            name: name.to_owned(),
            detail: None,
            efforts: Vec::new(),
            default_effort: None,
        }
    }

    fn fallback(detail: Option<String>) -> NewSessionModel {
        NewSessionModel {
            id: None,
            name: String::new(),
            detail,
            efforts: Vec::new(),
            default_effort: None,
        }
    }
}

/// A reasoning effort a model takes, under the agent's own name, with what
/// the agent marks it with ("Recommended", a usage warning, its default).
#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct NewSessionEffort {
    pub id: String,
    pub name: String,
    pub detail: Option<String>,
}

/// An effort goes on a command line, so only a plain word passes: `low`,
/// `xhigh`, `max`.
pub fn is_effort(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 32
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_' || b == b'-')
}

/// A level as the agent's own picker names it, for an agent that keeps only
/// ids (Codex).
pub fn effort_name(id: &str) -> String {
    if id == "xhigh" {
        return "Extra high".to_owned();
    }
    let mut chars = id.chars();
    chars
        .next()
        .map(|first| first.to_uppercase().chain(chars).collect())
        .unwrap_or_default()
}

/// What the phone types into Claude Code to switch a session's model and
/// effort (#497): Claude Code's own `/model <model>` and `/effort <level>`,
/// which hold from its next turn. `model` None is the account's default
/// (`/model default`); `effort` "" is the model's own (`/effort auto`) and
/// None leaves it. None when either isn't a plain word. As
/// `ClaudeModelCommands` on the Mac (phone_cases.json "picks").
pub fn model_commands(model: Option<&str>, effort: Option<&str>) -> Option<Vec<String>> {
    let model = model.unwrap_or("default");
    if !is_model(model) {
        return None;
    }
    let mut commands = vec![format!("/model {model}")];
    if let Some(effort) = effort {
        let level = if effort.is_empty() { "auto" } else { effort };
        if !is_effort(level) {
            return None;
        }
        commands.push(format!("/effort {level}"));
    }
    Some(commands)
}

/// A model goes typed into a terminal, so only an alias or an id passes:
/// `opus`, `claude-opus-5-5[1m]`, a provider's `us.anthropic.…:0`.
pub fn is_model(id: &str) -> bool {
    !id.is_empty()
        && id.chars().count() <= 100
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || "-._[]:@".contains(c))
}

/// How Claude Code took a `/model` or `/effort` the phone typed (#497):
/// what it wrote back, and when Return may answer the question it asks
/// first. As `ClaudeModelSwitch` on the Mac (phone_cases.json "picks").
pub mod model_switch {
    use std::path::{Path, PathBuf};

    use serde_json::Value;

    use crate::sessions::models::SessionRecord;

    #[derive(Clone, Debug, PartialEq)]
    pub enum Outcome {
        Switched,
        /// Anything else Claude Code said: kept the model, a consent or a
        /// hook said no, an unknown model.
        Kept(String),
    }

    /// What Claude Code answered `command` ("model" or "effort") with, in
    /// the transcript lines written since it was typed; None while it
    /// hasn't. It records the command, then its output
    /// (`<local-command-stdout>`): "Set model to `Sonnet 5.5`…", "Set effort
    /// level to low…" or "Effort level set to auto…" when it switched, "Kept
    /// model as `Opus 5.5`" when its question was declined. Kept as
    /// `expected` (the model's name) is that model too.
    pub fn outcome(text: &str, command: &str, expected: Option<&str>) -> Option<Outcome> {
        let asked_for = format!("<command-name>/{command}</command-name>");
        let mut asked = false;
        for line in text.lines() {
            let Ok(json) = serde_json::from_str::<Value>(line) else {
                continue;
            };
            if !matches!(json["type"].as_str(), Some("user" | "system")) {
                continue;
            }
            let content = content(&json);
            if content.contains(&asked_for) {
                asked = true;
            } else if asked
                && let Some(said) = between(
                    &content,
                    "<local-command-stdout>",
                    "</local-command-stdout>",
                )
            {
                return Some(verdict(said, command, expected));
            }
        }
        None
    }

    pub fn verdict(said: &str, command: &str, expected: Option<&str>) -> Outcome {
        let said = said.trim();
        let switched = if command == "model" {
            said.starts_with("Set model to ")
                || said.starts_with("Model set to ")
                || (said.starts_with("Kept model as ")
                    && expected.is_some_and(|name| {
                        between(said, "`", "`").is_some_and(|kept| kept.eq_ignore_ascii_case(name))
                    }))
        } else {
            said.starts_with("Set effort level to ") || said.starts_with("Effort level set to ")
        };
        if switched {
            Outcome::Switched
        } else {
            Outcome::Kept(said.to_owned())
        }
    }

    /// Whether Return may take the question the session waits on: Claude
    /// Code's own dialog ("dialog open", never a permission prompt), while
    /// Openbar holds no request of the session's and no PreModelSwitch hook
    /// may have asked, which is the person's to answer. The session took
    /// input before the command, so a dialog now opened after it.
    pub fn confirms(waiting_for: Option<&str>, open_ask: bool, hook_asks: bool) -> bool {
        waiting_for == Some(SessionRecord::DIALOG_OPEN) && !open_ask && !hook_asks
    }

    /// Whether `ready` comes true within `tries` looks, `pause` apart.
    /// Claude Code's dialog takes a moment to close after Return, and its
    /// registry, and the island's look, a moment more to say so: the next
    /// command waits for that rather than meet the dialog as a request.
    pub fn wait_until(
        tries: u32,
        pause: std::time::Duration,
        mut ready: impl FnMut() -> bool,
    ) -> bool {
        for attempt in 0..tries.max(1) {
            if ready() {
                return true;
            }
            if attempt + 1 < tries {
                std::thread::sleep(pause);
            }
        }
        false
    }

    /// A background job's screen asking to switch, its Yes first.
    pub fn asks_to_switch(screen: &str) -> bool {
        (screen.contains("Switch model?") || screen.contains("Change effort level?"))
            && screen.contains("Yes, switch to")
            && !screen.contains("PreModelSwitch")
    }

    /// Whether any of these settings sets a PreModelSwitch hook.
    pub fn hook_asks(settings: &[Vec<u8>]) -> bool {
        settings.iter().any(|data| {
            serde_json::from_slice::<Value>(data).is_ok_and(|json| {
                json["hooks"]["PreModelSwitch"]
                    .as_array()
                    .is_some_and(|hooks| !hooks.is_empty())
            })
        })
    }

    /// The settings that could set one for a session: its account's, the
    /// project's, and the managed ones in `managed`: `managed-settings.json`
    /// and the `.json` drop-ins of `managed-settings.d`.
    pub fn settings_files(
        config_home: Option<&str>,
        cwd: &str,
        home: &Path,
        managed: &Path,
    ) -> Vec<PathBuf> {
        let account = config_home
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join(".claude"));
        let project = Path::new(cwd).join(".claude");
        let mut added: Vec<PathBuf> = std::fs::read_dir(managed.join("managed-settings.d"))
            .into_iter()
            .flatten()
            .flatten()
            .map(|entry| entry.path())
            .filter(|path| path.extension().is_some_and(|e| e == "json"))
            .collect();
        added.sort();
        let mut files = vec![
            account.join("settings.json"),
            project.join("settings.json"),
            project.join("settings.local.json"),
            managed.join("managed-settings.json"),
        ];
        files.extend(added);
        files
    }

    /// Where Claude Code reads its managed settings (2.1.318): Program Files
    /// on Windows, `/etc/claude-code` on Linux.
    pub fn managed_folder() -> PathBuf {
        if cfg!(windows) {
            PathBuf::from(r"C:\Program Files\ClaudeCode")
        } else if cfg!(target_os = "macos") {
            PathBuf::from("/Library/Application Support/ClaudeCode")
        } else {
            PathBuf::from("/etc/claude-code")
        }
    }

    fn content(json: &Value) -> String {
        let value = if json["content"].is_null() {
            &json["message"]["content"]
        } else {
            &json["content"]
        };
        match value {
            Value::String(text) => text.clone(),
            Value::Array(blocks) => blocks
                .iter()
                .filter_map(|b| b["text"].as_str())
                .collect::<Vec<_>>()
                .join("\n"),
            _ => String::new(),
        }
    }

    fn between<'a>(text: &'a str, open: &str, close: &str) -> Option<&'a str> {
        let start = text.find(open)? + open.len();
        let end = text[start..].find(close)? + start;
        Some(&text[start..end])
    }
}

/// Claude Code's aliases for its latest models (`claude --help`), so the
/// list doesn't age with each release.
pub const CLAUDE_ALIASES: [&str; 4] = ["fable", "opus", "sonnet", "haiku"];

/// What each alias points to when Claude Code hasn't cached its model
/// catalog yet (it never ran). Claude Code's own catalog wins otherwise.
pub const CLAUDE_LATEST: [(&str, &str); 4] = [
    ("fable", "claude-fable-5-2"),
    ("opus", "claude-opus-5-5"),
    ("sonnet", "claude-sonnet-5-5"),
    ("haiku", "claude-haiku-5-5"),
];

/// The model catalog Claude Code caches in `cache/model-catalog`: what each
/// alias points to, each model's name, and the model it starts with.
#[derive(Debug, Default, Clone, PartialEq)]
pub struct ClaudeCatalog {
    pub aliases: HashMap<String, String>,
    pub names: HashMap<String, String>,
    pub current: Option<String>,
    /// The efforts each model takes (`thinking.effort_options`), empty for one
    /// that takes none (`thinking.type` "none").
    pub efforts: HashMap<String, Vec<NewSessionEffort>>,
    /// Each model's own default effort (`runtime.default_effort`, else the
    /// option marked Recommended).
    pub default_efforts: HashMap<String, String>,
    /// Each model's context window in tokens (`runtime.max_input_tokens`), for
    /// the context ring (#308). Absent where this Claude Code's catalog has none.
    pub windows: HashMap<String, i64>,
}

impl ClaudeCatalog {
    /// The window of a model as a transcript names it: the id itself, or the
    /// longest catalog id it starts with (a dated id of a listed model).
    pub fn window_of(&self, model: &str) -> Option<i64> {
        let model = model.split('[').next().unwrap_or(model);
        self.windows.get(model).copied().or_else(|| {
            self.windows
                .iter()
                .filter(|(id, _)| model.starts_with(id.as_str()))
                .max_by_key(|(id, _)| id.len())
                .map(|(_, window)| *window)
        })
    }
}

/// The effort Claude Code's settings start each model at:
/// `modelSettings.<id>.effortLevel`, what `/effort` saves. Claude Code 2.1.318
/// takes low to xhigh there (max is for one session only) and starts no model
/// at a top-level `effortLevel` in these settings.
#[derive(Debug, Default, Clone, PartialEq)]
pub struct ClaudeEffortSettings {
    pub per_model: HashMap<String, String>,
}

const SAVED_EFFORTS: [&str; 4] = ["low", "medium", "high", "xhigh"];

/// A model's effort options and the one marked Recommended.
pub fn claude_efforts(thinking: &Value) -> (Vec<NewSessionEffort>, Option<String>) {
    if thinking.get("type").and_then(Value::as_str) == Some("none") {
        return (Vec::new(), None);
    }
    let mut efforts: Vec<NewSessionEffort> = Vec::new();
    let mut recommended = None;
    for option in thinking
        .get("effort_options")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
    {
        let Some(id) = option.get("id").and_then(Value::as_str) else {
            continue;
        };
        if !is_effort(id) || efforts.iter().any(|e| e.id == id) {
            continue;
        }
        let name = option
            .get("name")
            .and_then(Value::as_str)
            .filter(|n| !n.is_empty())
            .map(str::to_owned)
            .unwrap_or_else(|| effort_name(id));
        let badge = option
            .pointer("/badge/message")
            .and_then(Value::as_str)
            .filter(|b| !b.is_empty());
        if badge == Some("Recommended") {
            recommended = Some(id.to_owned());
        }
        efforts.push(NewSessionEffort {
            id: id.to_owned(),
            name,
            detail: badge.map(str::to_owned),
        });
    }
    (efforts, recommended)
}

/// The efforts Claude Code's settings start models at.
pub fn claude_effort_setting(data: &[u8]) -> ClaudeEffortSettings {
    let Ok(value) = serde_json::from_slice::<Value>(data) else {
        return ClaudeEffortSettings::default();
    };
    let mut settings = ClaudeEffortSettings::default();
    for (id, model) in value
        .get("modelSettings")
        .and_then(Value::as_object)
        .into_iter()
        .flatten()
    {
        if let Some(level) = model
            .get("effortLevel")
            .and_then(Value::as_str)
            .filter(|e| SAVED_EFFORTS.contains(e))
        {
            settings.per_model.insert(id.clone(), level.to_owned());
        }
    }
    settings
}

/// The catalog's id for an alias or a full name: `opus` and
/// `claude-opus-5-5[1m]` are both `claude-opus-5-5`.
pub fn claude_id(model: &str, catalog: Option<&ClaudeCatalog>) -> String {
    let base = model.split('[').next().unwrap_or(model).trim();
    let alias = base.to_ascii_lowercase();
    catalog
        .and_then(|c| c.aliases.get(&alias).cloned())
        .or_else(|| {
            CLAUDE_LATEST
                .iter()
                .find(|(a, _)| *a == alias)
                .map(|(_, id)| (*id).to_owned())
        })
        .unwrap_or_else(|| base.to_owned())
}

/// The freshest of the cached catalogs, one per account Claude Code signed
/// in with.
pub fn claude_catalog(files: &[Vec<u8>]) -> Option<ClaudeCatalog> {
    files
        .iter()
        .filter_map(|data| {
            let value: Value = serde_json::from_slice(data).ok()?;
            let body = value.get("catalog")?;
            let config = body.get("config")?;
            let mut catalog = ClaudeCatalog::default();
            for model in config
                .get("models")
                .and_then(Value::as_array)
                .into_iter()
                .flatten()
            {
                let id = model.get("id").and_then(Value::as_str).unwrap_or("");
                let name = model.get("name").and_then(Value::as_str).unwrap_or("");
                if !id.is_empty() && !name.is_empty() {
                    catalog.names.insert(id.to_owned(), name.to_owned());
                }
                if let Some(window) = model
                    .pointer("/runtime/max_input_tokens")
                    .and_then(Value::as_i64)
                    .filter(|w| *w > 0 && !id.is_empty())
                {
                    catalog.windows.insert(id.to_owned(), window);
                }
                if let Some(thinking) = model.get("thinking").filter(|_| !id.is_empty()) {
                    let (efforts, recommended) = claude_efforts(thinking);
                    let runtime = model
                        .pointer("/runtime/default_effort")
                        .and_then(Value::as_str)
                        .map(str::to_owned);
                    if let Some(fallback) = [runtime, recommended]
                        .into_iter()
                        .flatten()
                        .find(|level| efforts.iter().any(|e| &e.id == level))
                    {
                        catalog.default_efforts.insert(id.to_owned(), fallback);
                    }
                    catalog.efforts.insert(id.to_owned(), efforts);
                }
            }
            for (alias, target) in config
                .get("provider_alias_targets")
                .and_then(Value::as_object)
                .into_iter()
                .flatten()
            {
                if let Some(id) = target
                    .get("default")
                    .and_then(Value::as_str)
                    .filter(|id| !id.is_empty())
                {
                    catalog.aliases.insert(alias.clone(), id.to_owned());
                }
            }
            catalog.current = body
                .get("state")
                .and_then(|s| s.get("model"))
                .and_then(Value::as_str)
                .filter(|m| !m.is_empty())
                .map(str::to_owned);
            if catalog.names.is_empty() && catalog.aliases.is_empty() {
                return None;
            }
            let fetched = value
                .get("fetchedAt")
                .and_then(Value::as_f64)
                .unwrap_or(0.0);
            Some((fetched, catalog))
        })
        .max_by(|a, b| a.0.total_cmp(&b.0))
        .map(|(_, catalog)| catalog)
}

/// The default (named by `current`, the settings' model, or else the model
/// Claude Code starts with), then the aliases. The island words the default itself.
pub fn claude_models(
    current: Option<&str>,
    catalog: Option<&ClaudeCatalog>,
    settings: Option<&ClaudeEffortSettings>,
) -> Vec<NewSessionModel> {
    // `default` in the settings leaves it to the account, as no setting does.
    let picked = current
        .filter(|m| !m.eq_ignore_ascii_case("default"))
        .or_else(|| catalog.and_then(|c| c.current.as_deref()));
    let with_efforts = |mut model: NewSessionModel, name: Option<&str>| {
        let (Some(name), Some(catalog)) = (name, catalog) else {
            return model;
        };
        let id = claude_id(name, Some(catalog));
        model.efforts = catalog.efforts.get(&id).cloned().unwrap_or_default();
        model.default_effort = [
            settings.and_then(|s| s.per_model.get(&id).cloned()),
            catalog.default_efforts.get(&id).cloned(),
        ]
        .into_iter()
        .flatten()
        .find(|level| model.efforts.iter().any(|e| &e.id == level));
        model
    };
    let mut models = vec![with_efforts(
        NewSessionModel::fallback(picked.map(|m| claude_name(m, catalog))),
        picked,
    )];
    models.extend(CLAUDE_ALIASES.iter().map(|alias| {
        with_efforts(
            NewSessionModel::named(alias, &claude_name(alias, catalog)),
            Some(alias),
        )
    }));
    models
}

/// An alias or full model name as a person reads it, with its version:
/// `opus` as Opus 5.5, `claude-opus-5-5[1m]` as Opus 5.5 (1M).
pub fn claude_name(model: &str, catalog: Option<&ClaudeCatalog>) -> String {
    let (base, tag) = match model.split_once('[') {
        Some((base, rest)) => (base.trim(), rest.split(']').next().unwrap_or("")),
        None => (model.trim(), ""),
    };
    let alias = base.to_ascii_lowercase();
    let id = catalog
        .and_then(|c| c.aliases.get(&alias).cloned())
        .or_else(|| {
            CLAUDE_LATEST
                .iter()
                .find(|(a, _)| *a == alias)
                .map(|(_, id)| (*id).to_owned())
        })
        .unwrap_or_else(|| base.to_owned());
    let name = catalog
        .and_then(|c| c.names.get(&id).cloned())
        .unwrap_or_else(|| {
            if id.to_ascii_lowercase().starts_with("claude-") {
                crate::agent_usage::model_display_name(&id)
            } else {
                base.to_owned()
            }
        });
    if tag.is_empty() {
        name
    } else {
        format!("{name} ({})", tag.to_ascii_uppercase())
    }
}

/// The `model` Claude Code's settings name, if any.
pub fn claude_setting(data: &[u8]) -> Option<String> {
    let value: Value = serde_json::from_slice(data).ok()?;
    value
        .get("model")?
        .as_str()
        .filter(|m| !m.is_empty())
        .map(str::to_owned)
}

/// Codex's listed models from its `models_cache.json`, in its own order, once each.
pub fn codex_catalog(data: Option<&[u8]>) -> Vec<NewSessionModel> {
    let Some(value) = data.and_then(|d| serde_json::from_slice::<Value>(d).ok()) else {
        return Vec::new();
    };
    let Some(models) = value.get("models").and_then(Value::as_array) else {
        return Vec::new();
    };
    let mut shown: Vec<(i64, usize, NewSessionModel)> = models
        .iter()
        .enumerate()
        .filter_map(|(index, model)| {
            let id = model
                .get("slug")
                .or_else(|| model.get("id"))
                .and_then(Value::as_str)?;
            let visibility = model
                .get("visibility")
                .and_then(Value::as_str)
                .unwrap_or("list");
            if id.is_empty() || visibility != "list" {
                return None;
            }
            let name = model
                .get("display_name")
                .or_else(|| model.get("displayName"))
                .and_then(Value::as_str)
                .filter(|n| !n.is_empty())
                .unwrap_or(id);
            let priority = model
                .get("priority")
                .and_then(Value::as_i64)
                .unwrap_or(i64::MAX);
            let mut listed = NewSessionModel::named(id, name);
            let fallback = model.get("default_reasoning_level").and_then(Value::as_str);
            listed.efforts = codex_efforts(model.get("supported_reasoning_levels"), fallback);
            listed.default_effort = fallback
                .filter(|f| listed.efforts.iter().any(|e| e.id == *f))
                .map(str::to_owned);
            Some((priority, index, listed))
        })
        .collect();
    shown.sort_by_key(|(priority, index, _)| (*priority, *index));
    let mut seen = std::collections::HashSet::new();
    shown
        .into_iter()
        .map(|(_, _, model)| model)
        .filter(|model| seen.insert(model.id.clone()))
        .collect()
}

/// The levels a Codex model takes (`supported_reasoning_levels`, each
/// `{effort, description}`), its default marked as Codex's picker marks it.
pub fn codex_efforts(levels: Option<&Value>, fallback: Option<&str>) -> Vec<NewSessionEffort> {
    let mut efforts: Vec<NewSessionEffort> = Vec::new();
    for level in levels.and_then(Value::as_array).into_iter().flatten() {
        let Some(id) = level
            .get("effort")
            .and_then(Value::as_str)
            .or_else(|| level.as_str())
        else {
            continue;
        };
        if !is_effort(id) || efforts.iter().any(|e| e.id == id) {
            continue;
        }
        efforts.push(NewSessionEffort {
            id: id.to_owned(),
            name: effort_name(id),
            detail: (Some(id) == fallback).then(|| "default".to_owned()),
        });
    }
    efforts
}

/// The top-level `model = "…"` of a `config.toml`; one inside a table is a
/// profile's or a provider's, not the default.
pub fn codex_setting(toml: &str) -> Option<String> {
    codex_setting_of(toml, "model")
}

/// A top-level `key = "…"` of a `config.toml`.
pub fn codex_setting_of(toml: &str, wanted: &str) -> Option<String> {
    for raw in toml.lines() {
        let line = raw.trim();
        if line.starts_with('[') {
            return None;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        if key.trim() != wanted {
            continue;
        }
        let mut value = value.trim();
        if let Some(hash) = value.find(" #") {
            value = value[..hash].trim();
        }
        let quoted = value.len() >= 2
            && ((value.starts_with('"') && value.ends_with('"'))
                || (value.starts_with('\'') && value.ends_with('\'')));
        if !quoted {
            return None;
        }
        let inner = &value[1..value.len() - 1];
        return (!inner.is_empty()).then(|| inner.to_owned());
    }
    None
}

/// The default (named by `config.toml`, else Codex's first), then the catalog.
pub fn codex_models(cache: Option<&[u8]>, config: Option<&str>) -> Vec<NewSessionModel> {
    let configured_effort = config.and_then(|c| codex_setting_of(c, "model_reasoning_effort"));
    // `model_reasoning_effort` applies to every model that takes it.
    let listed: Vec<NewSessionModel> = codex_catalog(cache)
        .into_iter()
        .map(|mut model| {
            if let Some(level) = configured_effort
                .as_ref()
                .filter(|level| model.efforts.iter().any(|e| &&e.id == level))
            {
                model.default_effort = Some(level.clone());
            }
            model
        })
        .collect();
    let configured = config.and_then(codex_setting);
    let resolved = match &configured {
        Some(id) => listed.iter().find(|m| m.id.as_deref() == Some(id.as_str())),
        None => listed.first(),
    };
    let detail = match &configured {
        Some(id) => Some(
            resolved
                .map(|m| m.name.clone())
                .unwrap_or_else(|| id.clone()),
        ),
        None => listed.first().map(|m| m.name.clone()),
    };
    let mut fallback = NewSessionModel::fallback(detail);
    if let Some(resolved) = resolved {
        fallback.efforts = resolved.efforts.clone();
        fallback.default_effort = resolved.default_effort.clone();
    }
    let mut models = vec![fallback];
    models.extend(listed);
    models
}

/// The models Grok CLI lists as it starts (`modelState` in its answer to
/// `initialize`), its default first (#602).
pub fn grok_models(state: &Value) -> Vec<NewSessionModel> {
    let text = |value: &Value, key: &str| {
        value
            .get(key)
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .map(str::to_owned)
    };
    let listed: Vec<NewSessionModel> = state
        .get("availableModels")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|model| {
            // It goes on a command line; a model of the person's own may name its maker.
            let id = text(model, "modelId").filter(|id| is_model(&id.replace('/', "-")))?;
            let name = text(model, "name").unwrap_or_else(|| id.clone());
            let meta = model.get("_meta");
            let efforts: Vec<NewSessionEffort> = meta
                .filter(|m| m.get("supportsReasoningEffort") != Some(&Value::Bool(false)))
                .and_then(|m| m.get("reasoningEfforts"))
                .and_then(Value::as_array)
                .into_iter()
                .flatten()
                .filter_map(|effort| {
                    let id = text(effort, "value")
                        .or_else(|| text(effort, "id"))
                        .filter(|id| is_effort(id))?;
                    let default = effort.get("default") == Some(&Value::Bool(true));
                    Some(NewSessionEffort {
                        name: effort_name(&id),
                        detail: default.then(|| "default".to_owned()),
                        id,
                    })
                })
                .collect();
            let default_effort = meta
                .and_then(|m| text(m, "reasoningEffort"))
                .filter(|level| efforts.iter().any(|e| &e.id == level));
            Some(NewSessionModel {
                id: Some(id),
                name,
                detail: None,
                efforts,
                default_effort,
            })
        })
        .collect();
    if listed.is_empty() {
        return Vec::new();
    }
    let current = text(state, "currentModelId");
    let resolved = listed.iter().find(|m| m.id == current);
    let mut fallback =
        NewSessionModel::fallback(resolved.map(|m| m.name.clone()).or(current.clone()));
    if let Some(resolved) = resolved {
        fallback.efforts = resolved.efforts.clone();
        fallback.default_effort = resolved.default_effort.clone();
    }
    let mut models = vec![fallback];
    models.extend(listed);
    models
}

/// The arguments that start Codex's terminal UI. Codex takes an effort only
/// as a setting, which `-c` overrides for this run alone; nothing is written
/// to `config.toml`. A bare word isn't TOML, so Codex reads it as the string
/// itself, and no quote has to survive a console's quoting.
pub fn codex_start_arguments(
    prompt: &str,
    images: &[String],
    model: Option<&str>,
    effort: Option<&str>,
) -> Vec<String> {
    let mut arguments = Vec::new();
    if let Some(model) = model.filter(|m| !m.is_empty()) {
        arguments.push("-m".to_owned());
        arguments.push(model.to_owned());
    }
    if let Some(effort) = effort.filter(|e| is_effort(e)) {
        arguments.push("-c".to_owned());
        arguments.push(format!("model_reasoning_effort={effort}"));
    }
    for image in images {
        arguments.push("-i".to_owned());
        arguments.push(image.clone());
    }
    let prompt = prompt.trim();
    if !prompt.is_empty() {
        arguments.push("--".to_owned());
        arguments.push(prompt.to_owned());
    }
    arguments
}

/// Starts Codex's shared app-server, which runs threads with no terminal.
pub const CODEX_DAEMON_START: [&str; 3] = ["app-server", "daemon", "start"];

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_hook_in_managed_settings_or_their_drop_ins_counts() {
        let managed = std::env::temp_dir().join(format!("phone-managed-{}", std::process::id()));
        let drop_ins = managed.join("managed-settings.d");
        std::fs::create_dir_all(&drop_ins).unwrap();
        let hook =
            r#"{"hooks":{"PreModelSwitch":[{"hooks":[{"type":"command","command":"check"}]}]}}"#;
        std::fs::write(drop_ins.join("20-models.json"), hook).unwrap();
        std::fs::write(drop_ins.join("notes.txt"), hook).unwrap();
        let files = model_switch::settings_files(
            Some("/home/me/.claude-work"),
            "/w/app",
            std::path::Path::new("/home/me"),
            &managed,
        );
        let names: Vec<_> = files
            .iter()
            .map(|f| f.file_name().unwrap().to_string_lossy().into_owned())
            .collect();
        assert_eq!(
            names,
            [
                "settings.json",
                "settings.json",
                "settings.local.json",
                "managed-settings.json",
                "20-models.json"
            ]
        );
        let read: Vec<Vec<u8>> = files.iter().filter_map(|f| std::fs::read(f).ok()).collect();
        assert!(model_switch::hook_asks(&read), "a hook in a drop-in counts");
        let _ = std::fs::remove_dir_all(&managed);
        let folder = model_switch::managed_folder();
        if cfg!(windows) {
            assert_eq!(
                folder,
                std::path::PathBuf::from(r"C:\Program Files\ClaudeCode")
            );
        } else if cfg!(target_os = "linux") {
            assert_eq!(folder, std::path::PathBuf::from("/etc/claude-code"));
        }
    }

    #[test]
    fn the_next_command_waits_for_the_dialog_to_close() {
        let zero = std::time::Duration::ZERO;
        let mut looks = 0;
        assert!(model_switch::wait_until(5, zero, || {
            looks += 1;
            looks == 3
        }));
        assert_eq!(looks, 3, "it looks again until the dialog has closed");
        let mut looks = 0;
        assert!(!model_switch::wait_until(4, zero, || {
            looks += 1;
            false
        }));
        assert_eq!(looks, 4, "and gives up after its looks");
    }

    #[test]
    fn claude_codes_answer_to_a_switch_reads_as_on_the_mac() {
        let cases: serde_json::Value =
            serde_json::from_str(include_str!("../phone/phone_cases.json")).unwrap();
        let picks = &cases["picks"];
        assert!(!picks["outcomes"].as_array().unwrap().is_empty());
        for item in picks["outcomes"].as_array().unwrap() {
            let text = item["lines"]
                .as_array()
                .unwrap()
                .iter()
                .map(|l| l.as_str().unwrap())
                .collect::<Vec<_>>()
                .join("\n");
            let got = model_switch::outcome(
                &text,
                item["command"].as_str().unwrap(),
                item["expected"].as_str(),
            )
            .map(|o| match o {
                model_switch::Outcome::Switched => "switched",
                model_switch::Outcome::Kept(_) => "kept",
            });
            assert_eq!(got, item["expect"].as_str(), "{}", item["name"]);
        }
        for item in picks["confirms"].as_array().unwrap() {
            assert_eq!(
                model_switch::confirms(
                    item["waitingFor"].as_str(),
                    item["openAsk"].as_bool().unwrap(),
                    item["hookAsks"].as_bool().unwrap()
                ),
                item["expect"].as_bool().unwrap(),
                "{item}"
            );
        }
        for item in picks["screens"].as_array().unwrap() {
            assert_eq!(
                model_switch::asks_to_switch(item["screen"].as_str().unwrap()),
                item["expect"].as_bool().unwrap(),
                "{item}"
            );
        }
        for item in picks["hooks"].as_array().unwrap() {
            let settings: Vec<Vec<u8>> = item["settings"]
                .as_array()
                .unwrap()
                .iter()
                .map(|s| serde_json::to_vec(s).unwrap())
                .collect();
            assert_eq!(
                model_switch::hook_asks(&settings),
                item["expect"].as_bool().unwrap(),
                "{item}"
            );
        }
    }

    #[test]
    fn the_phone_types_claude_codes_own_model_commands() {
        let cases: serde_json::Value =
            serde_json::from_str(include_str!("../phone/phone_cases.json")).unwrap();
        let items = cases["picks"]["commands"].as_array().unwrap();
        assert!(!items.is_empty());
        for item in items {
            let expected: Option<Vec<String>> =
                serde_json::from_value(item["expect"].clone()).unwrap();
            assert_eq!(
                model_commands(item["model"].as_str(), item["effort"].as_str()),
                expected,
                "{item}"
            );
        }
    }

    fn job(
        id: &str,
        pid: Option<i32>,
        started: Option<Time>,
        state: Option<BackgroundState>,
    ) -> Job {
        Job {
            id: id.into(),
            session_id: format!("{id}-s"),
            cwd: format!("C:\\p\\{id}"),
            name: id.into(),
            state,
            pid,
            started,
            config_home: None,
        }
    }

    #[test]
    fn the_list_from_what_claude_code_prints() {
        let output = br#"[{"pid":17514,"cwd":"/x","kind":"interactive","sessionId":"i","name":"mine","status":"idle"},
          {"pid":18198,"id":"a5b5e11e","cwd":"/tmp/one","kind":"background","startedAt":1793486734159,"sessionId":"a5-ad","name":"one","status":"idle","state":"done"},
          {"id":"b7f26484","cwd":"/tmp/two","kind":"background","sessionId":"b7-ad","state":"something new"}]"#;
        let jobs = decode(output, Some("H")).unwrap();
        assert_eq!(jobs.len(), 2, "only background sessions");
        assert_eq!(jobs[0].state, Some(BackgroundState::Done));
        assert_eq!(jobs[0].pid, Some(18198));
        assert_eq!(jobs[0].config_home.as_deref(), Some("H"));
        assert!(jobs[1].ended());
        assert_eq!(jobs[1].state, None, "a state not known yet");
        assert_eq!(jobs[1].name, "two");
        assert!(decode(b"'claude agents --json' is disabled", None).is_none());
        assert_eq!(decode(b"[]", None), Some(vec![]));
    }

    #[test]
    fn a_record_names_its_job() {
        let of = |text: &str| {
            let value: Value = serde_json::from_str(text).unwrap();
            job_of_record(value.as_object().unwrap(), "abcdef1234567")
        };
        assert_eq!(
            of(r#"{"kind":"bg","jobId":"a5b5e11e"}"#).as_deref(),
            Some("a5b5e11e")
        );
        assert_eq!(of(r#"{"kind":"background"}"#).as_deref(), Some("abcdef12"));
        assert_eq!(of(r#"{"kind":"interactive"}"#), None);
        assert_eq!(of(r#"{}"#), None, "older Claude Code writes no kind");
    }

    #[test]
    fn ended_sessions_stay_a_while() {
        let now = 1_000_000.0;
        let old = now - 2.0 * KEPT_FOR;
        let jobs = [
            job("seen", None, Some(old), None),
            job("stale", None, Some(old), None),
            job("alive", Some(5), Some(old), None),
        ];
        let ends = endings(&jobs, &HashMap::new(), &["seen".to_owned()], now);
        assert_eq!(ends["seen"], now, "one seen alive ended just now");
        assert_eq!(ends["stale"], old);
        assert!(!ends.contains_key("alive"));
        let ids: Vec<&str> = kept(&jobs, &ends, now)
            .iter()
            .map(|j| j.id.as_str())
            .collect();
        assert_eq!(ids, ["seen"]);

        let many: Vec<Job> = (0..9)
            .map(|n| job(&format!("j{n}"), None, None, None))
            .collect();
        let times: HashMap<String, Time> = many
            .iter()
            .enumerate()
            .map(|(n, j)| (j.id.clone(), now - n as f64))
            .collect();
        let few = kept(&many, &times, now);
        assert_eq!(few.len(), KEPT_AT_MOST);
        assert_eq!(few[0].id, "j0");

        let row = ended_session(
            &job("r", None, None, Some(BackgroundState::Failed)),
            now,
            Some("main".into()),
        );
        assert_eq!(row.phase, SessionPhase::Idle);
        assert_eq!(row.host, HostKind::Background);
        assert_eq!(row.branch.as_deref(), Some("main"));
        assert!(
            !models::can_reply(&row),
            "it takes no reply until Open brings it back"
        );
        assert_eq!(
            models::SessionCounts::of(std::slice::from_ref(&row)),
            models::SessionCounts::default()
        );
    }

    #[test]
    fn agent_view_switched_off() {
        assert!(settings_disable(br#"{"disableAgentView":true}"#));
        assert!(!settings_disable(br#"{"disableAgentView":false}"#));
        assert!(settings_disable(
            br#"{"env":{"CLAUDE_CODE_DISABLE_AGENT_VIEW":"1"}}"#
        ));
        assert!(settings_disable(
            br#"{"env":{"CLAUDE_CODE_DISABLE_AGENT_VIEW":1}}"#
        ));
        assert!(!settings_disable(
            br#"{"env":{"CLAUDE_CODE_DISABLE_AGENT_VIEW":"0"}}"#
        ));
        assert!(!settings_disable(b"not json"));
        assert!(
            keeps_variable("PATH")
                && keeps_variable(DISABLE_VARIABLE)
                && keeps_variable("CLAUDE_CONFIG_DIR")
        );
        assert!(!keeps_variable("CLAUDECODE") && !keeps_variable("CLAUDE_CODE_SESSION_ID"));
    }

    #[test]
    fn the_screen_from_logs() {
        let sample = "\u{1b}7\u{1b}8\u{1b}[2J\u{1b}[H\u{1b}[H\r\u{1b}[1B\u{1b}[91m X\u{1b}[12G\u{1b}[39m\u{1b}[1mClaude Code\u{1b}[24G\u{1b}[22mv2.1.316\r\u{1b}[3B\u{1b}[100m❯ \u{1b}[97mSay hello\u{1b}[39m      \r\u{1b}[38B\u{1b}[49m·\u{1b}[3GBaking… \r\u{1b}[5Cend";
        assert_eq!(
            screen_text(sample.as_bytes()),
            " X         Claude Code v2.1.316\n\n❯ Say hello\n\n· Bakend…"
        );
        assert_eq!(screen_text(b""), "");
        assert_eq!(
            screen_text("\u{1b}]0;title\u{7}a\u{1b}[?25lb\u{1b}[".as_bytes()),
            "ab"
        );
        assert_eq!(screen_text("abc\u{1b}[1G\u{1b}[Kz".as_bytes()), "z");
        assert_eq!(screen_text("\u{1b}[99A\u{1b}[99Dq".as_bytes()), "q");
        assert_eq!(screen_text("e\u{301}x".as_bytes()).chars().count(), 2);
        assert!(!is_readable("⏺"), "a spinner alone");
        assert!(is_readable("Claude Code\n\n❯ hi\n⏺ hello"));
    }

    #[test]
    fn command_lines() {
        assert_eq!(
            start_arguments("-x", true, None, None, None, &[]),
            ["--bg", "--", "-x"]
        );
        assert_eq!(start_arguments("  ", true, None, None, None, &[]), ["--bg"]);
        assert!(start_arguments("", false, Some(""), None, Some(""), &[]).is_empty());
        assert_eq!(
            start_arguments("-x", true, Some("opus"), None, None, &[]),
            ["--bg", "--model", "opus", "--", "-x"]
        );
        // Claude Code makes the session's worktree itself.
        assert_eq!(
            start_arguments("go", true, Some("opus"), None, Some("fix"), &[]),
            ["--bg", "--model", "opus", "--worktree", "fix", "--", "go"]
        );
        assert_eq!(
            start_arguments("go", false, None, None, Some("fix"), &[]),
            ["--worktree", "fix", "--", "go"]
        );
        // Safe commands (#270) come before the prompt's `--`.
        assert_eq!(
            start_arguments(
                "go",
                true,
                None,
                None,
                None,
                &["Bash(git diff:*)".to_owned()]
            ),
            ["--bg", "--allowedTools", "Bash(git diff:*)", "--", "go"]
        );
        assert!(
            is_job_id("a5b5e11e")
                && !is_job_id("a b")
                && !is_job_id("")
                && !is_job_id("x\" & calc")
        );
        let user = Path::new("C:\\Users\\me");
        let standard = user.join(".claude");
        assert_eq!(
            config_variable(Some(&standard.to_string_lossy()), user),
            None
        );
        assert_eq!(
            config_variable(Some("D:\\c"), user).as_deref(),
            Some("D:\\c")
        );
        assert_eq!(config_variable(None, user), None);
        let found = locate(Some("C:\\nope;C:\\yes"), user, |p| {
            p == Path::new("C:\\yes").join("claude.cmd")
        });
        assert_eq!(found, Some(Path::new("C:\\yes").join("claude.cmd")));
        let native = user.join(".local").join("bin").join("claude.exe");
        assert_eq!(locate(None, user, |p| p == native), Some(native.clone()));
        assert_eq!(locate(None, user, |_| false), None);
    }

    #[test]
    fn hidden_attach_keystrokes() {
        let text = |steps: Vec<(Vec<u8>, u64)>| -> Vec<String> {
            steps
                .into_iter()
                .map(|(b, _)| String::from_utf8(b).unwrap())
                .collect()
        };
        assert_eq!(
            text(keystrokes("one\ntwo", &[])),
            ["\u{1b}[200~one\rtwo\u{1b}[201~", "\r"]
        );
        let both = keystrokes("look", &["a.png".to_owned(), "b.png".to_owned()]);
        assert_eq!(both[1].1, 1800, "time to read the images");
        assert_eq!(both.len(), 4);
        assert_eq!(keystrokes("", &["a.png".to_owned()]).len(), 2);
    }

    #[test]
    fn recent_folders_read() {
        assert_eq!(
            transcript_folder("C:\\Users\\me\\my.app"),
            "C--Users-me-my-app"
        );
        assert_eq!(projects(br#"{"projects":{"/a":{}}}"#), ["/a"]);
        assert!(projects(b"nope").is_empty());
        let user = Path::new("U");
        assert_eq!(
            config_file(&user.join(".claude"), user),
            user.join(".claude.json")
        );
        assert_eq!(
            config_file(&user.join(".claude-2"), user),
            user.join(".claude-2").join(".claude.json")
        );

        let root = std::env::temp_dir().join(format!("vs-recent-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let home = root.join(".claude");
        let (a, b) = (root.join("a"), root.join("b"));
        for folder in [&a, &b, &home.join("projects")] {
            std::fs::create_dir_all(folder).unwrap();
        }
        let config = serde_json::json!({"projects": {
            a.to_string_lossy(): {}, b.to_string_lossy(): {}, root.join("gone").to_string_lossy(): {}
        }});
        std::fs::write(root.join(".claude.json"), config.to_string()).unwrap();
        std::fs::create_dir_all(
            home.join("projects")
                .join(transcript_folder(&b.to_string_lossy())),
        )
        .unwrap();
        let read = recent_folders(&[home.clone(), root.join(".missing")], &root);
        let paths: Vec<&str> = read.iter().map(|f| f.path.as_str()).collect();
        assert_eq!(
            paths,
            [b.to_string_lossy(), a.to_string_lossy()],
            "worked in last first, a gone folder out"
        );
        let many: Vec<RecentFolder> = (0..20)
            .map(|n| RecentFolder {
                path: format!("/p{n}"),
                name: String::new(),
                config_home: None,
                used: None,
            })
            .collect();
        assert_eq!(ordered(many).len(), FOLDERS_AT_MOST);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn new_session_efforts() {
        // Claude Code's catalog, shaped as 2.1.318 caches it.
        let file = br#"{"fetchedAt":3,"catalog":{"config":{"models":[
          {"id":"claude-opus-5-5","name":"Opus 5.5","thinking":{"type":"effort","effort_options":[{"id":"low","name":"Low"},{"id":"medium","name":"Medium","badge":{"message":"Recommended","variant":"neutral"}},{"id":"high","name":"High"},{"id":"xhigh","name":"Extra"},{"id":"max","name":"Max","badge":{"message":"3.5x or more usage","variant":"warning"}}]},"runtime":{"default_effort":"medium"}},
          {"id":"claude-opus-4-6","name":"Opus 4.6","thinking":{"type":"effort","effort_options":[{"id":"low"},{"id":"high","name":"High","badge":{"message":"Recommended"}},{"id":"max","name":"Max"},{"id":"bad id; rm"},{"id":"low","name":"Again"}]}},
          {"id":"claude-haiku-4-5-20251001","name":"Haiku 4.5","thinking":{"type":"none"}},
          {"id":"claude-sonnet-5-5","name":"Sonnet 5.5"}],
          "provider_alias_targets":{"opus":{"default":"claude-opus-5-5"},"sonnet":{"default":"claude-sonnet-5-5"},"haiku":{"default":"claude-haiku-4-5-20251001"},"fable":{"default":"claude-opus-4-6"}}},
          "state":{"model":"claude-opus-4-6[1m]"}}}"#;
        let catalog = claude_catalog(&[file.to_vec()]).unwrap();
        let ids =
            |efforts: &[NewSessionEffort]| efforts.iter().map(|e| e.id.clone()).collect::<Vec<_>>();
        let opus = &catalog.efforts["claude-opus-5-5"];
        assert_eq!(ids(opus), ["low", "medium", "high", "xhigh", "max"]);
        assert_eq!(
            opus.iter().map(|e| e.name.as_str()).collect::<Vec<_>>(),
            ["Low", "Medium", "High", "Extra", "Max"]
        );
        assert_eq!(opus[1].detail.as_deref(), Some("Recommended"));
        assert_eq!(opus[4].detail.as_deref(), Some("3.5x or more usage"));
        assert_eq!(opus[0].detail, None);
        // Only the levels the model takes, once each, nothing that isn't a plain word.
        assert_eq!(
            ids(&catalog.efforts["claude-opus-4-6"]),
            ["low", "high", "max"]
        );
        assert_eq!(catalog.efforts["claude-opus-4-6"][0].name, "Low");
        assert!(catalog.efforts["claude-haiku-4-5-20251001"].is_empty());
        assert!(!catalog.efforts.contains_key("claude-sonnet-5-5"));
        assert_eq!(catalog.default_efforts["claude-opus-5-5"], "medium");
        assert_eq!(catalog.default_efforts["claude-opus-4-6"], "high");

        let models = claude_models(None, Some(&catalog), None);
        let by = |key: &str| {
            models
                .iter()
                .find(|m| m.id.as_deref().unwrap_or("") == key)
                .unwrap()
                .clone()
        };
        assert_eq!(by("opus").efforts.len(), 5);
        assert_eq!(by("opus").default_effort.as_deref(), Some("medium"));
        assert!(by("haiku").efforts.is_empty() && by("haiku").default_effort.is_none());
        assert!(by("sonnet").efforts.is_empty());
        // The default model, a full name with its context, gets that model's levels.
        assert_eq!(ids(&by("").efforts), ["low", "high", "max"]);
        assert_eq!(by("").default_effort.as_deref(), Some("high"));
        assert!(
            claude_models(None, None, None)
                .iter()
                .all(|m| m.efforts.is_empty())
        );

        // What the settings start a model at.
        // As Claude Code 2.1.318 reads them: only per model, max never,
        // nothing from a top-level effortLevel.
        let settings = claude_effort_setting(
            br#"{"effortLevel":"low","modelSettings":{"claude-opus-5-5":{"effortLevel":"xhigh"},"claude-opus-4-6":{"effortLevel":"xhigh"},"claude-sonnet-5-5":{"effortLevel":"max"},"x":{"effortLevel":"a b"}}}"#,
        );
        assert_eq!(settings.per_model.len(), 2);
        assert_eq!(settings.per_model["claude-opus-5-5"], "xhigh");
        assert!(!settings.per_model.contains_key("claude-sonnet-5-5"));
        let set = claude_models(None, Some(&catalog), Some(&settings));
        let set_by = |key: &str| {
            set.iter()
                .find(|m| m.id.as_deref().unwrap_or("") == key)
                .unwrap()
                .default_effort
                .clone()
        };
        assert_eq!(set_by("opus").as_deref(), Some("xhigh"));
        // A level the model lacks leaves the model's default.
        assert_eq!(set_by("fable").as_deref(), Some("high"));
        assert_eq!(
            claude_effort_setting(b"not json"),
            ClaudeEffortSettings::default()
        );

        // Codex's levels, shaped as 0.172 writes models_cache.json.
        let cache: &[u8] = br#"{"models":[{"slug":"gpt-a","display_name":"GPT A","visibility":"list","priority":1,"default_reasoning_level":"low","supported_reasoning_levels":[{"effort":"low","description":"Fast"},{"effort":"medium"},{"effort":"xhigh"},{"effort":"ultra"},{"effort":""}]},{"slug":"gpt-b","display_name":"GPT B","visibility":"list","priority":2,"default_reasoning_level":"medium","supported_reasoning_levels":["low","medium"]},{"slug":"gpt-c","visibility":"list","priority":3}]}"#;
        let codex = codex_models(Some(cache), None);
        assert_eq!(ids(&codex[1].efforts), ["low", "medium", "xhigh", "ultra"]);
        assert_eq!(
            codex[1]
                .efforts
                .iter()
                .map(|e| e.name.as_str())
                .collect::<Vec<_>>(),
            ["Low", "Medium", "Extra high", "Ultra"]
        );
        assert_eq!(codex[1].efforts[0].detail.as_deref(), Some("default"));
        assert_eq!(codex[1].default_effort.as_deref(), Some("low"));
        assert_eq!(ids(&codex[2].efforts), ["low", "medium"]);
        assert!(codex[3].efforts.is_empty());
        assert_eq!(codex[0].efforts, codex[1].efforts);
        assert_eq!(codex[0].default_effort.as_deref(), Some("low"));
        let configured = codex_models(
            Some(cache),
            Some("model = \"gpt-b\"\nmodel_reasoning_effort = \"low\"\n"),
        );
        assert_eq!(ids(&configured[0].efforts), ["low", "medium"]);
        assert_eq!(configured[0].default_effort.as_deref(), Some("low"));
        // A configured level the model lacks leaves the model's own.
        let lacking = codex_models(Some(cache), Some("model_reasoning_effort = \"ultra\""));
        assert_eq!(lacking[1].default_effort.as_deref(), Some("ultra"));
        assert_eq!(lacking[2].default_effort.as_deref(), Some("medium"));
        assert_eq!(
            codex_setting_of(
                "[profiles.x]\nmodel_reasoning_effort = \"high\"",
                "model_reasoning_effort"
            ),
            None
        );

        // How each agent takes it.
        assert_eq!(
            start_arguments(
                "go",
                true,
                Some("opus"),
                Some("high"),
                Some("w"),
                &["Bash(ls:*)".to_owned()]
            ),
            [
                "--bg",
                "--model",
                "opus",
                "--effort",
                "high",
                "--worktree",
                "w",
                "--allowedTools",
                "Bash(ls:*)",
                "--",
                "go"
            ]
        );
        assert!(start_arguments("", false, None, Some("x; rm"), None, &[]).is_empty());
        assert_eq!(
            codex_start_arguments("go", &[], Some("gpt-a"), Some("xhigh")),
            [
                "-m",
                "gpt-a",
                "-c",
                "model_reasoning_effort=xhigh",
                "--",
                "go"
            ]
        );
        assert_eq!(
            codex_start_arguments("go", &[], None, Some("")),
            ["--", "go"]
        );
        assert!(is_effort("xhigh") && !is_effort("") && !is_effort("High") && !is_effort("a\"b"));
    }

    #[test]
    fn new_session_models() {
        let claude = claude_models(Some("opus[1m]"), None, None);
        let ids: Vec<Option<&str>> = claude.iter().map(|m| m.id.as_deref()).collect();
        assert_eq!(
            ids,
            [
                None,
                Some("fable"),
                Some("opus"),
                Some("sonnet"),
                Some("haiku")
            ]
        );
        assert_eq!(claude[0].detail.as_deref(), Some("Opus 5.5 (1M)"));
        let names: Vec<&str> = claude[1..].iter().map(|m| m.name.as_str()).collect();
        assert_eq!(names, ["Fable 5.2", "Opus 5.5", "Sonnet 5.5", "Haiku 5.5"]);
        assert_eq!(claude_models(None, None, None)[0].detail, None);
        assert_eq!(claude_name("claude-fable-5-1", None), "Fable 5.1");
        assert_eq!(claude_name("claude-opus-5-5[1m]", None), "Opus 5.5 (1M)");
        assert_eq!(claude_name("my-proxy-model", None), "my-proxy-model");

        let older = br#"{"version":2,"fetchedAt":1,"catalog":{"config":{"models":[{"id":"claude-opus-5","name":"Opus 5"}],"provider_alias_targets":{"opus":{"default":"claude-opus-5"}}},"state":{"model":"claude-opus-5"}}}"#.to_vec();
        let newer = br#"{"version":2,"fetchedAt":2,"catalog":{"config":{"models":[{"id":"claude-opus-6","name":"Opus 6"},{"id":"claude-fable-6-1","name":"Fable 6.1 Preview"}],"provider_alias_targets":{"opus":{"default":"claude-opus-6","per_provider":{"gateway":"claude-opus-5"}},"fable":{"default":"claude-fable-6-1"},"sonnet":{"default":"claude-sonnet-6"}}},"state":{"model":"claude-fable-6-1"}}}"#.to_vec();
        let catalog = claude_catalog(&[
            older,
            newer,
            b"not json".to_vec(),
            br#"{"catalog":{}}"#.to_vec(),
        ]);
        assert_eq!(
            catalog
                .as_ref()
                .and_then(|c| c.aliases.get("opus"))
                .map(String::as_str),
            Some("claude-opus-6")
        );
        let resolved = claude_models(None, catalog.as_ref(), None);
        let names: Vec<&str> = resolved[1..].iter().map(|m| m.name.as_str()).collect();
        assert_eq!(
            names,
            ["Fable 6.1 Preview", "Opus 6", "Sonnet 6", "Haiku 5.5"]
        );
        assert_eq!(resolved[0].detail.as_deref(), Some("Fable 6.1 Preview"));
        assert_eq!(
            claude_models(Some("default"), catalog.as_ref(), None)[0]
                .detail
                .as_deref(),
            Some("Fable 6.1 Preview")
        );
        assert_eq!(
            claude_models(Some("sonnet"), catalog.as_ref(), None)[0]
                .detail
                .as_deref(),
            Some("Sonnet 6")
        );
        assert_eq!(claude_catalog(&[]), None);
        assert_eq!(claude_catalog(&[b"[]".to_vec()]), None);
        assert_eq!(
            claude_setting(br#"{"model":"sonnet","env":{}}"#).as_deref(),
            Some("sonnet")
        );
        assert_eq!(claude_setting(br#"{"model":""}"#), None);
        assert_eq!(claude_setting(b"not json"), None);

        let cache = br#"{"fetched_at":"x","models":[{"slug":"gpt-b","display_name":"GPT B","visibility":"list","priority":2},{"slug":"hidden","display_name":"Hidden","visibility":"hide","priority":0},{"slug":"gpt-a","display_name":"GPT A","visibility":"list","priority":1},{"slug":"gpt-c","display_name":"","priority":2},{"slug":"gpt-a","display_name":"Again","visibility":"list","priority":9},{"display_name":"No slug","visibility":"list","priority":0}]}"#;
        let catalog = codex_catalog(Some(cache));
        let ids: Vec<&str> = catalog.iter().filter_map(|m| m.id.as_deref()).collect();
        assert_eq!(ids, ["gpt-a", "gpt-b", "gpt-c"]);
        assert_eq!(catalog[2].name, "gpt-c");
        assert!(codex_catalog(None).is_empty() && codex_catalog(Some(b"[]")).is_empty());
        let codex = codex_models(Some(cache), Some("model = \"gpt-b\"\n"));
        assert_eq!(
            (codex[0].id.as_deref(), codex[0].detail.as_deref()),
            (None, Some("GPT B"))
        );
        assert_eq!(
            codex_models(Some(cache), None)[0].detail.as_deref(),
            Some("GPT A")
        );
        let alone = codex_models(None, Some("model = 'gpt-z'"));
        assert_eq!(alone.len(), 1);
        assert_eq!(alone[0].detail.as_deref(), Some("gpt-z"));

        assert_eq!(
            codex_setting("model = \"gpt-6.1-sol\"\nmodel_reasoning_effort = \"medium\"")
                .as_deref(),
            Some("gpt-6.1-sol")
        );
        assert_eq!(
            codex_setting("model_reasoning_effort = \"high\"\n  model=\"m\" # mine").as_deref(),
            Some("m")
        );
        assert_eq!(codex_setting("[profiles.fast]\nmodel = \"p\""), None);
        assert_eq!(codex_setting("model = gpt"), None);
        assert_eq!(codex_setting("model = \"\""), None);
        assert_eq!(codex_setting(""), None);

        assert_eq!(
            codex_start_arguments("-x", &[], Some("gpt-a"), None),
            ["-m", "gpt-a", "--", "-x"]
        );
        assert!(codex_start_arguments(" ", &[], None, None).is_empty());
    }

    #[test]
    fn a_first_prompt_carries_its_pictures() {
        let two = ["/tmp/a.png".to_owned(), "/tmp/b.jpg".to_owned()];
        assert_eq!(
            with_pictures(" what’s this? ", &two),
            "what’s this? @/tmp/a.png @/tmp/b.jpg"
        );
        assert_eq!(with_pictures("", &two[..1]), "@/tmp/a.png");
        assert_eq!(with_pictures("go", &[]), "go");
        assert_eq!(
            with_pictures("look", &["C:\\Users\\Jan Kot\\a.png".to_owned()]),
            "look @\"C:\\Users\\Jan Kot\\a.png\""
        );
        // Codex has a flag for each, before the prompt's `--`; it starts with a picture alone too.
        assert_eq!(
            codex_start_arguments("go", &two, Some("gpt-a"), None),
            [
                "-m",
                "gpt-a",
                "-i",
                "/tmp/a.png",
                "-i",
                "/tmp/b.jpg",
                "--",
                "go"
            ]
        );
        assert_eq!(
            codex_start_arguments("", &two[..1], None, None),
            ["-i", "/tmp/a.png"]
        );
    }

    #[test]
    fn context_windows_come_from_the_catalog() {
        let file = br#"{"catalog":{"config":{"models":[
          {"id":"claude-opus-5-5","name":"Opus 5.5","runtime":{"max_input_tokens":1000000}},
          {"id":"claude-haiku-4-5-20251001","name":"Haiku 4.5","runtime":{"max_input_tokens":200000}},
          {"id":"claude-sonnet-5","name":"Sonnet 5"},
          {"id":"claude-odd","name":"Odd","runtime":{"max_input_tokens":0}}]}}}"#;
        let catalog = claude_catalog(&[file.to_vec()]).unwrap();
        assert_eq!(catalog.window_of("claude-opus-5-5"), Some(1_000_000));
        assert_eq!(catalog.window_of("claude-opus-5-5[1m]"), Some(1_000_000));
        assert_eq!(
            catalog.window_of("claude-haiku-4-5-20251001"),
            Some(200_000)
        );
        assert_eq!(
            catalog.window_of("claude-haiku-4-5-20251001-v2"),
            Some(200_000),
            "a longer id of a listed model"
        );
        assert_eq!(
            catalog.window_of("claude-sonnet-5"),
            None,
            "none listed, none guessed"
        );
        assert_eq!(catalog.window_of("claude-odd"), None);
        assert_eq!(catalog.window_of("gpt-6"), None);
    }

    #[test]
    fn grok_lists_the_models_it_names_with_its_default_first() {
        use serde_json::json;
        let state = json!({
            "currentModelId": "grok-4.6",
            "availableModels": [
                {"modelId": "grok-4.6", "name": "Grok 4.6", "_meta": {"supportsReasoningEffort": true, "reasoningEffort": "high", "reasoningEfforts": [
                    {"id": "xhigh", "value": "xhigh", "label": "Extra High Effort", "default": false},
                    {"id": "high", "value": "high", "label": "High Effort", "default": true},
                    {"id": "--x", "value": "--x y"},
                ]}},
                {"modelId": "local/qwen", "name": ""},
                {"modelId": "bad id; rm", "name": "Bad"},
                {"name": "no id"},
            ],
        });
        let models = grok_models(&state);
        let ids: Vec<Option<&str>> = models.iter().map(|m| m.id.as_deref()).collect();
        assert_eq!(ids, [None, Some("grok-4.6"), Some("local/qwen")]);
        assert_eq!(models[0].detail.as_deref(), Some("Grok 4.6"));
        assert_eq!(models[0].efforts, models[1].efforts);
        let efforts: Vec<(&str, Option<&str>)> = models[1]
            .efforts
            .iter()
            .map(|e| (e.name.as_str(), e.detail.as_deref()))
            .collect();
        assert_eq!(efforts, [("Extra high", None), ("High", Some("default"))]);
        assert_eq!(models[1].default_effort.as_deref(), Some("high"));
        assert_eq!(models[2].name, "local/qwen");
        assert!(models[2].efforts.is_empty());
        assert!(grok_models(&json!({})).is_empty());
    }
}
