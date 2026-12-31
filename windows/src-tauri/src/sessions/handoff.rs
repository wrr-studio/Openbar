// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! What a turn left behind (#404): the files it changed, the checks it ran
//! with how they went, and what is still open. Read on the machine from what
//! the agents already report, with no AI call. The rules are shared with the
//! Mac; both run `Tests/Fixtures/handoff-commands.json` and
//! `handoff-replies.json`.

use std::collections::{HashMap, HashSet};
use std::sync::LazyLock;

use regex::Regex;
use serde::Serialize;
use serde_json::{Map, Value};

use super::file_diff::{self, Change, FileDiff};
use super::models::{TaskProgress, TaskState, char_count, clip_to, prefix, str_of};

/// Diffs kept for one turn, the latest ones.
pub const DIFFS_KEPT: usize = 30;
/// Files listed in one handoff; the ones beyond still count.
pub const FILES_KEPT: usize = 400;
/// Checks listed in one handoff, the latest ones.
pub const CHECKS_KEPT: usize = 40;
/// Characters kept of a check's command.
pub const LABEL_LIMIT: usize = 80;
/// Characters kept of a sentence read as an open item.
pub const SENTENCE_LIMIT: usize = 200;
/// Open items read from one reply.
pub const REPLY_ITEMS: usize = 20;
/// Tool ids remembered so a transcript read again counts nothing twice.
const SEEN_KEPT: usize = 10_000;

// MARK: Model

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum CheckKind {
    Test,
    Build,
    Lint,
    Typecheck,
    Format,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Outcome {
    Passed,
    Failed,
    /// It ended, but the agent never says whether it failed (Aider), or it
    /// was stopped or left running in the background.
    Unknown,
    Running,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HandoffFile {
    /// Relative to the session's folder; only with previews on.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub path: Option<String>,
    pub added: i64,
    pub removed: i64,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HandoffCheck {
    pub kind: CheckKind,
    /// The command's first line; only with previews on.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub label: Option<String>,
    pub outcome: Outcome,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub exit_code: Option<i64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum OpenSource {
    Task,
    Check,
    Reply,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HandoffOpen {
    pub source: OpenSource,
    /// What is open, in the agent's words; only with previews on.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub text: Option<String>,
}

/// What one turn changed, checked and left open, or the same across the
/// whole session.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Handoff {
    pub changed: Vec<HandoffFile>,
    pub changed_count: i64,
    pub added: i64,
    pub removed: i64,
    pub checks: Vec<HandoffCheck>,
    pub open: Vec<HandoffOpen>,
    pub open_count: i64,
    /// False with previews off, when the last reply was not read for open items.
    pub reply_read: bool,
    /// The turn's changes as diffs, with previews on.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub diffs: Option<Vec<FileDiff>>,
    /// Every file changed, as the keys of its path (#618).
    #[serde(skip)]
    pub changed_keys: Vec<u64>,
}

// MARK: What a tool brings

/// A check a shell tool runs, as known when it starts. Only the kind, a key
/// and, with previews, the first line of the command are kept.
#[derive(Clone, Debug, PartialEq)]
pub struct CheckRun {
    pub kind: CheckKind,
    pub key: u64,
    pub label: Option<String>,
    /// Left running in the background: its call ending says nothing of how it went.
    pub background: bool,
    /// Another part of the shell command can mask this check's failure.
    masked: bool,
}

impl CheckRun {
    /// The command as stated, shell and all: the kind is read through up
    /// to four shells, and the key and label come from the innermost command.
    pub fn of(command: &str, previews: bool) -> Option<Self> {
        let mut masked = false;
        let kind = classify_within(command, 0, &mut masked)?;
        let inner = shell_inner(command);
        Some(Self {
            kind,
            key: command_key(&inner),
            label: previews.then(|| label(&inner)).filter(|l| !l.is_empty()),
            background: false,
            masked,
        })
    }
}

/// A file a tool changed: the path only to tell files apart, kept as text
/// with previews on.
#[derive(Clone, Debug, PartialEq)]
pub struct EditSeen {
    pub key: u64,
    pub path: Option<String>,
    pub added: i64,
    pub removed: i64,
    pub diff: Option<FileDiff>,
}

impl EditSeen {
    pub fn new(
        path: &str,
        added: i64,
        removed: i64,
        diff: Option<FileDiff>,
        previews: bool,
    ) -> Self {
        Self {
            key: fnv1a(path.as_bytes()),
            path: previews.then(|| path.to_owned()),
            added,
            removed,
            diff: diff.filter(|_| previews),
        }
    }
}

/// What a tool call adds to the handoff, carried with it from where its
/// input was read to where the session is kept.
#[derive(Clone, Debug, PartialEq)]
pub enum Seen {
    Check(CheckRun),
    /// Counted once the tool ends well (agents told of through hooks; Claude
    /// Code's edits come from its transcript instead).
    Edit(EditSeen),
}

/// The command a shell tool runs, from its input.
fn command_of(input: &Map<String, Value>) -> Option<String> {
    for key in ["command", "cmd", "commandLine", "script"] {
        match input.get(key) {
            Some(Value::String(text)) if !text.trim().is_empty() => return Some(text.clone()),
            Some(Value::Array(parts)) => {
                let parts: Vec<&str> = parts.iter().filter_map(Value::as_str).collect();
                if !parts.is_empty() {
                    return Some(parts.join(" "));
                }
            }
            _ => {}
        }
    }
    None
}

/// The check a Bash or PowerShell call runs, if it runs one.
pub fn check_of(tool: &str, input: &Map<String, Value>, previews: bool) -> Option<CheckRun> {
    if !matches!(tool, "Bash" | "PowerShell") {
        return None;
    }
    let command = command_of(input)?;
    let mut run = CheckRun::of(&command, previews)?;
    run.background = input.get("run_in_background").and_then(Value::as_bool) == Some(true);
    Some(run)
}

/// The file an Edit or Write call of an agent heard through hooks changes,
/// with its lines read from the call alone (no file is read).
pub fn edit_of(tool: &str, input: &Map<String, Value>, previews: bool) -> Option<EditSeen> {
    if !matches!(tool, "Edit" | "MultiEdit" | "Write" | "NotebookEdit") {
        return None;
    }
    let diff = file_diff::diffs_with(tool, input, None, &|_| None, &|_| false)
        .into_iter()
        .next();
    let path = match &diff {
        Some(diff) => diff.path.clone(),
        None => [
            "file_path",
            "filePath",
            "path",
            "absolute_path",
            "notebook_path",
        ]
        .iter()
        .find_map(|key| str_of(input.get(*key)).filter(|p| !p.is_empty()))?
        .to_owned(),
    };
    let (added, removed) = diff
        .as_ref()
        .map_or((0, 0), |d| (d.added as i64, d.removed as i64));
    Some(EditSeen::new(&path, added, removed, diff, previews))
}

/// What a tool call of an agent heard through hooks brings to the handoff.
pub fn seen_of(tool: &str, input: &Map<String, Value>, previews: bool) -> Option<Box<Seen>> {
    check_of(tool, input, previews)
        .map(Seen::Check)
        .or_else(|| edit_of(tool, input, previews).map(Seen::Edit))
        .map(Box::new)
}

/// Whether a failed tool's result says the person refused or denied it, or
/// stopped it: how its check went is then unknown, not failed.
pub fn refused_or_stopped(result: &str) -> bool {
    let text = result.trim_start();
    if text.starts_with("The user doesn't want to proceed")
        || text.starts_with("The user doesn\u{2019}t want to proceed")
    {
        return true;
    }
    let lower = text.to_lowercase();
    lower.contains("tool use was rejected")
        || lower.contains("interrupted by user")
        || lower
            .find("permission to use")
            .is_some_and(|at| lower[at..].contains("denied"))
}

/// A Claude Code edit's diff, from its result's patch (with previews only).
pub fn patch_diff(outcome: &Map<String, Value>, path: &str) -> Option<FileDiff> {
    let diff = match outcome.get("structuredPatch").and_then(Value::as_array) {
        Some(hunks) if !hunks.is_empty() => {
            let mut text = String::new();
            for hunk in hunks {
                let n = |key: &str| hunk.get(key).and_then(Value::as_i64).unwrap_or(0);
                text.push_str(&format!(
                    "@@ -{},{} +{},{} @@\n",
                    n("oldStart"),
                    n("oldLines"),
                    n("newStart"),
                    n("newLines")
                ));
                for line in hunk
                    .get("lines")
                    .and_then(Value::as_array)
                    .into_iter()
                    .flatten()
                    .filter_map(Value::as_str)
                {
                    text.push_str(line);
                    text.push('\n');
                }
            }
            file_diff::patch(path, &text, None).into_iter().next()
        }
        _ if str_of(outcome.get("type")) == Some("create") => file_diff::patch(
            path,
            str_of(outcome.get("content")).unwrap_or(""),
            Some(Change::Add),
        )
        .into_iter()
        .next(),
        _ => None,
    }?;
    file_diff::limited(vec![diff]).into_iter().next()
}

// MARK: Ledger

#[derive(Clone, Debug, PartialEq)]
struct FileEntry {
    key: u64,
    path: Option<String>,
    added: i64,
    removed: i64,
}

#[derive(Clone, Debug, PartialEq)]
struct CheckEntry {
    /// The call that ran it last, which its end names.
    tool: String,
    key: u64,
    kind: CheckKind,
    label: Option<String>,
    outcome: Outcome,
    exit_code: Option<i64>,
    unknown_on_success: bool,
    /// Refused, denied or interrupted: how it went stays unknown, whatever
    /// is heard of its call after.
    stopped: bool,
}

/// What a stretch of a session changed and checked: one turn, or all of it.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Ledger {
    /// The first files changed, listed.
    files: Vec<FileEntry>,
    /// Files changed beyond those listed, by key, still counted with
    /// their lines.
    more_files: HashSet<u64>,
    more_added: i64,
    more_removed: i64,
    checks: Vec<CheckEntry>,
    /// The latest diffs, each with its edit's place in the turn.
    diffs: Vec<(usize, FileDiff)>,
    /// Each edit counted, by its call, at its place in the turn: a diff
    /// purged comes back there when the transcript is read again.
    order: HashMap<String, usize>,
    next: usize,
}

impl Ledger {
    pub fn is_empty(&self) -> bool {
        self.files.is_empty() && self.more_files.is_empty() && self.checks.is_empty()
    }

    /// An edit counted, by the call `id`; `diffs` for the turn's ledger,
    /// which keeps them.
    fn edited(&mut self, id: &str, edit: &EditSeen, diffs: bool) {
        let listed = self.files.len();
        match self.files.iter_mut().find(|f| f.key == edit.key) {
            Some(file) => {
                file.added += edit.added;
                file.removed += edit.removed;
                if file.path.is_none() {
                    file.path = edit.path.clone();
                }
            }
            None if listed < FILES_KEPT => {
                self.files.push(FileEntry {
                    key: edit.key,
                    path: edit.path.clone(),
                    added: edit.added,
                    removed: edit.removed,
                });
            }
            None => {
                self.more_files.insert(edit.key);
                self.more_added += edit.added;
                self.more_removed += edit.removed;
            }
        }
        if !diffs {
            return;
        }
        let place = self.next;
        self.next += 1;
        if !id.is_empty() {
            self.order.insert(id.to_owned(), place);
        }
        if let Some(diff) = &edit.diff {
            self.diffs.push((place, diff.clone()));
            self.trim_diffs();
        }
    }

    /// An edit counted before, told of again as its transcript is read once
    /// more: what previews going off took comes back, nothing counts twice.
    fn recalled(&mut self, id: &str, edit: &EditSeen, diffs: bool) {
        if let Some(path) = &edit.path
            && let Some(file) = self
                .files
                .iter_mut()
                .find(|f| f.key == edit.key && f.path.is_none())
        {
            file.path = Some(path.clone());
        }
        if !diffs {
            return;
        }
        if let (Some(&place), Some(diff)) = (self.order.get(id), &edit.diff)
            && !self.diffs.iter().any(|(known, _)| *known == place)
        {
            let at = self.diffs.partition_point(|(known, _)| *known < place);
            self.diffs.insert(at, (place, diff.clone()));
            self.trim_diffs();
        }
    }

    fn trim_diffs(&mut self) {
        if self.diffs.len() > DIFFS_KEPT {
            let excess = self.diffs.len() - DIFFS_KEPT;
            self.diffs.drain(..excess);
        }
    }

    /// The latest run of a command wins, and stands where it ran.
    fn started(&mut self, tool: &str, run: &CheckRun) {
        self.checks.retain(|c| c.key != run.key);
        self.checks.push(CheckEntry {
            tool: tool.to_owned(),
            key: run.key,
            kind: run.kind,
            label: run.label.clone(),
            outcome: Outcome::Running,
            exit_code: None,
            unknown_on_success: run.background || run.masked,
            stopped: false,
        });
        if self.checks.len() > CHECKS_KEPT {
            let excess = self.checks.len() - CHECKS_KEPT;
            self.checks.drain(..excess);
        }
    }

    /// A check told of again as its transcript is read once more: its
    /// command comes back if previews going off took it.
    fn relabeled(&mut self, tool: &str, run: &CheckRun) {
        if let Some(check) = self
            .checks
            .iter_mut()
            .find(|c| c.tool == tool && c.label.is_none())
        {
            check.label = run.label.clone();
        }
    }

    fn finished(&mut self, tool: &str, outcome: Outcome, exit_code: Option<i64>) {
        if let Some(check) = self
            .checks
            .iter_mut()
            .find(|c| c.tool == tool && !c.stopped)
        {
            check.outcome = if check.unknown_on_success && outcome == Outcome::Passed {
                Outcome::Unknown
            } else {
                outcome
            };
            if exit_code.is_some() {
                check.exit_code = exit_code;
            }
        }
    }

    fn stopped(&mut self, tool: &str) {
        if let Some(check) = self.checks.iter_mut().find(|c| c.tool == tool) {
            check.outcome = Outcome::Unknown;
            check.stopped = true;
        }
    }

    /// The turn ended: a check still running was stopped with it, or went
    /// on in the background where nobody tells how it went.
    fn settle(&mut self) {
        for check in &mut self.checks {
            if check.outcome == Outcome::Running {
                check.outcome = Outcome::Unknown;
            }
        }
    }

    fn purge(&mut self) {
        for file in &mut self.files {
            file.path = None;
        }
        for check in &mut self.checks {
            check.label = None;
        }
        self.diffs.clear();
    }

    /// The checks that failed, as open items, in the order they ran.
    fn failed(&self, previews: bool) -> Vec<HandoffOpen> {
        self.checks
            .iter()
            .filter(|c| c.outcome == Outcome::Failed)
            .map(|c| HandoffOpen {
                source: OpenSource::Check,
                text: c.label.clone().filter(|_| previews),
            })
            .collect()
    }

    /// The handoff this ledger reads as, with what is open.
    fn build(
        &self,
        open: &[HandoffOpen],
        reply_read: bool,
        cwd: &str,
        previews: bool,
    ) -> Option<Handoff> {
        if self.is_empty() && open.is_empty() {
            return None;
        }
        let changed: Vec<HandoffFile> = self
            .files
            .iter()
            .map(|f| HandoffFile {
                path: f
                    .path
                    .as_deref()
                    .filter(|_| previews)
                    .map(|p| relative(p, cwd)),
                added: f.added,
                removed: f.removed,
            })
            .collect();
        Some(Handoff {
            changed_count: (self.files.len() + self.more_files.len()) as i64,
            added: self.files.iter().map(|f| f.added).sum::<i64>() + self.more_added,
            removed: self.files.iter().map(|f| f.removed).sum::<i64>() + self.more_removed,
            changed,
            changed_keys: self
                .files
                .iter()
                .map(|f| f.key)
                .chain(self.more_files.iter().copied())
                .collect::<std::collections::BTreeSet<_>>()
                .into_iter()
                .collect(),
            checks: self
                .checks
                .iter()
                .map(|c| HandoffCheck {
                    kind: c.kind,
                    label: c.label.clone().filter(|_| previews),
                    outcome: c.outcome,
                    exit_code: c.exit_code,
                })
                .collect(),
            open_count: open.len() as i64,
            open: open.to_vec(),
            reply_read,
            // Each file named as the session's folder sees it, as `changed` does.
            diffs: (previews && !self.diffs.is_empty()).then(|| {
                self.diffs
                    .iter()
                    .map(|(_, diff)| FileDiff {
                        path: relative(&diff.path, cwd),
                        ..diff.clone()
                    })
                    .collect()
            }),
        })
    }
}

/// A session's handoff state: the turn under way or last ended, the whole
/// session, and the edits waiting for their call to end.
#[derive(Clone, Debug, Default)]
pub struct Ledgers {
    pub turn: Ledger,
    pub whole: Ledger,
    /// The turn before the one begun last, for a turn that turns out never
    /// to have run (Claude Code busy a moment writing a recap).
    before: Option<Ledger>,
    pending: HashMap<String, EditSeen>,
    /// Edits and checks already counted, by their call.
    seen: HashSet<String>,
    /// A turn begun and not ended yet.
    open: bool,
}

impl Ledgers {
    /// A turn begins: its ledger starts empty.
    pub fn begin(&mut self) {
        self.whole.settle();
        self.before = Some(std::mem::take(&mut self.turn));
        self.pending.clear();
        self.open = true;
    }

    /// A turn begins unless one is under way already: for an agent that
    /// tells of a turn more than once (Codex's status, its turn and its items).
    pub fn begin_once(&mut self) {
        if !self.open {
            self.begin();
        }
    }

    /// A turn was begun and has not ended.
    pub fn is_open(&self) -> bool {
        self.open
    }

    /// The turn last begun never ran: the one before it stands again.
    pub fn restore(&mut self) {
        if let Some(before) = self.before.take()
            && self.turn.is_empty()
        {
            self.turn = before;
            self.open = false;
        }
    }

    /// The turn ended. An edit whose call never said it ended stopped with
    /// the turn, and counts for nothing.
    pub fn end(&mut self) {
        self.turn.settle();
        self.whole.settle();
        self.pending.clear();
        self.open = false;
    }

    /// First time only: a transcript read again from its start tells of
    /// every call once more.
    fn first(&mut self, id: &str) -> bool {
        if id.is_empty() {
            return true;
        }
        if self.seen.len() >= SEEN_KEPT {
            self.seen.clear();
        }
        self.seen.insert(id.to_owned())
    }

    /// A file changed, by the call `id`.
    pub fn edited(&mut self, id: &str, edit: EditSeen) {
        if !self.first(&format!("edit:{id}")) {
            self.turn.recalled(id, &edit, true);
            self.whole.recalled(id, &edit, false);
            return;
        }
        self.turn.edited(id, &edit, true);
        self.whole.edited(id, &edit, false);
    }

    /// A call began that runs a check, or will change a file once it ends well.
    pub fn started(&mut self, tool: &str, seen: Seen) {
        match seen {
            Seen::Check(run) => {
                if !self.first(&format!("check:{tool}")) {
                    self.turn.relabeled(tool, &run);
                    self.whole.relabeled(tool, &run);
                    return;
                }
                self.turn.started(tool, &run);
                self.whole.started(tool, &run);
            }
            Seen::Edit(edit) => {
                self.pending.insert(tool.to_owned(), edit);
            }
        }
    }

    /// The call ended: failed, ended well, or None when the agent never says.
    pub fn finished(&mut self, tool: &str, failed: Option<bool>, exit_code: Option<i64>) {
        let outcome = match failed {
            Some(true) => Outcome::Failed,
            Some(false) => Outcome::Passed,
            None => Outcome::Unknown,
        };
        self.turn.finished(tool, outcome, exit_code);
        self.whole.finished(tool, outcome, exit_code);
        if let Some(edit) = self.pending.remove(tool)
            && failed != Some(true)
        {
            self.edited(tool, edit);
        }
    }

    /// The call was refused, denied or interrupted, or the turn stopped
    /// before it said it ended: its check went nowhere anyone can tell, and
    /// its edit counts for nothing.
    pub fn stopped(&mut self, tool: &str) {
        self.turn.stopped(tool);
        self.whole.stopped(tool);
        self.pending.remove(tool);
    }

    /// Previews went off: every path, command and diff goes.
    pub fn purge(&mut self) {
        self.turn.purge();
        self.whole.purge();
        if let Some(before) = &mut self.before {
            before.purge();
        }
        for edit in self.pending.values_mut() {
            edit.path = None;
            edit.diff = None;
        }
    }

    /// The handoff of the last turn and of the whole session, once the turn
    /// ended; none while a turn runs, nor for a turn that did nothing. Both
    /// name the same open items: the turn's.
    pub fn handoffs(
        &self,
        ended: bool,
        tasks: Option<&TaskProgress>,
        last_text: Option<&str>,
        cwd: &str,
        previews: bool,
    ) -> (Option<Handoff>, Option<Handoff>) {
        if !ended {
            return (None, None);
        }
        let open = open_items(
            tasks,
            self.turn.failed(previews),
            last_text.filter(|_| previews),
            previews,
        );
        let turn = self.turn.build(&open, previews, cwd, previews);
        let mut whole = self.whole.build(&open, previews, cwd, previews);
        if let Some(whole) = &mut whole {
            // The diffs stay with the turn's handoff, which pages through them.
            whole.diffs = None;
        }
        (turn, whole)
    }
}

/// What is open: the tasks not done, then the checks that failed, then the
/// reply's items (with previews) that name no task again.
fn open_items(
    tasks: Option<&TaskProgress>,
    failed: Vec<HandoffOpen>,
    reply: Option<&str>,
    previews: bool,
) -> Vec<HandoffOpen> {
    let mut open = Vec::new();
    let mut titles: HashSet<String> = HashSet::new();
    if let Some(tasks) = tasks {
        if previews && !tasks.items.is_empty() {
            for item in &tasks.items {
                titles.insert(item.title.to_lowercase());
                if item.state != TaskState::Done {
                    open.push(HandoffOpen {
                        source: OpenSource::Task,
                        text: Some(item.title.clone()).filter(|t| !t.is_empty()),
                    });
                }
            }
        } else {
            for _ in 0..(tasks.total - tasks.done).max(0) {
                open.push(HandoffOpen {
                    source: OpenSource::Task,
                    text: None,
                });
            }
        }
    }
    open.extend(failed);
    if let Some(reply) = reply {
        for item in parse_open_items(reply) {
            if titles.contains(&item.to_lowercase()) {
                continue;
            }
            open.push(HandoffOpen {
                source: OpenSource::Reply,
                text: Some(item),
            });
        }
    }
    open
}

/// Whether a path looks like a Windows one: a drive letter, or backslashes.
fn windows_like(path: &str) -> bool {
    let mut chars = path.chars();
    path.contains('\\')
        || (chars.next().is_some_and(|c| c.is_ascii_alphabetic()) && chars.next() == Some(':'))
}

/// The path as the session's folder sees it. A Windows path matches its
/// folder whatever the case and whichever slashes; the rest stays as written.
fn relative(path: &str, cwd: &str) -> String {
    let cwd = cwd.trim_end_matches(['/', '\\']);
    if cwd.is_empty() {
        return path.to_owned();
    }
    let loose = windows_like(path) || windows_like(cwd);
    let same = |a: char, b: char| {
        if !loose {
            return a == b;
        }
        let slash = |c: char| c == '/' || c == '\\';
        (slash(a) && slash(b)) || a.to_lowercase().eq(b.to_lowercase())
    };
    let mut rest = path.char_indices();
    for wanted in cwd.chars() {
        match rest.next() {
            Some((_, c)) if same(c, wanted) => {}
            _ => return path.to_owned(),
        }
    }
    let rest = rest.as_str();
    match rest.strip_prefix(['/', '\\']) {
        Some(inside) if !inside.is_empty() => inside.to_owned(),
        _ => path.to_owned(),
    }
}

// MARK: Commands

/// FNV-1a, 64 bits.
pub fn fnv1a(bytes: &[u8]) -> u64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for byte in bytes {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    hash
}

/// The key two runs of one command share: its words, however spaced.
pub fn command_key(command: &str) -> u64 {
    fnv1a(
        command
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
            .as_bytes(),
    )
}

/// The command's first line, clipped.
pub fn label(command: &str) -> String {
    let line = command.trim().lines().next().unwrap_or("").trim();
    if char_count(line) > LABEL_LIMIT {
        format!("{}…", prefix(line, LABEL_LIMIT - 1))
    } else {
        line.to_owned()
    }
}

/// Shells read through, one inside another, before a command is let be.
const SHELL_DEPTH: usize = 4;

/// Whether `shell flag '…'` runs the command it is given: `bash -c`, `sh
/// -lc`, `zsh -ec` and the like, any cluster of short flags with a `c`.
fn runs_given(shell: &str, flag: &str) -> bool {
    let cluster = flag
        .strip_prefix('-')
        .filter(|f| !f.is_empty() && f.chars().all(|c| c.is_ascii_alphabetic()));
    matches!(
        basename(shell).as_str(),
        "bash" | "sh" | "zsh" | "dash" | "fish"
    ) && cluster.is_some_and(|f| f.contains('c'))
}

/// The command one shell is given, if the command is a shell given one.
fn given_command(command: &str) -> Option<String> {
    let (shell, rest) = command.trim_start().split_once(char::is_whitespace)?;
    let (flag, rest) = rest.trim_start().split_once(char::is_whitespace)?;
    if !runs_given(shell, flag) {
        return None;
    }
    let rest = rest.trim();
    if rest.starts_with(['\'', '"']) {
        words_of(rest).into_iter().next()
    } else {
        Some(rest.to_owned()).filter(|r| !r.is_empty())
    }
}

/// The command a shell runs for `bash -lc '…'`, `sh -c "…"` and the like,
/// as Codex states its commands, through up to four shells; anything else
/// as it came.
pub fn shell_inner(command: &str) -> String {
    let mut command = command.trim().to_owned();
    for _ in 0..SHELL_DEPTH {
        match given_command(&command) {
            Some(inner) => command = inner.trim().to_owned(),
            None => break,
        }
    }
    command
}

/// A tool's name as it is run: its file's name, lowercased, without the
/// Windows ending.
fn basename(word: &str) -> String {
    let word = word.trim_matches(['"', '\'']);
    let name = word
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or(word)
        .to_lowercase();
    for end in [".exe", ".cmd", ".bat"] {
        if let Some(stem) = name.strip_suffix(end) {
            return stem.to_owned();
        }
    }
    name
}

/// What kind of check a shell command runs, from the first of its parts
/// that runs one; none for a command that runs no check.
pub fn classify_command(command: &str) -> Option<CheckKind> {
    classify_within(command, 0, &mut false)
}

/// `depth`: the shells read through to reach this command.
fn classify_within(command: &str, depth: usize, masked: &mut bool) -> Option<CheckKind> {
    let parts = segments(command);
    for (i, &(segment, before)) in parts.iter().enumerate() {
        if let Some(kind) = classify_segment(segment, depth, masked) {
            // A fallback may never run. After a check only && preserves a
            // failure all the way to the exit status reported by the shell.
            *masked |= before == "||" || parts[i + 1..].iter().any(|&(_, op)| op != "&&");
            return Some(kind);
        }
    }
    None
}

/// A command's parts, split at `&&`, `||`, `;`, `|` and new lines outside
/// quotes: quoted words never split a command, and a quote never closed
/// takes the rest of it, as a shell's does. In double quotes `\"` is no
/// end; outside quotes a backslash is just a character (Windows paths).
fn segments(command: &str) -> Vec<(&str, &str)> {
    let mut before = "";
    let mut parts = Vec::new();
    let mut quote: Option<char> = None;
    let mut start = 0;
    let mut chars = command.char_indices().peekable();
    while let Some((at, c)) = chars.next() {
        if let Some(open) = quote {
            if open == '"' && c == '\\' {
                chars.next();
            } else if c == open {
                quote = None;
            }
            continue;
        }
        let end = match c {
            '\'' | '"' => {
                quote = Some(c);
                continue;
            }
            '&' | '|' if chars.peek().is_some_and(|(_, next)| *next == c) => {
                chars.next();
                at + 2
            }
            ';' | '|' | '\n' | '\r' => at + 1,
            _ => continue,
        };
        let part = command[start..at].trim();
        if !part.is_empty() {
            parts.push((part, before));
            before = &command[at..end];
        }
        start = end;
    }
    let last = command[start..].trim();
    if !last.is_empty() {
        parts.push((last, before));
    }
    parts
}

/// A part's words as a shell reads them: quotes keep spaces in, and go;
/// in double quotes a backslash takes the `"`, `\`, `$` or `` ` `` after it.
fn words_of(segment: &str) -> Vec<String> {
    let mut words = Vec::new();
    let mut word = String::new();
    let mut in_word = false;
    let mut quote: Option<char> = None;
    let mut chars = segment.chars().peekable();
    while let Some(c) = chars.next() {
        match quote {
            Some('"') if c == '\\' => match chars.peek() {
                Some(&next @ ('"' | '\\' | '$' | '`')) => {
                    word.push(next);
                    chars.next();
                }
                _ => word.push(c),
            },
            Some(open) if c == open => quote = None,
            Some(_) => word.push(c),
            None if c == '\'' || c == '"' => {
                quote = Some(c);
                in_word = true;
            }
            None if c.is_whitespace() => {
                if in_word {
                    words.push(std::mem::take(&mut word));
                    in_word = false;
                }
            }
            None => {
                word.push(c);
                in_word = true;
            }
        }
    }
    if in_word {
        words.push(word);
    }
    words
}

fn is_assignment(word: &str) -> bool {
    let Some((name, _)) = word.split_once('=') else {
        return false;
    };
    let mut chars = name.chars();
    chars
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic() || c == '_')
        && chars.all(|c| c.is_ascii_alphanumeric() || c == '_')
}

fn is_redirection(word: &str) -> bool {
    word.starts_with('>')
        || word.starts_with('<')
        || word.starts_with("2>")
        || word.starts_with("1>")
        || word.starts_with("&>")
}

/// `python`, `python3`, `python3.11` and the like, or Windows' `py`.
fn is_python(name: &str) -> bool {
    name == "py"
        || name
            .strip_prefix("python")
            .is_some_and(|rest| rest.chars().all(|c| c.is_ascii_digit() || c == '.'))
}

/// Leading flags go.
fn skip_flags(mut words: &[String]) -> &[String] {
    while words.first().is_some_and(|w| w.starts_with('-')) {
        words = &words[1..];
    }
    words
}

/// Skip options and the service or container name. Detached invocations
/// report startup rather than the result of the command inside.
fn docker_command(mut args: &[String]) -> Option<&[String]> {
    let compose = args.first()?.as_str() == "compose";
    if compose {
        args = &args[1..];
        while args.first()?.starts_with('-') {
            if matches!(args[0].as_str(), "--dry-run" | "--help") {
                return None;
            }
            let takes_value = matches!(
                args[0].as_str(),
                "-f" | "--file"
                    | "-p"
                    | "--project-name"
                    | "--profile"
                    | "--project-directory"
                    | "--env-file"
            );
            args = args.get(1 + usize::from(takes_value)..)?;
        }
    }
    let action = args.first()?.as_str();
    if action != "exec" && !(compose && action == "run") {
        return None;
    }
    args = &args[1..];
    while args.first()?.starts_with('-') {
        let n = match args[0].as_str() {
            "-d" | "--detach" | "--detach=true" | "--help" | "--dry-run" | "--entrypoint" => {
                return None;
            }
            arg if arg.starts_with("--entrypoint=") => return None,
            "-e" | "--env" | "--env-file" | "-u" | "--user" | "-w" | "--workdir" | "--index"
            | "--name" | "-v" | "--volume" | "-p" | "--publish" | "-l" | "--label" | "--pull" => 2,
            _ => 1,
        };
        args = args.get(n..)?;
    }
    args.get(1..)
}

fn classify_segment(segment: &str, depth: usize, masked: &mut bool) -> Option<CheckKind> {
    // Redirections go, with the file a bare `>` names.
    let mut all: Vec<String> = Vec::new();
    let mut skip_next = false;
    for word in words_of(segment) {
        if skip_next {
            skip_next = false;
            continue;
        }
        if is_redirection(&word) {
            skip_next = word.ends_with('>') || word.ends_with('<');
            continue;
        }
        all.push(word);
    }
    let mut words: &[String] = &all;
    // Settings, then wrappers, as long as they lead.
    loop {
        while words.first().is_some_and(|w| is_assignment(w)) {
            words = &words[1..];
        }
        let head = basename(words.first()?);
        let second = words.get(1).map(String::as_str);
        match head.as_str() {
            // A shell given the command to run: that command decides,
            // through so many shells.
            _ if words.len() > 2 && runs_given(&head, second.unwrap_or("")) => {
                return (depth < SHELL_DEPTH)
                    .then(|| classify_within(&words[2], depth + 1, masked))
                    .flatten();
            }
            "docker" => words = docker_command(&words[1..])?,
            "sudo" | "time" | "npx" | "bunx" | "pnpx" | "xvfb-run" | "env" => {
                words = skip_flags(&words[1..]);
            }
            "nice" => {
                words = &words[1..];
                if words.first().is_some_and(|w| w == "-n") {
                    words = &words[words.len().min(2)..];
                }
                words = skip_flags(words);
            }
            "timeout" => {
                words = skip_flags(&words[1..]);
                if !words.is_empty() {
                    words = &words[1..];
                }
            }
            "bundle" | "pnpm" | "yarn" if second == Some("exec") => words = &words[2..],
            "bun" if second == Some("x") => words = &words[2..],
            "uv" | "poetry" | "pipenv" | "pdm" if second == Some("run") => words = &words[2..],
            _ if is_python(&head) => {
                // Its own flags, then `-m` and the module it runs.
                let mut at = 1;
                let mut module = None;
                while let Some(word) = words.get(at) {
                    match word.as_str() {
                        "-m" => {
                            module = Some(at + 1);
                            break;
                        }
                        "-X" | "-W" => at += 2,
                        _ if word.starts_with('-') => at += 1,
                        _ => break,
                    }
                }
                match module {
                    Some(at) if at < words.len() => words = &words[at..],
                    _ => break,
                }
            }
            _ => break,
        }
    }
    let tool = basename(words.first()?);
    let args: Vec<&str> = words[1..].iter().map(String::as_str).collect();
    let has = |flag: &str| args.contains(&flag);
    let plain: Vec<&str> = args
        .iter()
        .copied()
        .filter(|a| !a.starts_with('-') && !a.starts_with('+'))
        .collect();
    let first = plain.first().copied();
    // A query, compile-only run or explicit watch is not a completed test.
    // Bare vitest can run once in CI.
    if has("--help")
        || (tool == "cargo" && has("--no-run"))
        || (matches!(tool.as_str(), "pytest" | "py.test")
            && (has("--collect-only") || has("--collectonly") || has("--co")))
        || (matches!(
            tool.as_str(),
            "jest" | "vitest" | "npm" | "yarn" | "pnpm" | "bun"
        ) && args.iter().enumerate().any(|(i, arg)| match *arg {
            "--listTests=true" | "--watch=true" | "--watchAll=true" => true,
            "--listTests" | "--watch" | "--watchAll" => args.get(i + 1) != Some(&"false"),
            _ => false,
        }))
        || (tool == "vitest" && first == Some("watch"))
    {
        return None;
    }
    use CheckKind::*;
    match tool.as_str() {
        "npm" | "yarn" | "pnpm" | "bun" => package_script(&tool, &args),
        "tsc" | "vue-tsc" => Some(Typecheck),
        "vitest" | "jest" | "mocha" | "ava" | "karma" => Some(Test),
        "playwright" => (first == Some("test")).then_some(Test),
        "cypress" => (first == Some("run")).then_some(Test),
        "eslint" | "oxlint" | "stylelint" | "swiftlint" | "flake8" | "pylint" | "rubocop"
        | "golangci-lint" => Some(Lint),
        "ruff" => match first {
            None | Some("check") => Some(Lint),
            Some("format") => has("--check").then_some(Format),
            _ => None,
        },
        "biome" => matches!(first, Some("lint" | "check")).then_some(Lint),
        "prettier" => {
            (has("--check") || has("-c") || has("--list-different") || has("-l")).then_some(Format)
        }
        "black" => has("--check").then_some(Format),
        "gofmt" => has("-l").then_some(Format),
        "mypy" | "pyright" => Some(Typecheck),
        "pytest" | "py.test" | "tox" | "nox" | "unittest" => Some(Test),
        "swift" => match first {
            Some("test") => Some(Test),
            Some("build") => Some(Build),
            _ => None,
        },
        "xcodebuild" => Some(
            if args
                .iter()
                .any(|a| *a == "test" || *a == "test-without-building")
            {
                Test
            } else {
                Build
            },
        ),
        "cargo" => match first {
            Some("test" | "nextest" | "t") => Some(Test),
            Some("build" | "b") => Some(Build),
            Some("check" | "c") => Some(Typecheck),
            Some("clippy") => Some(Lint),
            Some("fmt") => has("--check").then_some(Format),
            _ => None,
        },
        "go" => match first {
            Some("test") => Some(Test),
            Some("build") => Some(Build),
            Some("vet") => Some(Lint),
            _ => None,
        },
        "make" | "just" | "task" => {
            // Flags go, with the folder or file some name, and the number
            // `-j` or `-l` may take; the first target decides.
            let number = |word: &str| {
                word.chars().any(|c| c.is_ascii_digit())
                    && word.chars().all(|c| c.is_ascii_digit() || c == '.')
            };
            let mut target = None;
            let mut rest = args.iter().peekable();
            while let Some(arg) = rest.next() {
                if matches!(*arg, "-j" | "-l") {
                    if rest.peek().is_some_and(|next| number(next)) {
                        rest.next();
                    }
                } else if matches!(
                    *arg,
                    "-C" | "-f"
                        | "--file"
                        | "--directory"
                        | "--justfile"
                        | "--working-directory"
                        | "-I"
                        | "-o"
                        | "-W"
                ) {
                    rest.next();
                } else if arg.starts_with('-') || is_assignment(arg) {
                    continue;
                } else {
                    target = Some(*arg);
                    break;
                }
            }
            match target {
                None | Some("build" | "all") => Some(Build),
                Some("test" | "tests" | "check") => Some(Test),
                Some("lint") => Some(Lint),
                Some("typecheck") => Some(Typecheck),
                _ => None,
            }
        }
        "gradle" | "gradlew" => plain.iter().find_map(|task| {
            let task = task.rsplit(':').next().unwrap_or(task);
            match task {
                "test" | "check" => Some(Test),
                "lint" => Some(Lint),
                _ if task == "build" || task.starts_with("assemble") => Some(Build),
                _ => None,
            }
        }),
        "mvn" | "mvnw" => plain.iter().find_map(|goal| match *goal {
            "test" | "verify" => Some(Test),
            "package" | "compile" | "install" => Some(Build),
            _ => None,
        }),
        "dotnet" => match first {
            Some("test") => Some(Test),
            Some("build") => Some(Build),
            _ => None,
        },
        "rspec" | "phpunit" | "pest" | "ctest" => Some(Test),
        "rake" | "rails" | "mix" => (first == Some("test")).then_some(Test),
        "deno" => match first {
            Some("test") => Some(Test),
            Some("lint") => Some(Lint),
            Some("check") => Some(Typecheck),
            _ => None,
        },
        "cmake" => has("--build").then_some(Build),
        "bazel" | "bazelisk" => match first {
            Some("test") => Some(Test),
            Some("build") => Some(Build),
            _ => None,
        },
        "build.sh" | "build.ps1" | "build" => {
            Some(if args.iter().any(|a| a.to_lowercase().contains("test")) {
                Test
            } else {
                Build
            })
        }
        "test.sh" => Some(Test),
        _ => None,
    }
}

/// The next word of a package manager's line that is no flag, past the
/// flags and the values some take (`--filter web`, `--prefix app`).
fn next_word<'a>(rest: &mut impl Iterator<Item = &'a str>) -> Option<&'a str> {
    while let Some(word) = rest.next() {
        if matches!(
            word,
            "--filter" | "-F" | "--prefix" | "-C" | "--cwd" | "--dir" | "-w" | "--workspace"
        ) {
            rest.next();
        } else if !word.starts_with('-') {
            return Some(word);
        }
    }
    None
}

/// A package manager's script: what `npm test`, `yarn lint` or `bun run
/// typecheck` runs, by the script's name.
fn package_script(tool: &str, args: &[&str]) -> Option<CheckKind> {
    let mut rest = args.iter().copied();
    let mut script = next_word(&mut rest)?;
    // `yarn workspace app test` runs app's test.
    if tool == "yarn" && script == "workspace" {
        rest.next()?;
        script = next_word(&mut rest)?;
    }
    let ran = matches!(script, "run" | "run-script");
    if ran {
        script = next_word(&mut rest)?;
    }
    let script = script.to_lowercase();
    // `npm ci` and its kin install; only `yarn ci` runs a script by that name.
    if !ran && script == "ci" && tool != "yarn" {
        return None;
    }
    let script = if matches!(script.as_str(), "t" | "tst") {
        "test".to_owned()
    } else {
        script
    };
    let head = script.split(':').next().unwrap_or(&script);
    use CheckKind::*;
    match head {
        "test" | "tests" | "e2e" | "spec" | "check" | "verify" | "ci" => Some(Test),
        "typecheck" | "type-check" | "types" | "check-types" | "tsc" => Some(Typecheck),
        "lint" | "eslint" => Some(Lint),
        "build" | "compile" => Some(Build),
        "format" | "fmt" | "prettier" => script.contains("check").then_some(Format),
        _ => None,
    }
}

// MARK: Replies

/// Headings that open a list of what is still to do, in every language
/// Openbar speaks.
const TODO_PHRASES: &[&str] = &[
    // en
    "next steps",
    "next step",
    "still to do",
    "to do",
    "todo",
    "remaining",
    "remaining work",
    "remaining tasks",
    "follow-ups",
    "follow ups",
    "follow-up",
    "followups",
    "what's left",
    "what is left",
    "open items",
    "outstanding",
    "left to do",
    "not done yet",
    "pending",
    // pt-BR
    "próximos passos",
    "ainda falta",
    "pendências",
    "pendente",
    "a fazer",
    "o que falta",
    "tarefas restantes",
    // es
    "próximos pasos",
    "siguientes pasos",
    "pendiente",
    "pendientes",
    "por hacer",
    "queda por hacer",
    "lo que falta",
    "tareas pendientes",
    // fr
    "prochaines étapes",
    "étapes suivantes",
    "reste à faire",
    "à faire",
    "ce qui reste",
    "points restants",
    "en attente",
    // de
    "nächste schritte",
    "noch zu tun",
    "offen",
    "offene punkte",
    "ausstehend",
    "was noch fehlt",
    "verbleibend",
    // it
    "prossimi passi",
    "passi successivi",
    "da fare",
    "ancora da fare",
    "cosa manca",
    "in sospeso",
    // ru
    "следующие шаги",
    "дальнейшие шаги",
    "осталось сделать",
    "что осталось",
    "нужно сделать",
    // uk
    "наступні кроки",
    "подальші кроки",
    "залишилось зробити",
    "що залишилось",
    "потрібно зробити",
    // sk
    "ďalšie kroky",
    "zostáva urobiť",
    "čo zostáva",
    "treba urobiť",
    // tr
    "sonraki adımlar",
    "yapılacaklar",
    "kalan işler",
    "eksikler",
    // ja
    "次のステップ",
    "次の手順",
    "残タスク",
    "残作業",
    "未対応",
    "今後の作業",
    "やること",
    // ko
    "다음 단계",
    "남은 작업",
    "할 일",
    "후속 작업",
    // zh-Hans
    "下一步",
    "后续步骤",
    "待办",
    "待办事项",
    "剩余工作",
    "未完成",
    // zh-TW / zh-HK
    "後續步驟",
    "待辦",
    "待辦事項",
    "剩餘工作",
    // pl
    "następne kroki",
    "kolejne kroki",
    "do zrobienia",
    "zostało do zrobienia",
    "pozostało",
    "co zostało",
];

/// Sentences that say something is still to do.
static CUES: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(concat!(
        "(?i)",
        // en
        r"still needs? to|still ha(?:ve|s) to",
        r"|not yet (?:deployed|tested|verified|run|pushed|merged|released|checked)",
        r"|remains? to be (?:done|deployed|tested)",
        r"|(?:is|are) still (?:pending|missing|required|open)",
        // de
        r"|muss noch|müssen noch|noch nicht (?:deployt|getestet|geprüft|veröffentlicht)",
        // fr
        r"|il reste à|il faut encore|pas encore (?:déployé|testé|vérifié)",
        // es
        r"|todavía hay que|aún falta|falta (?:desplegar|probar)",
        // pt
        r"|ainda falta|ainda precisa",
        // it
        r"|bisogna ancora|resta da|non ancora (?:testato|distribuito|verificato)",
        // ru, uk, sk, tr
        r"|ещё нужно|еще нужно|ещё не|еще не",
        r"|ще потрібно|ще не",
        r"|ešte treba|ešte nie je",
        r"|hâlâ gerek|henüz (?:test|dağıtıl)",
        // ja, ko, zh, pl
        r"|まだ.*必要|未(?:テスト|デプロイ)",
        r"|아직.*필요",
        r"|还需要|還需要|尚未",
        r"|trzeba jeszcze|jeszcze nie (?:wdrożon|przetestowan|sprawdzon)",
    ))
    .expect("cue pattern")
});

/// A list item: its indent, whether it is a checkbox and ticked, and its text.
struct ListItem<'a> {
    indent: usize,
    checkbox: Option<bool>,
    text: &'a str,
}

fn list_item(line: &str) -> Option<ListItem<'_>> {
    let body = line.trim_start();
    let indent: usize = line[..line.len() - body.len()]
        .chars()
        .map(|c| if c == '\t' { 4 } else { 1 })
        .sum();
    // A marker, then a space or a tab.
    let marked = match body.strip_prefix(['-', '*', '+', '•']) {
        Some(rest) => rest,
        None => {
            let digits = body.chars().take_while(char::is_ascii_digit).count();
            if digits == 0 {
                return None;
            }
            body[digits..].strip_prefix(['.', ')'])?
        }
    };
    let rest = marked.strip_prefix([' ', '\t'])?.trim_start();
    // A box needs a space before its words; a box with none, or with
    // words run on, is no item.
    let boxed = |mark: &str| {
        rest.strip_prefix(mark)
            .map(|text| text.strip_prefix([' ', '\t']).unwrap_or(""))
    };
    let (checkbox, text) = if let Some(text) = boxed("[ ]") {
        (Some(false), text)
    } else if let Some(text) = boxed("[x]").or_else(|| boxed("[X]")) {
        (Some(true), text)
    } else {
        (None, rest)
    };
    Some(ListItem {
        indent,
        checkbox,
        text,
    })
}

/// A line of three or more `*`, `-` or `_` alone, spaced or not.
fn is_break(line: &str) -> bool {
    let marks: Vec<char> = line.chars().filter(|c| !c.is_whitespace()).collect();
    marks.len() >= 3 && ['*', '-', '_'].iter().any(|m| marks.iter().all(|c| c == m))
}

/// A heading's text: `## Next steps`, a line that is only `**Next steps:**`,
/// or a short line ending in a colon.
fn heading(line: &str) -> Option<String> {
    let line = line.trim();
    if line.is_empty() {
        return None;
    }
    let hashes = line.chars().take_while(|c| *c == '#').count();
    if (1..=6).contains(&hashes) {
        let rest = &line[hashes..];
        if rest.is_empty() || rest.starts_with(char::is_whitespace) {
            return Some(rest.trim().to_owned());
        }
    }
    let unwrapped = line.strip_suffix([':', '：']).unwrap_or(line);
    for mark in ["**", "__"] {
        if let Some(inner) = unwrapped
            .strip_prefix(mark)
            .and_then(|r| r.strip_suffix(mark))
            && !inner.trim().is_empty()
            && !inner.contains(mark)
        {
            return Some(inner.to_owned());
        }
    }
    if char_count(line) <= 60 && (line.ends_with(':') || line.ends_with('：')) {
        return Some(line.to_owned());
    }
    None
}

/// A heading as the phrases are written: no emphasis, no closing colon or
/// punctuation, lowercase.
fn normalized_heading(text: &str) -> String {
    let text: String = text
        .chars()
        .filter(|c| !matches!(c, '*' | '_' | '`'))
        .collect();
    text.trim()
        .trim_end_matches(|c: char| {
            c.is_whitespace()
                || matches!(
                    c,
                    ':' | '：' | '.' | '。' | '!' | '！' | '?' | '？' | '…' | ';' | ','
                )
        })
        .to_lowercase()
}

fn is_cjk(text: &str) -> bool {
    text.chars().any(|c| c as u32 >= 0x3000)
}

fn opens_todo(heading: &str) -> bool {
    let text = normalized_heading(heading);
    TODO_PHRASES.iter().any(|phrase| {
        if text == *phrase {
            return true;
        }
        let Some(rest) = text.strip_prefix(phrase) else {
            return false;
        };
        is_cjk(phrase) || rest.chars().next().is_some_and(|c| !c.is_alphanumeric())
    })
}

/// An item as it reads: no emphasis, trimmed.
fn item_text(text: &str) -> String {
    text.replace("**", "").replace("__", "").trim().to_owned()
}

/// A paragraph's sentences, each with its closing mark.
fn sentences(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut current = String::new();
    let mut chars = line.chars().peekable();
    while let Some(c) = chars.next() {
        current.push(c);
        let ends = match c {
            '。' | '！' | '？' => true,
            '.' | '!' | '?' => chars.peek().is_none_or(|n| n.is_whitespace()),
            _ => false,
        };
        if ends {
            out.push(std::mem::take(&mut current));
        }
    }
    out.push(current);
    out.into_iter()
        .map(|s| s.trim().to_owned())
        .filter(|s| !s.is_empty())
        .collect()
}

/// The open items a reply names: the list under a heading like "Next steps",
/// unchecked boxes, and sentences that say something still needs doing.
pub fn parse_open_items(reply: &str) -> Vec<String> {
    let mut items: Vec<String> = Vec::new();
    let mut known: HashSet<String> = HashSet::new();
    let mut add = |text: String, items: &mut Vec<String>| {
        if text.is_empty() || items.len() >= REPLY_ITEMS {
            return;
        }
        if known.insert(text.to_lowercase()) {
            items.push(text);
        }
    };
    let mut fence: Option<&str> = None;
    // Inside a todo section, the indent of its first item once it has one.
    let mut section: Option<Option<usize>> = None;
    for line in reply.lines() {
        let trimmed = line.trim_start();
        // Code blocks go first, fences and all.
        if let Some(mark) = fence {
            if trimmed.starts_with(mark) {
                fence = None;
            }
            continue;
        }
        if let Some(mark) = ["```", "~~~"].into_iter().find(|m| trimmed.starts_with(m)) {
            fence = Some(mark);
            continue;
        }
        if trimmed.is_empty() {
            continue;
        }
        // A thematic break (`* * *`, `---`) is no item.
        if is_break(trimmed) {
            continue;
        }
        if let Some(item) = list_item(line) {
            match &mut section {
                Some(indent) => {
                    let first = *indent.get_or_insert(item.indent);
                    if item.indent <= first && item.checkbox != Some(true) {
                        add(item_text(item.text), &mut items);
                    }
                }
                None => {
                    if item.checkbox == Some(false) {
                        add(item_text(item.text), &mut items);
                    }
                }
            }
            continue;
        }
        if let Some(text) = heading(line) {
            section = opens_todo(&text).then_some(None);
            continue;
        }
        // Lines indented under an item belong to it.
        if section.is_some() {
            if line.starts_with(char::is_whitespace) {
                continue;
            }
            section = None;
        }
        for sentence in sentences(line) {
            if CUES.is_match(&sentence) {
                add(clip_to(&sentence, SENTENCE_LIMIT), &mut items);
            }
        }
    }
    items
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sessions::models::TaskItem;
    use serde_json::json;

    #[derive(serde::Deserialize)]
    struct Cases<T> {
        cases: Vec<T>,
    }

    #[derive(serde::Deserialize)]
    struct CommandCase {
        command: String,
        kind: Option<String>,
        unknown: Option<bool>,
    }

    #[derive(serde::Deserialize)]
    struct ReplyCase {
        name: String,
        reply: String,
        items: Vec<String>,
    }

    fn kind_name(kind: Option<CheckKind>) -> Option<String> {
        kind.map(|k| {
            serde_json::to_value(k)
                .unwrap()
                .as_str()
                .unwrap()
                .to_owned()
        })
    }

    #[test]
    fn every_shared_command_case_classifies_as_the_mac_does() {
        let cases: Cases<CommandCase> = serde_json::from_str(include_str!(
            "../../../../Tests/Fixtures/handoff-commands.json"
        ))
        .unwrap();
        assert!(cases.cases.len() > 50);
        let wrong: Vec<String> = cases
            .cases
            .iter()
            .filter(|c| kind_name(classify_command(&c.command)) != c.kind)
            .map(|c| {
                format!(
                    "{:?}: {:?}, expected {:?}",
                    c.command,
                    kind_name(classify_command(&c.command)),
                    c.kind
                )
            })
            .collect();
        assert!(wrong.is_empty(), "{wrong:#?}");
        for case in cases.cases {
            let Some(unknown) = case.unknown else {
                continue;
            };
            let input = json!({"command": case.command});
            let check = check_of("Bash", input.as_object().unwrap(), false).unwrap();
            let mut ledgers = Ledgers::default();
            ledgers.started("c", Seen::Check(check));
            ledgers.finished("c", Some(false), Some(0));
            ledgers.end();
            let turn = ledgers.handoffs(true, None, None, "/p", false).0.unwrap();
            let expected = if unknown {
                Outcome::Unknown
            } else {
                Outcome::Passed
            };
            assert_eq!(turn.checks[0].outcome, expected, "{}", case.command);
        }
    }

    #[test]
    fn every_shared_reply_case_reads_as_the_mac_does() {
        let cases: Cases<ReplyCase> = serde_json::from_str(include_str!(
            "../../../../Tests/Fixtures/handoff-replies.json"
        ))
        .unwrap();
        assert!(cases.cases.len() > 20);
        let wrong: Vec<String> = cases
            .cases
            .iter()
            .filter(|c| parse_open_items(&c.reply) != c.items)
            .map(|c| format!("{}: {:?}", c.name, parse_open_items(&c.reply)))
            .collect();
        assert!(wrong.is_empty(), "{wrong:#?}");
    }

    #[test]
    fn commands_beyond_the_shared_cases() {
        assert_eq!(classify_command("npm ci"), None, "npm ci installs");
        assert_eq!(classify_command("npm run ci"), Some(CheckKind::Test));
        assert_eq!(
            classify_command("make -C windows test"),
            Some(CheckKind::Test)
        );
        assert_eq!(
            classify_command("mvn clean install"),
            Some(CheckKind::Build)
        );
        assert_eq!(
            classify_command("./gradlew clean :app:test"),
            Some(CheckKind::Test)
        );
        assert_eq!(classify_command("cargo.exe test"), Some(CheckKind::Test));
        assert_eq!(
            classify_command("npm test > out.log"),
            Some(CheckKind::Test)
        );
        assert_eq!(classify_command("make > build.log"), Some(CheckKind::Build));
        assert_eq!(classify_command(""), None);
        assert_eq!(classify_command("   "), None);
        assert_eq!(shell_inner("/bin/bash -lc 'cargo test'"), "cargo test");
        assert_eq!(shell_inner("zsh -c \"npm run lint\""), "npm run lint");
        assert_eq!(shell_inner("npm test"), "npm test");
    }

    #[test]
    fn keys_ignore_spacing_and_labels_are_clipped() {
        assert_eq!(command_key("npm   test"), command_key(" npm test\n"));
        assert_ne!(command_key("npm test"), command_key("npm run test"));
        // FNV-1a's published value for "a".
        assert_eq!(fnv1a(b"a"), 0xaf63_dc4c_8601_ec8c);
        let long = format!("cargo test {}", "x".repeat(200));
        assert_eq!(char_count(&label(&long)), LABEL_LIMIT);
        assert_eq!(label("npm test\necho done"), "npm test");
    }

    fn run(command: &str, previews: bool) -> Seen {
        Seen::Check(CheckRun::of(command, previews).unwrap())
    }

    fn edit(path: &str, added: i64, removed: i64, previews: bool) -> EditSeen {
        let diff = previews.then(|| FileDiff {
            path: path.to_owned(),
            added: added as usize,
            removed: removed as usize,
            ..Default::default()
        });
        EditSeen::new(path, added, removed, diff, previews)
    }

    #[test]
    fn nothing_done_is_no_handoff() {
        let ledgers = Ledgers::default();
        assert_eq!(ledgers.handoffs(true, None, None, "/p", true), (None, None));
        assert_eq!(
            ledgers.handoffs(true, None, Some("All done. Tests pass."), "/p", true),
            (None, None)
        );
    }

    #[test]
    fn a_running_turn_has_no_handoff_yet() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.edited("t1", edit("/p/a.ts", 3, 1, true));
        assert_eq!(
            ledgers.handoffs(false, None, None, "/p", true),
            (None, None)
        );
        assert!(ledgers.handoffs(true, None, None, "/p", true).0.is_some());
    }

    #[test]
    fn a_turn_counts_its_files_and_lines_and_starts_over_with_the_next() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.edited("t1", edit("/p/src/a.ts", 3, 1, true));
        ledgers.edited("t2", edit("/p/src/a.ts", 2, 0, true));
        ledgers.edited("t3", edit("/p/b.ts", 1, 1, true));
        ledgers.end();
        let (turn, whole) = ledgers.handoffs(true, None, None, "/p", true);
        let turn = turn.unwrap();
        assert_eq!(turn.changed_count, 2);
        assert_eq!((turn.added, turn.removed), (6, 2));
        assert_eq!(turn.changed[0].path.as_deref(), Some("src/a.ts"));
        assert_eq!((turn.changed[0].added, turn.changed[0].removed), (5, 1));
        assert_eq!(turn.diffs.as_ref().map(Vec::len), Some(3));
        assert!(
            whole.unwrap().diffs.is_none(),
            "the session's handoff carries no diffs"
        );

        // Read again from the start, the same calls count nothing twice.
        ledgers.edited("t1", edit("/p/src/a.ts", 3, 1, true));
        assert_eq!(
            ledgers
                .handoffs(true, None, None, "/p", true)
                .0
                .unwrap()
                .added,
            6
        );

        ledgers.begin();
        ledgers.edited("t4", edit("/p/c.ts", 1, 0, true));
        ledgers.end();
        let (turn, whole) = ledgers.handoffs(true, None, None, "/p", true);
        assert_eq!(turn.unwrap().changed_count, 1, "a new turn starts empty");
        let whole = whole.unwrap();
        assert_eq!(whole.changed_count, 3, "the session keeps every file");
        assert_eq!((whole.added, whole.removed), (7, 2));
    }

    #[test]
    fn only_paths_inside_the_folder_are_shortened() {
        assert_eq!(relative("/p/a.ts", "/p"), "a.ts");
        assert_eq!(relative("/p/a.ts", "/p/"), "a.ts");
        assert_eq!(relative("/papp/a.ts", "/p"), "/papp/a.ts");
        assert_eq!(relative("C:\\w\\app\\src\\a.ts", "C:\\w\\app"), "src\\a.ts");
        assert_eq!(relative("/p", "/p"), "/p");
        assert_eq!(relative("/p/a.ts", ""), "/p/a.ts");
    }

    #[test]
    fn diffs_keep_the_latest_thirty() {
        let mut ledgers = Ledgers::default();
        for i in 0..40 {
            ledgers.edited(&format!("t{i}"), edit(&format!("/p/{i}.ts"), 1, 0, true));
        }
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        let diffs = turn.diffs.unwrap();
        assert_eq!(diffs.len(), DIFFS_KEPT);
        assert_eq!(
            diffs[0].path, "10.ts",
            "named as the session's folder sees it"
        );
        assert_eq!(turn.changed_count, 40);
    }

    #[test]
    fn the_latest_run_of_a_check_wins_and_moves_to_the_end() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.started("c1", run("npm test", true));
        ledgers.finished("c1", Some(true), Some(1));
        ledgers.started("c2", run("cargo clippy", true));
        ledgers.finished("c2", Some(false), Some(0));
        ledgers.started("c3", run("npm  test", true));
        ledgers.finished("c3", Some(false), Some(0));
        // The first run's end, heard late, changes nothing.
        ledgers.finished("c1", Some(true), Some(1));
        ledgers.end();
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        let checks: Vec<(CheckKind, Outcome)> =
            turn.checks.iter().map(|c| (c.kind, c.outcome)).collect();
        assert_eq!(
            checks,
            vec![
                (CheckKind::Lint, Outcome::Passed),
                (CheckKind::Test, Outcome::Passed)
            ]
        );
        assert_eq!(
            turn.open_count, 0,
            "a check that passed at last is not open"
        );
        assert_eq!(turn.checks[1].label.as_deref(), Some("npm  test"));
        assert_eq!(turn.checks[1].exit_code, Some(0));
    }

    #[test]
    fn a_failed_check_is_open_between_the_tasks_and_the_reply() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.started("c1", run("npm run typecheck", true));
        ledgers.finished("c1", Some(true), Some(2));
        ledgers.end();
        let tasks = TaskProgress {
            done: 1,
            total: 3,
            current: None,
            items: vec![
                TaskItem {
                    title: "Write the parser".into(),
                    state: TaskState::Done,
                    owner: None,
                },
                TaskItem {
                    title: "Deploy to staging".into(),
                    state: TaskState::Current,
                    owner: None,
                },
                TaskItem {
                    title: "Tell the team".into(),
                    state: TaskState::Pending,
                    owner: None,
                },
            ],
        };
        let reply = "## Next steps\n- deploy to staging\n- Watch the logs";
        let turn = ledgers
            .handoffs(true, Some(&tasks), Some(reply), "/p", true)
            .0
            .unwrap();
        let open: Vec<(OpenSource, Option<&str>)> = turn
            .open
            .iter()
            .map(|o| (o.source, o.text.as_deref()))
            .collect();
        assert_eq!(
            open,
            vec![
                (OpenSource::Task, Some("Deploy to staging")),
                (OpenSource::Task, Some("Tell the team")),
                (OpenSource::Check, Some("npm run typecheck")),
                (OpenSource::Reply, Some("Watch the logs")),
            ]
        );
        assert_eq!(turn.open_count, 4);
        assert!(turn.reply_read);
        assert_eq!(turn.checks[0].exit_code, Some(2));
    }

    #[test]
    fn open_items_alone_make_a_handoff() {
        let ledgers = Ledgers::default();
        let tasks = TaskProgress {
            done: 1,
            total: 3,
            ..Default::default()
        };
        // Previews off: the list's items are not kept, its counts are.
        let turn = ledgers
            .handoffs(
                true,
                Some(&tasks),
                Some("## Next steps\n- Deploy"),
                "/p",
                false,
            )
            .0
            .unwrap();
        assert_eq!(turn.open_count, 2);
        assert!(
            turn.open
                .iter()
                .all(|o| o.source == OpenSource::Task && o.text.is_none())
        );
        assert!(!turn.reply_read, "the reply is not read with previews off");
        assert_eq!(turn.changed_count, 0);
    }

    #[test]
    fn previews_off_keeps_counts_and_kinds_only() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.edited("t1", edit("/p/a.ts", 2, 1, true));
        ledgers.started("c1", run("cargo test", true));
        ledgers.finished("c1", Some(true), Some(101));
        ledgers.end();
        ledgers.purge();
        let (turn, whole) =
            ledgers.handoffs(true, None, Some("We still need to deploy."), "/p", false);
        for handoff in [turn.unwrap(), whole.unwrap()] {
            assert_eq!(handoff.changed_count, 1);
            assert_eq!((handoff.added, handoff.removed), (2, 1));
            assert!(handoff.changed.iter().all(|f| f.path.is_none()));
            assert!(handoff.checks.iter().all(|c| c.label.is_none()));
            assert!(handoff.open.iter().all(|o| o.text.is_none()));
            assert_eq!(handoff.open_count, 1, "only the failed check");
            assert!(handoff.diffs.is_none());
            assert!(!handoff.reply_read);
            let json = serde_json::to_string(&handoff).unwrap();
            assert!(!json.contains("a.ts") && !json.contains("cargo"), "{json}");
        }
        // Previews back on: what was purged stays gone.
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        assert!(turn.changed[0].path.is_none() && turn.checks[0].label.is_none());
        assert!(turn.diffs.is_none());
    }

    #[test]
    fn an_agent_that_never_says_how_a_command_went_leaves_it_unknown() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.started("a1", run("pytest", true));
        ledgers.finished("a1", None, None);
        ledgers.started("a2", run("ruff check .", true));
        // Stopped before it ended.
        ledgers.end();
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        assert!(turn.checks.iter().all(|c| c.outcome == Outcome::Unknown));
        assert_eq!(turn.open_count, 0);
    }

    #[test]
    fn a_check_left_in_the_background_says_nothing_by_its_call_ending() {
        let input = json!({"command": "npm test", "run_in_background": true});
        let check = check_of("Bash", input.as_object().unwrap(), true).unwrap();
        assert!(check.background);
        let mut ledgers = Ledgers::default();
        ledgers.started("b1", Seen::Check(check));
        ledgers.finished("b1", Some(false), None);
        ledgers.end();
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        assert_eq!(turn.checks[0].outcome, Outcome::Unknown);
    }

    #[test]
    fn hook_agents_edits_count_once_their_call_ends_well() {
        let write = json!({"file_path": "/p/new.ts", "content": "a\nb\n"});
        let replace = json!({"file_path": "/p/a.ts", "old_string": "x", "new_string": "y\nz"});
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.started(
            "w",
            *seen_of("Write", write.as_object().unwrap(), true).unwrap(),
        );
        ledgers.started(
            "e",
            *seen_of("Edit", replace.as_object().unwrap(), true).unwrap(),
        );
        ledgers.started(
            "f",
            *seen_of("Edit", replace.as_object().unwrap(), true).unwrap(),
        );
        ledgers.finished("w", Some(false), None);
        ledgers.finished("e", None, None);
        ledgers.finished("f", Some(true), None);
        ledgers.end();
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        assert_eq!(turn.changed_count, 2);
        assert_eq!((turn.added, turn.removed), (4, 1));
        assert_eq!(turn.diffs.map(|d| d.len()), Some(2));
        assert!(seen_of("Read", replace.as_object().unwrap(), true).is_none());
        assert!(seen_of("Bash", json!({"command": "ls"}).as_object().unwrap(), true).is_none());
    }

    #[test]
    fn a_turn_that_never_ran_gives_the_last_one_back() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.edited("t1", edit("/p/a.ts", 1, 0, true));
        ledgers.end();
        ledgers.begin();
        ledgers.restore();
        assert_eq!(
            ledgers
                .handoffs(true, None, None, "/p", true)
                .0
                .unwrap()
                .changed_count,
            1
        );
    }

    #[test]
    fn a_claude_patch_reads_as_a_diff() {
        let outcome = json!({"filePath": "/p/a.ts", "structuredPatch": [
            {"oldStart": 1, "oldLines": 2, "newStart": 1, "newLines": 3, "lines": [" keep", "-old", "+new", "+more"]}
        ]});
        let diff = patch_diff(outcome.as_object().unwrap(), "/p/a.ts").unwrap();
        assert_eq!((diff.added, diff.removed), (2, 1));
        assert_eq!(diff.path, "/p/a.ts");
        let created = json!({"type": "create", "filePath": "/p/b.ts", "content": "a\nb\nc", "structuredPatch": []});
        let diff = patch_diff(created.as_object().unwrap(), "/p/b.ts").unwrap();
        assert_eq!((diff.added, diff.change), (3, Change::Add));
    }

    #[test]
    fn serializes_as_the_island_reads_it() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.edited("t1", edit("/p/src/a.ts", 3, 1, false));
        ledgers.started("c1", run("npm test", true));
        ledgers.finished("c1", Some(true), Some(1));
        ledgers.end();
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        let value = serde_json::to_value(&turn).unwrap();
        assert_eq!(
            value,
            json!({
                "changed": [{"added": 3, "removed": 1}],
                "changedCount": 1,
                "added": 3,
                "removed": 1,
                "checks": [{"kind": "test", "label": "npm test", "outcome": "failed", "exitCode": 1}],
                "open": [{"source": "check", "text": "npm test"}],
                "openCount": 1,
                "replyRead": true,
            })
        );
    }

    #[test]
    fn quotes_keep_a_command_whole_and_wrappers_go() {
        use CheckKind::*;
        let cases: &[(&str, Option<CheckKind>)] = &[
            // Quoted words never split a command, nor make a check of it.
            ("echo \"a; b\" && npm test", Some(Test)),
            ("git commit -m 'make && cargo build'", None),
            ("echo 'unclosed && npm test", None),
            ("npm test || echo failed", Some(Test)),
            // Shells given a command: the command decides.
            ("sh -c 'npm run lint'", Some(Lint)),
            ("/bin/zsh -lc \"cd app; cargo t\"", Some(Test)),
            ("bash -c 'echo \"npm test\"'", None),
            ("bash script.sh", None),
            // Python's own flags, then the module.
            ("python3 -W ignore -m pytest", Some(Test)),
            ("py -3 -m pytest", Some(Test)),
            ("python -c 'import pytest'", None),
            ("python -m", None),
            ("pythonw -m pytest", None),
            ("nice -n", None),
            ("nice -5 cargo test", Some(Test)),
            // Package managers' flags and the values some take.
            ("npm -w app test", Some(Test)),
            ("pnpm -r --silent test", Some(Test)),
            ("pnpm -C web run build", Some(Build)),
            ("npm run --silent lint", Some(Lint)),
            ("npm run t", Some(Test)),
            ("yarn t", Some(Test)),
            ("bun run tst", Some(Test)),
            // An unclosed quote takes the rest, as a shell's does.
            ("echo it's && npm test", None),
            ("git commit -m \"say \\\"hi\\\" && npm test\"", None),
            ("C:\\tools\\npm.cmd test && echo \\\"", Some(Test)),
            // Any cluster of short flags with a `c`, four shells deep at most.
            ("bash -ec 'npm test'", Some(Test)),
            ("sh -xc 'make lint'", Some(Lint)),
            ("bash --c 'npm test'", None),
            ("bash -l 'npm test'", None),
            (r#"bash -c "sh -c 'zsh -c \"dash -c make\"'""#, Some(Build)),
            (
                r#"bash -c "sh -c 'zsh -c \"dash -c \\\"bash -c make\\\"\"'""#,
                None,
            ),
            // make's -j and -l take only a number.
            ("make -j 4 -l 2.5 test", Some(Test)),
            ("make 2", None),
            ("yarn workspace", None),
            ("npm --prefix", None),
            // make's job count, with or without its number.
            ("make -j8 test", Some(Test)),
            ("make -j test", Some(Test)),
            ("make -l lint", Some(Lint)),
            ("make -k -s lint", Some(Lint)),
            ("just --justfile ci/justfile test", Some(Test)),
            ("C:\\tools\\BUILD.ps1 -Tests", Some(Test)),
        ];
        let wrong: Vec<String> = cases
            .iter()
            .filter(|(command, kind)| classify_command(command) != *kind)
            .map(|(command, kind)| {
                format!(
                    "{command:?}: {:?}, expected {kind:?}",
                    classify_command(command)
                )
            })
            .collect();
        assert!(wrong.is_empty(), "{wrong:#?}");
    }

    #[test]
    fn a_shell_wrapped_check_is_labelled_and_keyed_by_its_command() {
        let input = json!({"command": "bash -lc 'npm test'"});
        let run = check_of("Bash", input.as_object().unwrap(), true).unwrap();
        assert_eq!(run.label.as_deref(), Some("npm test"));
        assert_eq!(run.key, command_key("npm test"));
        let nested = CheckRun::of("bash -c \"sh -ec 'cargo  test'\"", true).unwrap();
        assert_eq!(nested.label.as_deref(), Some("cargo  test"));
        assert_eq!(nested.key, command_key("cargo test"));
        assert_eq!(shell_inner("bash -c npm test"), "npm test");
        assert_eq!(shell_inner("bash -c"), "bash -c");
        assert_eq!(shell_inner("bash -c ''"), "");
    }

    #[test]
    fn replies_beyond_the_shared_cases() {
        let read = |reply: &str| parse_open_items(reply);
        assert_eq!(
            read("## Next steps\n- Deploy\n---\n- Tell the team\n___"),
            vec!["Deploy", "Tell the team"],
            "a rule is no item, and leaves the list open"
        );
        assert_eq!(
            read("## Next steps\n1.\tDeploy\n2)\tTest"),
            vec!["Deploy", "Test"]
        );
        assert_eq!(
            read("## TODO\n- [x]\n- [X]done\n-\t[ ]\tShip"),
            vec!["Ship"]
        );
        assert_eq!(read("**Next steps**：\n- Deploy"), vec!["Deploy"]);
        assert_eq!(read("**Next steps：**\n- Deploy"), vec!["Deploy"]);
        assert!(read("-Deploy\n*Deploy*").is_empty());
        let long = format!("We still need to {}.", "é".repeat(300));
        let clipped = read(&long);
        assert_eq!(char_count(&clipped[0]), SENTENCE_LIMIT);
        assert!(clipped[0].ends_with('…'));
        let exact = format!("We still need to {}", "a".repeat(SENTENCE_LIMIT - 17));
        assert_eq!(char_count(&exact), SENTENCE_LIMIT);
        assert_eq!(
            read(&exact),
            vec![exact.clone()],
            "200 characters stay whole"
        );
    }

    #[test]
    fn a_refused_denied_or_stopped_tool_is_told_apart_from_a_failed_one() {
        for text in [
            "The user doesn't want to proceed with this tool use. The tool use was rejected (eg. if it was a file edit, the new_string was NOT written to the file).",
            "The user doesn\u{2019}t want to proceed with this tool use.",
            "  The tool use was REJECTED by the user.",
            "Permission to use Bash has been denied.",
            "permission to use Bash with command npm test has been DENIED by policy",
            "[Request interrupted by user for tool use]",
        ] {
            assert!(refused_or_stopped(text), "{text}");
        }
        for text in [
            "1 failed",
            "Error: npm test exited with code 1",
            "Permission to use Bash was granted",
            "denied: permission to use",
            "",
        ] {
            assert!(!refused_or_stopped(text), "{text}");
        }
    }

    #[test]
    fn a_stopped_check_stays_unknown_whatever_is_heard_after() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.started("c1", run("npm test", true));
        ledgers.finished("c1", Some(true), Some(1));
        ledgers.stopped("c1");
        // A hook heard late says it failed: it stays unknown.
        ledgers.finished("c1", Some(true), Some(1));
        ledgers.end();
        let (turn, whole) = ledgers.handoffs(true, None, None, "/p", true);
        for handoff in [turn.unwrap(), whole.unwrap()] {
            assert_eq!(handoff.checks[0].outcome, Outcome::Unknown);
            assert_eq!(handoff.open_count, 0, "an unknown check is not open");
        }
        // A new run of the same command is a new call, and counts.
        ledgers.begin();
        ledgers.started("c2", run("npm test", true));
        ledgers.finished("c2", Some(true), Some(1));
        ledgers.end();
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        assert_eq!(turn.checks[0].outcome, Outcome::Failed);
    }

    #[test]
    fn an_edit_whose_call_never_ended_counts_for_nothing() {
        let replace = json!({"file_path": "/p/a.ts", "old_string": "x", "new_string": "y"});
        let edit = || *seen_of("Edit", replace.as_object().unwrap(), true).unwrap();
        // The turn stopped first.
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.started("e1", edit());
        ledgers.stopped("e1");
        ledgers.finished("e1", Some(false), None);
        ledgers.started("e2", edit());
        ledgers.end();
        ledgers.finished("e2", Some(false), None);
        assert_eq!(ledgers.handoffs(true, None, None, "/p", true), (None, None));
    }

    #[test]
    fn a_background_check_still_running_as_the_turn_ends_is_unknown() {
        let input = json!({"command": "cargo test", "run_in_background": true});
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.started(
            "b1",
            Seen::Check(check_of("Bash", input.as_object().unwrap(), true).unwrap()),
        );
        ledgers.end();
        let (turn, whole) = ledgers.handoffs(true, None, None, "/p", true);
        assert_eq!(turn.unwrap().checks[0].outcome, Outcome::Unknown);
        assert_eq!(whole.unwrap().checks[0].outcome, Outcome::Unknown);
        // Its end heard later still tells a failure.
        ledgers.finished("b1", Some(true), Some(101));
        let turn = ledgers.handoffs(true, None, None, "/p", true).0.unwrap();
        assert_eq!(turn.checks[0].outcome, Outcome::Failed);
    }

    #[test]
    fn files_beyond_four_hundred_still_count_and_checks_keep_the_latest_forty() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        for i in 0..450 {
            ledgers.edited(&format!("t{i}"), edit(&format!("/p/{i}.ts"), 2, 1, false));
        }
        // A file beyond the list changed again is still one file.
        ledgers.edited("again", edit("/p/449.ts", 1, 1, false));
        // One listed changed again adds to its own row.
        ledgers.edited("first", edit("/p/0.ts", 1, 0, false));
        for i in 0..45 {
            ledgers.started(&format!("c{i}"), run(&format!("cargo test case{i}"), true));
            ledgers.finished(&format!("c{i}"), Some(i == 0 || i == 44), None);
        }
        ledgers.end();
        let (turn, whole) = ledgers.handoffs(true, None, None, "/p", true);
        for handoff in [turn.unwrap(), whole.unwrap()] {
            assert_eq!(handoff.changed.len(), FILES_KEPT);
            assert_eq!(handoff.changed_count, 450);
            assert_eq!((handoff.added, handoff.removed), (902, 451));
            assert_eq!(
                (handoff.changed[0].added, handoff.changed[0].removed),
                (3, 1)
            );
            assert_eq!(handoff.checks.len(), CHECKS_KEPT);
            assert_eq!(handoff.checks[0].label.as_deref(), Some("cargo test case5"));
            // The first run's failure fell off the list with it.
            assert_eq!(handoff.open_count, 1);
        }
    }

    #[test]
    fn the_session_names_the_turns_open_items_only() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.started("c1", run("npm run lint", true));
        ledgers.finished("c1", Some(true), Some(1));
        ledgers.end();
        ledgers.begin();
        ledgers.started("c2", run("npm test", true));
        ledgers.finished("c2", Some(true), Some(1));
        ledgers.started("c3", run("cargo test", true));
        ledgers.finished("c3", Some(true), Some(101));
        ledgers.end();
        let reply = "Done.\n\n## Next steps\n- Deploy";
        let (turn, whole) = ledgers.handoffs(true, None, Some(reply), "/p", true);
        let (turn, whole) = (turn.unwrap(), whole.unwrap());
        let open = vec![
            HandoffOpen {
                source: OpenSource::Check,
                text: Some("npm test".into()),
            },
            HandoffOpen {
                source: OpenSource::Check,
                text: Some("cargo test".into()),
            },
            HandoffOpen {
                source: OpenSource::Reply,
                text: Some("Deploy".into()),
            },
        ];
        assert_eq!(turn.open, open);
        assert_eq!(
            whole.open, open,
            "the lint that failed a turn ago is not open"
        );
        assert_eq!((turn.open_count, whole.open_count), (3, 3));
        assert_eq!(whole.checks.len(), 3, "the session still lists every check");
    }

    #[test]
    fn a_reply_item_naming_a_done_task_is_not_open() {
        let tasks = TaskProgress {
            done: 1,
            total: 2,
            current: None,
            items: vec![
                TaskItem {
                    title: "Write the parser".into(),
                    state: TaskState::Done,
                    owner: None,
                },
                TaskItem {
                    title: "Deploy".into(),
                    state: TaskState::Pending,
                    owner: None,
                },
            ],
        };
        let reply = "## Next steps\n- write the parser\n- Deploy\n- Tell the team";
        let turn = Ledgers::default()
            .handoffs(true, Some(&tasks), Some(reply), "/p", true)
            .0
            .unwrap();
        let texts: Vec<_> = turn.open.iter().map(|o| o.text.as_deref()).collect();
        assert_eq!(texts, vec![Some("Deploy"), Some("Tell the team")]);
    }

    #[test]
    fn windows_paths_match_their_folder_whatever_the_case_and_slashes() {
        assert_eq!(relative("c:\\W\\App\\src\\a.ts", "C:\\w\\app"), "src\\a.ts");
        assert_eq!(relative("C:/w/app/src/a.ts", "C:\\w\\app\\"), "src/a.ts");
        assert_eq!(relative("C:\\w\\app\\src/a.ts", "c:/w/app"), "src/a.ts");
        assert_eq!(
            relative("C:\\w\\apps\\a.ts", "C:\\w\\app"),
            "C:\\w\\apps\\a.ts"
        );
        assert_eq!(
            relative("D:\\w\\app\\a.ts", "C:\\w\\app"),
            "D:\\w\\app\\a.ts"
        );
        assert_eq!(relative("C:\\w\\app", "C:\\w\\app"), "C:\\w\\app");
        assert_eq!(relative("C:\\w\\Ä\\a.ts", "c:\\w\\ä"), "a.ts");
        // A Unix path keeps its case.
        assert_eq!(relative("/P/a.ts", "/p"), "/P/a.ts");
        assert_eq!(relative("/p/a.ts", "/p"), "a.ts");
    }

    #[test]
    fn a_transcript_read_again_after_previews_brings_back_what_they_took() {
        let mut ledgers = Ledgers::default();
        ledgers.begin();
        ledgers.edited("old", edit("/p/old.ts", 1, 0, true));
        ledgers.end();
        ledgers.begin();
        for i in 0..35 {
            ledgers.edited(&format!("t{i}"), edit(&format!("/p/{i}.ts"), 1, 0, true));
        }
        ledgers.started("c1", run("npm test", true));
        ledgers.finished("c1", Some(true), Some(1));
        ledgers.end();
        let before = ledgers.handoffs(true, None, None, "/p", true);
        ledgers.purge();
        assert!(
            ledgers
                .handoffs(true, None, None, "/p", true)
                .0
                .unwrap()
                .diffs
                .is_none()
        );
        // Read again from the start, twice: every call is told of once more.
        for _ in 0..2 {
            ledgers.edited("old", edit("/p/old.ts", 1, 0, true));
            for i in 0..35 {
                ledgers.edited(&format!("t{i}"), edit(&format!("/p/{i}.ts"), 1, 0, true));
            }
            ledgers.started("c1", run("npm test", true));
            ledgers.finished("c1", Some(true), Some(1));
        }
        let after = ledgers.handoffs(true, None, None, "/p", true);
        assert_eq!(after, before, "the same handoff, nothing doubled or moved");
        let diffs = after.0.unwrap().diffs.unwrap();
        assert_eq!(diffs.len(), DIFFS_KEPT);
        assert_eq!(diffs[0].path, "5.ts");
        assert!(
            diffs.iter().all(|d| d.path != "old.ts"),
            "a turn before keeps its diffs"
        );
    }

    #[test]
    fn a_turn_is_begun_once_until_it_ends() {
        let mut ledgers = Ledgers::default();
        assert!(!ledgers.is_open());
        ledgers.begin_once();
        ledgers.edited("t1", edit("/p/a.ts", 1, 0, true));
        ledgers.begin_once();
        assert!(ledgers.is_open());
        ledgers.end();
        assert!(!ledgers.is_open());
        assert_eq!(
            ledgers
                .handoffs(true, None, None, "/p", true)
                .0
                .unwrap()
                .changed_count,
            1,
            "begun again, the turn kept its edit"
        );
        ledgers.begin_once();
        assert!(ledgers.is_open());
        ledgers.restore();
        assert!(!ledgers.is_open(), "a turn that never ran is not open");
    }
}
