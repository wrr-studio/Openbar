// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Finishing a session's work from its page (#618): which step the checkout
//! it works in is at, the commit, and the draft pull request. Every step is
//! read from the repository each time, so a restart in the middle changes
//! nothing. Then the pull request's checks, and once it is merged, the
//! worktree and its branch are cleaned up. It never forces a push, merges, skips a hook, writes git's
//! settings or pushes to the default branch.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use serde::Serialize;
use serde_json::Value;

use super::background::Output;
use super::file_diff::{self, Change, FileDiff};
use super::handoff::fnv1a;
use super::worktree;

const QUICK: Duration = Duration::from_secs(20);
/// Hooks run the repository's own tests, and signing may ask for a PIN.
const COMMIT: Duration = Duration::from_secs(15 * 60);
const NETWORK: Duration = Duration::from_secs(60);
const PUSH: Duration = Duration::from_secs(10 * 60);
/// Files the page lists; the rest are counted.
const FILES_LISTED: usize = 500;
/// Lines of a hook's output kept for the agent.
const HOOK_LINES: usize = 60;
/// Lines of a failed check's log kept for the agent, and how long they may be.
const LOG_LINES: usize = 60;
const LOG_CHARACTERS: usize = 3500;
/// `gh api` hands over text with a terminal's colors only with this.
const COLORS_TOO: &str = "--allow-escape-sequences";
/// GitHub lists a push's checks a moment after it.
const CHECKS_COME: Duration = Duration::from_secs(90);

/// `gh` with these arguments in this folder; None when it couldn't run.
pub type Gh<'a> = &'a dyn Fn(&[&str], &str) -> Option<Output>;

// MARK: What the page reads

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Step {
    /// Changes that aren't committed.
    Commit,
    /// Commits that aren't in a pull request.
    OpenPr,
    /// A pull request is open, and has commits it doesn't know of yet.
    Push,
    /// A pull request is open with everything in it.
    Open,
    /// The pull request with this work was merged.
    Merged,
    /// Whether there is a pull request isn't known yet.
    Checking,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct File {
    pub path: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub from: Option<String>,
    pub change: Change,
    /// The session changed it, so it starts out picked.
    pub touched: bool,
    #[serde(skip)]
    untracked: bool,
}

#[cfg(test)]
impl File {
    pub fn sample(path: &str, touched: bool) -> Self {
        File {
            path: path.to_owned(),
            from: None,
            change: Change::Update,
            touched,
            untracked: false,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Pr {
    pub number: u64,
    pub url: String,
    pub draft: bool,
    /// What GitHub runs on its last commit.
    pub checks: Vec<Check>,
    /// Pushed just now: its checks aren't listed yet.
    pub waiting: bool,
    #[serde(skip)]
    pub merged: bool,
    #[serde(skip)]
    head: String,
    /// The repository it is in, as `gh -R` takes it.
    #[serde(skip)]
    repository: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum CheckState {
    Running,
    Passed,
    Failed,
    Cancelled,
    Skipped,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Check {
    pub name: String,
    pub state: CheckState,
    /// GitHub Actions ran it, so its log can be read.
    pub log: bool,
    #[serde(skip)]
    job: Option<u64>,
}

impl Pr {
    /// A pull request with these checks, for the phone's tests.
    #[cfg(test)]
    pub fn sample(checks: &[(&str, CheckState)]) -> Self {
        Pr {
            number: 7,
            url: "https://github.com/sample/app/pull/7".into(),
            draft: true,
            checks: checks
                .iter()
                .map(|(name, state)| Check {
                    name: (*name).to_owned(),
                    state: *state,
                    log: true,
                    job: Some(1),
                })
                .collect(),
            waiting: false,
            merged: false,
            head: "a".into(),
            repository: "github.com/sample/app".into(),
        }
    }

    pub fn running(&self) -> bool {
        self.waiting || self.checks.iter().any(|c| c.state == CheckState::Running)
    }

    /// The first check that went wrong, a failed one before a cancelled one.
    pub fn broken(&self) -> Option<&Check> {
        let first = |state| self.checks.iter().find(|c| c.state == state);
        first(CheckState::Failed).or_else(|| first(CheckState::Cancelled))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Host {
    None,
    Github,
    Other,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    pub step: Step,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub branch: Option<String>,
    /// On the default branch or a detached HEAD: a branch comes first.
    pub needs_branch: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub branch_idea: Option<String>,
    /// The commit it was read at: an action on another one is out of date.
    pub head: String,
    pub files: Vec<File>,
    pub file_count: usize,
    /// New files kept out for being hidden or named like a secret.
    pub left_out: usize,
    /// Commits the default branch doesn't have.
    pub ahead: usize,
    pub unpushed: usize,
    pub host: Host,
    /// `gh` is here and the remote is GitHub, so the pull request can be followed.
    pub follows: bool,
    /// The host has a page to open a pull request on, once the branch is pushed.
    pub has_page: bool,
    /// A merge, rebase or the like is under way, or files are in conflict.
    pub merging: bool,
    /// GitHub asked for a pause: it is asked less often.
    pub limited: bool,
    /// In a worktree Claude Code or the island made, which has a fourth step.
    pub worktree: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub pr: Option<Pr>,
}

/// Why an action didn't happen, as the page words it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum Problem {
    /// Another click, or the phone, is already at it.
    Busy,
    /// The checkout isn't where the page last saw it.
    Moved,
    /// The agent went back to work, or the session is gone.
    Working,
    Merging,
    EmptyMessage,
    NothingPicked,
    NeedsBranch,
    BadBranch,
    BranchTaken,
    /// git doesn't know who commits.
    Identity,
    /// A hook said no: its last line, and its output for the agent.
    Hook {
        message: String,
        output: String,
    },
    /// The remote has commits this branch doesn't.
    Rejected,
    /// It would go to the default branch.
    DefaultBranch,
    NoRemote,
    Network,
    SignedOut,
    /// GitHub limits how often it is asked.
    Limited,
    /// The pull request isn't merged, or not with everything in the worktree.
    NotMerged,
    /// The worktree has changes that would be lost.
    Unsaved,
    /// The check keeps no log that can be read.
    NoLog,
    Failed {
        message: String,
    },
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum Opened {
    Pr {
        pr: Pr,
    },
    /// Pushed; the host's page for a new one is `url`, where it has one.
    Pushed {
        url: Option<String>,
    },
}

fn failed(message: impl Into<String>) -> Problem {
    Problem::Failed {
        message: message.into(),
    }
}

// MARK: Reading the checkout

fn git(arguments: &[&str], root: &str) -> Option<Output> {
    worktree::git(arguments, root, QUICK)
}

fn said(output: Option<Output>) -> Option<String> {
    let output = output.filter(|o| o.ok)?;
    Some(String::from_utf8_lossy(&output.out).trim().to_owned()).filter(|t| !t.is_empty())
}

fn exists(root: &str, reference: &str) -> bool {
    git(&["rev-parse", "--verify", "-q", reference], root).is_some_and(|o| o.ok)
}

fn count(root: &str, arguments: &[&str]) -> usize {
    let mut all = vec!["rev-list", "--count"];
    all.extend_from_slice(arguments);
    said(git(&all, root))
        .and_then(|n| n.parse().ok())
        .unwrap_or(0)
}

/// The top of the checkout `folder` is in.
pub fn root_of(folder: &str) -> Option<String> {
    if !Path::new(folder).is_dir() {
        return None;
    }
    said(git(&["rev-parse", "--show-toplevel"], folder))
}

struct Checkout {
    root: String,
    head: String,
    branch: Option<String>,
    remote: Option<String>,
    default: Option<String>,
}

impl Checkout {
    /// None outside a repository, and in one with no commit yet.
    fn read(folder: &str) -> Option<Self> {
        let root = root_of(folder)?;
        let head = said(git(&["rev-parse", "--verify", "-q", "HEAD"], &root))?;
        let branch = worktree::branch(&root);
        let remotes = said(git(&["remote"], &root)).unwrap_or_default();
        // Where `git push` would send it, before where it is pulled from.
        let setting = |name: &str| {
            said(git(&["config", "--get", name], &root))
                .filter(|value| remotes.lines().any(|r| r == value))
        };
        let own = |what: &str| {
            branch
                .as_ref()
                .and_then(|b| setting(&format!("branch.{b}.{what}")))
        };
        let remote = own("pushRemote")
            .or_else(|| setting("remote.pushDefault"))
            .or_else(|| own("remote"))
            .or_else(|| {
                remotes
                    .lines()
                    .find(|r| *r == "origin")
                    .or(remotes.lines().next())
                    .map(str::to_owned)
            });
        let default = remote.as_ref().and_then(|r| {
            said(git(
                &[
                    "symbolic-ref",
                    "--quiet",
                    "--short",
                    &format!("refs/remotes/{r}/HEAD"),
                ],
                &root,
            ))
            .and_then(|name| name.strip_prefix(&format!("{r}/")).map(str::to_owned))
            .or_else(|| {
                ["main", "master"]
                    .into_iter()
                    .find(|b| exists(&root, &format!("refs/remotes/{r}/{b}")))
                    .map(str::to_owned)
            })
        });
        Some(Checkout {
            root,
            head,
            branch,
            remote,
            default,
        })
    }

    fn on_default(&self) -> bool {
        self.branch
            .as_deref()
            .is_some_and(|b| is_default_name(b) || self.default.as_deref() == Some(b))
    }

    fn needs_branch(&self) -> bool {
        self.branch.is_none() || self.on_default()
    }

    fn remote_ref(&self, branch: &str) -> Option<String> {
        let name = format!("refs/remotes/{}/{branch}", self.remote.as_ref()?);
        exists(&self.root, &name).then_some(name)
    }

    /// What the default branch doesn't have, as `rev-list` and `log` take it.
    fn range(&self) -> Vec<String> {
        match self.default.as_ref().and_then(|d| self.remote_ref(d)) {
            Some(base) => vec!["HEAD".to_owned(), format!("^{base}")],
            None => vec!["HEAD".into(), "--not".into(), "--remotes".into()],
        }
    }

    fn ahead(&self) -> usize {
        if self.remote.is_none() {
            return 0;
        }
        let range = self.range();
        count(
            &self.root,
            &range.iter().map(String::as_str).collect::<Vec<_>>(),
        )
    }

    fn merging(&self) -> bool {
        let Some(dir) = said(git(&["rev-parse", "--absolute-git-dir"], &self.root)) else {
            return false;
        };
        [
            "MERGE_HEAD",
            "CHERRY_PICK_HEAD",
            "REVERT_HEAD",
            "rebase-merge",
            "rebase-apply",
        ]
        .iter()
        .any(|name| Path::new(&dir).join(name).exists())
    }

    fn address(&self) -> Option<Address> {
        let remote = self.remote.as_deref()?;
        Address::parse(&said(git(
            &["remote", "get-url", "--push", remote],
            &self.root,
        ))?)
    }
}

/// Names no push goes to, whatever the remote says its default is.
fn is_default_name(branch: &str) -> bool {
    matches!(branch, "main" | "master")
}

/// `git status --porcelain=v1 -z`: the files, how many new ones stay out,
/// and whether any is in conflict.
fn parse_status(raw: &[u8]) -> (Vec<File>, usize, bool) {
    let mut fields = raw
        .split(|&b| b == 0)
        .map(|f| String::from_utf8_lossy(f).into_owned());
    let (mut files, mut left_out, mut conflict) = (Vec::new(), 0, false);
    while let Some(field) = fields.next() {
        let (Some(code), Some(path)) = (field.get(..2), field.get(3..)) else {
            continue;
        };
        let from = code.contains(['R', 'C']).then(|| fields.next()).flatten();
        if code.contains('U') || matches!(code, "AA" | "DD") {
            conflict = true;
        }
        // A repository inside this one is its own.
        if path.is_empty() || path.ends_with('/') {
            continue;
        }
        // " A" is a new file `git add -N` told the index of.
        let new = code == "??" || code.trim_start().starts_with('A');
        let private = crate::phone::files::is_private;
        let hidden = from.as_deref().is_some_and(|from| !private(from));
        if (new || hidden) && private(path) {
            left_out += 1;
            continue;
        }
        files.push(File {
            path: path.to_owned(),
            // A copy leaves its source as it was.
            from: from.filter(|_| code.contains('R')),
            change: if new {
                Change::Add
            } else if code.contains('D') {
                Change::Delete
            } else {
                Change::Update
            },
            touched: false,
            untracked: code == "??",
        });
    }
    (files, left_out, conflict)
}

/// Marks what the session changed. Its edits are kept as keys of the paths
/// its agent named, so each file is tried in every way one names it.
fn mark_touched(files: &mut [File], folder: &str, root: &str, keys: &HashSet<u64>) {
    if keys.is_empty() {
        return;
    }
    let prefix = said(git(&["rev-parse", "--show-prefix"], folder)).unwrap_or_default();
    let slashed = folder.replace('\\', "/");
    let slashed = slashed.trim_end_matches('/');
    let mut bases = vec![format!("{}/", root.trim_end_matches('/'))];
    // The root as the session's own folder spells it, a link in it included.
    if let Some(own) = format!("{slashed}/").strip_suffix(&prefix) {
        bases.push(own.to_owned());
    }
    // And as a session in a WSL distribution names it (#657).
    bases.extend(
        super::wsl::names_inside(root)
            .iter()
            .map(|name| format!("{name}/")),
    );
    let known = |path: &str| {
        let mut names: Vec<String> = bases.iter().map(|b| format!("{b}{path}")).collect();
        if let Some(inside) = path.strip_prefix(&prefix) {
            names.push(inside.to_owned());
            names.push(format!("./{inside}"));
        }
        names.push(path.to_owned());
        names.iter().any(|name| {
            let mut spellings = vec![name.clone(), name.replace('/', "\\")];
            if cfg!(windows) && name.as_bytes().get(1) == Some(&b':') {
                for spelling in spellings.clone() {
                    let (drive, rest) = spelling.split_at(1);
                    spellings.push(format!("{}{rest}", drive.to_lowercase()));
                    spellings.push(format!("{}{rest}", drive.to_uppercase()));
                }
            }
            spellings
                .iter()
                .any(|s| keys.contains(&fnv1a(s.as_bytes())))
        })
    };
    for file in files {
        file.touched = known(&file.path) || file.from.as_deref().is_some_and(known);
    }
}

fn changed_files(
    root: &str,
    folder: &str,
    keys: &HashSet<u64>,
) -> Option<(Vec<File>, usize, bool)> {
    let output = git(
        &[
            "-c",
            "core.fsmonitor=false",
            "status",
            "--porcelain=v1",
            "-z",
            "--untracked-files=all",
            "--ignore-submodules=dirty",
        ],
        root,
    )
    .filter(|o| o.ok)?;
    let (mut files, left_out, conflict) = parse_status(&output.out);
    mark_touched(&mut files, folder, root, keys);
    files.sort_by_key(|f| !f.touched);
    Some((files, left_out, conflict))
}

/// The first of `work`, a session's folder in the checkout at `root` and the
/// keys of the files it changed, with some of those still uncommitted (#686).
pub fn left_uncommitted(root: &str, work: &[(&str, &HashSet<u64>)]) -> Option<usize> {
    if work.is_empty() {
        return None;
    }
    let (files, _, _) = changed_files(root, root, &HashSet::new())?;
    work.iter().position(|(folder, keys)| {
        let mut files = files.clone();
        mark_touched(&mut files, folder, root, keys);
        files.iter().any(|f| f.touched)
    })
}

/// The branch the remote merges into, for the checkout at `root`.
pub fn default_branch(root: &str) -> Option<String> {
    Checkout::read(root)?.default
}

/// The step a checkout is at. Files the session never touched don't hold up
/// commits that are ready for a pull request.
fn step(
    files: &[File],
    ahead: usize,
    unpushed: usize,
    pr: Option<&Pr>,
    known: bool,
    made: bool,
) -> Option<Step> {
    if files.iter().any(|f| f.touched) {
        return Some(Step::Commit);
    }
    if !known {
        return Some(Step::Checking);
    }
    match pr {
        Some(pr) if pr.merged && made => Some(Step::Merged),
        Some(pr) if pr.merged => (!files.is_empty()).then_some(Step::Commit),
        Some(_) if unpushed > 0 => Some(Step::Push),
        Some(_) => Some(Step::Open),
        None if ahead > 0 => Some(Step::OpenPr),
        None if !files.is_empty() => Some(Step::Commit),
        None => None,
    }
}

/// The pull request of each checkout and branch asked about; None for one without.
type KnownPrs = HashMap<(String, String), Option<Pr>>;

/// Pull requests found, for the page to open with.
static KNOWN: Mutex<Option<KnownPrs>> = Mutex::new(None);

fn known_pr(root: &str, branch: &str) -> Option<Option<Pr>> {
    let known = KNOWN.lock().unwrap();
    known
        .as_ref()?
        .get(&(root.to_owned(), branch.to_owned()))
        .cloned()
}

fn keep_pr(root: &str, branch: &str, pr: Option<Pr>) {
    KNOWN
        .lock()
        .unwrap()
        .get_or_insert_with(HashMap::new)
        .insert((root.to_owned(), branch.to_owned()), pr);
}

/// Where the work in `folder` stands; None when there is nothing left to do.
/// `online` asks GitHub for the branch's pull request; without it, what was
/// last heard is used.
pub fn status(
    folder: &str,
    keys: &HashSet<u64>,
    name: &str,
    online: bool,
    gh: Option<Gh>,
) -> Option<Status> {
    let checkout = Checkout::read(folder)?;
    let (mut files, left_out, conflict) = changed_files(&checkout.root, folder, keys)?;
    let ahead = checkout.ahead();
    let address = checkout.address();
    let host = match (&checkout.remote, &address) {
        (None, _) => Host::None,
        (Some(_), Some(a)) if a.is_github() => Host::Github,
        _ => Host::Other,
    };
    let made = is_made(folder, &checkout.root);
    let mut known = true;
    let mut pr = None;
    if let (Some(branch), Some(address), Some(gh), Host::Github, true, false) = (
        checkout.branch.as_deref(),
        &address,
        gh,
        host,
        // Merged and fetched, a branch may have nothing of its own left.
        ahead > 0 || made,
        checkout.on_default(),
    ) {
        if online && !limited() && due(&checkout.root) {
            // A look that failed leaves what was known; the button says why.
            match follow(gh, &checkout, address, branch) {
                Ok(found) => {
                    keep_pr(&checkout.root, branch, found.clone());
                    pr = found;
                }
                Err(_) => pr = known_pr(&checkout.root, branch).flatten(),
            }
        } else {
            match known_pr(&checkout.root, branch) {
                Some(found) => pr = found,
                None => known = false,
            }
        }
    }
    // Work done after the merge isn't in it.
    if pr
        .as_ref()
        .is_some_and(|p| p.merged && !contained(&checkout, p))
    {
        pr = None;
    }
    let unpushed = match checkout
        .branch
        .as_deref()
        .and_then(|b| checkout.remote_ref(b))
    {
        Some(pushed) => count(&checkout.root, &["HEAD", &format!("^{pushed}")]),
        None => ahead,
    };
    let has_page = checkout
        .address()
        .and_then(|a| a.new_pr(checkout.branch.as_deref()?, None))
        .is_some();
    let step = step(&files, ahead, unpushed, pr.as_ref(), known, made)?;
    if step == Step::Merged && is_kept(&checkout) {
        return None;
    }
    let needs_branch = checkout.needs_branch();
    let file_count = files.len();
    files.truncate(FILES_LISTED);
    Some(Status {
        step,
        branch_idea: needs_branch.then(|| branch_idea(&checkout.root, name)),
        needs_branch,
        merging: conflict || checkout.merging(),
        limited: limited(),
        worktree: made,
        branch: checkout.branch,
        head: checkout.head,
        files,
        file_count,
        left_out,
        ahead,
        unpushed,
        follows: host == Host::Github && gh.is_some(),
        has_page,
        host,
        pr,
    })
}

/// A branch name from the session's, not taken yet.
fn branch_idea(root: &str, name: &str) -> String {
    let taken: HashSet<String> = said(git(
        &["for-each-ref", "--format=%(refname:short)", "refs/heads"],
        root,
    ))
    .unwrap_or_default()
    .lines()
    .map(str::to_owned)
    .collect();
    let slug = worktree::slug(name, 40);
    let base = match slug.as_str() {
        "" | "main" | "master" => "session",
        slug => slug,
    };
    worktree::unique(base, &taken)
}

/// Everything uncommitted in the checkout, file by file.
pub fn changes(folder: &str) -> Option<Vec<FileDiff>> {
    let checkout = Checkout::read(folder)?;
    let (files, _, _) = changed_files(&checkout.root, folder, &HashSet::new())?;
    let read = crate::phone::diff::collect(folder).ok()?;
    let mut diffs = file_diff::patch("", &read.patch, None);
    for file in &files {
        match diffs.iter_mut().find(|d| d.path == file.path) {
            Some(diff) => {
                diff.change = file.change;
            }
            // Binary, empty, or only moved: named, with no lines to show.
            None => diffs.push(FileDiff {
                path: file.path.clone(),
                change: file.change,
                ..Default::default()
            }),
        }
        if let (Some(from), Some(diff)) =
            (&file.from, diffs.iter_mut().find(|d| d.path == file.path))
        {
            diff.path = from.clone();
            diff.moved_to = Some(file.path.clone());
        }
    }
    Some(file_diff::limited(diffs))
}

// MARK: One action at a time

static AT_WORK: Mutex<Option<HashSet<String>>> = Mutex::new(None);

/// Told once an action at a checkout is over.
static ACTED: OnceLock<Box<dyn Fn() + Send + Sync>> = OnceLock::new();

pub fn on_action(tell: impl Fn() + Send + Sync + 'static) {
    let _ = ACTED.set(Box::new(tell));
}

/// Holds a checkout while an action is at it: a second click, or the same
/// button on the phone, finds it taken.
struct Hold(String);

impl Hold {
    fn take(root: &str) -> Result<Self, Problem> {
        let mut held = AT_WORK.lock().unwrap();
        if held
            .get_or_insert_with(HashSet::new)
            .insert(root.to_owned())
        {
            Ok(Hold(root.to_owned()))
        } else {
            Err(Problem::Busy)
        }
    }
}

impl Drop for Hold {
    fn drop(&mut self) {
        if let Some(held) = AT_WORK.lock().unwrap().as_mut() {
            held.remove(&self.0);
        }
        // What it changed is asked about at once.
        if let Some(asked) = ASKED.lock().unwrap().as_mut() {
            asked.remove(&self.0);
        }
        // The other places that show this checkout look again.
        if let Some(tell) = ACTED.get() {
            tell();
        }
    }
}

/// The checkout, held, and still at the commit the page saw.
fn begin(folder: &str, head: &str) -> Result<(Checkout, Hold), Problem> {
    let root = root_of(folder).ok_or(Problem::Moved)?;
    let hold = Hold::take(&root)?;
    let checkout = Checkout::read(folder).ok_or(Problem::Moved)?;
    if checkout.head != head {
        return Err(Problem::Moved);
    }
    Ok((checkout, hold))
}

/// Starts the branch the person named, when the checkout needs one.
fn start_branch(checkout: &mut Checkout, name: Option<&str>) -> Result<(), Problem> {
    if !checkout.needs_branch() {
        return Ok(());
    }
    let name = name
        .map(str::trim)
        .filter(|n| !n.is_empty())
        .ok_or(Problem::NeedsBranch)?;
    let valid = !name.starts_with('-')
        && git(&["check-ref-format", "--branch", name], &checkout.root).is_some_and(|o| o.ok);
    if !valid || is_default_name(name) || checkout.default.as_deref() == Some(name) {
        return Err(Problem::BadBranch);
    }
    if exists(&checkout.root, &format!("refs/heads/{name}")) || checkout.remote_ref(name).is_some()
    {
        return Err(Problem::BranchTaken);
    }
    match git(&["switch", "--no-track", "-c", name], &checkout.root) {
        Some(o) if o.ok => {
            checkout.branch = Some(name.to_owned());
            Ok(())
        }
        Some(o) => Err(failed(worktree::last_line(&o.error))),
        None => Err(failed("")),
    }
}

// MARK: Commit

/// A list of paths for git to read, gone once it has.
struct Paths(std::path::PathBuf);

impl Paths {
    fn write<'a>(paths: impl Iterator<Item = &'a str>) -> Option<Self> {
        static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let file = std::env::temp_dir().join(format!(
            "openbar-commit-{}-{}.paths",
            std::process::id(),
            NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        // As they are, said here and not in the environment, which the
        // repository's hooks would inherit.
        let list: Vec<String> = paths.map(|p| format!(":(top,literal){p}")).collect();
        std::fs::write(&file, list.join("\0")).ok()?;
        Some(Paths(file))
    }

    fn argument(&self) -> String {
        format!("--pathspec-from-file={}", self.0.to_string_lossy())
    }
}

impl Drop for Paths {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0);
    }
}

/// Commits the picked files, whole, and nothing else: what is staged beside
/// them stays staged. Returns the new commit.
pub fn commit(
    folder: &str,
    head: &str,
    picked: &[String],
    message: &str,
    branch: Option<&str>,
) -> Result<String, Problem> {
    let message = message.trim();
    if message.is_empty() {
        return Err(Problem::EmptyMessage);
    }
    let (mut checkout, _hold) = begin(folder, head)?;
    let (files, _, conflict) =
        changed_files(&checkout.root, folder, &HashSet::new()).ok_or_else(|| failed(""))?;
    if conflict || checkout.merging() {
        return Err(Problem::Merging);
    }
    // Only what git lists as changed now: a file that went back to how it
    // was drops out, and one kept out for its name can't be asked for.
    let picked: HashSet<&str> = picked.iter().map(String::as_str).collect();
    let files: Vec<&File> = files
        .iter()
        .filter(|f| picked.contains(f.path.as_str()))
        .collect();
    if files.is_empty() {
        return Err(Problem::NothingPicked);
    }
    if !git(&["var", "GIT_COMMITTER_IDENT"], &checkout.root).is_some_and(|o| o.ok) {
        return Err(Problem::Identity);
    }
    start_branch(&mut checkout, branch)?;
    let root = checkout.root.as_str();
    let all = Paths::write(
        files
            .iter()
            .flat_map(|f| std::iter::once(f.path.as_str()).chain(f.from.as_deref())),
    )
    .ok_or_else(|| failed(""))?;
    let new: Vec<&str> = files
        .iter()
        .filter(|f| f.untracked)
        .map(|f| f.path.as_str())
        .collect();
    let new_list = Paths::write(new.iter().copied()).ok_or_else(|| failed(""))?;
    if !new.is_empty() {
        // `commit` takes only files git knows of.
        let added = git(
            &["add", "-N", &new_list.argument(), "--pathspec-file-nul"],
            root,
        );
        if let Some(o) = added.as_ref().filter(|o| !o.ok) {
            return Err(failed(worktree::last_line(&o.error)));
        }
    }
    let output = worktree::git(
        &[
            "commit",
            "--only",
            "-m",
            message,
            &all.argument(),
            "--pathspec-file-nul",
        ],
        root,
        COMMIT,
    );
    match output {
        Some(o) if o.ok => {
            settle_index(root);
            said(git(&["rev-parse", "HEAD"], root)).ok_or_else(|| failed(""))
        }
        refused => {
            if !new.is_empty() {
                let _ = git(
                    &["reset", "-q", &new_list.argument(), "--pathspec-file-nul"],
                    root,
                );
            }
            let hooks = ["pre-commit", "prepare-commit-msg", "commit-msg"];
            Err(refused.map_or_else(|| failed(""), |o| refusal(root, &o, &hooks)))
        }
    }
}

/// `commit --only` leaves the index with the files as they were before a hook
/// formatted them or added its own, so they would still read as uncommitted.
/// The index takes what was committed; what is staged beside it stays.
fn settle_index(root: &str) {
    let changed = git(
        &[
            "diff-tree",
            "--no-commit-id",
            "--name-only",
            "--no-renames",
            "-r",
            "-z",
            "HEAD",
        ],
        root,
    );
    let Some(changed) = changed.filter(|o| o.ok) else {
        return;
    };
    let paths = String::from_utf8_lossy(&changed.out).into_owned();
    if let Some(list) = Paths::write(paths.split('\0').filter(|p| !p.is_empty())) {
        let _ = git(
            &["reset", "-q", &list.argument(), "--pathspec-file-nul"],
            root,
        );
    }
}

/// Why git stopped: one of `hooks` said no, or git did.
fn refusal(root: &str, output: &Output, hooks: &[&str]) -> Problem {
    let text = plain(&format!(
        "{}\n{}",
        String::from_utf8_lossy(&output.out),
        output.error
    ));
    let lines: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
    let last = lines.last().map_or("", |l| l.trim()).to_owned();
    let own = lines.iter().any(|l| l.starts_with("fatal: "));
    let hooked = hooks.iter().any(|hook| {
        said(git(
            &["rev-parse", "--git-path", &format!("hooks/{hook}")],
            root,
        ))
        .is_some_and(|path| Path::new(root).join(path).is_file())
    });
    if own || !hooked {
        return failed(last);
    }
    // git's own closing words on a push say nothing of why.
    let why: Vec<&str> = lines
        .iter()
        .copied()
        .filter(|l| !l.starts_with("error: failed to push"))
        .collect();
    Problem::Hook {
        message: why.last().map_or(last, |l| l.trim().to_owned()),
        output: why[why.len().saturating_sub(HOOK_LINES)..].join("\n"),
    }
}

/// Text without a terminal's colors and cursor moves.
fn plain(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\u{1b}' {
            if chars.next_if_eq(&'[').is_some() {
                while chars.next().is_some_and(|c| !('@'..='~').contains(&c)) {}
            }
        } else if c == '\r' {
            if chars.peek() != Some(&'\n') {
                out.push('\n');
            }
        } else if c == '\n' || c == '\t' || !c.is_control() {
            out.push(c);
        }
    }
    out
}

// MARK: Pull request

/// Where a remote is: its host and the repository's path there.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Address {
    host: String,
    path: String,
}

impl Address {
    /// `https://host/owner/repo.git`, `ssh://git@host:22/owner/repo` and
    /// `git@host:owner/repo.git`; None for a folder on this computer.
    fn parse(url: &str) -> Option<Self> {
        let (host, path) = if let Some((scheme, rest)) = url.split_once("://") {
            if scheme == "file" {
                return None;
            }
            let (host, path) = rest.split_once('/')?;
            let host = host.rsplit('@').next()?;
            (host.split(':').next()?, path)
        } else {
            let (host, path) = url.split_once(':')?;
            // `C:\repo` is a folder.
            if host.len() < 2 || host.contains(['/', '\\']) {
                return None;
            }
            (host.rsplit('@').next()?, path)
        };
        let path = path.trim_matches('/');
        let path = path.strip_suffix(".git").unwrap_or(path);
        if host.is_empty() || !path.contains('/') {
            return None;
        }
        let host = host.to_lowercase();
        // An SSH alias for a second account, such as `github-work`.
        // Or `github.com-work`, as GitHub's own guides name one.
        let alias = !host.contains('.') && host.starts_with("github")
            || host
                .strip_prefix("github.com")
                .is_some_and(|rest| rest.starts_with(['-', '_']) && !rest.contains('.'));
        let host = if alias || host == "ssh.github.com" {
            "github.com".to_owned()
        } else {
            host
        };
        Some(Address {
            host,
            path: path.to_owned(),
        })
    }

    fn is_github(&self) -> bool {
        (self.host == "github.com" || self.host.starts_with("github."))
            && self.path.split('/').count() == 2
    }

    fn owner(&self) -> &str {
        self.path.split('/').next().unwrap_or("")
    }

    fn name(&self) -> String {
        format!("{}/{}", self.host, self.path)
    }

    /// The host's page for a new pull request, where it is known.
    fn new_pr(&self, branch: &str, base: Option<&str>) -> Option<String> {
        let encoded = |text: &str, slash: bool| -> String {
            text.bytes()
                .map(|b| match b {
                    b'a'..=b'z' | b'A'..=b'Z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                        (b as char).to_string()
                    }
                    b'/' if slash => "/".to_owned(),
                    b => format!("%{b:02X}"),
                })
                .collect()
        };
        let site = format!("https://{}/{}", self.host, encoded(&self.path, true));
        if self.is_github() {
            let from = encoded(branch, true);
            Some(match base {
                Some(base) => {
                    format!("{site}/compare/{}...{from}?expand=1", encoded(base, true))
                }
                None => format!("{site}/compare/{from}?expand=1"),
            })
        } else if self.host.contains("gitlab") {
            Some(format!(
                "{site}/-/merge_requests/new?merge_request%5Bsource_branch%5D={}",
                encoded(branch, false)
            ))
        } else if self.host == "bitbucket.org" {
            Some(format!(
                "{site}/pull-requests/new?source={}",
                encoded(branch, false)
            ))
        } else {
            None
        }
    }
}

/// The repository a pull request goes to: the one a fork came from. Asked
/// once a run.
fn target(gh: Gh, root: &str, address: &Address) -> Result<String, Problem> {
    static KNOWN: Mutex<Option<HashMap<String, String>>> = Mutex::new(None);
    let name = address.name();
    // `gh repo set-default` on this repository: the person has said where.
    if is_chosen(root, address) {
        return Ok(name);
    }
    if !cfg!(test)
        && let Some(found) = KNOWN.lock().unwrap().as_ref().and_then(|k| k.get(&name))
    {
        return Ok(found.clone());
    }
    let found = asked_target(gh, root, address)?;
    KNOWN
        .lock()
        .unwrap()
        .get_or_insert_with(HashMap::new)
        .insert(name, found.clone());
    Ok(found)
}

/// Whether `gh repo set-default` picked the repository at `address`.
fn is_chosen(root: &str, address: &Address) -> bool {
    let set = git(
        &["config", "--get-regexp", r"^remote\..*\.gh-resolved$"],
        root,
    );
    said(set).unwrap_or_default().lines().any(|line| {
        line.strip_suffix(".gh-resolved base")
            .and_then(|l| l.strip_prefix("remote."))
            .and_then(|remote| said(git(&["remote", "get-url", "--push", remote], root)))
            .and_then(|url| Address::parse(&url))
            .is_some_and(|at| at == *address)
    })
}

fn asked_target(gh: Gh, root: &str, address: &Address) -> Result<String, Problem> {
    let name = address.name();
    let output =
        gh(&["repo", "view", &name, "--json", "isFork,parent"], root).ok_or_else(|| failed(""))?;
    if !output.ok {
        return Err(network_problem(&output));
    }
    let value: Value = serde_json::from_slice(&output.out).unwrap_or_default();
    let parent = &value["parent"];
    Ok(
        match (
            value["isFork"].as_bool(),
            parent["owner"]["login"].as_str(),
            parent["name"].as_str(),
        ) {
            (Some(true), Some(owner), Some(repo)) => format!("{}/{owner}/{repo}", address.host),
            _ => name,
        },
    )
}

/// The branch's pull request, whoever opened it: an open one, else the
/// latest merged one.
fn find_pr(gh: Gh, root: &str, address: &Address, branch: &str) -> Result<Option<Pr>, Problem> {
    let repository = target(gh, root, address)?;
    let output = gh(
        &[
            "pr",
            "list",
            "-R",
            &repository,
            "--head",
            branch,
            "--state",
            "all",
            "--limit",
            "30",
            "--json",
            "number,url,state,isDraft,headRefOid,headRepositoryOwner",
        ],
        root,
    )
    .ok_or_else(|| failed(""))?;
    if !output.ok {
        return Err(network_problem(&output));
    }
    Ok(pick_pr(&output.out, address.owner(), &repository))
}

fn pick_pr(list: &[u8], owner: &str, repository: &str) -> Option<Pr> {
    let list: Vec<Value> = serde_json::from_slice(list).ok()?;
    let read = |state: &str| {
        list.iter()
            // Someone else's fork can have a branch of the same name.
            .filter(|p| {
                p["headRepositoryOwner"]["login"]
                    .as_str()
                    .is_none_or(|o| o.eq_ignore_ascii_case(owner))
            })
            .filter(|p| p["state"].as_str() == Some(state))
            .filter_map(|p| {
                Some(Pr {
                    number: p["number"].as_u64()?,
                    url: p["url"].as_str()?.to_owned(),
                    draft: p["isDraft"].as_bool().unwrap_or(false),
                    checks: Vec::new(),
                    waiting: false,
                    merged: state == "MERGED",
                    head: p["headRefOid"].as_str().unwrap_or("").to_owned(),
                    repository: repository.to_owned(),
                })
            })
            .max_by_key(|p| p.number)
    };
    read("OPEN").or_else(|| read("MERGED"))
}

/// What git or `gh` said about reaching the host.
fn network_problem(output: &Output) -> Problem {
    let text = plain(&output.error);
    let lower = text.to_lowercase();
    let says = |words: &[&str]| words.iter().any(|w| lower.contains(w));
    if says(&["rate limit", "http 429", "abuse detection"]) {
        pause();
        Problem::Limited
    } else if says(&[
        "gh auth login",
        "authentication failed",
        "could not read username",
        "could not read password",
        "permission denied (publickey",
        "terminal prompts disabled",
        "bad credentials",
    ]) {
        Problem::SignedOut
    } else if says(&[
        "could not resolve host",
        "couldn't connect",
        "failed to connect",
        "error connecting to",
        "connection timed out",
        "connection refused",
        "network is unreachable",
        "no such host",
        "operation timed out",
    ]) {
        Problem::Network
    } else {
        failed(worktree::last_line(&text))
    }
}

/// The one push there is: this branch to its own name, nothing forced, no
/// tags or submodules with it, no settings written.
fn push_arguments<'a>(remote: &'a str, refspec: &'a str) -> [&'a str; 5] {
    [
        "push",
        "--no-follow-tags",
        "--recurse-submodules=no",
        remote,
        refspec,
    ]
}

fn push(checkout: &Checkout) -> Result<(), Problem> {
    let remote = checkout.remote.as_deref().ok_or(Problem::NoRemote)?;
    let branch = checkout.branch.as_deref().ok_or(Problem::NeedsBranch)?;
    if checkout.on_default() {
        return Err(Problem::DefaultBranch);
    }
    // git's words are read below, so they are asked for in English.
    let english = [("LC_ALL", "C.UTF-8"), ("LANGUAGE", "en")];
    // What the remote itself calls its default, not what was last fetched.
    // Where it is pushed to, when that isn't where it is fetched from.
    let place = |arguments: &[&str]| said(git(arguments, &checkout.root));
    let fetched = place(&["remote", "get-url", remote]);
    let pushed =
        place(&["remote", "get-url", "--push", remote]).filter(|p| Some(p) != fetched.as_ref());
    let asked = worktree::git_with(
        &[
            "ls-remote",
            "--symref",
            pushed.as_deref().unwrap_or(remote),
            "HEAD",
        ],
        &checkout.root,
        NETWORK,
        &english,
    )
    .ok_or(Problem::Network)?;
    if !asked.ok {
        return Err(network_problem(&asked));
    }
    let answer = String::from_utf8_lossy(&asked.out).into_owned();
    let default = answer
        .lines()
        .find_map(|l| l.strip_prefix("ref: refs/heads/")?.split('\t').next());
    // An empty repository makes the first branch it gets its default.
    if answer.trim().is_empty() || default == Some(branch) {
        return Err(Problem::DefaultBranch);
    }
    let refspec = format!("refs/heads/{branch}:refs/heads/{branch}");
    let output = worktree::git_with(
        &push_arguments(remote, &refspec),
        &checkout.root,
        PUSH,
        &english,
    )
    .ok_or(Problem::Network)?;
    if output.ok {
        PUSHED
            .lock()
            .unwrap()
            .get_or_insert_with(HashMap::new)
            .insert(checkout.root.clone(), Instant::now());
        return Ok(());
    }
    if output.error.contains("[rejected]") {
        return Err(Problem::Rejected);
    }
    if output.error.contains("[remote rejected]") {
        let why = output
            .error
            .lines()
            .rfind(|l| l.contains("[remote rejected]"))
            .unwrap_or("");
        return Err(failed(why.trim_start_matches([' ', '!']).trim()));
    }
    match network_problem(&output) {
        Problem::Failed { .. } => Err(refusal(&checkout.root, &output, &["pre-push"])),
        problem => Err(problem),
    }
}

/// A title and body from the commits: one commit's own message, or the
/// first one's subject over a list of all of them.
fn describe(checkout: &Checkout) -> (String, String) {
    let range = checkout.range();
    let mut arguments = vec![
        "log",
        "--no-show-signature",
        "--reverse",
        "--no-merges",
        "--format=%s%x1f%b%x1e",
    ];
    arguments.extend(range.iter().map(String::as_str));
    let text = said(git(&arguments, &checkout.root)).unwrap_or_default();
    let commits: Vec<(&str, &str)> = text
        .split('\u{1e}')
        .filter_map(|c| c.trim_start().split_once('\u{1f}'))
        .collect();
    match commits.as_slice() {
        [] => (checkout.branch.clone().unwrap_or_default(), String::new()),
        [(subject, body)] => ((*subject).to_owned(), body.trim().to_owned()),
        many => (
            many[0].0.to_owned(),
            many.iter()
                .map(|(subject, _)| format!("- {subject}"))
                .collect::<Vec<_>>()
                .join("\n"),
        ),
    }
}

/// Pushes the branch and opens a draft for it, or picks up the pull request
/// it has. Without a `gh` that can, the host's own page takes over.
pub fn open_pr(
    folder: &str,
    head: &str,
    branch: Option<&str>,
    gh: Option<Gh>,
) -> Result<Opened, Problem> {
    let (mut checkout, _hold) = begin(folder, head)?;
    if checkout.remote.is_none() {
        return Err(Problem::NoRemote);
    }
    if checkout.ahead() == 0 {
        return Err(Problem::Moved);
    }
    start_branch(&mut checkout, branch)?;
    push(&checkout)?;
    let branch = checkout.branch.clone().unwrap_or_default();
    match (checkout.address(), gh) {
        (Some(address), Some(gh)) if address.is_github() => {
            finish_pr(&checkout, &branch, &address, gh)
        }
        (address, _) => Ok(Opened::Pushed {
            url: address.and_then(|a| a.new_pr(&branch, checkout.default.as_deref())),
        }),
    }
}

/// The pull request of a branch already pushed to GitHub.
fn finish_pr(
    checkout: &Checkout,
    branch: &str,
    address: &Address,
    gh: Gh,
) -> Result<Opened, Problem> {
    let page = || Opened::Pushed {
        url: address.new_pr(branch, checkout.default.as_deref()),
    };
    let root = checkout.root.as_str();
    let opened = |pr: Pr| {
        keep_pr(root, branch, Some(pr.clone()));
        Ok(Opened::Pr { pr })
    };
    let find = || find_pr(gh, root, address, branch);
    match find() {
        Ok(Some(pr)) if !pr.merged => return opened(pr),
        Ok(_) => {}
        // Signed out of `gh`, though git could push: the browser may be signed in.
        Err(Problem::SignedOut) => return Ok(page()),
        Err(problem) => return Err(problem),
    }
    let repository = target(gh, root, address)?;
    let from = if repository == address.name() {
        branch.to_owned()
    } else {
        format!("{}:{branch}", address.owner())
    };
    let (title, body) = describe(checkout);
    let output = gh(
        &[
            "pr",
            "create",
            "-R",
            &repository,
            "--head",
            &from,
            "--draft",
            "--title",
            &title,
            "--body",
            &body,
        ],
        root,
    )
    .ok_or(Problem::Network)?;
    if !output.ok {
        let lower = output.error.to_lowercase();
        if lower.contains("already exists")
            && let Ok(Some(pr)) = find()
        {
            return opened(pr);
        }
        // Not every plan has drafts, and one that isn't asks people to review.
        if lower.contains("draft pull requests are not supported") {
            return Ok(page());
        }
        return Err(network_problem(&output));
    }
    let answer = String::from_utf8_lossy(&output.out).into_owned();
    let url = answer
        .lines()
        .rev()
        .map(str::trim)
        .find(|l| l.starts_with("https://"))
        .unwrap_or_default();
    match url.rsplit('/').next().and_then(|n| n.parse().ok()) {
        Some(number) => opened(Pr {
            number,
            url: url.to_owned(),
            draft: true,
            checks: Vec::new(),
            waiting: true,
            merged: false,
            head: checkout.head.clone(),
            repository,
        }),
        None => match find()? {
            Some(pr) => opened(pr),
            None => Err(failed("")),
        },
    }
}

// MARK: Checks

/// When each checkout was last pushed from here.
static PUSHED: Mutex<Option<HashMap<String, Instant>>> = Mutex::new(None);

/// Until when GitHub isn't asked, and how many pauses it asked for in a row.
static PAUSE: Mutex<Option<(Instant, u32)>> = Mutex::new(None);

/// A minute, then twice as long each time it says so again, half an hour at most.
fn pause_length(times: u32) -> Duration {
    Duration::from_secs((60u64 << times.min(5)).min(30 * 60))
}

fn pause() {
    let mut pause = PAUSE.lock().unwrap();
    let times = pause.map_or(0, |(_, times)| times + 1);
    *pause = Some((Instant::now() + pause_length(times), times));
}

/// GitHub is asked about a checkout at most this often, whoever looks.
const ASK_AGAIN: Duration = Duration::from_secs(30);
static ASKED: Mutex<Option<HashMap<String, Instant>>> = Mutex::new(None);

/// Whether GitHub may be asked about this checkout now, and notes that it is.
fn due(root: &str) -> bool {
    let mut asked = ASKED.lock().unwrap();
    let asked = asked.get_or_insert_with(HashMap::new);
    let wait = if cfg!(test) {
        Duration::ZERO
    } else {
        ASK_AGAIN
    };
    if asked.get(root).is_some_and(|at| at.elapsed() < wait) {
        return false;
    }
    asked.insert(root.to_owned(), Instant::now());
    true
}

/// How much a look at the steps asks.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Look {
    /// The checkout alone.
    Here,
    /// GitHub too, unless it was asked a moment ago.
    Online,
    /// GitHub in any case: the person asked.
    Fresh,
}

pub fn ask_again(folder: &str) {
    if let (Some(root), Some(asked)) = (root_of(folder), ASKED.lock().unwrap().as_mut()) {
        asked.remove(&root);
    }
}

fn limited() -> bool {
    PAUSE
        .lock()
        .unwrap()
        .is_some_and(|(until, _)| Instant::now() < until)
}

/// The branch's pull request with its checks.
fn follow(
    gh: Gh,
    checkout: &Checkout,
    address: &Address,
    branch: &str,
) -> Result<Option<Pr>, Problem> {
    let Some(mut pr) = find_pr(gh, &checkout.root, address, branch)? else {
        return Ok(None);
    };
    if pr.merged {
        if !contained(checkout, &pr) && github_contains(gh, checkout, &pr) {
            // As far as this checkout goes, it is all in there.
            pr.head = checkout.head.clone();
        }
    } else {
        let (head, checks) = read_checks(gh, &checkout.root, &pr)?;
        let pushed = PUSHED
            .lock()
            .unwrap()
            .as_ref()
            .and_then(|p| p.get(&checkout.root))
            .is_some_and(|at| at.elapsed() < CHECKS_COME);
        // Those of the commit before the one just pushed say nothing of it.
        let old = head != checkout.head && pushed && ancestor(&checkout.root, &head, "HEAD");
        pr.waiting = pushed && (old || checks.is_empty());
        pr.checks = if old { Vec::new() } else { checks };
        pr.head = head;
    }
    *PAUSE.lock().unwrap() = None;
    Ok(Some(pr))
}

fn read_checks(gh: Gh, root: &str, pr: &Pr) -> Result<(String, Vec<Check>), Problem> {
    let output = gh(
        &[
            "pr",
            "view",
            &pr.number.to_string(),
            "-R",
            &pr.repository,
            "--json",
            "headRefOid,statusCheckRollup",
        ],
        root,
    )
    .ok_or_else(|| failed(""))?;
    if !output.ok {
        return Err(network_problem(&output));
    }
    let value: Value = serde_json::from_slice(&output.out).unwrap_or_default();
    let head = value["headRefOid"].as_str().unwrap_or(&pr.head).to_owned();
    Ok((head, parse_checks(&value["statusCheckRollup"])))
}

/// The latest run of each check, in the order GitHub lists them. A check run
/// has a status and a conclusion; an older kind of status has one state.
fn parse_checks(list: &Value) -> Vec<Check> {
    let mut found: Vec<(String, String, Check)> = Vec::new();
    for item in list.as_array().into_iter().flatten() {
        let text = |key: &str| item[key].as_str().unwrap_or("");
        let run = !text("name").is_empty();
        let name = if run { text("name") } else { text("context") };
        if name.is_empty() {
            continue;
        }
        let state = if run {
            match (text("status"), text("conclusion")) {
                ("COMPLETED", "SUCCESS") => CheckState::Passed,
                ("COMPLETED", "NEUTRAL" | "SKIPPED") => CheckState::Skipped,
                ("COMPLETED", "CANCELLED" | "STALE") => CheckState::Cancelled,
                ("COMPLETED", _) => CheckState::Failed,
                _ => CheckState::Running,
            }
        } else {
            match text("state") {
                "SUCCESS" => CheckState::Passed,
                "FAILURE" | "ERROR" => CheckState::Failed,
                _ => CheckState::Running,
            }
        };
        let job = text("detailsUrl")
            .split_once("/job/")
            .filter(|(before, _)| before.contains("/actions/runs/"))
            .and_then(|(_, id)| id.split(['?', '#', '/']).next()?.parse().ok());
        let check = Check {
            name: name.to_owned(),
            state,
            log: job.is_some(),
            job,
        };
        let key = format!("{}\u{1}{name}", text("workflowName"));
        let started = text("startedAt").to_owned();
        match found.iter_mut().find(|(k, _, _)| *k == key) {
            Some(old) if old.1 <= started => *old = (key, started, check),
            Some(_) => {}
            None => found.push((key, started, check)),
        }
    }
    found.into_iter().map(|(_, _, check)| check).collect()
}

/// The end of a check's log, up to what went wrong in it.
pub fn log(folder: &str, name: &str, gh: Option<Gh>) -> Result<String, Problem> {
    let checkout = Checkout::read(folder).ok_or(Problem::Moved)?;
    let branch = checkout.branch.as_deref().ok_or(Problem::Moved)?;
    let pr = known_pr(&checkout.root, branch)
        .flatten()
        .ok_or(Problem::Moved)?;
    let job = pr
        .checks
        .iter()
        .find(|c| c.name == name && c.state == CheckState::Failed)
        .or_else(|| pr.checks.iter().find(|c| c.name == name))
        .and_then(|c| c.job)
        .ok_or(Problem::NoLog)?;
    let gh = gh.ok_or(Problem::NoLog)?;
    let (host, path) = pr.repository.split_once('/').ok_or(Problem::NoLog)?;
    // Not `gh run view`, which waits for the whole run to end.
    let page = format!("repos/{path}/actions/jobs/{job}/logs");
    let mut output =
        gh(&["api", "--hostname", host, &page], &checkout.root).ok_or(Problem::Network)?;
    // gh 2.97 and later keeps a log with colors in it back until it is told
    // to; an older one doesn't know the option. `log_end` takes them out.
    if !output.ok && output.error.contains(COLORS_TOO) {
        output = gh(
            &["api", "--hostname", host, &page, COLORS_TOO],
            &checkout.root,
        )
        .ok_or(Problem::Network)?;
    }
    if !output.ok {
        return Err(match network_problem(&output) {
            Problem::Failed { .. } => Problem::NoLog,
            problem => problem,
        });
    }
    let text = log_end(&String::from_utf8_lossy(&output.out));
    if text.is_empty() {
        Err(Problem::NoLog)
    } else {
        Ok(text)
    }
}

/// The last lines up to the last error: what comes after it only tidies up.
fn log_end(raw: &str) -> String {
    let text = plain(raw.trim_start_matches('\u{feff}'));
    let lines: Vec<&str> = text
        .lines()
        .map(|line| match line.split_once(' ') {
            Some((time, rest)) if time.ends_with('Z') && time.contains('T') => rest,
            _ => line.strip_suffix('Z').map_or(line, |_| ""),
        })
        .filter(|line| !line.trim().is_empty())
        .collect();
    let end = lines
        .iter()
        .rposition(|line| line.starts_with("##[error]"))
        .map_or(lines.len(), |at| at + 1);
    let kept: Vec<&str> = lines[end.saturating_sub(LOG_LINES)..end]
        .iter()
        .filter(|line| !line.starts_with("##[endgroup]"))
        .map(|line| {
            ["##[error]", "##[group]", "##[warning]", "##[command]"]
                .iter()
                .find_map(|mark| line.strip_prefix(mark))
                .unwrap_or(line)
        })
        .collect();
    let text = kept.join("\n");
    let over = text.chars().count().saturating_sub(LOG_CHARACTERS);
    text.chars().skip(over).collect()
}

// MARK: Clean up

/// Whether Claude Code or the island made this checkout. One inside another
/// of theirs is left alone: its path names the outer one, which would go.
fn is_made(folder: &str, root: &str) -> bool {
    worktree::is_made(folder)
        && worktree::worktree_folder(folder)
            .and_then(|made| root_of(&made))
            .is_some_and(|made| made == root)
}

fn ancestor(root: &str, older: &str, newer: &str) -> bool {
    git(&["merge-base", "--is-ancestor", older, newer], root).is_some_and(|o| o.ok)
}

/// Whether the pull request has the checkout's last commit in it. A squash
/// or a rebase leaves the branch's own commits out of the default branch,
/// so the pull request's own are what counts.
fn contained(checkout: &Checkout, pr: &Pr) -> bool {
    !pr.head.is_empty() && (pr.head == checkout.head || ancestor(&checkout.root, "HEAD", &pr.head))
}

/// The same asked of GitHub, for a pull request someone else added to.
fn github_contains(gh: Gh, checkout: &Checkout, pr: &Pr) -> bool {
    let Some((host, path)) = pr.repository.split_once('/') else {
        return false;
    };
    let compare = format!("repos/{path}/compare/{}...{}", checkout.head, pr.head);
    gh(
        &["api", "--hostname", host, &compare, "--jq", ".status"],
        &checkout.root,
    )
    .filter(|o| o.ok)
    .is_some_and(|o| {
        matches!(
            String::from_utf8_lossy(&o.out).trim(),
            "ahead" | "identical"
        )
    })
}

/// Removes the worktree of a merged pull request through `remove`, then its
/// local branch. GitHub is asked once more first, and changes nobody
/// committed stay unless `anyway` says to lose them.
pub fn clean_up(
    folder: &str,
    head: &str,
    anyway: bool,
    gh: Option<Gh>,
    remove: &dyn Fn(bool) -> worktree::Removal,
) -> Result<(), Problem> {
    let (checkout, _hold) = begin(folder, head)?;
    if !is_made(folder, &checkout.root) || checkout.on_default() {
        return Err(Problem::NotMerged);
    }
    let (Some(branch), Some(address), Some(gh)) =
        (checkout.branch.as_deref(), checkout.address(), gh)
    else {
        return Err(Problem::NotMerged);
    };
    let pr = follow(gh, &checkout, &address, branch)?;
    if !pr.is_some_and(|p| p.merged && contained(&checkout, &p)) {
        return Err(Problem::NotMerged);
    }
    let clean = git(
        &["status", "--porcelain", "--untracked-files=normal"],
        &checkout.root,
    )
    .is_some_and(|o| o.ok && o.out.is_empty());
    if !clean && !anyway {
        return Err(Problem::Unsaved);
    }
    let repository = worktree::repository_of(folder).to_owned();
    match remove(anyway) {
        worktree::Removal::Done => {}
        worktree::Removal::Unsaved => return Err(Problem::Unsaved),
        worktree::Removal::Failed { message } => return Err(failed(message)),
    }
    delete_branch(&repository, branch, head);
    if let Some(known) = KNOWN.lock().unwrap().as_mut() {
        known.remove(&(checkout.root.clone(), branch.to_owned()));
    }
    Ok(())
}

/// Deletes the local branch, only while it is still at the merged commit and
/// no other checkout is on it. One that stays does no harm.
fn delete_branch(repository: &str, branch: &str, head: &str) {
    let name = format!("refs/heads/{branch}");
    let used = said(git(&["worktree", "list", "--porcelain"], repository))
        .is_none_or(|list| list.lines().any(|l| l == format!("branch {name}")));
    if !used {
        let _ = git(&["update-ref", "-d", &name, head], repository);
    }
}

/// Branches whose merged worktree stays, and the file they are kept in.
struct Kept {
    file: Option<PathBuf>,
    list: Vec<String>,
}

static KEPT: Mutex<Kept> = Mutex::new(Kept {
    file: None,
    list: Vec::new(),
});
const KEPT_MOST: usize = 500;

pub fn load_kept(file: PathBuf) {
    let list = std::fs::read_to_string(&file)
        .ok()
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default();
    *KEPT.lock().unwrap() = Kept {
        file: Some(file),
        list,
    };
}

fn kept_name(checkout: &Checkout) -> String {
    format!(
        "{}\u{1}{}",
        checkout.root,
        checkout.branch.as_deref().unwrap_or("")
    )
}

fn is_kept(checkout: &Checkout) -> bool {
    KEPT.lock().unwrap().list.contains(&kept_name(checkout))
}

/// Keep: the merged branch's worktree stays and isn't asked about again.
pub fn keep(folder: &str, head: &str) -> Result<(), Problem> {
    let (checkout, _hold) = begin(folder, head)?;
    let name = kept_name(&checkout);
    let mut kept = KEPT.lock().unwrap();
    kept.list.retain(|k| *k != name);
    kept.list.push(name);
    let over = kept.list.len().saturating_sub(KEPT_MOST);
    kept.list.drain(..over);
    if let Some(file) = &kept.file {
        if let Some(folder) = file.parent() {
            let _ = std::fs::create_dir_all(folder);
        }
        let _ = std::fs::write(file, serde_json::to_string(&kept.list).unwrap_or_default());
    }
    Ok(())
}

// MARK: gh

/// The `gh` on this computer, with nothing to ask and no window.
pub fn gh_executable() -> Option<std::path::PathBuf> {
    crate::agent_usage::agent_executable("gh").or_else(|| {
        let base = std::env::var_os("ProgramFiles").filter(|_| cfg!(windows))?;
        Some(Path::new(&base).join(r"GitHub CLI\gh.exe")).filter(|p| p.is_file())
    })
}

pub fn run_gh(executable: &Path, arguments: &[&str], folder: &str) -> Option<Output> {
    let mut command = crate::programs::command(executable);
    command
        .args(arguments)
        .current_dir(folder)
        .env("GH_PROMPT_DISABLED", "1")
        .env("GH_NO_UPDATE_NOTIFIER", "1")
        .env("NO_COLOR", "1");
    worktree::output_of(command, NETWORK)
}

#[cfg(test)]
#[path = "finish_tests.rs"]
mod tests;
