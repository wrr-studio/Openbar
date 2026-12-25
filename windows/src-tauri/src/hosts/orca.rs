// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! A session in a terminal of Orca (#570), on Linux and Windows. Orca
//! (stablyai/orca) is a desktop app that runs coding agents side by side,
//! each in a git worktree of its own, in terminal tabs it splits into panes.
//!
//! Every terminal Orca starts gets `TERM_PROGRAM=Orca`, the terminal's handle
//! (`ORCA_TERMINAL_HANDLE`, `term_…`) and the app's data folder
//! (`ORCA_USER_DATA_PATH`). Orca runs its terminals from a daemon of its own,
//! detached from the app so they outlive a restart: the app is no ancestor of
//! the session, so the variables, and the app's own answer about the handle,
//! are what make the terminal the session's.
//!
//! Orca is reached through the API its own `orca` CLI uses: the app writes
//! `orca-runtime.json` in its data folder, naming its socket (a unix socket,
//! or a named pipe on Windows), its pid and a token, and takes one JSON
//! request per line (`{"id","authToken","method","params"}`), answering one
//! line per request, keep-alive lines aside. `terminal.send` writes into the
//! terminal as typed without moving the focus, `terminal.focus` switches
//! Orca's window to the terminal's worktree, tab and pane.
//!
//! Orca also runs agents without a terminal, in its agent chat and for its
//! bots (#630). Such a session has no handle: Orca names the chat
//! (`ORCA_AGENT_SESSION_ID`) and marks it (`ORCA_STRUCTURED_SESSION=1`), and
//! the same API takes a message for it (`agentSession.send`), stops its turn
//! (`agentSession.cancel`) and selects its tab (`agentSession.reveal`). Its
//! approvals and questions aren't answered there: Orca takes those answers
//! from a person in its own window or phone app only, and the agent's hooks,
//! which run in a chat too, carry the island's.

// Orca is reached on Linux and Windows; elsewhere the module only builds.
#![cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]

use std::collections::HashMap;

use crate::hosts::wezterm::Step;

/// The variables an Orca terminal is told by.
pub const PROGRAM: &str = "TERM_PROGRAM";
pub const HANDLE: &str = "ORCA_TERMINAL_HANDLE";
pub const USER_DATA: &str = "ORCA_USER_DATA_PATH";
/// The ones an agent chat is told by (#630).
pub const CHAT: &str = "ORCA_AGENT_SESSION_ID";
pub const STRUCTURED: &str = "ORCA_STRUCTURED_SESSION";
pub const VARIABLES: [&str; 5] = [PROGRAM, HANDLE, USER_DATA, CHAT, STRUCTURED];

/// Orca's name for itself in `TERM_PROGRAM`.
pub const NAME: &str = "Orca";

/// The file in Orca's data folder that names its socket.
const METADATA: &str = "orca-runtime.json";

/// The terminal a session's environment names: its handle, and the data
/// folder of the Orca that runs it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Terminal {
    pub handle: String,
    pub user_data: String,
}

/// The terminal the environment names, when it names it well.
pub fn terminal_of(environment: &HashMap<String, String>) -> Option<Terminal> {
    terminal_with(environment, default_user_data)
}

/// `terminal_of` with Orca's default data folder given, for tests.
pub fn terminal_with(
    environment: &HashMap<String, String>,
    default: impl Fn() -> Option<String>,
) -> Option<Terminal> {
    let handle = environment.get(HANDLE)?.trim();
    if !is_handle(handle) {
        return None;
    }
    let named = user_data_in(environment);
    let user_data = match environment.get(PROGRAM).map(String::as_str) {
        Some(NAME) => named.or_else(default)?,
        // Orca takes its name out of a pane it runs Claude Agent Teams in
        // (#630); the handle and the folder it names itself still tell.
        None | Some("") => named?,
        Some(_) => return None,
    };
    Some(Terminal {
        handle: handle.to_owned(),
        user_data,
    })
}

/// The data folder the environment names, when it is a whole path.
fn user_data_in(environment: &HashMap<String, String>) -> Option<String> {
    environment
        .get(USER_DATA)
        .map(|path| path.trim().to_owned())
        .filter(|path| is_absolute(path) && !path.contains('\n'))
}

/// An agent chat or a bot's session (#630): Orca's id for it, and the data
/// folder of the Orca that runs it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Chat {
    pub session: String,
    pub user_data: String,
}

/// The chat the environment names, when it names it well. Looked at before
/// the terminal: a bot's worker has a handle too, which is no pane's.
pub fn chat_of(environment: &HashMap<String, String>) -> Option<Chat> {
    if environment.get(STRUCTURED).map(|mark| mark.trim()) != Some("1") {
        return None;
    }
    let session = environment.get(CHAT)?.trim();
    is_chat_id(session).then_some(())?;
    Some(Chat {
        session: session.to_owned(),
        user_data: user_data_in(environment)?,
    })
}

/// Orca's own rule for the id of an agent session.
fn is_chat_id(id: &str) -> bool {
    (8..=128).contains(&id.len())
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// The folder Orca gives a chat for its scratch files, by name: Codex writes
/// it in the first line of the chat's rollout.
pub fn scratch_name(session: &str) -> String {
    sha256(session)[..32].to_owned()
}

fn sha256(text: &str) -> String {
    use sha2::{Digest, Sha256};
    Sha256::digest(text.as_bytes())
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

/// Whether the session is the agent Orca runs for the chat (`above`: the
/// programs over the session, nearest first): Orca is above it with no other
/// agent between. A `claude` the chat's agent started keeps the chat's
/// variables but isn't the chat, and a reply to it mustn't go to that agent;
/// one it left in the background has no agent above it, and no Orca either
/// (but see `left_behind`).
pub fn runs_the_chat(
    above: impl IntoIterator<Item = (String, Option<std::path::PathBuf>)>,
) -> bool {
    for (name, path) in above {
        let name = name.to_ascii_lowercase();
        let name = name.trim_end_matches(".exe");
        // Orca starts its agents through `orca-provider-exec`, a name Linux
        // cuts at 15 letters.
        if is_orca_program(name) || name == "orca" || name.starts_with("orca-provider") {
            return true;
        }
        if matches!(name, "claude" | "codex")
            // Claude Code's own installer names the program by its version.
            || path.is_some_and(|path| {
                let path = path.to_string_lossy().replace('\\', "/");
                path.contains("/claude/versions/")
            })
        {
            return false;
        }
    }
    false
}

/// Whether the session was left behind by the chat's agent and taken in by
/// Orca's launcher, as Linux has it (`chain`: the session and the programs
/// over it, nearest first, with their start in seconds). The launcher starts
/// its one agent as it starts itself; what it takes in later began later.
pub fn left_behind(chain: impl IntoIterator<Item = (String, Option<f64>)>) -> bool {
    let mut under = None;
    for (name, started) in chain {
        if name.starts_with("orca-provider") {
            return matches!((under, started), (Some(under), Some(started)) if under - started > 1.0);
        }
        under = started;
    }
    false
}

/// Whether Orca takes messages for the chat from outside: a bot's seat in a
/// group room answers the room, and Orca refuses one sent to it alone.
pub fn takes_messages(session: &str) -> bool {
    !session.starts_with("bot-group-")
}

/// `term_` and Orca's id for the terminal (a UUID, or hex).
pub fn is_handle(handle: &str) -> bool {
    handle.strip_prefix("term_").is_some_and(|id| {
        (1..=128).contains(&id.len())
            && id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    })
}

fn is_absolute(path: &str) -> bool {
    if cfg!(windows) {
        let bytes = path.as_bytes();
        bytes.len() >= 3
            && bytes[0].is_ascii_alphabetic()
            && bytes[1] == b':'
            && (bytes[2] == b'\\' || bytes[2] == b'/')
    } else {
        path.starts_with('/')
    }
}

/// Orca's data folder when the terminal doesn't name one: Electron's
/// (`%APPDATA%\orca`, `$XDG_CONFIG_HOME/orca` or `~/.config/orca`).
pub fn default_user_data() -> Option<String> {
    #[cfg(windows)]
    {
        let app_data = std::env::var("APPDATA").ok().filter(|p| is_absolute(p))?;
        Some(format!("{}\\orca", app_data.trim_end_matches('\\')))
    }
    #[cfg(not(windows))]
    {
        let config = std::env::var("XDG_CONFIG_HOME")
            .ok()
            .filter(|p| is_absolute(p))
            .or_else(|| {
                std::env::var("HOME")
                    .ok()
                    .filter(|p| is_absolute(p))
                    .map(|home| format!("{}/.config", home.trim_end_matches('/')))
            })?;
        Some(format!("{}/orca", config.trim_end_matches('/')))
    }
}

/// The running Orca, as its `orca-runtime.json` names it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Runtime {
    /// The socket's path, or the pipe's name (`\\.\pipe\…`).
    pub endpoint: String,
    pub token: String,
    /// The app's process, which serves the socket and owns its windows.
    pub pid: u32,
}

/// Reads `orca-runtime.json`: a unix socket or a named pipe among its
/// transports (or the single `transport` of an older Orca), with a token.
pub fn parse_runtime(json: &str) -> Option<Runtime> {
    let metadata: serde_json::Value = serde_json::from_str(json).ok()?;
    let wanted = if cfg!(windows) { "named-pipe" } else { "unix" };
    let fits = |transport: &serde_json::Value| {
        transport.get("kind").and_then(|k| k.as_str()) == Some(wanted)
            && transport
                .get("endpoint")
                .and_then(|e| e.as_str())
                .is_some_and(|e| !e.is_empty())
    };
    let transport = match metadata.get("transports").and_then(|t| t.as_array()) {
        Some(transports) => transports.iter().find(|t| fits(t))?,
        None => metadata.get("transport").filter(|t| fits(t))?,
    };
    let endpoint = transport.get("endpoint")?.as_str()?.to_owned();
    let token = metadata.get("authToken")?.as_str()?.to_owned();
    let pid = u32::try_from(metadata.get("pid")?.as_u64()?).ok()?;
    if token.is_empty() || pid == 0 || endpoint.contains('\n') {
        return None;
    }
    Some(Runtime {
        endpoint,
        token,
        pid,
    })
}

/// The Orca that runs the terminal or the chat, from its data folder.
pub fn runtime(user_data: &str) -> Option<Runtime> {
    let path = std::path::Path::new(user_data).join(METADATA);
    if !own_file(&path) {
        return None;
    }
    // No more than such a file can be.
    let mut json = String::new();
    std::io::Read::read_to_string(
        &mut std::io::Read::take(std::fs::File::open(&path).ok()?, 64 << 10),
        &mut json,
    )
    .ok()?;
    parse_runtime(&json)
}

/// A plain file of this user's, never a link the environment could point at.
#[cfg(unix)]
fn own_file(path: &std::path::Path) -> bool {
    use std::os::unix::fs::MetadataExt;
    std::fs::symlink_metadata(path)
        .is_ok_and(|meta| meta.is_file() && meta.uid() == unsafe { libc::getuid() })
}

#[cfg(not(unix))]
fn own_file(path: &std::path::Path) -> bool {
    std::fs::symlink_metadata(path).is_ok_and(|meta| meta.is_file())
}

/// The request line for `method`, with the token Orca asks of its callers.
fn request_line(runtime: &Runtime, id: &str, method: &str, params: serde_json::Value) -> String {
    let mut line = serde_json::json!({
        "id": id,
        "authToken": runtime.token,
        "method": method,
        "params": params,
    })
    .to_string();
    line.push('\n');
    line
}

/// What an answer line says: Orca keeps the connection alive, did it (its
/// `result`), or refused it.
#[derive(Debug, PartialEq)]
pub enum Line {
    KeepAlive,
    Done(serde_json::Value),
    Refused,
}

/// Reads one line of Orca's for request `id`; a line for another request
/// is no answer to this one.
pub fn read_line(line: &str, id: &str) -> Line {
    let Ok(frame) = serde_json::from_str::<serde_json::Value>(line) else {
        return Line::Refused;
    };
    if frame.get("_keepalive").and_then(|k| k.as_bool()) == Some(true) {
        return Line::KeepAlive;
    }
    if frame.get("id").and_then(|i| i.as_str()) != Some(id)
        || frame.get("ok").and_then(|ok| ok.as_bool()) != Some(true)
    {
        return Line::Refused;
    }
    Line::Done(
        frame
            .get("result")
            .cloned()
            .unwrap_or(serde_json::Value::Null),
    )
}

/// Why a request got no result.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    /// It never reached Orca, or Orca said no: nothing was done.
    Refused,
    /// It went out and no answer came: Orca may have done it.
    Unanswered,
}

/// Reads answer lines until the one for `id`.
fn answer(
    reader: &mut impl std::io::BufRead,
    id: &str,
    deadline: std::time::Instant,
) -> Result<serde_json::Value, Failure> {
    let mut read = 0usize;
    while std::time::Instant::now() < deadline && read < 8 << 20 {
        let mut line = String::new();
        let count = reader
            .read_line(&mut line)
            .map_err(|_| Failure::Unanswered)?;
        if count == 0 {
            return Err(Failure::Unanswered);
        }
        read += count;
        if line.trim().is_empty() {
            continue;
        }
        match read_line(line.trim_end(), id) {
            Line::KeepAlive => continue,
            Line::Done(result) => return Ok(result),
            Line::Refused => return Err(Failure::Refused),
        }
    }
    Err(Failure::Unanswered)
}

fn request_id() -> String {
    use std::sync::atomic::{AtomicU64, Ordering};
    static NEXT: AtomicU64 = AtomicU64::new(1);
    format!(
        "openbar-{}-{}",
        std::process::id(),
        NEXT.fetch_add(1, Ordering::Relaxed)
    )
}

/// Sends one request and gives its answer's result, None when there is none.
pub fn request(
    runtime: &Runtime,
    method: &str,
    params: serde_json::Value,
    timeout: std::time::Duration,
) -> Option<serde_json::Value> {
    exchange(runtime, method, params, timeout).ok()
}

/// Sends one request and reads its answer's result. Only a socket of this
/// user's is written to, the token never to anything else.
#[cfg(target_os = "linux")]
fn exchange(
    runtime: &Runtime,
    method: &str,
    params: serde_json::Value,
    timeout: std::time::Duration,
) -> Result<serde_json::Value, Failure> {
    use std::io::{BufReader, Write};
    if !crate::hosts::herdr::own_socket(&runtime.endpoint) {
        return Err(Failure::Refused);
    }
    let mut stream = std::os::unix::net::UnixStream::connect(&runtime.endpoint)
        .and_then(|stream| {
            stream.set_read_timeout(Some(timeout))?;
            stream.set_write_timeout(Some(timeout))?;
            Ok(stream)
        })
        .map_err(|_| Failure::Refused)?;
    let id = request_id();
    // A line cut short is no request: Orca does nothing with it.
    stream
        .write_all(request_line(runtime, &id, method, params).as_bytes())
        .map_err(|_| Failure::Refused)?;
    let deadline = std::time::Instant::now() + timeout;
    answer(&mut BufReader::new(stream), &id, deadline)
}

/// Sends one request over Orca's named pipe and reads its answer's result.
/// Only a pipe the app named in the file serves, and whose program is
/// Orca's, is written to: another process could have opened one of the
/// same name first, and the token goes with the request.
#[cfg(windows)]
fn exchange(
    runtime: &Runtime,
    method: &str,
    params: serde_json::Value,
    timeout: std::time::Duration,
) -> Result<serde_json::Value, Failure> {
    use std::io::{BufReader, Write};
    use std::os::windows::io::{FromRawHandle, RawHandle};
    use windows::Win32::Storage::FileSystem::{
        CreateFileW, FILE_FLAGS_AND_ATTRIBUTES, FILE_GENERIC_READ, FILE_GENERIC_WRITE,
        FILE_SHARE_NONE, OPEN_EXISTING, SECURITY_IDENTIFICATION, SECURITY_SQOS_PRESENT,
    };
    use windows::Win32::System::Pipes::GetNamedPipeServerProcessId;
    use windows::core::{HSTRING, PCWSTR};
    if !runtime.endpoint.starts_with(r"\\.\pipe\") || !is_orca(runtime.pid) {
        return Err(Failure::Refused);
    }
    let name = HSTRING::from(runtime.endpoint.as_str());
    let handle = unsafe {
        CreateFileW(
            PCWSTR(name.as_ptr()),
            FILE_GENERIC_READ.0 | FILE_GENERIC_WRITE.0,
            FILE_SHARE_NONE,
            None,
            OPEN_EXISTING,
            // Orca learns who connected but can't act as them.
            FILE_FLAGS_AND_ATTRIBUTES(SECURITY_SQOS_PRESENT.0 | SECURITY_IDENTIFICATION.0),
            None,
        )
    }
    .map_err(|_| Failure::Refused)?;
    // Owned from here on: the handle closes when the file drops.
    let pipe = unsafe { std::fs::File::from_raw_handle(handle.0 as RawHandle) };
    let mut served_by = 0;
    if unsafe { GetNamedPipeServerProcessId(handle, &mut served_by) }.is_err()
        || served_by != runtime.pid
    {
        return Err(Failure::Refused);
    }
    let id = request_id();
    let line = request_line(runtime, &id, method, params);
    let deadline = std::time::Instant::now() + timeout;
    // A pipe has no timeouts of its own: the exchange runs on a thread of its
    // own, and an app that never answers leaves only that thread waiting.
    let (done, result) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let mut pipe = pipe;
        let result = pipe
            .write_all(line.as_bytes())
            .map_err(|_| Failure::Refused)
            .and_then(|_| answer(&mut BufReader::new(pipe), &id, deadline));
        let _ = done.send(result);
    });
    result
        .recv_timeout(timeout)
        .unwrap_or(Err(Failure::Unanswered))
}

#[cfg(not(any(target_os = "linux", windows)))]
fn exchange(
    _runtime: &Runtime,
    _method: &str,
    _params: serde_json::Value,
    _timeout: std::time::Duration,
) -> Result<serde_json::Value, Failure> {
    Err(Failure::Refused)
}

/// Whether process `pid` runs Orca's program (`Orca.exe`, `orca-ide`).
#[cfg_attr(not(windows), allow(dead_code))]
pub fn is_orca(pid: u32) -> bool {
    crate::hosts::process::image_path(pid)
        .as_deref()
        .and_then(|path| path.file_stem())
        .and_then(|stem| stem.to_str())
        .is_some_and(is_orca_program)
}

/// Orca's program by its name without ".exe". Not `orca` alone on Linux:
/// that is GNOME's screen reader.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn is_orca_program(stem: &str) -> bool {
    if cfg!(windows) {
        stem.eq_ignore_ascii_case("orca")
    } else {
        stem == "orca-ide" || stem == "Orca"
    }
}

const WAIT: std::time::Duration = std::time::Duration::from_secs(3);

/// The running Orca and its answer about the terminal: its worktree, when
/// Orca still has it.
pub struct Reached {
    pub runtime: Runtime,
    pub worktree: Option<String>,
}

/// The Orca that runs the terminal, once it says it has it.
pub fn reach(terminal: &Terminal) -> Option<Reached> {
    let runtime = runtime(&terminal.user_data)?;
    let shown = request(
        &runtime,
        "terminal.show",
        serde_json::json!({ "terminal": terminal.handle }),
        WAIT,
    )?;
    let worktree = shown
        .get("terminal")
        .and_then(|t| t.get("worktreeId"))
        .and_then(|w| w.as_str())
        .map(str::to_owned);
    Some(Reached { runtime, worktree })
}

/// Writes `text` into the terminal as typed, Return pressed after it when
/// `enter`. Accepted only when Orca says it wrote it.
fn write(runtime: &Runtime, handle: &str, text: &str, enter: bool, interrupt: bool) -> bool {
    let mut params = serde_json::json!({ "terminal": handle });
    if !text.is_empty() {
        params["text"] = serde_json::Value::String(text.to_owned());
    }
    if enter {
        params["enter"] = serde_json::Value::Bool(true);
    }
    if interrupt {
        params["interrupt"] = serde_json::Value::Bool(true);
    }
    request(runtime, "terminal.send", params, WAIT)
        .and_then(|result| {
            result
                .get("send")
                .and_then(|s| s.get("accepted"))
                .and_then(|a| a.as_bool())
        })
        .unwrap_or(false)
}

/// A paste as a terminal makes it: bracketed, so line breaks stay text.
/// Orca writes what it is given as typed.
pub fn bracketed(text: &str) -> String {
    format!("\u{1b}[200~{text}\u{1b}[201~")
}

/// Types the reply into the terminal, whichever tab is in front: each image
/// path and the text a bracketed paste (plain keys when `plain`, for agents
/// whose terminal UI reads a console's keys), then Return. Err when Orca or
/// the terminal is gone, or when `may_return` says no right before the
/// Return (#497).
pub fn send(
    terminal: &Terminal,
    text: &str,
    images: &[String],
    plain: bool,
    may_return: &dyn Fn() -> bool,
) -> Result<(), ()> {
    let runtime = runtime(&terminal.user_data).ok_or(())?;
    for step in crate::hosts::wezterm::steps(text, images) {
        match step {
            Step::Paste(content) => {
                let content = if plain { content } else { bracketed(&content) };
                if !write(&runtime, &terminal.handle, &content, false, false) {
                    return Err(());
                }
            }
            Step::Wait(ms) => std::thread::sleep(std::time::Duration::from_millis(ms)),
            Step::Enter => {
                if !may_return() || !write(&runtime, &terminal.handle, "", true, false) {
                    return Err(());
                }
            }
        }
    }
    Ok(())
}

/// Presses keys in the terminal: `bytes` as a terminal sends them, Return
/// by itself, or Ctrl-C.
pub fn keys(terminal: &Terminal, bytes: &str, enter: bool, interrupt: bool) -> Result<(), ()> {
    let runtime = runtime(&terminal.user_data).ok_or(())?;
    write(&runtime, &terminal.handle, bytes, enter, interrupt)
        .then_some(())
        .ok_or(())
}

/// Switches Orca's window to the terminal (its worktree, tab and pane) and
/// gives Orca's process, whose window comes forward next. None when Orca
/// doesn't have the terminal.
pub fn focus(terminal: &Terminal) -> Option<u32> {
    let reached = reach(terminal)?;
    request(
        &reached.runtime,
        "terminal.focus",
        serde_json::json!({ "terminal": terminal.handle, "navigation": "host" }),
        WAIT,
    )?;
    Some(reached.runtime.pid)
}

/// Whether Orca's focused window shows the terminal (#210): the window's
/// worktree is the terminal's, and the terminal is the selected pane of the
/// selected tab there. None when Orca can't say. Asked once a window of
/// Orca's is the one in front.
pub fn shown(terminal: &Terminal, runtime: &Runtime, worktree: &str) -> Option<bool> {
    let quick = std::time::Duration::from_secs(1);
    let windows = request(runtime, "window.list", serde_json::json!(null), quick)?;
    let Some(active) = focused_worktree(&windows)? else {
        return Some(false);
    };
    if active != worktree {
        return Some(false);
    }
    let listed = request(
        runtime,
        "terminal.list",
        serde_json::json!({ "worktree": format!("id:{worktree}"), "includeVisualLayouts": true }),
        quick,
    )?;
    selected(&listed, worktree, &terminal.handle)
}

/// The worktree Orca's focused window shows: Some(None) when it shows none
/// or no window has the focus, None when the answer doesn't say.
pub fn focused_worktree(windows: &serde_json::Value) -> Option<Option<String>> {
    let windows = windows.get("windows")?.as_array()?;
    let Some(window) = windows.iter().find(|w| {
        w.get("focused").and_then(|f| f.as_bool()) == Some(true)
            && w.get("live").and_then(|l| l.as_bool()) != Some(false)
    }) else {
        return Some(None);
    };
    let active = window.get("view")?.get("activeWorkspace")?;
    if active.is_null() {
        return Some(None);
    }
    Some(
        active
            .get("workspaceKey")
            .and_then(|k| k.as_str())
            .map(str::to_owned),
    )
}

/// Whether the terminal is the selected pane of a selected tab in the
/// worktree's layout of a `terminal.list` answer; None when the answer has
/// no layout for it.
pub fn selected(listed: &serde_json::Value, worktree: &str, handle: &str) -> Option<bool> {
    let layout = listed
        .get("visualLayouts")?
        .as_array()?
        .iter()
        .find(|l| l.get("worktreeId").and_then(|w| w.as_str()) == Some(worktree))?;
    Some(selected_in(layout.get("root")?, handle))
}

fn selected_in(node: &serde_json::Value, handle: &str) -> bool {
    match node.get("type").and_then(|t| t.as_str()) {
        Some("split") => {
            node.get("first").is_some_and(|n| selected_in(n, handle))
                || node.get("second").is_some_and(|n| selected_in(n, handle))
        }
        Some("group") => {
            let active = node.get("activeTabId").and_then(|a| a.as_str());
            node.get("tabs")
                .and_then(|t| t.as_array())
                .into_iter()
                .flatten()
                .filter(|tab| {
                    active.is_some() && tab.get("tabId").and_then(|t| t.as_str()) == active
                })
                .any(|tab| {
                    let leaf = tab.get("activeLeafId").and_then(|l| l.as_str());
                    tab.get("panes")
                        .is_some_and(|panes| pane_selected(panes, handle, leaf))
                })
        }
        _ => false,
    }
}

fn pane_selected(node: &serde_json::Value, handle: &str, leaf: Option<&str>) -> bool {
    match node.get("type").and_then(|t| t.as_str()) {
        Some("terminal") => {
            node.get("handle").and_then(|h| h.as_str()) == Some(handle)
                && (leaf
                    .is_some_and(|leaf| node.get("leafId").and_then(|l| l.as_str()) == Some(leaf))
                    || node.get("active").and_then(|a| a.as_bool()) == Some(true))
        }
        Some("pane-split") => {
            node.get("first")
                .is_some_and(|n| pane_selected(n, handle, leaf))
                || node
                    .get("second")
                    .is_some_and(|n| pane_selected(n, handle, leaf))
        }
        _ => false,
    }
}

// MARK: Agent chats (#630)

/// How long Orca gets to hand a chat's message to its agent.
const CHAT_WAIT: std::time::Duration = std::time::Duration::from_secs(8);

/// The parameters of a change to a chat: `fields` with the envelope Orca
/// checks them by. Its fingerprint is the SHA-256 of the method, the chat
/// and the fields as JSON with sorted keys and no spaces; `fence` names the
/// run of the agent the change is meant for, where the method asks for one.
fn change(
    method: &str,
    session: &str,
    fence: Option<u64>,
    fields: serde_json::Value,
) -> Option<serde_json::Value> {
    let mut noise = [0u8; 16];
    getrandom::fill(&mut noise).ok()?;
    let at = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .ok()?
        .as_millis();
    let noise: String = noise.iter().map(|byte| format!("{byte:02x}")).collect();
    let mut params = fields;
    let envelope = serde_json::json!({
        "sessionId": session,
        "clientOperationId": format!("{at:013}-{noise}"),
        "expectedRuntimeFence": fence,
        "payloadFingerprint": fingerprint(method, session, &params),
    });
    params.as_object_mut()?.insert("envelope".into(), envelope);
    Some(params)
}

/// The fingerprint of a change (see `change`).
fn fingerprint(method: &str, session: &str, fields: &serde_json::Value) -> String {
    let mut json = String::new();
    canonical(
        &serde_json::json!({ "method": method, "sessionId": session, "fields": fields }),
        &mut json,
    );
    sha256(&json)
}

/// JSON with sorted keys and no spaces, whatever order the map keeps.
fn canonical(value: &serde_json::Value, out: &mut String) {
    match value {
        serde_json::Value::Object(map) => {
            let mut keys: Vec<&String> = map.keys().collect();
            keys.sort();
            out.push('{');
            for (i, key) in keys.into_iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                out.push_str(&serde_json::Value::from(key.as_str()).to_string());
                out.push(':');
                canonical(&map[key], out);
            }
            out.push('}');
        }
        serde_json::Value::Array(items) => {
            out.push('[');
            for (i, item) in items.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                canonical(item, out);
            }
            out.push(']');
        }
        other => out.push_str(&other.to_string()),
    }
}

/// What a chat method did: an answer that came can still say no, in its own
/// `ok` and `refusal`.
fn accepted(result: serde_json::Value) -> Result<serde_json::Value, Failure> {
    if result.get("ok").and_then(|ok| ok.as_bool()) == Some(true) {
        Ok(result)
    } else {
        Err(Failure::Refused)
    }
}

/// The message a reply makes: each picture by its path, then the words.
fn message(text: &str, images: &[String]) -> serde_json::Value {
    let mut blocks: Vec<serde_json::Value> = images
        .iter()
        .map(|path| serde_json::json!({ "type": "image-ref", "path": path }))
        .collect();
    if !text.is_empty() {
        blocks.push(serde_json::json!({ "type": "text", "text": text }));
    }
    serde_json::json!({ "body": { "kind": "message", "role": "user", "blocks": blocks } })
}

/// Sends the reply to the chat, as if written in it. Nothing to say (the lone Return some agents' prompts
/// want after a paste) is nothing to send: a chat has no prompt to submit.
pub fn chat_send(chat: &Chat, text: &str, images: &[String]) -> Result<(), ()> {
    if text.is_empty() && images.is_empty() {
        return Ok(());
    }
    let runtime = runtime(&chat.user_data).ok_or(())?;
    let fields = message(text, images);
    // After the turn under way, as Orca's own composer does: without this
    // the message ends the step that runs. An Orca from before its queue
    // knows no such field and refuses the message whole.
    let mut queued = fields.clone();
    queued["delivery"] = "queue-if-active".into();
    let sent = match chat_message(&runtime, &chat.session, queued) {
        Err(Failure::Refused) => chat_message(&runtime, &chat.session, fields),
        sent => sent,
    }
    .map_err(|_| ())?;
    // Orca takes a message before its agent has seen it, so the agent's no
    // (`/clear`, a picture it can't read) comes a moment later.
    let Some(id) = sent
        .pointer("/value/submission/clientMessageId")
        .and_then(|id| id.as_str())
    else {
        return Ok(());
    };
    let mut state = submission_state(sent.pointer("/value/submission"));
    for _ in 0..20 {
        if state != Some("pending") {
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
        let Some(page) = chat_page(&runtime, &chat.session) else {
            break;
        };
        state = submission_state(submission(&page, id));
    }
    if state == Some("rejected") {
        Err(())
    } else {
        Ok(())
    }
}

/// Sends the message, and once more when no answer came: Orca knows a
/// message by its operation, so the second one can't write it twice.
fn chat_message(
    runtime: &Runtime,
    session: &str,
    fields: serde_json::Value,
) -> Result<serde_json::Value, Failure> {
    const METHOD: &str = "agentSession.send";
    let params = change(METHOD, session, None, fields).ok_or(Failure::Refused)?;
    match exchange(runtime, METHOD, params.clone(), CHAT_WAIT) {
        Err(Failure::Unanswered) => exchange(runtime, METHOD, params, CHAT_WAIT),
        answered => answered,
    }
    .and_then(accepted)
}

/// The chat's newest page.
fn chat_page(runtime: &Runtime, session: &str) -> Option<serde_json::Value> {
    request(
        runtime,
        "agentSession.history",
        serde_json::json!({ "sessionId": session, "direction": "tail", "limit": 1 }),
        WAIT,
    )
}

/// The message on the page, where it stays until its agent has taken it.
fn submission<'a>(page: &'a serde_json::Value, id: &str) -> Option<&'a serde_json::Value> {
    page.pointer("/page/submissions")?
        .as_array()?
        .iter()
        .find(|sent| sent.get("clientMessageId").and_then(|i| i.as_str()) == Some(id))
}

fn submission_state(submission: Option<&serde_json::Value>) -> Option<&'static str> {
    match submission?.get("dispatchState")?.as_str()? {
        "pending" => Some("pending"),
        "rejected" => Some("rejected"),
        _ => None,
    }
}

/// Stops the chat's turn, as its own Stop button does.
pub fn chat_stop(chat: &Chat) -> Result<(), ()> {
    let runtime = runtime(&chat.user_data).ok_or(())?;
    let page = chat_page(&runtime, &chat.session).ok_or(())?;
    let fence = page
        .pointer("/page/fence")
        .and_then(|fence| fence.as_u64())
        .ok_or(())?;
    const METHOD: &str = "agentSession.cancel";
    let params = change(METHOD, &chat.session, Some(fence), serde_json::json!({})).ok_or(())?;
    let done = exchange(&runtime, METHOD, params, CHAT_WAIT)
        .and_then(accepted)
        .map_err(|_| ())?;
    (done.pointer("/value/cancelled").and_then(|c| c.as_bool()) != Some(false))
        .then_some(())
        .ok_or(())
}

/// Switches Orca's window to the chat and gives Orca's process, whose window
/// comes forward next. None when Orca doesn't have the chat.
pub fn chat_focus(chat: &Chat) -> Option<u32> {
    let runtime = runtime(&chat.user_data)?;
    let reveal = || {
        request(
            &runtime,
            "agentSession.reveal",
            serde_json::json!({ "sessionId": chat.session }),
            WAIT,
        )
        .and_then(|result| accepted(result).ok())
    };
    let workspace = reveal()?
        .get("workspaceId")
        .and_then(|w| w.as_str())
        .map(str::to_owned);
    let Some(workspace) = workspace else {
        return Some(runtime.pid);
    };
    // `reveal` selects the chat's tab in its workspace and leaves the window
    // on the one it shows. Switching brings back the tab last used there, so
    // the chat is selected again once the window has switched.
    let pause = || std::thread::sleep(std::time::Duration::from_millis(100));
    let on_workspace = || {
        request(&runtime, "window.list", serde_json::json!(null), WAIT)
            .is_some_and(|windows| shows_workspace(&windows, &workspace))
    };
    if !on_workspace() {
        if workspace.starts_with("folder:") {
            // A workspace that is a plain folder, where bots live. Orca
            // switches to one only for a chat of a bot's.
            request(
                &runtime,
                "bots.chats.open",
                serde_json::json!({
                    "callerSessionId": chat.session,
                    "chatId": chat.session,
                    "focus": true,
                }),
                WAIT,
            );
        } else {
            request(
                &runtime,
                "worktree.activate",
                serde_json::json!({ "worktree": format!("id:{workspace}"), "navigation": "host" }),
                WAIT,
            );
        }
        for _ in 0..20 {
            pause();
            if on_workspace() {
                break;
            }
        }
        reveal();
    }
    for look in 1..=12 {
        if chat_tab(&runtime, &workspace, &chat.session) != Some(false) {
            break;
        }
        pause();
        if look % 4 == 0 {
            reveal();
        }
    }
    Some(runtime.pid)
}

/// Whether a window of Orca's shows the workspace.
fn shows_workspace(windows: &serde_json::Value, workspace: &str) -> bool {
    windows
        .get("windows")
        .and_then(|w| w.as_array())
        .into_iter()
        .flatten()
        .any(|window| {
            window
                .pointer("/view/activeWorkspace/workspaceKey")
                .and_then(|k| k.as_str())
                == Some(workspace)
        })
}

/// Whether Orca's focused window shows the chat (#210): its tab is a
/// selected one of the workspace there. None when Orca can't say. Asked once
/// a window of Orca's is the one in front.
pub fn chat_shown(chat: &Chat, runtime: &Runtime) -> Option<bool> {
    let quick = std::time::Duration::from_secs(1);
    let windows = request(runtime, "window.list", serde_json::json!(null), quick)?;
    let Some(active) = focused_worktree(&windows)? else {
        return Some(false);
    };
    chat_tab(runtime, &active, &chat.session)
}

fn chat_tab(runtime: &Runtime, workspace: &str, session: &str) -> Option<bool> {
    let listed = request(
        runtime,
        "session.tabs.list",
        serde_json::json!({ "worktree": format!("id:{workspace}") }),
        std::time::Duration::from_secs(1),
    )?;
    chat_selected(&listed, session)
}

/// Whether the chat's tab is the selected one of a group in a
/// `session.tabs.list` answer; None when the answer lists no tabs.
fn chat_selected(listed: &serde_json::Value, session: &str) -> Option<bool> {
    let text = |value: &serde_json::Value, key: &str| {
        value.get(key).and_then(|v| v.as_str()).map(str::to_owned)
    };
    let tab = listed
        .get("tabs")?
        .as_array()?
        .iter()
        .find(|tab| text(tab, "sessionId").as_deref() == Some(session))
        .and_then(|tab| text(tab, "id"));
    let Some(tab) = tab else {
        return Some(false);
    };
    let groups = listed.get("tabGroups").and_then(|g| g.as_array());
    Some(match groups.filter(|groups| !groups.is_empty()) {
        Some(groups) => groups
            .iter()
            .any(|group| text(group, "activeTabId").as_ref() == Some(&tab)),
        None => text(listed, "activeTabId").as_ref() == Some(&tab),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn environment(pairs: &[(&str, &str)]) -> HashMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| ((*k).to_owned(), (*v).to_owned()))
            .collect()
    }

    fn data(name: &str) -> String {
        if cfg!(windows) {
            format!(r"C:\Users\me\AppData\Roaming\{name}")
        } else {
            format!("/home/me/.config/{name}")
        }
    }

    #[test]
    fn an_orca_terminal_is_told_by_its_handle() {
        let own = data("orca-dev");
        let found = terminal_with(
            &environment(&[
                (PROGRAM, "Orca"),
                (HANDLE, "term_9f3c2b1a-77d4-4c1e-9a55-0123456789ab"),
                (USER_DATA, &own),
            ]),
            || Some(data("orca")),
        );
        assert_eq!(
            found,
            Some(Terminal {
                handle: "term_9f3c2b1a-77d4-4c1e-9a55-0123456789ab".into(),
                user_data: own,
            })
        );
        // Without a data folder of its own, Orca's default one.
        let default = terminal_with(
            &environment(&[(PROGRAM, "Orca"), (HANDLE, "term_ab12")]),
            || Some(data("orca")),
        );
        assert_eq!(default.map(|t| t.user_data), Some(data("orca")));
        // A relative folder is no folder of Orca's.
        let relative = terminal_with(
            &environment(&[
                (PROGRAM, "Orca"),
                (HANDLE, "term_ab12"),
                (USER_DATA, "orca"),
            ]),
            || Some(data("orca")),
        );
        assert_eq!(relative.map(|t| t.user_data), Some(data("orca")));
    }

    #[test]
    fn another_terminal_or_a_bad_handle_is_no_orca_terminal() {
        let default = || Some(data("orca"));
        // A terminal started from an Orca tab sets its own TERM_PROGRAM.
        assert_eq!(
            terminal_with(
                &environment(&[(PROGRAM, "WezTerm"), (HANDLE, "term_ab12")]),
                default
            ),
            None
        );
        assert_eq!(
            terminal_with(&environment(&[(PROGRAM, "Orca")]), default),
            None
        );
        for handle in ["", "term_", "ab12", "term_a b", "term_a\nb", "term_a;rm"] {
            assert_eq!(
                terminal_with(
                    &environment(&[(PROGRAM, "Orca"), (HANDLE, handle)]),
                    default
                ),
                None,
                "{handle:?}"
            );
        }
    }

    #[test]
    fn the_runtime_file_names_the_socket_token_and_app() {
        let (kind, endpoint) = if cfg!(windows) {
            ("named-pipe", r"\\.\pipe\orca-runtime-1234")
        } else {
            ("unix", "/home/me/.config/orca/o.sock")
        };
        let json = serde_json::json!({
            "runtimeId": "r1",
            "pid": 4242,
            "transports": [
                { "kind": "websocket", "endpoint": "ws://127.0.0.1:1" },
                { "kind": kind, "endpoint": endpoint }
            ],
            "authToken": "abc123",
            "startedAt": 1
        })
        .to_string();
        assert_eq!(
            parse_runtime(&json),
            Some(Runtime {
                endpoint: endpoint.into(),
                token: "abc123".into(),
                pid: 4242,
            })
        );
        // An older Orca's single transport.
        let legacy = serde_json::json!({
            "pid": 7, "authToken": "t", "transport": { "kind": kind, "endpoint": endpoint }
        })
        .to_string();
        assert_eq!(parse_runtime(&legacy).map(|r| r.pid), Some(7));
        // No token, no socket of this system's kind: nothing to talk to.
        let tokenless = serde_json::json!({
            "pid": 7, "authToken": null, "transports": [{ "kind": kind, "endpoint": endpoint }]
        })
        .to_string();
        assert_eq!(parse_runtime(&tokenless), None);
        let websocket = serde_json::json!({
            "pid": 7, "authToken": "t", "transports": [{ "kind": "websocket", "endpoint": "ws://x" }]
        })
        .to_string();
        assert_eq!(parse_runtime(&websocket), None);
    }

    #[test]
    fn answer_lines_are_read_for_their_request() {
        assert_eq!(read_line(r#"{"_keepalive":true}"#, "a"), Line::KeepAlive);
        assert_eq!(
            read_line(
                r#"{"id":"a","ok":true,"result":{"x":1},"_meta":{"runtimeId":"r"}}"#,
                "a"
            ),
            Line::Done(serde_json::json!({ "x": 1 }))
        );
        assert_eq!(
            read_line(
                r#"{"id":"a","ok":false,"error":{"code":"terminal_exited","message":"gone"}}"#,
                "a"
            ),
            Line::Refused
        );
        assert_eq!(
            read_line(r#"{"id":"b","ok":true,"result":{}}"#, "a"),
            Line::Refused
        );
        assert_eq!(read_line("not json", "a"), Line::Refused);
        // Keep-alive lines come before the answer.
        let mut lines = std::io::Cursor::new(
            "{\"_keepalive\":true}\n\n{\"id\":\"a\",\"ok\":true,\"result\":{\"send\":{\"accepted\":true}}}\n",
        );
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(5);
        assert_eq!(
            answer(&mut lines, "a", deadline),
            Ok(serde_json::json!({ "send": { "accepted": true } }))
        );
    }

    #[test]
    fn requests_carry_the_token() {
        let runtime = Runtime {
            endpoint: "x".into(),
            token: "secret".into(),
            pid: 1,
        };
        let line = request_line(
            &runtime,
            "id1",
            "terminal.send",
            serde_json::json!({ "terminal": "term_a", "text": "hi" }),
        );
        assert!(line.ends_with('\n') && line.matches('\n').count() == 1);
        let sent: serde_json::Value = serde_json::from_str(line.trim_end()).unwrap();
        assert_eq!(sent["authToken"], "secret");
        assert_eq!(sent["method"], "terminal.send");
        assert_eq!(sent["params"]["text"], "hi");
    }

    #[test]
    fn a_reply_is_a_bracketed_paste() {
        assert_eq!(bracketed("one\ntwo"), "\u{1b}[200~one\ntwo\u{1b}[201~");
    }

    fn layout(active_tab: &str, active_leaf: &str) -> serde_json::Value {
        serde_json::json!({
            "terminals": [],
            "visualLayouts": [{
                "worktreeId": "repo::/w/one",
                "worktreePath": "/w/one",
                "root": {
                    "type": "split", "direction": "horizontal",
                    "first": { "type": "group", "groupId": "g1", "activeTabId": active_tab, "tabs": [
                        { "tabId": "t1", "title": null, "activeLeafId": active_leaf, "panes": {
                            "type": "pane-split", "direction": "vertical",
                            "first": { "type": "terminal", "handle": "term_a", "tabId": "t1", "leafId": "l1", "title": null, "connected": true, "active": active_leaf == "l1" },
                            "second": { "type": "terminal", "handle": "term_b", "tabId": "t1", "leafId": "l2", "title": null, "connected": true, "active": active_leaf == "l2" }
                        }},
                        { "tabId": "t2", "title": null, "activeLeafId": "l3", "panes":
                            { "type": "terminal", "handle": "term_c", "tabId": "t2", "leafId": "l3", "title": null, "connected": true, "active": true }
                        }
                    ]},
                    "second": { "type": "group", "groupId": "g2", "activeTabId": null, "tabs": [] }
                }
            }]
        })
    }

    #[test]
    fn the_selected_pane_of_the_selected_tab_is_shown() {
        let listed = layout("t1", "l2");
        assert_eq!(selected(&listed, "repo::/w/one", "term_b"), Some(true));
        // The other pane of the tab.
        assert_eq!(selected(&listed, "repo::/w/one", "term_a"), Some(false));
        // The selected pane of a tab not selected.
        assert_eq!(selected(&listed, "repo::/w/one", "term_c"), Some(false));
        assert_eq!(
            selected(&layout("t2", "l1"), "repo::/w/one", "term_c"),
            Some(true)
        );
        // No layout for the worktree: Orca can't say.
        assert_eq!(selected(&listed, "repo::/w/two", "term_b"), None);
    }

    #[test]
    fn the_focused_window_names_its_worktree() {
        let windows = serde_json::json!({
            "windows": [
                { "windowKey": "main", "focused": false, "live": true, "view": { "activeWorkspace": { "hostId": "local", "workspaceKey": "repo::/w/two" } } },
                { "windowKey": "w2", "focused": true, "live": true, "view": { "activeWorkspace": { "hostId": "local", "workspaceKey": "repo::/w/one" } } }
            ],
            "claims": [], "ownerByWorkspace": {}
        });
        assert_eq!(
            focused_worktree(&windows),
            Some(Some("repo::/w/one".into()))
        );
        let unfocused = serde_json::json!({ "windows": [
            { "windowKey": "main", "focused": false, "live": true, "view": { "activeWorkspace": null } }
        ]});
        assert_eq!(focused_worktree(&unfocused), Some(None));
        assert_eq!(focused_worktree(&serde_json::json!({})), None);
    }

    #[test]
    fn a_pane_orca_runs_agent_teams_in_is_told_without_its_name() {
        // Orca takes TERM_PROGRAM out there (#630).
        let own = data("orca");
        let pane = environment(&[(HANDLE, "term_ab12"), (USER_DATA, &own)]);
        assert_eq!(
            terminal_with(&pane, || None).map(|t| (t.handle, t.user_data)),
            Some(("term_ab12".into(), own))
        );
        // Without its name, Orca's folder has to be named too.
        assert_eq!(
            terminal_with(&environment(&[(HANDLE, "term_ab12")]), || Some(data(
                "orca"
            ))),
            None
        );
    }

    #[test]
    fn a_chat_is_told_by_its_id_and_mark() {
        let own = data("orca");
        let id = "3cf1e67c-c26c-4562-beaa-56392f3c49ca";
        let found = chat_of(&environment(&[
            (CHAT, id),
            (STRUCTURED, "1"),
            (USER_DATA, &own),
            // A bot's worker has a handle of its own, which is no pane's.
            (HANDLE, "term_ab12"),
        ]));
        assert_eq!(
            found,
            Some(Chat {
                session: id.into(),
                user_data: own.clone(),
            })
        );
        for missing in [
            vec![(CHAT, id), (USER_DATA, own.as_str())],
            vec![(CHAT, id), (STRUCTURED, "0"), (USER_DATA, &own)],
            vec![(STRUCTURED, "1"), (USER_DATA, &own)],
            vec![(CHAT, id), (STRUCTURED, "1")],
            vec![(CHAT, id), (STRUCTURED, "1"), (USER_DATA, "orca")],
            vec![(CHAT, "short"), (STRUCTURED, "1"), (USER_DATA, &own)],
            vec![(CHAT, "a b c d e f"), (STRUCTURED, "1"), (USER_DATA, &own)],
        ] {
            assert_eq!(chat_of(&environment(&missing)), None, "{missing:?}");
        }
    }

    #[test]
    fn a_chat_has_orca_above_it_and_no_other_agent() {
        let under = |names: &[&str]| runs_the_chat(names.iter().map(|name| ((*name).into(), None)));
        let orca = if cfg!(windows) {
            "Orca.exe"
        } else {
            "orca-ide"
        };
        assert!(under(&["orca-provider-exec", orca, "claude"]));
        // Linux keeps 15 letters of a program's name.
        assert!(under(&["orca-provider-e"]));
        assert!(under(&["node", "cmd.exe", orca]));
        assert!(!under(&["zsh", "claude", "orca-provider-exec", orca]));
        assert!(!under(&["powershell.exe", "Codex.exe", orca]));
        // Started by the chat's agent and left behind: nobody of the chat's
        // is above it any more.
        assert!(!under(&["timeout", "systemd"]));
        assert!(!under(&[]));
        assert!(!runs_the_chat([
            (
                "2.1.355".into(),
                Some("/home/me/.local/share/claude/versions/2.1.355".into())
            ),
            (orca.into(), None),
        ]));
    }

    #[test]
    fn a_session_the_launcher_took_in_later_is_not_the_chat() {
        let left = |chain: &[(&str, Option<f64>)]| {
            left_behind(
                chain
                    .iter()
                    .map(|(name, started)| ((*name).to_owned(), *started)),
            )
        };
        let launcher = ("orca-provider-e", Some(100.0));
        assert!(!left(&[("claude", Some(100.01)), launcher]));
        // npm's Codex: node, started by the launcher, starts it.
        assert!(!left(&[
            ("codex", Some(103.0)),
            ("node", Some(100.0)),
            launcher
        ]));
        assert!(left(&[("claude", Some(160.0)), launcher]));
        assert!(left(&[
            ("claude", Some(160.0)),
            ("timeout", Some(159.0)),
            launcher
        ]));
        assert!(!left(&[("claude", None), launcher]));
        assert!(!left(&[("claude", Some(160.0)), ("orca-ide", Some(1.0))]));
    }

    /// The requests a stand-in took: each one's method and parameters.
    #[cfg(target_os = "linux")]
    type Heard = std::sync::Arc<std::sync::Mutex<Vec<(String, serde_json::Value)>>>;

    /// Orca's socket with `answer` for each request, by its method and
    /// parameters, and the requests it took.
    #[cfg(target_os = "linux")]
    fn stand_in(
        name: &str,
        answer: impl Fn(&str, &serde_json::Value) -> Option<serde_json::Value> + Send + 'static,
    ) -> (Chat, Heard) {
        use std::io::{BufRead, BufReader, Write};
        let dir = std::env::temp_dir().join(format!("ob-orca-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let socket = dir.join("o.sock");
        let listener = std::os::unix::net::UnixListener::bind(&socket).unwrap();
        std::fs::write(
            dir.join(METADATA),
            serde_json::json!({
                "authToken": "t", "pid": std::process::id(),
                "transports": [{ "kind": "unix", "endpoint": socket }],
            })
            .to_string(),
        )
        .unwrap();
        let heard = Heard::default();
        let log = heard.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let mut stream = stream.unwrap();
                let mut line = String::new();
                BufReader::new(&stream).read_line(&mut line).unwrap();
                let asked: serde_json::Value = serde_json::from_str(&line).unwrap();
                let method = asked["method"].as_str().unwrap().to_owned();
                let result = answer(&method, &asked["params"]);
                log.lock().unwrap().push((method, asked["params"].clone()));
                // No answer: the connection closes on it.
                let Some(result) = result else { continue };
                let line = if result == "refused" {
                    serde_json::json!({ "id": asked["id"], "ok": false, "error": {} })
                } else {
                    serde_json::json!({ "id": asked["id"], "ok": true, "result": result })
                };
                let _ = writeln!(stream, "{line}");
            }
        });
        let chat = Chat {
            session: "3cf1e67c-c26c-4562-beaa-56392f3c49ca".into(),
            user_data: dir.to_string_lossy().into_owned(),
        };
        (chat, heard)
    }

    /// Orca's answer to a message it just took, and its page with that
    /// message in `state`.
    #[cfg(target_os = "linux")]
    fn taken(params: &serde_json::Value) -> serde_json::Value {
        serde_json::json!({ "ok": true, "value": { "submission": {
            "clientMessageId": params["envelope"]["clientOperationId"], "dispatchState": "pending",
        }}})
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn a_message_the_agent_turns_down_is_not_sent() {
        for (name, state, expected) in [("no", "rejected", Err(())), ("yes", "accepted", Ok(()))] {
            let sent = std::sync::Mutex::new((serde_json::Value::Null, 0));
            let (chat, heard) = stand_in(name, move |method, params| {
                let mut sent = sent.lock().unwrap();
                if method == "agentSession.send" {
                    sent.0 = params["envelope"]["clientOperationId"].clone();
                    return Some(taken(params));
                }
                sent.1 += 1;
                let state = if sent.1 < 3 { "pending" } else { state };
                Some(serde_json::json!({ "ok": true, "page": { "submissions": [
                    { "clientMessageId": "another", "dispatchState": "rejected" },
                    { "clientMessageId": sent.0, "dispatchState": state },
                ]}}))
            });
            assert_eq!(chat_send(&chat, "/clear", &[]), expected);
            let heard = heard.lock().unwrap();
            assert_eq!(heard.len(), 4);
            let (method, params) = &heard[0];
            assert_eq!(method, "agentSession.send");
            assert_eq!(params["delivery"], "queue-if-active");
            let _ = std::fs::remove_dir_all(&chat.user_data);
        }
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn an_unanswered_message_is_asked_about_again_as_the_same_one() {
        let first = std::sync::atomic::AtomicBool::new(true);
        let (chat, heard) = stand_in("again", move |_, _| {
            (!first.swap(false, std::sync::atomic::Ordering::Relaxed))
                .then(|| serde_json::json!({ "ok": true, "value": { "queued": {} } }))
        });
        assert_eq!(chat_send(&chat, "hi", &[]), Ok(()));
        let heard = heard.lock().unwrap();
        assert_eq!(heard.len(), 2);
        assert_eq!(heard[0], heard[1], "one operation, so one message");
        let _ = std::fs::remove_dir_all(&chat.user_data);
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn an_orca_without_the_queue_still_takes_the_message() {
        let (chat, heard) = stand_in("older", |_, params| {
            Some(if params.get("delivery").is_some() {
                "refused".into()
            } else {
                serde_json::json!({ "ok": true, "value": {} })
            })
        });
        assert_eq!(chat_send(&chat, "hi", &[]), Ok(()));
        assert_eq!(heard.lock().unwrap().len(), 2);
        let _ = std::fs::remove_dir_all(&chat.user_data);
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn stop_names_the_run_it_ends() {
        for (name, cancelled, expected) in [("stop", true, Ok(())), ("idle", false, Err(()))] {
            let (chat, heard) = stand_in(name, move |method, _| {
                Some(if method == "agentSession.history" {
                    serde_json::json!({ "ok": true, "page": { "fence": 7 } })
                } else {
                    serde_json::json!({ "ok": true, "value": { "cancelled": cancelled } })
                })
            });
            assert_eq!(chat_stop(&chat), expected);
            let heard = heard.lock().unwrap();
            assert_eq!(heard[1].0, "agentSession.cancel");
            assert_eq!(heard[1].1["envelope"]["expectedRuntimeFence"], 7);
            let _ = std::fs::remove_dir_all(&chat.user_data);
        }
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn open_switches_the_window_to_the_chats_workspace() {
        for (name, workspace, switch) in [
            ("tree", "id::/w/web", "worktree.activate"),
            ("bot", "folder:5ced6870", "bots.chats.open"),
        ] {
            let there = std::sync::atomic::AtomicBool::new(false);
            let (chat, heard) = stand_in(name, move |method, _| {
                use std::sync::atomic::Ordering::Relaxed;
                if method == switch {
                    there.store(true, Relaxed);
                }
                let shown = if there.load(Relaxed) {
                    workspace
                } else {
                    "elsewhere"
                };
                Some(match method {
                    "agentSession.reveal" => {
                        serde_json::json!({ "ok": true, "workspaceId": workspace })
                    }
                    "window.list" => serde_json::json!({ "windows": [
                        { "view": { "activeWorkspace": { "workspaceKey": shown } } },
                    ]}),
                    "session.tabs.list" => serde_json::json!({
                        "tabs": [{ "id": "tab", "sessionId": "3cf1e67c-c26c-4562-beaa-56392f3c49ca" }],
                        "activeTabId": "tab",
                    }),
                    _ => serde_json::json!({}),
                })
            });
            assert_eq!(chat_focus(&chat), Some(std::process::id()));
            let methods: Vec<String> = heard.lock().unwrap().iter().map(|h| h.0.clone()).collect();
            assert_eq!(
                methods,
                [
                    "agentSession.reveal",
                    "window.list",
                    switch,
                    "window.list",
                    "agentSession.reveal",
                    "session.tabs.list"
                ]
            );
            let _ = std::fs::remove_dir_all(&chat.user_data);
        }
    }

    #[test]
    fn a_change_carries_the_fingerprint_orca_checks() {
        // Worked out by a script of the same rules, whose messages Orca 1.4.323 took.
        let id = "3cf1e67c-c26c-4562-beaa-56392f3c49ca";
        let words = message("Zażółć \"gęślą\"\njaźń 🐋", &["/tmp/a.png".to_owned()]);
        assert_eq!(
            fingerprint("agentSession.send", id, &words),
            "4ad1213b7471eb77611478add014186071d8fd6773ed02a05bf99596345ddd0b"
        );
        assert_eq!(
            fingerprint("agentSession.cancel", id, &serde_json::json!({})),
            "f51e1f5ce54ad7b19ef07bececb324afd3f68aa964874714767dc5289fc29ed7"
        );
        let sent = change("agentSession.send", id, None, words.clone()).unwrap();
        assert_eq!(sent["body"], words["body"]);
        assert_eq!(sent["envelope"]["sessionId"], id);
        assert!(sent["envelope"]["expectedRuntimeFence"].is_null());
        let operation = sent["envelope"]["clientOperationId"].as_str().unwrap();
        let (at, noise) = operation.split_once('-').unwrap();
        assert!(at.len() == 13 && noise.len() == 32, "{operation}");
        let stop = change("agentSession.cancel", id, Some(7), serde_json::json!({})).unwrap();
        assert_eq!(stop["envelope"]["expectedRuntimeFence"], 7);
    }

    #[test]
    fn a_message_is_its_pictures_then_its_words() {
        let blocks = |text: &str, images: &[&str]| {
            let images: Vec<String> = images.iter().map(|i| (*i).to_owned()).collect();
            message(text, &images)["body"]["blocks"].clone()
        };
        assert_eq!(
            blocks("look", &["/tmp/a.png"]),
            serde_json::json!([
                { "type": "image-ref", "path": "/tmp/a.png" },
                { "type": "text", "text": "look" }
            ])
        );
        assert_eq!(blocks("", &["/tmp/a.png"]).as_array().unwrap().len(), 1);
    }

    #[test]
    fn a_refusal_inside_an_answer_is_a_refusal() {
        assert!(accepted(serde_json::json!({ "ok": true, "value": {} })).is_ok());
        for no in [
            serde_json::json!({ "ok": false, "refusal": { "code": "agent_session_ownership_unknown" } }),
            serde_json::json!({}),
        ] {
            assert_eq!(accepted(no), Err(Failure::Refused));
        }
        // An answer that never came is told apart: Orca may have sent it.
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(5);
        assert_eq!(
            answer(&mut std::io::Cursor::new(""), "a", deadline),
            Err(Failure::Unanswered)
        );
        assert_eq!(
            answer(
                &mut std::io::Cursor::new("{\"id\":\"a\",\"ok\":false}\n"),
                "a",
                deadline
            ),
            Err(Failure::Refused)
        );
    }

    #[test]
    fn the_selected_chat_tab_is_shown() {
        let listed = serde_json::json!({
            "activeTabId": "agent-session:one",
            "tabGroups": [
                { "id": "g1", "activeTabId": "agent-session:one" },
                { "id": "g2", "activeTabId": "agent-session:two" }
            ],
            "tabs": [
                { "type": "agent-session", "id": "agent-session:one", "sessionId": "one" },
                { "type": "agent-session", "id": "agent-session:two", "sessionId": "two" },
                { "type": "agent-session", "id": "agent-session:three", "sessionId": "three" }
            ]
        });
        assert_eq!(chat_selected(&listed, "one"), Some(true));
        // Beside it, in the other half of a split.
        assert_eq!(chat_selected(&listed, "two"), Some(true));
        assert_eq!(chat_selected(&listed, "three"), Some(false));
        assert_eq!(chat_selected(&listed, "gone"), Some(false));
        assert_eq!(chat_selected(&serde_json::json!({}), "one"), None);
        let single = serde_json::json!({
            "activeTabId": "t", "tabs": [{ "id": "t", "sessionId": "one" }]
        });
        assert_eq!(chat_selected(&single, "one"), Some(true));
    }

    #[test]
    fn a_window_on_the_workspace_shows_it() {
        let windows = serde_json::json!({ "windows": [
            { "focused": false, "view": { "activeWorkspace": { "workspaceKey": "r::/w/one" } } },
            { "focused": false, "view": { "activeWorkspace": null } }
        ]});
        assert!(shows_workspace(&windows, "r::/w/one"));
        assert!(!shows_workspace(&windows, "r::/w/two"));
    }

    #[test]
    fn orca_is_told_by_its_program() {
        if cfg!(windows) {
            assert!(is_orca_program("Orca"));
            assert!(is_orca_program("orca"));
        } else {
            assert!(is_orca_program("orca-ide"));
            // GNOME's screen reader.
            assert!(!is_orca_program("orca"));
        }
        assert!(!is_orca_program("orca-terminal-host"));
    }
}
