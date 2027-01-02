// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Where a Claude Code session runs, and how a reply reaches it (spec
//! 02-sessions §6.2). The host is found by walking the claude process's
//! ancestors: Windows Terminal, a VS Code-family IDE, or a plain console
//! window. Replies go through the IDE bridge extension in an IDE, and are
//! written into the session's console input everywhere else, from a helper
//! process so the island never attaches to a console itself.

use serde::Serialize;

pub mod bridge;
pub mod bridge_installer;
#[cfg(windows)]
pub mod console;
pub mod herdr;
pub mod jetbrains;
pub mod orca;
pub mod process;
pub mod warp;
pub mod wezterm;
pub mod zellij;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase", tag = "kind")]
pub enum Host {
    #[cfg_attr(not(windows), allow(dead_code))]
    WindowsTerminal {
        terminal_pid: u32,
    },
    Vscode {
        ide: String,
        ide_pid: u32,
    },
    /// The terminal of a JetBrains IDE (#329), by the IDE's name and
    /// process, which the bridge plugin registers under.
    #[serde(rename = "jetbrains")]
    JetBrains {
        ide: String,
        ide_pid: u32,
    },
    #[cfg_attr(not(windows), allow(dead_code))]
    Conhost,
    /// A pane of WezTerm, by the id and socket WezTerm put in the pane's
    /// environment.
    Wezterm {
        gui_pid: u32,
        pane: u32,
        socket: String,
    },
    /// A tmux pane, by the server socket and pane id tmux put in the
    /// environment (Linux).
    #[cfg_attr(not(target_os = "linux"), allow(dead_code))]
    Tmux {
        socket: String,
        pane: String,
    },
    /// A zellij pane (#235), by the session and pane zellij put in the
    /// environment, the server the session runs under, and that server's own
    /// program (Linux, and Windows where zellij runs natively).
    Zellij {
        session: String,
        pane: u32,
        server: u32,
        program: String,
    },
    /// A Herdr pane (#328), by the pane id and API socket Herdr put in the
    /// environment, the named session (None for the default one), the
    /// server the session runs under and that server's own program (Linux
    /// and Windows).
    #[cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]
    Herdr {
        socket: String,
        pane: String,
        session: Option<String>,
        server: u32,
        program: String,
    },
    /// A kitty window with remote control on (Linux).
    #[cfg_attr(not(target_os = "linux"), allow(dead_code))]
    Kitty {
        window: u32,
        listen: String,
    },
    /// An Alacritty window (#326). On Linux (X11), the X window its shell's
    /// environment names. On Windows, 0: Alacritty runs the session's console
    /// through ConPTY, so replies and keys go into that console, and its
    /// window is found by the console's title when it is needed.
    Alacritty {
        window: u32,
    },
    /// A Warp pane (#325), by the focus link Warp put in the session's
    /// environment and Warp's own process, whose program takes the link. On
    /// Windows replies go into the pane's console; on Linux (X11) into its
    /// window, once a mark in the title shows it is the one in front.
    Warp {
        focus: String,
        app_pid: u32,
    },
    /// A tab of GNOME Terminal, Konsole, Xfce Terminal or Ghostty on Linux
    /// (X11), by the terminal's name and process (#540). Replies go into the
    /// window that is found to show it.
    #[cfg_attr(not(target_os = "linux"), allow(dead_code))]
    LinuxTab {
        name: String,
        app_pid: u32,
    },
    /// A terminal window Openbar opened itself on Linux, by the socket of the
    /// helper it runs the agent in, that helper's process and the terminal's
    /// name. Replies and keys go in through the socket.
    #[cfg_attr(not(target_os = "linux"), allow(dead_code))]
    OwnWindow {
        socket: String,
        helper: u32,
        terminal: Option<String>,
    },
    /// A terminal of Orca (#570), by the handle Orca put in the session's
    /// environment and the data folder of the Orca that runs it, whose file
    /// names the socket Orca answers on (Linux and Windows).
    #[cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]
    Orca {
        handle: String,
        user_data: String,
    },
    /// An agent chat or a bot's session of Orca (#630), which runs without a
    /// terminal, by Orca's id for it and the data folder as above. It takes
    /// replies, but no keys.
    #[cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]
    OrcaChat {
        session: String,
        user_data: String,
    },
    /// Some other terminal owns the session (no replies, Open only raises
    /// it), named so the island can say which.
    App {
        name: String,
    },
    Unknown,
}

impl Host {
    pub fn accepts_replies(&self) -> bool {
        matches!(
            self,
            Host::WindowsTerminal { .. }
                | Host::Vscode { .. }
                | Host::Conhost
                | Host::Wezterm { .. }
                | Host::Tmux { .. }
                | Host::Zellij { .. }
                | Host::Herdr { .. }
                | Host::Kitty { .. }
                | Host::Alacritty { .. }
                | Host::Warp { .. }
                | Host::LinuxTab { .. }
                | Host::OwnWindow { .. }
                | Host::Orca { .. }
        ) || matches!(self, Host::JetBrains { ide_pid, .. } if jetbrains::listening(*ide_pid))
            || matches!(self, Host::OrcaChat { session, .. } if orca::takes_messages(session))
    }

    /// The app as the person knows it, for "Open in …" and the notice
    /// that replies can't reach it.
    pub fn display_name(&self) -> Option<String> {
        match self {
            Host::WindowsTerminal { .. } => Some("Windows Terminal".into()),
            Host::Vscode { ide, .. } => Some(
                match ide.as_str() {
                    "vscode" => "Visual Studio Code",
                    "cursor" => "Cursor",
                    "antigravity" => "Antigravity",
                    "windsurf" => "Windsurf",
                    other => other,
                }
                .into(),
            ),
            Host::JetBrains { ide, .. } => Some(ide.clone()),
            Host::Wezterm { .. } => Some("WezTerm".into()),
            Host::Tmux { .. } => Some("tmux".into()),
            Host::Zellij { .. } => Some("zellij".into()),
            Host::Herdr { .. } => Some("Herdr".into()),
            Host::Kitty { .. } => Some("kitty".into()),
            Host::Alacritty { .. } => Some("Alacritty".into()),
            Host::Warp { .. } => Some("Warp".into()),
            Host::Orca { .. } | Host::OrcaChat { .. } => Some("Orca".into()),
            Host::App { name } | Host::LinuxTab { name, .. } => Some(name.clone()),
            Host::OwnWindow { terminal, .. } => terminal.clone(),
            Host::Conhost | Host::Unknown => None,
        }
    }
}

/// Terminals the island can only bring forward, by their program's name.
/// WezTerm is here too: without the variables of its pane it is one of them.
#[cfg_attr(not(windows), allow(dead_code))]
const TERMINALS: [(&str, &str); 9] = [
    ("wezterm-gui.exe", "WezTerm"),
    // Without its terminal's handle (#570).
    ("orca.exe", "Orca"),
    ("mintty.exe", "Git Bash"),
    ("warp.exe", "Warp"),
    ("tabby.exe", "Tabby"),
    ("hyper.exe", "Hyper"),
    ("conemu64.exe", "ConEmu"),
    ("conemu.exe", "ConEmu"),
    ("rio.exe", "Rio"),
];

/// A WezTerm pane, when the session's own environment names one; WezTerm
/// sets both variables in every pane it starts.
pub fn wezterm_host(
    gui_pid: u32,
    environment: &std::collections::HashMap<String, String>,
) -> Option<Host> {
    let pane = environment.get(wezterm::PANE)?.trim().parse().ok()?;
    let socket = environment
        .get(wezterm::SOCKET)
        .filter(|s| !s.trim().is_empty())?;
    Some(Host::Wezterm {
        gui_pid,
        pane,
        socket: socket.clone(),
    })
}

/// A zellij pane, when the session's own environment names one and a zellij
/// server runs it (`chain` is the session's ancestors, itself first).
pub fn zellij_host(
    chain: &[process::Entry],
    environment: &std::collections::HashMap<String, String>,
) -> Option<Host> {
    let (session, pane) = zellij::pane_of(environment)?;
    let server = zellij::server_of(chain)?;
    Some(Host::Zellij {
        session,
        pane,
        server,
        program: zellij::program_of(process::image_path(server).as_deref()),
    })
}

/// The zellij variables a session is told by.
pub const ZELLIJ_VARIABLES: [&str; 3] = [zellij::ZELLIJ, zellij::SESSION, zellij::PANE];

/// A Herdr pane, when the session's own environment names one and a Herdr
/// server runs it with no zellij or tmux server between (#328).
#[cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]
pub fn herdr_host(
    chain: &[process::Entry],
    environment: &std::collections::HashMap<String, String>,
) -> Option<Host> {
    let pane = herdr::pane_of(environment)?;
    let server = herdr::server_of(chain, herdr::is_server)?;
    // On Windows the socket's file names the server that serves its pipe.
    #[cfg(windows)]
    if std::fs::read_to_string(&pane.socket)
        .ok()
        .and_then(|marker| herdr::marker_server(&marker))
        != Some(server)
    {
        return None;
    }
    Some(Host::Herdr {
        socket: pane.socket,
        pane: pane.pane,
        session: pane.session,
        server,
        program: herdr::program_of(process::image_path(server).as_deref()),
    })
}

/// A terminal of Orca (#570), when the session's environment names one and
/// no other terminal or editor is the app nearest the session: Orca runs
/// its terminals from a daemon of its own, so above the session there is
/// Orca or, once the app restarted, nothing known at all. A terminal or an
/// editor started from an Orca tab keeps the tab's variables but is the
/// nearer app; a multiplexer started in one is told after this.
///
/// An agent chat (#630) has Orca above it too, and no terminal: a session an
/// agent started inside the chat keeps its variables, and stays Orca's app.
pub fn orca_host(
    located: &Located,
    chain: &[process::Entry],
    environment: &std::collections::HashMap<String, String>,
) -> Option<Host> {
    let in_orca = match &located.host {
        Host::Conhost | Host::Unknown => true,
        Host::App { name } => name == "Orca",
        _ => false,
    };
    if !in_orca {
        return None;
    }
    if let Some(chat) = orca::chat_of(environment) {
        let above = chain
            .iter()
            .skip(1)
            .map(|entry| (entry.name.clone(), process::image_path(entry.pid)));
        let started = chain
            .iter()
            .map(|entry| (entry.name.clone(), process::started_at(entry.pid)));
        let left_behind = cfg!(target_os = "linux") && orca::left_behind(started);
        let runs_it = orca::runs_the_chat(above) && !left_behind;
        return runs_it.then_some(Host::OrcaChat {
            session: chat.session,
            user_data: chat.user_data,
        });
    }
    let terminal = orca::terminal_of(environment)?;
    Some(Host::Orca {
        handle: terminal.handle,
        user_data: terminal.user_data,
    })
}

/// The terminal a Host::Orca names.
fn orca_terminal(handle: &str, user_data: &str) -> orca::Terminal {
    orca::Terminal {
        handle: handle.to_owned(),
        user_data: user_data.to_owned(),
    }
}

/// The chat a Host::OrcaChat names.
fn orca_chat(session: &str, user_data: &str) -> orca::Chat {
    orca::Chat {
        session: session.to_owned(),
        user_data: user_data.to_owned(),
    }
}

/// The session still runs under that Herdr server.
fn herdr_holds(pid: u32, server: u32) -> bool {
    process::ancestors(pid)
        .is_some_and(|chain| herdr::server_of(&chain, herdr::is_server) == Some(server))
}

/// The session still runs under that zellij server.
fn zellij_holds(pid: u32, server: u32) -> bool {
    process::ancestors(pid).is_some_and(|chain| zellij::server_of(&chain) == Some(server))
}

/// The host and the claude process's ancestors (nearest first), which the
/// IDE bridge matches against its terminals' shell pids.
#[derive(Clone, Debug)]
pub struct Located {
    pub host: Host,
    pub ancestors: Vec<u32>,
}

#[cfg_attr(not(windows), allow(dead_code))]
const IDES: [(&str, &str); 6] = [
    ("code.exe", "vscode"),
    ("code - insiders.exe", "vscode"),
    ("cursor.exe", "cursor"),
    ("antigravity.exe", "antigravity"),
    ("antigravity ide.exe", "antigravity"),
    ("windsurf.exe", "windsurf"),
];

/// Apps that run an agent themselves and show it in their own window:
/// ZCode's desktop app (#245) and Kilo Desktop (#640). A session under one is
/// the app's, whatever terminal the app was started from.
#[cfg_attr(not(windows), allow(dead_code))]
pub const AGENT_APPS: [(&str, &str); 2] =
    [("zcode.exe", "ZCode"), ("kilo-desktop.exe", "Kilo Desktop")];

/// Classifies by the first ancestor whose image is a terminal or an IDE.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn classify(chain: &[process::Entry]) -> Located {
    let ancestors: Vec<u32> = chain
        .iter()
        .take_while(|e| {
            !matches!(
                e.name.to_ascii_lowercase().as_str(),
                "explorer.exe" | "services.exe" | "svchost.exe"
            )
        })
        .map(|e| e.pid)
        .collect();
    for entry in chain.iter().skip(1) {
        let name = entry.name.to_ascii_lowercase();
        if let Some((_, app)) = AGENT_APPS.iter().find(|(exe, _)| *exe == name) {
            return Located {
                host: Host::App {
                    name: (*app).into(),
                },
                ancestors,
            };
        }
        if name == "windowsterminal.exe" {
            return Located {
                host: Host::WindowsTerminal {
                    terminal_pid: entry.pid,
                },
                ancestors,
            };
        }
        if let Some((_, ide)) = IDES.iter().find(|(exe, _)| *exe == name) {
            return Located {
                host: Host::Vscode {
                    ide: (*ide).into(),
                    ide_pid: entry.pid,
                },
                ancestors,
            };
        }
        // A JetBrains IDE starts each terminal tab's shell itself (#329).
        if let Some(ide) = jetbrains::ide_name(&name) {
            return Located {
                host: Host::JetBrains {
                    ide: ide.into(),
                    ide_pid: entry.pid,
                },
                ancestors,
            };
        }
        // Alacritty starts each window's shell itself, through ConPTY (#326).
        if name == "alacritty.exe" {
            return Located {
                host: Host::Alacritty { window: 0 },
                ancestors,
            };
        }
        if let Some((_, terminal)) = TERMINALS.iter().find(|(exe, _)| *exe == name) {
            return Located {
                host: Host::App {
                    name: (*terminal).into(),
                },
                ancestors,
            };
        }
        if name == "explorer.exe" || name == "services.exe" || name == "svchost.exe" {
            break;
        }
    }
    // A shell started from Explorer or Run owns a console window of its own.
    let host = if chain.len() > 1 {
        Host::Conhost
    } else {
        Host::Unknown
    };
    Located { host, ancestors }
}

/// Finds the host of claude process `pid` (None when it is gone).
#[cfg(not(target_os = "linux"))]
pub fn locate(pid: u32) -> Option<Located> {
    let chain = process::ancestors(pid)?;
    let mut located = classify(&chain);
    located.host = orphan_host(located.host, &chain, || process::owns_console(pid));
    // WezTerm is reached by the pane the session's environment names.
    if located.host
        == (Host::App {
            name: "WezTerm".into(),
        })
        && let Some(gui) = chain
            .iter()
            .find(|e| e.name.eq_ignore_ascii_case("wezterm-gui.exe"))
        && let Some(host) = wezterm_host(
            gui.pid,
            &process::environment_values(pid, &[wezterm::PANE, wezterm::SOCKET]),
        )
    {
        located.host = host;
    }
    // Warp is reached by the pane its focus link names (#325).
    if let Some(host) = warp_host(&located, &chain, pid) {
        located.host = host;
    }
    // Orca is reached by the terminal its handle names (#570).
    if let Some(host) = orca_host(
        &located,
        &chain,
        &process::environment_values(pid, &orca::VARIABLES),
    ) {
        located.host = host;
    }
    // A zellij pane wins over the console zellij runs in, once its server
    // runs the session.
    if let Some(host) = zellij_host(&chain, &process::environment_values(pid, &ZELLIJ_VARIABLES)) {
        located.host = host;
    }
    // A Herdr pane wins over the console Herdr runs in, once its server runs
    // the session with no zellij server between (#328).
    if let Some(host) = herdr_host(&chain, &process::environment_values(pid, &herdr::VARIABLES)) {
        located.host = host;
    }
    named_jetbrains(&mut located);
    Some(located)
}

/// A session whose starter is gone still types into its own console. Openbar
/// starts a phone's `/new` session in a console of its own, as its child; once
/// Openbar restarts, that session has no parent left, and without this it
/// was Unknown and every reply came back "Couldn't reach".
#[cfg_attr(target_os = "linux", allow(dead_code))]
fn orphan_host(host: Host, chain: &[process::Entry], owns_console: impl FnOnce() -> bool) -> Host {
    if host == Host::Unknown && chain.len() == 1 && cfg!(windows) && owns_console() {
        Host::Conhost
    } else {
        host
    }
}

/// A Warp pane (#325), when the session's terminal is Warp and its
/// environment holds the pane's focus link. Warp is the app nearest the
/// session, the one `classify` found, so an editor started from a Warp tab
/// (which keeps the tab's variables) is never taken for it.
pub fn warp_host(located: &Located, chain: &[process::Entry], pid: u32) -> Option<Host> {
    warp_host_with(
        located,
        chain,
        &process::environment_values(pid, &warp::VARIABLES),
    )
}

/// `warp_host` with the session's environment given.
fn warp_host_with(
    located: &Located,
    chain: &[process::Entry],
    environment: &std::collections::HashMap<String, String>,
) -> Option<Host> {
    if located.host
        != (Host::App {
            name: "Warp".into(),
        })
    {
        return None;
    }
    // On Linux Warp's terminal server sits between it and the tab's shell.
    let app = chain.iter().skip(1).rev().find(|e| {
        let name = e.name.to_ascii_lowercase();
        warp::is_warp(name.strip_suffix(".exe").unwrap_or(&name))
    })?;
    let focus = warp::focus_url(environment);
    // On Windows replies go into the pane's own console, which needs no link,
    // and Open without one raises Warp's window; elsewhere the link is the way in.
    let focus = if cfg!(windows) {
        focus.unwrap_or_default()
    } else {
        focus?
    };
    Some(Host::Warp {
        focus,
        app_pid: app.pid,
    })
}

/// A JetBrains IDE's own name, from its install ("IntelliJ IDEA" for
/// `idea64.exe` whichever edition), once its image can be read (#329).
pub fn named_jetbrains(located: &mut Located) {
    if let Host::JetBrains { ide, ide_pid } = &mut located.host
        && let Some(found) = process::image_path(*ide_pid)
            .as_deref()
            .and_then(jetbrains::Ide::of_image)
    {
        *ide = found.name;
    }
}

#[cfg(target_os = "linux")]
pub use crate::linux::hosts::locate;

#[derive(Debug, PartialEq, Eq)]
pub enum DeliveryError {
    Unreachable,
    /// The session started asking something first, and nothing went in: a
    /// chat of Orca's takes the reply whole (#630).
    Waiting,
    /// The words went in, but the session started asking something before
    /// the Return: it wasn't pressed, as the dialog would take it for its
    /// first choice, a Yes (#497). The words may still sit in its prompt.
    Asked,
    /// The words went in, but the Return pressed after them didn't: they may
    /// sit in its prompt, not sent (#497).
    NotReturned,
    /// The session's editor has no terminal bridge to reach it through.
    NoBridge,
    /// The session's tab couldn't be told apart for sure, so nothing was
    /// typed (Warp, #325, and the terminals with tabs on Linux, #540).
    #[cfg_attr(not(target_os = "linux"), allow(dead_code))]
    Unsure(Doubt),
}

/// Why nothing was typed into a tab the island had to find for itself.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub enum Doubt {
    /// No window was found to show the session's tab.
    NotShown,
    /// More than one window matched the session.
    Several,
    /// Another program runs in front of the session in its tab.
    Taken,
}

impl DeliveryError {
    /// What the island is told: why nothing was typed, which it says in words.
    pub fn code(&self) -> &'static str {
        match self {
            DeliveryError::Unreachable => "unreachable",
            DeliveryError::Waiting => "waiting",
            DeliveryError::Asked => "asked",
            DeliveryError::NotReturned => "notReturned",
            DeliveryError::NoBridge => "noBridge",
            DeliveryError::Unsure(doubt) => doubt.code(),
        }
    }
}

impl Doubt {
    /// What the island is told, which it says in words.
    pub fn code(self) -> &'static str {
        match self {
            Doubt::NotShown => "tabNotShown",
            Doubt::Several => "tabSeveral",
            Doubt::Taken => "tabTaken",
        }
    }
}

/// Types `text` into the session as a paste, then Return.
pub fn deliver(
    pid: u32,
    located: &Located,
    text: &str,
    images: &[String],
) -> Result<(), DeliveryError> {
    deliver_checked(pid, located, text, images, &|| Ok(()))
}

/// `deliver`, with `before_return` asked right before the Return in the
/// terminals where the words and the Return go apart: an error it gives
/// stops the Return and is what this gives, as a dialog that opened while
/// the words went in would take the Return for its first choice, a Yes
/// (#497). The editor bridges take the reply whole: there it isn't asked.
pub fn deliver_checked(
    pid: u32,
    located: &Located,
    text: &str,
    images: &[String],
    before_return: &dyn Fn() -> Result<(), DeliveryError>,
) -> Result<(), DeliveryError> {
    // A chat takes the reply whole (#630), so the look goes before all of it,
    // and one Orca refuses was never sent.
    if let Host::OrcaChat { session, user_data } = &located.host {
        before_return().map_err(|why| match why {
            // Nothing went in, unlike in a terminal.
            DeliveryError::Asked => DeliveryError::Waiting,
            why => why,
        })?;
        return orca_chat_send(session, user_data, text, images);
    }
    checked(
        |may_return| type_reply(pid, located, text, images, may_return),
        before_return,
    )
}

/// Sends a reply to an agent chat of Orca's (#630).
fn orca_chat_send(
    session: &str,
    user_data: &str,
    text: &str,
    images: &[String],
) -> Result<(), DeliveryError> {
    // Orca's Claude chats read no BMP, which a copied picture can be.
    let images: Vec<String> = images
        .iter()
        .map(|path| png_of_bmp(path).unwrap_or_else(|| path.clone()))
        .collect();
    orca::chat_send(&orca_chat(session, user_data), text, &images)
        .map_err(|()| DeliveryError::Unreachable)
}

/// The same picture kept as a PNG, when it is a BMP.
fn png_of_bmp(path: &str) -> Option<String> {
    if !path.to_ascii_lowercase().ends_with(".bmp") {
        return None;
    }
    let picture = image::load_from_memory(&std::fs::read(path).ok()?).ok()?;
    let mut png = std::io::Cursor::new(Vec::new());
    picture.write_to(&mut png, image::ImageFormat::Png).ok()?;
    crate::sessions::attachments::keep(png.get_ref()).ok()
}

/// Stops the turn of an agent chat of Orca's, which has no terminal to press
/// Escape in (#630). None for any other host.
pub fn stop_chat(located: &Located) -> Option<Result<(), DeliveryError>> {
    let Host::OrcaChat { session, user_data } = &located.host else {
        return None;
    };
    Some(orca::chat_stop(&orca_chat(session, user_data)).map_err(|_| DeliveryError::Unreachable))
}

/// Whether the island can stop a turn in the host: with Escape, or as Orca
/// stops a chat's (#630).
pub fn stops(host: &Host) -> bool {
    takes_keys(host) || matches!(host, Host::OrcaChat { .. })
}

/// A reply `typing` types, asking `may_return` right before its Return
/// (#497). A refusal from `before_return` is what this gives. A reply that
/// failed after `before_return` let the Return go (the Return itself, or the
/// window check right before it) is `NotReturned`: its words went in and may
/// sit in the prompt, so "couldn't reach" would not be true.
fn checked(
    typing: impl FnOnce(&dyn Fn() -> bool) -> Result<(), DeliveryError>,
    before_return: &dyn Fn() -> Result<(), DeliveryError>,
) -> Result<(), DeliveryError> {
    let refused = std::cell::RefCell::new(None);
    let let_go = std::cell::Cell::new(false);
    let may_return = || match before_return() {
        Ok(()) => {
            let_go.set(true);
            true
        }
        Err(why) => {
            *refused.borrow_mut() = Some(why);
            false
        }
    };
    let sent = typing(&may_return);
    match (sent, refused.into_inner()) {
        (Err(_), Some(why)) => Err(why),
        // Whatever the pass calls it (Warp's tab doubt too): the words went in.
        (Err(_), None) if let_go.get() => Err(DeliveryError::NotReturned),
        (sent, _) => sent,
    }
}

/// The console's reply in two helper runs (#497): the words without their
/// Return, a look at the session, then the Return as a key of its own.
#[cfg(any(windows, test))]
fn console_split(
    words: impl FnOnce() -> Result<(), DeliveryError>,
    may_return: &dyn Fn() -> bool,
    press_return: impl FnOnce() -> Result<(), DeliveryError>,
) -> Result<(), DeliveryError> {
    words()?;
    if !may_return() {
        return Err(DeliveryError::Unreachable);
    }
    press_return()
}

fn type_reply(
    pid: u32,
    located: &Located,
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), DeliveryError> {
    match &located.host {
        Host::Vscode { ide, .. } => bridge::send(&located.ancestors, text, images).map_err(|_| {
            // Said apart, so the island can tell the person what's missing (#510).
            if bridge_installer::lacks_bridge(ide) {
                DeliveryError::NoBridge
            } else {
                DeliveryError::Unreachable
            }
        }),
        Host::JetBrains { .. } => {
            bridge::send(&located.ancestors, text, images).map_err(|_| DeliveryError::Unreachable)
        }
        Host::WindowsTerminal { .. } | Host::Conhost => console_type(pid, text, images, may_return),
        #[cfg(windows)]
        Host::Alacritty { .. } | Host::Warp { .. } => console_type(pid, text, images, may_return),
        Host::Wezterm {
            gui_pid,
            pane,
            socket,
        } => wezterm::send(*gui_pid, *pane, socket, text, images, may_return)
            .map_err(|_| DeliveryError::Unreachable),
        Host::Zellij {
            session,
            pane,
            server,
            program,
        } => {
            if !zellij_holds(pid, *server) {
                return Err(DeliveryError::Unreachable);
            }
            let target = zellij::Target {
                program,
                session,
                server: *server,
            };
            zellij::send(&target, *pane, text, images, may_return)
                .map_err(|_| DeliveryError::Unreachable)
        }
        Host::Herdr {
            socket,
            pane,
            server,
            ..
        } => {
            if !herdr_holds(pid, *server) {
                return Err(DeliveryError::Unreachable);
            }
            herdr::send(
                &herdr::Target {
                    socket,
                    pane,
                    server: *server,
                },
                text,
                images,
                may_return,
            )
            .map_err(|_| DeliveryError::Unreachable)
        }
        Host::Orca { handle, user_data } => orca::send(
            &orca_terminal(handle, user_data),
            text,
            images,
            false,
            may_return,
        )
        .map_err(|_| DeliveryError::Unreachable),
        #[cfg(target_os = "linux")]
        Host::Tmux { .. }
        | Host::Kitty { .. }
        | Host::Alacritty { .. }
        | Host::Warp { .. }
        | Host::LinuxTab { .. }
        | Host::OwnWindow { .. } => {
            crate::linux::hosts::deliver(pid, located, text, images, may_return)
        }
        _ => Err(DeliveryError::Unreachable),
    }
}

/// A key the island presses in a session's terminal (#243): Return and
/// Ctrl-C for Grok's prompt, the down arrow for Hermes's menu (#244),
/// Space and Escape for Qwen Code's dialogs (#239), Tab and a choice's
/// number for Factory Droid's (#242).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Key {
    Enter,
    Interrupt,
    Down,
    Space,
    Escape,
    Tab,
    /// A choice's number, 1 to 9.
    Digit(u8),
    /// A letter its dialog takes: Cline's `n` for Deny (#241).
    Letter(char),
    /// Shift+Tab: Claude Code's next permission mode (#497).
    BackTab,
    /// Ctrl-U: clears a row of Claude Code's input, as wrapped on screen,
    /// once a stop put the prompt back there (#309).
    ClearRow,
}

impl Key {
    /// What a terminal sends the program for it.
    pub fn bytes(self) -> String {
        match self {
            Key::Enter => "\r".into(),
            Key::Interrupt => "\u{3}".into(),
            Key::Down => "\u{1b}[B".into(),
            Key::Space => " ".into(),
            Key::Escape => "\u{1b}".into(),
            Key::Tab => "\t".into(),
            Key::Digit(n) => n.to_string(),
            Key::Letter(c) => c.to_string(),
            Key::BackTab => "\u{1b}[Z".into(),
            Key::ClearRow => "\u{15}".into(),
        }
    }

    /// Its name for tmux's and zellij's `send-keys`.
    pub fn multiplexer_name(self) -> String {
        match self {
            Key::Enter => "Enter".into(),
            Key::Interrupt => "C-c".into(),
            Key::Down => "Down".into(),
            Key::Space => "Space".into(),
            Key::Escape => "Escape".into(),
            Key::Tab => "Tab".into(),
            Key::Digit(n) => n.to_string(),
            Key::Letter(c) => c.to_string(),
            Key::BackTab => "BTab".into(),
            Key::ClearRow => "C-u".into(),
        }
    }

    /// Its name for zellij's `send-keys`: modifiers by name before the key
    /// (`Shift Tab`, `Ctrl c`, `Ctrl u`), and Escape as `Esc`. tmux's `BTab`,
    /// `C-c` and `C-u` aren't keys to zellij.
    pub fn zellij_name(self) -> String {
        match self {
            Key::Escape => "Esc".into(),
            Key::BackTab => "Shift Tab".into(),
            Key::Interrupt => "Ctrl c".into(),
            Key::ClearRow => "Ctrl u".into(),
            _ => self.multiplexer_name(),
        }
    }

    /// Its name for Herdr's `pane.send_keys` (#328).
    pub fn herdr_name(self) -> String {
        match self {
            Key::Enter => "enter".into(),
            Key::Interrupt => "ctrl+c".into(),
            Key::Down => "down".into(),
            Key::Space => "space".into(),
            Key::Escape => "esc".into(),
            Key::Tab => "tab".into(),
            Key::Digit(n) => n.to_string(),
            Key::Letter(c) => c.to_string(),
            Key::BackTab => "shift+tab".into(),
            Key::ClearRow => "ctrl+u".into(),
        }
    }

    /// Its name for kitty's `send-key`.
    #[cfg(target_os = "linux")]
    pub fn kitty_name(self) -> String {
        match self {
            Key::Enter => "enter".into(),
            Key::Interrupt => "ctrl+c".into(),
            Key::Down => "down".into(),
            Key::Space => "space".into(),
            Key::Escape => "escape".into(),
            Key::Tab => "tab".into(),
            Key::Digit(n) => n.to_string(),
            Key::Letter(c) => c.to_string(),
            Key::BackTab => "shift+tab".into(),
            Key::ClearRow => "ctrl+u".into(),
        }
    }
}

/// The console helper's name for a key it presses (`Press`).
#[cfg(windows)]
fn console_name(key: Key) -> String {
    match key {
        Key::Down => "down".into(),
        Key::Space => "space".into(),
        Key::Escape => "escape".into(),
        Key::Tab => "tab".into(),
        Key::Digit(n) => n.to_string(),
        Key::Letter(c) => c.to_string(),
        Key::BackTab => "backtab".into(),
        Key::ClearRow => "clearrow".into(),
        Key::Enter | Key::Interrupt => unreachable!(),
    }
}

/// Presses each key in turn, stopping at the first that doesn't go.
pub fn press_all(pid: u32, located: &Located, keys: &[Key]) -> Result<(), DeliveryError> {
    for key in keys {
        press(pid, located, *key)?;
    }
    Ok(())
}

/// Whether the island can press keys in the host, not only paste: Grok
/// CLI's prompt is answered with Return and Ctrl-C (#243).
pub fn takes_keys(host: &Host) -> bool {
    match host {
        Host::WindowsTerminal { .. } | Host::Conhost => cfg!(windows),
        Host::Wezterm { .. } | Host::Zellij { .. } | Host::Herdr { .. } | Host::Orca { .. } => true,
        Host::Tmux { .. } | Host::Kitty { .. } | Host::LinuxTab { .. } | Host::OwnWindow { .. } => {
            cfg!(target_os = "linux")
        }
        // Into its console on Windows, into its window on Linux (#326, #325).
        Host::Alacritty { .. } | Host::Warp { .. } => cfg!(any(windows, target_os = "linux")),
        // The JetBrains bridge types keys as they are (#329).
        Host::JetBrains { ide_pid, .. } => jetbrains::listening(*ide_pid),
        // A chat has no terminal to press them in (#630).
        Host::OrcaChat { .. } | Host::Vscode { .. } | Host::App { .. } | Host::Unknown => false,
    }
}

/// Presses one key in the session's terminal.
pub fn press(pid: u32, located: &Located, key: Key) -> Result<(), DeliveryError> {
    press_times(pid, located, key, 1)
}

/// Presses one key `times` times in a row, in one go where the terminal
/// takes several keys at once: Ctrl-U for each row of a prompt a stop put
/// back in Claude Code's input (#309).
pub fn press_times(pid: u32, located: &Located, key: Key, times: u32) -> Result<(), DeliveryError> {
    if !takes_keys(&located.host) {
        return Err(DeliveryError::Unreachable);
    }
    let times = times.clamp(1, 400);
    // Return and Ctrl-C go one at a time.
    if times > 1 && matches!(key, Key::Enter | Key::Interrupt) {
        for _ in 0..times {
            press_times(pid, located, key, 1)?;
        }
        return Ok(());
    }
    match (key, &located.host) {
        #[cfg(windows)]
        (
            Key::Enter | Key::Interrupt,
            Host::WindowsTerminal { .. }
            | Host::Conhost
            | Host::Alacritty { .. }
            | Host::Warp { .. },
        ) => console::run_helper(
            pid,
            console::Action::Key {
                interrupt: key == Key::Interrupt,
            },
        )
        .map(|_| ())
        .map_err(|_| DeliveryError::Unreachable),
        #[cfg(windows)]
        (
            _,
            Host::WindowsTerminal { .. }
            | Host::Conhost
            | Host::Alacritty { .. }
            | Host::Warp { .. },
        ) => console::run_helper(
            pid,
            console::Action::Press {
                key: console_name(key),
                times,
            },
        )
        .map(|_| ())
        .map_err(|_| DeliveryError::Unreachable),
        // Orca writes into the terminal as typed (#570).
        (_, Host::Orca { handle, user_data }) => orca::keys(
            &orca_terminal(handle, user_data),
            &match key {
                Key::Enter | Key::Interrupt => String::new(),
                _ => key.bytes().repeat(times as usize),
            },
            key == Key::Enter,
            key == Key::Interrupt,
        )
        .map_err(|_| DeliveryError::Unreachable),
        (_, Host::JetBrains { .. }) => bridge::steps(
            &located.ancestors,
            vec![serde_json::json!({ "text": key.bytes().repeat(times as usize) })],
        )
        .map_err(|_| DeliveryError::Unreachable),
        (Key::Enter, _) => deliver(pid, located, "", &[]),
        (
            Key::Down
            | Key::Space
            | Key::Escape
            | Key::Tab
            | Key::Digit(_)
            | Key::Letter(_)
            | Key::BackTab
            | Key::ClearRow,
            Host::Wezterm {
                gui_pid,
                pane,
                socket,
            },
        ) => wezterm::keys(*gui_pid, *pane, socket, &key.bytes().repeat(times as usize))
            .map_err(|_| DeliveryError::Unreachable),
        (
            Key::Down
            | Key::Space
            | Key::Escape
            | Key::Tab
            | Key::Digit(_)
            | Key::Letter(_)
            | Key::BackTab
            | Key::ClearRow,
            Host::Zellij {
                session,
                pane,
                server,
                program,
            },
        ) => {
            if !zellij_holds(pid, *server) {
                return Err(DeliveryError::Unreachable);
            }
            let target = zellij::Target {
                program,
                session,
                server: *server,
            };
            zellij::keys(&target, *pane, &key.zellij_name(), times)
                .map_err(|_| DeliveryError::Unreachable)
        }
        (
            Key::Down
            | Key::Space
            | Key::Escape
            | Key::Tab
            | Key::Digit(_)
            | Key::Letter(_)
            | Key::BackTab
            | Key::ClearRow
            | Key::Interrupt,
            Host::Herdr {
                socket,
                pane,
                server,
                ..
            },
        ) => {
            if !herdr_holds(pid, *server) {
                return Err(DeliveryError::Unreachable);
            }
            herdr::keys(
                &herdr::Target {
                    socket,
                    pane,
                    server: *server,
                },
                &key.herdr_name(),
                times,
            )
            .map_err(|_| DeliveryError::Unreachable)
        }
        #[cfg(target_os = "linux")]
        (
            Key::Down
            | Key::Space
            | Key::Escape
            | Key::Tab
            | Key::Digit(_)
            | Key::Letter(_)
            | Key::BackTab
            | Key::ClearRow,
            Host::Tmux { .. }
            | Host::Kitty { .. }
            | Host::Alacritty { .. }
            | Host::Warp { .. }
            | Host::LinuxTab { .. }
            | Host::OwnWindow { .. },
        ) => crate::linux::hosts::keys(pid, located, key, times),
        (
            Key::Interrupt,
            Host::Wezterm {
                gui_pid,
                pane,
                socket,
            },
        ) => wezterm::interrupt(*gui_pid, *pane, socket).map_err(|_| DeliveryError::Unreachable),
        (
            Key::Interrupt,
            Host::Zellij {
                session,
                pane,
                server,
                program,
            },
        ) => {
            if !zellij_holds(pid, *server) {
                return Err(DeliveryError::Unreachable);
            }
            let target = zellij::Target {
                program,
                session,
                server: *server,
            };
            zellij::interrupt(&target, *pane).map_err(|_| DeliveryError::Unreachable)
        }
        #[cfg(target_os = "linux")]
        (
            Key::Interrupt,
            Host::Tmux { .. }
            | Host::Kitty { .. }
            | Host::Alacritty { .. }
            | Host::Warp { .. }
            | Host::LinuxTab { .. }
            | Host::OwnWindow { .. },
        ) => crate::linux::hosts::interrupt(pid, located),
        _ => Err(DeliveryError::Unreachable),
    }
}

/// Brings the session's window forward.
pub fn focus(pid: u32, located: &Located, cwd: &str) -> bool {
    match &located.host {
        Host::Vscode { .. } => {
            let _ = bridge::focus(&located.ancestors);
            // Electron's nearest ancestor is usually a pty/utility process,
            // not the process owning the editor's top-level windows.
            platform_raise_host(&located.ancestors, cwd)
        }
        Host::JetBrains { ide_pid, .. } => focus_jetbrains(*ide_pid, &located.ancestors, cwd),
        Host::WindowsTerminal { .. } | Host::Conhost => {
            console_focus(pid) || platform_raise_host(&located.ancestors, cwd)
        }
        Host::Wezterm {
            gui_pid,
            pane,
            socket,
        } => {
            let _ = wezterm::focus(*gui_pid, *pane, socket);
            platform_raise_host(&located.ancestors, cwd)
        }
        Host::Zellij {
            session,
            pane,
            server,
            program,
        } => {
            if !zellij_holds(pid, *server) {
                return false;
            }
            let target = zellij::Target {
                program,
                session,
                server: *server,
            };
            match zellij::focus(&target, *pane) {
                zellij::Focus::Selected => {}
                zellij::Focus::Detached | zellij::Focus::Missing => return false,
            }
            // The terminal of the client used last comes forward the way a
            // session in it would, a multiplexer showing it included.
            match zellij::clients(*server, session).first() {
                Some(&client) => {
                    locate(client).is_some_and(|outer| focus_client(client, &outer, cwd))
                }
                // Selected in zellij, though which terminal shows it isn't known.
                None => true,
            }
        }
        Host::Herdr {
            socket,
            pane,
            session,
            server,
            ..
        } => {
            if !herdr_holds(pid, *server) {
                return false;
            }
            let target = herdr::Target {
                socket,
                pane,
                server: *server,
            };
            if !herdr::has_pane(&target) {
                return false;
            }
            let clients = herdr::clients(*server, socket, session.as_deref());
            // No terminal attached: Open tells so and offers to attach it.
            if clients.as_ref().is_some_and(Vec::is_empty) || !herdr::focus(&target) {
                return false;
            }
            // The terminal of the client used last comes forward the way a
            // session in it would, a multiplexer showing it included.
            match clients.and_then(|clients| clients.first().copied()) {
                Some(client) => {
                    locate(client).is_some_and(|outer| focus_client(client, &outer, cwd))
                }
                // Focused in Herdr, though which terminal shows it isn't known.
                None => true,
            }
        }
        // Orca shows the terminal's worktree, tab and pane, then its window
        // comes forward (#570).
        Host::Orca { handle, user_data } => {
            let Some(app) = orca::focus(&orca_terminal(handle, user_data)) else {
                return false;
            };
            allow_foreground(app);
            let _ = platform_raise_host(&[app], cwd);
            true
        }
        // The same for a chat's tab (#630); one Orca can't select still
        // brings its window.
        Host::OrcaChat { session, user_data } => {
            match orca::chat_focus(&orca_chat(session, user_data)) {
                Some(app) => {
                    allow_foreground(app);
                    let _ = platform_raise_host(&[app], cwd);
                    true
                }
                None => platform_raise_host(&located.ancestors, cwd),
            }
        }
        #[cfg(target_os = "linux")]
        Host::Tmux { .. }
        | Host::Kitty { .. }
        | Host::Alacritty { .. }
        | Host::Warp { .. }
        | Host::LinuxTab { .. }
        | Host::OwnWindow { .. } => crate::linux::hosts::focus(pid, located, cwd),
        // Warp shows the pane's tab in its window, which comes forward (#325).
        #[cfg(windows)]
        Host::Warp { focus, app_pid } => focus_warp(pid, *app_pid, focus, &located.ancestors, cwd),
        // Its own window, found by the console's title; else whichever of
        // Alacritty's windows names the session's folder.
        #[cfg(windows)]
        Host::Alacritty { .. } => {
            console::alacritty_window(pid, &located.ancestors).is_some_and(console::raise)
                || platform_raise_host(&located.ancestors, cwd)
        }
        #[cfg(not(any(windows, target_os = "linux")))]
        Host::Alacritty { .. } | Host::Warp { .. } => false,
        #[cfg(not(target_os = "linux"))]
        Host::Tmux { .. } | Host::Kitty { .. } | Host::LinuxTab { .. } | Host::OwnWindow { .. } => {
            false
        }
        // A terminal the island can't type into still comes forward.
        Host::App { .. } => platform_raise_host(&located.ancestors, cwd),
        Host::Unknown => false,
    }
}

/// Whether the session's own tab or pane is in front and on screen (#210),
/// for the waiting sound to keep quiet. None when the host can't tell which
/// tab is in front (editors, terminals it only knows by name), so it plays.
pub fn shown(pid: u32, located: &Located) -> Option<bool> {
    match &located.host {
        Host::Conhost | Host::WindowsTerminal { .. } => console_shown(pid),
        #[cfg(windows)]
        Host::Alacritty { .. } => console::alacritty_shown(pid, &located.ancestors),
        // The pane's console title, marked for a moment, is the window's in front (#325).
        #[cfg(windows)]
        Host::Warp { .. } => console::warp_shown(pid, &located.ancestors),
        Host::Wezterm {
            gui_pid,
            pane,
            socket,
        } => {
            if !in_front(*gui_pid) {
                return Some(false);
            }
            wezterm::shows(*gui_pid, *pane, socket)
        }
        Host::Zellij {
            session,
            pane,
            server,
            program,
        } => {
            if !zellij_holds(pid, *server) {
                return None;
            }
            let target = zellij::Target {
                program,
                session,
                server: *server,
            };
            if !zellij::shown(&target, *pane)? {
                return Some(false);
            }
            // Every attached client shows the pane; the terminal of the one
            // used last decides the rest.
            let client = *zellij::clients(*server, session).first()?;
            let outer = locate(client)?;
            shown(client, &outer)
        }
        Host::Herdr {
            socket,
            pane,
            session,
            server,
            ..
        } => {
            if !herdr_holds(pid, *server) {
                return None;
            }
            // Herdr keeps one focus, which every attached terminal shows.
            if !herdr::focused(&herdr::Target {
                socket,
                pane,
                server: *server,
            })? {
                return Some(false);
            }
            let Some(&client) = herdr::clients(*server, socket, session.as_deref())?.first() else {
                // No terminal shows it at all.
                return Some(false);
            };
            let outer = locate(client)?;
            shown(client, &outer)
        }
        // Orca's window in front, on the terminal's worktree, tab and pane (#570).
        Host::Orca { handle, user_data } => {
            let terminal = orca_terminal(handle, user_data);
            let reached = orca::reach(&terminal)?;
            if !in_front(reached.runtime.pid) {
                return Some(false);
            }
            orca::shown(&terminal, &reached.runtime, reached.worktree.as_deref()?)
        }
        Host::OrcaChat { session, user_data } => {
            let runtime = orca::runtime(user_data)?;
            if !in_front(runtime.pid) {
                return Some(false);
            }
            orca::chat_shown(&orca_chat(session, user_data), &runtime)
        }
        #[cfg(target_os = "linux")]
        Host::Tmux { .. }
        | Host::Kitty { .. }
        | Host::Alacritty { .. }
        | Host::Warp { .. }
        | Host::OwnWindow { .. } => crate::linux::hosts::shown(pid, located),
        // Only the bridge plugin knows which tab is selected (#329).
        Host::JetBrains { ide_pid, .. } if jetbrains::listening(*ide_pid) => {
            if !in_front(*ide_pid) {
                return Some(false);
            }
            bridge::shown(&located.ancestors)
        }
        _ => None,
    }
}

/// A JetBrains IDE's window (#329): the bridge plugin raises the tab's
/// project window and selects the tab. Without it, the project window
/// Claude Code's JetBrains plugin says holds the session's folder, which
/// the IDE's launcher brings forward (an open project is never opened
/// twice), else the IDE's window whose title names the folder.
fn focus_jetbrains(ide_pid: u32, ancestors: &[u32], cwd: &str) -> bool {
    // The island is in front when Open is pressed; it lets the IDE come forward.
    allow_foreground(ide_pid);
    if bridge::focus(ancestors).is_ok() {
        return true;
    }
    let homes = crate::hooks::installer::home_dir()
        .map(|home| crate::sessions::registry::homes(&home))
        .unwrap_or_default();
    if let Some(folder) = jetbrains::open_project(cwd, ide_pid, &homes)
        && let Some(ide) = process::image_path(ide_pid)
            .as_deref()
            .and_then(jetbrains::Ide::of_image)
        && jetbrains::show_project(&ide, &folder)
    {
        return true;
    }
    platform_raise_host(ancestors, cwd)
}

/// Warp (#325): Warp's own program takes the pane's focus link and the
/// running Warp shows that pane's tab, then the window bearing the pane's
/// console title (marked for a moment) comes forward. Without the link
/// taken, any window of Warp's.
#[cfg(windows)]
fn focus_warp(pid: u32, app_pid: u32, focus: &str, ancestors: &[u32], cwd: &str) -> bool {
    // The island is in front when Open is pressed; it lets Warp come forward.
    allow_foreground(app_pid);
    // Without a link (an older Warp) the window showing the pane still comes forward.
    let opened = focus.is_empty()
        || process::image_path(app_pid).is_some_and(|program| warp::open(&program, focus));
    if opened && let Some(window) = console::warp_window(pid, ancestors) {
        return console::raise(window);
    }
    platform_raise_host(ancestors, cwd)
}

#[cfg(windows)]
fn allow_foreground(pid: u32) {
    use windows::Win32::UI::WindowsAndMessaging::AllowSetForegroundWindow;
    let _ = unsafe { AllowSetForegroundWindow(pid) };
}

#[cfg(not(windows))]
fn allow_foreground(_pid: u32) {}

/// Brings forward the terminal of a multiplexer's client `client`.
fn focus_client(client: u32, outer: &Located, cwd: &str) -> bool {
    match &outer.host {
        // A multiplexer inside another, or a terminal that knows its tabs.
        Host::Tmux { .. }
        | Host::Zellij { .. }
        | Host::Herdr { .. }
        | Host::Kitty { .. }
        | Host::Alacritty { .. }
        | Host::Warp { .. }
        | Host::LinuxTab { .. }
        | Host::OwnWindow { .. }
        | Host::Orca { .. }
        | Host::Wezterm { .. }
        | Host::JetBrains { .. } => focus(client, outer, cwd),
        _ => {
            let mut pids = vec![client];
            pids.extend(outer.ancestors.iter().copied());
            platform_raise_client(client, &pids, cwd)
        }
    }
}

#[cfg(windows)]
fn platform_raise_client(client: u32, pids: &[u32], cwd: &str) -> bool {
    console_focus(client) || platform_raise_host(pids, cwd)
}

#[cfg(not(windows))]
fn platform_raise_client(_client: u32, pids: &[u32], cwd: &str) -> bool {
    platform_raise_host(pids, cwd)
}

/// What attaches the session's tmux, zellij or Herdr in a new terminal
/// window, when no terminal shows it, however deep in other multiplexers it
/// sits (#235, #328): a program and its arguments.
pub fn detached(pid: u32, located: &Located) -> Option<(String, Vec<String>)> {
    detached_at(pid, located, 0)
}

fn detached_at(pid: u32, located: &Located, depth: u32) -> Option<(String, Vec<String>)> {
    if depth > 3 {
        return None;
    }
    match &located.host {
        Host::Zellij {
            session,
            pane: _,
            server,
            program,
        } => {
            if !zellij_holds(pid, *server) {
                return None;
            }
            let target = zellij::Target {
                program,
                session,
                server: *server,
            };
            if !zellij::attached(&target)? {
                return Some((program.clone(), zellij::attach_arguments(session)));
            }
            let client = *zellij::clients(*server, session).first()?;
            detached_at(client, &locate(client)?, depth + 1)
        }
        Host::Herdr {
            socket,
            pane,
            session,
            server,
            program,
        } => {
            if !herdr_holds(pid, *server)
                || !herdr::has_pane(&herdr::Target {
                    socket,
                    pane,
                    server: *server,
                })
            {
                return None;
            }
            match herdr::clients(*server, socket, session.as_deref())?.first() {
                None => Some((program.clone(), herdr::attach_arguments(session.as_deref()))),
                Some(&client) => detached_at(client, &locate(client)?, depth + 1),
            }
        }
        #[cfg(target_os = "linux")]
        Host::Tmux { socket, pane } => {
            let terminal = crate::linux::process::terminal_of(pid);
            match crate::linux::tmux::attachment(socket, pane, terminal.as_deref())? {
                Ok(arguments) => Some(("tmux".into(), arguments)),
                Err(client) => detached_at(client, &locate(client)?, depth + 1),
            }
        }
        _ => None,
    }
}

/// Whether the tab named `title` is the selected one among a terminal
/// window's tabs, given as (name, selected). A title another tab shares, or
/// no title, can't tell them apart: None.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn tab_shown(tabs: &[(String, bool)], title: &str) -> Option<bool> {
    let title = title.trim();
    if title.is_empty() {
        return None;
    }
    let selected = tabs.iter().find(|(_, selected)| *selected)?;
    if selected.0.trim() != title {
        return Some(false);
    }
    let same = tabs.iter().filter(|(name, _)| name.trim() == title).count();
    (same == 1).then_some(true)
}

/// Which of a terminal window's tabs, given as (name, selected), is the one
/// named `title`; none when no tab or several are, or no title.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn only_tab(tabs: &[(String, bool)], title: &str) -> Option<usize> {
    let title = title.trim();
    if title.is_empty() {
        return None;
    }
    let mut found = tabs
        .iter()
        .enumerate()
        .filter(|(_, (name, _))| name.trim() == title);
    match (found.next(), found.next()) {
        (Some((index, _)), None) => Some(index),
        _ => None,
    }
}

/// The one window titled `title` (windows' titles are lower case); none
/// when no window or several are.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn only_titled(windows: &[(isize, String)], title: &str) -> Option<isize> {
    let title = title.trim().to_lowercase();
    if title.is_empty() {
        return None;
    }
    let mut found = windows.iter().filter(|(_, t)| t.trim() == title);
    match (found.next(), found.next()) {
        (Some((window, _)), None) => Some(*window),
        _ => None,
    }
}

#[cfg(windows)]
fn console_shown(pid: u32) -> Option<bool> {
    console::shown(pid)
}

#[cfg(not(windows))]
fn console_shown(_pid: u32) -> Option<bool> {
    None
}

/// A window of process `pid` is the one in front, and not minimised.
#[cfg(windows)]
fn in_front(pid: u32) -> bool {
    console::in_front(pid)
}

#[cfg(target_os = "linux")]
fn in_front(pid: u32) -> bool {
    crate::linux::x11::active_pid() == Some(pid)
}

#[cfg(not(any(windows, target_os = "linux")))]
fn in_front(_pid: u32) -> bool {
    false
}

#[cfg(windows)]
fn console_type(
    pid: u32,
    text: &str,
    images: &[String],
    may_return: &dyn Fn() -> bool,
) -> Result<(), DeliveryError> {
    // The words and the Return go apart: the session is looked at again
    // between them (#497).
    let (words, key) = console_reply_actions(text, images);
    console_split(
        || {
            console::run_helper(pid, words)
                .map(|_| ())
                .map_err(|_| DeliveryError::Unreachable)
        },
        may_return,
        || {
            console::run_helper(pid, key)
                .map(|_| ())
                .map_err(|_| DeliveryError::Unreachable)
        },
    )
}

/// The console helper's two runs for a reply: its words with no Return,
/// then the Return as a key (#497).
#[cfg(windows)]
fn console_reply_actions(text: &str, images: &[String]) -> (console::Action, console::Action) {
    (
        console::Action::Type {
            text: text.into(),
            images: images.to_vec(),
            plain: false,
            enter: false,
        },
        console::Action::Key { interrupt: false },
    )
}

/// Whether a reply can be typed into a local Codex TUI running in `host`: the
/// console or Windows Terminal, or a terminal Linux types into.
#[cfg(any(windows, target_os = "linux"))]
pub fn types_codex(host: &Host) -> bool {
    if cfg!(windows) {
        matches!(
            host,
            Host::Conhost
                | Host::WindowsTerminal { .. }
                | Host::Alacritty { .. }
                | Host::Warp { .. }
                | Host::Orca { .. }
                | Host::OrcaChat { .. }
        )
    } else {
        matches!(
            host,
            Host::Tmux { .. }
                | Host::Zellij { .. }
                | Host::Herdr { .. }
                | Host::Kitty { .. }
                | Host::Alacritty { .. }
                | Host::Warp { .. }
                | Host::LinuxTab { .. }
                | Host::OwnWindow { .. }
                | Host::Orca { .. }
                | Host::OrcaChat { .. }
                | Host::Wezterm { .. }
        )
    }
}

/// Types into a local Codex TUI. Linux terminals pass a paste's markers on
/// to the TUI, which takes them, so it is the same paste as for Claude Code.
#[cfg(target_os = "linux")]
pub fn deliver_codex(
    pid: u32,
    located: &Located,
    text: &str,
    images: &[String],
) -> Result<(), DeliveryError> {
    deliver(pid, located, text, images)
}

/// Types into a local Codex CLI's console (CMD or Windows Terminal) the way
/// its TUI reads keys: plain, without bracketed paste.
#[cfg(windows)]
pub fn deliver_codex(
    pid: u32,
    located: &Located,
    text: &str,
    images: &[String],
) -> Result<(), DeliveryError> {
    match &located.host {
        Host::WindowsTerminal { .. }
        | Host::Conhost
        | Host::Alacritty { .. }
        | Host::Warp { .. } => console_type_as(pid, text, images, true),
        // Plain keys too: Orca's terminals are ConPTY consoles (#570).
        Host::Orca { handle, user_data } => orca::send(
            &orca_terminal(handle, user_data),
            text,
            images,
            true,
            &|| true,
        )
        .map_err(|_| DeliveryError::Unreachable),
        Host::OrcaChat { session, user_data } => orca_chat_send(session, user_data, text, images),
        _ => Err(DeliveryError::Unreachable),
    }
}

#[cfg(windows)]
fn console_type_as(
    pid: u32,
    text: &str,
    images: &[String],
    plain: bool,
) -> Result<(), DeliveryError> {
    console::run_helper(
        pid,
        console::Action::Type {
            text: text.into(),
            images: images.to_vec(),
            plain,
            enter: true,
        },
    )
    .map(|_| ())
    .map_err(|_| DeliveryError::Unreachable)
}

/// A console's window and its title.
pub type Console = (isize, String);

/// The console window and title of each process, read side by side; None
/// for one that can't be reached, as an elevated terminal's.
#[cfg(windows)]
pub fn console_titles(pids: &[u32]) -> Vec<Option<Console>> {
    std::thread::scope(|scope| {
        let reading: Vec<_> = pids
            .iter()
            .map(|pid| {
                scope.spawn(move || {
                    let out = console::run_helper(*pid, console::Action::Tab).ok()?;
                    let (window, title) = out.split_once('\n')?;
                    Some((window.trim().parse().unwrap_or(0), title.to_owned()))
                })
            })
            .collect();
        reading
            .into_iter()
            .map(|read| read.join().ok().flatten())
            .collect()
    })
}

#[cfg(not(windows))]
pub fn console_titles(pids: &[u32]) -> Vec<Option<Console>> {
    vec![None; pids.len()]
}

/// Gives a console its title back while it still bears `mark`.
#[cfg(windows)]
pub fn restore_title(pid: u32, title: String, mark: String) {
    let _ = console::run_helper(pid, console::Action::Restore { title, mark });
}

#[cfg(not(windows))]
pub fn restore_title(_pid: u32, _title: String, _mark: String) {}

#[cfg(windows)]
fn console_focus(pid: u32) -> bool {
    console::focus(pid)
}

#[cfg(windows)]
fn platform_raise_host(pids: &[u32], cwd: &str) -> bool {
    console::raise_host_window(pids, cwd)
}

/// Like the Mac's codexTerminal: find an interactive CLI in this session's
/// directory. Daemons, exec workers and another session's terminal are not
/// candidates. An explicit `resume <id>` takes precedence over directory.
pub fn focus_codex(session: &str, cwd: &str, thread_name: &str, others: &[String]) -> bool {
    let terminals: Vec<CodexTerminal> = process::pids_named("codex.exe")
        .into_iter()
        .filter_map(|pid| {
            let metadata = process::metadata(pid)?;
            let args = arguments(&metadata.command_line);
            if !interactive_codex(&args) {
                return None;
            }
            let located = locate(pid).filter(|l| l.host.accepts_replies())?;
            Some(CodexTerminal {
                pid,
                located,
                cwd: metadata.cwd,
                thread: resumed_thread(&args),
            })
        })
        .collect();
    if let Some(index) = codex_terminal(session, cwd, &terminals, others) {
        let terminal = &terminals[index];
        #[cfg(windows)]
        if matches!(terminal.located.host, Host::WindowsTerminal { .. }) {
            return console::select_terminal_tab(&terminal.located.ancestors, thread_name)
                || console::raise_session_window(&terminal.located.ancestors, thread_name);
        }
        return focus(terminal.pid, &terminal.located, cwd);
    }
    #[cfg(windows)]
    return console::raise_session_window(
        &terminals
            .iter()
            .flat_map(|t| t.located.ancestors.iter().copied())
            .collect::<Vec<_>>(),
        thread_name,
    );
    #[cfg(not(windows))]
    {
        let _ = thread_name;
        false
    }
}

struct CodexTerminal {
    pid: u32,
    located: Located,
    cwd: String,
    thread: Option<String>,
}

fn normalized_folder(folder: &str) -> String {
    folder
        .trim_start_matches(r"\\?\")
        .replace('/', "\\")
        .trim_end_matches('\\')
        .to_lowercase()
}

fn codex_terminal(
    session: &str,
    cwd: &str,
    terminals: &[CodexTerminal],
    others: &[String],
) -> Option<usize> {
    let exact: Vec<_> = terminals
        .iter()
        .enumerate()
        .filter(|(_, t)| t.thread.as_deref() == Some(session))
        .collect();
    if exact.len() == 1 {
        return Some(exact[0].0);
    }
    if !exact.is_empty() {
        return None;
    }
    let wanted = normalized_folder(cwd);
    if wanted.is_empty() {
        return None;
    }
    let eligible = |t: &CodexTerminal| t.thread.is_none();
    let here: Vec<_> = terminals
        .iter()
        .enumerate()
        .filter(|(_, t)| eligible(t) && normalized_folder(&t.cwd) == wanted)
        .collect();
    if here.len() == 1 {
        return Some(here[0].0);
    }
    if !here.is_empty() || terminals.len() != 1 || !eligible(&terminals[0]) {
        return None;
    }
    let only = normalized_folder(&terminals[0].cwd);
    (!others.iter().any(|cwd| normalized_folder(cwd) == only)).then_some(0)
}

fn interactive_codex(args: &[String]) -> bool {
    if args.is_empty() {
        return false;
    }
    if args.iter().any(|arg| arg == "--help" || arg == "--version") {
        return false;
    }
    let Some(index) = codex_command(args) else {
        return true;
    };
    !matches!(
        args[index].as_str(),
        "app-server"
            | "exec"
            | "e"
            | "review"
            | "mcp-server"
            | "mcp"
            | "login"
            | "logout"
            | "completion"
            | "sandbox"
            | "debug"
            | "apply"
            | "cloud"
            | "features"
    )
}

fn codex_command(args: &[String]) -> Option<usize> {
    let mut index = 1;
    while let Some(arg) = args.get(index) {
        if matches!(
            arg.as_str(),
            "-c" | "--config"
                | "-m"
                | "--model"
                | "-p"
                | "--profile"
                | "-C"
                | "--cd"
                | "--add-dir"
                | "-s"
                | "--sandbox"
                | "-a"
                | "--ask-for-approval"
                | "-i"
                | "--image"
                | "--enable"
                | "--disable"
        ) {
            index += 2;
        } else if arg.starts_with('-') {
            index += 1;
        } else {
            return Some(index);
        }
    }
    None
}

fn resumed_thread(args: &[String]) -> Option<String> {
    let index = codex_command(args)?;
    // Fork creates a new thread, so its source id cannot identify the UI.
    if args[index] != "resume" {
        return None;
    }
    args.get(index + 1)
        .filter(|id| {
            !id.starts_with('-')
                && id.len() == 36
                && id.chars().all(|c| c.is_ascii_hexdigit() || c == '-')
        })
        .cloned()
}

/// What a process was started with, its program first; empty when that can't
/// be read, as for an elevated one.
#[cfg(windows)]
pub fn command_line(pid: u32) -> Vec<String> {
    process::metadata(pid)
        .map(|m| arguments(&m.command_line))
        .unwrap_or_default()
}

#[cfg(windows)]
fn arguments(command: &str) -> Vec<String> {
    use windows::Win32::Foundation::{HLOCAL, LocalFree};
    use windows::Win32::UI::Shell::CommandLineToArgvW;
    use windows::core::PCWSTR;
    let wide: Vec<u16> = command.encode_utf16().chain(Some(0)).collect();
    let mut count = 0;
    unsafe {
        let argv = CommandLineToArgvW(PCWSTR(wide.as_ptr()), &mut count);
        if argv.is_null() {
            return Vec::new();
        }
        let result = std::slice::from_raw_parts(argv, count.max(0) as usize)
            .iter()
            .map(|arg| arg.to_string().unwrap_or_default())
            .collect();
        let _ = LocalFree(Some(HLOCAL(argv.cast())));
        result
    }
}

#[cfg(not(windows))]
fn arguments(command: &str) -> Vec<String> {
    command.split_whitespace().map(str::to_owned).collect()
}

#[cfg(not(windows))]
fn console_type(
    _pid: u32,
    _text: &str,
    _images: &[String],
    _may_return: &dyn Fn() -> bool,
) -> Result<(), DeliveryError> {
    Err(DeliveryError::Unreachable)
}

#[cfg(not(windows))]
fn console_focus(_pid: u32) -> bool {
    false
}

#[cfg(target_os = "linux")]
fn platform_raise_host(pids: &[u32], cwd: &str) -> bool {
    crate::linux::x11::raise(pids, cwd)
}

#[cfg(not(any(windows, target_os = "linux")))]
fn platform_raise_host(_pids: &[u32], _cwd: &str) -> bool {
    false
}

#[cfg(test)]
mod tests {
    use super::process::Entry;
    use super::*;

    /// A reply typed by a fake terminal: its words, a look, the Return; it
    /// fails where it's told to, and logs what went (#497).
    fn typed_by<'a>(
        log: &'a std::cell::RefCell<Vec<&'static str>>,
        words: Result<(), DeliveryError>,
        after_look: Result<(), DeliveryError>,
    ) -> impl FnOnce(&dyn Fn() -> bool) -> Result<(), DeliveryError> + 'a {
        move |may_return: &dyn Fn() -> bool| {
            log.borrow_mut().push("words");
            words?;
            if !may_return() {
                return Err(DeliveryError::Unreachable);
            }
            log.borrow_mut().push("return");
            after_look
        }
    }

    #[test]
    fn a_checked_reply_says_what_happened_to_its_words() {
        use std::cell::RefCell;
        let log = RefCell::new(Vec::new());
        assert_eq!(checked(typed_by(&log, Ok(()), Ok(())), &|| Ok(())), Ok(()));
        assert_eq!(*log.borrow(), ["words", "return"]);
        // Something started asking: no Return, and it says so.
        let log = RefCell::new(Vec::new());
        assert_eq!(
            checked(typed_by(&log, Ok(()), Ok(())), &|| Err(
                DeliveryError::Asked
            )),
            Err(DeliveryError::Asked)
        );
        assert_eq!(*log.borrow(), ["words"], "the words, no Return");
        // Another session took the terminal: not called a question.
        assert_eq!(
            checked(
                typed_by(&RefCell::new(Vec::new()), Ok(()), Ok(())),
                &|| Err(DeliveryError::Unreachable)
            ),
            Err(DeliveryError::Unreachable)
        );
        // Words that never went: the pass's own reason, never asked.
        let asked = std::cell::Cell::new(false);
        let look = || {
            asked.set(true);
            Ok(())
        };
        let doubt = DeliveryError::Unsure(Doubt::Taken);
        assert_eq!(
            checked(
                typed_by(&RefCell::new(Vec::new()), Err(doubt), Ok(())),
                &look
            ),
            Err(DeliveryError::Unsure(Doubt::Taken))
        );
        assert!(!asked.get());
        // A Return (or the window check right before it) that failed once the
        // look let it go: the words may sit in the prompt.
        for failed in [
            DeliveryError::Unreachable,
            DeliveryError::Unsure(Doubt::NotShown),
        ] {
            assert_eq!(
                checked(
                    typed_by(&RefCell::new(Vec::new()), Ok(()), Err(failed)),
                    &|| Ok(())
                ),
                Err(DeliveryError::NotReturned)
            );
        }
        assert_eq!(DeliveryError::NotReturned.code(), "notReturned");
    }

    #[test]
    fn the_console_types_the_words_then_looks_then_presses_return() {
        use std::cell::RefCell;
        let log = RefCell::new(Vec::new());
        let run = |look: bool, key: Result<(), DeliveryError>| {
            log.borrow_mut().clear();
            console_split(
                || {
                    log.borrow_mut().push("words");
                    Ok(())
                },
                &|| {
                    log.borrow_mut().push("look");
                    look
                },
                || {
                    log.borrow_mut().push("key");
                    key
                },
            )
        };
        assert_eq!(run(true, Ok(())), Ok(()));
        assert_eq!(*log.borrow(), ["words", "look", "key"]);
        assert_eq!(run(false, Ok(())), Err(DeliveryError::Unreachable));
        assert_eq!(*log.borrow(), ["words", "look"], "no Return key");
        let failed = console_split(
            || Err(DeliveryError::Unreachable),
            &|| panic!("never looked: nothing went in"),
            || panic!("no Return"),
        );
        assert_eq!(failed, Err(DeliveryError::Unreachable));
    }

    #[cfg(windows)]
    #[test]
    fn the_console_reply_goes_as_its_words_then_a_return_key() {
        let (words, key) = console_reply_actions("run it", &["C:\\a.png".to_owned()]);
        assert!(matches!(
            words,
            console::Action::Type { ref text, ref images, plain: false, enter: false }
                if text == "run it" && images.len() == 1
        ));
        assert!(matches!(key, console::Action::Key { interrupt: false }));
    }

    #[test]
    fn shift_tab_by_each_hosts_name_for_it() {
        assert_eq!(Key::BackTab.bytes(), "\u{1b}[Z");
        assert_eq!(Key::BackTab.multiplexer_name(), "BTab", "tmux");
        // zellij-utils' KeyWithModifier: modifiers by name, then the key.
        assert_eq!(Key::BackTab.zellij_name(), "Shift Tab");
        assert_eq!(Key::Interrupt.zellij_name(), "Ctrl c");
        assert_eq!(Key::Escape.zellij_name(), "Esc");
        assert_eq!(Key::Down.zellij_name(), "Down");
        assert_eq!(Key::BackTab.herdr_name(), "shift+tab");
        #[cfg(target_os = "linux")]
        assert_eq!(Key::BackTab.kitty_name(), "shift+tab");
    }

    fn tabs(list: &[(&str, bool)]) -> Vec<(String, bool)> {
        list.iter().map(|(n, s)| ((*n).to_owned(), *s)).collect()
    }

    #[test]
    fn ctrl_u_by_each_hosts_name_for_it() {
        assert_eq!(Key::ClearRow.bytes(), "\u{15}");
        assert_eq!(Key::ClearRow.multiplexer_name(), "C-u", "tmux");
        assert_eq!(Key::ClearRow.zellij_name(), "Ctrl u");
        assert_eq!(Key::Escape.zellij_name(), "Esc");
        assert_eq!(Key::ClearRow.herdr_name(), "ctrl+u");
        #[cfg(target_os = "linux")]
        assert_eq!(Key::ClearRow.kitty_name(), "ctrl+u");
    }

    #[cfg(any(windows, target_os = "linux"))]
    #[test]
    fn a_codex_reply_goes_only_into_a_host_that_takes_keys() {
        let app = Host::App {
            name: "xterm".into(),
        };
        assert!(!types_codex(&Host::Unknown));
        assert!(!types_codex(&app));
        assert!(!types_codex(&Host::Vscode {
            ide: "Code".into(),
            ide_pid: 1,
        }));
        #[cfg(target_os = "linux")]
        {
            assert!(types_codex(&Host::Tmux {
                socket: "/tmp/tmux-1000/default".into(),
                pane: "%1".into(),
            }));
            assert!(types_codex(&Host::Kitty {
                window: 1,
                listen: "unix:/tmp/kitty".into(),
            }));
            assert!(!types_codex(&Host::Conhost));
        }
        #[cfg(windows)]
        {
            assert!(types_codex(&Host::Conhost));
            assert!(types_codex(&Host::WindowsTerminal { terminal_pid: 1 }));
        }
    }

    #[test]
    fn a_tab_shows_only_when_it_is_selected_and_its_title_is_its_own() {
        let window = tabs(&[("✳ Fix sound", true), ("PowerShell", false)]);
        assert_eq!(tab_shown(&window, "✳ Fix sound"), Some(true));
        assert_eq!(tab_shown(&window, "✳ Other task"), Some(false));
        // Two tabs with one title can't be told apart.
        let twins = tabs(&[("Claude Code", true), ("Claude Code", false)]);
        assert_eq!(tab_shown(&twins, "Claude Code"), None);
        assert_eq!(tab_shown(&window, "  "), None);
        assert_eq!(tab_shown(&[], "✳ Fix sound"), None);
        assert_eq!(tab_shown(&tabs(&[("a", false)]), "a"), None);
    }

    #[test]
    fn open_picks_the_one_tab_bearing_the_console_title() {
        // The session's tab behind the one selected.
        let window = tabs(&[("✳ Claude Code", false), ("relay logs", true)]);
        assert_eq!(only_tab(&window, "✳ Claude Code"), Some(0));
        assert_eq!(only_tab(&window, " relay logs "), Some(1));
        assert_eq!(only_tab(&window, "✳ Other task"), None);
        // Two sessions with one title: Open marks the console to tell them apart.
        let twins = tabs(&[
            ("✳ Claude Code", false),
            ("✳ Claude Code", true),
            ("openbar-1f", false),
        ]);
        assert_eq!(only_tab(&twins, "✳ Claude Code"), None);
        assert_eq!(only_tab(&twins, "openbar-1f"), Some(2));
        assert_eq!(
            only_tab(&window, "  "),
            None,
            "an empty title names nothing"
        );
        assert_eq!(only_tab(&[], "✳ Claude Code"), None);
    }

    #[test]
    fn an_alacritty_window_is_the_only_one_bearing_the_title() {
        let windows = vec![
            (1, "claude code".to_owned()),
            (2, "✳ fix the tests".to_owned()),
            (3, "openbar-1f".to_owned()),
        ];
        assert_eq!(only_titled(&windows, "✳ Fix the tests "), Some(2));
        assert_eq!(only_titled(&windows, "openbar-1f"), Some(3));
        assert_eq!(only_titled(&windows, "zsh"), None);
        assert_eq!(
            only_titled(&windows, "  "),
            None,
            "an empty title names nothing"
        );
        let twice = vec![(1, "claude code".to_owned()), (2, "claude code".to_owned())];
        assert_eq!(
            only_titled(&twice, "Claude Code"),
            None,
            "two windows alike are not told apart"
        );
    }

    #[test]
    fn alacritty_on_windows_is_typed_into_through_its_console() {
        let chain = [
            ("claude.exe", 40),
            ("pwsh.exe", 30),
            ("alacritty.exe", 20),
            ("explorer.exe", 10),
        ]
        .map(|(name, pid)| process::Entry {
            pid,
            name: name.into(),
        });
        let located = classify(&chain);
        assert_eq!(located.host, Host::Alacritty { window: 0 });
        assert_eq!(located.ancestors, [40, 30, 20]);
        assert!(located.host.accepts_replies());
        assert_eq!(located.host.display_name().as_deref(), Some("Alacritty"));
    }

    #[test]
    fn hosts_that_cant_tell_have_no_answer() {
        let located = |host| Located {
            host,
            ancestors: vec![],
        };
        assert_eq!(shown(1, &located(Host::Unknown)), None);
        assert_eq!(
            shown(
                1,
                &located(Host::App {
                    name: "Warp".into()
                })
            ),
            None
        );
        assert_eq!(
            shown(
                1,
                &located(Host::Vscode {
                    ide: "vscode".into(),
                    ide_pid: 2
                })
            ),
            None
        );
    }

    fn terminal(pid: u32, cwd: &str, thread: Option<&str>) -> CodexTerminal {
        CodexTerminal {
            pid,
            cwd: cwd.into(),
            thread: thread.map(str::to_owned),
            located: Located {
                host: Host::Conhost,
                ancestors: vec![pid],
            },
        }
    }

    #[test]
    fn codex_background_modes_are_not_interactive_terminals() {
        for mode in [
            "app-server --listen unix://",
            "app-server daemon pid-update-loop",
            "exec run",
            "mcp-server",
            "--help",
        ] {
            let args = arguments(&format!("codex.exe {mode}"));
            assert!(!interactive_codex(&args), "{mode}");
        }
        assert!(interactive_codex(&arguments("codex.exe")));
        assert!(interactive_codex(&arguments("codex.exe --model test")));
        assert!(interactive_codex(&arguments("codex.exe --model review")));
        assert!(!interactive_codex(&arguments(
            "codex.exe -C C:/work app-server"
        )));
        assert!(!interactive_codex(&[]));
    }

    #[test]
    fn codex_selects_the_session_folder_among_several_terminals() {
        let terminals = [
            terminal(1, r"C:\work\other", None),
            terminal(2, r"c:/WORK/app/", None),
        ];
        assert_eq!(
            codex_terminal("s", r"C:\work\app", &terminals, &[]),
            Some(1)
        );
        assert_eq!(codex_terminal("s", r"C:\missing", &terminals, &[]), None);
    }

    #[test]
    fn codex_does_not_guess_between_terminals_in_one_folder() {
        let terminals = [terminal(1, r"C:\work", None), terminal(2, r"C:\work", None)];
        assert_eq!(codex_terminal("s", r"C:\work", &terminals, &[]), None);
    }

    #[test]
    fn explicit_resume_identifies_the_thread_and_excludes_a_different_thread() {
        let terminals = [
            terminal(1, r"C:\work", Some("other")),
            terminal(2, r"C:\work", Some("wanted")),
        ];
        assert_eq!(
            codex_terminal("wanted", r"C:\work", &terminals, &[]),
            Some(1)
        );
        assert_eq!(codex_terminal("absent", r"C:\work", &terminals, &[]), None);
        let id = "019a1d50-1234-7890-abcd-123456789abc";
        assert_eq!(
            resumed_thread(&arguments(&format!("codex.exe resume {id}"))),
            Some(id.into())
        );
        assert_eq!(
            resumed_thread(&arguments(&format!("codex.exe fork {id}"))),
            None
        );
        assert_eq!(resumed_thread(&arguments("codex.exe resume --last")), None);
    }

    #[test]
    fn sole_terminal_fallback_is_not_borrowed_from_another_session() {
        let terminals = [terminal(1, r"C:\other", None)];
        assert_eq!(
            codex_terminal("s", r"C:\work", &terminals, &[r"c:/OTHER/".into()]),
            None
        );
        assert_eq!(codex_terminal("s", r"C:\work", &terminals, &[]), Some(0));
        assert_eq!(codex_terminal("s", "", &terminals, &[]), None);
    }

    #[test]
    #[cfg(windows)]
    fn process_parameters_read_the_real_current_directory() {
        let metadata = process::metadata(std::process::id()).expect("read own process parameters");
        assert_eq!(
            normalized_folder(&metadata.cwd),
            normalized_folder(&std::env::current_dir().unwrap().to_string_lossy())
        );
        assert!(!metadata.command_line.is_empty());
    }

    #[test]
    #[cfg(windows)]
    #[ignore = "Raises the live session process selected with OPENBAR_TEST_FOCUS_PID"]
    fn live_session_open_raises_its_host() {
        use windows::Win32::UI::WindowsAndMessaging::{
            GetForegroundWindow, GetWindowThreadProcessId,
        };
        let pid: u32 = std::env::var("OPENBAR_TEST_FOCUS_PID")
            .expect("set the target pid")
            .parse()
            .unwrap();
        let metadata = process::metadata(pid).expect("process parameters");
        let located = locate(pid).expect("session ancestors");
        eprintln!("Host: {:?}; cwd: {}", located, metadata.cwd);
        if matches!(located.host, Host::Vscode { .. }) {
            assert!(
                bridge::focus(&located.ancestors).is_ok(),
                "IDE bridge must select the session's own terminal"
            );
        }
        assert!(
            focus(pid, &located, &metadata.cwd),
            "session host did not activate"
        );
        let mut owner = 0;
        unsafe {
            GetWindowThreadProcessId(GetForegroundWindow(), Some(&mut owner));
        }
        assert!(
            located.ancestors.contains(&owner),
            "foreground window belongs to {owner}"
        );
    }

    #[test]
    #[cfg(any(windows, target_os = "linux"))]
    #[ignore = "Types into the live session process selected with OPENBAR_TEST_REPLY_PID"]
    fn live_session_reply_reaches_its_host() {
        let pid: u32 = std::env::var("OPENBAR_TEST_REPLY_PID")
            .expect("set the target pid")
            .parse()
            .unwrap();
        let text = std::env::var("OPENBAR_TEST_REPLY_TEXT")
            .unwrap_or_else(|_| "hello\nsecond line".into());
        let located = locate(pid).expect("session ancestors");
        eprintln!(
            "Host: {:?}; name: {:?}; replies: {}",
            located.host,
            located.host.display_name(),
            located.host.accepts_replies()
        );
        if std::env::var("OPENBAR_TEST_OPEN").is_ok() {
            let opened = focus(pid, &located, "");
            eprintln!("Open: {opened}");
            if !opened {
                eprintln!("Detached: {:?}", detached(pid, &located));
            }
        }
        eprintln!("Shown: {:?}", shown(pid, &located));
        if std::env::var("OPENBAR_TEST_NO_REPLY").is_ok() {
            return;
        }
        let delivered = deliver(pid, &located, &text, &[]);
        eprintln!("Delivered: {delivered:?}");
        assert_eq!(delivered.is_ok(), located.host.accepts_replies());
    }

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
    fn an_orca_terminal_is_found_by_its_handle() {
        let data = if cfg!(windows) {
            r"C:\Users\me\AppData\Roaming\orca"
        } else {
            "/home/me/.config/orca"
        };
        let environment: std::collections::HashMap<String, String> = [
            (orca::PROGRAM, "Orca"),
            (orca::HANDLE, "term_5d51fd63-58df-495c-8079-3b90daca8601"),
            (orca::USER_DATA, data),
        ]
        .iter()
        .map(|(k, v)| ((*k).to_owned(), (*v).to_owned()))
        .collect();
        let orca = Host::Orca {
            handle: "term_5d51fd63-58df-495c-8079-3b90daca8601".into(),
            user_data: data.into(),
        };
        let at = |host: Host| Located {
            host,
            ancestors: vec![1, 2],
        };
        // Under Orca's daemon, whose app may be gone, or under Orca itself.
        assert_eq!(
            orca_host(&at(Host::Conhost), &[], &environment),
            Some(orca.clone())
        );
        assert_eq!(
            orca_host(&at(Host::Unknown), &[], &environment),
            Some(orca.clone())
        );
        assert_eq!(
            orca_host(
                &at(Host::App {
                    name: "Orca".into()
                }),
                &[],
                &environment
            ),
            Some(orca.clone())
        );
        assert_eq!(orca.display_name().as_deref(), Some("Orca"));
        assert!(orca.accepts_replies());
        assert!(takes_keys(&orca));
        // A terminal or an editor started from an Orca tab keeps its variables
        // but is the nearer app.
        assert_eq!(
            orca_host(
                &at(Host::WindowsTerminal { terminal_pid: 3 }),
                &[],
                &environment
            ),
            None
        );
        assert_eq!(
            orca_host(
                &at(Host::Vscode {
                    ide: "vscode".into(),
                    ide_pid: 3
                }),
                &[],
                &environment
            ),
            None
        );
        assert_eq!(
            orca_host(
                &at(Host::App {
                    name: "WezTerm".into()
                }),
                &[],
                &environment
            ),
            None
        );
    }

    #[test]
    fn an_orca_chat_is_found_by_its_id() {
        let data = if cfg!(windows) {
            r"C:\Users\me\AppData\Roaming\orca"
        } else {
            "/home/me/.config/orca"
        };
        let environment: std::collections::HashMap<String, String> = [
            (orca::CHAT, "3cf1e67c-c26c-4562-beaa-56392f3c49ca"),
            (orca::STRUCTURED, "1"),
            (orca::USER_DATA, data),
        ]
        .iter()
        .map(|(k, v)| ((*k).to_owned(), (*v).to_owned()))
        .collect();
        let chat = Host::OrcaChat {
            session: "3cf1e67c-c26c-4562-beaa-56392f3c49ca".into(),
            user_data: data.into(),
        };
        let app = |name: &str| Located {
            host: Host::App { name: name.into() },
            ancestors: vec![1, 2],
        };
        let orca = if cfg!(windows) {
            "Orca.exe"
        } else {
            "orca-ide"
        };
        let unknown = Located {
            host: Host::Unknown,
            ancestors: vec![1, 2],
        };
        // Process numbers no system gives out: only the names tell.
        let above = |names: &[&str]| -> Vec<Entry> {
            names
                .iter()
                .enumerate()
                .map(|(i, name)| Entry {
                    pid: u32::MAX - 8 + i as u32,
                    name: (*name).into(),
                })
                .collect()
        };
        let own = above(&["claude", "orca-provider-exec", orca, "claude"]);
        assert_eq!(
            orca_host(&app("Orca"), &own, &environment),
            Some(chat.clone()),
            "what runs above Orca is no part of the chat"
        );
        // A `claude` the chat's agent ran: a reply to it is no reply to the chat.
        let nested = above(&["claude", "zsh", "claude", "orca-provider-exec", orca]);
        assert_eq!(orca_host(&app("Orca"), &nested, &environment), None);
        // One it left in the background has nobody of the chat's above it.
        let left = above(&["claude", "timeout", "systemd"]);
        assert_eq!(orca_host(&unknown, &left, &environment), None);
        // An editor's terminal opened from the chat is the nearer app.
        assert_eq!(orca_host(&app("WezTerm"), &own, &environment), None);
        // A bot's seat in a group room answers the room alone.
        let seat = Host::OrcaChat {
            session: "bot-group-member-3cf1e67c-c26c-4562-beaa-56392f3c49ca".into(),
            user_data: data.into(),
        };
        assert!(!seat.accepts_replies() && stops(&seat));

        assert_eq!(chat.display_name().as_deref(), Some("Orca"));
        assert!(chat.accepts_replies() && stops(&chat));
        assert!(!takes_keys(&chat), "there is no terminal to press them in");
        #[cfg(any(windows, target_os = "linux"))]
        assert!(types_codex(&chat));
        assert!(stop_chat(&app("Orca")).is_none());
    }

    #[test]
    fn a_bmp_goes_to_a_chat_as_a_png() {
        let bmp = std::env::temp_dir().join(format!("ob-orca-{}.BMP", std::process::id()));
        image::RgbImage::from_pixel(3, 2, image::Rgb([200, 30, 30]))
            .save_with_format(&bmp, image::ImageFormat::Bmp)
            .unwrap();
        let png = png_of_bmp(&bmp.to_string_lossy()).expect("a PNG of it");
        let read = image::open(&png).unwrap().to_rgb8();
        assert!(png.ends_with(".png"));
        assert_eq!(
            (read.dimensions(), read.get_pixel(1, 1).0),
            ((3, 2), [200, 30, 30])
        );
        assert_eq!(png_of_bmp("/tmp/a.png"), None);
        assert_eq!(png_of_bmp("/nowhere/a.bmp"), None);
        let _ = std::fs::remove_file(bmp);
        let _ = std::fs::remove_file(png);
    }

    #[test]
    fn a_reply_to_a_chat_asks_first_and_says_what_became_of_it() {
        let located = Located {
            host: Host::OrcaChat {
                session: "3cf1e67c-c26c-4562-beaa-56392f3c49ca".into(),
                user_data: std::env::temp_dir()
                    .join("no-orca-here")
                    .to_string_lossy()
                    .into_owned(),
            },
            ancestors: vec![],
        };
        let asked = deliver_checked(1, &located, "hi", &[], &|| Err(DeliveryError::Asked));
        assert_eq!(asked, Err(DeliveryError::Waiting));
        // No Orca runs there: nothing went out, so not "not returned".
        let gone = deliver_checked(1, &located, "hi", &[], &|| Ok(()));
        assert_eq!(gone, Err(DeliveryError::Unreachable));
        // The lone Return some agents' prompts want has nothing to send here.
        assert_eq!(deliver(1, &located, "", &[]), Ok(()));
    }

    #[test]
    fn a_warp_pane_is_found_by_its_focus_link() {
        let mut environment = std::collections::HashMap::new();
        environment.insert(
            warp::FOCUS.to_owned(),
            "warp://session/5d51fd6358df495c80793b90daca8601".to_owned(),
        );
        // On Linux Warp's terminal server sits between Warp and the tab's shell;
        // the app is the topmost Warp process.
        let names = ["claude", "bash", "warp", "warp", "systemd"];
        let found = chain(&names);
        let located = Located {
            host: Host::App {
                name: "Warp".into(),
            },
            ancestors: found.iter().map(|e| e.pid).collect(),
        };
        let host = warp_host_with(&located, &found, &environment).expect("a Warp pane");
        assert_eq!(
            host,
            Host::Warp {
                focus: "warp://session/5d51fd6358df495c80793b90daca8601".into(),
                app_pid: 103,
            }
        );
        assert!(host.accepts_replies());
        assert_eq!(host.display_name().as_deref(), Some("Warp"));
        assert_eq!(takes_keys(&host), cfg!(any(windows, target_os = "linux")));
        #[cfg(any(windows, target_os = "linux"))]
        assert!(types_codex(&host));
        // An editor started from a Warp tab keeps the tab's variables but is the nearer app.
        let editor = Located {
            host: Host::Vscode {
                ide: "vscode".into(),
                ide_pid: 102,
            },
            ancestors: vec![],
        };
        assert_eq!(warp_host_with(&editor, &found, &environment), None);
        // Without the link (a Warp before 2026.05): replies still go into the
        // pane's console on Windows; elsewhere Warp stays an app.
        let none = std::collections::HashMap::new();
        assert_eq!(
            warp_host_with(&located, &found, &none).is_some(),
            cfg!(windows)
        );
    }

    #[test]
    fn a_reply_that_typed_nothing_says_why() {
        assert_eq!(DeliveryError::Unreachable.code(), "unreachable");
        assert_eq!(DeliveryError::NoBridge.code(), "noBridge");
        assert_eq!(DeliveryError::Unsure(Doubt::NotShown).code(), "tabNotShown");
        assert_eq!(DeliveryError::Unsure(Doubt::Several).code(), "tabSeveral");
        assert_eq!(DeliveryError::Unsure(Doubt::Taken).code(), "tabTaken");
    }

    #[test]
    fn windows_terminal_is_found_through_the_npm_shim() {
        let l = classify(&chain(&[
            "node.exe",
            "cmd.exe",
            "pwsh.exe",
            "OpenConsole.exe",
            "WindowsTerminal.exe",
        ]));
        assert_eq!(l.host, Host::WindowsTerminal { terminal_pid: 104 });
        assert_eq!(l.ancestors, vec![100, 101, 102, 103, 104]);
    }

    #[test]
    fn ides_are_told_apart() {
        let l = classify(&chain(&["claude.exe", "powershell.exe", "Code.exe"]));
        assert_eq!(
            l.host,
            Host::Vscode {
                ide: "vscode".into(),
                ide_pid: 102
            }
        );
        let l = classify(&chain(&["claude.exe", "pwsh.exe", "Cursor.exe"]));
        assert_eq!(
            l.host,
            Host::Vscode {
                ide: "cursor".into(),
                ide_pid: 102
            }
        );
    }

    #[test]
    fn jetbrains_ides_are_hosts() {
        // ConPTY may put a console host between the IDE and the shell.
        let l = classify(&chain(&[
            "claude.exe",
            "powershell.exe",
            "OpenConsole.exe",
            "pycharm64.exe",
        ]));
        assert_eq!(
            l.host,
            Host::JetBrains {
                ide: "PyCharm".into(),
                ide_pid: 103
            }
        );
        assert_eq!(l.host.display_name().as_deref(), Some("PyCharm"));
        assert_eq!(l.ancestors, vec![100, 101, 102, 103]);
        // Without the plugin registered for that IDE process, no replies or keys.
        assert!(!l.host.accepts_replies());
        assert!(!takes_keys(&l.host));
        let l = classify(&chain(&["claude.exe", "cmd.exe", "idea64.exe"]));
        assert!(
            matches!(l.host, Host::JetBrains { ref ide, ide_pid: 102 } if ide == "IntelliJ IDEA")
        );
        // A terminal opened from the IDE is that terminal.
        let l = classify(&chain(&[
            "claude.exe",
            "pwsh.exe",
            "WindowsTerminal.exe",
            "pycharm64.exe",
        ]));
        assert!(matches!(l.host, Host::WindowsTerminal { .. }));
    }

    #[test]
    fn other_terminals_are_named_and_only_raised() {
        let l = classify(&chain(&[
            "claude.exe",
            "bash.exe",
            "mintty.exe",
            "explorer.exe",
        ]));
        assert_eq!(
            l.host,
            Host::App {
                name: "Git Bash".into()
            }
        );
        assert!(!l.host.accepts_replies());
        assert_eq!(l.host.display_name().as_deref(), Some("Git Bash"));
        // Alacritty is reached through its console (#326).
        let l = classify(&chain(&["claude.exe", "pwsh.exe", "Alacritty.exe"]));
        assert_eq!(l.host, Host::Alacritty { window: 0 });
        // Git Bash inside Windows Terminal is Windows Terminal's.
        let l = classify(&chain(&[
            "claude.exe",
            "bash.exe",
            "OpenConsole.exe",
            "WindowsTerminal.exe",
        ]));
        assert!(matches!(l.host, Host::WindowsTerminal { .. }));
    }

    #[test]
    fn a_wezterm_pane_comes_from_the_session_environment() {
        let l = classify(&chain(&["claude.exe", "pwsh.exe", "wezterm-gui.exe"]));
        assert_eq!(
            l.host,
            Host::App {
                name: "WezTerm".into()
            }
        );
        let mut environment = std::collections::HashMap::new();
        assert_eq!(wezterm_host(102, &environment), None);
        environment.insert(wezterm::PANE.to_owned(), "4".to_owned());
        assert_eq!(
            wezterm_host(102, &environment),
            None,
            "a pane needs the socket of its WezTerm"
        );
        environment.insert(
            wezterm::SOCKET.to_owned(),
            r"C:\Users\me\.local\share\wezterm\gui-sock-9".to_owned(),
        );
        let host = wezterm_host(102, &environment).unwrap();
        assert!(host.accepts_replies());
        assert_eq!(host.display_name().as_deref(), Some("WezTerm"));
        environment.insert(wezterm::PANE.to_owned(), "x".to_owned());
        assert_eq!(wezterm_host(102, &environment), None);
    }

    #[test]
    fn only_the_wanted_variables_are_read_from_an_environment_block() {
        let block: Vec<u16> = "=C:=C:\\work\0Path=C:\\bin\0wezterm_pane=12\0SECRET=x\0WEZTERM_UNIX_SOCKET=s=t\0\0ignored=1\0"
            .encode_utf16()
            .collect();
        let found = process::pick_environment(&block, &[wezterm::PANE, wezterm::SOCKET]);
        assert_eq!(found.len(), 2);
        assert_eq!(found.get(wezterm::PANE).map(String::as_str), Some("12"));
        assert_eq!(found.get(wezterm::SOCKET).map(String::as_str), Some("s=t"));
    }

    #[test]
    fn a_shell_from_explorer_is_a_console_window() {
        let l = classify(&chain(&["claude.exe", "cmd.exe", "explorer.exe"]));
        assert_eq!(l.host, Host::Conhost);
        assert!(l.host.accepts_replies());
        assert_eq!(classify(&chain(&["claude.exe"])).host, Host::Unknown);
    }

    #[test]
    fn kilo_desktops_engine_is_the_apps() {
        // Kilo Desktop starts its `kilo serve` itself (#640), also when a terminal started the app.
        for chain in [
            chain(&["kilo.exe", "kilo-desktop.exe", "explorer.exe"]),
            chain(&["kilo.exe", "kilo-desktop.exe", "pwsh.exe", "Alacritty.exe"]),
        ] {
            assert_eq!(
                classify(&chain).host,
                Host::App {
                    name: "Kilo Desktop".into()
                }
            );
        }
        // `kilo` in a terminal stays the terminal's.
        assert_ne!(
            classify(&chain(&["kilo.exe", "pwsh.exe", "Alacritty.exe"])).host,
            Host::App {
                name: "Kilo Desktop".into()
            }
        );
    }

    #[test]
    fn a_session_whose_starter_is_gone_keeps_its_console() {
        // Started by Openbar from the phone, then Openbar restarted.
        let alone = chain(&["claude.exe"]);
        let host = orphan_host(classify(&alone).host, &alone, || true);
        assert_eq!(
            host,
            if cfg!(windows) {
                Host::Conhost
            } else {
                Host::Unknown
            }
        );
        // No console of its own: nothing to type into.
        assert_eq!(orphan_host(Host::Unknown, &alone, || false), Host::Unknown);
        // A parent still there decides, and the console isn't looked at.
        let shell = chain(&["claude.exe", "cmd.exe"]);
        let found = classify(&shell).host;
        assert_eq!(
            orphan_host(found.clone(), &shell, || panic!("not asked")),
            found
        );
        assert!(process::is_console_host("OpenConsole.exe"));
        assert!(process::is_console_host("CONHOST.EXE"));
        assert!(!process::is_console_host("cmd.exe"));
    }
}
