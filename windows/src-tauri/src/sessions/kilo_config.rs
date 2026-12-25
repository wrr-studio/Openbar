// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Naming the island's plugin in Kilo Code's own settings (#640), as the
//! Mac's AgentKiloConfig.swift.
//!
//! A plugin file in Kilo's `plugins` folder makes Kilo install
//! `@kilocode/plugin` there (62 MB) the first time it starts, and every
//! session waits for it: a few seconds on a fast disk, minutes on Windows
//! with its antivirus reading each file. A plugin named in the global
//! settings' `plugin` list has no such wait, and Kilo Desktop keeps its own
//! plugins out of that folder for the same reason. The settings are the
//! person's, comments and all, so the text is changed only where the entry
//! goes, and only when it then reads as before plus that entry.

use serde_json::Value;

/// Kilo's global settings files, in the order it reads them: a list in a
/// later one takes the place of an earlier one's.
pub const FILES: [&str; 5] = [
    "config.json",
    "kilo.json",
    "kilo.jsonc",
    "opencode.json",
    "opencode.jsonc",
];

/// The one Kilo makes itself when there is none.
pub const NEW_FILE: &str = "kilo.jsonc";

const KEY: &str = "plugin";

/// The settings without their comments and trailing commas, or None when
/// they aren't an object. An empty file reads as an empty object.
pub fn parse(text: &str) -> Option<Value> {
    let plain = plain(text)?;
    if plain.trim().is_empty() {
        return Some(Value::Object(Default::default()));
    }
    serde_json::from_str::<Value>(&plain)
        .ok()
        .filter(Value::is_object)
}

/// The plugins the settings name, or None when they name them in no list.
pub fn plugins(settings: &Value) -> Option<Vec<String>> {
    Some(
        settings
            .get(KEY)?
            .as_array()?
            .iter()
            .filter_map(|p| p.as_str().or_else(|| p.get(0)?.as_str()))
            .map(str::to_owned)
            .collect(),
    )
}

/// The text with `entry` at the end of its `plugin` list, or None when it
/// can't be put there safely.
pub fn adding(text: &str, entry: &str) -> Option<String> {
    let before = parse(text)?;
    if plugins(&before).is_some_and(|all| all.iter().any(|p| p == entry)) {
        return Some(text.to_owned());
    }
    let literal = serde_json::to_string(entry).ok()?;
    let bytes = text.as_bytes();
    let changed = if plain(text)?.trim().is_empty() {
        // Comments of the person's, if any, stay above it.
        let kept = match &text[bom(bytes)..] {
            blank if blank.trim().is_empty() => String::new(),
            _ if text.ends_with('\n') => text.to_owned(),
            _ => format!("{text}{}", eol(text)),
        };
        format!("{kept}{{\n  \"{KEY}\": [{literal}]\n}}\n")
    } else {
        let open = skip(bytes, bom(bytes))?;
        let members = items(bytes, open)?;
        match member(text, &members) {
            Some(value) => {
                let list = items(bytes, value)?;
                match list.last() {
                    None => insert(text, value + 1, &literal),
                    Some(last) => {
                        let gap = own_line(text, last.0)
                            .map_or(" ".to_owned(), |indent| format!("{}{indent}", eol(text)));
                        insert(text, last.1, &format!(",{gap}{literal}"))
                    }
                }
            }
            None => {
                let line = eol(text);
                let (indent, close) = match members.first() {
                    Some(first) => (own_line(text, first.0), ","),
                    None => (Some("  ".to_owned()), line),
                };
                match indent {
                    Some(indent) => insert(
                        text,
                        open + 1,
                        &format!("{line}{indent}\"{KEY}\": [{literal}]{close}"),
                    ),
                    None => insert(text, open + 1, &format!("\"{KEY}\": [{literal}], ")),
                }
            }
        }
    };
    let mut wanted = before;
    let list = wanted
        .as_object_mut()?
        .entry(KEY)
        .or_insert_with(|| Value::Array(Vec::new()));
    list.as_array_mut()?.push(Value::String(entry.to_owned()));
    (parse(&changed)? == wanted).then_some(changed)
}

/// The text without `entry`, and without the list when that empties it and
/// it wasn't the person's (`keep_list`). None when it isn't there or can't be
/// taken out safely.
pub fn removing(text: &str, entry: &str, keep_list: bool) -> Option<String> {
    let before = parse(text)?;
    let all = before.get(KEY)?.as_array()?.clone();
    // The person may have given it options of its own.
    let at = all
        .iter()
        .position(|p| p.as_str().or_else(|| p.get(0)?.as_str()) == Some(entry))?;
    let bytes = text.as_bytes();
    let members = items(bytes, skip(bytes, bom(bytes))?)?;
    let value = member(text, &members)?;
    let mut wanted = before.clone();
    let changed = if all.len() == 1 && !keep_list {
        let index = members.iter().position(|m| m.2 == Some(value))?;
        wanted.as_object_mut()?.remove(KEY);
        cut(text, &members, index)?
    } else {
        wanted.get_mut(KEY)?.as_array_mut()?.remove(at);
        cut(text, &items(bytes, value)?, at)?
    };
    if parse(&changed)? != wanted {
        return None;
    }
    // Listed twice, it goes twice.
    Some(removing(&changed, entry, keep_list).unwrap_or(changed))
}

// MARK: The text

/// One member of an object or element of a list: where it starts and ends,
/// and for a member where its value starts.
type Item = (usize, usize, Option<usize>);

fn insert(text: &str, at: usize, what: &str) -> String {
    format!("{}{what}{}", &text[..at], &text[at..])
}

/// Where the value of the settings' `plugin` starts. Of several, JSON's last counts.
fn member(text: &str, members: &[Item]) -> Option<usize> {
    members
        .iter()
        .rev()
        .find(|m| {
            string_end(text.as_bytes(), m.0)
                .and_then(|end| serde_json::from_str::<String>(&text[m.0..end]).ok())
                .as_deref()
                == Some(KEY)
        })
        .and_then(|m| m.2)
}

/// The item taken out with one comma, and its line when it had it alone.
fn cut(text: &str, items: &[Item], index: usize) -> Option<String> {
    let bytes = text.as_bytes();
    let (mut start, mut end, _) = items[index];
    let after = skip(bytes, end)?;
    let mut out = text.to_owned();
    if bytes.get(after) == Some(&b',') {
        out.replace_range(after..=after, "");
        if after == end {
            // The space that followed the comma goes too.
            while out.as_bytes().get(end) == Some(&b' ') {
                end += 1;
            }
        }
    } else if index > 0 {
        let comma = skip(bytes, items[index - 1].1)?;
        if bytes.get(comma) != Some(&b',') {
            return None;
        }
        out.replace_range(comma..=comma, "");
        start -= 1;
        end -= 1;
        if start == comma + 1 {
            start = comma;
        }
    }
    let line = out[..start].rfind('\n').map_or(0, |i| i + 1);
    let next = out[end..].find('\n').map(|i| end + i + 1);
    if let Some(next) = next
        && line > 0
        && out[line..start].trim().is_empty()
        && out[end..next].trim().is_empty()
    {
        (start, end) = (line, next);
    }
    out.replace_range(start..end, "");
    Some(out)
}

/// The indent of what starts at `at` when nothing stands before it on its line.
fn own_line(text: &str, at: usize) -> Option<String> {
    let line = text[..at].rfind('\n')? + 1;
    text[line..at]
        .chars()
        .all(|c| c == ' ' || c == '\t')
        .then(|| text[line..at].to_owned())
}

fn eol(text: &str) -> &'static str {
    if text.contains("\r\n") { "\r\n" } else { "\n" }
}

fn bom(bytes: &[u8]) -> usize {
    if bytes.starts_with(b"\xEF\xBB\xBF") {
        3
    } else {
        0
    }
}

/// Past the space and comments at `at`; None in a comment left open.
fn skip(bytes: &[u8], mut at: usize) -> Option<usize> {
    loop {
        match (bytes.get(at), bytes.get(at + 1)) {
            (Some(b' ' | b'\t' | b'\r' | b'\n'), _) => at += 1,
            (Some(b'/'), Some(b'/')) => {
                while bytes.get(at).is_some_and(|b| *b != b'\n') {
                    at += 1;
                }
            }
            (Some(b'/'), Some(b'*')) => {
                let close = bytes[at + 2..].windows(2).position(|w| w == b"*/")?;
                at += close + 4;
            }
            _ => return Some(at),
        }
    }
}

/// Past the string that starts at `at`.
fn string_end(bytes: &[u8], mut at: usize) -> Option<usize> {
    if bytes.get(at) != Some(&b'"') {
        return None;
    }
    at += 1;
    loop {
        match bytes.get(at)? {
            b'\\' => at += 2,
            b'"' => return Some(at + 1),
            _ => at += 1,
        }
    }
}

/// Past the value that starts at `at`.
fn value_end(bytes: &[u8], at: usize) -> Option<usize> {
    match bytes.get(at)? {
        b'"' => string_end(bytes, at),
        b'{' | b'[' => {
            let mut depth = 0usize;
            let mut i = at;
            loop {
                i = skip(bytes, i)?;
                match bytes.get(i)? {
                    b'"' => i = string_end(bytes, i)?,
                    b'{' | b'[' => {
                        depth += 1;
                        i += 1;
                    }
                    b'}' | b']' => {
                        depth -= 1;
                        i += 1;
                        if depth == 0 {
                            return Some(i);
                        }
                    }
                    _ => i += 1,
                }
            }
        }
        _ => {
            let mut i = at;
            while bytes.get(i).is_some_and(|b| {
                !matches!(b, b',' | b'}' | b']' | b'/') && !b.is_ascii_whitespace()
            }) {
                i += 1;
            }
            (i > at).then_some(i)
        }
    }
}

/// What the object or list that opens at `open` holds.
fn items(bytes: &[u8], open: usize) -> Option<Vec<Item>> {
    let object = match bytes.get(open)? {
        b'{' => true,
        b'[' => false,
        _ => return None,
    };
    let mut out = Vec::new();
    let mut at = skip(bytes, open + 1)?;
    loop {
        if matches!(bytes.get(at)?, b'}' | b']') {
            return Some(out);
        }
        let start = at;
        let mut value = None;
        if object {
            at = skip(bytes, string_end(bytes, at)?)?;
            if bytes.get(at) != Some(&b':') {
                return None;
            }
            at = skip(bytes, at + 1)?;
            value = Some(at);
        }
        at = value_end(bytes, at)?;
        out.push((start, at, value));
        at = skip(bytes, at)?;
        if bytes.get(at) == Some(&b',') {
            at = skip(bytes, at + 1)?;
        }
    }
}

/// The text as plain JSON: comments and trailing commas made spaces.
fn plain(text: &str) -> Option<String> {
    let bytes = text.as_bytes();
    let mut out = bytes.to_vec();
    let mut at = bom(bytes);
    out[..at].fill(b' ');
    let mut comma = None;
    while at < bytes.len() {
        let next = skip(bytes, at)?;
        for b in &mut out[at..next] {
            if !matches!(b, b'\n' | b'\r') {
                *b = b' ';
            }
        }
        at = next;
        match bytes.get(at) {
            Some(b'"') => {
                at = string_end(bytes, at)?;
                comma = None;
            }
            Some(b',') => {
                comma = Some(at);
                at += 1;
            }
            Some(b'}' | b']') => {
                if let Some(comma) = comma.take() {
                    out[comma] = b' ';
                }
                at += 1;
            }
            Some(_) => {
                comma = None;
                at += 1;
            }
            None => {}
        }
    }
    String::from_utf8(out).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    const OURS: &str = "./openbar/openbar-app.js";

    /// The settings, with the entry, and after it goes again when that isn't
    /// the first text. The Mac's KiloAgentTests hold the same.
    const CASES: [(&str, &str, Option<&str>); 14] = [
        (
            "// {\n//   \"model\": \"a/b\"\n// }",
            "// {\n//   \"model\": \"a/b\"\n// }\n{\n  \"plugin\": [\"./openbar/openbar-app.js\"]\n}\n",
            Some("// {\n//   \"model\": \"a/b\"\n// }\n{\n}\n"),
        ),
        (
            "",
            "{\n  \"plugin\": [\"./openbar/openbar-app.js\"]\n}\n",
            Some("{\n}\n"),
        ),
        (
            "{}",
            "{\n  \"plugin\": [\"./openbar/openbar-app.js\"]\n}",
            Some("{\n}"),
        ),
        (
            "{\n  \"model\": \"a/b\"\n}\n",
            "{\n  \"plugin\": [\"./openbar/openbar-app.js\"],\n  \"model\": \"a/b\"\n}\n",
            None,
        ),
        (
            "{\"model\": \"a/b\"}",
            "{\"plugin\": [\"./openbar/openbar-app.js\"], \"model\": \"a/b\"}",
            None,
        ),
        (
            "{\r\n\t\"model\": \"a/b\",\r\n}\r\n",
            "{\r\n\t\"plugin\": [\"./openbar/openbar-app.js\"],\r\n\t\"model\": \"a/b\",\r\n}\r\n",
            None,
        ),
        (
            "// mine\n{\n  // the \"plugin\": [] I use\n  \"plugin\": [\n    \"x\", // keep, it's good\n    \"y\"\n  ]\n}\n",
            "// mine\n{\n  // the \"plugin\": [] I use\n  \"plugin\": [\n    \"x\", // keep, it's good\n    \"y\",\n    \"./openbar/openbar-app.js\"\n  ]\n}\n",
            None,
        ),
        (
            "{\"plugin\": [\"x\", [\"y\", {\"a\": [1, 2]}]], \"b\": \"]}\"}",
            "{\"plugin\": [\"x\", [\"y\", {\"a\": [1, 2]}], \"./openbar/openbar-app.js\"], \"b\": \"]}\"}",
            None,
        ),
        (
            "{\"plugin\": [\"x\",], /* } */ }",
            "{\"plugin\": [\"x\", \"./openbar/openbar-app.js\",], /* } */ }",
            Some("{\"plugin\": [\"x\", ], /* } */ }"),
        ),
        (
            "{\n  \"plugin\": [],\n  \"b\": 1\n}",
            "{\n  \"plugin\": [\"./openbar/openbar-app.js\"],\n  \"b\": 1\n}",
            Some("{\n  \"b\": 1\n}"),
        ),
        (
            "{\"a\": {\"plugin\": [\"x\"]}}",
            "{\"plugin\": [\"./openbar/openbar-app.js\"], \"a\": {\"plugin\": [\"x\"]}}",
            None,
        ),
        (
            "{\"b\": \"\\\"plugin\\\": [\\\\\"}",
            "{\"plugin\": [\"./openbar/openbar-app.js\"], \"b\": \"\\\"plugin\\\": [\\\\\"}",
            None,
        ),
        (
            "\u{feff}{\n  \"ż\": \"ół\" // ąę\n}",
            "\u{feff}{\n  \"plugin\": [\"./openbar/openbar-app.js\"],\n  \"ż\": \"ół\" // ąę\n}",
            None,
        ),
        (
            "{ // here\n  \"b\": 1 }",
            "{\n  \"plugin\": [\"./openbar/openbar-app.js\"], // here\n  \"b\": 1 }",
            Some("{\n  // here\n  \"b\": 1 }"),
        ),
    ];

    #[test]
    fn the_entry_goes_in_and_out_and_the_rest_stays_as_it_was() {
        for (text, with, without) in CASES {
            let added = adding(text, OURS);
            assert_eq!(added.as_deref(), Some(with), "{text:?}");
            assert_eq!(adding(with, OURS).as_deref(), Some(with), "once only");
            let settings = parse(with).unwrap();
            assert!(plugins(&settings).unwrap().iter().any(|p| p == OURS));
            assert_eq!(
                removing(with, OURS, false).as_deref(),
                Some(without.unwrap_or(text)),
                "{with:?}"
            );
        }
    }

    #[test]
    fn an_entry_the_person_moved_goes_from_where_it_is() {
        for (text, left) in [
            (
                "{\"plugin\": [\"./openbar/openbar-app.js\", \"x\"]}",
                "{\"plugin\": [\"x\"]}",
            ),
            (
                "{\n  \"plugin\": [\n    \"./openbar/openbar-app.js\", // Openbar\n    \"x\"\n  ]\n}",
                "{\n  \"plugin\": [\n    // Openbar\n    \"x\"\n  ]\n}",
            ),
            (
                "{\"a\": 1, \"plugin\": [\"./openbar/openbar-app.js\"]}",
                "{\"a\": 1}",
            ),
            (
                "{\n  \"a\": 1,\n  \"plugin\": [\"./openbar/openbar-app.js\"]\n}\n",
                "{\n  \"a\": 1\n}\n",
            ),
        ] {
            assert_eq!(
                removing(text, OURS, false).as_deref(),
                Some(left),
                "{text:?}"
            );
        }
        assert_eq!(
            removing("{\"plugin\": [\"./openbar/openbar-app.js\"]}", OURS, true).as_deref(),
            Some("{\"plugin\": []}")
        );
        // An entry given options is the island's all the same.
        let given = "{\"a\": 1, \"plugin\": [[\"./openbar/openbar-app.js\", {\"b\": 2}]]}";
        assert_eq!(adding(given, OURS).as_deref(), Some(given));
        assert_eq!(removing(given, OURS, false).as_deref(), Some("{\"a\": 1}"));
        let mine = "{\n  \"plugin\": [ // mine\n  ]\n}\n";
        let both = adding(&adding(mine, OURS).unwrap(), "./openbar/openbar-dev.js").unwrap();
        let one = removing(&both, OURS, true).unwrap();
        assert_eq!(
            removing(&one, "./openbar/openbar-dev.js", true).as_deref(),
            Some(mine)
        );
        let twice =
            "{\"plugin\": [\"./openbar/openbar-app.js\", \"x\", \"./openbar/openbar-app.js\"]}";
        assert_eq!(
            removing(twice, OURS, false).as_deref(),
            Some("{\"plugin\": [\"x\"]}")
        );
        assert_eq!(removing("{\"plugin\": [\"x\"]}", OURS, false), None);
        assert_eq!(removing("{}", OURS, false), None);
    }

    #[test]
    fn settings_that_cant_be_read_are_left_alone() {
        for text in [
            "[]",
            "{",
            "{\"a\": }",
            "{\"plugin\": \"x\"}",
            "{\"plugin\": {\"x\": 1}}",
            "{} {}",
            "{ /* open }",
            "{\"a\": \"open}",
            "{'a': 1}",
            "\"a\"",
            "{\"a\" 1}",
            "{\"a\": 1 \"b\": 2}",
        ] {
            assert_eq!(adding(text, OURS), None, "{text:?}");
        }
    }
}
