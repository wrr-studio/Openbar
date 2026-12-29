// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Finishing a session's work, on real temporary repositories with a real
//! remote beside them and a stand-in `gh` (#618).

use super::*;
use std::cell::RefCell;

struct Repo {
    base: std::path::PathBuf,
    root: String,
}

impl Drop for Repo {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.base);
    }
}

impl Repo {
    /// A clone on `feat/x` with one commit on the remote's `main`.
    fn new(name: &str) -> Self {
        let base =
            std::env::temp_dir().join(format!("openbar-finish-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&base);
        std::fs::create_dir_all(base.join("repo")).unwrap();
        std::fs::create_dir_all(base.join("remote.git")).unwrap();
        let folder = base.join("repo").to_string_lossy().into_owned();
        let bare = base.join("remote.git").to_string_lossy().into_owned();
        assert!(
            git(&["init", "-q", "--bare", "-b", "main"], &bare)
                .unwrap()
                .ok
        );
        assert!(git(&["init", "-q", "-b", "main"], &folder).unwrap().ok);
        let repo = Repo {
            root: root_of(&folder).unwrap(),
            base,
        };
        for (key, value) in [
            ("user.name", "Sample"),
            ("user.email", "sample@example.com"),
            ("commit.gpgsign", "false"),
            ("core.autocrlf", "false"),
            ("core.hooksPath", ".git/hooks"),
        ] {
            repo.git(&["config", key, value]);
        }
        repo.write("a.txt", "one\n");
        repo.write("b.txt", "one\n");
        repo.git(&["add", "."]);
        repo.git(&["commit", "-qm", "First"]);
        repo.git(&["remote", "add", "origin", &bare.replace('\\', "/")]);
        repo.git(&["push", "-q", "origin", "main"]);
        repo.git(&["fetch", "-q"]);
        repo.git(&["switch", "-q", "-c", "feat/x"]);
        repo
    }

    fn git(&self, arguments: &[&str]) -> String {
        let output = git(arguments, &self.root).unwrap();
        assert!(output.ok, "{arguments:?}: {}", output.error);
        String::from_utf8_lossy(&output.out).trim().to_owned()
    }

    fn write(&self, path: &str, text: &str) {
        let file = Path::new(&self.root).join(path);
        std::fs::create_dir_all(file.parent().unwrap()).unwrap();
        std::fs::write(file, text).unwrap();
    }

    fn hook(&self, name: &str, script: &str) {
        self.write(
            &format!(".git/hooks/{name}"),
            &format!("#!/bin/sh\n{script}\n"),
        );
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let file = Path::new(&self.root).join(format!(".git/hooks/{name}"));
            std::fs::set_permissions(file, std::fs::Permissions::from_mode(0o755)).unwrap();
        }
    }

    fn head(&self) -> String {
        self.git(&["rev-parse", "HEAD"])
    }

    fn keys(&self, paths: &[&str]) -> HashSet<u64> {
        paths
            .iter()
            .map(|p| fnv1a(format!("{}/{p}", self.root).as_bytes()))
            .collect()
    }

    fn status(&self, touched: &[&str]) -> Option<Status> {
        status(&self.root, &self.keys(touched), "Dark mode", true, None)
    }

    fn commit(&self, files: &[&str], message: &str) -> Result<String, Problem> {
        let files: Vec<String> = files.iter().map(|f| (*f).to_owned()).collect();
        commit(&self.root, &self.head(), &files, message, None)
    }

    /// The branch as the remote has it.
    fn pushed(&self, branch: &str) -> Option<String> {
        let line = self.git(&["ls-remote", "origin", &format!("refs/heads/{branch}")]);
        line.split_whitespace().next().map(str::to_owned)
    }

    /// Reads as a GitHub repository, while git still talks to the folder.
    fn on_github(&self) {
        let bare = self.git(&["remote", "get-url", "origin"]);
        self.git(&["remote", "set-url", "origin", &bare]);
        self.git(&[
            "remote",
            "set-url",
            "--push",
            "origin",
            "https://github.com/sample/app.git",
        ]);
    }
}

fn ok(text: &str) -> Option<Output> {
    Some(Output {
        ok: true,
        out: text.as_bytes().to_vec(),
        error: String::new(),
    })
}

fn no(error: &str) -> Option<Output> {
    Some(Output {
        ok: false,
        out: Vec::new(),
        error: error.to_owned(),
    })
}

fn listed(number: u64, state: &str, head: &str, owner: &str) -> String {
    format!(
        r#"[{{"number":{number},"url":"https://github.com/sample/app/pull/{number}","state":"{state}","isDraft":true,"headRefOid":"{head}","headRepositoryOwner":{{"login":"{owner}"}}}}]"#
    )
}

#[test]
fn each_step_follows_from_the_repository() {
    let repo = Repo::new("steps");
    assert_eq!(repo.status(&[]), None, "nothing left to do");
    repo.write("a.txt", "two\n");
    repo.write("b.txt", "two\n");
    let ready = repo.status(&["a.txt"]).unwrap();
    assert_eq!(ready.step, Step::Commit);
    assert_eq!(ready.branch.as_deref(), Some("feat/x"));
    assert!(!ready.needs_branch && !ready.merging && !ready.worktree);
    let picked: Vec<(&str, bool)> = ready
        .files
        .iter()
        .map(|f| (f.path.as_str(), f.touched))
        .collect();
    assert_eq!(picked, [("a.txt", true), ("b.txt", false)]);
    let made = repo.commit(&["a.txt"], "Change a").unwrap();
    // The file nobody picked doesn't hold up what is ready.
    let next = repo.status(&["a.txt"]).unwrap();
    assert_eq!(
        (next.step, next.ahead, next.file_count),
        (Step::OpenPr, 1, 1)
    );
    assert_eq!(next.head, made);
    assert_eq!(status("/not/here", &HashSet::new(), "", true, None), None);
    assert_eq!(
        status(
            &repo.base.to_string_lossy(),
            &HashSet::new(),
            "",
            true,
            None
        ),
        None,
        "not a repository"
    );
}

#[test]
fn a_commit_takes_only_what_was_picked() {
    let repo = Repo::new("commit");
    repo.write("a.txt", "two\n");
    repo.write("b.txt", "two\n");
    repo.write("new [1].txt", "new\n");
    repo.write("staged.txt", "staged\n");
    repo.git(&["add", "staged.txt"]);
    let made = repo
        .commit(&["a.txt", "new [1].txt"], "  Change a\n\nWith a body  ")
        .unwrap();
    assert_eq!(made, repo.head());
    assert_eq!(
        repo.git(&["show", "--name-only", "--format=", "HEAD"]),
        "a.txt\nnew [1].txt"
    );
    assert_eq!(
        repo.git(&["log", "-1", "--format=%B|%an"]).trim(),
        "Change a\n\nWith a body\n|Sample"
    );
    let left = repo.git(&["status", "--porcelain"]);
    assert!(
        left.contains("M b.txt") && left.contains("A  staged.txt"),
        "{left}"
    );

    // A move and a delete go whole.
    repo.git(&["mv", "a.txt", "moved.txt"]);
    std::fs::remove_file(Path::new(&repo.root).join("b.txt")).unwrap();
    repo.commit(&["moved.txt", "b.txt"], "Move").unwrap();
    assert_eq!(
        repo.git(&["ls-files"]),
        "moved.txt\nnew [1].txt\nstaged.txt"
    );
}

#[test]
fn a_commit_that_cannot_be_made_says_why() {
    let repo = Repo::new("refused");
    repo.write("a.txt", "two\n");
    assert_eq!(repo.commit(&["a.txt"], " \n "), Err(Problem::EmptyMessage));
    assert_eq!(repo.commit(&[], "x"), Err(Problem::NothingPicked));
    assert_eq!(repo.commit(&["b.txt"], "x"), Err(Problem::NothingPicked));
    assert_eq!(
        commit(&repo.root, "0000", &["a.txt".into()], "x", None),
        Err(Problem::Moved)
    );
    // Hidden and secret-looking new files are counted, and can't be asked for.
    repo.write(".env", "KEY=1\n");
    repo.write("id_rsa", "key\n");
    let ready = repo.status(&[]).unwrap();
    assert_eq!((ready.file_count, ready.left_out), (1, 2));
    assert_eq!(repo.commit(&[".env"], "x"), Err(Problem::NothingPicked));

    // A hook's no: its words, and a new file is new again.
    repo.write("new.txt", "new\n");
    repo.hook(
        "pre-commit",
        "echo 'checking'; echo 'lint: 2 errors' >&2; exit 1",
    );
    let head = repo.head();
    match repo.commit(&["a.txt", "new.txt"], "x") {
        Err(Problem::Hook { message, output }) => {
            assert_eq!(message, "lint: 2 errors");
            assert!(output.contains("checking"));
        }
        other => panic!("{other:?}"),
    }
    assert_eq!(repo.head(), head);
    assert!(repo.git(&["status", "--porcelain"]).contains("?? new.txt"));
}

#[test]
fn the_default_branch_and_a_detached_head_ask_for_a_branch() {
    let repo = Repo::new("branch");
    repo.git(&["switch", "-q", "main"]);
    repo.write("a.txt", "two\n");
    let ready = repo.status(&["a.txt"]).unwrap();
    assert!(ready.needs_branch);
    assert_eq!(ready.branch_idea.as_deref(), Some("dark-mode"));
    let files = vec!["a.txt".to_owned()];
    let head = repo.head();
    let on = |name: Option<&str>| commit(&repo.root, &head, &files, "x", name);
    assert_eq!(on(None), Err(Problem::NeedsBranch));
    assert_eq!(on(Some("main")), Err(Problem::BadBranch));
    assert_eq!(on(Some("a b")), Err(Problem::BadBranch));
    assert_eq!(on(Some("--force")), Err(Problem::BadBranch));
    assert_eq!(on(Some("feat/x")), Err(Problem::BranchTaken));
    on(Some("dark-mode")).unwrap();
    assert_eq!(repo.git(&["branch", "--show-current"]), "dark-mode");
    assert_eq!(repo.git(&["rev-parse", "main"]), head, "main stays put");

    repo.git(&["checkout", "-q", "--detach"]);
    repo.write("a.txt", "three\n");
    let detached = repo.status(&["a.txt"]).unwrap();
    assert!(detached.needs_branch && detached.branch.is_none());
    assert_eq!(detached.branch_idea.as_deref(), Some("dark-mode-2"));
}

#[test]
fn a_merge_under_way_is_left_alone() {
    let repo = Repo::new("merge");
    repo.write("a.txt", "ours\n");
    repo.commit(&["a.txt"], "Ours").unwrap();
    repo.git(&["switch", "-q", "-c", "other", "main"]);
    repo.write("a.txt", "theirs\n");
    repo.commit(&["a.txt"], "Theirs").unwrap();
    assert!(!git(&["merge", "feat/x"], &repo.root).unwrap().ok);
    assert!(repo.status(&["a.txt"]).unwrap().merging);
    assert_eq!(repo.commit(&["a.txt"], "x"), Err(Problem::Merging));
}

#[test]
fn touched_files_are_found_however_the_agent_names_them() {
    let repo = Repo::new("names");
    repo.write("web/app.ts", "x\n");
    let folder = format!("{}/web", repo.root);
    let touched = |name: String| {
        let keys = HashSet::from([fnv1a(name.as_bytes())]);
        status(&folder, &keys, "", true, None).unwrap().files[0].touched
    };
    assert!(touched(format!("{}/web/app.ts", repo.root)));
    assert!(touched("app.ts".into()));
    assert!(touched("web/app.ts".into()));
    assert!(!touched("other/app.ts".into()));
    if cfg!(windows) {
        assert!(touched(format!(
            "{}\\web\\app.ts",
            repo.root.replace('/', "\\")
        )));
    }
}

#[test]
fn see_changes_reads_the_whole_checkout() {
    let repo = Repo::new("changes");
    repo.write("a.txt", "two\n");
    repo.write("new.txt", "new\n");
    repo.write("empty.txt", "");
    repo.write(".env", "KEY=1\n");
    let diffs = changes(&repo.root).unwrap();
    let mut read: Vec<_> = diffs
        .iter()
        .map(|d| (d.path.as_str(), d.change, d.added, d.removed))
        .collect();
    read.sort_by_key(|d| d.0);
    assert_eq!(
        read,
        [
            ("a.txt", Change::Update, 1, 1),
            ("empty.txt", Change::Add, 0, 0),
            ("new.txt", Change::Add, 1, 0),
        ]
    );
    assert!(repo.git(&["status", "--porcelain"]).contains("?? new.txt"));
}

#[test]
fn a_push_goes_to_the_branch_and_nowhere_else() {
    let repo = Repo::new("push");
    repo.write("a.txt", "two\n");
    let head = repo.commit(&["a.txt"], "Change a").unwrap();
    let main = repo.pushed("main");
    let settings = repo.git(&["config", "--local", "--list"]);
    // Not on a host with a page of its own: pushed, and that is said.
    assert_eq!(
        open_pr(&repo.root, &head, None, None),
        Ok(Opened::Pushed { url: None })
    );
    assert_eq!(repo.pushed("feat/x"), Some(head.clone()));
    assert_eq!(repo.pushed("main"), main);
    assert_eq!(repo.git(&["config", "--local", "--list"]), settings);
    assert_eq!(open_pr(&repo.root, "0000", None, None), Err(Problem::Moved));

    // The remote's branch has other commits: refused, and not overwritten.
    repo.git(&["commit", "-q", "--amend", "-m", "Again"]);
    assert_eq!(
        open_pr(&repo.root, &repo.head(), None, None),
        Err(Problem::Rejected)
    );
    assert_eq!(repo.pushed("feat/x"), Some(head));
}

#[test]
fn the_default_branch_is_never_pushed() {
    let repo = Repo::new("default");
    // The remote calls another branch its default than the last fetch said.
    let bare = repo.git(&["remote", "get-url", "origin"]);
    repo.write("a.txt", "two\n");
    let head = repo.commit(&["a.txt"], "Change a").unwrap();
    open_pr(&repo.root, &head, None, None).unwrap();
    git(&["symbolic-ref", "HEAD", "refs/heads/feat/x"], &bare).unwrap();
    repo.write("a.txt", "three\n");
    let next = repo.commit(&["a.txt"], "More").unwrap();
    assert_eq!(
        open_pr(&repo.root, &next, None, None),
        Err(Problem::DefaultBranch)
    );
    assert_eq!(repo.pushed("feat/x"), Some(head));

    repo.git(&["switch", "-q", "main"]);
    repo.write("b.txt", "two\n");
    repo.git(&["commit", "-qam", "On main"]);
    assert_eq!(
        open_pr(&repo.root, &repo.head(), None, None),
        Err(Problem::NeedsBranch)
    );
    let arguments = push_arguments("origin", "refs/heads/x:refs/heads/x");
    assert!(!arguments.iter().any(|a| a.starts_with('+')
        || a.contains("force")
        || a.contains("no-verify")
        || a.contains("upstream")));
}

#[test]
fn a_push_that_fails_says_why() {
    let repo = Repo::new("push-fails");
    repo.write("a.txt", "two\n");
    let head = repo.commit(&["a.txt"], "Change a").unwrap();
    repo.hook("pre-push", "echo 'tests: 1 failed' >&2; exit 1");
    match open_pr(&repo.root, &head, None, None) {
        Err(Problem::Hook { message, .. }) => assert_eq!(message, "tests: 1 failed"),
        other => panic!("{other:?}"),
    }
    assert_eq!(repo.pushed("feat/x"), None);
    repo.git(&["remote", "remove", "origin"]);
    assert_eq!(
        open_pr(&repo.root, &head, None, None),
        Err(Problem::NoRemote)
    );
    // Committed with nowhere to push it: done.
    assert_eq!(repo.status(&["a.txt"]), None);
    for (said, problem) in [
        (
            "fatal: unable to access 'https://x/': Could not resolve host: x",
            Problem::Network,
        ),
        (
            "fatal: Authentication failed for 'https://x/'",
            Problem::SignedOut,
        ),
        (
            "To get started with GitHub CLI, please run:  gh auth login",
            Problem::SignedOut,
        ),
        ("error connecting to api.github.com", Problem::Network),
        ("GraphQL: something else", failed("GraphQL: something else")),
    ] {
        assert_eq!(network_problem(&no(said).unwrap()), problem, "{said}");
    }
}

/// The steps that need GitHub, with git's side of the push left out: the
/// address is GitHub's, so nothing here may reach the network.
#[test]
fn the_branchs_pull_request_is_followed() {
    let repo = Repo::new("follow");
    repo.write("a.txt", "two\n");
    let head = repo.commit(&["a.txt"], "Change a").unwrap();
    repo.git(&["push", "-q", "origin", "feat/x"]);
    repo.on_github();
    let answer = RefCell::new(String::from("[]"));
    let gh = |arguments: &[&str], _: &str| match arguments[0] {
        "repo" => ok(r#"{"isFork":false,"parent":null}"#),
        _ => ok(&answer.borrow()),
    };
    let read = |online: bool| status(&repo.root, &HashSet::new(), "", online, Some(&gh)).unwrap();
    assert_eq!(read(false).step, Step::Checking, "not asked yet");
    assert_eq!(read(true).step, Step::OpenPr);
    *answer.borrow_mut() = listed(7, "OPEN", &head, "sample");
    let open = read(true);
    assert_eq!((open.step, open.pr.unwrap().number), (Step::Open, 7));
    assert_eq!(read(false).step, Step::Open, "remembered");
    *answer.borrow_mut() = listed(7, "OPEN", &head, "someone-else");
    assert_eq!(read(true).step, Step::OpenPr, "another fork's branch");
    // Squashed: the branch's own commits never reach main.
    *answer.borrow_mut() = listed(7, "MERGED", &head, "sample");
    let read_none = status(&repo.root, &HashSet::new(), "", true, Some(&gh));
    assert_eq!(
        read_none, None,
        "merged, the main checkout has nothing left to do"
    );
    *answer.borrow_mut() = listed(7, "CLOSED", &head, "sample");
    assert_eq!(read(true).step, Step::OpenPr);
    *answer.borrow_mut() = listed(7, "OPEN", &head, "sample");
    repo.write("a.txt", "three\n");
    repo.commit(&["a.txt"], "More").unwrap();
    let more = read(true);
    assert_eq!((more.step, more.unpushed), (Step::Push, 1));
    *answer.borrow_mut() = listed(7, "MERGED", &head, "sample");
    assert_eq!(read(true).step, Step::OpenPr, "work after the merge");
    // Signed out or offline: the button is there, and says why when pressed.
    let out = |_: &[&str], _: &str| no("gh auth login");
    repo.git(&["branch", "-m", "feat/y"]);
    assert_eq!(
        status(&repo.root, &HashSet::new(), "", true, Some(&out))
            .unwrap()
            .step,
        Step::OpenPr
    );
}

/// `url.<base>.insteadOf` lets git reach the folder while the address in the
/// settings stays GitHub's, which `gh` is asked with.
#[test]
fn a_draft_is_opened_once() {
    let repo = Repo::new("draft");
    let bare = repo.git(&["remote", "get-url", "origin"]);
    repo.write("a.txt", "two\n");
    repo.commit(&["a.txt"], "Change a\n\nBecause.").unwrap();
    repo.write("b.txt", "two\n");
    let head = repo.commit(&["b.txt"], "Change b").unwrap();
    let checkout = Checkout::read(&repo.root).unwrap();
    assert_eq!(
        describe(&checkout),
        ("Change a".into(), "- Change a\n- Change b".into())
    );
    let calls = RefCell::new(Vec::<String>::new());
    let made = RefCell::new(false);
    let gh = |arguments: &[&str], _: &str| {
        calls.borrow_mut().push(arguments.join(" "));
        match (arguments[0], arguments[1]) {
            ("repo", _) => {
                ok(r#"{"isFork":true,"parent":{"name":"app","owner":{"login":"upstream"}}}"#)
            }
            ("pr", "list") if *made.borrow() => {
                ok(&listed(9, "OPEN", &head, "sample").replace("sample/app", "upstream/app"))
            }
            ("pr", "list") => ok("[]"),
            _ => {
                *made.borrow_mut() = true;
                ok("https://github.com/upstream/app/pull/9\n")
            }
        }
    };
    // git pushes to the folder; what `gh` hears comes from the address.
    let address = Address::parse("git@github.com:sample/app.git").unwrap();
    let open = || finish_pr(&checkout, "feat/x", &address, &gh);
    let first = open().unwrap();
    assert!(matches!(&first, Opened::Pr { pr } if pr.number == 9 && pr.draft));
    assert!(matches!(open().unwrap(), Opened::Pr { pr } if pr.number == 9));
    let calls = calls.borrow();
    let created: Vec<&String> = calls
        .iter()
        .filter(|c| c.starts_with("pr create"))
        .collect();
    assert_eq!(created.len(), 1);
    assert!(created[0].contains("-R github.com/upstream/app --head sample:feat/x --draft"));
    assert!(!calls.iter().any(|c| c.contains("merge ")));
    assert!(!bare.is_empty());
}

#[test]
fn without_a_gh_that_can_the_browser_takes_over() {
    let repo = Repo::new("browser");
    repo.write("a.txt", "two\n");
    repo.commit(&["a.txt"], "Change a").unwrap();
    let checkout = Checkout::read(&repo.root).unwrap();
    let address = Address::parse("https://github.com/sample/app.git").unwrap();
    let page = Opened::Pushed {
        url: Some("https://github.com/sample/app/compare/main...feat/x?expand=1".into()),
    };
    let out = |_: &[&str], _: &str| no("please run:  gh auth login");
    assert_eq!(
        finish_pr(&checkout, "feat/x", &address, &out),
        Ok(page.clone())
    );
    let no_drafts = |arguments: &[&str], _: &str| match (arguments[0], arguments[1]) {
        ("repo", _) => ok("{}"),
        ("pr", "list") => ok("[]"),
        _ => no(
            "pull request create failed: GraphQL: Draft pull requests are not supported in this repository.",
        ),
    };
    assert_eq!(
        finish_pr(&checkout, "feat/x", &address, &no_drafts),
        Ok(page)
    );
    let offline = |_: &[&str], _: &str| no("error connecting to api.github.com");
    assert_eq!(
        finish_pr(&checkout, "feat/x", &address, &offline),
        Err(Problem::Network)
    );
}

#[test]
fn only_a_host_with_a_page_offers_one() {
    let repo = Repo::new("page");
    repo.write("a.txt", "two\n");
    let has_page = || {
        status(&repo.root, &HashSet::new(), "x", false, None)
            .unwrap()
            .has_page
    };
    // The remote is a folder: nothing to open.
    assert!(!has_page());
    repo.git(&[
        "remote",
        "set-url",
        "origin",
        "https://github.com/sample/app.git",
    ]);
    assert!(has_page());
}

#[test]
fn two_clicks_act_once() {
    let repo = Repo::new("twice");
    repo.write("a.txt", "two\n");
    let held = Hold::take(&repo.root).unwrap();
    assert_eq!(repo.commit(&["a.txt"], "x"), Err(Problem::Busy));
    drop(held);
    let head = repo.head();
    let files = vec!["a.txt".to_owned()];
    commit(&repo.root, &head, &files, "x", None).unwrap();
    // The second one, sent from the same page, finds the commit made.
    repo.write("a.txt", "three\n");
    assert_eq!(
        commit(&repo.root, &head, &files, "x", None),
        Err(Problem::Moved)
    );
}

#[test]
fn addresses() {
    let read = |url: &str| Address::parse(url).map(|a| (a.name(), a.is_github()));
    for url in [
        "https://github.com/o/r.git",
        "https://user:token@github.com/o/r",
        "git@github.com:o/r.git",
        "git@github-work:o/r.git",
        "ssh://git@github.com:22/o/r.git",
    ] {
        assert_eq!(read(url), Some(("github.com/o/r".into(), true)), "{url}");
    }
    assert_eq!(
        read("git@gitlab.com:g/s/r.git"),
        Some(("gitlab.com/g/s/r".into(), false))
    );
    for url in [
        "C:/repos/r.git",
        "C:\\repos\\r",
        "/srv/r.git",
        "file:///srv/o/r",
    ] {
        assert_eq!(read(url), None, "{url}");
    }
    let page = |url: &str| Address::parse(url).unwrap().new_pr("fix/a#1", Some("main"));
    assert_eq!(
        page("git@gitlab.com:g/r.git").unwrap(),
        "https://gitlab.com/g/r/-/merge_requests/new?merge_request%5Bsource_branch%5D=fix%2Fa%231"
    );
    assert_eq!(
        page("https://github.com/o/r").unwrap(),
        "https://github.com/o/r/compare/main...fix/a%231?expand=1"
    );
    assert_eq!(page("https://git.example.com/o/r"), None);
}

// MARK: Checks and clean up (#618)

/// A worktree the island made on `openbar/x`, one commit ahead and pushed.
fn made_worktree(repo: &Repo, maker: &str) -> String {
    repo.on_github();
    let folder = format!("{}/{maker}/worktrees/x", repo.root);
    repo.git(&[
        "worktree",
        "add",
        "-q",
        "-b",
        "openbar/x",
        &folder,
        "origin/main",
    ]);
    std::fs::write(Path::new(&folder).join("a.txt"), "two\n").unwrap();
    at(&folder, &["commit", "-qam", "Change a"]);
    folder
}

fn at(folder: &str, arguments: &[&str]) -> String {
    let output = git(arguments, folder).unwrap();
    assert!(output.ok, "{arguments:?}: {}", output.error);
    String::from_utf8_lossy(&output.out).trim().to_owned()
}

/// A `gh` with one pull request, whose checks are `rollup`.
fn github<'a>(
    state: &'a str,
    head: &'a str,
    rollup: &'a str,
) -> impl Fn(&[&str], &str) -> Option<Output> + Sync + 'a {
    move |arguments: &[&str], _: &str| {
        assert!(!arguments.contains(&"merge"));
        match (arguments[0], arguments[1]) {
            ("pr", "list") => ok(&listed(7, state, head, "sample")),
            ("pr", "view") => ok(&format!(
                r#"{{"headRefOid":"{head}","statusCheckRollup":{rollup}}}"#
            )),
            ("api", "--hostname") if arguments[3].contains("/compare/") => ok("diverged\n"),
            // As gh 2.97 and later answers for a log with colors.
            ("api", "--hostname")
                if arguments[3].ends_with("/logs") && !arguments.contains(&COLORS_TOO) =>
            {
                no(
                    "the response contains terminal escape sequences; pass --allow-escape-sequences to output it anyway",
                )
            }
            ("api", "--hostname") if arguments[3].ends_with("/logs") => ok(concat!(
                "\u{feff}2026-01-01T10:00:00.0000000Z ##[group]Run tests\n",
                "2026-01-01T10:00:01.0000000Z \u{1b}[31mThemeTests\u{1b}[0m: 1 of 48\n",
                "2026-01-01T10:00:02.0000000Z ##[error]Process completed with exit code 1.\n",
                "2026-01-01T10:00:03.0000000Z Post job cleanup.\n"
            )),
            _ => ok(""),
        }
    }
}

fn run(name: &str, status: &str, conclusion: &str, started: &str, job: u64) -> String {
    format!(
        r#"{{"__typename":"CheckRun","name":"{name}","workflowName":"CI","status":"{status}","conclusion":"{conclusion}","startedAt":"{started}","detailsUrl":"https://github.com/sample/app/actions/runs/1/job/{job}"}}"#
    )
}

#[test]
fn checks_are_read_the_latest_run_of_each() {
    let list = format!(
        "[{},{},{},{},{},{}]",
        run("Tests", "COMPLETED", "FAILURE", "2026-01-01T10:00:00Z", 1),
        run("Build", "COMPLETED", "SUCCESS", "2026-01-01T10:00:00Z", 2),
        run("Tests", "IN_PROGRESS", "", "2026-01-01T11:00:00Z", 3),
        run("Docs", "COMPLETED", "SKIPPED", "2026-01-01T10:00:00Z", 4),
        run("Slow", "COMPLETED", "CANCELLED", "2026-01-01T10:00:00Z", 5),
        r#"{"__typename":"StatusContext","context":"ci/old","state":"ERROR","targetUrl":"https://ci.example.com/1"}"#
    );
    let checks = parse_checks(&serde_json::from_str(&list).unwrap());
    let states: Vec<(&str, CheckState, bool)> = checks
        .iter()
        .map(|c| (c.name.as_str(), c.state, c.log))
        .collect();
    assert_eq!(
        states,
        [
            ("Tests", CheckState::Running, true),
            ("Build", CheckState::Passed, true),
            ("Docs", CheckState::Skipped, true),
            ("Slow", CheckState::Cancelled, true),
            ("ci/old", CheckState::Failed, false),
        ]
    );
    assert!(parse_checks(&Value::Null).is_empty());
}

#[test]
fn checks_are_followed_and_a_new_push_starts_them_over() {
    let repo = Repo::new("checks");
    let folder = made_worktree(&repo, ".openbar");
    let head = at(&folder, &["rev-parse", "HEAD"]);
    let look = |rollup: &str, head: &str| {
        let gh = github("OPEN", head, rollup);
        status(&folder, &HashSet::new(), "", true, Some(&gh))
            .unwrap()
            .pr
            .unwrap()
    };
    let none = look("[]", &head);
    assert!(!none.running() && none.broken().is_none() && !none.waiting);
    let started = "2026-01-01T10:00:00Z";
    let running = format!("[{}]", run("Tests", "QUEUED", "", started, 1));
    assert!(look(&running, &head).running());
    let passed = format!("[{}]", run("Tests", "COMPLETED", "SUCCESS", started, 1));
    let done = look(&passed, &head);
    assert!(!done.running() && done.broken().is_none());
    let cancelled = format!("[{}]", run("Tests", "COMPLETED", "CANCELLED", started, 1));
    assert_eq!(
        look(&cancelled, &head).broken().unwrap().state,
        CheckState::Cancelled
    );
    let failing = format!("[{}]", run("Tests", "COMPLETED", "FAILURE", started, 1));
    assert_eq!(look(&failing, &head).broken().unwrap().name, "Tests");
    let gh = github("OPEN", &head, &failing);
    assert_eq!(
        log(&folder, "Tests", Some(&gh)).unwrap(),
        "Run tests\nThemeTests: 1 of 48\nProcess completed with exit code 1."
    );
    assert_eq!(log(&folder, "Other", Some(&gh)), Err(Problem::NoLog));

    // Pushed again: GitHub still answers with the commit before for a moment.
    std::fs::write(Path::new(&folder).join("a.txt"), "three\n").unwrap();
    at(&folder, &["commit", "-qam", "Again"]);
    PUSHED
        .lock()
        .unwrap()
        .get_or_insert_with(HashMap::new)
        .insert(root_of(&folder).unwrap(), Instant::now());
    let again = look(&failing, &head);
    assert!(again.waiting && again.checks.is_empty() && again.running());
}

#[test]
fn a_rate_limit_is_told_apart_and_the_pause_grows() {
    let minutes: Vec<u64> = (0..7).map(|t| pause_length(t).as_secs() / 60).collect();
    assert_eq!(minutes, [1, 2, 4, 8, 16, 30, 30]);
}

#[test]
fn a_merged_worktree_and_its_branch_go() {
    // Squashed or rebased, the default branch has other commits: only the
    // pull request's own head counts, so none of the three needs a fetch.
    for (name, maker) in [("gone-own", ".openbar"), ("gone-claude", ".claude")] {
        let repo = Repo::new(name);
        let folder = made_worktree(&repo, maker);
        let head = at(&folder, &["rev-parse", "HEAD"]);
        let gh = github("MERGED", &head, "[]");
        let gh: Gh = &gh;
        let merged = status(&folder, &HashSet::new(), "", true, Some(gh)).unwrap();
        assert!(merged.step == Step::Merged && merged.worktree);
        let remove = |force: bool| worktree::remove_made(&folder, force);
        // A file nobody committed is asked about first.
        std::fs::write(Path::new(&folder).join("new.txt"), "x\n").unwrap();
        assert_eq!(
            clean_up(&folder, &head, false, Some(gh), &remove),
            Err(Problem::Unsaved)
        );
        assert!(Path::new(&folder).join("new.txt").exists());
        assert_eq!(clean_up(&folder, &head, true, Some(gh), &remove), Ok(()));
        assert!(!Path::new(&folder).exists());
        assert_eq!(repo.git(&["branch", "--list", "openbar/x"]), "");
        assert_eq!(
            clean_up(&folder, &head, true, Some(gh), &remove),
            Err(Problem::Moved),
            "a second click finds nothing"
        );
    }
}

#[test]
fn what_is_not_merged_or_not_ours_stays() {
    let repo = Repo::new("stays");
    let folder = made_worktree(&repo, ".openbar");
    let pushed = at(&folder, &["rev-parse", "HEAD"]);
    let never = |_: bool| -> worktree::Removal { panic!("nothing may be removed") };
    for state in ["OPEN", "CLOSED"] {
        let gh = github(state, &pushed, "[]");
        assert_eq!(
            clean_up(&folder, &pushed, true, Some(&gh), &never),
            Err(Problem::NotMerged)
        );
    }
    assert_eq!(
        clean_up(&folder, &pushed, true, None, &never),
        Err(Problem::NotMerged)
    );
    // A commit made after the merge is in no pull request.
    std::fs::write(Path::new(&folder).join("a.txt"), "three\n").unwrap();
    at(&folder, &["commit", "-qam", "Later"]);
    let later = at(&folder, &["rev-parse", "HEAD"]);
    let gh = github("MERGED", &pushed, "[]");
    assert_eq!(
        clean_up(&folder, &later, true, Some(&gh), &never),
        Err(Problem::NotMerged)
    );
    let left = status(&folder, &HashSet::new(), "", true, Some(&gh)).unwrap();
    assert_ne!(left.step, Step::Merged);

    // Someone else's worktree, and the main checkout.
    let other = repo.base.join("other").to_string_lossy().into_owned();
    repo.git(&["worktree", "add", "-q", "-b", "theirs", &other, "openbar/x"]);
    let head = at(&other, &["rev-parse", "HEAD"]);
    let gh = github("MERGED", &head, "[]");
    for (folder, head) in [(&other, &head), (&repo.root, &repo.head())] {
        assert_eq!(
            clean_up(folder, head, true, Some(&gh), &never),
            Err(Problem::NotMerged)
        );
        assert!(Path::new(folder).exists());
    }
}

#[test]
fn a_branch_used_elsewhere_or_moved_stays() {
    let repo = Repo::new("branch");
    let first = repo.git(&["rev-parse", "origin/main"]);
    repo.git(&["branch", "old", "origin/main"]);
    delete_branch(&repo.root, "feat/x", &repo.head());
    delete_branch(
        &repo.root,
        "old",
        &"0".repeat(39).chars().chain(['1']).collect::<String>(),
    );
    assert_eq!(repo.git(&["rev-parse", "feat/x"]), first);
    assert_eq!(repo.git(&["rev-parse", "old"]), first);
    delete_branch(&repo.root, "old", &first);
    assert_eq!(repo.git(&["branch", "--list", "old"]), "");
}

#[test]
fn a_kept_worktree_is_not_asked_about_again() {
    let repo = Repo::new("kept");
    let folder = made_worktree(&repo, ".openbar");
    let head = at(&folder, &["rev-parse", "HEAD"]);
    let gh = github("MERGED", &head, "[]");
    let look = || status(&folder, &HashSet::new(), "", true, Some(&gh));
    assert_eq!(look().unwrap().step, Step::Merged);
    keep(&folder, &head).unwrap();
    assert_eq!(look(), None);
    assert!(Path::new(&folder).exists());
}

// MARK: Edge cases found in review (#626)

/// husky with lint-staged, prettier or rustfmt: the hook rewrites a file and
/// stages it again. What was committed isn't "not committed" afterwards.
#[test]
fn a_hook_that_formats_leaves_nothing_behind() {
    let repo = Repo::new("edge-format");
    repo.hook(
        "pre-commit",
        "for f in a.txt new.txt; do sed 's/ugly/pretty/' $f > $f.t && cat $f.t > $f && rm $f.t && git add $f; done",
    );
    repo.write("a.txt", "ugly\n");
    repo.write("new.txt", "ugly\n");
    let head = repo.commit(&["a.txt", "new.txt"], "Format").unwrap();
    assert_eq!(repo.git(&["show", "HEAD:a.txt"]), "pretty");
    let after = repo.git(&["status", "--porcelain"]);
    let step = repo.status(&["a.txt", "new.txt"]).map(|s| s.step);
    let again = commit(&repo.root, &head, &["a.txt".into()], "Again", None);
    assert_eq!(
        (after.as_str(), step),
        ("", Some(Step::OpenPr)),
        "again: {again:?}"
    );
}

/// The hook stages a file of its own, such as a generated one.
#[test]
fn a_file_the_hook_added_is_committed() {
    let repo = Repo::new("edge-generated");
    repo.hook("pre-commit", "echo made > made.txt && git add made.txt");
    repo.write("a.txt", "two\n");
    repo.write("b.txt", "mine\n");
    repo.git(&["add", "b.txt"]);
    repo.commit(&["a.txt"], "Generate").unwrap();
    assert_eq!(repo.git(&["status", "--porcelain"]), "M  b.txt");
}

/// `git add -N`, as agents do to see new files in a diff.
#[test]
fn a_secret_known_to_the_index_stays_out() {
    let repo = Repo::new("edge-secret");
    repo.write(".env", "KEY=1\n");
    repo.git(&["add", "-N", ".env"]);
    let listed = repo.status(&[".env"]).map(|s| (s.files.len(), s.left_out));
    let made = repo.commit(&[".env"], "Secret");
    assert!(made.is_err(), "listed {listed:?}, committed {made:?}");
}

#[test]
fn a_file_renamed_to_a_secret_stays_out() {
    let repo = Repo::new("edge-renamed");
    repo.git(&["mv", "a.txt", ".env"]);
    let made = repo.commit(&[".env"], "Secret");
    assert!(made.is_err(), "committed {made:?}");
}

/// A session in a worktree of the island's that is inside one of Claude
/// Code's: cleaning up the inner one must leave the outer alone.
#[test]
fn clean_up_takes_only_its_own_worktree() {
    let repo = Repo::new("edge-nested");
    repo.on_github();
    let outer = format!("{}/.claude/worktrees/foo", repo.root);
    repo.git(&[
        "worktree",
        "add",
        "-q",
        "-b",
        "worktree-foo",
        &outer,
        "origin/main",
    ]);
    worktree::exclude_own_folder(&outer);
    std::fs::write(Path::new(&outer).join("a.txt"), "unsaved work of foo\n").unwrap();
    let inner = worktree::create(&outer, "bar").unwrap();
    std::fs::write(Path::new(&inner).join("b.txt"), "two\n").unwrap();
    at(&inner, &["commit", "-qam", "Change b"]);
    let head = at(&inner, &["rev-parse", "HEAD"]);
    let gh = github("MERGED", &head, "[]");
    let remove = |force: bool| worktree::remove_made(&inner, force);
    let asked = clean_up(&inner, &head, false, Some(&gh), &remove);
    let done = clean_up(&inner, &head, true, Some(&gh), &remove);
    assert!(
        Path::new(&outer).join("a.txt").exists(),
        "the outer worktree is gone with its unsaved work: {asked:?}, then {done:?}"
    );
}

/// `status.showUntrackedFiles=no` hides new files from `git status`.
#[test]
fn clean_up_sees_new_files_git_was_told_not_to_list() {
    let repo = Repo::new("edge-untracked");
    let folder = made_worktree(&repo, ".openbar");
    repo.git(&["config", "status.showUntrackedFiles", "no"]);
    std::fs::write(Path::new(&folder).join("new.txt"), "precious\n").unwrap();
    let head = at(&folder, &["rev-parse", "HEAD"]);
    let gh = github("MERGED", &head, "[]");
    let remove = |force: bool| worktree::remove_made(&folder, force);
    let done = clean_up(&folder, &head, false, Some(&gh), &remove);
    assert_eq!(done, Err(Problem::Unsaved));
    assert!(Path::new(&folder).join("new.txt").exists());
}

fn bare(repo: &Repo, name: &str, default: &str) -> String {
    let folder = repo.base.join(name).to_string_lossy().replace('\\', "/");
    std::fs::create_dir_all(&folder).unwrap();
    assert!(
        git(&["init", "-q", "--bare", "-b", default], &folder)
            .unwrap()
            .ok
    );
    folder
}

/// Fetches from one place, pushes to another whose default is this branch.
#[test]
fn the_default_of_where_it_pushes_counts() {
    let repo = Repo::new("edge-pushurl");
    let fork = bare(&repo, "fork.git", "develop");
    repo.git(&["push", "-q", &fork, "main:develop"]);
    repo.git(&["remote", "set-url", "--push", "origin", &fork]);
    repo.git(&["switch", "-q", "-c", "develop"]);
    repo.write("a.txt", "two\n");
    let head = repo.commit(&["a.txt"], "Change a").unwrap();
    let before = repo.git(&["ls-remote", &fork, "refs/heads/develop"]);
    let opened = open_pr(&repo.root, &head, None, None);
    assert_eq!(
        repo.git(&["ls-remote", &fork, "refs/heads/develop"]),
        before,
        "pushed to the default branch: {opened:?}"
    );
}

/// `git push` alone would go to the person's fork.
#[test]
fn it_pushes_where_git_push_would() {
    for setting in ["remote.pushDefault", "branch.feat/x.pushRemote"] {
        let repo = Repo::new("edge-triangle");
        let fork = bare(&repo, "fork.git", "main");
        repo.git(&["push", "-q", &fork, "main"]);
        repo.git(&["remote", "add", "fork", &fork]);
        repo.git(&["fetch", "-q", "fork"]);
        repo.git(&["config", setting, "fork"]);
        repo.write("a.txt", "two\n");
        let head = repo.commit(&["a.txt"], "Change a").unwrap();
        let opened = open_pr(&repo.root, &head, None, None);
        assert_eq!(
            (
                repo.pushed("feat/x"),
                repo.git(&["ls-remote", &fork, "refs/heads/feat/x"])
                    .is_empty()
            ),
            (None, false),
            "{setting}: published on origin, not the fork: {opened:?}"
        );
    }
}

/// The alias GitHub's own guides give a second account or a deploy key.
#[test]
fn an_ssh_alias_of_github_is_github() {
    let found = Address::parse("git@github.com-work:sample/app.git").unwrap();
    assert_eq!(
        found.host,
        "github.com",
        "page: {:?}",
        found.new_pr("x", None)
    );
}

/// `log.showSignature` puts the signature's check before each message.
#[test]
fn a_title_is_the_commits_own() {
    let repo = Repo::new("edge-signed");
    let key = repo.base.join("key").to_string_lossy().into_owned();
    let made = std::process::Command::new("ssh-keygen")
        .args(["-q", "-t", "ed25519", "-N", "", "-f", &key])
        .status();
    if !made.is_ok_and(|s| s.success()) {
        return;
    }
    for (name, value) in [
        ("gpg.format", "ssh"),
        ("user.signingkey", key.as_str()),
        ("commit.gpgsign", "true"),
        ("log.showSignature", "true"),
    ] {
        repo.git(&["config", name, value]);
    }
    repo.write("a.txt", "two\n");
    repo.commit(&["a.txt"], "Change a").unwrap();
    assert_eq!(describe(&Checkout::read(&repo.root).unwrap()).0, "Change a");
}

/// The person chose with `gh repo set-default` where their pull requests go.
#[test]
fn the_repository_picked_in_gh_gets_the_pull_request() {
    let repo = Repo::new("edge-fork");
    repo.git(&[
        "remote",
        "set-url",
        "origin",
        "https://github.com/sample/app.git",
    ]);
    repo.git(&["config", "remote.origin.gh-resolved", "base"]);
    let gh = |arguments: &[&str], _: &str| match (arguments[0], arguments[1]) {
        ("repo", "view") => {
            ok(r#"{"isFork":true,"parent":{"name":"app","owner":{"login":"upstream"}}}"#)
        }
        _ => ok("[]"),
    };
    let address = Address::parse("https://github.com/sample/app.git").unwrap();
    assert_eq!(
        target(&gh, &repo.root, &address),
        Ok("github.com/sample/app".into())
    );
}

/// A default branch that is neither `main` nor `master`, and `main` beside it.
#[test]
fn any_default_branch_asks_for_a_new_one() {
    let repo = Repo::new("edge-other-default");
    repo.git(&["push", "-q", "origin", "main:develop"]);
    repo.git(&["fetch", "-q"]);
    repo.git(&["remote", "set-head", "origin", "develop"]);
    repo.write("a.txt", "two\n");
    for branch in ["develop", "main"] {
        repo.git(&["switch", "-q", "-C", branch, "origin/main"]);
        assert!(repo.status(&["a.txt"]).unwrap().needs_branch, "{branch}");
        assert_eq!(
            repo.commit(&["a.txt"], "x"),
            Err(Problem::NeedsBranch),
            "{branch}"
        );
    }
}
