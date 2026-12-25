// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Kilo Code (#315): its CLI (`kilo`), its VS Code and JetBrains extensions
//! and its own app, Kilo Desktop (#640), which run that same CLI as their
//! engine (`kilo serve`), as the Mac's AgentKilo.swift. Kilo is a fork of OpenCode and loads every plugin
//! file in the `plugins` folder of its config: `$XDG_CONFIG_HOME/kilo`, else
//! `.config/kilo` in the home folder, on Windows too. The island writes its
//! own file there, as it does for OpenCode.
//!
//! The plugin (kilo-plugin.js) tells the island what each session does,
//! answers Kilo's permission requests, questions and its question after a
//! plan from the island, whichever of the island and Kilo's own dialog
//! answers first, and hands replies to the session. Kilo reads its plugins
//! when its engine starts, so a `kilo` or an editor already running picks it
//! up once restarted.

use std::path::{Path, PathBuf};

use super::hook_agents::installer::own_name;
use super::hook_message::Decision;
use super::models::Question;
use crate::hooks::installer as claude;

const PLUGIN: &str = include_str!("kilo-plugin.js");

/// What Kilo's engine says it runs for (`KILO_CLIENT`) in its VS Code and
/// JetBrains extensions; its terminal says `cli`.
pub const EDITOR_CLIENTS: [&str; 2] = ["vscode", "jetbrains"];

/// What the plugin says of Kilo Desktop's engine, which sets no
/// `KILO_CLIENT` and names the app in `KILO_APP_NAME` (#640).
pub const DESKTOP_CLIENT: &str = "desktop";

/// What the rows of its sessions say they run in.
pub const DESKTOP_NAME: &str = "Kilo Desktop";

/// Kilo's config folder, which `kilo` and the extensions' engine both read.
/// So does Kilo Desktop's, beside a `KILO_CONFIG_DIR` of the app's own.
pub fn folder(home: &Path) -> PathBuf {
    folder_with(home, |name| std::env::var_os(name))
}

pub fn folder_with(home: &Path, env: impl Fn(&str) -> Option<std::ffi::OsString>) -> PathBuf {
    env("XDG_CONFIG_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".config"))
        .join("kilo")
}

/// The island's plugin in a Kilo config folder, named after the app so each
/// build has its own.
pub fn plugin(folder: &Path, app: &str) -> PathBuf {
    folder.join("plugins").join(format!("{}.js", own_name(app)))
}

/// The plugin, with the endpoint written in.
pub fn source(endpoint: &str, app: &str) -> Vec<u8> {
    let literal = serde_json::to_string(endpoint).unwrap_or_else(|_| "\"\"".into());
    PLUGIN
        .replace("\"__OPENBAR_SOCKET__\"", &literal)
        .replace("__OPENBAR_MARKER__", &claude::marker(app))
        .into_bytes()
}

/// Whether a `kilo` found is Kilo Code's: other tools take that name too
/// (antirez's little editor is one). Its install script's, npm's
/// (`@kilocode/cli`) and Homebrew's (`Kilo-Org/tap/kilo`) say so by where
/// the command really lives; npm's `kilo.cmd` on Windows sits beside the
/// package it runs.
pub fn is_kilo(command: &Path) -> bool {
    let real = std::fs::canonicalize(command).unwrap_or_else(|_| command.to_path_buf());
    let named = [command, real.as_path()].iter().any(|path| {
        let text = path.to_string_lossy().replace('\\', "/");
        text.contains("/.kilo/bin/")
            || text.contains("/@kilocode/")
            || text.contains("/Cellar/kilo/")
    });
    named
        || command.parent().is_some_and(|bin| {
            bin.join("node_modules")
                .join("@kilocode")
                .join("cli")
                .is_dir()
        })
}

/// Where Kilo Desktop is put: its per-user install on Windows, its .deb's and
/// .rpm's folder on Linux.
pub fn apps(home: &Path) -> Vec<PathBuf> {
    if cfg!(windows) {
        let local = std::env::var_os("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join("AppData").join("Local"));
        vec![local.join("KiloDesktop").join("kilo-desktop.exe")]
    } else {
        vec![PathBuf::from("/usr/lib/kilo-desktop/kilo-desktop")]
    }
}

/// What a session started in Kilo Desktop without a workspace is called: it
/// runs in a folder of the app's own, `kilo.core/agent/runtime` in its data (#640).
pub const DESKTOP_TASK: &str = "Kilo task";

/// What a Kilo session's folder is called, as the Mac's AgentKilo.project.
pub fn project(cwd: &str) -> String {
    let parts: Vec<&str> = cwd.split(['/', '\\']).filter(|p| !p.is_empty()).collect();
    if parts.ends_with(&["kilo.core", "agent", "runtime"]) {
        return DESKTOP_TASK.to_owned();
    }
    super::models::project_name(cwd)
}

/// Whether a session's engine outlives it: an editor's and Kilo Desktop's
/// run for every session there, until the editor or the app quits.
pub fn outlived(client: Option<&str>) -> bool {
    in_editor(client) || client == Some(DESKTOP_CLIENT)
}

/// What a session's row says it runs in: the editor, or Kilo Desktop (#640).
pub fn shown_in(client: Option<&str>, host_name: Option<&str>) -> Option<String> {
    if client == Some(DESKTOP_CLIENT) {
        return Some(DESKTOP_NAME.to_owned());
    }
    in_editor(client).then(|| super::cline::editor_name(host_name))
}

/// Whether a session is one of an editor's.
pub fn in_editor(client: Option<&str>) -> bool {
    client.is_some_and(|c| EDITOR_CLIENTS.contains(&c))
}

/// What the plugin hands Kilo for the person's decision: once, always or
/// reject for a permission, as OpenCode's (the plugin turns a plan's into
/// Kilo's "Continue here" or "Keep refining"); the picked labels by each
/// question's text for a question, or reject to dismiss it.
pub fn reply(decision: &Decision, questions: &[Question]) -> Option<Vec<u8>> {
    super::mimo::reply(decision, questions)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    fn q(text: &str) -> Question {
        Question {
            question: text.into(),
            ..Default::default()
        }
    }

    #[test]
    fn a_session_without_a_workspace_is_a_kilo_task() {
        for own in [
            "/home/a/.config/Kilo Desktop/plugins/kilo.core/agent/runtime",
            "C:\\Users\\a\\AppData\\Roaming\\Kilo Desktop\\plugins\\kilo.core\\agent\\runtime",
        ] {
            assert_eq!(project(own), DESKTOP_TASK);
        }
        assert_eq!(project("/home/a/code/runtime"), "runtime");
        assert_eq!(project("/home/a/code/rocket"), "rocket");
    }

    #[test]
    fn kilo_reads_its_config_where_kilo_does() {
        let home = Path::new("/home/someone");
        let none = |_: &str| None;
        assert_eq!(folder_with(home, none), home.join(".config").join("kilo"));
        let xdg = |name: &str| (name == "XDG_CONFIG_HOME").then(|| "/x/cfg".into());
        assert_eq!(folder_with(home, xdg), PathBuf::from("/x/cfg").join("kilo"));
        let empty = |name: &str| (name == "XDG_CONFIG_HOME").then(|| "".into());
        assert_eq!(folder_with(home, empty), home.join(".config").join("kilo"));
        assert_eq!(
            plugin(&home.join(".config").join("kilo"), "app"),
            home.join(".config")
                .join("kilo")
                .join("plugins")
                .join(format!("{}.js", own_name("app")))
        );
    }

    #[test]
    fn the_plugin_carries_the_endpoint_and_kilos_name() {
        let file = String::from_utf8(source(r"\\.\pipe\openbar-x", "app")).unwrap();
        assert!(file.contains(r#"const SOCKET = "\\\\.\\pipe\\openbar-x";"#));
        assert!(file.contains(&claude::marker("app")));
        assert!(!file.contains("__OPENBAR"));
        assert!(file.contains(r#"openbar: "kilo""#) && !file.contains(r#"openbar: "opencode""#));
        assert!(
            file.contains("\"question.asked\"") && file.contains("/question/{requestID}/reply")
        );
        // The island's answer is a person's: Kilo takes it for what only a person may approve.
        assert!(
            file.contains("/permission/{requestID}/reply") && file.contains("interactive: true")
        );
        assert!(
            file.contains(r#""plan.followup.question""#) && file.contains(r#""Continue here""#)
        );
        assert!(!file.contains("console."));
        // Kilo Desktop's engine says so by the app's name, as the plugin tells the island (#640).
        assert!(
            file.contains(r#"KILO_APP_NAME === "kilo-desktop" ? "desktop""#)
                && DESKTOP_CLIENT == "desktop"
        );
    }

    #[test]
    fn kilo_is_known_by_where_it_lives() {
        assert!(is_kilo(Path::new("/home/someone/.kilo/bin/kilo")));
        assert!(is_kilo(Path::new(r"C:\Users\someone\.kilo\bin\kilo.exe")));
        assert!(is_kilo(Path::new(
            "/home/linuxbrew/.linuxbrew/Cellar/kilo/7.8.40/bin/kilo"
        )));
        assert!(is_kilo(Path::new(
            "/usr/lib/node_modules/@kilocode/cli/bin/kilo"
        )));
        assert!(is_kilo(Path::new(
            r"C:\Users\someone\AppData\Roaming\npm\node_modules\@kilocode\cli\bin\kilo"
        )));
        assert!(!is_kilo(Path::new("/opt/editors/bin/kilo")));
        // npm's shim on Windows, beside the package it runs.
        let npm = std::env::temp_dir().join(format!("ob-kilo-npm-{}", std::process::id()));
        std::fs::create_dir_all(npm.join("node_modules").join("@kilocode").join("cli")).unwrap();
        assert!(is_kilo(&npm.join("kilo.cmd")));
        let _ = std::fs::remove_dir_all(&npm);
    }

    #[test]
    fn the_editors_engine_says_where_its_sessions_are() {
        assert!(in_editor(Some("vscode")) && in_editor(Some("jetbrains")));
        assert!(!in_editor(Some("cli")) && !in_editor(None));
        // Kilo Desktop is an app of its own, whose engine outlives its sessions too (#640).
        assert!(!in_editor(Some(DESKTOP_CLIENT)) && outlived(Some(DESKTOP_CLIENT)));
        assert_eq!(
            shown_in(Some(DESKTOP_CLIENT), None).as_deref(),
            Some("Kilo Desktop")
        );
        assert_eq!(
            shown_in(Some("vscode"), Some("Cursor")).as_deref(),
            Some("Cursor")
        );
        assert!(shown_in(Some("cli"), Some("Kitty")).is_none() && shown_in(None, None).is_none());
        assert!(outlived(Some("vscode")) && !outlived(Some("cli")) && !outlived(None));
    }

    #[test]
    fn a_permission_a_plan_and_a_question_get_their_answers() {
        let text = |v: Option<Vec<u8>>| v.map(|b| String::from_utf8(b).unwrap());
        assert_eq!(
            text(reply(&Decision::Allow, &[])).as_deref(),
            Some(r#"{"reply":"once"}"#)
        );
        assert_eq!(
            text(reply(&Decision::AllowAlways, &[])).as_deref(),
            Some(r#"{"reply":"always"}"#)
        );
        assert_eq!(
            text(reply(&Decision::Deny, &[])).as_deref(),
            Some(r#"{"reply":"reject"}"#)
        );
        let asked = [q("Which color?"), q("Which size?")];
        let picked = BTreeMap::from([
            ("Which color?".to_string(), vec!["Blue".to_string()]),
            ("Which size?".to_string(), vec!["Large".to_string()]),
        ]);
        assert_eq!(
            text(reply(&Decision::Answer(picked), &asked)).as_deref(),
            Some(r#"{"answers":{"Which color?":["Blue"],"Which size?":["Large"]}}"#)
        );
        let half = BTreeMap::from([("Which color?".to_string(), vec!["Blue".to_string()])]);
        assert_eq!(reply(&Decision::Answer(half), &asked), None);
        assert_eq!(reply(&Decision::Allow, &asked), None);
    }
}
