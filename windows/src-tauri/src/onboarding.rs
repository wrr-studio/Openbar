// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! The first-run window (#168), as the Mac's onboarding: it opens once on a
//! clean install and introduces Openbar through the agents' sessions. An
//! install that already had settings counts as onboarded, so an update
//! never puts it in front of someone who knows the app.

use serde_json::json;
use tauri::{AppHandle, Manager, Runtime, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

use crate::prefs::Prefs;
use crate::sessions::hook_agents::installer;
use crate::sessions::models::Provider;

pub const LABEL: &str = "onboarding";

/// Whether the first-run window should open at launch: never once it was
/// finished, and not for settings written before onboarding existed.
pub fn due(onboarded: bool, settings_existed: bool) -> bool {
    !onboarded && !settings_existed
}

/// At launch: opens the window on a clean install (or when `--onboarding`
/// asks), and marks an existing install as already onboarded.
pub fn start<R: Runtime>(app: &AppHandle<R>) {
    let prefs = app.state::<Prefs>();
    let onboarded = prefs.get().get("onboarded").and_then(|v| v.as_bool()) == Some(true);
    let forced = std::env::args().any(|a| a == "--onboarding");
    if forced || due(onboarded, prefs.existed()) {
        open(app);
    } else if !onboarded {
        let _ = prefs.set(&json!({ "onboarded": true }));
    }
}

/// Opens (or brings forward) the window. Built on a worker, as the settings
/// window is, since a webview built on the event loop's thread never loads.
pub fn open<R: Runtime>(app: &AppHandle<R>) {
    let app = app.clone();
    tauri::async_runtime::spawn(async move { show(&app) });
}

fn show<R: Runtime>(app: &AppHandle<R>) {
    if let Some(window) = app.get_webview_window(LABEL) {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
        return;
    }
    let _ = WebviewWindowBuilder::new(app, LABEL, WebviewUrl::App("onboarding.html".into()))
        .additional_browser_args("--remote-debugging-port=9234 --remote-allow-origins=* --disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection")
        .title("Openbar")
        .inner_size(560.0, 640.0)
        .resizable(false)
        .maximizable(false)
        .center()
        .focused(true)
        .build();
}

#[tauri::command]
pub async fn onboarding_open<R: Runtime>(app: AppHandle<R>) {
    show(&app);
}

/// Done or skipped: never shown at launch again, and the window closes.
#[tauri::command]
pub fn onboarding_finish<R: Runtime>(app: AppHandle<R>) -> Result<(), String> {
    app.state::<Prefs>().set(&json!({ "onboarded": true }))?;
    if let Some(window) = app.get_webview_window(LABEL) {
        let _ = window.close();
    }
    Ok(())
}

/// Whether Claude Code is on this PC: its command, or the folder it keeps.
#[tauri::command]
pub fn onboarding_claude_present() -> bool {
    crate::sessions::background::executable().is_some()
        || crate::hooks::installer::home_dir().is_some_and(|home| home.join(".claude").is_dir())
}

/// Whether an agent the island puts nothing into is on this PC.
#[derive(Clone, Debug, PartialEq, serde::Serialize)]
pub struct AgentPresence {
    agent: &'static str,
    present: bool,
}

/// The agents read without hooks (Codex, Cline, Goose, Aider), which
/// `sessions_agent_hooks_status` leaves out: found or not is all there is to
/// say about them (#614). Codex by its command, since
/// `sessions_codex_status` goes by the folder its first run makes.
#[tauri::command(async)]
pub fn onboarding_hookless_agents() -> Vec<AgentPresence> {
    let Some(home) = crate::hooks::installer::home_dir() else {
        return Vec::new();
    };
    hookless(|provider| match provider {
        Provider::Codex => crate::agent_usage::agent_executable("codex").is_some(),
        _ => installer::is_present(provider, &home),
    })
}

/// The agents here that keeping hooks in step leaves without them, as the
/// person asked: "Connecting…" would never end for these.
#[tauri::command(async)]
pub fn onboarding_left_alone_agents<R: Runtime>(app: AppHandle<R>) -> Vec<&'static str> {
    let prefs = app.state::<Prefs>().get();
    crate::sessions::service::agents_left_alone(&crate::prefs::hidden_agents(&prefs))
        .into_iter()
        .map(Provider::key)
        .collect()
}

/// Connects the agents found now, as the service does every so often: one
/// installed while the step is open shouldn't wait for its next round. The
/// switches and the Hooks page's Remove hold here too.
#[tauri::command(async)]
pub fn onboarding_connect_agents<R: Runtime>(app: AppHandle<R>) {
    let prefs = app.state::<Prefs>().get();
    crate::sessions::service::sync_agent_hooks(&crate::prefs::hidden_agents(&prefs));
}

/// Where the desktop keeps the bar with the tray, which the last step draws on Linux (#541).
#[tauri::command]
pub fn onboarding_panel_edge<R: Runtime>(window: WebviewWindow<R>) -> &'static str {
    if crate::sessions_panel::bar_at_bottom(&window) {
        "bottom"
    } else {
        "top"
    }
}

fn hookless(present: impl Fn(Provider) -> bool) -> Vec<AgentPresence> {
    [Provider::Codex]
        .into_iter()
        .chain(Provider::HOOK_AGENTS)
        .filter(|p| !p.installs_hooks())
        .map(|p| AgentPresence {
            agent: p.key(),
            present: present(p),
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn opens_only_on_a_clean_install() {
        assert!(due(false, false));
        assert!(!due(true, false));
        assert!(
            !due(false, true),
            "an update keeps the person's settings and skips the tour"
        );
        assert!(!due(true, true));
    }

    #[test]
    fn every_agent_is_answered_for_with_or_without_hooks() {
        let answers = hookless(|p| p == Provider::Goose);
        let present: Vec<_> = answers
            .iter()
            .filter(|a| a.present)
            .map(|a| a.agent)
            .collect();
        assert_eq!(present, ["goose"]);
        assert_eq!(answers[0].agent, "codex");
        // Between this and sessions_agent_hooks_status, none is left out or said twice.
        for provider in Provider::HOOK_AGENTS {
            let here = answers.iter().filter(|a| a.agent == provider.key()).count();
            assert_eq!(
                here + usize::from(provider.installs_hooks()),
                1,
                "{}",
                provider.key()
            );
        }
    }
}
