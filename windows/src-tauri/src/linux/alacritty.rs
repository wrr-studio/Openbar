// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Alacritty on Linux (X11), where one process owns every window and a window
//! is one shell (#326). The shell's environment names its window,
//! `ALACRITTY_WINDOW_ID`, which on X11 is the X window itself. Open raises
//! exactly that window; a reply raises it, checks it is in front, pastes
//! through the clipboard (Ctrl+Shift+V, Alacritty's paste), presses Return,
//! then puts the clipboard and the focus back. Alacritty has no command that
//! types into a window, and nothing is typed when the window is not the one the
//! session runs in or loses the keyboard on the way.

use std::collections::HashMap;
use std::sync::atomic::{AtomicIsize, Ordering};
use std::time::{Duration, Instant};

use x11rb::connection::Connection;
use x11rb::protocol::xproto::{
    ConnectionExt as _, GrabMode, GrabStatus, KEY_PRESS_EVENT, KEY_RELEASE_EVENT, KeyButMask,
    Window,
};
use x11rb::protocol::xtest::ConnectionExt as _;
use x11rb::rust_connection::RustConnection;

use super::mark::Still;
use super::x11;
use crate::clipboard::native::{self, Payload};
use crate::fullscreen;
use crate::hosts::wezterm::{self, Step};

/// The variable Alacritty puts in its shell's environment: the X window id.
pub const WINDOW: &str = "ALACRITTY_WINDOW_ID";

/// Between the keys of a shortcut: a burst makes a busy terminal lose the paste.
const KEY_GAP: Duration = Duration::from_millis(10);
/// How long a terminal gets to ask for a paste. Without that it took none.
const PASTE_ASKED: Duration = Duration::from_secs(2);
/// How long it gets to put the words in, once it asked for them.
const PASTE_READ: Duration = Duration::from_millis(250);

/// How long a step waits for the person to let go of Shift, Ctrl, Alt or Super.
const LET_GO: Duration = Duration::from_secs(1);

/// The window that had the keyboard before the island took it, which gets it
/// back after a reply (0 for none).
static PREVIOUS: AtomicIsize = AtomicIsize::new(0);

/// One reply or key at a time: two at once would take the keyboard from each
/// other, and a paste could land in the other's window. Warp and the other
/// terminals with tabs take the same turn (#325, #540).
static TYPING: std::sync::Mutex<()> = std::sync::Mutex::new(());

/// The typing turn, held while a reply or a key is typed anywhere.
pub(super) fn turn() -> std::sync::MutexGuard<'static, ()> {
    TYPING.lock().unwrap_or_else(|e| e.into_inner())
}

/// The typing turn when nobody holds it: a look at which tab is in front
/// (#210) waits for no reply, and doesn't mark a title during one.
pub(super) fn try_turn() -> Option<std::sync::MutexGuard<'static, ()>> {
    match TYPING.try_lock() {
        Ok(guard) => Some(guard),
        Err(std::sync::TryLockError::Poisoned(e)) => Some(e.into_inner()),
        Err(std::sync::TryLockError::WouldBlock) => None,
    }
}

/// Forgets the remembered window: after any reply, so a later key in
/// Alacritty or Warp never gives the keyboard to a window from back then.
pub fn forget_previous() {
    PREVIOUS.store(0, Ordering::SeqCst);
}

/// Where the keyboard was before a terminal is typed into.
pub(super) struct Back {
    /// The window in front: Openbar's own for a reply from the island or the
    /// tray panel.
    front: Option<Window>,
    /// The app's window the person was in.
    person: Option<Window>,
}

/// Where the keyboard is now. The island names the window it took it from;
/// the tray panel names none, so that is the last app's window in front.
pub(super) fn back(connection: &RustConnection, root: Window) -> Back {
    let named = Window::try_from(PREVIOUS.swap(0, Ordering::SeqCst)).ok();
    let front = front(connection, root);
    let last = if front.is_some_and(|w| ours(connection, w)) {
        fullscreen::last_app().filter(|w| x11::is_shown(connection, *w))
    } else {
        front
    };
    Back {
        front,
        person: named.filter(|w| *w != 0).or(last),
    }
}

fn ours(connection: &RustConnection, window: Window) -> bool {
    owner_of(connection, window) == Some(std::process::id())
}

/// Gives the keyboard back once the terminal `app` is done with: to the
/// person's window, or after a refusal to Openbar's own, whose field still
/// has the words. A window the person went to meanwhile keeps it.
pub(super) fn give_back(
    connection: &RustConnection,
    root: Window,
    app: Option<u32>,
    back: Back,
    typed: bool,
) {
    if front(connection, root).is_some_and(|w| owner_of(connection, w) != app) {
        return;
    }
    let first = if typed {
        [back.person, back.front]
    } else {
        [back.front, back.person]
    };
    // The closed island and the hidden tray panel take none.
    let able = |w: &Window| {
        owner_of(connection, *w).is_some()
            && (!ours(connection, *w) || x11::takes_keyboard(connection, *w))
    };
    let _ = first
        .into_iter()
        .flatten()
        .filter(able)
        .any(|w| bring_forward(connection, root, w));
    // A second try after a refusal gives it back to the same window.
    if let Some(person) = back.person {
        fullscreen::set_last_app(person);
    }
}

/// What a terminal adds to typing into its window.
#[derive(Clone, Copy, Default)]
pub(super) struct Also<'a> {
    /// Must hold before every step too, besides the window having the
    /// keyboard: it still shows the session's tab (#325).
    pub still: Option<Still<'a>>,
    pub paste: Paste,
}

/// How a terminal takes a paste.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) enum Paste {
    /// It reads the clipboard at the shortcut.
    #[default]
    Reads,
    /// It asks before it pastes a line break: Xfce Terminal (#540).
    Asks,
    /// It hears of a new copy a moment later, and gives the shortcut to the
    /// session until then: Ghostty (#540).
    Hears,
}

impl<'a> Also<'a> {
    pub fn tab(still: Still<'a>) -> Self {
        Self {
            still: Some(still),
            paste: Paste::Reads,
        }
    }
}

pub fn remember_previous(window: isize) {
    PREVIOUS.store(window, Ordering::SeqCst);
}

/// The window the shell's environment names, when it names one.
pub fn window_of(environment: &HashMap<String, String>) -> Option<u32> {
    environment
        .get(WINDOW)?
        .trim()
        .parse::<u32>()
        .ok()
        .filter(|window| *window != 0)
}

/// Whether a window owned by `owner` is the one of a session whose process
/// has `ancestors`: the id in an environment can be stale or another
/// terminal's, and one Alacritty process owns all its windows.
pub fn belongs(owner: Option<u32>, ancestors: &[u32]) -> bool {
    owner.is_some_and(|pid| ancestors.contains(&pid))
}

pub(super) fn connect() -> Option<(RustConnection, Window)> {
    let (connection, screen) = RustConnection::connect(None).ok()?;
    let root = connection.setup().roots.get(screen)?.root;
    Some((connection, root))
}

pub(super) fn owner_of(connection: &RustConnection, window: Window) -> Option<u32> {
    connection
        .get_window_attributes(window)
        .ok()?
        .reply()
        .ok()?;
    x11::pid_of(connection, window, x11::atom(connection, "_NET_WM_PID")?)
}

/// Whether X has the window, and a process above the session owns it.
pub fn holds(window: u32, ancestors: &[u32]) -> bool {
    connect().is_some_and(|(connection, _)| belongs(owner_of(&connection, window), ancestors))
}

/// Whether the X server's input focus is `window` or a window inside it: the
/// manager reports a window active a moment before the keyboard follows, and
/// keys sent in that moment go to the window the person was in.
fn has_keyboard(connection: &RustConnection, root: Window, window: Window) -> bool {
    let Some(mut current) = connection
        .get_input_focus()
        .ok()
        .and_then(|c| c.reply().ok())
        .map(|r| r.focus)
    else {
        return false;
    };
    for _ in 0..8 {
        if current == window {
            return true;
        }
        if current == root || current == 0 {
            return false;
        }
        let Some(parent) = connection
            .query_tree(current)
            .ok()
            .and_then(|c| c.reply().ok())
            .map(|r| r.parent)
        else {
            return false;
        };
        current = parent;
    }
    false
}

/// Whether another program holds the whole keyboard: a locked screen or an
/// open menu gets every key then, whatever window has the focus.
fn keyboard_held(connection: &RustConnection, root: Window) -> bool {
    let taken = connection
        .grab_keyboard(
            false,
            root,
            x11rb::CURRENT_TIME,
            GrabMode::ASYNC,
            GrabMode::ASYNC,
        )
        .ok()
        .and_then(|cookie| cookie.reply().ok())
        .is_some_and(|reply| reply.status == GrabStatus::SUCCESS);
    if taken {
        let _ = connection
            .ungrab_keyboard(x11rb::CURRENT_TIME)
            .map(|cookie| cookie.check());
    }
    !taken
}

/// Whether Shift, Ctrl, Alt or Super is down: still held after the shortcut
/// that sent the reply, or for the next one (Alt+Tab). With one of them the
/// paste is some other key to the session, and Return may break the line.
fn modifier_down(connection: &RustConnection, root: Window) -> bool {
    let modifiers = KeyButMask::SHIFT | KeyButMask::CONTROL | KeyButMask::MOD1 | KeyButMask::MOD4;
    connection
        .query_pointer(root)
        .ok()
        .and_then(|cookie| cookie.reply().ok())
        .is_some_and(|pointer| pointer.mask.intersects(modifiers))
}

/// `text` without control characters, line breaks and tabs aside: copied from
/// a terminal's output, they make Ghostty and Konsole ask before they paste.
fn plain(text: &str) -> String {
    let kept = |c: &char| !c.is_control() || matches!(c, '\n' | '\r' | '\t');
    text.chars().filter(kept).collect()
}

/// What `look` finds, asked again and again for at most `timeout`.
fn within<T>(timeout: Duration, look: impl Fn() -> Option<T>) -> Option<T> {
    let deadline = Instant::now() + timeout;
    loop {
        let found = look();
        if found.is_some() || Instant::now() > deadline {
            return found;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
}

pub(super) fn front(connection: &RustConnection, root: Window) -> Option<Window> {
    x11::active_window(
        connection,
        root,
        x11::atom(connection, "_NET_ACTIVE_WINDOW")?,
    )
}

/// Whether the window is the one in front.
pub fn focused(window: u32) -> Option<bool> {
    let (connection, root) = connect()?;
    Some(front(&connection, root) == Some(window))
}

/// Brings the window forward and waits until the window manager says it is
/// and the keyboard is in it.
pub(super) fn bring_forward(connection: &RustConnection, root: Window, window: Window) -> bool {
    let Some(active) = x11::atom(connection, "_NET_ACTIVE_WINDOW") else {
        return false;
    };
    let ready = || {
        x11::active_window(connection, root, active) == Some(window)
            && has_keyboard(connection, root, window)
    };
    if !ready() && !x11::activate(connection, root, active, window) {
        return false;
    }
    within(Duration::from_millis(800), || ready().then_some(())).is_some()
}

/// Raises the window; true once it is in front.
pub fn focus(window: u32) -> bool {
    connect().is_some_and(|(connection, root)| bring_forward(&connection, root, window))
}

fn keycode(connection: &RustConnection, keysym: u32) -> Option<u8> {
    let setup = connection.setup();
    let (min, max) = (setup.min_keycode, setup.max_keycode);
    let map = connection
        .get_keyboard_mapping(min, max - min + 1)
        .ok()?
        .reply()
        .ok()?;
    let per = usize::from(map.keysyms_per_keycode);
    map.keysyms
        .chunks(per)
        .position(|syms| syms.contains(&keysym))
        .map(|i| min + i as u8)
}

/// Presses the keys in order and releases them in reverse, through XTEST. The
/// last one is pressed only while `window` has the keyboard, with the X server
/// held from the look to the key: a window that comes forward meanwhile would
/// get it.
fn chord(connection: &RustConnection, root: Window, window: Window, keysyms: &[u32]) -> bool {
    let Some(codes) = keysyms
        .iter()
        .map(|sym| keycode(connection, *sym))
        .collect::<Option<Vec<u8>>>()
    else {
        return false;
    };
    let Some((last, modifiers)) = codes.split_last() else {
        return false;
    };
    // `check` waits for the server, so no key is queued when the connection closes.
    let send = |kind: u8, code: u8| {
        connection
            .xtest_fake_input(kind, code, 0, root, 0, 0, 0)
            .is_ok_and(|cookie| cookie.check().is_ok())
    };
    let gap = || std::thread::sleep(KEY_GAP);
    let mut pressed = modifiers.iter().all(|code| {
        let sent = send(KEY_PRESS_EVENT, *code);
        gap();
        sent
    });
    if pressed {
        let _ = connection.grab_server().map(|cookie| cookie.check());
        pressed = has_keyboard(connection, root, window) && send(KEY_PRESS_EVENT, *last);
        let _ = connection.ungrab_server().map(|cookie| cookie.check());
    }
    if pressed {
        gap();
        pressed = send(KEY_RELEASE_EVENT, *last);
    }
    for code in modifiers.iter().rev() {
        gap();
        pressed &= send(KEY_RELEASE_EVENT, *code);
    }
    pressed
}

const CONTROL: u32 = 0xffe3;
const SHIFT: u32 = 0xffe1;
const KEY_V: u32 = 0x76;
const RETURN: u32 = 0xff0d;
const TAB: u32 = 0xff09;
const ESCAPE: u32 = 0xff1b;

/// What a reply needs of the keyboard, the clock and the window.
trait Typist {
    fn paste(&mut self, text: &str) -> bool;
    fn enter(&mut self) -> bool;
    fn wait(&mut self, millis: u64);
    /// Whether the terminal has taken what was sent to it.
    fn caught_up(&mut self) -> bool;
    /// Whether the session's window still has the keyboard.
    fn in_front(&mut self) -> bool;
}

/// Plays the steps of a reply, and stops at the first one that finds the
/// window no longer in front: what is not sure is not typed. The Return
/// waits for `may_return` too (#497), asked before the window is: the look
/// at the session takes a moment, and the window may lose the keyboard
/// meanwhile, so its check sits right before the key. A wait checks nothing:
/// a window lost once the words went in is noticed after `may_return`, which
/// tells the caller they did.
fn play(steps: &[Step], typist: &mut impl Typist, may_return: &dyn Fn() -> bool) -> Result<(), ()> {
    for step in steps {
        let done = match step {
            Step::Paste(content) => typist.in_front() && typist.paste(content),
            Step::Enter => {
                // Ghostty, stuck after it read the words, takes the key first.
                let taken = typist.caught_up();
                may_return() && taken && typist.in_front() && typist.enter()
            }
            Step::Wait(millis) => {
                typist.wait(*millis);
                true
            }
        };
        if !done {
            return Err(());
        }
    }
    Ok(())
}

struct Keyboard<'a> {
    connection: &'a RustConnection,
    root: Window,
    window: Window,
    also: Also<'a>,
}

impl Keyboard<'_> {
    fn press(&self, keysyms: &[u32]) -> bool {
        self.press_in(self.window, keysyms)
    }

    fn press_in(&self, window: Window, keysyms: &[u32]) -> bool {
        chord(self.connection, self.root, window, keysyms)
    }

    /// The dialogs open over the window.
    fn dialogs(&self) -> Vec<Window> {
        let Some(app) = owner_of(self.connection, self.window) else {
            return Vec::new();
        };
        x11::windows_of(self.connection, self.root, app)
            .into_iter()
            .map(|(window, _)| window)
            .filter(|w| x11::transient_for(self.connection, *w) == Some(self.window))
            .collect()
    }

    /// Pastes a line break into Xfce Terminal, which asks first in a dialog
    /// over the window (#540). Its "Paste" has the keyboard, so Return says
    /// yes; in 1.1.4 "Cancel" has it, with "Paste" the next button. After a
    /// yes the terminal copies the text itself: without that the paste is
    /// tried once more the other way.
    fn paste_asked(&self, copy: &native::Offer) -> bool {
        if !x11::hear_copies(self.connection, self.root) {
            return false;
        }
        for answer in [&[RETURN][..], &[TAB, RETURN]] {
            let open = self.dialogs();
            let question = || self.dialogs().into_iter().find(|w| !open.contains(w));
            let before = copy.reads();
            if !self.press(&[CONTROL, SHIFT, KEY_V]) {
                return false;
            }
            // It reads the text to look for the line break, and once more to
            // paste it when the question is turned off.
            let pasted = || before.is_some_and(|n| copy.reads() >= Some(n + 2));
            let asked = within(PASTE_ASKED, || {
                question().map(Some).or_else(|| pasted().then_some(None))
            });
            let Some(Some(dialog)) = asked else {
                return asked.is_some() || before.is_none();
            };
            let answered = bring_forward(self.connection, self.root, dialog)
                && answer.iter().all(|key| self.press_in(dialog, &[*key]))
                && within(Duration::from_secs(1), || {
                    question().is_none().then_some(())
                })
                .is_some();
            if !answered {
                // Left open, the question would hold up the terminal.
                if front(self.connection, self.root) == Some(dialog) {
                    let _ = self.press_in(dialog, &[ESCAPE]);
                }
                return false;
            }
            if !bring_forward(self.connection, self.root, self.window) {
                return false;
            }
            if x11::copied_by(self.connection, self.window) {
                return true;
            }
        }
        false
    }
}

impl Typist for Keyboard<'_> {
    fn paste(&mut self, text: &str) -> bool {
        let text = plain(text);
        let Some(copy) = native::offer(&text) else {
            return false;
        };
        // GNOME Terminal pastes nothing until it has looked at a new copy, and
        // one that is stuck would paste what the clipboard holds later.
        if !self.caught_up() {
            return false;
        }
        std::thread::sleep(Duration::from_millis(match self.also.paste {
            Paste::Hears => 200,
            _ => 40,
        }));
        if !self.caught_up() || !self.in_front() {
            return false;
        }
        let asks = self.also.paste == Paste::Asks && text.contains(['\n', '\r']);
        // The terminal's own copy of the reply stays out of the history too.
        let _unrecorded = asks.then(native::unrecorded);
        let pasted = if asks {
            self.paste_asked(&copy)
        } else {
            let before = copy.reads();
            let read = || (before.is_none() || copy.reads() > before).then_some(());
            self.press(&[CONTROL, SHIFT, KEY_V]) && within(PASTE_ASKED, read).is_some()
        };
        if pasted {
            std::thread::sleep(PASTE_READ);
        }
        pasted
    }

    fn enter(&mut self) -> bool {
        self.press(&[RETURN])
    }

    fn wait(&mut self, millis: u64) {
        std::thread::sleep(Duration::from_millis(millis));
    }

    fn caught_up(&mut self) -> bool {
        x11::caught_up(self.window, PASTE_ASKED) != Some(false)
    }

    fn in_front(&mut self) -> bool {
        let free = || (!modifier_down(self.connection, self.root)).then_some(());
        // The look at the tab takes a moment, and the keyboard may go to
        // another window meanwhile, so it is asked about last.
        within(LET_GO, free).is_some()
            && self.also.still.is_none_or(|still| still(self.window))
            && front(self.connection, self.root) == Some(self.window)
            && has_keyboard(self.connection, self.root, self.window)
    }
}

/// What the clipboard held, as something to write back.
fn payload_of(content: crate::clipboard::history::Content) -> Payload {
    use crate::clipboard::history::Content;
    match content {
        Content::Text(text) => Payload::Text(text),
        Content::Image { png, .. } => Payload::Image(png),
        Content::Files(paths) => Payload::Files(paths),
    }
}

/// Does `work` with the window in front and its keyboard, then gives the
/// keyboard back (`give_back`). For a tab `mark::in_tab` does that. The
/// caller holds the typing turn.
fn in_window_now<T>(
    window: u32,
    ancestors: &[u32],
    also: Also<'_>,
    work: impl FnOnce(&mut Keyboard<'_>) -> Result<T, ()>,
) -> Result<T, ()> {
    let (connection, root) = connect().ok_or(())?;
    let app = owner_of(&connection, window);
    if !belongs(app, ancestors) {
        return Err(());
    }
    let back = also.still.is_none().then(|| back(&connection, root));
    let free = || (!keyboard_held(&connection, root)).then_some(());
    let result = if bring_forward(&connection, root, window)
        && within(Duration::from_millis(300), free).is_some()
    {
        work(&mut Keyboard {
            connection: &connection,
            root,
            window,
            also,
        })
    } else {
        Err(())
    };
    if let Some(back) = back {
        give_back(&connection, root, app, back, result.is_ok());
    }
    result
}

/// Types a reply into the window as a paste, then Return, and leaves the
/// clipboard and the keyboard as they were. A clipboard that held nothing is
/// emptied again. No Return when `may_return` says no right before it (#497).
pub fn send(
    window: u32,
    ancestors: &[u32],
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), ()> {
    let _one_at_a_time = turn();
    send_now(window, ancestors, Also::default(), text, images, may_return)
}

/// `send` for one who already holds the typing turn, with what a terminal
/// with tabs adds (#325, #540).
pub(super) fn send_now(
    window: u32,
    ancestors: &[u32],
    also: Also<'_>,
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), ()> {
    let saved = native::read(true);
    let was_empty = saved.is_none() && native::empty() == Some(true);
    in_window_now(window, ancestors, also, |keyboard| {
        let result = play(&wezterm::steps(text, images), keyboard, may_return);
        match saved {
            Some(content) => {
                let _ = native::write(&payload_of(content), true);
            }
            None if was_empty => {
                let _ = native::clear();
            }
            None => {}
        }
        result
    })
}

/// The keys, held together, that press `key` in Alacritty.
pub fn keysyms(key: crate::hosts::Key) -> Vec<u32> {
    use crate::hosts::Key;
    match key {
        Key::Enter => vec![RETURN],
        Key::Interrupt => vec![CONTROL, 0x63],
        Key::Down => vec![0xff54],
        Key::Space => vec![0x20],
        Key::Escape => vec![ESCAPE],
        Key::Tab => vec![TAB],
        Key::Digit(n) => vec![0x30 + u32::from(n.min(9))],
        Key::Letter(c) if c.is_ascii_uppercase() => vec![SHIFT, u32::from(c.to_ascii_lowercase())],
        Key::Letter(c) => vec![u32::from(c)],
        // ISO_Left_Tab with Shift, as X sends Shift+Tab.
        Key::BackTab => vec![SHIFT, 0xfe20],
        Key::ClearRow => vec![CONTROL, 0x75],
    }
}

/// Presses one key in the window, the way a reply is typed (#243, #244).
pub fn press(window: u32, ancestors: &[u32], key: crate::hosts::Key, times: u32) -> Result<(), ()> {
    let _one_at_a_time = turn();
    press_now(window, ancestors, Also::default(), key, times)
}

/// `press` for one who already holds the typing turn, as `send_now`.
pub(super) fn press_now(
    window: u32,
    ancestors: &[u32],
    also: Also<'_>,
    key: crate::hosts::Key,
    times: u32,
) -> Result<(), ()> {
    // All of them while the window is in front once, each only while it still is.
    in_window_now(window, ancestors, also, |keyboard| {
        if (0..times.max(1)).all(|_| keyboard.in_front() && keyboard.press(&keysyms(key))) {
            Ok(())
        } else {
            Err(())
        }
    })
}

#[cfg(test)]
mod tests {
    #[test]
    fn shift_tab_is_iso_left_tab_with_shift() {
        assert_eq!(
            super::keysyms(crate::hosts::Key::BackTab),
            vec![super::SHIFT, 0xfe20]
        );
        assert_eq!(super::keysyms(crate::hosts::Key::Tab), vec![0xff09]);
    }

    use super::*;

    #[derive(Default)]
    struct Fake {
        stuck: bool,
        log: Vec<String>,
        /// The step after which the window loses the keyboard.
        lose_after: Option<usize>,
        /// Set when the window loses the keyboard at some other moment.
        gone: std::rc::Rc<std::cell::Cell<bool>>,
    }

    impl Typist for Fake {
        fn paste(&mut self, text: &str) -> bool {
            self.log.push(format!("paste {text}"));
            true
        }
        fn enter(&mut self) -> bool {
            self.log.push("enter".into());
            true
        }
        fn wait(&mut self, millis: u64) {
            self.log.push(format!("wait {millis}"));
        }
        fn caught_up(&mut self) -> bool {
            !self.stuck
        }
        fn in_front(&mut self) -> bool {
            !self.gone.get() && self.lose_after.is_none_or(|n| self.log.len() < n)
        }
    }

    fn environment(value: &str) -> HashMap<String, String> {
        HashMap::from([(WINDOW.to_owned(), value.to_owned())])
    }

    #[test]
    fn the_window_is_the_one_the_shell_names() {
        assert_eq!(window_of(&environment("56623111")), Some(56_623_111));
        assert_eq!(window_of(&environment(" 42 ")), Some(42));
        assert_eq!(window_of(&environment("0")), None);
        assert_eq!(window_of(&environment("0x2a")), None, "only the decimal id");
        assert_eq!(window_of(&environment("")), None);
        assert_eq!(window_of(&HashMap::new()), None);
    }

    #[test]
    fn a_window_is_the_sessions_only_when_a_process_above_it_owns_it() {
        assert!(belongs(Some(300), &[100, 200, 300]));
        assert!(
            !belongs(Some(999), &[100, 200, 300]),
            "another terminal's window"
        );
        assert!(!belongs(None, &[100, 200, 300]), "a window X no longer has");
    }

    #[test]
    fn keys_are_the_ones_a_keyboard_would_press() {
        use crate::hosts::Key;
        assert_eq!(keysyms(Key::Enter), [RETURN]);
        assert_eq!(keysyms(Key::Interrupt), [CONTROL, 0x63], "Ctrl+C");
        assert_eq!(keysyms(Key::Digit(2)), [0x32]);
        assert_eq!(keysyms(Key::Letter('n')), [0x6e]);
        assert_eq!(keysyms(Key::Letter('N')), [SHIFT, 0x6e]);
        assert_eq!(keysyms(Key::Down), [0xff54]);
        assert_eq!(keysyms(Key::Escape), [0xff1b]);
    }

    #[test]
    fn a_reply_pastes_then_presses_return() {
        let mut fake = Fake::default();
        assert!(play(&wezterm::steps("run the tests", &[]), &mut fake, &|| true).is_ok());
        assert_eq!(fake.log, ["paste run the tests", "wait 80", "enter"]);
    }

    #[test]
    fn no_return_when_the_session_started_asking_meanwhile() {
        let mut fake = Fake::default();
        assert!(play(&wezterm::steps("run the tests", &[]), &mut fake, &|| false).is_err());
        assert_eq!(
            fake.log,
            ["paste run the tests", "wait 80"],
            "the words, no Return"
        );
    }

    #[test]
    fn the_window_is_checked_after_the_look_right_before_return() {
        // The window loses the keyboard while the session is looked at: the
        // Return must not go to whatever window has it now.
        let gone = std::rc::Rc::new(std::cell::Cell::new(false));
        let mut fake = Fake {
            gone: gone.clone(),
            ..Fake::default()
        };
        let look = || {
            gone.set(true);
            true
        };
        assert!(play(&wezterm::steps("run the tests", &[]), &mut fake, &look).is_err());
        assert_eq!(
            fake.log,
            ["paste run the tests", "wait 80"],
            "no Return into another window"
        );
    }

    #[test]
    fn nothing_more_is_typed_once_the_window_loses_the_keyboard() {
        let asked = std::cell::Cell::new(false);
        let look = || {
            asked.set(true);
            true
        };
        let gone_after_one = || Fake {
            lose_after: Some(1),
            ..Fake::default()
        };
        // An image went in, the words didn't: the caller isn't told they did.
        let mut fake = gone_after_one();
        let steps = wezterm::steps("look", &["/tmp/a.png".to_owned()]);
        assert!(play(&steps, &mut fake, &look).is_err());
        assert_eq!(fake.log, ["paste /tmp/a.png", "wait 60", "wait 1500"]);
        assert!(!asked.get());

        let mut fake = gone_after_one();
        assert!(play(&wezterm::steps("run the tests", &[]), &mut fake, &look).is_err());
        assert_eq!(
            fake.log,
            ["paste run the tests", "wait 80"],
            "the Return never goes to another window"
        );
        assert!(asked.get(), "the caller knows the words went in");

        asked.set(false);
        let mut fake = Fake {
            stuck: true,
            ..Fake::default()
        };
        assert!(play(&wezterm::steps("run the tests", &[]), &mut fake, &look).is_err());
        assert_eq!(fake.log, ["paste run the tests", "wait 80"]);
        assert!(asked.get(), "a stuck terminal gets no Return either");
    }

    #[test]
    fn control_characters_stay_out_of_a_paste() {
        assert_eq!(plain("a\u{1b}[201~b\u{3}c\u{9b}d"), "a[201~bcd");
        assert_eq!(plain("żółw\r\n\tdwa 🙂"), "żółw\r\n\tdwa 🙂");
    }

    #[test]
    fn an_image_is_pasted_as_its_path_before_the_text() {
        let mut fake = Fake::default();
        let steps = wezterm::steps("look", &["/tmp/a.png".to_owned()]);
        assert!(play(&steps, &mut fake, &|| true).is_ok());
        assert_eq!(
            fake.log.first().map(String::as_str),
            Some("paste /tmp/a.png")
        );
        assert_eq!(fake.log.last().map(String::as_str), Some("enter"));
    }

    /// Needs a real Alacritty with several windows on the X display in `DISPLAY`:
    /// `OPENBAR_LIVE_ALACRITTY=<window>,<log file the shell appends to>,<pid>...`.
    #[test]
    #[ignore = "needs a real Alacritty and an X display"]
    fn live_reply_lands_in_its_own_window() {
        let spec = std::env::var("OPENBAR_LIVE_ALACRITTY").expect("OPENBAR_LIVE_ALACRITTY");
        let mut parts = spec.split(',');
        let window: u32 = parts.next().unwrap().parse().unwrap();
        let log = parts.next().unwrap().to_owned();
        let ancestors: Vec<u32> = parts.map(|p| p.parse().unwrap()).collect();
        assert!(
            holds(window, &ancestors),
            "X has the window and the shell's terminal owns it"
        );
        // The clipboard is GTK's, on the thread that set it up: this one
        // runs its loop while the work runs on another.
        gtk::init().expect("GTK on the display");
        fn looping<T: Send + 'static>(work: impl FnOnce() -> T + Send + 'static) -> T {
            let worker = std::thread::spawn(work);
            while !worker.is_finished() {
                gtk::glib::MainContext::default().iteration(false);
                std::thread::sleep(Duration::from_millis(5));
            }
            worker.join().unwrap()
        }
        let reply = |text: &'static str| {
            let ancestors = ancestors.clone();
            looping(move || send(window, &ancestors, text, &[], &|| true))
        };
        let landed = |text: &str| {
            let deadline = Instant::now() + Duration::from_secs(3);
            loop {
                let read = std::fs::read_to_string(&log).unwrap_or_default();
                if read.lines().any(|l| l.ends_with(text)) {
                    return true;
                }
                if Instant::now() > deadline {
                    return false;
                }
                std::thread::sleep(Duration::from_millis(50));
            }
        };

        // Something on the clipboard comes back.
        assert!(looping(|| native::write(
            &Payload::Text("live marker".into()),
            true
        )));
        assert!(reply("live reply").is_ok());
        assert!(landed("live reply"), "the shell read it");
        let after = looping(|| native::read(false));
        assert!(
            matches!(&after, Some(crate::clipboard::history::Content::Text(t)) if t == "live marker"),
            "the clipboard came back, got {after:?}"
        );

        // An empty clipboard stays empty.
        assert!(looping(native::clear));
        assert_eq!(native::empty(), Some(true));
        assert!(reply("live empty").is_ok());
        assert!(landed("live empty"), "the shell read it");
        assert_eq!(native::empty(), Some(true), "the reply didn't stay on it");
    }

    /// Like `live_reply_lands_in_its_own_window`, for keys: the shell's log
    /// gets the down arrow, a digit and Ctrl+C.
    #[test]
    #[ignore = "needs a real Alacritty and an X display"]
    fn live_keys_land_in_its_own_window() {
        use crate::hosts::Key;
        let spec = std::env::var("OPENBAR_LIVE_ALACRITTY").expect("OPENBAR_LIVE_ALACRITTY");
        let mut parts = spec.split(',');
        let window: u32 = parts.next().unwrap().parse().unwrap();
        let _log = parts.next().unwrap();
        let ancestors: Vec<u32> = parts.map(|p| p.parse().unwrap()).collect();
        for key in [Key::Down, Key::Digit(2), Key::Letter('n'), Key::Interrupt] {
            assert!(press(window, &ancestors, key, 1).is_ok(), "{key:?}");
        }
    }
}
