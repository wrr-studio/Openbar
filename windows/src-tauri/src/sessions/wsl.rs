// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! WSL distributions (issue #657, docs/wsl.md). The person adds the ones
//! they use in Settings; each gets a link like a container's
//! (sessions::remote), started with `wsl.exe` instead of `docker exec`.
//!
//! A distribution that nobody uses must be left to sleep. Any `wsl.exe`
//! started in one keeps it awake, and one started in a stopped distribution
//! starts it, so a link only goes in where the list of running ones says it
//! may, stays while an agent runs there or something else holds the
//! distribution anyway, and lets go a few minutes after the last of them.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::containers::LOADER;

/// A distribution added in Settings, as the prefs keep it.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Target {
    pub name: String,
    /// Another user than the distribution's default one.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub user: Option<String>,
}

pub const PREFIX: &str = "wsl:";

impl Target {
    /// The key its sessions and link go by, next to SSH aliases:
    /// `wsl:<user>:<name>`. A Linux user's name holds no colon.
    pub fn alias(&self) -> String {
        format!(
            "{PREFIX}{}:{}",
            self.user.as_deref().unwrap_or(""),
            self.name
        )
    }

    pub fn title(&self) -> String {
        title_of(&self.alias())
    }

    pub fn is_valid(&self) -> bool {
        let name = !self.name.is_empty()
            && self.name.len() <= 255
            && !self.name.starts_with('-')
            && !self.name.contains(|c: char| c.is_control() || c == '"');
        let user = self.user.as_ref().is_none_or(|u| {
            !u.is_empty()
                && u.len() <= 64
                && !u.starts_with('-')
                && !u.contains(|c: char| c.is_control() || c.is_whitespace() || "\":/".contains(c))
        });
        name && user
    }
}

pub fn is_wsl(alias: &str) -> bool {
    alias.starts_with(PREFIX)
}

/// The user and the distribution's name in a key.
fn parts(alias: &str) -> (&str, &str) {
    alias
        .strip_prefix(PREFIX)
        .and_then(|rest| rest.split_once(':'))
        .unwrap_or(("", alias))
}

/// What a badge shows: the distribution's name, with the user when it isn't
/// the default one.
pub fn title_of(alias: &str) -> String {
    match parts(alias) {
        ("", name) => name.to_string(),
        (user, name) => format!("{name} ({user})"),
    }
}

pub fn distribution_of(alias: &str) -> &str {
    parts(alias).1
}

/// The distributions added (`/sessions/wslDistributions`), while the switch
/// (`/sessions/wslEnabled`) is on.
pub fn targets_from_prefs(value: &Value) -> Vec<Target> {
    let enabled = value
        .pointer("/sessions/wslEnabled")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if enabled {
        all_targets(value)
    } else {
        Vec::new()
    }
}

/// Once each, valid ones only.
pub fn all_targets(value: &Value) -> Vec<Target> {
    let mut seen: Vec<Target> = Vec::new();
    for item in value
        .pointer("/sessions/wslDistributions")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
    {
        if let Ok(target) = serde_json::from_value::<Target>(item.clone())
            && target.is_valid()
            && !seen.contains(&target)
        {
            seen.push(target);
        }
    }
    seen
}

// MARK: The distributions

/// A distribution Windows has, whether it runs or not.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Distribution {
    pub name: String,
    /// WSL 1 or 2.
    pub version: u32,
    /// The one a bare `wsl` opens.
    pub default: bool,
    /// Its key in the registry, which processes of WSL name it by.
    #[serde(skip)]
    pub id: String,
}

/// Docker Desktop's own distributions hold no sessions.
fn is_listed(name: &str) -> bool {
    !name.is_empty() && !name.to_lowercase().starts_with("docker-desktop")
}

/// The distributions as the registry names them: the same in every language
/// of Windows, without starting anything, and none when `wsl.exe` is there
/// but WSL isn't installed.
#[cfg(windows)]
pub fn installed() -> Vec<Distribution> {
    use windows::Win32::Foundation::ERROR_SUCCESS;
    use windows::Win32::System::Registry::{
        HKEY, HKEY_CURRENT_USER, KEY_READ, REG_VALUE_TYPE, RRF_RT_REG_DWORD, RRF_RT_REG_SZ,
        RegCloseKey, RegEnumKeyExW, RegGetValueW, RegOpenKeyExW,
    };
    use windows::core::{HSTRING, PCWSTR, PWSTR, w};

    const ROOT: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Lxss");
    unsafe fn text(root: HKEY, key: &HSTRING, value: PCWSTR) -> Option<String> {
        let mut buffer = [0u16; 512];
        let mut size = std::mem::size_of_val(&buffer) as u32;
        let mut kind = REG_VALUE_TYPE::default();
        let read = unsafe {
            RegGetValueW(
                root,
                key,
                value,
                RRF_RT_REG_SZ,
                Some(&mut kind),
                Some(buffer.as_mut_ptr().cast()),
                Some(&mut size),
            )
        };
        (read == ERROR_SUCCESS).then(|| {
            let end = buffer.iter().position(|c| *c == 0).unwrap_or(buffer.len());
            String::from_utf16_lossy(&buffer[..end])
        })
    }
    unsafe fn number(root: HKEY, key: &HSTRING, value: PCWSTR) -> Option<u32> {
        let mut out = 0u32;
        let mut size = 4u32;
        let read = unsafe {
            RegGetValueW(
                root,
                key,
                value,
                RRF_RT_REG_DWORD,
                None,
                Some((&raw mut out).cast()),
                Some(&mut size),
            )
        };
        (read == ERROR_SUCCESS).then_some(out)
    }
    let mut list = Vec::new();
    unsafe {
        let mut root = HKEY::default();
        if RegOpenKeyExW(HKEY_CURRENT_USER, ROOT, None, KEY_READ, &mut root) != ERROR_SUCCESS {
            return list;
        }
        let default = text(root, &HSTRING::new(), w!("DefaultDistribution")).unwrap_or_default();
        for index in 0.. {
            let mut name = [0u16; 256];
            let mut length = name.len() as u32;
            if RegEnumKeyExW(
                root,
                index,
                Some(PWSTR(name.as_mut_ptr())),
                &mut length,
                None,
                None,
                None,
                None,
            ) != ERROR_SUCCESS
            {
                break;
            }
            let id = String::from_utf16_lossy(&name[..length as usize]);
            let key = HSTRING::from(id.as_str());
            // 1 is installed; others are being installed or removed.
            if number(root, &key, w!("State")) != Some(1) {
                continue;
            }
            if let Some(name) = text(root, &key, w!("DistributionName")).filter(|n| is_listed(n)) {
                list.push(Distribution {
                    name,
                    version: number(root, &key, w!("Version")).unwrap_or(2),
                    default: id.eq_ignore_ascii_case(&default),
                    id,
                });
            }
        }
        let _ = RegCloseKey(root);
    }
    list.sort_by_key(|d| (!d.default, d.name.to_lowercase()));
    list
}

#[cfg(not(windows))]
pub fn installed() -> Vec<Distribution> {
    Vec::new()
}

/// What `wsl.exe` printed: UTF-16 from an older one, UTF-8 from one that
/// knows `WSL_UTF8`. Its lines end in CR LF, so UTF-16 always has a zero byte.
pub fn decode(bytes: &[u8]) -> String {
    if !bytes.contains(&0) {
        return String::from_utf8_lossy(bytes).into_owned();
    }
    let units: Vec<u16> = bytes
        .as_chunks::<2>()
        .0
        .iter()
        .map(|pair| u16::from_le_bytes([pair[0], pair[1]]))
        .collect();
    String::from_utf16_lossy(&units)
        .trim_start_matches('\u{feff}')
        .to_string()
}

/// The names in `wsl.exe --list --quiet`'s answer, one a line.
pub fn names(bytes: &[u8]) -> Vec<String> {
    decode(bytes)
        .lines()
        .map(|line| line.trim_matches(|c: char| c.is_whitespace() || c == '\0'))
        .filter(|line| !line.is_empty())
        .map(str::to_string)
        .collect()
}

// MARK: wsl.exe

/// How a link reaches WSL, and how patient it is; tests put a stand-in here.
#[derive(Clone)]
pub struct Tool {
    pub program: PathBuf,
    /// Whether someone else's `wsl.exe` (an open tab, an editor) is in the
    /// distribution now.
    pub held: Arc<dyn Fn(&str) -> Held + Send + Sync>,
    /// Between two looks at whether there is anything to go in for.
    pub beat: Duration,
    /// Between two looks at the running ones while nobody uses any.
    pub rest: Duration,
    /// How long a link stays after the last agent and the last open tab.
    pub patience: Duration,
}

impl Tool {
    pub fn system() -> Tool {
        let root = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
        Tool {
            program: PathBuf::from(root).join("System32").join("wsl.exe"),
            held: Arc::new(held),
            beat: Duration::from_secs(1),
            rest: Duration::from_secs(20),
            patience: Duration::from_secs(180),
        }
    }

    pub fn command(&self) -> Command {
        let mut command = crate::programs::command(&self.program);
        // UTF-8 from a wsl.exe that can; `decode` reads the others.
        command.env("WSL_UTF8", "1");
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            // CREATE_NO_WINDOW: no console flashes for a background command.
            command.creation_flags(0x0800_0000);
            // wsl.exe looks for its own folder inside; this drive is always there.
            if let Some(folder) = self.program.parent() {
                command.current_dir(folder);
            }
        }
        command
    }

    /// The distributions that run now. Asking starts none and keeps none awake.
    pub fn running(&self) -> Result<Vec<String>, String> {
        let mut child = self
            .command()
            .args(["--list", "--running", "--quiet"])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| e.to_string())?;
        let mut stdout = child.stdout.take().ok_or("wsl.exe has no output")?;
        let out = std::thread::spawn(move || {
            let mut bytes = Vec::new();
            let _ = std::io::Read::read_to_end(&mut stdout, &mut bytes);
            bytes
        });
        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            match child.try_wait() {
                // With none running an older one says so in words and fails;
                // no distribution is named like that.
                Ok(Some(_)) => break,
                Ok(None) if Instant::now() < deadline => {
                    std::thread::sleep(Duration::from_millis(15))
                }
                _ => {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err("wsl.exe didn’t answer".into());
                }
            }
        }
        Ok(names(&out.join().unwrap_or_default()))
    }

    pub fn is_running(&self, distribution: &str) -> Result<bool, String> {
        Ok(self
            .running()?
            .iter()
            .any(|name| name.eq_ignore_ascii_case(distribution)))
    }

    /// `wsl.exe` running the agent script's loader in the distribution. It
    /// starts a stopped one: the caller looked first, or the person asked.
    pub fn exec(&self, target: &Target) -> Command {
        let mut command = self.command();
        command.args(exec_args(target));
        command
    }
}

fn within(target: &Target) -> Vec<String> {
    let mut args = vec!["-d".to_string(), target.name.clone()];
    if let Some(user) = &target.user {
        args.push("-u".into());
        args.push(user.clone());
    }
    args
}

/// `wsl.exe -d <distribution> [-u <user>] --exec sh -c <loader>`: no login
/// shell, so nothing but `sh` reads the script.
pub fn exec_args(target: &Target) -> Vec<String> {
    let mut args = within(target);
    args.extend(["--exec", "sh", "-c", LOADER].map(String::from));
    args
}

/// Into the distribution and onto a tmux pane no terminal shows.
pub fn attach_args(target: &Target, socket: &str, pane: &str) -> Vec<String> {
    let mut args = within(target);
    args.extend(
        [
            "--exec",
            "tmux",
            "-u",
            "-S",
            socket,
            "attach-session",
            "-t",
            pane,
        ]
        .map(String::from),
    );
    args
}

// MARK: Who else is in there

/// Whether someone else's `wsl.exe` is in a distribution.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Held {
    Yes,
    No,
    /// One runs that can't be asked where, as in an elevated terminal.
    Unsure,
}

/// Which distribution a `wsl.exe` command line goes into.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Goes {
    Named(String),
    Id(String),
    /// A bare `wsl`: the default one.
    Default,
    /// It only asks or manages (`--list`, `--shutdown`), or it is a link of
    /// Openbar's own.
    Nowhere,
    /// Its command line can't be read.
    Unknown,
}

/// Reads a `wsl.exe` command line, its program first.
pub fn goes(arguments: &[String]) -> Goes {
    if arguments.iter().any(|a| a.contains("base64 -d)")) {
        return Goes::Nowhere;
    }
    let mut rest = arguments.iter().skip(1);
    while let Some(argument) = rest.next() {
        match argument.as_str() {
            "-d" | "--distribution" => {
                return rest
                    .next()
                    .map_or(Goes::Nowhere, |n| Goes::Named(n.clone()));
            }
            "--distribution-id" => {
                return rest.next().map_or(Goes::Nowhere, |n| Goes::Id(n.clone()));
            }
            // These take a value and say nothing of where.
            "--cd" | "-u" | "--user" | "--shell-type" => {
                rest.next();
            }
            "~" | "--system" => {}
            // What follows is the program to run.
            "--" | "-e" | "--exec" => break,
            other if other.starts_with('-') => return Goes::Nowhere,
            _ => break,
        }
    }
    Goes::Default
}

fn goes_to(goes: &Goes, distribution: &Distribution) -> bool {
    match goes {
        Goes::Named(name) => name.eq_ignore_ascii_case(&distribution.name),
        Goes::Id(id) => id.eq_ignore_ascii_case(&distribution.id),
        Goes::Default => distribution.default,
        Goes::Nowhere | Goes::Unknown => false,
    }
}

/// The processes other than Openbar's that are in the distribution: its
/// terminals' `wsl.exe`, or an older distribution's own launcher, and an
/// editor's. Of a `wsl.exe` and the one it starts, the first.
pub fn clients(distribution: &str) -> Vec<u32> {
    inside(distribution).0
}

/// Those, and whether another one runs that can't be asked where it is.
#[cfg(windows)]
fn inside(distribution: &str) -> (Vec<u32>, bool) {
    use crate::hosts::process;
    let list = installed();
    let Some(wanted) = list
        .iter()
        .find(|d| d.name.eq_ignore_ascii_case(distribution))
    else {
        return (Vec::new(), false);
    };
    among(
        &process::listed(&["wsl.exe", "wslhost.exe"]),
        wanted,
        goes_of,
        crate::hosts::command_line,
        process::is_running,
    )
}

/// `inside`, over the processes as they were listed: number, parent, name.
#[cfg(any(windows, test))]
fn among(
    all: &[(u32, u32, String)],
    wanted: &Distribution,
    goes_of: impl Fn(u32) -> Goes,
    line_of: impl Fn(u32) -> Vec<String>,
    is_running: impl Fn(u32) -> bool,
) -> (Vec<u32>, bool) {
    let mut unknown = false;
    let opens = |pid: u32| {
        all.iter()
            .any(|(p, _, name)| *p == pid && name.eq_ignore_ascii_case("wsl.exe"))
    };
    let mut found = Vec::new();
    for (pid, parent, _) in all {
        if opens(*parent) {
            continue;
        }
        if opens(*pid) {
            let goes = goes_of(*pid);
            unknown |= goes == Goes::Unknown;
            if goes_to(&goes, wanted) {
                found.push(*pid);
            }
            continue;
        }
        // `ubuntu.exe` opens its distribution without a wsl.exe; the helper
        // WSL gives each session, its child, names the distribution. A helper
        // outlives its session by a moment: the one of a link just let go
        // would read as a tab, and the link would be made again for good.
        let line = line_of(*pid);
        let id = line
            .iter()
            .position(|a| a == "--distro-id")
            .and_then(|at| line.get(at + 1));
        if id.is_some_and(|id| id.eq_ignore_ascii_case(&wanted.id))
            && !found.contains(parent)
            && is_running(*parent)
        {
            found.push(*parent);
        }
    }
    (found, unknown)
}

/// A process's command line is read once: it doesn't change.
#[cfg(windows)]
fn goes_of(pid: u32) -> Goes {
    use std::collections::HashMap;
    static READ: Mutex<Option<HashMap<(u32, u64), Goes>>> = Mutex::new(None);
    let Some(born) = crate::hosts::process::creation_time(pid) else {
        return Goes::Nowhere;
    };
    let mut read = READ.lock().unwrap();
    let read = read.get_or_insert_default();
    if read.len() > 512 {
        read.clear();
    }
    if let Some(goes) = read.get(&(pid, born)) {
        return goes.clone();
    }
    let line = crate::hosts::command_line(pid);
    if line.is_empty() {
        // An elevated terminal's can't be read.
        return Goes::Unknown;
    }
    let found = goes(&line);
    read.insert((pid, born), found.clone());
    found
}

#[cfg(not(windows))]
fn inside(_distribution: &str) -> (Vec<u32>, bool) {
    (Vec::new(), false)
}

fn held(distribution: &str) -> Held {
    match inside(distribution) {
        (found, _) if !found.is_empty() => Held::Yes,
        (_, true) => Held::Unsure,
        _ => Held::No,
    }
}

// MARK: Folders on both sides

/// A Windows drive and where the distribution has it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Mount {
    /// `C:` or a folder below it, without a closing backslash.
    pub drive: String,
    /// `/mnt/c`, or where `wsl.conf` puts it.
    pub path: String,
}

/// The drives in the probe's `D` line: `C:\134 /mnt/c` a line, as
/// `/proc/mounts` writes them.
pub fn mounts(field: &str) -> Vec<Mount> {
    let text = STANDARD
        .decode(field)
        .ok()
        .and_then(|d| String::from_utf8(d).ok())
        .unwrap_or_default();
    let mut list: Vec<Mount> = text
        .lines()
        .filter_map(|line| {
            let (drive, path) = line.split_once(' ')?;
            let drive = unescaped(drive).replace('/', "\\");
            let path = unescaped(path);
            (path.starts_with('/')).then(|| Mount {
                drive: drive.trim_end_matches('\\').to_string(),
                path: if path.len() > 1 {
                    path.trim_end_matches('/').to_string()
                } else {
                    path
                },
            })
        })
        .collect();
    // The deepest first, for a mount inside another.
    list.sort_by_key(|m| std::cmp::Reverse(m.path.len()));
    list
}

/// `/proc/mounts` writes a space, a tab, a line break and a backslash as
/// `\040` and the like.
fn unescaped(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut at = 0;
    while at < bytes.len() {
        let code = bytes
            .get(at + 1..at + 4)
            .filter(|d| bytes[at] == b'\\' && d.iter().all(|b| (b'0'..=b'7').contains(b)))
            .and_then(|d| u8::from_str_radix(std::str::from_utf8(d).ok()?, 8).ok());
        out.push(code.unwrap_or(bytes[at]));
        at += if code.is_some() { 4 } else { 1 };
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// What follows `root` in `path`, when it is that folder or one inside.
fn below<'a>(path: &'a str, root: &str) -> Option<&'a str> {
    if root == "/" {
        return path.starts_with('/').then_some(path);
    }
    let rest = path.strip_prefix(root)?;
    (rest.is_empty() || rest.starts_with('/')).then_some(rest)
}

/// The Windows folder a path in the distribution is, when it is on one of
/// the Windows drives.
pub fn windows_path(path: &str, mounts: &[Mount]) -> Option<String> {
    let mount = mounts.iter().find(|m| below(path, &m.path).is_some())?;
    let rest = below(path, &mount.path)?.replace('/', "\\");
    Some(if rest.is_empty() {
        format!("{}\\", mount.drive)
    } else {
        format!("{}{rest}", mount.drive)
    })
}

/// Where each link's distribution has the Windows drives, as its last
/// connection found them.
static DRIVES: Mutex<BTreeMap<String, Vec<Mount>>> = Mutex::new(BTreeMap::new());

pub fn note_drives(alias: &str, mounts: &[Mount]) {
    DRIVES
        .lock()
        .unwrap()
        .insert(alias.to_string(), mounts.to_vec());
}

/// The Windows folder a session's `cwd` is, for one in a WSL distribution
/// working on a Windows drive: the same project as from Windows.
pub fn windows_folder(remote: Option<&str>, cwd: &str) -> Option<String> {
    let alias = remote.filter(|a| is_wsl(a))?;
    windows_path(cwd, DRIVES.lock().unwrap().get(alias)?)
}

/// What the distributions looked into call a Windows folder.
pub fn names_inside(path: &str) -> Vec<String> {
    let drives = DRIVES.lock().unwrap();
    let mut names: Vec<String> = drives
        .values()
        .filter_map(|mounts| linux_path(path.trim_end_matches(['/', '\\']), mounts, ""))
        .collect();
    names.sort();
    names.dedup();
    names
}

/// Where the distribution sees a Windows path; None when it has no way to it.
pub fn linux_path(path: &str, mounts: &[Mount], distribution: &str) -> Option<String> {
    let flat = path.replace('\\', "/");
    // Its own files, as Windows shows them.
    for share in ["//wsl.localhost/", "//wsl$/"] {
        if flat.len() > share.len()
            && flat.is_char_boundary(share.len())
            && flat[..share.len()].eq_ignore_ascii_case(share)
        {
            let (name, rest) = flat[share.len()..]
                .split_once('/')
                .unwrap_or((&flat[share.len()..], ""));
            return name
                .eq_ignore_ascii_case(distribution)
                .then(|| format!("/{rest}"));
        }
    }
    mounts
        .iter()
        .filter_map(|m| {
            let drive = m.drive.replace('\\', "/");
            let head = flat.get(..drive.len())?;
            let rest = flat.get(drive.len()..)?;
            (head.eq_ignore_ascii_case(&drive) && (rest.is_empty() || rest.starts_with('/'))).then(
                || {
                    (
                        drive.len(),
                        format!("{}{rest}", m.path.trim_end_matches('/')),
                    )
                },
            )
        })
        .max_by_key(|(depth, _)| *depth)
        .map(|(_, path)| path)
}

/// What the person calls the editor the agent script names.
pub fn editor_name(editor: &str) -> Option<&'static str> {
    Some(match editor {
        "vscode" => "VS Code",
        "vscode-insiders" => "VS Code Insiders",
        "cursor" => "Cursor",
        "windsurf" => "Windsurf",
        "antigravity" => "Antigravity",
        "vscodium" => "VSCodium",
        _ => return None,
    })
}

/// The editor window on WSL a session's terminal is in, opened at its folder:
/// `vscode://vscode-remote/wsl+Ubuntu/home/me/app` brings an open one forward.
pub fn editor_url(editor: &str, distribution: &str, folder: &str) -> Option<String> {
    editor_name(editor).filter(|_| folder.starts_with('/'))?;
    let encoded = |text: &str| -> String {
        text.bytes()
            .map(|b| {
                if b.is_ascii_alphanumeric() || b"/-._~".contains(&b) {
                    (b as char).to_string()
                } else {
                    format!("%{b:02X}")
                }
            })
            .collect()
    };
    Some(format!(
        "{editor}://vscode-remote/wsl+{}{}",
        encoded(distribution),
        encoded(folder)
    ))
}

// MARK: Hooks

/// A distribution's hooks carry their own marker: `~/.claude` can be shared
/// with a container, whose hooks are its own.
pub fn marker(app: &str) -> String {
    format!("{ANY_MARKER}{app}")
}

pub const ANY_MARKER: &str = "# openbar-wsl-hook ";

// MARK: The tab

/// Finds the one process among `candidates` whose console bears the mark
/// `name` gives the session's terminal. Claude Code names its terminal
/// itself and may take the mark off at once, so it is given again and again.
/// `titles` reads each console's window and title: two processes in one
/// console are one tab. Else why the terminal couldn't be
/// named, or None when it was and no console shows it.
pub fn marked<E>(
    candidates: &[u32],
    mark: &str,
    name: &dyn Fn() -> Result<(), E>,
    titles: &dyn Fn(&[u32]) -> Vec<Option<crate::hosts::Console>>,
    patience: Duration,
) -> Result<u32, Option<E>> {
    let until = Instant::now() + patience;
    loop {
        // Asked even with no console to look at: it may say where else it is.
        name().map_err(Some)?;
        if candidates.is_empty() {
            break;
        }
        for _ in 0..3 {
            let read = titles(candidates);
            let mut bearing = candidates
                .iter()
                .zip(&read)
                .filter_map(|(pid, read)| Some((pid, read.as_ref()?)))
                .filter(|(_, (_, title))| title == mark);
            if let Some((pid, (window, _))) = bearing.next()
                && bearing.all(|(_, (other, _))| *window != 0 && other == window)
            {
                return Ok(*pid);
            }
        }
        if Instant::now() > until {
            break;
        }
    }
    Err(None)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn target(name: &str, user: Option<&str>) -> Target {
        Target {
            name: name.into(),
            user: user.map(str::to_string),
        }
    }

    fn utf16(text: &str) -> Vec<u8> {
        text.encode_utf16().flat_map(u16::to_le_bytes).collect()
    }

    fn line(text: &str) -> Vec<String> {
        text.split(' ').map(str::to_string).collect()
    }

    #[test]
    fn keys_name_a_distribution_and_its_user() {
        let plain = target("Ubuntu-24.04", None);
        assert_eq!(plain.alias(), "wsl::Ubuntu-24.04");
        assert_eq!(plain.title(), "Ubuntu-24.04");
        let other = target("My Box: old", Some("ada"));
        assert_eq!(other.alias(), "wsl:ada:My Box: old");
        assert_eq!(other.title(), "My Box: old (ada)");
        assert_eq!(distribution_of(&other.alias()), "My Box: old");
        assert!(is_wsl(&plain.alias()) && !is_wsl("container:name:wsl") && !is_wsl("wsl"));
        for bad in [
            target("", None),
            target("-d", None),
            target("a\nb", None),
            target("Ubuntu", Some("")),
            target("Ubuntu", Some("-e")),
            target("Ubuntu", Some("a b")),
            target("Ubuntu", Some("a:b")),
        ] {
            assert!(!bad.is_valid(), "{bad:?}");
        }
        assert!(target("Żółw 中", Some("ada")).is_valid());
    }

    #[test]
    fn prefs_list_distributions_only_with_the_switch_on() {
        let list = json!([{"name": "Ubuntu"}, {"name": "Ubuntu", "user": "root"}, {"name": "Ubuntu", "setUp": true}, {"name": "-x"}, 3]);
        let off = json!({"sessions": {"wslDistributions": list}});
        assert!(targets_from_prefs(&off).is_empty());
        assert_eq!(all_targets(&off).len(), 2);
        let on = json!({"sessions": {"wslEnabled": true, "wslDistributions": list}});
        let aliases: Vec<String> = targets_from_prefs(&on).iter().map(Target::alias).collect();
        assert_eq!(aliases, ["wsl::Ubuntu", "wsl:root:Ubuntu"]);
    }

    #[test]
    fn the_running_list_in_either_encoding_and_any_language() {
        assert_eq!(names(b"Ubuntu-24.04\r\n"), ["Ubuntu-24.04"]);
        assert_eq!(names(&utf16("Ubuntu-24.04\r\n")), ["Ubuntu-24.04"]);
        assert_eq!(
            names(&utf16("\u{feff}Ubuntu\r\nDebian GNU\r\nŻółw 中\r\n")),
            ["Ubuntu", "Debian GNU", "Żółw 中"]
        );
        // Letters with no zero byte of their own: the line's end has them.
        assert_eq!(names(&utf16("中文\r\n")), ["中文"]);
        assert_eq!(names("中文\r\n".as_bytes()), ["中文"]);
        assert!(names(b"").is_empty() && names(&utf16("\r\n")).is_empty());
        assert!(!is_listed("docker-desktop") && !is_listed("docker-desktop-data"));
        assert!(is_listed("Ubuntu") && !is_listed(""));
    }

    #[test]
    fn a_command_line_says_where_it_goes() {
        let named = |n: &str| Goes::Named(n.into());
        assert_eq!(
            goes(&line("wsl.exe -d Ubuntu-24.04")),
            named("Ubuntu-24.04")
        );
        assert_eq!(
            goes(&line(r"wsl.exe --cd D:\a -d Ubuntu --exec python3 x")),
            named("Ubuntu")
        );
        assert_eq!(
            goes(&line("wsl.exe -u root --distribution Debian")),
            named("Debian")
        );
        assert_eq!(
            goes(&line("wsl.exe --distribution-id {63be} --cd ~")),
            Goes::Id("{63be}".into())
        );
        for bare in [
            "wsl.exe",
            "wsl.exe ~",
            "wsl.exe htop -d 5",
            "wsl.exe -e ls",
            "wsl.exe -- ls -d x",
        ] {
            assert_eq!(goes(&line(bare)), Goes::Default, "{bare}");
        }
        for asks in [
            "wsl.exe --list --running",
            "wsl.exe --shutdown",
            "wsl.exe -l -v",
            "wsl.exe -d",
        ] {
            assert_eq!(goes(&line(asks)), Goes::Nowhere, "{asks}");
        }
        // Openbar's own links never hold a distribution for themselves.
        let mut own = vec!["wsl.exe".to_string()];
        own.extend(exec_args(&target("Ubuntu", None)));
        assert_eq!(goes(&own), Goes::Nowhere);

        let ubuntu = Distribution {
            name: "Ubuntu".into(),
            version: 2,
            default: true,
            id: "{63BE}".into(),
        };
        assert!(goes_to(&named("ubuntu"), &ubuntu) && goes_to(&Goes::Default, &ubuntu));
        assert!(goes_to(&Goes::Id("{63be}".into()), &ubuntu));
        assert!(!goes_to(&named("Debian"), &ubuntu) && !goes_to(&Goes::Nowhere, &ubuntu));
    }

    #[test]
    fn a_helper_counts_only_while_what_started_it_runs() {
        let ubuntu = Distribution {
            name: "Ubuntu".into(),
            version: 2,
            default: true,
            id: "{63BE}".into(),
        };
        let all = |list: &[(u32, u32, &str)]| -> Vec<(u32, u32, String)> {
            list.iter()
                .map(|(p, of, n)| (*p, *of, n.to_string()))
                .collect()
        };
        let look = |list: &[(u32, u32, &str)], running: &[u32]| {
            among(
                &all(list),
                &ubuntu,
                |pid| match pid {
                    10 => Goes::Named("Ubuntu".into()),
                    20 => Goes::Unknown,
                    _ => Goes::Nowhere,
                },
                |_| {
                    ["wslhost.exe", "--distro-id", "{63be}"]
                        .map(String::from)
                        .to_vec()
                },
                |pid| running.contains(&pid),
            )
        };
        // A tab: wsl.exe, the one it starts, and that one's helper.
        let tab = [
            (10, 1, "wsl.exe"),
            (11, 10, "WSL.exe"),
            (12, 11, "wslhost.exe"),
        ];
        assert_eq!(look(&tab, &[1, 10, 11]), (vec![10], false));
        // ubuntu.exe, which has no wsl.exe.
        assert_eq!(look(&[(31, 30, "wslhost.exe")], &[30]), (vec![30], false));
        // What a link that has just ended leaves for a moment.
        assert_eq!(look(&[(42, 41, "wslhost.exe")], &[]), (vec![], false));
        // An elevated terminal's.
        assert_eq!(look(&[(20, 1, "wsl.exe")], &[1, 20]), (vec![], true));
    }

    #[test]
    fn arguments_keep_names_whole() {
        assert_eq!(
            exec_args(&target("My Box", None)),
            ["-d", "My Box", "--exec", "sh", "-c", LOADER]
        );
        assert_eq!(
            attach_args(
                &target("Ubuntu", Some("ada")),
                "/tmp/tmux-1000/default",
                "%0"
            ),
            [
                "-d",
                "Ubuntu",
                "-u",
                "ada",
                "--exec",
                "tmux",
                "-u",
                "-S",
                "/tmp/tmux-1000/default",
                "attach-session",
                "-t",
                "%0"
            ]
        );
    }

    #[test]
    fn folders_on_both_sides() {
        // As WSL 2 and WSL 1 write them, and with wsl.conf's own root.
        let usual = mounts(&STANDARD.encode("C:\\134 /mnt/c\nD:\\134 /mnt/d\n"));
        assert_eq!(
            windows_path("/mnt/c/code/app", &usual).as_deref(),
            Some(r"C:\code\app")
        );
        assert_eq!(windows_path("/mnt/d", &usual).as_deref(), Some(r"D:\"));
        assert_eq!(windows_path("/mnt/cd/x", &usual), None);
        assert_eq!(windows_path("/home/me/app", &usual), None);
        assert_eq!(
            linux_path(r"C:\code\app", &usual, "Ubuntu").as_deref(),
            Some("/mnt/c/code/app")
        );
        assert_eq!(
            linux_path(r"c:\Zażółć gęślą\x.png", &usual, "Ubuntu").as_deref(),
            Some("/mnt/c/Zażółć gęślą/x.png")
        );
        assert_eq!(linux_path(r"E:\x", &usual, "Ubuntu"), None);
        assert_eq!(linux_path(r"\\server\share\x", &usual, "Ubuntu"), None);
        let moved = mounts(&STANDARD.encode("C:\\134 /c\nC:\\134My\\040Files /work\n"));
        assert_eq!(windows_path("/c/code", &moved).as_deref(), Some(r"C:\code"));
        assert_eq!(
            windows_path("/work/a", &moved).as_deref(),
            Some(r"C:\My Files\a")
        );
        assert_eq!(
            linux_path(r"C:\My Files\a", &moved, "Ubuntu").as_deref(),
            Some("/work/a")
        );
        let root = mounts(&STANDARD.encode("C:\\134 /\n"));
        assert_eq!(windows_path("/code", &root).as_deref(), Some(r"C:\code"));
        assert_eq!(
            linux_path(r"C:\code", &root, "Ubuntu").as_deref(),
            Some("/code")
        );
        // Its own files, as Windows shows them; another distribution's aren't.
        for share in [
            r"\\wsl.localhost\Ubuntu\home\me\app",
            r"\\wsl$\ubuntu\home\me\app",
        ] {
            assert_eq!(
                linux_path(share, &[], "Ubuntu").as_deref(),
                Some("/home/me/app")
            );
            assert_eq!(linux_path(share, &[], "Debian"), None);
        }
        assert!(mounts("").is_empty() && mounts("!").is_empty());
    }

    #[test]
    fn an_editors_window() {
        assert_eq!(
            editor_url("vscode", "Ubuntu-24.04", "/home/me/a b").as_deref(),
            Some("vscode://vscode-remote/wsl+Ubuntu-24.04/home/me/a%20b")
        );
        assert!(editor_url("cursor", "Ubuntu", "/x").is_some());
        assert_eq!(editor_url("-", "Ubuntu", "/x"), None);
        assert_eq!(editor_url("calc", "Ubuntu", "/x"), None);
        assert_eq!(editor_url("vscode", "Ubuntu", ""), None);
    }

    #[test]
    fn the_marked_tab_is_the_only_one_bearing_it() {
        let wait = Duration::from_millis(30);
        let one = |pids: &[u32]| {
            pids.iter()
                .map(|p| Some((9, if *p == 7 { "mark" } else { "claude" }.to_string())))
                .collect()
        };
        let named = || Ok::<(), &str>(());
        let none = Err(None);
        assert_eq!(marked(&[5, 7], "mark", &named, &one, wait), Ok(7));
        assert_eq!(marked(&[5, 6], "mark", &named, &one, wait), none);
        assert_eq!(marked(&[], "mark", &named, &one, wait), none);
        let gone = || Err("detached");
        assert_eq!(
            marked(&[7], "mark", &gone, &one, wait),
            Err(Some("detached"))
        );
        assert_eq!(
            marked(&[], "mark", &gone, &one, wait),
            Err(Some("detached"))
        );
        // Two consoles with one mark tell nothing apart.
        let read = |window: fn(u32) -> isize| {
            move |pids: &[u32]| -> Vec<Option<crate::hosts::Console>> {
                let marked = |pid: &u32| Some((window(*pid), "mark".to_string()));
                pids.iter().map(marked).collect()
            }
        };
        let (two, one_tab, unknown) = (read(|pid| pid as isize), read(|_| 9), read(|_| 0));
        assert_eq!(marked(&[5, 7], "mark", &named, &two, wait), none);
        assert_eq!(marked(&[5, 7], "mark", &named, &unknown, wait), none);
        // Two processes in one console are one tab.
        assert_eq!(marked(&[5, 7], "mark", &named, &one_tab, wait), Ok(5));
        // The first mark was written over; the next one holds.
        let round = std::cell::Cell::new(0);
        let late = |pids: &[u32]| {
            round.set(round.get() + 1);
            pids.iter()
                .map(|_| (round.get() > 4).then(|| (9, "mark".to_string())))
                .collect()
        };
        let long = Duration::from_secs(5);
        assert_eq!(marked(&[7], "mark", &named, &late, long), Ok(7));
    }
}
