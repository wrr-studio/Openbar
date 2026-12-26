// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Which session a captured window belongs to (#659), so that a screenshot's
//! **Send to session** starts on it: the session that started the window's
//! app, the one whose server the browser shows, the one whose project or name
//! the window's title carries, or the one that runs in it. Read on this
//! computer as the screenshot is taken and kept with it; nothing is asked of
//! the network. Kept in step with ScreenshotOrigin.swift (origin_cases.json).

use std::sync::{Mutex, mpsc};
use std::time::Duration;

/// What is known of the window a screenshot was taken of.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Facts {
    pub title: String,
    pub pid: u32,
    /// What its address bar says, for a browser that tells.
    pub address: Option<String>,
    /// The local ports its app is connected to.
    pub ports: Vec<u16>,
    /// Its app and everything under it.
    pub app: Vec<u32>,
}

/// A session as far as a window can point at it.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Candidate {
    pub id: String,
    /// The process showing it; 0 when it runs elsewhere.
    pub pid: u32,
    /// Its project, folder, title and name.
    pub names: Vec<String>,
    /// The ports its commands listen on.
    pub ports: Vec<u16>,
    /// The processes under its commands.
    pub processes: Vec<u32>,
}

/// The sessions the window points at, by the surest sign that names any.
pub fn sessions_of(facts: &Facts, candidates: &[Candidate]) -> Vec<String> {
    let those = |test: &dyn Fn(&Candidate) -> bool| -> Vec<String> {
        candidates
            .iter()
            .filter(|c| test(c))
            .map(|c| c.id.clone())
            .collect()
    };
    if facts.pid > 1 {
        let started = those(&|c| c.processes.contains(&facts.pid));
        if !started.is_empty() {
            return started;
        }
    }
    let served = match facts.address.as_deref() {
        // Another tab's server says nothing of a page from elsewhere.
        Some(address) => local_port(address)
            .map(|port| those(&|c| c.ports.contains(&port)))
            .unwrap_or_default(),
        None => those(&|c| c.ports.iter().any(|p| facts.ports.contains(p))),
    };
    if !served.is_empty() {
        return served;
    }
    let parts = title_parts(&facts.title);
    let named = those(&|c| {
        c.names
            .iter()
            .any(|name| parts.contains(&name.trim().to_lowercase()))
    });
    if !named.is_empty() {
        return named;
    }
    // Its own terminal, or the editor it runs in, whatever the title says.
    those(&|c| c.pid > 1 && facts.app.contains(&c.pid))
}

/// The port of an address on this computer; None for any other address.
pub fn local_port(address: &str) -> Option<u16> {
    let address = address.trim();
    let (secure, rest) = match address.split_once("://") {
        Some(("http", rest)) => (false, rest),
        Some(("https", rest)) => (true, rest),
        Some(_) => return None,
        None => (false, address),
    };
    let authority = rest.split(['/', '?', '#']).next()?;
    let (host, port) = match authority.strip_prefix('[') {
        Some(rest) => {
            let (host, after) = rest.split_once(']')?;
            (host, after.strip_prefix(':'))
        }
        None => match authority.split_once(':') {
            Some((host, port)) => (host, Some(port)),
            None => (authority, None),
        },
    };
    let host = host.to_lowercase();
    let local = matches!(host.as_str(), "localhost" | "0.0.0.0" | "::1")
        || host.ends_with(".localhost")
        || (host.starts_with("127.") && host.split('.').count() == 4);
    if !local {
        return None;
    }
    match port {
        Some(port) => port.parse().ok(),
        None => Some(if secure { 443 } else { 80 }),
    }
}

/// A title's parts, as editors and terminals join them ("cart.ts - shop -
/// Visual Studio Code"), lowercased and without the marks around them.
fn title_parts(title: &str) -> Vec<String> {
    let mut line = title.to_owned();
    for joint in [" — ", " – ", " | ", " · ", " • "] {
        line = line.replace(joint, " - ");
    }
    line.split(" - ")
        .map(|part| {
            part.trim_start_matches(|c: char| !c.is_alphanumeric() && !"._~@#([".contains(c))
                .trim_end_matches(" (Workspace)")
                .trim()
                .to_lowercase()
        })
        .filter(|part| !part.is_empty())
        .collect()
}

/// How long reading a window may take: a hung app answers nothing.
const PATIENCE: Duration = Duration::from_millis(1500);

/// What a thread of its own is reading of the window.
#[derive(Default)]
pub struct Watched {
    /// The session whose page was open as it was taken.
    pub page: Option<String>,
    coming: Mutex<Option<mpsc::Receiver<Option<Facts>>>>,
    read: Mutex<Option<Facts>>,
}

impl Watched {
    /// The window's facts, waited for a moment; None for the desktop.
    pub fn facts(&self) -> Option<Facts> {
        if let Some(coming) = self.coming.lock().unwrap().take()
            && let Ok(facts) = coming.recv_timeout(PATIENCE)
        {
            *self.read.lock().unwrap() = facts;
        }
        self.read.lock().unwrap().clone()
    }
}

/// Begins reading the window under the screenshot; the desktop has nothing to tell.
pub fn watch(window: isize, page: Option<String>) -> Watched {
    if window == 0 {
        return Watched {
            page,
            ..Watched::default()
        };
    }
    let (tx, rx) = mpsc::channel();
    std::thread::spawn(move || {
        let _ = tx.send(platform::facts(window));
    });
    Watched {
        page,
        coming: Mutex::new(Some(rx)),
        read: Mutex::new(None),
    }
}

#[cfg(windows)]
mod platform {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::System::Com::{
        CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx,
        CoUninitialize,
    };
    use windows::Win32::UI::Accessibility::{
        CUIAutomation8, IUIAutomation, IUIAutomationValuePattern, TreeScope_Descendants,
        UIA_ControlTypePropertyId, UIA_EditControlTypeId, UIA_ValuePatternId,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GetClassNameW, GetWindowTextW, GetWindowThreadProcessId,
    };

    pub fn facts(window: isize) -> Option<super::Facts> {
        let hwnd = HWND(window as *mut _);
        let (title, class, pid) = unsafe {
            let mut title = [0u16; 512];
            let n = GetWindowTextW(hwnd, &mut title).max(0) as usize;
            let mut class = [0u16; 64];
            let c = GetClassNameW(hwnd, &mut class).max(0) as usize;
            let mut pid = 0;
            GetWindowThreadProcessId(hwnd, Some(&mut pid));
            (
                String::from_utf16_lossy(&title[..n]),
                String::from_utf16_lossy(&class[..c]),
                pid,
            )
        };
        let browser = class.starts_with("Chrome_WidgetWin") || class == "MozillaWindowClass";
        let app = crate::sessions::running::reach_of(pid);
        Some(super::Facts {
            title,
            pid,
            address: browser.then(|| address(hwnd)).flatten(),
            ports: app.ports,
            app: app.processes,
        })
    }

    /// What a browser's address bar holds: the first edit box of its window
    /// whose words are an address. An app that is no browser (VS Code) has none.
    fn address(hwnd: HWND) -> Option<String> {
        unsafe {
            let started = CoInitializeEx(None, COINIT_MULTITHREADED).is_ok();
            let found = (|| {
                let automation: IUIAutomation =
                    CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER).ok()?;
                let root = automation.ElementFromHandle(hwnd).ok()?;
                let edits = automation
                    .CreatePropertyCondition(
                        UIA_ControlTypePropertyId,
                        &UIA_EditControlTypeId.0.into(),
                    )
                    .ok()?;
                let bar = root.FindFirst(TreeScope_Descendants, &edits).ok()?;
                let value: IUIAutomationValuePattern =
                    bar.GetCurrentPatternAs(UIA_ValuePatternId).ok()?;
                let text = value.CurrentValue().ok()?.to_string();
                looks_like_address(&text).then_some(text)
            })();
            if started {
                CoUninitialize();
            }
            found
        }
    }

    pub fn looks_like_address(text: &str) -> bool {
        let text = text.trim();
        !text.is_empty()
            && !text.contains(char::is_whitespace)
            && (text.contains('.') || text.contains(':') || text.starts_with("localhost"))
    }
}

#[cfg(target_os = "linux")]
mod platform {
    pub fn facts(window: isize) -> Option<super::Facts> {
        // On GNOME's Wayland the X server knows only some of the windows: one
        // it doesn't have may lie over this one, unless this is the one in use.
        if crate::linux::wm::through_xwayland() && !crate::linux::screen::in_front(window) {
            return None;
        }
        let (title, pid) = crate::linux::screen::window_facts(window)?;
        let app = crate::sessions::running::reach_of(pid);
        Some(super::Facts {
            title,
            pid,
            address: None,
            ports: app.ports,
            app: app.processes,
        })
    }
}

#[cfg(not(any(windows, target_os = "linux")))]
mod platform {
    pub fn facts(_window: isize) -> Option<super::Facts> {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn strings(value: &Value) -> Vec<String> {
        serde_json::from_value(value.clone()).unwrap_or_default()
    }

    // The Mac's tests read the same cases (ScreenshotOriginTests.swift).
    #[test]
    fn a_window_points_at_the_session_it_belongs_to() {
        let all: Value = serde_json::from_str(include_str!("origin_cases.json")).unwrap();
        let candidates: Vec<Candidate> = all["sessions"]
            .as_array()
            .unwrap()
            .iter()
            .map(|s| Candidate {
                id: s["id"].as_str().unwrap().to_owned(),
                pid: s["pid"].as_u64().unwrap_or(0) as u32,
                names: strings(&s["names"]),
                ports: serde_json::from_value(s["ports"].clone()).unwrap_or_default(),
                processes: serde_json::from_value(s["processes"].clone()).unwrap_or_default(),
            })
            .collect();
        let cases = all["windows"].as_array().unwrap();
        assert!(!cases.is_empty());
        for case in cases {
            let facts = Facts {
                title: case["title"].as_str().unwrap_or_default().to_owned(),
                pid: case["pid"].as_u64().unwrap_or(0) as u32,
                address: case["address"].as_str().map(str::to_owned),
                ports: serde_json::from_value(case["ports"].clone()).unwrap_or_default(),
                app: serde_json::from_value(case["app"].clone()).unwrap_or_default(),
            };
            assert_eq!(
                sessions_of(&facts, &candidates),
                strings(&case["expect"]),
                "{}",
                case["about"]
            );
        }
        for case in all["addresses"].as_array().unwrap() {
            assert_eq!(
                local_port(case["address"].as_str().unwrap()).map(u64::from),
                case["port"].as_u64(),
                "{}",
                case["address"]
            );
        }
    }

    #[cfg(windows)]
    #[test]
    fn only_an_address_counts_as_one() {
        for address in [
            "localhost:5173/cart",
            "github.com/a/b",
            "http://127.0.0.1:3000",
        ] {
            assert!(platform::looks_like_address(address), "{address}");
        }
        for words in ["", "how to center a div", "main"] {
            assert!(!platform::looks_like_address(words), "{words}");
        }
    }
}
