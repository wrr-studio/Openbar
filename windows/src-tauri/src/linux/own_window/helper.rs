// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! A program of its own: `build.rs` compiles it, and the app carries it
//! inside (`own_window.rs`). It stands between a terminal window Openbar
//! opened and the agent in it. What the person types and what the agent
//! prints pass through as they are, and Openbar types through a socket:
//! into any terminal, and behind a locked screen as well.
//!
//!     openbar-window <socket> <program> [arguments]
//!
//! On the socket, one request after another: a letter, the length of what
//! follows in four bytes (the lowest first), and that. `p` pastes a text,
//! `k` presses keys, given as the bytes a terminal sends for them. Each is
//! answered with `y` or `n`.
//!
//! It is there once for every window, so it stays small: the standard
//! library alone, and by hand the few calls of the C library that one lacks.

use std::ffi::{CStr, OsStr, OsString};
use std::fs::File;
use std::io::{Read, Write};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::os::unix::process::CommandExt;
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

/// Names the socket to whatever runs in the window.
const VARIABLE: &str = "OPENBAR_WINDOW";
/// More than any message, and what one request may hold at most.
const LONGEST: usize = 1 << 20;

/// The C library's own, as Linux has it on x86 and ARM.
mod c {
    use std::ffi::{c_char, c_int, c_ulong, c_void};

    pub const NO_TERMINAL_OF_OURS: c_int = 0o400;
    pub const CLOSED_FOR_PROGRAMS: c_int = 0o2_000_000;
    pub const READ_AND_WRITE: c_int = 2;
    pub const GET_SIZE: c_ulong = 0x5413;
    pub const SET_SIZE: c_ulong = 0x5414;
    pub const TAKE_TERMINAL: c_ulong = 0x540e;
    pub const SOCKETS: c_int = 1;
    pub const PEER: c_int = 17;
    pub const HANG_UP: c_int = 1;
    pub const TERMINATE: c_int = 15;
    pub const CONTINUE: c_int = 18;
    pub const RESIZED: c_int = 28;
    pub const BLOCK: c_int = 0;
    pub const SET_MASK: c_int = 2;
    pub const STOPPED_TOO: c_int = 2;

    /// `struct termios`. It only passes through here, so its size is all
    /// that counts: 60 bytes, and room to spare.
    #[repr(C, align(8))]
    #[derive(Clone, Copy)]
    pub struct Settings(pub [u8; 256]);

    /// `sigset_t`: a bit for each of 1,024 signals.
    #[repr(C, align(8))]
    pub struct Signals(pub [u8; 128]);

    #[repr(C)]
    #[derive(Clone, Copy, Default, PartialEq, Debug)]
    pub struct Size {
        pub rows: u16,
        pub columns: u16,
        pub width: u16,
        pub height: u16,
    }

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    pub struct Peer {
        pub pid: i32,
        pub uid: u32,
        pub gid: u32,
    }

    unsafe extern "C" {
        pub fn posix_openpt(flags: c_int) -> c_int;
        pub fn grantpt(master: c_int) -> c_int;
        pub fn unlockpt(master: c_int) -> c_int;
        pub fn ptsname_r(master: c_int, name: *mut c_char, length: usize) -> c_int;
        pub fn open(path: *const c_char, flags: c_int, ...) -> c_int;
        pub fn ioctl(file: c_int, request: c_ulong, ...) -> c_int;
        pub fn tcgetattr(terminal: c_int, settings: *mut Settings) -> c_int;
        pub fn tcsetattr(terminal: c_int, when: c_int, settings: *const Settings) -> c_int;
        pub fn cfmakeraw(settings: *mut Settings);
        pub fn setsid() -> c_int;
        pub fn sigemptyset(signals: *mut Signals) -> c_int;
        pub fn sigaddset(signals: *mut Signals, signal: c_int) -> c_int;
        pub fn sigwait(signals: *const Signals, signal: *mut c_int) -> c_int;
        pub fn pthread_sigmask(how: c_int, signals: *const Signals, old: *mut Signals) -> c_int;
        pub fn waitpid(pid: c_int, status: *mut c_int, options: c_int) -> c_int;
        pub fn kill(pid: c_int, signal: c_int) -> c_int;
        pub fn geteuid() -> u32;
        pub fn getsockopt(
            socket: c_int,
            level: c_int,
            name: c_int,
            value: *mut c_void,
            length: *mut u32,
        ) -> c_int;
    }
}

fn main() {
    let mut arguments = std::env::args_os().skip(1);
    let (Some(socket), Some(program)) = (arguments.next(), arguments.next()) else {
        eprintln!("usage: openbar-window <socket> <program> [arguments]");
        std::process::exit(2);
    };
    let code = run(Path::new(&socket), &program, arguments).unwrap_or_else(|error| {
        eprintln!("{}: {error}", program.to_string_lossy());
        127
    });
    std::process::exit(code);
}

/// Runs the program in this terminal until it ends, and says how it did.
fn run(
    socket: &Path,
    program: &OsStr,
    arguments: impl Iterator<Item = OsString>,
) -> std::io::Result<i32> {
    let signals = signals(&[c::HANG_UP, c::TERMINATE, c::RESIZED]);
    unsafe { c::pthread_sigmask(c::BLOCK, &signals, std::ptr::null_mut()) };
    let outside = settings_of(0);
    let (master, slave) = terminal(size_of(0), outside.as_ref())?;
    let agent = Arc::new(Agent {
        input: Mutex::new(File::from(master.try_clone()?)),
        modes: Modes::default(),
    });
    // Before the program starts: Openbar looks for it as soon as it hears of
    // the session. Without a socket the window still works as any other.
    let listener = listen(socket);

    let mut command = Command::new(program);
    command
        .args(arguments)
        .env(VARIABLE, socket)
        .stdin(Stdio::from(slave.try_clone()?))
        .stdout(Stdio::from(slave.try_clone()?))
        .stderr(Stdio::from(slave));
    // SAFETY: only async-signal-safe calls between fork and exec: a session of
    // its own whose terminal is the one on standard input, and no signal held.
    unsafe {
        command.pre_exec(|| {
            if c::setsid() < 0 {
                return Err(std::io::Error::last_os_error());
            }
            c::ioctl(0, c::TAKE_TERMINAL, 0);
            c::pthread_sigmask(c::SET_MASK, &c::Signals([0; 128]), std::ptr::null_mut());
            Ok(())
        });
    }
    // First, for the program may ask the terminal something right away, and
    // the answer is not for this one to print.
    raw(outside);
    let started = command.spawn();
    // Its ends of the terminal go with it, or the program's end wouldn't show.
    drop(command);
    let child = match started {
        Ok(child) => child.id(),
        Err(error) => {
            leave(outside.as_ref(), socket);
            return Err(error);
        }
    };

    let screen = {
        let (agent, output) = (agent.clone(), File::from(master.try_clone()?));
        std::thread::spawn(move || show(output, &agent))
    };
    if outside.is_some() {
        let agent = agent.clone();
        std::thread::spawn(move || {
            hand_over(&agent, child);
            // The window is gone, and with it whoever would type.
            unsafe { c::kill(std::process::id() as i32, c::HANG_UP) };
        });
    }
    if let Some(listener) = listener {
        let (agent, socket) = (agent.clone(), socket.to_owned());
        std::thread::spawn(move || answer(listener, &agent, child, &socket));
    }
    {
        let socket = socket.to_owned();
        std::thread::spawn(move || {
            heed(&signals, &master);
            // Ending closes the program's terminal, which tells it to go.
            leave(outside.as_ref(), &socket);
            std::process::exit(128 + c::HANG_UP);
        });
    }

    let code = wait(child);
    // What it printed last is still on its way. Something it left running may
    // hold the terminal open, so not for long.
    for _ in 0..30 {
        if screen.is_finished() {
            break;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
    leave(outside.as_ref(), socket);
    Ok(code)
}

/// The terminal as it was, and nothing left behind.
fn leave(outside: Option<&c::Settings>, socket: &Path) {
    if let Some(settings) = outside {
        // 1: once everything printed is out.
        unsafe { c::tcsetattr(0, 1, settings) };
    }
    let _ = std::fs::remove_file(socket);
}

// MARK: The two terminals

fn settings_of(terminal: i32) -> Option<c::Settings> {
    let mut settings = c::Settings([0; 256]);
    (unsafe { c::tcgetattr(terminal, &mut settings) } == 0).then_some(settings)
}

/// Every key goes on to the program as it is, Ctrl-C too.
fn raw(outside: Option<c::Settings>) {
    if let Some(mut settings) = outside {
        unsafe {
            c::cfmakeraw(&mut settings);
            c::tcsetattr(0, 0, &settings);
        }
    }
}

fn size_of(terminal: i32) -> c::Size {
    let mut size = c::Size::default();
    unsafe { c::ioctl(terminal, c::GET_SIZE, &mut size) };
    if size.rows == 0 || size.columns == 0 {
        // No window yet, or none at all.
        return c::Size {
            rows: 40,
            columns: 120,
            ..Default::default()
        };
    }
    size
}

/// The terminal the program gets: its master end for us, its slave end for
/// the program, of the window's size and set as the window's own.
fn terminal(size: c::Size, settings: Option<&c::Settings>) -> std::io::Result<(OwnedFd, OwnedFd)> {
    let failed = || Err(std::io::Error::last_os_error());
    let flags = c::READ_AND_WRITE | c::NO_TERMINAL_OF_OURS | c::CLOSED_FOR_PROGRAMS;
    // SAFETY: plain calls on descriptors this function opens and owns.
    unsafe {
        let master = c::posix_openpt(flags);
        if master < 0 {
            return failed();
        }
        let master = OwnedFd::from_raw_fd(master);
        let mut name = [0; 128];
        if c::grantpt(master.as_raw_fd()) != 0
            || c::unlockpt(master.as_raw_fd()) != 0
            || c::ptsname_r(master.as_raw_fd(), name.as_mut_ptr(), name.len()) != 0
        {
            return failed();
        }
        let slave = c::open(CStr::from_ptr(name.as_ptr()).as_ptr(), flags);
        if slave < 0 {
            return failed();
        }
        let slave = OwnedFd::from_raw_fd(slave);
        if let Some(settings) = settings {
            c::tcsetattr(slave.as_raw_fd(), 0, settings);
        }
        c::ioctl(slave.as_raw_fd(), c::SET_SIZE, &size);
        Ok((master, slave))
    }
}

/// What the program prints goes to the window, until neither is there.
fn show(mut output: File, agent: &Agent) {
    let mut window = std::io::stdout().lock();
    let mut reader = Reader::default();
    let mut buffer = [0u8; 1 << 15];
    loop {
        match output.read(&mut buffer) {
            Ok(0) => return,
            Ok(count) => {
                reader.read(&buffer[..count], &agent.modes);
                if window.write_all(&buffer[..count]).is_err() || window.flush().is_err() {
                    return;
                }
            }
            Err(error) if error.kind() == std::io::ErrorKind::Interrupted => {}
            // The program and all it started have closed it.
            Err(_) => return,
        }
    }
}

/// What the person types in the window goes to the program.
fn hand_over(agent: &Agent, child: u32) {
    // SAFETY: standard input is open for as long as this process runs.
    let mut window = std::mem::ManuallyDrop::new(unsafe { File::from_raw_fd(0) });
    let mut buffer = [0u8; 1 << 12];
    loop {
        match window.read(&mut buffer) {
            Ok(0) => return,
            Ok(count) => {
                agent.write(&buffer[..count]);
                if buffer[..count].contains(&0x1a) || buffer[..count].ends_with(b"\x1b[122;5u") {
                    // Ctrl-Z: the agent puts its screen away and stops itself,
                    // which the kernel doesn't do to a session no shell is in.
                    // It waits for the word to go on all the same.
                    let _ = std::thread::Builder::new().spawn(move || {
                        std::thread::sleep(Duration::from_millis(400));
                        unsafe { c::kill(-(child as i32), c::CONTINUE) };
                    });
                }
            }
            Err(error) if error.kind() == std::io::ErrorKind::Interrupted => {}
            Err(_) => return,
        }
    }
}

// MARK: The program

/// Waits for the program and gives its exit code as a shell would.
fn wait(child: u32) -> i32 {
    let mut status = 0;
    loop {
        if unsafe { c::waitpid(child as i32, &mut status, c::STOPPED_TOO) } < 0 {
            if std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            return 1;
        }
        let signal = status & 0x7f;
        if status & 0xff == 0x7f {
            // Ctrl-Z, and no shell here to bring it back with `fg`.
            unsafe { c::kill(-(child as i32), c::CONTINUE) };
        } else if signal == 0 {
            return (status >> 8) & 0xff;
        } else {
            return 128 + signal;
        }
    }
}

fn signals(numbers: &[i32]) -> c::Signals {
    let mut signals = c::Signals([0; 128]);
    unsafe {
        c::sigemptyset(&mut signals);
        for number in numbers {
            c::sigaddset(&mut signals, *number);
        }
    }
    signals
}

/// Passes the window's size on, until the window closes.
fn heed(signals: &c::Signals, master: &OwnedFd) {
    let mut signal = 0;
    while unsafe { c::sigwait(signals, &mut signal) } == 0 {
        if signal != c::RESIZED {
            return;
        }
        let size = size_of(0);
        unsafe { c::ioctl(master.as_raw_fd(), c::SET_SIZE, &size) };
    }
}

/// The program in the window, as Openbar and the person type to it.
struct Agent {
    /// One at a time: a paste isn't broken up by what is typed meanwhile.
    input: Mutex<File>,
    modes: Modes,
}

impl Agent {
    fn write(&self, bytes: &[u8]) -> bool {
        let mut input = self.input.lock().unwrap_or_else(|e| e.into_inner());
        input.write_all(bytes).is_ok()
    }

    fn paste(&self, text: &str) -> bool {
        self.write(&pasted(text, self.modes.pastes.load(Ordering::Relaxed)))
    }

    fn press(&self, keys: &[u8]) -> bool {
        self.write(&pressed(keys, self.modes.arrows.load(Ordering::Relaxed)))
    }
}

/// A paste as terminals make one: marked where the program asked for that,
/// line breaks as returns, and nothing in it that would end it or press a key.
fn pasted(text: &str, marked: bool) -> Vec<u8> {
    let text: String = text
        .replace("\r\n", "\r")
        .replace('\n', "\r")
        .chars()
        .filter(|c| !c.is_control() || matches!(c, '\r' | '\t'))
        .collect();
    if marked {
        format!("\x1b[200~{text}\x1b[201~").into_bytes()
    } else {
        text.into_bytes()
    }
}

/// Keys as terminals send them: the arrows have a second form, which a
/// program asks for.
fn pressed(keys: &[u8], other_arrows: bool) -> Vec<u8> {
    let mut keys = keys.to_vec();
    if other_arrows {
        for at in 0..keys.len().saturating_sub(2) {
            if keys[at] == 0x1b && keys[at + 1] == b'[' && matches!(keys[at + 2], b'A'..=b'D') {
                keys[at + 1] = b'O';
            }
        }
    }
    keys
}

/// What the program asked of its terminal.
#[derive(Default)]
struct Modes {
    /// Pastes with a mark at both ends.
    pastes: AtomicBool,
    /// Arrows in their second form.
    arrows: AtomicBool,
}

impl Modes {
    fn set(&self, mode: u32, on: bool) {
        match mode {
            1 => self.arrows.store(on, Ordering::Relaxed),
            2004 => self.pastes.store(on, Ordering::Relaxed),
            _ => {}
        }
    }
}

/// Reads those wishes off what the program prints: `ESC [ ? 1 ; 2004 h`, or
/// `l` to take them back, also when it comes in pieces.
#[derive(Default)]
struct Reader {
    at: At,
    modes: Vec<u32>,
}

#[derive(Default, Clone, Copy, PartialEq)]
enum At {
    #[default]
    Text,
    Escape,
    Bracket,
    Modes,
}

impl Reader {
    fn read(&mut self, printed: &[u8], modes: &Modes) {
        for &byte in printed {
            self.at = match (self.at, byte) {
                (_, 0x1b) => At::Escape,
                (At::Escape, b'[') => At::Bracket,
                (At::Escape, b'c') => {
                    // Everything as it was at first.
                    modes.set(1, false);
                    modes.set(2004, false);
                    At::Text
                }
                (At::Bracket, b'?') => {
                    self.modes.clear();
                    self.modes.push(0);
                    At::Modes
                }
                (At::Modes, b'0'..=b'9') => {
                    if let Some(mode) = self.modes.last_mut() {
                        *mode = mode.saturating_mul(10).saturating_add((byte - b'0').into());
                    }
                    At::Modes
                }
                (At::Modes, b';') if self.modes.len() < 32 => {
                    self.modes.push(0);
                    At::Modes
                }
                (At::Modes, b'h' | b'l') => {
                    for &mode in &self.modes {
                        modes.set(mode, byte == b'h');
                    }
                    At::Text
                }
                _ => At::Text,
            };
        }
    }
}

// MARK: Openbar's end

/// Under another name until it listens: a socket nobody listens at is to
/// Openbar one of a window that is gone, and cleared away.
fn listen(socket: &Path) -> Option<UnixListener> {
    let coming = socket.with_extension("new");
    let listener = UnixListener::bind(&coming).ok()?;
    let ready = std::fs::set_permissions(&coming, std::fs::Permissions::from_mode(0o600))
        .and_then(|()| std::fs::rename(&coming, socket));
    if ready.is_err() {
        let _ = std::fs::remove_file(&coming);
        return None;
    }
    Some(listener)
}

fn answer(listener: UnixListener, agent: &Arc<Agent>, child: u32, socket: &Path) {
    for stream in listener.incoming() {
        let Ok(stream) = stream else {
            // Out of descriptors, say: it may pass.
            std::thread::sleep(Duration::from_millis(200));
            continue;
        };
        if !may_type(&stream, child, socket) {
            continue;
        }
        let agent = agent.clone();
        // Where no more threads are to be had the asker hears nothing: `spawn`
        // would end the window, and the agent with it.
        let _ = std::thread::Builder::new().spawn(move || serve(stream, &agent));
    }
}

fn serve(mut stream: UnixStream, agent: &Agent) {
    // Whoever asks has everything ready but the pauses between two keys.
    let _ = stream.set_read_timeout(Some(Duration::from_secs(60)));
    let mut head = [0u8; 5];
    while stream.read_exact(&mut head).is_ok() {
        let length = u32::from_le_bytes([head[1], head[2], head[3], head[4]]) as usize;
        if length > LONGEST {
            return;
        }
        let mut body = vec![0; length];
        if stream.read_exact(&mut body).is_err() {
            return;
        }
        let done = match head[0] {
            b'p' => std::str::from_utf8(&body).is_ok_and(|text| agent.paste(text)),
            b'k' => agent.press(&body),
            _ => false,
        };
        if stream.write_all(if done { b"y" } else { b"n" }).is_err() {
            return;
        }
    }
}

/// This person's own programs, but not what runs in the window: an agent
/// could answer its own questions there.
fn may_type(stream: &UnixStream, child: u32, socket: &Path) -> bool {
    let mut peer = c::Peer::default();
    let mut length = std::mem::size_of::<c::Peer>() as u32;
    let told = unsafe {
        c::getsockopt(
            stream.as_raw_fd(),
            c::SOCKETS,
            c::PEER,
            (&raw mut peer).cast(),
            &mut length,
        )
    };
    told == 0
        && peer.uid == unsafe { c::geteuid() }
        && peer.pid > 0
        && !comes_from(peer.pid as u32, child)
        && !was_told(peer.pid as u32, socket)
        // One that has ended by now can't be told apart any more.
        && parent_of(peer.pid as u32).is_some()
}

/// Whether `child` is the process or one above it.
fn comes_from(process: u32, child: u32) -> bool {
    let mut process = process;
    for _ in 0..64 {
        if process == child {
            return true;
        }
        let Some(parent) = parent_of(process).filter(|parent| *parent > 1) else {
            return false;
        };
        process = parent;
    }
    false
}

fn parent_of(process: u32) -> Option<u32> {
    let stat = std::fs::read_to_string(format!("/proc/{process}/stat")).ok()?;
    // The name before it is in parentheses, and may hold some itself.
    let rest = stat.get(stat.rfind(')')? + 1..)?;
    rest.split_whitespace().nth(1)?.parse().ok()
}

/// Whether the process was started with this window's socket in its
/// environment: it outlived whoever started it in here.
fn was_told(process: u32, socket: &Path) -> bool {
    let told = format!("{VARIABLE}={}", socket.display());
    std::fs::read(format!("/proc/{process}/environ")).is_ok_and(|environment| {
        environment
            .split(|&b| b == 0)
            .any(|entry| entry == told.as_bytes())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_a_program_asks_of_its_terminal_is_read_off_its_output() {
        let read = |pieces: &[&str]| {
            let (mut reader, modes) = (Reader::default(), Modes::default());
            for piece in pieces {
                reader.read(piece.as_bytes(), &modes);
            }
            let on = |mode: &AtomicBool| mode.load(Ordering::Relaxed);
            (on(&modes.pastes), on(&modes.arrows))
        };
        assert_eq!(read(&["hello"]), (false, false));
        assert_eq!(read(&["\u{1b}[?2004h"]), (true, false));
        assert_eq!(read(&["a\u{1b}", "[?1;20", "04", "hb"]), (true, true));
        assert_eq!(
            read(&["\u{1b}[?2004h\u{1b}[?25l\u{1b}[2004l"]),
            (true, false)
        );
        assert_eq!(read(&["\u{1b}[?1;2004h\u{1b}[?2004l"]), (false, true));
        assert_eq!(read(&["\u{1b}[?1;2004h\u{1b}c"]), (false, false));
        // Broken off, and numbers no terminal knows.
        assert_eq!(read(&["\u{1b}[?20\u{1b}[?1h"]), (false, true));
        assert_eq!(read(&["\u{1b}[?99999999999999h"]), (false, false));
    }

    #[test]
    fn a_paste_can_neither_end_itself_nor_press_a_key() {
        let paste = |text: &str, marked| String::from_utf8(pasted(text, marked)).unwrap();
        assert_eq!(paste("a\r\nb\nc\td", false), "a\rb\rc\td");
        assert_eq!(
            paste("x\u{1b}[201~\u{3}\u{7f}ż", true),
            "\u{1b}[200~x[201~ż\u{1b}[201~"
        );
        assert_eq!(pressed(b"\x1b[B\x1b[Z\x1b[A", true), b"\x1bOB\x1b[Z\x1bOA");
        assert_eq!(pressed(b"\x1b[B", false), b"\x1b[B");
        assert_eq!(pressed(b"1", true), b"1");
    }
}
