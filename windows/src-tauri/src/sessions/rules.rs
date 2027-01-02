// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

//! Approval rules that hold for every agent (#513): Allow, Ask or Deny for a
//! command, a file edit or a tool, in every project or one folder, for every
//! agent or chosen ones. A request that matches Deny is denied at once with a
//! reason the agent can read; Allow is answered at once with no card; Ask,
//! and anything that matches nothing, shows the card as before. Deny beats
//! Ask, and Ask beats Allow. A chained or redirected command never matches
//! Allow: Allow reads a command as safe commands do (#270), Deny and Ask read
//! every part of it. The rules live in Openbar's settings and change no
//! agent's config. The Mac's ApprovalRules.swift does the same; both run
//! `approval_rule_cases.json`.

use std::sync::Mutex;

use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::models::{Permission, Provider};
use super::risk::{self, Kind, Paths};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Action {
    Allow,
    Ask,
    Deny,
}

/// What a rule looks at.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Target {
    /// A shell command, by its first words.
    Command,
    /// A file change, by path or folder.
    Edit,
    /// A tool, by its name (`WebFetch`, `mcp__github*`).
    Tool,
}

fn yes() -> bool {
    true
}

/// One rule as the settings keep it, under `/sessions/approvalRules` on
/// Windows and Linux and `notchSessionApprovalRules` on the Mac.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Rule {
    #[serde(default)]
    pub id: String,
    pub action: Action,
    pub target: Target,
    /// The command's first words, the path or folder, or the tool's name.
    pub pattern: String,
    /// For a command: only when it names a path outside the project.
    #[serde(default)]
    pub outside: bool,
    /// The folder it holds in; none for every project.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub folder: Option<String>,
    /// The agents it holds for, by `Provider` key; empty for all.
    #[serde(default)]
    pub agents: Vec<String>,
    #[serde(default = "yes")]
    pub on: bool,
}

/// What a rule did to a request.
#[derive(Clone, Debug, PartialEq)]
pub struct Outcome {
    pub action: Action,
    pub rule: Rule,
}

impl Outcome {
    /// What the notice and the session's page call the rule: its pattern.
    pub fn label(&self) -> String {
        self.rule.pattern.clone()
    }

    /// The reason the agent reads when a rule denies it.
    pub fn message(&self) -> String {
        format!(
            "Denied by an Openbar rule ({}). Don't try this again; ask the user if it's needed.",
            self.rule.pattern
        )
    }
}

/// Another name for a path, when it has one.
type Renamed<'a> = dyn Fn(&str) -> Option<String> + 'a;

/// A request as the rules see it.
pub struct Request<'a> {
    pub agent: Provider,
    pub cwd: &'a str,
    pub home: &'a str,
    pub permission: &'a Permission,
    /// What Windows calls a path of a session in a WSL distribution, for one
    /// on a Windows drive (#657): a rule for either name holds.
    pub windows: Option<&'a Renamed<'a>>,
    /// Follow symbolic links when telling whether a path is in the project:
    /// not for a remote host's session, whose files are elsewhere.
    pub local: bool,
}

impl Request<'_> {
    fn on_windows(&self, path: &str) -> Option<String> {
        self.windows.and_then(|named| named(path))
    }
}

/// The rule a request falls under, Deny first, then Ask, then Allow; None
/// when no rule holds, and the card shows as before. Questions and plans are
/// never ruled on: only the person answers them.
pub fn decide(rules: &[Rule], request: &Request) -> Option<Outcome> {
    let p = request.permission;
    if !p.questions.is_empty() || p.tool == super::models::tool_summary::PLAN_TOOL {
        return None;
    }
    let held: Vec<&Rule> = rules
        .iter()
        .filter(|r| r.on && applies(r, request))
        .collect();
    for action in [Action::Deny, Action::Ask, Action::Allow] {
        if let Some(rule) = held
            .iter()
            .find(|r| r.action == action && matches(r, request))
        {
            return Some(Outcome {
                action,
                rule: (*rule).clone(),
            });
        }
    }
    None
}

/// Whether the rule holds for this agent and folder.
fn applies(rule: &Rule, request: &Request) -> bool {
    let key = request.agent.key();
    if !rule.agents.is_empty() && !rule.agents.iter().any(|a| a == key) {
        return false;
    }
    match rule
        .folder
        .as_deref()
        .map(str::trim)
        .filter(|f| !f.is_empty())
    {
        None => true,
        Some(folder) => {
            within(folder, request.cwd, request.home)
                || request
                    .on_windows(request.cwd)
                    .is_some_and(|cwd| within(folder, &cwd, request.home))
        }
    }
}

/// Whether `path` is the folder or inside it, `~` read as home; Windows
/// paths compare without case.
fn within(folder: &str, path: &str, home: &str) -> bool {
    if path.trim().is_empty() {
        return false;
    }
    let paths = Paths::new("/", home, false);
    let mut folder = paths.absolute(folder);
    let mut path = paths.absolute(path);
    if cfg!(windows) || is_windows_path(&folder) {
        folder = folder.to_lowercase();
        path = path.to_lowercase();
    }
    let folder = folder.trim_end_matches('/');
    path == folder || path.starts_with(&format!("{folder}/"))
}

fn is_windows_path(text: &str) -> bool {
    let b = text.as_bytes();
    b.len() >= 2 && b[0].is_ascii_alphabetic() && b[1] == b':'
}

/// The whole text of the request: what the card would show in full.
fn full_text(p: &Permission) -> String {
    p.content
        .as_ref()
        .map(|c| c.full.to_string())
        .unwrap_or_else(|| p.detail.clone())
}

/// Whether the island read the request whole: Allow never answers what
/// nobody could read in full (#224).
fn complete(p: &Permission) -> bool {
    p.content.as_ref().is_none_or(|c| c.complete)
}

fn matches(rule: &Rule, request: &Request) -> bool {
    let p = request.permission;
    let kind = Kind::of(&p.tool);
    match rule.target {
        Target::Command => {
            if kind != Kind::Command {
                return false;
            }
            let Some(pattern) = super::safe_commands::cleaned(&rule.pattern) else {
                return false;
            };
            let text = full_text(p);
            if rule.action == Action::Allow {
                complete(p)
                    && !rule.outside
                    && super::safe_commands::matches(&text, std::slice::from_ref(&pattern))
            } else {
                let root = Paths::new(request.cwd, request.home, request.local);
                command_hits(&text, &pattern, rule.outside.then_some(&root))
            }
        }
        Target::Edit => {
            if !matches!(kind, Kind::Write | Kind::Delete) {
                return false;
            }
            let paths = edit_paths(p);
            if paths.is_empty() {
                return false;
            }
            let root = Paths::new(request.cwd, request.home, false);
            let cwd = request.on_windows(request.cwd);
            let windows_root = Paths::new(cwd.as_deref().unwrap_or("/"), request.home, false);
            let hit = |path: &String| {
                path_hits(&rule.pattern, path, &root)
                    || request
                        .on_windows(&root.absolute(path))
                        .is_some_and(|path| path_hits(&rule.pattern, &path, &windows_root))
            };
            if rule.action == Action::Allow {
                complete(p) && paths.iter().all(hit)
            } else {
                paths.iter().any(hit)
            }
        }
        Target::Tool => {
            let pattern = rule.pattern.trim();
            !pattern.is_empty()
                && (rule.action != Action::Allow || complete(p))
                && risk::glob(pattern, &p.tool, true)
        }
    }
}

/// The files a change touches: its diffs, or the paths its text names.
fn edit_paths(p: &Permission) -> Vec<String> {
    let from_diffs: Vec<String> = p
        .diffs
        .iter()
        .flat_map(|d| std::iter::once(d.path.clone()).chain(d.moved_to.clone()))
        .filter(|path| !path.is_empty())
        .collect();
    if from_diffs.is_empty() {
        risk::paths_in(&full_text(p))
    } else {
        from_diffs
    }
}

/// Whether a path is the rule's file, inside its folder, or matches its
/// glob. A relative pattern is read from the project's folder.
fn path_hits(pattern: &str, path: &str, root: &Paths) -> bool {
    let pattern = pattern.trim();
    if pattern.is_empty() {
        return false;
    }
    let target = root.absolute(path);
    if pattern.contains(['*', '?']) {
        let wanted = if pattern.starts_with(['/', '~']) || is_windows_path(pattern) {
            root.absolute(pattern)
        } else {
            // `*.env` and `**/secrets/*` hold anywhere in the project.
            let base = root.absolute(".");
            format!(
                "{}/{}",
                base.trim_end_matches('/'),
                pattern.replace('\\', "/")
            )
        };
        return risk::glob(&wanted, &target, true)
            || (!pattern.contains(['/', '\\'])
                && risk::glob(pattern, target.rsplit('/').next().unwrap_or(&target), false));
    }
    within(&root.absolute(pattern), &target, &root.home)
}

/// Whether any part of a command starts with the pattern's words: a part is
/// what `;`, `&&`, `|`, a newline, `$( )` or backticks split off, past
/// wrappers like `env` and `nohup`, and a shell's own `-c` script is read
/// the same way. The pattern's flags may come in any order and form (`-rf`
/// holds for `-fr` and `-r -f`). With `outside`, only when the part names a
/// path outside the project.
pub fn command_hits(command: &str, pattern: &str, outside: Option<&Paths>) -> bool {
    let wanted: Vec<&str> = pattern.split(' ').collect();
    hits_in(command, &wanted, outside, 0)
}

const SHELLS: &[&str] = &[
    "sh",
    "bash",
    "zsh",
    "dash",
    "fish",
    "ksh",
    "pwsh",
    "powershell",
    "cmd",
];

fn hits_in(command: &str, wanted: &[&str], outside: Option<&Paths>, depth: usize) -> bool {
    if depth > 4 {
        return false;
    }
    for segment in risk::parse(command) {
        let words = risk::command_words(&segment.words);
        let Some(first) = words.first() else {
            continue;
        };
        let name = risk::command_name(first);
        if SHELLS.contains(&name.as_str())
            && let Some(at) = words.iter().position(|w| {
                let w = w.to_lowercase();
                w == "/c"
                    || w == "-command"
                    || w == "-c"
                    || (w.starts_with('-')
                        && !w.starts_with("--")
                        && w.ends_with('c')
                        && w.len() <= 4)
            })
        {
            let script = words[at + 1..].join(" ");
            if hits_in(&script, wanted, outside, depth + 1) {
                return true;
            }
            continue;
        }
        // `sudo rm -rf /` is `rm -rf /` too, unless the pattern is `sudo`.
        let mut start = 0;
        if name == "sudo" && wanted.first().map(|w| risk::command_name(w)) != Some("sudo".into()) {
            start = 1;
            while start < words.len() && words[start].starts_with('-') {
                start += 1;
            }
        }
        if starts_with(&words[start..], wanted)
            && outside.is_none_or(|root| {
                words[start + 1..]
                    .iter()
                    .filter(|w| !w.starts_with('-'))
                    .any(|w| !root.inside(w))
                    || segment.redirects.iter().any(|r| !root.inside(r))
            })
        {
            return true;
        }
    }
    false
}

/// The command's name, then the pattern's other words in order among its
/// arguments, and every flag of the pattern among its flags.
fn starts_with(words: &[String], wanted: &[&str]) -> bool {
    let (Some(first), Some(name)) = (words.first(), wanted.first()) else {
        return false;
    };
    if risk::command_name(first) != risk::command_name(name) {
        return false;
    }
    let args: Vec<&str> = words[1..]
        .iter()
        .map(String::as_str)
        .filter(|w| !w.starts_with('-'))
        .collect();
    let plain: Vec<&str> = wanted[1..]
        .iter()
        .copied()
        .filter(|w| !w.starts_with('-'))
        .collect();
    if args.len() < plain.len() || args.iter().zip(&plain).any(|(a, b)| a != b) {
        return false;
    }
    let short: String = words[1..]
        .iter()
        .filter(|w| w.starts_with('-') && !w.starts_with("--"))
        .flat_map(|w| w.chars().skip(1))
        .collect();
    wanted[1..]
        .iter()
        .filter(|w| w.starts_with('-'))
        .all(|flag| {
            if let Some(long) = flag.strip_prefix("--") {
                words[1..].iter().any(|w| {
                    w.strip_prefix("--")
                        .is_some_and(|l| l == long || l.starts_with(&format!("{long}=")))
                })
            } else {
                flag.chars().skip(1).all(|c| short.contains(c))
            }
        })
}

/// The rules as the prefs keep them; a malformed one is left out.
pub fn rules_from_prefs(value: &Value) -> Vec<Rule> {
    value
        .pointer("/sessions/approvalRules")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|v| serde_json::from_value::<Rule>(v.clone()).ok())
        .filter(|r| !r.pattern.trim().is_empty())
        .collect()
}

static RULES: Mutex<Vec<Rule>> = Mutex::new(Vec::new());

/// Prefs changed: requests from now on follow the new rules.
pub fn set_rules(rules: Vec<Rule>) {
    if let Ok(mut current) = RULES.lock() {
        *current = rules;
    }
}

pub fn rules() -> Vec<Rule> {
    RULES.lock().map(|r| r.clone()).unwrap_or_default()
}

/// The rule the current settings put this request under.
/// `remote` is the host the session runs on, when it isn't this computer.
pub fn ruling(
    agent: Provider,
    cwd: &str,
    permission: &Permission,
    remote: Option<&str>,
) -> Option<Outcome> {
    let rules = rules();
    if rules.is_empty() {
        return None;
    }
    let home = crate::hooks::installer::home_dir()
        .map(|h| h.to_string_lossy().into_owned())
        .unwrap_or_default();
    decide(
        &rules,
        &Request {
            agent,
            cwd,
            home: &home,
            permission,
            windows: Some(&|path| super::wsl::windows_folder(remote, path)),
            local: remote.is_none(),
        },
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sessions::file_diff::{Change, FileDiff};

    fn cases() -> Value {
        serde_json::from_str(include_str!("approval_rule_cases.json")).unwrap()
    }

    fn provider(key: &str) -> Provider {
        Provider::from_key(key).unwrap()
    }

    fn permission(case: &Value) -> Permission {
        let tool = case["tool"].as_str().unwrap();
        let mut p = Permission::new("r1", tool, None, false, 0.0);
        if let Some(text) = case["text"].as_str() {
            p.set_content(text, case["complete"].as_bool().unwrap_or(true), None);
        }
        for path in case["paths"].as_array().into_iter().flatten() {
            p.diffs.push(FileDiff {
                path: path.as_str().unwrap().to_owned(),
                change: Change::Update,
                ..FileDiff::default()
            });
        }
        p
    }

    #[test]
    fn shared_cases() {
        let json = cases();
        let rules: Vec<Rule> = serde_json::from_value(json["rules"].clone()).unwrap();
        for case in json["cases"].as_array().unwrap() {
            let p = permission(case);
            let cwd = case["cwd"].as_str().unwrap_or("/w/app");
            let got = decide(
                &rules,
                &Request {
                    agent: provider(case["agent"].as_str().unwrap_or("claude")),
                    cwd,
                    home: "/home/me",
                    permission: &p,
                    windows: None,
                    local: false,
                },
            );
            let want = case["expect"].as_str().unwrap();
            let got_name = match got.as_ref().map(|o| o.action) {
                Some(Action::Allow) => "allow",
                Some(Action::Ask) => "ask",
                Some(Action::Deny) => "deny",
                None => "none",
            };
            assert_eq!(got_name, want, "{}", case["name"]);
            if let Some(rule) = case["rule"].as_str() {
                assert_eq!(got.unwrap().rule.id, rule, "{}", case["name"]);
            }
        }
    }

    /// A rule for a Windows folder or file holds for a session in WSL there
    /// (#657), and a Deny inside an allowed folder still denies.
    #[test]
    fn a_rule_for_a_windows_folder_holds_from_wsl() {
        let rules: Vec<Rule> = serde_json::from_value(serde_json::json!([
            {"action": "allow", "target": "edit", "pattern": "*", "folder": r"C:\code\app"},
            {"action": "deny", "target": "edit", "pattern": r"C:\code\app\infra"},
            {"action": "ask", "target": "edit", "pattern": "docs", "folder": r"C:\code\app"},
        ]))
        .unwrap();
        let named = |path: &str| {
            path.strip_prefix("/mnt/c")
                .map(|rest| format!("C:{}", rest.replace('/', "\\")))
        };
        let decided = |path: &str, windows: bool| {
            let p = permission(&serde_json::json!({"tool": "Edit", "text": "x", "paths": [path]}));
            let request = Request {
                agent: Provider::Claude,
                cwd: "/mnt/c/code/app",
                home: "/home/me",
                permission: &p,
                windows: windows.then_some(&named),
                local: false,
            };
            decide(&rules, &request).map(|o| o.action)
        };
        let src = "/mnt/c/code/app/src/a.ts";
        assert_eq!(decided(src, false), None);
        assert_eq!(decided(src, true), Some(Action::Allow));
        let infra = "/mnt/c/code/app/infra/x.tf";
        assert_eq!(decided(infra, true), Some(Action::Deny));
        assert_eq!(decided("infra/x.tf", true), Some(Action::Deny));
        let docs = "/mnt/c/code/app/docs/a.md";
        assert_eq!(decided(docs, true), Some(Action::Ask));
    }

    #[test]
    fn suggested_rules_parse_and_start_off() {
        let json = cases();
        let suggested: Vec<Rule> = serde_json::from_value(json["suggested"].clone()).unwrap();
        assert!(suggested.len() >= 8);
        assert!(
            suggested
                .iter()
                .all(|r| !r.on && r.id.starts_with("suggested."))
        );
        let prefs = serde_json::json!({"sessions": {"approvalRules": json["suggested"].clone()}});
        assert_eq!(rules_from_prefs(&prefs), suggested);
    }

    #[test]
    fn prefs_skip_what_they_cannot_read() {
        let prefs = serde_json::json!({"sessions": {"approvalRules": [
            {"action": "deny", "target": "command", "pattern": "sudo"},
            {"action": "maybe", "target": "command", "pattern": "x"},
            {"action": "allow", "target": "tool", "pattern": "  "},
        ]}});
        let rules = rules_from_prefs(&prefs);
        assert_eq!(rules.len(), 1);
        assert!(rules[0].on, "a rule is on unless it says otherwise");
        assert!(rules_from_prefs(&serde_json::json!({})).is_empty());
    }

    #[test]
    fn flags_in_any_form() {
        let words = |s: &str| s.split(' ').map(str::to_owned).collect::<Vec<_>>();
        assert!(starts_with(&words("rm -fr build"), &["rm", "-rf"]));
        assert!(starts_with(&words("rm -r -f build"), &["rm", "-rf"]));
        assert!(!starts_with(&words("rm -r build"), &["rm", "-rf"]));
        assert!(starts_with(
            &words("git push origin main --force"),
            &["git", "push", "--force"]
        ));
        assert!(starts_with(
            &words("git push --force=true"),
            &["git", "push", "--force"]
        ));
        assert!(!starts_with(
            &words("git push --force-with-lease"),
            &["git", "push", "--force"]
        ));
        assert!(starts_with(&words("/usr/bin/RM.exe -rf x"), &["rm", "-rf"]));
    }

    #[test]
    fn outside_the_project() {
        let root = Paths::new("/w/app", "/home/me", false);
        assert!(!command_hits("rm -rf build", "rm -rf", Some(&root)));
        assert!(!command_hits("rm -rf ./dist", "rm -rf", Some(&root)));
        assert!(command_hits("rm -rf ../other", "rm -rf", Some(&root)));
        assert!(command_hits("rm -rf ~", "rm -rf", Some(&root)));
        assert!(command_hits("cd x && rm -rf /", "rm -rf", Some(&root)));
        assert!(command_hits("rm -rf build", "rm -rf", None));
    }
}
