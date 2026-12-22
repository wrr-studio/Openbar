// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

use super::*;
use serde_json::json;
use std::io::Write;

/// A folder of its own for a test, removed after.
struct TempDir(PathBuf);

impl TempDir {
    fn new() -> Self {
        static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
        let n = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!("openbar-recent-{}-{n}", std::process::id()));
        let _ = std::fs::remove_dir_all(&path);
        std::fs::create_dir_all(&path).unwrap();
        TempDir(path)
    }
    fn path(&self) -> &Path {
        &self.0
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// The cases Recent's tests share with the Mac (RecentSessionsTests.swift).
fn cases_folder() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("src/sessions/recent_cases")
}

fn cases() -> Vec<Value> {
    let data = std::fs::read(cases_folder().join("cases.json")).unwrap();
    serde_json::from_slice::<Vec<Value>>(&data).unwrap()
}

fn facts_of(case: &Value, previews: bool) -> (Agent, Facts) {
    let file = case["file"].as_str().unwrap();
    let path = cases_folder().join(file);
    let (head, tail) = head_and_tail(&path).unwrap();
    if case["agent"] == "codex" {
        (Agent::Codex, codex_facts(&head, &tail, previews))
    } else {
        let id = file.trim_end_matches(".jsonl");
        (Agent::Claude, claude_facts(id, &head, &tail, previews))
    }
}

fn row_of(case: &Value, previews: bool) -> Option<Recent> {
    let (agent, mut facts) = facts_of(case, previews);
    if facts.id.is_empty() {
        facts.id = rollout_id(case["file"].as_str().unwrap())
            .unwrap_or("")
            .to_owned();
    }
    let names = if previews {
        codex_names(&std::fs::read(cases_folder().join("session_index.jsonl")).unwrap())
    } else {
        HashMap::new()
    };
    let name = names.get(&facts.id).cloned();
    row(agent, facts, "/h", 1_000.0, name, |_| true)
}

#[test]
fn shared_cases() {
    for case in cases() {
        let file = case["file"].as_str().unwrap();
        for previews in [false, true] {
            let row = row_of(&case, previews);
            assert_eq!(
                row.is_some(),
                case["included"].as_bool().unwrap(),
                "{file} included (previews {previews})"
            );
            let Some(row) = row else { continue };
            let ending = serde_json::to_value(row.ending).unwrap();
            if let Some(want) = case.get("ending") {
                assert_eq!(&ending, want, "{file} ending");
            }
            for (field, got) in [
                ("cwd", json!(row.cwd)),
                ("branch", json!(row.branch)),
                ("project", json!(row.project)),
                ("resetsAt", json!(row.resets_at)),
                ("canBackground", json!(row.can_background)),
                ("id", json!(row.id)),
            ] {
                if let Some(want) = case.get(field) {
                    // Numbers by value: the cases write whole seconds, rows keep f64.
                    match (got.as_f64(), want.as_f64()) {
                        (Some(g), Some(w)) => assert_eq!(g, w, "{file} {field}"),
                        _ => assert_eq!(&got, want, "{file} {field}"),
                    }
                }
            }
            let title_key = if previews { "titleOn" } else { "titleOff" };
            if let Some(want) = case.get(title_key) {
                assert_eq!(&json!(row.title), want, "{file} {title_key}");
            }
        }
    }
}

/// Without previews nothing a person typed is even taken from the file.
#[test]
fn no_prompt_text_without_previews() {
    for case in cases() {
        let (_, facts) = facts_of(&case, false);
        assert_eq!(facts.first_prompt, None, "{}", case["file"]);
        assert_eq!(facts.agent_title, None, "{}", case["file"]);
        if let Some(row) = row_of(&case, false) {
            let shown = serde_json::to_string(&row).unwrap();
            for word in [
                "PELICAN",
                "OTTER",
                "delete the build",
                "refactor",
                "LIMIT please",
                "long task",
            ] {
                assert!(!shown.contains(word), "{} shows {word}", case["file"]);
            }
        }
    }
}

#[test]
fn reads_only_the_start_and_the_end_of_a_long_file() {
    let dir = TempDir::new();
    let path = dir.path().join("big.jsonl");
    let mut file = File::create(&path).unwrap();
    let line = |v: Value| format!("{v}\n");
    file.write_all(line(json!({"type":"user","cwd":"/repo/big","entrypoint":"cli","timestamp":"2026-11-20T10:00:00Z","message":{"content":"first words"}})).as_bytes()).unwrap();
    let filler = line(json!({"type":"attachment","cwd":"/repo/middle","pad":"x".repeat(900)}));
    for _ in 0..4000 {
        file.write_all(filler.as_bytes()).unwrap();
    }
    file.write_all(line(json!({"type":"user","cwd":"/repo/big","timestamp":"2026-11-21T10:00:00Z","message":{"content":"last words"}})).as_bytes()).unwrap();
    file.write_all(line(json!({"type":"assistant","timestamp":"2026-11-21T10:00:05Z","message":{"stop_reason":"end_turn","content":[]}})).as_bytes()).unwrap();
    drop(file);
    let length = std::fs::metadata(&path).unwrap().len();
    assert!(length > 3_000_000);
    let (head, tail) = head_and_tail(&path).unwrap();
    assert!(head.len() as u64 <= HEAD_BYTES && tail.len() as u64 <= TAIL_BYTES);
    let facts = claude_facts("big", &head, &tail, true);
    assert_eq!(facts.first_prompt.as_deref(), Some("first words"));
    assert_eq!(facts.cwd.as_deref(), Some("/repo/big"));
    assert_eq!(facts.ending, Ending::Finished);
    assert_eq!(
        facts.started,
        super::super::transcript::timestamp(Some(&json!("2026-11-20T10:00:00Z")))
    );
    assert_eq!(
        facts.ended,
        super::super::transcript::timestamp(Some(&json!("2026-11-21T10:00:05Z")))
    );
}

#[test]
fn a_file_shorter_than_the_head_is_read_once() {
    let dir = TempDir::new();
    let path = dir.path().join("s.jsonl");
    std::fs::write(&path, "{\"a\":1}\n{\"b\":2}").unwrap();
    let (head, tail) = head_and_tail(&path).unwrap();
    assert_eq!(head, b"{\"a\":1}\n{\"b\":2}");
    assert!(tail.is_empty());
    assert_eq!(records(&head).count(), 2);
}

#[test]
fn missing_and_empty_files() {
    assert!(head_and_tail(Path::new("/no/such/file.jsonl")).is_err());
    let facts = claude_facts("x", b"", b"", true);
    assert!(!facts.prompted);
    assert!(row(Agent::Claude, facts, "/h", 1.0, None, |_| true).is_none());
}

#[test]
fn titles_are_one_short_line() {
    assert_eq!(one_line("  fix\n the   login\tbug "), "fix the login bug");
    let long = "word ".repeat(60);
    let cut = one_line(&long);
    assert_eq!(cut.chars().count(), TITLE_LIMIT);
    assert!(cut.ends_with('…'));
}

#[test]
fn rollout_ids() {
    assert_eq!(
        rollout_id("rollout-2026-12-03T15-57-28-01a23c69-114c-77b1-880d-287069dd0cf4.jsonl"),
        Some("01a23c69-114c-77b1-880d-287069dd0cf4")
    );
    assert_eq!(rollout_id("rollout-short.jsonl"), None);
    assert_eq!(rollout_id("other.jsonl"), None);
}

#[test]
fn folders() {
    let there: HashSet<&str> = ["/repo/app", "C:\\code\\app"].into_iter().collect();
    let exists = |p: &Path| there.contains(p.to_str().unwrap());
    assert_eq!(folder_state("/repo/app", exists), Folder::Ok);
    assert_eq!(
        folder_state("/repo/app/.claude/worktrees/fix", exists),
        Folder::WorktreeGone
    );
    assert_eq!(
        folder_state("/repo/app/.openbar/worktrees/fix/web", exists),
        Folder::WorktreeGone
    );
    assert_eq!(
        folder_state("C:\\code\\app\\.openbar\\worktrees\\fix", exists),
        Folder::WorktreeGone
    );
    assert_eq!(
        folder_state("/repo/gone/.claude/worktrees/fix", exists),
        Folder::Missing
    );
    assert_eq!(folder_state("/elsewhere", exists), Folder::Missing);
}

fn sample(key: &str, ended: Time) -> Recent {
    let (agent, id) = key.split_once(':').unwrap();
    Recent {
        key: key.to_owned(),
        id: id.to_owned(),
        provider: if agent == "codex" {
            Agent::Codex
        } else {
            Agent::Claude
        },
        home: "/h".into(),
        account_label: None,
        cwd: "/r".into(),
        project: "r".into(),
        branch: None,
        title: None,
        started_at: ended - 10.0,
        ended_at: ended,
        ending: Ending::Finished,
        resets_at: None,
        folder: Folder::Ok,
        can_background: true,
        can_fork: true,
    }
}

#[test]
fn settle_orders_drops_live_and_keeps_the_newer_copy() {
    let live: HashSet<String> = ["running".to_owned()].into();
    let rows = settle(
        vec![
            sample("claude:a", 10.0),
            sample("claude:running", 50.0),
            sample("claude:b", 30.0),
            sample("claude:a", 20.0),
            sample("codex:c", 30.0),
        ],
        &live,
    );
    let keys: Vec<(&str, Time)> = rows.iter().map(|r| (r.key.as_str(), r.ended_at)).collect();
    assert_eq!(
        keys,
        vec![("claude:b", 30.0), ("codex:c", 30.0), ("claude:a", 20.0)]
    );
}

#[test]
fn days() {
    assert_eq!(clamp_days(None), DEFAULT_DAYS);
    assert_eq!(clamp_days(Some(0.0)), 1);
    assert_eq!(clamp_days(Some(-5.0)), 1);
    assert_eq!(clamp_days(Some(7.4)), 7);
    assert_eq!(clamp_days(Some(500.0)), MAX_DAYS);
    assert_eq!(clamp_days(Some(f64::NAN)), DEFAULT_DAYS);
}

#[test]
fn arguments_for_each_mode() {
    let a = |agent, mode, wt, p| arguments(agent, "S1", mode, wt, p);
    assert_eq!(
        a(Agent::Claude, Mode::Terminal, None, None),
        ["--resume", "S1"]
    );
    assert_eq!(
        a(Agent::Claude, Mode::Background, None, None),
        ["--bg", "--resume", "S1"]
    );
    assert_eq!(
        a(Agent::Claude, Mode::Background, None, Some("  go on ")),
        ["--bg", "--resume", "S1", "--", "go on"]
    );
    assert_eq!(
        a(Agent::Claude, Mode::Background, None, Some("  ")),
        ["--bg", "--resume", "S1"]
    );
    assert_eq!(
        a(Agent::Claude, Mode::Fork, None, None),
        ["--resume", "S1", "--fork-session"]
    );
    assert_eq!(
        a(Agent::Claude, Mode::Fork, Some("fix-2"), None),
        ["--resume", "S1", "--fork-session", "--worktree", "fix-2"]
    );
    assert_eq!(
        a(Agent::Codex, Mode::Terminal, None, None),
        ["resume", "S1"]
    );
    assert_eq!(a(Agent::Codex, Mode::Fork, None, None), ["fork", "S1"]);
    assert!(a(Agent::Codex, Mode::Background, None, None).is_empty());
    assert_eq!(Mode::from_key("fork"), Some(Mode::Fork));
    assert_eq!(Mode::from_key("rm -rf"), None);
}

#[test]
fn command_lines_are_quoted_for_their_shell() {
    assert_eq!(
        command_line(Agent::Claude, "abc-1", "/Users/me/My Project", None, false),
        "cd '/Users/me/My Project' && claude --resume abc-1"
    );
    assert_eq!(
        command_line(
            Agent::Claude,
            "abc-1",
            "/r/it's",
            Some(("CLAUDE_CONFIG_DIR", "/Users/me/.claude 2")),
            false
        ),
        r"cd '/r/it'\''s' && CLAUDE_CONFIG_DIR='/Users/me/.claude 2' claude --resume abc-1"
    );
    assert_eq!(
        command_line(
            Agent::Codex,
            "t1",
            "/r/zażółć",
            Some(("CODEX_HOME", "/h/.codex-work")),
            false
        ),
        "cd '/r/zażółć' && CODEX_HOME=/h/.codex-work codex resume t1"
    );
    assert_eq!(
        command_line(
            Agent::Claude,
            "abc-1",
            r"C:\Users\me\O'Brien app",
            None,
            true
        ),
        r"Set-Location -LiteralPath 'C:\Users\me\O''Brien app'; claude '--resume' 'abc-1'"
    );
    assert_eq!(
        command_line(
            Agent::Codex,
            "t1",
            r"\\server\share\app",
            Some(("CODEX_HOME", r"C:\codex work")),
            true
        ),
        r"Set-Location -LiteralPath '\\server\share\app'; $env:CODEX_HOME = 'C:\codex work'; codex 'resume' 't1'"
    );
}

/// Scanning reads the agents' folders and changes nothing in them.
#[test]
fn scanning_changes_nothing() {
    let home = TempDir::new();
    let claude = home.path().join(".claude");
    let codex = home.path().join(".codex");
    let project = claude.join("projects").join("-repo-app");
    let day = codex.join("sessions/2026/11/20");
    std::fs::create_dir_all(&project).unwrap();
    std::fs::create_dir_all(&day).unwrap();
    std::fs::create_dir_all(project.join("S1/subagents")).unwrap();
    for case in cases() {
        let file = case["file"].as_str().unwrap();
        let from = cases_folder().join(file);
        let to = if case["agent"] == "codex" {
            day.join(file)
        } else {
            project.join(file)
        };
        std::fs::copy(from, to).unwrap();
    }
    // A subagent's transcript, a level deeper, is never listed.
    std::fs::copy(
        cases_folder().join("claude-finished.jsonl"),
        project.join("S1/subagents/agent-1.jsonl"),
    )
    .unwrap();
    std::fs::copy(
        cases_folder().join("session_index.jsonl"),
        codex.join("session_index.jsonl"),
    )
    .unwrap();
    let before = snapshot(home.path());
    let mut cache = Cache::default();
    let live = HashSet::new();
    let rows = scan(
        std::slice::from_ref(&claude),
        std::slice::from_ref(&codex),
        Path::new("/none"),
        30,
        true,
        &live,
        &mut cache,
        fixture_now(),
    );
    let included = cases().iter().filter(|c| c["included"] == true).count();
    assert_eq!(rows.len(), included);
    assert!(
        rows.iter().all(|r| r.folder == Folder::Missing),
        "fixture folders don't exist here"
    );
    // A second scan reads from the cache and gives the same rows.
    assert_eq!(
        scan(
            &[claude],
            &[codex],
            Path::new("/none"),
            30,
            true,
            &live,
            &mut cache,
            fixture_now()
        ),
        rows
    );
    assert_eq!(snapshot(home.path()), before);
}

fn snapshot(root: &Path) -> Vec<(PathBuf, u64, SystemTime, Vec<u8>)> {
    let mut out = Vec::new();
    let mut stack = vec![root.to_owned()];
    while let Some(dir) = stack.pop() {
        for entry in std::fs::read_dir(&dir).unwrap().flatten() {
            let path = entry.path();
            // Not entry.metadata(): on Windows that is the directory listing's
            // copy, which NTFS updates late, so a folder's time could differ
            // between two looks with nothing changed in it.
            let meta = std::fs::metadata(&path).unwrap();
            if meta.is_dir() {
                stack.push(path.clone());
            }
            let data = if meta.is_file() {
                std::fs::read(&path).unwrap()
            } else {
                vec![]
            };
            out.push((path, meta.len(), meta.modified().unwrap(), data));
        }
    }
    out.sort_by(|a, b| a.0.cmp(&b.0));
    out
}

/// The cases were written on 2026-11-20; the tests look at them from the day after.
fn fixture_now() -> SystemTime {
    SystemTime::UNIX_EPOCH + std::time::Duration::from_secs(1_795_255_200) // 2026-11-21T10:00:00Z
}

#[test]
fn the_window_goes_by_when_a_session_ended() {
    let home = TempDir::new();
    let project = home.path().join("projects/-repo");
    std::fs::create_dir_all(&project).unwrap();
    std::fs::copy(
        cases_folder().join("claude-finished.jsonl"),
        project.join("s.jsonl"),
    )
    .unwrap();
    let mut cache = Cache::default();
    let live = HashSet::new();
    let homes = [home.path().to_owned()];
    // Ended 2026-11-20 10:02: inside a 2-day window from the 21st, outside 1 day from the 22nd.
    assert_eq!(
        scan(
            &homes,
            &[],
            Path::new("/none"),
            2,
            false,
            &live,
            &mut cache,
            fixture_now()
        )
        .len(),
        1
    );
    let later = fixture_now() + std::time::Duration::from_secs(86_400);
    assert!(
        scan(
            &homes,
            &[],
            Path::new("/none"),
            1,
            false,
            &live,
            &mut cache,
            later
        )
        .is_empty()
    );
    // A file whose time is older than the window isn't even opened.
    let old = fixture_now() - std::time::Duration::from_secs(5 * 86_400);
    File::options()
        .write(true)
        .open(project.join("s.jsonl"))
        .unwrap()
        .set_modified(old)
        .unwrap();
    assert!(
        scan(
            &homes,
            &[],
            Path::new("/none"),
            2,
            false,
            &live,
            &mut Cache::default(),
            fixture_now()
        )
        .is_empty()
    );
    // Running again: left out.
    let running: HashSet<String> = ["s".to_owned()].into();
    File::options()
        .write(true)
        .open(project.join("s.jsonl"))
        .unwrap()
        .set_modified(fixture_now())
        .unwrap();
    assert!(
        scan(
            &homes,
            &[],
            Path::new("/none"),
            2,
            false,
            &running,
            &mut cache,
            fixture_now()
        )
        .is_empty()
    );
}

/// A Grok CLI session as it keeps one: a folder with its `summary.json`.
fn grok_session(home: &Path, id: &str, summary: serde_json::Value) -> PathBuf {
    let folder = home.join("sessions").join("%2Fwork%2Fshop").join(id);
    std::fs::create_dir_all(&folder).unwrap();
    std::fs::write(folder.join("summary.json"), summary.to_string()).unwrap();
    folder
}

#[test]
fn grok_sessions_are_listed_from_their_summaries() {
    let home = TempDir::new();
    let work = home.path().join("shop");
    std::fs::create_dir_all(&work).unwrap();
    let now = SystemTime::now();
    let at = |back: i64| (chrono::Utc::now() - chrono::Duration::seconds(back)).to_rfc3339();
    let summary = |id: &str, extra: serde_json::Value| {
        let mut json = serde_json::json!({
            "info": {"id": id, "cwd": work.to_string_lossy()},
            "session_summary": "Fix the cart",
            "generated_title": "Cart totals",
            "created_at": at(900),
            "updated_at": at(300),
            "num_messages": 3,
            "num_chat_messages": 5,
        });
        for (key, value) in extra.as_object().unwrap() {
            json[key] = value.clone();
        }
        json
    };
    grok_session(home.path(), "s-1", summary("s-1", serde_json::json!({})));
    grok_session(
        home.path(),
        "s-2",
        summary(
            "s-2",
            serde_json::json!({"title_is_manual": true, "generated_title": "Mine", "session_kind": "fork", "head_branch": "fix/cart", "last_active_at": at(600)}),
        ),
    );
    // Left out: opened and closed again (Grok's own opening messages count as
    // chat), a `grok -p` run, a subagent's, one hidden, one at work now and
    // one that can't be read.
    for (id, extra) in [
        (
            "empty",
            serde_json::json!({"num_messages": 0, "num_chat_messages": 2}),
        ),
        ("script", serde_json::json!({"session_kind": "headless"})),
        (
            "child",
            serde_json::json!({"session_kind": "subagent_fork"}),
        ),
        ("hidden", serde_json::json!({"hidden": true})),
    ] {
        grok_session(home.path(), id, summary(id, extra));
    }
    grok_session(home.path(), "live", summary("live", serde_json::json!({})));
    let broken = grok_session(home.path(), "broken", serde_json::json!({}));
    std::fs::write(broken.join("summary.json"), "{").unwrap();
    let live = HashSet::from(["grok:live".to_owned()]);
    let list = |previews: bool| {
        let mut rows = scan(
            &[],
            &[],
            home.path(),
            14,
            previews,
            &live,
            &mut Cache::default(),
            now + std::time::Duration::from_secs(1),
        );
        rows.sort_by(|a, b| a.id.cmp(&b.id));
        rows
    };
    let rows = list(true);
    assert_eq!(
        rows.iter().map(|r| r.key.as_str()).collect::<Vec<_>>(),
        ["grok:s-1", "grok:s-2"]
    );
    assert_eq!(rows[0].title.as_deref(), Some("Cart totals"));
    assert_eq!(rows[0].project, "shop");
    assert_eq!(rows[0].branch, None);
    assert_eq!(rows[1].branch.as_deref(), Some("fix/cart"));
    assert_eq!(rows[0].folder, Folder::Ok);
    assert!((rows[0].ended_at - rows[0].started_at - 600.0).abs() < 1.0);
    // Renamed since, but last at work before that.
    assert!((rows[1].ended_at - rows[1].started_at - 300.0).abs() < 1.0);
    assert!(rows[0].can_fork && !rows[0].can_background);
    // Without previews only a name the person gave shows.
    let rows = list(false);
    assert_eq!(rows[0].title, None);
    assert_eq!(rows[1].title.as_deref(), Some("Mine"));
    // A session untouched for longer than the window is left out.
    assert!(
        scan(
            &[],
            &[],
            home.path(),
            1,
            true,
            &live,
            &mut Cache::default(),
            now + std::time::Duration::from_secs(3 * 86_400),
        )
        .is_empty()
    );
}

#[test]
fn grok_goes_on_in_a_terminal() {
    assert_eq!(
        arguments(Agent::Grok, "s-1", Mode::Terminal, None, None),
        ["--resume=s-1"]
    );
    assert_eq!(
        arguments(Agent::Grok, "s-1", Mode::Fork, None, None),
        ["--resume=s-1", "--fork-session"]
    );
    assert!(arguments(Agent::Grok, "s-1", Mode::Background, None, Some("go")).is_empty());
    assert_eq!(
        command_line(Agent::Grok, "s-1", "/work/shop", None, false),
        "cd /work/shop && grok --resume=s-1"
    );
}
