// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! A session inside tmux: tmux puts the server's socket and the pane id in
//! the environment of everything started in a pane, and its command line
//! pastes into that pane. The terminal window showing it is found through the
//! tmux clients attached to the session. The pane has to be on the session's
//! own terminal before anything is typed: an editor or a terminal started from
//! a pane keeps the variables too.

use super::command::run;
use crate::hosts::wezterm::Step;

pub const TMUX: &str = "TMUX";
pub const PANE: &str = "TMUX_PANE";

/// The server socket out of `$TMUX` (`socket,server-pid,session`).
pub fn socket_of(variable: &str) -> Option<String> {
    let socket = variable.split(',').next()?.trim();
    (!socket.is_empty()).then(|| socket.to_owned())
}

fn tmux_with(
    program: &str,
    socket: &str,
    arguments: &[&str],
    input: Option<&str>,
) -> Option<String> {
    let mut command = vec!["-S", socket];
    command.extend_from_slice(arguments);
    run(program, &[], &command, input)
}

/// The pane still runs the session: it is on `terminal`, the session's device (a pane id comes back on another pane after a server restart).
pub(super) fn holds_with(program: &str, socket: &str, pane: &str, terminal: Option<&str>) -> bool {
    let Some(terminal) = terminal else {
        return false;
    };
    tmux_with(
        program,
        socket,
        &["display-message", "-p", "-t", pane, "#{pane_tty}"],
        None,
    )
    .is_some_and(|device| device.trim() == terminal)
}

/// Types the reply into the pane. Err when tmux or the pane is gone, the
/// pane is not on `terminal`, or `may_return` says no right before the
/// Return (#497).
pub fn send(
    socket: &str,
    pane: &str,
    terminal: Option<&str>,
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), ()> {
    send_with("tmux", socket, pane, terminal, text, images, may_return)
}

fn send_with(
    program: &str,
    socket: &str,
    pane: &str,
    terminal: Option<&str>,
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), ()> {
    if !holds_with(program, socket, pane, terminal) {
        return Err(());
    }
    for step in crate::hosts::wezterm::steps(text, images) {
        match step {
            // A bracketed paste, so line breaks stay text.
            Step::Paste(content) => {
                // A buffer of its own: two replies pasted at once (two sessions,
                // or a voice note's words and what waited behind them, #497)
                // loaded over and deleted each other's when they shared one.
                let buffer = buffer_name();
                let pasted = tmux_with(
                    program,
                    socket,
                    &["load-buffer", "-b", &buffer, "-"],
                    Some(&content),
                )
                .and_then(|_| {
                    tmux_with(
                        program,
                        socket,
                        &["paste-buffer", "-p", "-d", "-b", &buffer, "-t", pane],
                        None,
                    )
                });
                if pasted.is_none() {
                    // `-d` drops the buffer only once it's pasted: a paste
                    // that failed (the pane went, tmux took too long) would
                    // keep the words in tmux until its server quits.
                    let _ = tmux_with(program, socket, &["delete-buffer", "-b", &buffer], None);
                    return Err(());
                }
            }
            Step::Wait(ms) => std::thread::sleep(std::time::Duration::from_millis(ms)),
            Step::Enter => {
                if !may_return() {
                    return Err(());
                }
                tmux_with(program, socket, &["send-keys", "-t", pane, "Enter"], None).ok_or(())?;
            }
        }
    }
    Ok(())
}

/// A paste buffer no other paste of this app uses at the same time.
fn buffer_name() -> String {
    use std::sync::atomic::{AtomicU64, Ordering};
    static PASTES: AtomicU64 = AtomicU64::new(0);
    format!(
        "openbar-{}-{}",
        std::process::id(),
        PASTES.fetch_add(1, Ordering::Relaxed)
    )
}

/// Presses Ctrl-C in the pane, as a key (Grok CLI's no, #243).
/// Presses a key in the pane by its name (`Down`, `2`), for Hermes's menu (#244).
/// The pane's text, its wrapped lines joined: Aider's questions are read off it (#314).
pub fn text(socket: &str, pane: &str, terminal: Option<&str>) -> Option<String> {
    if !holds_with("tmux", socket, pane, terminal) {
        return None;
    }
    tmux_with(
        "tmux",
        socket,
        &["capture-pane", "-p", "-J", "-t", pane],
        None,
    )
}

pub fn keys(
    socket: &str,
    pane: &str,
    terminal: Option<&str>,
    name: &str,
    times: u32,
) -> Result<(), ()> {
    if !holds_with("tmux", socket, pane, terminal) {
        return Err(());
    }
    let mut args = vec!["send-keys", "-t", pane];
    args.extend(std::iter::repeat_n(name, times.max(1) as usize));
    tmux_with("tmux", socket, &args, None).map(|_| ()).ok_or(())
}

pub fn interrupt(socket: &str, pane: &str, terminal: Option<&str>) -> Result<(), ()> {
    if !holds_with("tmux", socket, pane, terminal) {
        return Err(());
    }
    tmux_with("tmux", socket, &["send-keys", "-t", pane, "C-c"], None)
        .map(|_| ())
        .ok_or(())
}

/// Whether the pane is the one its tmux shows (#210): the active pane of the
/// active window, in a session a terminal is attached to. Ok gives the pid
/// of that terminal's tmux client, used last, whose own terminal decides the
/// rest; Err that tmux shows something else. None when tmux can't say or the
/// pane isn't the session's.
pub fn shown(socket: &str, pane: &str, terminal: Option<&str>) -> Option<Result<u32, ()>> {
    shown_with("tmux", socket, pane, terminal)
}

fn shown_with(
    program: &str,
    socket: &str,
    pane: &str,
    terminal: Option<&str>,
) -> Option<Result<u32, ()>> {
    if !holds_with(program, socket, pane, terminal) {
        return None;
    }
    let state = tmux_with(
        program,
        socket,
        &[
            "display-message",
            "-p",
            "-t",
            pane,
            "#{pane_active}#{window_active}\t#{session_id}",
        ],
        None,
    )?;
    let (flags, session) = state.trim().split_once('\t')?;
    if flags != "11" {
        return Some(Err(()));
    }
    let clients = tmux_with(
        program,
        socket,
        &[
            "list-clients",
            "-F",
            "#{client_pid}\t#{session_id}\t#{client_activity}",
        ],
        None,
    )?;
    Some(client_on(&clients, session).ok_or(()))
}

/// The client showing `session` that was used last.
fn client_on(listed: &str, session: &str) -> Option<u32> {
    listed
        .lines()
        .filter_map(|line| {
            let mut fields = line.split('\t');
            let pid = fields.next()?.trim().parse::<u32>().ok()?;
            (fields.next()? == session).then_some(())?;
            let activity = fields
                .next()
                .and_then(|a| a.trim().parse::<u64>().ok())
                .unwrap_or(0);
            Some((pid, activity))
        })
        .max_by_key(|(_, activity)| *activity)
        .map(|(pid, _)| pid)
}

/// What attaching the pane's session takes when no terminal is attached to
/// that tmux at all: Ok with tmux's arguments. Err gives the client on the
/// session used last instead, whose own terminal may be the detached one.
/// None when the pane isn't the session's or tmux can't say.
pub fn attachment(
    socket: &str,
    pane: &str,
    terminal: Option<&str>,
) -> Option<Result<Vec<String>, u32>> {
    attachment_with("tmux", socket, pane, terminal)
}

fn attachment_with(
    program: &str,
    socket: &str,
    pane: &str,
    terminal: Option<&str>,
) -> Option<Result<Vec<String>, u32>> {
    if !holds_with(program, socket, pane, terminal) {
        return None;
    }
    let session = tmux_with(
        program,
        socket,
        &["display-message", "-p", "-t", pane, "#{session_id}"],
        None,
    )?;
    let session = session.trim();
    let clients = tmux_with(
        program,
        socket,
        &[
            "list-clients",
            "-F",
            "#{client_pid}\t#{session_id}\t#{client_activity}",
        ],
        None,
    )?;
    if clients.trim().is_empty() {
        return Some(Ok(vec![
            "-S".into(),
            socket.into(),
            "attach-session".into(),
            "-t".into(),
            session.into(),
        ]));
    }
    client_on(&clients, session).map(Err)
}

/// Shows the pane's window and pane inside tmux; the pids of the attached
/// clients, whose terminal window the caller raises.
pub fn focus(socket: &str, pane: &str, terminal: Option<&str>) -> Vec<u32> {
    focus_with("tmux", socket, pane, terminal)
}

fn focus_with(program: &str, socket: &str, pane: &str, terminal: Option<&str>) -> Vec<u32> {
    if !holds_with(program, socket, pane, terminal) {
        return Vec::new();
    }
    let _ = tmux_with(program, socket, &["select-window", "-t", pane], None);
    let _ = tmux_with(program, socket, &["select-pane", "-t", pane], None);
    tmux_with(
        program,
        socket,
        &["list-clients", "-F", "#{client_pid}"],
        None,
    )
    .map(|out| out.lines().filter_map(|l| l.trim().parse().ok()).collect())
    .unwrap_or_default()
}

#[cfg(all(test, unix))]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn the_client_is_the_one_on_the_pane_session_used_last() {
        let listed = "41\t$1\t100\n42\t$1\t300\n43\t$2\t900\nnope\n";
        assert_eq!(client_on(listed, "$1"), Some(42));
        assert_eq!(client_on(listed, "$2"), Some(43));
        assert_eq!(client_on(listed, "$3"), None);
    }

    #[test]
    fn the_socket_is_the_first_field() {
        assert_eq!(
            socket_of("/tmp/tmux-1000/default,1234,0").as_deref(),
            Some("/tmp/tmux-1000/default")
        );
        assert_eq!(socket_of(""), None);
        assert_eq!(socket_of(",1,0"), None);
    }

    /// The device of pane %3 in the fake `tmux`.
    const DEVICE: &str = "/dev/pts/7";

    /// A `tmux` that records its arguments and stdin, and knows pane %3 on `DEVICE`.
    struct Fake(PathBuf);

    impl Fake {
        fn new(name: &str) -> Fake {
            Fake::with(name, "")
        }

        /// Like `new`, with more `case` arms first (a command that fails).
        fn with(name: &str, arms: &str) -> Fake {
            let dir =
                std::env::temp_dir().join(format!("openbar-tmux-{name}-{}", std::process::id()));
            let log = dir.join("log");
            super::super::command::fake_program(
                &dir,
                "tmux",
                &format!(
                    "echo \"$*\" >> {log}\ncase \"$*\" in\n{arms}*'-t %3 #{{pane_tty}}'*) echo {DEVICE};;\n*display-message*) exit 1;;\n*load-buffer*) echo \"stdin:$(cat)\" >> {log};;\n*list-clients*) printf '41\\n42\\n';;\nesac\n",
                    log = log.display()
                ),
            );
            Fake(dir)
        }

        fn program(&self) -> String {
            self.0.join("tmux").display().to_string()
        }

        fn log(&self) -> String {
            std::fs::read_to_string(self.0.join("log")).unwrap_or_default()
        }
    }

    impl Drop for Fake {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn a_reply_is_loaded_pasted_and_returned() {
        let fake = Fake::new("send");
        send_with(
            &fake.program(),
            "/s",
            "%3",
            Some(DEVICE),
            "hello\nthere",
            &[],
            &|| true,
        )
        .unwrap();
        let log = fake.log();
        let lines: Vec<_> = log.lines().collect();
        assert_eq!(lines[0], "-S /s display-message -p -t %3 #{pane_tty}");
        let buffer = lines[1]
            .strip_prefix("-S /s load-buffer -b ")
            .and_then(|rest| rest.strip_suffix(" -"))
            .unwrap();
        assert!(buffer.starts_with("openbar-"), "{buffer}");
        assert_eq!(lines[2], "stdin:hello");
        assert_eq!(lines[3], "there");
        assert_eq!(
            lines[4],
            format!("-S /s paste-buffer -p -d -b {buffer} -t %3"),
            "pasted from the buffer it loaded"
        );
        assert_eq!(lines[5], "-S /s send-keys -t %3 Enter");
    }

    #[test]
    fn a_paste_that_fails_takes_its_buffer_back() {
        let fake = Fake::with("pastefail", "*paste-buffer*) exit 1;;\n");
        assert!(
            send_with(
                &fake.program(),
                "/s",
                "%3",
                Some(DEVICE),
                "the words",
                &[],
                &|| true
            )
            .is_err()
        );
        let log = fake.log();
        let buffer = log
            .lines()
            .find_map(|line| line.strip_prefix("-S /s load-buffer -b "))
            .and_then(|rest| rest.strip_suffix(" -"))
            .unwrap();
        assert!(
            log.contains(&format!("-S /s delete-buffer -b {buffer}")),
            "the words don't stay in tmux: {log}"
        );
        assert!(!log.contains("send-keys"), "nothing more is typed");
    }

    #[test]
    fn no_return_when_the_session_started_asking_meanwhile() {
        let fake = Fake::new("asked");
        let looked = std::cell::Cell::new(0);
        let asked = || {
            looked.set(looked.get() + 1);
            false
        };
        assert!(
            send_with(
                &fake.program(),
                "/s",
                "%3",
                Some(DEVICE),
                "the words",
                &[],
                &asked
            )
            .is_err()
        );
        let log = fake.log();
        assert!(log.contains("paste-buffer"), "the words went in: {log}");
        assert!(!log.contains("send-keys"), "but no Return: {log}");
        assert_eq!(looked.get(), 1, "looked at once, right before the Return");
    }

    #[test]
    fn two_pastes_never_share_a_buffer() {
        let names: std::collections::HashSet<String> = (0..50).map(|_| buffer_name()).collect();
        assert_eq!(names.len(), 50);
    }

    #[test]
    fn a_pane_that_is_gone_is_not_typed_into() {
        let fake = Fake::new("gone");
        assert!(
            send_with(&fake.program(), "/s", "%9", Some(DEVICE), "x", &[], &|| {
                true
            })
            .is_err()
        );
        assert!(!fake.log().contains("load-buffer"));
    }

    #[test]
    fn a_pane_on_another_terminal_is_not_typed_into() {
        // An editor started from a pane keeps TMUX_PANE, but not the pane's terminal.
        let fake = Fake::new("other");
        assert!(
            send_with(
                &fake.program(),
                "/s",
                "%3",
                Some("/dev/pts/9"),
                "x",
                &[],
                &|| true
            )
            .is_err()
        );
        assert!(send_with(&fake.program(), "/s", "%3", None, "x", &[], &|| true).is_err());
        assert!(!fake.log().contains("load-buffer") && !fake.log().contains("send-keys"));
        assert!(focus_with(&fake.program(), "/s", "%3", Some("/dev/pts/9")).is_empty());
        assert!(!fake.log().contains("select-"));
    }

    #[test]
    fn focus_selects_the_pane_and_names_the_clients() {
        let fake = Fake::new("focus");
        assert_eq!(
            focus_with(&fake.program(), "/s", "%3", Some(DEVICE)),
            vec![41, 42]
        );
        let log = fake.log();
        assert!(log.contains("select-window -t %3") && log.contains("select-pane -t %3"));
        assert!(focus_with(&fake.program(), "/s", "%9", Some(DEVICE)).is_empty());
    }
}
