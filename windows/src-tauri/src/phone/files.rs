// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Files an agent sends to the phone (#497): a PDF or a text file it links
//! in Markdown by its absolute path (`[report](/abs/report.pdf)`), from its
//! project's folder or a temp folder, never hidden or secret-looking, at
//! most `MAX_BYTES` each and `MOST` a turn. A path that is only written, not
//! linked, stays a picture's business (`messages::image_paths`). Kept in
//! step with PhoneFiles.swift (phone_cases.json "files").

use std::path::Path;

pub const EXTENSIONS: [&str; 8] = ["pdf", "txt", "log", "md", "csv", "json", "diff", "patch"];
/// What Don't send code keeps on the computer: all but the PDF.
pub const TEXT_EXTENSIONS: [&str; 7] = ["txt", "log", "md", "csv", "json", "diff", "patch"];
pub const MOST: usize = 4;
/// Under what both Telegram (50 MB) and Discord (20 MiB) take from a bot.
pub const MAX_BYTES: u64 = 20_000_000;
/// Words in a folder's or file's name that mark it as holding a secret.
pub const SECRET_WORDS: [&str; 21] = [
    "secret",
    "credential",
    "password",
    "passwd",
    "token",
    "apikey",
    "api_key",
    "api-key",
    "private_key",
    "privatekey",
    "private-key",
    "id_rsa",
    "id_dsa",
    "id_ecdsa",
    "id_ed25519",
    "keystore",
    "keychain",
    "service-account",
    "service_account",
    "serviceaccount",
    "adminsdk",
];
/// Extensions of files that hold keys or certificates.
pub const SECRET_EXTENSIONS: [&str; 8] =
    ["p12", "pfx", "keystore", "jks", "pem", "key", "p8", "ppk"];

/// Whether one part of a path is named like a secret: a word, or a key
/// file's extension.
fn secret_name(part: &str) -> bool {
    let lower = part.to_lowercase();
    SECRET_WORDS.iter().any(|w| lower.contains(w))
        || lower
            .rsplit_once('.')
            .is_some_and(|(_, extension)| SECRET_EXTENSIONS.contains(&extension))
}

/// Why a file doesn't go.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
    Kind,
    Outside,
    Hidden,
    Secret,
    Missing,
    Empty,
    TooBig,
    Code,
}

impl Refusal {
    /// Its name in phone_cases.json, for the tests that read it.
    #[cfg(test)]
    pub fn key(self) -> &'static str {
        match self {
            Refusal::Kind => "kind",
            Refusal::Outside => "outside",
            Refusal::Hidden => "hidden",
            Refusal::Secret => "secret",
            Refusal::Missing => "missing",
            Refusal::Empty => "empty",
            Refusal::TooBig => "tooBig",
            Refusal::Code => "code",
        }
    }
}

// MARK: Finding them

/// The files an agent's words link: Markdown links and images whose address
/// is an absolute path (or a `file://` address) ending in one of
/// `EXTENSIONS`, each once, `MOST` at most. Links shown as code (in
/// backticks or a fenced block) are examples, not files to send.
pub fn paths(text: &str) -> Vec<String> {
    let chars: Vec<char> = uncoded(text).chars().collect();
    let mut found: Vec<String> = Vec::new();
    let mut i = 0;
    while i < chars.len() && found.len() < MOST {
        let Some((address, next)) = (chars[i] == '[').then(|| link(&chars, i)).flatten() else {
            i += 1;
            continue;
        };
        i = next;
        let path = if address
            .get(..5)
            .is_some_and(|scheme| scheme.eq_ignore_ascii_case("file:"))
        {
            match super::messages::file_url_path(&address) {
                Some(path) => path,
                None => continue,
            }
        } else {
            address
        };
        if path.contains("://")
            || !is_absolute(&path)
            || kind(&path).is_none()
            || found.contains(&path)
        {
            continue;
        }
        found.push(path);
    }
    found
}

/// The text with its tilde-fenced and indented code blocks blanked out, line
/// by line: a `~~~` fence (three or more, up to three spaces in) until one as
/// long closes it, or to the end; an indented block (four spaces or a tab)
/// where a blank line or another such line comes before it, as a paragraph's
/// own indented line isn't code. As on the Mac (PhoneFiles.unblocked).
pub fn unblocked(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut fence: Option<usize> = None;
    let mut after_blank = true;
    let mut in_block = false;
    for (number, line) in text.split('\n').enumerate() {
        if number > 0 {
            out.push('\n');
        }
        let blank = " ".repeat(line.chars().count());
        let shallow = line.trim_start_matches(' ');
        let indent = line.chars().count() - shallow.chars().count();
        let opening = if indent <= 3 {
            shallow.chars().take_while(|&c| c == '~').count()
        } else {
            0
        };
        if let Some(length) = fence {
            if opening >= length && shallow.chars().skip(opening).all(char::is_whitespace) {
                fence = None;
            }
            out.push_str(&blank);
            continue;
        }
        if opening >= 3 {
            fence = Some(opening);
            out.push_str(&blank);
            continue;
        }
        let is_blank = line.chars().all(char::is_whitespace);
        if !is_blank
            && (line.starts_with("    ") || line.starts_with('\t'))
            && (after_blank || in_block)
        {
            in_block = true;
            out.push_str(&blank);
            continue;
        }
        if !is_blank {
            in_block = false;
        }
        after_blank = is_blank;
        out.push_str(line);
    }
    out
}

/// The text with what is shown as code blanked out: blocks fenced in
/// backticks or tildes, indented blocks, and spans in backticks, each as many
/// spaces as it was long.
pub fn uncoded(text: &str) -> String {
    let chars: Vec<char> = unblocked(text).chars().collect();
    let mut out = String::with_capacity(text.len());
    let mut i = 0;
    let run_at = |at: usize| chars[at..].iter().take_while(|&&c| c == '`').count();
    while i < chars.len() {
        if chars[i] != '`' {
            out.push(chars[i]);
            i += 1;
            continue;
        }
        let run = run_at(i);
        // The matching run of as many backticks closes it.
        let mut close = i + run;
        let mut end = None;
        while close < chars.len() {
            if chars[close] == '`' {
                let other = run_at(close);
                if other == run {
                    end = Some(close + other);
                    break;
                }
                close += other;
            } else {
                close += 1;
            }
        }
        match end {
            Some(end) => {
                out.extend(std::iter::repeat_n(' ', end - i));
                i = end;
            }
            // An unpaired run: plain text from here on.
            None => {
                out.extend(std::iter::repeat_n(' ', run));
                i += run;
            }
        }
    }
    out
}

/// A Markdown link starting at its `[` (`[label](address)`, the address
/// maybe in angle brackets, maybe followed by a title), on one line: its
/// address, and where the text after it starts.
fn link(chars: &[char], open: usize) -> Option<(String, usize)> {
    let close = open
        + 1
        + chars[open + 1..]
            .iter()
            .position(|&c| matches!(c, ']' | '\n' | '\r'))?;
    if chars[close] != ']' || chars.get(close + 1) != Some(&'(') {
        return None;
    }
    let start = close + 2;
    let (address, after) = if chars.get(start) == Some(&'<') {
        let end = start
            + 1
            + chars[start + 1..]
                .iter()
                .position(|&c| matches!(c, '>' | '<' | '\n' | '\r'))?;
        if chars[end] != '>' {
            return None;
        }
        (chars[start + 1..end].iter().collect::<String>(), end + 1)
    } else {
        let end = start
            + chars[start..]
                .iter()
                .position(|&c| c == ')' || c.is_whitespace())
                .unwrap_or(chars.len() - start);
        (chars[start..end].iter().collect::<String>(), end)
    };
    let end = after
        + chars[after..]
            .iter()
            .position(|&c| matches!(c, ')' | '\n' | '\r'))?;
    (chars[end] == ')').then(|| (address.trim().to_owned(), end + 1))
}

/// `/…`, `C:\…` or `C:/…`, `\\server\…`.
pub fn is_absolute(path: &str) -> bool {
    let bytes = path.as_bytes();
    let drive = bytes.len() > 2
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'\\' || bytes[2] == b'/');
    path.starts_with('/') || path.starts_with("\\\\") || drive
}

/// The extension a file goes by, lowercased, when it's one that goes.
pub fn kind(path: &str) -> Option<&'static str> {
    let name = last_part(path);
    let dot = name.rfind('.')?;
    if dot == 0 {
        return None;
    }
    let ext = name[dot + 1..].to_lowercase();
    EXTENSIONS.iter().copied().find(|e| *e == ext)
}

pub fn mime(path: &str) -> &'static str {
    match kind(path) {
        Some("pdf") => "application/pdf",
        Some("md") => "text/markdown",
        Some("csv") => "text/csv",
        Some("json") => "application/json",
        Some("diff" | "patch") => "text/x-diff",
        _ => "text/plain",
    }
}

// MARK: The rules

/// Whether a file goes, from what is known of it: the path linked, where it
/// really is (links followed), the folders files may come from (each with
/// its links followed too), its size (None: no regular file there), and
/// whether Don't send code is on. `case_insensitive`: folders compare as
/// the Mac's and Windows' disks do.
pub fn refusal(
    requested: &str,
    resolved: &str,
    roots: &[String],
    size: Option<u64>,
    hide_code: bool,
    case_insensitive: bool,
) -> Option<Refusal> {
    let Some(kind) = kind(requested).filter(|k| kind(resolved) == Some(k)) else {
        return Some(Refusal::Kind);
    };
    if hide_code && TEXT_EXTENSIONS.contains(&kind) {
        return Some(Refusal::Code);
    }
    // Where it is, and the same of the path as written when that is in one of the folders too.
    let Some(inside) = relative(resolved, roots, case_insensitive) else {
        return Some(Refusal::Outside);
    };
    let written = relative(requested, roots, case_insensitive).unwrap_or_default();
    let parts: Vec<&String> = inside.iter().chain(written.iter()).collect();
    if parts.iter().any(|p| p.starts_with('.')) {
        return Some(Refusal::Hidden);
    }
    if parts.iter().any(|p| secret_name(p)) {
        return Some(Refusal::Secret);
    }
    match size {
        None => Some(Refusal::Missing),
        Some(0) => Some(Refusal::Empty),
        Some(size) if size > MAX_BYTES => Some(Refusal::TooBig),
        Some(_) => None,
    }
}

/// Whether a path in a checkout is hidden (a part starting with a dot) or
/// named like a secret: the new files /diff leaves out.
pub fn is_private(path: &str) -> bool {
    normalized(path)
        .split('/')
        .any(|part| part.starts_with('.') || secret_name(part))
}

/// Whether a picture is hidden or named like a secret, as written or where
/// it really is. The folders the project itself is in don't count: a
/// checkout under `.claude/worktrees` shows its pictures.
pub fn picture_is_private(path: &str, cwd: &str, home: &str) -> bool {
    let insensitive = cfg!(any(windows, target_os = "macos"));
    let temp = std::env::temp_dir().to_string_lossy().into_owned();
    let private = |path: &str, roots: &[String]| match relative(path, roots, insensitive) {
        Some(parts) => is_private(&parts.join("/")),
        None => is_private(path),
    };
    let roots = [cwd.to_owned(), temp, home.to_owned()];
    let real_roots = roots.clone().map(|r| resolved(&r).unwrap_or(r));
    private(&lexical(path), &roots)
        || resolved(path).is_some_and(|real| private(&real, &real_roots))
}

/// The parts of `path` under the first of `roots` it is in; None when in none.
pub fn relative(path: &str, roots: &[String], case_insensitive: bool) -> Option<Vec<String>> {
    let path = normalized(path);
    for root in roots.iter().map(|r| normalized(r)) {
        if root.is_empty() {
            continue;
        }
        let prefix = if root.ends_with('/') {
            root.clone()
        } else {
            format!("{root}/")
        };
        let matches = if case_insensitive {
            path.to_lowercase().starts_with(&prefix.to_lowercase())
        } else {
            path.starts_with(&prefix)
        };
        // Lowercasing can move byte offsets: count by characters.
        if !matches {
            continue;
        }
        let rest: String = path.chars().skip(prefix.chars().count()).collect();
        let rest: Vec<String> = rest
            .split('/')
            .filter(|p| !p.is_empty())
            .map(str::to_owned)
            .collect();
        // `..` that would climb out of the folder counts as outside.
        if rest.is_empty() || rest.iter().any(|p| p == "..") {
            continue;
        }
        return Some(rest.into_iter().filter(|p| p != ".").collect());
    }
    None
}

/// Slashes one way, none doubled.
fn normalized(path: &str) -> String {
    let mut out = String::with_capacity(path.len());
    for c in path.chars().map(|c| if c == '\\' { '/' } else { c }) {
        if c == '/' && out.ends_with('/') && out.chars().count() > 1 {
            continue;
        }
        out.push(c);
    }
    out
}

fn last_part(path: &str) -> String {
    normalized(path)
        .rsplit('/')
        .find(|p| !p.is_empty())
        .unwrap_or("")
        .to_owned()
}

/// The folders a session's files may come from: its git checkout's top
/// (the folder itself when it's in none), unless that is the home folder
/// or the disk's root, and the temp folders.
/// A disk's or a share's top, never a folder files come from: `/`, `C:`,
/// `C:/`, `//server/share`.
pub fn is_disk_root(path: &str) -> bool {
    let path = normalized(path);
    let trimmed = path.trim_end_matches('/');
    if trimmed.is_empty() {
        return true;
    }
    let bytes = trimmed.as_bytes();
    if bytes.len() == 2 && bytes[1] == b':' && bytes[0].is_ascii_alphabetic() {
        return true;
    }
    match trimmed.strip_prefix("//") {
        Some(rest) => rest.split('/').filter(|part| !part.is_empty()).count() <= 2,
        None => false,
    }
}

pub fn roots(
    cwd: &str,
    home: &str,
    temps: &[String],
    exists: impl Fn(&str) -> bool,
) -> Vec<String> {
    let mut roots = Vec::new();
    let mut folder = normalized(cwd);
    if folder.chars().count() > 1 && folder.ends_with('/') {
        folder.pop();
    }
    let mut top = None;
    while !folder.is_empty() {
        let marker = if folder == "/" {
            "/.git".to_owned()
        } else {
            format!("{folder}/.git")
        };
        if exists(&marker) {
            top = Some(folder.clone());
            break;
        }
        let Some(slash) = folder.rfind('/') else {
            break;
        };
        if folder == "/" {
            break;
        }
        folder = if slash == 0 {
            "/".to_owned()
        } else {
            folder[..slash].to_owned()
        };
    }
    let project = top.unwrap_or_else(|| normalized(cwd));
    if !project.is_empty() && !is_disk_root(&project) && normalized(&project) != normalized(home) {
        roots.push(project);
    }
    roots.extend(temps.iter().filter(|t| !t.is_empty()).cloned());
    roots
}

// MARK: On this computer

/// A path with its links followed, as the system writes it (on Windows
/// without the `\\?\` it may add).
pub fn resolved(path: &str) -> Option<String> {
    let real = std::fs::canonicalize(path).ok()?;
    let real = real.to_string_lossy().into_owned();
    Some(if let Some(rest) = real.strip_prefix(r"\\?\UNC\") {
        format!(r"\\{rest}")
    } else if let Some(rest) = real.strip_prefix(r"\\?\") {
        rest.to_owned()
    } else {
        real
    })
}

/// The file at `path` when it may go to the phone, where it really is.
/// `temps` and `home` stand in for this computer's in tests.
pub fn check(
    path: &str,
    cwd: &str,
    hide_code: bool,
    temps: Option<&[String]>,
    home: Option<&str>,
) -> Option<String> {
    let resolve = |p: &str| resolved(p).unwrap_or_else(|| p.to_owned());
    let mut usual: Vec<String> = vec![std::env::temp_dir().to_string_lossy().into_owned()];
    if cfg!(unix) {
        usual.push("/tmp".into());
    }
    let mut temps: Vec<String> = temps
        .map(<[String]>::to_vec)
        .unwrap_or(usual)
        .iter()
        .map(|t| resolve(t))
        .collect();
    temps.sort();
    temps.dedup();
    let home = home
        .map(str::to_owned)
        .or_else(|| crate::hooks::installer::home_dir().map(|h| h.to_string_lossy().into_owned()));
    let roots = roots(
        &resolve(cwd),
        &home.map(|h| resolve(&h)).unwrap_or_default(),
        &temps,
        |p| Path::new(p).exists(),
    );
    // The path as written, its `.` and `..` worked out, so a hidden folder it passes shows.
    let requested = lexical(path);
    let real = resolved(path);
    let size = real
        .as_deref()
        .and_then(|r| std::fs::metadata(r).ok())
        .filter(|m| m.is_file())
        .map(|m| m.len());
    let real = real.unwrap_or_else(|| requested.clone());
    refusal(
        &requested,
        &real,
        &roots,
        size,
        hide_code,
        cfg!(any(windows, target_os = "macos")),
    )
    .is_none()
    .then_some(real)
}

/// A path's `.` and `..` worked out without asking the disk.
fn lexical(path: &str) -> String {
    let mut parts: Vec<&str> = Vec::new();
    let normalized = path.replace('\\', "/");
    for part in normalized.split('/') {
        match part {
            "." | "" => {}
            ".." => {
                parts.pop();
            }
            other => parts.push(other),
        }
    }
    let joined = parts.join("/");
    if normalized.starts_with("//") {
        format!("//{joined}")
    } else if normalized.starts_with('/') {
        format!("/{joined}")
    } else {
        joined
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn cases() -> Value {
        let all: Value = serde_json::from_str(include_str!("phone_cases.json")).unwrap();
        all["files"].clone()
    }

    fn strings(value: &Value) -> Vec<String> {
        value
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|v| v.as_str().map(str::to_owned))
            .collect()
    }

    #[test]
    fn finds_links_as_the_mac_does() {
        for case in cases()["paths"].as_array().unwrap() {
            let text = case["text"].as_str().unwrap();
            assert_eq!(paths(text), strings(&case["expect"]), "{text}");
        }
    }

    #[test]
    fn rules_as_the_mac_has_them() {
        for case in cases()["rules"].as_array().unwrap() {
            let got = refusal(
                case["requested"].as_str().unwrap(),
                case["resolved"].as_str().unwrap(),
                &strings(&case["roots"]),
                case["size"].as_u64(),
                case["hideCode"].as_bool().unwrap(),
                case["caseInsensitive"].as_bool().unwrap(),
            );
            assert_eq!(
                got.map(Refusal::key),
                case["expect"].as_str(),
                "{}",
                case["name"]
            );
        }
    }

    #[test]
    fn roots_as_the_mac_finds_them() {
        for case in cases()["roots"].as_array().unwrap() {
            let git = strings(&case["git"]);
            let got = roots(
                case["cwd"].as_str().unwrap(),
                case["home"].as_str().unwrap(),
                &strings(&case["temps"]),
                |p| {
                    git.iter()
                        .any(|g| format!("{g}/.git") == p || (g == "/" && p == "/.git"))
                },
            );
            assert_eq!(got, strings(&case["expect"]), "{}", case["name"]);
        }
    }

    #[test]
    fn kinds_and_their_types() {
        assert_eq!(kind("/p/A.PDF"), Some("pdf"));
        assert_eq!(kind("C:\\p\\x.Patch"), Some("patch"));
        assert_eq!(kind("/p/.pdf"), None);
        assert_eq!(kind("/p/a.png"), None);
        assert_eq!(mime("/p/A.PDF"), "application/pdf");
        assert_eq!(mime("/p/x.patch"), "text/x-diff");
        assert_eq!(mime("/p/x.log"), "text/plain");
        assert_eq!(lexical("/a/./b/../c.pdf"), "/a/c.pdf");
        assert_eq!(lexical("C:\\a\\..\\b.pdf"), "C:/b.pdf");
    }

    /// A folder of its own under the temp folder, gone when dropped.
    struct Scratch(std::path::PathBuf);
    impl Scratch {
        fn new() -> Self {
            let unique = format!(
                "openbar-files-{}-{}",
                std::process::id(),
                std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .unwrap()
                    .as_nanos()
            );
            let path = std::env::temp_dir().join(unique);
            std::fs::create_dir_all(&path).unwrap();
            Scratch(std::path::PathBuf::from(
                resolved(&path.to_string_lossy()).unwrap(),
            ))
        }
    }
    impl Drop for Scratch {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn real_files_links_and_sizes() {
        let base = Scratch::new();
        let project = base.0.join("project");
        let outside = base.0.join("outside");
        for folder in [
            project.join(".git"),
            project.join("src"),
            project.join(".hidden"),
            outside.clone(),
        ] {
            std::fs::create_dir_all(folder).unwrap();
        }
        let report = project.join("report.pdf");
        let log = project.join("src").join("build.LOG");
        for (file, text) in [
            (&report, "x"),
            (&log, "x"),
            (&project.join(".hidden").join("r.pdf"), "x"),
            (&project.join("empty.txt"), ""),
            (&outside.join("tax.pdf"), "x"),
            (&project.join("credentials.json"), "x"),
        ] {
            std::fs::write(file, text).unwrap();
        }
        let huge = std::fs::File::create(project.join("huge.log")).unwrap();
        huge.set_len(MAX_BYTES + 1).unwrap();
        let cwd = project.join("src");
        let cwd = cwd.to_string_lossy();
        let home = base.0.to_string_lossy();
        let no_temps: Vec<String> = Vec::new();
        let goes = |file: &std::path::Path, hide: bool| {
            check(
                &file.to_string_lossy(),
                &cwd,
                hide,
                Some(&no_temps),
                Some(&home),
            )
        };
        assert_eq!(
            goes(&report, false),
            resolved(&report.to_string_lossy()),
            "a PDF at the checkout's top, from a session in its subfolder"
        );
        assert!(
            goes(&log, false).is_some(),
            "a log, its extension in capitals"
        );
        assert!(
            goes(&log, true).is_none() && goes(&report, true).is_some(),
            "Don't send code keeps the log, not the PDF"
        );
        assert!(
            goes(&outside.join("tax.pdf"), false).is_none(),
            "nothing from outside"
        );
        assert!(
            goes(&project.join(".hidden").join("r.pdf"), false).is_none(),
            "nothing hidden"
        );
        assert!(
            goes(
                &project.join(".hidden").join("..").join("report.pdf"),
                false
            )
            .is_some(),
            "a `..` that stays inside is fine"
        );
        assert!(
            goes(&project.join("credentials.json"), false).is_none(),
            "nothing secret"
        );
        assert!(
            goes(&project.join("empty.txt"), false).is_none(),
            "nothing empty"
        );
        assert!(
            goes(&project.join("gone.pdf"), false).is_none(),
            "nothing missing"
        );
        assert!(
            goes(&project.join("huge.log"), false).is_none(),
            "nothing too big"
        );
        assert!(
            goes(&project.join("src"), false).is_none(),
            "a folder is no file"
        );
        let temps = vec![outside.to_string_lossy().into_owned()];
        assert!(
            check(
                &outside.join("tax.pdf").to_string_lossy(),
                &cwd,
                false,
                Some(&temps),
                Some(&home)
            )
            .is_some(),
            "a temp folder's file goes"
        );
        assert!(
            check(
                &report.to_string_lossy(),
                &project.to_string_lossy(),
                false,
                Some(&no_temps),
                Some(&project.to_string_lossy())
            )
            .is_none(),
            "the home folder is no project"
        );
        #[cfg(unix)]
        {
            std::os::unix::fs::symlink(outside.join("tax.pdf"), project.join("escape.pdf"))
                .unwrap();
            std::os::unix::fs::symlink(&report, project.join("inside.pdf")).unwrap();
            assert!(
                goes(&project.join("escape.pdf"), false).is_none(),
                "a link out stays"
            );
            assert_eq!(
                goes(&project.join("inside.pdf"), false),
                resolved(&report.to_string_lossy()),
                "a link within goes as its file"
            );
        }
    }
}
