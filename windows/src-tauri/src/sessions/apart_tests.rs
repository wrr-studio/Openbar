// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

use super::super::models::tests::session;
use super::*;
use std::path::{Path, PathBuf};
use std::time::Duration;

const LOOK: Duration = Duration::from_secs(30);

/// A repository with one commit, which goes with the test.
struct Repo(PathBuf);

impl Repo {
    fn new(name: &str) -> Option<Self> {
        let repo = Self::empty(name)?;
        repo.write("app.txt", "one");
        repo.commit();
        Some(repo)
    }

    fn empty(name: &str) -> Option<Self> {
        worktree::git_executable()?;
        let dir = std::env::temp_dir().join(format!("openbar-apart-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("web")).unwrap();
        let repo = Self(dir);
        repo.git(&["init", "-q", "-b", "main"]);
        Some(repo)
    }

    fn path(&self) -> String {
        self.0.to_string_lossy().into_owned()
    }

    fn write(&self, file: &str, text: &str) {
        std::fs::write(self.0.join(file), text).unwrap();
    }

    fn git(&self, arguments: &[&str]) {
        let mut all = vec!["-c", "user.name=t", "-c", "user.email=t@t"];
        all.extend(arguments);
        let output = worktree::git(&all, &self.path(), LOOK).unwrap();
        assert!(output.ok, "git {arguments:?}: {}", output.error);
    }

    fn commit(&self) {
        self.git(&["add", "."]);
        self.git(&["commit", "-qm", "work"]);
    }
}

impl Drop for Repo {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn open(id: &str, phase: SessionPhase, cwd: &str) -> Session {
    let mut s = session(id, phase, 1.0, "shop");
    s.cwd = cwd.to_owned();
    s
}

fn uses(repo: &Repo, sessions: &[Session]) -> bool {
    folder_use(&repo.path(), &seats(sessions)).agent.is_some()
}

fn start(repo: &Repo, sessions: &[Session], share: bool) -> Place {
    place(&repo.path(), Provider::Codex, share, || seats(sessions))
}

/// The hold on the folder the start got, None for one in a worktree.
fn held(place: Place) -> Option<u64> {
    match place {
        Place::Folder(id) => Some(id),
        Place::Worktree(_) => None,
    }
}

/// As if every start in the checkout was longer ago than a start may take.
fn expire(repo: &Repo) {
    let holds = holds(&finish::root_of(&repo.path()).unwrap());
    for hold in locked(&holds).iter_mut() {
        hold.until = 0.0;
    }
}

fn handoff(file: &str) -> super::super::handoff::Handoff {
    super::super::handoff::Handoff {
        changed: Vec::new(),
        changed_count: 1,
        added: 1,
        removed: 0,
        checks: Vec::new(),
        open: Vec::new(),
        open_count: 0,
        reply_read: false,
        diffs: None,
        changed_keys: vec![super::super::handoff::fnv1a(file.as_bytes())],
    }
}

fn background(ended: bool) -> super::super::background::BackgroundDetails {
    let job = super::super::background::Job {
        id: "j".into(),
        session_id: "a".into(),
        cwd: String::new(),
        name: "fix".into(),
        state: None,
        pid: None,
        started: Some(1.0),
        config_home: None,
    };
    let row = super::super::background::ended_session(&job, 2.0, None);
    let mut details = row.background.unwrap();
    details.ended = ended;
    details
}

#[test]
fn only_an_agent_at_work_there_takes_a_folder() {
    let Some(repo) = Repo::new("work") else {
        return;
    };
    let cwd = repo.path();
    assert!(!uses(&repo, &[]), "nobody there");
    for phase in [
        SessionPhase::Generating,
        SessionPhase::RunningTool,
        SessionPhase::WaitingPermission,
        SessionPhase::WaitingInput,
        SessionPhase::Background,
    ] {
        assert!(uses(&repo, &[open("a", phase, &cwd)]), "{phase:?}");
    }
    for phase in [
        SessionPhase::Idle,
        SessionPhase::Finished,
        SessionPhase::Limited,
    ] {
        assert!(!uses(&repo, &[open("a", phase, &cwd)]), "{phase:?}");
    }
    // Deeper in the same checkout is the same checkout.
    let deeper = repo.0.join("web").to_string_lossy().into_owned();
    let busy = open("a", SessionPhase::Generating, &deeper);
    assert_eq!(
        folder_use(&cwd, &seats(std::slice::from_ref(&busy))),
        FolderUse {
            repository: true,
            agent: Some(Provider::Claude)
        }
    );
    let mut away = busy.clone();
    away.remote = Some("server".into());
    assert!(!uses(&repo, &[away]), "on another computer");
    let mut gone = busy;
    gone.ended = Some(2.0);
    assert!(!uses(&repo, &[gone]), "its agent has exited");
}

#[test]
fn a_session_in_its_own_worktree_is_in_nobodys_way() {
    let Some(repo) = Repo::new("own") else {
        return;
    };
    let own = worktree::create(&repo.path(), "fix").unwrap();
    let busy = open("a", SessionPhase::Generating, &own);
    assert!(!uses(&repo, std::slice::from_ref(&busy)));
    assert!(
        folder_use(&own, &seats(&[busy])).agent.is_some(),
        "but has its own"
    );
}

#[test]
fn finished_work_counts_until_it_is_committed() {
    let Some(repo) = Repo::new("changes") else {
        return;
    };
    let mut done = open("a", SessionPhase::Finished, &repo.path());
    done.session_handoff = Some(handoff("app.txt"));
    let done = [done];
    repo.write("notes.txt", "the person's own");
    assert!(!uses(&repo, &done), "not a file it changed");
    repo.write("app.txt", "two");
    assert!(uses(&repo, &done));
    repo.commit();
    assert!(!uses(&repo, &done));
}

#[test]
fn a_folder_that_cannot_be_kept_apart_is_shared() {
    let plain = std::env::temp_dir().join(format!("openbar-apart-plain-{}", std::process::id()));
    std::fs::create_dir_all(&plain).unwrap();
    let cwd = plain.to_string_lossy().into_owned();
    let busy = [open("a", SessionPhase::Generating, &cwd)];
    assert_eq!(folder_use(&cwd, &seats(&busy)), FolderUse::default());
    let placed = place(&cwd, Provider::Claude, false, || seats(&busy));
    assert!(held(placed).is_some());
    let _ = std::fs::remove_dir_all(&plain);
    let Some(repo) = Repo::empty("no-commit") else {
        return;
    };
    let busy = [open("a", SessionPhase::Generating, &repo.path())];
    assert!(held(start(&repo, &busy, false)).is_some(), "no commit yet");
}

#[test]
fn two_starts_at_once_do_not_share_a_folder() {
    let Some(repo) = Repo::new("twice") else {
        return;
    };
    assert!(held(start(&repo, &[], false)).is_some());
    assert!(held(start(&repo, &[], false)).is_none());

    // Listed: it still has the folder until its first prompt.
    let mut first = open("new", SessionPhase::Idle, &repo.path());
    first.turn_started = None;
    assert!(uses(&repo, std::slice::from_ref(&first)));
    // Its turn is over and left nothing behind.
    first.turn_started = Some(3.0);
    assert!(!uses(&repo, std::slice::from_ref(&first)));
}

#[test]
fn a_start_that_fails_lets_go_of_its_own_hold_only() {
    let Some(repo) = Repo::new("fails") else {
        return;
    };
    let first = held(start(&repo, &[], false)).unwrap();
    let second = held(start(&repo, &[], true)).expect("asked to share");
    release(second);
    assert!(uses(&repo, &[]), "the first one is still on its way");
    release(first);
    assert!(!uses(&repo, &[]));
}

#[test]
fn an_old_start_says_nothing_about_a_session_opened_later() {
    let Some(repo) = Repo::new("later") else {
        return;
    };
    assert!(held(start(&repo, &[], false)).is_some());
    let mut later = open("later", SessionPhase::Idle, &repo.path());
    later.turn_started = None;
    assert!(uses(&repo, std::slice::from_ref(&later)));
    expire(&repo);
    assert!(!uses(&repo, &[]), "it never came");
    assert!(!uses(&repo, &[later]), "one the person opened");
}

#[test]
fn a_background_session_whose_process_is_gone_frees_the_folder() {
    let Some(repo) = Repo::new("gone") else {
        return;
    };
    assert!(held(start(&repo, &[], false)).is_some());
    let mut row = open("a", SessionPhase::Idle, &repo.path());
    row.turn_started = None;
    row.background = Some(background(false));
    assert!(uses(&repo, std::slice::from_ref(&row)));
    row.background = Some(background(true));
    assert!(!uses(&repo, std::slice::from_ref(&row)));
    // Listed at work before its process runs: still on its way.
    row.background.as_mut().unwrap().state = Some(super::BackgroundState::Working);
    assert!(uses(&repo, std::slice::from_ref(&row)));
    expire(&repo);
    assert!(!uses(&repo, std::slice::from_ref(&row)), "it never came");

    // What it left uncommitted still counts, though its row no longer says.
    let mut live = row.clone();
    live.id = "gone-with-changes".into();
    row.id.clone_from(&live.id);
    live.session_handoff = Some(handoff("app.txt"));
    remember(&live);
    repo.write("app.txt", "two");
    assert!(uses(&repo, std::slice::from_ref(&row)));
    repo.commit();
    assert!(!uses(&repo, &[row]));
}

#[test]
fn a_limit_counts_only_while_the_session_goes_on_by_itself() {
    use super::super::limit_resume::AutoContinue;
    let Some(repo) = Repo::new("limit") else {
        return;
    };
    let mut limited = open("a", SessionPhase::Limited, &repo.path());
    let mut check = |state, on| {
        limited.auto_continue = Some(AutoContinue {
            state,
            on,
            resets_at: 9.0,
            due_at: 10.0,
            sent_at: None,
            late: false,
            reason: None,
        });
        uses(&repo, std::slice::from_ref(&limited))
    };
    assert!(check(ResumeState::Scheduled, true));
    assert!(!check(ResumeState::Scheduled, false));
    assert!(!check(ResumeState::GaveUp, true));
}

#[test]
fn a_branch_made_for_one_sessions_work_is_not_the_next_ones() {
    let Some(repo) = Repo::new("branch") else {
        return;
    };
    let cwd = repo.path();
    let main = worktree::head(&cwd).unwrap();
    repo.git(&["switch", "-q", "-c", "own-idea"]);
    assert!(!uses(&repo, &[]), "a branch the person made");
    repo.git(&["switch", "-q", "-c", "fix-login"]);
    worktree::note_branch(&cwd, "other", Provider::Codex);
    assert!(!uses(&repo, &[]), "not the one checked out");
    worktree::note_branch(&cwd, "fix-login", Provider::Codex);
    repo.write("app.txt", "two");
    repo.commit();
    let there = folder_use(&cwd, &[]);
    assert_eq!(there.agent, Some(Provider::Codex));
    // The next session's worktree has none of that work.
    let made = worktree::create(&cwd, "next").unwrap();
    assert_eq!(worktree::head(&made).unwrap(), main);
    repo.git(&["switch", "-q", "main"]);
    assert!(!uses(&repo, &[]), "back on the default branch");
}

#[test]
fn a_linked_checkouts_worktrees_are_in_the_main_one() {
    let Some(repo) = Repo::new("linked") else {
        return;
    };
    let side = format!("{}-side", repo.path());
    repo.git(&["worktree", "add", "-q", "-b", "side", &side]);
    std::fs::write(Path::new(&side).join("app.txt"), "side").unwrap();
    let git = |arguments: &[&str]| worktree::git(arguments, &side, LOOK).unwrap();
    let identity = ["-c", "user.name=t", "-c", "user.email=t@t"];
    git(&[&identity[..], &["commit", "-qam", "side"]].concat());
    let main = finish::root_of(&repo.path()).unwrap();
    let there = |folder: &str| worktree::comparable(&format!("{main}/{folder}"));
    let claudes = worktree::create_for_claude(&side, "fix").unwrap();
    let own = worktree::create(&side, "fix").unwrap();
    let head = worktree::head(&side);
    let _ = std::fs::remove_dir_all(&side);
    assert_eq!(
        worktree::comparable(&claudes),
        there(".claude/worktrees/fix")
    );
    assert_eq!(worktree::comparable(&own), there(".openbar/worktrees/fix"));
    assert_eq!(worktree::head(&claudes), head, "from the checkout picked");
    assert_eq!(worktree::head(&own), head);
    let nested = format!("{own}/deeper/.openbar/worktrees/x");
    std::fs::create_dir_all(&nested).unwrap();
    assert!(!worktree::take_back(&nested, ""), "not the one around it");
    assert!(Path::new(&own).is_dir());
}
