// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Warp on Linux (X11), #325. One Warp process owns every window, a window
//! shows several tabs, and a window's title is its focused pane's. Open hands
//! the pane's focus link to Warp's program, and the running Warp shows that
//! pane's tab in its window. A reply does the same, then finds that window and
//! keeps checking it by a mark in the pane's title (`mark.rs`), with Warp's
//! own title saved on its title stack.

use x11rb::protocol::xproto::Window;
use x11rb::rust_connection::RustConnection;

use super::mark::{self, Found, Tab, Undo};
use super::{alacritty, process, x11};
use crate::hosts::{DeliveryError, Key, warp};

/// The program of Warp's process `app`, which takes the focus link. After
/// an update replaced it, the running Warp's path reads "… (deleted)"; the
/// new program at that path hands the link over the same way.
fn open(app: u32, focus: &str) -> bool {
    process::image_path(app).is_some_and(|program| {
        let path = program.to_string_lossy();
        let path = path.strip_suffix(" (deleted)").unwrap_or(&path);
        warp::open(std::path::Path::new(path), focus)
    })
}

/// The pane of session `pid` in Warp's process `app`, by its focus link.
struct Pane<'a> {
    pid: u32,
    app: u32,
    focus: &'a str,
}

impl Tab for Pane<'_> {
    /// Warp can't say which tab was selected, so it stays on this one.
    fn select<'a>(&'a self, _: &'a RustConnection, _: Window) -> Option<Undo<'a>> {
        open(self.app, self.focus).then(|| Box::new(|| {}) as Undo)
    }

    fn mark<'a>(&'a self, _: &'a RustConnection, _: Window, mark: &str) -> Option<Undo<'a>> {
        mark::mark_on_stack(self.pid, mark)
    }

    fn mark_again(&self, mark: &str) {
        let _ = mark::title(self.pid, mark);
    }

    fn find(&self, connection: &RustConnection, root: Window, mark: &str) -> Found {
        mark::by_title(connection, root, self.app, |title| title == mark)
    }
}

/// Brings the pane's window forward with its tab selected.
pub fn focus(pid: u32, app: u32, focus: &str, ancestors: &[u32]) -> bool {
    // Warp raises the window itself; the mark finds it should the window
    // manager have kept another one in front.
    mark::focus(&Pane { pid, app, focus }).is_some_and(|front| front || x11::raise(ancestors, ""))
}

/// Whether the session's pane is the one in front (#210): Warp's window in
/// front bears the session's mark. None when that can't be told.
pub fn shown(pid: u32, app: u32) -> Option<bool> {
    let focus = "";
    mark::shown(app, &Pane { pid, app, focus })
}

/// Types a reply into the session's pane as a paste, then Return, unless
/// `may_return` says no right before it (#497).
pub fn send(
    pid: u32,
    app: u32,
    focus: &str,
    ancestors: &[u32],
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), DeliveryError> {
    mark::in_tab(pid, app, &Pane { pid, app, focus }, |window, still| {
        let also = alacritty::Also::tab(still);
        alacritty::send_now(window, ancestors, also, text, images, may_return)
    })
}

/// Presses one key in the session's pane.
pub fn press(
    pid: u32,
    app: u32,
    focus: &str,
    ancestors: &[u32],
    key: Key,
    times: u32,
) -> Result<(), DeliveryError> {
    mark::in_tab(pid, app, &Pane { pid, app, focus }, |window, still| {
        alacritty::press_now(window, ancestors, alacritty::Also::tab(still), key, times)
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hosts::Doubt;
    use std::time::{Duration, Instant};

    /// By hand on an X server with Warp and stand-in sessions in three of its
    /// tabs, each logging what it reads to `<log dir>/<name>.log`:
    /// OPENBAR_LIVE_WARP=<log dir>,<name>:<pid>,<name>:<pid>,<name>:<pid>
    /// [OPENBAR_LIVE_WARP_TAKEN=<pid of a session suspended in a tab>]
    /// cargo test live_warp -- --ignored --nocapture --test-threads 1
    #[test]
    #[ignore]
    fn live_warp_replies_land_in_their_own_tab() {
        use crate::clipboard::native::{self, Payload};
        let spec = std::env::var("OPENBAR_LIVE_WARP").expect("OPENBAR_LIVE_WARP");
        let mut parts = spec.split(',');
        let logs = parts.next().unwrap().to_owned();
        let sessions: Vec<(String, u32)> = parts
            .map(|p| {
                let (name, pid) = p.split_once(':').unwrap();
                (name.to_owned(), pid.parse().unwrap())
            })
            .collect();
        assert_eq!(sessions.len(), 3, "three sessions in three tabs");
        let located: Vec<_> = sessions
            .iter()
            .map(|(_, pid)| super::super::hosts::locate(*pid).expect("session"))
            .collect();
        let warp = |i: usize| match &located[i].host {
            crate::hosts::Host::Warp { focus, app_pid } => (focus.clone(), *app_pid),
            other => panic!("not a Warp pane: {other:?}"),
        };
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
        let read = |i: usize| {
            std::fs::read_to_string(format!("{logs}/{}.log", sessions[i].0)).unwrap_or_default()
        };
        let landed = |i: usize, text: &str| {
            let deadline = Instant::now() + Duration::from_secs(3);
            loop {
                if read(i).contains(text) {
                    return true;
                }
                if Instant::now() > deadline {
                    return false;
                }
                std::thread::sleep(Duration::from_millis(50));
            }
        };

        // Open lands on each tab in turn, and only that one counts as shown.
        for i in 0..3 {
            let (focus_url, app) = warp(i);
            assert!(
                super::focus(sessions[i].1, app, &focus_url, &located[i].ancestors),
                "Open {}",
                sessions[i].0
            );
            std::thread::sleep(Duration::from_millis(300));
            assert_eq!(
                shown(sessions[i].1, app),
                Some(true),
                "{} is in front",
                sessions[i].0
            );
            let other = (i + 1) % 3;
            assert_eq!(
                shown(sessions[other].1, warp(other).1),
                Some(false),
                "{} is not",
                sessions[other].0
            );
        }

        // A reply lands in its own tab only, with another tab in front, and
        // the clipboard comes back.
        assert!(looping(|| native::write(
            &Payload::Text("live marker".into()),
            true
        )));
        let before: Vec<String> = (0..3).map(read).collect();
        let (focus_url, app) = warp(1);
        let (pid, ancestors) = (sessions[1].1, located[1].ancestors.clone());
        let sent = looping(move || {
            send(
                pid,
                app,
                &focus_url,
                &ancestors,
                "live warp reply\nsecond line",
                &[],
                &|| true,
            )
        });
        assert_eq!(sent, Ok(()));
        assert!(landed(1, "live warp reply"), "the session read it");
        assert!(read(1).contains("\\u001b[200~"), "as a bracketed paste");
        for other in [0, 2] {
            assert_eq!(
                read(other),
                before[other],
                "{} read nothing",
                sessions[other].0
            );
        }
        let after = looping(|| native::read(false));
        assert!(
            matches!(&after, Some(crate::clipboard::history::Content::Text(t)) if t == "live marker"),
            "the clipboard came back, got {after:?}"
        );

        // A key reaches its own tab only.
        let (focus_url, app) = warp(2);
        let (pid, ancestors) = (sessions[2].1, located[2].ancestors.clone());
        assert_eq!(
            looping(move || press(pid, app, &focus_url, &ancestors, Key::Down, 1)),
            Ok(())
        );
        assert!(landed(2, "\\u001b[B"), "the down arrow arrived");

        // A session suspended in a tab while something else runs there is not typed into.
        if let Some(taken) = std::env::var("OPENBAR_LIVE_WARP_TAKEN")
            .ok()
            .and_then(|p| p.parse::<u32>().ok())
        {
            let (focus_url, app) = warp(0);
            let ancestors = located[0].ancestors.clone();
            let sent = looping(move || {
                send(
                    taken,
                    app,
                    &focus_url,
                    &ancestors,
                    "never typed",
                    &[],
                    &|| true,
                )
            });
            assert_eq!(sent, Err(DeliveryError::Unsure(Doubt::Taken)));
        }
    }
}
