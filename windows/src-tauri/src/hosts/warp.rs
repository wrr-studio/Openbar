// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Warp (#325). Warp names every pane in the environment of what it starts
//! there: `WARP_FOCUS_URL` (`warp://session/<id>`) and
//! `WARP_TERMINAL_SESSION_UUID`, the same id (Warp 2026.05 and later, on
//! Windows, Linux and the Mac). Handing that link to Warp's own program makes
//! the running Warp bring the pane's window forward, select its tab and focus
//! the pane; nothing in Warp types into a tab. On Windows each pane runs under
//! its own ConPTY, so replies go into the session's console as for Windows
//! Terminal; on Linux (X11) the pane is checked to be the one in front by a
//! mark in its window's title before a paste (`linux/mark.rs`).

use std::collections::HashMap;
use std::process::Stdio;
use std::time::{Duration, Instant};

/// The pane's focus link.
pub const FOCUS: &str = "WARP_FOCUS_URL";
/// The pane's id, the same as in the link.
pub const SESSION: &str = "WARP_TERMINAL_SESSION_UUID";
pub const VARIABLES: [&str; 2] = [FOCUS, SESSION];

/// Warp's program names (lower case, without ".exe"), as Warp Stable ships them.
pub fn is_warp(stem: &str) -> bool {
    matches!(stem, "warp" | "warp-terminal")
}

/// The pane's focus link, when it is one: `warp…://session/<32 lower-case hex
/// digits>`, nothing more, naming the same id as `WARP_TERMINAL_SESSION_UUID`
/// when that is there too.
pub fn focus_url(environment: &HashMap<String, String>) -> Option<String> {
    let value = environment.get(FOCUS)?.trim();
    let (scheme, rest) = value.split_once("://")?;
    let id = rest.strip_prefix("session/")?;
    let plain_scheme = scheme.starts_with("warp")
        && scheme.len() <= 16
        && scheme.bytes().all(|b| b.is_ascii_lowercase());
    let plain_id = id.len() == 32
        && id
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b));
    if !plain_scheme || !plain_id {
        return None;
    }
    if let Some(session) = environment
        .get(SESSION)
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        && !session.eq_ignore_ascii_case(id)
    {
        return None;
    }
    Some(value.to_owned())
}

/// Hands the link to Warp's own program, which passes it to the Warp that
/// runs and exits. A program that doesn't exit within a few seconds started a
/// Warp of its own instead and is stopped.
pub fn open(program: &std::path::Path, url: &str) -> bool {
    let mut command = crate::programs::command(program);
    command
        .arg(url)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        // No console window flashes up for it.
        command.creation_flags(0x0800_0000);
    }
    let Ok(mut child) = command.spawn() else {
        return false;
    };
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        match child.try_wait() {
            Ok(Some(status)) => return status.success(),
            Ok(None) if Instant::now() < deadline => std::thread::sleep(Duration::from_millis(25)),
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                return false;
            }
        }
    }
}

/// A one-off title the island gives the session's pane for a moment, to
/// find the window showing it.
pub fn mark() -> String {
    format!(
        "openbar-{:x}",
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos())
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn environment(url: &str, session: Option<&str>) -> HashMap<String, String> {
        let mut environment = HashMap::new();
        environment.insert(FOCUS.to_owned(), url.to_owned());
        if let Some(session) = session {
            environment.insert(SESSION.to_owned(), session.to_owned());
        }
        environment
    }

    const ID: &str = "5d51fd6358df495c80793b90daca8601";

    #[test]
    fn only_a_plain_focus_link_counts() {
        let url = format!("warp://session/{ID}");
        assert_eq!(focus_url(&environment(&url, Some(ID))), Some(url.clone()));
        assert_eq!(focus_url(&environment(&url, None)), Some(url.clone()));
        assert!(focus_url(&environment(&format!("warppreview://session/{ID}"), None)).is_some());
        for bad in [
            format!("http://session/{ID}"),
            format!("warp://session/{ID}/x"),
            format!("warp://session/{ID}?x=1"),
            format!("warp://session/{}", ID.to_uppercase()),
            format!("warp://session/{}", &ID[1..]),
            "warp://action/new_tab".to_owned(),
            format!("warp://user@session/{ID}"),
            String::new(),
        ] {
            assert_eq!(focus_url(&environment(&bad, None)), None, "{bad}");
        }
        // The link names another pane than the session's id.
        let other = format!("0{}", &ID[1..]);
        assert_eq!(focus_url(&environment(&url, Some(&other))), None);
        assert_eq!(focus_url(&HashMap::new()), None);
    }

    #[test]
    fn a_mark_is_plain_text_of_the_islands_own() {
        let mark = mark();
        assert!(mark.starts_with("openbar-"));
        assert!(mark.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-'));
    }

    #[test]
    fn warp_is_told_by_its_program() {
        assert!(is_warp("warp") && is_warp("warp-terminal"));
        assert!(!is_warp("warpd") && !is_warp("wezterm-gui"));
    }
}
