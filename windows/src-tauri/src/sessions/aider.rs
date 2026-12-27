// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Aider (#314), the pair programmer in the terminal (`aider`). It has no
//! hooks and no plugins, so the island adds nothing to it and reads what
//! Aider shows anyway: its process, found by its command line; its
//! terminal's mode (raw while Aider reads keys, line mode while the model
//! answers; on Windows its console's input mode); its chat history,
//! `.aider.chat.history.md` at the repository's root; and where it can, the
//! terminal's screen, whose last line names the question Aider asks and its
//! choices. Aider writes a question to its history only once it is
//! answered, so the screen is the one place that tells which it asks now.
//! A question is answered by its letter and Return, once the screen was
//! read again and still shows it. As AgentAider.swift.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

use serde_json::{Map, Value};

use super::hook_agents::{AgentEvent, Kind};
use super::hook_message::Decision;
use super::models::{
    ContentPolicy, Permission, Provider, Question as CardQuestion, QuestionOption, Time, Tokens,
};
use crate::hosts::Key;

/// Where its questions are answered: on the island when the terminal's
/// screen can be read and takes keys, in Aider otherwise.
pub const SCREEN_CLIENT: &str = "screen";
pub const TERMINAL_CLIENT: &str = "terminal";

pub const HISTORY_NAME: &str = ".aider.chat.history.md";
pub const CONFIG_NAME: &str = ".aider.conf.yml";
const HEADER: &str = "# aider chat started at ";

// MARK: Finding it

fn base(text: &str) -> String {
    text.rsplit(['/', '\\'])
        .next()
        .unwrap_or(text)
        .to_lowercase()
}

/// Whether a command line runs Aider: `aider` itself (or the launcher
/// `aider.exe`), the Python that runs its script, or `python -m aider`.
pub fn is_aider(arguments: &[String]) -> bool {
    let Some(first) = arguments.first() else {
        return false;
    };
    let program = base(first);
    if program == "aider" || program == "aider.exe" {
        return true;
    }
    if !program.starts_with("python") {
        return false;
    }
    let mut index = 1;
    while index < arguments.len() {
        let argument = arguments[index].as_str();
        if argument == "-m" {
            return arguments
                .get(index + 1)
                .is_some_and(|m| matches!(m.as_str(), "aider" | "aider.main" | "aider.__main__"));
        }
        if argument == "-c" {
            return false;
        }
        if matches!(argument, "-X" | "-W" | "-Q") {
            index += 2;
            continue;
        }
        if argument.starts_with('-') {
            index += 1;
            continue;
        }
        let script = base(argument);
        return script == "aider" || script == "aider.exe" || script == "aider-script.py";
    }
    false
}

/// The value of a long option, given as `--name value` or `--name=value`.
pub fn option<'a>(name: &str, arguments: &'a [String]) -> Option<&'a str> {
    let mut found = None;
    for (index, argument) in arguments.iter().enumerate() {
        if argument == name {
            if let Some(value) = arguments.get(index + 1) {
                found = Some(value.as_str());
            }
        } else if let Some(value) = argument.strip_prefix(&format!("{name}=")) {
            found = Some(value);
        }
    }
    found
}

/// The repository a folder is in: the first folder up from it with `.git`.
pub fn git_root(cwd: &str, exists: &dyn Fn(&Path) -> bool) -> Option<PathBuf> {
    let mut folder = Some(Path::new(cwd));
    while let Some(here) = folder {
        if exists(&here.join(".git")) {
            return Some(here.to_path_buf());
        }
        folder = here.parent();
    }
    None
}

/// A top-level `key: value` of a YAML file, quotes and comments taken off.
pub fn yaml_value(key: &str, text: &str) -> Option<String> {
    for line in text.lines() {
        let Some(rest) = line.strip_prefix(key).and_then(|r| r.strip_prefix(':')) else {
            continue;
        };
        let value = rest.trim();
        if let Some(quote) = value.chars().next().filter(|c| *c == '"' || *c == '\'')
            && let Some(end) = value[1..].find(quote)
        {
            return Some(value[1..1 + end].to_owned());
        }
        let value = value.split(" #").next().unwrap_or(value).trim();
        return Some(value.to_owned());
    }
    None
}

/// The chat history a session writes: the one its command line, its
/// environment or a config file names (the folder's first, then the
/// repository's, then the home folder's), else `.aider.chat.history.md` at
/// the repository's root (or in its folder, outside one).
pub fn history_file(
    arguments: &[String],
    cwd: &str,
    environment: &HashMap<String, String>,
    home: &Path,
    read: &dyn Fn(&Path) -> Option<String>,
    exists: &dyn Fn(&Path) -> bool,
) -> PathBuf {
    let root = if arguments.iter().any(|a| a == "--no-git") {
        None
    } else {
        git_root(cwd, exists)
    };
    let resolve = |path: &str| -> PathBuf {
        let expanded = match path.strip_prefix("~/").or_else(|| path.strip_prefix("~\\")) {
            Some(rest) => home.join(rest),
            None => PathBuf::from(path),
        };
        if expanded.is_absolute() {
            expanded
        } else {
            Path::new(cwd).join(expanded)
        }
    };
    if let Some(named) = option("--chat-history-file", arguments).filter(|n| !n.is_empty()) {
        return resolve(named);
    }
    if let Some(named) = environment
        .get("AIDER_CHAT_HISTORY_FILE")
        .filter(|n| !n.is_empty())
    {
        return resolve(named);
    }
    let mut configs = Vec::new();
    if let Some(config) = option("--config", arguments).or_else(|| option("-c", arguments)) {
        configs.push(resolve(config));
    }
    configs.push(Path::new(cwd).join(CONFIG_NAME));
    if let Some(root) = &root {
        configs.push(root.join(CONFIG_NAME));
    }
    configs.push(home.join(CONFIG_NAME));
    for config in configs {
        if let Some(named) = read(&config)
            .and_then(|text| yaml_value("chat-history-file", &text))
            .filter(|n| !n.is_empty())
        {
            return resolve(&named);
        }
    }
    root.unwrap_or_else(|| PathBuf::from(cwd))
        .join(HISTORY_NAME)
}

/// A running Aider: its process, folder and command line.
#[derive(Clone, Debug, PartialEq)]
pub struct Running {
    pub pid: u32,
    pub cwd: String,
    pub arguments: Vec<String>,
    /// Seconds since the epoch.
    pub started: Option<f64>,
    /// Its terminal's device on Linux; None on Windows, whose console is
    /// reached through the process.
    pub tty: Option<String>,
    /// The process that does the work: the last of a launcher's chain (uv's
    /// `aider.exe` starts a Python, which starts the one that runs Aider).
    /// Its folder is the session's, and the commands Aider runs are its children.
    pub worker: u32,
}

impl Running {
    /// One id per process, kept apart from a later process given the same number.
    pub fn id(&self) -> String {
        format!("aider-{}-{}", self.pid, self.started.unwrap_or(0.0) as i64)
    }
}

/// Splits a Windows command line as the C runtime does: spaces part
/// arguments outside quotes, backslashes escape only quotes.
pub fn split_command_line(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut current = String::new();
    let mut quoted = false;
    let mut started = false;
    let mut slashes = 0usize;
    for c in line.chars() {
        match c {
            '\\' => {
                slashes += 1;
                started = true;
                continue;
            }
            '"' => {
                current.push_str(&"\\".repeat(slashes / 2));
                if slashes % 2 == 1 {
                    current.push('"');
                } else {
                    quoted = !quoted;
                }
                slashes = 0;
                started = true;
                continue;
            }
            _ => {}
        }
        current.push_str(&"\\".repeat(slashes));
        slashes = 0;
        if c.is_whitespace() && !quoted {
            if started {
                out.push(std::mem::take(&mut current));
                started = false;
            }
        } else {
            current.push(c);
            started = true;
        }
    }
    current.push_str(&"\\".repeat(slashes));
    if started {
        out.push(current);
    }
    out
}

/// Of processes found together, the first of each chain: one Aider may
/// start another (a launcher and the Python it runs).
/// Of each chain, the first process with the folder and the worker of its
/// last: a launcher keeps a folder of its own (uv's sits in the temp folder).
pub fn chained(found: Vec<Running>, parent: &dyn Fn(u32) -> Option<u32>) -> Vec<Running> {
    let pids: Vec<u32> = found.iter().map(|r| r.pid).collect();
    let first = first_of_chains(&pids, parent);
    let root = |mut pid: u32| {
        for _ in 0..8 {
            match parent(pid).filter(|p| pids.contains(p)) {
                Some(up) => pid = up,
                None => break,
            }
        }
        pid
    };
    let mut out: Vec<Running> = found
        .iter()
        .filter(|r| first.contains(&r.pid))
        .cloned()
        .collect();
    for session in &mut out {
        // The deepest of its chain: one no other found process has as parent.
        if let Some(last) = found.iter().find(|r| {
            root(r.pid) == session.pid && !found.iter().any(|c| parent(c.pid) == Some(r.pid))
        }) {
            session.worker = last.pid;
            if !last.cwd.is_empty() {
                session.cwd = last.cwd.clone();
            }
        }
    }
    out
}

pub fn first_of_chains(found: &[u32], parent: &dyn Fn(u32) -> Option<u32>) -> Vec<u32> {
    found
        .iter()
        .copied()
        .filter(|pid| parent(*pid).is_none_or(|p| !found.contains(&p)))
        .collect()
}

#[cfg(target_os = "linux")]
pub fn running() -> Vec<Running> {
    let Ok(entries) = std::fs::read_dir("/proc") else {
        return Vec::new();
    };
    let mut found = Vec::new();
    for pid in entries.filter_map(|e| e.ok()?.file_name().to_str()?.parse::<u32>().ok()) {
        let Ok(comm) = std::fs::read_to_string(format!("/proc/{pid}/comm")) else {
            continue;
        };
        let comm = comm.trim().to_lowercase();
        if !comm.starts_with("python") && comm != "aider" {
            continue;
        }
        let Ok(raw) = std::fs::read(format!("/proc/{pid}/cmdline")) else {
            continue;
        };
        let arguments: Vec<String> = raw
            .split(|&b| b == 0)
            .filter(|a| !a.is_empty())
            .map(|a| String::from_utf8_lossy(a).into_owned())
            .collect();
        if !is_aider(&arguments) {
            continue;
        }
        let (Some(tty), Ok(cwd)) = (
            crate::linux::process::terminal_of(pid),
            std::fs::read_link(format!("/proc/{pid}/cwd")),
        ) else {
            continue;
        };
        found.push(Running {
            pid,
            cwd: cwd.to_string_lossy().into_owned(),
            arguments,
            started: crate::linux::process::started_at(pid),
            tty: Some(tty),
            worker: pid,
        });
    }
    keep_first(found)
}

#[cfg(windows)]
pub fn running() -> Vec<Running> {
    use crate::hosts::process;
    let mut pids: Vec<u32> = ["aider.exe", "python.exe", "python3.exe"]
        .iter()
        .flat_map(|image| process::pids_named(image))
        .collect();
    pids.sort_unstable();
    pids.dedup();
    let mut found = Vec::new();
    for pid in pids {
        let Some(meta) = process::metadata(pid) else {
            continue;
        };
        let arguments = split_command_line(&meta.command_line);
        if !is_aider(&arguments) {
            continue;
        }
        found.push(Running {
            pid,
            cwd: meta.cwd.trim_end_matches('\\').to_owned(),
            arguments,
            started: process::started_at(pid),
            tty: None,
            worker: pid,
        });
    }
    keep_first(found)
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn running() -> Vec<Running> {
    Vec::new()
}

#[cfg(any(windows, target_os = "linux"))]
fn keep_first(found: Vec<Running>) -> Vec<Running> {
    let parent = |pid: u32| {
        crate::hosts::process::ancestors(pid).and_then(|chain| chain.get(1).map(|e| e.pid))
    };
    chained(found, &parent)
}

// MARK: Its terminal

/// What the terminal's mode says Aider does.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Input {
    /// Raw mode: Aider (or a command it runs) reads keys.
    Reading,
    /// Line mode: Aider works, the model answers.
    Working,
    /// The terminal can't be read.
    Unknown,
}

/// The mode of a terminal device, read without taking it over (Linux).
#[cfg(target_os = "linux")]
pub fn input(tty: Option<&str>) -> Input {
    use std::os::unix::ffi::OsStrExt;
    let Some(tty) = tty else {
        return Input::Unknown;
    };
    let Ok(path) = std::ffi::CString::new(std::ffi::OsStr::new(tty).as_bytes()) else {
        return Input::Unknown;
    };
    unsafe {
        let fd = libc::open(
            path.as_ptr(),
            libc::O_RDONLY | libc::O_NOCTTY | libc::O_NONBLOCK,
        );
        if fd < 0 {
            return Input::Unknown;
        }
        let mut attributes: libc::termios = std::mem::zeroed();
        let read = libc::tcgetattr(fd, &mut attributes);
        libc::close(fd);
        if read != 0 {
            return Input::Unknown;
        }
        if attributes.c_lflag & libc::ICANON == 0 {
            Input::Reading
        } else {
            Input::Working
        }
    }
}

/// Whether Aider runs a command now: the command reads the terminal itself.
#[cfg(target_os = "linux")]
pub fn runs_command(pid: u32) -> bool {
    let children =
        std::fs::read_to_string(format!("/proc/{pid}/task/{pid}/children")).unwrap_or_default();
    children
        .split_whitespace()
        .filter_map(|c| c.parse::<u32>().ok())
        .any(crate::hosts::process::is_running)
}

#[cfg(windows)]
pub fn runs_command(pid: u32) -> bool {
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::System::Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, PROCESSENTRY32W, Process32FirstW, Process32NextW,
        TH32CS_SNAPPROCESS,
    };
    let mut found = false;
    unsafe {
        let Ok(snapshot) = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) else {
            return false;
        };
        let mut entry = PROCESSENTRY32W {
            dwSize: size_of::<PROCESSENTRY32W>() as u32,
            ..Default::default()
        };
        if Process32FirstW(snapshot, &mut entry).is_ok() {
            loop {
                let len = entry
                    .szExeFile
                    .iter()
                    .position(|&c| c == 0)
                    .unwrap_or(entry.szExeFile.len());
                let name = String::from_utf16_lossy(&entry.szExeFile[..len]).to_lowercase();
                // A launcher's own Python and the console host aren't commands.
                if entry.th32ParentProcessID == pid
                    && !matches!(
                        name.as_str(),
                        "python.exe" | "python3.exe" | "conhost.exe" | "openconsole.exe"
                    )
                {
                    found = true;
                    break;
                }
                if Process32NextW(snapshot, &mut entry).is_err() {
                    break;
                }
            }
        }
        let _ = CloseHandle(snapshot);
    }
    found
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn input(_tty: Option<&str>) -> Input {
    Input::Unknown
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn runs_command(_pid: u32) -> bool {
    false
}

/// Terminals whose screen the island reads: on Windows its console (in
/// Windows Terminal, the console host, Alacritty or Warp) and WezTerm; on Linux
/// tmux, WezTerm and kitty.
pub fn reads_screen(host: &crate::hosts::Host) -> bool {
    use crate::hosts::Host;
    match host {
        Host::WindowsTerminal { .. } | Host::Conhost => cfg!(windows),
        Host::Alacritty { .. } | Host::Warp { .. } => cfg!(windows),
        Host::Wezterm { .. } => cfg!(any(windows, target_os = "linux")),
        Host::Tmux { .. } | Host::Kitty { .. } => cfg!(target_os = "linux"),
        _ => false,
    }
}

/// Lines of a terminal's text, cut at its last 60.
fn tail(text: &str) -> Vec<String> {
    let lines: Vec<String> = text.lines().map(str::to_owned).collect();
    let skip = lines.len().saturating_sub(60);
    lines[skip..].to_vec()
}

/// The text on the session's screen, None where it can't be read.
#[cfg(target_os = "linux")]
pub fn screen(pid: u32, located: &crate::hosts::Located) -> Option<Vec<String>> {
    use crate::hosts::Host;
    let text = match &located.host {
        Host::Tmux { socket, pane } => crate::linux::tmux::text(
            socket,
            pane,
            crate::linux::process::terminal_of(pid).as_deref(),
        ),
        Host::Kitty { window, listen } => crate::linux::kitty::text(listen, *window, pid),
        Host::Wezterm {
            gui_pid,
            pane,
            socket,
        } => crate::hosts::wezterm::text(*gui_pid, *pane, socket),
        _ => None,
    }?;
    Some(tail(&text))
}

#[cfg(windows)]
pub fn screen(pid: u32, located: &crate::hosts::Located) -> Option<Vec<String>> {
    use crate::hosts::Host;
    match &located.host {
        Host::Wezterm {
            gui_pid,
            pane,
            socket,
        } => crate::hosts::wezterm::text(*gui_pid, *pane, socket).map(|t| tail(&t)),
        Host::WindowsTerminal { .. }
        | Host::Conhost
        | Host::Alacritty { .. }
        | Host::Warp { .. } => crate::hosts::console::screen_of(pid, 40).map(|s| s.lines),
        _ => None,
    }
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn screen(_pid: u32, _located: &crate::hosts::Located) -> Option<Vec<String>> {
    None
}

/// A screen as Claude Code's mode footer needs it: below the cursor too.
/// A Windows console is read down to its window's bottom (the cursor stays
/// in the prompt box, above the footer); a terminal elsewhere is read whole.
#[cfg(windows)]
pub fn screen_with_footer(pid: u32, located: &crate::hosts::Located) -> Option<Vec<String>> {
    use crate::hosts::Host;
    match &located.host {
        Host::WindowsTerminal { .. }
        | Host::Conhost
        | Host::Alacritty { .. }
        | Host::Warp { .. } => crate::hosts::console::window_of(pid, 40).map(|s| s.lines),
        _ => screen(pid, located),
    }
}

#[cfg(not(windows))]
pub fn screen_with_footer(pid: u32, located: &crate::hosts::Located) -> Option<Vec<String>> {
    screen(pid, located)
}

/// What the island sees of a running Aider: on Linux its terminal's mode,
/// on Windows its console's.
#[cfg(target_os = "linux")]
pub fn look(process: &Running) -> Look {
    Look {
        input: input(process.tty.as_deref()),
        runs_command: runs_command(process.worker),
    }
}

#[cfg(windows)]
pub fn look(process: &Running) -> Look {
    let input = match crate::hosts::console::screen_of(process.pid, 1) {
        Some(screen) if screen.reading => Input::Reading,
        Some(_) => Input::Working,
        None => Input::Unknown,
    };
    Look {
        input,
        runs_command: runs_command(process.worker),
    }
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn look(_process: &Running) -> Look {
    Look {
        input: Input::Unknown,
        runs_command: false,
    }
}

// MARK: Its questions

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Choice {
    pub label: String,
    pub key: char,
}

/// A question Aider asks, as its terminal shows it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Question {
    pub question: String,
    pub choices: Vec<Choice>,
    /// What it is about: the command, file or address printed over it.
    pub subject: Vec<String>,
}

impl Question {
    pub fn is_shell_command(&self) -> bool {
        self.question == "Run shell command?" || self.question == "Run shell commands?"
    }
}

/// The questions Aider prints a subject over, after an empty line.
const WITH_SUBJECT: [&str; 9] = [
    "Run shell command?",
    "Run shell commands?",
    "Create new file?",
    "Allow edits to file that has not been added to the chat?",
    "Add file to the chat?",
    "Add URL to the chat?",
    "Open documentation url for more info?",
    "Open URL for more info?",
    "Run pip install?",
];

pub fn yes_no() -> Vec<Choice> {
    vec![
        Choice {
            label: "Yes".into(),
            key: 'y',
        },
        Choice {
            label: "No".into(),
            key: 'n',
        },
    ]
}

/// A question line: "Run shell command? (Y)es/(N)o/(D)on't ask again
/// [Yes]: " and whatever the person started typing after it.
pub fn parse(line: &str) -> Option<(String, Vec<Choice>)> {
    let options = line.find(" (Y)es/(N)o")?;
    let open = options + line[options..].find(" [")?;
    let close = open + line[open..].find("]:")?;
    let question = line[..options].trim();
    if question.is_empty() {
        return None;
    }
    // After the colon only what the person started typing: an answer, never
    // what Aider drew next (its prompt, a rule) once the question went.
    let typed = line[close + 2..].trim();
    if typed.chars().count() > 16
        || !typed
            .chars()
            .all(|c| c.is_alphabetic() || c == '\'' || c == ' ')
    {
        return None;
    }
    let mut choices = Vec::new();
    for part in line[options + 1..open].trim().split('/') {
        let rest = part.strip_prefix('(')?;
        let mut chars = rest.chars();
        let key = chars.next()?;
        let after = chars.as_str().strip_prefix(')')?;
        choices.push(Choice {
            label: format!("{key}{after}"),
            key: key.to_ascii_lowercase(),
        });
    }
    (choices.len() >= 2).then(|| (question.to_owned(), choices))
}

/// The question on the screen's last line, None when its last line is none
/// (Aider's prompt, a command's output). A long question may wrap.
pub fn question_on_screen(screen: &[String]) -> Option<Question> {
    let mut lines: Vec<String> = screen.iter().map(|l| l.replace('\u{a0}', " ")).collect();
    while lines.last().is_some_and(|l| l.trim().is_empty()) {
        lines.pop();
    }
    for span in 1..=lines.len().min(3) {
        let joined: String = lines[lines.len() - span..].concat();
        let Some((question, choices)) = parse(&joined) else {
            continue;
        };
        let mut subject = Vec::new();
        if WITH_SUBJECT.contains(&question.as_str()) {
            for line in lines[..lines.len() - span].iter().rev() {
                let trimmed = line.trim();
                if trimmed.is_empty() {
                    break;
                }
                subject.insert(0, trimmed.to_owned());
                if subject.len() >= 12 {
                    break;
                }
            }
        }
        return Some(Question {
            question,
            choices,
            subject,
        });
    }
    None
}

/// Whether the screen's last line is Aider's own prompt ("> ", "diff> ").
pub fn at_prompt(screen: &[String]) -> bool {
    let Some(last) = screen.iter().rev().find(|l| !l.trim().is_empty()) else {
        return false;
    };
    let last = last.trim_end();
    let mark = last
        .find("> ")
        .or_else(|| last.ends_with('>').then(|| last.len() - 1));
    let Some(mark) = mark else {
        return false;
    };
    let head = &last[..mark];
    head.chars().count() <= 24
        && head
            .chars()
            .all(|c| c.is_alphabetic() || c == '-' || c == ' ')
}

/// Whether the question on the screen is the one a card was made from.
pub fn same(screen: &Question, card: &Question) -> bool {
    let flat = |lines: &[String]| -> String {
        lines
            .concat()
            .chars()
            .filter(|c| !c.is_whitespace())
            .collect()
    };
    if !card.question.is_empty() && screen.question != card.question {
        return false;
    }
    card.subject.is_empty() || flat(&screen.subject) == flat(&card.subject)
}

/// The card for a question: a shell command is a permission with the
/// command; any other question offers its own choices.
pub fn ask(asked: &Question, id: &str, cwd: Option<&str>, at: Time) -> Permission {
    if asked.is_shell_command() && !asked.subject.is_empty() {
        let mut input = Map::new();
        input.insert("command".into(), Value::String(asked.subject.join("\n")));
        let mut permission = super::hook_agents::grok_ask("Bash", &input, cwd, false, at);
        permission.request_id = id.to_owned();
        return permission;
    }
    let mut lines = vec![asked.question.clone()];
    lines.extend(asked.subject.iter().cloned());
    let summary: Vec<String> = std::iter::once(asked.question.clone())
        .chain(asked.subject.iter().take(1).cloned())
        .collect();
    let mut permission = Permission::new(
        id,
        CardQuestion::TOOL,
        Some(super::models::tool_summary::clip(&summary.join(" "))).as_deref(),
        false,
        at,
    );
    permission.questions = vec![CardQuestion {
        question: lines.join("\n"),
        header: None,
        options: asked
            .choices
            .iter()
            .map(|c| QuestionOption::new(&c.label))
            .collect(),
        multi_select: false,
    }];
    permission
}

/// The keys that answer a question: its choice's letter, then Return.
/// Allow is Yes, Deny is No; a typed answer counts when Aider takes it.
pub fn keys(decision: &Decision, asked: &Permission) -> Option<Vec<Key>> {
    let letter = match decision {
        Decision::Allow => 'y',
        Decision::Deny => 'n',
        Decision::Answer(answers) => {
            let question = asked.questions.first()?;
            let given: Vec<String> = answers
                .get(&question.question)
                .or_else(|| {
                    (answers.len() == 1)
                        .then(|| answers.values().next())
                        .flatten()
                })?
                .iter()
                .map(|a| a.trim().to_lowercase())
                .filter(|a| !a.is_empty())
                .collect();
            let [answer] = given.as_slice() else {
                return None;
            };
            if question
                .options
                .iter()
                .any(|o| o.label.to_lowercase().starts_with(answer.as_str()))
            {
                answer.chars().next()?
            } else {
                return None;
            }
        }
        _ => return None,
    };
    Some(vec![Key::Letter(letter), Key::Enter])
}

// MARK: Its history

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Tool {
    pub name: String,
    pub input: String,
}

/// What a session's part of the chat history says.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct History {
    /// The messages the person sent, its commands among them.
    pub prompts: usize,
    pub last_prompt: Option<String>,
    /// The model's last reply.
    pub last_reply: Option<String>,
    pub model: Option<String>,
    pub tokens: Tokens,
    /// The session's cost so far, as Aider sums it up.
    pub cost: Option<f64>,
    /// Aider's notes since the person last wrote, without their `> `.
    pub notes: Vec<String>,
    /// Commands run and edits made, in order.
    pub tools: Vec<Tool>,
    /// Commands from the shell blocks of the last reply.
    pub reply_commands: Vec<String>,
}

/// Seconds since the epoch of a header's local date and time.
fn header_time(text: &str) -> Option<f64> {
    let parsed = chrono::NaiveDateTime::parse_from_str(text.trim(), "%Y-%m-%d %H:%M:%S").ok()?;
    use chrono::TimeZone;
    Some(
        chrono::Local
            .from_local_datetime(&parsed)
            .earliest()?
            .timestamp() as f64,
    )
}

/// The history's part a session wrote: from the header of the chat Aider
/// started when the process did, to the next one (a later Aider's in the
/// same repository); the last chat when none is close.
pub fn history(text: &str, started: Option<f64>) -> History {
    let lines: Vec<&str> = text.split('\n').collect();
    let headers: Vec<(usize, Option<f64>)> = lines
        .iter()
        .enumerate()
        .filter_map(|(i, l)| l.strip_prefix(HEADER).map(|rest| (i, header_time(rest))))
        .collect();
    let mut start = headers.last().map_or(0, |h| h.0);
    if let Some(started) = started
        && let Some((index, Some(date))) = headers
            .iter()
            .filter(|h| h.1.is_some())
            .min_by(|a, b| {
                let da = (a.1.unwrap_or(0.0) - started).abs();
                let db = (b.1.unwrap_or(0.0) - started).abs();
                da.total_cmp(&db)
            })
            .copied()
        && (date - started).abs() < 30.0
    {
        start = index;
    }
    let end = headers
        .iter()
        .find(|h| h.0 > start)
        .map_or(lines.len(), |h| h.0);
    parse_history(&lines[start..end])
}

pub fn parse_history(lines: &[&str]) -> History {
    let mut out = History::default();
    let mut reply: Vec<String> = Vec::new();
    let mut prompt: Vec<String> = Vec::new();
    let mut in_prompt = false;
    let mut fence: Option<bool> = None;
    let mut block: Vec<String> = Vec::new();
    let mut blocks: Vec<String> = Vec::new();
    fn joined(reply: &[String]) -> String {
        reply.join("\n").trim().to_owned()
    }
    for raw in lines {
        let line = raw.strip_suffix('\r').unwrap_or(raw);
        let line = line.strip_suffix("  ").unwrap_or(line);
        if let Some(text) = line.strip_prefix("####") {
            if !in_prompt {
                in_prompt = true;
                prompt.clear();
            }
            prompt.push(text.strip_prefix(' ').unwrap_or(text).to_owned());
            continue;
        }
        if in_prompt {
            in_prompt = false;
            out.prompts += 1;
            out.last_prompt = Some(prompt.join("\n").trim().to_owned());
            prompt.clear();
            reply.clear();
            blocks.clear();
            out.notes.clear();
        }
        if let Some(shell) = fence {
            if line.trim() == "```" {
                if shell {
                    blocks.append(&mut block);
                }
                block.clear();
                fence = None;
            } else {
                block.push(line.to_owned());
            }
            reply.push(line.to_owned());
            out.last_reply = Some(joined(&reply));
            continue;
        }
        if line == ">" || line.starts_with("> ") {
            let text = line.get(2..).unwrap_or("").to_owned();
            note(&text, &mut out);
            out.notes.push(text);
            continue;
        }
        if line.starts_with(HEADER) {
            continue;
        }
        if let Some(language) = line.strip_prefix("```") {
            let language = language.trim().to_lowercase();
            fence = Some(matches!(
                language.as_str(),
                "bash" | "sh" | "shell" | "zsh" | "console" | "cmd" | "powershell" | "ps1"
            ));
            block.clear();
        }
        reply.push(line.to_owned());
        // Empty lines come between notes too: only words make a reply.
        if line.trim().is_empty() {
            continue;
        }
        out.last_reply = Some(joined(&reply));
        out.notes.clear();
    }
    if in_prompt {
        out.prompts += 1;
        out.last_prompt = Some(prompt.join("\n").trim().to_owned());
        out.notes.clear();
    }
    out.reply_commands = blocks
        .iter()
        .map(|b| b.trim().to_owned())
        .filter(|b| !b.is_empty() && !b.starts_with('#'))
        .collect();
    out
}

/// What one of Aider's notes tells: the model, the tokens, a command run or an edit.
fn note(note: &str, out: &mut History) {
    if let Some(rest) = note
        .strip_prefix("Model: ")
        .or_else(|| note.strip_prefix("Main model: "))
    {
        let model = rest.split(" with ").next().unwrap_or(rest).trim();
        if !model.is_empty() {
            out.model = Some(model.to_owned());
        }
    } else if note.starts_with("Tokens: ") || note.starts_with("Cost: ") {
        add_tokens(note, out);
    } else if let Some(command) = note.strip_prefix("Running ") {
        out.tools.push(Tool {
            name: "Bash".into(),
            input: command.to_owned(),
        });
    } else if let Some(file) = note.strip_prefix("Applied edit to ") {
        out.tools.push(Tool {
            name: "Edit".into(),
            input: file.to_owned(),
        });
    }
}

/// "Tokens: 4.9k sent, 1.2k cache write, 3.4k cache hit, 120 received.
/// Cost: $0.01 message, $0.04 session." The cost may come on its own line.
pub fn add_tokens(note: &str, out: &mut History) {
    let mut cost = None;
    if let Some(rest) = note.strip_prefix("Tokens: ") {
        let mut sentences = rest.split(". ");
        for part in sentences.next().unwrap_or("").split(", ") {
            let part = part.trim_matches(|c| c == '.' || c == ' ');
            let Some((figure, what)) = part.split_once(' ') else {
                continue;
            };
            let Some(count) = amount(figure) else {
                continue;
            };
            match what {
                "sent" => out.tokens.input += count,
                "received" => out.tokens.output += count,
                _ => {}
            }
        }
        cost = sentences.find(|s| s.starts_with("Cost: "));
    } else if note.starts_with("Cost: ") {
        cost = Some(note);
    }
    let Some(cost) = cost else {
        return;
    };
    for part in cost["Cost: ".len()..].split(", ") {
        if !part.contains("session") {
            continue;
        }
        let figure = part.replace('$', "");
        if let Some(value) = figure
            .split_whitespace()
            .next()
            .and_then(|f| f.parse::<f64>().ok())
        {
            out.cost = Some(value);
        }
    }
}

/// "2.5k", "1.2M", "120".
pub fn amount(text: &str) -> Option<i64> {
    let lower = text.to_lowercase();
    let (digits, scale) = if let Some(d) = lower.strip_suffix('k') {
        (d, 1_000.0)
    } else if let Some(d) = lower.strip_suffix('m') {
        (d, 1_000_000.0)
    } else {
        (lower.as_str(), 1.0)
    };
    let value: f64 = digits.replace(',', "").parse().ok()?;
    Some((value * scale).round() as i64)
}

/// What the history says Aider waits on once it reads keys, where the
/// screen can't be read: a question when its last notes are what Aider
/// prints over one, else its prompt.
pub fn waits_on(history: &History) -> Option<Question> {
    let last = history.notes.last()?.trim();
    if last.is_empty() {
        return None;
    }
    if last.starts_with("Running ") {
        return Some(Question {
            question: "Add command output to the chat?".into(),
            choices: yes_no(),
            subject: Vec::new(),
        });
    }
    let mut subject = Vec::new();
    for note in history.notes.iter().rev() {
        let text = note.trim();
        if text.is_empty()
            || !(history.reply_commands.iter().any(|c| c == text)
                || history
                    .last_reply
                    .as_deref()
                    .is_some_and(|r| r.contains(text)))
        {
            break;
        }
        subject.insert(0, text.to_owned());
    }
    if subject.is_empty() {
        return None;
    }
    if subject
        .iter()
        .all(|s| history.reply_commands.iter().any(|c| c == s))
    {
        let question = if subject.len() == 1 {
            "Run shell command?"
        } else {
            "Run shell commands?"
        };
        return Some(Question {
            question: question.into(),
            choices: yes_no(),
            subject,
        });
    }
    Some(Question {
        question: String::new(),
        choices: yes_no(),
        subject,
    })
}

/// A history file's end and what tells a change: its date and size.
pub type HistoryContents = Option<(Vec<u64>, String)>;

/// The end of a history file, at most its last half megabyte, with what
/// tells a change: its date and size.
pub fn contents(path: &Path) -> HistoryContents {
    use std::io::{Read, Seek, SeekFrom};
    let meta = std::fs::metadata(path).ok()?;
    let size = meta.len();
    let modified = meta
        .modified()
        .ok()
        .and_then(|m| m.duration_since(std::time::UNIX_EPOCH).ok())
        .map_or(0, |d| d.as_nanos() as u64);
    let stamp = vec![modified, size];
    let mut file = std::fs::File::open(path).ok()?;
    let limit = 512 * 1024;
    if size > limit {
        file.seek(SeekFrom::Start(size - limit)).ok()?;
    }
    let mut data = Vec::new();
    file.read_to_end(&mut data).ok()?;
    let mut text = String::from_utf8_lossy(&data).into_owned();
    if size > limit
        && let Some(newline) = text.find('\n')
    {
        text = text[newline + 1..].to_owned();
    }
    Some((stamp, text))
}

// MARK: Watching

/// What the island sees of a session at one reading.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Look {
    pub input: Input,
    pub runs_command: bool,
}

#[derive(Default)]
struct Seen {
    pid: i32,
    turn_open: bool,
    prompts: usize,
    tools: usize,
    asked: Option<(String, Question)>,
    model: Option<String>,
    usage: Option<Tokens>,
    client: Option<String>,
    screen_at: Vec<u64>,
    read_at: Time,
    on_screen: Option<Question>,
    at_prompt: bool,
    serial: u32,
}

/// Turns what Aider's processes, terminals and histories show into the
/// events hooks would have told.
#[derive(Default)]
pub struct Watcher {
    seen: HashMap<String, Seen>,
    read: HashMap<String, (PathBuf, Vec<u64>, History)>,
}

/// How often a question on the screen is looked at again: Aider writes an
/// answer to its history a moment before it draws what comes next.
pub const QUESTION_READ_EVERY: Time = 1.5;

impl Watcher {
    pub fn is_empty(&self) -> bool {
        self.seen.is_empty()
    }

    /// The question a session's card was made from, to check against the screen before answering.
    pub fn asked(&self, id: &str) -> Option<(String, Question)> {
        self.seen.get(id).and_then(|s| s.asked.clone())
    }

    /// Forgets the screen read for a session, so the next scan reads it again.
    pub fn look_again(&mut self, id: &str) {
        if let Some(seen) = self.seen.get_mut(id) {
            seen.screen_at.clear();
        }
    }

    /// The events since the last scan. `history_file` gives each session's
    /// chat history, `look` its terminal, `readable` whether its screen can
    /// be read, and `screen` the screen itself, read only when the terminal
    /// reads keys and something changed since the last reading.
    #[allow(clippy::too_many_arguments)]
    pub fn scan(
        &mut self,
        running: &[Running],
        now: Time,
        policy: ContentPolicy,
        history_file: &dyn Fn(&Running) -> PathBuf,
        look: &dyn Fn(&Running) -> Look,
        readable: &dyn Fn(&Running) -> bool,
        screen: &dyn Fn(&Running) -> Option<Vec<String>>,
        text: &dyn Fn(&Path) -> HistoryContents,
    ) -> Vec<AgentEvent> {
        let mut events = Vec::new();
        let mut live = HashSet::new();
        for process in running {
            let id = process.id();
            live.insert(id.clone());
            let fresh = !self.seen.contains_key(&id);
            let mut state = self.seen.remove(&id).unwrap_or_default();
            state.pid = process.pid as i32;
            let cwd = (!process.cwd.is_empty()).then(|| process.cwd.clone());
            let mut add = |kind: Kind| {
                events.push(AgentEvent {
                    provider: Provider::Aider,
                    session_id: id.clone(),
                    pid: process.pid as i32,
                    cwd: cwd.clone(),
                    date: now,
                    kind,
                });
            };
            let path = history_file(process);
            let (stamp, history) = match text(&path) {
                Some((stamp, body)) => {
                    // Each session reads its own part: two Aiders may share one history.
                    let history = match self.read.get(&id) {
                        Some((known, at, history)) if *known == path && *at == stamp => {
                            history.clone()
                        }
                        _ => {
                            let history = history(&body, process.started);
                            self.read
                                .insert(id.clone(), (path.clone(), stamp.clone(), history.clone()));
                            history
                        }
                    };
                    (stamp, history)
                }
                None => (Vec::new(), History::default()),
            };
            if fresh {
                add(Kind::Started);
                // What happened before the island looked isn't told again.
                state.prompts = history.prompts;
                state.tools = history.tools.len();
            }
            let reads_screen = readable(process);
            let place = if reads_screen {
                SCREEN_CLIENT
            } else {
                TERMINAL_CLIENT
            };
            if state.client.as_deref() != Some(place) {
                state.client = Some(place.to_owned());
                add(Kind::Client(place.to_owned()));
            }
            if let Some(model) = &history.model
                && state.model.as_ref() != Some(model)
            {
                state.model = Some(model.clone());
                add(Kind::Model(model.clone()));
            }
            if history.tokens != Tokens::default() && state.usage.as_ref() != Some(&history.tokens)
            {
                state.usage = Some(history.tokens);
                add(Kind::Usage {
                    key: "aider".into(),
                    tokens: history.tokens,
                    cost: history.cost.unwrap_or(0.0),
                });
            }
            // The person wrote: a turn opens.
            if history.prompts > state.prompts {
                state.prompts = history.prompts;
                if !state.turn_open {
                    state.turn_open = true;
                    add(Kind::Prompt(
                        policy
                            .previews
                            .then(|| {
                                super::models::preview(
                                    history.last_prompt.as_deref(),
                                    super::transcript::REPLY_LIMIT,
                                )
                            })
                            .flatten(),
                    ));
                }
            }
            if history.tools.len() > state.tools {
                let count = history.tools.len();
                for (offset, tool) in history.tools.iter().enumerate().skip(state.tools) {
                    let mut input = Map::new();
                    let key = if tool.name == "Bash" {
                        "command"
                    } else {
                        "file_path"
                    };
                    input.insert(key.into(), Value::String(tool.input.clone()));
                    let mut use_ = super::hook_agents::tool_use(&tool.name, &input, now, policy);
                    use_.id = format!("{id}-tool-{offset}");
                    if !state.turn_open && state.prompts > 0 {
                        state.turn_open = true;
                        add(Kind::Working);
                    }
                    add(Kind::ToolStarted(use_.clone()));
                    // An edit is told once made; a command once the next thing came.
                    if tool.name == "Edit" || offset + 1 < count {
                        add(Kind::ToolFinished {
                            id: Some(use_.id.clone()),
                            name: use_.name.clone(),
                            input_key: use_.input_key,
                            failed: false,
                            started: Some(now),
                        });
                    }
                }
                state.tools = count;
            }
            let seen_now = look(process);
            let reading = seen_now.input == Input::Reading && !seen_now.runs_command;
            let mut waits: Option<Question> = None;
            let mut done = false;
            match seen_now.input {
                Input::Working => {}
                Input::Reading if seen_now.runs_command => {}
                Input::Reading => {
                    if reads_screen {
                        let mut at = stamp.clone();
                        at.push(u64::from(reading));
                        if state.screen_at != at
                            || (state.on_screen.is_some()
                                && now - state.read_at >= QUESTION_READ_EVERY)
                        {
                            state.screen_at = at;
                            state.read_at = now;
                            if let Some(lines) = screen(process) {
                                state.on_screen = question_on_screen(&lines);
                                state.at_prompt = state.on_screen.is_none() && at_prompt(&lines);
                            } else {
                                state.on_screen = None;
                                state.at_prompt = false;
                                state.screen_at.clear();
                            }
                        }
                    }
                    if let Some(shown) = &state.on_screen {
                        waits = Some(shown.clone());
                    } else if reads_screen && state.at_prompt {
                        done = true;
                    } else if let Some(inferred) = waits_on(&history) {
                        waits = Some(inferred);
                    } else {
                        done = true;
                    }
                }
                Input::Unknown => {
                    // No terminal to read: the history alone.
                    done = history.last_reply.is_some() || !history.notes.is_empty();
                }
            }
            if seen_now.input != Input::Reading {
                state.screen_at.clear();
            }
            match waits {
                Some(question) => {
                    if state.asked.as_ref().map(|a| &a.1) != Some(&question) {
                        if let Some((before, _)) = state.asked.take() {
                            add(Kind::PermissionSettled(Some(before)));
                        }
                        state.serial += 1;
                        let request = format!("{id}-ask-{}", state.serial);
                        if question.question.is_empty() {
                            // A question the island can't name: answered in Aider.
                            add(Kind::Question);
                        } else {
                            add(Kind::Permission(ask(
                                &question,
                                &request,
                                cwd.as_deref(),
                                now,
                            )));
                        }
                        state.asked = Some((request, question));
                    }
                }
                None => {
                    if let Some((before, _)) = state.asked.take() {
                        add(Kind::PermissionSettled(Some(before)));
                    }
                }
            }
            if done && state.turn_open {
                state.turn_open = false;
                add(Kind::Stopped {
                    last_text: policy
                        .previews
                        .then(|| {
                            super::models::reply(
                                history.last_reply.as_deref(),
                                super::transcript::REPLY_LIMIT,
                            )
                        })
                        .flatten(),
                    failed: false,
                });
            } else if seen_now.input == Input::Working && !state.turn_open && state.prompts > 0 {
                state.turn_open = true;
                add(Kind::Working);
            }
            self.seen.insert(id, state);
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
                    provider: Provider::Aider,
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
