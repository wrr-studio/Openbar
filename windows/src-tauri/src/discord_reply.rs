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

/// What to type in Discord's quick switcher (Ctrl+K) to list the conversation:
/// `#` lists text channels and threads, `@` people.
pub(crate) fn switcher_query(target: &Target) -> String {
    match target {
        Target::Channel { name, .. } => format!("#{name}"),
        Target::DirectMessage(name) => format!("@{name}"),
    }
}

/// Whether a quick switcher result, labelled `Name, Kind, Server`, names the
/// conversation: `Some(true)` when it also names the server the notification gave.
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

pub(crate) fn matches_target(
    target: &Target,
    composer: &str,
    window: &str,
    placement: &Placement,
) -> bool {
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
                return false;
            }
            let same = |found: &Option<String>| {
                found.as_deref().is_some_and(|found| {
                    strip_direction_marks(found).trim().to_lowercase() == *context
                })
            };
            // The window title names the server after the conversation's own label.
            let rest = window.replacen(&quoted, " ", 1).replacen(&hash, " ", 1);
            contains_name(&rest, context)
                || same(&placement.parent_channel)
                || (!*thread && same(&placement.category))
        }
        Target::DirectMessage(name) => {
            contains_name(&composer, &format!("@{name}"))
                && contains_name(&window, &format!("@{name}"))
        }
    }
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
