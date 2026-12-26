// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! The pictures an agent made, for its session's page (#659): those a turn's
//! replies name and those its commands made, by the phone's rule
//! (`phone::bridge::turn_image_files`), never a hidden file or one named like
//! a secret. When a turn ends only their size and date are noted; a picture
//! is read when the page shows it, and one changed since then says so.
//! Kept in step with SessionPictures.swift.

use std::collections::HashMap;
use std::path::Path;
use std::sync::Mutex;
use std::time::SystemTime;

use serde::Serialize;

use super::models::{Session, SessionPhase, Time};
use crate::phone::messages::IMAGE_LIMIT;

/// A bigger picture stays where it is, as for the phone.
pub const MAX_BYTES: u64 = 10_000_000;

#[derive(Clone, Debug, PartialEq)]
struct Noted {
    path: String,
    len: u64,
    modified: Option<SystemTime>,
}

struct Turn {
    began: Time,
    pictures: Vec<Noted>,
}

static TURNS: Mutex<Option<HashMap<String, Turn>>> = Mutex::new(None);

/// One picture as the page lists it.
#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Listed {
    pub path: String,
    pub name: String,
}

/// One picture as the page shows it.
#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Shown {
    /// A data URL.
    pub image: String,
    /// The file isn't the one the turn ended with.
    pub changed: bool,
}

/// The turn whose pictures a session at rest shows.
fn turn_of(session: &Session) -> Option<Time> {
    let rests = matches!(session.phase, SessionPhase::Finished | SessionPhase::Idle);
    if !rests || session.remote.is_some() {
        return None;
    }
    session.turn_started
}

/// Notes the pictures of turns that just ended, off this thread. `previews`
/// off notes nothing and lets go of what was.
pub fn follow(sessions: &[Session], previews: bool) {
    let mut ended: Vec<Session> = Vec::new();
    {
        let mut turns = TURNS.lock().unwrap_or_else(|e| e.into_inner());
        let turns = turns.get_or_insert_default();
        if !previews {
            turns.clear();
            return;
        }
        turns.retain(|id, _| sessions.iter().any(|s| s.id == *id));
        for session in sessions {
            if let Some(began) = turn_of(session)
                && turns.get(&session.id).is_none_or(|t| t.began != began)
            {
                ended.push(session.clone());
            }
        }
    }
    if !ended.is_empty() {
        std::thread::spawn(move || {
            for session in &ended {
                note(session);
            }
        });
    }
}

fn note(session: &Session) {
    let Some(began) = turn_of(session) else {
        return;
    };
    let pictures = find(session, &home());
    let mut turns = TURNS.lock().unwrap_or_else(|e| e.into_inner());
    let turns = turns.get_or_insert_default();
    // The page may have asked first: what it was told stays.
    if turns.get(&session.id).is_none_or(|t| t.began != began) {
        turns.insert(session.id.clone(), Turn { began, pictures });
    }
}

fn home() -> String {
    crate::hooks::installer::home_dir()
        .map(|h| h.to_string_lossy().into_owned())
        .unwrap_or_default()
}

/// The turn's pictures that are there: the first four, none twice under two names.
fn find(session: &Session, home: &str) -> Vec<Noted> {
    let mut found: Vec<Noted> = Vec::new();
    let mut real: Vec<String> = Vec::new();
    for (path, since) in crate::phone::bridge::turn_image_files(session, home) {
        if found.len() == IMAGE_LIMIT {
            break;
        }
        let Some(noted) = stat(&path, since) else {
            continue;
        };
        if crate::phone::files::picture_is_private(&path, &session.cwd, home) {
            continue;
        }
        let itself = crate::phone::files::resolved(&path).unwrap_or_else(|| path.clone());
        if !real.contains(&itself) {
            real.push(itself);
            found.push(noted);
        }
    }
    found
}

fn stat(path: &str, since: Option<f64>) -> Option<Noted> {
    let meta = std::fs::metadata(path).ok()?;
    let modified = meta.modified().ok();
    let recent = since.is_none_or(|since| {
        modified
            .and_then(|at| at.duration_since(SystemTime::UNIX_EPOCH).ok())
            .is_some_and(|at| at.as_secs_f64() >= since)
    });
    // One still empty is being written: listed, and read when it is shown.
    (meta.is_file() && meta.len() <= MAX_BYTES && recent).then(|| Noted {
        path: path.to_owned(),
        len: meta.len(),
        modified,
    })
}

/// The pictures of the session's last turn, while it rests.
pub fn list(session: &Session) -> Vec<Listed> {
    note(session);
    let Some(began) = turn_of(session) else {
        return Vec::new();
    };
    let turns = TURNS.lock().unwrap_or_else(|e| e.into_inner());
    turns
        .as_ref()
        .and_then(|t| t.get(&session.id))
        .filter(|t| t.began == began)
        .map(|t| {
            t.pictures
                .iter()
                .map(|p| Listed {
                    path: p.path.clone(),
                    name: Path::new(&p.path)
                        .file_name()
                        .map(|n| n.to_string_lossy().into_owned())
                        .unwrap_or_default(),
                })
                .collect()
        })
        .unwrap_or_default()
}

fn noted(session: &str, path: &str) -> Option<Noted> {
    let turns = TURNS.lock().unwrap_or_else(|e| e.into_inner());
    turns
        .as_ref()?
        .get(session)?
        .pictures
        .iter()
        .find(|p| p.path == path)
        .cloned()
}

/// Whether the page may point at this file: only a picture of the turn.
pub fn holds(session: &str, path: &str) -> bool {
    noted(session, path).is_some()
}

/// Reads a picture the page lists; None when it is gone, too big by now or no picture.
pub fn read(session: &str, path: &str) -> Option<Shown> {
    use base64::{Engine as _, engine::general_purpose::STANDARD};
    use std::io::Read;

    let noted = noted(session, path)?;
    let file = std::fs::File::open(path).ok()?;
    let meta = file.metadata().ok()?;
    if !meta.is_file() {
        return None;
    }
    let mut bytes = Vec::new();
    file.take(MAX_BYTES + 1).read_to_end(&mut bytes).ok()?;
    if bytes.len() as u64 > MAX_BYTES {
        return None;
    }
    let (mime, _) =
        super::service::image_format(&bytes).filter(|(mime, _)| *mime != "image/bmp")?;
    Some(Shown {
        image: format!("data:{mime};base64,{}", STANDARD.encode(&bytes)),
        // One the agent was still writing as the turn ended is the turn's own.
        changed: noted.len != 0
            && (meta.len() != noted.len || meta.modified().ok() != noted.modified),
    })
}

/// Opens a picture of a turn, copies it, or shows it in its folder. A copy
/// is the picture as the page shows it, which reads every format.
pub fn act(path: &str, action: &str, png: Option<&str>) -> bool {
    if action == "copy" {
        return png.is_some_and(copy);
    }
    if !Path::new(path).is_file() {
        return false;
    }
    match action {
        "open" => crate::files::shell::open(vec![path.to_owned()]),
        "reveal" => crate::files::shell::reveal(vec![path.to_owned()]),
        _ => return false,
    }
    true
}

fn copy(data_url: &str) -> bool {
    use base64::{Engine as _, engine::general_purpose::STANDARD};
    let Some(png) = data_url
        .strip_prefix("data:image/png;base64,")
        .and_then(|data| STANDARD.decode(data).ok())
    else {
        return false;
    };
    let Ok(image) = image::load_from_memory_with_format(&png, image::ImageFormat::Png) else {
        return false;
    };
    let image = image.to_rgba8();
    let (width, height) = image.dimensions();
    crate::capture::clipboard::set_image(image.as_raw(), width, height, &png).is_ok()
}

#[cfg(test)]
mod tests {
    use super::super::models::{ChatMessage, ChatRole};
    use super::*;

    const PNG: &[u8] = b"\x89PNG\r\n\x1a\nrest";

    fn session(id: &str, folder: &Path, words: &str) -> Session {
        let mut session = super::super::sample::waiting(1, "", 90.0);
        session.id = id.to_owned();
        session.permission = None;
        session.cwd = folder.to_string_lossy().into_owned();
        session.phase = SessionPhase::Finished;
        session.turn_started = Some(100.0);
        session.chat = vec![ChatMessage {
            id: 1,
            role: ChatRole::Assistant,
            text: words.to_owned(),
            images: Vec::new(),
            at: 101.0,
            ends_turn: true,
        }];
        session
    }

    fn folder(name: &str) -> std::path::PathBuf {
        let folder =
            std::env::temp_dir().join(format!("openbar-pics-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&folder);
        std::fs::create_dir_all(folder.join(".git")).unwrap();
        folder
    }

    #[test]
    fn a_turns_pictures_are_listed_and_only_those_are_read() {
        let folder = folder("list");
        for name in ["after.png", "other.png", "my-token.png"] {
            std::fs::write(folder.join(name), PNG).unwrap();
        }
        std::fs::create_dir_all(folder.join(".cache")).unwrap();
        std::fs::write(folder.join(".cache/hidden.png"), PNG).unwrap();
        let s = session(
            "pics-list",
            &folder,
            "Saved after.png, ./after.png, gone.png, my-token.png and .cache/hidden.png",
        );
        let listed = list(&s);
        assert_eq!(
            listed.iter().map(|p| p.name.as_str()).collect::<Vec<_>>(),
            ["after.png"],
            "none twice, none missing, hidden or named like a secret"
        );
        let shown = read(&s.id, &listed[0].path).unwrap();
        assert!(shown.image.starts_with("data:image/png;base64,") && !shown.changed);
        let other = folder.join("other.png").to_string_lossy().into_owned();
        assert!(read(&s.id, &other).is_none() && !holds(&s.id, &other));
        assert!(read("another", &listed[0].path).is_none());
        std::fs::remove_dir_all(&folder).unwrap();
    }

    #[test]
    fn a_picture_written_over_says_it_changed_and_one_gone_or_no_picture_shows_nothing() {
        let folder = folder("changed");
        for name in ["a.png", "b.png", "c.png"] {
            std::fs::write(folder.join(name), PNG).unwrap();
        }
        let s = session("pics-changed", &folder, "a.png b.png c.png");
        let listed = list(&s);
        assert_eq!(listed.len(), 3);
        std::fs::write(folder.join("a.png"), [PNG, b" and more"].concat()).unwrap();
        std::fs::remove_file(folder.join("b.png")).unwrap();
        std::fs::write(folder.join("c.png"), b"no picture").unwrap();
        assert!(read(&s.id, &listed[0].path).unwrap().changed);
        assert!(read(&s.id, &listed[1].path).is_none());
        assert!(read(&s.id, &listed[2].path).is_none());
        std::fs::remove_dir_all(&folder).unwrap();
    }

    #[test]
    fn a_turn_under_way_and_a_session_elsewhere_show_none() {
        let folder = folder("rest");
        std::fs::write(folder.join("a.png"), PNG).unwrap();
        let mut s = session("pics-rest", &folder, "a.png");
        s.phase = SessionPhase::Generating;
        assert!(list(&s).is_empty());
        s.phase = SessionPhase::Finished;
        s.remote = Some("box".into());
        assert!(list(&s).is_empty());
        s.remote = None;
        assert_eq!(list(&s).len(), 1);
        std::fs::remove_dir_all(&folder).unwrap();
    }

    #[test]
    fn at_most_four_and_none_too_big() {
        let folder = folder("most");
        let mut words = String::from("big.png");
        std::fs::File::create(folder.join("big.png"))
            .unwrap()
            .set_len(MAX_BYTES + 1)
            .unwrap();
        for i in 0..6 {
            std::fs::write(folder.join(format!("{i}.png")), PNG).unwrap();
            words += &format!(" {i}.png");
        }
        let s = session("pics-most", &folder, &words);
        let names: Vec<String> = list(&s).into_iter().map(|p| p.name).collect();
        assert!(
            names.len() <= IMAGE_LIMIT && !names.contains(&"big.png".to_owned()),
            "{names:?}"
        );
        std::fs::remove_dir_all(&folder).unwrap();
    }
}
