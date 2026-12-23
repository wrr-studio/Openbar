// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! /diff (#497): a session's uncommitted work against its last commit,
//! staged, unstaged and new files alike, read through a copy of the index
//! so the real one is never touched. Short, it shows under its summary;
//! longer, it goes as a file. Kept in step with PhoneDiff in
//! PhoneFiles.swift (phone_cases.json "diff").

use super::messages::escape;
use crate::sessions::background::Output;
use std::time::Duration;

#[derive(Clone, Debug, PartialEq)]
pub struct File {
    /// None for a binary file.
    pub added: Option<u64>,
    pub deleted: Option<u64>,
    pub path: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Changes {
    pub project: String,
    pub files: Vec<File>,
    pub patch: String,
    /// New files kept out for being hidden or named like a secret.
    pub left_out: usize,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Problem {
    NoGit,
    NotRepo,
    NoChanges,
    Failed,
}

/// What shows inline at most; more goes as a file.
pub const INLINE_FILES: usize = 3;
pub const INLINE_CHARACTERS: usize = 3000;
/// The biggest diff sent as a file.
pub const FILE_LIMIT: usize = 10_000_000;
/// The files a summary lists by name: the rest are counted, so it stays one
/// short message well under Telegram's 4096 characters.
pub const LISTED: usize = 10;
/// The longest path a summary shows; a longer one keeps its end.
pub const PATH_LIMIT: usize = 100;

/// A path no longer than PATH_LIMIT: a long one keeps its end, which names
/// the file. As on the Mac (PhoneDiff.shortened).
pub fn shortened(path: &str) -> String {
    if path.encode_utf16().count() <= PATH_LIMIT {
        return path.to_owned();
    }
    let mut kept: Vec<char> = Vec::new();
    let mut used = 0;
    for c in path.chars().rev() {
        let size = c.len_utf16();
        if used + size > PATH_LIMIT - 1 {
            break;
        }
        used += size;
        kept.push(c);
    }
    kept.reverse();
    format!("…{}", kept.into_iter().collect::<String>())
}
/// Telegram takes 4096 characters; as the rest of the bridge's messages.
const MESSAGE_LIMIT: usize = 3600;

/// The changes in the git checkout `folder` is in.
pub fn collect(folder: &str) -> Result<Changes, Problem> {
    if crate::sessions::worktree::git_executable().is_none() {
        return Err(Problem::NoGit);
    }
    collect_with(folder, |arguments, extra| {
        crate::sessions::worktree::git_with(arguments, folder, Duration::from_secs(30), extra)
    })
}

/// The same, git run by `run` (its arguments, more of its environment).
pub fn collect_with(
    _folder: &str,
    run: impl Fn(&[&str], &[(&str, &str)]) -> Option<Output>,
) -> Result<Changes, Problem> {
    let text = |output: Option<Output>| {
        output
            .filter(|o| o.ok)
            .map(|o| String::from_utf8_lossy(&o.out).trim().to_owned())
    };
    let top = run(&["rev-parse", "--show-toplevel"], &[]).ok_or(Problem::Failed)?;
    let root = text(Some(top))
        .filter(|r| !r.is_empty())
        .ok_or(Problem::NotRepo)?;
    // The whole checkout, wherever in it the session works.
    let git = |arguments: &[&str], extra: &[(&str, &str)]| {
        let mut all = vec!["-C", root.as_str()];
        all.extend_from_slice(arguments);
        run(&all, extra)
    };
    // A copy of the index, so new files can join it without the real one changing.
    let real = text(git(
        &["rev-parse", "--path-format=absolute", "--git-path", "index"],
        &[],
    ))
    .or_else(|| {
        text(git(&["rev-parse", "--git-path", "index"], &[])).map(|p| {
            if std::path::Path::new(&p).is_absolute() {
                p
            } else {
                format!("{root}/{p}")
            }
        })
    });
    let copy = std::env::temp_dir().join(format!(
        "openbar-diff-{}-{}.index",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    ));
    struct Gone(std::path::PathBuf);
    impl Drop for Gone {
        fn drop(&mut self) {
            let _ = std::fs::remove_file(&self.0);
            let mut lock = self.0.clone().into_os_string();
            lock.push(".lock");
            let _ = std::fs::remove_file(lock);
        }
    }
    let _gone = Gone(copy.clone());
    if let Some(real) = real.filter(|r| std::path::Path::new(r).exists()) {
        std::fs::copy(&real, &copy).map_err(|_| Problem::Failed)?;
        // git looks closer at files as new as the index: a copy with a newer
        // time hides a change made in the same second.
        let time = std::fs::metadata(&real).and_then(|m| m.modified());
        if let (Ok(time), Ok(file)) = (time, std::fs::File::options().write(true).open(&copy)) {
            let _ = file.set_modified(time);
        }
    }
    let copy = copy.to_string_lossy().into_owned();
    let index = [("GIT_INDEX_FILE", copy.as_str())];
    // Nothing the checkout's settings name runs: no fsmonitor, no external diff, no textconv.
    let safe = ["-c", "core.fsmonitor=false", "-c", "core.quotepath=false"];
    fn with<'a>(safe: &[&'a str], more: &[&'a str]) -> Vec<&'a str> {
        safe.iter().chain(more.iter()).copied().collect()
    }
    // New files join it, but not hidden or secret-looking ones (a .env
    // nobody ignored, say): those stay on the computer.
    let others = git(
        &with(&safe, &["ls-files", "--others", "--exclude-standard", "-z"]),
        &[],
    )
    .filter(|o| o.ok)
    .ok_or(Problem::Failed)?;
    let untracked: Vec<String> = others
        .out
        .split(|&b| b == 0)
        .filter(|p| !p.is_empty())
        .map(|p| String::from_utf8_lossy(p).into_owned())
        .collect();
    let joining: Vec<&str> = untracked
        .iter()
        .map(String::as_str)
        .filter(|p| !super::files::is_private(p))
        .collect();
    let left_out = untracked.len() - joining.len();
    if !joining.is_empty() {
        let list = format!("{copy}.paths");
        let _list_gone = Gone(std::path::PathBuf::from(&list));
        std::fs::write(&list, joining.join("\0")).map_err(|_| Problem::Failed)?;
        let from = format!("--pathspec-from-file={list}");
        // Their names as they are: no pathspec magic in a file's name.
        let adding = [
            ("GIT_INDEX_FILE", copy.as_str()),
            ("GIT_LITERAL_PATHSPECS", "1"),
        ];
        // `--sparse`, for a sparse checkout's new files outside its cone
        // (refused without it); a git too old for it tries without; and if
        // they still can't join, the rest of the changes show all the same.
        let _ = [&["add", "-N", "--sparse"][..], &["add", "-N"][..]]
            .iter()
            .any(|add| {
                let mut arguments = add.to_vec();
                arguments.extend([from.as_str(), "--pathspec-file-nul"]);
                git(&with(&safe, &arguments), &adding).is_some_and(|o| o.ok)
            });
    }
    let head = text(git(&["rev-parse", "--verify", "-q", "HEAD^{commit}"], &[]));
    // A checkout with no commit yet: everything is new, against the empty tree.
    let base = head
        .or_else(|| text(git(&["hash-object", "-t", "tree", "--stdin"], &[])))
        .filter(|b| !b.is_empty())
        .ok_or(Problem::Failed)?;
    let options = ["diff", "-M", "--no-color", "--no-ext-diff", "--no-textconv"];
    let mut numstat_args: Vec<&str> = options.to_vec();
    numstat_args.extend(["--numstat", "-z", base.as_str()]);
    let mut patch_args: Vec<&str> = options.to_vec();
    patch_args.push(base.as_str());
    let numstat = git(&with(&safe, &numstat_args), &index)
        .filter(|o| o.ok)
        .ok_or(Problem::Failed)?;
    let patch = git(&with(&safe, &patch_args), &index)
        .filter(|o| o.ok)
        .ok_or(Problem::Failed)?;
    let files = parse_numstat(&numstat.out);
    if files.is_empty() {
        return Err(Problem::NoChanges);
    }
    let project = std::path::Path::new(&root)
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| root.clone());
    Ok(Changes {
        project,
        files,
        patch: String::from_utf8_lossy(&patch.out).into_owned(),
        left_out,
    })
}

/// `git diff --numstat -z`: `added\tdeleted\tpath\0`, or for a rename
/// `added\tdeleted\t\0old\0new\0`; `-` for each count of a binary file.
pub fn parse_numstat(raw: &[u8]) -> Vec<File> {
    let fields: Vec<String> = raw
        .split(|&b| b == 0)
        .map(|f| String::from_utf8_lossy(f).into_owned())
        .collect();
    let mut files = Vec::new();
    let mut i = 0;
    while i < fields.len() {
        let field = &fields[i];
        i += 1;
        let parts: Vec<&str> = field.splitn(3, '\t').collect();
        if parts.len() != 3 {
            continue;
        }
        let mut path = parts[2].to_owned();
        if path.is_empty() && i + 1 < fields.len() {
            path = format!("{} → {}", fields[i], fields[i + 1]);
            i += 2;
        }
        if path.is_empty() {
            continue;
        }
        files.push(File {
            added: parts[0].parse().ok(),
            deleted: parts[1].parse().ok(),
            path,
        });
    }
    files
}

// MARK: The message

/// What /diff answers: the message, and the diff as a file when it doesn't
/// show in it (None when it does, or is too big to send).
pub fn message(changes: &Changes) -> (String, Option<Vec<u8>>) {
    let summary = summary(changes);
    if let Some(inline) = inline(changes, &summary) {
        return (inline, None);
    }
    let data = changes.patch.as_bytes();
    if data.len() > FILE_LIMIT {
        let megabytes = ((data.len() as f64) / 1_000_000.0).round().max(1.0) as u64;
        return (format!("{summary}\n\n{}", too_big(megabytes)), None);
    }
    (summary, Some(data.to_vec()))
}

/// `project · 2 files · +14 −3`, then a line a file: `+12 −3 path`,
/// `binary path` for a binary one.
pub fn summary(changes: &Changes) -> String {
    let added: u64 = changes.files.iter().filter_map(|f| f.added).sum();
    let deleted: u64 = changes.files.iter().filter_map(|f| f.deleted).sum();
    let count = if changes.files.len() == 1 {
        "1 file".to_owned()
    } else {
        format!("{} files", changes.files.len())
    };
    let mut lines = vec![format!(
        "<b>{}</b> · {count} · +{added} −{deleted}",
        escape(&changes.project)
    )];
    for file in changes.files.iter().take(LISTED) {
        let counts = match file.added {
            Some(added) => format!("+{added} −{}", file.deleted.unwrap_or(0)),
            None => "binary".to_owned(),
        };
        lines.push(format!("{counts} {}", escape(&shortened(&file.path))));
    }
    if changes.files.len() > LISTED {
        lines.push(format!("… and {} more", changes.files.len() - LISTED));
    }
    match changes.left_out {
        0 => {}
        1 => lines.push("1 hidden or secret-looking new file left out".to_owned()),
        n => lines.push(format!("{n} hidden or secret-looking new files left out")),
    }
    lines.join("\n")
}

fn utf16_len(text: &str) -> usize {
    text.encode_utf16().count()
}

/// The summary with each file's diff under it, when the diff is short.
pub fn inline(changes: &Changes, summary: &str) -> Option<String> {
    if changes.files.len() > INLINE_FILES || utf16_len(&changes.patch) > INLINE_CHARACTERS {
        return None;
    }
    let blocks: Vec<String> = sections(&changes.patch)
        .iter()
        .map(|s| {
            format!(
                "<pre><code class=\"language-diff\">{}</code></pre>",
                escape(s)
            )
        })
        .collect();
    if blocks.is_empty() {
        return None;
    }
    let text = format!("{summary}\n\n{}", blocks.join("\n"));
    (utf16_len(&text) <= MESSAGE_LIMIT).then_some(text)
}

/// Each file's part of a diff, without its `diff --git` and `index` lines:
/// its `---`/`+++` lines name it.
pub fn sections(patch: &str) -> Vec<String> {
    let mut sections: Vec<Vec<&str>> = Vec::new();
    let mut header = false;
    for line in patch.split('\n') {
        if line.starts_with("diff --git ") {
            sections.push(Vec::new());
            header = true;
            continue;
        }
        let Some(current) = sections.last_mut() else {
            continue;
        };
        if header && line.starts_with("index ") {
            continue;
        }
        if line.starts_with("@@") {
            header = false;
        }
        current.push(line);
    }
    sections
        .into_iter()
        .map(|s| s.join("\n").trim_matches('\n').to_owned())
        .filter(|s| !s.is_empty())
        .collect()
}

/// The file's name: the project's, with nothing a file name can't hold.
pub fn file_name(project: &str) -> String {
    let kept: String = project
        .chars()
        .filter(|c| c.is_alphanumeric() || "-_.".contains(*c))
        .collect();
    let name = kept.trim_matches('.');
    format!("{}.diff", if name.is_empty() { "changes" } else { name })
}

// MARK: What it says

pub const WHERE: &str =
    "Write /diff in a session’s thread, or reply to one of its messages with it.";
pub const HIDDEN: &str = "Diffs from the phone are off while Don’t send code is on.";
pub const NO_GIT: &str = "Git isn’t installed on this computer.";

pub fn remote(name: &str) -> String {
    format!(
        "{} runs on another computer. Look at its changes there.",
        escape(name)
    )
}

pub fn too_big(megabytes: u64) -> String {
    format!("The diff is too big to send ({megabytes} MB).")
}

pub fn said(problem: Problem, name: &str) -> String {
    match problem {
        Problem::NoGit => NO_GIT.to_owned(),
        Problem::NotRepo => format!("{}’s folder isn’t a git repository.", escape(name)),
        Problem::NoChanges => format!("{} has no uncommitted changes.", escape(name)),
        Problem::Failed => format!("Couldn’t read the changes of {}.", escape(name)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;
    use std::process::{Command, Stdio};

    fn cases() -> Value {
        let all: Value = serde_json::from_str(include_str!("phone_cases.json")).unwrap();
        all["diff"].clone()
    }

    fn file(row: &Value) -> File {
        File {
            added: row[0].as_u64(),
            deleted: row[1].as_u64(),
            path: row[2].as_str().unwrap().to_owned(),
        }
    }

    #[test]
    fn messages_numstat_and_names_as_on_the_mac() {
        let cases = cases();
        for case in cases["messages"].as_array().unwrap() {
            let changes = Changes {
                project: case["project"].as_str().unwrap().to_owned(),
                files: case["files"].as_array().unwrap().iter().map(file).collect(),
                patch: case["patch"].as_str().unwrap().to_owned(),
                left_out: case["leftOut"].as_u64().unwrap_or(0) as usize,
            };
            let (text, data) = message(&changes);
            assert_eq!(
                Some(text.as_str()),
                case["expect"]["text"].as_str(),
                "{}",
                case["name"]
            );
            assert_eq!(
                data.is_some(),
                case["expect"]["file"].as_bool().unwrap(),
                "{}",
                case["name"]
            );
            if let Some(data) = data {
                assert_eq!(
                    data,
                    changes.patch.as_bytes(),
                    "the file is the diff itself"
                );
            }
        }
        for case in cases["numstat"].as_array().unwrap() {
            let raw = case["raw"].as_str().unwrap();
            let expect: Vec<File> = case["expect"]
                .as_array()
                .unwrap()
                .iter()
                .map(file)
                .collect();
            assert_eq!(parse_numstat(raw.as_bytes()), expect);
        }
        for case in cases["private"].as_array().unwrap() {
            let path = case["path"].as_str().unwrap();
            assert_eq!(
                Some(super::super::files::is_private(path)),
                case["expect"].as_bool(),
                "kept out of /diff: {path}"
            );
        }
        for case in cases["names"].as_array().unwrap() {
            assert_eq!(
                Some(file_name(case["project"].as_str().unwrap()).as_str()),
                case["expect"].as_str()
            );
        }
    }

    #[test]
    fn a_summary_of_many_long_paths_stays_one_message() {
        let files: Vec<File> = (0..30)
            .map(|i| File {
                added: Some(1),
                deleted: Some(0),
                path: format!(
                    "src/main/java/com/example/billing/invoices/service/{}/InvoiceServiceImpl{i:02}.java",
                    "deep/".repeat(40)
                ),
            })
            .collect();
        let changes = Changes {
            project: "repo".into(),
            files,
            patch: "x".repeat(10),
            left_out: 3,
        };
        let text = summary(&changes);
        assert!(
            text.encode_utf16().count() <= MESSAGE_LIMIT,
            "{}",
            text.len()
        );
        assert_eq!(
            text.lines().filter(|l| l.starts_with("+1 −0 …")).count(),
            LISTED
        );
        assert!(text.contains("… and 20 more"));
        assert!(
            text.lines()
                .all(|l| l.encode_utf16().count() <= PATH_LIMIT + 20)
        );
        assert_eq!(shortened("short/path.rs"), "short/path.rs");
    }

    #[test]
    fn too_big_for_a_file() {
        let changes = Changes {
            project: "web".into(),
            files: vec![File {
                added: Some(1),
                deleted: Some(0),
                path: "big.txt".into(),
            }],
            patch: "x".repeat(FILE_LIMIT + 1),
            left_out: 0,
        };
        let (text, data) = message(&changes);
        assert!(data.is_none());
        assert!(
            text.ends_with("The diff is too big to send (10 MB)."),
            "{text}"
        );
    }

    /// A folder of its own under the temp folder, gone when dropped.
    struct Scratch(std::path::PathBuf);
    impl Drop for Scratch {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    /// git as /diff runs it, and in the same way for setting things up.
    fn runner(folder: std::path::PathBuf) -> impl Fn(&[&str], &[(&str, &str)]) -> Option<Output> {
        move |arguments: &[&str], extra: &[(&str, &str)]| {
            let git = crate::sessions::worktree::git_executable()?;
            let out = Command::new(git)
                .arg("-C")
                .arg(&folder)
                .args(arguments)
                .env("GIT_TERMINAL_PROMPT", "0")
                .env("GIT_OPTIONAL_LOCKS", "0")
                .env("GIT_CONFIG_NOSYSTEM", "1")
                .env("GIT_AUTHOR_NAME", "t")
                .env("GIT_AUTHOR_EMAIL", "t@t")
                .env("GIT_COMMITTER_NAME", "t")
                .env("GIT_COMMITTER_EMAIL", "t@t")
                .envs(extra.iter().copied())
                .stdin(Stdio::null())
                .output()
                .ok()?;
            Some(Output {
                ok: out.status.success(),
                out: out.stdout,
                error: String::from_utf8_lossy(&out.stderr).trim().to_owned(),
            })
        }
    }

    #[test]
    fn real_checkouts() {
        if crate::sessions::worktree::git_executable().is_none() {
            panic!("git is needed for this test");
        }
        let base = std::env::temp_dir().join(format!(
            "openbar-diff-test-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let repo = base.join("web");
        std::fs::create_dir_all(repo.join("src")).unwrap();
        let _scratch = Scratch(base.clone());
        let git = runner(repo.clone());
        let sh = |args: &[&str]| String::from_utf8_lossy(&git(args, &[]).unwrap().out).into_owned();
        let write = |name: &str, text: &[u8]| std::fs::write(repo.join(name), text).unwrap();
        let folder = repo.to_string_lossy().into_owned();

        assert_eq!(
            collect_with(&folder, &git),
            Err(Problem::NotRepo),
            "a folder outside git"
        );
        sh(&["init", "-q"]);
        write("a.txt", b"one\n");
        let unborn = collect_with(&folder, &git).expect("no commit yet: everything is new");
        assert_eq!(
            unborn.files,
            vec![File {
                added: Some(1),
                deleted: Some(0),
                path: "a.txt".into()
            }]
        );
        write("gone.txt", b"bye\n");
        write("old.txt", b"keep this line\nand this one\nand a third\n");
        write("blob.bin", &[0, 1, 2, 3, 255]);
        write(".gitignore", b"ignored.log\n");
        sh(&["add", "-A"]);
        sh(&["commit", "-q", "-m", "first"]);
        assert_eq!(
            collect_with(&folder, &git),
            Err(Problem::NoChanges),
            "nothing changed"
        );

        write("a.txt", b"one\ntwo\n");
        sh(&["add", "a.txt"]);
        write("a.txt", b"one\ntwo\nthree\n");
        write("src/new.rs", b"let x = 1 < 2;\n");
        sh(&["rm", "-q", "gone.txt"]);
        sh(&["mv", "old.txt", "moved.txt"]);
        write("blob.bin", &[0, 9, 9, 255, 1]);
        write("ignored.log", b"noise\n");
        write(".env", b"SECRET=1\n");
        std::fs::create_dir_all(repo.join("secrets")).unwrap();
        write("secrets/prod.txt", b"hunter2\n");
        let status = sh(&["status", "--porcelain"]);
        let index = repo.join(".git").join("index");
        let before = std::fs::read(&index).unwrap();
        let sub = repo.join("src");
        let changes =
            collect_with(&sub.to_string_lossy(), runner(sub.clone())).expect("from a subfolder");
        let paths: Vec<&str> = changes.files.iter().map(|f| f.path.as_str()).collect();
        assert_eq!(changes.project, "web");
        for expected in [
            "a.txt",
            "src/new.rs",
            "gone.txt",
            "old.txt → moved.txt",
            "blob.bin",
        ] {
            assert!(paths.contains(&expected), "{expected} in {paths:?}");
        }
        assert!(!paths.contains(&"ignored.log"), "ignored files stay out");
        assert!(
            !paths.contains(&".env")
                && !paths.contains(&"secrets/prod.txt")
                && changes.left_out == 2
                && !changes.patch.contains("SECRET")
                && !changes.patch.contains("hunter2"),
            "new hidden and secret-looking files stay on the computer: {paths:?}"
        );
        assert_eq!(
            changes
                .files
                .iter()
                .find(|f| f.path == "a.txt")
                .unwrap()
                .added,
            Some(2),
            "staged and unstaged together"
        );
        assert_eq!(
            changes
                .files
                .iter()
                .find(|f| f.path == "blob.bin")
                .unwrap()
                .added,
            None
        );
        assert!(
            changes.patch.contains("+let x = 1 < 2;") && changes.patch.contains("Binary files")
        );
        assert_eq!(
            std::fs::read(&index).unwrap(),
            before,
            "the real index is never touched"
        );
        assert_eq!(
            sh(&["status", "--porcelain"]),
            status,
            "git status reads the same after"
        );
        let (text, data) = message(&changes);
        assert!(
            text.starts_with("<b>web</b> · 5 files")
                && text.ends_with("2 hidden or secret-looking new files left out")
                && data.is_some(),
            "{text}"
        );

        sh(&["commit", "-q", "-a", "-m", "second"]);
        sh(&["add", "-A"]);
        sh(&["commit", "-q", "-m", "third"]);
        let tree = base.join("web-tree");
        sh(&["worktree", "add", "-q", &tree.to_string_lossy()]);
        std::fs::write(tree.join("tree.md"), "tree only\n").unwrap();
        let in_tree =
            collect_with(&tree.to_string_lossy(), runner(tree.clone())).expect("a worktree");
        assert_eq!(in_tree.project, "web-tree");
        assert_eq!(
            in_tree
                .files
                .iter()
                .map(|f| f.path.as_str())
                .collect::<Vec<_>>(),
            ["tree.md"]
        );

        write("a.txt", b"one\ntwo\nthree\nfour\n");
        let short = collect_with(&folder, &git).expect("a short change");
        let (inline, none) = message(&short);
        assert!(
            none.is_none()
                && inline.contains("<pre><code class=\"language-diff\">")
                && inline.contains("+four"),
            "{inline}"
        );

        let big = "a line of the big file\n".repeat(FILE_LIMIT / 20);
        write("big.txt", big.as_bytes());
        let huge = collect_with(&folder, &git).expect("a huge change");
        let (said, none) = message(&huge);
        assert!(
            none.is_none() && said.contains("too big to send"),
            "past the limit, only the summary"
        );
    }

    #[test]
    fn a_sparse_checkout_with_new_files_outside_its_cone() {
        if crate::sessions::worktree::git_executable().is_none() {
            panic!("git is needed for this test");
        }
        let base = std::env::temp_dir().join(format!(
            "openbar-diff-sparse-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let repo = base.join("mono");
        std::fs::create_dir_all(repo.join("app")).unwrap();
        std::fs::create_dir_all(repo.join("lib")).unwrap();
        let _scratch = Scratch(base.clone());
        let git = runner(repo.clone());
        let sh = |args: &[&str]| {
            let out = git(args, &[]).unwrap();
            assert!(out.ok, "git {args:?}: {}", out.error);
        };
        let write = |name: &str, text: &[u8]| std::fs::write(repo.join(name), text).unwrap();
        sh(&["init", "-q"]);
        write("app/main.rs", b"fn main() {}\n");
        write("lib/lib.rs", b"pub fn x() {}\n");
        sh(&["add", "-A"]);
        sh(&["commit", "-q", "-m", "first"]);
        sh(&["sparse-checkout", "set", "--cone", "app"]);
        // Changed inside the cone, and a new file made outside it by hand.
        write("app/main.rs", b"fn main() { run() }\n");
        std::fs::create_dir_all(repo.join("lib")).unwrap();
        write("lib/new.rs", b"pub fn y() {}\n");
        let changes = collect_with(&repo.to_string_lossy(), &git)
            .expect("a sparse checkout still shows its changes");
        let paths: Vec<&str> = changes.files.iter().map(|f| f.path.as_str()).collect();
        assert!(paths.contains(&"app/main.rs"), "{paths:?}");
        assert!(
            paths.contains(&"lib/new.rs"),
            "new outside the cone too: {paths:?}"
        );
    }
}
