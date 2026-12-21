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

// Orca is reached on Linux and Windows; elsewhere the module only builds.
#![cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]

use std::collections::HashMap;

use crate::hosts::wezterm::Step;

/// The variables an Orca terminal is told by.
pub const PROGRAM: &str = "TERM_PROGRAM";
pub const HANDLE: &str = "ORCA_TERMINAL_HANDLE";
pub const USER_DATA: &str = "ORCA_USER_DATA_PATH";
pub const VARIABLES: [&str; 3] = [PROGRAM, HANDLE, USER_DATA];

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
    if environment.get(PROGRAM).map(String::as_str) != Some(NAME) {
        return None;
    }
    let handle = environment.get(HANDLE)?.trim();
    if !is_handle(handle) {
        return None;
    }
    let user_data = environment
        .get(USER_DATA)
        .map(|path| path.trim().to_owned())
        .filter(|path| is_absolute(path) && !path.contains('\n'))
        .or_else(default)?;
    Some(Terminal {
        handle: handle.to_owned(),
        user_data,
    })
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

/// The Orca that runs the terminal, from its data folder.
pub fn runtime(terminal: &Terminal) -> Option<Runtime> {
    let path = std::path::Path::new(&terminal.user_data).join(METADATA);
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

/// Reads answer lines until the one for `id`.
fn answer(
    reader: &mut impl std::io::BufRead,
    id: &str,
    deadline: std::time::Instant,
) -> Option<serde_json::Value> {
    let mut read = 0usize;
    while std::time::Instant::now() < deadline && read < 8 << 20 {
        let mut line = String::new();
        let count = reader.read_line(&mut line).ok()?;
        if count == 0 {
            return None;
        }
        read += count;
        if line.trim().is_empty() {
            continue;
        }
        match read_line(line.trim_end(), id) {
            Line::KeepAlive => continue,
            Line::Done(result) => return Some(result),
            Line::Refused => return None,
        }
    }
    None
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

/// Sends one request and reads its answer's result. Only a socket of this
/// user's is written to, the token never to anything else.
#[cfg(target_os = "linux")]
pub fn request(
    runtime: &Runtime,
    method: &str,
    params: serde_json::Value,
    timeout: std::time::Duration,
) -> Option<serde_json::Value> {
    use std::io::{BufReader, Write};
    if !crate::hosts::herdr::own_socket(&runtime.endpoint) {
        return None;
    }
    let mut stream = std::os::unix::net::UnixStream::connect(&runtime.endpoint).ok()?;
    stream.set_read_timeout(Some(timeout)).ok()?;
    stream.set_write_timeout(Some(timeout)).ok()?;
    let id = request_id();
    stream
        .write_all(request_line(runtime, &id, method, params).as_bytes())
        .ok()?;
    let deadline = std::time::Instant::now() + timeout;
    answer(&mut BufReader::new(stream), &id, deadline)
}

/// Sends one request over Orca's named pipe and reads its answer's result.
/// Only a pipe the app named in the file serves, and whose program is
/// Orca's, is written to: another process could have opened one of the
/// same name first, and the token goes with the request.
#[cfg(windows)]
pub fn request(
    runtime: &Runtime,
    method: &str,
    params: serde_json::Value,
    timeout: std::time::Duration,
) -> Option<serde_json::Value> {
    use std::io::{BufReader, Write};
    use std::os::windows::io::{FromRawHandle, RawHandle};
    use windows::Win32::Storage::FileSystem::{
        CreateFileW, FILE_FLAGS_AND_ATTRIBUTES, FILE_GENERIC_READ, FILE_GENERIC_WRITE,
        FILE_SHARE_NONE, OPEN_EXISTING, SECURITY_IDENTIFICATION, SECURITY_SQOS_PRESENT,
    };
    use windows::Win32::System::Pipes::GetNamedPipeServerProcessId;
    use windows::core::{HSTRING, PCWSTR};
    if !runtime.endpoint.starts_with(r"\\.\pipe\") || !is_orca(runtime.pid) {
        return None;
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
    .ok()?;
    // Owned from here on: the handle closes when the file drops.
    let pipe = unsafe { std::fs::File::from_raw_handle(handle.0 as RawHandle) };
    let mut served_by = 0;
    if unsafe { GetNamedPipeServerProcessId(handle, &mut served_by) }.is_err()
        || served_by != runtime.pid
    {
        return None;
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
            .ok()
            .and_then(|_| answer(&mut BufReader::new(pipe), &id, deadline));
        let _ = done.send(result);
    });
    result.recv_timeout(timeout).ok()?
}

#[cfg(not(any(target_os = "linux", windows)))]
pub fn request(
    _runtime: &Runtime,
    _method: &str,
    _params: serde_json::Value,
    _timeout: std::time::Duration,
) -> Option<serde_json::Value> {
    None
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
    let runtime = runtime(terminal)?;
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
    let runtime = runtime(terminal).ok_or(())?;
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
    let runtime = runtime(terminal).ok_or(())?;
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
            Some(serde_json::json!({ "send": { "accepted": true } }))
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
