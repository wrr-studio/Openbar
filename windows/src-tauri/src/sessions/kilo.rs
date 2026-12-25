// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Kilo Code (#315): its CLI (`kilo`), its VS Code and JetBrains extensions
//! and its own app, Kilo Desktop (#640), which run that same CLI as their
//! engine (`kilo serve`), as the Mac's AgentKilo.swift. Kilo is a fork of OpenCode and loads every plugin
//! file in the `plugins` folder of its config: `$XDG_CONFIG_HOME/kilo`, else
//! `.config/kilo` in the home folder, on Windows too. The island writes its
//! own file there, as it does for OpenCode, or, where Kilo would first have
//! to install a package for that folder, names it in Kilo's settings
//! (`kilo_config`).
//!
//! The plugin (kilo-plugin.js) tells the island what each session does,
//! answers Kilo's permission requests, questions and its question after a
//! plan from the island, whichever of the island and Kilo's own dialog
//! answers first, and hands replies to the session. Kilo reads its plugins
//! when its engine starts, so a `kilo` or an editor already running picks it
//! up once restarted.

use std::path::{Path, PathBuf};

use super::hook_agents::installer::{State, own_name, own_state, remove_own, write_own};
use super::hook_message::Decision;
use super::kilo_config;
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
/// build has its own: in the folder Kilo loads by itself, unless it is the
/// one Kilo's settings name (#640).
pub fn plugin(folder: &Path, app: &str) -> PathBuf {
    let (loaded, named) = (loaded(folder, app), named(folder, app));
    if named.exists() && !loaded.exists() {
        named
    } else {
        loaded
    }
}

/// Where Kilo finds it by itself, once it has its package (`kilo_config`).
fn loaded(folder: &Path, app: &str) -> PathBuf {
    folder.join("plugins").join(format!("{}.js", own_name(app)))
}

/// Where Kilo finds it only by its settings.
fn named(folder: &Path, app: &str) -> PathBuf {
    folder.join("openbar").join(format!("{}.js", own_name(app)))
}

/// What the settings call it, from the folder they're in.
fn entry(app: &str) -> String {
    format!("./openbar/{}.js", own_name(app))
}

/// Whether Kilo has its plugins' package here, or installs it anyway for a
/// plugin of the person's own: then its `plugins` folder costs no wait.
fn has_package(folder: &Path, app: &str) -> bool {
    folder.join("node_modules/@kilocode/plugin").exists()
        || ["plugin", "plugins"].iter().any(|name| {
            std::fs::read_dir(folder.join(name))
                .into_iter()
                .flatten()
                .flatten()
                .any(|file| {
                    let name = file.file_name().to_string_lossy().into_owned();
                    (name.ends_with(".js") || name.ends_with(".ts")) && !is_own(&file.path(), app)
                })
        })
}

/// A plugin of the island's, this build's or another one's.
fn is_own(path: &Path, app: &str) -> bool {
    text(path).is_some_and(|code| code.contains(claude::marker_name(app)))
}

/// The settings file whose `plugin` list counts, or the one to start a list
/// in; None when one of them can't be read.
fn settings(folder: &Path) -> Option<PathBuf> {
    let mut found: Vec<(&str, bool)> = Vec::new();
    for name in kilo_config::FILES {
        if let Some(data) = claude::contents(&folder.join(name)).ok()? {
            let settings = kilo_config::parse(std::str::from_utf8(&data).ok()?)?;
            found.push((name, settings.get("plugin").is_some()));
        }
    }
    // With no list yet, the file Kilo itself would write to.
    let name = found
        .iter()
        .rev()
        .find(|(_, lists)| *lists)
        .or_else(|| {
            found
                .iter()
                .find(|(name, _)| *name == kilo_config::NEW_FILE)
        })
        .or(found.iter().find(|(name, _)| *name == "kilo.json"))
        .or(found.last())
        .map_or(kilo_config::NEW_FILE, |(name, _)| name);
    Some(folder.join(name))
}

fn text(path: &Path) -> Option<String> {
    String::from_utf8(claude::contents(path).ok()??).ok()
}

/// Whether Kilo's settings name the island's plugin where it counts.
fn is_named(folder: &Path, app: &str) -> bool {
    settings(folder)
        .and_then(|path| text(&path))
        .and_then(|text| kilo_config::plugins(&kilo_config::parse(&text)?))
        .is_some_and(|all| all.contains(&entry(app)))
}

pub fn state(folder: &Path, endpoint: &str, app: &str) -> State {
    let named = named(folder, app);
    if loaded(folder, app).exists() {
        return own_state(&loaded(folder, app), &source(endpoint, app));
    }
    if unreadable(folder, app) {
        return State::Unreadable;
    }
    if !named.exists() {
        return State::Missing;
    }
    match own_state(&named, &source(endpoint, app)) {
        // The person took it out of their settings.
        State::Installed | State::Outdated if !is_named(folder, app) => State::Missing,
        state => state,
    }
}

/// Puts the plugin where Kilo loads it without a wait: named in its settings
/// while Kilo has no package for its `plugins` folder, else in that folder,
/// as also when their `plugin` is no list. A folder the person named
/// (`KILO_CONFIG_DIR`) has the same wait either way.
pub fn install(folder: &Path, endpoint: &str, app: &str, by_hand: bool) -> Result<(), String> {
    let data = source(endpoint, app);
    if !by_hand && unreadable(folder, app) {
        return Err(broken(folder));
    }
    if !by_hand && !has_package(folder, app) && name_it(folder, &data, app) {
        return drop_old(&loaded(folder, app), app);
    }
    write_own(&loaded(folder, app), &data, app)?;
    unname(folder, app)?;
    drop_old(&named(folder, app), app)
}

/// Whether the settings the plugin's place depends on can't be read, as while
/// the person edits them. Then it waits: moved, it would leave an entry
/// without its file, and put in `plugins`, it would bring Kilo's package.
fn unreadable(folder: &Path, app: &str) -> bool {
    settings(folder).is_none()
        && (named(folder, app).exists()
            || !loaded(folder, app).exists() && !has_package(folder, app))
}

fn broken(folder: &Path) -> String {
    format!("Kilo's settings in {} can't be read", folder.display())
}

/// The plugin moved: nothing of it stays in the place it left.
fn drop_old(path: &Path, app: &str) -> Result<(), String> {
    if !path.exists() {
        return Ok(());
    }
    remove_own(path, app)?;
    if !path.exists() {
        crate::hooks::page::restore_original(path)?;
        crate::hooks::page::drop_own_copies(path);
    }
    Ok(())
}

fn name_it(folder: &Path, data: &[u8], app: &str) -> bool {
    let Some(settings) = settings(folder) else {
        return false;
    };
    let entry = entry(app);
    if kilo_config::adding(&text(&settings).unwrap_or_default(), &entry).is_none()
        || write_own(&named(folder, app), data, app).is_err()
    {
        return false;
    }
    let written = claude::update_text(&settings, |text| {
        kilo_config::adding(text.unwrap_or_default(), &entry)
    });
    written.is_ok() && is_named(folder, app)
}

fn unname(folder: &Path, app: &str) -> Result<(), String> {
    let entry = entry(app);
    for name in kilo_config::FILES {
        let path = folder.join(name);
        // A list the person had, even an empty one, stays.
        let real = std::fs::canonicalize(&path).unwrap_or_else(|_| path.clone());
        let had_list = text(&claude::original_copy(&real))
            .and_then(|before| kilo_config::parse(&before))
            .is_some_and(|before| before.get("plugin").is_some());
        let without = |text: &str| kilo_config::removing(text, &entry, had_list);
        if text(&path).and_then(|text| without(&text)).is_none() {
            continue;
        }
        claude::update_text(&path, |text| without(text?)).map_err(|e| e.to_string())?;
        // A file made for the entry alone goes with it, once no other build's is in it.
        let others = text(&path)
            .and_then(|text| kilo_config::plugins(&kilo_config::parse(&text)?))
            .is_some_and(|all| all.iter().any(|p| p.starts_with("./openbar/openbar-")));
        if !others {
            crate::hooks::page::restore_original(&path)?;
        }
    }
    Ok(())
}

pub fn remove(folder: &Path, app: &str) -> Result<(), String> {
    if named(folder, app).exists() && settings(folder).is_none() {
        return Err(broken(folder));
    }
    unname(folder, app)?;
    remove_own(&named(folder, app), app)?;
    remove_own(&loaded(folder, app), app)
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
/// runs in a folder the app makes for it, `Kilo Desktop/chats/session-Ab12Cd`,
/// or in its engine's, `kilo.core/agent/runtime` (#640).
pub const DESKTOP_TASK: &str = "Kilo task";

/// What a Kilo session's folder is called, as the Mac's AgentKilo.project.
pub fn project(cwd: &str) -> String {
    let parts: Vec<&str> = cwd.split(['/', '\\']).filter(|p| !p.is_empty()).collect();
    match parts.as_slice() {
        [.., "kilo.core", "agent", "runtime"] => DESKTOP_TASK.to_owned(),
        [.., data, "chats", chat]
            if data.starts_with(DESKTOP_NAME) && chat.starts_with("session-") =>
        {
            DESKTOP_TASK.to_owned()
        }
        _ => super::models::project_name(cwd),
    }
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
            "/home/a/.config/Kilo Desktop/chats/session-bymbyF",
            "C:\\Users\\a\\AppData\\Roaming\\Kilo Desktop Preview\\chats\\session-x1Y2z3",
        ] {
            assert_eq!(project(own), DESKTOP_TASK);
        }
        assert_eq!(project("/home/a/code/runtime"), "runtime");
        assert_eq!(project("/home/a/chats/session-one"), "session-one");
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
