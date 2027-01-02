// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Whether a new session can start in the folder picked, or needs a worktree
//! of its own because another agent already uses that checkout (#686). Nobody
//! picks this: whatever starts a new session asks here. The same rules as the
//! Mac's `SessionsApart`.

use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::SystemTime;

use serde::Serialize;

use super::background::BackgroundState;
use super::limit_resume::ResumeState;
use super::models::{Provider, Session, SessionPhase, Time};
use super::{finish, worktree};

/// What a folder is to a session about to start there, for New session.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FolderUse {
    pub repository: bool,
    /// The agent that uses its checkout: a new session gets a worktree.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub agent: Option<Provider>,
}

/// Where a new session starts.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Place {
    /// In the folder picked, held for it: `release` lets go again.
    Folder(u64),
    /// In a worktree of the repository at this root.
    Worktree(String),
}

/// A start under way in a checkout: its session is listed only seconds later,
/// and until then another start would find the folder free.
#[derive(Clone)]
struct Hold {
    id: u64,
    until: Time,
    agent: Provider,
    /// The sessions listed before it.
    before: HashSet<String>,
}

/// The starts under way in one checkout.
type Holds = Arc<Mutex<Vec<Hold>>>;

/// By the checkout's root, as `worktree::comparable` spells it. Each has a
/// lock of its own, as git may take its time in one of them.
static HELD: Mutex<Option<HashMap<String, Holds>>> = Mutex::new(None);
/// How long a start may take to be listed, in seconds.
const HOLD: Time = 120.0;
/// What background sessions changed: the row left once the process is gone
/// doesn't say.
static CHANGED: Mutex<Option<Changed>> = Mutex::new(None);

/// By session: how many keys its handoffs had, and the keys.
type Changed = HashMap<String, (usize, HashSet<u64>)>;

fn locked<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(|e| e.into_inner())
}

fn holds(root: &str) -> Holds {
    let mut held = locked(&HELD);
    let held = held.get_or_insert_with(HashMap::new);
    held.entry(worktree::comparable(root)).or_default().clone()
}

fn now() -> Time {
    SystemTime::UNIX_EPOCH
        .elapsed()
        .unwrap_or_default()
        .as_secs_f64()
}

/// What a session means to the checkout it is in: only this is kept of it,
/// as a session carries its whole chat.
pub struct Seat {
    id: String,
    agent: Provider,
    cwd: String,
    at_work: bool,
    /// Since when it is open without a prompt.
    unused: Option<Time>,
    /// A background session listed before its process is there.
    coming: bool,
    changed: HashSet<u64>,
}

/// The sessions of this computer; one on another, or in a container, has a
/// checkout of its own. One in WSL on a Windows drive shares this one (#657).
pub fn seats(sessions: &[Session]) -> Vec<Seat> {
    let seat = |s: &Session| Seat {
        id: s.id.clone(),
        agent: s.provider,
        cwd: s.windows_folder.clone().unwrap_or_else(|| s.cwd.clone()),
        at_work: at_work(s),
        unused: unused(s),
        coming: coming(s),
        changed: changed(s),
    };
    let here = sessions
        .iter()
        .filter(|s| s.remote.is_none() || s.windows_folder.is_some());
    here.map(seat).collect()
}

/// In the middle of something: a turn, a wait for the person, work it left
/// running, or a limit it goes on after by itself.
fn at_work(session: &Session) -> bool {
    session.ended.is_none()
        && (session.phase.is_active()
            || session.phase.is_waiting()
            || (session.phase == SessionPhase::Limited
                && session.auto_continue.as_ref().is_some_and(|c| {
                    c.on && matches!(c.state, ResumeState::Scheduled | ResumeState::Sending)
                })))
}

/// Opened and never given a prompt. One whose process is gone reads the same
/// and waits for nothing.
fn unused(session: &Session) -> Option<Time> {
    let gone = session.ended.is_some() || session.background.as_ref().is_some_and(|b| b.ended);
    (!gone && session.phase == SessionPhase::Idle && session.turn_started.is_none())
        .then_some(session.phase_since)
}

/// Claude Code lists a background session at work a moment before its process
/// runs, and one that is done as anything else.
fn coming(session: &Session) -> bool {
    let job = session.background.as_ref();
    job.is_some_and(|b| b.ended && b.state == Some(BackgroundState::Working))
}

/// The files it changed, by the keys of their paths (#618).
fn changed(session: &Session) -> HashSet<u64> {
    let keys: HashSet<u64> = handoffs(session).flatten().copied().collect();
    if keys.is_empty() && session.background.is_some() {
        let kept = locked(&CHANGED);
        let kept = kept.as_ref().and_then(|c| c.get(&session.id));
        return kept.map(|(_, keys)| keys.clone()).unwrap_or_default();
    }
    keys
}

fn handoffs(session: &Session) -> impl Iterator<Item = &Vec<u64>> {
    let all = session.session_handoff.iter().chain(&session.handoff);
    all.map(|h| &h.changed_keys)
}

/// Keeps what a background session changed for when its process is gone.
pub fn remember(session: &Session) {
    let count: usize = handoffs(session).map(Vec::len).sum();
    if count == 0 {
        return;
    }
    let mut kept = locked(&CHANGED);
    let kept = kept.get_or_insert_with(HashMap::new);
    if kept.get(&session.id).is_none_or(|(n, _)| *n != count) {
        let keys = handoffs(session).flatten().copied().collect();
        kept.insert(session.id.clone(), (count, keys));
    }
}

/// Which of `seats` uses the checkout at `root`: one at work there, one that
/// is done and left files it changed uncommitted, or one whose work Openbar
/// committed on a branch of its own that is still checked out. An open
/// session with nothing of its own there is in nobody's way, and neither are
/// changes the person made.
fn user_of(root: &str, seats: &[Seat], held: &[Hold]) -> Option<Provider> {
    let here = seated(root, seats);
    if let Some(seat) = here.iter().find(|s| s.at_work) {
        return Some(seat.agent);
    }
    if let Some(agent) = held.iter().find_map(|hold| starting(hold, &here)) {
        return Some(agent);
    }
    let left = here.iter().filter(|s| !s.changed.is_empty());
    let left: Vec<_> = left.map(|s| (s.cwd.as_str(), &s.changed)).collect();
    if let Some(at) = finish::left_uncommitted(root, &left) {
        let seat = here.iter().filter(|s| !s.changed.is_empty()).nth(at);
        return seat.map(|s| s.agent);
    }
    worktree::branch_agent(root)
}

/// The seats in the checkout at `root`, or anywhere below it.
fn seated<'a>(root: &str, seats: &'a [Seat]) -> Vec<&'a Seat> {
    let root = worktree::comparable(root);
    let mut roots: HashMap<&str, bool> = HashMap::new();
    let here = seats.iter().filter(|s| {
        *roots.entry(s.cwd.as_str()).or_insert_with(|| {
            finish::root_of(&s.cwd).is_some_and(|r| worktree::comparable(&r) == root)
        })
    });
    here.collect()
}

/// Whose start `hold` still stands for: nobody's once its session has had a
/// prompt, or never came.
fn starting(hold: &Hold, here: &[&Seat]) -> Option<Provider> {
    let since = here
        .iter()
        .filter(|s| !s.coming && !hold.before.contains(&s.id));
    let since: Vec<_> = since.collect();
    if since.is_empty() {
        return (hold.until > now()).then_some(hold.agent);
    }
    // Listed by now, and its first prompt is still to come. One opened later
    // is none of this start's.
    let mut waiting = since
        .iter()
        .filter(|s| s.unused.is_some_and(|t| t <= hold.until));
    waiting.next().map(|s| s.agent)
}

/// The checkout a worktree can be made from: none outside a repository, nor
/// in one without a commit yet.
fn checkout(folder: &str) -> Option<String> {
    let root = finish::root_of(folder)?;
    worktree::head(&root).map(|_| root)
}

/// Who a session started in `folder` now would share it with, when it can be
/// kept apart there.
pub fn folder_use(folder: &str, seats: &[Seat]) -> FolderUse {
    let Some(root) = checkout(folder) else {
        return FolderUse {
            repository: finish::root_of(folder).is_some(),
            agent: None,
        };
    };
    let held = locked(&holds(&root)).clone();
    FolderUse {
        repository: true,
        agent: user_of(&root, seats, &held),
    }
}

/// Picks where a session of `agent` starts, and holds the folder for it when
/// that is where. One start at a time in a checkout, so two at once don't
/// both find it free. `share` starts in the folder whoever is there.
pub fn place(folder: &str, agent: Provider, share: bool, seats: impl Fn() -> Vec<Seat>) -> Place {
    static NEXT: AtomicU64 = AtomicU64::new(1);
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    let Some(root) = checkout(folder) else {
        return Place::Folder(id);
    };
    let holds = holds(&root);
    let mut held = locked(&holds);
    // Read under the lock: a start just before this one may be listed by now.
    let seats = seats();
    if !share && user_of(&root, &seats, &held).is_some() {
        return Place::Worktree(root);
    }
    let here = seated(&root, &seats);
    held.retain(|hold| starting(hold, &here).is_some());
    held.push(Hold {
        id,
        until: now() + HOLD,
        agent,
        before: seats.iter().map(|s| s.id.clone()).collect(),
    });
    Place::Folder(id)
}

/// Lets the folder go again after a start that failed.
pub fn release(id: u64) {
    let all: Vec<Holds> = locked(&HELD)
        .iter()
        .flat_map(|h| h.values().cloned())
        .collect();
    for holds in all {
        locked(&holds).retain(|hold| hold.id != id);
    }
}

#[cfg(test)]
#[path = "apart_tests.rs"]
mod tests;
