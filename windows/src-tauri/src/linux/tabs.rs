// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! GNOME Terminal, Konsole, Xfce Terminal and Ghostty on Linux (X11), #540.
//! One process owns several windows, a window shows several tabs, and none of
//! them types into a tab for another program. The terminal selects the
//! session's tab where it can be asked to, `mark.rs` finds the window showing
//! it, and a reply goes in as a paste, as in Alacritty:
//!
//! - GNOME Terminal selects a tab the way its search in GNOME Shell does, by
//!   the id in `GNOME_TERMINAL_SCREEN`.
//! - Ghostty 1.4 selects one the way a click on its notification does, by the
//!   id in `GHOSTTY_SURFACE_ID`. An older one names no id: the tab has to be
//!   the selected one of its window.
//! - Konsole selects one by its session's number and says which session has
//!   the keyboard, so its titles are left alone.
//! - Xfce Terminal can't be asked: the tab has to be the selected one.

use std::cell::Cell;
use std::collections::HashMap;
use std::time::Duration;

use x11rb::protocol::xproto::Window;
use x11rb::rust_connection::RustConnection;
use zbus::blocking::{Connection, Proxy, connection::Builder};
use zbus::zvariant::{OwnedValue, Signature, Value};

use super::mark::{self, Found, Match, Tab, Undo};
use super::{alacritty, process, x11};
use crate::hosts::process::Entry;
use crate::hosts::{DeliveryError, Host, Key, Located};

/// The X window the tab was opened in. A tab dragged to another window keeps
/// the old one, so it is only looked at where nothing better tells.
const WINDOW: &str = "WINDOWID";
const GNOME_SCREEN: &str = "GNOME_TERMINAL_SCREEN";
const GHOSTTY_SURFACE: &str = "GHOSTTY_SURFACE_ID";
const KONSOLE_SERVICE: &str = "KONSOLE_DBUS_SERVICE";
const KONSOLE_WINDOW: &str = "KONSOLE_DBUS_WINDOW";
const KONSOLE_SESSION: &str = "KONSOLE_DBUS_SESSION";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Terminal {
    Gnome,
    Konsole,
    Xfce,
    Ghostty,
}

impl Terminal {
    /// By the name `hosts.rs` gives it.
    fn named(name: &str) -> Option<Self> {
        Some(match name {
            "GNOME Terminal" => Self::Gnome,
            "Konsole" => Self::Konsole,
            "Xfce Terminal" => Self::Xfce,
            "Ghostty" => Self::Ghostty,
            _ => return None,
        })
    }

    fn program(self) -> &'static str {
        match self {
            Self::Gnome => "gnome-terminal-server",
            Self::Konsole => "konsole",
            Self::Xfce => "xfce4-terminal",
            Self::Ghostty => "ghostty",
        }
    }
}

/// The tab a session runs in, when its terminal is one of these and shows its
/// windows on X11.
pub fn host(located: &Located, chain: &[Entry]) -> Option<Host> {
    host_with(located, chain, &process::terminal_of)
        .filter(|host| matches!(host, Host::LinuxTab { app_pid, .. } if mark::on_x11(*app_pid)))
}

fn host_with(
    located: &Located,
    chain: &[Entry],
    device: &dyn Fn(u32) -> Option<String>,
) -> Option<Host> {
    let Host::App { name } = &located.host else {
        return None;
    };
    let program = Terminal::named(name)?.program();
    let app = chain
        .iter()
        .find(|e| e.name.eq_ignore_ascii_case(program))?;
    mark::on_tab_device(chain, &|name| name == program, device).then(|| Host::LinuxTab {
        name: name.clone(),
        app_pid: app.pid,
    })
}

/// The tab of session `pid` in the terminal's process `app`.
struct SessionTab {
    terminal: Terminal,
    pid: u32,
    app: u32,
    environment: HashMap<String, String>,
    bus: Option<Connection>,
    /// Whether a window showed the mark yet.
    seen: Cell<bool>,
}

/// Nothing to put back.
fn kept() -> Undo<'static> {
    Box::new(|| {})
}

impl SessionTab {
    fn new(pid: u32, name: &str, app: u32) -> Option<Self> {
        Some(Self {
            terminal: Terminal::named(name)?,
            pid,
            app,
            environment: process::environment_values(
                pid,
                &[
                    WINDOW,
                    GNOME_SCREEN,
                    GHOSTTY_SURFACE,
                    KONSOLE_SERVICE,
                    KONSOLE_WINDOW,
                    KONSOLE_SESSION,
                ],
            ),
            bus: Builder::session()
                .and_then(|b| b.method_timeout(Duration::from_secs(2)).build())
                .ok(),
            seen: Cell::new(false),
        })
    }

    /// The window the tab was opened in, while the terminal still has it.
    fn window(&self, connection: &RustConnection) -> Option<Window> {
        let window = self.environment.get(WINDOW)?.trim().parse().ok()?;
        (alacritty::owner_of(connection, window) == Some(self.app)).then_some(window)
    }

    /// A text property GTK gives the terminal's windows, for each of them.
    fn properties(&self, connection: &RustConnection, root: Window, name: &str) -> Vec<String> {
        x11::windows_of(connection, root, self.app)
            .into_iter()
            .filter_map(|(window, _)| x11::text(connection, window, name))
            .collect()
    }

    fn select_in_gnome(&self, connection: &RustConnection, root: Window) -> Undo<'_> {
        let service = self
            .properties(connection, root, "_GTK_UNIQUE_BUS_NAME")
            .pop();
        let id = self.environment.get(GNOME_SCREEN).and_then(|s| gnome_id(s));
        let (Some(bus), Some(service), Some(id)) = (&self.bus, service, id) else {
            return kept();
        };
        let before: Vec<(String, i32)> = self
            .properties(connection, root, "_GTK_WINDOW_OBJECT_PATH")
            .into_iter()
            .filter_map(|window| Some((window.clone(), gnome_tab(bus, &service, &window)?)))
            .collect();
        gnome_show(bus, &service, &id);
        Box::new(move || {
            for (window, tab) in before {
                if gnome_tab(bus, &service, &window).is_some_and(|now| now != tab) {
                    act(bus, &service, &window, "active-tab", tab.into());
                }
            }
        })
    }

    /// Ghostty can't say which tab was selected, so it stays on this one.
    fn select_in_ghostty(&self, connection: &RustConnection, root: Window) {
        let first = |name| self.properties(connection, root, name).pop();
        if let (Some(bus), Some(service), Some(application), Some(surface)) = (
            &self.bus,
            first("_GTK_UNIQUE_BUS_NAME"),
            first("_GTK_APPLICATION_OBJECT_PATH"),
            self.environment
                .get(GHOSTTY_SURFACE)
                .and_then(|s| ghostty_id(s)),
        ) {
            act(
                bus,
                &service,
                &application,
                "present-surface",
                surface.into(),
            );
            // The window's title follows its tab a moment later.
            std::thread::sleep(Duration::from_millis(80));
        }
    }

    /// Konsole's own side of the tab, once its bus name is the terminal's.
    fn konsole(&self) -> Option<Konsole<'_>> {
        let bus = self.bus.as_ref()?;
        let service = self.environment.get(KONSOLE_SERVICE)?;
        let owner = Proxy::new(
            bus,
            "org.freedesktop.DBus",
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
        )
        .and_then(|p| p.call::<_, _, u32>("GetConnectionUnixProcessID", &(service,)))
        .ok()?;
        if owner != self.app {
            return None;
        }
        Konsole::new(
            bus,
            service,
            self.environment.get(KONSOLE_WINDOW)?,
            self.environment.get(KONSOLE_SESSION)?,
        )
    }

    /// Shows the mark in Ghostty, which keeps no title stack: the title comes
    /// back by hand, from the window that shows the tab.
    fn mark_in_ghostty<'a>(
        &'a self,
        connection: &'a RustConnection,
        root: Window,
        mark: &str,
    ) -> Option<Undo<'a>> {
        let before = x11::windows_of(connection, root, self.app);
        if !mark::title(self.pid, mark) {
            return None;
        }
        let mark = mark.to_owned();
        Some(Box::new(move || {
            let after = x11::windows_of(connection, root, self.app);
            let title = title_back(&before, &after, &mark, self.seen.get(), || {
                process::comm(self.pid)
            });
            if let Some(title) = title {
                let _ = mark::title(self.pid, &title);
            }
        }))
    }
}

/// The title to give a Ghostty tab back, from its windows before and after the
/// mark. None when the session titled the tab itself since.
fn title_back(
    before: &[(Window, String)],
    after: &[(Window, String)],
    mark: &str,
    seen: bool,
    program: impl FnOnce() -> Option<String>,
) -> Option<String> {
    let Some((window, _)) = after.iter().find(|(_, title)| title.contains(mark)) else {
        // In no window at any time: a hidden tab, whose title isn't known. A
        // shell titles it with the program it runs.
        return if seen { None } else { program() };
    };
    let (_, title) = before.iter().find(|(w, _)| w == window)?;
    // The bell in front is Ghostty's own.
    Some(title.trim_start_matches("🔔 ").to_owned())
}

impl Tab for SessionTab {
    fn select<'a>(&'a self, connection: &'a RustConnection, root: Window) -> Option<Undo<'a>> {
        match self.terminal {
            Terminal::Gnome => Some(self.select_in_gnome(connection, root)),
            Terminal::Konsole => {
                let konsole = self.konsole()?;
                let before = konsole.session_in_front();
                konsole.select(konsole.session);
                // Konsole moves the keyboard to the session once its window has it.
                let _ = alacritty::bring_forward(connection, root, self.window(connection)?);
                Some(Box::new(move || {
                    if let Some(before) = before.filter(|b| *b != konsole.session) {
                        konsole.select(before);
                    }
                }))
            }
            Terminal::Ghostty => {
                self.select_in_ghostty(connection, root);
                Some(kept())
            }
            Terminal::Xfce => Some(kept()),
        }
    }

    fn mark<'a>(
        &'a self,
        connection: &'a RustConnection,
        root: Window,
        mark: &str,
    ) -> Option<Undo<'a>> {
        match self.terminal {
            Terminal::Gnome | Terminal::Xfce => mark::mark_on_stack(self.pid, mark),
            Terminal::Ghostty => self.mark_in_ghostty(connection, root, mark),
            Terminal::Konsole => Some(kept()),
        }
    }

    fn mark_again(&self, mark: &str) {
        if self.terminal != Terminal::Konsole {
            let _ = mark::title(self.pid, mark);
        }
    }

    fn find(&self, connection: &RustConnection, root: Window, mark: &str) -> Found {
        if self.terminal == Terminal::Konsole {
            let shows = self
                .konsole()
                .is_some_and(|k| k.session_in_front() == Some(k.session));
            let window = self.window(connection).filter(|_| shows);
            return mark::place(window.as_slice(), alacritty::front(connection, root));
        }
        // Xfce Terminal and a bell in Ghostty put something in front of it.
        let found = mark::by_title(connection, root, self.app, |title| title.contains(mark));
        if found.0 != Match::None {
            self.seen.set(true);
        }
        found
    }
}

/// The id GNOME Terminal's search knows a tab by, from the tab's object path.
fn gnome_id(screen: &str) -> Option<String> {
    let id = screen
        .trim()
        .strip_prefix("/org/gnome/Terminal/screen/")?
        .replace('_', "-");
    let plain = !id.is_empty() && id.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-');
    plain.then_some(id)
}

/// The id of a Ghostty surface, as in `0x1a2b`.
fn ghostty_id(surface: &str) -> Option<u64> {
    u64::from_str_radix(surface.trim().strip_prefix("0x")?, 16).ok()
}

/// Shows the tab `id` of GNOME Terminal in its window.
fn gnome_show(bus: &Connection, service: &str, id: &str) {
    let _ = Proxy::new(
        bus,
        service,
        "/org/gnome/Terminal/SearchProvider",
        "org.gnome.Shell.SearchProvider2",
    )
    .and_then(|p| p.call::<_, _, ()>("ActivateResult", &(id, Vec::<&str>::new(), 0u32)));
}

/// The number of the tab a GNOME Terminal window has selected.
fn gnome_tab(bus: &Connection, service: &str, window: &str) -> Option<i32> {
    let (_, _, state) = Proxy::new(bus, service, window, "org.gtk.Actions")
        .and_then(|p| {
            p.call::<_, _, (bool, Signature, Vec<OwnedValue>)>("Describe", &("active-tab",))
        })
        .ok()?;
    i32::try_from(state.first()?).ok()
}

/// Runs an action a GTK program exports, with the one value it takes.
fn act(bus: &Connection, service: &str, path: &str, action: &str, value: Value<'_>) {
    let _ = Proxy::new(bus, service, path, "org.gtk.Actions").and_then(|p| {
        p.call::<_, _, ()>(
            "Activate",
            &(action, vec![value], HashMap::<&str, Value>::new()),
        )
    });
}

/// A session of Konsole and the window it was opened in, on Konsole's bus name.
struct Konsole<'a> {
    window: Proxy<'a>,
    session: i32,
}

impl<'a> Konsole<'a> {
    fn new(
        bus: &'a Connection,
        service: &'a str,
        window: &'a str,
        session: &str,
    ) -> Option<Konsole<'a>> {
        Some(Self {
            window: Proxy::new(bus, service, window, "org.kde.konsole.Window").ok()?,
            session: session.strip_prefix("/Sessions/")?.parse().ok()?,
        })
    }

    /// The session with the keyboard in the window, a split of a tab included.
    fn session_in_front(&self) -> Option<i32> {
        self.window.call("currentSession", &()).ok()
    }

    fn select(&self, session: i32) {
        let _ = self
            .window
            .call::<_, _, ()>("setCurrentSession", &(session,));
    }
}

/// Types a reply into the session's tab as a paste, then Return, unless
/// `may_return` says no right before it (#497).
pub fn send(
    pid: u32,
    (name, app): (&str, u32),
    ancestors: &[u32],
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), DeliveryError> {
    let tab = SessionTab::new(pid, name, app).ok_or(DeliveryError::Unreachable)?;
    mark::in_tab(pid, app, &tab, |window, still| {
        let also = alacritty::Also {
            still: Some(still),
            paste: match tab.terminal {
                Terminal::Xfce => alacritty::Paste::Asks,
                Terminal::Ghostty => alacritty::Paste::Hears,
                Terminal::Gnome | Terminal::Konsole => alacritty::Paste::Reads,
            },
        };
        alacritty::send_now(window, ancestors, also, text, images, may_return)
    })
}

/// Presses one key in the session's tab.
pub fn press(
    pid: u32,
    (name, app): (&str, u32),
    ancestors: &[u32],
    key: Key,
    times: u32,
) -> Result<(), DeliveryError> {
    let tab = SessionTab::new(pid, name, app).ok_or(DeliveryError::Unreachable)?;
    mark::in_tab(pid, app, &tab, |window, still| {
        alacritty::press_now(window, ancestors, alacritty::Also::tab(still), key, times)
    })
}

/// Brings the session's window forward, with its tab selected where the
/// terminal can be asked to. A tab that stays hidden still has the window it
/// was opened in.
pub fn focus(pid: u32, name: &str, app: u32) -> bool {
    let Some(tab) = SessionTab::new(pid, name, app) else {
        return false;
    };
    mark::focus(&tab) == Some(true)
        || alacritty::connect().is_some_and(|(connection, root)| {
            tab.window(&connection)
                .is_some_and(|window| alacritty::bring_forward(&connection, root, window))
        })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::linux::testbus::PrivateBus;
    use std::sync::{Arc, Mutex};

    fn chain(names: &[&str]) -> Vec<Entry> {
        names
            .iter()
            .enumerate()
            .map(|(i, n)| Entry {
                pid: 100 + i as u32,
                name: (*n).into(),
            })
            .collect()
    }

    fn app(name: &str) -> Located {
        Located {
            host: Host::App { name: name.into() },
            ancestors: Vec::new(),
        }
    }

    #[test]
    fn a_tab_of_each_terminal_is_found_by_the_device_its_shell_runs_on() {
        let one = |_: u32| Some("/dev/pts/3".to_owned());
        for (name, program) in [
            ("GNOME Terminal", "gnome-terminal-server"),
            ("Konsole", "konsole"),
            ("Xfce Terminal", "xfce4-terminal"),
            ("Ghostty", "ghostty"),
        ] {
            let found = chain(&["claude", "bash", program, "systemd"]);
            assert_eq!(
                host_with(&app(name), &found, &one),
                Some(Host::LinuxTab {
                    name: name.into(),
                    app_pid: 102
                })
            );
        }
        // A session on a device of its own, as `script` or an editor gives it.
        let found = chain(&["claude", "script", "bash", "konsole"]);
        let own = |pid: u32| {
            Some(
                if pid == 100 {
                    "/dev/pts/9"
                } else {
                    "/dev/pts/3"
                }
                .to_owned(),
            )
        };
        assert_eq!(host_with(&app("Konsole"), &found, &own), None);
        // Another terminal, and an editor started from a tab.
        let found = chain(&["claude", "bash", "tilix"]);
        assert_eq!(host_with(&app("Tilix"), &found, &one), None);
        let editor = Located {
            host: Host::Vscode {
                ide: "vscode".into(),
                ide_pid: 102,
            },
            ancestors: Vec::new(),
        };
        let found = chain(&["claude", "bash", "code", "bash", "konsole"]);
        assert_eq!(host_with(&editor, &found, &one), None);
    }

    #[test]
    fn a_tab_is_asked_for_only_by_a_plain_id() {
        assert_eq!(
            gnome_id("/org/gnome/Terminal/screen/6f1c2a40_1b2c_4d5e_8f90_a1b2c3d4e5f6").as_deref(),
            Some("6f1c2a40-1b2c-4d5e-8f90-a1b2c3d4e5f6")
        );
        for bad in ["", "/org/gnome/Terminal/screen/", "/x/6f1c", "6f1c"] {
            assert_eq!(gnome_id(bad), None, "{bad}");
        }
        assert_eq!(gnome_id("/org/gnome/Terminal/screen/6f1c/../x"), None);
        assert_eq!(
            ghostty_id("0x1a2b3c4d5e6f7081"),
            Some(0x1a2b_3c4d_5e6f_7081)
        );
        for bad in ["", "0x", "1a2b", "0xzz", "0x1a2b3c4d5e6f70812"] {
            assert_eq!(ghostty_id(bad), None, "{bad}");
        }
    }

    #[test]
    fn a_ghostty_tab_gets_the_title_its_window_had() {
        let titles = |list: &[(Window, &str)]| -> Vec<(Window, String)> {
            list.iter().map(|(w, t)| (*w, (*t).to_owned())).collect()
        };
        let before = titles(&[(1, "other"), (2, "🔔 ✳ fix the tests")]);
        let program = || Some("claude".to_owned());
        let marked = titles(&[(1, "other"), (2, "openbar-1f")]);
        assert_eq!(
            title_back(&before, &marked, "openbar-1f", true, program).as_deref(),
            Some("✳ fix the tests")
        );
        // The session has titled its tab since.
        let own = titles(&[(1, "other"), (2, "✳ done")]);
        assert_eq!(title_back(&before, &own, "openbar-1f", true, program), None);
        // A hidden tab never showed the mark.
        assert_eq!(
            title_back(&before, &before, "openbar-1f", false, program).as_deref(),
            Some("claude")
        );
    }

    struct KonsoleWindow(Arc<Mutex<i32>>);

    #[zbus::interface(name = "org.kde.konsole.Window")]
    impl KonsoleWindow {
        #[zbus(name = "currentSession")]
        fn current_session(&self) -> i32 {
            *self.0.lock().unwrap()
        }
        #[zbus(name = "setCurrentSession")]
        fn set_current_session(&self, session: i32) {
            *self.0.lock().unwrap() = session;
        }
    }

    #[test]
    fn konsole_selects_a_session_and_says_which_has_the_keyboard() {
        let Some(bus) = PrivateBus::start() else {
            eprintln!("skipped: dbus-daemon is not installed");
            return;
        };
        let current = Arc::new(Mutex::new(1));
        let _konsole = bus.serve("org.kde.konsole-77", |b| {
            b.serve_at("/Windows/2", KonsoleWindow(current.clone()))
                .unwrap()
        });
        let client = bus.connect();
        let tab = Konsole::new(&client, "org.kde.konsole-77", "/Windows/2", "/Sessions/5").unwrap();
        assert_eq!(tab.session_in_front(), Some(1));
        tab.select(tab.session);
        assert_eq!(tab.session_in_front(), Some(5));
        // A window Konsole no longer has, and a session that isn't one.
        let gone =
            Konsole::new(&client, "org.kde.konsole-77", "/Windows/9", "/Sessions/5").unwrap();
        assert_eq!(gone.session_in_front(), None);
        assert!(Konsole::new(&client, "org.kde.konsole-77", "/Windows/2", "/Sessions/x").is_none());
    }

    /// What a GTK program was asked, and the tab its window has selected.
    #[derive(Default)]
    struct Asked {
        log: Vec<String>,
        tab: i32,
    }

    struct Actions(Arc<Mutex<Asked>>);

    #[zbus::interface(name = "org.gtk.Actions")]
    impl Actions {
        fn describe(&self, name: &str) -> zbus::fdo::Result<((bool, Signature, Vec<OwnedValue>),)> {
            if name != "active-tab" {
                return Err(zbus::fdo::Error::InvalidArgs(name.into()));
            }
            let tab = Value::from(self.0.lock().unwrap().tab);
            Ok(((true, Signature::I32, vec![tab.try_to_owned().unwrap()]),))
        }
        fn activate(
            &self,
            name: &str,
            values: Vec<OwnedValue>,
            _data: HashMap<String, OwnedValue>,
        ) {
            let mut asked = self.0.lock().unwrap();
            if name == "active-tab" {
                asked.tab = i32::try_from(&values[0]).unwrap();
            }
            asked.log.push(format!("{name} {:?}", *values[0]));
        }
    }

    struct Search(Arc<Mutex<Asked>>);

    #[zbus::interface(name = "org.gnome.Shell.SearchProvider2")]
    impl Search {
        fn activate_result(&self, id: &str, _terms: Vec<String>, _time: u32) {
            let mut asked = self.0.lock().unwrap();
            asked.tab = 3;
            asked.log.push(format!("show {id}"));
        }
    }

    #[test]
    fn gnome_terminal_and_ghostty_are_asked_as_their_own_desktops_do() {
        let Some(bus) = PrivateBus::start() else {
            eprintln!("skipped: dbus-daemon is not installed");
            return;
        };
        let asked = Arc::new(Mutex::new(Asked::default()));
        let _gnome = bus.serve("org.gnome.Terminal", |b| {
            b.serve_at("/org/gnome/Terminal/window/1", Actions(asked.clone()))
                .unwrap()
                .serve_at("/org/gnome/Terminal/SearchProvider", Search(asked.clone()))
                .unwrap()
        });
        let client = bus.connect();
        let (service, window) = ("org.gnome.Terminal", "/org/gnome/Terminal/window/1");
        assert_eq!(gnome_tab(&client, service, window), Some(0));
        gnome_show(&client, service, "6f1c-2a40");
        assert_eq!(gnome_tab(&client, service, window), Some(3));
        act(&client, service, window, "active-tab", 0i32.into());
        assert_eq!(gnome_tab(&client, service, window), Some(0));
        assert_eq!(
            gnome_tab(&client, service, "/org/gnome/Terminal/window/8"),
            None
        );
        act(
            &client,
            service,
            window,
            "present-surface",
            0x1a2bu64.into(),
        );
        assert_eq!(
            asked.lock().unwrap().log,
            [
                "show 6f1c-2a40",
                "active-tab I32(0)",
                "present-surface U64(6699)"
            ]
        );
    }

    /// By hand on an X server, one terminal at a time: stand-in sessions in
    /// tabs of two of its windows, each titling its tab with its name and
    /// logging what it reads as JSON lines to `<log dir>/<name>.log`. A third
    /// part is the refusal to expect: `tabNotShown` for a tab that isn't the
    /// selected one in a terminal that can't be asked, `tabTaken` for a
    /// session in the background, `unreachable` while a lock holds the
    /// keyboard.
    /// OPENBAR_LIVE_TABS=<log dir>,<name>:<pid>,<name>:<pid>:tabNotShown,...
    /// cargo test live_tabs -- --ignored --nocapture
    #[test]
    #[ignore = "needs a real terminal and an X display"]
    fn live_tabs_take_their_own_replies() {
        use crate::clipboard::history::Content;
        use crate::clipboard::native::{self, Payload};
        use crate::hosts;
        use std::time::Instant;
        // The clipboard is GTK's, on the thread that set it up: this one
        // runs its loop while the work runs on another.
        fn looping<T: Send + 'static>(work: impl FnOnce() -> T + Send + 'static) -> T {
            let worker = std::thread::spawn(work);
            while !worker.is_finished() {
                gtk::glib::MainContext::default().iteration(false);
                std::thread::sleep(Duration::from_millis(5));
            }
            worker.join().unwrap()
        }
        struct Session {
            name: String,
            pid: u32,
            refusal: Option<String>,
            located: Located,
        }
        let spec = std::env::var("OPENBAR_LIVE_TABS").expect("OPENBAR_LIVE_TABS");
        let (logs, sessions) = spec.split_once(',').expect("a folder, then sessions");
        let sessions: Vec<Session> = sessions
            .split(',')
            .map(|one| {
                let mut parts = one.split(':');
                let name = parts.next().unwrap().to_owned();
                let pid = parts.next().unwrap().parse().unwrap();
                Session {
                    name,
                    pid,
                    refusal: parts.next().map(str::to_owned),
                    located: hosts::locate(pid).expect("session"),
                }
            })
            .collect();
        let Host::LinuxTab { name: app, app_pid } = sessions[0].located.host.clone() else {
            panic!("not a tab: {:?}", sessions[0].located.host);
        };
        gtk::init().expect("GTK on the display");
        let recorded = Arc::new(Mutex::new(Vec::new()));
        let heard = recorded.clone();
        // The app reads what was copied, so an emptied clipboard records nothing.
        native::listen(move |update| {
            if native::empty() != Some(true) {
                heard.lock().unwrap().push(update.exe);
            }
        });
        let (connection, root) = alacritty::connect().unwrap();
        // The session each window names in its title, once no mark is left in
        // one. Konsole's titles name none.
        let titled = || {
            let deadline = Instant::now() + Duration::from_secs(2);
            loop {
                let mut all: Vec<_> = x11::windows_of(&connection, root, app_pid)
                    .into_iter()
                    .map(|(w, title)| (w, sessions.iter().position(|s| title.contains(&s.name))))
                    .collect();
                all.sort();
                let named = app == "Konsole" || all.iter().all(|(_, session)| session.is_some());
                if named || Instant::now() > deadline {
                    return all;
                }
                std::thread::sleep(Duration::from_millis(20));
            }
        };
        // What the session read, however many reads it took.
        let log = |s: &Session| -> String {
            std::fs::read_to_string(format!("{logs}/{}.log", s.name))
                .unwrap_or_default()
                .lines()
                .map(|line| line.trim_matches('"'))
                .collect()
        };
        let logged = || -> Vec<String> { sessions.iter().map(&log).collect() };
        let landed = |s: &Session, before: &str, wanted: &[String]| {
            let read = || log(s)[before.len()..].to_owned();
            let deadline = Instant::now() + Duration::from_secs(3);
            while Instant::now() < deadline && !wanted.contains(&read()) {
                std::thread::sleep(Duration::from_millis(20));
            }
            assert!(wanted.contains(&read()), "{} read {}", s.name, read());
        };
        let shown = |s: &Session| {
            let tab = SessionTab::new(s.pid, &app, app_pid).unwrap();
            mark::shown(app_pid, &tab)
        };
        let open = |s: &Session| {
            assert!(hosts::focus(s.pid, &s.located, ""), "Open {}", s.name);
            std::thread::sleep(Duration::from_millis(200));
        };
        for (i, session) in sessions.iter().enumerate() {
            let Session { name, pid, .. } = session;
            let (pid, located) = (*pid, &session.located);
            let others = || sessions.iter().enumerate().filter(move |(j, _)| *j != i);
            println!("{name}: {:?}, {:?}", located.host, session.refusal);
            // Open, with the tab of another session in front.
            let other = &sessions[(i + 1) % sessions.len()];
            open(other);
            open(session);
            let selected = session.refusal.as_deref() != Some("tabNotShown");
            let opened = (0..5).any(|_| shown(session) == Some(selected));
            assert!(opened, "{name} is in front: {selected}");

            // A reply and a key, with each of the other two in front and the
            // third one behind it.
            let one = &sessions[(i + 2) % sessions.len()];
            for (round, (behind, other)) in [(one, other), (other, one)].into_iter().enumerate() {
                open(behind);
                open(other);
                let front = alacritty::front(&connection, root);
                let (titles, was) = (titled(), shown(other));
                let before = logged();
                // With something on the clipboard, and with nothing.
                let held = (i + round) % 2 == 0;
                assert!(looping(move || if held {
                    native::write(&Payload::Text("live marker".into()), true)
                } else {
                    native::clear()
                }));
                let (to, text) = (located.clone(), format!("live {name} ąż\nsecond line"));
                let started = Instant::now();
                let sent = looping(move || hosts::deliver(pid, &to, &text, &[]));
                println!(
                    "{name}: reply {sent:?} in {} ms, {} in front",
                    started.elapsed().as_millis(),
                    other.name
                );
                assert_eq!(
                    sent.err().map(|e| e.code()),
                    session.refusal.as_deref(),
                    "{name}"
                );
                if session.refusal.is_none() {
                    // Ghostty leaves the line break of a paste as it was.
                    let wanted = ["\\r", "\\n"].map(|line| {
                        format!(
                            "\\u001b[200~live {name} \\u0105\\u017c{line}second line\\u001b[201~\\r"
                        )
                    });
                    landed(session, &before[i], &wanted);
                } else {
                    std::thread::sleep(Duration::from_millis(300));
                    assert_eq!(log(session), before[i], "{name} read nothing");
                }
                for (j, session) in others() {
                    assert_eq!(log(session), before[j], "{} read nothing", session.name);
                }
                let after = looping(|| native::read(false));
                let back = match &after {
                    Some(Content::Text(text)) => held && text == "live marker",
                    _ => !held && native::empty() == Some(true),
                };
                assert!(back, "the clipboard came back, got {after:?}");
                let copies = std::mem::take(&mut *recorded.lock().unwrap());
                assert!(copies.is_empty(), "in the history: {copies:?}");
                let returned = |what: &str| {
                    assert_eq!(
                        alacritty::front(&connection, root),
                        front,
                        "the keyboard went back after {what}"
                    );
                    // Ghostty stays on the tab it was asked to show.
                    if app != "Ghostty" {
                        std::thread::sleep(Duration::from_millis(200));
                        let back = (0..5).any(|_| titled() == titles);
                        assert!(back, "titles after {what}: {:?}, not {titles:?}", titled());
                        let back = (0..5).any(|_| shown(other) == was);
                        assert!(back, "the tab before didn't come back after {what}");
                    }
                };
                returned("a reply");

                // A key reaches its own tab only.
                let (to, before) = (located.clone(), logged());
                let pressed = looping(move || hosts::press(pid, &to, Key::Down));
                assert_eq!(pressed.err().map(|e| e.code()), session.refusal.as_deref());
                if session.refusal.is_none() {
                    landed(session, &before[i], &["\\u001b[B".to_owned()]);
                }
                for (j, session) in others() {
                    assert_eq!(log(session), before[j], "{} read no key", session.name);
                }
                returned("a key");
            }
        }
    }
}
