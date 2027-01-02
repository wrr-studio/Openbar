// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

//! Sessions the person muted or hid (#310): one session by its id, or every
//! session of a folder, a rule that matches the project and not only the
//! exact folder. A muted session stays listed but makes no sound, opens no
//! island and adds nothing to the waiting count; a hidden one is not listed
//! at all, and the island never holds a permission for it.

use std::collections::HashMap;
use std::sync::Mutex;

use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::models::Session;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Mode {
    Mute,
    Hide,
}

/// How a listed session is quieted, and why.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Quiet {
    pub mode: Mode,
    /// A folder rule does it, not the person's choice for this one session.
    pub by_folder: bool,
}

/// A folder in Settings: a path on this PC or, with `remote`, on that host.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Rule {
    pub path: String,
    pub remote: Option<String>,
    pub mode: Mode,
}

/// The folders as the prefs keep them under `/sessions/quietFolders`.
pub fn rules_from_prefs(value: &Value) -> Vec<Rule> {
    let Some(list) = value
        .pointer("/sessions/quietFolders")
        .and_then(Value::as_array)
    else {
        return Vec::new();
    };
    list.iter()
        .filter_map(|entry| {
            let path = entry.get("path")?.as_str()?.trim();
            if path.is_empty() {
                return None;
            }
            let remote = entry
                .get("remote")
                .and_then(Value::as_str)
                .filter(|r| !r.is_empty())
                .map(str::to_owned);
            let mode = match entry.get("mode").and_then(Value::as_str) {
                Some("hide") => Mode::Hide,
                _ => Mode::Mute,
            };
            Some(Rule {
                path: normalize(path, remote.is_some()),
                remote,
                mode,
            })
        })
        .collect()
}

/// Folders agents keep worktrees in, inside the repository they belong to
/// (the same ones the grouping reads; docs/session-worktrees.md).
const MARKERS: [&str; 3] = [
    "/.claude/worktrees/",
    "/.openbar/worktrees/",
    "/.gemini/worktrees/",
];

/// A path as rules compare it: forward slashes, no trailing one, symlinks
/// resolved for a folder on this PC, and case ignored where the system does.
pub fn normalize(path: &str, remote: bool) -> String {
    let mut text = path.trim().replace('\\', "/");
    if !remote && !cfg!(windows) {
        text = resolved(&text);
    }
    if !remote && cfg!(windows) {
        text = text.to_lowercase();
    }
    while text.len() > 1 && text.ends_with('/') {
        text.pop();
    }
    text
}

/// The folder with symlinks followed; the folder itself when it is gone.
fn resolved(path: &str) -> String {
    static CACHE: Mutex<Option<HashMap<String, String>>> = Mutex::new(None);
    let mut cache = CACHE.lock().unwrap();
    let cache = cache.get_or_insert_with(HashMap::new);
    if let Some(known) = cache.get(path) {
        return known.clone();
    }
    let real = std::fs::canonicalize(path)
        .ok()
        .and_then(|p| p.to_str().map(str::to_owned))
        .unwrap_or_else(|| path.to_owned());
    if cache.len() > 512 {
        cache.clear();
    }
    cache.insert(path.to_owned(), real.clone());
    real
}

/// The project a session's folder belongs to: a worktree an agent made
/// counts as its repository.
pub fn project_of(cwd: &str, remote: bool) -> String {
    let flat = cwd.trim().replace('\\', "/");
    let lower = flat.to_lowercase();
    for marker in MARKERS {
        if let Some(at) = lower.find(marker) {
            return normalize(&flat[..at], remote);
        }
    }
    normalize(&flat, remote)
}

fn contains(rule: &str, project: &str) -> bool {
    project == rule || (rule == "/" && project.starts_with('/')) || {
        project.len() > rule.len()
            && project.starts_with(rule)
            && project.as_bytes()[rule.len()] == b'/'
    }
}

/// The strongest rule that covers a session: hide over mute.
pub fn folder_mode(rules: &[Rule], cwd: &str, remote: Option<&str>) -> Option<Mode> {
    if cwd.is_empty() {
        return None;
    }
    let project = project_of(cwd, remote.is_some());
    let mut found = None;
    for rule in rules {
        if rule.remote.as_deref() == remote && contains(&rule.path, &project) {
            if rule.mode == Mode::Hide {
                return Some(Mode::Hide);
            }
            found = Some(Mode::Mute);
        }
    }
    found
}

static RULES: Mutex<Vec<Rule>> = Mutex::new(Vec::new());

/// Prefs changed: sessions from now on follow the new folders.
pub fn set_rules(rules: Vec<Rule>) -> bool {
    let mut current = RULES.lock().unwrap();
    let changed = *current != rules;
    *current = rules;
    changed
}

pub fn rules() -> Vec<Rule> {
    RULES.lock().unwrap().clone()
}

/// What the person chose for single sessions, by id. It outlives the
/// session's process, so a resumed one (same id) stays as it was, and ends
/// with the app.
#[derive(Default)]
pub struct Marks {
    modes: HashMap<String, Mode>,
    order: Vec<String>,
}

impl Marks {
    const KEPT: usize = 500;

    pub fn set(&mut self, id: &str, mode: Option<Mode>) {
        self.order.retain(|known| known != id);
        match mode {
            Some(mode) => {
                self.modes.insert(id.to_owned(), mode);
                self.order.push(id.to_owned());
                if self.order.len() > Self::KEPT {
                    let old = self.order.remove(0);
                    self.modes.remove(&old);
                }
            }
            None => {
                self.modes.remove(id);
            }
        }
    }

    pub fn get(&self, id: &str) -> Option<Mode> {
        self.modes.get(id).copied()
    }
}

/// Whether the island may leave this agent's permission to its own prompt,
/// which is what Hide needs. Codex's server and the agents that take their
/// answers only from the island hold the request, so for them Hide is a mute
/// that still lists the ask.
fn can_hand_back(session: &Session) -> bool {
    !session.codex_server() && !session.served && session.editor.is_none()
}

/// How a session is quieted: its own choice first, then its folders.
pub fn quiet_of(session: &Session, marks: &Marks, rules: &[Rule]) -> Option<Quiet> {
    let own = marks.get(&session.id);
    let named = folder_mode(rules, &session.cwd, session.remote.as_deref());
    // One in WSL on a Windows drive is in the same project as from Windows (#657).
    let shared = session
        .windows_folder
        .as_deref()
        .and_then(|folder| folder_mode(rules, folder, None));
    let folder = match (named, shared) {
        (Some(Mode::Hide), _) | (_, Some(Mode::Hide)) => Some(Mode::Hide),
        (named, shared) => named.or(shared),
    };
    let (mode, by_folder) = match (own, folder) {
        (Some(Mode::Hide), _) => (Mode::Hide, false),
        (_, Some(Mode::Hide)) => (Mode::Hide, true),
        (Some(Mode::Mute), _) => (Mode::Mute, false),
        (None, Some(Mode::Mute)) => (Mode::Mute, true),
        (None, None) => return None,
    };
    let mode = if mode == Mode::Hide && !can_hand_back(session) {
        Mode::Mute
    } else {
        mode
    };
    Some(Quiet { mode, by_folder })
}

/// Marks each listed session that is muted or hidden.
pub fn decorate(sessions: &mut [Session], marks: &Marks, rules: &[Rule]) {
    for session in sessions {
        session.quiet = quiet_of(session, marks, rules);
        // A hidden session's asks went back to its terminal: the island
        // offers no answer it couldn't give, even with it shown.
        if session.quiet.is_some_and(|q| q.mode == Mode::Hide) {
            session.permission = None;
            session.later_asks.clear();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn rule(path: &str, remote: Option<&str>, mode: Mode) -> Rule {
        Rule {
            path: normalize(path, remote.is_some()),
            remote: remote.map(str::to_owned),
            mode,
        }
    }

    #[test]
    fn a_folder_covers_its_subfolders_but_not_a_sibling() {
        let rules = [rule("/work/app", None, Mode::Mute)];
        assert_eq!(
            folder_mode(&rules, "/work/app", None),
            Some(Mode::Mute),
            "the folder itself"
        );
        assert_eq!(
            folder_mode(&rules, "/work/app/packages/ui", None),
            Some(Mode::Mute),
            "a subfolder"
        );
        assert_eq!(folder_mode(&rules, "/work/app-two", None), None, "sibling");
        assert_eq!(folder_mode(&rules, "/work", None), None, "the parent");
        assert_eq!(folder_mode(&rules, "/work/other", None), None);
    }

    #[test]
    fn a_worktree_counts_as_its_repository() {
        let rules = [rule("/work/app", None, Mode::Hide)];
        for cwd in [
            "/work/app/.claude/worktrees/fix-login",
            "/work/app/.openbar/worktrees/fix-login/src",
            "/work/app/.gemini/worktrees/x",
        ] {
            assert_eq!(folder_mode(&rules, cwd, None), Some(Mode::Hide), "{cwd}");
        }
        assert_eq!(
            folder_mode(&rules, "/work/other/.claude/worktrees/a", None),
            None
        );
        // A rule on the worktree's own folder is its repository's too.
        let inner = [rule("/work/app/.claude/worktrees/a", None, Mode::Mute)];
        assert_eq!(
            folder_mode(&inner, "/work/app/.claude/worktrees/a", None),
            None
        );
        assert_eq!(
            project_of("/work/app/.claude/worktrees/a/src", false),
            "/work/app"
        );
    }

    #[test]
    fn a_remote_folder_is_matched_by_host_and_path() {
        let rules = [rule("/home/me/work", Some("devbox"), Mode::Mute)];
        assert_eq!(
            folder_mode(&rules, "/home/me/work/api", Some("devbox")),
            Some(Mode::Mute)
        );
        assert_eq!(
            folder_mode(&rules, "/home/me/work/api", None),
            None,
            "the same path on this PC"
        );
        assert_eq!(
            folder_mode(&rules, "/home/me/work/api", Some("other")),
            None,
            "another host"
        );
        let local = [rule("/home/me/work", None, Mode::Mute)];
        assert_eq!(
            folder_mode(&local, "/home/me/work/api", Some("devbox")),
            None,
            "a local rule leaves a host alone"
        );
    }

    #[test]
    fn hide_wins_over_mute() {
        let rules = [
            rule("/work", None, Mode::Mute),
            rule("/work/secret", None, Mode::Hide),
        ];
        assert_eq!(
            folder_mode(&rules, "/work/secret/a", None),
            Some(Mode::Hide)
        );
        assert_eq!(folder_mode(&rules, "/work/a", None), Some(Mode::Mute));
    }

    #[test]
    fn windows_paths_and_trailing_slashes() {
        assert_eq!(project_of("C:\\Code\\App\\", true), "C:/Code/App");
        assert_eq!(
            project_of("C:\\Code\\App\\.claude\\worktrees\\x\\src", true),
            "C:/Code/App"
        );
        let rules = [rule("C:\\Code\\App", Some("win"), Mode::Mute)];
        assert_eq!(
            folder_mode(&rules, "C:/Code/App/sub", Some("win")),
            Some(Mode::Mute)
        );
    }

    #[cfg(unix)]
    #[test]
    fn a_symlinked_path_is_the_same_folder() {
        let base = std::env::temp_dir().join(format!("openbar-quiet-{}", std::process::id()));
        let real = base.join("real/app");
        std::fs::create_dir_all(&real).unwrap();
        let link = base.join("link");
        std::os::unix::fs::symlink(base.join("real"), &link).unwrap();
        let by_link = link.join("app");
        let rules = [rule(by_link.to_str().unwrap(), None, Mode::Mute)];
        std::fs::create_dir_all(real.join("src")).unwrap();
        assert_eq!(
            folder_mode(&rules, real.join("src").to_str().unwrap(), None),
            Some(Mode::Mute),
            "the rule named the link, the session runs in the real folder"
        );
        let _ = std::fs::remove_dir_all(&base);
    }

    fn waiting(id: &str, cwd: &str) -> Session {
        let mut session = super::super::sample::waiting(1, "/h", 1.0);
        session.id = id.into();
        session.cwd = cwd.into();
        session
    }

    #[test]
    fn a_session_is_quieted_by_its_own_mark_or_its_folder() {
        let mut marks = Marks::default();
        marks.set("own", Some(Mode::Mute));
        marks.set("gone", Some(Mode::Hide));
        let rules = [rule("/work/app", None, Mode::Mute)];
        let mut list = vec![
            waiting("own", "/elsewhere"),
            waiting("folder", "/work/app/.claude/worktrees/x"),
            waiting("none", "/elsewhere"),
            waiting("gone", "/elsewhere"),
        ];
        decorate(&mut list, &marks, &rules);
        assert_eq!(
            list[0].quiet,
            Some(Quiet {
                mode: Mode::Mute,
                by_folder: false
            })
        );
        assert_eq!(
            list[1].quiet,
            Some(Quiet {
                mode: Mode::Mute,
                by_folder: true
            })
        );
        assert_eq!(list[2].quiet, None);
        assert_eq!(
            list[3].quiet,
            Some(Quiet {
                mode: Mode::Hide,
                by_folder: false
            })
        );
        // Taking the rule away lets the session be heard again.
        decorate(&mut list, &marks, &[]);
        assert_eq!(list[1].quiet, None);
    }

    #[test]
    fn a_hidden_session_offers_no_ask_the_island_cannot_answer() {
        let mut marks = Marks::default();
        marks.set("hidden", Some(Mode::Hide));
        marks.set("muted", Some(Mode::Mute));
        let mut list = vec![waiting("hidden", "/x"), waiting("muted", "/x")];
        assert!(list.iter().all(|s| s.permission.is_some()));
        decorate(&mut list, &marks, &[]);
        assert!(list[0].permission.is_none() && list[0].later_asks.is_empty());
        assert!(
            list[0].phase.is_waiting(),
            "it still waits, in its terminal"
        );
        assert!(
            list[1].permission.is_some(),
            "a muted session keeps its ask"
        );
    }

    #[test]
    fn codex_server_sessions_cannot_be_handed_back_so_hide_is_a_mute() {
        let mut codex = waiting("c", "/work/app");
        codex.provider = super::super::models::Provider::Codex;
        let rules = [rule("/work/app", None, Mode::Hide)];
        assert_eq!(
            quiet_of(&codex, &Marks::default(), &rules).map(|q| q.mode),
            Some(Mode::Mute),
            "its ask stays answerable in the list"
        );
        let claude = waiting("a", "/work/app");
        assert_eq!(
            quiet_of(&claude, &Marks::default(), &rules).map(|q| q.mode),
            Some(Mode::Hide)
        );
    }

    #[test]
    fn muted_and_hidden_sessions_leave_the_counts() {
        use super::super::models::SessionCounts;
        let mut marks = Marks::default();
        marks.set("muted", Some(Mode::Mute));
        marks.set("hidden", Some(Mode::Hide));
        let mut list = vec![
            waiting("muted", "/a"),
            waiting("hidden", "/b"),
            waiting("loud", "/c"),
        ];
        decorate(&mut list, &marks, &[]);
        assert_eq!(SessionCounts::of(&list).waiting, 1);
    }

    /// One folder on a Windows drive, seen from WSL too (#657): a rule for
    /// either name holds, and Hide wins.
    #[test]
    fn a_windows_folder_is_quiet_from_wsl_too() {
        let mut session = waiting("s", "/mnt/c/code/app");
        session.remote = Some("wsl::Ubuntu".into());
        let windows = rule(r"C:\code\app", None, Mode::Mute);
        let marks = Marks::default();
        let quiet = |s: &Session, rules: &[Rule]| quiet_of(s, &marks, rules).map(|q| q.mode);
        assert_eq!(quiet(&session, std::slice::from_ref(&windows)), None);
        session.windows_folder = Some(r"C:\code\app".into());
        let muted = quiet(&session, std::slice::from_ref(&windows));
        assert_eq!(muted, Some(Mode::Mute));
        let inside = rule("/mnt/c/code/app", Some("wsl::Ubuntu"), Mode::Hide);
        assert_eq!(quiet(&session, &[windows, inside]), Some(Mode::Hide));
    }

    #[test]
    fn rules_read_from_prefs() {
        let rules = rules_from_prefs(&json!({"sessions": {"quietFolders": [
            {"path": "/work/a", "mode": "hide"},
            {"path": "/home/me/b", "remote": "devbox"},
            {"path": "  "},
            {"mode": "hide"},
        ]}}));
        assert_eq!(rules.len(), 2);
        assert_eq!(rules[0].mode, Mode::Hide);
        assert_eq!(rules[1].mode, Mode::Mute);
        assert_eq!(rules[1].remote.as_deref(), Some("devbox"));
        assert!(rules_from_prefs(&json!({})).is_empty());
    }

    #[test]
    fn marks_outlive_the_process_and_stay_bounded() {
        let mut marks = Marks::default();
        marks.set("a", Some(Mode::Mute));
        assert_eq!(marks.get("a"), Some(Mode::Mute));
        marks.set("a", None);
        assert_eq!(marks.get("a"), None);
        for i in 0..(Marks::KEPT + 3) {
            marks.set(&format!("s{i}"), Some(Mode::Mute));
        }
        assert_eq!(marks.get("s0"), None, "the oldest went");
        assert_eq!(
            marks.get(&format!("s{}", Marks::KEPT + 2)),
            Some(Mode::Mute)
        );
    }
}
