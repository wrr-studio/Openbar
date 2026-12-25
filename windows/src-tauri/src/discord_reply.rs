// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Replies to a Discord notification through the person's running Discord
//! client. Never uses an account token. A reply is typed only when the visible
//! message box belongs to the conversation the notification names and holds no
//! unsent text, and Enter is pressed only while Discord still has the keyboard.
//! Errors are codes the island translates (notifications/reply.ts).
//!
//! What Discord shows, from its client code (checked 2026-11-08) and its
//! Windows client (2026-12-20):
//! - the notification title is `Sender (#channel, Context)` for a server
//!   channel, `Sender ("thread", Context)` for a thread, and `Sender` for a
//!   direct message, each name wrapped in Unicode direction isolates. Context is
//!   the channel's category, or the server when it has none, and a thread's
//!   parent channel;
//! - the window title is `[(n) ]#channel | Server` in the desktop app
//!   (`"thread" | Server` for a thread, `Discord | #channel | Server` in a
//!   browser), `@Name` for a DM;
//! - the message box is labelled with its placeholder, `Message #channel`,
//!   `Message "thread"` or `Message @Name` in the client's language, and an
//!   empty one holds U+FEFF.
//!
//! The platform part finds the window and the box, reads it, and types:
//! UI Automation on Windows, X11 and AT-SPI on Linux. On Windows it also opens
//! the conversation through Discord's quick switcher when another one is shown.

#[cfg(windows)]
#[path = "discord_reply_windows.rs"]
mod imp;
#[cfg(target_os = "linux")]
#[path = "linux/discord_reply.rs"]
mod imp;
#[cfg(any(windows, target_os = "linux"))]
pub use imp::send;

use crate::phone::bridge::NamedThread;
use std::time::Duration;

/// Longest reply Discord takes without Nitro.
pub(crate) const LIMIT: usize = 2000;

/// The stable client, the only one the platform parts look for: its Windows
/// AUMID, and its desktop entry on Linux (package, Flatpak). Canary, PTB and
/// Development name themselves differently and get no Reply
/// (notifications/presentation.ts keeps the same list).
pub(crate) fn is_stable_client(app_id: &str) -> bool {
    [
        "com.squirrel.discord.discord",
        "discord",
        "com.discordapp.discord",
    ]
    .contains(&app_id.to_ascii_lowercase().as_str())
}

#[derive(Debug, PartialEq)]
pub(crate) enum Target {
    /// A server conversation. `thread` when Discord quoted its name, as it does
    /// for a thread. `context` is what follows the comma: the server, the
    /// channel's category, or a thread's parent channel, depending on where the
    /// conversation sits.
    Channel {
        name: String,
        context: String,
        thread: bool,
    },
    DirectMessage(String),
}

/// Where the open conversation sits in Discord's channel list, for the contexts
/// a window title does not show. Empty where the platform part cannot read it.
#[derive(Debug, Default, PartialEq)]
pub(crate) struct Placement {
    pub category: Option<String>,
    pub parent_channel: Option<String>,
}

/// Discord wraps each name in its titles in Unicode direction isolates
/// (`\u{2068}Alicja\u{2069} (\u{2068}#general\u{2069}, …)`); they and the other
/// direction marks carry no text.
pub(crate) fn strip_direction_marks(text: &str) -> String {
    text.chars()
        .filter(|ch| {
            !matches!(
                ch,
                '\u{200e}' | '\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}'
            )
        })
        .collect()
}

pub(crate) fn target(title: &str) -> Option<Target> {
    let title = strip_direction_marks(title);
    let title = title.trim();
    if title.is_empty() || title.eq_ignore_ascii_case("discord") {
        return None;
    }
    // `Sender (#channel, Context)` or `Sender ("thread", Context)`.
    let opening = [" (#", " (\""]
        .iter()
        .filter_map(|marker| title.find(marker))
        .min();
    if let Some(at) = opening {
        let inner = title[at + 2..].strip_suffix(')')?;
        let thread = inner.starts_with('"');
        let (name, context) = if thread {
            inner[1..].split_once("\", ")?
        } else {
            inner[1..].split_once(", ")?
        };
        let name = name.trim();
        let context = context.trim();
        if name.is_empty() || context.is_empty() {
            return None;
        }
        return Some(Target::Channel {
            name: name.to_lowercase(),
            context: context.to_lowercase(),
            thread,
        });
    }
    let name = title.split(" (").next()?.trim().trim_start_matches('@');
    (!name.is_empty()).then(|| Target::DirectMessage(name.to_lowercase()))
}

/// The notification's title with its thread under the name it has now.
/// Openbar's own bot renames a session's thread once the session has a name,
/// often moments after the notification of its first message, and Discord finds
/// a thread only by its present name. Other titles stay as they are.
pub(crate) fn retitled(
    title: &str,
    now: impl FnOnce(&str) -> NamedThread,
) -> Result<String, String> {
    let Some(Target::Channel {
        name,
        context,
        thread,
    }) = target(title)
    else {
        return Ok(title.into());
    };
    // A text channel's name holds no spaces, so one with spaces is a thread too.
    if !thread && !name.contains(' ') {
        return Ok(title.into());
    }
    let current = match now(&name) {
        NamedThread::Unknown => return Ok(title.into()),
        NamedThread::Several => return Err("wrongChat".into()),
        NamedThread::Now(current) => current.trim().to_lowercase(),
    };
    if current == name {
        return Ok(title.into());
    }
    let renamed = if thread {
        format!("Openbar (\"{current}\", {context})")
    } else {
        format!("Openbar (#{current}, {context})")
    };
    // A name that reads as another conversation once in a title is not used.
    let wanted = Target::Channel {
        name: current,
        context,
        thread,
    };
    (target(&renamed) == Some(wanted))
        .then_some(renamed)
        .ok_or_else(|| "wrongChat".into())
}

/// What to type in Discord's quick switcher (Ctrl+K) to list the conversation:
/// `#` lists text channels and threads, `@` people.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn switcher_query(target: &Target) -> String {
    match target {
        Target::Channel { name, .. } => format!("#{name}"),
        Target::DirectMessage(name) => format!("@{name}"),
    }
}

/// Whether a quick switcher result, labelled `Name, Kind, Server`, names the
/// conversation: `Some(true)` when it also names the server the notification gave.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn switcher_result_matches(target: &Target, result: &str) -> Option<bool> {
    let result = strip_direction_marks(result).to_lowercase();
    let first = result.split(", ").next()?.trim();
    let wanted = match target {
        Target::Channel { name, .. } | Target::DirectMessage(name) => name,
    };
    if first.trim_start_matches(['#', '@']) != wanted.as_str() {
        return None;
    }
    let last = result.rsplit(", ").next().unwrap_or_default().trim();
    Some(matches!(target, Target::Channel { context, .. } if last == context))
}

/// How a shown conversation passed: the window title names the notification's
/// server, or only the category or parent channel matched, which another server
/// can share (every new server has `#general` under `Text Channels`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Matched {
    Server,
    Placement,
}

// Windows needs to know how a conversation passed, so only Linux asks whether.
#[cfg_attr(windows, allow(dead_code))]
pub(crate) fn matches_target(
    target: &Target,
    composer: &str,
    window: &str,
    placement: &Placement,
) -> bool {
    match_target(target, composer, window, placement).is_some()
}

pub(crate) fn match_target(
    target: &Target,
    composer: &str,
    window: &str,
    placement: &Placement,
) -> Option<Matched> {
    let composer = strip_direction_marks(composer).to_lowercase();
    let window = strip_direction_marks(window).to_lowercase();
    match target {
        Target::Channel {
            name,
            context,
            thread,
        } => {
            let hash = format!("#{name}");
            let quoted = format!("\"{name}\"");
            // A thread's box reads `Message "thread"`, a channel's `Message #channel`.
            let labelled =
                composer.contains(&quoted) || (!*thread && contains_name(&composer, &hash));
            if !labelled {
                return None;
            }
            let same = |found: &Option<String>| {
                found.as_deref().is_some_and(|found| {
                    strip_direction_marks(found).trim().to_lowercase() == *context
                })
            };
            // The window title names the server after the conversation's own label.
            let rest = window.replacen(&quoted, " ", 1).replacen(&hash, " ", 1);
            if titles_name(&rest, context) {
                Some(Matched::Server)
            } else if same(&placement.parent_channel) || (!*thread && same(&placement.category)) {
                Some(Matched::Placement)
            } else {
                None
            }
        }
        Target::DirectMessage(name) => (contains_name(&composer, &format!("@{name}"))
            && titles_name(&window, &format!("@{name}")))
        .then_some(Matched::Server),
    }
}

/// Whether the switcher's search field holds all of the query.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn holds_query(field: &str, query: &str) -> bool {
    strip_direction_marks(field).trim().to_lowercase() == query.trim().to_lowercase()
}

/// Follows the quick switcher's list until it answers the query. The switcher
/// opens with the recent conversations and keeps them until Discord has
/// searched, so a list that stopped changing counts only when it isn't that one
/// any more and names the conversation. Otherwise the list there is when the
/// time runs out is the answer.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) struct Settling {
    opened: Vec<(String, String)>,
    last: Vec<(String, String)>,
}

#[cfg_attr(not(windows), allow(dead_code))]
impl Settling {
    /// How long Discord may take to list the conversation.
    pub(crate) const LONGEST: Duration = Duration::from_millis(4000);

    /// Starts from the list the switcher opened with, before the query.
    pub(crate) fn new(opened: Vec<(String, String)>) -> Self {
        Self {
            last: opened.clone(),
            opened,
        }
    }

    /// One reading of the list, as (id, label): the results once they're in.
    pub(crate) fn read(
        &mut self,
        target: &Target,
        typed: bool,
        now: Vec<(String, String)>,
        waited: Duration,
    ) -> Option<Vec<(String, String)>> {
        let named = now
            .iter()
            .any(|(_, label)| switcher_result_matches(target, label).is_some());
        if waited >= Self::LONGEST {
            return Some(if typed { now } else { Vec::new() });
        }
        if typed && named && now == self.last && now != self.opened {
            return Some(now);
        }
        self.last = now;
        None
    }
}

/// The server a quick switcher result names last (`Name, Kind, Server`).
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn switcher_result_server(result: &str) -> String {
    let result = strip_direction_marks(result).to_lowercase();
    result
        .rsplit(", ")
        .next()
        .unwrap_or_default()
        .trim()
        .to_string()
}

/// Whether the window title names a server, once Discord has switched to it.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn window_names_server(window: &str, server: &str) -> bool {
    let window = strip_direction_marks(window).to_lowercase();
    !server.is_empty() && titles_name(&window, server)
}

/// Which quick switcher results to open for the conversation, in order.
#[cfg_attr(not(windows), allow(dead_code))]
#[derive(Debug, PartialEq)]
pub(crate) struct SwitcherPlan {
    /// The results' labels; they stay the same each time the switcher opens,
    /// unlike their ids, which carry the list's position and a per-open id.
    pub labels: Vec<String>,
    /// A result on the notification's server exists, so the opened conversation
    /// must pass by the server the window title names.
    pub by_server: bool,
    /// Several results share the name and the notification named only a
    /// category or parent channel: every one is opened, and Openbar sends only
    /// when exactly one passes.
    pub exhaustive: bool,
}

#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn switcher_plan(
    target: &Target,
    results: &[String],
    limit: usize,
) -> Option<SwitcherPlan> {
    let matched: Vec<(&String, bool)> = results
        .iter()
        .filter_map(|label| switcher_result_matches(target, label).map(|same| (label, same)))
        .collect();
    if matched.is_empty() {
        return None;
    }
    // Two results with one label cannot be told apart when the switcher opens again.
    if matched
        .iter()
        .enumerate()
        .any(|(at, (label, _))| matched[..at].iter().any(|(other, _)| other == label))
    {
        return None;
    }
    if matched.iter().any(|(_, same)| *same) {
        return Some(SwitcherPlan {
            labels: matched
                .into_iter()
                .filter(|(_, same)| *same)
                .map(|(label, _)| label.clone())
                .take(limit)
                .collect(),
            by_server: true,
            exhaustive: false,
        });
    }
    // Two people with one name pass the same checks, and opening a result
    // starts a direct message with that person.
    if matches!(target, Target::DirectMessage(_)) && matched.len() > 1 {
        return None;
    }
    if matched.len() > limit {
        return None;
    }
    Some(SwitcherPlan {
        exhaustive: matched.len() > 1,
        labels: matched
            .into_iter()
            .map(|(label, _)| label.clone())
            .collect(),
        by_server: false,
    })
}

/// Whether a window title holds the name as one whole part: Discord parts its
/// titles with ` | ` and ` - `, so `@Alex` is not `@Alex Smith` and `Openbar` is
/// not `my Openbar` or `Openbar Dev`.
fn titles_name(title: &str, name: &str) -> bool {
    let separator = |ch: Option<char>| ch.is_none_or(|ch| matches!(ch, '|' | '-' | ')'));
    title.match_indices(name).any(|(start, _)| {
        let before = &title[..start];
        let after = &title[start + name.len()..];
        let edge_before = before.is_empty()
            || (before.ends_with(char::is_whitespace)
                && separator(before.trim_end().chars().next_back()));
        let edge_after = after.is_empty()
            || (after.starts_with(char::is_whitespace)
                && separator(after.trim_start().chars().next()));
        edge_before && edge_after
    })
}

fn contains_name(haystack: &str, name: &str) -> bool {
    haystack.match_indices(name).any(|(start, _)| {
        let before = haystack[..start].chars().next_back();
        let after = haystack[start + name.len()..].chars().next();
        let boundary =
            |ch: Option<char>| ch.is_none_or(|ch| !ch.is_alphanumeric() && ch != '-' && ch != '_');
        boundary(before) && boundary(after)
    })
}

/// Chromium's empty editor can report a zero-width placeholder character, and some
/// builds report the placeholder ("Message #general", the editor's name) as text.
pub(crate) fn is_blank(value: &str, editor_name: &str) -> bool {
    let normalize = |text: &str| {
        text.chars()
            .filter(|ch| {
                !ch.is_whitespace()
                    && !matches!(
                        ch,
                        '\u{200b}' | '\u{200c}' | '\u{200d}' | '\u{2060}' | '\u{feff}'
                    )
            })
            .collect::<String>()
            .to_lowercase()
    };
    let value = normalize(value);
    value.is_empty() || (!editor_name.trim().is_empty() && value == normalize(editor_name))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn channel(name: &str, context: &str, thread: bool) -> Option<Target> {
        Some(Target::Channel {
            name: name.into(),
            context: context.into(),
            thread,
        })
    }

    #[test]
    fn identifies_channel_and_direct_message() {
        assert_eq!(
            target("Alicja (#general, TEST)"),
            channel("general", "test", false)
        );
        assert_eq!(
            target("Alicja"),
            Some(Target::DirectMessage("alicja".into()))
        );
        assert_eq!(target("Discord"), None);
    }

    /// Titles as the Windows client sent them (2026-12-20), isolates included.
    #[test]
    fn reads_titles_wrapped_in_direction_isolates() {
        assert_eq!(
            target(
                "\u{2068}OpenBarW\u{2069} (\u{2068}#ogólny\u{2069}, \u{2068}Kanały tekstowe\u{2069})"
            ),
            channel("ogólny", "kanały tekstowe", false)
        );
        assert_eq!(
            target(
                "\u{2068}OpenBarW\u{2069} (\u{2068}\"Openbar · Nowe zadanie\"\u{2069}, \u{2068}ogólny\u{2069})"
            ),
            channel("openbar · nowe zadanie", "ogólny", true)
        );
        assert_eq!(
            target(
                "\u{2068}OpenBarW\u{2069} (\u{2068}#Openbar · Zgłoszenie #570 w Openbar\u{2069}, \u{2068}my OpenBar\u{2069})"
            ),
            channel("openbar · zgłoszenie #570 w openbar", "my openbar", false)
        );
        assert_eq!(
            target("\u{2068}Thanos encore\u{2069}"),
            Some(Target::DirectMessage("thanos encore".into()))
        );
    }

    #[test]
    fn a_renamed_thread_is_looked_for_by_its_present_name() {
        let title = "\u{2068}OpenBarW\u{2069} (\u{2068}\"Openbar · openbar-21\"\u{2069}, \u{2068}ogólny\u{2069})";
        let now = |current: &'static str| {
            move |name: &str| {
                assert_eq!(name, "openbar · openbar-21");
                NamedThread::Now(current.into())
            }
        };
        let renamed = retitled(title, now("Openbar · Dobra jesteś?")).unwrap();
        assert_eq!(
            target(&renamed),
            channel("openbar · dobra jesteś?", "ogólny", true)
        );
        // Still called that, or no thread of the bot's: as the notification says.
        assert_eq!(retitled(title, now("Openbar · openbar-21")).unwrap(), title);
        assert_eq!(retitled(title, |_| NamedThread::Unknown).unwrap(), title);
        // Two threads went by it, or the name can't be told apart in a title.
        assert_eq!(
            retitled(title, |_| NamedThread::Several),
            Err("wrongChat".into())
        );
        assert_eq!(retitled(title, now("a\", b")), Err("wrongChat".into()));
    }

    #[test]
    fn a_thread_titled_like_a_channel_is_renamed_and_channels_and_people_are_not() {
        let thread = "OpenBarW (#Openbar · openbar-21, my OpenBar)";
        let renamed = retitled(thread, |_| NamedThread::Now("Openbar · Tests".into())).unwrap();
        assert_eq!(
            target(&renamed),
            channel("openbar · tests", "my openbar", false)
        );
        for title in ["Alicja (#general, Friends)", "Alicja", "Discord"] {
            let kept = retitled(title, |_| panic!("{title} is no thread of the bot's"));
            assert_eq!(kept.unwrap(), title);
        }
    }

    /// The switcher as Discord 1.0.9275 showed it (2026-12-25): the recent
    /// conversations stay listed for a while after the query is typed.
    #[test]
    fn waits_for_the_switcher_to_answer_the_query() {
        let target = target("OpenBarW (\"Openbar · Tests\", general)").unwrap();
        let list = |labels: &[&str]| -> Vec<(String, String)> {
            labels
                .iter()
                .enumerate()
                .map(|(at, label)| (format!("quick-switcher-uid_1-item-{at}"), label.to_string()))
                .collect()
        };
        let ms = Duration::from_millis;
        let recent = list(&[
            "general, Text channel, A",
            "Openbar · Tests, Private thread, A",
        ]);
        let both = list(&[
            "Openbar · Tests, Private thread, A",
            "Openbar · Tests, Private thread, B",
        ]);
        let mut settling = Settling::new(recent.clone());
        // Unchanged, though it names the conversation: the search isn't done.
        for at in [150, 300, 450] {
            assert_eq!(settling.read(&target, true, recent.clone(), ms(at)), None);
        }
        // Discord lists something else on the way, and then nothing for a moment.
        let other = list(&["openbar, Text channel, A"]);
        for (at, now) in [(600, &other), (750, &other), (900, &Vec::new())] {
            assert_eq!(settling.read(&target, true, now.clone(), ms(at)), None);
        }
        // The answer counts once it stays, with the whole query typed.
        assert_eq!(settling.read(&target, true, both.clone(), ms(1050)), None);
        assert_eq!(settling.read(&target, false, both.clone(), ms(1200)), None);
        assert_eq!(
            settling.read(&target, true, both.clone(), ms(1350)),
            Some(both)
        );
        // Out of time: what is listed, and nothing when the query never got in.
        let mut settling = Settling::new(recent.clone());
        assert_eq!(
            settling.read(&target, true, other.clone(), Settling::LONGEST),
            Some(other.clone())
        );
        assert_eq!(
            settling.read(&target, false, recent, Settling::LONGEST),
            Some(Vec::new())
        );
    }

    #[test]
    fn the_search_field_holds_the_query_whatever_its_marks_and_case() {
        assert!(holds_query("#Openbar · Tests", "#openbar · tests"));
        assert!(holds_query("\u{2068}#openbar\u{2069} ", "#openbar"));
        assert!(!holds_query("#openb", "#openbar"));
        assert!(!holds_query("", "#openbar"));
    }

    #[test]
    fn picks_the_conversation_among_switcher_results() {
        let general = target("Alicja (#ogólny, my OpenBar)").unwrap();
        assert_eq!(switcher_query(&general), "#ogólny");
        assert_eq!(
            switcher_result_matches(&general, "ogólny, Kanał tekstowy, my OpenBar"),
            Some(true)
        );
        assert_eq!(
            switcher_result_matches(&general, "ogólny, Kanał tekstowy, Puszka Glacy"),
            Some(false)
        );
        assert_eq!(
            switcher_result_matches(&general, "ogólny-2, Kanał tekstowy, my OpenBar"),
            None
        );
        let thread = target("A (\"Openbar · Grafiki\", ogólny)").unwrap();
        assert_eq!(
            switcher_result_matches(&thread, "Openbar · Grafiki, Wątek prywatny, my OpenBar"),
            Some(false)
        );
        let dm = target("Thanos encore").unwrap();
        assert_eq!(switcher_query(&dm), "@thanos encore");
        assert_eq!(
            switcher_result_matches(&dm, "Thanos encore, użytkownik, devkowboj"),
            Some(false)
        );
        assert_eq!(switcher_result_matches(&dm, "Thanos, użytkownik, t"), None);
    }

    #[test]
    fn checks_category_and_parent_channel_where_the_title_lacks_them() {
        let none = Placement::default();
        let in_category = target("A (#ogólny, Kanały tekstowe)").unwrap();
        let placed = Placement {
            category: Some("Kanały tekstowe".into()),
            parent_channel: None,
        };
        let window = "#ogólny | my OpenBar - Discord";
        assert!(matches_target(
            &in_category,
            "Napisz na #ogólny",
            window,
            &placed
        ));
        assert!(!matches_target(
            &in_category,
            "Napisz na #ogólny",
            window,
            &none
        ));
        let elsewhere = Placement {
            category: Some("Kanały głosowe".into()),
            parent_channel: None,
        };
        assert!(!matches_target(
            &in_category,
            "Napisz na #ogólny",
            window,
            &elsewhere
        ));

        let thread = target("A (\"Openbar · Nowe zadanie\", ogólny)").unwrap();
        let window = "\"Openbar · Nowe zadanie\" | my OpenBar - Discord";
        let composer = "Napisz na \"Openbar · Nowe zadanie\"";
        let under = |parent: &str| Placement {
            category: Some("Kanały tekstowe".into()),
            parent_channel: Some(parent.into()),
        };
        assert!(matches_target(&thread, composer, window, &under("ogólny")));
        assert!(!matches_target(&thread, composer, window, &under("random")));
        assert!(!matches_target(&thread, composer, window, &none));
        // A channel box never stands in for the thread's.
        assert!(!matches_target(
            &thread,
            "Napisz na #openbar · nowe zadanie",
            window,
            &under("ogólny")
        ));
    }

    /// Every new server has `#general` under `Text Channels`: a notification that
    /// names only the category never settles which server it came from.
    #[test]
    fn a_shared_category_is_not_proof_of_the_server() {
        let general = target(
            "\u{2068}Alicja\u{2069} (\u{2068}#general\u{2069}, \u{2068}Text Channels\u{2069})",
        )
        .unwrap();
        let placed = Placement {
            category: Some("Text Channels".into()),
            parent_channel: None,
        };
        assert_eq!(
            match_target(
                &general,
                "Message #general",
                "#general | Server B - Discord",
                &placed
            ),
            Some(Matched::Placement)
        );
        let on_server = target("Alicja (#general, Server A)").unwrap();
        assert_eq!(
            match_target(
                &on_server,
                "Message #general",
                "#general | Server A - Discord",
                &Placement::default()
            ),
            Some(Matched::Server)
        );
        let dm = target("Alicja").unwrap();
        assert_eq!(
            match_target(&dm, "Message @Alicja", "@Alicja", &Placement::default()),
            Some(Matched::Server)
        );
    }

    #[test]
    fn plans_which_switcher_results_to_open() {
        let labels = |items: &[&str]| items.iter().map(|s| s.to_string()).collect::<Vec<_>>();
        let in_category = target("A (#general, Text Channels)").unwrap();
        let two_servers = labels(&[
            "general, Text channel, Server B",
            "general-chat, Text channel, Server A",
            "general, Text channel, Server A",
        ]);
        assert_eq!(
            switcher_plan(&in_category, &two_servers, 6),
            Some(SwitcherPlan {
                labels: labels(&[
                    "general, Text channel, Server B",
                    "general, Text channel, Server A"
                ]),
                by_server: false,
                exhaustive: true,
            })
        );
        // One result with the name: nothing else can pass.
        assert_eq!(
            switcher_plan(&in_category, &two_servers[..2], 6),
            Some(SwitcherPlan {
                labels: labels(&["general, Text channel, Server B"]),
                by_server: false,
                exhaustive: false,
            })
        );
        assert_eq!(switcher_plan(&in_category, &two_servers, 1), None);
        assert_eq!(
            switcher_plan(&in_category, &labels(&["general-chat, Text channel, A"]), 6),
            None
        );

        let on_server = target("A (#general, Server A)").unwrap();
        assert_eq!(
            switcher_plan(&on_server, &two_servers, 6),
            Some(SwitcherPlan {
                labels: labels(&["general, Text channel, Server A"]),
                by_server: true,
                exhaustive: false,
            })
        );

        // Identical labels cannot be told apart once the switcher opens again.
        let twins = labels(&["general, Text channel, S", "general, Text channel, S"]);
        assert_eq!(switcher_plan(&in_category, &twins, 6), None);

        let dm = target("Thanos encore").unwrap();
        assert_eq!(
            switcher_plan(&dm, &labels(&["Thanos encore, user, devkowboj"]), 6),
            Some(SwitcherPlan {
                labels: labels(&["Thanos encore, user, devkowboj"]),
                by_server: false,
                exhaustive: false,
            })
        );
        // Opening a person's result starts a DM with them; two namesakes stop here.
        assert_eq!(
            switcher_plan(
                &dm,
                &labels(&[
                    "Thanos encore, user, devkowboj",
                    "Thanos encore, user, other"
                ]),
                6
            ),
            None
        );
    }

    #[test]
    fn reads_the_server_of_a_switcher_result() {
        assert_eq!(
            switcher_result_server(
                "\u{2068}ogólny\u{2069}, Kanał tekstowy, \u{2068}my OpenBar\u{2069}"
            ),
            "my openbar"
        );
        assert!(window_names_server(
            "#ogólny | my OpenBar - Discord",
            "my openbar"
        ));
        assert!(!window_names_server(
            "#ogólny | my OpenBar2 - Discord",
            "my openbar"
        ));
        assert!(!window_names_server("#ogólny | my OpenBar - Discord", ""));
    }

    /// A name the window title only starts with names someone or somewhere else.
    #[test]
    fn a_longer_name_in_the_window_title_is_not_a_match() {
        let none = Placement::default();
        let alex = target("Alex").unwrap();
        assert!(!matches_target(
            &alex,
            "Message @Alex Smith",
            "@Alex Smith - Discord",
            &none
        ));
        assert!(matches_target(
            &alex,
            "Message @Alex",
            "@Alex - Discord",
            &none
        ));
        assert!(matches_target(&alex, "Message @Alex", "(2) @Alex", &none));
        let general = target("Bob (#general, Openbar)").unwrap();
        for window in [
            "#general | Openbar Dev - Discord",
            "#general | my Openbar - Discord",
        ] {
            assert!(
                !matches_target(&general, "Message #general", window, &none),
                "{window}"
            );
        }
        assert!(!window_names_server(
            "#general | openbar dev - discord",
            "openbar"
        ));
        assert!(window_names_server(
            "Discord | #general | Openbar",
            "openbar"
        ));
    }

    #[test]
    fn treats_only_an_empty_editor_as_blank() {
        assert!(is_blank("", "Message #general"));
        assert!(is_blank("\u{feff}", "Message #general"));
        assert!(is_blank(" \n\u{200b}", "Message #general"));
        assert!(is_blank("Message #general", "Message #general"));
        assert!(!is_blank("half written", "Message #general"));
        assert!(!is_blank("Message", "Message #general"));
        assert!(!is_blank("x", ""));
        assert!(is_blank("", ""));
    }

    #[test]
    fn only_the_stable_client_gets_replies() {
        for id in [
            "com.squirrel.Discord.Discord",
            "discord",
            "com.discordapp.Discord",
        ] {
            assert!(is_stable_client(id), "{id}");
        }
        for id in [
            "com.squirrel.DiscordCanary.DiscordCanary",
            "discord-canary",
            "discord-ptb",
            "com.discordapp.DiscordCanary",
            "slack",
        ] {
            assert!(!is_stable_client(id), "{id}");
        }
    }

    #[test]
    fn matches_the_titles_discord_uses() {
        let none = Placement::default();
        let channel = target("Alicja (#general, TEST)").unwrap();
        for window in [
            "#general | TEST",
            "(3) #general | TEST",
            "\u{2022} #general | TEST",
            "Discord | #general | TEST",
        ] {
            assert!(
                matches_target(&channel, "Message #general", window, &none),
                "{window}"
            );
        }
        let dm = target("Alicja").unwrap();
        assert!(matches_target(&dm, "Message @Alicja", "@Alicja", &none));
        assert!(matches_target(
            &dm,
            "Napisz do @Alicja",
            "(1) @Alicja",
            &none
        ));
        assert!(!matches_target(&dm, "Message @Alicja2", "@Alicja2", &none));
        assert!(!matches_target(
            &dm,
            "Message #general",
            "#general | TEST",
            &none
        ));
    }

    #[test]
    fn never_sends_to_another_channel_or_server() {
        let none = Placement::default();
        let expected = target("Alicja (#general, TEST)").unwrap();
        assert!(matches_target(
            &expected,
            "Napisz na #general",
            "#general - TEST - Discord",
            &none
        ));
        assert!(!matches_target(
            &expected,
            "Napisz na #general",
            "#general - Friends - Discord",
            &none
        ));
        assert!(!matches_target(
            &expected,
            "Napisz na #general-chat",
            "#general - TEST - Discord",
            &none
        ));
        // A channel named like the server does not stand in for the server.
        let named = target("Alicja (#test, TEST)").unwrap();
        assert!(!matches_target(
            &named,
            "Napisz na #test",
            "#test | Friends - Discord",
            &none
        ));
    }
}
