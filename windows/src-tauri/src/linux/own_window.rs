// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Terminal windows Openbar opens itself: a new session, one brought back.
//! Which terminal that is, is the person's choice, and most of them let no
//! other program type into them, or only while their window is in front and
//! the screen isn't locked. A session asked for from a phone would be one the
//! phone can't write to.
//!
//! So a small program runs in the window and the agent runs in that
//! (`own_window/helper.rs`, which `build.rs` compiles). It passes everything
//! through, and types for Openbar what comes in at a socket.

use std::collections::HashMap;
use std::io::{ErrorKind, Read, Write};
use std::os::fd::{AsRawFd, FromRawFd};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{DirBuilderExt, MetadataExt, PermissionsExt};
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::Mutex;
use std::time::Duration;

use super::process;
use crate::hosts::process::Entry;
use crate::hosts::wezterm::{Step, steps};
use crate::hosts::{Host, Key, Located};

#[cfg(test)]
#[allow(dead_code)]
mod helper;

/// Names the socket to whatever runs in such a window.
pub const VARIABLE: &str = "OPENBAR_WINDOW";

static HELPER: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/openbar-window"));

// MARK: Opening

/// `line` as it is run in a window Openbar can write to; as it was where the
/// helper can't run (a home folder no program may be started from, say).
pub fn line(line: Vec<String>) -> Vec<String> {
    line_in(&super::hooks::private_dir(), line)
}

fn line_in(folder: &Path, line: Vec<String>) -> Vec<String> {
    let (Some(helper), Some(socket)) = (helper_in(folder), new_socket(&folder.join("windows")))
    else {
        return line;
    };
    let mut through = vec![helper, socket];
    through.extend(line);
    through
}

/// The helper as a file, put there when it is missing or another version's.
/// Windows that are open keep the one they were started with.
fn helper_in(folder: &Path) -> Option<String> {
    static ONE: Mutex<()> = Mutex::new(());
    // Several windows at a time would each write it, and wait for the others'.
    let _one = ONE.lock().unwrap_or_else(|e| e.into_inner());
    private(folder)?;
    let program = folder.join("openbar-window");
    let mode = std::fs::metadata(&program).map(|about| about.mode());
    let runs = mode.is_ok_and(|mode| mode & 0o100 != 0);
    if !runs || std::fs::read(&program).ok().as_deref() != Some(HELPER) {
        let fresh = folder.join(format!("openbar-window.{}", random()?));
        let put = std::fs::write(&fresh, HELPER)
            .and_then(|()| std::fs::set_permissions(&fresh, std::fs::Permissions::from_mode(0o700)))
            .and_then(|()| std::fs::rename(&fresh, &program));
        if put.is_err() {
            let _ = std::fs::remove_file(&fresh);
            return None;
        }
    }
    // Without arguments it only says how to call it. A program somebody else
    // here started while the file was written has it open until it runs, and
    // for that moment the file is busy.
    for _ in 0..100 {
        let ended = Command::new(&program)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        match ended {
            Err(error) if error.kind() == ErrorKind::ExecutableFileBusy => {
                std::thread::sleep(Duration::from_millis(10));
            }
            ended => {
                let runs = ended.is_ok_and(|status| status.code() == Some(2));
                return runs.then(|| program.to_str().map(str::to_owned)).flatten();
            }
        }
    }
    None
}

/// A name for a new window's socket, in a folder of the person alone.
fn new_socket(folder: &Path) -> Option<String> {
    private(folder)?;
    tidy(folder);
    let socket = folder.join(format!("{}.sock", random()?));
    // What a socket's address can hold.
    let name = socket.to_str().filter(|name| name.len() < 108);
    name.map(str::to_owned)
}

/// The folder, made if need be, and the person's own: with a long home folder
/// it is in the temp folder, where anybody may have been first.
fn private(folder: &Path) -> Option<()> {
    if !folder.is_dir() {
        std::fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(folder)
            .ok()?;
    }
    let owner = std::fs::symlink_metadata(folder).ok()?.uid();
    // SAFETY: geteuid has no preconditions and cannot fail.
    (owner == unsafe { libc::geteuid() }).then_some(())
}

fn random() -> Option<String> {
    let mut bytes = [0u8; 8];
    getrandom::fill(&mut bytes).ok()?;
    Some(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

/// A window that was killed leaves its socket behind, with nobody listening.
fn tidy(folder: &Path) {
    for entry in std::fs::read_dir(folder).into_iter().flatten().flatten() {
        let socket = entry.path();
        if socket.extension().is_some_and(|e| e == "sock")
            && knock(&socket).is_err_and(|e| e.kind() == ErrorKind::ConnectionRefused)
        {
            let _ = std::fs::remove_file(&socket);
        }
    }
}

// MARK: Finding

/// The window Openbar opened for the session. kitty and WezTerm keep it to
/// themselves where they take commands: they type into it as well, and show
/// what is on its screen besides.
pub fn host(
    located: &Located,
    chain: &[Entry],
    environment: &HashMap<String, String>,
) -> Option<Host> {
    if matches!(located.host, Host::Kitty { .. } | Host::Wezterm { .. }) {
        return None;
    }
    let (socket, helper) = around(chain, environment)?;
    // An Openbar started from in there is turned away like all that runs in it.
    if std::env::var(VARIABLE).is_ok_and(|own| own == socket) {
        return None;
    }
    Some(Host::OwnWindow {
        socket,
        helper,
        terminal: located.host.display_name(),
    })
}

/// The helper the process runs in, if it does.
pub fn helper_of(pid: u32) -> Option<u32> {
    let environment = process::environment_values(pid, &[VARIABLE]);
    around(&process::ancestors(pid)?, &environment).map(|(_, helper)| helper)
}

/// The socket and the helper around a session, when it runs on the very
/// terminal that helper made: an editor or a terminal started from in there
/// keeps the variable too. `chain` is the session's ancestors, itself first.
fn around(chain: &[Entry], environment: &HashMap<String, String>) -> Option<(String, u32)> {
    let socket = environment.get(VARIABLE).filter(|s| !s.is_empty())?;
    let (_, helper) = reach(socket)?;
    let at = chain.iter().position(|entry| entry.pid == helper)?;
    let (session, agent) = (chain.first()?, chain.get(at.checked_sub(1)?)?);
    let device = process::terminal_of(session.pid)?;
    (process::terminal_of(agent.pid)? == device).then(|| (socket.clone(), helper))
}

/// Connects at once or not at all: one that was stopped takes nobody in, and
/// after a while Openbar would wait at its door.
fn knock(socket: &Path) -> std::io::Result<UnixStream> {
    let path = socket.as_os_str().as_bytes();
    // SAFETY: `sockaddr_un` is plain data, for which zeroes are a value.
    let mut address: libc::sockaddr_un = unsafe { std::mem::zeroed() };
    address.sun_family = libc::AF_UNIX as libc::sa_family_t;
    if path.len() >= address.sun_path.len() {
        return Err(ErrorKind::InvalidInput.into());
    }
    for (to, from) in address.sun_path.iter_mut().zip(path) {
        *to = *from as libc::c_char;
    }
    let kind = libc::SOCK_STREAM | libc::SOCK_CLOEXEC | libc::SOCK_NONBLOCK;
    // SAFETY: the descriptor is taken over once it is known to be one, and
    // `address` is as long as the last argument says.
    let stream = unsafe {
        let socket = libc::socket(libc::AF_UNIX, kind, 0);
        if socket < 0 {
            return Err(std::io::Error::last_os_error());
        }
        let stream = UnixStream::from_raw_fd(socket);
        let length = std::mem::size_of_val(&address) as libc::socklen_t;
        if libc::connect(socket, (&raw const address).cast(), length) != 0 {
            return Err(std::io::Error::last_os_error());
        }
        stream
    };
    stream.set_nonblocking(false)?;
    Ok(stream)
}

/// A connection to the helper, and its process.
fn reach(socket: &str) -> Option<(UnixStream, u32)> {
    let stream = knock(Path::new(socket)).ok()?;
    let mut peer = libc::ucred {
        pid: 0,
        uid: 0,
        gid: 0,
    };
    let mut length = std::mem::size_of::<libc::ucred>() as libc::socklen_t;
    // SAFETY: `peer` is as long as `length` says.
    let told = unsafe {
        libc::getsockopt(
            stream.as_raw_fd(),
            libc::SOL_SOCKET,
            libc::SO_PEERCRED,
            (&raw mut peer).cast(),
            &mut length,
        )
    };
    // SAFETY: geteuid has no preconditions and cannot fail.
    let ours = told == 0 && peer.uid == unsafe { libc::geteuid() };
    (ours && peer.pid > 0).then_some((stream, peer.pid as u32))
}

// MARK: Typing

/// One request: a letter and what goes with it (see the helper).
fn ask(stream: &mut UnixStream, what: u8, body: &[u8]) -> Result<(), ()> {
    let mut request = vec![what];
    request.extend((body.len() as u32).to_le_bytes());
    request.extend(body);
    let mut answer = [0u8];
    stream
        .write_all(&request)
        .and_then(|()| stream.read_exact(&mut answer))
        .map_err(|_| ())?;
    (answer == *b"y").then_some(()).ok_or(())
}

fn connect(socket: &str, helper: u32) -> Result<UnixStream, ()> {
    let (stream, answers) = reach(socket).ok_or(())?;
    if answers != helper {
        return Err(());
    }
    // An agent that reads nothing for this long is stuck.
    let limit = Some(Duration::from_secs(10));
    stream.set_read_timeout(limit).map_err(|_| ())?;
    stream.set_write_timeout(limit).map_err(|_| ())?;
    Ok(stream)
}

/// Types a reply as a paste, then Return, unless `may_return` says no right
/// before it (#497).
pub fn send(
    socket: &str,
    helper: u32,
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), ()> {
    let mut stream = connect(socket, helper)?;
    for step in steps(text, images) {
        match step {
            Step::Paste(content) => ask(&mut stream, b'p', content.as_bytes())?,
            Step::Wait(ms) => std::thread::sleep(Duration::from_millis(ms)),
            Step::Enter if may_return() => ask(&mut stream, b'k', b"\r")?,
            Step::Enter => return Err(()),
        }
    }
    Ok(())
}

pub fn press(socket: &str, helper: u32, key: Key, times: u32) -> Result<(), ()> {
    let keys = key.bytes().repeat(times.max(1) as usize);
    ask(&mut connect(socket, helper)?, b'k', keys.as_bytes())
}

// MARK: The window

/// Brings the window forward: its terminal knows how, as it does for a
/// session that runs in it without the helper.
pub fn focus(helper: u32, ancestors: &[u32], cwd: &str) -> bool {
    super::hosts::locate(helper).is_some_and(|outer| crate::hosts::focus(helper, &outer, cwd))
        || super::x11::raise(ancestors, cwd)
}

pub fn shown(helper: u32) -> Option<bool> {
    crate::hosts::shown(helper, &super::hosts::locate(helper)?)
}

#[cfg(test)]
mod tests {
    use std::fs::File;
    use std::os::fd::OwnedFd;
    use std::os::unix::process::CommandExt;
    use std::path::PathBuf;
    use std::process::Child;

    use super::*;

    fn temp(name: &str) -> PathBuf {
        let folder = std::env::temp_dir().join(format!("openbar-win-{name}-{}", random().unwrap()));
        private(&folder).unwrap();
        folder
    }

    fn until<T>(what: &str, mut look: impl FnMut() -> Option<T>) -> T {
        for _ in 0..500 {
            if let Some(found) = look() {
                return found;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        panic!("{what} never came");
    }

    /// A window with a shell script as its agent, which gets its folder.
    struct Window {
        folder: PathBuf,
        socket: String,
        helper: Child,
        /// The window's end of the terminal: closing it closes the window.
        window: Option<OwnedFd>,
    }

    impl Window {
        fn open(name: &str, script: &str) -> Self {
            let folder = temp(name);
            let line = line_in(
                &folder,
                ["bash", "-c", script, "agent", folder.to_str().unwrap()]
                    .map(str::to_owned)
                    .to_vec(),
            );
            let size = libc::winsize {
                ws_row: 30,
                ws_col: 100,
                ws_xpixel: 0,
                ws_ypixel: 0,
            };
            let (mut window, mut terminal) = (-1, -1);
            // SAFETY: both descriptors are taken over once it says they are open.
            let (window, terminal) = unsafe {
                let nothing = std::ptr::null_mut();
                let opened =
                    libc::openpty(&mut window, &mut terminal, nothing, std::ptr::null(), &size);
                assert_eq!(opened, 0);
                // Only the helper is to have them.
                libc::fcntl(window, libc::F_SETFD, libc::FD_CLOEXEC);
                libc::fcntl(terminal, libc::F_SETFD, libc::FD_CLOEXEC);
                (OwnedFd::from_raw_fd(window), OwnedFd::from_raw_fd(terminal))
            };
            let mut command = Command::new(&line[0]);
            command
                .args(&line[1..])
                .stdin(terminal.try_clone().unwrap())
                .stdout(terminal.try_clone().unwrap())
                .stderr(terminal);
            // SAFETY: only async-signal-safe calls between fork and exec. As
            // terminals do it: the window's signals go to the helper.
            unsafe {
                command.pre_exec(|| {
                    libc::setsid();
                    libc::ioctl(0, libc::TIOCSCTTY as _, 0);
                    Ok(())
                });
            }
            let helper = command.spawn().unwrap();
            drop(command);
            let mut screen = File::from(window.try_clone().unwrap());
            std::thread::spawn(move || std::io::copy(&mut screen, &mut std::io::sink()));
            Self {
                folder,
                socket: line[1].clone(),
                helper,
                window: Some(window),
            }
        }

        fn pid(&self, file: &str) -> u32 {
            until(file, || self.read(file)?.trim().parse().ok())
        }

        fn read(&self, file: &str) -> Option<String> {
            std::fs::read_to_string(self.folder.join(file)).ok()
        }

        /// The agent has been typed exactly this.
        fn typed(&self, expected: &str) {
            let mut last = String::new();
            for _ in 0..500 {
                last = self.read("typed").unwrap_or_default();
                if last == expected {
                    return;
                }
                std::thread::sleep(Duration::from_millis(10));
            }
            panic!("{last:?} was typed, not {expected:?}");
        }

        fn host_of(pid: u32) -> Option<Host> {
            let chain = process::ancestors(pid)?;
            let located = Located {
                host: Host::App {
                    name: "XTerm".into(),
                },
                ancestors: chain.iter().map(|e| e.pid).collect(),
            };
            host(
                &located,
                &chain,
                &process::environment_values(pid, &[VARIABLE]),
            )
        }
    }

    impl Drop for Window {
        fn drop(&mut self) {
            let _ = self.helper.kill();
            let _ = self.helper.wait();
            let _ = std::fs::remove_dir_all(&self.folder);
        }
    }

    const AGENT: &str = "echo $$ > $1/pid; stty raw -echo; printf '\\033[?2004h'; \
        touch $1/typed; exec cat > $1/typed";

    #[test]
    fn a_window_openbar_opened_is_found_and_typed_into() {
        let window = Window::open("typed", AGENT);
        let (pid, helper) = (window.pid("pid"), window.helper.id());
        until("the agent's screen", || window.read("typed"));
        // Its last command takes the script's place, and a process has no
        // environment to read for that moment.
        until("the last command", || {
            (process::comm(pid)? == "cat").then_some(())
        });
        let found = Host::OwnWindow {
            socket: window.socket.clone(),
            helper,
            terminal: Some("XTerm".into()),
        };
        assert_eq!(Window::host_of(pid).as_ref(), Some(&found));
        assert!(found.accepts_replies() && crate::hosts::takes_keys(&found));
        assert_eq!(found.display_name().as_deref(), Some("XTerm"));
        // And by the way every session is looked up.
        assert!(matches!(
            super::super::hosts::locate(pid).unwrap().host,
            Host::OwnWindow { helper: by, .. } if by == helper
        ));

        // The mark at both ends once the program asked for it, which its
        // terminal hears of a moment later.
        std::thread::sleep(Duration::from_millis(200));
        send(&window.socket, helper, "two\nlines", &[], &|| true).unwrap();
        let mut typed = "\u{1b}[200~two\rlines\u{1b}[201~\r".to_owned();
        window.typed(&typed);
        // Somebody says no right before the Return: the words stay unsent.
        assert!(send(&window.socket, helper, "held", &[], &|| false).is_err());
        typed += "\u{1b}[200~held\u{1b}[201~";
        window.typed(&typed);
        press(&window.socket, helper, Key::Down, 2).unwrap();
        press(&window.socket, helper, Key::Interrupt, 1).unwrap();
        typed += "\u{1b}[B\u{1b}[B\u{3}";
        window.typed(&typed);
        // Another process where the helper was: nothing goes to it.
        assert!(send(&window.socket, helper + 1, "no", &[], &|| true).is_err());
        window.typed(&typed);
    }

    #[test]
    fn what_runs_on_another_terminal_is_not_in_the_window() {
        let window = Window::open(
            "nested",
            "echo $$ > $1/pid; setsid sleep 30 & echo $! > $1/away; wait",
        );
        assert!(Window::host_of(window.pid("pid")).is_some());
        // It has the variable, and the helper above it.
        let away = window.pid("away");
        until("setsid's sleep", || {
            (process::comm(away)? == "sleep").then_some(())
        });
        assert_eq!(process::terminal_of(away), None);
        let given = until("its variable", || {
            process::environment_values(away, &[VARIABLE]).remove(VARIABLE)
        });
        assert_eq!(given, window.socket);
        assert_eq!(Window::host_of(away), None);
        unsafe { libc::kill(away as i32, libc::SIGKILL) };
    }

    #[test]
    fn a_closed_window_ends_its_agent_and_leaves_nothing() {
        let mut window = Window::open(
            "closed",
            "trap 'echo gone > $1/hung; exit' HUP; echo $$ > $1/pid; while :; do sleep 0.05; done",
        );
        let pid = window.pid("pid");
        let environment = process::environment_values(pid, &[VARIABLE]);
        // Its reader in the test holds the window open too, until the end shows.
        let helper = window.helper.id() as i32;
        drop(window.window.take());
        unsafe { libc::kill(helper, libc::SIGHUP) };
        until("the end", || window.helper.try_wait().unwrap());
        until("the hangup", || window.read("hung"));
        assert!(!Path::new(&environment[VARIABLE]).exists());
        assert!(send(&window.socket, helper as u32, "late", &[], &|| true).is_err());
    }

    #[test]
    fn a_window_resized_while_it_opens_has_its_new_size() {
        // Window managers do that. It may come at any of the helper's first moments.
        for step in 0..40 {
            let window = Window::open(
                "resized",
                "sleep 0.05; stty size > $1/new; mv $1/new $1/size",
            );
            std::thread::sleep(Duration::from_micros(100 * step));
            let size = libc::winsize {
                ws_row: 50,
                ws_col: 160,
                ws_xpixel: 0,
                ws_ypixel: 0,
            };
            let terminal = window.window.as_ref().unwrap().as_raw_fd();
            // SAFETY: a plain call on a descriptor the test holds.
            unsafe { libc::ioctl(terminal, libc::TIOCSWINSZ, &size) };
            let size = until("the size", || window.read("size"));
            assert_eq!(size.trim(), "50 160", "resized {step}00 µs after the start");
        }
    }

    #[test]
    fn an_agent_that_stops_itself_for_ctrl_z_is_told_to_go_on() {
        // Claude Code puts its screen away, asks to be stopped and waits for the
        // signal `fg` sends. The kernel stops nothing in a session without a shell.
        let window = Window::open(
            "ctrl-z",
            "stty raw -echo; echo $$ > $1/pid; head -c1 > /dev/null; \
             trap 'touch $1/back' CONT; kill -TSTP 0; while :; do sleep 0.05; done",
        );
        window.pid("pid");
        let mut keys = File::from(window.window.as_ref().unwrap().try_clone().unwrap());
        keys.write_all(b"\x1a").unwrap();
        until("the word to go on", || window.read("back"));
    }

    #[test]
    fn a_window_ends_as_its_agent_did() {
        let mut window = Window::open("code", "exit 7");
        let ended = until("the end", || window.helper.try_wait().unwrap());
        assert_eq!(ended.code(), Some(7));
        assert!(!Path::new(&window.socket).exists());
    }

    #[test]
    fn sockets_nobody_listens_at_are_cleared_away() {
        let folder = temp("tidy");
        let (left, kept) = (folder.join("left.sock"), folder.join("kept.sock"));
        drop(std::os::unix::net::UnixListener::bind(&left).unwrap());
        let listening = std::os::unix::net::UnixListener::bind(&kept).unwrap();
        std::fs::write(folder.join("other.txt"), "").unwrap();
        // What another test starts meanwhile holds the first one open until it runs.
        until("the clearing", || {
            assert!(new_socket(&folder).unwrap().ends_with(".sock"));
            (!left.exists()).then_some(())
        });
        assert!(kept.exists() && folder.join("other.txt").exists());
        // Nobody is ever let in there. Openbar neither waits nor takes it for gone.
        let waiting: Vec<_> = (0..10_000).map_while(|_| knock(&kept).ok()).collect();
        assert!(waiting.len() < 10_000);
        new_socket(&folder).unwrap();
        assert!(kept.exists());
        drop((waiting, listening));
        std::fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn where_the_helper_cant_run_the_line_stays_as_it_is() {
        let line = vec!["claude".to_owned(), "two words".to_owned()];
        assert_eq!(line_in(Path::new("/proc/openbar"), line.clone()), line);
        let folder = temp("line");
        let through = line_in(&folder, line.clone());
        assert_eq!(through[2..], line);
        // Another version's helper makes room, and nothing else is left there.
        std::fs::write(folder.join("openbar-window"), "old").unwrap();
        assert_eq!(line_in(&folder, line.clone())[0], through[0]);
        assert_eq!(std::fs::read(&through[0]).unwrap(), HELPER);
        // Nor does one stay that can't be run.
        std::fs::set_permissions(&through[0], std::fs::Permissions::from_mode(0o600)).unwrap();
        assert_eq!(line_in(&folder, line.clone())[0], through[0]);
        assert_eq!(std::fs::read_dir(&folder).unwrap().count(), 2);
        std::fs::remove_dir_all(folder).unwrap();
    }
}
