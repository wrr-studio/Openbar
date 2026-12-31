// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! A session's own git worktree, so sessions started on one repository
//! don't edit each other's files. Claude Code's are where its `--worktree
//! <name>` looks for them, in `<repo>/.claude/worktrees/<name>`, and `claude
//! rm` takes them away; every other agent's are in
//! `<repo>/.openbar/worktrees/<name>`, on a branch `openbar/<name>`. The
//! island makes both from `base`, and never removes one that neither it nor
//! Claude Code made. The same rules as the Mac's `SessionWorktrees`.

use std::collections::HashMap;
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use serde::Serialize;

use super::background::Output;
use super::models::Provider;

/// Where the island keeps the worktrees it makes, inside the repository so
/// the agents' folder trust carries over, and left out of `git status`
/// through the repository's own `info/exclude`.
pub const OWN_FOLDER: &str = ".openbar/worktrees";
pub const CLAUDE_FOLDER: &str = ".claude/worktrees";
pub const BRANCH_PREFIX: &str = "openbar/";
pub const CLAUDE_BRANCH_PREFIX: &str = "worktree-";
/// Claude Code leaves its own in `git status`, where an agent at work in the
/// folder would add another one's worktree with `git add -A`.
const EXCLUDED: [&str; 2] = ["/.openbar/", "/.claude/worktrees/"];

/// Folders agents keep worktrees in, inside the repository they belong to,
/// with `/` for a separator.
pub const MARKERS: [&str; 3] = [
    "/.claude/worktrees/",
    "/.openbar/worktrees/",
    "/.gemini/worktrees/",
];

// MARK: Names

const LATIN: &str = "ÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖÙÚÛÜÝàáâãäåçèéêëìíîïñòóôõöùúûüýÿĀāĂăĄąĆćĈĉĊċČčĎďĒēĔĕĖėĘęĚěĜĝĞğĠġĢģĤĥĨĩĪīĬĭĮįİĴĵĶķĹĺĻļĽľŃńŅņŇňŌōŎŏŐőŔŕŖŗŘřŚśŜŝŞşŠšŢţŤťŨũŪūŬŭŮůŰűŲųŴŵŶŷŸŹźŻżŽžƠơƯưǍǎǏǐǑǒǓǔǕǖǗǘǙǚǛǜǞǟǠǡǦǧǨǩǪǫǬǭǰǴǵǸǹǺǻȀȁȂȃȄȅȆȇȈȉȊȋȌȍȎȏȐȑȒȓȔȕȖȗȘșȚțȞȟȦȧȨȩȪȫȬȭȮȯȰȱȲȳ";
const LATIN_BASE: &str = "AAAAAACEEEEIIIINOOOOOUUUUYaaaaaaceeeeiiiinooooouuuuyyAaAaAaCcCcCcCcDdEeEeEeEeEeGgGgGgGgHhIiIiIiIiIJjKkLlLlLlNnNnNnOoOoOoRrRrRrSsSsSsSsTtTtUuUuUuUuUuUuWwYyYZzZzZzOoUuAaIiOoUuUuUuUuUuAaAaGgKkOoOojGgNnAaAaAaEeEeIiIiOoOoRrRrUuUuSsTtHhAaEeOoOoOoOoYy";

/// Letters that don't decompose into an ASCII one and a mark.
fn own_letter(c: char) -> Option<&'static str> {
    Some(match c {
        'ł' => "l",
        'Ł' => "L",
        'ø' => "o",
        'Ø' => "O",
        'ß' => "ss",
        'æ' => "ae",
        'Æ' => "AE",
        'œ' => "oe",
        'Œ' => "OE",
        'đ' | 'ð' => "d",
        'Đ' | 'Ð' => "D",
        'þ' => "th",
        'Þ' => "TH",
        'ı' => "i",
        _ => return None,
    })
}

/// Latin letters as plain ASCII: `ż` as `z`, `ł` as `l`, `ß` as `ss`.
pub fn ascii_folded(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        if c.is_ascii() {
            out.push(c);
        } else if let Some(at) = LATIN.chars().position(|l| l == c) {
            out.push(LATIN_BASE.chars().nth(at).unwrap_or(' '));
        } else if let Some(plain) = own_letter(c) {
            out.push_str(plain);
        } else if !('\u{300}'..='\u{36F}').contains(&c) {
            out.push(' ');
        }
    }
    out
}

/// A name from the first prompt: `Fix the login bug!` as `fix-the-login-bug`.
pub fn slug(text: &str, limit: usize) -> String {
    let folded = ascii_folded(text);
    let words = folded
        .split(|c: char| !c.is_ascii_alphanumeric())
        .filter(|w| !w.is_empty());
    let mut slug = String::new();
    for word in words {
        let next_len = if slug.is_empty() {
            word.len()
        } else {
            slug.len() + 1 + word.len()
        };
        if next_len > limit {
            if slug.is_empty() {
                slug = word[..limit].to_owned();
            }
            break;
        }
        if !slug.is_empty() {
            slug.push('-');
        }
        slug.push_str(word);
    }
    slug.to_ascii_lowercase()
}

pub const SLUG_LIMIT: usize = 40;

/// `base`, or `base-2`, `base-3`… when that is taken.
pub fn unique(base: &str, taken: &std::collections::HashSet<String>) -> String {
    if !taken.contains(base) {
        return base.to_owned();
    }
    let mut number = 2;
    while taken.contains(&format!("{base}-{number}")) {
        number += 1;
    }
    format!("{base}-{number}")
}

/// The worktree's name: the one typed, else one from the prompt, else
/// `session`, made unique.
pub fn name(
    custom: Option<&str>,
    prompt: &str,
    taken: &std::collections::HashSet<String>,
) -> String {
    let typed = slug(custom.unwrap_or(""), SLUG_LIMIT);
    let base = if typed.is_empty() {
        slug(prompt, SLUG_LIMIT)
    } else {
        typed
    };
    unique(if base.is_empty() { "session" } else { &base }, taken)
}

// MARK: Paths

/// Where a marker starts in a path, whichever separator it uses.
fn marker_at(path: &str) -> Option<(usize, usize)> {
    let normal = path.replace('\\', "/").to_ascii_lowercase();
    MARKERS
        .iter()
        .find_map(|marker| normal.find(marker).map(|at| (at, at + marker.len())))
}

/// The repository a worktree kept inside it belongs to; the path itself for
/// any other folder.
pub fn repository_of(path: &str) -> &str {
    match marker_at(path) {
        Some((at, _)) => &path[..at],
        None => path,
    }
}

/// The name of the worktree a session works in, when an agent or the island
/// made it one.
pub fn worktree_name(cwd: &str) -> Option<String> {
    let (_, end) = marker_at(cwd)?;
    let name = cwd[end..].split(['/', '\\']).next()?;
    (!name.is_empty()).then(|| name.to_owned())
}

/// The name of the worktree at `path` itself, whatever it is in.
pub fn last_part(path: &str) -> Option<String> {
    let mut parts = path.rsplit(['/', '\\']);
    parts.find(|p| !p.is_empty()).map(str::to_owned)
}

/// The worktree's folder, where the session's own may be deeper inside it.
pub fn worktree_folder(cwd: &str) -> Option<String> {
    let (_, end) = marker_at(cwd)?;
    let name = cwd[end..].split(['/', '\\']).next()?;
    (!name.is_empty()).then(|| format!("{}{}", &cwd[..end], name))
}

/// Whether the island made it, so the island may remove it.
pub fn is_own(cwd: &str) -> bool {
    cwd.replace('\\', "/")
        .to_ascii_lowercase()
        .contains(&format!("/{OWN_FOLDER}/"))
}

/// A path as compared: `/` separators, no `\\?\`, no trailing separator,
/// and on Windows, any case.
pub fn comparable(path: &str) -> String {
    let path = path
        .strip_prefix(r"\\?\")
        .unwrap_or(path)
        .replace('\\', "/");
    let path = path.trim_end_matches('/').to_owned();
    if cfg!(windows) {
        path.to_lowercase()
    } else {
        path
    }
}

/// The folder in the worktree that matches the one picked, which may be
/// deeper in the repository than its root.
pub fn inside(worktree: &str, folder: &str, root: &str) -> String {
    let base = comparable(root);
    let picked = comparable(folder);
    let plain = folder
        .strip_prefix(r"\\?\")
        .unwrap_or(folder)
        .replace('\\', "/");
    let plain = plain.trim_end_matches('/');
    if picked.len() > base.len() + 1 && picked.starts_with(&format!("{base}/")) {
        return native(&format!(
            "{}/{}",
            worktree.trim_end_matches(['/', '\\']),
            &plain[base.len() + 1..]
        ));
    }
    native(worktree)
}

/// A path with the platform's separator, as the agents report it back.
fn native(path: &str) -> String {
    if cfg!(windows) {
        path.replace('/', "\\")
    } else {
        path.to_owned()
    }
}

// MARK: git

/// `git` on the `PATH`, then where Git for Windows installs it.
pub fn git_executable() -> Option<std::path::PathBuf> {
    let name = if cfg!(windows) { "git.exe" } else { "git" };
    let on_path = std::env::var_os("PATH")
        .map(|path| {
            std::env::split_paths(&path)
                .map(|dir| dir.join(name))
                .collect::<Vec<_>>()
        })
        .unwrap_or_default();
    let usual: Vec<std::path::PathBuf> = if cfg!(windows) {
        ["ProgramFiles", "ProgramW6432", "LOCALAPPDATA"]
            .iter()
            .filter_map(std::env::var_os)
            .flat_map(|base| {
                let base = std::path::PathBuf::from(base);
                [
                    base.join(r"Git\cmd\git.exe"),
                    base.join(r"Programs\Git\cmd\git.exe"),
                ]
            })
            .collect()
    } else {
        vec![
            "/opt/homebrew/bin/git".into(),
            "/usr/local/bin/git".into(),
            "/usr/bin/git".into(),
        ]
    };
    on_path
        .into_iter()
        .chain(usual)
        .find(|candidate| candidate.is_file())
}

/// One `git -C <folder>` command with no window and nothing to ask.
pub fn git(arguments: &[&str], folder: &str, timeout: Duration) -> Option<Output> {
    git_with(arguments, folder, timeout, &[])
}

/// The same with more of the environment, such as another index to use.
pub fn git_with(
    arguments: &[&str],
    folder: &str,
    timeout: Duration,
    extra: &[(&str, &str)],
) -> Option<Output> {
    let mut command = git_command(arguments, folder)?;
    command.envs(extra.iter().copied());
    output_of(command, timeout)
}

/// The same with `input` on its standard input.
pub fn git_fed(
    arguments: &[&str],
    folder: &str,
    timeout: Duration,
    input: Vec<u8>,
) -> Option<Output> {
    output_fed(git_command(arguments, folder)?, timeout, Some(input))
}

fn git_command(arguments: &[&str], folder: &str) -> Option<Command> {
    let mut command = crate::programs::command(git_executable()?);
    command
        .arg("-C")
        .arg(folder)
        .args(arguments)
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("GIT_OPTIONAL_LOCKS", "0");
    Some(command)
}

/// Ends a command that took too long: asked first where that can be done, as
/// git killed outright leaves the index locked.
fn stop(child: &mut std::process::Child) {
    #[cfg(target_os = "linux")]
    {
        unsafe { libc::kill(child.id() as libc::pid_t, libc::SIGTERM) };
        let asked = Instant::now();
        while asked.elapsed() < Duration::from_secs(2) {
            if let Ok(Some(_)) = child.try_wait() {
                return;
            }
            std::thread::sleep(Duration::from_millis(20));
        }
    }
    let _ = child.kill();
}

/// Runs a command with no window and nothing to ask, and ends it when it
/// takes longer than `timeout`.
pub fn output_of(command: Command, timeout: Duration) -> Option<Output> {
    output_fed(command, timeout, None)
}

fn output_fed(mut command: Command, timeout: Duration, input: Option<Vec<u8>>) -> Option<Output> {
    command
        .stdin(if input.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x0800_0000);
    }
    let mut child = command.spawn().ok()?;
    let read = |mut pipe: Box<dyn std::io::Read + Send>| {
        let (sender, receiver) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let mut data = Vec::new();
            let _ = pipe.read_to_end(&mut data);
            let _ = sender.send(data);
        });
        receiver
    };
    let out = read(Box::new(child.stdout.take()?));
    let error = read(Box::new(child.stderr.take()?));
    if let (Some(input), Some(mut pipe)) = (input, child.stdin.take()) {
        std::thread::spawn(move || {
            use std::io::Write;
            let _ = pipe.write_all(&input);
        });
    }
    let started = Instant::now();
    let status = loop {
        if let Ok(Some(status)) = child.try_wait() {
            break status;
        }
        if started.elapsed() > timeout {
            stop(&mut child);
            return None;
        }
        std::thread::sleep(Duration::from_millis(20));
    };
    let wait = Duration::from_millis(500);
    Some(Output {
        ok: status.success(),
        out: out.recv_timeout(wait).unwrap_or_default(),
        error: String::from_utf8_lossy(&error.recv_timeout(wait).unwrap_or_default())
            .trim()
            .to_owned(),
    })
}

const QUICK: Duration = Duration::from_secs(15);

fn text(output: Option<Output>) -> Option<String> {
    let output = output.filter(|o| o.ok)?;
    Some(String::from_utf8_lossy(&output.out).trim().to_owned())
}

/// What git said last, which names what went wrong.
pub fn last_line(text: &str) -> String {
    text.lines().last().unwrap_or("").trim().to_owned()
}

fn existing_names(root: &str) -> std::collections::HashSet<String> {
    let mut taken = std::collections::HashSet::new();
    for folder in [CLAUDE_FOLDER, OWN_FOLDER, ".gemini/worktrees"] {
        if let Ok(entries) = std::fs::read_dir(Path::new(root).join(folder)) {
            taken.extend(
                entries
                    .flatten()
                    .map(|e| e.file_name().to_string_lossy().into_owned()),
            );
        }
    }
    let branches = text(git(
        &["for-each-ref", "--format=%(refname:short)", "refs/heads"],
        root,
        QUICK,
    ))
    .unwrap_or_default();
    for branch in branches.lines() {
        for prefix in [BRANCH_PREFIX, CLAUDE_BRANCH_PREFIX] {
            if let Some(name) = branch.strip_prefix(prefix) {
                taken.insert(name.to_owned());
            }
        }
    }
    taken
}

/// Names held a while for sessions just started, by repository.
static RESERVED: Mutex<Option<HashMap<(String, String), Instant>>> = Mutex::new(None);
const HOLD: Duration = Duration::from_secs(120);

fn reserved(root: &str) -> std::collections::HashSet<String> {
    let mut held = RESERVED.lock().unwrap_or_else(|e| e.into_inner());
    let map = held.get_or_insert_with(HashMap::new);
    map.retain(|_, until| *until > Instant::now());
    map.keys()
        .filter(|(r, _)| r == root)
        .map(|(_, n)| n.clone())
        .collect()
}

/// Names in use: worktree folders the agents and the island keep, the
/// branches they would make, and names held for sessions just started.
pub fn taken_names(root: &str) -> std::collections::HashSet<String> {
    let mut taken = existing_names(root);
    taken.extend(reserved(root));
    taken
}

/// Picks the name and holds it a while, so two sessions started at once
/// don't both take it before either has made its folder.
pub fn reserve_name(custom: Option<&str>, prompt: &str, root: &str) -> String {
    let existing = existing_names(root);
    let mut held = RESERVED.lock().unwrap_or_else(|e| e.into_inner());
    let map = held.get_or_insert_with(HashMap::new);
    map.retain(|_, until| *until > Instant::now());
    let mut taken = existing;
    taken.extend(
        map.keys()
            .filter(|(r, _)| r == root)
            .map(|(_, n)| n.clone()),
    );
    let picked = name(custom, prompt, &taken);
    map.insert((root.to_owned(), picked.clone()), Instant::now() + HOLD);
    picked
}

/// What a branch Openbar made in the folder itself, to commit a session's
/// work on, remembers of it in the repository's own config (#686).
const AGENT: &str = "openbarAgent";

/// Notes on the branch `name`, just made in `folder`'s own checkout, whose
/// work is on it. A worktree is the session's alone, so its branch isn't.
pub fn note_branch(folder: &str, name: &str, agent: Provider) {
    if is_made(folder) || branch(folder).as_deref() != Some(name.trim()) {
        return;
    }
    let setting = format!("branch.{}.{AGENT}", name.trim());
    let _ = git(&["config", &setting, agent.key()], folder, QUICK);
}

/// The agent whose work Openbar committed on the branch checked out at
/// `root`. Another session's commits don't belong on that one.
pub fn branch_agent(root: &str) -> Option<Provider> {
    let setting = format!("branch.{}.{AGENT}", branch(root)?);
    Provider::from_key(&text(git(&["config", "--get", &setting], root, QUICK))?)
}

/// The commit a new worktree starts from: the checkout's own, or, when that
/// is only behind the same branch on the remote, the remote's (#686). Commits
/// never pushed always come along. With an earlier session's branch checked
/// out, the same of the default branch. Without an answer from the remote,
/// what was fetched last counts.
pub fn base(root: &str) -> String {
    const HERE: &str = "HEAD";
    let exists = |name: &str| {
        git(&["rev-parse", "--verify", "--quiet", name], root, QUICK).is_some_and(|o| o.ok)
    };
    let default = || {
        let named = super::finish::default_branch(root);
        let local = |b: &&str| exists(&format!("refs/heads/{b}"));
        named.or_else(|| {
            ["main", "master"]
                .iter()
                .find(|b| local(b))
                .map(|b| (*b).to_owned())
        })
    };
    let (mut here, branch) = match branch(root) {
        None => return HERE.to_owned(),
        Some(own) => match branch_agent(root).and_then(|_| default()) {
            Some(default) => (format!("refs/heads/{default}"), default),
            None => (HERE.to_owned(), own),
        },
    };
    let setting =
        |name: &str| text(git(&["config", "--get", name], root, QUICK)).filter(|v| !v.is_empty());
    let own = |what: &str| setting(&format!("branch.{branch}.{what}"));
    let (remote, theirs) = match (own("remote"), own("merge")) {
        (Some(remote), Some(merge)) => {
            let theirs = merge.strip_prefix("refs/heads/").unwrap_or(&merge);
            (remote, theirs.to_owned())
        }
        _ => ("origin".to_owned(), branch.clone()),
    };
    let there = format!("refs/remotes/{remote}/{theirs}");
    let known = text(git(&["remote"], root, QUICK)).unwrap_or_default();
    if known.lines().any(|r| r == remote) {
        // Nobody is asked for a password: there may be nobody to answer.
        let ssh = setting("core.sshCommand").unwrap_or_else(|| "ssh".to_owned());
        let _ = git_with(
            &["fetch", "--quiet", "--no-tags", &remote, &theirs],
            root,
            Duration::from_secs(5),
            &[
                ("GIT_SSH_COMMAND", &format!("{ssh} -o BatchMode=yes")),
                ("GIT_ASKPASS", ""),
                ("GCM_INTERACTIVE", "never"),
            ],
        );
        // Without a branch of that name here, there is only the remote's.
        let behind = || git(&["merge-base", "--is-ancestor", &here, &there], root, QUICK);
        if exists(&there) && (!exists(&here) || behind().is_some_and(|o| o.ok)) {
            return there;
        }
    }
    if !exists(&here) {
        here = HERE.to_owned();
    }
    here
}

/// The folder new worktrees of the checkout at `root` go in: the main
/// checkout, where Claude Code looks for its own. In a linked one, they would
/// be gone with it.
fn home(root: &str, claude: bool) -> String {
    let asked = &[
        "rev-parse",
        "--path-format=absolute",
        "--git-dir",
        "--git-common-dir",
    ];
    let said = text(git(asked, root, QUICK)).unwrap_or_default();
    let mut lines = said.lines().map(str::trim);
    let (Some(own), Some(common)) = (lines.next(), lines.next()) else {
        return root.to_owned();
    };
    if own == common {
        return root.to_owned();
    }
    match common.strip_suffix("/.git") {
        Some(main) => super::finish::root_of(main).unwrap_or_else(|| root.to_owned()),
        // Of a bare repository, Claude Code takes the repository's own folder.
        None if claude => common.to_owned(),
        None => root.to_owned(),
    }
}

/// Makes `.openbar/worktrees/<name>` on a new branch from `base`. Should
/// another session have taken the name meanwhile, the next free one is used.
/// The worktree's path, or what git said went wrong.
pub fn create(root: &str, name: &str) -> Result<String, String> {
    exclude_worktrees(root);
    let from = commit_of(root, &base(root));
    add(&home(root, false), OWN_FOLDER, BRANCH_PREFIX, name, &from)
}

/// The same where `claude --worktree <name>` looks for it, to open it once
/// it is ready (#639).
pub fn create_for_claude(root: &str, name: &str) -> Result<String, String> {
    exclude_worktrees(root);
    let from = commit_of(root, &base(root));
    let home = home(root, true);
    add(&home, CLAUDE_FOLDER, CLAUDE_BRANCH_PREFIX, name, &from)
}

/// The commit `name` stands for at `root`: `HEAD` is another in each checkout.
fn commit_of(root: &str, name: &str) -> String {
    text(git(
        &["rev-parse", "--verify", "--quiet", name],
        root,
        QUICK,
    ))
    .filter(|c| !c.is_empty())
    .unwrap_or_else(|| name.to_owned())
}

fn add(
    root: &str,
    folder: &str,
    branch_prefix: &str,
    name: &str,
    base: &str,
) -> Result<String, String> {
    let mut name = name.to_owned();
    let mut said = String::new();
    for _ in 0..5 {
        let path = format!("{}/{folder}/{name}", root.trim_end_matches(['/', '\\']));
        let branch = format!("{branch_prefix}{name}");
        let output = git(
            &["worktree", "add", "--no-track", "-b", &branch, &path, base],
            root,
            Duration::from_secs(300),
        );
        match output {
            Some(o) if o.ok => return Ok(native(&path)),
            Some(o) => said = last_line(&o.error),
            None => said.clear(),
        }
        if !(Path::new(&path).exists() || said.contains("already exists")) {
            break;
        }
        let mut taken = taken_names(root);
        taken.insert(name.clone());
        name = unique(&name, &taken);
    }
    Err(said)
}

/// Makes again a worktree that was removed (#162), for a session Recent
/// brings back (#332): on its branch when the branch is still there, else on
/// a new one from `HEAD`. The folder the session works in, or what git said.
pub fn recreate(cwd: &str, branch: Option<&str>) -> Result<String, String> {
    let (Some(folder), Some(name)) = (worktree_folder(cwd), worktree_name(cwd)) else {
        return Err(String::new());
    };
    let root = repository_of(cwd).trim_end_matches(['/', '\\']).to_owned();
    if !Path::new(&root).is_dir() {
        return Err(String::new());
    }
    let own = is_own(cwd);
    exclude_worktrees(&root);
    let branch = branch
        .map(str::trim)
        .filter(|b| !b.is_empty() && *b != "HEAD")
        .map(str::to_owned)
        .unwrap_or_else(|| {
            let prefix = if own {
                BRANCH_PREFIX
            } else {
                CLAUDE_BRANCH_PREFIX
            };
            format!("{prefix}{name}")
        });
    // git still lists a worktree whose folder is gone until it's pruned.
    let _ = git(&["worktree", "prune"], &root, Duration::from_secs(30));
    let known = git(
        &[
            "rev-parse",
            "--verify",
            "--quiet",
            &format!("refs/heads/{branch}"),
        ],
        &root,
        Duration::from_secs(10),
    )
    .is_some_and(|o| o.ok);
    let folder = folder.replace('\\', "/");
    let output = if known {
        git(
            &["worktree", "add", &folder, &branch],
            &root,
            Duration::from_secs(300),
        )
    } else {
        git(
            &["worktree", "add", "-b", &branch, &folder, "HEAD"],
            &root,
            Duration::from_secs(300),
        )
    };
    match output {
        Some(o) if o.ok => Ok(cwd.to_owned()),
        Some(o) => Err(last_line(&o.error)),
        None => Err(String::new()),
    }
}

/// Keeps worktrees out of `git status` without touching any file the
/// repository shares.
pub fn exclude_worktrees(root: &str) {
    let Some(common) = text(git(
        &["rev-parse", "--path-format=absolute", "--git-common-dir"],
        root,
        QUICK,
    ))
    .filter(|c| !c.is_empty()) else {
        return;
    };
    let info = Path::new(&common).join("info");
    let file = info.join("exclude");
    // The person's own lines stay as they are, whatever encoding they are in.
    let there = match std::fs::read(&file) {
        Ok(there) => there,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Vec::new(),
        Err(_) => return,
    };
    let said = String::from_utf8_lossy(&there);
    let missing: Vec<_> = EXCLUDED
        .into_iter()
        .filter(|line| !said.lines().any(|l| l.trim() == *line))
        .collect();
    if missing.is_empty() {
        return;
    }
    let start = if there.is_empty() || there.ends_with(b"\n") {
        ""
    } else {
        "\n"
    };
    let _ = std::fs::create_dir_all(&info);
    let more = format!("{start}{}\n", missing.join("\n"));
    let file = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&file);
    let _ = file.and_then(|mut file| std::io::Write::write_all(&mut file, more.as_bytes()));
}

/// How removing a session or its worktree went, as the page reads it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum Removal {
    Done,
    /// Its worktree has changes found nowhere else; nothing was removed.
    Unsaved,
    Failed {
        message: String,
    },
}

/// Removes a worktree the island made. One with changes stays unless
/// `force` says to lose them. Its branch is kept, so commits on it never go
/// with it.
pub fn remove(path: &str, force: bool) -> Removal {
    if !is_own(path) {
        return Removal::Failed {
            message: String::new(),
        };
    }
    remove_made(path, force)
}

/// Whether the island or Claude Code made the worktree `cwd` is in.
pub fn is_made(cwd: &str) -> bool {
    is_own(cwd)
        || cwd
            .replace('\\', "/")
            .to_ascii_lowercase()
            .contains("/.claude/worktrees/")
}

/// The same for one Claude Code made too, once its work is merged (#618).
pub fn remove_made(path: &str, force: bool) -> Removal {
    let failed = |message: String| Removal::Failed { message };
    let (true, Some(folder)) = (is_made(path), worktree_folder(path)) else {
        return failed(String::new());
    };
    let root = repository_of(&folder).to_owned();
    if !Path::new(&folder).exists() {
        let _ = git(&["worktree", "prune"], &root, QUICK);
        return Removal::Done;
    }
    let unsaved = || {
        text(git(
            &["status", "--porcelain", "--untracked-files=normal"],
            &folder,
            QUICK,
        ))
        .is_some_and(|c| !c.is_empty())
    };
    if !force && unsaved() {
        return Removal::Unsaved;
    }
    let mut arguments = vec!["worktree", "remove"];
    if force {
        arguments.push("--force");
    }
    arguments.push(&folder);
    let output = git(&arguments, &root, Duration::from_secs(60));
    let _ = git(&["worktree", "prune"], &root, QUICK);
    match output {
        Some(o) if o.ok => Removal::Done,
        Some(o) => failed(last_line(&o.error)),
        None => failed(String::new()),
    }
}

/// The commit a worktree is at.
pub fn head(folder: &str) -> Option<String> {
    text(git(&["rev-parse", "--verify", "HEAD"], folder, QUICK)).filter(|c| !c.is_empty())
}

/// Takes back a worktree whose session never started (#639), and its branch
/// while that is still at `base`. One whose tracked files or new files
/// changed stays, as those are nowhere else.
pub fn take_back(path: &str, base: &str) -> bool {
    let Some(name) = worktree_name(path) else {
        return false;
    };
    // Only the worktree itself, never one that has this one somewhere in it.
    if worktree_folder(path).is_none_or(|made| comparable(&made) != comparable(path)) {
        return false;
    }
    // On a detached `HEAD`, commits may be nowhere else.
    if !Path::new(path).is_dir() || branch(path).is_none() {
        return false;
    }
    let root = repository_of(path).to_owned();
    if remove_made(path, false) != Removal::Done {
        return false;
    }
    if base.is_empty() {
        return true;
    }
    // The branch made with it, not one the setup command switched to.
    let prefix = if is_own(path) {
        BRANCH_PREFIX
    } else {
        CLAUDE_BRANCH_PREFIX
    };
    let branch = format!("{prefix}{name}");
    let _ = git(
        &["update-ref", "-d", &format!("refs/heads/{branch}"), base],
        &root,
        QUICK,
    );
    true
}

/// What `claude rm` said when it kept a session's worktree: the value its
/// `--discard-unpushed` takes to lose the changes anyway, when it gives one.
/// None when it kept nothing.
pub fn claude_kept(said: &str) -> Option<Option<String>> {
    if !said.contains("its worktree is still at") {
        return None;
    }
    let Some(at) = said.find("--discard-unpushed ") else {
        return Some(None);
    };
    let value: String = said[at + "--discard-unpushed ".len()..]
        .chars()
        .take_while(|c| !c.is_whitespace() && *c != '\'' && *c != '"')
        .collect();
    Some((!value.is_empty()).then_some(value))
}

/// `claude rm` on a background session, given the arguments after the job.
/// A worktree with changes found nowhere else keeps the session unless
/// `anyway` says to lose them: uncommitted changes are dropped first, as
/// `claude rm` has no flag for them, then unpushed commits go with the
/// `--discard-unpushed` it names.
pub fn remove_claude_job(
    mut run: impl FnMut(&[String]) -> Option<Output>,
    cwd: &str,
    anyway: bool,
    discard: impl Fn(&str) -> bool,
) -> Removal {
    // It says what it kept on standard output.
    let said = |o: &Output| {
        let out = String::from_utf8_lossy(&o.out);
        [out.trim(), o.error.trim()]
            .into_iter()
            .filter(|t| !t.is_empty())
            .collect::<Vec<_>>()
            .join("\n")
    };
    let kept_by = |output: &Option<Output>| {
        output
            .as_ref()
            .filter(|o| !o.ok)
            .and_then(|o| claude_kept(&said(o)))
    };
    let mut output = run(&[]);
    let mut kept = kept_by(&output);
    if anyway && kept.is_some() {
        if matches!(kept, Some(None)) && worktree_folder(cwd).is_some_and(|folder| discard(&folder))
        {
            output = run(&[]);
            kept = kept_by(&output);
        }
        if let Some(Some(flag)) = kept.clone() {
            output = run(&["--discard-unpushed".to_owned(), flag]);
            kept = kept_by(&output);
        }
    }
    if kept.is_some() {
        return Removal::Unsaved;
    }
    match output {
        Some(o) if o.ok => Removal::Done,
        Some(o) if !said(&o).is_empty() => Removal::Failed {
            message: last_line(&said(&o)),
        },
        _ => Removal::Failed {
            message: "unavailable".to_owned(),
        },
    }
}

/// Drops a worktree's uncommitted changes, which `claude rm` has no flag
/// for, once the person has said to lose them.
pub fn discard_changes(folder: &str) -> bool {
    git(&["reset", "--hard", "-q"], folder, QUICK).is_some_and(|o| o.ok)
        && git(&["clean", "-fdq"], folder, QUICK).is_some_and(|o| o.ok)
}

/// The branch a worktree is on; None on a detached `HEAD`.
pub fn branch(folder: &str) -> Option<String> {
    text(git(
        &["symbolic-ref", "--quiet", "--short", "HEAD"],
        folder,
        QUICK,
    ))
    .filter(|b| !b.is_empty())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    fn set(names: &[&str]) -> HashSet<String> {
        names.iter().map(|n| (*n).to_owned()).collect()
    }

    #[test]
    fn names() {
        assert_eq!(slug("Fix the login bug!", SLUG_LIMIT), "fix-the-login-bug");
        assert_eq!(
            slug("  Zażółć gęślą jaźń  ", SLUG_LIMIT),
            "zazolc-gesla-jazn"
        );
        assert_eq!(slug("Straße Øre", SLUG_LIMIT), "strasse-ore");
        assert_eq!(slug("日本語だけ", SLUG_LIMIT), "");
        assert_eq!(
            slug(
                "Please refactor the payments worker so retries back off exponentially",
                SLUG_LIMIT
            ),
            "please-refactor-the-payments-worker-so"
        );
        assert_eq!(slug(&"a".repeat(60), SLUG_LIMIT).len(), 40);
        assert_eq!(slug("--rm -rf /", SLUG_LIMIT), "rm-rf");
        assert_eq!(unique("fix", &set(&[])), "fix");
        assert_eq!(unique("fix", &set(&["fix", "fix-2"])), "fix-3");
        assert_eq!(name(None, "Fix login", &set(&["fix-login"])), "fix-login-2");
        assert_eq!(name(Some("My Branch"), "Fix login", &set(&[])), "my-branch");
        assert_eq!(name(Some("  "), "", &set(&[])), "session");
        assert_eq!(name(Some("!!!"), "日本", &set(&["session"])), "session-2");
    }

    #[test]
    fn paths() {
        assert_eq!(
            repository_of("/Users/me/app/.claude/worktrees/fix"),
            "/Users/me/app"
        );
        assert_eq!(
            repository_of(r"C:\code\app\.openbar\worktrees\fix\web"),
            r"C:\code\app"
        );
        assert_eq!(
            repository_of("C:/code/app/.gemini/worktrees/x"),
            "C:/code/app"
        );
        assert_eq!(repository_of(r"C:\code\app"), r"C:\code\app");
        assert_eq!(
            worktree_name(r"C:\code\app\.openbar\worktrees\fix-login\web").as_deref(),
            Some("fix-login")
        );
        assert_eq!(
            worktree_name("/r/.claude/worktrees/fix").as_deref(),
            Some("fix")
        );
        assert_eq!(worktree_name("/r/.openbar/worktrees/"), None);
        assert_eq!(worktree_name(r"C:\code\app"), None);
        assert_eq!(
            worktree_folder(r"C:\r\.openbar\worktrees\fix\web\src").as_deref(),
            Some(r"C:\r\.openbar\worktrees\fix")
        );
        assert!(is_own(r"C:\r\.openbar\worktrees\fix"));
        assert!(!is_own(r"C:\r\.claude\worktrees\fix"));
        assert_eq!(
            inside("/r/.openbar/worktrees/a", "/r", "/r"),
            native("/r/.openbar/worktrees/a")
        );
        assert_eq!(
            inside("/r/.openbar/worktrees/a", "/rest", "/r"),
            native("/r/.openbar/worktrees/a")
        );
        assert_eq!(
            inside("C:/r/.openbar/worktrees/a", r"\\?\C:\r\web", "C:/r"),
            native("C:/r/.openbar/worktrees/a/web")
        );
    }

    #[test]
    fn claude_rm_keeping_a_worktree() {
        let unsaved = "kept f9db0992 — its worktree is still at “C:\\r\\.claude\\worktrees\\wt”\n  The worktree has uncommitted changes. Deleting it would lose them.";
        assert_eq!(claude_kept(unsaved), Some(None));
        let unpushed = "kept f9db0992 — its worktree is still at “/r”\n  push them and run 'claude rm f9db0992' again, or discard the worktree and its commits: claude rm f9db0992 --discard-unpushed e2e9c7e5@ab7ce624";
        assert_eq!(
            claude_kept(unpushed),
            Some(Some("e2e9c7e5@ab7ce624".to_owned()))
        );
        assert_eq!(claude_kept("removed f9db0992"), None);
    }

    #[test]
    fn removing_a_claude_session_with_a_worktree() {
        let unsaved = "kept f9db0992 — its worktree is still at “C:\\r”\n  The worktree has uncommitted changes. Deleting it would lose them.";
        let unpushed = "kept f9db0992 — its worktree is still at “C:\\r”\n  discard the worktree and its commits: claude rm f9db0992 --discard-unpushed e2e9@ab7c";
        let removal = |answers: &[Option<&str>], anyway: bool, discards: bool| {
            let mut answers: Vec<Option<String>> =
                answers.iter().map(|a| a.map(str::to_owned)).collect();
            answers.reverse();
            let mut calls: Vec<Vec<String>> = Vec::new();
            let discarded = std::cell::RefCell::new(Vec::new());
            let outcome = remove_claude_job(
                |arguments| {
                    calls.push(arguments.to_vec());
                    let said = answers.pop().flatten();
                    // Claude Code 2.1.318 prints what it kept on standard output.
                    Some(Output {
                        ok: said.is_none(),
                        out: said.unwrap_or_default().into_bytes(),
                        error: String::new(),
                    })
                },
                r"C:\r\.claude\worktrees\w\src",
                anyway,
                |folder: &str| {
                    discarded.borrow_mut().push(folder.to_owned());
                    discards
                },
            );
            (outcome, calls, discarded.into_inner())
        };
        assert_eq!(removal(&[None], false, true).0, Removal::Done);
        let asked = removal(&[Some(unsaved)], false, true);
        assert_eq!(asked.0, Removal::Unsaved);
        assert!(asked.2.is_empty());
        let dropped = removal(&[Some(unsaved), None], true, true);
        assert_eq!(dropped.0, Removal::Done);
        assert_eq!(dropped.2, vec![r"C:\r\.claude\worktrees\w".to_owned()]);
        let both = removal(&[Some(unsaved), Some(unpushed), None], true, true);
        assert_eq!(both.0, Removal::Done);
        assert_eq!(
            both.1.last().unwrap(),
            &vec!["--discard-unpushed".to_owned(), "e2e9@ab7c".to_owned()]
        );
        assert_eq!(removal(&[Some(unsaved)], true, false).0, Removal::Unsaved);
        assert_eq!(
            removal(&[Some("no such session")], true, true).0,
            Removal::Failed {
                message: "no such session".to_owned()
            }
        );
    }

    #[test]
    fn a_real_repository() {
        if git_executable().is_none() {
            return;
        }
        let base = std::env::temp_dir().join(format!("openbar-worktree-{}", std::process::id()));
        let root = base.join("repo");
        std::fs::create_dir_all(root.join("web")).unwrap();
        let root_text = root.to_string_lossy().into_owned();
        let run = |args: &[&str]| {
            let mut all = vec!["-c", "user.name=t", "-c", "user.email=t@t"];
            all.extend_from_slice(args);
            git(&all, &root_text, QUICK)
        };
        std::fs::write(root.join("web/a.txt"), "one\n").unwrap();
        run(&["init", "-q", "-b", "main"]);
        run(&["add", "."]);
        run(&["commit", "-qm", "init"]);
        let real = super::super::finish::root_of(&root.join("web").to_string_lossy())
            .expect("a folder in the repository is in it");
        std::fs::write(root.join("web/a.txt"), "two\n").unwrap();

        let first = reserve_name(None, "Fix login", &real);
        let second = reserve_name(None, "Fix login", &real);
        assert_eq!(
            (first.as_str(), second.as_str()),
            ("fix-login", "fix-login-2")
        );
        let path = create(&real, &first).expect("the worktree is made");
        assert!(
            path.replace('\\', "/")
                .ends_with("/.openbar/worktrees/fix-login")
        );
        assert_eq!(
            std::fs::read_to_string(Path::new(&path).join("web/a.txt"))
                .unwrap()
                .trim(),
            "one"
        );
        assert_eq!(branch(&path).as_deref(), Some("openbar/fix-login"));
        let listed = text(git(&["status", "--porcelain"], &real, QUICK)).unwrap_or_default();
        assert!(!listed.contains(".openbar"), "{listed}");
        exclude_worktrees(&real);
        let exclude = std::fs::read_to_string(Path::new(&real).join(".git/info/exclude")).unwrap();
        assert_eq!(exclude.matches("/.openbar/").count(), 1);
        // The person's own lines stay, in whatever encoding they are.
        let file = root.join(".git/info/exclude");
        std::fs::write(&file, b"# caf\xe9").unwrap();
        exclude_worktrees(&real);
        let said = std::fs::read(&file).unwrap();
        assert!(said.starts_with(b"# caf\xe9\n/.openbar/\n"));
        let claudes = create_for_claude(&real, "claudes").unwrap();
        let listed = text(git(&["status", "--porcelain"], &real, QUICK)).unwrap_or_default();
        assert!(!listed.contains(".claude"), "{listed}");
        assert!(take_back(&claudes, &head(&claudes).unwrap()));
        let again = create(&real, &first).expect("a taken name still gets a worktree");
        assert!(again.ends_with("fix-login-3"), "{again}");

        std::fs::write(Path::new(&path).join("web/a.txt"), "edit\n").unwrap();
        let deeper = format!("{path}/web");
        assert_eq!(remove(&deeper, false), Removal::Unsaved);
        assert!(Path::new(&path).exists());
        assert_eq!(remove(&deeper, true), Removal::Done);
        assert!(!Path::new(&path).exists());
        let branches =
            text(git(&["branch", "--list", "openbar/*"], &real, QUICK)).unwrap_or_default();
        assert!(branches.contains("openbar/fix-login"));
        // Recent brings the removed worktree back on its kept branch (#332),
        // the folder inside it included.
        assert_eq!(recreate(&deeper, None), Ok(deeper.clone()));
        assert!(Path::new(&deeper).is_dir());
        assert_eq!(branch(&path).as_deref(), Some("openbar/fix-login"));
        assert!(
            recreate(&deeper, None).is_err(),
            "a worktree that's there isn't made twice"
        );
        // A Claude Code worktree whose branch went with it starts from HEAD.
        let claude = format!("{real}/.claude/worktrees/promo");
        assert_eq!(recreate(&claude, None), Ok(claude.clone()));
        assert_eq!(branch(&claude).as_deref(), Some("worktree-promo"));
        assert!(recreate("/not/a/worktree", None).is_err());
        assert_eq!(remove(&again, false), Removal::Done);
        assert_eq!(remove(&again, false), Removal::Done);
        assert_eq!(
            remove(&format!("{real}/.claude/worktrees/x"), true),
            Removal::Failed {
                message: String::new()
            }
        );
        let _ = std::fs::remove_dir_all(&base);
    }
}
