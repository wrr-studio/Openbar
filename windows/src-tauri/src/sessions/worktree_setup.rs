// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Makes a new worktree ready for its session (#639): copies the ignored
//! files a repository lists, such as `.env`, from the checkout it was made
//! from, and runs one command (`npm ci`, `uv sync`…) before the agent starts.
//!
//! The files come from the repository's `.worktreeinclude`, the file Claude
//! Code, Conductor and Orca read too, and from the person's own list for that
//! repository. Git itself matches the patterns, and only files it ignores
//! are copied: never linked, so a session can't change the originals. The
//! command is only ever one the person picked or typed; a setup script found
//! in the repository is offered, never run by itself. The same rules as the
//! Mac's `WorktreeSetup.swift`.

use std::collections::{BTreeMap, HashSet};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::worktree::{git, git_fed};

/// The list a repository shares, at its root.
pub const INCLUDE_FILE: &str = ".worktreeinclude";
/// The person's own lists and commands, in the app's sessions folder.
pub const FILE: &str = "worktree-setup.json";
/// Longest `.worktreeinclude` read.
const LONGEST_INCLUDE: u64 = 256 * 1024;
/// A worktree gets at most this much: more is a dependency folder, which the
/// setup command should make instead.
const MOST_FILES: usize = 20_000;
const MOST_BYTES: u64 = 2 * 1024 * 1024 * 1024;
const MOST_REPOSITORIES: usize = 100;
const MOST_PATTERNS: usize = 50;
const LONGEST_PATTERN: usize = 200;
const LONGEST_COMMAND: usize = 1000;
/// How much of what the command printed is kept.
const LONGEST_OUTPUT: usize = 4000;
const LOOK: Duration = Duration::from_secs(20);

// MARK: Settings

/// What the person set for one repository.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    /// Files or `.gitignore` patterns, on top of `.worktreeinclude`.
    pub copy: Vec<String>,
    /// Run in the new worktree before the agent; empty for none.
    pub command: String,
    /// When it was last changed, in seconds: the oldest go first.
    used: f64,
}

static STORE: Mutex<()> = Mutex::new(());

fn read_all(folder: &Path) -> BTreeMap<String, Settings> {
    std::fs::read(folder.join(FILE))
        .ok()
        .and_then(|data| serde_json::from_slice(&data).ok())
        .unwrap_or_default()
}

fn key(root: &str) -> String {
    super::worktree::comparable(root)
}

/// What is set for the repository at `root`; `folder` is the app's sessions folder.
pub fn settings(folder: &Path, root: &str) -> Settings {
    let _guard = STORE.lock().unwrap_or_else(|e| e.into_inner());
    read_all(folder).remove(&key(root)).unwrap_or_default()
}

pub fn save(folder: &Path, root: &str, copy: &[String], command: &str, now: f64) {
    let _guard = STORE.lock().unwrap_or_else(|e| e.into_inner());
    let mut all = read_all(folder);
    let mut kept: Vec<String> = Vec::new();
    for pattern in copy.iter().filter_map(|p| cleaned_pattern(p)) {
        if !kept.contains(&pattern) && kept.len() < MOST_PATTERNS {
            kept.push(pattern);
        }
    }
    let command = cleaned_command(command);
    if kept.is_empty() && command.is_empty() {
        all.remove(&key(root));
    } else {
        all.insert(
            key(root),
            Settings {
                copy: kept,
                command,
                used: now,
            },
        );
    }
    while all.len() > MOST_REPOSITORIES {
        let Some(oldest) = all
            .iter()
            .min_by(|a, b| a.1.used.total_cmp(&b.1.used))
            .map(|(root, _)| root.clone())
        else {
            break;
        };
        all.remove(&oldest);
    }
    if let Ok(data) = serde_json::to_vec_pretty(&all) {
        super::scheduled::write_atomically(&folder.join(FILE), &data);
    }
}

/// A file or pattern a person may list: one inside the repository, written
/// with `/`. None for anything that points out of it.
pub fn cleaned_pattern(text: &str) -> Option<String> {
    let mut pattern = text.trim().replace('\\', "/");
    while let Some(rest) = pattern.strip_prefix("./") {
        pattern = rest.to_owned();
    }
    let path = pattern.strip_prefix('!').unwrap_or(&pattern);
    let refused = path.trim_matches('/').is_empty()
        || pattern.starts_with('#')
        || pattern.chars().count() > LONGEST_PATTERN
        || pattern.chars().any(char::is_control)
        || path.split('/').any(|part| part == ".." || part == ".git")
        || path.starts_with('~')
        || path.as_bytes().get(1) == Some(&b':');
    (!refused).then_some(pattern)
}

/// The command on one line, no longer than is kept.
fn cleaned_command(text: &str) -> String {
    text.lines()
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .take(LONGEST_COMMAND)
        .collect()
}

// MARK: Files to copy

/// Text as people save it: PowerShell's `>` writes UTF-16 with a mark in front.
fn decoded(data: &[u8]) -> String {
    let wide = |rest: &[u8], unit: fn([u8; 2]) -> u16| {
        let units: Vec<u16> = rest.as_chunks().0.iter().map(|pair| unit(*pair)).collect();
        String::from_utf16_lossy(&units)
    };
    match data {
        [0xFF, 0xFE, rest @ ..] => wide(rest, u16::from_le_bytes),
        [0xFE, 0xFF, rest @ ..] => wide(rest, u16::from_be_bytes),
        [0xEF, 0xBB, 0xBF, rest @ ..] => String::from_utf8_lossy(rest).into_owned(),
        _ => String::from_utf8_lossy(data).into_owned(),
    }
}

/// The patterns of the repository's `.worktreeinclude`; None without one.
pub fn shared_patterns(root: &str) -> Option<Vec<String>> {
    let file = Path::new(root).join(INCLUDE_FILE);
    let about = std::fs::symlink_metadata(&file).ok()?;
    if !about.is_file() || about.len() > LONGEST_INCLUDE {
        return None;
    }
    let text = decoded(&std::fs::read(&file).ok()?);
    Some(
        text.lines()
            .map(str::trim)
            .filter(|line| !line.is_empty() && !line.starts_with('#'))
            .map(str::to_owned)
            .collect(),
    )
}

/// Whether `text` fits a pattern's one name: `*`, `?` and plain letters.
fn fits(pattern: &[char], text: &[char]) -> bool {
    match (pattern.first(), text.first()) {
        (None, None) => true,
        (Some('*'), _) => {
            fits(&pattern[1..], text) || (!text.is_empty() && fits(pattern, &text[1..]))
        }
        (Some('?'), Some(_)) => fits(&pattern[1..], &text[1..]),
        (Some(p), Some(t)) if p == t => fits(&pattern[1..], &text[1..]),
        _ => false,
    }
}

/// Whether a pattern asks for what is in `folder`, one git ignores whole. As
/// Claude Code does: its first name must be one of the folder's, so `.env`
/// doesn't bring every `.env` out of `node_modules`.
fn reaches(patterns: &[String], folder: &str) -> bool {
    patterns
        .iter()
        .filter(|p| !p.starts_with('!'))
        .any(|pattern| {
            let mut rest = pattern.trim_start_matches('/');
            while let Some(deeper) = rest.strip_prefix("**/") {
                rest = deeper;
            }
            let first: Vec<char> = rest.split('/').next().unwrap_or("").chars().collect();
            first.iter().any(|c| !matches!(c, '*' | '?'))
                && folder
                    .split('/')
                    .any(|name| fits(&first, &name.chars().collect::<Vec<_>>()))
        })
}

fn between_nulls(data: &[u8]) -> Vec<String> {
    data.split(|b| *b == 0)
        .filter(|part| !part.is_empty())
        .map(|part| String::from_utf8_lossy(part).into_owned())
        .collect()
}

/// The files of the checkout at `root` that `patterns` name and git ignores,
/// with `/` in their paths, sorted.
pub fn matching(root: &str, patterns: &[String]) -> Vec<String> {
    if !patterns.iter().any(|p| !p.starts_with('!')) {
        return Vec::new();
    }
    static COUNTER: AtomicU64 = AtomicU64::new(0);
    let list = std::env::temp_dir().join(format!(
        "openbar-include-{}-{}",
        std::process::id(),
        COUNTER.fetch_add(1, Ordering::Relaxed)
    ));
    if std::fs::write(&list, format!("{}\n", patterns.join("\n"))).is_err() {
        return Vec::new();
    }
    let listed = git(
        &[
            "ls-files",
            "-z",
            "--others",
            "--ignored",
            &format!("--exclude-from={}", list.to_string_lossy()),
        ],
        root,
        LOOK,
    );
    let _ = std::fs::remove_file(&list);
    let files: Vec<String> =
        between_nulls(&listed.filter(|o| o.ok).map(|o| o.out).unwrap_or_default())
            .into_iter()
            // Another worktree or repository inside this one is listed as a folder.
            .filter(|file| !file.ends_with('/'))
            .filter(|file| super::worktree::worktree_name(&format!("/{file}")).is_none())
            .collect();
    if files.is_empty() {
        return files;
    }
    let folders_of = |file: &str| -> Vec<String> {
        file.match_indices('/')
            .map(|(at, _)| file[..at].to_owned())
            .collect()
    };
    let mut asked: Vec<String> = files.clone();
    let mut seen = HashSet::new();
    for file in &files {
        asked.extend(
            folders_of(file)
                .into_iter()
                .filter(|folder| seen.insert(folder.clone())),
        );
    }
    let ignored: HashSet<String> = git_fed(
        &["check-ignore", "-z", "--stdin"],
        root,
        LOOK,
        asked.join("\0").into_bytes(),
    )
    .map(|o| between_nulls(&o.out).into_iter().collect())
    .unwrap_or_default();
    let mut found: Vec<String> = files
        .into_iter()
        .filter(|file| ignored.contains(file))
        .filter(|file| {
            folders_of(file)
                .iter()
                .find(|folder| ignored.contains(*folder))
                .is_none_or(|folder| reaches(patterns, folder))
        })
        .collect();
    found.sort();
    found
}

/// Everything a new worktree of the repository gets: `.worktreeinclude`
/// first, then the person's own list, which may take some of it back.
pub fn to_copy(root: &str, own: &[String]) -> Vec<String> {
    let mut patterns = shared_patterns(root).unwrap_or_default();
    patterns.extend(own.iter().cloned());
    matching(root, &patterns)
}

/// How copying went.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Copied {
    pub copied: Vec<String>,
    /// Files that were there and couldn't be copied.
    pub missed: Vec<String>,
}

/// Copies files from the checkout at `root` into `worktree`, each with its
/// contents: never a link, and never over a file already there.
pub fn copy(root: &str, worktree: &str, files: &[String]) -> Copied {
    let mut result = Copied::default();
    let mut bytes = 0;
    for file in files {
        if result.copied.len() >= MOST_FILES {
            result.missed.push(file.clone());
            continue;
        }
        match copy_one(Path::new(root), Path::new(worktree), file, &mut bytes) {
            Ok(true) => result.copied.push(file.clone()),
            Ok(false) => {}
            Err(_) => result.missed.push(file.clone()),
        }
    }
    result
}

fn copy_one(root: &Path, worktree: &Path, file: &str, bytes: &mut u64) -> std::io::Result<bool> {
    let refused = || std::io::Error::other("refused");
    // A link is read through: the worktree gets a file of its own.
    let from = root.join(file);
    let about = match std::fs::metadata(&from) {
        Ok(about) if about.is_file() => about,
        // Gone meanwhile, or a link to a folder or to nothing.
        _ => return Ok(false),
    };
    if *bytes + about.len() > MOST_BYTES {
        return Err(refused());
    }
    let parts: Vec<&str> = file.split('/').collect();
    let (name, folders) = parts.split_last().ok_or_else(refused)?;
    let mut to = worktree.to_path_buf();
    for folder in folders {
        to.push(folder);
        match std::fs::symlink_metadata(&to) {
            // A folder the branch keeps as a link may lead out of the worktree.
            Ok(there) if !there.is_dir() => return Err(refused()),
            Ok(_) => {}
            Err(_) => std::fs::create_dir(&to)?,
        }
    }
    to.push(name);
    if std::fs::symlink_metadata(&to).is_ok() {
        return Ok(false);
    }
    let mut source = std::fs::File::open(&from)?;
    let mut copy = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&to)?;
    let done = std::io::copy(&mut source, &mut copy)
        .and_then(|_| std::fs::set_permissions(&to, about.permissions()));
    if let Err(error) = done {
        drop(copy);
        let _ = std::fs::remove_file(&to);
        return Err(error);
    }
    *bytes += about.len();
    Ok(true)
}

// MARK: The New session page

/// A command the repository suggests, and the file it comes from.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Suggestion {
    pub command: String,
    pub source: String,
}

/// What New session shows for a repository.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Overview {
    pub root: String,
    /// The patterns in `.worktreeinclude`.
    pub shared: Vec<String>,
    /// The person's own.
    pub copy: Vec<String>,
    /// Ignored `.env` files found here that nothing brings yet.
    pub suggested: Vec<String>,
    /// What a worktree made now would get.
    pub files: Vec<String>,
    pub command: String,
    pub commands: Vec<Suggestion>,
    /// A `WorktreeCreate` hook makes Claude Code's worktrees here, so the
    /// person's list and command don't apply to it.
    pub claude_hook: bool,
}

pub fn overview(folder: &Path, root: &str, config_home: Option<&str>) -> Overview {
    let set = settings(folder, root);
    let shared = shared_patterns(root).unwrap_or_default();
    let files = to_copy(root, &set.copy);
    let mut suggested: Vec<String> = Vec::new();
    for file in matching(root, &[".env", ".env.*", ".envrc"].map(str::to_owned)) {
        let name = file.rsplit('/').next().unwrap_or(&file).to_owned();
        if !files.contains(&file) && !suggested.contains(&name) && suggested.len() < 6 {
            suggested.push(name);
        }
    }
    Overview {
        root: root.to_owned(),
        shared,
        copy: set.copy,
        suggested,
        files,
        command: set.command,
        commands: suggestions(root),
        claude_hook: claude_worktrees(config_home, root).hook,
    }
}

/// Setup commands for a repository: the script another tool already runs
/// there, then its package manager's install, by lockfile.
pub fn suggestions(root: &str) -> Vec<Suggestion> {
    let root = Path::new(root);
    let mut found: Vec<Suggestion> = Vec::new();
    let mut add = |command: Option<String>, source: &str| {
        if let Some(command) = command
            && !found.iter().any(|s| s.command == command)
        {
            found.push(Suggestion {
                command,
                source: source.to_owned(),
            });
        }
    };
    let read = |name: &str| {
        let file = root.join(name);
        std::fs::metadata(&file)
            .ok()
            .filter(|about| about.is_file() && about.len() <= LONGEST_INCLUDE)
            .and_then(|_| std::fs::read(&file).ok())
            .map(|data| decoded(&data))
    };
    if let Some(text) = read("orca.yaml") {
        add(orca_setup(&text).and_then(|s| one_line(&s)), "orca.yaml");
    }
    if let Some(text) = read("conductor.json") {
        let setup = serde_json::from_str::<Value>(&text)
            .ok()
            .and_then(|json| Some(json.pointer("/scripts/setup")?.as_str()?.to_owned()));
        add(setup.and_then(|s| one_line(&s)), "conductor.json");
    }
    for (file, command) in [
        ("bun.lock", "bun install"),
        ("bun.lockb", "bun install"),
        ("pnpm-lock.yaml", "pnpm install"),
        ("yarn.lock", "yarn install"),
        ("package-lock.json", "npm ci"),
        ("uv.lock", "uv sync"),
        ("poetry.lock", "poetry install"),
        ("Gemfile.lock", "bundle install"),
        ("composer.lock", "composer install"),
    ] {
        if root.join(file).is_file() {
            add(Some(command.to_owned()), file);
        }
    }
    found
}

/// `scripts.setup` of an `orca.yaml`, on its line or as a `|` block.
fn orca_setup(text: &str) -> Option<String> {
    let indent = |line: &str| line.len() - line.trim_start().len();
    let mut lines = text.lines().skip_while(|line| {
        line.trim_end() != "scripts:" && !line.trim_end().starts_with("scripts: #")
    });
    lines.next()?;
    let mut level = None;
    while let Some(line) = lines.next() {
        if line.trim().is_empty() || line.trim_start().starts_with('#') {
            continue;
        }
        let depth = indent(line);
        if depth == 0 {
            return None;
        }
        if depth != *level.get_or_insert(depth) {
            continue;
        }
        let Some(value) = line.trim().strip_prefix("setup:") else {
            continue;
        };
        let value = value.trim();
        if value.starts_with('|') {
            let block: Vec<&str> = lines
                .take_while(|l| l.trim().is_empty() || indent(l) > depth)
                .collect();
            return Some(block.join("\n"));
        }
        if value.starts_with('>') {
            return None;
        }
        for quote in ['"', '\''] {
            if let Some(inner) = value
                .strip_prefix(quote)
                .and_then(|v| v.strip_suffix(quote))
            {
                return (!inner.contains(['\\', quote])).then(|| inner.to_owned());
            }
        }
        let plain = value.split(" #").next().unwrap_or("").trim();
        return (!plain.is_empty()).then(|| plain.to_owned());
    }
    None
}

/// A script as one command: its lines joined with `&&`. None for one that
/// can't be, such as one with an `if`.
fn one_line(script: &str) -> Option<String> {
    let lines: Vec<&str> = script
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty() && !line.starts_with('#'))
        .collect();
    let words = [
        "if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac",
        "function",
    ];
    let joins = lines.iter().all(|line| {
        let first = line.split([' ', ';', '\t']).next().unwrap_or("");
        !words.contains(&first)
            && !line.ends_with(['\\', '{', '(', '&', '|', ';'])
            && !line.starts_with(['}', ')', '&', '|'])
            && !line.contains("<<")
    });
    let command = lines.join(" && ");
    (joins && !command.is_empty() && command.chars().count() <= LONGEST_COMMAND).then_some(command)
}

// MARK: The setup command

/// How the command ended.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Ending {
    /// Its exit code; None when a signal ended it.
    Exited(Option<i32>),
    /// It couldn't be started.
    NotRun,
    Stopped,
}

impl Ending {
    pub fn ok(self) -> bool {
        self == Ending::Exited(Some(0))
    }
}

/// The last of what a command printed, as a person reads it: no colors, and
/// of a line drawn over itself, the last drawing.
pub fn readable(data: &[u8]) -> String {
    let text = String::from_utf8_lossy(data);
    let mut plain = String::with_capacity(text.len());
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '\u{1B}' => match chars.next() {
                Some('[') => while chars.next().is_some_and(|c| !('@'..='~').contains(&c)) {},
                Some(']') => {
                    while let Some(c) = chars.next() {
                        if c == '\u{7}' || (c == '\u{1B}' && chars.next().is_some()) {
                            break;
                        }
                    }
                }
                _ => {}
            },
            '\n' | '\r' | '\t' => plain.push(c),
            c if c.is_control() => {}
            c => plain.push(c),
        }
    }
    let lines: Vec<&str> = plain
        .split('\n')
        .map(|line| {
            line.trim_end_matches('\r')
                .rsplit('\r')
                .next()
                .unwrap_or("")
                .trim_end()
        })
        .collect();
    let text = lines.join("\n");
    let text = text.trim_matches('\n');
    let from = text
        .char_indices()
        .rev()
        .nth(LONGEST_OUTPUT - 1)
        .map_or(0, |(at, _)| at);
    // Cut at a line's start, unless there is only one.
    match text[from..].find('\n') {
        Some(end) if from > 0 => text[from + end + 1..].to_owned(),
        _ => text[from..].to_owned(),
    }
}

/// Environment variables, by name.
type Variables = Vec<(String, String)>;

/// The person's own shell's environment: an app started from the desktop
/// doesn't have the `PATH` nvm, bun or cargo add in a shell's profile.
#[cfg(target_os = "linux")]
fn environment() -> Variables {
    use std::os::unix::process::CommandExt;
    static LOADED: Mutex<Option<(Instant, Variables)>> = Mutex::new(None);
    let mut loaded = LOADED.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((at, list)) = loaded.as_ref()
        && at.elapsed() < Duration::from_secs(60)
    {
        return list.clone();
    }
    let shell = std::env::var("SHELL").unwrap_or_else(|_| "/bin/sh".into());
    let mut command = Command::new(shell);
    command.args(["-i", "-l", "-c", "env -0"]);
    // Away from any terminal: an interactive shell would take it over.
    unsafe {
        command.pre_exec(|| {
            libc::setsid();
            Ok(())
        });
    }
    let own: Variables = std::env::vars().collect();
    let list = super::worktree::output_of(command, Duration::from_secs(5))
        .map(|output| {
            between_nulls(&output.out)
                .iter()
                .filter_map(|entry| entry.split_once('='))
                .filter(|(name, _)| {
                    !name.is_empty() && name.chars().all(|c| c.is_ascii_alphanumeric() || c == '_')
                })
                .map(|(name, value)| (name.to_owned(), value.to_owned()))
                .collect::<Vec<_>>()
        })
        .filter(|list| list.iter().any(|(name, _)| name == "PATH"))
        .unwrap_or(own);
    let list = outside_package(list);
    *loaded = Some((Instant::now(), list.clone()));
    list
}

/// The environment without what the AppImage's launcher put there: its own
/// folder, which holds GTK's modules and libraries for this app alone.
#[cfg(target_os = "linux")]
fn outside_package(list: Variables) -> Variables {
    let package = list.iter().find(|(name, _)| name == "APPDIR");
    let Some(package) = package.map(|(_, folder)| folder.clone()) else {
        return list;
    };
    list.into_iter()
        .filter(|(name, _)| !matches!(name.as_str(), "APPDIR" | "APPIMAGE" | "ARGV0" | "OWD"))
        .filter_map(|(name, value)| {
            if !value.contains(&package) {
                return Some((name, value));
            }
            let kept: Vec<&str> = value.split(':').filter(|p| !p.contains(&package)).collect();
            (!kept.is_empty()).then(|| (name, kept.join(":")))
        })
        .collect()
}

#[cfg(not(target_os = "linux"))]
fn environment() -> Variables {
    std::env::vars().collect()
}

/// Setup commands running now, ended with the app: their rows say they were
/// interrupted at the next launch.
static RUNNING: Mutex<Vec<u32>> = Mutex::new(Vec::new());

pub fn end_all() {
    let running = RUNNING.lock().unwrap_or_else(|e| e.into_inner()).clone();
    for process in running {
        end_with_app(process);
    }
}

/// Off the list first: `run` then says it was stopped, not that it failed.
fn end_with_app(process: u32) {
    RUNNING
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .retain(|running| *running != process);
    kill_tree(process);
}

struct Running(u32);

impl Running {
    fn new(process: u32) -> Self {
        let mut running = RUNNING.lock().unwrap_or_else(|e| e.into_inner());
        running.push(process);
        Self(process)
    }

    /// False once the app ended it on its way out.
    fn listed(&self) -> bool {
        let running = RUNNING.lock().unwrap_or_else(|e| e.into_inner());
        running.contains(&self.0)
    }
}

impl Drop for Running {
    fn drop(&mut self) {
        let mut running = RUNNING.lock().unwrap_or_else(|e| e.into_inner());
        running.retain(|process| *process != self.0);
    }
}

/// The command in the platform's shell, as a person would type it.
fn shell(line: &str) -> Command {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let mut command = Command::new("cmd.exe");
        // cmd takes the line as it is between the outer quotes.
        command.raw_arg(format!("/d /s /c \"{line}\""));
        command.creation_flags(0x0800_0000);
        command
    }
    #[cfg(not(windows))]
    {
        let bash = Path::new("/bin/bash");
        let mut command = Command::new(if bash.is_file() {
            bash
        } else {
            Path::new("/bin/sh")
        });
        command.args(["-c", line]);
        #[cfg(target_os = "linux")]
        unsafe {
            use std::os::unix::process::CommandExt;
            // A group of its own, so stopping it stops all it started.
            command.pre_exec(|| {
                libc::setsid();
                Ok(())
            });
        }
        command
    }
}

fn kill_tree(process: u32) {
    #[cfg(target_os = "linux")]
    unsafe {
        libc::kill(-(process as libc::pid_t), libc::SIGKILL);
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let _ = Command::new("taskkill")
            .args(["/PID", &process.to_string(), "/T", "/F"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .creation_flags(0x0800_0000)
            .status();
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    let _ = process;
}

/// Ends a command and all it started, asked first where that can be done.
fn end_tree(child: &mut std::process::Child) {
    #[cfg(target_os = "linux")]
    {
        unsafe { libc::kill(-(child.id() as libc::pid_t), libc::SIGTERM) };
        let asked = Instant::now();
        while asked.elapsed() < Duration::from_secs(3) {
            if matches!(child.try_wait(), Ok(Some(_))) {
                break;
            }
            std::thread::sleep(Duration::from_millis(50));
        }
    }
    kill_tree(child.id());
    let _ = child.kill();
    let _ = child.wait();
}

/// Runs the setup command in `worktree` until it ends or `stop` is set, and
/// hands what it printed so far to `said` as it goes. There is no time
/// limit: an install may take minutes, and the row has Cancel.
pub fn run(
    line: &str,
    root: &str,
    worktree: &str,
    stop: &AtomicBool,
    mut said: impl FnMut(String),
) -> Ending {
    use std::io::Read;
    let name = super::worktree::worktree_name(worktree).unwrap_or_default();
    let mut command = shell(line);
    command
        .env_clear()
        .envs(
            environment()
                .into_iter()
                .filter(|(name, _)| super::background::keeps_variable(name)),
        )
        // The names setup scripts written for Orca and Conductor look for.
        .envs([
            ("OPENBAR_ROOT_PATH", root),
            ("OPENBAR_WORKTREE_PATH", worktree),
            ("OPENBAR_WORKTREE_NAME", &name),
            ("ORCA_ROOT_PATH", root),
            ("ORCA_WORKTREE_PATH", worktree),
            ("ORCA_WORKSPACE_NAME", &name),
            ("CONDUCTOR_ROOT_PATH", root),
            ("CONDUCTOR_WORKSPACE_PATH", worktree),
            ("CONDUCTOR_WORKSPACE_NAME", &name),
        ])
        .env("NO_COLOR", "1")
        .current_dir(worktree)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let Ok(mut child) = command.spawn() else {
        return Ending::NotRun;
    };
    let running = Running::new(child.id());
    let (sender, printed) = std::sync::mpsc::channel::<Vec<u8>>();
    let pipes: [Option<Box<dyn Read + Send>>; 2] = [
        child.stdout.take().map(|p| Box::new(p) as _),
        child.stderr.take().map(|p| Box::new(p) as _),
    ];
    for mut pipe in pipes.into_iter().flatten() {
        let sender = sender.clone();
        std::thread::spawn(move || {
            let mut part = [0u8; 4096];
            while let Ok(read @ 1..) = pipe.read(&mut part) {
                if sender.send(part[..read].to_vec()).is_err() {
                    break;
                }
            }
        });
    }
    drop(sender);
    let mut output: Vec<u8> = Vec::new();
    let mut told = Instant::now();
    let mut news = false;
    let take = |part: Vec<u8>, output: &mut Vec<u8>| {
        output.extend(part);
        // Several times what is kept, for the colors that come out of it.
        let most = LONGEST_OUTPUT * 16;
        if output.len() > most * 2 {
            output.drain(..output.len() - most);
        }
    };
    let status = loop {
        if stop.load(Ordering::Relaxed) {
            end_tree(&mut child);
            return Ending::Stopped;
        }
        if let Ok(part) = printed.recv_timeout(Duration::from_millis(60)) {
            take(part, &mut output);
            news = true;
        } else {
            // Both pipes may be closed while it still runs.
            std::thread::sleep(Duration::from_millis(20));
        }
        if news && told.elapsed() > Duration::from_millis(400) {
            said(readable(&output));
            told = Instant::now();
            news = false;
        }
        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) => {}
            Err(_) => {
                end_tree(&mut child);
                return Ending::Exited(None);
            }
        }
    };
    // What is still in the pipes, which a service it left running may hold open.
    let ended = Instant::now();
    while ended.elapsed() < Duration::from_millis(500) {
        match printed.recv_timeout(Duration::from_millis(100)) {
            Ok(part) => take(part, &mut output),
            Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => break,
            Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {}
        }
    }
    said(readable(&output));
    if !running.listed() {
        return Ending::Stopped;
    }
    Ending::Exited(status.code())
}

// MARK: Claude Code's own worktrees

/// What Claude Code's settings say about the worktrees it makes. It makes
/// its own and copies `.worktreeinclude` itself, but knows nothing of the
/// person's own list or the command: with either, the island makes the
/// worktree Claude Code would have, readies it, and has
/// `claude --worktree <name>` open it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ClaudeWorktrees {
    /// `worktree.baseRef` is `head`: from the checkout's own last commit.
    pub from_head: bool,
    /// A `WorktreeCreate` hook makes them instead, and does its own setup.
    pub hook: bool,
}

pub fn claude_worktrees(config_home: Option<&str>, root: &str) -> ClaudeWorktrees {
    let home = config_home
        .map(PathBuf::from)
        .or_else(|| crate::hooks::installer::home_dir().map(|h| h.join(".claude")));
    let project = Path::new(root).join(".claude");
    let mut said = ClaudeWorktrees::default();
    // The later file wins, as in Claude Code.
    for file in [
        home.map(|h| h.join("settings.json")),
        Some(project.join("settings.json")),
        Some(project.join("settings.local.json")),
    ]
    .into_iter()
    .flatten()
    {
        let Some(json) = std::fs::read(file)
            .ok()
            .and_then(|data| serde_json::from_slice::<Value>(&data).ok())
        else {
            continue;
        };
        if let Some(base) = json.pointer("/worktree/baseRef").and_then(Value::as_str) {
            said.from_head = base == "head";
        }
        said.hook |= json
            .pointer("/hooks/WorktreeCreate")
            .and_then(Value::as_array)
            .is_some_and(|hooks| !hooks.is_empty());
    }
    said
}

/// The commit Claude Code would start a worktree from: the remote's default
/// branch, fetched when it is a day old, or `HEAD`.
pub fn claude_base(root: &str, from_head: bool) -> String {
    let quick = Duration::from_secs(10);
    let default = || {
        git(
            &[
                "symbolic-ref",
                "--quiet",
                "--short",
                "refs/remotes/origin/HEAD",
            ],
            root,
            quick,
        )
        .filter(|o| o.ok)
        .map(|o| String::from_utf8_lossy(&o.out).trim().to_owned())
        .filter(|name| !name.is_empty())
    };
    let Some(branch) = (!from_head).then(default).flatten() else {
        return "HEAD".to_owned();
    };
    let fetched = git(
        &[
            "rev-parse",
            "--path-format=absolute",
            "--git-path",
            "FETCH_HEAD",
        ],
        root,
        quick,
    )
    .filter(|o| o.ok)
    .and_then(|o| std::fs::metadata(String::from_utf8_lossy(&o.out).trim()).ok())
    .and_then(|about| about.modified().ok())
    .and_then(|at| at.elapsed().ok())
    .is_some_and(|age| age < Duration::from_secs(24 * 60 * 60));
    if !fetched && let Some(name) = branch.strip_prefix("origin/") {
        let _ = super::worktree::git_with(
            &["fetch", "--quiet", "origin", name],
            root,
            Duration::from_secs(5),
            &[("GIT_SSH_COMMAND", "ssh -o BatchMode=yes")],
        );
    }
    let there = git(
        &[
            "rev-parse",
            "--verify",
            "--quiet",
            &format!("refs/remotes/{branch}^{{commit}}"),
        ],
        root,
        quick,
    )
    .is_some_and(|o| o.ok);
    if there {
        format!("refs/remotes/{branch}")
    } else {
        "HEAD".to_owned()
    }
}

#[cfg(test)]
#[path = "worktree_setup_tests.rs"]
mod tests;
