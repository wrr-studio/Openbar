// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! What an agent is told, out of sight, about a prompt that came from the
//! phone (#497): the person reads its replies there, can't open this
//! computer's links or files, and gets the pictures it names. Claude Code
//! hears it from its prompt hook; Codex, in a thread the island runs with no
//! terminal, as a second part of the prompt it is sent. The prompt itself
//! stays as the person wrote it, in the terminal and in the island. Kept in
//! step with PhoneHint.swift and phone_cases.json "hint".

use serde_json::json;

pub const HINT: &str = "The user sent this from their phone through Openbar (Telegram or Discord) and reads your replies there, away from this computer. They can't open links or files that point at this computer (file://, localhost, local paths). To show them an image, such as a screenshot of the result, save it as a PNG or JPEG file and write its absolute path in your reply; Openbar sends that file to their phone. To send a PDF or a text file (txt, log, md, csv, json, diff, patch) from the project's folder or a temp folder, link its absolute path in Markdown, like [report](/absolute/path/report.pdf); Openbar sends it too.";

/// What the hint said before: an agent may give one back from an older
/// prompt, and it never shows among the person's words either.
pub const EARLIER: [&str; 1] = [
    "The user sent this from their phone through Openbar (Telegram or Discord) and reads your replies there, away from this computer. They can't open links or files that point at this computer (file://, localhost, local paths). To show them an image, such as a screenshot of the result, save it as a PNG or JPEG file and write its absolute path in your reply; Openbar sends that file to their phone.",
];

/// How long a prompt from the phone waits for its session's hook, in seconds.
pub const VALID_FOR: f64 = 60.0;
/// Prompts kept at most, should hooks never come.
pub const MOST: usize = 32;

struct Note {
    session: String,
    text: String,
    at: f64,
}

/// The prompts the phone sent to sessions in the last minute, each told
/// once: the bridge notes one as it hands it over, and the session's prompt
/// hook takes it.
#[derive(Default)]
pub struct PhoneOrigins {
    notes: Vec<Note>,
}

impl PhoneOrigins {
    pub fn is_empty(&self) -> bool {
        self.notes.is_empty()
    }

    pub fn note(&mut self, session: &str, text: &str, at: f64) {
        self.notes.retain(|n| at - n.at <= VALID_FOR);
        self.notes.push(Note {
            session: session.to_owned(),
            text: normalized(text),
            at,
        });
        if self.notes.len() > MOST {
            let extra = self.notes.len() - MOST;
            self.notes.drain(..extra);
        }
    }

    /// A prompt that didn't reach its session after all: no hook comes for it.
    pub fn forget(&mut self, session: &str, text: &str) {
        let text = normalized(text);
        if let Some(index) = self
            .notes
            .iter()
            .rposition(|n| n.session == session && n.text == text)
        {
            self.notes.remove(index);
        }
    }

    /// Whether `prompt` is one the phone sent `session` in the last minute;
    /// told once, it's forgotten.
    pub fn take(&mut self, session: &str, prompt: &str, at: f64) -> bool {
        self.notes.retain(|n| at - n.at <= VALID_FOR);
        let Some(index) = self
            .notes
            .iter()
            .position(|n| n.session == session && matches(prompt, &n.text))
        else {
            return false;
        };
        self.notes.remove(index);
        true
    }
}

/// Whether a prompt from the phone is told the hint: only while the phone
/// gets the pictures the agent names, which Don't send code, previews off
/// and a session on another host each stop.
pub fn goes(hide_code: bool, previews: bool, remote: bool) -> bool {
    !hide_code && previews && !remote
}

/// Claude Code's answer to its UserPromptSubmit hook that adds what the
/// model reads out of sight: the hint, the request for one sentence (#658),
/// or both.
pub fn hook_reply(texts: &[&str]) -> Vec<u8> {
    serde_json::to_vec(&json!({
        "hookSpecificOutput": {
            "hookEventName": "UserPromptSubmit",
            "additionalContext": texts.join("\n\n")
        }
    }))
    .unwrap_or_default()
}

/// The hint, when a Claude Code hook tells of the prompt of a session that
/// the phone sent it in the last minute.
pub fn hint_for(payload: &[u8], origins: &mut PhoneOrigins, at: f64) -> Option<&'static str> {
    if origins.is_empty() {
        return None;
    }
    let json: serde_json::Value = serde_json::from_slice(payload).ok()?;
    if json.get("hook_event_name")?.as_str()? != "UserPromptSubmit" {
        return None;
    }
    let session = json.get("session_id")?.as_str()?;
    let prompt = json.get("prompt")?.as_str()?;
    origins.take(session, prompt, at).then_some(HINT)
}

/// Whether a part of a prompt, as an agent gives it back, is what the island
/// added, the hint or the request for one sentence (#658): it never shows
/// among the person's words.
pub fn is_hint(text: &str) -> bool {
    let text = text.trim();
    match text.strip_suffix(super::sentence::REQUEST) {
        Some(rest) if rest.trim().is_empty() => true,
        rest => {
            let text = rest.unwrap_or(text).trim();
            text == HINT || EARLIER.contains(&text)
        }
    }
}

/// Words with every run of spaces and line breaks as one space.
pub fn normalized(text: &str) -> String {
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// A prompt as Claude Code hands it to its hook against what the phone sent
/// (normalized): the same but for spacing, the labels of pasted pictures
/// (`[Image #1]`, `[Image: /path]`), and pictures' paths after the words.
pub fn matches(prompt: &str, noted: &str) -> bool {
    let words = normalized(&without_image_labels(prompt));
    if words == noted {
        return true;
    }
    let Some(added) = words.strip_prefix(noted) else {
        return false;
    };
    if !noted.is_empty() && !added.starts_with(' ') {
        return false;
    }
    added.split(' ').filter(|t| !t.is_empty()).all(is_path)
}

/// An absolute path, as a picture's is written after a prompt.
fn is_path(token: &str) -> bool {
    let bytes = token.as_bytes();
    let drive = bytes.len() > 2 && bytes[1] == b':' && matches!(bytes[2], b'\\' | b'/');
    token.starts_with('/') || token.starts_with("~/") || token.starts_with("\\\\") || drive
}

/// The text without pictures' labels: `[Image #N]` and `[Image: …]`, in any
/// case.
pub fn without_image_labels(text: &str) -> String {
    let chars: Vec<char> = text.chars().collect();
    let mut out = String::new();
    let mut i = 0;
    while i < chars.len() {
        match (chars[i] == '[')
            .then(|| image_label_end(&chars, i))
            .flatten()
        {
            Some(end) => {
                out.push(' ');
                i = end;
            }
            None => {
                out.push(chars[i]);
                i += 1;
            }
        }
    }
    out
}

/// Where a picture's label starting at `open` ends, if one does.
fn image_label_end(chars: &[char], open: usize) -> Option<usize> {
    let mut i = open + 1;
    for letter in "image".chars() {
        if chars.get(i)?.to_lowercase().ne(letter.to_lowercase()) {
            return None;
        }
        i += 1;
    }
    while chars
        .get(i)
        .is_some_and(|c| c.is_whitespace() && !matches!(c, '\n' | '\r'))
    {
        i += 1;
    }
    match *chars.get(i)? {
        // `[Image: /path]`, on one line.
        ':' => {
            let close = i + chars[i..]
                .iter()
                .position(|&c| matches!(c, ']' | '\n' | '\r'))?;
            (chars[close] == ']').then_some(close + 1)
        }
        '#' => {
            i += 1;
            let digits = i;
            while chars.get(i).is_some_and(char::is_ascii_digit) {
                i += 1;
            }
            (i > digits && chars.get(i) == Some(&']')).then_some(i + 1)
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hook(session: &str, prompt: &str, event: &str) -> Vec<u8> {
        serde_json::to_vec(&json!({
            "hook_event_name": event, "session_id": session, "prompt": prompt, "cwd": "/w"
        }))
        .unwrap()
    }

    #[test]
    fn the_phones_prompt_gets_the_hint_once_within_a_minute() {
        let mut origins = PhoneOrigins::default();
        let at = 1000.0;
        assert_eq!(
            hint_for(&hook("s1", "hi", "UserPromptSubmit"), &mut origins, at),
            None,
            "nothing from the phone, no hint"
        );
        origins.note("s1", "  Show me\n\nthe  result ", at);
        for (session, prompt, event, why) in [
            (
                "s2",
                "Show me the result",
                "UserPromptSubmit",
                "another session",
            ),
            ("s1", "Show me the result", "Stop", "only the prompt hook"),
            (
                "s1",
                "Show me something else",
                "UserPromptSubmit",
                "other words",
            ),
        ] {
            assert_eq!(
                hint_for(&hook(session, prompt, event), &mut origins, at),
                None,
                "{why}"
            );
        }
        let hint = hint_for(
            &hook("s1", "Show me the\nresult", "UserPromptSubmit"),
            &mut origins,
            at + 59.0,
        )
        .expect("the phone's prompt");
        let answer: serde_json::Value = serde_json::from_slice(&hook_reply(&[hint])).unwrap();
        assert_eq!(
            answer,
            json!({"hookSpecificOutput": {"hookEventName": "UserPromptSubmit", "additionalContext": HINT}})
        );
        assert_eq!(
            hint_for(
                &hook("s1", "Show me the result", "UserPromptSubmit"),
                &mut origins,
                at
            ),
            None,
            "told once"
        );
        origins.note("s1", "late", at);
        assert!(!origins.take("s1", "late", at + 61.0));
        assert!(origins.is_empty(), "a minute on, it's forgotten");
        assert_eq!(hint_for(b"not json", &mut origins, at), None);
    }

    #[test]
    fn pictures_labels_and_paths_dont_stop_the_match() {
        let mut origins = PhoneOrigins::default();
        let at = 1000.0;
        origins.note("s1", "Look at this", at);
        assert!(origins.take("s1", "[Image #1] Look at this [image #2]", at));
        origins.note("s1", "Look", at);
        assert!(origins.take(
            "s1",
            "Look\n\n[Image: /tmp/a b.png]\n/tmp/c.png C:\\x\\d.png",
            at
        ));
        origins.note("s1", "Look", at);
        assert!(!origins.take("s1", "Looks fine", at));
        assert!(
            !origins.take("s1", "Look here /tmp/a.png", at),
            "only paths may follow"
        );
        assert!(origins.take("s1", "Look", at));
        // Not typed after all: forgotten, the other session's kept.
        origins.note("s1", "Again  please", at);
        origins.note("s2", "Again please", at);
        origins.forget("s1", "Again please");
        assert!(!origins.take("s1", "Again please", at));
        assert!(origins.take("s2", "Again please", at));
        origins.note("s1", "", at);
        assert!(origins.take("s1", "[Image #1]", at), "pictures alone");
        assert_eq!(normalized(" a \t b\n"), "a b");
        assert_eq!(
            without_image_labels("[Image #x] [Imag #1] [Image:\n]"),
            "[Image #x] [Imag #1] [Image:\n]",
            "only whole labels go"
        );
        for i in 0..MOST + 5 {
            origins.note(&format!("s{i}"), "x", at);
        }
        assert!(!origins.take("s0", "x", at), "the oldest go past the limit");
        assert!(origins.take(&format!("s{}", MOST + 4), "x", at));
        assert!(is_hint(&format!("\n{HINT} ")));
        assert!(!is_hint("hi"));
    }

    #[test]
    fn the_hint_reads_as_on_the_mac() {
        let cases: serde_json::Value =
            serde_json::from_str(include_str!("../phone/phone_cases.json")).unwrap();
        assert_eq!(
            cases["hint"].as_str(),
            Some(HINT),
            "phone_cases.json \"hint\""
        );
        let earlier: Vec<&str> = cases["hintEarlier"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|v| v.as_str())
            .collect();
        assert_eq!(earlier, EARLIER, "phone_cases.json \"hintEarlier\"");
        for old in earlier {
            assert!(
                is_hint(&format!("\n{old} ")),
                "an earlier hint never shows as words"
            );
            assert_ne!(old, HINT, "the hint changed");
        }
        assert!(HINT.contains("[report](/absolute/path/report.pdf)"));
        assert!(!is_hint(&format!("{HINT} more")));
    }

    #[test]
    fn told_only_while_the_phone_gets_pictures() {
        assert!(goes(false, true, false), "pictures go: the hint goes");
        assert!(!goes(true, true, false), "not with Don't send code on");
        assert!(!goes(false, false, false), "not with previews off");
        assert!(!goes(false, true, true), "not to a session on another host");
    }
}
