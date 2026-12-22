// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Grok CLI usage, read by asking the CLI for it (AgentGrokReader.swift and
//! Harness/GrokReader.swift). `grok usage <session-id>` prints what a session
//! used, turn by turn, and is what xAI tells clients to read. Grok keeps each
//! session in its own folder, `<grok home>/sessions/<folder>/<session-id>/`
//! (`GROK_HOME` moves `~/.grok`), which is the "log" a cursor follows here.
//! Nothing in a session's own files is read; only their times, to know when
//! the CLI has more to say.
//!
//! The mapping follows the shape the CLI writes (`SessionUsageFile` in
//! xai-org/grok-build, `xai-grok-shell/src/session/usage_file.rs`), checked
//! against real output of Grok CLI 1.0.112:
//! - `inputTokens` counts everything the model read, cache reads and writes
//!   included, so `input` is what is left of it, and never negative.
//! - `outputTokens` already contains `reasoningTokens`.
//! - `costUsdTicks` is the cost in ten-billionths of a dollar. It is left out
//!   when no call reported one, and `costIsPartial` or `usageIsIncomplete`
//!   say that some did not. A cost like that is unreported, never zero, and
//!   its tokens still count.

use super::files::{Cursor, home, modified as file_modified};
use super::model::{Billable, Provider, Record, Time, Tokens};
use super::parse::{self, Entry, LogState};
use super::pricing;
use serde_json::Value;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

/// Ticks in one US dollar.
const TICKS_PER_DOLLAR: f64 = 10_000_000_000.0;
/// What changes while a session is written to.
const WATCHED: [&str; 2] = ["summary.json", "updates.jsonl"];
/// A session being written to changes every moment; the CLI is asked at most
/// this often about one, and the poll that follows catches the rest.
pub const MINIMUM_INTERVAL: f64 = 10.0;
/// Far above how long the CLI takes, a fraction of a second.
const TIMEOUT: Duration = Duration::from_secs(20);
/// A session's usage is a few kilobytes, a turn each.
const MAXIMUM_OUTPUT: usize = 4 << 20;

/// What a run of the CLI left.
pub struct Output {
    /// Whether it exited with status 0.
    pub success: bool,
    pub timed_out: bool,
    /// False when it could not be started at all.
    pub started: bool,
    pub stdout: Vec<u8>,
}

// MARK: Reading what the CLI printed

/// One record for each turn the session lists.
pub fn parse(line: &[u8], state: &mut LogState, now: Time) -> Vec<Entry> {
    let Ok(json) = serde_json::from_slice::<Value>(line) else {
        return vec![];
    };
    let Some(turns) = json.get("turns").and_then(Value::as_array) else {
        return vec![];
    };
    if let Some(session) = json.get("sessionId").and_then(Value::as_str) {
        state.session = session.into();
    }
    let session_model = json
        .pointer("/session/primaryModelId")
        .and_then(Value::as_str)
        .unwrap_or("");
    turns
        .iter()
        .filter_map(|turn| usage(turn, state, session_model, now))
        .collect()
}

/// The tokens one usage object holds, in OpenBar's terms.
pub fn tokens(usage: &Value) -> Tokens {
    let count = |key: &str| parse::int(usage.get(key));
    let cache_read = count("cachedReadTokens");
    let cache_write = count("cacheCreationTokens");
    Tokens {
        input: (count("inputTokens") - cache_read - cache_write).max(0),
        cache_write,
        cache_read,
        output: count("outputTokens"),
        reasoning: count("reasoningTokens"),
    }
}

/// The cost in US dollars when Grok reported all of it; None when it did not,
/// or only part of it.
pub fn reported_cost(usage: &Value) -> Option<f64> {
    let flagged = |part: &Value| {
        ["costIsPartial", "usageIsIncomplete"]
            .iter()
            .any(|key| part.get(key).and_then(Value::as_bool) == Some(true))
    };
    if flagged(usage)
        || usage
            .get("modelUsage")
            .and_then(Value::as_object)
            .is_some_and(|models| models.values().any(flagged))
    {
        return None;
    }
    let ticks = usage
        .get("costUsdTicks")
        .and_then(Value::as_f64)
        .filter(|t| t.is_finite() && *t > 0.0)?;
    Some(ticks / TICKS_PER_DOLLAR)
}

fn usage(turn: &Value, state: &LogState, session_model: &str, now: Time) -> Option<Entry> {
    let tokens = tokens(turn);
    let reported = reported_cost(turn);
    if tokens.total() <= 0 && reported.is_none() {
        return None;
    }
    let number = parse::int(turn.get("turnNumber"));
    let date = parse::timestamp(turn.get("endedAt")).unwrap_or(now);
    let model = turn
        .get("primaryModelId")
        .and_then(Value::as_str)
        .filter(|m| !m.is_empty())
        .or_else(|| {
            turn.get("modelUsage")
                .and_then(Value::as_object)
                .and_then(|models| models.keys().min().map(String::as_str))
        })
        .unwrap_or(session_model);
    let billable = Billable {
        tokens,
        ..Default::default()
    };
    let priced = pricing::cost(&billable, model);
    // Only a cost Grok reported counts: a turn without a complete one stays
    // unreported, whatever the price list knows about the model.
    let record = Record {
        provider: Provider::Grok,
        date,
        model: model.into(),
        project: state.project.clone(),
        session: state.session.clone(),
        requests: parse::int(turn.get("modelCalls")).max(1),
        tokens,
        cost: reported,
        savings: priced.1,
        reported_cost: reported.is_some(),
    };
    Some(Entry::Usage {
        key: format!("grok:{}:{number}", state.session),
        record,
        billable,
    })
}

// MARK: Where sessions are

/// Where Grok keeps its sessions: `GROK_HOME` or `~/.grok`, then `sessions`.
pub fn sessions_folder() -> Option<PathBuf> {
    let base = std::env::var_os("GROK_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| home().map(|h| h.join(".grok")))?;
    Some(base.join("sessions"))
}

/// When a session last changed; None when its folder holds neither file.
pub fn modified(path: &Path) -> Option<Time> {
    WATCHED
        .iter()
        .filter_map(|name| std::fs::metadata(path.join(name)).ok())
        .filter(|meta| meta.is_file())
        .map(|meta| file_modified(&meta))
        .reduce(f64::max)
}

/// The session folders written since `horizon`, with when they last changed.
pub fn discover(root: &Path, horizon: Time) -> Vec<(String, Time)> {
    let mut found = Vec::new();
    for folder in std::fs::read_dir(root).into_iter().flatten().flatten() {
        if !folder.file_type().is_ok_and(|t| t.is_dir()) || hidden(&folder.file_name()) {
            continue;
        }
        for session in std::fs::read_dir(folder.path())
            .into_iter()
            .flatten()
            .flatten()
        {
            if !session.file_type().is_ok_and(|t| t.is_dir()) || hidden(&session.file_name()) {
                continue;
            }
            let path = session.path();
            if let Some(time) = modified(&path).filter(|t| *t >= horizon) {
                found.push((path.to_string_lossy().into_owned(), time));
            }
        }
    }
    found
}

fn hidden(name: &std::ffi::OsStr) -> bool {
    name.to_string_lossy().starts_with('.')
}

/// The folder Grok ran in, which it names the session's parent folder after,
/// percent-encoded. A path too long for that gets a `<slug>-<hash>` folder
/// with the path in a `.cwd` file inside (`decode_cwd_from_dirname` in
/// `xai-grok-config/src/paths.rs`).
pub fn project_of(session: &Path) -> String {
    let parent = session.parent();
    let folder = parent
        .and_then(Path::file_name)
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let absolute = |path: &str| path.starts_with('/') || path.chars().nth(1) == Some(':');
    let decoded = percent_decode(&folder);
    let path = if absolute(&decoded) {
        decoded
    } else {
        parent
            .and_then(|p| std::fs::read_to_string(p.join(".cwd")).ok())
            .map(|s| s.trim().to_string())
            .unwrap_or_default()
    };
    if absolute(&path) {
        parse::project_name(&path)
    } else {
        String::new()
    }
}

fn percent_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut at = 0;
    while at < bytes.len() {
        let hex = |b: u8| (b as char).to_digit(16);
        if bytes[at] == b'%'
            && at + 2 < bytes.len()
            && let (Some(high), Some(low)) = (hex(bytes[at + 1]), hex(bytes[at + 2]))
        {
            out.push((high * 16 + low) as u8);
            at += 3;
        } else {
            out.push(bytes[at]);
            at += 1;
        }
    }
    String::from_utf8(out).unwrap_or_else(|_| text.into())
}

/// The JSON a successful `grok usage` printed, cut from anything the CLI
/// wrote around it.
pub fn json_from(output: &[u8]) -> Option<&[u8]> {
    let start = output.iter().position(|b| *b == b'{')?;
    let end = output.iter().rposition(|b| *b == b'}')?;
    (start < end).then(|| &output[start..=end])
}

// MARK: Asking the CLI

/// The `grok` command: the one xAI's installer puts in `~/.grok/bin` first,
/// then the PATH and the usual folders (`agent_executable`).
pub fn executable() -> Option<PathBuf> {
    super::agent_executable("grok")
}

/// Where xAI's installer puts `grok` (`BIN_DIR` in x.ai/cli/install.sh,
/// `$BinDir` in install.ps1).
pub fn own_executable(home: &Path) -> PathBuf {
    let name = if cfg!(windows) { "grok.exe" } else { "grok" };
    home.join(".grok").join("bin").join(name)
}

/// Runs `executable usage <session>` with nothing of the app's environment
/// but what it needs to find its folder, and no console window.
pub fn run(executable: &Path, session: &str) -> Output {
    let mut command = Command::new(executable);
    command.env_clear();
    for key in [
        "HOME",
        "USERPROFILE",
        "APPDATA",
        "LOCALAPPDATA",
        "SYSTEMROOT",
        "SystemDrive",
        "TEMP",
        "TMP",
        "TMPDIR",
        "GROK_HOME",
        "XDG_DATA_HOME",
        "XDG_CONFIG_HOME",
        "XDG_CACHE_HOME",
        "LANG",
    ] {
        if let Some(value) = std::env::var_os(key) {
            command.env(key, value);
        }
    }
    command.env("PATH", super::cli::child_path(executable));
    command
        .args(["usage", session])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        // CREATE_NO_WINDOW: no console flashes for the check.
        command.creation_flags(0x0800_0000);
    }
    let Ok(mut child) = command.spawn() else {
        return Output {
            success: false,
            timed_out: false,
            started: false,
            stdout: vec![],
        };
    };
    // Read as it arrives: a process the CLI left running can hold the pipe
    // open after the CLI ended, and what the CLI printed still counts.
    let collected = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
    let (finished, read_all) = std::sync::mpsc::channel::<()>();
    if let Some(mut out) = child.stdout.take() {
        let collected = collected.clone();
        std::thread::spawn(move || {
            let mut chunk = [0u8; 8192];
            while let Ok(n) = out.read(&mut chunk) {
                if n == 0 {
                    break;
                }
                if let Ok(mut buffer) = collected.lock() {
                    let room = MAXIMUM_OUTPUT.saturating_sub(buffer.len());
                    buffer.extend_from_slice(&chunk[..n.min(room)]);
                }
            }
            let _ = finished.send(());
        });
    }
    let deadline = Instant::now() + TIMEOUT;
    let (success, timed_out) = loop {
        match child.try_wait() {
            Ok(Some(status)) => break (status.success(), false),
            Ok(None) if Instant::now() >= deadline => {
                let _ = child.kill();
                let _ = child.wait();
                break (false, true);
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(20)),
            Err(_) => break (false, false),
        }
    };
    // A moment for the last bytes, without waiting for whoever holds the pipe.
    let _ = read_all.recv_timeout(Duration::from_millis(500));
    let stdout = collected
        .lock()
        .map(|mut b| std::mem::take(&mut *b))
        .unwrap_or_default();
    Output {
        success,
        timed_out,
        started: true,
        stdout,
    }
}

/// What a session used so far, all its turns together, and its cost when Grok
/// reported all of it, else 0. For the Sessions page.
pub fn session_total(session: &str) -> Option<(Tokens, f64)> {
    // An id goes on a command line: nothing in it may read as an option.
    if session.is_empty()
        || !session
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        || session.starts_with('-')
    {
        return None;
    }
    let output = run(&executable()?, session);
    output.success.then_some(())?;
    total(json_from(&output.stdout)?)
}

fn total(json: &[u8]) -> Option<(Tokens, f64)> {
    let mut tokens = Tokens::default();
    let mut cost = Some(0.0);
    let mut turns = 0;
    for entry in parse(json, &mut LogState::default(), 0.0) {
        if let Entry::Usage { record, .. } = entry {
            turns += 1;
            tokens.input += record.tokens.input;
            tokens.cache_write += record.tokens.cache_write;
            tokens.cache_read += record.tokens.cache_read;
            tokens.output += record.tokens.output;
            tokens.reasoning += record.tokens.reasoning;
            cost = cost.zip(record.cost).map(|(all, one)| all + one);
        }
    }
    (turns > 0).then_some((tokens, cost.unwrap_or(0.0)))
}

/// Asks the CLI about the session `cursor` follows, when it changed since the
/// last look, and hands over what it printed when that is news.
///
/// The result is kept by session and the `updatedAt` it reports, in
/// `cursor.offset` as milliseconds: a session touched again with nothing new
/// to report costs one run of the CLI and no reading. A session the CLI knows
/// nothing of yet, which exits with an error, is left alone until its files
/// change again. The CLI missing is not an error.
pub fn read_appended(
    cursor: &mut Cursor,
    now: Time,
    locate: &dyn Fn() -> Option<PathBuf>,
    ask: &dyn Fn(&Path, &str) -> Output,
    line: &mut dyn FnMut(&mut LogState, &[u8]),
) {
    let path = PathBuf::from(&cursor.path);
    let Some(changed) = modified(&path).filter(|m| *m > cursor.modified) else {
        return;
    };
    if now - cursor.last_run < MINIMUM_INTERVAL {
        return;
    }
    let Some(executable) = locate() else {
        cursor.modified = changed;
        return;
    };
    cursor.last_run = now;
    let session = path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let output = ask(&executable, &session);
    // A CLI that did not answer in time is asked again.
    if output.timed_out || !output.started {
        return;
    }
    cursor.modified = changed;
    if !output.success {
        return;
    }
    let Some(json) = json_from(&output.stdout) else {
        return;
    };
    let Ok(value) = serde_json::from_slice::<Value>(json) else {
        return;
    };
    let updated =
        parse::timestamp(value.get("updatedAt")).map_or(0, |t| (t * 1000.0).max(0.0) as u64);
    if updated != 0 && updated == cursor.offset {
        return;
    }
    cursor.offset = updated;
    cursor.state.session = session;
    cursor.state.project = project_of(&path);
    line(&mut cursor.state, json);
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::{Cell, RefCell};

    const FIXTURES: &str = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../Tests/Fixtures/grok-usage/"
    );

    fn fixture(name: &str) -> Vec<u8> {
        std::fs::read(format!("{FIXTURES}{name}")).unwrap_or_else(|e| panic!("{name}: {e}"))
    }

    fn json(name: &str) -> Value {
        serde_json::from_slice(&fixture(name)).unwrap()
    }

    fn read(name: &str) -> Vec<Record> {
        let mut state = LogState {
            project: "example".into(),
            ..Default::default()
        };
        parse(&fixture(name), &mut state, 1_790_000_000.0)
            .into_iter()
            .filter_map(|e| match e {
                Entry::Usage { record, .. } => Some(record),
                _ => None,
            })
            .collect()
    }

    #[test]
    fn a_sessions_total_is_all_its_turns_and_a_cost_only_when_each_has_one() {
        let one = read("grok-usage-one-turn.json");
        let (tokens, cost) = total(&fixture("grok-usage-one-turn.json")).unwrap();
        assert_eq!(tokens, one[0].tokens);
        assert_eq!(Some(cost), one[0].cost);
        let turns = br#"{"sessionId":"s","turns":[
            {"turnNumber":1,"inputTokens":10,"outputTokens":5,"costUsdTicks":10000000000,"endedAt":"2026-12-15T20:00:00Z"},
            {"turnNumber":2,"inputTokens":20,"outputTokens":7,"endedAt":"2026-12-15T20:01:00Z"}]}"#;
        let (tokens, cost) = total(turns).unwrap();
        assert_eq!((tokens.input, tokens.output, cost), (30, 12, 0.0));
        assert_eq!(total(br#"{"sessionId":"s","turns":[]}"#), None);
        assert_eq!(session_total("--help"), None);
        assert_eq!(session_total("a b"), None);
    }

    #[test]
    fn a_turn_maps_to_tokens_and_a_reported_cost() {
        let one = read("grok-usage-one-turn.json");
        assert_eq!(one.len(), 1);
        // The headless result of the same prompt counts uncached input only.
        let headless = json("grok-headless-one-turn.json");
        let usage = &headless["usage"];
        assert_eq!(one[0].tokens.input, usage["input_tokens"].as_i64().unwrap());
        assert_eq!(
            one[0].tokens.cache_read,
            usage["cache_read_input_tokens"].as_i64().unwrap()
        );
        assert_eq!(
            one[0].tokens,
            Tokens {
                input: 16768,
                cache_write: 0,
                cache_read: 1536,
                output: 36,
                reasoning: 28
            }
        );
        assert_eq!(one[0].tokens.total(), 18340);
        assert_eq!(one[0].tokens.prompt(), 18304);
        assert!((one[0].cost.unwrap() - 0.03452).abs() < 1e-9);
        assert!(one[0].reported_cost);
        assert_eq!(one[0].provider, Provider::Grok);
        assert_eq!(one[0].model, "grok-4.7-build");
        assert_eq!(one[0].project, "example");
        assert_eq!(one[0].session, "00000000-0000-7000-8000-000000000001");
        assert_eq!(one[0].requests, 1);
    }

    #[test]
    fn each_turn_is_a_record_and_a_cancelled_one_still_counts() {
        let two = read("grok-usage-two-turns.json");
        assert_eq!(
            two.iter().map(|r| r.tokens.input).collect::<Vec<_>>(),
            [8331, 432]
        );
        assert_eq!(
            two.iter().map(|r| r.tokens.cache_read).collect::<Vec<_>>(),
            [28416, 36736]
        );
        // The first turn stopped on an edit headless mode cannot approve.
        assert_eq!(
            json("grok-headless-cancelled-turn.json")["stopReason"],
            "cancelled"
        );
        assert!(two[0].reported_cost);
        let cost: f64 = two.iter().filter_map(|r| r.cost).sum();
        assert!((cost - 0.053078).abs() < 1e-9);
        let session = &json("grok-usage-two-turns.json")["session"];
        assert_eq!(
            two.iter().map(|r| r.tokens.total()).sum::<i64>(),
            session["totalTokens"].as_i64().unwrap()
        );
        // Dated when the turn ended.
        assert!((two[0].date - 1_797_361_566.304876).abs() < 0.001);
        assert_eq!(
            read("grok-usage-turn2-only.json")
                .iter()
                .map(|r| r.tokens.output)
                .collect::<Vec<_>>(),
            [373]
        );
    }

    #[test]
    fn cache_writes_leave_input_too() {
        let written = read("synthetic-grok-usage-cache-write.json");
        assert_eq!(
            written[0].tokens,
            Tokens {
                input: 5000,
                cache_write: 3000,
                cache_read: 4000,
                output: 200,
                reasoning: 50
            }
        );
    }

    #[test]
    fn input_never_goes_below_zero_and_nonsense_gives_nothing() {
        let mut state = LogState::default();
        let odd = br#"{"sessionId":"s","turns":[{"turnNumber":1,"inputTokens":10,"cachedReadTokens":40,"cacheCreationTokens":30,"outputTokens":5,"endedAt":"2026-12-15T20:00:00Z"}]}"#;
        match &parse(odd, &mut state, 1.0)[..] {
            [Entry::Usage { record, .. }] => {
                assert_eq!(record.tokens.input, 0);
                assert_eq!(record.cost, None);
            }
            other => panic!("{other:?}"),
        }
        assert!(parse(b"not json", &mut state, 1.0).is_empty());
        assert!(parse(br#"{"sessionId":"s"}"#, &mut state, 1.0).is_empty());
        assert!(
            parse(
                br#"{"sessionId":"s","turns":[{"turnNumber":1}]}"#,
                &mut state,
                1.0
            )
            .is_empty()
        );
    }

    #[test]
    fn a_cost_that_is_not_complete_is_unreported_and_never_zero() {
        let records = read("synthetic-grok-usage-unreported-costs.json");
        assert_eq!(records.len(), 5);
        assert_eq!(
            records.iter().map(|r| r.reported_cost).collect::<Vec<_>>(),
            [true, false, false, false, false]
        );
        assert!((records[0].cost.unwrap() - 0.01).abs() < 1e-9);
        // Partial, no cost key, incomplete usage and a cost of zero.
        assert!(records[1..].iter().all(|r| r.cost.is_none()));
        assert_eq!(
            records.iter().map(|r| r.tokens.output).collect::<Vec<_>>(),
            [100, 200, 300, 400, 500]
        );
        assert_eq!(
            records.iter().map(|r| r.tokens.input).collect::<Vec<_>>(),
            [600, 1200, 1800, 2400, 3000]
        );
    }

    #[test]
    fn unreported_turns_add_nothing_and_a_reported_cost_survives_repricing() {
        let mut state = LogState::default();
        let entries = parse(
            &fixture("synthetic-grok-usage-unreported-costs.json"),
            &mut state,
            1_790_000_000.0,
        );
        let mut store = super::super::store::Store::default();
        store.apply(
            entries.clone(),
            "grok",
            Provider::Grok,
            true,
            None,
            1.0,
            1.0,
        );
        assert_eq!(store.records.len(), 5);
        assert_eq!(store.records.iter().filter(|r| r.cost.is_none()).count(), 4);
        let total: f64 = store.records.iter().filter_map(|r| r.cost).sum();
        assert!((total - 0.01).abs() < 1e-9);
        store.reprice();
        assert_eq!(store.records.iter().filter(|r| r.cost.is_none()).count(), 4);
        assert!(store.records[0].reported_cost);
        assert!((store.records[0].cost.unwrap() - 0.01).abs() < 1e-9);
        // Asked again, nothing counts twice.
        store.apply(entries, "grok", Provider::Grok, true, None, 1.0, 1.0);
        assert_eq!(store.records.len(), 5);
    }

    #[test]
    fn a_model_the_list_knows_is_not_priced_without_a_reported_cost() {
        let text = String::from_utf8(fixture("synthetic-grok-usage-unreported-costs.json"))
            .unwrap()
            .replace("grok-4.7-build", "gpt-5");
        let billable = Billable {
            tokens: Tokens {
                input: 600,
                output: 100,
                ..Default::default()
            },
            ..Default::default()
        };
        assert!(pricing::cost(&billable, "gpt-5").0.is_some());
        let mut state = LogState::default();
        let entries = parse(text.as_bytes(), &mut state, 1_790_000_000.0);
        let mut store = super::super::store::Store::default();
        store.apply(entries, "grok", Provider::Grok, true, None, 1.0, 1.0);
        assert_eq!(store.records.iter().filter(|r| r.cost.is_none()).count(), 4);
        store.reprice();
        assert_eq!(store.records.iter().filter(|r| r.cost.is_none()).count(), 4);
    }

    /// One read of the first turn of a fixture, changed by `change`.
    fn turn_read(change: impl FnOnce(&mut Value)) -> Vec<Entry> {
        let mut turn = json("grok-usage-one-turn.json")["turns"][0].clone();
        change(&mut turn);
        let text = serde_json::json!({"sessionId": "late", "turns": [turn]}).to_string();
        parse(text.as_bytes(), &mut LogState::default(), 1_790_000_000.0)
    }

    #[test]
    fn a_later_read_of_a_turn_decides_its_cost() {
        let apply = |store: &mut super::super::store::Store, entries: Vec<Entry>| {
            store.apply(entries, "late", Provider::Grok, true, None, 1.0, 1.0);
        };
        let complete = || turn_read(|_| {});
        let partial = || turn_read(|t| t["costIsPartial"] = true.into());

        let mut store = super::super::store::Store::default();
        apply(&mut store, complete());
        assert!(store.records[0].reported_cost && store.records[0].cost.is_some());
        let before = store.records[0].tokens.output;

        // The turn grew and its cost is now only partly known: the older,
        // lower cost must not stay.
        let grown = turn_read(|t| {
            t["costIsPartial"] = true.into();
            t["outputTokens"] = (t["outputTokens"].as_i64().unwrap() + 50).into();
        });
        apply(&mut store, grown);
        assert_eq!(store.records.len(), 1);
        assert_eq!(store.records[0].tokens.output, before + 50);
        assert!(store.records[0].cost.is_none() && !store.records[0].reported_cost);

        let mut same = super::super::store::Store::default();
        apply(&mut same, complete());
        apply(&mut same, partial());
        assert!(same.records[0].cost.is_none() && !same.records[0].reported_cost);

        let mut healed = super::super::store::Store::default();
        apply(&mut healed, partial());
        apply(&mut healed, complete());
        assert!(healed.records[0].reported_cost && healed.records[0].cost.is_some());
    }

    fn temporary(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "openbar-grok-{name}-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn set_modified(path: &Path, seconds: f64) {
        let time = std::time::UNIX_EPOCH + Duration::from_secs_f64(seconds);
        std::fs::File::options()
            .write(true)
            .open(path)
            .unwrap()
            .set_modified(time)
            .unwrap();
    }

    fn answer(stdout: &[u8], success: bool, timed_out: bool) -> Output {
        Output {
            success,
            timed_out,
            started: true,
            stdout: stdout.to_vec(),
        }
    }

    #[test]
    fn xais_own_grok_is_where_its_installer_puts_it() {
        let own = own_executable(Path::new("/home/me"));
        assert!(own.ends_with(if cfg!(windows) {
            ".grok/bin/grok.exe"
        } else {
            ".grok/bin/grok"
        }));
    }

    #[cfg(unix)]
    #[test]
    fn a_real_run_hands_over_what_the_cli_printed() {
        use std::os::unix::fs::PermissionsExt;
        let dir = temporary("run");
        let script = dir.join("grok");
        std::fs::write(
            &script,
            "#!/bin/sh\n[ \"$1 $2\" = \"usage s1\" ] || exit 1\necho noise >&2\necho '{\"turns\":[]}'\n",
        )
        .unwrap();
        std::fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();
        let ok = run(&script, "s1");
        assert!(ok.started && ok.success && !ok.timed_out);
        assert_eq!(json_from(&ok.stdout), Some(&b"{\"turns\":[]}"[..]));
        let unknown = run(&script, "s2");
        assert!(unknown.started && !unknown.success && !unknown.timed_out);
        let missing = run(&dir.join("absent"), "s1");
        assert!(!missing.started);
        // Something the CLI left running holds the pipe: what the CLI printed
        // counts, without waiting for it.
        let lingering = dir.join("lingering");
        std::fs::write(&lingering, "#!/bin/sh\nsleep 30 &\necho '{}'\n").unwrap();
        std::fs::set_permissions(&lingering, std::fs::Permissions::from_mode(0o755)).unwrap();
        let began = Instant::now();
        let held = run(&lingering, "s1");
        assert!(held.success && !held.timed_out);
        assert_eq!(held.stdout, b"{}\n");
        assert!(began.elapsed() < Duration::from_secs(10));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn the_cli_is_asked_only_when_a_session_changed() {
        let root = temporary("ask");
        let id = "00000000-0000-7000-8000-000000000010";
        let session = root.join("%2FUsers%2Fme%2Fcode%2Fapp").join(id);
        std::fs::create_dir_all(&session).unwrap();
        std::fs::write(session.join("summary.json"), "{}").unwrap();
        std::fs::write(session.join("updates.jsonl"), "{}\n").unwrap();
        set_modified(&session.join("summary.json"), 1_000.0);
        set_modified(&session.join("updates.jsonl"), 1_000.0);

        let asked = RefCell::new(Vec::<String>::new());
        let reply = RefCell::new(fixture("grok-usage-two-turns.json"));
        let status = Cell::new((true, false));
        let ask = |_: &Path, id: &str| {
            asked.borrow_mut().push(id.into());
            answer(&reply.borrow(), status.get().0, status.get().1)
        };
        let locate = || Some(PathBuf::from("grok"));
        let lines = RefCell::new(0usize);
        let look = |cursor: &mut Cursor, now: Time| {
            read_appended(cursor, now, &locate, &ask, &mut |_, _| {
                *lines.borrow_mut() += 1
            });
        };

        let mut cursor = Cursor::new(session.to_str().unwrap(), Provider::Grok);
        look(&mut cursor, 5_000.0);
        assert_eq!(*asked.borrow(), [id]);
        assert_eq!(*lines.borrow(), 1);
        assert_eq!(cursor.state.session, id);
        assert_eq!(cursor.state.project, "app");

        look(&mut cursor, 5_002.0);
        assert_eq!(
            asked.borrow().len(),
            1,
            "unchanged files are not asked about"
        );

        set_modified(&session.join("updates.jsonl"), 2_000.0);
        look(&mut cursor, 5_005.0);
        assert_eq!(asked.borrow().len(), 1, "at most every ten seconds");
        look(&mut cursor, 5_012.0);
        assert_eq!(asked.borrow().len(), 2);
        assert_eq!(*lines.borrow(), 1, "the same updatedAt is not read again");

        set_modified(&session.join("updates.jsonl"), 3_000.0);
        *reply.borrow_mut() = String::from_utf8(fixture("grok-usage-one-turn.json"))
            .unwrap()
            .replace(
                "2026-12-15T18:47:19.751855+00:00",
                "2026-12-16T09:00:00.000000+00:00",
            )
            .into_bytes();
        look(&mut cursor, 5_090.0);
        assert_eq!(asked.borrow().len(), 3);
        assert_eq!(*lines.borrow(), 2, "a newer updatedAt is read");

        // A session the CLI knows nothing of yet is no error and is not asked about again.
        let mut fresh = Cursor::new(session.to_str().unwrap(), Provider::Grok);
        status.set((false, false));
        *reply.borrow_mut() = fixture("grok-usage-no-usage.stderr.txt");
        look(&mut fresh, 6_000.0);
        look(&mut fresh, 6_200.0);
        assert_eq!(asked.borrow().len(), 4);
        assert_eq!(*lines.borrow(), 2);

        // A run that timed out is tried again.
        let mut slow = Cursor::new(session.to_str().unwrap(), Provider::Grok);
        status.set((false, true));
        look(&mut slow, 7_000.0);
        status.set((true, false));
        *reply.borrow_mut() = fixture("grok-usage-two-turns.json");
        look(&mut slow, 7_020.0);
        assert_eq!(asked.borrow().len(), 6);
        assert_eq!(*lines.borrow(), 3);

        // Grok not installed: nothing runs, nothing is said.
        let mut absent = Cursor::new(session.to_str().unwrap(), Provider::Grok);
        read_appended(&mut absent, 8_000.0, &|| None, &ask, &mut |_, _| {
            *lines.borrow_mut() += 1
        });
        assert_eq!(asked.borrow().len(), 6);
        assert_eq!(*lines.borrow(), 3);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn sessions_are_found_two_levels_down_and_only_when_written_lately() {
        let root = temporary("find");
        let make = |path: &str, files: &[&str]| {
            let dir = root.join(path);
            std::fs::create_dir_all(&dir).unwrap();
            for file in files {
                std::fs::write(dir.join(file), "x").unwrap();
            }
        };
        make(
            "%2FUsers%2Fme%2Fapp/recent",
            &["summary.json", "chat_history.jsonl"],
        );
        make("%2FUsers%2Fme%2Fapp/old", &["updates.jsonl"]);
        make("%2FUsers%2Fme%2Fapp/unrelated", &["chat_history.jsonl"]);
        make("%2FUsers%2Fme%2Fapp/.hidden", &["summary.json"]);
        std::fs::write(root.join("session_search.sqlite"), "x").unwrap();
        set_modified(&root.join("%2FUsers%2Fme%2Fapp/old/updates.jsonl"), 1_000.0);

        let found = discover(&root, super::super::model::now() - 3600.0);
        let names: Vec<_> = found
            .iter()
            .map(|(p, _)| {
                Path::new(p)
                    .file_name()
                    .unwrap()
                    .to_string_lossy()
                    .into_owned()
            })
            .collect();
        assert_eq!(names, ["recent"]);
        let recent = root.join("%2FUsers%2Fme%2Fapp").join("recent");
        assert_eq!(project_of(&recent), "app");
        // A Windows folder, and a path too long for a folder name.
        assert_eq!(
            project_of(Path::new(
                "C:/Users/me/.grok/sessions/C%3A%5CUsers%5Cme%5Crepo/s"
            )),
            "repo"
        );
        make("deep-0123456789abcdef/long", &["summary.json"]);
        std::fs::write(
            root.join("deep-0123456789abcdef/.cwd"),
            "/Users/me/a/very/long/deep\n",
        )
        .unwrap();
        assert_eq!(project_of(&root.join("deep-0123456789abcdef/long")), "deep");
        make("slug-without-cwd/s", &["summary.json"]);
        assert_eq!(project_of(&root.join("slug-without-cwd/s")), "");
        assert_eq!(percent_decode("%2FUsers%2Fme%20x%zz"), "/Users/me x%zz");
        assert_eq!(
            json_from(b"warning {x}\n{\"a\":1}\n"),
            Some(&b"{x}\n{\"a\":1}"[..])
        );
        let _ = std::fs::remove_dir_all(&root);
    }
}
