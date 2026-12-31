// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Setting up new worktrees, on real temporary repositories with real git
//! and real commands.

use super::super::worktree;
use super::*;

fn cases() -> Value {
    serde_json::from_str(include_str!("worktree_setup_cases.json")).unwrap()
}

fn list(value: &Value) -> Vec<String> {
    let texts = value.as_array().unwrap().iter();
    texts.map(|v| v.as_str().unwrap().to_owned()).collect()
}

/// A folder of its own that goes with the test.
struct Place(PathBuf);

impl Place {
    fn new(name: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("openbar-setup-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        // Windows and the Mac hand out a short or linked path here.
        let real = std::fs::canonicalize(&dir).unwrap();
        let plain = real.to_string_lossy().replace(r"\\?\", "");
        Self(PathBuf::from(plain))
    }

    fn path(&self) -> String {
        self.0.to_string_lossy().into_owned()
    }

    fn write(&self, file: &str, text: &str) {
        let path = self.0.join(file);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, text).unwrap();
    }

    fn git(&self, arguments: &[&str]) {
        let mut all = vec!["-c", "user.name=t", "-c", "user.email=t@t"];
        all.extend(arguments);
        let output = git(&all, &self.path(), LOOK).unwrap();
        assert!(output.ok, "git {arguments:?}: {}", output.error);
    }

    fn commit(&self) {
        self.git(&["add", "."]);
        self.git(&["commit", "-qm", "work"]);
    }
}

impl Drop for Place {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// The repository of the shared cases; None on a machine without git.
fn repository(name: &str) -> Option<Place> {
    worktree::git_executable()?;
    let place = Place::new(name);
    let cases = &cases()["repository"];
    for (file, text) in cases["tracked"].as_object().unwrap() {
        place.write(file, text.as_str().unwrap());
    }
    place.git(&["init", "-q", "-b", "main"]);
    place.commit();
    for file in list(&cases["ignored"]) {
        place.write(&file, &format!("own {file}"));
    }
    for file in list(&cases["untracked"]) {
        place.write(&file, "untracked");
    }
    Some(place)
}

#[test]
fn text_is_read_as_the_shared_cases_say() {
    let cases = cases();
    let expected = |case: &Value| case["expect"].as_str().map(str::to_owned);
    for case in cases["patterns"].as_array().unwrap() {
        let text = case["text"].as_str().unwrap();
        assert_eq!(cleaned_pattern(text), expected(case), "{text:?}");
    }
    for case in cases["scripts"].as_array().unwrap() {
        let text = case["script"].as_str().unwrap();
        assert_eq!(one_line(text), expected(case), "{text:?}");
    }
    for case in cases["orca"].as_array().unwrap() {
        let text = case["text"].as_str().unwrap();
        assert_eq!(orca_setup(text), expected(case), "{text:?}");
    }
    for case in cases["output"].as_array().unwrap() {
        let text = case["printed"].as_str().unwrap();
        assert_eq!(Some(readable(text.as_bytes())), expected(case), "{text:?}");
    }
}

#[test]
fn git_picks_the_ignored_files_a_pattern_names() {
    let Some(place) = repository("matching") else {
        return;
    };
    // Another session's worktree has files of its own.
    let other = worktree::create(&place.path(), "other").unwrap();
    std::fs::write(Path::new(&other).join(".env"), "other").unwrap();
    for case in cases()["repository"]["matches"].as_array().unwrap() {
        let patterns = list(&case["patterns"]);
        assert_eq!(
            matching(&place.path(), &patterns),
            list(&case["expect"]),
            "{patterns:?}"
        );
    }
}

#[test]
fn files_come_from_the_shared_list_and_the_persons_own() {
    let Some(place) = repository("lists") else {
        return;
    };
    assert_eq!(shared_patterns(&place.path()), None);
    place.write(
        INCLUDE_FILE,
        "# for everyone\r\n.env\r\n\r\ncerts/dev.pem\r\n",
    );
    assert_eq!(
        shared_patterns(&place.path()).unwrap(),
        [".env", "certs/dev.pem"]
    );
    let own = ["config/dev.local.json".to_owned(), "!web/.env".to_owned()];
    assert_eq!(
        to_copy(&place.path(), &own),
        [".env", "certs/dev.pem", "config/dev.local.json"]
    );
    // As PowerShell's `>` saves it.
    let mut wide = vec![0xFF, 0xFE];
    wide.extend(".env\r\n".encode_utf16().flat_map(u16::to_le_bytes));
    std::fs::write(place.0.join(INCLUDE_FILE), wide).unwrap();
    assert_eq!(shared_patterns(&place.path()).unwrap(), [".env"]);
}

#[test]
fn a_copy_is_the_worktrees_own() {
    let Some(place) = repository("copy") else {
        return;
    };
    let root = place.path();
    let worktree = worktree::create(&root, "fix").unwrap();
    let inside = Path::new(&worktree);
    std::fs::write(inside.join("web.txt"), "").unwrap();
    std::fs::create_dir_all(inside.join("config")).unwrap();
    std::fs::write(inside.join("config/dev.local.json"), "already here").unwrap();
    let files = [".env", "config/dev.local.json", "web/.env", "gone"].map(str::to_owned);
    let went = copy(&root, &worktree, &files);
    assert_eq!(went.copied, [".env", "web/.env"]);
    assert!(went.missed.is_empty(), "{:?}", went.missed);
    let read = |file: &str| std::fs::read_to_string(inside.join(file)).unwrap();
    assert_eq!(read("web/.env"), "own web/.env");
    assert_eq!(read("config/dev.local.json"), "already here");
    std::fs::write(inside.join(".env"), "changed by the session").unwrap();
    assert_eq!(
        std::fs::read_to_string(place.0.join(".env")).unwrap(),
        "own .env",
        "the checkout's file stays as it was"
    );
    // Ignored files don't keep a worktree nobody worked in.
    std::fs::remove_file(inside.join("web.txt")).unwrap();
    let base = worktree::head(&worktree).unwrap();
    assert!(worktree::take_back(&worktree, &base));
    assert!(!inside.exists());
    assert!(!worktree::taken_names(&root).contains("fix"));
}

#[cfg(unix)]
#[test]
fn links_never_lead_out_of_the_worktree() {
    use std::os::unix::fs::{PermissionsExt, symlink};
    let Some(place) = repository("links") else {
        return;
    };
    let outside = Place::new("links-outside");
    outside.write("secret", "shared secret");
    let root = place.path();
    let worktree = worktree::create(&root, "fix").unwrap();
    let inside = Path::new(&worktree);
    // A linked file is copied with its contents.
    std::fs::remove_file(place.0.join(".env")).unwrap();
    symlink(outside.0.join("secret"), place.0.join(".env")).unwrap();
    // A folder that is a link in the worktree would write somewhere else.
    symlink(&outside.0, inside.join("certs")).unwrap();
    std::fs::set_permissions(
        place.0.join("web/.env"),
        std::fs::Permissions::from_mode(0o600),
    )
    .unwrap();
    let files = [".env", "certs/dev.pem", "web/.env"].map(str::to_owned);
    let went = copy(&root, &worktree, &files);
    assert_eq!(went.copied, [".env", "web/.env"]);
    assert_eq!(went.missed, ["certs/dev.pem"]);
    assert!(!outside.0.join("dev.pem").exists());
    let copied = std::fs::symlink_metadata(inside.join(".env")).unwrap();
    assert!(copied.is_file(), "a file, not the link");
    let mode = std::fs::metadata(inside.join("web/.env")).unwrap();
    assert_eq!(mode.permissions().mode() & 0o777, 0o600);
}

#[test]
fn a_worktree_with_work_in_it_is_not_taken_back() {
    let Some(place) = repository("keep") else {
        return;
    };
    let worktree = worktree::create(&place.path(), "fix").unwrap();
    std::fs::write(Path::new(&worktree).join("app.txt"), "edited").unwrap();
    let base = worktree::head(&worktree).unwrap();
    assert!(!worktree::take_back(&worktree, &base));
    assert!(Path::new(&worktree).exists());
}

#[test]
fn taking_a_worktree_back_leaves_other_branches() {
    let Some(place) = repository("branches") else {
        return;
    };
    let root = place.path();
    place.git(&["branch", "develop"]);
    let worktree = worktree::create(&root, "fix").unwrap();
    let base = worktree::head(&worktree).unwrap();
    // As a setup command may do.
    git(&["switch", "-q", "develop"], &worktree, LOOK).unwrap();
    assert!(worktree::take_back(&worktree, &base));
    let there = |branch: &str| {
        let name = format!("refs/heads/{branch}");
        git(&["rev-parse", "--verify", "--quiet", &name], &root, LOOK).is_some_and(|o| o.ok)
    };
    assert!(there("develop"), "the person's own branch stays");
    assert!(!there("openbar/fix"), "the one made with it goes");
}

#[test]
fn the_page_shows_what_a_worktree_would_get() {
    let Some(place) = repository("overview") else {
        return;
    };
    let settings_in = Place::new("overview-settings");
    place.write("package-lock.json", "{}");
    place.write(
        "conductor.json",
        r#"{"scripts":{"setup":"npm ci\nnpm run db"}}"#,
    );
    let look = || overview(&settings_in.0, &place.path(), Some(&settings_in.path()));
    let first = look();
    assert!(first.shared.is_empty() && first.copy.is_empty() && first.files.is_empty());
    assert_eq!(first.suggested, [".env", ".env.local"]);
    let commands: Vec<&str> = first.commands.iter().map(|c| c.command.as_str()).collect();
    assert_eq!(commands, ["npm ci && npm run db", "npm ci"]);
    assert_eq!(first.commands[0].source, "conductor.json");

    let copy = [" .env", "../out", ".env"].map(str::to_owned);
    save(&settings_in.0, &place.path(), &copy, " npm ci\n", 1.0);
    let set = look();
    assert_eq!(set.copy, [".env"]);
    assert_eq!(set.files, [".env", "web/.env"]);
    assert_eq!(set.command, "npm ci");
    place.write(INCLUDE_FILE, ".env\n");
    assert_eq!(look().suggested, [".env.local"]);
    // Another repository keeps its own, and an empty setting is no setting.
    assert_eq!(settings(&settings_in.0, "/elsewhere"), Settings::default());
    save(&settings_in.0, &place.path(), &[], " ", 2.0);
    assert_eq!(settings(&settings_in.0, &place.path()), Settings::default());
}

fn run_in(place: &Place, line: &str) -> (Ending, String) {
    let mut last = String::new();
    let stop = AtomicBool::new(false);
    let ending = run(line, &place.path(), &place.path(), &stop, |said| {
        last = said
    });
    (ending, last)
}

#[test]
fn a_command_runs_in_the_worktree_and_says_how_it_ended() {
    let place = Place::new("run");
    let (ending, said) = run_in(&place, "echo one && echo two > made.txt");
    assert!(ending.ok(), "{ending:?}: {said}");
    assert_eq!(said, "one");
    assert!(place.0.join("made.txt").exists());
    let (ending, said) = run_in(&place, "echo \"it broke\" 1>&2 && exit 3");
    assert_eq!(ending, Ending::Exited(Some(3)));
    assert!(said.contains("it broke"), "{said}");
    let (ending, said) = run_in(&place, "openbar-no-such-command");
    assert!(!ending.ok());
    assert!(said.contains("openbar-no-such-command"), "{said}");
    let variable = if cfg!(windows) {
        "echo %OPENBAR_WORKTREE_PATH%"
    } else {
        "echo $OPENBAR_WORKTREE_PATH"
    };
    assert_eq!(run_in(&place, variable).1, place.path());
}

#[test]
fn stopping_a_command_ends_what_it_started() {
    let place = Place::new("stop");
    // It would write the file a few seconds after it was stopped.
    let line = if cfg!(windows) {
        // By its path: cargo's own `PATH` here is longer than cmd can search.
        r#"%SystemRoot%\System32\cmd.exe /d /c "%SystemRoot%\System32\ping.exe -n 5 127.0.0.1 >nul & echo late > late.txt""#
    } else {
        "(sleep 4; echo late > late.txt) & sleep 30"
    };
    let stop = AtomicBool::new(false);
    let started = Instant::now();
    std::thread::scope(|scope| {
        scope.spawn(|| {
            std::thread::sleep(Duration::from_millis(500));
            stop.store(true, Ordering::Relaxed);
        });
        let ending = run(line, &place.path(), &place.path(), &stop, |_| {});
        assert_eq!(ending, Ending::Stopped);
    });
    assert!(started.elapsed() < Duration::from_secs(4), "at once");
    std::thread::sleep(Duration::from_secs(5));
    assert!(!place.0.join("late.txt").exists(), "nothing goes on");
}

#[test]
#[cfg(target_os = "linux")]
fn a_service_the_command_left_running_goes_on() {
    let place = Place::new("service");
    // Its second line would find the pipe closed.
    let line = "(sleep 1; echo tick; sleep 1; echo tock; echo on > on.txt) & echo started";
    let (ending, said) = run_in(&place, line);
    assert!(ending.ok() && said == "started", "{ending:?}: {said}");
    std::thread::sleep(Duration::from_secs(3));
    assert!(place.0.join("on.txt").exists());
}

#[test]
#[cfg(target_os = "linux")]
fn a_command_that_prints_without_end_does_not_fill_the_memory() {
    let resident = || {
        let status = std::fs::read_to_string("/proc/self/status").unwrap();
        let line = status.lines().find(|l| l.starts_with("VmRSS:")).unwrap();
        let kilobytes = line.split_whitespace().nth(1).unwrap();
        kilobytes.parse::<u64>().unwrap()
    };
    let place = Place::new("flood");
    let stop = AtomicBool::new(false);
    let before = resident();
    let mut most = before;
    // No line ends, and bytes that are no UTF-8.
    let line = r"tr '\0' '\377' </dev/zero & yes warn 1>&2";
    std::thread::scope(|scope| {
        scope.spawn(|| {
            std::thread::sleep(Duration::from_secs(3));
            stop.store(true, Ordering::Relaxed);
        });
        let ending = run(line, &place.path(), &place.path(), &stop, |said| {
            assert!(said.chars().count() <= LONGEST_OUTPUT);
            most = most.max(resident());
        });
        assert_eq!(ending, Ending::Stopped);
    });
    assert!(most - before < 100_000, "{before} kB, then {most} kB");
}

#[test]
#[cfg(target_os = "linux")]
fn a_command_the_app_ends_on_its_way_out_was_stopped() {
    let place = Place::new("quit");
    let stop = AtomicBool::new(false);
    let ending = run(
        "echo $$; sleep 30",
        &place.path(),
        &place.path(),
        &stop,
        |said| {
            if let Ok(process) = said.trim().parse() {
                end_with_app(process);
            }
        },
    );
    assert_eq!(ending, Ending::Stopped, "it didn't fail");
}

#[test]
fn a_long_output_keeps_its_end() {
    let lines: Vec<String> = (0..2000).map(|n| format!("line {n}")).collect();
    let kept = readable(lines.join("\n").as_bytes());
    assert!(kept.ends_with("line 1999"));
    assert!(kept.starts_with("line "), "from a line's start");
    assert!(kept.chars().count() <= LONGEST_OUTPUT);
    assert_eq!(
        readable("ż".repeat(5000).as_bytes()).chars().count(),
        LONGEST_OUTPUT
    );
}

#[test]
fn claudes_settings_say_who_makes_its_worktrees() {
    let home = Place::new("claude-home");
    let Some(place) = repository("claude-settings") else {
        return;
    };
    let read = || claude_worktrees(Some(&home.path()), &place.path());
    assert_eq!(read(), ClaudeWorktrees::default());
    home.write(
        "settings.json",
        r#"{"worktree":{"baseRef":"head","symlinkDirectories":[]}}"#,
    );
    assert_eq!(read(), ClaudeWorktrees::default());
    home.write(
        "settings.json",
        r#"{"worktree":{"symlinkDirectories":["node_modules"]}}"#,
    );
    assert!(read().shaped && !read().hook);
    place.write(
        ".claude/settings.local.json",
        r#"{"hooks":{"WorktreeCreate":[{"hooks":[]}]}}"#,
    );
    assert!(read().hook);
}

#[test]
fn a_worktree_starts_from_the_newer_of_the_folder_and_its_remote() {
    let Some(upstream) = repository("upstream") else {
        return;
    };
    let place = Place::new("clone");
    let folder = place.path();
    git(&["clone", "-q", &upstream.path(), "."], &folder, LOOK).unwrap();
    let head = |at: &str| worktree::head(at).unwrap();
    let made = |name: &str| {
        let made = worktree::create_for_claude(&folder, name).unwrap();
        let branch = worktree::branch(&made).unwrap();
        assert_eq!(branch, format!("worktree-{name}"));
        assert!(
            made.replace('\\', "/")
                .ends_with(&format!("/.claude/worktrees/{name}"))
        );
        head(&made)
    };
    assert_eq!(made("same"), head(&folder));

    // Only behind: the remote's newer commit, without anyone pulling.
    upstream.write("app.txt", "newer");
    upstream.commit();
    let theirs = head(&upstream.path());
    assert_ne!(theirs, head(&folder));
    assert_eq!(made("behind"), theirs);
    let own = worktree::create(&folder, "behind").unwrap();
    assert_eq!(head(&own), theirs, "the same for every agent");

    // A commit of this computer's own is never left out.
    place.write("local.txt", "not pushed");
    place.git(&["add", "local.txt"]);
    place.git(&["commit", "-qm", "local"]);
    let mine = head(&folder);
    assert_eq!(made("both"), mine);

    // A branch the remote has never seen, and a remote that is gone.
    place.git(&["checkout", "-q", "-b", "feature"]);
    assert_eq!(made("unpushed"), mine);
    place.git(&["checkout", "-q", "-B", "main", "origin/main~1"]);
    place.git(&["remote", "set-url", "origin", "/not/there"]);
    assert_eq!(made("offline"), theirs, "what was fetched last");

    // A repository with no remote starts from its own last commit.
    assert_eq!(worktree::base(&upstream.path()), "HEAD");
}
