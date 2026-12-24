// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Finds the window that shows a session's tab, in terminals whose windows
//! hold several (Warp, #325; GNOME Terminal, Konsole, Xfce Terminal and
//! Ghostty, #540), and keeps checking it while a reply or a key goes in. The
//! terminal selects the tab where it can be asked to, then the tab's title
//! bears a one-off mark: the one window showing the mark shows the tab. It has
//! to be in front with the keyboard, and still show the tab, before every step
//! of the paste (Ctrl+Shift+V) and Return. With no window or several, or
//! another program in front of the session in its tab, nothing is typed and
//! the reply says why. The title, the clipboard, the keyboard and the tab that
//! was selected come back after.

use std::io::Write as _;
use std::os::unix::fs::OpenOptionsExt as _;
use std::time::{Duration, Instant};

use x11rb::protocol::xproto::Window;
use x11rb::rust_connection::RustConnection;

use super::{alacritty, process, x11};
use crate::hosts::process::Entry;
use crate::hosts::{DeliveryError, Doubt, warp};

/// Where a tab shows among its terminal's windows.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Match {
    /// In no window: it isn't the selected tab of any.
    None,
    /// In the window in front, and in no other.
    Front,
    /// In another window, not the one in front.
    Elsewhere,
    /// In more than one window, so which one shows the session is a guess.
    Several,
}

/// Where the tab shows, and the window when it is a single one.
pub type Found = (Match, Option<Window>);

/// Where a tab is, from the windows that show it and the one in front.
pub fn place(showing: &[Window], front: Option<Window>) -> Found {
    match showing {
        [] => (Match::None, None),
        [only] if Some(*only) == front => (Match::Front, Some(*only)),
        [only] => (Match::Elsewhere, Some(*only)),
        _ => (Match::Several, None),
    }
}

/// How long a mark gets to show before it is written once more.
const MARK_AGAIN: Duration = Duration::from_millis(100);
/// How long the tab gets to show before a step of a reply.
const STEP: Duration = Duration::from_millis(500);
/// How long the terminal gets to take the last key.
const TAKEN: Duration = Duration::from_secs(1);

/// Puts back what was changed.
pub type Undo<'a> = Box<dyn FnOnce() + 'a>;

/// Asked before every step: whether the window still shows the tab.
pub type Still<'a> = &'a dyn Fn(Window) -> bool;

/// Runs its undo when it goes, however the work ended.
struct Restored<'a>(Option<Undo<'a>>);

impl<'a> Restored<'a> {
    fn new(undo: Undo<'a>) -> Self {
        Self(Some(undo))
    }
}

impl Drop for Restored<'_> {
    fn drop(&mut self) {
        if let Some(undo) = self.0.take() {
            undo();
        }
    }
}

/// A session's tab, reached the way its terminal allows.
pub trait Tab {
    /// Selects the tab in its window, where the terminal can be asked to, and
    /// returns what selects the one before it again. None when it refused.
    fn select<'a>(&'a self, connection: &'a RustConnection, root: Window) -> Option<Undo<'a>>;
    /// Shows `mark` as the tab's title, and returns what gives its own back.
    fn mark<'a>(
        &'a self,
        connection: &'a RustConnection,
        root: Window,
        mark: &str,
    ) -> Option<Undo<'a>>;
    /// Shows the mark once more: the session may have retitled its tab since,
    /// which says nothing about which tab is in front.
    fn mark_again(&self, mark: &str);
    /// Where the tab shows now.
    fn find(&self, connection: &RustConnection, root: Window, mark: &str) -> Found;
}

/// Saves the title on the terminal's title stack and shows the mark.
fn mark_sequence(mark: &str) -> String {
    format!("\u{1b}[22t{}", title_sequence(mark))
}

/// Gives the saved title back.
const RESTORE: &str = "\u{1b}[23t";

fn title_sequence(title: &str) -> String {
    format!("\u{1b}]2;{title}\u{7}")
}

/// Writes to the session's terminal device: what the terminal shows, not what
/// the program reads, so the session never sees it.
fn write_terminal(device: &str, text: &str) -> bool {
    if !device.starts_with("/dev/pts/") {
        return false;
    }
    std::fs::OpenOptions::new()
        .write(true)
        .custom_flags(libc::O_NOCTTY | libc::O_NONBLOCK)
        .open(device)
        .and_then(|mut file| file.write_all(text.as_bytes()))
        .is_ok()
}

/// Titles the tab of session `pid` with the mark, its own title saved on the
/// terminal's title stack.
pub fn mark_on_stack(pid: u32, mark: &str) -> Option<Undo<'static>> {
    let device = process::terminal_of(pid)?;
    if !write_terminal(&device, &mark_sequence(mark)) {
        return None;
    }
    Some(Box::new(move || {
        let _ = write_terminal(&device, RESTORE);
    }))
}

/// Titles the tab of session `pid`, saving nothing.
pub fn title(pid: u32, title: &str) -> bool {
    process::terminal_of(pid).is_some_and(|device| write_terminal(&device, &title_sequence(title)))
}

/// Where the window is, among those of process `app`, whose title `bears` the mark.
pub fn by_title(
    connection: &RustConnection,
    root: Window,
    app: u32,
    bears: impl Fn(&str) -> bool,
) -> Found {
    let showing: Vec<Window> = x11::windows_of(connection, root, app)
        .into_iter()
        .filter(|(_, title)| bears(title))
        .map(|(window, _)| window)
        .collect();
    place(&showing, alacritty::front(connection, root))
}

/// Whether the terminal's process `app` shows a window on this X server: one
/// running natively on Wayland has none, and nothing reaches its tabs there.
pub fn on_x11(app: u32) -> bool {
    alacritty::connect()
        .is_some_and(|(connection, root)| !x11::windows_of(&connection, root, app).is_empty())
}

/// Whether the session runs on the terminal device of the tab above it: an
/// app started from a tab (xterm, an editor's terminal) keeps the tab's
/// variables but gives the session a device of its own. `chain` is the
/// session's ancestors, itself first; the tab's shell is the process just
/// below the first one that `is_terminal`.
pub fn on_tab_device(
    chain: &[Entry],
    is_terminal: &dyn Fn(&str) -> bool,
    device: &dyn Fn(u32) -> Option<String>,
) -> bool {
    let Some(at) = chain
        .iter()
        .position(|e| is_terminal(&e.name.to_ascii_lowercase()))
    else {
        return false;
    };
    let (Some(session), Some(shell)) =
        (chain.first(), at.checked_sub(1).and_then(|i| chain.get(i)))
    else {
        return false;
    };
    device(session.pid).is_some_and(|own| device(shell.pid).as_deref() == Some(own.as_str()))
}

/// Waits for the tab to show: in one window, still alone a moment later, so a
/// second window titled alike is caught before anything is typed. Several at
/// any point is final.
fn settle(look: &dyn Fn() -> Found, mark_again: &dyn Fn(), timeout: Duration) -> Found {
    let first = shows(look, mark_again, timeout);
    if !matches!(first.0, Match::Front | Match::Elsewhere) {
        return first;
    }
    std::thread::sleep(Duration::from_millis(150));
    let again = match look() {
        (Match::None, _) => {
            mark_again();
            shows(look, mark_again, STEP)
        }
        found => found,
    };
    match again {
        // Another window took it: which one shows the session is a guess.
        (Match::Front | Match::Elsewhere, window) if window != first.1 => (Match::Several, None),
        again => again,
    }
}

/// Where the tab is once it shows in some window, waiting at most `timeout`.
/// The session may title its tab over the mark before the terminal shows it
/// (Claude Code does every second while it works), so the mark goes back until
/// it shows.
fn shows(look: &dyn Fn() -> Found, mark_again: &dyn Fn(), timeout: Duration) -> Found {
    let started = Instant::now();
    let mut marked = started;
    loop {
        let found = look();
        if found.0 != Match::None || started.elapsed() > timeout {
            return found;
        }
        if marked.elapsed() > MARK_AGAIN {
            mark_again();
            marked = Instant::now();
        }
        std::thread::sleep(Duration::from_millis(20));
    }
}

/// Selects the tab and brings its window forward. None when the terminal
/// refused to select it, false when no one window is known to show it.
pub fn focus(tab: &dyn Tab) -> Option<bool> {
    let (connection, root) = alacritty::connect()?;
    // The tab stays selected: the person asked to see it.
    let _ = tab.select(&connection, root)?;
    let mark = warp::mark();
    let Some(title) = tab.mark(&connection, root, &mark) else {
        return Some(false);
    };
    let _title = Restored::new(title);
    let found = settle(
        &|| tab.find(&connection, root, &mark),
        &|| tab.mark_again(&mark),
        Duration::from_millis(800),
    );
    Some(match found {
        (Match::Front, _) => true,
        (_, Some(window)) => alacritty::bring_forward(&connection, root, window),
        _ => false,
    })
}

/// Whether the tab is the one in front (#210): the window in front is the
/// terminal's, `app`, and shows it. None when that can't be told.
pub fn shown(app: u32, tab: &dyn Tab) -> Option<bool> {
    // During a reply its mark stays alone in the title.
    let _turn = alacritty::try_turn()?;
    let (connection, root) = alacritty::connect()?;
    let front = alacritty::front(&connection, root)?;
    if alacritty::owner_of(&connection, front) != Some(app) {
        return Some(false);
    }
    let mark = warp::mark();
    let _title = Restored::new(tab.mark(&connection, root, &mark)?);
    let look = || tab.find(&connection, root, &mark);
    let again = || tab.mark_again(&mark);
    match shows(&look, &again, Duration::from_millis(500)).0 {
        Match::Front => Some(true),
        Match::Several => None,
        Match::Elsewhere | Match::None => Some(false),
    }
}

/// Brings the tab forward, makes sure it is the one with the keyboard, and
/// hands its window to `work` with a check that it still shows the tab. Holds
/// the typing turn throughout.
pub fn in_tab(
    pid: u32,
    app: u32,
    tab: &dyn Tab,
    work: impl FnOnce(Window, Still<'_>) -> Result<(), ()>,
) -> Result<(), DeliveryError> {
    let _one_at_a_time = alacritty::turn();
    // A suspended session's tab reads for another program; nothing has moved yet.
    match process::in_foreground(pid) {
        Some(true) => {}
        refused => {
            alacritty::forget_previous();
            return Err(match refused {
                Some(false) => DeliveryError::Unsure(Doubt::Taken),
                _ => DeliveryError::Unreachable,
            });
        }
    }
    let (connection, root) = alacritty::connect().ok_or(DeliveryError::Unreachable)?;
    // The terminal comes forward before the window is known.
    let back = alacritty::back(&connection, root);
    let result = in_tab_now(pid, tab, &connection, root, work);
    // The tab before has come back by now: Konsole says which one has the
    // keyboard only as long as its window does.
    alacritty::give_back(&connection, root, Some(app), back, result.is_ok());
    result
}

fn in_tab_now(
    pid: u32,
    tab: &dyn Tab,
    connection: &RustConnection,
    root: Window,
    work: impl FnOnce(Window, Still<'_>) -> Result<(), ()>,
) -> Result<(), DeliveryError> {
    let mut selected = Restored::new(
        tab.select(connection, root)
            .ok_or(DeliveryError::Unsure(Doubt::NotShown))?,
    );
    let mark = warp::mark();
    let _title = Restored::new(
        tab.mark(connection, root, &mark)
            .ok_or(DeliveryError::Unreachable)?,
    );
    let look = || tab.find(connection, root, &mark);
    let again = || tab.mark_again(&mark);
    let window = match settle(&look, &again, Duration::from_secs(1)) {
        (Match::Front | Match::Elsewhere, Some(window)) => window,
        (Match::Several, _) => return Err(DeliveryError::Unsure(Doubt::Several)),
        _ => return Err(DeliveryError::Unsure(Doubt::NotShown)),
    };
    // Every step: the session still reads its tab, and that window alone
    // shows the mark again, written once more since the session may retitle.
    // What stopped the typing, to say why.
    let stopped = std::cell::Cell::new(None);
    let still = |window: Window| {
        if process::in_foreground(pid) != Some(true) {
            stopped.set(Some(Doubt::Taken));
            return false;
        }
        again();
        let found = shows(&look, &again, STEP);
        let ok = found == (Match::Front, Some(window));
        if !ok {
            stopped.set(Some(match found.0 {
                Match::Several => Doubt::Several,
                _ => Doubt::NotShown,
            }));
        }
        ok
    };
    let result = work(window, &still);
    // A key the terminal hasn't taken yet would go to the tab before.
    if x11::caught_up(window, TAKEN) != Some(true) {
        selected.0 = None;
    }
    result.map_err(|()| {
        stopped
            .get()
            .map_or(DeliveryError::Unreachable, DeliveryError::Unsure)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_title_is_saved_on_the_terminals_stack_then_given_back() {
        assert_eq!(mark_sequence("m"), "\u{1b}[22t\u{1b}]2;m\u{7}");
        assert_eq!(title_sequence("m"), "\u{1b}]2;m\u{7}");
        assert_eq!(RESTORE, "\u{1b}[23t");
    }

    #[test]
    fn only_a_pseudo_terminal_is_written_to() {
        assert!(!write_terminal("/etc/passwd", "x"));
        assert!(!write_terminal("", "x"));
    }

    #[test]
    fn one_window_alone_shows_the_tab() {
        assert_eq!(place(&[7], Some(7)), (Match::Front, Some(7)));
        assert_eq!(place(&[7], Some(3)), (Match::Elsewhere, Some(7)));
        assert_eq!(place(&[7], None), (Match::Elsewhere, Some(7)));
        assert_eq!(place(&[], Some(7)), (Match::None, None));
        assert_eq!(place(&[7, 8], Some(7)), (Match::Several, None));
    }

    #[test]
    fn a_session_counts_only_on_the_device_of_the_tab_above_it() {
        let chain = |names: &[&str]| -> Vec<Entry> {
            names
                .iter()
                .enumerate()
                .map(|(i, n)| Entry {
                    pid: 100 + i as u32,
                    name: (*n).into(),
                })
                .collect()
        };
        let devices = |pid: u32| match pid {
            100 | 101 => Some("/dev/pts/3".to_owned()),
            102 => Some("/dev/pts/9".to_owned()),
            _ => None,
        };
        // claude in the pane's shell, under Warp's terminal server.
        assert!(on_tab_device(
            &chain(&["claude", "bash", "warp", "warp"]),
            &warp::is_warp,
            &devices
        ));
        // claude in an xterm started from a Warp tab: a device of its own.
        assert!(!on_tab_device(
            &chain(&["claude", "bash", "xterm", "bash", "warp", "warp"]),
            &warp::is_warp,
            &|pid| match pid {
                100 | 101 => Some("/dev/pts/7".to_owned()),
                103 => Some("/dev/pts/3".to_owned()),
                _ => None,
            }
        ));
        assert!(!on_tab_device(
            &chain(&["claude", "bash"]),
            &warp::is_warp,
            &devices
        ));
    }

    /// Settles on what each look in turn finds, the last one standing, and
    /// says whether the mark went back.
    fn settled(looks: &[Found]) -> (Found, bool) {
        let at = std::cell::Cell::new(0);
        let marked = std::cell::Cell::new(false);
        let found = settle(
            &|| {
                let now = looks[at.get().min(looks.len() - 1)];
                at.set(at.get() + 1);
                now
            },
            &|| marked.set(true),
            Duration::from_millis(50),
        );
        (found, marked.get())
    }

    #[test]
    fn a_tab_counts_once_one_window_keeps_showing_it() {
        const NONE: Found = (Match::None, None);
        const SEVERAL: Found = (Match::Several, None);
        let front = (Match::Front, Some(7));
        assert_eq!(settled(&[NONE, front]), (front, false));
        let behind = (Match::Elsewhere, Some(7));
        assert_eq!(settled(&[behind]), (behind, false));
        assert_eq!(settled(&[NONE]), (NONE, false));
        // Two windows at once, or one after the other.
        assert_eq!(settled(&[SEVERAL]), (SEVERAL, false));
        assert_eq!(settled(&[front, SEVERAL]), (SEVERAL, false));
        assert_eq!(
            settled(&[front, (Match::Elsewhere, Some(8))]),
            (SEVERAL, false)
        );
        // Retitled by the session meanwhile: the mark goes back.
        assert_eq!(settled(&[front, NONE, NONE, front]), (front, true));
        assert_eq!(settled(&[front, NONE]), (NONE, true));
    }

    #[test]
    fn a_mark_the_session_titled_its_tab_over_goes_back_until_it_shows() {
        let marks = std::cell::Cell::new(0);
        let front = (Match::Front, Some(7));
        let look = || match marks.get() {
            0 | 1 => (Match::None, None),
            _ => front,
        };
        let again = || marks.set(marks.get() + 1);
        assert_eq!(shows(&look, &again, Duration::from_secs(5)), front);
        assert_eq!(marks.get(), 2);
    }

    #[test]
    fn what_was_changed_comes_back_however_the_work_ends() {
        let back = std::cell::Cell::new(0);
        let work = |fails: bool| -> Result<(), ()> {
            let _restored = Restored::new(Box::new(|| back.set(back.get() + 1)));
            if fails { Err(()) } else { Ok(()) }
        };
        let _ = work(true);
        let _ = work(false);
        assert_eq!(back.get(), 2);
    }
}
