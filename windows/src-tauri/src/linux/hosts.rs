// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Where a session runs on Linux and how a reply or Open reaches it. The host is
//! found by the programs among the claude process's ancestors, then by the tmux
//! pane or kitty window its environment names, once that pane or window is shown
//! to hold the session. `hosts/mod.rs` hands over to this for Windows' counterpart.

use std::collections::HashMap;

use super::{alacritty, kitty, mark, own_window, process, tabs, tmux, warp};
use crate::hosts::process::Entry;
use crate::hosts::{DeliveryError, Host, Located, wezterm, wezterm_host};

/// Terminals the island can only bring forward, by their program's name (lower
/// case). WezTerm is here too: without the variables of its pane it is one of them.
const TERMINALS: &[(&str, &str)] = &[
    ("wezterm-gui", "WezTerm"),
    ("alacritty", "Alacritty"),
    ("warp", "Warp"),
    ("warp-terminal", "Warp"),
    // Without its terminal's handle (#570); not `orca`, GNOME's screen reader.
    ("orca-ide", "Orca"),
    ("tabby", "Tabby"),
    ("hyper", "Hyper"),
    ("rio", "Rio"),
    ("kitty", "kitty"),
    ("ghostty", "Ghostty"),
    ("gnome-terminal-server", "GNOME Terminal"),
    ("konsole", "Konsole"),
    ("xfce4-terminal", "Xfce Terminal"),
    ("tilix", "Tilix"),
    ("terminator", "Terminator"),
    ("foot", "foot"),
    ("qterminal", "QTerminal"),
    ("mate-terminal", "MATE Terminal"),
    ("lxterminal", "LXTerminal"),
    ("kgx", "Console"),
    ("xterm", "XTerm"),
];

const IDES: &[(&str, &str)] = &[
    ("code", "vscode"),
    ("code - insiders", "vscode"),
    ("code-insiders", "vscode"),
    ("cursor", "cursor"),
    // Cursor 3.33's program, with `cursor` only a link to it; /proc names
    // the process by what the link points at.
    ("grokbuild", "cursor"),
    ("antigravity-ide", "antigravity"),
    // The editor up to 1.x, now Google's agent app: `is_editor` tells.
    ("antigravity", "antigravity"),
    // Windsurf, under its new name.
    ("devin-desktop", "windsurf"),
    ("windsurf", "windsurf"),
];

/// A program's name in lower case without ".exe".
fn stem(name: &str) -> String {
    let lowered = name.to_ascii_lowercase();
    match lowered.strip_suffix(".exe") {
        Some(stem) => stem.to_owned(),
        None => lowered,
    }
}

/// Apps that run an agent themselves and show it in their own window:
/// ZCode's desktop app (#245), Google Antigravity's and Kilo Desktop (#640). A
/// session under one is the app's, whatever terminal the app was started from.
const AGENT_APPS: &[(&str, &str)] = &[
    ("zcode", "ZCode"),
    ("zcode-preview", "ZCode"),
    ("antigravity-app", "Antigravity"),
    ("kilo-desktop", "Kilo Desktop"),
];

/// Classifies by the first ancestor whose image is a terminal or an IDE.
pub fn classify(chain: &[Entry]) -> Located {
    classify_with(chain, &is_editor)
}

/// Whether the process runs an editor built on VS Code: product.json is
/// beside its program. Google's agent app, once `antigravity` too, is packed
/// in an `app.asar`.
fn is_editor(pid: u32) -> bool {
    process::image_path(pid)
        .as_deref()
        .and_then(std::path::Path::parent)
        .map(|folder| folder.join("resources"))
        .is_some_and(|resources| {
            resources.join("app/product.json").is_file() && !resources.join("app.asar").is_file()
        })
}

/// `classify`, with what tells an editor from an app of the same name given.
fn classify_with(chain: &[Entry], is_editor: &dyn Fn(u32) -> bool) -> Located {
    let ancestors: Vec<u32> = chain.iter().map(|e| e.pid).collect();
    for entry in chain.iter().skip(1) {
        let name = stem(&entry.name);
        if let Some((_, app)) = AGENT_APPS.iter().find(|(known, _)| *known == name) {
            return Located {
                host: Host::App {
                    name: (*app).into(),
                },
                ancestors,
            };
        }
        if name == "antigravity" && !is_editor(entry.pid) {
            return Located {
                host: Host::App {
                    name: "Antigravity".into(),
                },
                ancestors,
            };
        }
        if let Some((_, ide)) = IDES.iter().find(|(known, _)| *known == name) {
            return Located {
                host: Host::Vscode {
                    ide: (*ide).into(),
                    ide_pid: entry.pid,
                },
                ancestors,
            };
        }
        // A JetBrains IDE starts each terminal tab's shell itself (#329).
        if let Some(ide) = crate::hosts::jetbrains::ide_name(&name) {
            return Located {
                host: Host::JetBrains {
                    ide: ide.into(),
                    ide_pid: entry.pid,
                },
                ancestors,
            };
        }
        if let Some((_, terminal)) = TERMINALS.iter().find(|(known, _)| *known == name) {
            return Located {
                host: Host::App {
                    name: (*terminal).into(),
                },
                ancestors,
            };
        }
    }
    Located {
        host: Host::Unknown,
        ancestors,
    }
}

/// Finds the host of claude process `pid` (None when it is gone).
pub fn locate(pid: u32) -> Option<Located> {
    locate_with(pid, "tmux", "kitten")
}

/// `locate` with the command lines of tmux and kitty named, for tests.
fn locate_with(pid: u32, tmux_program: &str, kitten_program: &str) -> Option<Located> {
    let chain = process::ancestors(pid)?;
    let mut located = classify(&chain);
    // An IDE started by its older launcher script runs as `java` from its
    // own runtime (#329).
    if located.host == Host::Unknown
        && let Some(entry) = chain.iter().skip(1).find(|e| {
            stem(&e.name) == "java"
                && process::image_path(e.pid)
                    .as_deref()
                    .and_then(crate::hosts::jetbrains::Ide::of_image)
                    .is_some()
        })
    {
        located.host = Host::JetBrains {
            ide: String::new(),
            ide_pid: entry.pid,
        };
    }
    crate::hosts::named_jetbrains(&mut located);
    // WezTerm is reached by the pane the session's environment names.
    if located.host
        == (Host::App {
            name: "WezTerm".into(),
        })
        && let Some(gui) = chain.iter().find(|e| stem(&e.name) == "wezterm-gui")
        && let Some(host) = wezterm_host(
            gui.pid,
            &process::environment_values(pid, &[wezterm::PANE, wezterm::SOCKET]),
        )
    {
        located.host = host;
    }
    // kitty is reached by the window its remote control names, once it lists the session.
    let window = process::environment_values(pid, &[kitty::WINDOW, kitty::LISTEN]);
    if let Some(host) = kitty_in(&located, pid, &window, kitten_program) {
        located.host = host;
    }
    // Alacritty is reached by the window its shell's environment names, once
    // X shows that a process above the session owns it (#326).
    if located.host
        == (Host::App {
            name: "Alacritty".into(),
        })
        && let Some(window) =
            alacritty::window_of(&process::environment_values(pid, &[alacritty::WINDOW]))
        && alacritty::holds(window, &located.ancestors)
    {
        located.host = Host::Alacritty { window };
    }
    // Warp is reached by the pane its focus link names, while it shows its
    // windows on X11 (#325).
    if let Some(host) = crate::hosts::warp_host(&located, &chain, pid)
        && let Host::Warp { app_pid, .. } = &host
        && mark::on_tab_device(&chain, &crate::hosts::warp::is_warp, &process::terminal_of)
        && mark::on_x11(*app_pid)
    {
        located.host = host;
    }
    // GNOME Terminal, Konsole, Xfce Terminal and Ghostty are reached by the
    // session's tab, while they show their windows on X11 (#540).
    if let Some(host) = tabs::host(&located, &chain) {
        located.host = host;
    }
    // Orca is reached by the terminal its handle names (#570).
    if let Some(host) = crate::hosts::orca_host(
        &located,
        &chain,
        &process::environment_values(pid, &crate::hosts::orca::VARIABLES),
    ) {
        located.host = host;
    }
    // A window Openbar opened takes replies whatever terminal it is.
    if let Some(host) = own_window::host(
        &located,
        &chain,
        &process::environment_values(pid, &[own_window::VARIABLE]),
    ) {
        located.host = host;
    }
    // A pane of zellij wins over the terminal around it, once its server runs the session.
    if let Some(host) = crate::hosts::zellij_host(
        &chain,
        &process::environment_values(pid, &crate::hosts::ZELLIJ_VARIABLES),
    ) {
        located.host = host;
    }
    // A pane of Herdr wins over the terminal around it, once its server runs
    // the session with no zellij or tmux server between (#328).
    if let Some(host) = crate::hosts::herdr_host(
        &chain,
        &process::environment_values(pid, &crate::hosts::herdr::VARIABLES),
    ) {
        located.host = host;
    }
    // A pane of tmux wins over the terminal around it, once it is on the session's terminal.
    if let Some(host) = tmux_in(
        process::terminal_of(pid).as_deref(),
        &process::environment_values(pid, &[tmux::TMUX, tmux::PANE]),
        tmux_program,
    ) {
        located.host = host;
    }
    Some(located)
}

/// The kitty window the session's environment names, once kitty lists the session in it.
fn kitty_in(
    located: &Located,
    pid: u32,
    environment: &HashMap<String, String>,
    program: &str,
) -> Option<Host> {
    if located.host
        != (Host::App {
            name: "kitty".into(),
        })
    {
        return None;
    }
    let host = kitty_host(environment)?;
    let Host::Kitty { window, listen } = &host else {
        return None;
    };
    kitty::holds_with(program, listen, *window, pid).then_some(host)
}

/// The tmux pane the session's environment names, once it is on the session's own terminal:
/// an editor opened from a pane keeps `TMUX` and `TMUX_PANE` too.
fn tmux_in(
    terminal: Option<&str>,
    environment: &HashMap<String, String>,
    program: &str,
) -> Option<Host> {
    let host = tmux_host(environment)?;
    let Host::Tmux { socket, pane } = &host else {
        return None;
    };
    tmux::holds_with(program, socket, pane, terminal).then_some(host)
}

/// A tmux pane, when the session's own environment names one.
fn tmux_host(environment: &HashMap<String, String>) -> Option<Host> {
    let socket = tmux::socket_of(environment.get(tmux::TMUX)?)?;
    let pane = environment.get(tmux::PANE)?.trim();
    pane.strip_prefix('%')?.parse::<u32>().ok()?;
    Some(Host::Tmux {
        socket,
        pane: pane.to_owned(),
    })
}

/// A kitty window, when remote control is on and the environment names it.
fn kitty_host(environment: &HashMap<String, String>) -> Option<Host> {
    let window = environment.get(kitty::WINDOW)?.trim().parse().ok()?;
    let listen = environment
        .get(kitty::LISTEN)
        .map(|l| l.trim())
        .filter(|l| !l.is_empty())?;
    Some(Host::Kitty {
        window,
        listen: listen.to_owned(),
    })
}

/// Types `text` into the tmux pane or kitty window `located` names, as a
/// paste, then Return, unless `may_return` says no right before it (#497).
pub fn deliver(
    pid: u32,
    located: &Located,
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), DeliveryError> {
    match &located.host {
        Host::Tmux { socket, pane } => tmux::send(
            socket,
            pane,
            process::terminal_of(pid).as_deref(),
            text,
            images,
            may_return,
        )
        .map_err(|_| DeliveryError::Unreachable),
        Host::Kitty { window, listen } => {
            kitty::send(listen, *window, pid, text, images, may_return)
                .map_err(|_| DeliveryError::Unreachable)
        }
        Host::Alacritty { window } => {
            alacritty::send(*window, &located.ancestors, text, images, may_return)
                .map_err(|_| DeliveryError::Unreachable)
        }
        Host::Warp { focus, app_pid } => warp::send(
            pid,
            *app_pid,
            focus,
            &located.ancestors,
            text,
            images,
            may_return,
        ),
        Host::LinuxTab { name, app_pid } => tabs::send(
            pid,
            (name, *app_pid),
            &located.ancestors,
            text,
            images,
            may_return,
        ),
        Host::OwnWindow { socket, helper, .. } => {
            own_window::send(socket, *helper, text, images, may_return)
                .map_err(|_| DeliveryError::Unreachable)
        }
        _ => Err(DeliveryError::Unreachable),
    }
}

/// Presses Ctrl-C in the tmux pane or kitty window (#243).
pub fn interrupt(pid: u32, located: &Located) -> Result<(), DeliveryError> {
    match &located.host {
        Host::Tmux { socket, pane } => {
            tmux::interrupt(socket, pane, process::terminal_of(pid).as_deref())
                .map_err(|_| DeliveryError::Unreachable)
        }
        Host::Kitty { window, listen } => {
            kitty::interrupt(listen, *window, pid).map_err(|_| DeliveryError::Unreachable)
        }
        Host::Alacritty { window } => {
            alacritty::press(*window, &located.ancestors, crate::hosts::Key::Interrupt, 1)
                .map_err(|_| DeliveryError::Unreachable)
        }
        Host::Warp { focus, app_pid } => warp::press(
            pid,
            *app_pid,
            focus,
            &located.ancestors,
            crate::hosts::Key::Interrupt,
            1,
        ),
        Host::LinuxTab { name, app_pid } => tabs::press(
            pid,
            (name, *app_pid),
            &located.ancestors,
            crate::hosts::Key::Interrupt,
            1,
        ),
        Host::OwnWindow { socket, helper, .. } => {
            own_window::press(socket, *helper, crate::hosts::Key::Interrupt, 1)
                .map_err(|_| DeliveryError::Unreachable)
        }
        _ => Err(DeliveryError::Unreachable),
    }
}

/// Presses an arrow or a character in the tmux pane or kitty window, for
/// Hermes's menu (#244).
pub fn keys(
    pid: u32,
    located: &Located,
    key: crate::hosts::Key,
    times: u32,
) -> Result<(), DeliveryError> {
    match &located.host {
        Host::Tmux { socket, pane } => tmux::keys(
            socket,
            pane,
            process::terminal_of(pid).as_deref(),
            &key.multiplexer_name(),
            times,
        )
        .map_err(|_| DeliveryError::Unreachable),
        Host::Kitty { window, listen } => {
            kitty::keys(listen, *window, pid, &key.kitty_name(), times)
                .map_err(|_| DeliveryError::Unreachable)
        }
        Host::Alacritty { window } => alacritty::press(*window, &located.ancestors, key, times)
            .map_err(|_| DeliveryError::Unreachable),
        Host::Warp { focus, app_pid } => {
            warp::press(pid, *app_pid, focus, &located.ancestors, key, times)
        }
        Host::LinuxTab { name, app_pid } => {
            tabs::press(pid, (name, *app_pid), &located.ancestors, key, times)
        }
        Host::OwnWindow { socket, helper, .. } => {
            own_window::press(socket, *helper, key, times).map_err(|_| DeliveryError::Unreachable)
        }
        _ => Err(DeliveryError::Unreachable),
    }
}

/// Brings the window of the tmux pane or kitty window `located` names forward.
pub fn focus(pid: u32, located: &Located, cwd: &str) -> bool {
    match &located.host {
        Host::Tmux { socket, pane } => {
            let mut pids = tmux::focus(socket, pane, process::terminal_of(pid).as_deref());
            // A client inside zellij or another tmux comes forward through it.
            for &client in &pids {
                if let Some(outer) = locate(client)
                    && matches!(
                        outer.host,
                        Host::Tmux { .. }
                            | Host::Zellij { .. }
                            | Host::Herdr { .. }
                            | Host::Warp { .. }
                            | Host::LinuxTab { .. }
                            | Host::OwnWindow { .. }
                    )
                {
                    return crate::hosts::focus(client, &outer, cwd);
                }
            }
            // The terminal around each attached client, nearest first.
            let clients = pids.clone();
            for client in clients {
                pids.extend(
                    process::ancestors(client)
                        .into_iter()
                        .flatten()
                        .map(|entry| entry.pid),
                );
            }
            !pids.is_empty() && super::x11::raise(&pids, cwd)
        }
        Host::Kitty { window, listen } => {
            let _ = kitty::focus(listen, *window, pid);
            super::x11::raise(&located.ancestors, cwd)
        }
        // The exact window, not the first one of the program.
        Host::Alacritty { window } => alacritty::focus(*window),
        // Warp shows the pane's tab in its window, which comes forward (#325).
        Host::Warp { focus, app_pid } => {
            warp::focus(pid, *app_pid, focus, &located.ancestors)
                || super::x11::raise(&located.ancestors, cwd)
        }
        // The window showing the session's tab, not the first of the program (#540).
        Host::LinuxTab { name, app_pid } => {
            tabs::focus(pid, name, *app_pid) || super::x11::raise(&located.ancestors, cwd)
        }
        Host::OwnWindow { helper, .. } => own_window::focus(*helper, &located.ancestors, cwd),
        _ => false,
    }
}

/// Whether the session's tmux pane or kitty window is in front (#210). A
/// pane of tmux is when tmux shows it and the terminal of its client shows
/// that client, in kitty or WezTerm, which can say so. Any other terminal
/// (GNOME Terminal, Konsole …) isn't asked: None.
pub fn shown(pid: u32, located: &Located) -> Option<bool> {
    match &located.host {
        Host::Kitty { window, listen } => kitty::focused(listen, *window, pid),
        Host::Alacritty { window } => alacritty::focused(*window),
        Host::Warp { app_pid, .. } => warp::shown(pid, *app_pid),
        Host::OwnWindow { helper, .. } => own_window::shown(*helper),
        Host::Tmux { socket, pane } => {
            let client = match tmux::shown(socket, pane, process::terminal_of(pid).as_deref())? {
                Ok(client) => client,
                Err(()) => return Some(false),
            };
            let outer = locate(client)?;
            match &outer.host {
                Host::Kitty { .. }
                | Host::Alacritty { .. }
                | Host::Warp { .. }
                | Host::Wezterm { .. }
                | Host::Tmux { .. }
                | Host::Zellij { .. }
                | Host::Herdr { .. }
                | Host::OwnWindow { .. } => crate::hosts::shown(client, &outer),
                _ => None,
            }
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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

    #[test]
    fn linux_program_names_are_recognized() {
        let l = classify(&chain(&["claude", "bash", "kitty", "systemd"]));
        assert_eq!(
            l.host,
            Host::App {
                name: "kitty".into()
            }
        );
        assert!(!l.host.accepts_replies());
        let l = classify(&chain(&["claude", "zsh", "code", "systemd"]));
        assert_eq!(
            l.host,
            Host::Vscode {
                ide: "vscode".into(),
                ide_pid: 102
            }
        );
        // Kilo Desktop runs its own `kilo serve` (#640).
        let l = classify(&chain(&["kilo", "kilo-desktop", "systemd"]));
        assert_eq!(l.host.display_name().as_deref(), Some("Kilo Desktop"));
        let l = classify(&chain(&["claude", "zsh", "grokbuild", "systemd"]));
        assert_eq!(
            l.host,
            Host::Vscode {
                ide: "cursor".into(),
                ide_pid: 102
            }
        );
        let l = classify(&chain(&["claude", "bash", "gnome-terminal-server"]));
        assert_eq!(l.host.display_name().as_deref(), Some("GNOME Terminal"));
        // A JetBrains IDE's native launcher starts each tab's shell (#329).
        let l = classify(&chain(&["claude", "zsh", "webstorm", "systemd"]));
        assert_eq!(
            l.host,
            Host::JetBrains {
                ide: "WebStorm".into(),
                ide_pid: 102
            }
        );
        assert!(
            !l.host.accepts_replies(),
            "not without the plugin registered for it"
        );
    }

    #[test]
    fn renamed_editors_are_known_by_their_new_programs() {
        for (program, ide) in [
            ("antigravity-ide", "antigravity"),
            ("devin-desktop", "windsurf"),
            ("windsurf", "windsurf"),
        ] {
            let l = classify(&chain(&["claude", "zsh", program, program, "systemd"]));
            assert_eq!(
                l.host,
                Host::Vscode {
                    ide: ide.into(),
                    ide_pid: 102
                },
                "{program}"
            );
            assert!(l.host.accepts_replies());
        }
    }

    #[test]
    fn antigravitys_agent_app_is_not_its_editor() {
        let app = Host::App {
            name: "Antigravity".into(),
        };
        let found = chain(&["agy", "language_server", "antigravity", "systemd"]);
        assert_eq!(classify_with(&found, &|_| false).host, app);
        assert!(!app.accepts_replies());
        assert_eq!(
            classify_with(&found, &|pid| pid == 102).host,
            Host::Vscode {
                ide: "antigravity".into(),
                ide_pid: 102
            }
        );
        let found = chain(&["agy", "language_server", "antigravity-app"]);
        assert_eq!(classify_with(&found, &|_| false).host, app);
    }

    /// A shell under the name `<folder>/<program>` with a `sleep` below it:
    /// the shell, for its end, and the sleep's pid.
    struct Around(std::process::Child, u32);

    impl Around {
        fn start(program: &std::path::Path) -> Around {
            use std::io::BufRead;
            let mut shell = std::process::Command::new(program)
                .args(["-c", "sleep 30 & echo $!; wait"])
                .env_clear()
                .env("PATH", "/usr/bin:/bin")
                .stdout(std::process::Stdio::piped())
                .spawn()
                .unwrap();
            let mut line = String::new();
            std::io::BufReader::new(shell.stdout.take().unwrap())
                .read_line(&mut line)
                .unwrap();
            Around(shell, line.trim().parse().unwrap())
        }

        fn host(&self) -> Host {
            locate_with(self.1, "no-tmux", "no-kitten").unwrap().host
        }
    }

    impl Drop for Around {
        fn drop(&mut self) {
            unsafe { libc::kill(self.1 as i32, libc::SIGKILL) };
            let _ = self.0.wait();
        }
    }

    #[test]
    fn a_running_editor_is_told_from_the_app_of_its_name() {
        let dir = std::env::temp_dir().join(format!("openbar-host-named-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let program = |folder: &str, name: &str| {
            let folder = dir.join(folder);
            std::fs::create_dir_all(&folder).unwrap();
            let program = folder.join(name);
            std::fs::copy("/bin/sh", &program).unwrap();
            // Another test's fork can hold the file open for a moment ("text file busy").
            for _ in 0..200 {
                let run = std::process::Command::new(&program)
                    .args(["-c", ":"])
                    .status();
                if run.is_ok() {
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(5));
            }
            program
        };
        let editor = program("antigravity-ide", "antigravity-ide");
        assert!(matches!(
            Around::start(&editor).host(),
            Host::Vscode { ide, .. } if ide == "antigravity"
        ));
        let app = program("Antigravity", "antigravity");
        assert_eq!(
            Around::start(&app).host(),
            Host::App {
                name: "Antigravity".into()
            }
        );
        let old = program("old", "antigravity");
        std::fs::create_dir_all(dir.join("old/resources/app")).unwrap();
        std::fs::write(dir.join("old/resources/app/product.json"), "{}").unwrap();
        assert!(matches!(
            Around::start(&old).host(),
            Host::Vscode { ide, .. } if ide == "antigravity"
        ));
        let _ = std::fs::remove_dir_all(dir);
    }

    /// New session itself opens the first four of these (`background.rs`).
    #[test]
    fn a_terminal_new_session_opens_is_known() {
        for (program, name) in [
            ("mate-terminal", "MATE Terminal"),
            ("lxterminal", "LXTerminal"),
            ("terminator", "Terminator"),
            ("xterm", "XTerm"),
            ("qterminal", "QTerminal"),
            ("kgx", "Console"),
        ] {
            assert_eq!(
                classify(&chain(&["claude", "bash", program])).host,
                Host::App { name: name.into() }
            );
        }
    }

    #[test]
    fn a_session_in_an_unknown_terminal_is_not_a_console_window() {
        let l = classify(&chain(&["claude", "bash", "someterm"]));
        assert_eq!(l.host, Host::Unknown);
        assert!(!l.host.accepts_replies());
    }

    /// A command line of a terminal in a folder of its own: its directory and path.
    fn scripted(name: &str, program: &str, body: &str) -> (std::path::PathBuf, String) {
        let dir = std::env::temp_dir().join(format!("openbar-host-{name}-{}", std::process::id()));
        let path = super::super::command::fake_program(&dir, program, body);
        (dir, path.display().to_string())
    }

    #[test]
    fn a_tmux_pane_counts_only_on_the_sessions_own_terminal() {
        let body = "case \"$*\" in *pane_tty*) echo /dev/pts/7;; *) exit 1;; esac\n";
        let (dir, program) = scripted("pane", "tmux", body);
        let mut environment = HashMap::new();
        environment.insert(
            tmux::TMUX.to_owned(),
            "/tmp/tmux-1000/default,1234,0".to_owned(),
        );
        environment.insert(tmux::PANE.to_owned(), "%3".to_owned());
        let pane = Host::Tmux {
            socket: "/tmp/tmux-1000/default".into(),
            pane: "%3".into(),
        };
        assert_eq!(
            tmux_in(Some("/dev/pts/7"), &environment, &program),
            Some(pane)
        );
        // An editor opened from the pane has the variables, not the pane's terminal.
        assert_eq!(tmux_in(Some("/dev/pts/9"), &environment, &program), None);
        assert_eq!(tmux_in(None, &environment, &program), None);
        let empty = HashMap::new();
        assert_eq!(tmux_in(Some("/dev/pts/7"), &empty, &program), None);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn a_kitty_window_counts_only_when_it_lists_the_session() {
        let body = r#"case "$*" in *' ls') echo '[{"tabs":[{"windows":[{"id":3,"pid":500,"foreground_processes":[{"pid":501}]}]}]}]';; *) exit 1;; esac
"#;
        let (dir, program) = scripted("window", "kitten", body);
        let in_kitty = Located {
            host: Host::App {
                name: "kitty".into(),
            },
            ancestors: Vec::new(),
        };
        let mut environment = HashMap::new();
        environment.insert(kitty::WINDOW.to_owned(), "3".to_owned());
        environment.insert(kitty::LISTEN.to_owned(), "unix:/tmp/k".to_owned());
        let window = Host::Kitty {
            window: 3,
            listen: "unix:/tmp/k".into(),
        };
        assert_eq!(
            kitty_in(&in_kitty, 501, &environment, &program),
            Some(window)
        );
        // Another kitty can have a window with the same id.
        assert_eq!(kitty_in(&in_kitty, 777, &environment, &program), None);
        // A session that is not under a kitty at all got the variables from a parent shell.
        let elsewhere = Located {
            host: Host::Unknown,
            ancestors: Vec::new(),
        };
        assert_eq!(kitty_in(&elsewhere, 501, &environment, &program), None);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn a_session_in_a_pane_is_found_by_the_terminal_it_runs_on() {
        let Some(session) = process::OnTerminal::start(&[
            (tmux::TMUX, "/tmp/openbar-no-such-socket,1,0"),
            (tmux::PANE, "%3"),
        ]) else {
            eprintln!("no pseudo-terminals here");
            return;
        };
        let own = format!(
            "case \"$*\" in *pane_tty*) echo {};; *) exit 1;; esac\n",
            session.device
        );
        let (dir, program) = scripted("own", "tmux", &own);
        let found = locate_with(session.child.id(), &program, "kitten").unwrap();
        assert_eq!(
            found.host,
            Host::Tmux {
                socket: "/tmp/openbar-no-such-socket".into(),
                pane: "%3".into()
            }
        );
        // The same variables on another terminal: an editor opened from the pane.
        let body = "case \"$*\" in *pane_tty*) echo /dev/pts/99999;; *) exit 1;; esac\n";
        let (other_dir, other) = scripted("elsewhere", "tmux", body);
        let found = locate_with(session.child.id(), &other, "kitten").unwrap();
        assert!(!matches!(found.host, Host::Tmux { .. }));
        let _ = std::fs::remove_dir_all(dir);
        let _ = std::fs::remove_dir_all(other_dir);
    }
}
