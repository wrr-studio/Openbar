// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Brings a terminal or editor window forward on X11: the window manager lists
//! windows with the pid of the program that owns each, and is asked to
//! activate one the way a taskbar does. On Wayland the compositor is asked
//! instead, where it can be (`wm.rs`).

use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant};

use x11rb::connection::Connection;
use x11rb::properties::WmHints;
use x11rb::protocol::Event;
use x11rb::protocol::xfixes::{ConnectionExt as _, SelectionEventMask};
use x11rb::protocol::xproto::{
    Atom, AtomEnum, ChangeWindowAttributesAux, ClientMessageEvent, ConnectionExt, EventMask,
    MapState, Window,
};
use x11rb::rust_connection::RustConnection;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Candidate {
    pub window: Window,
    pub pid: u32,
    pub title: String,
}

/// The window to raise: of the program nearest the session in `pids`, then
/// one whose title names the folder, then the topmost. `windows` runs from
/// the bottom of the stack to the top.
pub fn pick(windows: &[Candidate], pids: &[u32], cwd: &str) -> Option<Window> {
    let folder = cwd
        .trim_end_matches('/')
        .rsplit('/')
        .next()
        .filter(|f| !f.is_empty());
    pids.iter().find_map(|pid| {
        let own: Vec<_> = windows.iter().filter(|w| w.pid == *pid).collect();
        own.iter()
            .rev()
            .find(|w| folder.is_some_and(|f| w.title.contains(f)))
            .or_else(|| own.last())
            .map(|w| w.window)
    })
}

pub fn atom(connection: &RustConnection, name: &str) -> Option<Atom> {
    Some(
        connection
            .intern_atom(false, name.as_bytes())
            .ok()?
            .reply()
            .ok()?
            .atom,
    )
}

fn cardinals(
    connection: &RustConnection,
    window: Window,
    property: Atom,
    kind: impl Into<Atom>,
) -> Vec<u32> {
    connection
        .get_property(false, window, property, kind, 0, 4096)
        .ok()
        .and_then(|cookie| cookie.reply().ok())
        .and_then(|reply| Some(reply.value32()?.collect()))
        .unwrap_or_default()
}

fn title(connection: &RustConnection, window: Window, name: Atom, utf8: Atom) -> String {
    connection
        .get_property(false, window, name, utf8, 0, 1024)
        .ok()
        .and_then(|cookie| cookie.reply().ok())
        .map(|reply| String::from_utf8_lossy(&reply.value).into_owned())
        .unwrap_or_default()
}

/// A window's text property by its name, when it has one.
pub fn text(connection: &RustConnection, window: Window, name: &str) -> Option<String> {
    let value = title(
        connection,
        window,
        atom(connection, name)?,
        atom(connection, "UTF8_STRING")?,
    );
    (!value.is_empty()).then_some(value)
}

/// The window a dialog belongs to.
pub fn transient_for(connection: &RustConnection, window: Window) -> Option<Window> {
    cardinals(
        connection,
        window,
        AtomEnum::WM_TRANSIENT_FOR.into(),
        AtomEnum::WINDOW,
    )
    .first()
    .copied()
}

/// Has the server tell of every copy a program makes from now on.
pub fn hear_copies(connection: &RustConnection, root: Window) -> bool {
    let hear = || {
        let clipboard = atom(connection, "CLIPBOARD")?;
        connection.xfixes_query_version(5, 0).ok()?.reply().ok()?;
        connection
            .xfixes_select_selection_input(root, clipboard, SelectionEventMask::SET_SELECTION_OWNER)
            .ok()?
            .check()
            .ok()
    };
    hear().is_some()
}

/// Whether the program `window` belongs to copied something since the last look.
pub fn copied_by(connection: &RustConnection, window: Window) -> bool {
    // An answer comes after every event before it.
    let _ = connection.get_input_focus().map(|cookie| cookie.reply());
    let program = |w: Window| w & !connection.setup().resource_id_mask;
    let mut copied = false;
    while let Ok(Some(event)) = connection.poll_for_event() {
        if let Event::XfixesSelectionNotify(copy) = event {
            copied |= program(copy.owner) == program(window);
        }
    }
    copied
}

/// Waits until the program of `window` has taken every key and event sent to
/// it: its answer to a ping comes after them. False when it doesn't answer in
/// time, None when it takes no pings.
pub fn caught_up(window: Window, timeout: Duration) -> Option<bool> {
    static PINGS: AtomicU32 = AtomicU32::new(1);
    // A connection of its own: no event another one waits for is lost.
    let (connection, screen) = RustConnection::connect(None).ok()?;
    let root = connection.setup().roots.get(screen)?.root;
    let protocols = atom(&connection, "WM_PROTOCOLS")?;
    let ping = atom(&connection, "_NET_WM_PING")?;
    if !cardinals(&connection, window, protocols, AtomEnum::ATOM).contains(&ping) {
        return None;
    }
    // The answer goes to the root window, from GTK under one of these masks
    // and from Qt under the other.
    let hear = ChangeWindowAttributesAux::new()
        .event_mask(EventMask::SUBSTRUCTURE_NOTIFY | EventMask::STRUCTURE_NOTIFY);
    connection
        .change_window_attributes(root, &hear)
        .ok()?
        .check()
        .ok()?;
    let number = PINGS.fetch_add(1, Ordering::Relaxed);
    let event = ClientMessageEvent::new(32, window, protocols, [ping, number, window, 0, 0]);
    connection
        .send_event(false, window, EventMask::NO_EVENT, event)
        .ok()?
        .check()
        .ok()?;
    let deadline = Instant::now() + timeout;
    loop {
        match connection.poll_for_event().ok()? {
            Some(Event::ClientMessage(answer))
                if answer.window == root && answer.data.as_data32()[..2] == [ping, number] =>
            {
                return Some(true);
            }
            Some(_) => {}
            None if Instant::now() > deadline => return Some(false),
            None => std::thread::sleep(Duration::from_millis(2)),
        }
    }
}

/// Whether the window is on the screen: not hidden, minimized or on another
/// workspace.
pub fn is_shown(connection: &RustConnection, window: Window) -> bool {
    connection
        .get_window_attributes(window)
        .ok()
        .and_then(|c| c.reply().ok())
        .is_some_and(|a| a.map_state == MapState::VIEWABLE)
}

/// Whether the window is on the screen and lets the window manager give it the
/// keyboard.
pub fn takes_keyboard(connection: &RustConnection, window: Window) -> bool {
    let hints = WmHints::get(connection, window)
        .ok()
        .and_then(|c| c.reply().ok())
        .flatten();
    is_shown(connection, window) && hints.is_none_or(|h| h.input != Some(false))
}

/// The windows the window manager lists for program `pid`, with their titles.
pub fn windows_of(connection: &RustConnection, root: Window, pid: u32) -> Vec<(Window, String)> {
    let (Some(list), Some(owner), Some(name), Some(utf8)) = (
        atom(connection, "_NET_CLIENT_LIST"),
        atom(connection, "_NET_WM_PID"),
        atom(connection, "_NET_WM_NAME"),
        atom(connection, "UTF8_STRING"),
    ) else {
        return Vec::new();
    };
    cardinals(connection, root, list, AtomEnum::WINDOW)
        .into_iter()
        .filter(|window| pid_of(connection, *window, owner) == Some(pid))
        .map(|window| (window, title(connection, window, name, utf8)))
        .collect()
}

/// The window the window manager calls active, if any.
pub fn active_window(connection: &RustConnection, root: Window, active: Atom) -> Option<Window> {
    cardinals(connection, root, active, AtomEnum::WINDOW)
        .first()
        .copied()
        .filter(|window| *window != 0)
}

/// The pid of the program that owns `window`, if it says.
pub fn pid_of(connection: &RustConnection, window: Window, pid: Atom) -> Option<u32> {
    cardinals(connection, window, pid, AtomEnum::CARDINAL)
        .first()
        .copied()
}

/// Asks the window manager to activate `window`, as a taskbar does.
pub fn activate(connection: &RustConnection, root: Window, active: Atom, window: Window) -> bool {
    // Source 2 says a pager asked, which window managers honour without a user timestamp.
    let event = ClientMessageEvent::new(32, window, active, [2, 0, 0, 0, 0]);
    let sent = connection.send_event(
        false,
        root,
        EventMask::SUBSTRUCTURE_REDIRECT | EventMask::SUBSTRUCTURE_NOTIFY,
        event,
    );
    // `check` waits for the server to answer, so the request is handled before the connection closes.
    sent.is_ok_and(|cookie| cookie.check().is_ok())
}

/// The program owning the window the window manager calls active (#210).
pub fn active_pid() -> Option<u32> {
    // On Wayland the compositor knows, and XWayland only of its own windows.
    if super::wm::available() {
        return super::wm::active_pid();
    }
    let (connection, screen) = RustConnection::connect(None).ok()?;
    let root = connection.setup().roots.get(screen)?.root;
    let window = active_window(&connection, root, atom(&connection, "_NET_ACTIVE_WINDOW")?)?;
    pid_of(&connection, window, atom(&connection, "_NET_WM_PID")?)
}

/// Raises the window of the nearest program in `pids` that has one.
pub fn raise(pids: &[u32], cwd: &str) -> bool {
    if super::wm::available() {
        return super::wm::raise(pids, cwd);
    }
    let Ok((connection, screen)) = RustConnection::connect(None) else {
        return false;
    };
    let Some(root) = connection.setup().roots.get(screen).map(|s| s.root) else {
        return false;
    };
    let (Some(stacking), Some(pid), Some(name), Some(utf8), Some(active)) = (
        atom(&connection, "_NET_CLIENT_LIST_STACKING"),
        atom(&connection, "_NET_WM_PID"),
        atom(&connection, "_NET_WM_NAME"),
        atom(&connection, "UTF8_STRING"),
        atom(&connection, "_NET_ACTIVE_WINDOW"),
    ) else {
        return false;
    };
    let windows: Vec<Candidate> = cardinals(&connection, root, stacking, AtomEnum::WINDOW)
        .into_iter()
        .filter_map(|window| {
            let pid = *cardinals(&connection, window, pid, AtomEnum::CARDINAL).first()?;
            Some(Candidate {
                window,
                pid,
                title: title(&connection, window, name, utf8),
            })
        })
        .collect();
    let Some(window) = pick(&windows, pids, cwd) else {
        return false;
    };
    activate(&connection, root, active, window)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn w(window: Window, pid: u32, title: &str) -> Candidate {
        Candidate {
            window,
            pid,
            title: title.into(),
        }
    }

    #[test]
    fn the_nearest_program_wins_and_the_topmost_of_its_windows() {
        let windows = [w(1, 10, "a"), w(2, 20, "b"), w(3, 20, "c")];
        assert_eq!(pick(&windows, &[30, 20, 10], "/x/app"), Some(3));
        assert_eq!(pick(&windows, &[10, 20], "/x/app"), Some(1));
        assert_eq!(pick(&windows, &[99], "/x/app"), None);
    }

    #[test]
    fn a_title_naming_the_folder_beats_the_stack() {
        let windows = [w(1, 20, "~/work/app"), w(2, 20, "~/other")];
        assert_eq!(pick(&windows, &[20], "/home/me/work/app/"), Some(1));
    }

    /// By hand on a live X server: OPENBAR_RAISE_PIDS=12,34 cargo test live_raise -- --ignored
    #[test]
    #[ignore]
    fn live_raise() {
        let pids: Vec<u32> = std::env::var("OPENBAR_RAISE_PIDS")
            .unwrap()
            .split(',')
            .filter_map(|p| p.parse().ok())
            .collect();
        assert!(raise(&pids, "/x/app"));
    }
}
