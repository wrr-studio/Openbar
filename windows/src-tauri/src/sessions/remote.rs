// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Remote hosts over SSH (issue #189; RemoteHosts.swift and
//! RemoteHostLink.swift on the Mac, docs/remote-hosts.md). Per host the
//! island runs the system `ssh` (Windows' own OpenSSH client) with the
//! person's config and keys: a short probe, then one `ssh` that forwards the
//! host's hook socket to the island and runs `Resources/remote-agent.sh`,
//! answering requests on its standard input and output.
//!
//! On Windows the island's hooks arrive on a named pipe, which `-R` cannot
//! reach, so the host's socket is forwarded to a loopback TCP port instead,
//! and the port only takes connections whose owner is one of these `ssh`
//! processes.

use std::collections::{HashMap, VecDeque};
use std::io::{BufRead, BufReader, Read, Write};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde::Serialize;
use serde_json::{Value, json};

use super::containers;
use super::models::{HostKind, SessionRecord};
use super::registry;
use super::wsl;
use crate::hooks::installer;

/// The script every host runs, shared with the Mac.
pub const SCRIPT: &str = include_str!("../../../../Resources/remote-agent.sh");

/// What the host's login shell is given: one `sh` in single quotes, which
/// fish, zsh, bash and sh all read the same way.
pub const LOADER: &str = r#"exec sh -c 'IFS= read -r s; eval "$(printf %s "$s" | base64 -d)"'"#;

// MARK: Hosts

/// An alias `ssh` takes as a destination and never as an option.
pub fn is_valid_alias(alias: &str) -> bool {
    !alias.is_empty()
        && alias.len() <= 255
        && !alias.starts_with('-')
        && alias
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || "._-@:[]%".contains(c))
}

/// The hosts from the prefs (`/sessions/remoteHosts`), once each.
pub fn hosts_from_prefs(value: &Value) -> Vec<String> {
    let enabled = value
        .pointer("/sessions/remoteHostsEnabled")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if !enabled {
        return Vec::new();
    }
    let mut seen = Vec::new();
    for host in value
        .pointer("/sessions/remoteHosts")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
    {
        if let Some(alias) = host.as_str()
            && is_valid_alias(alias)
            && !seen.iter().any(|s| s == alias)
        {
            seen.push(alias.to_string());
        }
    }
    seen
}

pub fn socket_name(app: &str) -> String {
    app.chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '.' || *c == '-')
        .collect::<String>()
        + ".sock"
}

/// Tries again sooner first, then every half minute.
pub fn backoff(attempt: u32) -> Duration {
    Duration::from_secs(2u64.pow(attempt.clamp(1, 5)).min(30))
}

fn options() -> Vec<String> {
    [
        "-T",
        "-o",
        "BatchMode=yes",
        "-o",
        "ConnectTimeout=10",
        "-o",
        "ServerAliveInterval=10",
        "-o",
        "ServerAliveCountMax=3",
        "-o",
        "LogLevel=ERROR",
    ]
    .map(String::from)
    .to_vec()
}

pub fn one_shot_args(alias: &str) -> Vec<String> {
    let mut args = options();
    args.extend(["-o", "ClearAllForwardings=yes", "--", alias, LOADER].map(String::from));
    args
}

/// The connection that stays: the host's socket forwarded to `target`
/// (a loopback port on Windows, the island's socket elsewhere).
pub fn link_args(alias: &str, remote_socket: &str, target: &str) -> Vec<String> {
    let mut args = options();
    args.extend(
        [
            "-o",
            "ExitOnForwardFailure=yes",
            "-o",
            "ControlMaster=no",
            "-o",
            "ControlPath=none",
            "-R",
            &format!("{remote_socket}:{target}"),
            "--",
            alias,
            LOADER,
        ]
        .map(String::from),
    );
    args
}

pub fn preamble(mode: &str) -> String {
    // A checkout on Windows can give the file CR LF, which no `sh` reads.
    format!("{}\n{mode}\n", STANDARD.encode(SCRIPT.replace('\r', "")))
}

/// The last line ssh printed, for Settings.
pub fn reason(stderr: &str, status: Option<i32>) -> String {
    stderr
        .lines()
        .map(str::trim)
        .rfind(|l| !l.is_empty())
        .map(|l| l.chars().take(160).collect())
        .unwrap_or_else(|| match status {
            // Windows' ssh says nothing when the host refuses the connection.
            Some(code) => format!("The host can’t be reached (ssh exited with {code})"),
            None => "The connection ended".into(),
        })
}

// MARK: Answers

fn decode(field: &str) -> Option<String> {
    if field == "-" {
        return None;
    }
    STANDARD
        .decode(field)
        .ok()
        .and_then(|d| String::from_utf8(d).ok())
}

pub fn encode(text: &str) -> String {
    STANDARD.encode(text)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Client {
    Nc(String),
    Socat(String),
    Python3(String),
    /// A container's hooks go through its relay (issue #330).
    Relay,
    /// So do a WSL distribution's, under a marker of their own (issue #657).
    WslRelay,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HostInfo {
    pub home: String,
    pub system: String,
    pub client: Option<Client>,
    pub tmux: bool,
    pub claude: bool,
    pub hooks_installed: bool,
    /// Where Codex's app-server socket is on the host, there or not yet.
    pub codex_socket: Option<String>,
    /// The container this is, as the link found it (issue #330).
    pub container: Option<containers::Info>,
    /// Where a WSL distribution has the Windows drives (issue #657).
    pub mounts: Vec<wsl::Mount>,
}

pub fn probe(lines: &[String]) -> Option<HostInfo> {
    let mut info = HostInfo::default();
    for line in lines {
        let words: Vec<&str> = line.split(' ').collect();
        match words.as_slice() {
            ["H", home] => info.home = decode(home).unwrap_or_default(),
            ["U", rest @ ..] => info.system = rest.join(" "),
            ["C", kind, path] => {
                let Some(path) = decode(path).filter(|p| p.starts_with('/')) else {
                    continue;
                };
                info.client = match *kind {
                    "nc" => Some(Client::Nc(path)),
                    "socat" => Some(Client::Socat(path)),
                    "python3" => Some(Client::Python3(path)),
                    _ => None,
                };
            }
            ["X", path] => info.codex_socket = decode(path).filter(|p| p.starts_with('/')),
            ["D", drives] => info.mounts = wsl::mounts(drives),
            ["M", yes] => info.tmux = *yes == "yes",
            ["A", yes] => info.claude = *yes == "yes",
            ["I", yes] => info.hooks_installed = *yes == "yes",
            ["E", ..] => return None,
            _ => {}
        }
    }
    info.home.starts_with('/').then_some(info)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Chunk {
    pub path: String,
    pub offset: u64,
    pub bytes: Vec<u8>,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Snapshot {
    /// The host's clock when it looked, in seconds.
    pub host_time: Option<f64>,
    /// What to add to the host's times to put them on this PC's clock.
    pub clock_offset: f64,
    pub records: Vec<SessionRecord>,
    /// Session id to its transcript on the host.
    pub transcripts: HashMap<String, String>,
    pub chunks: Vec<Chunk>,
    pub gone: Vec<String>,
    /// Codex's app-server socket is on the host: its daemon runs.
    pub codex_live: bool,
    /// The tmux socket and pane each session runs in, by session id.
    pub panes: HashMap<String, (String, String)>,
    /// In a WSL distribution (issue #657): the terminal each session has,
    /// by session id, tmux's own for one inside tmux.
    pub places: HashMap<String, Place>,
    /// An agent runs in a terminal there, listed or not.
    pub busy: bool,
    /// The other users Claude Code or Codex runs as there.
    pub users: Vec<String>,
}

/// Where a session in a WSL distribution is shown.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Place {
    /// `/dev/pts/3`; None for one with no terminal.
    pub tty: Option<String>,
    /// The editor whose server the terminal belongs to.
    pub editor: Option<String>,
}

/// What a host's sessions say they run on: a container's or a
/// distribution's own name, or the SSH alias.
pub fn host_title(alias: &str) -> String {
    if containers::is_container(alias) {
        containers::title_of(alias)
    } else if wsl::is_wsl(alias) {
        wsl::title_of(alias)
    } else {
        alias.to_string()
    }
}

/// A record from the host, which checked its process itself: Linux and
/// macOS hosts count.
pub fn record(data: &[u8], alias: &str, tmux: bool) -> Option<SessionRecord> {
    let mut value: Value = serde_json::from_slice(data).ok()?;
    let object = value.as_object_mut()?;
    if let Some(domain) = object.get("pidDomain").and_then(Value::as_str)
        && !(domain.starts_with("linux") || domain.starts_with("darwin"))
    {
        return None;
    }
    object.remove("pidDomain");
    // The host's own background jobs are not this PC's to stop or attach.
    object.remove("kind");
    let bytes = serde_json::to_vec(&value).ok()?;
    let mut record = registry::record(&bytes, &[])?;
    record.job = None;
    record.host = HostKind::Remote;
    record.accepts_replies = tmux;
    record.host_name = Some(if containers::is_container(alias) || wsl::is_wsl(alias) {
        let title = host_title(alias);
        if tmux {
            format!("tmux in {title}")
        } else {
            title
        }
    } else if tmux {
        format!("tmux on {alias}")
    } else {
        alias.to_string()
    });
    record.remote = Some(alias.to_string());
    Some(record)
}

pub fn snapshot(lines: &[String], alias: &str) -> Snapshot {
    let mut out = Snapshot::default();
    for line in lines {
        let words: Vec<&str> = line.split(' ').collect();
        match words.as_slice() {
            ["R", pid, json, _home, socket, pane, tty] => {
                let Ok(pid) = pid.parse::<i32>() else {
                    continue;
                };
                let Ok(data) = STANDARD.decode(json) else {
                    continue;
                };
                let tmux =
                    decode(socket).is_some() && decode(tty).is_some() && pane.starts_with('%');
                if let Some(record) = record(&data, alias, tmux).filter(|r| r.pid == pid) {
                    if tmux && let Some(socket) = decode(socket) {
                        out.panes
                            .insert(record.session_id.clone(), (socket, pane.to_string()));
                    }
                    out.records.push(record);
                }
            }
            ["P", session, tty, editor] => {
                let place = Place {
                    tty: decode(tty).filter(|t| !t.is_empty()),
                    editor: (*editor != "-").then(|| editor.to_string()),
                };
                // A tab of a terminal on Windows takes replies without tmux;
                // an editor's own terminal doesn't yet, and is named for it.
                if let Some(record) = out.records.last_mut()
                    && record.session_id == *session
                {
                    match place.editor.as_deref().and_then(wsl::editor_name) {
                        Some(name) => record.host_name = Some(name.into()),
                        None => record.accepts_replies |= place.tty.is_some(),
                    }
                }
                out.places.insert(session.to_string(), place);
            }
            ["L", yes] => out.busy = *yes == "yes",
            ["O", user] => out.users.extend(decode(user).filter(|u| !u.is_empty())),
            ["J", session, path] => {
                if let Some(path) = decode(path) {
                    out.transcripts.insert(session.to_string(), path);
                }
            }
            ["T", path, offset, rest @ ..] => {
                let (Some(path), Ok(offset)) = (decode(path), offset.parse::<u64>()) else {
                    continue;
                };
                let bytes = rest
                    .first()
                    .and_then(|b| STANDARD.decode(b).ok())
                    .unwrap_or_default();
                out.chunks.push(Chunk {
                    path,
                    offset,
                    bytes,
                });
            }
            ["G", path] => {
                if let Some(path) = decode(path) {
                    out.gone.push(path);
                }
            }
            ["N", millis] => out.host_time = millis.parse::<f64>().ok().map(|m| m / 1000.0),
            ["X", yes] => out.codex_live = *yes == "yes",
            _ => {}
        }
    }
    out
}

// MARK: Clocks

/// A host's clock is rarely this PC's: an hour off in a VM set to another
/// zone, or seconds off without time sync. The registry's times decide
/// whether a permission is still open against the hook's time here, so
/// every time from the host is put on this PC's clock first. The offset is
/// read against the middle of the request; under a tenth of a second it is
/// the request's own time.
pub fn clock_offset(sent: f64, received: f64, host: Option<f64>) -> f64 {
    let Some(host) = host else { return 0.0 };
    let offset = (sent + received) / 2.0 - host;
    if offset.abs() < 0.1 { 0.0 } else { offset }
}

pub fn shifted(mut snapshot: Snapshot, offset: f64) -> Snapshot {
    snapshot.clock_offset = offset;
    if offset != 0.0 {
        for record in &mut snapshot.records {
            record.status_updated = record.status_updated.map(|t| t + offset);
            record.started = record.started.map(|t| t + offset);
        }
    }
    snapshot
}

/// A transcript line with its `timestamp` on this PC's clock; lines without
/// one, and small offsets, pass unchanged.
pub fn shift_line(line: &[u8], offset: f64) -> Vec<u8> {
    if offset.abs() < 1.0 {
        return line.to_vec();
    }
    let Ok(mut json) = serde_json::from_slice::<Value>(line) else {
        return line.to_vec();
    };
    let Some(at) = super::transcript::timestamp(json.get("timestamp")) else {
        return line.to_vec();
    };
    let moved = at + offset;
    let Some(date) = chrono::DateTime::from_timestamp_millis((moved * 1000.0).round() as i64)
    else {
        return line.to_vec();
    };
    json["timestamp"] = json!(date.format("%Y-%m-%dT%H:%M:%S%.3fZ").to_string());
    let mut out = serde_json::to_vec(&json).unwrap_or_else(|_| line.to_vec());
    out.push(b'\n');
    out
}

/// None when the agent did it; otherwise "waiting" or "unreachable".
pub fn outcome(lines: Option<&[String]>) -> Option<&'static str> {
    match lines {
        Some(lines) if lines.iter().any(|l| l == "O") => None,
        Some(lines) if lines.iter().any(|l| l == "F waiting") => Some("waiting"),
        Some(lines) if lines.iter().any(|l| l == "F taken") => Some("tabTaken"),
        _ => Some("unreachable"),
    }
}

/// Reads a remote transcript in the pieces the agent sends.
#[derive(Default)]
pub struct Tail {
    pub offset: u64,
    partial: Vec<u8>,
}

impl Tail {
    /// Whole lines, and whether the reading started over.
    pub fn take(&mut self, chunk: &Chunk) -> (Vec<Vec<u8>>, bool) {
        let mut restarted = false;
        if chunk.offset != self.offset {
            restarted = true;
            self.partial.clear();
            self.offset = chunk.offset;
        }
        self.offset += chunk.bytes.len() as u64;
        self.partial.extend_from_slice(&chunk.bytes);
        let mut lines = Vec::new();
        while let Some(end) = self.partial.iter().position(|&b| b == b'\n') {
            let line: Vec<u8> = self.partial.drain(..=end).collect();
            if line.len() > 1 {
                lines.push(line);
            }
        }
        if self.partial.len() > 8 << 20 {
            self.partial.clear();
        }
        (lines, restarted)
    }
}

// MARK: Hooks on the host

pub fn marker(app: &str) -> String {
    format!("# openbar-remote-hook {app}")
}

fn quoted(text: &str) -> String {
    format!("'{}'", text.replace('\'', "'\\''"))
}

pub fn hook_command(client: &Client, socket: &str, app: &str) -> String {
    let run = match client {
        Client::Nc(path) => format!("{} -U {}", quoted(path), quoted(socket)),
        Client::Socat(path) => format!(
            "{} - {}",
            quoted(path),
            quoted(&format!("UNIX-CONNECT:{socket}"))
        ),
        Client::Python3(path) => {
            let code = "import socket,sys;s=socket.socket(socket.AF_UNIX);s.connect(sys.argv[1]);\
                        s.sendall(sys.stdin.buffer.read());s.shutdown(socket.SHUT_WR);\
                        [sys.stdout.buffer.write(c) for c in iter(lambda:s.recv(65536),b\"\")]";
            format!("{} -c {} {}", quoted(path), quoted(code), quoted(socket))
        }
        Client::Relay => {
            // `socket` is <home>/.openbar/<name>; the relay's hook is beside it.
            let home = socket.rsplitn(3, '/').nth(2).unwrap_or("");
            return containers::hook_command(home, app);
        }
        Client::WslRelay => {
            let home = socket.rsplitn(3, '/').nth(2).unwrap_or("");
            return format!(
                "sh {} 2>/dev/null; exit 0 {}",
                quoted(&containers::hook_path(home, app)),
                wsl::marker(app)
            );
        }
    };
    format!("{run} 2>/dev/null; exit 0 {}", marker(app))
}

pub fn parse_settings(data: Option<&[u8]>) -> Result<Value, installer::Failure> {
    match data {
        None => Ok(json!({})),
        Some(data) => installer::parse(data),
    }
}

pub fn serialize(settings: &Value) -> Vec<u8> {
    let mut data = serde_json::to_vec_pretty(&installer::sorted(settings)).unwrap_or_default();
    data.push(b'\n');
    data
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Backup {
    File(Vec<u8>),
    None,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Removal {
    /// Only the hooks changed since setup: the kept copy goes back as it was.
    Restore,
    /// Something else changed too: the hooks come out and the rest stays.
    /// The copy stays (`true`) while another Openbar's hooks are still there,
    /// so the last one taken out can still put the file back as it was.
    Write(Vec<u8>, bool),
}

/// Any Openbar's remote hooks, this build's or another's.
const ANY_MARKER: &str = "# openbar-remote-hook ";

pub fn removal(
    current: Option<&[u8]>,
    backup: Option<&Backup>,
    app: &str,
) -> Result<Removal, installer::Failure> {
    removal_marked(current, backup, &marker(app))
}

/// The hooks carrying `marker` out: an SSH host's, a container's or a
/// distribution's.
pub fn removal_marked(
    current: Option<&[u8]>,
    backup: Option<&Backup>,
    marker: &str,
) -> Result<Removal, installer::Failure> {
    let without = installer::removing_marked(&parse_settings(current)?, marker);
    if let Some(backup) = backup {
        let before = match backup {
            Backup::None => Some(json!({})),
            Backup::File(data) => installer::parse(data).ok(),
        };
        if before.as_ref() == Some(&without) {
            return Ok(Removal::Restore);
        }
    }
    // Another Openbar's hooks, over SSH, in a container or in WSL, keep the copy.
    let keep = [ANY_MARKER, containers::ANY_MARKER, wsl::ANY_MARKER]
        .iter()
        .any(|marker| installer::has_any_marked(&without, marker));
    Ok(Removal::Write(serialize(&without), keep))
}

// MARK: ssh

/// Lines read so far, and whether standard output has ended.
type Lines = Arc<(Mutex<(VecDeque<String>, bool)>, Condvar)>;

/// A running `ssh`, fed lines on standard input and read line by line.
pub struct Ssh {
    child: Mutex<Child>,
    stdin: Mutex<Option<ChildStdin>>,
    lines: Lines,
    stderr: Arc<Mutex<String>>,
    /// What came instead of an answer: `wsl.exe` prints its errors here.
    unanswered: Mutex<Vec<String>>,
    pub pid: u32,
}

impl Ssh {
    pub fn spawn(args: &[String]) -> Option<Ssh> {
        let mut command = crate::programs::command(ssh_binary());
        command.args(args);
        Ssh::spawn_command(command)
    }

    /// Any program that runs the loader: `docker exec` for a container.
    pub fn spawn_command(mut command: Command) -> Option<Ssh> {
        command
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .env("SSH_ASKPASS_REQUIRE", "never");
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            // CREATE_NO_WINDOW: no console flashes for a background connection.
            command.creation_flags(0x0800_0000);
        }
        let mut child = command.spawn().ok()?;
        let stdout = child.stdout.take()?;
        let stderr = child.stderr.take()?;
        let lines: Lines = Arc::new((Mutex::new((VecDeque::new(), false)), Condvar::new()));
        let feed = lines.clone();
        thread::Builder::new()
            .name("remote-ssh-out".into())
            .spawn(move || {
                let mut reader = BufReader::new(stdout);
                let mut line = Vec::new();
                loop {
                    line.clear();
                    match reader.read_until(b'\n', &mut line) {
                        Ok(0) | Err(_) => break,
                        Ok(_) => {
                            while line.last().is_some_and(|b| *b == b'\n' || *b == b'\r') {
                                line.pop();
                            }
                            let (lock, ready) = &*feed;
                            lock.lock()
                                .unwrap()
                                .0
                                .push_back(String::from_utf8_lossy(&line).into_owned());
                            ready.notify_all();
                        }
                    }
                }
                let (lock, ready) = &*feed;
                lock.lock().unwrap().1 = true;
                ready.notify_all();
            })
            .ok()?;
        let errors = Arc::new(Mutex::new(String::new()));
        let sink = errors.clone();
        let _ = thread::Builder::new()
            .name("remote-ssh-err".into())
            .spawn(move || {
                // Windows' ssh may print in the console's code page, not UTF-8.
                let mut bytes = Vec::new();
                let mut reader = BufReader::new(stderr).take(64 * 1024);
                let mut chunk = [0u8; 4096];
                while let Ok(n) = reader.read(&mut chunk) {
                    if n == 0 {
                        break;
                    }
                    bytes.extend_from_slice(&chunk[..n]);
                    *sink.lock().unwrap() = String::from_utf8_lossy(&bytes).into_owned();
                }
            });
        Some(Ssh {
            pid: child.id(),
            stdin: Mutex::new(child.stdin.take()),
            child: Mutex::new(child),
            lines,
            stderr: errors,
            unanswered: Mutex::new(Vec::new()),
        })
    }

    pub fn write(&self, text: &str) -> bool {
        let mut stdin = self.stdin.lock().unwrap();
        let Some(pipe) = stdin.as_mut() else {
            return false;
        };
        pipe.write_all(text.as_bytes())
            .and_then(|_| pipe.flush())
            .is_ok()
    }

    pub fn close_input(&self) {
        self.stdin.lock().unwrap().take();
    }

    /// The next line as it comes, for the relay's stream, which has no
    /// closing "."; None once standard output ends.
    pub fn next_line(&self) -> Option<String> {
        let (lock, ready) = &*self.lines;
        let mut state = lock.lock().unwrap();
        loop {
            if let Some(line) = state.0.pop_front() {
                return Some(line);
            }
            if state.1 {
                return None;
            }
            state = ready.wait(state).unwrap();
        }
    }

    /// The lines of one answer up to its closing "."; None when it does not
    /// come in time or ssh ends first.
    pub fn answer(&self, timeout: Duration) -> Option<Vec<String>> {
        let deadline = Instant::now() + timeout;
        let (lock, ready) = &*self.lines;
        let mut state = lock.lock().unwrap();
        let mut taken = Vec::new();
        loop {
            while let Some(line) = state.0.pop_front() {
                if line == "." {
                    return Some(taken);
                }
                taken.push(line);
            }
            if state.1 {
                *self.unanswered.lock().unwrap() = taken;
                return None;
            }
            let left = deadline.checked_duration_since(Instant::now())?;
            state = ready.wait_timeout(state, left).unwrap().0;
        }
    }

    pub fn running(&self) -> bool {
        matches!(self.child.lock().unwrap().try_wait(), Ok(None))
    }

    pub fn stop(&self) {
        let input = self.stdin.lock().unwrap().take();
        let ending = input.is_none() || self.lines.0.lock().unwrap().1;
        end(&mut self.child.lock().unwrap(), ending);
        // Only now: see `end`.
        drop(input);
    }

    /// Why ssh ended, from what it printed.
    pub fn reason(&self) -> String {
        let status = {
            let mut child = self.child.lock().unwrap();
            for _ in 0..20 {
                if let Ok(Some(_)) = child.try_wait() {
                    break;
                }
                thread::sleep(Duration::from_millis(50));
            }
            child.try_wait().ok().flatten().and_then(|s| s.code())
        };
        thread::sleep(Duration::from_millis(100));
        reason(&self.stderr.lock().unwrap(), status)
    }
}

impl Ssh {
    /// Why `wsl.exe` ended: its own words come first on standard output, in
    /// UTF-16 from an older one, or nothing at all when WSL is shut down.
    fn wsl_reason(&self) -> String {
        let said = self
            .unanswered
            .lock()
            .unwrap()
            .iter()
            .map(|line| line.replace('\0', "").trim().to_string())
            .find(|line| !line.is_empty() && !line.contains('\u{fffd}'));
        match said {
            Some(said) => said.chars().take(160).collect(),
            None => {
                let reason = self.reason();
                if reason.starts_with("The host can") {
                    WSL_ENDED.into()
                } else {
                    reason
                }
            }
        }
    }
}

impl Drop for Ssh {
    fn drop(&mut self) {
        self.stop();
    }
}

fn epoch() -> f64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn ssh_binary() -> String {
    #[cfg(windows)]
    {
        let root = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
        let built_in = format!(r"{root}\System32\OpenSSH\ssh.exe");
        if std::path::Path::new(&built_in).exists() {
            return built_in;
        }
        "ssh.exe".into()
    }
    #[cfg(not(windows))]
    {
        "/usr/bin/ssh".into()
    }
}

/// One short ssh running a mode of the script: its answer, or why not.
pub fn one_shot(alias: &str, mode: &str, input: &[String]) -> Result<Vec<String>, String> {
    let ssh = Ssh::spawn(&one_shot_args(alias)).ok_or("ssh could not start")?;
    one_shot_on(ssh, mode, input)
}

/// The same through `docker exec` into a container (issue #330).
pub fn one_shot_container(
    engine: &containers::Engine,
    container: &containers::Info,
    mode: &str,
    input: &[String],
) -> Result<Vec<String>, String> {
    let mut command = engine.command();
    command.args(containers::Engine::exec_args(
        &container.id,
        container.user.as_deref(),
    ));
    let ssh =
        Ssh::spawn_command(command).ok_or_else(|| format!("{} could not start", engine.name()))?;
    one_shot_on(ssh, mode, input).map_err(container_reason)
}

/// What a container's `docker exec` said when it ended; ssh's words when
/// it said nothing don't fit.
fn container_reason(reason: String) -> String {
    if reason.starts_with("The host can") {
        RELAY_ENDED.into()
    } else {
        reason
    }
}

pub const RELAY_ENDED: &str = "The connection into the container ended";
pub const NOT_RUNNING: &str = "Not running. Openbar connects once it starts.";
pub const NO_ENGINE: &str = "No docker or podman command line was found.";

pub const WSL_ENDED: &str = "The connection into WSL ended";

/// The same through `wsl.exe` into a distribution (issue #657).
fn one_shot_wsl(
    tool: &wsl::Tool,
    target: &wsl::Target,
    mode: &str,
    input: &[String],
) -> Result<Vec<String>, String> {
    let ssh = Ssh::spawn_command(tool.exec(target)).ok_or("wsl.exe could not start")?;
    one_shot_with(&ssh, mode, input).ok_or_else(|| ssh.wsl_reason())
}

fn one_shot_on(ssh: Ssh, mode: &str, input: &[String]) -> Result<Vec<String>, String> {
    one_shot_with(&ssh, mode, input).ok_or_else(|| ssh.reason())
}

fn one_shot_with(ssh: &Ssh, mode: &str, input: &[String]) -> Option<Vec<String>> {
    let mut text = preamble(mode);
    for line in input {
        text.push_str(line);
        text.push('\n');
    }
    ssh.write(&text);
    ssh.close_input();
    ssh.answer(Duration::from_secs(25))
}

// MARK: Codex on the host

/// Standard input and output of an `ssh` running the script's `codex` mode,
/// which joins them to Codex's app-server socket on the host (issue #200).
/// Windows' OpenSSH can't forward to a local Unix socket, and a loopback
/// port would take any local process's connection, so the island talks to
/// the host's Codex through this pipe instead. Reads time out like the
/// local socket's, so the client sends between them.
pub struct CodexPipe {
    child: Child,
    stdin: ChildStdin,
    chunks: std::sync::mpsc::Receiver<Vec<u8>>,
    pending: Vec<u8>,
    /// Goes up when the link lets go of its distribution, which this pipe
    /// would keep awake (issue #657).
    over: Option<Arc<AtomicBool>>,
}

impl CodexPipe {
    pub fn open(alias: &str) -> Result<CodexPipe, String> {
        let mut command = crate::programs::command(ssh_binary());
        command.args(one_shot_args(alias));
        CodexPipe::open_command(command)
    }

    /// The same through `docker exec` into a container (issue #330).
    pub fn open_container(
        engine: &containers::Engine,
        container: &containers::Info,
    ) -> Result<CodexPipe, String> {
        let mut command = engine.command();
        command.args(containers::Engine::exec_args(
            &container.id,
            container.user.as_deref(),
        ));
        CodexPipe::open_command(command)
    }

    /// The same through `wsl.exe`, until the link lets go and sets `over`
    /// (issue #657).
    pub fn open_wsl(wsl: &Wsl, over: Arc<AtomicBool>) -> Result<CodexPipe, String> {
        if wsl.tool.is_running(&wsl.target.name) != Ok(true) {
            return Err(WSL_ENDED.into());
        }
        let mut pipe = CodexPipe::open_command(wsl.tool.exec(&wsl.target))?;
        pipe.over = Some(over);
        Ok(pipe)
    }

    fn open_command(mut command: Command) -> Result<CodexPipe, String> {
        command
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .env("SSH_ASKPASS_REQUIRE", "never");
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x0800_0000);
        }
        let mut child = command.spawn().map_err(|e| e.to_string())?;
        let (Some(mut stdin), Some(mut stdout)) = (child.stdin.take(), child.stdout.take()) else {
            let _ = child.kill();
            return Err("ssh has no pipes".into());
        };
        let (feed, chunks) = std::sync::mpsc::channel();
        thread::Builder::new()
            .name("remote-codex-out".into())
            .spawn(move || {
                let mut buffer = [0u8; 64 * 1024];
                while let Ok(n) = stdout.read(&mut buffer) {
                    if n == 0 || feed.send(buffer[..n].to_vec()).is_err() {
                        break;
                    }
                }
            })
            .map_err(|e| e.to_string())?;
        if stdin
            .write_all(preamble("codex").as_bytes())
            .and_then(|_| stdin.flush())
            .is_err()
        {
            let _ = child.kill();
            return Err("ssh ended".into());
        }
        Ok(CodexPipe {
            child,
            stdin,
            chunks,
            pending: Vec::new(),
            over: None,
        })
    }
}

impl Read for CodexPipe {
    fn read(&mut self, out: &mut [u8]) -> std::io::Result<usize> {
        if self
            .over
            .as_ref()
            .is_some_and(|o| o.load(Ordering::Relaxed))
        {
            return Ok(0);
        }
        if self.pending.is_empty() {
            match self.chunks.recv_timeout(Duration::from_millis(100)) {
                Ok(chunk) => self.pending = chunk,
                Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {
                    return Err(std::io::ErrorKind::WouldBlock.into());
                }
                Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => return Ok(0),
            }
        }
        let n = out.len().min(self.pending.len());
        out[..n].copy_from_slice(&self.pending[..n]);
        self.pending.drain(..n);
        Ok(n)
    }
}

impl Write for CodexPipe {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        self.stdin.write(data)
    }

    fn flush(&mut self) -> std::io::Result<()> {
        self.stdin.flush()
    }
}

impl Drop for CodexPipe {
    fn drop(&mut self) {
        let ending = loop {
            match self.chunks.try_recv() {
                Ok(_) => {}
                Err(error) => break error == std::sync::mpsc::TryRecvError::Disconnected,
            }
        };
        end(&mut self.child, ending);
    }
}

/// Ends a link's process. One that is `ending` by itself, its input closed or
/// its output over, is given a moment to: a `wsl.exe` killed just as its
/// command ends leaves a process inside that keeps the distribution awake.
/// One still at work is killed with its input open, for the same reason.
fn end(child: &mut Child, ending: bool) -> Option<std::process::ExitStatus> {
    let until = Instant::now() + Duration::from_secs(2);
    while ending && matches!(child.try_wait(), Ok(None)) && Instant::now() < until {
        thread::sleep(Duration::from_millis(10));
    }
    let _ = child.kill();
    child.wait().ok()
}

// MARK: The connection

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase", tag = "state")]
pub enum State {
    Connecting,
    // rename_all on the enum names the variants only; the fields need their own.
    #[serde(rename_all = "camelCase")]
    Connected {
        has_client: bool,
        hooks_installed: bool,
        /// The container's ID, to tell a rebuilt one (issue #330).
        #[serde(skip_serializing_if = "Option::is_none")]
        container: Option<String>,
    },
    Disconnected {
        reason: String,
    },
    /// The WSL distribution is stopped, and stays so (issue #657).
    #[serde(rename_all = "camelCase")]
    NotRunning {
        /// As last seen; None before the first connection.
        #[serde(skip_serializing_if = "Option::is_none")]
        hooks_installed: Option<bool>,
    },
    /// It runs with no agent and no open tab, so the link let go of it.
    #[serde(rename_all = "camelCase")]
    Resting {
        #[serde(skip_serializing_if = "Option::is_none")]
        hooks_installed: Option<bool>,
    },
}

/// Why a terminal in a WSL distribution wasn't given a name.
#[derive(Clone, Debug, PartialEq)]
pub enum Unnamed {
    /// In a tmux (its socket and pane) that no terminal shows.
    Detached(String, String),
    /// In the terminal of an editor's window.
    Editor(String),
    Refused(&'static str),
}

fn unnamed(said: Option<&[String]>) -> Option<Unnamed> {
    for line in said.into_iter().flatten() {
        match line.split(' ').collect::<Vec<_>>().as_slice() {
            ["F", "detached", socket, pane] => {
                return Some(Unnamed::Detached(decode(socket)?, pane.to_string()));
            }
            ["F", "editor", name] => return Some(Unnamed::Editor(name.to_string())),
            _ => {}
        }
    }
    outcome(said).map(Unnamed::Refused)
}

/// Why looking at a host's sessions ended.
#[derive(Debug, PartialEq)]
enum End {
    Lost(String),
    /// Nobody uses the distribution: it is let go to sleep.
    Unused,
}

/// A WSL distribution's side of a link (issue #657).
pub struct Wsl {
    pub target: wsl::Target,
    tool: wsl::Tool,
    /// This connection is over, for the pipes opened along with it.
    pub over: Mutex<Arc<AtomicBool>>,
    /// The Windows process showing each terminal, as found last, by the
    /// session's process there and its terminal.
    pub consoles: Mutex<HashMap<(i32, String), (u32, u64)>>,
    /// The other users Claude Code or Codex ran as, at the last look.
    pub users: Mutex<Vec<String>>,
}

/// How a link reaches its host.
enum Via {
    /// What the host's socket is forwarded to.
    Ssh(String),
    Container(containers::Target, HookSink),
    Wsl(Box<Wsl>, HookSink),
}

/// One host: probe, then the ssh that stays, started again with growing
/// pauses whenever it ends. All of it runs on the link's own thread.
pub struct Link {
    pub alias: String,
    app: String,
    target: String,
    /// The container picked, for a container's link (issue #330).
    pub container_target: Option<containers::Target>,
    /// The distribution added, for a WSL one's link (issue #657).
    pub wsl: Option<Box<Wsl>>,
    /// Its CLI and the container found last.
    engine: Mutex<Option<containers::Engine>>,
    found: Mutex<Option<containers::Info>>,
    /// The relay carrying the container's hooks.
    relay: Mutex<Option<Arc<Ssh>>>,
    on_hook: Option<HookSink>,
    ssh: Mutex<Option<Arc<Ssh>>>,
    /// One request at a time on the connection.
    busy: Mutex<()>,
    stopped: Mutex<bool>,
    /// Connect again at once, without counting a failure (`reconnect`).
    restart: Mutex<bool>,
    pub state: Mutex<State>,
    pub info: Mutex<Option<HostInfo>>,
    offsets: Mutex<HashMap<String, u64>>,
    /// The last look found Codex's daemon on the host.
    codex_live: Mutex<bool>,
}

/// Where a container's relayed hooks go: the service's handler.
pub type HookSink = Arc<dyn Fn(crate::hooks::transport::HookConnection) + Send + Sync>;

impl Link {
    /// `target` is what the host's socket is forwarded to; `on_snapshot`
    /// and `on_state` run on the link's thread.
    pub fn start(
        alias: &str,
        app: &str,
        target: String,
        on_snapshot: impl Fn(&str, Snapshot) + Send + 'static,
        on_state: impl Fn(&str, &State) + Send + 'static,
    ) -> Arc<Link> {
        Link::launch(alias, app, Via::Ssh(target), on_snapshot, on_state)
    }

    /// A container's link: `docker exec -i` for the agent and for the relay,
    /// whose hooks go to `on_hook` (issue #330).
    pub fn start_container(
        target: containers::Target,
        app: &str,
        on_hook: HookSink,
        on_snapshot: impl Fn(&str, Snapshot) + Send + 'static,
        on_state: impl Fn(&str, &State) + Send + 'static,
    ) -> Arc<Link> {
        let alias = target.alias();
        let via = Via::Container(target, on_hook);
        Link::launch(&alias, app, via, on_snapshot, on_state)
    }

    /// A WSL distribution's link: `wsl.exe` for the agent and for the relay,
    /// while there is something to look at there (issue #657).
    pub fn start_wsl(
        target: wsl::Target,
        tool: wsl::Tool,
        app: &str,
        on_hook: HookSink,
        on_snapshot: impl Fn(&str, Snapshot) + Send + 'static,
        on_state: impl Fn(&str, &State) + Send + 'static,
    ) -> Arc<Link> {
        let alias = target.alias();
        let wsl = Box::new(Wsl {
            target,
            tool,
            over: Mutex::default(),
            consoles: Mutex::default(),
            users: Mutex::default(),
        });
        Link::launch(&alias, app, Via::Wsl(wsl, on_hook), on_snapshot, on_state)
    }

    fn launch(
        alias: &str,
        app: &str,
        via: Via,
        on_snapshot: impl Fn(&str, Snapshot) + Send + 'static,
        on_state: impl Fn(&str, &State) + Send + 'static,
    ) -> Arc<Link> {
        let (target, container_target, wsl, on_hook) = match via {
            Via::Ssh(target) => (target, None, None, None),
            Via::Container(target, sink) => (String::new(), Some(target), None, Some(sink)),
            Via::Wsl(wsl, sink) => (String::new(), None, Some(wsl), Some(sink)),
        };
        let link = Arc::new(Link {
            alias: alias.to_string(),
            app: app.to_string(),
            target,
            container_target,
            wsl,
            engine: Mutex::new(None),
            found: Mutex::new(None),
            relay: Mutex::new(None),
            on_hook,
            ssh: Mutex::new(None),
            busy: Mutex::new(()),
            stopped: Mutex::new(false),
            restart: Mutex::new(false),
            state: Mutex::new(State::Connecting),
            info: Mutex::new(None),
            offsets: Mutex::new(HashMap::new()),
            codex_live: Mutex::new(false),
        });
        let worker = link.clone();
        let _ = thread::Builder::new()
            .name(format!("remote-{alias}"))
            .spawn(move || {
                if worker.wsl.is_some() {
                    worker.run_wsl(on_snapshot, on_state);
                } else {
                    worker.run(on_snapshot, on_state);
                }
            });
        link
    }

    pub fn stop(&self) {
        *self.stopped.lock().unwrap() = true;
        self.end_pipes();
        if let Some(ssh) = self.ssh.lock().unwrap().take() {
            ssh.stop();
        }
        if let Some(relay) = self.relay.lock().unwrap().take() {
            relay.stop();
        }
    }

    pub fn is_container(&self) -> bool {
        self.container_target.is_some()
    }

    /// Whether its hooks come through a relay: a container's or a WSL one's.
    pub fn has_relay(&self) -> bool {
        self.is_container() || self.wsl.is_some()
    }

    /// What its hooks in `~/.claude/settings.json` are told by.
    pub fn marker(&self) -> String {
        if self.is_container() {
            containers::marker(&self.app)
        } else if self.wsl.is_some() {
            wsl::marker(&self.app)
        } else {
            marker(&self.app)
        }
    }

    /// What the host has, asked now when no connection has yet.
    pub fn look_up(&self) -> Result<HostInfo, String> {
        if let Some(info) = self.info.lock().unwrap().clone() {
            return Ok(info);
        }
        let lines = self.one_shot(&self.probe_line(), &[])?;
        let mut info = probe(&lines).ok_or("The host can’t be reached")?;
        info.client = self.relay_client().or(info.client);
        Ok(info)
    }

    fn probe_line(&self) -> String {
        let kind = if self.is_container() {
            " container"
        } else if self.wsl.is_some() {
            " wsl"
        } else {
            ""
        };
        format!("probe {} {}{kind}", socket_name(&self.app), self.app)
    }

    fn relay_client(&self) -> Option<Client> {
        if self.is_container() {
            Some(Client::Relay)
        } else {
            self.wsl.as_ref().map(|_| Client::WslRelay)
        }
    }

    /// Ends what was opened along with this connection.
    fn end_pipes(&self) {
        if let Some(wsl) = &self.wsl {
            std::mem::take(&mut *wsl.over.lock().unwrap()).store(true, Ordering::Relaxed);
        }
    }

    /// The container found last and its CLI.
    pub fn container(&self) -> Option<(containers::Engine, containers::Info)> {
        let engine = self.engine.lock().unwrap().clone()?;
        let found = self.found.lock().unwrap().clone()?;
        Some((engine, found))
    }

    /// One mode of the agent script on the host, as Set up and Remove run it.
    pub fn one_shot(&self, mode: &str, input: &[String]) -> Result<Vec<String>, String> {
        if self.is_container() {
            let (engine, found) = self.container().ok_or(NOT_RUNNING)?;
            return one_shot_container(&engine, &found, mode, input);
        }
        if let Some(wsl) = &self.wsl {
            return one_shot_wsl(&wsl.tool, &wsl.target, mode, input);
        }
        one_shot(&self.alias, mode, input)
    }

    fn stopped(&self) -> bool {
        *self.stopped.lock().unwrap()
    }

    /// Whether the host's Codex can be joined now: connected, the last look
    /// found its daemon, and the host has a program to bridge to its socket.
    pub fn codex_ready(&self) -> bool {
        if self.has_relay() && self.relay.lock().unwrap().is_none() {
            return false;
        }
        let runs = |ssh: &Mutex<Option<Arc<Ssh>>>| {
            ssh.lock().unwrap().as_ref().is_some_and(|s| s.running())
        };
        // A shut down distribution isn't to be started for its Codex.
        if self.wsl.is_some() && !(runs(&self.ssh) && runs(&self.relay)) {
            return false;
        }
        self.ssh.lock().unwrap().is_some()
            && *self.codex_live.lock().unwrap()
            && self
                .info
                .lock()
                .unwrap()
                .as_ref()
                .is_some_and(|i| i.client.is_some() && i.codex_socket.is_some())
    }

    /// The ssh behind the forwarded socket, to tell this host's hooks apart.
    pub fn peer(&self) -> Option<u32> {
        if self.has_relay() {
            return self.relay.lock().unwrap().as_ref().map(|s| s.pid);
        }
        self.ssh.lock().unwrap().as_ref().map(|s| s.pid)
    }

    /// Connects again at once: after a setup, as Remove from host may have
    /// taken the forwarded socket with it.
    pub fn reconnect(&self) {
        *self.restart.lock().unwrap() = true;
        if let Some(ssh) = self.ssh.lock().unwrap().as_ref() {
            ssh.stop();
        }
        if let Some(relay) = self.relay.lock().unwrap().as_ref() {
            relay.stop();
        }
    }

    pub fn reread_transcripts(&self) {
        for offset in self.offsets.lock().unwrap().values_mut() {
            *offset = 0;
        }
    }

    fn set_state(&self, state: State, on_state: &impl Fn(&str, &State)) {
        *self.state.lock().unwrap() = state.clone();
        on_state(&self.alias, &state);
    }

    fn connected(&self, info: &HostInfo) -> State {
        State::Connected {
            has_client: info.client.is_some(),
            hooks_installed: info.hooks_installed,
            container: info.container.as_ref().map(|c| c.id.clone()),
        }
    }

    /// Ends the connection's processes, if it has any.
    fn disconnect(&self) {
        self.end_pipes();
        if let Some(ssh) = self.ssh.lock().unwrap().take() {
            ssh.stop();
        }
        if let Some(relay) = self.relay.lock().unwrap().take() {
            relay.stop();
        }
        *self.codex_live.lock().unwrap() = false;
    }

    /// A WSL distribution's turn (issue #657). It is only gone into while it
    /// runs, and only when there may be something to see: at first, when
    /// it has started, when a tab or an editor has opened in it, or when the
    /// person asked (Set up). Anything else leaves it to sleep.
    fn run_wsl(
        self: Arc<Self>,
        on_snapshot: impl Fn(&str, Snapshot),
        on_state: impl Fn(&str, &State),
    ) {
        let Some(wsl) = &self.wsl else { return };
        let name = &wsl.target.name;
        let tell = |state: State| {
            if *self.state.lock().unwrap() != state {
                self.set_state(state, &on_state);
            }
        };
        let hooks = || {
            let info = self.info.lock().unwrap();
            info.as_ref().map(|i| i.hooks_installed)
        };
        let asleep = || State::NotRunning {
            hooks_installed: hooks(),
        };
        let resting = || State::Resting {
            hooks_installed: hooks(),
        };
        let was = |state: fn(&State) -> bool| state(&self.state.lock().unwrap());
        let mut look = true;
        let mut failures = 0u32;
        let mut asked = Instant::now();
        let mut entered = Instant::now();
        while !self.stopped() {
            if std::mem::take(&mut *self.restart.lock().unwrap()) {
                look = true;
                failures = 0;
            }
            let client = (wsl.tool.held)(name);
            let held = client == wsl::Held::Yes;
            // One that can't be asked where it is may be in here: looked at
            // seldom enough for an unused distribution to stop in between.
            if client == wsl::Held::Unsure && entered.elapsed() >= wsl.tool.patience {
                entered = Instant::now();
                look = true;
            }
            // With nobody there, a look now and then says whether it stopped.
            if !look && !held && asked.elapsed() < wsl.tool.rest {
                thread::sleep(wsl.tool.beat);
                continue;
            }
            asked = Instant::now();
            let failure = match wsl.tool.is_running(name) {
                Ok(false) => {
                    tell(asleep());
                    look = false;
                    failures = 0;
                    thread::sleep(wsl.tool.beat);
                    continue;
                }
                // Started by something that holds no tab: looked at once.
                Ok(true) if look || held || was(|s| matches!(s, State::NotRunning { .. })) => {
                    look = false;
                    entered = Instant::now();
                    tell(State::Connecting);
                    match self.connect_wsl(wsl) {
                        Ok(info) => {
                            failures = 0;
                            self.set_state(self.connected(&info), &on_state);
                            let end = self.poll(&on_snapshot);
                            self.disconnect();
                            match end {
                                End::Unused => {
                                    entered = Instant::now();
                                    tell(resting());
                                    // The link's own processes are on their way out.
                                    thread::sleep(wsl.tool.beat);
                                    continue;
                                }
                                End::Lost(reason) => reason,
                            }
                        }
                        Err(reason) => {
                            self.disconnect();
                            reason
                        }
                    }
                }
                Ok(true) => {
                    tell(resting());
                    continue;
                }
                Err(reason) => reason,
            };
            if self.stopped() {
                break;
            }
            // Set up asked for a fresh connection: no failure.
            if *self.restart.lock().unwrap() {
                continue;
            }
            failures += 1;
            look = true;
            // `wsl --shutdown` ends the connection too. Given a moment, the
            // list says whether the distribution is still there; only then
            // is it a failure to show.
            let until = Instant::now() + backoff(failures).min(wsl.tool.rest);
            thread::sleep(wsl.tool.beat.min(Duration::from_secs(1)));
            if wsl.tool.is_running(name) == Ok(false) {
                tell(asleep());
                look = false;
                failures = 0;
                continue;
            }
            tell(State::Disconnected { reason: failure });
            while Instant::now() < until && !self.stopped() && !*self.restart.lock().unwrap() {
                thread::sleep(Duration::from_millis(100).min(wsl.tool.beat));
            }
        }
    }

    fn run(self: Arc<Self>, on_snapshot: impl Fn(&str, Snapshot), on_state: impl Fn(&str, &State)) {
        let mut attempt = 0u32;
        while !self.stopped() {
            self.set_state(State::Connecting, &on_state);
            let failure = match self.connect() {
                Ok(info) => {
                    attempt = 0;
                    self.set_state(self.connected(&info), &on_state);
                    match self.poll(&on_snapshot) {
                        End::Lost(reason) => reason,
                        End::Unused => continue,
                    }
                }
                Err(reason) => reason,
            };
            self.disconnect();
            if self.stopped() {
                break;
            }
            if std::mem::take(&mut *self.restart.lock().unwrap()) {
                attempt = 0;
                continue;
            }
            attempt += 1;
            self.set_state(State::Disconnected { reason: failure }, &on_state);
            let until = Instant::now() + backoff(attempt);
            while Instant::now() < until && !self.stopped() {
                thread::sleep(Duration::from_millis(250));
            }
        }
    }

    fn connect(&self) -> Result<HostInfo, String> {
        if let Some(target) = &self.container_target {
            return self.connect_container(target);
        }
        let name = socket_name(&self.app);
        let lines = one_shot(&self.alias, &format!("probe {name} {}", self.app), &[])?;
        let info = probe(&lines).ok_or("The host answered in a way Openbar didn’t expect")?;
        *self.info.lock().unwrap() = Some(info.clone());
        let remote = format!("{}/.openbar/{name}", info.home);
        let ssh = Arc::new(
            Ssh::spawn(&link_args(&self.alias, &remote, &self.target))
                .ok_or("ssh could not start")?,
        );
        ssh.write(&preamble("agent"));
        match ssh.answer(Duration::from_secs(20)) {
            Some(hello) if hello.first().map(String::as_str) == Some("HELLO 1") => {}
            _ => return Err(ssh.reason()),
        }
        if self.stopped() {
            return Err("stopped".into());
        }
        self.offsets.lock().unwrap().clear();
        *self.ssh.lock().unwrap() = Some(ssh);
        Ok(info)
    }

    /// A container, found again by its folder or name, as a rebuilt one has
    /// a new ID; probed, then the agent and the relay started in it.
    fn connect_container(&self, target: &containers::Target) -> Result<HostInfo, String> {
        let engine = containers::Engine::find().ok_or(NO_ENGINE)?;
        let found = engine
            .running()?
            .into_iter()
            .find(|c| target.matches(c))
            .ok_or(NOT_RUNNING)?;
        *self.engine.lock().unwrap() = Some(engine.clone());
        *self.found.lock().unwrap() = Some(found.clone());
        let lines = one_shot_container(&engine, &found, &self.probe_line(), &[])?;
        let mut info =
            probe(&lines).ok_or("The container answered in a way Openbar didn’t expect")?;
        let spawn = || {
            let mut command = engine.command();
            command.args(containers::Engine::exec_args(
                &found.id,
                found.user.as_deref(),
            ));
            Ssh::spawn_command(command).map(Arc::new)
        };
        let (agent, relay) = self.join(
            &spawn,
            "agent",
            &format!("{} could not start", engine.name()),
            &|ended| container_reason(ended.reason()),
        )?;
        info.client = Some(Client::Relay);
        info.container = Some(found);
        self.keep(&info, agent, relay);
        Ok(info)
    }

    /// The same in a WSL distribution that runs (issue #657).
    fn connect_wsl(&self, wsl: &Wsl) -> Result<HostInfo, String> {
        let lines = one_shot_wsl(&wsl.tool, &wsl.target, &self.probe_line(), &[])?;
        let mut info =
            probe(&lines).ok_or("The distribution answered in a way Openbar didn’t expect")?;
        let (agent, relay) = self.join(
            &|| {
                // It may have stopped since, and going in would start it.
                let stays = !self.stopped() && wsl.tool.is_running(&wsl.target.name) == Ok(true);
                stays.then(|| Ssh::spawn_command(wsl.tool.exec(&wsl.target)).map(Arc::new))?
            },
            "agent wsl",
            "wsl.exe could not start",
            &Ssh::wsl_reason,
        )?;
        info.client = Some(Client::WslRelay);
        wsl::note_drives(&self.alias, &info.mounts);
        self.keep(&info, agent, relay);
        Ok(info)
    }

    /// Starts the agent and the relay that carries the hooks, each on a
    /// process `spawn` gives.
    fn join(
        &self,
        spawn: &dyn Fn() -> Option<Arc<Ssh>>,
        agent_mode: &str,
        no_start: &str,
        reason: &dyn Fn(&Ssh) -> String,
    ) -> Result<(Arc<Ssh>, Arc<Ssh>), String> {
        let greets = |ssh: &Ssh| {
            ssh.answer(Duration::from_secs(20))
                .is_some_and(|hello| hello.first().map(String::as_str) == Some("HELLO 1"))
        };
        let agent = spawn().ok_or(no_start)?;
        agent.write(&preamble(agent_mode));
        if !greets(&agent) {
            return Err(reason(&agent));
        }
        let Some(relay) = spawn() else {
            agent.stop();
            return Err(no_start.into());
        };
        relay.write(&preamble(&format!(
            "relay {}",
            socket_name(&self.app).trim_end_matches(".sock")
        )));
        if !greets(&relay) {
            agent.stop();
            return Err(reason(&relay));
        }
        if self.stopped() {
            agent.stop();
            relay.stop();
            return Err("stopped".into());
        }
        if let Some(sink) = self.on_hook.clone() {
            relay_hooks(relay.clone(), sink);
        }
        Ok((agent, relay))
    }

    fn keep(&self, info: &HostInfo, agent: Arc<Ssh>, relay: Arc<Ssh>) {
        *self.info.lock().unwrap() = Some(info.clone());
        self.offsets.lock().unwrap().clear();
        *self.ssh.lock().unwrap() = Some(agent);
        *self.relay.lock().unwrap() = Some(relay);
    }

    /// Looks at the host's sessions until the connection ends; why it ended.
    fn poll(&self, on_snapshot: &impl Fn(&str, Snapshot)) -> End {
        // When something last used the distribution; None on a first look in
        // that finds nobody, which doesn't stay.
        let mut used: Option<Instant> = None;
        while !self.stopped() {
            // Set up while this was still connecting: what it read is old.
            if self.wsl.is_some() && *self.restart.lock().unwrap() {
                return End::Lost(WSL_ENDED.into());
            }
            // A container's hooks come only while its relay runs.
            if self.has_relay()
                && !self
                    .relay
                    .lock()
                    .unwrap()
                    .as_ref()
                    .is_some_and(|r| r.running())
            {
                return End::Lost(
                    if self.wsl.is_some() {
                        WSL_ENDED
                    } else {
                        RELAY_ENDED
                    }
                    .into(),
                );
            }
            let mut request = vec!["snap".to_string()];
            for (path, offset) in self.offsets.lock().unwrap().iter() {
                request.push(format!("t {offset} {}", encode(path)));
            }
            request.push("end".into());
            let sent = epoch();
            let Some(lines) = self.request(&request, Duration::from_secs(15)) else {
                let ssh = self.ssh.lock().unwrap().clone();
                return End::Lost(match ssh {
                    Some(ssh) if self.wsl.is_some() => ssh.wsl_reason(),
                    Some(ssh) if self.is_container() => container_reason(ssh.reason()),
                    Some(ssh) => ssh.reason(),
                    None => "The connection ended".into(),
                });
            };
            let read = snapshot(&lines, &self.alias);
            let offset = clock_offset(sent, epoch(), read.host_time);
            let snap = shifted(read, offset);
            {
                let mut offsets = self.offsets.lock().unwrap();
                for chunk in &snap.chunks {
                    offsets.insert(chunk.path.clone(), chunk.offset + chunk.bytes.len() as u64);
                }
                let live: Vec<&String> = snap.transcripts.values().collect();
                offsets.retain(|path, _| live.contains(&path));
                for path in live {
                    offsets.entry(path.clone()).or_insert(0);
                }
            }
            *self.codex_live.lock().unwrap() = snap.codex_live;
            if let Some(wsl) = &self.wsl {
                *wsl.users.lock().unwrap() = snap.users.clone();
                // An agent at work keeps the link, and so does an open tab or
                // editor: it holds the distribution awake anyway, and the next
                // agent may start in it.
                if snap.busy
                    || !snap.records.is_empty()
                    || (wsl.tool.held)(&wsl.target.name) == wsl::Held::Yes
                {
                    used = Some(Instant::now());
                } else if used.is_none_or(|at| at.elapsed() >= wsl.tool.patience) {
                    return End::Unused;
                }
            }
            on_snapshot(&self.alias, snap);
            thread::sleep(Duration::from_millis(1500));
        }
        End::Lost("stopped".into())
    }

    pub fn request(&self, lines: &[String], timeout: Duration) -> Option<Vec<String>> {
        let _turn = self.busy.lock().unwrap();
        let ssh = self.ssh.lock().unwrap().clone()?;
        let mut text = String::new();
        for line in lines {
            text.push_str(line);
            text.push('\n');
        }
        if !ssh.write(&text) {
            return None;
        }
        let answer = ssh.answer(timeout);
        // A late answer would be taken for the next one's.
        if answer.is_none() && self.wsl.is_some() {
            ssh.stop();
        }
        answer
    }

    /// Pastes the reply into the session's tmux pane on the host, its
    /// pictures first by their paths there, then Return.
    pub fn type_reply(
        &self,
        pid: i32,
        session: &str,
        text: &str,
        images: &[String],
    ) -> Option<&'static str> {
        use crate::hosts::wezterm::Step;
        for step in crate::hosts::wezterm::steps(text, images) {
            let line = match step {
                Step::Paste(content) => format!("paste {pid} {session} {}", encode(&content)),
                Step::Enter => format!("enter {pid} {session}"),
                Step::Wait(ms) => {
                    thread::sleep(Duration::from_millis(ms));
                    continue;
                }
            };
            if let Some(failure) = outcome(self.request(&[line], Duration::from_secs(8)).as_deref())
            {
                return Some(failure);
            }
        }
        None
    }

    pub fn focus(&self, pid: i32, session: &str) -> bool {
        outcome(
            self.request(&[format!("focus {pid} {session}")], Duration::from_secs(8))
                .as_deref(),
        )
        .is_none()
    }

    /// Whether the session still runs there and asks nothing: right before
    /// the Return of a reply typed into its tab (issue #657).
    pub fn refusal(&self, pid: i32, session: &str) -> Option<&'static str> {
        let line = format!("waiting {pid} {session}");
        outcome(self.request(&[line], Duration::from_secs(8)).as_deref())
    }

    /// Names the terminal a session is in, so its Windows tab can be found.
    pub fn name_terminal(&self, place: &Terminal, title: &str) -> Result<(), Unnamed> {
        let title = encode(title);
        let line = match place {
            Terminal::Claude { pid, session } => format!("mark {pid} {session} {title}"),
            Terminal::Codex { thread, cwd } => {
                format!("markcodex {thread} {} {title}", encode(cwd))
            }
        };
        let said = self.request(&[line], Duration::from_secs(8));
        unnamed(said.as_deref()).map_or(Ok(()), Err)
    }

    /// Where a session's tmux pane is, from the last look (Open, #330).
    pub fn pane_of(snapshot: &Snapshot, session: &str) -> Option<(String, String)> {
        snapshot.panes.get(session).cloned()
    }

    pub fn mark_hooks(&self, installed: bool) {
        if let Some(info) = self.info.lock().unwrap().as_mut() {
            info.hooks_installed = installed;
        }
        match &mut *self.state.lock().unwrap() {
            State::Connected {
                hooks_installed, ..
            } => *hooks_installed = installed,
            State::NotRunning { hooks_installed } | State::Resting { hooks_installed } => {
                *hooks_installed = Some(installed);
            }
            _ => {}
        }
    }
}

/// Whose terminal in a WSL distribution is to be found (issue #657).
pub enum Terminal<'a> {
    Claude {
        pid: i32,
        session: &'a str,
    },
    /// A Codex thread has no process of its own: the terminal that resumed
    /// it, or the only one in its folder.
    Codex {
        thread: &'a str,
        cwd: &'a str,
    },
}

// MARK: The relay (issue #330)

/// Reads the relay's lines: each `H <id> <event>` becomes a hook connection
/// handed to the service, like one from the pipe, and its answer (or its
/// end without one) goes back as `A <id> <answer>`.
fn relay_hooks(relay: Arc<Ssh>, sink: HookSink) {
    let _ = thread::Builder::new()
        .name("container-relay".into())
        .spawn(move || {
            while let Some(line) = relay.next_line() {
                let mut words = line.splitn(3, ' ');
                let (Some("H"), Some(id)) = (words.next(), words.next()) else {
                    continue;
                };
                if id.is_empty() || id.len() > 12 || !id.bytes().all(|b| b.is_ascii_digit()) {
                    continue;
                }
                let id = id.to_string();
                let answer = {
                    let relay = relay.clone();
                    let id = id.clone();
                    move |reply: Vec<u8>| {
                        let field = if reply.is_empty() {
                            "-".to_string()
                        } else {
                            STANDARD.encode(reply)
                        };
                        relay.write(&format!("A {id} {field}\n"));
                    }
                };
                let event = words
                    .next()
                    .and_then(|b| STANDARD.decode(b).ok())
                    .filter(|e| {
                        e.len() <= crate::hooks::transport::MAX_MESSAGE
                            && crate::hooks::transport::is_complete(e)
                    });
                let Some(event) = event else {
                    answer(Vec::new());
                    continue;
                };
                let connection = crate::hooks::transport::HookConnection::relayed(
                    event,
                    Some(relay.pid),
                    Box::new(answer),
                );
                let sink = sink.clone();
                // A permission holds its hook while the island asks; others go on.
                let _ = thread::Builder::new()
                    .name("container-hook".into())
                    .spawn(move || sink(connection));
            }
        });
}

// MARK: Setup

struct Settings {
    current: Option<Vec<u8>>,
    backup: Option<Backup>,
    sum: String,
}

/// Runs one mode of the agent script on the host: ssh's or a container's.
pub type Runner<'a> = &'a dyn Fn(&str, &[String]) -> Result<Vec<String>, String>;

fn read_settings(run: Runner) -> Result<Settings, String> {
    let lines = run("read", &[])?;
    let mut settings = Settings {
        current: None,
        backup: None,
        sum: String::new(),
    };
    for line in &lines {
        let words: Vec<&str> = line.split(' ').collect();
        match words.as_slice() {
            ["F"] => settings.current = Some(Vec::new()),
            ["F", data] => settings.current = STANDARD.decode(data).ok(),
            ["B", "-"] => settings.backup = Some(Backup::None),
            ["B", data] => settings.backup = STANDARD.decode(data).ok().map(Backup::File),
            ["S", sum] => settings.sum = sum.to_string(),
            _ => {}
        }
    }
    if settings.sum.is_empty() {
        return Err("The host’s settings couldn’t be read".into());
    }
    Ok(settings)
}

const UNREADABLE: &str = "The host’s ~/.claude/settings.json isn’t JSON, so it was left alone";
const BUSY: &str = "Claude Code kept changing its settings; try again";

pub fn install(alias: &str, info: &HostInfo, app: &str) -> Result<(), String> {
    install_with(
        &|mode: &str, input: &[String]| one_shot(alias, mode, input),
        info,
        app,
    )
}

pub fn install_with(run: Runner, info: &HostInfo, app: &str) -> Result<(), String> {
    let client = info
        .client
        .as_ref()
        .ok_or("The host has none of nc, socat or python3 for the hooks to write with")?;
    let socket = format!("{}/.openbar/{}", info.home, socket_name(app));
    let command = hook_command(client, &socket, app);
    let marker = match client {
        Client::Relay => containers::marker(app),
        Client::WslRelay => wsl::marker(app),
        _ => marker(app),
    };
    for _ in 0..3 {
        let settings = read_settings(run)?;
        let parsed = parse_settings(settings.current.as_deref()).map_err(|_| UNREADABLE)?;
        let new = serialize(&installer::installing_marked(&parsed, &command, &marker));
        let lines = run("install", &[settings.sum, STANDARD.encode(new)])?;
        if lines.iter().any(|l| l == "O") {
            return Ok(());
        }
        if !lines.iter().any(|l| l == "F changed") {
            return Err(lines.first().cloned().unwrap_or_default());
        }
    }
    Err(BUSY.into())
}

pub fn remove(alias: &str, app: &str) -> Result<(), String> {
    remove_with(
        &|mode: &str, input: &[String]| one_shot(alias, mode, input),
        &marker(app),
        app,
    )
}

/// Takes the hooks carrying `marker` out; `app` names what `~/.openbar` held.
pub fn remove_with(run: Runner, marker: &str, app: &str) -> Result<(), String> {
    for _ in 0..3 {
        let settings = read_settings(run)?;
        let plan = removal_marked(
            settings.current.as_deref(),
            settings.backup.as_ref(),
            marker,
        )
        .map_err(|_| UNREADABLE)?;
        let mut input = vec![socket_name(app), settings.sum];
        match plan {
            Removal::Restore => input.push("restore".into()),
            Removal::Write(data, keep) => {
                input.push(if keep { "keep" } else { "write" }.into());
                input.push(STANDARD.encode(data));
            }
        }
        let lines = run("remove", &input)?;
        if lines.iter().any(|l| l == "O") {
            return Ok(());
        }
        if !lines.iter().any(|l| l == "F changed") {
            return Err(lines.first().cloned().unwrap_or_default());
        }
    }
    Err(BUSY.into())
}

// MARK: The loopback bridge (Windows)

/// Takes the forwarded hook connections on a loopback port and hands each
/// on like one from the pipe. Only connections opened by one of the links'
/// own ssh processes count; anything else on this PC is turned away.
#[cfg(windows)]
pub mod bridge {
    use std::net::{SocketAddr, TcpListener};
    use std::sync::Arc;
    use std::thread;

    use windows::Win32::NetworkManagement::IpHelper::{
        GetExtendedTcpTable, MIB_TCPTABLE_OWNER_PID, TCP_TABLE_OWNER_PID_ALL,
    };

    use crate::hooks::transport::{self, HookConnection};

    /// The listening port.
    pub fn serve(
        allowed: impl Fn(u32) -> bool + Send + Sync + 'static,
        on_message: impl Fn(HookConnection) + Send + Sync + 'static,
    ) -> std::io::Result<u16> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let port = listener.local_addr()?.port();
        let allowed = Arc::new(allowed);
        let on_message = Arc::new(on_message);
        thread::Builder::new()
            .name("remote-bridge".into())
            .spawn(move || {
                for stream in listener.incoming() {
                    let Ok(stream) = stream else { continue };
                    let (allowed, on_message) = (allowed.clone(), on_message.clone());
                    thread::spawn(move || {
                        let Some(owner) = stream.peer_addr().ok().and_then(owner_of) else {
                            return;
                        };
                        if !allowed(owner) {
                            return;
                        }
                        if let Some(connection) = transport::receive_tcp(stream, owner) {
                            on_message(connection);
                        }
                    });
                }
            })?;
        Ok(port)
    }

    /// The process that opened the connection whose local end is `peer`.
    fn owner_of(peer: SocketAddr) -> Option<u32> {
        let SocketAddr::V4(peer) = peer else {
            return None;
        };
        unsafe {
            let mut size = 0u32;
            let _ = GetExtendedTcpTable(None, &mut size, false, 2, TCP_TABLE_OWNER_PID_ALL, 0);
            let mut buf = vec![0u8; size as usize + 4096];
            size = buf.len() as u32;
            if GetExtendedTcpTable(
                Some(buf.as_mut_ptr().cast()),
                &mut size,
                false,
                2,
                TCP_TABLE_OWNER_PID_ALL,
                0,
            ) != 0
            {
                return None;
            }
            let table = &*(buf.as_ptr() as *const MIB_TCPTABLE_OWNER_PID);
            let rows =
                std::slice::from_raw_parts(table.table.as_ptr(), table.dwNumEntries as usize);
            let address = u32::from_ne_bytes(peer.ip().octets());
            let port = peer.port().to_be() as u32;
            rows.iter()
                .find(|row| row.dwLocalAddr == address && (row.dwLocalPort & 0xFFFF) == port)
                .map(|row| row.dwOwningPid)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn b64(text: &str) -> String {
        encode(text)
    }

    const LINUX: &str = r#"{"pid":1128,"sessionId":"5a3bef52-775f-4659-8b4b-099b67ea877e","cwd":"/home/dev/project","startedAt":1794042383051,"procStart":"12807","version":"2.1.319","kind":"interactive","pidDomain":"linux:91bc82a9:pid:[4026531836]","name":"project-6c","status":"waiting","waitingFor":"permission prompt","statusUpdatedAt":1794042383085}"#;

    #[test]
    fn aliases_never_read_as_options() {
        assert!(is_valid_alias("openbar-linux") && is_valid_alias("dev@box.example.com"));
        assert!(
            !is_valid_alias("-oProxyCommand=x")
                && !is_valid_alias("a b")
                && !is_valid_alias("box;rm")
        );
        let args = link_args("box", "/home/dev/.openbar/a.sock", "127.0.0.1:5000");
        let dash = args.iter().position(|a| a == "--").unwrap();
        assert_eq!(args[dash + 1], "box");
        assert_eq!(args.last().unwrap(), LOADER);
        assert!(args.contains(&"/home/dev/.openbar/a.sock:127.0.0.1:5000".to_string()));
        assert!(
            args.contains(&"BatchMode=yes".to_string())
                && args.contains(&"ExitOnForwardFailure=yes".to_string())
        );
        assert_eq!(socket_name("com.openbar.island"), "com.openbar.island.sock");
        assert_eq!(socket_name("a/../b c"), "a..bc.sock");
        assert_eq!(backoff(1), Duration::from_secs(2));
        assert_eq!(backoff(9), Duration::from_secs(30));
        assert!(!LOADER.contains('\\'));
        assert_eq!(
            reason(
                "Warning: x\nssh: connect to host box port 22: Connection refused\n",
                Some(255)
            ),
            "ssh: connect to host box port 22: Connection refused"
        );
        assert_eq!(
            reason("", Some(255)),
            "The host can’t be reached (ssh exited with 255)"
        );
    }

    #[test]
    fn prefs_list_hosts_only_with_the_switch_on() {
        let off = json!({"sessions": {"remoteHosts": ["box"]}});
        assert!(hosts_from_prefs(&off).is_empty());
        let on = json!({"sessions": {"remoteHostsEnabled": true, "remoteHosts": ["box", "box", "-x", 3]}});
        assert_eq!(hosts_from_prefs(&on), vec!["box".to_string()]);
    }

    #[test]
    fn reads_the_probe_and_a_snapshot() {
        let info = probe(&[
            format!("H {}", b64("/home/dev")),
            "U Linux".into(),
            format!("C nc {}", b64("/usr/bin/nc")),
            "M yes".into(),
            "I no".into(),
        ])
        .unwrap();
        assert_eq!(info.home, "/home/dev");
        assert_eq!(info.client, Some(Client::Nc("/usr/bin/nc".into())));
        assert!(info.tmux && !info.hooks_installed);
        assert!(probe(&["E name".into()]).is_none());

        let lines = vec![
            format!(
                "R 1128 {} {} {} %0 {}",
                STANDARD.encode(LINUX),
                b64("/home/dev/.claude"),
                b64("/tmp/tmux-1000/default"),
                b64("/dev/pts/0")
            ),
            format!(
                "R 77 {} {} - - -",
                STANDARD.encode(LINUX),
                b64("/home/dev/.claude")
            ),
            format!(
                "J 5a3bef52-775f-4659-8b4b-099b67ea877e {}",
                b64("/home/dev/t.jsonl")
            ),
            format!(
                "T {} 10 {}",
                b64("/home/dev/t.jsonl"),
                STANDARD.encode("{}\n")
            ),
            format!("G {}", b64("/gone")),
        ];
        let snap = snapshot(&lines, "box");
        assert_eq!(snap.records.len(), 1);
        let record = &snap.records[0];
        assert_eq!(record.host, HostKind::Remote);
        assert!(record.accepts_replies);
        assert_eq!(record.host_name.as_deref(), Some("tmux on box"));
        assert_eq!(record.remote.as_deref(), Some("box"));
        assert_eq!(record.waiting_for.as_deref(), Some("permission prompt"));
        assert!(record.job.is_none());
        assert_eq!(
            snap.transcripts["5a3bef52-775f-4659-8b4b-099b67ea877e"],
            "/home/dev/t.jsonl"
        );
        assert_eq!(
            snap.chunks,
            vec![Chunk {
                path: "/home/dev/t.jsonl".into(),
                offset: 10,
                bytes: b"{}\n".to_vec()
            }]
        );
        assert_eq!(snap.gone, vec!["/gone".to_string()]);
        assert!(registry::record(LINUX.as_bytes(), registry::WINDOWS_PID_DOMAINS).is_none());
        let outside = record_of_host(LINUX, false);
        assert!(!outside.accepts_replies && outside.host_name.as_deref() == Some("box"));
        assert_eq!(outcome(Some(&["O".into()])), None);
        assert_eq!(outcome(Some(&["F waiting".into()])), Some("waiting"));
        assert_eq!(outcome(Some(&["F taken".into()])), Some("tabTaken"));
        assert_eq!(outcome(None), Some("unreachable"));
    }

    fn record_of_host(json: &str, tmux: bool) -> SessionRecord {
        record(json.as_bytes(), "box", tmux).unwrap()
    }

    #[test]
    fn the_state_reads_as_settings_expects_it() {
        let connected = serde_json::to_value(State::Connected {
            has_client: true,
            hooks_installed: false,
            container: None,
        })
        .unwrap();
        assert_eq!(
            connected,
            json!({"state": "connected", "hasClient": true, "hooksInstalled": false})
        );
        let container = serde_json::to_value(State::Connected {
            has_client: true,
            hooks_installed: true,
            container: Some("e9f2".into()),
        })
        .unwrap();
        assert_eq!(
            container,
            json!({"state": "connected", "hasClient": true, "hooksInstalled": true, "container": "e9f2"})
        );
        let gone = serde_json::to_value(State::Disconnected { reason: "x".into() }).unwrap();
        assert_eq!(gone, json!({"state": "disconnected", "reason": "x"}));
        assert_eq!(
            serde_json::to_value(State::Connecting).unwrap(),
            json!({"state": "connecting"})
        );
    }

    #[test]
    fn host_times_move_to_this_clock() {
        let sent = 1_794_045_700.0;
        let offset = clock_offset(sent, sent + 0.2, Some(sent + 3600.1));
        assert!((offset + 3600.0).abs() < 0.001);
        assert_eq!(clock_offset(sent, sent + 0.2, Some(sent + 0.15)), 0.0);
        assert_eq!(clock_offset(sent, sent + 0.2, None), 0.0);
        let lines = vec![
            format!("N {}", ((sent + 3600.1) * 1000.0) as i64),
            format!(
                "R 1128 {} {} - - -",
                STANDARD.encode(LINUX),
                b64("/home/dev/.claude")
            ),
        ];
        let read = snapshot(&lines, "box");
        assert!((read.host_time.unwrap() - (sent + 3600.1)).abs() < 0.01);
        let before = read.records[0].status_updated.unwrap();
        let moved = shifted(read, offset);
        assert!((moved.records[0].status_updated.unwrap() - (before + offset)).abs() < 0.001);
        let line = br#"{"type":"user","timestamp":"2026-11-07T10:00:00.500Z","sessionId":"s"}"#;
        let out: Value = serde_json::from_slice(&shift_line(line, -3600.0)).unwrap();
        assert_eq!(out["timestamp"], "2026-11-07T09:00:00.500Z");
        assert_eq!(out["sessionId"], "s");
        assert_eq!(shift_line(line, 0.4), line.to_vec());
        assert_eq!(shift_line(b"not json", 60.0), b"not json".to_vec());
    }

    #[test]
    fn transcripts_come_in_pieces() {
        let mut tail = Tail::default();
        let (lines, restarted) = tail.take(&Chunk {
            path: "p".into(),
            offset: 0,
            bytes: b"{\"a\":1}\n{\"b\"".to_vec(),
        });
        assert_eq!(lines, vec![b"{\"a\":1}\n".to_vec()]);
        assert!(!restarted && tail.offset == 12);
        let (lines, _) = tail.take(&Chunk {
            path: "p".into(),
            offset: 12,
            bytes: b":2}\n".to_vec(),
        });
        assert_eq!(lines, vec![b"{\"b\":2}\n".to_vec()]);
        let (_, restarted) = tail.take(&Chunk {
            path: "p".into(),
            offset: 0,
            bytes: b"x\n".to_vec(),
        });
        assert!(restarted);
    }

    #[test]
    fn hooks_on_the_host_come_out_as_they_went_in() {
        let app = "com.openbar.island";
        let nc = hook_command(
            &Client::Nc("/usr/bin/nc".into()),
            "/home/d'v/.openbar/a.sock",
            app,
        );
        assert_eq!(
            nc,
            r#"'/usr/bin/nc' -U '/home/d'\''v/.openbar/a.sock' 2>/dev/null; exit 0 # openbar-remote-hook com.openbar.island"#
        );
        let python = hook_command(
            &Client::Python3("/usr/bin/python3".into()),
            "/h/a.sock",
            app,
        );
        assert!(python.starts_with("'/usr/bin/python3' -c 'import socket,sys;"));
        assert!(!marker(app).contains(&installer::marker(app)));

        let original = b"{\n  \"theme\" :   \"dark\"\n}\n".to_vec();
        let installed = installer::installing_marked(
            &parse_settings(Some(&original)).unwrap(),
            &nc,
            &marker(app),
        );
        assert!(installer::is_installed(&installed, &nc));
        let current = serialize(&installed);
        assert_eq!(
            removal(Some(&current), Some(&Backup::File(original.clone())), app).unwrap(),
            Removal::Restore
        );
        let fresh = serialize(&installer::installing_marked(&json!({}), &nc, &marker(app)));
        assert_eq!(
            removal(Some(&fresh), Some(&Backup::None), app).unwrap(),
            Removal::Restore
        );
        let mut edited = installed.clone();
        edited["model"] = json!("opus");
        match removal(
            Some(&serialize(&edited)),
            Some(&Backup::File(original)),
            app,
        )
        .unwrap()
        {
            Removal::Write(data, keep) => {
                let kept: Value = serde_json::from_slice(&data).unwrap();
                assert_eq!(kept["model"], "opus");
                assert!(kept.get("hooks").is_none());
                assert!(!keep);
            }
            Removal::Restore => panic!("an edited file keeps the edit"),
        }
        // Two Openbars on one host: the first out keeps the copy for the last.
        let mac = hook_command(
            &Client::Nc("/usr/bin/nc".into()),
            "/h/b.sock",
            "com.openbar.app",
        );
        let both = installer::installing_marked(&installed, &mac, &marker("com.openbar.app"));
        let backup = Backup::File(b"{\n  \"theme\" :   \"dark\"\n}\n".to_vec());
        match removal(Some(&serialize(&both)), Some(&backup), app).unwrap() {
            Removal::Write(data, keep) => {
                assert!(keep);
                assert_eq!(
                    removal(Some(&data), Some(&backup), "com.openbar.app").unwrap(),
                    Removal::Restore
                );
            }
            Removal::Restore => panic!("another Openbar's hooks are still there"),
        }
        assert!(removal(Some(b"not json"), None, app).is_err());
    }

    #[test]
    fn the_script_is_the_macs() {
        assert!(SCRIPT.contains("ob_agent") && SCRIPT.starts_with("# SPDX-License-Identifier"));
        let decoded = STANDARD
            .decode(preamble("agent").lines().next().unwrap())
            .unwrap();
        assert_eq!(decoded, SCRIPT.replace("\r\n", "\n").as_bytes());
        assert!(!decoded.contains(&b'\r'));
    }

    #[cfg(unix)]
    #[test]
    fn the_probe_and_each_look_say_where_codex_is() {
        let socket = "/home/dev/.codex/app-server-control/app-server-control.sock";
        let info = probe(&[
            format!("H {}", b64("/home/dev")),
            format!("X {}", b64(socket)),
        ])
        .unwrap();
        assert_eq!(info.codex_socket.as_deref(), Some(socket));
        let relative = probe(&[
            format!("H {}", b64("/home/dev")),
            format!("X {}", b64("rel")),
        ])
        .unwrap();
        assert_eq!(relative.codex_socket, None);
        assert!(snapshot(&["X yes".into()], "box").codex_live);
        assert!(!snapshot(&["X no".into()], "box").codex_live);
        assert!(!snapshot(&[], "box").codex_live);
    }

    /// The host script's Codex parts, run by this machine's sh.
    #[cfg(unix)]
    #[test]
    fn the_script_finds_codex_and_bridges_to_it() {
        use std::io::BufRead;
        let home =
            std::env::temp_dir().join(format!("openbar-remote-codex-rs-{}", std::process::id()));
        // A socket's path must be short: CODEX_HOME goes under /tmp.
        let codex = std::path::PathBuf::from(format!("/tmp/obcx-rs-{}", std::process::id()));
        std::fs::create_dir_all(&home).unwrap();
        std::fs::create_dir_all(codex.join("app-server-control")).unwrap();
        let run = |mode: &str, input: &[u8]| -> Vec<String> {
            let mut child = Command::new("/bin/sh")
                .args([
                    "-c",
                    r#"IFS= read -r s; eval "$(printf %s "$s" | base64 -d)""#,
                ])
                .env("HOME", &home)
                .env("CODEX_HOME", &codex)
                .env("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .spawn()
                .unwrap();
            let mut stdin = child.stdin.take().unwrap();
            stdin.write_all(preamble(mode).as_bytes()).unwrap();
            stdin.write_all(input).unwrap();
            drop(stdin);
            let out = child.wait_with_output().unwrap();
            String::from_utf8_lossy(&out.stdout)
                .lines()
                .map(String::from)
                .collect()
        };
        let path = codex.join("app-server-control/app-server-control.sock");
        let info = probe(&run("probe x.sock com.openbar.island", b"")).unwrap();
        assert_eq!(info.codex_socket.as_deref(), path.to_str());
        assert_eq!(
            run("codex", b""),
            ["E codex", "."],
            "no daemon: nothing to join"
        );
        assert!(run("agent", b"snap\nend\n").contains(&"X no".to_string()));
        let listener = std::os::unix::net::UnixListener::bind(&path).unwrap();
        assert!(run("agent", b"snap\nend\n").contains(&"X yes".to_string()));
        // The bridge carries a line there and the answer back.
        let echo = thread::spawn(move || {
            let (stream, _) = listener.accept().unwrap();
            let mut line = String::new();
            BufReader::new(&stream).read_line(&mut line).unwrap();
            (&stream)
                .write_all(format!("echo {line}").as_bytes())
                .unwrap();
        });
        let answer = run("codex", b"hello\n");
        echo.join().unwrap();
        assert_eq!(answer, ["echo hello"]);
        let _ = std::fs::remove_dir_all(&home);
        let _ = std::fs::remove_dir_all(&codex);
    }

    // The script runs on the remote host's /bin/sh, which Windows lacks.
    #[cfg(unix)]
    #[test]
    fn the_script_runs_under_sh() {
        let home = std::env::temp_dir().join(format!("openbar-remote-rs-{}", std::process::id()));
        std::fs::create_dir_all(home.join(".claude")).unwrap();
        let run = |mode: &str, input: &[&str]| -> Vec<String> {
            let mut child = Command::new("/bin/sh")
                .args([
                    "-c",
                    r#"IFS= read -r s; eval "$(printf %s "$s" | base64 -d)""#,
                ])
                .env("HOME", &home)
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .spawn()
                .unwrap();
            let mut text = preamble(mode);
            for line in input {
                text.push_str(line);
                text.push('\n');
            }
            child
                .stdin
                .take()
                .unwrap()
                .write_all(text.as_bytes())
                .unwrap();
            let out = child.wait_with_output().unwrap();
            String::from_utf8_lossy(&out.stdout)
                .lines()
                .map(String::from)
                .collect()
        };
        let lines = run("probe x.sock com.openbar.island", &[]);
        assert_eq!(lines.last().map(String::as_str), Some("."));
        assert_eq!(probe(&lines).unwrap().home, home.to_string_lossy());
        let settings = home.join(".claude/settings.json");
        std::fs::write(&settings, b"{\"theme\":\"dark\"}").unwrap();
        let read = run("read", &[]);
        let sum = read
            .iter()
            .find_map(|l| l.strip_prefix("S "))
            .unwrap()
            .to_string();
        let nc = hook_command(
            &Client::Nc("/usr/bin/nc".into()),
            "/x.sock",
            "com.openbar.island",
        );
        let new = serialize(&installer::installing_marked(
            &json!({"theme": "dark"}),
            &nc,
            &marker("com.openbar.island"),
        ));
        assert_eq!(
            run("install", &[&sum, &STANDARD.encode(&new)])
                .first()
                .map(String::as_str),
            Some("O")
        );
        let sum = run("read", &[])
            .iter()
            .find_map(|l| l.strip_prefix("S ").map(String::from))
            .unwrap();
        assert_eq!(
            run("remove", &["x.sock", &sum, "restore"])
                .first()
                .map(String::as_str),
            Some("O")
        );
        assert_eq!(std::fs::read(&settings).unwrap(), b"{\"theme\":\"dark\"}");
        let _ = std::fs::remove_dir_all(&home);
    }

    /// A container's relay (issue #330), run by this machine's `sh` against
    /// a throwaway home as `docker exec -i` would run it: a hook's event
    /// reaches the sink whole, and the answer is what the hook prints.
    #[cfg(unix)]
    #[test]
    fn a_container_relay_hands_hooks_on_and_answers() {
        use std::io::Write as _;
        let home = std::env::temp_dir().join(format!("openbar-relay-{}", std::process::id()));
        std::fs::create_dir_all(&home).unwrap();
        let mut command = Command::new("/bin/sh");
        command
            .args(["-c", containers::LOADER])
            .env_clear()
            .env("HOME", &home)
            .env("PATH", "/usr/bin:/bin");
        let relay = Arc::new(Ssh::spawn_command(command).unwrap());
        relay.write(&preamble("relay com.openbar.test"));
        assert_eq!(
            relay.answer(Duration::from_secs(5)).unwrap(),
            vec!["HELLO 1"]
        );
        let (tx, rx) = std::sync::mpsc::channel();
        relay_hooks(
            relay.clone(),
            Arc::new(move |connection: crate::hooks::transport::HookConnection| {
                tx.send(connection.payload.clone()).unwrap();
                let _ = connection.reply(b"{\"decision\":\"allow\"}");
            }),
        );
        let hook = containers::hook_path(home.to_str().unwrap(), "com.openbar.test");
        let event = format!(
            "{{\"hook_event_name\":\"PermissionRequest\",\"pad\":\"{}\"}}",
            "x".repeat(70_000)
        );
        let mut child = Command::new("/bin/sh")
            .arg(&hook)
            .env("HOME", &home)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        child
            .stdin
            .take()
            .unwrap()
            .write_all(event.as_bytes())
            .unwrap();
        let printed = child.wait_with_output().unwrap();
        assert_eq!(
            rx.recv_timeout(Duration::from_secs(5)).unwrap(),
            event.as_bytes()
        );
        assert_eq!(printed.stdout, b"{\"decision\":\"allow\"}");
        // The island goes: the relay ends and a hook doesn't wait on it.
        relay.close_input();
        let until = Instant::now() + Duration::from_secs(5);
        while relay.running() && Instant::now() < until {
            thread::sleep(Duration::from_millis(50));
        }
        let started = Instant::now();
        let late = Command::new("/bin/sh")
            .arg(&hook)
            .env("HOME", &home)
            .stdin(Stdio::null())
            .output()
            .unwrap();
        assert!(
            !relay.running() && late.status.success() && started.elapsed() < Duration::from_secs(2)
        );
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn both_kinds_of_hooks_keep_the_copy_for_each_other() {
        let original = b"{\"theme\": \"dark\"}\n".to_vec();
        let ssh = hook_command(
            &Client::Nc("/usr/bin/nc".into()),
            "/home/n/.openbar/a.sock",
            "app",
        );
        let inside = containers::hook_command("/home/n", "app");
        let both = installer::installing_marked(
            &installer::installing_marked(
                &parse_settings(Some(&original)).unwrap(),
                &ssh,
                &marker("app"),
            ),
            &inside,
            &containers::marker("app"),
        );
        let data = serialize(&both);
        let backup = Backup::File(original.clone());
        assert!(matches!(
            removal_marked(Some(&data), Some(&backup), &containers::marker("app")),
            Ok(Removal::Write(_, true))
        ));
        assert!(matches!(
            removal(Some(&data), Some(&backup), "app"),
            Ok(Removal::Write(_, true))
        ));
        // A WSL distribution's are a third kind (#657).
        let there = hook_command(&Client::WslRelay, "/home/n/.openbar/a.sock", "app");
        assert!(
            there.ends_with("; exit 0 # openbar-wsl-hook app"),
            "{there}"
        );
        let wsl = serialize(&installer::installing_marked(
            &both,
            &there,
            &wsl::marker("app"),
        ));
        for marker in [marker("app"), containers::marker("app"), wsl::marker("app")] {
            assert!(matches!(
                removal_marked(Some(&wsl), Some(&backup), &marker),
                Ok(Removal::Write(_, true))
            ));
        }
        let alone = serialize(&installer::installing_marked(
            &parse_settings(Some(&original)).unwrap(),
            &there,
            &wsl::marker("app"),
        ));
        assert_eq!(
            removal_marked(Some(&alone), Some(&backup), &wsl::marker("app")),
            Ok(Removal::Restore)
        );
        let only = serialize(&installer::installing_marked(
            &parse_settings(Some(&original)).unwrap(),
            &inside,
            &containers::marker("app"),
        ));
        assert_eq!(
            removal_marked(Some(&only), Some(&backup), &containers::marker("app")),
            Ok(Removal::Restore)
        );
        assert_eq!(
            hook_command(&Client::Relay, "/home/n/.openbar/app.sock", "app"),
            inside
        );
    }

    // MARK: WSL (issue #657)

    /// A stand-in for `wsl.exe`: lists what `running` holds, notes each time
    /// someone goes in, and answers the agent's requests with `look`.
    #[cfg(target_os = "linux")]
    struct FakeWsl(std::path::PathBuf);

    #[cfg(target_os = "linux")]
    impl FakeWsl {
        fn new(name: &str) -> FakeWsl {
            let dir = std::env::temp_dir().join(format!("openbar-{name}-{}", std::process::id()));
            crate::linux::command::fake_program(
                &dir,
                "wsl",
                &format!(
                    r#"cd '{}' || exit 1
case "$*" in
"--list --running --quiet") cat running; exit 0 ;;
esac
echo "$*" | head -n 1 | cut -c 1-60 >> entered
IFS= read -r script
IFS= read -r mode
case $mode in
probe*) printf 'H %s\nU Linux\nI yes\n.\n' L2hvbWUvYWRh; exit 0 ;;
agent*) echo $$ >> agents ;;
esac
printf 'HELLO 1\n.\n'
while IFS= read -r line; do
    case $line in end) cat look; echo . ;; esac
done
"#,
                    dir.display()
                ),
            );
            let fake = FakeWsl(dir);
            fake.put("running", "");
            fake.put("look", "L no\n");
            fake
        }

        fn put(&self, file: &str, text: &str) {
            // Renamed into place, so no reader sees half of it.
            std::fs::write(self.0.join("new"), text).unwrap();
            std::fs::rename(self.0.join("new"), self.0.join(file)).unwrap();
        }

        fn lines(&self, file: &str) -> Vec<String> {
            std::fs::read_to_string(self.0.join(file))
                .unwrap_or_default()
                .lines()
                .map(String::from)
                .collect()
        }
    }

    #[cfg(target_os = "linux")]
    impl Drop for FakeWsl {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    /// The link through its whole life: it never goes into a distribution
    /// that doesn't run, comes back after a broken connection, takes a
    /// `wsl --shutdown` for no failure, and lets an unused one sleep.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_wsl_link_follows_its_distribution_and_lets_it_sleep() {
        let fake = FakeWsl::new("wsl-link");
        let held = Arc::new(Mutex::new(wsl::Held::No));
        let tab = held.clone();
        let tool = wsl::Tool {
            program: fake.0.join("wsl"),
            held: Arc::new(move |_: &str| *tab.lock().unwrap()),
            beat: Duration::from_millis(20),
            rest: Duration::from_millis(60),
            patience: Duration::from_millis(100),
        };
        let states = Arc::new(Mutex::new(Vec::new()));
        let seen = states.clone();
        let target = wsl::Target {
            name: "Ubuntu".into(),
            user: None,
        };
        let link = Link::start_wsl(
            target,
            tool,
            "com.openbar.test",
            Arc::new(|_| {}),
            |_, _| {},
            move |_, state| seen.lock().unwrap().push(state.clone()),
        );
        let reaches = |what: &str, wanted: fn(&State) -> bool| {
            let until = Instant::now() + Duration::from_secs(20);
            while !wanted(&link.state.lock().unwrap()) {
                assert!(
                    Instant::now() < until,
                    "{what}: {:?}",
                    states.lock().unwrap()
                );
                thread::sleep(Duration::from_millis(10));
            }
        };
        let connected: fn(&State) -> bool = |s| {
            matches!(
                s,
                State::Connected {
                    hooks_installed: true,
                    ..
                }
            )
        };
        let asleep: fn(&State) -> bool = |s| matches!(s, State::NotRunning { .. });
        let resting: fn(&State) -> bool = |s| matches!(s, State::Resting { .. });

        reaches("a stopped one", asleep);
        // Even with a tab's wsl.exe still there, it isn't started.
        *held.lock().unwrap() = wsl::Held::Yes;
        thread::sleep(Duration::from_millis(200));
        assert_eq!(
            fake.lines("entered"),
            [""; 0],
            "a stopped one is never entered"
        );
        *held.lock().unwrap() = wsl::Held::No;

        // It starts, with an agent at work in it.
        fake.put("look", "L yes\n");
        fake.put("running", "Ubuntu\r\nDebian\r\n");
        reaches("a started one", connected);
        assert!(link.has_relay() && link.marker().starts_with(wsl::ANY_MARKER));
        assert!(
            fake.lines("entered")
                .iter()
                .all(|l| l.starts_with("-d Ubuntu --exec sh -c"))
        );

        // The connection breaks while it still runs: it comes back.
        let first = fake.lines("agents");
        assert_eq!(first.len(), 1);
        let kill = |pid: &str| {
            assert!(Command::new("kill").arg(pid).status().unwrap().success());
        };
        kill(&first[0]);
        let until = Instant::now() + Duration::from_secs(20);
        while fake.lines("agents").len() < 2 {
            assert!(Instant::now() < until, "{:?}", states.lock().unwrap());
            thread::sleep(Duration::from_millis(10));
        }
        reaches("a broken connection", connected);

        // `wsl --shutdown`: gone without a failure to show.
        states.lock().unwrap().clear();
        fake.put("running", "");
        kill(&fake.lines("agents")[1]);
        reaches("a shut down one", asleep);
        assert!(
            !states
                .lock()
                .unwrap()
                .iter()
                .any(|s| matches!(s, State::Disconnected { .. })),
            "{:?}",
            states.lock().unwrap()
        );

        // Started again with nobody in it: looked at once, then left alone.
        fake.put("look", "L no\n");
        fake.put("running", "Ubuntu\n");
        reaches("an unused one", resting);
        let entered = fake.lines("entered").len();
        thread::sleep(Duration::from_millis(400));
        assert_eq!(fake.lines("entered").len(), entered, "it may sleep now");

        // A tab opens: looked at again, and let go once that closes.
        *held.lock().unwrap() = wsl::Held::Yes;
        reaches("an open tab", connected);
        *held.lock().unwrap() = wsl::Held::No;
        reaches("a closed tab", resting);

        // A tab nobody can ask where it is: looked at now and then, and the
        // distribution is left alone in between.
        states.lock().unwrap().clear();
        *held.lock().unwrap() = wsl::Held::Unsure;
        reaches("an elevated tab", connected);
        reaches("nobody behind it", resting);
        link.stop();
    }

    #[cfg(unix)]
    #[test]
    fn a_link_that_ends_by_itself_is_not_killed() {
        let run = |script: &str| {
            Command::new("/bin/sh")
                .args(["-c", script])
                .stdin(Stdio::null())
                .spawn()
                .unwrap()
        };
        let code = |status: Option<std::process::ExitStatus>| status.and_then(|s| s.code());
        assert_eq!(code(end(&mut run("sleep 0.3; exit 7"), true)), Some(7));
        let started = Instant::now();
        assert_eq!(code(end(&mut run("exec sleep 30"), false)), None);
        assert!(started.elapsed() < Duration::from_secs(1));
        assert_eq!(code(end(&mut run("exec sleep 30"), true)), None);
        assert!(started.elapsed() < Duration::from_secs(10));
    }

    /// What the script says of a distribution, run by this machine's `sh`
    /// with a throwaway home and a stand-in `claude` of its own.
    #[cfg(target_os = "linux")]
    #[test]
    fn the_script_looks_at_a_wsl_distribution() {
        use std::io::Write as _;
        let home = std::env::temp_dir().join(format!("openbar-wsl-home-{}", std::process::id()));
        let other = home.join("elsewhere");
        std::fs::create_dir_all(other.join("sessions")).unwrap();
        // A `claude` that only sleeps, its settings folder set to another place.
        let program = home.join("claude");
        std::fs::copy("/bin/sleep", &program).unwrap();
        let mut claude = Command::new(&program)
            .arg("60")
            .env_clear()
            .env("CLAUDE_CONFIG_DIR", &other)
            .stdin(Stdio::null())
            .spawn()
            .unwrap();
        let pid = claude.id();
        let domain = std::fs::read_link("/proc/self/ns/pid").unwrap();
        let record = |id: &str, domain: &str| {
            format!(
                r#"{{"pid":{pid},"sessionId":"{id}","cwd":"/mnt/c/app","startedAt":1,"status":"idle","pidDomain":"linux:{domain}"}}"#
            )
        };
        let file = other.join(format!("sessions/{pid}.json"));
        std::fs::write(&file, record("mine", domain.to_str().unwrap())).unwrap();
        let run = |mode: &str, input: &str| -> Vec<String> {
            let mut child = Command::new("/bin/sh")
                .args(["-c", containers::LOADER])
                .env_clear()
                .env("HOME", &home)
                .env("PATH", "/usr/bin:/bin")
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .spawn()
                .unwrap();
            let mut stdin = child.stdin.take().unwrap();
            stdin.write_all(preamble(mode).as_bytes()).unwrap();
            stdin.write_all(input.as_bytes()).unwrap();
            drop(stdin);
            let out = child.wait_with_output().unwrap();
            String::from_utf8_lossy(&out.stdout)
                .lines()
                .map(String::from)
                .collect()
        };
        let named = |lines: &[String], id: &str| {
            snapshot(lines, "wsl::Ubuntu")
                .records
                .iter()
                .any(|r| r.session_id == id)
        };
        let look = run("agent wsl", "snap\nend\n");
        assert!(
            look.iter().any(|l| l == "L yes" || l == "L no") && named(&look, "mine"),
            "{look:?}"
        );
        assert!(
            !named(&run("agent", "snap\nend\n"), "mine"),
            "a host's look stays in the home folders"
        );
        // Another distribution's record in a folder both share.
        std::fs::write(&file, record("theirs", "pid:[1]")).unwrap();
        assert!(!named(&run("agent wsl", "snap\nend\n"), "theirs"));
        // Sessions that aren't there, and one with no terminal to name.
        std::fs::write(&file, record("mine", domain.to_str().unwrap())).unwrap();
        let title = b64("mark");
        for request in [
            format!("waiting {pid} nobody\n"),
            format!("mark {pid} nobody {title}\n"),
            format!("mark {pid} mine {title}\n"),
            format!("markcodex nothread {} {title}\n", b64("/nowhere")),
        ] {
            let said = run("agent wsl", &format!("snap\nend\n{request}"));
            assert!(
                said.ends_with(&["F unreachable".to_string(), ".".to_string()]),
                "{request}{said:?}"
            );
        }
        let _ = claude.kill();
        let _ = claude.wait();
        let probed = probe(&run("probe x com.openbar.island wsl", "")).unwrap();
        assert!(!probed.hooks_installed && probed.home == home.to_string_lossy());
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn a_wsl_look_says_where_each_session_is() {
        let record = |id: &str| {
            format!(
                "R 7 {} - - - -",
                b64(&format!(
                    r#"{{"pid":7,"sessionId":"{id}","cwd":"/home/ada","startedAt":1,"status":"idle"}}"#
                ))
            )
        };
        let lines = [
            record("tab"),
            format!("P tab {} -", b64("/dev/pts/3")),
            record("code"),
            format!("P code {} vscode", b64("/dev/pts/4")),
            record("none"),
            format!("P none {} -", b64("")),
            "L yes".into(),
            format!("O {}", b64("root")),
        ];
        let snap = snapshot(&lines, "wsl::Ubuntu");
        assert!(snap.busy);
        assert_eq!(snap.users, ["root"]);
        let of = |id: &str| snap.records.iter().find(|r| r.session_id == id).unwrap();
        assert!(of("tab").accepts_replies);
        assert_eq!(of("tab").host_name.as_deref(), Some("Ubuntu"));
        assert!(!of("code").accepts_replies);
        assert_eq!(of("code").host_name.as_deref(), Some("VS Code"));
        assert!(!of("none").accepts_replies);
        assert_eq!(snap.places["tab"].tty.as_deref(), Some("/dev/pts/3"));
    }

    #[test]
    fn a_terminal_without_a_tab_says_what_it_is_in() {
        let said = |line: &str| unnamed(Some(&[line.to_string()]));
        assert_eq!(said("O"), None);
        assert_eq!(
            said(&format!("F detached {} %3", b64("/tmp/tmux-1000/default"))),
            Some(Unnamed::Detached(
                "/tmp/tmux-1000/default".into(),
                "%3".into()
            ))
        );
        assert_eq!(
            said("F editor cursor"),
            Some(Unnamed::Editor("cursor".into()))
        );
        assert_eq!(said("F waiting"), Some(Unnamed::Refused("waiting")));
        assert_eq!(unnamed(None), Some(Unnamed::Refused("unreachable")));
    }

    #[test]
    fn a_stopped_distribution_reads_as_settings_expects_it() {
        let value = |state: State| serde_json::to_value(state).unwrap();
        assert_eq!(
            value(State::NotRunning {
                hooks_installed: Some(true)
            }),
            json!({"state": "notRunning", "hooksInstalled": true})
        );
        assert_eq!(
            value(State::Resting {
                hooks_installed: None
            }),
            json!({"state": "resting"})
        );
    }
}
