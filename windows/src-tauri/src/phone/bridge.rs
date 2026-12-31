// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Phone approvals through a Telegram bot (#214), as the Mac's
//! `TelegramBridge.swift` does them. While the person is away from the PC,
//! each request a session waits on goes to their phone with the island's
//! buttons; a tap or a typed reply comes back into the session the way the
//! island's does. Only the Telegram account linked in Settings, in its
//! private chat with the bot, is listened to.
//!
//! Three threads: one reads Telegram's updates, one sends (one call at a
//! time, a moment apart), one looks at the sessions when they change and
//! every few seconds. The network and the system are behind `Api` and
//! `Host`, so the logic is tested without either.
//!
//! With the bot's threads on (BotFather's Threaded Mode), each session gets
//! its own thread in the chat, opened by a picture of its figure; what is
//! written there goes to that session.

use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex, Weak};
use std::thread;
use std::time::{Duration, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use super::channel::Channel;
use super::control::{self, RecentRow, UsageEntry};
use super::messages::{self, Action, Button, Footer, Message, Outcome, Picked, Settings};
use super::steps::{Steps, StepsAction};
use super::voice;
use crate::sessions::background::{NewSessionModel, RecentFolder};
use crate::sessions::finish;
use crate::sessions::hook_message::Decision;
use crate::sessions::models::{ChatRole, Permission, Provider, Session};

/// Why a Bot API call failed.
#[derive(Clone, Debug, PartialEq)]
pub enum Failure {
    /// The token was revoked or never was one.
    Unauthorized,
    /// Something else reads this bot's updates: a webhook, or Openbar on
    /// another computer with the same bot.
    Conflict,
    /// Too many calls; Telegram says how many seconds to wait.
    TooMany(u64),
    Refused(String),
    /// Something in the bot's setup to fix, a code Settings shows
    /// (Discord's `intentOff`, `missingAccess`, `sharedChannel`).
    Problem(String),
    Network,
}

/// Why /screen's picture wasn't taken.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ShotFailure {
    Failed,
    /// On Wayland, no tool that can take it (grim, Spectacle) is installed.
    #[cfg_attr(windows, allow(dead_code))]
    NoTool,
}

/// A file that goes with a Bot API call, as multipart/form-data.
#[derive(Clone, Debug, PartialEq)]
pub struct Upload {
    /// The form's field: photo, document, or a name `attach://` points at.
    pub field: String,
    pub name: String,
    pub mime: String,
    pub data: Vec<u8>,
}

pub trait Transport: Send + Sync {
    fn call(&self, method: &str, body: &Value, timeout: Duration) -> Result<Value, Failure>;
    /// A call with files: the fields, then the files.
    fn upload(
        &self,
        _method: &str,
        _fields: &[(String, String)],
        _files: &[Upload],
    ) -> Result<Value, Failure> {
        Err(Failure::Network)
    }
    /// A file sent to the bot, by the path `getFile` gave.
    fn download(&self, _file_path: &str) -> Result<Vec<u8>, Failure> {
        Err(Failure::Network)
    }
}

/// Makes a transport for a bot's token.
pub trait Api: Send + Sync {
    fn connect(&self, token: &str) -> Arc<dyn Transport>;
}

/// What the bridge needs from the app and the system.
/// Why a voice note gave no words.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum VoiceFailure {
    /// Voice replies' speech model isn't on this computer yet.
    NoModel,
    /// The model wouldn't load, or recognition failed.
    Failed,
}

#[path = "finishing.rs"]
mod finishing;
use finishing::Finishing;
pub use finishing::Take;

pub trait Host: Send + Sync {
    /// Where finishing a session's work is (#618), and its steps, as the
    /// island takes them.
    fn finish_status(&self, _session: &str, _look: finish::Look) -> Option<finish::Status> {
        None
    }
    fn finish_commit(
        &self,
        _session: &str,
        _head: &str,
        _files: &[String],
        _message: &str,
        _branch: Option<&str>,
    ) -> Result<String, finish::Problem> {
        Err(finish::Problem::Working)
    }
    fn finish_open_pr(
        &self,
        _session: &str,
        _head: &str,
        _branch: Option<&str>,
    ) -> Result<finish::Opened, finish::Problem> {
        Err(finish::Problem::Working)
    }
    fn finish_log(&self, _session: &str, _check: &str) -> Result<String, finish::Problem> {
        Err(finish::Problem::NoLog)
    }
    fn finish_clean_up(
        &self,
        _session: &str,
        _head: &str,
        _anyway: bool,
    ) -> Result<(), finish::Problem> {
        Err(finish::Problem::Working)
    }
    fn finish_keep(&self, _session: &str, _head: &str) -> Result<(), finish::Problem> {
        Err(finish::Problem::Working)
    }
    /// Answers a request as the island would, from the phone.
    fn decide(
        &self,
        session: &str,
        request: &str,
        decision: Decision,
        revision: Option<&str>,
    ) -> bool;
    /// Types a reply into a session, with pictures (their files): None when
    /// it went, else why not. `hide_code`: Don't send code is on where it
    /// was written, so no pictures go back and the agent isn't told they
    /// would (#497).
    fn reply(
        &self,
        session: &str,
        text: &str,
        images: &[String],
        hide_code: bool,
    ) -> Option<&'static str>;
    /// Keeps a picture from the phone as a private file for a reply: its path.
    fn keep_image(&self, bytes: &[u8]) -> Option<String>;
    /// A voice note's words, from its sound at 16 kHz, mono, through voice
    /// replies' speech model. Where there is none, none.
    fn transcribe(&self, _sound: &[f32]) -> Result<String, VoiceFailure> {
        Err(VoiceFailure::Failed)
    }
    /// The session's figure as the island draws it, a PNG; none when the
    /// island doesn't answer in time.
    fn figure(&self, session: &Session) -> Option<Vec<u8>>;
    /// A PNG of the screen the pointer is on, its long side at most 2560
    /// pixels, or why it couldn't be taken.
    fn screenshot(&self) -> Result<Vec<u8>, ShotFailure>;
    /// Codex's Always: every request of the turn under way is allowed.
    fn auto_allow(&self, session: &str);
    fn locked(&self) -> bool;
    fn idle(&self) -> f64;
    /// Minutes since midnight, local time.
    fn minute(&self) -> u32;
    /// The same of another moment, for the times a card shows.
    fn minute_at(&self, at: f64) -> u32;
    /// Today, 0 for Sunday, as quiet hours count days.
    fn weekday(&self) -> u32;
    /// Do Not Disturb, or none where the system doesn't tell.
    fn focus_on(&self) -> Option<bool>;
    fn now(&self) -> f64;
    fn computer(&self) -> String;
    /// Settings shows what changed.
    fn changed(&self, status: &Status);
    /// Whether the bot reaches the person now: switched on, linked, its
    /// token good, and the chat takes its messages. Discord's webhook keeps
    /// quiet meanwhile (#497).
    fn sends(&self, _on: bool) {}
    fn save(&self, stored: &Stored);
    fn save_token(&self, token: Option<&str>) -> bool;
    fn qr(&self, text: &str) -> Option<String>;
    /// Writes the switch to the prefs, as Settings shows it. Called with the
    /// bridge's state let go: the prefs come back through `set_settings`.
    fn set_enabled(&self, on: bool);
    /// Stops a session's turn as the island's Stop does: None when it went,
    /// else why not ("waiting", "idle", "unreachable").
    fn stop(&self, session: &str) -> Option<&'static str>;
    /// The folders New session offers, most recently used first.
    fn recent_folders(&self) -> Vec<RecentFolder>;
    /// The agents New session can start on this computer, in its order.
    fn startable(&self) -> Vec<Provider>;
    /// Starts a session in a folder with a prompt, as New session would,
    /// with the model and effort picked on the phone (#497; None for the
    /// agent's and the model's own) and the pictures sent with the prompt
    /// (their files, #597): None when it started, else the problem's code
    /// or the agent's words.
    #[allow(clippy::too_many_arguments)]
    fn start(
        &self,
        folder: &RecentFolder,
        agent: Provider,
        prompt: &str,
        images: &[String],
        model: Option<&str>,
        effort: Option<&str>,
    ) -> Option<String>;
    /// The models an agent can start with, as New session lists them
    /// (#497); none for an agent it offers no models for.
    fn models(&self, agent: Provider, config_home: Option<&str>) -> Vec<NewSessionModel>;
    /// Whether, and how, a session's model can change from the phone.
    fn model_change(&self, session: &str) -> Option<ModelChange>;
    /// Why a session can't take a model now ("working", "waiting"): Claude
    /// Code takes one between turns. None when it can.
    fn model_refusal(&self, session: &str) -> Option<&'static str>;
    /// Switches a session's model and effort from its next turn (`model`
    /// None the agent's default, `effort` "" the model's own, None left as
    /// it is), counting it switched once the agent says so. `expected` is
    /// the model's name, as Claude Code says it.
    fn change_model(
        &self,
        session: &str,
        model: Option<&str>,
        effort: Option<&str>,
        expected: Option<&str>,
    ) -> ModelSwitch;
    /// Whether, and how, a session's mode can change from the phone (#497).
    fn mode_change(&self, _session: &str) -> Option<ModeChange> {
        None
    }
    /// Puts a session in a mode from the phone (#497): Claude Code between
    /// its turns, a Codex thread the island runs from its next turn.
    fn change_mode(&self, _session: &str, _mode: control::Mode) -> ModeSwitch {
        ModeSwitch::Refused("unreachable")
    }
    /// Compacts a session's conversation, as the island's Compact does
    /// (#497): None once it began, else why not.
    fn compact(&self, _session: &str) -> Option<&'static str> {
        Some("unreachable")
    }
    /// The plan limits the island read last, and whether it shows them as
    /// used (#497). Nothing is asked of the agents.
    fn usage(&self) -> (Vec<UsageEntry>, bool) {
        (Vec::new(), false)
    }
    /// Whether plan limits are read at all: the AI section, or Sessions'
    /// plan limits, is on (#497).
    fn reads_limits(&self) -> bool {
        true
    }
    /// The local time's distance from UTC, in seconds.
    fn utc_offset(&self) -> i64 {
        0
    }
    /// What Recent lists, newest first, after what the person hid or
    /// cleared (#497).
    fn recent(&self) -> Vec<RecentRow> {
        Vec::new()
    }
    /// Brings back a row Recent listed (#497), in the background or in a
    /// terminal, with the pictures sent with its prompt (#597): None once it
    /// did, else the problem's code or the agent's words.
    fn resume(
        &self,
        _key: &str,
        _background: bool,
        _prompt: Option<&str>,
        _images: &[String],
    ) -> Option<String> {
        Some("unavailable".into())
    }
}

/// How a session's mode changes from the phone (#497).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ModeChange {
    /// Claude Code on this computer: `/plan` typed, and with `cycles` the
    /// other modes by Shift+Tab, its footer read after every press.
    Claude { cycles: bool },
    /// A Codex thread the island runs with no terminal: its settings.
    Codex,
}

/// How a mode change from the phone went (#497).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ModeSwitch {
    Switched,
    /// It was in that mode already: nothing was pressed or typed.
    Already,
    /// Nothing said it switched in time, or its footer never showed it.
    Unchanged,
    /// Why it couldn't go: "working", "waiting", "unreachable".
    Refused(&'static str),
    /// Shift+Tab was pressed but the run was cut short: the mode it shows.
    Stopped(control::Footer),
    /// Shift+Tab was pressed and then the screen couldn't be read.
    Lost,
}

/// How a switch from the phone went (#497).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ModelSwitch {
    Switched,
    /// The model changed; its effort didn't.
    ModelOnly,
    /// Claude Code kept what it had, or said nothing in time.
    Unchanged,
    /// Why it couldn't go: "working", "waiting", "unreachable".
    Refused(&'static str),
}

/// How a session takes another model from the phone (#497).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ModelChange {
    /// Claude Code on this computer: its own /model and /effort, typed.
    Claude,
    /// A Codex thread the island runs with no terminal: its settings.
    Codex,
}

/// The models and efforts sessions were last started with from the phone
/// (#497), by agent and folder, and by agent alone for a folder with none.
/// New session's own choices live in the island's web storage, out of
/// reach here.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Picks {
    /// `agent|folder` (and `agent|`) → the model's key ("" the default).
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub models: BTreeMap<String, String>,
    /// `agent|model|folder` (and `agent|model|`) → the effort ("" the model's own).
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub efforts: BTreeMap<String, String>,
}

impl Picks {
    /// How many folders' picks are kept; past it only the last of all stay.
    const MOST: usize = 400;

    fn model(&self, agent: Provider, folder: &str) -> Option<&str> {
        let agent = agent.key();
        self.models
            .get(&format!("{agent}|{folder}"))
            .or_else(|| self.models.get(&format!("{agent}|")))
            .map(String::as_str)
    }

    fn effort(&self, agent: Provider, model: &str, folder: &str) -> Option<&str> {
        let agent = agent.key();
        self.efforts
            .get(&format!("{agent}|{model}|{folder}"))
            .or_else(|| self.efforts.get(&format!("{agent}|{model}|")))
            .map(String::as_str)
    }

    fn remember(&mut self, agent: Provider, folder: &str, model: &str, effort: Option<&str>) {
        if self.models.len() + self.efforts.len() > Self::MOST {
            self.models.retain(|k, _| k.ends_with('|'));
            self.efforts.retain(|k, _| k.ends_with('|'));
        }
        let agent = agent.key();
        for place in [folder, ""] {
            self.models
                .insert(format!("{agent}|{place}"), model.to_owned());
            if let Some(effort) = effort {
                self.efforts
                    .insert(format!("{agent}|{model}|{place}"), effort.to_owned());
            }
        }
    }
}

/// The linked chat: only its person, in a private chat with the bot.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Link {
    pub chat: i64,
    pub user: i64,
    /// How the person goes by in Telegram, to show in Settings.
    pub name: String,
}

/// A session's place in the chat: its own thread while the bot has threads
/// on, and whether its figure was shown there yet.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Topic {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub thread: Option<i64>,
    /// The thread's name as last set, so a renamed session renames it.
    #[serde(default)]
    pub name: String,
    /// The names it had before that, the latest last: a notification keeps
    /// the one its message came under.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub former: Vec<String>,
    #[serde(default)]
    pub intro: bool,
    /// When it was last used: past the limit, the oldest go.
    #[serde(default)]
    pub used: f64,
}

impl Topic {
    /// Gives the thread another name and keeps the one it had.
    fn rename(&mut self, name: String) {
        let old = std::mem::replace(&mut self.name, name);
        self.former.retain(|n| *n != old && *n != self.name);
        if !old.is_empty() && old != self.name {
            self.former.push(old);
        }
        let extra = self.former.len().saturating_sub(FORMER_KEPT);
        self.former.drain(..extra);
    }

    /// Whether the thread has or had this name (lowercase), as Discord cuts it.
    fn went_by(&self, name: &str) -> bool {
        self.former
            .iter()
            .chain([&self.name])
            .filter(|n| !n.is_empty())
            .any(|n| super::discord::dialect::thread_name(n).to_lowercase() == name)
    }
}

/// A thread's earlier names kept at most.
const FORMER_KEPT: usize = 10;

/// What came of looking for a session's thread by a name it has or had.
#[derive(Clone, Debug, PartialEq)]
pub enum NamedThread {
    /// No session's thread went by it.
    Unknown,
    /// One did, and this is what it's called now.
    Now(String),
    /// More than one did: which one is meant can't be told.
    Several,
}

/// The sessions' places kept at most.
const TOPICS_KEPT: usize = 200;

/// What stays on this computer between runs, beside the token in the secret store.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Stored {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub bot: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub link: Option<Link>,
    /// Each session's place in the chat, by session.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub topics: BTreeMap<String, Topic>,
    /// Discord's application, for the link that adds the bot to a server.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub app: Option<String>,
    /// What sessions were last started with from the phone (#497).
    #[serde(default, skip_serializing_if = "is_unpicked")]
    pub picks: Picks,
}

fn is_unpicked(picks: &Picks) -> bool {
    picks.models.is_empty() && picks.efforts.is_empty()
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LinkingStatus {
    pub code: String,
    pub link: String,
    pub expires: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub qr: Option<String>,
}

/// What Settings shows.
#[derive(Clone, Debug, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    pub supported: bool,
    pub bot: Option<String>,
    pub linked: Option<String>,
    pub linking: Option<LinkingStatus>,
    /// invalidToken, credentialFailed, tokenUnreadable, offline, conflict,
    /// revoked, blocked, codeExpired or tooManyTries; Discord's intentOff,
    /// missingAccess or sharedChannel too.
    pub problem: Option<String>,
    pub checking: bool,
    /// The bot has threads on: each session gets its own thread in the chat.
    pub threads: bool,
    /// Discord: the link that adds the bot to a server, once its token is known.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub invite: Option<String>,
    /// Discord: how many people the linked channel's server has, the bot
    /// left out, so Settings can say (above one) that others may see it.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub members: Option<u64>,
}

struct Linking {
    code: String,
    expires: f64,
    tries: u32,
}

/// A request's message on the phone.
struct Sent {
    serial: u64,
    session: String,
    request: String,
    revision: Option<String>,
    message: Option<i64>,
    text: String,
    /// The same in the session's own thread, and whether it went there.
    chat_text: String,
    in_thread: bool,
    picked: Picked,
    typed: BTreeMap<usize, String>,
    numbers: Vec<u64>,
    answering: bool,
    settled: bool,
}

/// A session's card while the person is away: one message a turn, edited
/// as the session goes on.
struct Card {
    serial: u64,
    turn: String,
    message: Option<i64>,
    /// What it says but for its footer's time; an edit goes only when this changes.
    content: String,
    edited_at: f64,
    /// An edit waiting for the card's message, or for its turn.
    owed: Option<Message>,
    numbers: Vec<u64>,
    paused: bool,
    /// No more edits: the turn ended, or the session went quiet or away.
    done: bool,
    /// The card gave way to the message about its turn's end.
    retired: bool,
}

/// At most one edit of a card this often, in seconds.
const CARD_INTERVAL: f64 = 4.0;

/// A session being started from the phone: its folder, then its agent,
/// then its prompt.
#[derive(Clone)]
struct Starting {
    folder: RecentFolder,
    agent: Option<Provider>,
    /// The message asking for the prompt; a reply to it is the prompt.
    prompt: Option<i64>,
    since: f64,
    /// The thread /new was asked in: a message there, not a reply, is the prompt too.
    thread: Option<i64>,
    /// The model and effort were offered (#497, in `new_steps`): they
    /// start it. An agent that offers none starts with its own.
    picked: bool,
}

/// /resume (#497): the rows offered, the one picked, how it comes back,
/// and the prompt asked for when it needs one.
#[derive(Clone)]
struct Resuming {
    rows: Vec<RecentRow>,
    step: u64,
    row: Option<RecentRow>,
    background: bool,
    prompt: Option<i64>,
    thread: Option<i64>,
    since: f64,
}

/// /model (#497): the session whose model is being picked, and how it
/// takes one; `model_steps` holds what was offered and picked.
struct Choosing {
    session: String,
    change: ModelChange,
}

/// Where an answer goes: the linked chat, in the thread it was asked in.
#[derive(Clone, Copy, Debug, PartialEq)]
struct To {
    chat: i64,
    thread: Option<i64>,
}

impl To {
    fn body(self, text: &str, buttons: Value) -> Value {
        in_thread(message_body(self.chat, text, buttons), self.thread)
    }
}

/// A message the person sent before saying where it goes.
struct Waiting {
    text: String,
    /// Its pictures' files on Telegram, fetched once they have somewhere to go.
    pictures: Vec<String>,
}

/// Photos the phone sends together (an album) come one update each: they
/// are kept until a moment passes with no more, then go as one message,
/// where the first one would.
struct Album {
    pictures: Vec<String>,
    /// The caption, of whichever photo has one.
    caption: String,
    reply_to: Option<i64>,
    to: To,
    /// When its last photo came.
    last: f64,
    /// Its last photo's number, so only the wait that photo started sends it.
    mark: u64,
    /// The person's messages it came in.
    ids: Vec<i64>,
}

/// The longest gap between an album's photos, in seconds.
const ALBUM_GAP: f64 = 1.5;
/// How long an album with a caption waits for more photos before it goes;
/// one without waits for its words (`HOLD_WAIT`).
const ALBUM_WAIT: Duration = if cfg!(test) {
    Duration::from_millis(600)
} else {
    Duration::from_millis(1500)
};
/// At most this many pictures go with one message, as the island's replies take.
const PHONE_PICTURES: usize = 5;
/// What the phone sends that isn't a picture a session can take.
const NOT_PICTURES: [&str; 6] = [
    "document",
    "video",
    "animation",
    "audio",
    "voice",
    "video_note",
];

/// A picture a turn pointed at: its file, and how recently it must have
/// changed to count (a command's must have changed in the turn).
#[derive(Clone, Debug, PartialEq)]
struct Picture {
    path: String,
    since: Option<f64>,
    /// A file the agent linked instead (#497), sent as a document when the
    /// rules let it.
    file: Option<FileRule>,
}

/// What a linked file is checked against (#497): its session's folder, and
/// whether Don't send code is on (then only a PDF goes).
#[derive(Clone, Debug, PartialEq)]
struct FileRule {
    cwd: String,
    hide_code: bool,
}

enum Job {
    Send {
        body: Value,
        /// What goes instead in the session's own thread.
        chat: Option<Value>,
        serial: Option<u64>,
        key: Option<String>,
        session: Option<String>,
        /// About the session: it goes in its thread, after its figure.
        topic: bool,
        /// The turn's last words it carries: sent before on their own, they give way.
        replaces: Option<i64>,
    },
    /// What a session wrote, into its thread (nowhere without one), and
    /// the pictures it names right after it.
    Words {
        session: String,
        text: String,
        entry: Option<i64>,
        pictures: Vec<Picture>,
        turn: Option<f64>,
    },
    /// A message of what a session runs on the way, into its thread
    /// (nowhere without one); its number goes back to its `Steps`.
    Steps {
        session: String,
        serial: u64,
        text: String,
    },
    /// A session's thread and figure, made before anything goes there.
    Place {
        session: String,
    },
    Call {
        method: &'static str,
        body: Value,
    },
    /// A settled request's message, ended with how it went; `tries` so far.
    Settle {
        body: Value,
        tries: u32,
    },
    /// A session's card; its message is kept for the edits that follow.
    Card {
        body: Value,
        session: String,
        serial: u64,
    },
    /// New session's question for the prompt.
    Prompt {
        body: Value,
        agent: Provider,
    },
    /// /resume's question for the prompt (#497), asked at its step.
    ResumePrompt {
        body: Value,
        step: u64,
    },
    /// The pictures a turn pointed at, after the message about its end,
    /// those of turn `turn` that went already left out. With `own`, only
    /// into the session's thread, as its words go.
    Pictures {
        session: String,
        pictures: Vec<Picture>,
        silent: bool,
        turn: Option<f64>,
        own: bool,
    },
    /// Where finishing the session's work is (#618), after its end's message.
    Finish {
        session: String,
    },
}

/// What a handled update leaves to do once the state is let go.
enum Effect {
    Decide {
        key: String,
        session: String,
        request: String,
        decision: Decision,
        revision: Option<String>,
        outcome: Outcome,
    },
    AutoAllow(String),
    /// Linking turns the switch on.
    Enable,
    Reply {
        session: String,
        text: String,
        name: String,
        to: To,
        /// Pictures' files on Telegram, to fetch and send along.
        pictures: Vec<String>,
        /// The person's messages it came in, for a 👍 when it went, written
        /// in the session's own thread.
        ids: Vec<i64>,
        own: bool,
        /// Don't send code, as it was when the reply came.
        hide_code: bool,
    },
    /// A card's or the list's Stop.
    Stop {
        session: String,
        name: String,
        to: To,
    },
    /// /new: the folders to offer.
    Folders {
        to: To,
    },
    /// New session: the agents to offer once a folder is picked.
    Agents {
        folder: usize,
        to: To,
    },
    /// New session: the models to offer once the agent is picked (#497).
    Models {
        agent: Provider,
        /// The step it was asked in: another agent or /new since drops it.
        step: u64,
        to: To,
    },
    /// New session, with its prompt, its pictures' files on Telegram, and the
    /// model's key and effort picked on the phone (None: the agent's own).
    Start {
        folder: RecentFolder,
        agent: Provider,
        prompt: String,
        pictures: Vec<String>,
        pick: Option<(String, Option<String>)>,
        /// What asked for the prompt, to wait for it again when it was a
        /// picture that couldn't be fetched.
        asked: Box<(Starting, messages::PickSteps)>,
        to: To,
    },
    /// /model: the models to offer for a session (#497).
    SessionModels {
        session: Box<Session>,
        to: To,
    },
    /// /model: the session switches.
    ChangeModel {
        session: String,
        name: String,
        model: NewSessionModel,
        effort: Option<String>,
        to: To,
    },
    /// /screen: a screenshot of this computer's screen.
    Screen {
        to: To,
    },
    /// A voice note: fetched, heard on this computer, its words on their way.
    Voice {
        /// The file on Telegram (Discord's attachment address).
        file: String,
        reply_to: Option<i64>,
        to: To,
        /// The person's message it came in, for the 👍.
        ids: Vec<i64>,
        /// Which voice note holds what comes after it (`State::hearing`).
        mark: u64,
    },
    /// /mode: the modes to offer for a session (#497).
    SessionModes {
        session: Box<Session>,
        to: To,
    },
    /// /mode: the session switches.
    ChangeMode {
        session: String,
        name: String,
        mode: control::Mode,
        codex: bool,
        to: To,
    },
    /// /compact.
    Compact {
        session: String,
        name: String,
        to: To,
    },
    /// /usage.
    Usage {
        to: To,
    },
    /// /resume: the rows to offer.
    Recent {
        to: To,
    },
    /// /resume: the row picked comes back.
    Resume {
        row: RecentRow,
        background: bool,
        prompt: Option<String>,
        pictures: Vec<String>,
        /// As a new session's.
        asked: Option<Box<Resuming>>,
        to: To,
    },
    /// /diff: a session's uncommitted changes (#497).
    Diff {
        cwd: String,
        name: String,
        to: To,
    },
    /// A step's button (#618).
    Finish {
        session: String,
        name: String,
        take: Take,
        to: To,
    },
}

struct State {
    settings: Settings,
    token: Option<String>,
    transport: Option<Arc<dyn Transport>>,
    bot: Option<String>,
    link: Option<Link>,
    linking: Option<Linking>,
    problem: Option<String>,
    checking: bool,
    revoked: bool,
    run: String,
    started: f64,
    offset: i64,
    listening: bool,
    listen_epoch: u64,
    sent: HashMap<String, Sent>,
    actions: HashMap<u64, (String, Action)>,
    next: u64,
    serial: u64,
    /// How a request went, for its message once it's sent.
    owed: HashMap<u64, String>,
    /// Settled requests' edits that failed for a reason that may pass: the
    /// edit, the tries so far, and when to try again.
    settle_retries: Vec<(Value, u32, f64)>,
    message_sessions: HashMap<i64, String>,
    order: VecDeque<i64>,
    ends: HashSet<String>,
    ends_ready: bool,
    /// When listening began, at the start or when switched on, linked or
    /// given a token later: nothing that ended or was written before then
    /// goes, however many looks later its session is listed or its
    /// transcript read (right after a restart, say).
    ready_at: f64,
    /// Listening began once already: when it begins again, `ready_at` moves.
    listened: bool,
    sessions: Arc<Vec<Session>>,
    resync_at: Option<f64>,
    running: bool,
    /// Each session's card, by session.
    cards: HashMap<String, Card>,
    /// Where finishing each session's work is (#618), by session.
    finishing: HashMap<String, Finishing>,
    finish_serial: u64,
    /// Where messages go after Write was tapped, until another session is picked.
    write_target: Option<String>,
    /// Messages sent while it wasn't clear where they go, by number.
    waiting_texts: BTreeMap<u64, Waiting>,
    next_text: u64,
    starting: Option<Starting>,
    /// The folders /new last offered, in its buttons' order.
    start_folders: Vec<RecentFolder>,
    commands_set: bool,
    /// A token was given or taken away since the start, so a late read of
    /// the secret store no longer counts.
    token_settled: bool,
    /// The secret store answered, with a token or without one.
    token_read: bool,
    /// "Link a phone" came before the store answered: it links once the token is there.
    link_when_ready: bool,
    /// The sessions came since copying began, so they say how things stand:
    /// a look before them would take ends long past for news.
    snapshot: bool,
    /// Each session's place in the chat, by session.
    topics: BTreeMap<String, Topic>,
    /// The bot has threads on (`has_topics_enabled`).
    threads: bool,
    /// Telegram wouldn't make a thread: sessions share the chat until
    /// `getMe` says threads are on again.
    threads_refused: bool,
    /// When Openbar last learned whether threads work: `getMe` answered,
    /// or Telegram wouldn't make one.
    threads_seen: Option<f64>,
    /// When `getMe` last didn't answer.
    threads_failed: Option<f64>,
    /// When the island last didn't draw a session's figure in time, by session.
    figure_missed: HashMap<String, f64>,
    /// Albums still coming from the phone, by their `media_group_id`.
    albums: HashMap<String, Album>,
    next_photo: u64,
    /// The last album that was answered "only photos", so its other files aren't.
    not_picture_group: Option<String>,
    /// What each session wrote that went to its thread, by session.
    spoken: HashMap<String, Spoken>,
    /// What each session runs on the way, in its thread, by session.
    steps: HashMap<String, Steps>,
    /// The pictures each session's turn sent already, by session.
    pictured: HashMap<String, TurnPictures>,
    /// Sessions shown "typing…" in their threads, and when it was last said.
    typing: HashMap<String, f64>,
    /// Sessions at work whose thread is being made, for "typing…".
    placing: HashSet<String>,
    /// A photo sent without words, waiting a moment for them.
    held: Option<Held>,
    /// A voice note being fetched and heard: what came after it waits, in
    /// order, so nothing overtakes its words. Commands don't wait.
    hearing: Option<Hearing>,
    /// Ends waiting for the transcript to catch up, since when.
    end_waits: HashMap<String, f64>,
    /// Discord's application, and its server's people (`getMe` says both).
    app: Option<String>,
    members: Option<u64>,
    /// /model's pick under way (#497).
    choosing: Option<Choosing>,
    /// New session's and /model's steps, kept across them so an older
    /// message's buttons never pick from a newer list.
    new_steps: messages::PickSteps,
    model_steps: messages::PickSteps,
    /// What sessions were last started with from the phone (#497).
    picks: Picks,
    /// /mode's latest buttons: their step and the session (#497).
    mode_step: u64,
    mode_session: Option<String>,
    /// /resume under way (#497), and its latest step.
    resuming: Option<Resuming>,
    resume_step: u64,
    /// How many times /new or /resume was sent: a prompt asked for before the
    /// last one isn't waited for again.
    asked: u64,
}

/// Where a session's words in its thread have got to.
#[derive(Default)]
struct Spoken {
    /// The newest chat entry that went, or isn't to go.
    last: i64,
    /// A reply that may still grow: its entry, its text, and since when it is so.
    watching: Option<(i64, String, f64)>,
    /// The last reply sent on its own, and its message once sent.
    sent_entry: Option<i64>,
    sent_message: Option<i64>,
    /// When the last turn's end went: words written before it that the
    /// transcript gives only now came with the end, or not at all.
    closed_at: Option<f64>,
    /// When the session was last listed: one that goes and comes back (its
    /// host reconnected) keeps its place, the oldest go past the limit.
    seen: f64,
}

/// The sessions' places in their threads kept at most.
const SPOKEN_KEPT: usize = 500;

/// The pictures and files a session's turn sent already: those its words
/// named on the way went right after them, and its end sends only the
/// rest, four pictures and four files (#497) a turn in all.
#[derive(Default)]
struct TurnPictures {
    /// When the turn began, which tells one turn from the next.
    turn: Option<f64>,
    sent: Vec<String>,
}

impl TurnPictures {
    /// What went in turn `turn`; nothing for another turn, or for a turn
    /// whose start isn't known, which can't be told from the next.
    fn sent(&self, turn: Option<f64>) -> &[String] {
        if turn.is_some() && self.turn == turn {
            &self.sent
        } else {
            &[]
        }
    }

    fn add(&mut self, paths: impl IntoIterator<Item = String>, turn: Option<f64>) {
        if turn.is_none() {
            return;
        }
        if self.turn != turn {
            self.turn = turn;
            self.sent.clear();
        }
        for path in paths {
            if !self.sent.contains(&path) {
                self.sent.push(path);
            }
        }
    }
}

/// A voice note on its way to words, and what came after it meanwhile.
struct Hearing {
    mark: u64,
    queued: Vec<Value>,
    /// The photos sent just before it, which its words are about.
    photos: Option<Held>,
}

/// How long a voice note may hold what came after it: the recognizer's own
/// limit, and a minute to fetch it.
const HEARING_LIMIT: Duration = if cfg!(test) {
    Duration::from_millis(1500)
} else {
    Duration::from_secs(240)
};

/// Photos sent without words: the words, typed or spoken, that follow them
/// within a moment go with them.
struct Held {
    pictures: Vec<String>,
    reply_to: Option<i64>,
    to: To,
    ids: Vec<i64>,
    mark: u64,
}

/// How long a photo waits for its words, and how long a reply must stay the
/// same to count as written.
const HOLD_WAIT: Duration = if cfg!(test) {
    Duration::from_millis(600)
} else {
    Duration::from_secs(4)
};
const SETTLED_AFTER: f64 = 4.0;
/// How long a turn's end waits for the transcript to have its last words.
const TRANSCRIPT_WAIT: f64 = 2.0;
/// "typing…" lasts about five seconds: it's said again before it lapses.
const TYPING_EVERY: f64 = 4.5;

impl State {
    fn active(&self) -> bool {
        self.settings.enabled && self.token.is_some() && self.link.is_some() && !self.revoked
    }
    fn listens(&self) -> bool {
        self.running
            && self.token.is_some()
            && !self.revoked
            && (self.active() || self.linking.is_some())
    }
}

pub struct Bridge {
    /// Itself, for the wait that sends an album.
    me: Weak<Bridge>,
    /// The bot it speaks through.
    channel: Channel,
    host: Arc<dyn Host>,
    api: Arc<dyn Api>,
    state: Mutex<State>,
    poll_wake: Condvar,
    outbox: Mutex<VecDeque<Job>>,
    outbox_wake: Condvar,
    look: Mutex<bool>,
    look_wake: Condvar,
    copies: AtomicBool,
    /// Replies on their way, by session: one session's go one after another,
    /// in the order they came, on a thread of their own while any wait.
    lanes: Mutex<HashMap<String, VecDeque<Lane>>>,
}

/// A reply's work, waiting its turn in its session's lane.
type Lane = Box<dyn FnOnce() + Send>;

pub(super) fn key(session: &str, request: &str) -> String {
    format!("{session}\u{1}{request}")
}

pub(super) fn revision(ask: &Permission) -> Option<String> {
    ask.content.as_ref().map(|c| c.metadata(ask).revision)
}

fn int(value: &Value) -> Option<i64> {
    value.as_i64()
}

fn person(user: &Value) -> String {
    if let Some(name) = user["username"].as_str().filter(|n| !n.is_empty()) {
        return format!("@{name}");
    }
    let name = [user["first_name"].as_str(), user["last_name"].as_str()]
        .into_iter()
        .flatten()
        .collect::<Vec<_>>()
        .join(" ");
    if name.is_empty() {
        "Telegram".into()
    } else {
        name
    }
}

fn message_body(chat: i64, text: &str, buttons: Value) -> Value {
    json!({"chat_id": chat, "text": text, "parse_mode": "HTML",
           "link_preview_options": {"is_disabled": true},
           "reply_markup": {"inline_keyboard": buttons}})
}

fn in_thread(mut body: Value, thread: Option<i64>) -> Value {
    if let Some(thread) = thread {
        body["message_thread_id"] = json!(thread);
    }
    body
}

/// The fields of a call with files, in a thread or not.
fn fields(chat: i64, thread: Option<i64>, rest: &[(&str, &str)]) -> Vec<(String, String)> {
    let mut fields = vec![("chat_id".to_owned(), chat.to_string())];
    if let Some(thread) = thread {
        fields.push(("message_thread_id".to_owned(), thread.to_string()));
    }
    fields.extend(rest.iter().map(|(k, v)| ((*k).to_owned(), (*v).to_owned())));
    fields
}

/// The thread a message or a tap came from, in a chat with threads.
fn thread_of(message: &Value) -> Option<i64> {
    if message["is_topic_message"].as_bool() == Some(true) {
        int(&message["message_thread_id"])
    } else {
        None
    }
}

/// The picture a message carries: a photo's largest size, or an image sent
/// as a file, of a kind a session can be given.
fn picture_in(message: &Value) -> Option<String> {
    if let Some(sizes) = message["photo"].as_array() {
        return sizes
            .iter()
            .max_by_key(|s| s["width"].as_i64().unwrap_or(0) * s["height"].as_i64().unwrap_or(0))
            .and_then(|s| s["file_id"].as_str())
            .map(str::to_owned);
    }
    let file = &message["document"];
    file["mime_type"]
        .as_str()
        .filter(|m| PICTURE_TYPES.contains(m))
        .and(file["file_id"].as_str())
        .map(str::to_owned)
}

/// A session's thread name: its project, and its own name when it has
/// another; the agent's when the session has neither.
fn thread_name(session: &Session) -> String {
    let name = messages::topic_name(&session.project, &display_name(session));
    if name.trim().is_empty() {
        messages::agent_name(session.provider).to_owned()
    } else {
        name
    }
}

/// Telegram's word that a message's thread is gone or closed (the person
/// deleted it): "message thread not found", TOPIC_DELETED, TOPIC_CLOSED.
pub(super) fn lost_thread(reason: &str) -> bool {
    let reason = reason.to_ascii_lowercase();
    reason.contains("thread") || reason.contains("topic")
}

/// How often `getMe` is asked again while the bot has no threads, so
/// turning Threaded Mode on in BotFather works without a restart.
const THREADS_AGAIN: f64 = 60.0;
/// How often it is asked while it never answered (a start before the network was up).
const THREADS_UNKNOWN_AGAIN: f64 = 5.0;
/// While Settings › Phone shows its Threaded Mode hint, `getMe` is asked again
/// at most this often so a focus return and the timer don't double up (#688).
const SETTINGS_THREADS_AGAIN: f64 = 4.0;
/// How often the island is asked again for a figure it didn't draw in time.
const FIGURE_AGAIN: f64 = 60.0;

/// How long Telegram may hold a read, and how much longer one may take
/// before it counts as stuck.
const POLL: Duration = Duration::from_secs(65);
const POLL_GRACE: Duration = Duration::from_secs(30);
/// How often a read under way is looked at.
const WATCH_EVERY: Duration = Duration::from_secs(5);
/// The clock on the wall ran this much further than the one that stops
/// while the computer sleeps: it slept.
const SLEPT: Duration = Duration::from_secs(30);

/// How a watched call ended.
#[derive(Debug, PartialEq)]
enum Watched<T> {
    Done(T),
    /// The computer slept while it was under way: it's let go.
    Slept,
    /// Nothing came long past its time: it's let go.
    Stuck,
}

/// Time since a moment, by the clock that stops while the computer sleeps
/// (on Linux) and by the clock on the wall.
fn clock() -> impl Fn() -> (Duration, Duration) {
    let (mono, wall) = (std::time::Instant::now(), std::time::SystemTime::now());
    move || {
        (
            mono.elapsed(),
            std::time::SystemTime::now()
                .duration_since(wall)
                .unwrap_or_default(),
        )
    }
}

/// A call made on a thread of its own and looked at now and then, so one
/// that never comes back (made before the computer slept, or stuck on the
/// network) doesn't stop the reading: after a sleep it's let go at once,
/// and past its time and a grace it's let go too.
fn watched<T: Send + 'static>(
    timeout: Duration,
    grace: Duration,
    every: Duration,
    elapsed: &dyn Fn() -> (Duration, Duration),
    call: impl FnOnce() -> T + Send + 'static,
) -> Watched<T> {
    let (tx, rx) = std::sync::mpsc::channel();
    thread::spawn(move || {
        let _ = tx.send(call());
    });
    loop {
        match rx.recv_timeout(every) {
            Ok(answer) => return Watched::Done(answer),
            Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => return Watched::Stuck,
            Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {
                let (mono, wall) = elapsed();
                if wall > mono + SLEPT {
                    return Watched::Slept;
                }
                if mono > timeout + grace {
                    return Watched::Stuck;
                }
            }
        }
    }
}

/// A call tried once more after the wait Telegram asks for.
fn patient<T>(attempt: impl Fn() -> Result<T, Failure>) -> Result<T, Failure> {
    match attempt() {
        Err(Failure::TooMany(wait)) => {
            thread::sleep(Duration::from_secs(wait));
            attempt()
        }
        other => other,
    }
}

/// How long a call may take.
const STEP: Duration = Duration::from_secs(20);
/// Tries again of a settled request's edit, and the wait before the first.
const SETTLE_TRIES: u32 = 3;
const SETTLE_RETRY: f64 = 5.0;
/// Telegram takes photos up to this size; a bigger picture goes as a file.
const PHOTO_LIMIT: u64 = 10_000_000;
/// Telegram hands bots files up to this size.
const DOWNLOAD_LIMIT: u64 = 20 * 1024 * 1024;
/// The pictures a session can be given: what the island's own pasting takes.
const PICTURE_TYPES: [&str; 5] = [
    "image/png",
    "image/jpeg",
    "image/gif",
    "image/webp",
    "image/bmp",
];

/// The tools that run commands: Claude Code's Bash and PowerShell, Codex's Command.
const SHELLS: [&str; 3] = ["Bash", "Command", "PowerShell"];

/// What a turn pointed at: the files its replies name (the last one's
/// first), whatever their date, then those its commands name, if they
/// changed during the turn, then the files its replies link (#497);
/// nothing for a session on another host. With Don't send code on, no
/// pictures, and of the files only a PDF.
fn turn_pictures(session: &Session, home: &str, hide_code: bool) -> Vec<Picture> {
    let mut pictures: Vec<Picture> = Vec::new();
    // A session on another host names its files, not this computer's.
    if session.remote.is_some() {
        return pictures;
    }
    // The turn before's words name its own files and pictures, sent with it.
    let mut replies: Vec<&str> = session.turn_text().into_iter().collect();
    if let Some(began) = session.turn_started {
        replies.extend(
            session
                .chat
                .iter()
                .filter(|m| m.role == ChatRole::Assistant && m.at >= began)
                .map(|m| m.text.as_str()),
        );
    }
    let files = linked_files(session, &replies, hide_code);
    if hide_code {
        return files;
    }
    let mut add = |text: &str, since: Option<f64>| {
        for path in messages::image_paths(text, &session.cwd, home) {
            if !pictures.iter().any(|p| p.path == path) {
                pictures.push(Picture {
                    path,
                    since,
                    file: None,
                });
            }
        }
    };
    // The turn before's words name its own pictures, sent with it.
    if let Some(text) = session.turn_text() {
        add(text, None);
    }
    // Every reply of the turn, not only the last: a picture named on the way counts too.
    if let Some(began) = session.turn_started {
        for reply in session
            .chat
            .iter()
            .filter(|m| m.role == ChatRole::Assistant && m.at >= began)
        {
            add(&reply.text, None);
        }
    }
    if let Some(began) = session.turn_started {
        for tool in session
            .timeline
            .iter()
            .filter(|t| SHELLS.contains(&t.name.as_str()) && t.started >= began)
        {
            if let Some(command) = tool.summary.as_deref() {
                // A moment's grace for a clock that reads the file's time a little early.
                add(command, Some(began - 5.0));
            }
        }
    }
    pictures.extend(files);
    pictures
}

/// The files replies link (#497), each once, to be checked as they go.
fn linked_files(session: &Session, replies: &[&str], hide_code: bool) -> Vec<Picture> {
    let mut files: Vec<Picture> = Vec::new();
    for text in replies {
        for path in super::files::paths(text) {
            if !files.iter().any(|f| f.path == path) {
                files.push(Picture {
                    path,
                    since: None,
                    file: Some(FileRule {
                        cwd: session.cwd.clone(),
                        hide_code,
                    }),
                });
            }
        }
    }
    files
}

/// The pictures of a session's last turn for its page on this computer
/// (#659), by the rule the phone's follow: each with the time it must be no
/// older than, for one a command only names.
pub(crate) fn turn_image_files(session: &Session, home: &str) -> Vec<(String, Option<f64>)> {
    turn_pictures(session, home, false)
        .into_iter()
        .filter(|p| p.file.is_none())
        .map(|p| (p.path, p.since))
        .collect()
}

/// The pictures one of a session's replies names, to go right after it.
fn reply_pictures(session: &Session, text: &str) -> Vec<Picture> {
    // A session on another host names its files, not this computer's.
    if session.remote.is_some() {
        return Vec::new();
    }
    let mut pictures: Vec<Picture> = messages::image_paths(text, &session.cwd, &home())
        .into_iter()
        .map(|path| Picture {
            path,
            since: None,
            file: None,
        })
        .collect();
    pictures.extend(linked_files(session, &[text], false));
    pictures
}

/// This computer's home folder, for the paths an agent writes from it (`~/…`).
fn home() -> String {
    crate::hooks::installer::home_dir()
        .map(|h| h.to_string_lossy().into_owned())
        .unwrap_or_default()
}

/// What came of making a session's thread.
enum Made {
    Thread(i64, String),
    /// Telegram won't make threads for this bot.
    Refused,
    /// Not now (offline, too many calls): a later message tries again.
    Later,
}

fn mime_of(name: &str) -> &'static str {
    let name = name.to_ascii_lowercase();
    if name.ends_with(".png") {
        "image/png"
    } else if name.ends_with(".gif") {
        "image/gif"
    } else if name.ends_with(".webp") {
        "image/webp"
    } else {
        "image/jpeg"
    }
}

/// A picture's file as it goes: there, a photo's size at most, readable,
/// and changed recently enough.
fn readable(picture: &Picture) -> Option<Upload> {
    let meta = std::fs::metadata(&picture.path).ok()?;
    if !meta.is_file() || meta.len() == 0 || meta.len() > PHOTO_LIMIT {
        return None;
    }
    if let Some(since) = picture.since {
        let changed = meta
            .modified()
            .ok()?
            .duration_since(UNIX_EPOCH)
            .ok()?
            .as_secs_f64();
        if changed < since {
            return None;
        }
    }
    let data = std::fs::read(&picture.path).ok()?;
    let name = std::path::Path::new(&picture.path)
        .file_name()?
        .to_string_lossy()
        .into_owned();
    Some(Upload {
        field: "photo".into(),
        mime: mime_of(&name).into(),
        name,
        data,
    })
}

/// A file the agent linked (#497), as it goes: where it really is, and the
/// document, when the file rules let it.
fn readable_file(picture: &Picture) -> Option<(String, Upload)> {
    let rule = picture.file.as_ref()?;
    let real = super::files::check(&picture.path, &rule.cwd, rule.hide_code, None, None)?;
    let data = std::fs::read(&real).ok()?;
    let name = std::path::Path::new(&real)
        .file_name()?
        .to_string_lossy()
        .into_owned();
    let upload = Upload {
        field: "document".into(),
        mime: super::files::mime(&real).into(),
        name,
        data,
    };
    Some((real, upload))
}

/// A picture the person sent, from Telegram: where it is, then the file.
fn fetch(transport: &dyn Transport, file: &str) -> Option<Vec<u8>> {
    let found = patient(|| transport.call("getFile", &json!({"file_id": file}), STEP)).ok()?;
    if found["file_size"]
        .as_u64()
        .is_some_and(|size| size > DOWNLOAD_LIMIT)
    {
        return None;
    }
    let path = found["file_path"].as_str()?;
    patient(|| transport.download(path)).ok()
}

/// The pictures sent with `words`, fetched and kept as files: one that
/// didn't come stays out, and the phone hears so. When none did, the words go
/// alone; with no words there is nothing to send, None.
fn kept_pictures(
    host: &dyn Host,
    transport: Option<&dyn Transport>,
    pictures: &[String],
    words: &str,
    to: To,
) -> Option<Vec<String>> {
    let images: Vec<String> = pictures
        .iter()
        .filter_map(|file| host.keep_image(&fetch(transport?, file)?))
        .collect();
    if images.len() == pictures.len() {
        return Some(images);
    }
    if images.is_empty() && words.trim().is_empty() {
        return None;
    }
    if let Some(transport) = transport {
        let failed = if images.is_empty() {
            messages::PICTURE_FAILED
        } else {
            messages::PICTURES_MISSING
        };
        let _ = transport.call("sendMessage", &to.body(failed, json!([])), STEP);
    }
    Some(images)
}

/// /screen's picture into the thread it was asked in: a photo, or a file
/// when it is too big for one or Telegram won't take it as one.
fn send_screen(transport: &dyn Transport, to: To, png: Vec<u8>, caption: &str) {
    let fields = fields(
        to.chat,
        to.thread,
        &[("caption", caption), ("parse_mode", "HTML")],
    );
    let mut file = Upload {
        field: "photo".into(),
        name: "screen.png".into(),
        mime: "image/png".into(),
        data: png,
    };
    if file.data.len() as u64 <= PHOTO_LIMIT {
        let sent = patient(|| transport.upload("sendPhoto", &fields, std::slice::from_ref(&file)));
        if !matches!(sent, Err(Failure::Refused(_))) {
            return;
        }
    }
    file.field = "document".into();
    let _ = patient(|| transport.upload("sendDocument", &fields, std::slice::from_ref(&file)));
}

pub(super) fn display_name(session: &Session) -> String {
    let name = session.name.trim();
    if name.is_empty() {
        session.project.clone()
    } else {
        name.to_owned()
    }
}

/// A button's key that names a session, not a request.
fn session_key(session: &str) -> String {
    format!("session\u{2}{session}")
}

fn session_of(key: &str) -> Option<&str> {
    key.strip_prefix("session\u{2}")
}

/// A turn's mark: when it started, or the session's own while none says.
fn turn_of(session: &Session) -> String {
    session
        .turn_started
        .map_or_else(|| "session".to_owned(), |t| t.to_string())
}

/// What the list shows: not the sample, nor a session the person hid.
fn listed(session: &Session) -> bool {
    session.id != crate::sessions::sample::ID
        && !session
            .quiet
            .is_some_and(|q| q.mode == crate::sessions::quiet::Mode::Hide)
}

/// The sessions a typed message could reach, as the list shows them.
fn reachable(sessions: &[Session]) -> Vec<&Session> {
    sessions
        .iter()
        .filter(|s| listed(s) && s.accepts_replies)
        .collect()
}

/// Whether "typing…" shows in a session's thread: the bot has threads, the
/// feed is on and the person didn't mute it. It tells nothing of what the
/// session writes, so Don't send code leaves it be.
fn types(state: &State, session: &Session) -> bool {
    state.threads
        && !state.threads_refused
        && state.settings.feed
        && session.quiet.is_none()
        && session.id != crate::sessions::sample::ID
}

/// Whether what a session writes goes to its thread now: as "typing…" does,
/// and code may leave.
fn mirrors(state: &State, session: &Session) -> bool {
    types(state, session) && !state.settings.hide_code
}

/// A turn's end, as `ends` and `end_waits` keep it: one message a turn, as
/// its end can still move a moment.
fn end_key(session: &Session, ended: f64) -> String {
    let turn = session.turn_started.unwrap_or(ended);
    format!("{}\u{1}{turn}", session.id)
}

/// The words a session's turn ended on. The Stop hook tells them before
/// the transcript is read, so the last text leads; its chat entry is named
/// when the chat has caught up.
fn final_words(session: &Session) -> Option<(String, Option<i64>)> {
    let last = session
        .chat
        .iter()
        .rev()
        .find(|m| m.role == ChatRole::Assistant);
    // A Claude Code turn that said nothing of its own has no words: the turn
    // before's aren't its answer.
    let own = last.filter(|m| session.turn_started.is_none_or(|began| m.at >= began));
    let text = session
        .turn_text()
        .map(str::to_owned)
        .or_else(|| own.map(|m| m.text.clone()))?;
    // Only this turn's entry: the same words in the turn before's aren't it.
    let entry = own.filter(|m| m.text == text).map(|m| m.id);
    Some((text, entry))
}

/// The session whose thread this is, if Openbar made it.
fn owner_of(state: &State, thread: Option<i64>) -> Option<String> {
    let thread = thread?;
    state
        .topics
        .iter()
        .find(|(_, t)| t.thread == Some(thread))
        .map(|(id, _)| id.clone())
}

/// The request a sent message is about, while it's open and the session still asks it.
fn open_ask(state: &State, k: &str) -> Option<Permission> {
    let entry = state.sent.get(k).filter(|e| !e.settled && !e.answering)?;
    state
        .sessions
        .iter()
        .find(|s| s.id == entry.session)?
        .permission
        .iter()
        .chain(
            &state
                .sessions
                .iter()
                .find(|s| s.id == entry.session)?
                .later_asks,
        )
        .find(|p| p.request_id == entry.request)
        .cloned()
}

/// Sends the next look no later than `at`.
fn resync_by(state: &mut State, at: f64) {
    state.resync_at = Some(state.resync_at.map_or(at, |r| r.min(at)));
}

/// Keeps which session a sent message is about, for replies to it.
fn remember(state: &mut State, message: i64, session: String) {
    state.message_sessions.insert(message, session);
    state.order.push_back(message);
    if state.order.len() > 500
        && let Some(old) = state.order.pop_front()
    {
        state.message_sessions.remove(&old);
    }
}

fn forget(state: &mut State, numbers: Vec<u64>) {
    for n in numbers {
        state.actions.remove(&n);
    }
}

/// What stays on this computer of the state.
fn stored(state: &State) -> Stored {
    Stored {
        bot: state.bot.clone(),
        link: state.link.clone(),
        topics: state.topics.clone(),
        app: state.app.clone(),
        picks: state.picks.clone(),
    }
}

/// A message the next one the person types answers.
fn asking(to: To, text: &str, placeholder: &str) -> Value {
    let mut body = to.body(text, json!([]));
    body["reply_markup"] = json!({"force_reply": true, "input_field_placeholder": placeholder});
    body
}

impl Bridge {
    /// Telegram's bridge, as the tests make it.
    #[cfg(test)]
    pub fn new(
        host: Arc<dyn Host>,
        api: Arc<dyn Api>,
        stored: Stored,
        token: Option<String>,
        settings: Settings,
    ) -> Arc<Self> {
        Self::for_channel(Channel::Telegram, host, api, stored, token, settings)
    }

    pub fn for_channel(
        channel: Channel,
        host: Arc<dyn Host>,
        api: Arc<dyn Api>,
        stored: Stored,
        token: Option<String>,
        settings: Settings,
    ) -> Arc<Self> {
        let started = host.now();
        let transport = token.as_deref().map(|t| api.connect(t));
        Arc::new_cyclic(|me| Bridge {
            me: me.clone(),
            channel,
            host,
            api,
            state: Mutex::new(State {
                settings,
                token,
                transport,
                bot: stored.bot,
                link: stored.link,
                linking: None,
                problem: None,
                checking: false,
                revoked: false,
                run: messages::new_run(),
                started,
                offset: 0,
                listening: false,
                listen_epoch: 0,
                sent: HashMap::new(),
                actions: HashMap::new(),
                next: 0,
                serial: 0,
                owed: HashMap::new(),
                settle_retries: Vec::new(),
                message_sessions: HashMap::new(),
                order: VecDeque::new(),
                ends: HashSet::new(),
                ends_ready: false,
                ready_at: started,
                listened: false,
                sessions: Arc::new(Vec::new()),
                resync_at: None,
                running: false,
                cards: HashMap::new(),
                finishing: HashMap::new(),
                finish_serial: 0,
                write_target: None,
                waiting_texts: BTreeMap::new(),
                next_text: 0,
                starting: None,
                start_folders: Vec::new(),
                commands_set: false,
                token_settled: false,
                token_read: false,
                link_when_ready: false,
                snapshot: false,
                topics: stored.topics,
                threads: false,
                threads_refused: false,
                threads_seen: None,
                threads_failed: None,
                figure_missed: HashMap::new(),
                albums: HashMap::new(),
                next_photo: 0,
                not_picture_group: None,
                spoken: HashMap::new(),
                steps: HashMap::new(),
                pictured: HashMap::new(),
                typing: HashMap::new(),
                placing: HashSet::new(),
                held: None,
                hearing: None,
                end_waits: HashMap::new(),
                app: stored.app,
                members: None,
                choosing: None,
                new_steps: messages::PickSteps::default(),
                model_steps: messages::PickSteps::default(),
                picks: stored.picks,
                mode_step: 0,
                mode_session: None,
                resuming: None,
                resume_step: 0,
                asked: 0,
            }),
            poll_wake: Condvar::new(),
            outbox: Mutex::new(VecDeque::new()),
            outbox_wake: Condvar::new(),
            look: Mutex::new(false),
            look_wake: Condvar::new(),
            copies: AtomicBool::new(false),
            lanes: Mutex::new(HashMap::new()),
        })
    }

    /// Starts the three threads; they run for the app's life.
    pub fn start(self: &Arc<Self>) {
        self.begin();
        let me = self.clone();
        thread::Builder::new()
            .name("phone-updates".into())
            .spawn(move || me.read_updates())
            .ok();
        let me = self.clone();
        thread::Builder::new()
            .name("phone-send".into())
            .spawn(move || me.send_jobs())
            .ok();
        let me = self.clone();
        thread::Builder::new()
            .name("phone-look".into())
            .spawn(move || me.look_loop())
            .ok();
    }

    /// Runs from now: with a phone linked already, Telegram lists the
    /// commands again, as it does right after linking.
    fn begin(&self) {
        let mut state = self.state.lock().unwrap();
        state.running = true;
        if state.link.is_some() {
            self.set_commands(&mut state);
        }
        self.refresh(&mut state);
    }

    /// The bot's token, read from the secret store once the bridge runs:
    /// reading may wait on the person (a locked keyring), and the app must
    /// not wait with it.
    pub fn token_loaded(self: &Arc<Self>, token: Option<String>) {
        let mut state = self.state.lock().unwrap();
        state.token_read = true;
        let Some(token) = token else {
            // A bot or a phone kept from before, and no token to go with it:
            // say so, instead of looking linked while nothing goes out.
            let waited = std::mem::take(&mut state.link_when_ready);
            if state.token.is_none()
                && !state.token_settled
                && (state.link.is_some() || state.bot.is_some() || waited)
            {
                state.problem = Some("tokenUnreadable".into());
                self.refresh(&mut state);
            }
            return;
        };
        if state.token.is_some() || state.token_settled {
            return;
        }
        let transport = self.api.connect(&token);
        state.transport = Some(transport.clone());
        state.token = Some(token);
        if state.link.is_some() {
            self.set_commands(&mut state);
        }
        if std::mem::take(&mut state.link_when_ready) && state.link.is_none() {
            self.begin_linking(&mut state);
        }
        self.refresh(&mut state);
        drop(state);
        self.wake_look();
        // Settings says whether the bot has threads, also while nothing is listened to.
        let me = self.clone();
        thread::spawn(move || me.ask_threads(transport.as_ref()));
    }

    /// Asks Telegram whether the bot has threads on (BotFather's Threaded
    /// Mode). Discord answers by the linked chat (a server's channel has
    /// threads, a DM doesn't), so it is told the chat and its person.
    fn ask_threads(&self, transport: &dyn Transport) {
        let (token, body) = {
            let state = self.state.lock().unwrap();
            let body = match &state.link {
                Some(link) if self.channel.threads_by_chat() => {
                    json!({"chat_id": link.chat, "user_id": link.user})
                }
                _ => json!({}),
            };
            (state.token.clone(), body)
        };
        match transport.call("getMe", &body, STEP) {
            Ok(me) => self.saw_bot(&me, token.as_deref()),
            Err(_) => self.state.lock().unwrap().threads_failed = Some(self.host.now()),
        }
    }

    /// Asks again before something about a session goes, when it's time:
    /// while Telegram never answered (Openbar started before the network
    /// was up, or the first answer is still on its way), or a minute after
    /// it last said the bot has no threads, so turning them on in BotFather
    /// works without a restart. A `getMe` that failed waits a moment.
    fn check_threads(&self, transport: &dyn Transport) {
        let due = {
            let state = self.state.lock().unwrap();
            let now = self.host.now();
            let since = |at: Option<f64>, every: f64| at.is_none_or(|at| now - at >= every);
            state.link.is_some()
                && match state.threads_seen {
                    None => since(state.threads_failed, THREADS_UNKNOWN_AGAIN),
                    Some(seen) => {
                        !(state.threads && !state.threads_refused)
                            && now - seen >= THREADS_AGAIN
                            && since(state.threads_failed, THREADS_AGAIN)
                    }
                }
        };
        if due {
            self.ask_threads(transport);
        }
    }

    /// Asks whether Threaded Mode came on for Settings › Phone's hint, which
    /// polls while it is on screen and asks once more when its window gets the
    /// focus back from BotFather (#688). Only while linked and threads aren't
    /// working, and at most once every few seconds, so closing the page (and
    /// asking nothing from the rest of the app) keeps background traffic at
    /// what it was. Nothing is sent to the chat: only `getMe`.
    pub fn check_threads_for_settings(&self) {
        let transport = {
            let state = self.state.lock().unwrap();
            let now = self.host.now();
            let last_ask = match (state.threads_seen, state.threads_failed) {
                (Some(a), Some(b)) => Some(a.max(b)),
                (Some(a), None) => Some(a),
                (None, Some(b)) => Some(b),
                (None, None) => None,
            };
            let recent = last_ask.is_some_and(|at| now - at < SETTINGS_THREADS_AGAIN);
            if state.link.is_none()
                || state.token.is_none()
                || (state.threads && !state.threads_refused)
                || recent
            {
                return;
            }
            state.transport.clone()
        };
        if let Some(transport) = transport {
            self.ask_threads(transport.as_ref());
        }
    }

    /// What `getMe` says of the bot: whether it has threads on. Threads on
    /// lets Telegram try making them again after it wouldn't.
    fn saw_bot(&self, me: &Value, token: Option<&str>) {
        let on = me["has_topics_enabled"].as_bool().unwrap_or(false);
        let mut state = self.state.lock().unwrap();
        // An answer that comes after Unlink, or about the bot before another
        // token was given, says nothing.
        if token.is_none() || state.token.as_deref() != token {
            return;
        }
        state.threads_seen = Some(self.host.now());
        state.threads_failed = None;
        let members = me["member_count"].as_u64();
        let app = me["application_id"].as_str().map(str::to_owned);
        let mut changed = state.members != members;
        state.members = members;
        if app.is_some() && state.app != app {
            state.app = app;
            self.host.save(&stored(&state));
            changed = true;
        }
        if state.threads != on || (on && state.threads_refused) {
            state.threads = on;
            if on {
                state.threads_refused = false;
            }
            changed = true;
        }
        if changed {
            self.refresh(&mut state);
        }
    }

    // MARK: From the app

    /// The sessions as the island now shows them.
    pub fn publish(&self, sessions: &[Session]) {
        if !self.copies.load(Ordering::Relaxed) {
            return;
        }
        {
            let mut state = self.state.lock().unwrap();
            state.sessions = Arc::new(sessions.to_vec());
            state.snapshot = true;
        }
        self.wake_look();
    }

    pub fn set_settings(&self, settings: Settings) {
        let mut state = self.state.lock().unwrap();
        if state.settings == settings {
            return;
        }
        let was = state.active();
        state.settings = settings;
        if was && !state.active() {
            state.ends_ready = false;
        }
        self.refresh(&mut state);
        drop(state);
        self.wake_look();
    }

    pub fn status(&self) -> Status {
        let state = self.state.lock().unwrap();
        self.status_of(&state)
    }

    fn status_of(&self, state: &State) -> Status {
        Status {
            supported: true,
            bot: state.bot.clone(),
            linked: state.link.as_ref().map(|l| l.name.clone()),
            linking: state.linking.as_ref().and_then(|l| {
                let bot = state.bot.as_deref()?;
                let link = self.channel.link(bot, state.app.as_deref(), &l.code)?;
                Some(LinkingStatus {
                    code: l.code.clone(),
                    // Telegram's opens the bot on the phone; Discord's is for this computer.
                    qr: (self.channel == Channel::Telegram)
                        .then(|| self.host.qr(&link))
                        .flatten(),
                    link,
                    expires: l.expires,
                })
            }),
            problem: state.problem.clone(),
            checking: state.checking,
            threads: state.threads && !state.threads_refused,
            invite: state
                .bot
                .as_ref()
                .and_then(|_| self.channel.invite(state.app.as_deref())),
            members: state.members.filter(|_| state.link.is_some()),
        }
    }

    /// Whether to listen, copy snapshots, and tell Settings.
    fn refresh(&self, state: &mut State) {
        let listens = state.listens();
        if listens && !state.listening {
            // Nothing that came while no one listened is acted on later.
            state.listen_epoch += 1;
        }
        state.listening = listens;
        let copies = state.running && state.active();
        if self.copies.swap(copies, Ordering::Relaxed) != copies {
            state.snapshot = false;
            if copies {
                // Listening begins again: what came while no one listened stays unsaid.
                if state.listened {
                    state.ready_at = self.host.now();
                }
                state.listened = true;
            }
        }
        self.poll_wake.notify_all();
        self.host.changed(&self.status_of(state));
        // A chat that won't take the bot's messages (blocked, a permission
        // missing) leaves Discord's webhook to speak; with Message Content
        // Intent off the bot still sends. As AwayNotifier.discordBotSends.
        self.host.sends(
            state.active()
                && !matches!(state.problem.as_deref(), Some("blocked" | "missingAccess")),
        );
    }

    /// Checks a token BotFather gave and keeps it in the secret store.
    pub fn use_token(&self, raw: &str) -> Status {
        let token = self.channel.clean_token(raw);
        if !self.channel.valid_token(&token) {
            let mut state = self.state.lock().unwrap();
            state.problem = Some("invalidToken".into());
            self.refresh(&mut state);
            return self.status_of(&state);
        }
        {
            let mut state = self.state.lock().unwrap();
            state.checking = true;
            self.refresh(&mut state);
        }
        let transport = self.api.connect(&token);
        let me = transport.call("getMe", &json!({}), Duration::from_secs(20));
        // Kept before the state is taken again: the keyring may ask the
        // person first, and the sessions must not wait on it.
        let saved = me
            .as_ref()
            .is_ok_and(|me| me["username"].as_str().is_some_and(|n| !n.is_empty()))
            && self.host.save_token(Some(&token));
        let mut state = self.state.lock().unwrap();
        state.checking = false;
        match me {
            Ok(me) => match me["username"].as_str().filter(|n| !n.is_empty()) {
                Some(name) if saved => {
                    state.token_settled = true;
                    state.token = Some(token);
                    state.transport = Some(transport);
                    if state.bot.as_deref() != Some(name) {
                        // Another bot: the old one's threads aren't in its chat.
                        state.topics.clear();
                    }
                    state.bot = Some(name.to_owned());
                    state.app = me["application_id"].as_str().map(str::to_owned);
                    state.members = None;
                    state.threads = me["has_topics_enabled"].as_bool().unwrap_or(false);
                    state.threads_refused = false;
                    state.threads_seen = Some(self.host.now());
                    state.threads_failed = None;
                    state.link = None;
                    state.revoked = false;
                    state.problem = None;
                    self.host.save(&stored(&state));
                    state.linking = Some(Linking {
                        code: messages::make_code(),
                        expires: self.host.now() + messages::CODE_VALID_FOR,
                        tries: 0,
                    });
                }
                Some(_) => state.problem = Some("credentialFailed".into()),
                None => state.problem = Some("invalidToken".into()),
            },
            Err(Failure::Network) => state.problem = Some("offline".into()),
            Err(_) => state.problem = Some("invalidToken".into()),
        }
        self.refresh(&mut state);
        self.status_of(&state)
    }

    pub fn start_linking(&self) -> Status {
        let mut state = self.state.lock().unwrap();
        if state.link.is_none() {
            if state.token.is_some() {
                self.begin_linking(&mut state);
            } else if state.token_read {
                // The store answered without a token: linking can't start.
                state.problem = Some("tokenUnreadable".into());
            } else {
                // Still reading it (the keyring may be asking first).
                state.link_when_ready = true;
            }
        }
        self.refresh(&mut state);
        self.status_of(&state)
    }

    fn begin_linking(&self, state: &mut State) {
        state.linking = Some(Linking {
            code: messages::make_code(),
            expires: self.host.now() + messages::CODE_VALID_FOR,
            tries: 0,
        });
        state.problem = None;
    }

    pub fn cancel_linking(&self) -> Status {
        let mut state = self.state.lock().unwrap();
        state.linking = None;
        self.refresh(&mut state);
        self.status_of(&state)
    }

    /// Unlinks the phone and forgets the bot: nothing more is sent or read.
    pub fn unlink(&self) -> Status {
        self.outbox.lock().unwrap().clear();
        let mut state = self.state.lock().unwrap();
        state.token = None;
        state.transport = None;
        state.link = None;
        state.bot = None;
        state.linking = None;
        state.problem = None;
        state.revoked = false;
        state.sent.clear();
        state.actions.clear();
        state.owed.clear();
        state.settle_retries.clear();
        state.message_sessions.clear();
        state.order.clear();
        state.ends_ready = false;
        state.cards.clear();
        state.finishing.clear();
        state.write_target = None;
        state.waiting_texts.clear();
        state.starting = None;
        state.resuming = None;
        state.start_folders.clear();
        state.new_steps.reset();
        state.choosing = None;
        state.model_steps.reset();
        state.picks = Picks::default();
        state.commands_set = false;
        state.topics.clear();
        state.threads = false;
        state.threads_refused = false;
        state.threads_seen = None;
        state.threads_failed = None;
        state.figure_missed.clear();
        state.albums.clear();
        state.not_picture_group = None;
        state.spoken.clear();
        state.steps.clear();
        state.pictured.clear();
        state.typing.clear();
        state.placing.clear();
        state.held = None;
        state.hearing = None;
        state.end_waits.clear();
        state.app = None;
        state.members = None;
        state.token_settled = true;
        state.settings.enabled = false;
        self.refresh(&mut state);
        let status = self.status_of(&state);
        drop(state);
        // Nothing is sent or read from here on; the store may take a while.
        self.host.save_token(None);
        self.host.save(&Stored::default());
        self.host.set_enabled(false);
        status
    }

    /// The test message, with buttons that answer nothing.
    pub fn send_test(&self) {
        let mut state = self.state.lock().unwrap();
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        let (keyboard, _) = self.numbered(&mut state, &messages::test_buttons(), "test");
        self.enqueue(Job::Call {
            method: "sendMessage",
            body: message_body(chat, messages::TEST, json!(keyboard)),
        });
    }

    // MARK: Reading updates

    fn read_updates(self: Arc<Self>) {
        let mut drained = 0u64;
        let mut backoff = 2u64;
        loop {
            let (transport, epoch, offset, unknown) = {
                let mut state = self.state.lock().unwrap();
                while !state.listens() {
                    state = self.poll_wake.wait(state).unwrap();
                }
                let Some(transport) = state.transport.clone() else {
                    continue;
                };
                (
                    transport,
                    state.listen_epoch,
                    state.offset,
                    state.threads_seen.is_none(),
                )
            };
            // Threads may have been turned on or off in BotFather meanwhile;
            // asked again until Telegram answers once (it may start offline).
            if epoch != drained || unknown {
                self.ask_threads(transport.as_ref());
            }
            if epoch != drained {
                match transport.call(
                    "getUpdates",
                    &json!({"offset": -1, "timeout": 0}),
                    Duration::from_secs(20),
                ) {
                    Ok(last) => {
                        if let Some(id) = last
                            .as_array()
                            .and_then(|l| l.last())
                            .and_then(|u| int(&u["update_id"]))
                        {
                            let mut state = self.state.lock().unwrap();
                            state.offset = state.offset.max(id + 1);
                        }
                        drained = epoch;
                    }
                    Err(failure) => self.failed(failure, &mut backoff),
                }
                continue;
            }
            let body = json!({"offset": offset, "timeout": 50,
                              "allowed_updates": ["message", "callback_query"]});
            let polled = watched(POLL, POLL_GRACE, WATCH_EVERY, &clock(), move || {
                transport.call("getUpdates", &body, POLL)
            });
            let answer = match polled {
                Watched::Done(answer) => answer,
                // The computer slept meanwhile: a call made before isn't coming back.
                Watched::Slept => {
                    eprintln!("openbar: the computer slept; reading Telegram again");
                    continue;
                }
                // No answer long past its time: stuck, so asked again.
                Watched::Stuck => {
                    eprintln!("openbar: reading Telegram stalled; reading it again");
                    Err(Failure::Network)
                }
            };
            match answer {
                Ok(updates) => {
                    backoff = 2;
                    {
                        let mut state = self.state.lock().unwrap();
                        if matches!(
                            state.problem.as_deref(),
                            Some("offline" | "conflict" | "intentOff")
                        ) {
                            state.problem = None;
                            self.refresh(&mut state);
                        }
                    }
                    for update in updates.as_array().into_iter().flatten() {
                        if let Some(id) = int(&update["update_id"]) {
                            let mut state = self.state.lock().unwrap();
                            state.offset = state.offset.max(id + 1);
                        }
                        self.handle(update);
                    }
                }
                Err(failure) => self.failed(failure, &mut backoff),
            }
        }
    }

    /// A problem in the bot's setup (Discord's), shown while linked.
    fn set_problem(&self, code: &str) {
        let mut state = self.state.lock().unwrap();
        if state.link.is_some() && state.problem.as_deref() != Some(code) {
            state.problem = Some(code.to_owned());
            self.refresh(&mut state);
        }
    }

    fn failed(&self, failure: Failure, backoff: &mut u64) {
        let wait = match &failure {
            Failure::Unauthorized => {
                let mut state = self.state.lock().unwrap();
                state.revoked = true;
                state.problem = Some("revoked".into());
                self.refresh(&mut state);
                return;
            }
            Failure::Conflict => {
                let mut state = self.state.lock().unwrap();
                state.problem = Some("conflict".into());
                self.refresh(&mut state);
                30
            }
            Failure::TooMany(wait) => *wait,
            Failure::Network | Failure::Refused(_) | Failure::Problem(_) => {
                if failure == Failure::Network {
                    let mut state = self.state.lock().unwrap();
                    if state.problem.is_none() {
                        state.problem = Some("offline".into());
                        self.refresh(&mut state);
                    }
                }
                // Reading is how a code links too: shown linked or not.
                if let Failure::Problem(code) = &failure {
                    let mut state = self.state.lock().unwrap();
                    if state.problem.as_deref() != Some(code) {
                        state.problem = Some(code.clone());
                        self.refresh(&mut state);
                    }
                }
                let wait = *backoff;
                *backoff = (*backoff * 2).min(60);
                wait
            }
        };
        thread::sleep(Duration::from_secs(wait));
    }

    /// One update: a message, or a tap on a button.
    pub fn handle(&self, update: &Value) {
        let effects = {
            let mut state = self.state.lock().unwrap();
            if update["message"].is_object() {
                self.handle_message(&mut state, &update["message"])
            } else if update["callback_query"].is_object() {
                self.handle_tap(&mut state, &update["callback_query"])
            } else {
                Vec::new()
            }
        };
        for effect in effects {
            self.perform(effect);
        }
    }

    fn handle_message(&self, state: &mut State, message: &Value) -> Vec<Effect> {
        let chat = &message["chat"];
        let from = &message["from"];
        let (Some(chat_id), Some(user_id)) = (int(&chat["id"]), int(&from["id"])) else {
            return Vec::new();
        };
        if chat["type"].as_str() != Some("private") || from["is_bot"].as_bool() == Some(true) {
            return Vec::new();
        }
        let to = To {
            chat: chat_id,
            thread: thread_of(message),
        };
        // A picture's words are its caption.
        let text = message["text"]
            .as_str()
            .or(message["caption"].as_str())
            .unwrap_or("");
        if state.link.is_none() && state.linking.is_some() {
            let Some(code) = messages::code_in(text) else {
                return Vec::new();
            };
            let now = self.host.now();
            let (expected, expires) = state
                .linking
                .as_ref()
                .map(|l| (l.code.clone(), l.expires))
                .unwrap();
            // A server channel's message not to the bot (Discord marks it):
            // the right code still links, any other word that looks like a
            // code is someone else's and no try at all.
            if code != expected && message["addressed"].as_bool() == Some(false) {
                return Vec::new();
            }
            if now > expires {
                state.linking = None;
                state.problem = Some("codeExpired".into());
            } else if code == expected {
                let link = Link {
                    chat: chat_id,
                    user: user_id,
                    name: person(from),
                };
                state.link = Some(link);
                state.linking = None;
                state.problem = None;
                state.settings.enabled = true;
                state.ends_ready = false;
                // Discord's threads depend on where it was linked: asked again.
                if self.channel.threads_by_chat() {
                    state.threads_seen = None;
                    state.threads_failed = None;
                }
                self.host.save(&stored(state));
                self.say(to, &messages::linked(&self.host.computer()));
                self.set_commands(state);
                self.refresh(state);
                return vec![Effect::Enable];
            } else {
                let tries = state.linking.as_mut().map_or(0, |l| {
                    l.tries += 1;
                    l.tries
                });
                if tries >= messages::CODE_TRIES {
                    state.linking = None;
                    state.problem = Some("tooManyTries".into());
                }
                self.say(to, messages::WRONG_CODE);
            }
            self.refresh(state);
            return Vec::new();
        }
        // Anyone but the linked person, or a group, is not answered at all.
        let Some(link) = state.link.clone() else {
            return Vec::new();
        };
        if !state.active() || chat_id != link.chat || user_id != link.user {
            return Vec::new();
        }
        // The linked person wrote (pressed Start, say): the bot isn't blocked any more.
        if state.problem.as_deref() == Some("blocked") {
            state.problem = None;
            self.refresh(state);
        }
        // Nothing typed while Openbar was not running reaches a session later.
        if message["date"].as_f64().unwrap_or(0.0) < state.started - 120.0 {
            return Vec::new();
        }
        // A voice note still being heard: this waits behind it, in order. A
        // command carries nothing for a session and doesn't wait; a photo
        // does, whatever its caption starts with.
        if let Some(hearing) = state.hearing.as_mut()
            && (!text.trim_start().starts_with('/') || picture_in(message).is_some())
        {
            hearing.queued.push(message.clone());
            return Vec::new();
        }
        // In a thread every message answers the thread's first one (the
        // service message that made it, whose number isn't the thread's):
        // that is the thread itself, not a reply.
        let reply = &message["reply_to_message"];
        let reply_to = int(&reply["message_id"])
            .filter(|_| reply["forum_topic_created"].is_null())
            .filter(|id| Some(*id) != to.thread);
        let picture = picture_in(message);
        let group = message["media_group_id"].as_str();
        let mut ids: Vec<i64> = int(&message["message_id"]).into_iter().collect();
        let mut effects = Vec::new();
        // Only words on their own: a file's caption is about the file.
        let words = message["text"].as_str().unwrap_or("").trim();
        let typed = picture.is_none() && !words.is_empty() && !words.starts_with('/');
        let spoken = picture.is_none() && message["voice"].is_object();
        // Photos waiting for their words: these are them, or they go alone first.
        let mut photos = None;
        let more = picture.is_some() && group.is_some_and(|g| state.albums.contains_key(g));
        let waiting = if more {
            Vec::new()
        } else {
            // An album with a caption has its words: it goes before what came after it.
            let captioned: Vec<Album> = state
                .albums
                .extract_if(|_, album| !album.caption.trim().is_empty())
                .map(|(_, album)| album)
                .collect();
            for album in captioned {
                effects.extend(self.deliver_album(state, album));
            }
            self.waiting_photos(state)
        };
        for held in waiting {
            if photos.is_none() && held.to.thread == to.thread && (typed || spoken) {
                photos = Some(held);
            } else {
                effects.extend(self.deliver_held(state, held));
            }
        }
        if typed && let Some(held) = photos {
            ids.splice(0..0, held.ids);
            effects.extend(self.typed(state, text, held.reply_to, held.to, held.pictures, ids));
            return effects;
        }
        // A voice note: its words go as if typed, once heard on this computer.
        if spoken {
            let note = &message["voice"];
            match (voice::gate(note), note["file_id"].as_str()) {
                (voice::Gate::TooLong, _) => self.say(to, messages::VOICE_TOO_LONG),
                (voice::Gate::Fetch, Some(file)) => {
                    state.next_photo += 1;
                    let mark = state.next_photo;
                    state.hearing = Some(Hearing {
                        mark,
                        queued: Vec::new(),
                        photos: photos.take(),
                    });
                    effects.push(Effect::Voice {
                        file: file.to_owned(),
                        reply_to,
                        to,
                        ids,
                        mark,
                    });
                }
                _ => self.say(to, messages::VOICE_UNREADABLE),
            }
            // No words to come: the photos go without.
            if let Some(held) = photos {
                effects.extend(self.deliver_held(state, held));
            }
            return effects;
        }
        if picture.is_none() && NOT_PICTURES.iter().any(|kind| !message[*kind].is_null()) {
            // Its caption doesn't go on its own either: it was about the file.
            if group.is_none() || state.not_picture_group.as_deref() != group {
                self.say(to, messages::NOT_PICTURE);
            }
            state.not_picture_group = group.map(str::to_owned);
            return effects;
        }
        effects.extend(match (picture, group) {
            (Some(picture), Some(group)) => {
                self.collect(state, group, picture, text, reply_to, to, ids)
            }
            // A photo with no words: the words may come next.
            (Some(picture), None) if text.trim().is_empty() && !ids.is_empty() => {
                self.hold(state, picture, reply_to, to, ids);
                Vec::new()
            }
            (picture, _) => self.typed(
                state,
                text,
                reply_to,
                to,
                picture.into_iter().collect(),
                ids,
            ),
        });
        effects
    }

    /// The photos still waiting for words, taken.
    fn waiting_photos(&self, state: &mut State) -> Vec<Held> {
        let bare: Vec<String> = state
            .albums
            .iter()
            .filter(|(_, album)| album.caption.trim().is_empty())
            .map(|(group, _)| group.clone())
            .collect();
        let albums: Vec<Album> = bare
            .iter()
            .filter_map(|group| state.albums.remove(group))
            .collect();
        let held = state.held.take().into_iter();
        held.chain(albums.into_iter().map(|album| Held {
            pictures: album.pictures,
            reply_to: album.reply_to,
            to: album.to,
            ids: album.ids,
            mark: album.mark,
        }))
        .collect()
    }

    /// Photos no words came for go alone.
    fn deliver_held(&self, state: &mut State, held: Held) -> Vec<Effect> {
        self.typed(state, "", held.reply_to, held.to, held.pictures, held.ids)
    }

    /// Keeps a photo sent without words a moment, for the words that follow it.
    fn hold(
        &self,
        state: &mut State,
        picture: String,
        reply_to: Option<i64>,
        to: To,
        ids: Vec<i64>,
    ) {
        state.next_photo += 1;
        let mark = state.next_photo;
        state.held = Some(Held {
            pictures: vec![picture],
            reply_to,
            to,
            ids,
            mark,
        });
        let me = self.me.clone();
        thread::spawn(move || {
            thread::sleep(HOLD_WAIT);
            if let Some(bridge) = me.upgrade() {
                bridge.hold_ended(mark);
            }
        });
    }

    /// No words came for the held photo: it goes alone.
    fn hold_ended(&self, mark: u64) {
        let effects = {
            let mut state = self.state.lock().unwrap();
            if !state.held.as_ref().is_some_and(|h| h.mark == mark) {
                return;
            }
            let held = state.held.take().unwrap();
            if !state.active() {
                return;
            }
            self.deliver_held(&mut state, held)
        };
        for effect in effects {
            self.perform(effect);
        }
    }

    /// A photo of an album: kept with the others until a moment passes with
    /// no more, then they go together, once.
    #[allow(clippy::too_many_arguments)]
    fn collect(
        &self,
        state: &mut State,
        group: &str,
        picture: String,
        caption: &str,
        reply_to: Option<i64>,
        to: To,
        ids: Vec<i64>,
    ) -> Vec<Effect> {
        let now = self.host.now();
        // Long after the last one: another album, and the one before goes now.
        let effects = match state.albums.remove(group) {
            Some(album) if now - album.last > ALBUM_GAP => self.deliver_album(state, album),
            Some(album) => {
                state.albums.insert(group.to_owned(), album);
                Vec::new()
            }
            None => Vec::new(),
        };
        state.next_photo += 1;
        let mark = state.next_photo;
        let album = state
            .albums
            .entry(group.to_owned())
            .or_insert_with(|| Album {
                pictures: Vec::new(),
                caption: String::new(),
                reply_to,
                to,
                last: now,
                mark,
                ids: Vec::new(),
            });
        album.ids.extend(ids);
        if album.pictures.len() < PHONE_PICTURES {
            album.pictures.push(picture);
        }
        if album.caption.trim().is_empty() {
            caption.clone_into(&mut album.caption);
        }
        album.last = now;
        album.mark = mark;
        // With no words so far, they may come next, as for a single photo.
        let wait = if album.caption.trim().is_empty() {
            HOLD_WAIT
        } else {
            ALBUM_WAIT
        };
        let me = self.me.clone();
        let group = group.to_owned();
        thread::spawn(move || {
            thread::sleep(wait);
            if let Some(bridge) = me.upgrade() {
                bridge.album_ended(&group, mark);
            }
        });
        effects
    }

    /// No photo came after the one marked: the album goes.
    fn album_ended(&self, group: &str, mark: u64) {
        let effects = {
            let mut state = self.state.lock().unwrap();
            if !state.albums.get(group).is_some_and(|a| a.mark == mark) {
                return;
            }
            let album = state.albums.remove(group).unwrap();
            if !state.active() {
                return;
            }
            self.deliver_album(&mut state, album)
        };
        for effect in effects {
            self.perform(effect);
        }
    }

    /// /resume: Recent's rows, read off the thread that reads updates, as
    /// numbered buttons.
    fn offer_recent(&self, rows: Vec<RecentRow>, to: To) {
        let mut state = self.state.lock().unwrap();
        state.starting = None;
        state.resume_step += 1;
        let step = state.resume_step;
        if rows.is_empty() {
            state.resuming = None;
            drop(state);
            return self.say(to, control::RESUME_NONE);
        }
        let lines: Vec<String> = rows
            .iter()
            .enumerate()
            .map(|(i, r)| {
                control::resume_line(i, messages::agent_name(r.agent), &r.name, &r.project)
            })
            .collect();
        let buttons: Vec<Vec<Button>> = rows
            .iter()
            .enumerate()
            .map(|(i, r)| {
                vec![Button {
                    title: control::resume_button(i, &r.name),
                    action: Action::Resume(step, i),
                }]
            })
            .collect();
        state.resuming = Some(Resuming {
            rows,
            step,
            row: None,
            background: false,
            prompt: None,
            thread: None,
            since: 0.0,
        });
        let (keyboard, _) = self.numbered(&mut state, &buttons, "resume");
        let text = std::iter::once(control::RESUME_WHICH.to_owned())
            .chain(lines)
            .collect::<Vec<_>>()
            .join("\n");
        self.enqueue(Job::Call {
            method: "sendMessage",
            body: to.body(&text, json!(keyboard)),
        });
    }

    /// The voice note `mark` is done: its words, shown back where it was sent
    /// and on their way as if typed there (or why there are none), then what
    /// waited behind it, in order. Nothing when another took its place.
    fn heard(
        &self,
        mark: u64,
        heard: Result<String, &'static str>,
        reply_to: Option<i64>,
        to: To,
        ids: Vec<i64>,
    ) {
        let effects = {
            let mut state = self.state.lock().unwrap();
            if !state.hearing.as_ref().is_some_and(|h| h.mark == mark) {
                return;
            }
            let hearing = state.hearing.take().unwrap();
            let (queued, mut photos) = (hearing.queued, hearing.photos);
            let mut effects = Vec::new();
            // Unlinked, or linked elsewhere, meanwhile: nothing goes.
            if state.active() && state.link.as_ref().is_some_and(|link| link.chat == to.chat) {
                match heard.map(|words| voice::spoken(&words)) {
                    Ok((words, _)) if words.is_empty() => self.say(to, messages::VOICE_EMPTY),
                    Ok((words, cut)) => {
                        self.say(to, &messages::voice_echo(&words, cut));
                        // Said about the photos sent just before it: one message.
                        let (reply_to, to, pictures, ids) = match photos.take() {
                            Some(held) => (
                                held.reply_to,
                                held.to,
                                held.pictures,
                                held.ids.into_iter().chain(ids).collect(),
                            ),
                            None => (reply_to, to, Vec::new(), ids),
                        };
                        effects =
                            self.typed_as(&mut state, &words, reply_to, to, pictures, ids, true);
                    }
                    Err(said) => self.say(to, said),
                }
                if let Some(held) = photos {
                    effects.extend(self.deliver_held(&mut state, held));
                }
            }
            for message in &queued {
                effects.extend(self.handle_message(&mut state, message));
            }
            effects
        };
        for effect in effects {
            self.perform(effect);
        }
    }

    fn deliver_album(&self, state: &mut State, album: Album) -> Vec<Effect> {
        self.typed(
            state,
            &album.caption,
            album.reply_to,
            album.to,
            album.pictures,
            album.ids,
        )
    }

    /// What the linked person sent: a command, an answer, or a message (with
    /// a picture, maybe) for a session.
    fn typed(
        &self,
        state: &mut State,
        raw: &str,
        reply_to: Option<i64>,
        to: To,
        pictures: Vec<String>,
        ids: Vec<i64>,
    ) -> Vec<Effect> {
        self.typed_as(state, raw, reply_to, to, pictures, ids, false)
    }

    /// The same for a voice note's words (`spoken`): they're never a command.
    #[allow(clippy::too_many_arguments)]
    fn typed_as(
        &self,
        state: &mut State,
        raw: &str,
        reply_to: Option<i64>,
        to: To,
        pictures: Vec<String>,
        ids: Vec<i64>,
        spoken: bool,
    ) -> Vec<Effect> {
        // What reaches a session: a voice note's words were cut to it already.
        let text = crate::sessions::service::reply_text(raw);
        if text.is_empty() && pictures.is_empty() {
            return Vec::new();
        }
        if pictures.is_empty()
            && !spoken
            && let Some(rest) = text.strip_prefix('/')
        {
            let command = rest
                .chars()
                .take_while(|c| !c.is_whitespace() && *c != '@')
                .collect::<String>()
                .to_lowercase();
            match command.as_str() {
                "start" => self.say(to, &messages::linked(&self.host.computer())),
                "sessions" => self.list_sessions(state, to),
                "new" => {
                    state.asked += 1;
                    return vec![Effect::Folders { to }];
                }
                "screen" => return self.screen(state, to),
                // In a session's thread: that session's turn.
                "stop" => match owner_of(state, to.thread)
                    .and_then(|id| state.sessions.iter().find(|s| s.id == id))
                {
                    Some(session) => {
                        return vec![Effect::Stop {
                            name: display_name(session),
                            session: session.id.clone(),
                            to,
                        }];
                    }
                    None => self.say(to, messages::STOP_WHERE),
                },
                // In a session's thread, or replying to one of its messages.
                "model" => match owner_of(state, to.thread)
                    .or_else(|| reply_to.and_then(|id| state.message_sessions.get(&id).cloned()))
                    .and_then(|id| state.sessions.iter().find(|s| s.id == id))
                {
                    Some(session) => {
                        return vec![Effect::SessionModels {
                            session: Box::new(session.clone()),
                            to,
                        }];
                    }
                    None => self.say(to, messages::MODEL_WHERE),
                },
                // In a session's thread, or replying to one of its messages (#497).
                "diff" => match owner_of(state, to.thread)
                    .or_else(|| reply_to.and_then(|id| state.message_sessions.get(&id).cloned()))
                    .and_then(|id| state.sessions.iter().find(|s| s.id == id))
                {
                    Some(session) => return self.diff(state, session, to),
                    None => self.say(to, super::diff::WHERE),
                },
                "mode" | "compact" => {
                    let session = owner_of(state, to.thread)
                        .or_else(|| {
                            reply_to.and_then(|id| state.message_sessions.get(&id).cloned())
                        })
                        .and_then(|id| state.sessions.iter().find(|s| s.id == id))
                        .cloned();
                    match (command.as_str(), session) {
                        ("mode", Some(session)) => {
                            return vec![Effect::SessionModes {
                                session: Box::new(session),
                                to,
                            }];
                        }
                        ("mode", None) => self.say(to, control::MODE_WHERE),
                        (_, Some(session)) => {
                            return vec![Effect::Compact {
                                name: display_name(&session),
                                session: session.id,
                                to,
                            }];
                        }
                        (_, None) => self.say(to, control::COMPACT_WHERE),
                    }
                }
                "usage" => return vec![Effect::Usage { to }],
                "resume" => {
                    state.asked += 1;
                    return vec![Effect::Recent { to }];
                }
                _ => self.say(to, messages::HELP),
            }
            return Vec::new();
        }
        // The prompt of a session being started from the phone: words,
        // pictures, or both (#597).
        if let Some(starting) = &state.starting
            && let (Some(agent), Some(prompt)) = (starting.agent, starting.prompt)
            && (reply_to == Some(prompt)
                || (reply_to.is_none()
                    && to.thread == starting.thread
                    && self.host.now() - starting.since < 600.0))
        {
            let starting = state.starting.take().unwrap();
            let asked = Box::new((starting.clone(), state.new_steps.clone()));
            // What was picked on the phone (#497), kept once it started.
            let pick = starting
                .picked
                .then(|| state.new_steps.model.clone())
                .flatten()
                .map(|model| {
                    let effort = (!model.efforts.is_empty())
                        .then(|| state.new_steps.effort.clone().unwrap_or_default());
                    (model.id.clone().unwrap_or_default(), effort)
                });
            state.new_steps.reset();
            return vec![Effect::Start {
                folder: starting.folder,
                agent,
                prompt: text,
                pictures,
                pick,
                asked,
                to,
            }];
        }
        // The prompt a session resumed from the phone goes on with (#497).
        if let Some(resuming) = &state.resuming
            && let (Some(_), Some(prompt)) = (&resuming.row, resuming.prompt)
            && (reply_to == Some(prompt)
                || (reply_to.is_none()
                    && to.thread == resuming.thread
                    && self.host.now() - resuming.since < 600.0))
        {
            let resuming = state.resuming.take().unwrap();
            return vec![Effect::Resume {
                asked: Some(Box::new(resuming.clone())),
                row: resuming.row.unwrap(),
                background: resuming.background,
                prompt: Some(text),
                pictures,
                to,
            }];
        }
        let sessions = state.sessions.clone();
        // A reply to a question's message is the person's own answer.
        if let Some(reply_to) = reply_to
            && pictures.is_empty()
        {
            let found = state
                .sent
                .iter()
                .find(|(_, s)| s.message == Some(reply_to))
                .map(|(k, _)| k.clone());
            if let Some(k) = found
                && let Some(ask) = open_ask(state, &k).filter(|a| !a.questions.is_empty())
            {
                return self.answer_typed(state, &k, &ask, text, to);
            }
        }
        let owner = owner_of(state, to.thread);
        // Written in the thread of a session that waits on the person: the
        // answer to its question, or not yet, while it asks to be allowed.
        if pictures.is_empty()
            && reply_to.is_none()
            && let Some(owner) = &owner
            && let Some(k) = state
                .sent
                .iter()
                .filter(|(_, e)| &e.session == owner && !e.settled && !e.answering)
                // A question it asks takes the words before what it asks to be allowed.
                .min_by_key(|(k, e)| {
                    let permission = open_ask(state, k).is_none_or(|a| a.questions.is_empty());
                    (permission, e.serial)
                })
                .map(|(k, _)| k.clone())
            && let Some(ask) = open_ask(state, &k)
        {
            if ask.questions.is_empty() {
                self.say(to, messages::ANSWER_ABOVE);
                return Vec::new();
            }
            return self.answer_typed(state, &k, &ask, text, to);
        }
        // A reply to a message about a session goes to that one (Write tapped
        // for another session in this thread, say); anything else written in
        // a session's thread goes to it, whatever Write picked.
        let replied = reply_to.and_then(|id| state.message_sessions.get(&id).cloned());
        // Pointed at a session that is gone: no other one takes it.
        let pointed = replied.is_some() || owner.is_some() || reply_to.is_some();
        let target = match (replied, owner, reply_to) {
            (Some(session), _, _) | (None, Some(session), _) => {
                messages::reply_target(Some(&session), &sessions)
            }
            (None, None, Some(_)) => {
                self.say(to, messages::UNKNOWN_REPLY);
                return Vec::new();
            }
            (None, None, None) => match state
                .write_target
                .as_ref()
                .filter(|id| sessions.iter().any(|s| &s.id == *id))
            {
                Some(id) => Some(id.clone()),
                None => messages::reply_target(None, &sessions),
            },
        };
        let Some(session) = target.and_then(|id| sessions.iter().find(|s| s.id == id).cloned())
        else {
            // Several could take it: the person picks, and the text waits.
            let open = reachable(&sessions);
            if pointed || open.is_empty() {
                self.say(to, messages::NO_SESSION);
            } else {
                self.ask_which(state, Waiting { text, pictures }, &open, to);
            }
            return Vec::new();
        };
        // Written in the session's own thread: a 👍 on the person's message
        // says it arrived, as in any chat.
        let own = to.thread.is_some()
            && state.topics.get(&session.id).and_then(|t| t.thread) == to.thread
            && !ids.is_empty();
        vec![Effect::Reply {
            name: display_name(&session),
            session: session.id,
            text,
            to,
            pictures,
            ids,
            own,
            hide_code: state.settings.hide_code,
        }]
    }

    /// Typed words as the answer to the first question still open.
    fn answer_typed(
        &self,
        state: &mut State,
        k: &str,
        ask: &Permission,
        text: String,
        to: To,
    ) -> Vec<Effect> {
        let entry = state.sent.get_mut(k).unwrap();
        let open = (0..ask.questions.len())
            .find(|q| {
                entry.picked.get(q).is_none_or(|p| p.is_empty()) && !entry.typed.contains_key(q)
            })
            .unwrap_or(0);
        entry.typed.insert(open, text);
        if let Some(answers) = messages::answers(ask, &entry.picked, &entry.typed) {
            let labels = messages::labels(&answers, ask);
            return self.answer(
                state,
                k,
                Decision::Answer(answers),
                Outcome::Answered(labels),
            );
        }
        self.say(to, messages::PICK_THE_REST);
        Vec::new()
    }

    /// /screen, when Settings allows it.
    fn screen(&self, state: &State, to: To) -> Vec<Effect> {
        if !state.settings.screenshots {
            self.say(to, messages::SCREEN_OFF);
            return Vec::new();
        }
        // A screen can show code: with Don't send code on, nothing like that leaves.
        if state.settings.hide_code {
            self.say(to, messages::SCREEN_HIDDEN);
            return Vec::new();
        }
        vec![Effect::Screen { to }]
    }

    /// /diff (#497): a session's uncommitted changes, unless Don't send code
    /// is on or the session works on another host.
    fn diff(&self, state: &State, session: &Session, to: To) -> Vec<Effect> {
        let name = display_name(session);
        // A diff is code: with Don't send code on, none leaves.
        if state.settings.hide_code {
            self.say(to, super::diff::HIDDEN);
            return Vec::new();
        }
        // A session on another host changed files there, not here.
        if session.remote.is_some() {
            self.say(to, &super::diff::remote(&name));
            return Vec::new();
        }
        vec![Effect::Diff {
            cwd: session.cwd.clone(),
            name,
            to,
        }]
    }

    /// /diff's summary, and the diff as a file when it's long. Don't send
    /// code is read again here, as on the Mac: one turned on while git ran
    /// keeps the diff on the computer.
    fn send_diff(
        &self,
        transport: &dyn Transport,
        to: To,
        changes: &super::diff::Changes,
    ) -> Option<String> {
        let hidden = || self.state.lock().unwrap().settings.hide_code;
        if hidden() {
            return Some(super::diff::HIDDEN.to_owned());
        }
        let (text, file) = super::diff::message(changes);
        let _ = patient(|| transport.call("sendMessage", &to.body(&text, json!([])), STEP));
        // And again before the file, for one turned on while the summary went.
        if let Some(data) = file.filter(|_| !hidden()) {
            let fields = fields(to.chat, to.thread, &[]);
            let upload = Upload {
                field: "document".into(),
                name: super::diff::file_name(&changes.project),
                mime: "text/x-diff".into(),
                data,
            };
            let _ = patient(|| {
                transport.upload("sendDocument", &fields, std::slice::from_ref(&upload))
            });
        }
        None
    }

    /// Asks where a message goes, one button a session; the message waits.
    fn ask_which(&self, state: &mut State, waiting: Waiting, sessions: &[&Session], to: To) {
        state.next_text += 1;
        let number = state.next_text;
        state.waiting_texts.insert(number, waiting);
        if state.waiting_texts.len() > 20 {
            state.waiting_texts.pop_first();
        }
        let mut keyboard = Vec::new();
        for session in sessions.iter().take(8) {
            let title = format!(
                "{} · {}",
                messages::agent_name(session.provider),
                display_name(session)
            );
            let row = [vec![Button {
                title,
                action: Action::Deliver(number),
            }]];
            keyboard.extend(self.numbered(state, &row, &session_key(&session.id)).0);
        }
        self.enqueue(Job::Call {
            method: "sendMessage",
            body: to.body(messages::WHICH_ONE, json!(keyboard)),
        });
    }

    /// The commands Telegram lists under the message field, once a run.
    fn set_commands(&self, state: &mut State) {
        if state.commands_set || state.transport.is_none() {
            return;
        }
        state.commands_set = true;
        self.enqueue(Job::Call {
            method: "setMyCommands",
            body: json!({"commands": messages::commands(), "scope": {"type": "all_private_chats"}}),
        });
    }

    /// /sessions: what each one does, with Write and Stop.
    fn list_sessions(&self, state: &mut State, to: To) {
        let shown: Vec<Session> = state
            .sessions
            .iter()
            .filter(|s| listed(s))
            .take(12)
            .cloned()
            .collect();
        let named: Vec<(&Session, String)> = shown.iter().map(|s| (s, display_name(s))).collect();
        let text = messages::session_list(&named, &self.host.computer(), state.settings.hide_code);
        let mut keyboard = Vec::new();
        for (index, session) in shown.iter().enumerate() {
            let mut row = Vec::new();
            if session.accepts_replies {
                row.push(Button {
                    title: format!("{}. Write", index + 1),
                    action: Action::Write,
                });
            }
            if session.can_stop && session.phase.is_working() {
                row.push(Button {
                    title: format!("{}. Stop", index + 1),
                    action: Action::Stop,
                });
            }
            if !row.is_empty() {
                keyboard.extend(self.numbered(state, &[row], &session_key(&session.id)).0);
            }
        }
        // A reply to a list of one goes to that session.
        let only = match shown.as_slice() {
            [only] => Some(only.id.clone()),
            _ => None,
        };
        self.enqueue(Job::Send {
            body: to.body(&text, json!(keyboard)),
            chat: None,
            serial: None,
            key: None,
            session: only,
            topic: false,
            replaces: None,
        });
    }

    /// A button that isn't a request's: a card's, a list's, New session's
    /// or the test's. None for a request's button.
    fn command(
        &self,
        state: &mut State,
        action: &Action,
        key: &str,
        query: &str,
        to: To,
    ) -> Option<Vec<Effect>> {
        let session = session_of(key)
            .and_then(|id| state.sessions.iter().find(|s| s.id == id))
            .cloned();
        match action {
            Action::Finish(take) => {
                let Some(session) = session.filter(|s| state.finishing.contains_key(&s.id)) else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                return Some(self.finish_tap(state, *take, &session, to));
            }
            Action::Write => {
                let Some(session) = session.filter(|s| s.accepts_replies) else {
                    self.answer_tap(state, query, Some(messages::CANT_WRITE));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                state.write_target = Some(session.id.clone());
                let text = messages::writing(&display_name(&session));
                self.enqueue(Job::Send {
                    body: asking(to, &text, "Message"),
                    chat: None,
                    serial: None,
                    key: None,
                    session: Some(session.id),
                    topic: false,
                    replaces: None,
                });
            }
            Action::Stop => {
                let Some(session) = session else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                return Some(vec![Effect::Stop {
                    name: display_name(&session),
                    session: session.id,
                    to,
                }]);
            }
            Action::Deliver(number) => {
                let Some((session, waiting)) =
                    session.and_then(|s| Some((s, state.waiting_texts.remove(number)?)))
                else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                state.write_target = Some(session.id.clone());
                return Some(vec![Effect::Reply {
                    name: display_name(&session),
                    session: session.id,
                    text: waiting.text,
                    to,
                    pictures: waiting.pictures,
                    ids: Vec::new(),
                    own: false,
                    hide_code: state.settings.hide_code,
                }]);
            }
            Action::NewIn(folder) => {
                self.answer_tap(state, query, None);
                return Some(vec![Effect::Agents {
                    folder: *folder,
                    to,
                }]);
            }
            Action::NewWith(agent) => {
                self.answer_tap(state, query, None);
                let Some(starting) = state.starting.as_mut() else {
                    return Some(Vec::new());
                };
                starting.agent = Some(*agent);
                starting.thread = to.thread;
                starting.picked = false;
                // The buttons of the agent picked before stop answering.
                state.new_steps.reset();
                return Some(vec![Effect::Models {
                    agent: *agent,
                    step: state.new_steps.step,
                    to,
                }]);
            }
            Action::NewModel(step, index) => {
                if !self.picked_model(state, *step, *index, to) {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                }
                self.answer_tap(state, query, None);
            }
            Action::NewEffort(step, effort) => {
                let picked = state.starting.as_ref().is_some_and(|s| s.picked)
                    && state.new_steps.pick_effort(effort, *step);
                if !picked {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                }
                self.answer_tap(state, query, None);
                self.ask_prompt(state, to);
            }
            Action::Model(step, index) => {
                let Some(session) = session else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                let Some(effects) = self.chose_model(state, &session, *step, *index, to) else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                return Some(effects);
            }
            Action::Effort(step, effort) => {
                let picked = session.filter(|session| {
                    state
                        .choosing
                        .as_ref()
                        .is_some_and(|c| c.session == session.id)
                        && state.model_steps.pick_effort(effort, *step)
                });
                let (Some(session), Some(model)) = (picked, state.model_steps.model.clone()) else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                state.choosing = None;
                state.model_steps.reset();
                return Some(vec![Effect::ChangeModel {
                    name: display_name(&session),
                    session: session.id,
                    model,
                    effort: Some(effort.clone()),
                    to,
                }]);
            }
            Action::Mode(step, mode) => {
                let Some(session) = session.filter(|s| {
                    state.mode_step == *step && state.mode_session.as_deref() == Some(s.id.as_str())
                }) else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                state.mode_step += 1;
                state.mode_session = None;
                return Some(vec![Effect::ChangeMode {
                    name: display_name(&session),
                    codex: session.provider == Provider::Codex,
                    session: session.id,
                    mode: *mode,
                    to,
                }]);
            }
            Action::Resume(step, index) => {
                let picked = state
                    .resuming
                    .as_ref()
                    .filter(|r| r.step == *step && r.row.is_none())
                    .and_then(|r| r.rows.get(*index).cloned());
                let Some(row) = picked else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                state.resume_step += 1;
                let step = state.resume_step;
                if let Some(resuming) = state.resuming.as_mut() {
                    resuming.step = step;
                    resuming.row = Some(row.clone());
                }
                let mut buttons = Vec::new();
                if row.background {
                    buttons.push(Button {
                        title: control::RESUME_BACKGROUND.into(),
                        action: Action::ResumeHow(step, true),
                    });
                }
                buttons.push(Button {
                    title: control::RESUME_TERMINAL.into(),
                    action: Action::ResumeHow(step, false),
                });
                self.ask(
                    state,
                    to,
                    &control::resume_how(&row.name),
                    buttons,
                    "resume",
                );
            }
            Action::ResumeHow(step, background) => {
                let picked = state
                    .resuming
                    .as_ref()
                    .filter(|r| r.step == *step && r.prompt.is_none())
                    .and_then(|r| r.row.clone());
                let Some(row) = picked else {
                    self.answer_tap(state, query, Some(messages::SETTLED));
                    return Some(Vec::new());
                };
                self.answer_tap(state, query, None);
                state.resume_step += 1;
                let step = state.resume_step;
                if !control::needs_prompt(row.agent == Provider::Codex, *background) {
                    state.resuming = None;
                    return Some(vec![Effect::Resume {
                        row,
                        background: *background,
                        prompt: None,
                        pictures: Vec::new(),
                        asked: None,
                        to,
                    }]);
                }
                let now = self.host.now();
                if let Some(resuming) = state.resuming.as_mut() {
                    resuming.step = step;
                    resuming.background = *background;
                    resuming.thread = to.thread;
                    resuming.since = now;
                }
                self.enqueue(Job::ResumePrompt {
                    body: asking(to, &control::resume_prompt(&row.name), "Prompt"),
                    step,
                });
            }
            Action::Test(allow) => {
                self.answer_tap(state, query, Some(messages::test_answered(*allow)));
            }
            _ => return None,
        }
        Some(Vec::new())
    }

    /// New session: the model picked, so its effort is asked for, when it
    /// takes one, else the prompt (#497). False for a tap on an older
    /// step's button.
    fn picked_model(&self, state: &mut State, step: u64, index: usize, to: To) -> bool {
        let Some((agent, folder)) = state
            .starting
            .as_ref()
            .filter(|s| s.picked)
            .and_then(|s| Some((s.agent?, s.folder.path.clone())))
        else {
            return false;
        };
        let Some(model) = state.new_steps.pick_model(index, step) else {
            return false;
        };
        if model.efforts.is_empty() {
            self.ask_prompt(state, to);
            return true;
        }
        let key = model.id.clone().unwrap_or_default();
        let last = state.picks.effort(agent, &key, &folder).map(str::to_owned);
        let efforts = messages::effort_picks(&model, last.as_deref(), true);
        let next = state
            .new_steps
            .offer_efforts(efforts.iter().map(|(id, _)| id.clone()).collect());
        let buttons = efforts
            .into_iter()
            .map(|(id, title)| Button {
                title,
                action: Action::NewEffort(next, id),
            })
            .collect();
        let text = messages::which_effort(&messages::model_title(&model));
        self.ask(state, to, &text, buttons, "new");
        true
    }

    /// A prompt that was only a picture never came: it's waited for again,
    /// unless the phone was unlinked or asked for another session meanwhile.
    /// `asked` is the count of /new and /resume it belongs to.
    fn await_prompt_again(
        &self,
        link: &Option<Link>,
        asked: u64,
        back: impl FnOnce(&mut State, f64),
    ) {
        let now = self.host.now();
        let mut state = self.state.lock().unwrap();
        if link.is_some()
            && state.link == *link
            && state.asked == asked
            && state.starting.is_none()
            && state.resuming.is_none()
        {
            back(&mut state, now);
        }
    }

    /// New session's last step: the prompt, as a reply.
    fn ask_prompt(&self, state: &mut State, to: To) {
        let Some(starting) = state.starting.as_ref() else {
            return;
        };
        let Some(agent) = starting.agent else {
            return;
        };
        let mut name = messages::agent_name(agent).to_owned();
        if starting.picked
            && let Some(model) = &state.new_steps.model
        {
            name = format!(
                "{name} · {}",
                messages::pick_summary(model, state.new_steps.effort.as_deref())
            );
        }
        let text = messages::new_prompt(&name, &starting.folder.name);
        self.enqueue(Job::Prompt {
            body: asking(to, &text, "Prompt"),
            agent,
        });
    }

    /// A question with buttons, two a row, where it was asked.
    fn ask(&self, state: &mut State, to: To, text: &str, buttons: Vec<Button>, key: &str) {
        let rows: Vec<Vec<Button>> = buttons.chunks(2).map(<[Button]>::to_vec).collect();
        let (keyboard, _) = self.numbered(state, &rows, key);
        self.enqueue(Job::Call {
            method: "sendMessage",
            body: to.body(text, json!(keyboard)),
        });
    }

    /// /model: the model picked; its effort next, when it takes one. None
    /// for a tap on an older message.
    fn chose_model(
        &self,
        state: &mut State,
        session: &Session,
        step: u64,
        index: usize,
        to: To,
    ) -> Option<Vec<Effect>> {
        let change = state
            .choosing
            .as_ref()
            .filter(|c| c.session == session.id)?
            .change;
        let model = state.model_steps.pick_model(index, step)?;
        let with_default = change == ModelChange::Claude;
        let efforts = messages::effort_picks(&model, session.effort.as_deref(), with_default);
        if model.efforts.is_empty() || efforts.is_empty() {
            state.choosing = None;
            state.model_steps.reset();
            return Some(vec![Effect::ChangeModel {
                name: display_name(session),
                session: session.id.clone(),
                model,
                effort: None,
                to,
            }]);
        }
        let next = state
            .model_steps
            .offer_efforts(efforts.iter().map(|(id, _)| id.clone()).collect());
        let buttons = efforts
            .into_iter()
            .map(|(id, title)| Button {
                title,
                action: Action::Effort(next, id),
            })
            .collect();
        let text = messages::which_effort(&messages::model_title(&model));
        self.ask(state, to, &text, buttons, &session_key(&session.id));
        Some(Vec::new())
    }

    fn handle_tap(&self, state: &mut State, query: &Value) -> Vec<Effect> {
        let Some(id) = query["id"].as_str().map(str::to_owned) else {
            return Vec::new();
        };
        let Some(link) = state.link.clone() else {
            return Vec::new();
        };
        if int(&query["from"]["id"]) != Some(link.user)
            || int(&query["message"]["chat"]["id"]) != Some(link.chat)
        {
            return Vec::new();
        }
        let Some((run, number)) = query["data"].as_str().and_then(messages::parse_callback) else {
            self.answer_tap(state, &id, None);
            return Vec::new();
        };
        if run != state.run {
            self.answer_tap(state, &id, Some(messages::EARLIER_RUN));
            return Vec::new();
        }
        let found = state.actions.get(&number).cloned();
        // Answers go back to the thread of the message tapped.
        let to = To {
            chat: link.chat,
            thread: thread_of(&query["message"]),
        };
        if state.active()
            && let Some((k, action)) = &found
            && let Some(effects) = self.command(state, action, k, &id, to)
        {
            return effects;
        }
        let live = found.as_ref().and_then(|(k, action)| {
            let entry = state.sent.get(k)?;
            if entry.settled || entry.answering || !state.active() {
                return None;
            }
            let session = state
                .sessions
                .iter()
                .find(|s| s.id == entry.session)?
                .clone();
            let ask = session
                .permission
                .iter()
                .chain(&session.later_asks)
                .find(|p| p.request_id == entry.request)?
                .clone();
            Some((k.clone(), action.clone(), session, ask))
        });
        let Some((k, action, session, ask)) = live else {
            self.answer_tap(state, &id, Some(messages::SETTLED));
            return Vec::new();
        };
        self.answer_tap(state, &id, None);
        match action {
            Action::Allow => {
                let outcome = if messages::is_plan(&ask) {
                    Outcome::PlanApproved(None)
                } else {
                    Outcome::Allowed
                };
                self.answer(state, &k, Decision::Allow, outcome)
            }
            Action::Always if session.codex_server() => {
                let mut effects = vec![Effect::AutoAllow(session.id.clone())];
                effects.extend(self.answer(state, &k, Decision::Allow, Outcome::Always));
                effects
            }
            Action::Always => self.answer(state, &k, Decision::AllowAlways, Outcome::Always),
            Action::Deny => self.answer(state, &k, Decision::Deny, Outcome::Denied),
            Action::KeepPlanning => self.answer(state, &k, Decision::Deny, Outcome::KeptPlanning),
            Action::Skip => self.answer(state, &k, Decision::Deny, Outcome::Skipped),
            Action::ApprovePlan(mode) => self.answer(
                state,
                &k,
                mode.map_or(Decision::Allow, Decision::ApprovePlan),
                Outcome::PlanApproved(mode.map(|m| messages::plan_label(m).to_owned())),
            ),
            Action::Pick(q, o) => {
                if q >= ask.questions.len() {
                    return Vec::new();
                }
                if messages::answers_on_tap(&ask) {
                    let picked = Picked::from([(q, [o].into())]);
                    let Some(answers) = messages::answers(&ask, &picked, &BTreeMap::new()) else {
                        return Vec::new();
                    };
                    let labels = messages::labels(&answers, &ask);
                    return self.answer(
                        state,
                        &k,
                        Decision::Answer(answers),
                        Outcome::Answered(labels),
                    );
                }
                let hide = state.settings.hide_code;
                let entry = state.sent.get_mut(&k).unwrap();
                let chosen = entry.picked.entry(q).or_default();
                if ask.questions[q].multi_select {
                    if !chosen.remove(&o) {
                        chosen.insert(o);
                    }
                } else {
                    *chosen = [o].into();
                    entry.typed.remove(&q);
                }
                let picked = entry.picked.clone();
                let message = entry.message;
                let old = std::mem::take(&mut entry.numbers);
                for n in old {
                    state.actions.remove(&n);
                }
                let buttons = messages::buttons(&ask, &session, hide, &picked);
                let keyboard = self.issue(state, &buttons, &k);
                if let Some(message) = message {
                    self.enqueue(Job::Call {
                        method: "editMessageReplyMarkup",
                        body: json!({"chat_id": link.chat, "message_id": message, "reply_markup": {"inline_keyboard": keyboard}}),
                    });
                }
                Vec::new()
            }
            Action::Send => {
                let entry = &state.sent[&k];
                let Some(answers) = messages::answers(&ask, &entry.picked, &entry.typed) else {
                    return Vec::new();
                };
                let labels = messages::labels(&answers, &ask);
                self.answer(
                    state,
                    &k,
                    Decision::Answer(answers),
                    Outcome::Answered(labels),
                )
            }
            // Not a request's: `command` took it.
            Action::Write
            | Action::Stop
            | Action::Deliver(_)
            | Action::NewIn(_)
            | Action::NewWith(_)
            | Action::NewModel(..)
            | Action::NewEffort(..)
            | Action::Model(..)
            | Action::Effort(..)
            | Action::Mode(..)
            | Action::Resume(..)
            | Action::ResumeHow(..)
            | Action::Finish(_)
            | Action::Test(_) => Vec::new(),
        }
    }

    fn answer_tap(&self, state: &State, id: &str, text: Option<&str>) {
        let Some(transport) = state.transport.clone() else {
            return;
        };
        let mut body = json!({"callback_query_id": id});
        if let Some(text) = text {
            body["text"] = json!(text);
        }
        thread::spawn(move || {
            let _ = transport.call("answerCallbackQuery", &body, Duration::from_secs(10));
        });
    }

    /// Marks the request as being answered; the answer goes out once the state is let go.
    fn answer(
        &self,
        state: &mut State,
        k: &str,
        decision: Decision,
        outcome: Outcome,
    ) -> Vec<Effect> {
        let Some(entry) = state.sent.get_mut(k) else {
            return Vec::new();
        };
        entry.answering = true;
        vec![Effect::Decide {
            key: k.to_owned(),
            session: entry.session.clone(),
            request: entry.request.clone(),
            decision,
            revision: entry.revision.clone(),
            outcome,
        }]
    }

    fn perform(&self, effect: Effect) {
        match effect {
            Effect::AutoAllow(session) => self.host.auto_allow(&session),
            Effect::Enable => self.host.set_enabled(true),
            Effect::Decide {
                key,
                session,
                request,
                decision,
                revision,
                outcome,
            } => {
                let sent = self
                    .host
                    .decide(&session, &request, decision, revision.as_deref());
                let mut state = self.state.lock().unwrap();
                let Some(entry) = state.sent.get_mut(&key) else {
                    return;
                };
                entry.answering = false;
                let outcome = if sent {
                    outcome
                } else {
                    let now = state
                        .sessions
                        .iter()
                        .find(|s| s.id == session)
                        .and_then(|s| {
                            s.permission
                                .iter()
                                .chain(&s.later_asks)
                                .find(|p| p.request_id == request)
                        })
                        .map(revision_of);
                    if now.is_some_and(|r| r != revision) {
                        Outcome::Changed
                    } else {
                        Outcome::Failed
                    }
                };
                self.settle(&mut state, &key, outcome);
            }
            Effect::Reply {
                session,
                text,
                name,
                to,
                pictures,
                ids,
                own,
                hide_code,
            } => self.in_turn(&session.clone(), to, move |host, transport| {
                let Some(images) = kept_pictures(host, transport, &pictures, &text, to) else {
                    return Some(messages::PICTURE_FAILED.to_owned());
                };
                let sent = match host.reply(&session, &text, &images, hide_code) {
                    None if images.is_empty() => messages::sent_to(&name),
                    None => messages::sent_with_pictures(&name, images.len()),
                    Some(why) => return Some(messages::reply_failed(why, &name)),
                };
                // In the session's own thread a 👍 says it went; the words if Telegram won't.
                let reacted = own
                    && transport.is_some_and(|transport| {
                        ids.iter().all(|id| {
                            transport
                                .call(
                                    "setMessageReaction",
                                    &json!({"chat_id": to.chat, "message_id": id,
                                            "reaction": [{"type": "emoji", "emoji": "👍"}]}),
                                    STEP,
                                )
                                .is_ok()
                        })
                    });
                (!reacted).then_some(sent)
            }),
            // In the session's turn, as its replies: a message sent right after
            // /stop goes in after the stop has cleared what it put back.
            Effect::Stop { session, name, to } => {
                self.in_turn(&session.clone(), to, move |host, _| {
                    Some(match host.stop(&session) {
                        None => messages::stopped(&name),
                        Some(why) => messages::stop_refused(why, &name),
                    })
                })
            }
            Effect::Start {
                folder,
                agent,
                prompt,
                pictures,
                pick,
                asked,
                to,
            } => {
                let me = self.me.clone();
                // The link it was asked from: an Unlink meanwhile keeps nothing.
                let (link, round) = {
                    let state = self.state.lock().unwrap();
                    (state.link.clone(), state.asked)
                };
                self.aside(to, move |host, transport| {
                    let Some(images) = kept_pictures(host, transport, &pictures, &prompt, to)
                    else {
                        // Nothing started: another try at the picture is the prompt.
                        if let Some(bridge) = me.upgrade() {
                            bridge.await_prompt_again(&link, round, |state, now| {
                                let (mut starting, steps) = *asked;
                                starting.since = now;
                                state.starting = Some(starting);
                                state.new_steps.model = steps.model;
                                state.new_steps.effort = steps.effort;
                            });
                        }
                        return Some(messages::PICTURE_FAILED.to_owned());
                    };
                    let model = pick
                        .as_ref()
                        .map(|(key, _)| key.as_str())
                        .filter(|k| !k.is_empty());
                    let effort = pick
                        .as_ref()
                        .and_then(|(_, effort)| effort.as_deref())
                        .filter(|e| !e.is_empty());
                    let problem = host.start(&folder, agent, &prompt, &images, model, effort);
                    Some(match problem {
                        None => {
                            // What was picked on the phone is offered first next time.
                            if let (Some((key, effort)), Some(bridge)) = (&pick, me.upgrade()) {
                                let mut state = bridge.state.lock().unwrap();
                                if link.is_some() && state.link == link {
                                    state.picks.remember(
                                        agent,
                                        &folder.path,
                                        key,
                                        effort.as_deref(),
                                    );
                                    bridge.host.save(&stored(&state));
                                }
                            }
                            messages::new_started(messages::agent_name(agent), &folder.name)
                        }
                        Some(problem) => messages::new_failed(&messages::start_problem(&problem)),
                    })
                });
            }
            Effect::Models { agent, step, to } => {
                let Some(folder) = self
                    .state
                    .lock()
                    .unwrap()
                    .starting
                    .as_ref()
                    .map(|s| s.folder.clone())
                else {
                    return;
                };
                let config_home = (agent == Provider::Claude)
                    .then_some(folder.config_home.as_deref())
                    .flatten();
                let models = self.host.models(agent, config_home);
                let mut state = self.state.lock().unwrap();
                // Another agent, or another /new, came meanwhile.
                if state.new_steps.step != step
                    || state.starting.as_ref().and_then(|s| s.agent) != Some(agent)
                {
                    return;
                }
                // One model, or none, is no choice: the prompt comes next.
                if models.len() < 2 {
                    return self.ask_prompt(&mut state, to);
                }
                if let Some(starting) = state.starting.as_mut() {
                    starting.picked = true;
                }
                let last = state.picks.model(agent, &folder.path).map(str::to_owned);
                let picks = messages::model_picks(&models, last.as_deref(), true);
                let step = state.new_steps.offer(models);
                let buttons = picks
                    .into_iter()
                    .map(|(index, title)| Button {
                        title,
                        action: Action::NewModel(step, index),
                    })
                    .collect();
                let text = messages::which_model(messages::agent_name(agent));
                self.ask(&mut state, to, &text, buttons, "new");
            }
            Effect::SessionModels { session, to } => {
                let name = display_name(&session);
                let asked = {
                    let mut state = self.state.lock().unwrap();
                    // A /model shown before stops answering.
                    state.choosing = None;
                    state.model_steps.reset();
                    state.model_steps.step
                };
                let Some(change) = self.host.model_change(&session.id) else {
                    return self.say(to, &messages::model_cant(&name));
                };
                // Claude Code takes a model between turns: a session at work says so at once.
                if let Some(why) = self.host.model_refusal(&session.id) {
                    return self.say(to, &messages::model_refused(why, &name));
                }
                let config_home = (change == ModelChange::Claude)
                    .then_some(session.account.as_deref())
                    .flatten();
                let models = self.host.models(session.provider, config_home);
                // Codex's thread settings keep a model and a level, never "the default".
                let with_default = change == ModelChange::Claude;
                let named = session
                    .model
                    .as_deref()
                    .map(|m| crate::sessions::background::claude_name(m, None));
                let current =
                    messages::current_model(&models, session.model.as_deref(), named.as_deref());
                let picks = messages::model_picks(&models, current.as_deref(), with_default);
                if picks.is_empty() {
                    return self.say(to, messages::MODELS_NONE);
                }
                let mut state = self.state.lock().unwrap();
                if state.model_steps.step != asked {
                    return;
                }
                state.choosing = Some(Choosing {
                    session: session.id.clone(),
                    change,
                });
                let step = state.model_steps.offer(models);
                let buttons = picks
                    .into_iter()
                    .map(|(index, title)| Button {
                        title,
                        action: Action::Model(step, index),
                    })
                    .collect();
                let text = messages::which_model(&name);
                self.ask(&mut state, to, &text, buttons, &session_key(&session.id));
            }
            Effect::ChangeModel {
                session,
                name,
                model,
                effort,
                to,
            } => self.aside(to, move |host, _| {
                let expected = messages::model_name(&model);
                Some(
                    match host.change_model(
                        &session,
                        model.id.as_deref(),
                        effort.as_deref(),
                        expected.as_deref(),
                    ) {
                        ModelSwitch::Switched => messages::model_set(
                            &name,
                            &messages::pick_summary(&model, effort.as_deref()),
                        ),
                        ModelSwitch::ModelOnly => {
                            messages::model_only(&name, &messages::model_title(&model))
                        }
                        ModelSwitch::Unchanged => messages::model_unchanged(&name),
                        ModelSwitch::Refused(why) => messages::model_refused(why, &name),
                    },
                )
            }),
            Effect::Diff { cwd, name, to } => {
                let me = self.me.clone();
                self.aside(to, move |_, transport| {
                    // git can take a while on a big checkout: not on the thread that reads updates.
                    let changes = match super::diff::collect(&cwd) {
                        Ok(changes) => changes,
                        Err(problem) => return Some(super::diff::said(problem, &name)),
                    };
                    me.upgrade()?.send_diff(transport?, to, &changes)
                })
            }
            Effect::Finish {
                session,
                name,
                take,
                to,
            } => self.finish_do(session, name, take, to),
            Effect::Screen { to } => {
                let host = self.host.clone();
                let Some(transport) = self.state.lock().unwrap().transport.clone() else {
                    return;
                };
                // A capture and an upload take a while: not on the thread that reads updates.
                thread::spawn(move || match host.screenshot() {
                    Ok(png) => {
                        let caption = messages::screen_caption(&host.computer(), host.minute());
                        send_screen(transport.as_ref(), to, png, &caption);
                    }
                    Err(failure) => {
                        let said = match failure {
                            ShotFailure::NoTool => messages::SCREEN_NO_TOOL,
                            ShotFailure::Failed => messages::SCREEN_FAILED,
                        };
                        let _ = transport.call("sendMessage", &to.body(said, json!([])), STEP);
                    }
                });
            }
            Effect::Voice {
                file,
                reply_to,
                to,
                ids,
                mark,
            } => {
                let host = self.host.clone();
                let me = self.me.clone();
                let Some(transport) = self.state.lock().unwrap().transport.clone() else {
                    return;
                };
                // Should fetching hang past the recognizer's own limit, what
                // waits behind it goes anyway.
                let watch = self.me.clone();
                thread::spawn(move || {
                    thread::sleep(HEARING_LIMIT);
                    if let Some(bridge) = watch.upgrade() {
                        bridge.heard(mark, Err(messages::VOICE_FAILED), None, to, Vec::new());
                    }
                });
                // Fetching and hearing it take a while: not on the thread that reads updates.
                thread::spawn(move || {
                    let heard = fetch(transport.as_ref(), &file)
                        .ok_or(messages::VOICE_UNREADABLE)
                        .and_then(|bytes| {
                            voice::decode(&bytes).map_err(|why| match why {
                                voice::Unreadable::TooLong => messages::VOICE_TOO_LONG,
                                _ => messages::VOICE_UNREADABLE,
                            })
                        })
                        .and_then(|sound| {
                            if !voice::heard_speech(&sound) {
                                return Err(messages::VOICE_EMPTY);
                            }
                            host.transcribe(&sound).map_err(|why| match why {
                                VoiceFailure::NoModel => messages::VOICE_NO_MODEL,
                                VoiceFailure::Failed => messages::VOICE_FAILED,
                            })
                        });
                    if let Some(bridge) = me.upgrade() {
                        bridge.heard(mark, heard, reply_to, to, ids);
                    }
                });
            }
            Effect::SessionModes { session, to } => {
                let name = display_name(&session);
                let step = {
                    let mut state = self.state.lock().unwrap();
                    state.mode_step += 1;
                    state.mode_session = None;
                    state.mode_step
                };
                let Some(change) = self.host.mode_change(&session.id) else {
                    return self.say(to, &control::mode_cant(&name));
                };
                // Claude Code takes a mode between turns: a session at work says so at once.
                if let Some(why) = self.host.model_refusal(&session.id) {
                    return self.say(to, &control::mode_refused(why, &name));
                }
                let modes = match change {
                    ModeChange::Claude { cycles } => control::offered(Some(cycles), false),
                    ModeChange::Codex => control::offered(None, true),
                };
                if modes.is_empty() {
                    return self.say(to, &control::mode_cant(&name));
                }
                let mut state = self.state.lock().unwrap();
                if state.mode_step != step {
                    return;
                }
                state.mode_session = Some(session.id.clone());
                let codex = matches!(change, ModeChange::Codex);
                let buttons = modes
                    .into_iter()
                    .map(|mode| Button {
                        title: mode.title_for(codex).into(),
                        action: Action::Mode(step, mode),
                    })
                    .collect();
                self.ask(
                    &mut state,
                    to,
                    &control::which_mode(&name),
                    buttons,
                    &session_key(&session.id),
                );
            }
            Effect::ChangeMode {
                session,
                name,
                mode,
                codex,
                to,
            } => self.aside(to, move |host, _| {
                Some(match host.change_mode(&session, mode) {
                    ModeSwitch::Switched => control::mode_set(&name, mode, codex),
                    ModeSwitch::Already => control::mode_already(&name, mode),
                    ModeSwitch::Unchanged => control::mode_unchanged(&name),
                    ModeSwitch::Refused(why) => control::mode_refused(why, &name),
                    ModeSwitch::Stopped(at) => control::mode_stopped(&name, at, mode),
                    ModeSwitch::Lost => control::mode_lost(&name),
                })
            }),
            Effect::Compact { session, name, to } => {
                if self.host.model_change(&session).is_none() {
                    return self.say(to, &control::compact_cant(&name));
                }
                self.aside(to, move |host, _| {
                    Some(match host.compact(&session) {
                        None => control::compacting(&name),
                        Some(why) => control::compact_refused(why, &name),
                    })
                });
            }
            Effect::Usage { to } => self.aside(to, move |host, _| {
                let (entries, used) = host.usage();
                Some(control::usage_message(
                    &entries,
                    host.now(),
                    used,
                    host.utc_offset(),
                    host.reads_limits(),
                ))
            }),
            Effect::Recent { to } => {
                // Recent reads every transcript: not on the thread that reads updates.
                let host = self.host.clone();
                let me = self.me.clone();
                thread::spawn(move || {
                    let mut rows = host.recent();
                    rows.truncate(control::RESUME_LIMIT);
                    if let Some(bridge) = me.upgrade() {
                        bridge.offer_recent(rows, to);
                    }
                });
            }
            Effect::Resume {
                row,
                background,
                prompt,
                pictures,
                asked,
                to,
            } => {
                let me = self.me.clone();
                let (link, round) = {
                    let state = self.state.lock().unwrap();
                    (state.link.clone(), state.asked)
                };
                self.aside(to, move |host, transport| {
                    let words = prompt.as_deref().unwrap_or("");
                    let Some(images) = kept_pictures(host, transport, &pictures, words, to) else {
                        if let (Some(bridge), Some(mut asked)) = (me.upgrade(), asked) {
                            bridge.await_prompt_again(&link, round, |state, now| {
                                asked.since = now;
                                state.resuming = Some(*asked);
                            });
                        }
                        return Some(messages::PICTURE_FAILED.to_owned());
                    };
                    Some(
                        match host.resume(&row.key, background, prompt.as_deref(), &images) {
                            None => control::resumed(&row.name, background),
                            Some(problem) => {
                                control::resume_failed(&control::resume_problem(&problem))
                            }
                        },
                    )
                })
            }
            Effect::Folders { to } => {
                let mut folders = self.host.recent_folders();
                folders.sort_by(|a, b| {
                    b.used
                        .unwrap_or(f64::NEG_INFINITY)
                        .total_cmp(&a.used.unwrap_or(f64::NEG_INFINITY))
                });
                folders.truncate(8);
                let mut state = self.state.lock().unwrap();
                state.starting = None;
                state.resuming = None;
                state.start_folders = folders;
                if state.start_folders.is_empty() {
                    self.say(to, messages::NEW_NO_FOLDERS);
                    return;
                }
                let rows: Vec<Vec<Button>> = state
                    .start_folders
                    .iter()
                    .enumerate()
                    .map(|(index, folder)| {
                        vec![Button {
                            title: folder.name.clone(),
                            action: Action::NewIn(index),
                        }]
                    })
                    .collect();
                let (keyboard, _) = self.numbered(&mut state, &rows, "new");
                self.enqueue(Job::Call {
                    method: "sendMessage",
                    body: to.body(messages::NEW_WHERE, json!(keyboard)),
                });
            }
            Effect::Agents { folder, to } => {
                let Some(folder) = self
                    .state
                    .lock()
                    .unwrap()
                    .start_folders
                    .get(folder)
                    .cloned()
                else {
                    return;
                };
                let agents = self.host.startable();
                let mut state = self.state.lock().unwrap();
                if agents.is_empty() {
                    self.say(to, messages::NEW_NO_AGENTS);
                    return;
                }
                let rows: Vec<Vec<Button>> = agents
                    .chunks(2)
                    .map(|pair| {
                        pair.iter()
                            .map(|agent| Button {
                                title: messages::agent_name(*agent).to_owned(),
                                action: Action::NewWith(*agent),
                            })
                            .collect()
                    })
                    .collect();
                let (keyboard, _) = self.numbered(&mut state, &rows, "new");
                let text = messages::new_which(&folder.name);
                // An earlier /resume's prompt isn't waited for any more.
                state.resuming = None;
                state.starting = Some(Starting {
                    folder,
                    agent: None,
                    prompt: None,
                    since: self.host.now(),
                    thread: to.thread,
                    picked: false,
                });
                // An earlier /new's buttons stop answering.
                state.new_steps.reset();
                self.enqueue(Job::Call {
                    method: "sendMessage",
                    body: to.body(&text, json!(keyboard)),
                });
            }
        }
    }

    /// Runs what may take a while off the thread that reads updates, then
    /// says on the phone how it went (unless a reaction said it).
    /// As `aside`, but after the work already on its way to `session`:
    /// what is written to a session reaches it in the order it was written,
    /// and a slow session holds up no other.
    fn in_turn(
        &self,
        session: &str,
        to: To,
        work: impl FnOnce(&dyn Host, Option<&dyn Transport>) -> Option<String> + Send + 'static,
    ) {
        let host = self.host.clone();
        let me = self.state.lock().unwrap().transport.clone();
        let job: Lane = Box::new(move || {
            let words = work(host.as_ref(), me.as_deref());
            if let (Some(transport), Some(words)) = (me, words) {
                let _ = transport.call("sendMessage", &to.body(&words, json!([])), STEP);
            }
        });
        // A lane in the map has a thread working through it; a new one gets one.
        let first = {
            let mut lanes = self.lanes.lock().unwrap();
            match lanes.get_mut(session) {
                Some(waiting) => {
                    waiting.push_back(job);
                    false
                }
                None => {
                    lanes.insert(session.to_owned(), VecDeque::from([job]));
                    true
                }
            }
        };
        if !first {
            return;
        }
        let bridge = self.me.clone();
        let session = session.to_owned();
        thread::spawn(move || {
            loop {
                let Some(me) = bridge.upgrade() else {
                    return;
                };
                let next = {
                    let mut lanes = me.lanes.lock().unwrap();
                    let next = lanes.get_mut(&session).and_then(VecDeque::pop_front);
                    if next.is_none() {
                        // Emptied under the lock: the next reply starts a new thread.
                        lanes.remove(&session);
                    }
                    next
                };
                drop(me);
                match next {
                    Some(job) => job(),
                    None => return,
                }
            }
        });
    }

    fn aside(
        &self,
        to: To,
        work: impl FnOnce(&dyn Host, Option<&dyn Transport>) -> Option<String> + Send + 'static,
    ) {
        let host = self.host.clone();
        let me = self.state.lock().unwrap().transport.clone();
        thread::spawn(move || {
            let words = work(host.as_ref(), me.as_deref());
            if let (Some(transport), Some(words)) = (me, words) {
                let _ = transport.call("sendMessage", &to.body(&words, json!([])), STEP);
            }
        });
    }

    // MARK: Sending

    fn look_loop(self: Arc<Self>) {
        loop {
            let wait = {
                let state = self.state.lock().unwrap();
                state
                    .resync_at
                    .map(|at| (at - self.host.now()).clamp(0.05, 15.0))
                    .unwrap_or(15.0)
            };
            {
                let pending = self.look.lock().unwrap();
                let (mut pending, _) = self
                    .look_wake
                    .wait_timeout_while(pending, Duration::from_secs_f64(wait), |p| !*p)
                    .unwrap();
                *pending = false;
            }
            self.sync();
        }
    }

    fn wake_look(&self) {
        *self.look.lock().unwrap() = true;
        self.look_wake.notify_all();
    }

    /// Looks at what waits and sends, updates or settles messages.
    pub fn sync(&self) {
        let focus = {
            let mut state = self.state.lock().unwrap();
            state.resync_at = None;
            if !state.running || !state.active() || !state.snapshot {
                return;
            }
            state.settings.hours.focus
        };
        // Read with no lock held: the system may take a while to say.
        let moment = messages::Moment {
            locked: self.host.locked(),
            idle: self.host.idle(),
            minute: self.host.minute(),
            weekday: self.host.weekday(),
            focus_on: if focus { self.host.focus_on() } else { None },
        };
        let mut state = self.state.lock().unwrap();
        if !state.running || !state.active() || !state.snapshot {
            return;
        }
        let sessions = state.sessions.clone();
        self.rename_threads(&mut state, &sessions);
        let mut live: HashMap<String, (&Session, &Permission)> = HashMap::new();
        for session in sessions
            .iter()
            .filter(|s| s.id != crate::sessions::sample::ID)
        {
            for ask in session.permission.iter().chain(&session.later_asks) {
                live.insert(key(&session.id, &ask.request_id), (session, ask));
            }
        }
        let keys: Vec<String> = state.sent.keys().cloned().collect();
        for k in keys {
            let entry = &state.sent[&k];
            if entry.answering {
                continue;
            }
            match live.get(&k) {
                Some((_, ask)) => {
                    if !entry.settled && revision(ask) != entry.revision {
                        // The same request now says something else: the old
                        // message stops, and a new one goes out below.
                        self.settle(&mut state, &k, Outcome::Changed);
                        state.sent.remove(&k);
                    }
                }
                None => {
                    if !entry.settled {
                        // The session's answers from the phone say whether it was one.
                        let outcome = Outcome::ended(
                            &entry.request,
                            sessions.iter().find(|s| s.id == entry.session),
                        );
                        self.settle(&mut state, &k, outcome);
                    }
                    state.sent.remove(&k);
                }
            }
        }
        let away = messages::sends(&state.settings, moment.locked, moment.idle);
        let now = self.host.now();
        // A clock set back: listening began no later than now, or nothing
        // that comes from here on would be news.
        state.ready_at = state.ready_at.min(now);
        // Settled requests' edits that failed go again once due.
        let (due, later): (Vec<_>, Vec<_>) = std::mem::take(&mut state.settle_retries)
            .into_iter()
            .partition(|(_, _, at)| *at <= now);
        state.settle_retries = later;
        for (body, tries, _) in due {
            self.enqueue(Job::Settle { body, tries });
        }
        if let Some(next) = state
            .settle_retries
            .iter()
            .map(|(_, _, at)| *at)
            .min_by(f64::total_cmp)
        {
            resync_by(&mut state, next);
        }
        if away {
            let mut fresh = false;
            let mut waiting: Vec<(&String, &(&Session, &Permission))> = live.iter().collect();
            waiting.sort_by(|a, b| a.1.1.since.total_cmp(&b.1.1.since));
            for (k, (session, ask)) in waiting {
                if state.sent.contains_key(k) {
                    continue;
                }
                let event = messages::Event::of_ask(ask);
                if !state.settings.events.contains(&event) {
                    continue;
                }
                let delivery = moment.delivery(session, event, &state.settings.hours);
                if delivery == messages::Delivery::Skip {
                    continue;
                }
                // A moment first, for what the island answers by itself.
                if now - ask.since < 1.5 {
                    fresh = true;
                    continue;
                }
                self.send_ask(
                    &mut state,
                    k,
                    session,
                    ask,
                    delivery == messages::Delivery::Silent,
                );
            }
            if fresh {
                state.resync_at = Some(now + 1.6);
            }
        }
        // Ends seen when the bridge starts, or while the person was here,
        // are never sent later.
        let mut current = HashSet::new();
        for session in sessions
            .iter()
            .filter(|s| s.id != crate::sessions::sample::ID)
        {
            let Some((end, at)) = messages::terminal(session) else {
                continue;
            };
            let id = end_key(session, at);
            let event = messages::Event::of_turn(end, session);
            // Nor any that ended before listening began, listed only now.
            if state.ends_ready && away && !state.ends.contains(&id) && at >= state.ready_at {
                let last = final_words(session);
                // The Stop hook told the last words before the transcript has
                // them: a moment for it to catch up, so the words written on
                // the way come first. Tried again until it has, 2 s at most.
                if mirrors(&state, session)
                    && session.turn_text().is_some()
                    && last.as_ref().is_some_and(|l| l.1.is_none())
                {
                    let since = *state.end_waits.entry(id.clone()).or_insert(now);
                    if now - since < TRANSCRIPT_WAIT {
                        resync_by(&mut state, now + 0.5);
                        continue;
                    }
                }
                state.end_waits.remove(&id);
                // What it wrote on the way and didn't go yet is written now
                // (it stopped working): it goes before the end.
                // So do the steps around those words, all of them now, as
                // they ended.
                if mirrors(&state, session)
                    && let Some(spoken) = state.spoken.get(&session.id)
                {
                    let pending: Vec<(String, i64, f64)> = session
                        .chat
                        .iter()
                        .filter(|m| {
                            m.role == ChatRole::Assistant
                                && m.id > spoken.last
                                && !m.ends_turn
                                && m.at >= state.ready_at
                                && spoken.closed_at.is_none_or(|closed| m.at > closed)
                                && last
                                    .as_ref()
                                    .is_none_or(|l| l.0 != m.text && l.1 != Some(m.id))
                        })
                        .map(|m| (m.text.clone(), m.id, m.at))
                        .collect();
                    self.tell(&mut state, session, pending, now);
                }
                // Those words went already on their own (they stayed the same
                // while it still worked).
                let went = last.as_ref().and_then(|l| l.1).is_some_and(|entry| {
                    state
                        .spoken
                        .get(&session.id)
                        .is_some_and(|s| s.sent_entry == Some(entry))
                });
                // The words the turn ended on are the end's to carry: the
                // replies that go on their own stop short of them.
                if let Some(spoken) = state.spoken.get_mut(&session.id) {
                    let newest = session.chat.last().map_or(0, |m| m.id);
                    let carried = last.as_ref().and_then(|l| l.1).unwrap_or(0);
                    spoken.last = spoken.last.max(newest).max(carried);
                    spoken.closed_at = Some(now);
                    spoken.watching = None;
                }
                let delivery = moment.delivery(session, event, &state.settings.hours);
                if !state.settings.events.contains(&event) || delivery == messages::Delivery::Skip {
                    // Ends not wanted: in the session's thread its last words
                    // still come, quietly, and the turn's pictures after them.
                    if mirrors(&state, session) {
                        let pictures = turn_pictures(session, &home(), false);
                        match last {
                            Some((text, entry)) if !went => {
                                self.speak(&mut state, session, &text, entry, pictures);
                            }
                            _ if !pictures.is_empty() => self.enqueue(Job::Pictures {
                                session: session.id.clone(),
                                pictures,
                                silent: true,
                                turn: session.turn_started,
                                own: true,
                            }),
                            _ => {}
                        }
                    }
                } else {
                    let hide = state.settings.hide_code;
                    let message = messages::ended(end, session, &display_name(session), hide);
                    let chat = messages::chat_ended(end, last.as_ref().map(|l| l.0.as_str()), hide);
                    // The turn's card gives way to the message about its end.
                    if state
                        .cards
                        .get(&session.id)
                        .is_some_and(|c| c.turn == turn_of(session))
                    {
                        self.retire(&mut state, &session.id);
                    }
                    let silent = delivery == messages::Delivery::Silent;
                    let carries = last.and_then(|l| l.1);
                    self.post(&state, message, chat, &session.id, silent, carries);
                    // Don't send code keeps the pictures home, and every file but a PDF.
                    self.post_pictures(session, silent, hide);
                    if end == messages::End::Finished && session.remote.is_none() {
                        self.enqueue(Job::Finish {
                            session: session.id.clone(),
                        });
                    }
                }
            }
            current.insert(id);
        }
        // Continued after the limit (#511): once per reply, like an end.
        for session in sessions
            .iter()
            .filter(|s| s.id != crate::sessions::sample::ID)
        {
            let Some((id, late)) = messages::continued_of(session) else {
                continue;
            };
            let event = messages::Event::Continued;
            if state.ends_ready
                && away
                && !state.ends.contains(&id)
                && state.settings.events.contains(&event)
            {
                let delivery = moment.delivery(session, event, &state.settings.hours);
                if delivery != messages::Delivery::Skip {
                    let message = messages::continued(session, &display_name(session), late);
                    let chat = messages::continued_summary(late).to_owned();
                    let silent = delivery == messages::Delivery::Silent;
                    self.post(&state, message, chat, &session.id, silent, None);
                }
            }
            current.insert(id);
        }
        state.ends.extend(current.iter().cloned());
        if state.ends.len() > 2048 {
            state.ends = current;
        }
        let held = &mut *state;
        held.end_waits.retain(|id, _| !held.ends.contains(id));
        state.ends_ready = true;
        self.finish_sync(&mut state, now);
        self.sync_cards(&mut state, &sessions, away, now);
        self.mirror(&mut state, &sessions, away, now);
        self.sync_typing(&mut state, &sessions, away, now);
    }

    // MARK: A session's thread as a chat

    /// Sends what each session wrote while the person is away, each reply as
    /// a message of its own in the session's thread, once it stopped
    /// growing. The reply a turn ends on is left to the end's message.
    fn mirror(&self, state: &mut State, sessions: &[Session], away: bool, now: f64) {
        let mut check: Option<f64> = None;
        for session in sessions {
            let newest = session.chat.last().map_or(0, |m| m.id);
            if away && mirrors(state, session) && !state.spoken.contains_key(&session.id) {
                // First seen while away: what it wrote before listening began never comes.
                let before = session
                    .chat
                    .iter()
                    .rev()
                    .find(|m| m.at < state.ready_at)
                    .map_or(0, |m| m.id);
                state.spoken.insert(
                    session.id.clone(),
                    Spoken {
                        last: before,
                        ..Default::default()
                    },
                );
            }
            let ready = away && mirrors(state, session) && state.spoken.contains_key(&session.id);
            if !ready {
                // Not now, or first seen: what's there already never comes
                // later, nor do the steps it ran meanwhile.
                let spoken = state.spoken.entry(session.id.clone()).or_default();
                spoken.last = newest;
                spoken.watching = None;
                state
                    .steps
                    .entry(session.id.clone())
                    .or_default()
                    .skip(&session.timeline);
                self.flush_steps(state, &session.id, now);
                continue;
            }
            let going = session.phase.is_active() || session.phase.is_waiting();
            let mut said = Vec::new();
            let ready_at = state.ready_at;
            let spoken = state.spoken.get_mut(&session.id).unwrap();
            // A chat that started over (its numbers did): from its newest.
            if newest < spoken.last {
                spoken.last = newest;
            }
            for (index, entry) in session.chat.iter().enumerate() {
                if entry.role != ChatRole::Assistant || entry.id <= spoken.last {
                    continue;
                }
                // A turn's last words are its end's to carry, and so is what
                // came before an end already sent; what came before listening
                // began (a transcript read late) never goes.
                if entry.ends_turn
                    || entry.at < ready_at
                    || spoken.closed_at.is_some_and(|closed| entry.at <= closed)
                {
                    spoken.last = entry.id;
                    continue;
                }
                let later = index + 1 < session.chat.len();
                // The turn just ended: its end comes with these words. One
                // stopped by the person (Esc, /stop) has no end to carry them.
                if !later && !going && messages::terminal(session).is_some() {
                    break;
                }
                // Written: another follows it, a tool started after it, or
                // the session stopped to wait on the person; else once it
                // stayed the same a while.
                let mut settled = later
                    || !session.phase.is_working()
                    || session.timeline.iter().any(|tool| tool.started > entry.at);
                if !settled {
                    match &spoken.watching {
                        Some((id, text, since)) if *id == entry.id && *text == entry.text => {
                            let waited = now - since;
                            settled = waited >= SETTLED_AFTER;
                            if !settled {
                                check = Some(check.map_or(SETTLED_AFTER - waited, |c| {
                                    c.min(SETTLED_AFTER - waited)
                                }));
                            }
                        }
                        _ => {
                            spoken.watching = Some((entry.id, entry.text.clone(), now));
                            check = Some(check.map_or(SETTLED_AFTER, |c| c.min(SETTLED_AFTER)));
                        }
                    }
                }
                if !settled {
                    break;
                }
                spoken.last = entry.id;
                spoken.watching = None;
                said.push((entry.text.clone(), entry.id, entry.at));
            }
            self.tell(state, session, said, now);
        }
        for session in sessions {
            if let Some(spoken) = state.spoken.get_mut(&session.id) {
                spoken.seen = now;
            }
        }
        while state.spoken.len() > SPOKEN_KEPT {
            let Some(oldest) = state
                .spoken
                .iter()
                .min_by(|a, b| a.1.seen.total_cmp(&b.1.seen))
                .map(|(id, _)| id.clone())
            else {
                break;
            };
            state.spoken.remove(&oldest);
        }
        // A session's pictures and steps go with its place.
        if state.pictured.len() > state.spoken.len() {
            state.pictured.retain(|id, _| state.spoken.contains_key(id));
        }
        if state.steps.len() > state.spoken.len() {
            let held = &mut *state;
            held.steps.retain(|id, _| held.spoken.contains_key(id));
        }
        if let Some(check) = check {
            resync_by(state, now + check.max(0.3) + 0.1);
        }
    }

    /// What a session wrote on the way (`said`: each reply, its entry and
    /// when it was written) and the steps it ran around it, into its thread
    /// in the order they happened: the steps before each reply, the reply,
    /// then the steps since. Once its turn ended they stay as they are.
    fn tell(&self, state: &mut State, session: &Session, said: Vec<(String, i64, f64)>, now: f64) {
        // Nothing from before listening began, an end that went, or this turn.
        let since = [
            Some(state.ready_at),
            state.spoken.get(&session.id).and_then(|s| s.closed_at),
            session.turn_started,
        ]
        .into_iter()
        .flatten()
        .fold(f64::NEG_INFINITY, f64::max);
        state
            .steps
            .entry(session.id.clone())
            .or_default()
            .turn(session.turn_started);
        for (text, entry, at) in said {
            // The steps before the words, closed so they go now, above
            // them; those after them wait to go below them.
            if let Some(steps) = state.steps.get_mut(&session.id) {
                steps.list(&session.timeline, since, Some(at));
                steps.close(at);
            }
            self.flush_steps_of(state, &session.id, now, false);
            let pictures = reply_pictures(session, &text);
            self.speak(state, session, &text, Some(entry), pictures);
        }
        // An end that waits for words the transcript owes sends the last
        // steps itself, once those words are there to go above them.
        let end_waits = messages::terminal(session)
            .is_some_and(|(_, ended)| state.end_waits.contains_key(&end_key(session, ended)));
        if let Some(steps) = state.steps.get_mut(&session.id) {
            steps.list(&session.timeline, since, None);
            if !(session.phase.is_active() || session.phase.is_waiting()) && !end_waits {
                steps.finish();
            }
        }
        self.flush_steps(state, &session.id, now);
    }

    /// Sends, edits and deletes what a session's steps owe its thread, and
    /// looks again when an edit waits.
    fn flush_steps(&self, state: &mut State, session: &str, now: f64) {
        self.flush_steps_of(state, session, now, true);
    }

    /// As `flush_steps`, or (`open_too` false) only what goes above words
    /// about to go: the open message takes the steps after them.
    fn flush_steps_of(&self, state: &mut State, session: &str, now: f64, open_too: bool) {
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        let Some(steps) = state.steps.get_mut(session) else {
            return;
        };
        let (actions, due) = if open_too {
            steps.flush(now)
        } else {
            steps.flush_above(now)
        };
        for action in actions {
            match action {
                StepsAction::Send { serial, text } => self.enqueue(Job::Steps {
                    session: session.to_owned(),
                    serial,
                    text,
                }),
                StepsAction::Edit { message, text } => {
                    let mut body = message_body(chat, &text, json!([]));
                    body["message_id"] = json!(message);
                    self.enqueue(Job::Call {
                        method: "editMessageText",
                        body,
                    });
                }
                StepsAction::Delete { message } => self.enqueue(Job::Call {
                    method: "deleteMessage",
                    body: json!({"chat_id": chat, "message_id": message}),
                }),
            }
        }
        if let Some(due) = due {
            resync_by(state, due);
        }
    }

    /// "typing…" in the threads of sessions at work while the person is
    /// away, said again before Telegram lets it lapse; a session at work
    /// with no thread yet gets its thread and figure now.
    fn sync_typing(&self, state: &mut State, sessions: &[Session], away: bool, now: f64) {
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        let mut working = Vec::new();
        for session in sessions {
            if !(away && types(state, session) && session.phase.is_working()) {
                continue;
            }
            match state.topics.get(&session.id).and_then(|t| t.thread) {
                Some(thread) => working.push((session.id.clone(), thread)),
                None if !state.placing.contains(&session.id) => {
                    state.placing.insert(session.id.clone());
                    self.enqueue(Job::Place {
                        session: session.id.clone(),
                    });
                }
                None => {}
            }
        }
        let placing: HashSet<String> = state
            .placing
            .iter()
            .filter(|id| {
                state.topics.get(*id).and_then(|t| t.thread).is_none()
                    && sessions.iter().any(|s| &s.id == *id)
            })
            .cloned()
            .collect();
        state.placing = placing;
        state
            .typing
            .retain(|id, _| working.iter().any(|(w, _)| w == id));
        for (session, thread) in &working {
            if state
                .typing
                .get(session)
                .is_some_and(|at| now - at < TYPING_EVERY)
            {
                continue;
            }
            state.typing.insert(session.clone(), now);
            self.enqueue(Job::Call {
                method: "sendChatAction",
                body: json!({"chat_id": chat, "message_thread_id": thread, "action": "typing"}),
            });
        }
        if !working.is_empty() {
            resync_by(state, now + TYPING_EVERY);
        }
    }

    // MARK: Threads and pictures

    /// A session renamed since its thread was made: the thread follows, once
    /// a change (a failure is let go).
    fn rename_threads(&self, state: &mut State, sessions: &[Session]) {
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        // Without threads its thread isn't posted in: renamed once they're back.
        if !state.threads || state.threads_refused {
            return;
        }
        let mut renamed = false;
        for session in sessions {
            let Some(topic) = state.topics.get_mut(&session.id) else {
                continue;
            };
            let Some(thread) = topic.thread else {
                continue;
            };
            let name = thread_name(session);
            if name == topic.name {
                continue;
            }
            topic.rename(name.clone());
            renamed = true;
            self.enqueue(Job::Call {
                method: "editForumTopic",
                body: json!({"chat_id": chat, "message_thread_id": thread, "name": name}),
            });
        }
        if renamed {
            self.keep_topics(state);
        }
    }

    /// What the thread that has or had this name is called now, asked of the
    /// chat itself: the person can rename it there, and a rename of the
    /// bot's can still be waiting. Its last name set here when the chat
    /// doesn't say.
    pub fn thread_now(&self, name: &str) -> NamedThread {
        let wanted = name.trim().to_lowercase();
        let (thread, last, transport) = {
            let state = self.state.lock().unwrap();
            let mut found = state
                .topics
                .values()
                .filter(|topic| topic.went_by(&wanted))
                .filter_map(|topic| Some((topic.thread?, topic.name.clone())));
            let Some((thread, last)) = found.next() else {
                return NamedThread::Unknown;
            };
            if found.next().is_some() {
                return NamedThread::Several;
            }
            (thread, last, state.transport.clone())
        };
        let asked = transport.and_then(|transport| {
            let body = json!({"message_thread_id": thread});
            let answer = transport.call("getThreadName", &body, STEP).ok()?;
            Some(answer["name"].as_str()?.to_owned())
        });
        NamedThread::Now(asked.unwrap_or_else(|| super::discord::dialect::thread_name(&last)))
    }

    /// The pictures the turn pointed at, after the message about its end.
    fn post_pictures(&self, session: &Session, silent: bool, hide_code: bool) {
        let pictures = turn_pictures(session, &home(), hide_code);
        if !pictures.is_empty() {
            self.enqueue(Job::Pictures {
                session: session.id.clone(),
                pictures,
                silent,
                turn: session.turn_started,
                own: false,
            });
        }
    }

    /// Keeps the sessions' places, the most recently used ones past the limit.
    fn keep_topics(&self, state: &mut State) {
        while state.topics.len() > TOPICS_KEPT {
            let Some(oldest) = state
                .topics
                .iter()
                .min_by(|a, b| a.1.used.total_cmp(&b.1.used))
                .map(|(id, _)| id.clone())
            else {
                break;
            };
            state.topics.remove(&oldest);
        }
        self.host.save(&stored(state));
    }

    /// Sends something about a session where it belongs: into its thread
    /// (made first, its figure first in it) or the chat. A thread the person
    /// deleted is let go, and it goes once more, in a new one.
    fn about(
        &self,
        transport: &dyn Transport,
        session: &str,
        send: impl Fn(Option<i64>) -> Result<Value, Failure>,
    ) -> Result<Value, Failure> {
        let mut again = false;
        loop {
            match self.place(transport, session).and_then(&send) {
                Err(Failure::Refused(reason))
                    if lost_thread(&reason) && self.lose_thread(session) =>
                {
                    if again {
                        // A thread just made is gone at once: Telegram won't
                        // keep threads, so sessions share the chat this run.
                        eprintln!(
                            "openbar: Telegram lost a new thread ({reason}); sessions share the chat"
                        );
                        let mut state = self.state.lock().unwrap();
                        state.threads_refused = true;
                        state.threads_seen = Some(self.host.now());
                        self.refresh(&mut state);
                        return Err(Failure::Refused(reason));
                    }
                    again = true;
                }
                other => return other,
            }
        }
    }

    /// Readies a session's place before something about it goes: its thread,
    /// made the first time while the bot has threads on, then its figure as
    /// the first thing there (or once in the chat, without threads). The
    /// thread to send in, or none for the chat.
    fn place(&self, transport: &dyn Transport, session: &str) -> Result<Option<i64>, Failure> {
        self.check_threads(transport);
        let now = self.host.now();
        let (chat, threads, mut topic, found, figure_due) = {
            let mut state = self.state.lock().unwrap();
            let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
                return Ok(None);
            };
            let threads = state.threads && !state.threads_refused;
            let found = state.sessions.iter().find(|s| s.id == session).cloned();
            let topic = match found {
                Some(_) => state.topics.entry(session.to_owned()).or_default(),
                // Gone: its thread if it had one, and nothing new.
                None => match state.topics.get_mut(session) {
                    Some(topic) => topic,
                    None => return Ok(None),
                },
            };
            topic.used = now;
            let topic = topic.clone();
            // A figure the island didn't draw in time is asked for again, once a minute at most.
            let figure_due = state
                .figure_missed
                .get(session)
                .is_none_or(|at| now - at >= FIGURE_AGAIN);
            (chat, threads, topic, found, figure_due)
        };
        // Without threads an old thread isn't posted in: the chat is.
        let mut thread = topic.thread.filter(|_| threads);
        let Some(found) = found else {
            return Ok(thread);
        };
        if thread.is_none() && threads {
            match self.make_thread(transport, chat, &found)? {
                Made::Thread(made, name) => {
                    // Kept at once: a figure that fails next mustn't leave a thread
                    // Telegram made but Openbar forgot.
                    thread = Some(made);
                    topic.intro = false;
                    self.change_place(session, |kept| {
                        kept.thread = Some(made);
                        kept.intro = false;
                        kept.name = name;
                        // Those were the names of the thread that's gone.
                        kept.former.clear();
                    });
                }
                // No threads for this bot: the chat, its figure first there.
                Made::Refused => {}
                // Not made this time (offline, too many calls): this goes to the
                // chat, and the thread with its figure comes with a later message.
                Made::Later => return Ok(None),
            }
        }
        if !topic.intro && figure_due && self.introduce(transport, chat, thread, &found)? {
            self.change_place(session, |kept| kept.intro = true);
        }
        Ok(thread)
    }

    /// Changes a session's kept place and keeps it, unless Unlink took it meanwhile.
    fn change_place(&self, session: &str, change: impl FnOnce(&mut Topic)) {
        let mut state = self.state.lock().unwrap();
        if let Some(kept) = state.topics.get_mut(session) {
            change(kept);
            self.keep_topics(&mut state);
        }
    }

    /// Makes a session's thread. Telegram won't make threads: sessions share
    /// the chat until `getMe` says they're on again. A blocked bot is said
    /// so by the message's own failure.
    fn make_thread(
        &self,
        transport: &dyn Transport,
        chat: i64,
        session: &Session,
    ) -> Result<Made, Failure> {
        let name = thread_name(session);
        let body = json!({"chat_id": chat, "name": name,
                          "icon_color": messages::topic_color(&session.id)});
        match patient(|| transport.call("createForumTopic", &body, STEP)) {
            Ok(made) => Ok(match int(&made["message_thread_id"]) {
                Some(thread) => Made::Thread(thread, name),
                None => Made::Later,
            }),
            Err(Failure::Refused(reason)) if blocked(&reason) => Err(Failure::Refused(reason)),
            // Something to fix in the bot's setup: the message fails with it.
            Err(Failure::Problem(code)) => Err(Failure::Problem(code)),
            Err(Failure::Refused(reason)) => {
                eprintln!("openbar: Telegram made no thread ({reason}); sessions share the chat");
                let mut state = self.state.lock().unwrap();
                state.threads_refused = true;
                // Asked again a minute from now.
                state.threads_seen = Some(self.host.now());
                self.refresh(&mut state);
                Ok(Made::Refused)
            }
            Err(Failure::Unauthorized) => Err(Failure::Unauthorized),
            Err(_) => Ok(Made::Later),
        }
    }

    /// The session's figure, the first thing in its place, with how to write
    /// to it: whether that is done (shown, or Telegram won't take it). A
    /// failed call or a figure the island didn't draw tries again later.
    fn introduce(
        &self,
        transport: &dyn Transport,
        chat: i64,
        thread: Option<i64>,
        session: &Session,
    ) -> Result<bool, Failure> {
        let Some(png) = self.host.figure(session) else {
            let mut state = self.state.lock().unwrap();
            if state.figure_missed.len() > TOPICS_KEPT {
                state.figure_missed.clear();
            }
            state
                .figure_missed
                .insert(session.id.clone(), self.host.now());
            return Ok(false);
        };
        let caption = messages::figure_caption(session, &display_name(session), thread.is_some());
        let fields = fields(
            chat,
            thread,
            &[
                ("caption", &caption),
                ("parse_mode", "HTML"),
                ("disable_notification", "true"),
            ],
        );
        let photo = [Upload {
            field: "photo".into(),
            name: "figure.png".into(),
            mime: "image/png".into(),
            data: png,
        }];
        let done = match patient(|| transport.upload("sendPhoto", &fields, &photo)) {
            Ok(sent) => {
                if let Some(id) = int(&sent["message_id"]) {
                    remember(&mut self.state.lock().unwrap(), id, session.id.clone());
                }
                true
            }
            // Its thread is gone, or the bot blocked (the figure goes once that's over).
            Err(Failure::Refused(reason)) if lost_thread(&reason) || blocked(&reason) => {
                return Err(Failure::Refused(reason));
            }
            Err(Failure::Problem(code)) => return Err(Failure::Problem(code)),
            // Won't take the picture: the session goes on without it.
            Err(Failure::Refused(_)) => true,
            Err(Failure::Unauthorized) => return Err(Failure::Unauthorized),
            Err(_) => false,
        };
        if done {
            self.state.lock().unwrap().figure_missed.remove(&session.id);
        }
        Ok(done)
    }

    /// The person deleted the session's thread: the next message about it
    /// makes a new one, its figure first. False when it had none to lose.
    fn lose_thread(&self, session: &str) -> bool {
        let mut had = false;
        self.change_place(session, |topic| {
            had = topic.thread.take().is_some();
            if had {
                topic.intro = false;
            }
        });
        had
    }

    /// A turn's pictures: one as a photo, more as an album; one Telegram
    /// won't take as a photo goes as a file.
    fn send_pictures(
        &self,
        transport: &dyn Transport,
        session: &str,
        pictures: &[Picture],
        silent: bool,
        turn: Option<f64>,
        own: bool,
    ) {
        let (chat, sent) = {
            let state = self.state.lock().unwrap();
            let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
                return;
            };
            let sent = state
                .pictured
                .get(session)
                .map(|p| p.sent(turn).to_vec())
                .unwrap_or_default();
            (chat, sent)
        };
        // Those that went already this turn don't come again, and four a turn
        // at most: four pictures, and four files the agent linked (#497).
        let pictures_sent = sent
            .iter()
            .filter(|p| super::files::kind(p).is_none())
            .count();
        let files_sent = sent.len() - pictures_sent;
        let files: Vec<(String, Upload)> = pictures
            .iter()
            .filter(|p| p.file.is_none() && !sent.contains(&p.path))
            .filter_map(|p| readable(p).map(|file| (p.path.clone(), file)))
            .take(messages::IMAGE_LIMIT.saturating_sub(pictures_sent))
            .collect();
        let mut documents: Vec<(String, Upload)> = Vec::new();
        for picture in pictures.iter().filter(|p| p.file.is_some()) {
            if documents.len() >= super::files::MOST.saturating_sub(files_sent) {
                break;
            }
            if let Some((real, upload)) = readable_file(picture)
                && !sent.contains(&real)
                && !documents.iter().any(|(path, _)| *path == real)
            {
                documents.push((real, upload));
            }
        }
        if files.is_empty() && documents.is_empty() {
            return;
        }
        self.state
            .lock()
            .unwrap()
            .pictured
            .entry(session.to_owned())
            .or_default()
            .add(
                files
                    .iter()
                    .chain(documents.iter())
                    .map(|(path, _)| path.clone()),
                turn,
            );
        let quiet = silent.to_string();
        let files: Vec<Upload> = files.into_iter().map(|(_, file)| file).collect();
        if self.send_photos(transport, session, chat, files, &quiet, own) {
            for (_, document) in documents {
                if !self.send_document(transport, session, chat, document, &quiet, own) {
                    return;
                }
            }
        }
    }

    /// The pictures: one as a photo, more as an album; one Telegram won't
    /// take as a photo goes as a file. Whether to go on with what follows.
    fn send_photos(
        &self,
        transport: &dyn Transport,
        session: &str,
        chat: i64,
        files: Vec<Upload>,
        quiet: &str,
        own: bool,
    ) -> bool {
        if files.is_empty() {
            return true;
        }
        // Only into the session's thread, as its words go: none, nowhere.
        let place = |thread: Option<i64>| (own && thread.is_none()).then_some(Value::Null);
        if files.len() > 1 {
            let media: Vec<Value> = (0..files.len())
                .map(|i| json!({"type": "photo", "media": format!("attach://f{i}")}))
                .collect();
            let media = Value::Array(media).to_string();
            let album: Vec<Upload> = files
                .iter()
                .enumerate()
                .map(|(i, file)| Upload {
                    field: format!("f{i}"),
                    ..file.clone()
                })
                .collect();
            let sent = self.about(transport, session, |thread| {
                if let Some(nowhere) = place(thread) {
                    return Ok(nowhere);
                }
                let fields = fields(
                    chat,
                    thread,
                    &[("media", &media), ("disable_notification", quiet)],
                );
                patient(|| transport.upload("sendMediaGroup", &fields, &album))
            });
            match sent {
                Ok(sent) => {
                    let mut state = self.state.lock().unwrap();
                    for id in sent
                        .as_array()
                        .into_iter()
                        .flatten()
                        .filter_map(|m| int(&m["message_id"]))
                    {
                        remember(&mut state, id, session.to_owned());
                    }
                    return true;
                }
                // Telegram won't take one of them as a photo: each goes on its own.
                Err(Failure::Refused(reason)) if !blocked(&reason) => {}
                Err(_) => return false,
            }
        }
        for file in files {
            if !self.send_picture(transport, session, chat, file, quiet, own) {
                return false;
            }
        }
        true
    }

    /// A file the agent linked (#497), as a document: whether to go on with the next.
    fn send_document(
        &self,
        transport: &dyn Transport,
        session: &str,
        chat: i64,
        file: Upload,
        quiet: &str,
        own: bool,
    ) -> bool {
        let upload = [file];
        let sent = self.about(transport, session, |thread| {
            if own && thread.is_none() {
                return Ok(Value::Null);
            }
            let fields = fields(chat, thread, &[("disable_notification", quiet)]);
            patient(|| transport.upload("sendDocument", &fields, &upload))
        });
        match sent {
            Ok(sent) => {
                if let Some(id) = int(&sent["message_id"]) {
                    remember(&mut self.state.lock().unwrap(), id, session.to_owned());
                }
                true
            }
            // The bot blocked: none of the others goes either.
            Err(Failure::Refused(reason)) if blocked(&reason) => false,
            Err(_) => true,
        }
    }

    /// One picture, as a photo or else a file: whether to go on with the next.
    fn send_picture(
        &self,
        transport: &dyn Transport,
        session: &str,
        chat: i64,
        file: Upload,
        quiet: &str,
        own: bool,
    ) -> bool {
        for (method, field) in [("sendPhoto", "photo"), ("sendDocument", "document")] {
            let upload = [Upload {
                field: field.into(),
                ..file.clone()
            }];
            let sent = self.about(transport, session, |thread| {
                if own && thread.is_none() {
                    return Ok(Value::Null);
                }
                let fields = fields(chat, thread, &[("disable_notification", quiet)]);
                patient(|| transport.upload(method, &fields, &upload))
            });
            match sent {
                Ok(sent) => {
                    if let Some(id) = int(&sent["message_id"]) {
                        remember(&mut self.state.lock().unwrap(), id, session.to_owned());
                    }
                    return true;
                }
                // The bot blocked: none of the others goes either.
                Err(Failure::Refused(reason)) if blocked(&reason) => return false,
                Err(Failure::Refused(_)) => continue,
                Err(_) => return true,
            }
        }
        true
    }

    // MARK: Cards

    /// Starts, edits, pauses and closes the sessions' cards.
    fn sync_cards(&self, state: &mut State, sessions: &[Session], away: bool, now: f64) {
        // With threads the session's own words and "typing…" tell what it's doing.
        if !state.settings.feed || (state.threads && !state.threads_refused) {
            for card in state.cards.values_mut() {
                card.done = true;
            }
            return;
        }
        let mut here = HashSet::new();
        for session in sessions
            .iter()
            .filter(|s| s.id != crate::sessions::sample::ID)
        {
            here.insert(session.id.clone());
            let turn = turn_of(session);
            let in_turn = session.phase.is_active() || session.phase.is_waiting();
            if session.quiet.is_some() {
                // Muted or hidden: its card stays as it was.
                if let Some(card) = state.cards.get_mut(&session.id) {
                    card.done = true;
                }
                continue;
            }
            match state.cards.get(&session.id) {
                Some(card) if card.turn == turn => {
                    if card.done {
                        continue;
                    }
                    if !away {
                        if !card.paused {
                            self.update_card(state, session, Footer::Paused(now));
                        }
                    } else if in_turn {
                        self.update_card(state, session, Footer::Live(now));
                    } else {
                        let ended = session.turn_ended_at.unwrap_or(now);
                        self.update_card(state, session, Footer::Ended(ended));
                    }
                }
                _ if away && in_turn => self.start_card(state, session, turn, now),
                _ => {}
            }
        }
        let gone: Vec<String> = state
            .cards
            .keys()
            .filter(|id| !here.contains(*id))
            .cloned()
            .collect();
        for id in gone {
            if state.cards.get(&id).is_some_and(|c| !c.done && !c.retired) {
                self.close_card(state, &id, now);
            }
            state.cards.remove(&id);
        }
        let owing: Vec<String> = state
            .cards
            .iter()
            .filter(|(_, c)| c.owed.is_some())
            .map(|(id, _)| id.clone())
            .collect();
        for id in owing {
            self.flush_card(state, &id, now);
        }
    }

    fn card_message(&self, state: &State, session: &Session, shown: Footer) -> Message {
        messages::card(
            session,
            &display_name(session),
            state.settings.hide_code,
            shown,
            &|at| self.host.minute_at(at),
        )
    }

    /// The card's words without the time its footer gives, and its buttons.
    fn card_content(&self, state: &State, session: &Session, shown: Footer) -> String {
        let message = self.card_message(state, session, shown.at(0.0));
        let titles: Vec<&str> = message
            .buttons
            .iter()
            .flatten()
            .map(|b| b.title.as_str())
            .collect();
        format!("{}\u{1}{}", message.text, titles.join("\u{1}"))
    }

    fn start_card(&self, state: &mut State, session: &Session, turn: String, now: f64) {
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        state.serial += 1;
        let serial = state.serial;
        let shown = Footer::Live(now);
        let message = self.card_message(state, session, shown);
        let content = self.card_content(state, session, shown);
        if let Some(old) = state.cards.remove(&session.id) {
            forget(state, old.numbers);
        }
        let (keyboard, numbers) = self.numbered(state, &message.buttons, &session_key(&session.id));
        state.cards.insert(
            session.id.clone(),
            Card {
                serial,
                turn,
                message: None,
                content,
                edited_at: now,
                owed: None,
                numbers,
                paused: false,
                done: false,
                retired: false,
            },
        );
        let mut body = message_body(chat, &message.text, json!(keyboard));
        body["disable_notification"] = json!(true);
        self.enqueue(Job::Card {
            body,
            session: session.id.clone(),
            serial,
        });
    }

    /// Owes the card an edit when what it says changed.
    fn update_card(&self, state: &mut State, session: &Session, shown: Footer) {
        let content = self.card_content(state, session, shown);
        if !state
            .cards
            .get(&session.id)
            .is_some_and(|c| !c.done && !c.retired && c.content != content)
        {
            return;
        }
        let message = self.card_message(state, session, shown);
        let card = state.cards.get_mut(&session.id).unwrap();
        card.content = content;
        match shown {
            Footer::Paused(_) => card.paused = true,
            Footer::Ended(_) | Footer::Closed(_) => card.done = true,
            Footer::Live(_) => card.paused = false,
        }
        card.owed = Some(message);
    }

    /// The session is gone: the card says so and stops.
    fn close_card(&self, state: &mut State, id: &str, now: f64) {
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        let Some(card) = state.cards.get_mut(id) else {
            return;
        };
        let Some(message) = card.message else {
            return;
        };
        card.done = true;
        let numbers = std::mem::take(&mut card.numbers);
        let words = card.content.split('\u{1}').next().unwrap_or("");
        // The footer is the last part; the session's own lines stay.
        let mut parts: Vec<&str> = words.split("\n\n").collect();
        parts.pop();
        let closed = messages::footer(Footer::Closed(now), &|at| self.host.minute_at(at));
        let text = format!("{}\n\n<i>{closed}</i>", parts.join("\n\n"));
        forget(state, numbers);
        let mut body = message_body(chat, &text, json!([]));
        body["message_id"] = json!(message);
        self.enqueue(Job::Call {
            method: "editMessageText",
            body,
        });
    }

    /// Edits the card with what it owes, at most once every few seconds; a
    /// last edit (paused, ended) goes at once.
    fn flush_card(&self, state: &mut State, id: &str, now: f64) {
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        let Some(card) = state.cards.get(id) else {
            return;
        };
        let (Some(owed), Some(message)) = (card.owed.clone(), card.message) else {
            return;
        };
        let due = card.edited_at + CARD_INTERVAL;
        if due > now && !card.done && !card.paused {
            resync_by(state, due);
            return;
        }
        let old = std::mem::take(&mut state.cards.get_mut(id).unwrap().numbers);
        forget(state, old);
        let (keyboard, numbers) = self.numbered(state, &owed.buttons, &session_key(id));
        let card = state.cards.get_mut(id).unwrap();
        card.numbers = numbers;
        card.owed = None;
        card.edited_at = now;
        let mut body = message_body(chat, &owed.text, json!(keyboard));
        body["message_id"] = json!(message);
        self.enqueue(Job::Call {
            method: "editMessageText",
            body,
        });
    }

    /// The turn's end has its own message, so the card goes.
    fn retire(&self, state: &mut State, id: &str) {
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        let Some(card) = state.cards.get_mut(id).filter(|c| !c.retired) else {
            return;
        };
        card.retired = true;
        card.done = true;
        card.owed = None;
        let numbers = std::mem::take(&mut card.numbers);
        let message = card.message;
        forget(state, numbers);
        if let Some(message) = message {
            self.enqueue(Job::Call {
                method: "deleteMessage",
                body: json!({"chat_id": chat, "message_id": message}),
            });
        }
    }

    fn send_ask(
        &self,
        state: &mut State,
        k: &str,
        session: &Session,
        ask: &Permission,
        silent: bool,
    ) {
        let Some(link) = state.link.clone() else {
            return;
        };
        let message = messages::ask(
            ask,
            session,
            &display_name(session),
            state.settings.hide_code,
            &Picked::new(),
        );
        let chat = messages::chat_ask(ask, session, state.settings.hide_code, &Picked::new());
        state.serial += 1;
        let serial = state.serial;
        state.sent.insert(
            k.to_owned(),
            Sent {
                serial,
                session: session.id.clone(),
                request: ask.request_id.clone(),
                revision: revision(ask),
                message: None,
                text: message.text.clone(),
                chat_text: chat.text.clone(),
                in_thread: false,
                picked: Picked::new(),
                typed: BTreeMap::new(),
                numbers: Vec::new(),
                answering: false,
                settled: false,
            },
        );
        let keyboard = self.issue(state, &message.buttons, k);
        let mut body = message_body(link.chat, &message.text, keyboard.clone());
        body["disable_notification"] = json!(silent);
        let mut chat_body = message_body(link.chat, &chat.text, keyboard);
        chat_body["disable_notification"] = json!(silent);
        self.enqueue(Job::Send {
            body,
            chat: Some(chat_body),
            serial: Some(serial),
            key: Some(k.to_owned()),
            session: Some(session.id.clone()),
            topic: true,
            replaces: None,
        });
    }

    /// A message about a session that isn't a request (its turn's end), and
    /// what goes instead in its own thread. `replaces` is the reply it carries.
    fn post(
        &self,
        state: &State,
        message: Message,
        chat: String,
        session: &str,
        silent: bool,
        replaces: Option<i64>,
    ) {
        let Some(link) = &state.link else { return };
        let mut body = message_body(link.chat, &message.text, json!([]));
        body["disable_notification"] = json!(silent);
        let mut chat_body = message_body(link.chat, &chat, json!([]));
        chat_body["disable_notification"] = json!(silent);
        self.enqueue(Job::Send {
            body,
            chat: Some(chat_body),
            serial: None,
            key: None,
            session: Some(session.to_owned()),
            topic: true,
            replaces,
        });
    }

    /// The reply `entry` went before on its own, quietly, before the turn was
    /// seen to end: the end's message takes its place.
    fn unsay(&self, transport: &dyn Transport, session: &str, entry: i64) {
        let old = {
            let mut state = self.state.lock().unwrap();
            let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
                return;
            };
            let Some(spoken) = state
                .spoken
                .get_mut(session)
                .filter(|s| s.sent_entry == Some(entry))
            else {
                return;
            };
            spoken.sent_entry = None;
            spoken.sent_message.take().map(|id| (chat, id))
        };
        if let Some((chat, id)) = old {
            let _ = patient(|| {
                transport.call(
                    "deleteMessage",
                    &json!({"chat_id": chat, "message_id": id}),
                    STEP,
                )
            });
        }
    }

    /// One of the agent's replies, quietly into its session's thread, and
    /// the pictures it names right after it.
    fn speak(
        &self,
        state: &mut State,
        session: &Session,
        text: &str,
        entry: Option<i64>,
        pictures: Vec<Picture>,
    ) {
        // Words that come to nothing (a lone code fence): Telegram takes no
        // empty message, so only its pictures go.
        let words = messages::agent_words(text);
        if words.trim().is_empty() {
            if !pictures.is_empty() {
                self.enqueue(Job::Pictures {
                    session: session.id.clone(),
                    pictures,
                    silent: true,
                    turn: session.turn_started,
                    own: true,
                });
            }
            return;
        }
        if let Some(entry) = entry
            && let Some(spoken) = state.spoken.get_mut(&session.id)
        {
            spoken.sent_entry = Some(entry);
            spoken.sent_message = None;
        }
        self.enqueue(Job::Words {
            session: session.id.clone(),
            text: words,
            entry,
            pictures,
            turn: session.turn_started,
        });
    }

    /// Ends a request's message with how it went, and takes its buttons away.
    fn settle(&self, state: &mut State, k: &str, outcome: Outcome) {
        let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
            return;
        };
        let Some(entry) = state.sent.get_mut(k) else {
            return;
        };
        if entry.settled {
            return;
        }
        entry.settled = true;
        let numbers = std::mem::take(&mut entry.numbers);
        let said = if entry.in_thread {
            &entry.chat_text
        } else {
            &entry.text
        };
        let text = format!("{said}\n\n{}", messages::outcome(&outcome));
        let message = entry.message;
        let serial = entry.serial;
        for n in numbers {
            state.actions.remove(&n);
        }
        match message {
            Some(id) => {
                let mut body = message_body(chat, &text, json!([]));
                body["message_id"] = json!(id);
                self.enqueue(Job::Settle { body, tries: 0 });
            }
            None => {
                state.owed.insert(serial, messages::outcome(&outcome));
            }
        }
    }

    /// Numbers the buttons of a request's message for this run.
    fn issue(&self, state: &mut State, rows: &[Vec<Button>], k: &str) -> Value {
        let (keyboard, numbers) = self.numbered(state, rows, k);
        if let Some(entry) = state.sent.get_mut(k) {
            entry.numbers.extend(numbers);
        }
        json!(keyboard)
    }

    /// Numbers buttons for this run, each standing for its action on `k`:
    /// the keyboard's rows, and the numbers given.
    fn numbered(
        &self,
        state: &mut State,
        rows: &[Vec<Button>],
        k: &str,
    ) -> (Vec<Vec<Value>>, Vec<u64>) {
        // Old buttons of lists and New session are let go after a while.
        if state.actions.len() > 4000 {
            let live: HashSet<u64> = state
                .sent
                .values()
                .flat_map(|e| e.numbers.iter().copied())
                .chain(state.cards.values().flat_map(|c| c.numbers.iter().copied()))
                .chain(state.finishing.values().flat_map(Finishing::numbers))
                .collect();
            let recent = state.next.saturating_sub(400);
            state.actions.retain(|n, _| live.contains(n) || *n > recent);
        }
        let run = state.run.clone();
        let mut numbers = Vec::new();
        let keyboard = rows
            .iter()
            .map(|row| {
                row.iter()
                    .map(|button| {
                        state.next += 1;
                        let n = state.next;
                        state.actions.insert(n, (k.to_owned(), button.action.clone()));
                        numbers.push(n);
                        json!({"text": button.title, "callback_data": messages::callback_data(&run, n)})
                    })
                    .collect()
            })
            .collect();
        (keyboard, numbers)
    }

    fn say(&self, to: To, text: &str) {
        self.enqueue(Job::Call {
            method: "sendMessage",
            body: to.body(text, json!([])),
        });
    }

    fn enqueue(&self, job: Job) {
        self.outbox.lock().unwrap().push_back(job);
        self.outbox_wake.notify_all();
    }

    /// What a call's failure tells of the bot: its token refused, or a
    /// problem in its setup.
    fn call_failed(&self, failure: Failure) {
        match failure {
            Failure::Unauthorized => {
                let mut state = self.state.lock().unwrap();
                state.revoked = true;
                state.problem = Some("revoked".into());
                self.refresh(&mut state);
            }
            Failure::Problem(code) => self.set_problem(&code),
            _ => {}
        }
    }

    /// A settled request's edit that didn't go. One that may pass (the
    /// network, a wait the channel asked for) is tried again on a look a
    /// little later, a few times at most, so the message doesn't keep
    /// offering buttons that do nothing. As TelegramBridge.editSettled.
    fn settle_failed(&self, body: Value, tries: u32, failure: Failure) {
        if matches!(failure, Failure::Network | Failure::TooMany(_)) && tries < SETTLE_TRIES {
            let mut state = self.state.lock().unwrap();
            let at = self.host.now() + SETTLE_RETRY * f64::from(tries + 1);
            state.settle_retries.push((body, tries + 1, at));
            resync_by(&mut state, at);
            return;
        }
        self.call_failed(failure);
    }

    /// One call at a time, a moment apart, as Telegram asks of bots.
    fn send_jobs(self: Arc<Self>) {
        loop {
            let job = {
                let mut outbox = self.outbox.lock().unwrap();
                while outbox.is_empty() {
                    outbox = self.outbox_wake.wait(outbox).unwrap();
                }
                outbox.pop_front().unwrap()
            };
            self.run_job(job);
            thread::sleep(Duration::from_millis(350));
        }
    }

    fn run_job(&self, job: Job) {
        let Some(transport) = self.state.lock().unwrap().transport.clone() else {
            return;
        };
        let transport = transport.as_ref();
        let call = |method: &str, body: &Value| patient(|| transport.call(method, body, STEP));
        match job {
            Job::Call { method, body } => {
                if let Err(failure) = call(method, &body) {
                    self.call_failed(failure);
                }
            }
            Job::Settle { body, tries } => {
                if let Err(failure) = call("editMessageText", &body) {
                    self.settle_failed(body, tries, failure);
                }
            }
            Job::Send {
                body,
                chat,
                serial,
                key,
                session,
                topic,
                replaces,
            } => {
                // In the session's own thread it reads like a chat.
                let chat_used = std::cell::Cell::new(false);
                let result = match session.as_deref().filter(|_| topic) {
                    Some(about) => self.about(transport, about, |thread| {
                        let own = thread.is_some() && chat.is_some();
                        chat_used.set(own);
                        if own && let Some(entry) = replaces {
                            self.unsay(transport, about, entry);
                        }
                        let body = if own { chat.as_ref().unwrap() } else { &body };
                        call("sendMessage", &in_thread(body.clone(), thread))
                    }),
                    None => call("sendMessage", &body),
                };
                let in_thread = chat_used.get();
                let mut state = self.state.lock().unwrap();
                let sent = match result {
                    Ok(sent) => sent,
                    Err(failure) => {
                        // Refused for good (the bot blocked, say) stays sent, so it
                        // isn't sent again at every look; anything else is tried
                        // again, a lost thread too (in a new one).
                        let refused = matches!(&failure, Failure::Refused(reason) if !lost_thread(reason))
                            || matches!(failure, Failure::Problem(_));
                        if let (Some(serial), Some(k)) = (serial, key) {
                            state.owed.remove(&serial);
                            let open = state
                                .sent
                                .get(&k)
                                .is_some_and(|e| e.serial == serial && !e.settled);
                            if open
                                && refused
                                && let Some(entry) = state.sent.get_mut(&k)
                            {
                                entry.settled = true;
                            } else if open {
                                state.sent.remove(&k);
                            }
                        }
                        // Only while linked: an answer that comes after Unlink says nothing.
                        if let Some(problem) = send_problem(&failure)
                            && state.link.is_some()
                        {
                            state.problem = Some(problem);
                            self.refresh(&mut state);
                        }
                        return;
                    }
                };
                if matches!(state.problem.as_deref(), Some("blocked" | "missingAccess")) {
                    state.problem = None;
                    self.refresh(&mut state);
                }
                let Some(id) = int(&sent["message_id"]) else {
                    return;
                };
                if let Some(session) = session {
                    remember(&mut state, id, session);
                }
                let Some(serial) = serial else { return };
                let mut said = None;
                if let Some(entry) = key
                    .and_then(|k| state.sent.get_mut(&k))
                    .filter(|e| e.serial == serial)
                {
                    entry.message = Some(id);
                    entry.in_thread = in_thread;
                    said = Some(if in_thread {
                        entry.chat_text.clone()
                    } else {
                        entry.text.clone()
                    });
                }
                if let Some(outcome) = state.owed.remove(&serial)
                    && let Some(said) = said
                    && let Some(chat) = state.link.as_ref().map(|l| l.chat)
                {
                    let mut body = message_body(chat, &format!("{said}\n\n{outcome}"), json!([]));
                    body["message_id"] = json!(id);
                    drop(state);
                    if let Err(failure) = call("editMessageText", &body) {
                        self.settle_failed(body, 0, failure);
                    }
                }
            }
            Job::Words {
                session,
                text,
                entry,
                pictures,
                turn,
            } => {
                let Some(chat) = self.state.lock().unwrap().link.as_ref().map(|l| l.chat) else {
                    return;
                };
                let sent = self.about(transport, &session, |thread| match thread {
                    Some(thread) => {
                        let mut body = message_body(chat, &text, json!([]));
                        body["disable_notification"] = json!(true);
                        call("sendMessage", &in_thread(body, Some(thread)))
                    }
                    // Without its thread the one chat stays for what needs the person.
                    None => Ok(Value::Null),
                });
                let Some(id) = sent.ok().and_then(|sent| int(&sent["message_id"])) else {
                    return;
                };
                {
                    let mut state = self.state.lock().unwrap();
                    remember(&mut state, id, session.clone());
                    if let Some(spoken) = state.spoken.get_mut(&session)
                        && entry.is_some()
                        && spoken.sent_entry == entry
                    {
                        spoken.sent_message = Some(id);
                    }
                }
                // The pictures these words name come right after them; not
                // sent, they wait for the turn's end.
                if !pictures.is_empty() {
                    self.send_pictures(transport, &session, &pictures, true, turn, true);
                }
            }
            Job::Steps {
                session,
                serial,
                text,
            } => {
                let Some(chat) = self.state.lock().unwrap().link.as_ref().map(|l| l.chat) else {
                    return;
                };
                let sent = self.about(transport, &session, |thread| match thread {
                    Some(thread) => {
                        let mut body = message_body(chat, &text, json!([]));
                        body["disable_notification"] = json!(true);
                        call("sendMessage", &in_thread(body, Some(thread)))
                    }
                    // Without its thread the one chat stays for what needs the person.
                    None => Ok(Value::Null),
                });
                let id = sent.ok().and_then(|sent| int(&sent["message_id"]));
                let mut state = self.state.lock().unwrap();
                if let Some(id) = id {
                    remember(&mut state, id, session.clone());
                }
                let Some(steps) = state.steps.get_mut(&session) else {
                    return;
                };
                steps.sent(serial, id);
                // An edit owed meanwhile goes now, or once due.
                let now = self.host.now();
                self.flush_steps(&mut state, &session, now);
            }
            Job::Finish { session } => self.finish_look(session, finishing::Why::TurnEnded),
            Job::Place { session } => {
                let _ = self.place(transport, &session);
            }
            Job::Card {
                body,
                session,
                serial,
            } => {
                let result = self.about(transport, &session, |thread| {
                    call("sendMessage", &in_thread(body.clone(), thread))
                });
                let mut state = self.state.lock().unwrap();
                let sent = match result {
                    Ok(sent) => sent,
                    Err(failure) => {
                        let refused = matches!(&failure, Failure::Refused(reason) if !lost_thread(reason))
                            || matches!(failure, Failure::Problem(_));
                        let numbers = match state.cards.get_mut(&session) {
                            Some(card) if card.serial == serial && refused => {
                                // Refused for good (the bot blocked, say): no card this
                                // turn, rather than one started again at every look.
                                card.done = true;
                                card.owed = None;
                                std::mem::take(&mut card.numbers)
                            }
                            Some(card) if card.serial == serial => {
                                // Not sent: the next look starts it again.
                                let numbers = std::mem::take(&mut card.numbers);
                                state.cards.remove(&session);
                                numbers
                            }
                            _ => Vec::new(),
                        };
                        forget(&mut state, numbers);
                        // Only while linked: an answer that comes after Unlink says nothing.
                        if let Some(problem) = send_problem(&failure)
                            && state.link.is_some()
                        {
                            state.problem = Some(problem);
                            self.refresh(&mut state);
                        }
                        return;
                    }
                };
                let Some(id) = int(&sent["message_id"]) else {
                    // No message to edit: the next look starts it again.
                    if state
                        .cards
                        .get(&session)
                        .is_some_and(|c| c.serial == serial)
                        && let Some(card) = state.cards.remove(&session)
                    {
                        forget(&mut state, card.numbers);
                    }
                    return;
                };
                if matches!(state.problem.as_deref(), Some("blocked" | "missingAccess")) {
                    state.problem = None;
                    self.refresh(&mut state);
                }
                remember(&mut state, id, session.clone());
                let Some(card) = state.cards.get_mut(&session).filter(|c| c.serial == serial)
                else {
                    return;
                };
                card.message = Some(id);
                if card.retired {
                    let Some(chat) = state.link.as_ref().map(|l| l.chat) else {
                        return;
                    };
                    drop(state);
                    let _ = call("deleteMessage", &json!({"chat_id": chat, "message_id": id}));
                    return;
                }
                let now = self.host.now();
                self.flush_card(&mut state, &session, now);
                // An edit not due yet waits for the next look, which may be far off.
                if state.cards.get(&session).is_some_and(|c| c.owed.is_some()) {
                    drop(state);
                    self.wake_look();
                }
            }
            Job::Prompt { body, agent } => {
                let Some(id) = call("sendMessage", &body)
                    .ok()
                    .and_then(|sent| int(&sent["message_id"]))
                else {
                    return;
                };
                let mut state = self.state.lock().unwrap();
                if let Some(starting) = state.starting.as_mut().filter(|s| s.agent == Some(agent)) {
                    starting.prompt = Some(id);
                }
            }
            Job::ResumePrompt { body, step } => {
                let Some(id) = call("sendMessage", &body)
                    .ok()
                    .and_then(|sent| int(&sent["message_id"]))
                else {
                    return;
                };
                let mut state = self.state.lock().unwrap();
                if let Some(resuming) = state.resuming.as_mut().filter(|r| r.step == step) {
                    resuming.prompt = Some(id);
                }
            }
            Job::Pictures {
                session,
                pictures,
                silent,
                turn,
                own,
            } => self.send_pictures(transport, &session, &pictures, silent, turn, own),
        }
    }
}

/// What a message refused for good says in Settings: the bot blocked, or
/// a problem in its setup.
fn send_problem(failure: &Failure) -> Option<String> {
    match failure {
        Failure::Refused(reason) if blocked(reason) => Some("blocked".into()),
        Failure::Problem(code) => Some(code.clone()),
        _ => None,
    }
}

fn revision_of(ask: &Permission) -> Option<String> {
    revision(ask)
}

/// A token as BotFather hands it out: the bot's number, a colon, a secret.
/// Telegram's word that the person stopped or blocked the bot.
pub(super) fn blocked(reason: &str) -> bool {
    let reason = reason.to_ascii_lowercase();
    reason.contains("blocked")
        || reason.contains("deactivated")
        || reason.contains("chat not found")
}

pub fn valid_token(token: &str) -> bool {
    let Some((id, secret)) = token.split_once(':') else {
        return false;
    };
    (3..=20).contains(&id.len())
        && id.chars().all(|c| c.is_ascii_digit())
        && (30..=100).contains(&secret.len())
        && secret
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex as StdMutex;

    const TOKEN: &str = "123456789:AAtesttokentesttokentesttokentest00";

    /// A call with files: its method, its fields and its files.
    type Uploaded = (String, Vec<(String, String)>, Vec<Upload>);

    #[derive(Default)]
    struct FakeTransport {
        calls: StdMutex<Vec<(String, Value)>>,
        /// Telegram's words when it won't take a message.
        refuse: StdMutex<Option<String>>,
        uploads: StdMutex<Vec<Uploaded>>,
        /// The bot has threads on.
        topics: StdMutex<bool>,
        /// Telegram's words when it won't make a thread.
        no_threads: StdMutex<Option<String>>,
        /// Threads the person deleted; with `true`, every thread is gone.
        lost: StdMutex<(HashSet<i64>, bool)>,
        /// Calls with files Telegram won't take, and its words.
        refuse_files: StdMutex<HashMap<String, String>>,
        /// Calls with files answer that the token was revoked.
        revoke_uploads: StdMutex<bool>,
        /// Making a thread fails this way (the network, too many calls).
        threads_offline: StdMutex<Option<Failure>>,
        /// getMe gets no answer.
        me_offline: StdMutex<bool>,
        /// Files the phone sent that can't be fetched.
        missing: StdMutex<HashSet<String>>,
        /// What a file holds, by its id, for voice notes.
        voices: StdMutex<HashMap<String, Vec<u8>>>,
        /// Telegram won't put a reaction on a message.
        no_reactions: StdMutex<bool>,
        /// Telegram's words for a thread that is gone, if not the usual ones.
        gone_reason: StdMutex<Option<String>>,
        /// sendMessage fails this way (before `refuse`).
        fail: StdMutex<Option<Failure>>,
        /// More that getMe says (Discord's application, its server's people).
        me_extra: StdMutex<Value>,
        /// The next edits fail these ways, one each.
        edit_fail: StdMutex<VecDeque<Failure>>,
        /// What the chat calls a thread; none while it does not answer.
        thread_name: StdMutex<Option<String>>,
    }

    impl FakeTransport {
        fn next_id(&self) -> i64 {
            100 + self.calls.lock().unwrap().len() as i64
        }

        fn gone(&self, thread: Option<i64>) -> bool {
            let lost = self.lost.lock().unwrap();
            thread.is_some_and(|t| lost.1 || lost.0.contains(&t))
        }

        fn gone_reason(&self) -> String {
            self.gone_reason
                .lock()
                .unwrap()
                .clone()
                .unwrap_or_else(|| THREAD_GONE.into())
        }
    }

    const THREAD_GONE: &str = "Bad Request: message thread not found";

    impl Transport for FakeTransport {
        fn call(&self, method: &str, body: &Value, _: Duration) -> Result<Value, Failure> {
            self.calls
                .lock()
                .unwrap()
                .push((method.to_owned(), body.clone()));
            if method == "editMessageText"
                && let Some(failure) = self.edit_fail.lock().unwrap().pop_front()
            {
                return Err(failure);
            }
            match method {
                "getMe" if *self.me_offline.lock().unwrap() => Err(Failure::Network),
                "getMe" => {
                    let mut me = json!({"username": "openbar_test_bot", "has_topics_enabled": *self.topics.lock().unwrap()});
                    if let Some(extra) = self.me_extra.lock().unwrap().as_object() {
                        for (k, v) in extra {
                            me[k] = v.clone();
                        }
                    }
                    Ok(me)
                }
                "getThreadName" => match self.thread_name.lock().unwrap().clone() {
                    Some(name) => Ok(json!({"name": name})),
                    None => Err(Failure::Network),
                },
                "sendMessage" if self.fail.lock().unwrap().is_some() => {
                    Err(self.fail.lock().unwrap().clone().unwrap())
                }
                "sendMessage" if self.gone(int(&body["message_thread_id"])) => {
                    Err(Failure::Refused(self.gone_reason()))
                }
                "sendMessage" => match self.refuse.lock().unwrap().clone() {
                    Some(reason) => Err(Failure::Refused(reason)),
                    None => Ok(json!({"message_id": self.next_id()})),
                },
                "createForumTopic" if self.threads_offline.lock().unwrap().is_some() => {
                    Err(self.threads_offline.lock().unwrap().clone().unwrap())
                }
                "createForumTopic" => match self.no_threads.lock().unwrap().clone() {
                    Some(reason) => Err(Failure::Refused(reason)),
                    None => Ok(
                        json!({"message_thread_id": 7000 + self.next_id(), "name": body["name"]}),
                    ),
                },
                "setMessageReaction" if *self.no_reactions.lock().unwrap() => {
                    Err(Failure::Refused("Bad Request: REACTION_INVALID".into()))
                }
                "getFile" => Ok(
                    json!({"file_id": body["file_id"], "file_size": 4, "file_path": format!("photos/{}.jpg", body["file_id"].as_str().unwrap())}),
                ),
                _ => Ok(json!(true)),
            }
        }

        fn upload(
            &self,
            method: &str,
            fields: &[(String, String)],
            files: &[Upload],
        ) -> Result<Value, Failure> {
            let shown: serde_json::Map<String, Value> =
                fields.iter().map(|(k, v)| (k.clone(), json!(v))).collect();
            self.calls
                .lock()
                .unwrap()
                .push((method.to_owned(), Value::Object(shown)));
            self.uploads
                .lock()
                .unwrap()
                .push((method.to_owned(), fields.to_vec(), files.to_vec()));
            let thread = fields
                .iter()
                .find(|(k, _)| k == "message_thread_id")
                .and_then(|(_, v)| v.parse().ok());
            if self.gone(thread) {
                return Err(Failure::Refused(self.gone_reason()));
            }
            if *self.revoke_uploads.lock().unwrap() {
                return Err(Failure::Unauthorized);
            }
            if let Some(reason) = self.refuse_files.lock().unwrap().get(method) {
                return Err(Failure::Refused(reason.clone()));
            }
            let id = self.next_id();
            Ok(if method == "sendMediaGroup" {
                json!(
                    (0..files.len() as i64)
                        .map(|i| json!({"message_id": id + i}))
                        .collect::<Vec<_>>()
                )
            } else {
                json!({"message_id": id})
            })
        }

        fn download(&self, file_path: &str) -> Result<Vec<u8>, Failure> {
            self.calls
                .lock()
                .unwrap()
                .push(("download".into(), json!(file_path)));
            if self
                .missing
                .lock()
                .unwrap()
                .iter()
                .any(|file| file_path == format!("photos/{file}.jpg"))
            {
                return Err(Failure::Network);
            }
            if let Some((_, bytes)) = self
                .voices
                .lock()
                .unwrap()
                .iter()
                .find(|(file, _)| file_path == format!("photos/{file}.jpg"))
            {
                return Ok(bytes.clone());
            }
            Ok(b"\xff\xd8\xff\xe0".to_vec())
        }
    }

    struct FakeApi(Arc<FakeTransport>);
    impl Api for FakeApi {
        fn connect(&self, _: &str) -> Arc<dyn Transport> {
            self.0.clone()
        }
    }

    /// Session, request, decision and revision of an answer.
    type Decided = (String, String, Decision, Option<String>);

    /// A session started from the phone: its folder, agent and prompt.
    type Started = (String, Provider, String, Option<String>, Option<String>);
    /// A session switched from the phone: its model and effort.
    type Switched = (String, Option<String>, Option<String>);

    #[derive(Default)]
    struct FakeHost {
        decided: StdMutex<Vec<Decided>>,
        auto: StdMutex<Vec<String>>,
        idle: StdMutex<f64>,
        enabled: StdMutex<Option<bool>>,
        /// Seconds since the test began.
        later: StdMutex<f64>,
        replied: StdMutex<Vec<(String, String)>>,
        /// Don't send code, as each reply went with it.
        hid_code: StdMutex<Vec<bool>>,
        /// The pictures each reply carried.
        pictures: StdMutex<Vec<Vec<String>>>,
        /// The pictures from the phone kept, by size.
        kept: StdMutex<Vec<usize>>,
        /// The island's drawing of a figure, or none when it doesn't answer.
        figure: StdMutex<Option<Vec<u8>>>,
        /// How many times the island was asked for one.
        figures_asked: StdMutex<usize>,
        screen: StdMutex<Option<Vec<u8>>>,
        /// Why there is no screenshot, when there is none.
        no_screen: StdMutex<Option<ShotFailure>>,
        shots: StdMutex<usize>,
        saved: StdMutex<Option<Stored>>,
        stopped: StdMutex<Vec<String>>,
        started: StdMutex<Vec<Started>>,
        /// The pictures each started or resumed session got with its prompt (#597).
        first_pictures: StdMutex<Vec<Vec<String>>>,
        folders: StdMutex<Vec<RecentFolder>>,
        agents: StdMutex<Vec<Provider>>,
        /// Whether the bot reaches the person, as last said.
        sending: StdMutex<Option<bool>>,
        /// The models New session lists, by agent (#497).
        models: StdMutex<HashMap<Provider, Vec<NewSessionModel>>>,
        /// How each session takes another model.
        changes: StdMutex<HashMap<String, ModelChange>>,
        switched: StdMutex<Vec<Switched>>,
        /// Why a session can't take a model now, by session.
        model_refusals: StdMutex<HashMap<String, &'static str>>,
        /// How a switch goes; Switched when unset.
        switch_result: StdMutex<Option<ModelSwitch>>,
        /// Why New session doesn't start, when it doesn't.
        start_fails: StdMutex<Option<String>>,
        /// How long New session takes to start.
        start_takes: StdMutex<Duration>,
        /// What a voice note's sound is heard as; Failed when unset.
        heard: StdMutex<Option<Result<String, VoiceFailure>>>,
        /// How long hearing a voice note takes.
        hear_takes: StdMutex<Duration>,
        /// How long a reply with these words takes to reach its session.
        reply_takes: StdMutex<HashMap<String, Duration>>,
        /// Refuses a reply to a session another is still being typed into,
        /// as two pastes at once into one tmux did (one buffer for both).
        one_at_a_time: StdMutex<bool>,
        typing: StdMutex<HashSet<String>>,
        /// The sounds heard, by their length in samples.
        sounds: StdMutex<Vec<usize>>,
        /// How each session's mode changes (#497).
        mode_changes: StdMutex<HashMap<String, ModeChange>>,
        modes_set: StdMutex<Vec<(String, control::Mode)>>,
        /// How a mode change goes; Switched when unset.
        mode_result: StdMutex<Option<ModeSwitch>>,
        compacted: StdMutex<Vec<String>>,
        compact_refusal: StdMutex<Option<&'static str>>,
        usage: StdMutex<(Vec<UsageEntry>, bool)>,
        /// Neither the AI section nor Sessions' plan limits are on.
        limits_off: StdMutex<bool>,
        recent: StdMutex<Vec<RecentRow>>,
        resumed: StdMutex<Vec<(String, bool, Option<String>)>>,
        resume_fails: StdMutex<Option<String>>,
        /// Where finishing the work is (#618), and what was asked of it.
        work: StdMutex<Option<finish::Status>>,
        looks: StdMutex<Vec<finish::Look>>,
        taken: StdMutex<Vec<String>>,
        /// Where the work is after the next step, or why it fails.
        next_work: StdMutex<VecDeque<Result<Option<finish::Status>, finish::Problem>>>,
    }

    impl FakeHost {
        fn take(&self, what: String) -> Result<(), finish::Problem> {
            self.taken.lock().unwrap().push(what);
            match self.next_work.lock().unwrap().pop_front() {
                Some(Ok(work)) => *self.work.lock().unwrap() = work,
                Some(Err(problem)) => return Err(problem),
                None => {}
            }
            Ok(())
        }
    }

    /// Finishing a session's work from the phone (#618).
    mod finishing {
        include!("finishing_tests.rs");
    }

    impl Host for FakeHost {
        fn finish_status(&self, _: &str, look: finish::Look) -> Option<finish::Status> {
            self.looks.lock().unwrap().push(look);
            self.work.lock().unwrap().clone()
        }
        fn finish_commit(
            &self,
            _: &str,
            head: &str,
            files: &[String],
            message: &str,
            branch: Option<&str>,
        ) -> Result<String, finish::Problem> {
            self.take(format!("commit {head} {files:?} {message} {branch:?}"))
                .map(|()| "b".into())
        }
        fn finish_open_pr(
            &self,
            _: &str,
            head: &str,
            _: Option<&str>,
        ) -> Result<finish::Opened, finish::Problem> {
            self.take(format!("open {head}"))
                .map(|()| finish::Opened::Pr {
                    pr: finish::Pr::sample(&[]),
                })
        }
        fn finish_log(&self, _: &str, check: &str) -> Result<String, finish::Problem> {
            self.take(format!("log {check}"))
                .map(|()| "ThemeTests: 1 <of> 48".into())
        }
        fn finish_clean_up(
            &self,
            _: &str,
            head: &str,
            anyway: bool,
        ) -> Result<(), finish::Problem> {
            self.take(format!("clean {head} {anyway}"))
        }
        fn finish_keep(&self, _: &str, head: &str) -> Result<(), finish::Problem> {
            self.take(format!("keep {head}"))
        }
        fn decide(
            &self,
            session: &str,
            request: &str,
            decision: Decision,
            revision: Option<&str>,
        ) -> bool {
            self.decided.lock().unwrap().push((
                session.into(),
                request.into(),
                decision,
                revision.map(Into::into),
            ));
            true
        }
        fn reply(
            &self,
            session: &str,
            text: &str,
            images: &[String],
            hide_code: bool,
        ) -> Option<&'static str> {
            let alone = *self.one_at_a_time.lock().unwrap();
            if alone && !self.typing.lock().unwrap().insert(session.to_owned()) {
                return Some("unreachable");
            }
            let takes = self.reply_takes.lock().unwrap().get(text).copied();
            if let Some(takes) = takes {
                thread::sleep(takes);
            }
            self.replied
                .lock()
                .unwrap()
                .push((session.into(), text.into()));
            if alone {
                self.typing.lock().unwrap().remove(session);
            }
            self.pictures.lock().unwrap().push(images.to_vec());
            self.hid_code.lock().unwrap().push(hide_code);
            None
        }
        fn transcribe(&self, sound: &[f32]) -> Result<String, VoiceFailure> {
            let takes = *self.hear_takes.lock().unwrap();
            thread::sleep(takes);
            self.sounds.lock().unwrap().push(sound.len());
            self.heard
                .lock()
                .unwrap()
                .clone()
                .unwrap_or(Err(VoiceFailure::Failed))
        }
        fn keep_image(&self, bytes: &[u8]) -> Option<String> {
            let mut kept = self.kept.lock().unwrap();
            kept.push(bytes.len());
            Some(format!("/tmp/phone-{}.jpg", kept.len()))
        }
        fn figure(&self, _: &Session) -> Option<Vec<u8>> {
            *self.figures_asked.lock().unwrap() += 1;
            self.figure.lock().unwrap().clone()
        }
        fn screenshot(&self) -> Result<Vec<u8>, ShotFailure> {
            *self.shots.lock().unwrap() += 1;
            self.screen.lock().unwrap().clone().ok_or_else(|| {
                self.no_screen
                    .lock()
                    .unwrap()
                    .unwrap_or(ShotFailure::Failed)
            })
        }
        fn auto_allow(&self, session: &str) {
            self.auto.lock().unwrap().push(session.into());
        }
        fn locked(&self) -> bool {
            false
        }
        fn idle(&self) -> f64 {
            *self.idle.lock().unwrap()
        }
        fn minute(&self) -> u32 {
            600
        }
        /// UTC, so the tests read the same anywhere.
        fn minute_at(&self, at: f64) -> u32 {
            (at.rem_euclid(86_400.0) / 60.0) as u32
        }
        fn weekday(&self) -> u32 {
            5
        }
        fn focus_on(&self) -> Option<bool> {
            None
        }
        fn now(&self) -> f64 {
            1000.0 + *self.later.lock().unwrap()
        }
        fn computer(&self) -> String {
            "PC".into()
        }
        fn changed(&self, _: &Status) {}
        fn sends(&self, on: bool) {
            *self.sending.lock().unwrap() = Some(on);
        }
        fn save(&self, stored: &Stored) {
            *self.saved.lock().unwrap() = Some(stored.clone());
        }
        fn save_token(&self, _: Option<&str>) -> bool {
            true
        }
        fn qr(&self, _: &str) -> Option<String> {
            None
        }
        fn set_enabled(&self, on: bool) {
            *self.enabled.lock().unwrap() = Some(on);
        }
        fn stop(&self, session: &str) -> Option<&'static str> {
            self.stopped.lock().unwrap().push(session.into());
            None
        }
        fn recent_folders(&self) -> Vec<RecentFolder> {
            self.folders.lock().unwrap().clone()
        }
        fn startable(&self) -> Vec<Provider> {
            self.agents.lock().unwrap().clone()
        }
        fn start(
            &self,
            folder: &RecentFolder,
            agent: Provider,
            prompt: &str,
            images: &[String],
            model: Option<&str>,
            effort: Option<&str>,
        ) -> Option<String> {
            self.first_pictures.lock().unwrap().push(images.to_vec());
            self.started.lock().unwrap().push((
                folder.path.clone(),
                agent,
                prompt.into(),
                model.map(str::to_owned),
                effort.map(str::to_owned),
            ));
            thread::sleep(*self.start_takes.lock().unwrap());
            self.start_fails.lock().unwrap().clone()
        }
        fn models(&self, agent: Provider, _config_home: Option<&str>) -> Vec<NewSessionModel> {
            self.models
                .lock()
                .unwrap()
                .get(&agent)
                .cloned()
                .unwrap_or_default()
        }
        fn model_change(&self, session: &str) -> Option<ModelChange> {
            self.changes.lock().unwrap().get(session).copied()
        }
        fn model_refusal(&self, session: &str) -> Option<&'static str> {
            self.model_refusals.lock().unwrap().get(session).copied()
        }
        fn change_model(
            &self,
            session: &str,
            model: Option<&str>,
            effort: Option<&str>,
            _expected: Option<&str>,
        ) -> ModelSwitch {
            self.switched.lock().unwrap().push((
                session.into(),
                model.map(str::to_owned),
                effort.map(str::to_owned),
            ));
            self.switch_result
                .lock()
                .unwrap()
                .unwrap_or(ModelSwitch::Switched)
        }
        fn mode_change(&self, session: &str) -> Option<ModeChange> {
            self.mode_changes.lock().unwrap().get(session).copied()
        }
        fn change_mode(&self, session: &str, mode: control::Mode) -> ModeSwitch {
            self.modes_set.lock().unwrap().push((session.into(), mode));
            self.mode_result
                .lock()
                .unwrap()
                .unwrap_or(ModeSwitch::Switched)
        }
        fn compact(&self, session: &str) -> Option<&'static str> {
            let refusal = *self.compact_refusal.lock().unwrap();
            if refusal.is_none() {
                self.compacted.lock().unwrap().push(session.into());
            }
            refusal
        }
        fn usage(&self) -> (Vec<UsageEntry>, bool) {
            self.usage.lock().unwrap().clone()
        }
        fn reads_limits(&self) -> bool {
            !*self.limits_off.lock().unwrap()
        }
        fn recent(&self) -> Vec<RecentRow> {
            self.recent.lock().unwrap().clone()
        }
        fn resume(
            &self,
            key: &str,
            background: bool,
            prompt: Option<&str>,
            images: &[String],
        ) -> Option<String> {
            self.first_pictures.lock().unwrap().push(images.to_vec());
            self.resumed
                .lock()
                .unwrap()
                .push((key.into(), background, prompt.map(str::to_owned)));
            self.resume_fails.lock().unwrap().clone()
        }
    }

    /// Requests alone; the cards' tests turn the cards on.
    fn bridge(idle: f64) -> (Arc<Bridge>, Arc<FakeTransport>, Arc<FakeHost>) {
        bridge_with(idle, false)
    }

    fn bridge_with(idle: f64, feed: bool) -> (Arc<Bridge>, Arc<FakeTransport>, Arc<FakeHost>) {
        let transport = Arc::new(FakeTransport::default());
        let host = Arc::new(FakeHost::default());
        *host.idle.lock().unwrap() = idle;
        let link = Link {
            chat: 555,
            user: 555,
            name: "@me".into(),
        };
        let settings = Settings {
            enabled: true,
            feed,
            ..Default::default()
        };
        let bridge = Bridge::new(
            host.clone(),
            Arc::new(FakeApi(transport.clone())),
            Stored {
                bot: Some("openbar_test_bot".into()),
                link: Some(link),
                ..Default::default()
            },
            Some(TOKEN.into()),
            settings,
        );
        {
            // getMe answered at the start: the bot has no threads.
            let mut state = bridge.state.lock().unwrap();
            state.running = true;
            state.threads_seen = Some(1000.0);
            // Listening since the start.
            state.listened = true;
        }
        bridge.copies.store(true, Ordering::Relaxed);
        (bridge, transport, host)
    }

    fn waiting(codex: bool) -> Session {
        let mut s = crate::sessions::sample::waiting(1, "/w", 0.0);
        s.id = "s1".into();
        s.project = "web".into();
        s.name = "web".into();
        s.provider = if codex {
            crate::sessions::models::Provider::Codex
        } else {
            crate::sessions::models::Provider::Claude
        };
        s.via = None;
        let mut p = Permission::new("r1", "Bash", Some("ls"), true, 0.0);
        p.set_content("ls", true, Some(2));
        p.detail = "ls".into();
        s.permission = Some(p);
        s.later_asks = Vec::new();
        s
    }

    /// Runs what the sender thread would.
    fn flush(bridge: &Bridge) {
        loop {
            let job = bridge.outbox.lock().unwrap().pop_front();
            match job {
                Some(job) => bridge.run_job(job),
                None => break,
            }
        }
    }

    fn sent_messages(transport: &FakeTransport) -> Vec<Value> {
        transport
            .calls
            .lock()
            .unwrap()
            .iter()
            .filter(|(m, _)| m == "sendMessage")
            .map(|(_, b)| b.clone())
            .collect()
    }

    fn tap(bridge: &Bridge, from: i64, title: &str, transport: &FakeTransport) {
        let message = sent_messages(transport).last().cloned().unwrap();
        let data = message["reply_markup"]["inline_keyboard"]
            .as_array()
            .unwrap()
            .iter()
            .flat_map(|r| r.as_array().unwrap().clone())
            .find(|b| b["text"] == title)
            .unwrap()["callback_data"]
            .clone();
        bridge.handle(
            &json!({"update_id": 1, "callback_query": {"id": "q", "from": {"id": from},
            "message": {"message_id": 101, "chat": {"id": 555, "type": "private"}}, "data": data}}),
        );
    }

    #[test]
    fn a_message_telegram_refuses_is_not_sent_again_and_again() {
        let (bridge, transport, _) = bridge(400.0);
        *transport.refuse.lock().unwrap() = Some("Forbidden: bot was blocked by the user".into());
        for _ in 0..3 {
            bridge.publish(&[waiting(false)]);
            bridge.sync();
            flush(&bridge);
        }
        assert_eq!(sent_messages(&transport).len(), 1);
        assert_eq!(bridge.status().problem.as_deref(), Some("blocked"));
        // Unblocked: the next request goes out, and the problem clears.
        *transport.refuse.lock().unwrap() = None;
        let mut next = waiting(false);
        next.permission.as_mut().unwrap().request_id = "r2".into();
        bridge.publish(&[next]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(sent_messages(&transport).len(), 2);
        assert_eq!(bridge.status().problem, None);
    }

    #[test]
    fn blocked_clears_once_the_linked_person_writes_again() {
        let (bridge, transport, _) = bridge(400.0);
        *transport.refuse.lock().unwrap() = Some("Forbidden: bot was blocked by the user".into());
        bridge.publish(&[waiting(false)]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(bridge.status().problem.as_deref(), Some("blocked"));
        *transport.refuse.lock().unwrap() = None;
        let start = |from: i64| {
            json!({"update_id": 7, "message": {"message_id": 9, "date": 1_000_000_000,
            "chat": {"id": from, "type": "private"}, "from": {"id": from}, "text": "/start"}})
        };
        bridge.handle(&start(999));
        assert_eq!(
            bridge.status().problem.as_deref(),
            Some("blocked"),
            "not from a stranger"
        );
        bridge.handle(&start(555));
        assert_eq!(bridge.status().problem, None);
    }

    #[test]
    fn a_token_the_store_cant_give_back_says_so() {
        let fresh = |token: Option<String>| {
            let transport = Arc::new(FakeTransport::default());
            Bridge::new(
                Arc::new(FakeHost::default()),
                Arc::new(FakeApi(transport)),
                Stored {
                    bot: Some("openbar_test_bot".into()),
                    link: None,
                    ..Default::default()
                },
                token,
                Settings::default(),
            )
        };
        // Link a phone before the store answered: it links once the token comes.
        let bridge = fresh(None);
        bridge.start_linking();
        assert!(bridge.status().linking.is_none());
        bridge.token_loaded(Some(TOKEN.into()));
        assert!(bridge.status().linking.is_some());
        // The store answered without it: Settings says so, and Link a phone too.
        let bridge = fresh(None);
        bridge.token_loaded(None);
        assert_eq!(bridge.status().problem.as_deref(), Some("tokenUnreadable"));
        bridge.start_linking();
        assert!(bridge.status().linking.is_none());
        assert_eq!(bridge.status().problem.as_deref(), Some("tokenUnreadable"));
        // Nothing kept from before: nothing to say.
        let bridge = Bridge::new(
            Arc::new(FakeHost::default()),
            Arc::new(FakeApi(Arc::new(FakeTransport::default()))),
            Stored::default(),
            None,
            Settings::default(),
        );
        bridge.token_loaded(None);
        assert_eq!(bridge.status().problem, None);
    }

    #[test]
    fn nothing_goes_out_while_the_person_is_here() {
        let (bridge, transport, _) = bridge(10.0);
        bridge.publish(&[waiting(false)]);
        bridge.sync();
        flush(&bridge);
        assert!(sent_messages(&transport).is_empty());
    }

    #[test]
    fn a_request_goes_out_when_away_and_a_tap_answers_it() {
        let (bridge, transport, host) = bridge(400.0);
        bridge.publish(&[waiting(false)]);
        bridge.sync();
        flush(&bridge);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 1);
        assert!(sent[0]["text"].as_str().unwrap().contains("<pre>ls</pre>"));
        // A stranger's tap does nothing.
        tap(&bridge, 666, "Allow", &transport);
        assert!(host.decided.lock().unwrap().is_empty());
        tap(&bridge, 555, "Allow", &transport);
        let decided = host.decided.lock().unwrap().clone();
        assert_eq!(decided.len(), 1);
        assert_eq!(decided[0].2, Decision::Allow);
        assert!(decided[0].3.is_some(), "the message's revision goes along");
        flush(&bridge);
        let edits: Vec<Value> = transport
            .calls
            .lock()
            .unwrap()
            .iter()
            .filter(|(m, _)| m == "editMessageText")
            .map(|(_, b)| b.clone())
            .collect();
        assert!(
            edits.last().unwrap()["text"]
                .as_str()
                .unwrap()
                .ends_with("<i>✓ Allowed</i>")
        );
        // A second tap is too late.
        tap(&bridge, 555, "Deny", &transport);
        assert_eq!(host.decided.lock().unwrap().len(), 1);
    }

    #[test]
    fn a_settled_message_that_missed_its_edit_gets_it_later() {
        let (bridge, transport, host) = bridge(400.0);
        let look = |seconds: f64, ask: &Session| {
            later(&host, seconds);
            bridge.publish(std::slice::from_ref(ask));
            bridge.sync();
            flush(&bridge);
        };
        let allowed = || {
            calls(&transport, "editMessageText")
                .iter()
                .filter(|b| b["text"].as_str().unwrap().ends_with("<i>✓ Allowed</i>"))
                .count()
        };
        let first = waiting(false);
        look(0.0, &first);
        // The network drops as the tap is answered: the request is, its
        // message isn't edited yet.
        transport
            .edit_fail
            .lock()
            .unwrap()
            .extend([Failure::Network, Failure::Network]);
        tap(&bridge, 555, "Allow", &transport);
        flush(&bridge);
        assert_eq!(host.decided.lock().unwrap().len(), 1);
        assert_eq!(allowed(), 1, "tried once");
        look(1.0, &first);
        assert_eq!(allowed(), 1, "not due yet");
        look(5.0, &first);
        assert_eq!(allowed(), 2, "tried again a little later");
        look(10.0, &first);
        assert_eq!(allowed(), 3, "and once more, when it went");
        assert!(bridge.state.lock().unwrap().settle_retries.is_empty());
        look(60.0, &first);
        assert_eq!(allowed(), 3, "nothing more once it went");
        // A message that never takes its edit is tried a few times, then let be.
        let mut second = waiting(false);
        second.permission.as_mut().unwrap().request_id = "r2".into();
        look(0.0, &second);
        let before = calls(&transport, "editMessageText").len();
        transport
            .edit_fail
            .lock()
            .unwrap()
            .extend(std::iter::repeat_n(Failure::Network, 10));
        tap(&bridge, 555, "Allow", &transport);
        flush(&bridge);
        for _ in 0..6 {
            look(60.0, &second);
        }
        assert_eq!(
            calls(&transport, "editMessageText").len() - before,
            1 + SETTLE_TRIES as usize
        );
        assert!(bridge.state.lock().unwrap().settle_retries.is_empty());
    }

    #[test]
    fn codex_always_allows_the_turn() {
        let (bridge, transport, host) = bridge(400.0);
        bridge.publish(&[waiting(true)]);
        bridge.sync();
        flush(&bridge);
        tap(&bridge, 555, "Always", &transport);
        assert_eq!(host.auto.lock().unwrap().as_slice(), ["s1"]);
        assert_eq!(host.decided.lock().unwrap()[0].2, Decision::Allow);
    }

    #[test]
    fn an_answer_on_the_computer_updates_the_message() {
        let (bridge, transport, _) = bridge(400.0);
        bridge.publish(&[waiting(false)]);
        bridge.sync();
        flush(&bridge);
        let mut answered = waiting(false);
        answered.permission = None;
        bridge.publish(&[answered]);
        bridge.sync();
        flush(&bridge);
        let edits: Vec<Value> = transport
            .calls
            .lock()
            .unwrap()
            .iter()
            .filter(|(m, _)| m == "editMessageText")
            .map(|(_, b)| b.clone())
            .collect();
        assert!(
            edits[0]["text"]
                .as_str()
                .unwrap()
                .contains("<i>Answered on the computer</i>")
        );
        assert_eq!(edits[0]["reply_markup"]["inline_keyboard"], json!([]));
    }

    #[test]
    fn an_answer_from_another_channel_reads_as_from_the_phone() {
        let (bridge, transport, _) = bridge(400.0);
        let asked = waiting(false);
        bridge.publish(std::slice::from_ref(&asked));
        bridge.sync();
        flush(&bridge);
        let mut answered = asked.clone();
        answered.permission = None;
        answered.phone_answers = vec![crate::phone::answers::PhoneAnswer::new(
            asked.permission.as_ref(),
            "r1",
            &Decision::Deny,
            1000.0,
        )];
        bridge.publish(&[answered]);
        bridge.sync();
        flush(&bridge);
        let edits = calls(&transport, "editMessageText");
        assert!(
            text(&edits[0]).contains("<i>✕ Denied</i>"),
            "{}",
            text(&edits[0])
        );
    }

    #[test]
    fn a_turns_last_words_are_only_its_own() {
        use crate::sessions::models::ChatMessage;
        let said = |id: i64, text: &str, at: f64| ChatMessage {
            id,
            role: ChatRole::Assistant,
            text: text.into(),
            images: Vec::new(),
            at,
            ends_turn: true,
        };
        let mut s = working("s1", "web");
        s.chat.push(said(1, "All tests pass.", 2.0));
        s.turn_started = Some(10.0);
        // The turn only ran a command: the words are the turn before's.
        s.last_text = Some("All tests pass.".into());
        s.last_text_at = Some(2.0);
        assert_eq!(final_words(&s), None, "no words of its own");
        // The Stop hook names the same words again before the transcript has them.
        s.last_text_at = Some(12.0);
        assert_eq!(
            final_words(&s),
            Some(("All tests pass.".into(), None)),
            "its own words, not the turn before's entry"
        );
        // Then the transcript catches up.
        s.chat.push(said(2, "All tests pass.", 11.0));
        assert_eq!(final_words(&s), Some(("All tests pass.".into(), Some(2))));
    }

    #[test]
    fn a_look_before_the_sessions_come_takes_nothing_for_news() {
        let (bridge, transport, _) = bridge(400.0);
        // Copying just began (the token was read late): no sessions yet.
        bridge.sync();
        let mut s = working("s1", "web");
        s.phase = crate::sessions::models::SessionPhase::Finished;
        s.turn_completed = true;
        s.turn_ended_at = Some(995.0);
        s.last_text = Some("Done long ago.".into());
        bridge.publish(&[s]);
        bridge.sync();
        flush(&bridge);
        assert!(
            sent_messages(&transport).is_empty(),
            "an end from before is not news"
        );
    }

    #[test]
    fn telegram_lists_the_commands_when_a_linked_phone_starts_again() {
        // The token comes with the bridge.
        let (bridge, transport, _) = bridge(10.0);
        bridge.begin();
        flush(&bridge);
        assert_eq!(calls(&transport, "setMyCommands").len(), 1);
        // The token comes later, read from the secret store.
        let transport = Arc::new(FakeTransport::default());
        let host = Arc::new(FakeHost::default());
        let bridge = Bridge::new(
            host,
            Arc::new(FakeApi(transport.clone())),
            Stored {
                bot: Some("openbar_test_bot".into()),
                link: Some(Link {
                    chat: 555,
                    user: 555,
                    name: "@me".into(),
                }),
                ..Default::default()
            },
            None,
            Settings {
                enabled: true,
                ..Default::default()
            },
        );
        bridge.begin();
        flush(&bridge);
        assert!(
            calls(&transport, "setMyCommands").is_empty(),
            "no token yet"
        );
        bridge.token_loaded(Some(TOKEN.into()));
        bridge.token_loaded(Some("123:other".into()));
        flush(&bridge);
        assert_eq!(calls(&transport, "setMyCommands").len(), 1, "once a run");
        assert_eq!(
            bridge.state.lock().unwrap().token.as_deref(),
            Some(TOKEN),
            "the first token read stays"
        );
        // Unlinked before the store answered: the late read is ignored.
        let (bridge, _, _) = bridge_with(10.0, false);
        bridge.unlink();
        bridge.token_loaded(Some(TOKEN.into()));
        assert!(bridge.state.lock().unwrap().token.is_none());
    }

    #[test]
    fn a_tap_from_an_earlier_run_does_nothing() {
        let (bridge, _, host) = bridge(400.0);
        bridge.publish(&[waiting(false)]);
        bridge.sync();
        bridge.handle(
            &json!({"update_id": 1, "callback_query": {"id": "q", "from": {"id": 555},
            "message": {"message_id": 101, "chat": {"id": 555}}, "data": "zzzzzz:1"}}),
        );
        assert!(host.decided.lock().unwrap().is_empty());
    }

    #[test]
    fn linking_takes_only_the_right_code() {
        let transport = Arc::new(FakeTransport::default());
        let host = Arc::new(FakeHost::default());
        let bridge = Bridge::new(
            host.clone(),
            Arc::new(FakeApi(transport.clone())),
            Stored::default(),
            None,
            Settings::default(),
        );
        bridge.state.lock().unwrap().running = true;
        assert_eq!(
            bridge.use_token("nope").problem.as_deref(),
            Some("invalidToken")
        );
        let status = bridge.use_token(TOKEN);
        assert_eq!(status.bot.as_deref(), Some("openbar_test_bot"));
        let code = status.linking.unwrap().code;
        let message = |text: &str, chat_type: &str| {
            json!({"update_id": 2, "message": {"message_id": 1, "date": 1000,
            "chat": {"id": 777, "type": chat_type}, "from": {"id": 777, "username": "me"}, "text": text}})
        };
        bridge.handle(&message(&format!("/start {code}"), "group"));
        assert!(bridge.status().linked.is_none(), "never from a group");
        bridge.handle(&message("ABCDEFGH", "private"));
        assert!(bridge.status().linked.is_none());
        bridge.handle(&message(&format!("/start {code}"), "private"));
        assert_eq!(bridge.status().linked.as_deref(), Some("@me"));
        assert!(bridge.state.lock().unwrap().active());
        assert_eq!(
            *host.enabled.lock().unwrap(),
            Some(true),
            "Settings shows the switch on"
        );
        flush(&bridge);
        let commands = calls(&transport, "setMyCommands");
        assert_eq!(commands.len(), 1, "the commands are set once linked");
        assert_eq!(commands[0]["commands"], messages::commands());
        assert!(
            sent_messages(&transport)
                .iter()
                .any(|m| text(m).starts_with("<b>Connected to PC.</b>"))
        );
        bridge.unlink();
        assert_eq!(*host.enabled.lock().unwrap(), Some(false));
        assert!(bridge.status().linked.is_none() && bridge.status().bot.is_none());
    }

    fn calls(transport: &FakeTransport, method: &str) -> Vec<Value> {
        transport
            .calls
            .lock()
            .unwrap()
            .iter()
            .filter(|(m, _)| m == method)
            .map(|(_, b)| b.clone())
            .collect()
    }

    fn titles(message: &Value) -> Vec<Vec<String>> {
        message["reply_markup"]["inline_keyboard"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|row| {
                row.as_array()
                    .unwrap()
                    .iter()
                    .map(|b| b["text"].as_str().unwrap().to_owned())
                    .collect()
            })
            .collect()
    }

    fn text(message: &Value) -> &str {
        message["text"].as_str().unwrap_or("")
    }

    /// Time passes.
    fn later(host: &FakeHost, seconds: f64) {
        *host.later.lock().unwrap() += seconds;
    }

    /// Waits for what the bridge does on a thread of its own.
    fn eventually(what: &str, done: impl Fn() -> bool) {
        for _ in 0..300 {
            if done() {
                return;
            }
            thread::sleep(Duration::from_millis(10));
        }
        panic!("never happened: {what}");
    }

    /// The linked person types a message, maybe as a reply.
    fn type_text(bridge: &Bridge, text: &str, reply_to: Option<i64>) {
        let mut message = json!({"message_id": 9, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555}, "text": text});
        if let Some(id) = reply_to {
            message["reply_to_message"] = json!({"message_id": id});
        }
        bridge.handle(&json!({"update_id": 3, "message": message}));
    }

    /// Taps a button of this message.
    fn press_on(bridge: &Bridge, message: &Value, title: &str) {
        let data = message["reply_markup"]["inline_keyboard"]
            .as_array()
            .into_iter()
            .flatten()
            .flat_map(|row| row.as_array().cloned().unwrap_or_default())
            .find(|b| b["text"] == title)
            .unwrap_or_else(|| panic!("no button {title} in {message}"))["callback_data"]
            .clone();
        bridge.handle(
            &json!({"update_id": 1, "callback_query": {"id": "q", "from": {"id": 555},
            "message": {"message_id": 101, "chat": {"id": 555, "type": "private"}}, "data": data}}),
        );
    }

    /// Taps the newest button with this title, on a message sent or edited.
    fn press(bridge: &Bridge, transport: &FakeTransport, title: &str) {
        let message = transport
            .calls
            .lock()
            .unwrap()
            .iter()
            .rev()
            .filter(|(m, _)| m == "sendMessage" || m == "editMessageText")
            .map(|(_, b)| b.clone())
            .find(|b| titles(b).iter().flatten().any(|t| t == title))
            .unwrap_or_else(|| panic!("no button {title}"));
        press_on(bridge, &message, title);
    }

    fn tap_answered(transport: &FakeTransport, words: &str) -> bool {
        calls(transport, "answerCallbackQuery")
            .iter()
            .any(|b| b["text"] == words)
    }

    /// A session at work that takes replies and can be stopped.
    fn working(id: &str, project: &str) -> Session {
        let mut s = crate::sessions::sample::waiting(1, "/w", 0.0);
        s.id = id.into();
        s.project = project.into();
        s.name = project.into();
        s.via = None;
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.phase_since = 990.0;
        s.turn_started = Some(990.0);
        s.permission = None;
        s.accepts_replies = true;
        s.can_stop = true;
        s
    }

    fn card_of(bridge: &Bridge, session: &str) -> i64 {
        bridge.state.lock().unwrap().cards[session].message.unwrap()
    }

    #[test]
    fn a_card_starts_silently_when_away_and_follows_the_session() {
        let (bridge, transport, host) = bridge_with(400.0, true);
        let mut s = working("s1", "web");
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 1);
        assert_eq!(sent[0]["disable_notification"], json!(true), "silent");
        assert_eq!(
            text(&sent[0]),
            "<b>Claude Code</b> · web\n\n<b>Working</b> · since 00:16\n\n<i>Live · updated 00:16</i>"
        );
        assert_eq!(titles(&sent[0]), [["Write to this session", "Stop"]]);
        let card = card_of(&bridge, "s1");
        // Nothing changed: nothing is edited.
        later(&host, 1.0);
        bridge.sync();
        flush(&bridge);
        assert!(calls(&transport, "editMessageText").is_empty());
        // A change within four seconds of the last edit waits for the look then.
        s.last_text = Some("Reading the tests".into());
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        assert!(calls(&transport, "editMessageText").is_empty());
        assert_eq!(bridge.state.lock().unwrap().resync_at, Some(1004.0));
        s.phase = crate::sessions::models::SessionPhase::RunningTool;
        s.current_tool = Some(crate::sessions::models::ToolUse::new(
            "t",
            "Bash",
            Some("bun test".into()),
            1001.0,
        ));
        bridge.publish(&[s.clone()]);
        later(&host, 1.0);
        bridge.sync();
        flush(&bridge);
        assert!(calls(&transport, "editMessageText").is_empty());
        later(&host, 3.0);
        bridge.sync();
        flush(&bridge);
        let edits = calls(&transport, "editMessageText");
        assert_eq!(edits.len(), 1, "both changes in one edit");
        assert_eq!(edits[0]["message_id"], json!(card));
        assert_eq!(
            text(&edits[0]),
            "<b>Claude Code</b> · web\n\n<b>Running</b> · since 00:16\nBash: bun test\n\n<blockquote>Reading the tests</blockquote>\n\n<i>Live · updated 00:16</i>"
        );
        assert_eq!(titles(&edits[0]), [["Write to this session", "Stop"]]);
        // Its Stop stops the session's turn.
        press(&bridge, &transport, "Stop");
        eventually("stopped", || {
            host.stopped.lock().unwrap().as_slice() == ["s1"]
                && sent_messages(&transport)
                    .iter()
                    .any(|m| text(m) == "Stopped web’s turn.")
        });
        // A session muted since keeps its card as it was.
        s.quiet = Some(crate::sessions::quiet::Quiet {
            mode: crate::sessions::quiet::Mode::Mute,
            by_folder: false,
        });
        s.last_text = Some("Muted now".into());
        bridge.publish(&[s.clone()]);
        later(&host, 10.0);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "editMessageText").len(), 1);
    }

    #[test]
    fn a_card_telegram_refuses_is_not_started_again_and_again() {
        let (bridge, transport, host) = bridge_with(400.0, true);
        *transport.refuse.lock().unwrap() = Some("Forbidden: bot was blocked by the user".into());
        let mut s = working("s1", "web");
        for step in 0..4 {
            s.last_text = Some(format!("Step {step}"));
            bridge.publish(&[s.clone()]);
            later(&host, 5.0);
            bridge.sync();
            flush(&bridge);
        }
        assert_eq!(sent_messages(&transport).len(), 1, "tried once this turn");
        assert!(calls(&transport, "editMessageText").is_empty());
        assert_eq!(bridge.status().problem.as_deref(), Some("blocked"));
        // Unblocked: the next turn has its card, and the problem clears.
        *transport.refuse.lock().unwrap() = None;
        s.turn_started = Some(1100.0);
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(sent_messages(&transport).len(), 2);
        assert!(bridge.state.lock().unwrap().cards["s1"].message.is_some());
        assert_eq!(bridge.status().problem, None);
    }

    #[test]
    fn a_card_pauses_while_the_person_is_back() {
        let (bridge, transport, host) = bridge_with(400.0, true);
        let mut s = working("s1", "web");
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        // Back at the computer: the card says so at once, without Stop.
        *host.idle.lock().unwrap() = 10.0;
        later(&host, 1.0);
        bridge.sync();
        flush(&bridge);
        let edits = calls(&transport, "editMessageText");
        assert_eq!(edits.len(), 1);
        assert!(
            text(&edits[0]).ends_with("<i>Paused while you’re at the computer · 00:16</i>"),
            "{}",
            text(&edits[0])
        );
        assert_eq!(titles(&edits[0]), [["Write to this session"]]);
        // It stays as it was while the person is here.
        s.last_text = Some("More words".into());
        bridge.publish(&[s.clone()]);
        later(&host, 5.0);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "editMessageText").len(), 1);
        // Away again, it goes on.
        *host.idle.lock().unwrap() = 400.0;
        later(&host, 5.0);
        bridge.sync();
        flush(&bridge);
        let edits = calls(&transport, "editMessageText");
        assert_eq!(edits.len(), 2);
        assert!(text(&edits[1]).contains("<blockquote>More words</blockquote>"));
        assert!(text(&edits[1]).contains("<i>Live · updated"));
        assert_eq!(sent_messages(&transport).len(), 1, "the same card");
    }

    #[test]
    fn a_card_gives_way_to_the_message_about_its_turns_end() {
        let (bridge, transport, host) = bridge_with(400.0, true);
        let mut s = working("s1", "web");
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        let card = card_of(&bridge, "s1");
        later(&host, 2.0);
        s.phase = crate::sessions::models::SessionPhase::Finished;
        s.turn_completed = true;
        s.turn_ended_at = Some(1001.0);
        s.last_text = Some("All done.".into());
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        let deleted = calls(&transport, "deleteMessage");
        assert_eq!(deleted.len(), 1);
        assert_eq!(deleted[0]["message_id"], json!(card));
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 2);
        assert!(text(&sent[1]).contains("Finished."));
        assert!(calls(&transport, "editMessageText").is_empty());
        let methods: Vec<String> = transport
            .calls
            .lock()
            .unwrap()
            .iter()
            .map(|(m, _)| m.clone())
            .collect();
        let gone = methods.iter().position(|m| m == "deleteMessage").unwrap();
        let end = methods.iter().rposition(|m| m == "sendMessage").unwrap();
        assert!(gone < end, "the card goes first: {methods:?}");
        // A next turn starts a new card.
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.turn_started = Some(1010.0);
        s.turn_completed = false;
        later(&host, 10.0);
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(sent_messages(&transport).len(), 3);
        assert_ne!(card_of(&bridge, "s1"), card);
    }

    #[test]
    fn a_card_ends_with_its_turn_when_no_message_says_so() {
        let (bridge, transport, host) = bridge_with(400.0, true);
        bridge.state.lock().unwrap().settings.events = messages::Event::requests();
        let mut s = working("s1", "web");
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        later(&host, 1.0);
        s.phase = crate::sessions::models::SessionPhase::Finished;
        s.turn_completed = true;
        s.turn_ended_at = Some(1001.0);
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        let edits = calls(&transport, "editMessageText");
        assert_eq!(edits.len(), 1, "the last edit goes at once");
        assert!(text(&edits[0]).ends_with("<i>Turn ended · 00:16</i>"));
        assert_eq!(titles(&edits[0]), [["Write to this session"]]);
        // The session goes away: a card that ended stays as it was.
        bridge.publish(&[]);
        later(&host, 5.0);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "editMessageText").len(), 1);
        assert!(bridge.state.lock().unwrap().cards.is_empty());
    }

    #[test]
    fn a_card_says_when_its_session_is_gone() {
        let (bridge, transport, host) = bridge_with(400.0, true);
        bridge.publish(&[working("s1", "web")]);
        bridge.sync();
        flush(&bridge);
        bridge.publish(&[]);
        later(&host, 1.0);
        bridge.sync();
        flush(&bridge);
        let edits = calls(&transport, "editMessageText");
        assert_eq!(edits.len(), 1);
        assert_eq!(
            text(&edits[0]),
            "<b>Claude Code</b> · web\n\n<b>Working</b> · since 00:16\n\n<i>Session closed · 00:16</i>"
        );
        assert!(titles(&edits[0]).is_empty());
    }

    #[test]
    fn write_sends_the_next_messages_to_that_session() {
        let (bridge, transport, host) = bridge_with(400.0, true);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        bridge.sync();
        flush(&bridge);
        let api = sent_messages(&transport)
            .into_iter()
            .find(|m| text(m).contains("· api"))
            .unwrap();
        press_on(&bridge, &api, "Write to this session");
        flush(&bridge);
        let asked = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(
            text(&asked),
            "Writing to <b>api</b>. Send your message; the next ones go there too until you pick another session."
        );
        assert_eq!(asked["reply_markup"]["force_reply"], json!(true));
        type_text(&bridge, "run the tests", None);
        eventually("reaches api", || {
            host.replied.lock().unwrap().as_slice()
                == [("s2".to_owned(), "run the tests".to_owned())]
        });
        type_text(&bridge, "and lint", None);
        eventually("so does the next", || {
            host.replied.lock().unwrap().as_slice()
                == [
                    ("s2".to_owned(), "run the tests".to_owned()),
                    ("s2".to_owned(), "and lint".to_owned()),
                ]
        });
        eventually("told so", || {
            sent_messages(&transport)
                .iter()
                .filter(|m| text(m) == "Sent to api.")
                .count()
                == 2
        });
    }

    #[test]
    fn a_message_two_sessions_could_take_asks_which() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        type_text(&bridge, "hello", None);
        flush(&bridge);
        let asked = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&asked), "Which session is this for?");
        assert_eq!(
            titles(&asked),
            [["Claude Code · web"], ["Claude Code · api"]]
        );
        assert!(host.replied.lock().unwrap().is_empty(), "the text waits");
        press(&bridge, &transport, "Claude Code · api");
        eventually("delivered", || {
            host.replied.lock().unwrap().as_slice() == [("s2".to_owned(), "hello".to_owned())]
        });
        // The next message goes there too.
        type_text(&bridge, "more", None);
        eventually("followed", || host.replied.lock().unwrap().len() == 2);
        assert_eq!(host.replied.lock().unwrap()[1].0, "s2");
        // The text went once.
        press(&bridge, &transport, "Claude Code · web");
        eventually("settled", || tap_answered(&transport, messages::SETTLED));
        assert_eq!(host.replied.lock().unwrap().len(), 2);
        eventually("told so", || {
            sent_messages(&transport)
                .iter()
                .filter(|m| text(m) == "Sent to api.")
                .count()
                == 2
        });
        // With none to take it, it says so.
        bridge.publish(&[]);
        type_text(&bridge, "anyone?", None);
        flush(&bridge);
        assert_eq!(
            text(sent_messages(&transport).last().unwrap()),
            messages::NO_SESSION
        );
    }

    #[test]
    fn sessions_lists_what_runs() {
        let (bridge, transport, host) = bridge(10.0);
        let mut api = working("s2", "api");
        api.phase = crate::sessions::models::SessionPhase::Idle;
        api.can_stop = false;
        let mut hidden = working("s3", "secret");
        hidden.quiet = Some(crate::sessions::quiet::Quiet {
            mode: crate::sessions::quiet::Mode::Hide,
            by_folder: true,
        });
        bridge.publish(&[working("s1", "web"), api, hidden]);
        type_text(&bridge, "/sessions", None);
        flush(&bridge);
        let list = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(
            text(&list),
            "<b>Sessions on PC</b>\n1. <b>Claude Code</b> · web — Working\n2. <b>Claude Code</b> · api — Idle"
        );
        assert_eq!(
            titles(&list),
            [vec!["1. Write", "1. Stop"], vec!["2. Write"]]
        );
        press(&bridge, &transport, "1. Stop");
        eventually("stopped", || {
            host.stopped.lock().unwrap().as_slice() == ["s1"]
                && sent_messages(&transport)
                    .iter()
                    .any(|m| text(m) == "Stopped web’s turn.")
        });
        // /help, and anything it doesn't know, says what the bot does.
        type_text(&bridge, "/help", None);
        type_text(&bridge, "/what@openbar_test_bot", None);
        flush(&bridge);
        let sent = sent_messages(&transport);
        assert_eq!(text(&sent[sent.len() - 2]), messages::HELP);
        assert_eq!(text(&sent[sent.len() - 1]), messages::HELP);
    }

    #[test]
    fn new_starts_a_session_from_the_phone() {
        let (bridge, transport, host) = bridge(10.0);
        *host.folders.lock().unwrap() = vec![
            RecentFolder {
                path: "C:\\p\\web".into(),
                name: "web".into(),
                config_home: Some("C:\\h\\.claude".into()),
                used: Some(5.0),
            },
            RecentFolder {
                path: "C:\\p\\api".into(),
                name: "api".into(),
                config_home: None,
                used: Some(9.0),
            },
        ];
        *host.agents.lock().unwrap() = vec![Provider::Claude, Provider::Codex, Provider::Gemini];
        type_text(&bridge, "/new", None);
        flush(&bridge);
        let asked = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&asked), messages::NEW_WHERE);
        assert_eq!(titles(&asked), [["api"], ["web"]], "the latest first");
        press(&bridge, &transport, "web");
        flush(&bridge);
        let asked = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&asked), "Which agent, in <b>web</b>?");
        assert_eq!(
            titles(&asked),
            [vec!["Claude Code", "Codex"], vec!["Gemini CLI"]]
        );
        press(&bridge, &transport, "Codex");
        flush(&bridge);
        let asked = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(
            text(&asked),
            "Send the prompt for <b>Codex</b> in <b>web</b>."
        );
        assert_eq!(asked["reply_markup"]["force_reply"], json!(true));
        let prompt = bridge
            .state
            .lock()
            .unwrap()
            .starting
            .as_ref()
            .and_then(|s| s.prompt)
            .unwrap();
        type_text(&bridge, "add a readme", Some(prompt));
        eventually("started", || {
            host.started.lock().unwrap().as_slice()
                == [(
                    "C:\\p\\web".to_owned(),
                    Provider::Codex,
                    "add a readme".to_owned(),
                    None,
                    None,
                )]
        });
        eventually("told so", || {
            sent_messages(&transport).iter().any(|m| {
                text(m)
                    == "Started <b>Codex</b> in <b>web</b>. Its card shows up here once it’s running."
            })
        });
        assert!(bridge.state.lock().unwrap().starting.is_none());
        // With no folder to offer, it says so.
        host.folders.lock().unwrap().clear();
        type_text(&bridge, "/new", None);
        flush(&bridge);
        assert_eq!(
            text(sent_messages(&transport).last().unwrap()),
            messages::NEW_NO_FOLDERS
        );
    }

    /// /new up to its prompt, with Claude Code on Opus 5.5 and high effort in
    /// `web`: the message asking for the prompt.
    fn asked_for_a_prompt(bridge: &Bridge, transport: &Arc<FakeTransport>, host: &FakeHost) -> i64 {
        *host.folders.lock().unwrap() = vec![RecentFolder {
            path: "/p/web".into(),
            name: "web".into(),
            config_home: None,
            used: Some(5.0),
        }];
        *host.agents.lock().unwrap() = vec![Provider::Claude];
        host.models
            .lock()
            .unwrap()
            .insert(Provider::Claude, claude_listed());
        type_text(bridge, "/new", None);
        for title in ["web", "Claude Code", "Opus 5.5", "High"] {
            flush(bridge);
            // What was picked last time is marked.
            let last = sent_messages(transport).last().cloned().unwrap();
            let marked = format!("✓ {title}");
            let again = titles(&last).iter().flatten().any(|t| *t == marked);
            press_on(bridge, &last, if again { &marked } else { title });
        }
        flush(bridge);
        let asked = |state: &State| state.starting.as_ref().and_then(|s| s.prompt);
        eventually("asked for the prompt", || {
            asked(&bridge.state.lock().unwrap()).is_some()
        });
        asked(&bridge.state.lock().unwrap()).unwrap()
    }

    /// A photo from the linked person, maybe with words, maybe as a reply.
    fn photo(file: &str, caption: Option<&str>, reply_to: Option<i64>) -> Value {
        let mut message = json!({"message_id": 9, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
            "photo": [{"file_id": file, "width": 10, "height": 10}]});
        if let Some(caption) = caption {
            message["caption"] = json!(caption);
        }
        if let Some(id) = reply_to {
            message["reply_to_message"] = json!({"message_id": id});
        }
        json!({"update_id": 7, "message": message})
    }

    /// A new session's prompt can be a picture, with words or without (#597).
    #[test]
    fn a_new_sessions_prompt_can_be_pictures() {
        let (bridge, transport, host) = bridge(10.0);
        // A session is open: the picture is the new one's all the same.
        bridge.publish(&[working("s1", "api")]);
        let started = |words: &str| {
            (
                "/p/web".to_owned(),
                Provider::Claude,
                words.to_owned(),
                Some("opus".to_owned()),
                Some("high".to_owned()),
            )
        };
        // With words, as a reply to the message that asked.
        let asked = asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&photo("a", Some("what’s wrong here?"), Some(asked)));
        eventually("started", || host.started.lock().unwrap().len() == 1);
        assert_eq!(
            host.started.lock().unwrap()[0],
            started("what’s wrong here?")
        );
        assert_eq!(host.first_pictures.lock().unwrap()[0], ["/tmp/phone-1.jpg"]);
        assert!(bridge.state.lock().unwrap().starting.is_none());
        // Alone, not as a reply: it waits a moment for words, then starts it.
        asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&photo("b", None, None));
        eventually("started", || host.started.lock().unwrap().len() == 2);
        assert_eq!(host.started.lock().unwrap()[1], started(""));
        assert_eq!(host.first_pictures.lock().unwrap()[1], ["/tmp/phone-2.jpg"]);
        // Alone, and its words right after: one prompt.
        let asked = asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&photo("c", None, Some(asked)));
        type_text(&bridge, "make it blue", None);
        eventually("started", || host.started.lock().unwrap().len() == 3);
        assert_eq!(host.started.lock().unwrap()[2], started("make it blue"));
        assert_eq!(host.first_pictures.lock().unwrap()[2].len(), 1);
        // Several together.
        asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&album_photo(1, "g1", "d", Some("compare these")));
        bridge.handle(&album_photo(2, "g1", "e", None));
        eventually("started", || host.started.lock().unwrap().len() == 4);
        assert_eq!(host.started.lock().unwrap()[3], started("compare these"));
        assert_eq!(host.first_pictures.lock().unwrap()[3].len(), 2);
        thread::sleep(HOLD_WAIT * 2);
        assert_eq!(host.started.lock().unwrap().len(), 4, "each once");
        assert!(
            host.replied.lock().unwrap().is_empty(),
            "nothing to the open session"
        );
        assert!(
            sent_messages(&transport)
                .iter()
                .all(|m| text(m) != messages::EARLIER_RUN && text(m) != messages::UNKNOWN_REPLY)
        );
    }

    /// A picture that can't be fetched: the words start the session alone;
    /// with none, nothing starts and the prompt is still waited for.
    #[test]
    fn a_new_sessions_lost_picture_can_be_sent_again() {
        let (bridge, transport, host) = bridge(10.0);
        let said = |words: &str| {
            sent_messages(&transport)
                .iter()
                .filter(|m| text(m) == words)
                .count()
        };
        transport.missing.lock().unwrap().insert("lost".into());
        let asked = asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&photo("lost", None, Some(asked)));
        eventually("said so", || said(messages::PICTURE_FAILED) == 1);
        assert!(host.started.lock().unwrap().is_empty());
        // Sent again, it starts with the model and effort picked before.
        bridge.handle(&photo("a", Some("fix it"), None));
        eventually("started", || host.started.lock().unwrap().len() == 1);
        let (_, _, words, model, effort) = host.started.lock().unwrap()[0].clone();
        assert_eq!(
            (words.as_str(), model.as_deref(), effort.as_deref()),
            ("fix it", Some("opus"), Some("high"))
        );
        // The words that came with a lost one still start it.
        let asked = asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&photo("lost", Some("and this"), Some(asked)));
        eventually("started", || host.started.lock().unwrap().len() == 2);
        assert_eq!(host.started.lock().unwrap()[1].2, "and this");
        assert!(host.first_pictures.lock().unwrap()[1].is_empty());
        assert_eq!(said(messages::PICTURE_FAILED), 2);
        // Another /new came while the lost one was fetched: that one stands.
        let asked = asked_for_a_prompt(&bridge, &transport, &host);
        let old = bridge.state.lock().unwrap().starting.clone().unwrap();
        let next = asked_for_a_prompt(&bridge, &transport, &host);
        assert_ne!(asked, next);
        let link = bridge.state.lock().unwrap().link.clone();
        let round = bridge.state.lock().unwrap().asked;
        let back = |state: &mut State, _: f64| state.starting = Some(old.clone());
        bridge.await_prompt_again(&link, round, back);
        let waiting = |bridge: &Bridge| {
            let state = bridge.state.lock().unwrap();
            state.starting.as_ref().and_then(|s| s.prompt)
        };
        assert_eq!(waiting(&bridge), Some(next));
        // Nor does one from before the last /new, whose folder isn't picked yet.
        bridge.state.lock().unwrap().starting = None;
        bridge.await_prompt_again(&link, round - 1, back);
        assert_eq!(waiting(&bridge), None);
        bridge.await_prompt_again(&link, round, back);
        assert_eq!(waiting(&bridge), Some(asked));
        // Nor once the phone was unlinked.
        bridge.unlink();
        bridge.await_prompt_again(&link, round, back);
        assert_eq!(waiting(&bridge), None);
    }

    /// Words right after photos sent without any are about them, typed or
    /// spoken, for one photo or several (#597).
    #[test]
    fn a_new_sessions_pictures_wait_for_their_words() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.publish(&[working("s1", "api")]);
        let started = |at: usize| host.started.lock().unwrap()[at].2.clone();
        let pictures = |at: usize| host.first_pictures.lock().unwrap()[at].len();
        // Several photos, then words.
        asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&album_photo(1, "g1", "a", None));
        bridge.handle(&album_photo(2, "g1", "b", None));
        type_text(&bridge, "compare these", None);
        eventually("started", || host.started.lock().unwrap().len() == 1);
        assert_eq!((started(0).as_str(), pictures(0)), ("compare these", 2));
        // Several with a caption, then more words: the caption is the prompt.
        asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&album_photo(3, "g2", "c", Some("and these")));
        bridge.handle(&album_photo(4, "g2", "d", None));
        type_text(&bridge, "for the session", None);
        eventually("started", || host.started.lock().unwrap().len() == 2);
        assert_eq!((started(1).as_str(), pictures(1)), ("and these", 2));
        eventually("the rest to the open session", || {
            host.replied.lock().unwrap().len() == 1
        });
        // A photo, then a voice note.
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v1".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok("make it blue".into()));
        asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&photo("e", None, None));
        bridge.handle(&voice_note("v1", 2, None, None));
        eventually("started", || host.started.lock().unwrap().len() == 3);
        assert_eq!((started(2).as_str(), pictures(2)), ("make it blue", 1));
        // A voice note with no words in it: the photo still starts it.
        *host.heard.lock().unwrap() = Some(Ok(String::new()));
        asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&photo("f", None, None));
        bridge.handle(&voice_note("v1", 2, None, None));
        eventually("started", || host.started.lock().unwrap().len() == 4);
        assert_eq!((started(3).as_str(), pictures(3)), ("", 1));
        // One of several is lost: it starts with the rest, and says so.
        transport.missing.lock().unwrap().insert("lost".into());
        asked_for_a_prompt(&bridge, &transport, &host);
        bridge.handle(&album_photo(5, "g3", "g", Some("look")));
        bridge.handle(&album_photo(6, "g3", "lost", None));
        eventually("started", || host.started.lock().unwrap().len() == 5);
        assert_eq!((started(4).as_str(), pictures(4)), ("look", 1));
        assert!(
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == messages::PICTURES_MISSING)
        );
        thread::sleep(HOLD_WAIT * 2);
        assert_eq!(host.started.lock().unwrap().len(), 5, "each once");
        assert_eq!(host.replied.lock().unwrap().len(), 1);
    }

    /// A reply to a message about no session: said as it is, not as a
    /// stale button (#597).
    #[test]
    fn a_reply_to_a_spent_prompt_says_what_is_wrong() {
        let (bridge, transport, host) = bridge(10.0);
        let asked = asked_for_a_prompt(&bridge, &transport, &host);
        type_text(&bridge, "go", Some(asked));
        eventually("started", || host.started.lock().unwrap().len() == 1);
        for update in [
            photo("a", Some("and this"), Some(asked)),
            json!({"update_id": 8, "message": {"message_id": 10, "date": 1000,
                "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
                "text": "and that", "reply_to_message": {"message_id": asked}}}),
        ] {
            let before = sent_messages(&transport).len();
            bridge.handle(&update);
            eventually("answered", || {
                flush(&bridge);
                sent_messages(&transport)[before..]
                    .iter()
                    .any(|m| text(m) == messages::UNKNOWN_REPLY)
            });
        }
        assert_eq!(host.started.lock().unwrap().len(), 1);
        assert!(
            sent_messages(&transport)
                .iter()
                .all(|m| text(m) != messages::EARLIER_RUN)
        );
    }

    fn listed(id: Option<&str>, name: &str, levels: &[&str], own: Option<&str>) -> NewSessionModel {
        NewSessionModel {
            id: id.map(str::to_owned),
            name: name.into(),
            detail: id.is_none().then(|| "Opus 5.5".to_owned()),
            efforts: levels
                .iter()
                .map(|l| crate::sessions::background::NewSessionEffort {
                    id: (*l).into(),
                    name: crate::sessions::background::effort_name(l),
                    detail: None,
                })
                .collect(),
            default_effort: own.map(str::to_owned),
        }
    }

    fn claude_listed() -> Vec<NewSessionModel> {
        vec![
            listed(None, "", &["low", "high"], Some("high")),
            listed(
                Some("opus"),
                "Opus 5.5",
                &["low", "high", "max"],
                Some("high"),
            ),
            listed(Some("haiku"), "Haiku 5.5", &[], None),
        ]
    }

    /// New session asks for the model and its effort (#497), starts with
    /// them, and offers them first the next time.
    #[test]
    fn new_asks_for_the_model_and_its_effort() {
        let (bridge, transport, host) = bridge(10.0);
        *host.folders.lock().unwrap() = vec![RecentFolder {
            path: "C:\\p\\web".into(),
            name: "web".into(),
            config_home: None,
            used: Some(5.0),
        }];
        *host.agents.lock().unwrap() = vec![Provider::Claude, Provider::Gemini];
        host.models
            .lock()
            .unwrap()
            .insert(Provider::Claude, claude_listed());
        let last = || sent_messages(&transport).last().cloned().unwrap();
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        assert_eq!(text(&last()), "Which model for <b>Claude Code</b>?");
        assert_eq!(
            titles(&last()),
            [vec!["Default (Opus 5.5)", "Opus 5.5"], vec!["Haiku 5.5"]]
        );
        press(&bridge, &transport, "Opus 5.5");
        flush(&bridge);
        assert_eq!(text(&last()), "Which effort for <b>Opus 5.5</b>?");
        assert_eq!(
            titles(&last()),
            [vec!["Default (High)", "Low"], vec!["High", "Max"]]
        );
        press(&bridge, &transport, "Max");
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "Send the prompt for <b>Claude Code · Opus 5.5 · Max</b> in <b>web</b>."
        );
        let prompt = || {
            bridge
                .state
                .lock()
                .unwrap()
                .starting
                .as_ref()
                .and_then(|s| s.prompt)
                .unwrap()
        };
        type_text(&bridge, "fix the build", Some(prompt()));
        eventually("started with the picks", || {
            host.started.lock().unwrap().last()
                == Some(&(
                    "C:\\p\\web".to_owned(),
                    Provider::Claude,
                    "fix the build".to_owned(),
                    Some("opus".to_owned()),
                    Some("max".to_owned()),
                ))
        });
        // Kept once it started, as the Mac keeps them.
        eventually("the picks kept", || {
            host.saved.lock().unwrap().as_ref().is_some_and(|saved| {
                saved
                    .picks
                    .models
                    .get("claude|C:\\p\\web")
                    .map(String::as_str)
                    == Some("opus")
                    && saved.picks.efforts.get("claude|opus|").map(String::as_str) == Some("max")
            })
        });
        // The next time, the picks come first, marked.
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        assert_eq!(
            titles(&last()),
            [vec!["✓ Opus 5.5", "Default (Opus 5.5)"], vec!["Haiku 5.5"]]
        );
        press(&bridge, &transport, "✓ Opus 5.5");
        flush(&bridge);
        assert_eq!(titles(&last())[0][0], "✓ Max");
        // A model that takes no effort goes straight to the prompt.
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        press(&bridge, &transport, "Haiku 5.5");
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "Send the prompt for <b>Claude Code · Haiku 5.5</b> in <b>web</b>."
        );
        type_text(&bridge, "tidy up", Some(prompt()));
        eventually("started with no effort", || {
            host.started
                .lock()
                .unwrap()
                .last()
                .map(|s| (s.3.clone(), s.4.clone()))
                == Some((Some("haiku".to_owned()), None))
        });
        // The default model is no id: the agent's own.
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        press(&bridge, &transport, "Default (Opus 5.5)");
        flush(&bridge);
        press(&bridge, &transport, "Default (High)");
        flush(&bridge);
        type_text(&bridge, "go", Some(prompt()));
        eventually("started with the defaults", || {
            host.started
                .lock()
                .unwrap()
                .last()
                .map(|s| (s.3.clone(), s.4.clone()))
                == Some((None, None))
        });
        // An agent with no models asks for the prompt at once.
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Gemini CLI");
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "Send the prompt for <b>Gemini CLI</b> in <b>web</b>."
        );
        // A start that fails keeps nothing.
        *host.start_fails.lock().unwrap() = Some("notTrusted".into());
        *host.saved.lock().unwrap() = None;
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        press(&bridge, &transport, "Haiku 5.5");
        flush(&bridge);
        type_text(&bridge, "try", Some(prompt()));
        eventually("refused", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m).starts_with("Couldn’t start it"))
        });
        assert!(
            host.saved.lock().unwrap().is_none(),
            "no picks kept for a start that failed"
        );
        // Unlinking forgets them: a link made again starts with none.
        bridge.unlink();
        let state = bridge.state.lock().unwrap();
        assert_eq!(state.picks, Picks::default());
        assert!(state.choosing.is_none() && state.new_steps.model.is_none());
    }

    /// An Unlink while New session starts keeps none of its picks (#497).
    #[test]
    fn an_unlink_during_a_start_keeps_no_picks() {
        let (bridge, transport, host) = bridge(10.0);
        *host.folders.lock().unwrap() = vec![RecentFolder {
            path: "/p/web".into(),
            name: "web".into(),
            config_home: None,
            used: Some(5.0),
        }];
        *host.agents.lock().unwrap() = vec![Provider::Claude];
        host.models
            .lock()
            .unwrap()
            .insert(Provider::Claude, claude_listed());
        *host.start_takes.lock().unwrap() = Duration::from_millis(300);
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        press(&bridge, &transport, "Haiku 5.5");
        flush(&bridge);
        let prompt = bridge
            .state
            .lock()
            .unwrap()
            .starting
            .as_ref()
            .and_then(|s| s.prompt)
            .unwrap();
        type_text(&bridge, "go", Some(prompt));
        eventually("starting", || host.started.lock().unwrap().len() == 1);
        bridge.unlink();
        thread::sleep(Duration::from_millis(600));
        assert_eq!(bridge.state.lock().unwrap().picks, Picks::default());
        assert_eq!(
            host.saved.lock().unwrap().as_ref().map(|s| s.picks.clone()),
            Some(Picks::default()),
            "nothing written back after the Unlink"
        );
    }

    /// A tap on an older step's button (another agent's list, an earlier
    /// /new) picks nothing (#497).
    #[test]
    fn a_new_sessions_older_buttons_pick_nothing() {
        let (bridge, transport, host) = bridge(10.0);
        *host.folders.lock().unwrap() = vec![RecentFolder {
            path: "/p/web".into(),
            name: "web".into(),
            config_home: None,
            used: Some(5.0),
        }];
        *host.agents.lock().unwrap() = vec![Provider::Claude, Provider::Codex];
        host.models
            .lock()
            .unwrap()
            .insert(Provider::Claude, claude_listed());
        host.models.lock().unwrap().insert(
            Provider::Codex,
            vec![
                listed(None, "", &[], None),
                listed(Some("gpt-5.5"), "GPT-5.5", &[], None),
            ],
        );
        let last = || sent_messages(&transport).last().cloned().unwrap();
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        let claude = last();
        press(&bridge, &transport, "Codex");
        flush(&bridge);
        assert_eq!(text(&last()), "Which model for <b>Codex</b>?");
        press_on(&bridge, &claude, "Haiku 5.5");
        eventually("settled", || tap_answered(&transport, messages::SETTLED));
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "Which model for <b>Codex</b>?",
            "nothing picked from the other agent's list"
        );
        press(&bridge, &transport, "GPT-5.5");
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "Send the prompt for <b>Codex · GPT-5.5</b> in <b>web</b>."
        );
        // A second tap on the same step, and an earlier /new's buttons, pick nothing.
        let codex = sent_messages(&transport)
            .iter()
            .rev()
            .find(|m| text(m) == "Which model for <b>Codex</b>?")
            .cloned()
            .unwrap();
        let settled = || {
            calls(&transport, "answerCallbackQuery")
                .iter()
                .filter(|b| b["text"] == messages::SETTLED)
                .count()
        };
        press_on(&bridge, &codex, "Default (Opus 5.5)");
        eventually("settled again", || settled() == 2);
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press_on(&bridge, &codex, "GPT-5.5");
        eventually("an earlier /new's", || settled() == 3);
    }

    /// /mode in a session's thread (#497): the modes it can take as buttons,
    /// the pick switches it, an older message's buttons answer nothing, a
    /// session at work or one that can't says so, and outside a thread it
    /// says where to write it.
    #[test]
    fn mode_switches_the_session_of_its_thread() {
        let (bridge, transport, host) = threaded(false);
        let mut codex = working("s2", "api");
        codex.provider = Provider::Codex;
        bridge.publish(&[
            working("s1", "web"),
            codex,
            working("s3", "cli"),
            working("s4", "ide"),
        ]);
        {
            let mut state = bridge.state.lock().unwrap();
            state.topics.insert("s1".into(), topic(71, "web"));
            state.topics.insert("s2".into(), topic(72, "api"));
            state.topics.insert("s3".into(), topic(73, "cli"));
            state.topics.insert("s4".into(), topic(74, "ide"));
        }
        {
            let mut changes = host.mode_changes.lock().unwrap();
            changes.insert("s1".into(), ModeChange::Claude { cycles: true });
            changes.insert("s2".into(), ModeChange::Codex);
            changes.insert("s4".into(), ModeChange::Claude { cycles: false });
        }
        let last = || sent_messages(&transport).last().cloned().unwrap();
        bridge.handle(&in_thread("/mode", 71));
        flush(&bridge);
        assert_eq!(text(&last()), "Which mode for <b>web</b>?");
        assert_eq!(thread_in(&last()), Some(71));
        assert_eq!(
            titles(&last()),
            [vec!["Default", "Accept edits"], vec!["Plan"]]
        );
        press(&bridge, &transport, "Accept edits");
        eventually("switched", || {
            host.modes_set.lock().unwrap().as_slice()
                == [("s1".to_owned(), control::Mode::AcceptEdits)]
        });
        eventually("told so", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "web is in <b>Accept edits</b> mode now.")
        });
        // The same buttons, once picked, answer nothing.
        press(&bridge, &transport, "Plan");
        eventually("settled", || tap_answered(&transport, messages::SETTLED));
        assert_eq!(host.modes_set.lock().unwrap().len(), 1);
        // Codex: its two, from its next turn.
        bridge.handle(&in_thread("/mode", 72));
        flush(&bridge);
        assert_eq!(titles(&last()), [vec!["Default", "Auto-accept"]]);
        // A newer /mode makes the older buttons answer nothing.
        let older = last();
        bridge.handle(&in_thread("/mode", 71));
        flush(&bridge);
        press_on(&bridge, &older, "Default");
        eventually("an older /mode's", || {
            tap_answered(&transport, messages::SETTLED)
        });
        assert_eq!(host.modes_set.lock().unwrap().len(), 1);
        bridge.handle(&in_thread("/mode", 72));
        flush(&bridge);
        press(&bridge, &transport, "Default");
        eventually("Codex told so", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "api goes on in <b>Default</b> mode from its next turn.")
        });
        // A terminal that takes no Shift+Tab: Plan alone.
        bridge.handle(&in_thread("/mode", 74));
        flush(&bridge);
        assert_eq!(titles(&last()), [vec!["Plan"]]);
        // A session whose mode can't change.
        bridge.handle(&in_thread("/mode", 73));
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "The mode of cli can’t be changed from the phone."
        );
        assert!(titles(&last()).is_empty());
        // At work, Claude Code says so before any button.
        host.model_refusals
            .lock()
            .unwrap()
            .insert("s1".into(), "working");
        bridge.handle(&in_thread("/mode", 71));
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "web is working. Change its mode once its turn ends."
        );
        assert!(titles(&last()).is_empty());
        host.model_refusals.lock().unwrap().clear();
        // What the session says back.
        for (result, said) in [
            (ModeSwitch::Already, "web is already in <b>Plan</b> mode."),
            (
                ModeSwitch::Unchanged,
                "web didn’t switch. Check its mode on the computer.",
            ),
            (
                ModeSwitch::Refused("waiting"),
                "web is waiting on a request. Answer that first.",
            ),
        ] {
            *host.mode_result.lock().unwrap() = Some(result);
            bridge.handle(&in_thread("/mode", 71));
            flush(&bridge);
            press(&bridge, &transport, "Plan");
            eventually(said, || {
                sent_messages(&transport).iter().any(|m| text(m) == said)
            });
        }
        // Outside a session's thread, and replying to a session's message.
        type_text(&bridge, "/mode", None);
        flush(&bridge);
        assert_eq!(text(&last()), control::MODE_WHERE);
    }

    /// /compact in a session's thread (#497): the island's Compact; one
    /// that can't, or is at work, says so.
    #[test]
    fn compact_goes_to_the_session_of_its_thread() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web"), working("s3", "cli")]);
        {
            let mut state = bridge.state.lock().unwrap();
            state.topics.insert("s1".into(), topic(71, "web"));
            state.topics.insert("s3".into(), topic(73, "cli"));
        }
        host.changes
            .lock()
            .unwrap()
            .insert("s1".into(), ModelChange::Claude);
        let said = |words: &str| sent_messages(&transport).iter().any(|m| text(m) == words);
        bridge.handle(&in_thread("/compact", 71));
        eventually("compacted", || {
            host.compacted.lock().unwrap().as_slice() == ["s1"]
        });
        eventually("told so", || said("Compacting web’s conversation."));
        *host.compact_refusal.lock().unwrap() = Some("working");
        bridge.handle(&in_thread("/compact", 71));
        eventually("refused", || {
            said("web is working. Compact it once its turn ends.")
        });
        assert_eq!(host.compacted.lock().unwrap().len(), 1);
        bridge.handle(&in_thread("/compact", 73));
        flush(&bridge);
        assert!(said(
            "cli’s conversation can’t be compacted from the phone."
        ));
        type_text(&bridge, "/compact", None);
        flush(&bridge);
        assert!(said(control::COMPACT_WHERE));
    }

    /// /usage (#497): the island's last reading, as the island shows it.
    #[test]
    fn usage_reads_back_the_islands_limits() {
        let (bridge, transport, host) = threaded(false);
        let now = host.now();
        *host.usage.lock().unwrap() = (
            vec![UsageEntry {
                agent: "Claude".into(),
                account: None,
                plan: Some("Max".into()),
                observed_at: now - 120.0,
                windows: vec![control::UsageWindow {
                    kind: "session".into(),
                    minutes: Some(300),
                    scope: None,
                    used_percent: 30.0,
                    resets_at: None,
                    name: None,
                }],
            }],
            true,
        );
        type_text(&bridge, "/usage", None);
        eventually("read back", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "<b>Claude</b> · Max · checked 2 min ago\n5 h 30% used")
        });
        *host.usage.lock().unwrap() = (Vec::new(), false);
        type_text(&bridge, "/usage", None);
        eventually("nothing read", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == control::USAGE_NONE)
        });
        // Nothing reads them: the AI section and Sessions' plan limits are off.
        *host.limits_off.lock().unwrap() = true;
        type_text(&bridge, "/usage", None);
        eventually("not read at all", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == control::USAGE_OFF)
        });
    }

    fn row(key: &str, name: &str, agent: Provider, background: bool) -> RecentRow {
        RecentRow {
            key: key.into(),
            name: name.into(),
            agent,
            project: "web".into(),
            background,
        }
    }

    /// /resume (#497): what Recent lists, then how it comes back, and the
    /// prompt Codex goes on with in the background; older buttons answer
    /// nothing, and /new in between drops the prompt it waited for.
    /// /resume, and its rows once Recent was read on a thread of its own.
    fn ask_resume(bridge: &Bridge, transport: &FakeTransport) {
        let before = sent_messages(transport).len();
        type_text(bridge, "/resume", None);
        eventually("Recent's rows", || {
            flush(bridge);
            sent_messages(transport)[before..].iter().any(|m| {
                text(m).starts_with(control::RESUME_WHICH) || text(m) == control::RESUME_NONE
            })
        });
    }

    #[test]
    fn resume_brings_back_what_recent_lists() {
        let (bridge, transport, host) = threaded(false);
        let last = || sent_messages(&transport).last().cloned().unwrap();
        ask_resume(&bridge, &transport);
        assert_eq!(text(&last()), control::RESUME_NONE);
        *host.recent.lock().unwrap() = vec![
            row("c1", "Fix the login test", Provider::Claude, true),
            row("x1", "api", Provider::Codex, true),
            row("c2", "Old one", Provider::Claude, false),
        ];
        ask_resume(&bridge, &transport);
        assert!(text(&last()).starts_with(
            "Resume which session?\n1. <b>Claude Code</b> · Fix the login test · web"
        ));
        assert_eq!(
            titles(&last()),
            [
                vec!["1. Fix the login test"],
                vec!["2. api"],
                vec!["3. Old one"]
            ]
        );
        let list = last();
        press(&bridge, &transport, "1. Fix the login test");
        flush(&bridge);
        assert_eq!(text(&last()), "Resume <b>Fix the login test</b> how?");
        assert_eq!(
            titles(&last()),
            [vec![control::RESUME_BACKGROUND, control::RESUME_TERMINAL]]
        );
        // Another row of the same list, once one was picked, answers nothing.
        press_on(&bridge, &list, "2. api");
        eventually("settled", || tap_answered(&transport, messages::SETTLED));
        press(&bridge, &transport, control::RESUME_BACKGROUND);
        eventually("resumed", || {
            host.resumed.lock().unwrap().as_slice() == [("c1".to_owned(), true, None)]
        });
        eventually("told so", || {
            sent_messages(&transport).iter().any(|m| {
                text(m) == "Resumed <b>Fix the login test</b> in the background. Its thread shows up here once it’s running."
            })
        });
        // A row that can't go in the background: a terminal only.
        ask_resume(&bridge, &transport);
        press(&bridge, &transport, "3. Old one");
        flush(&bridge);
        assert_eq!(titles(&last()), [vec![control::RESUME_TERMINAL]]);
        press(&bridge, &transport, control::RESUME_TERMINAL);
        eventually("in a terminal", || {
            host.resumed.lock().unwrap().last() == Some(&("c2".to_owned(), false, None))
        });
        // Codex in the background asks for its prompt first; a reply is it.
        ask_resume(&bridge, &transport);
        press(&bridge, &transport, "2. api");
        flush(&bridge);
        press(&bridge, &transport, control::RESUME_BACKGROUND);
        flush(&bridge);
        assert_eq!(text(&last()), "Send the prompt <b>api</b> goes on with.");
        let asked = bridge
            .state
            .lock()
            .unwrap()
            .resuming
            .as_ref()
            .and_then(|r| r.prompt)
            .unwrap();
        let resumed_before = host.resumed.lock().unwrap().len();
        type_text(&bridge, "go on with the tests", Some(asked));
        eventually("resumed with its prompt", || {
            host.resumed.lock().unwrap().last()
                == Some(&(
                    "x1".to_owned(),
                    true,
                    Some("go on with the tests".to_owned()),
                ))
        });
        assert_eq!(host.resumed.lock().unwrap().len(), resumed_before + 1);
        // Or a picture is, with words or alone (#597); one that's lost is asked for again.
        transport.missing.lock().unwrap().insert("lost".into());
        for (file, words) in [("a", Some("like this")), ("lost", None), ("b", None)] {
            if file != "b" {
                ask_resume(&bridge, &transport);
                press(&bridge, &transport, "2. api");
                flush(&bridge);
                press(&bridge, &transport, control::RESUME_BACKGROUND);
                flush(&bridge);
            }
            let before = host.resumed.lock().unwrap().len();
            bridge.handle(&photo(file, words, None));
            if file == "lost" {
                eventually("said so", || {
                    sent_messages(&transport)
                        .iter()
                        .any(|m| text(m) == messages::PICTURE_FAILED)
                });
                assert_eq!(host.resumed.lock().unwrap().len(), before);
                continue;
            }
            eventually("resumed with its picture", || {
                host.resumed.lock().unwrap().len() == before + 1
            });
            assert_eq!(
                host.resumed.lock().unwrap()[before],
                ("x1".to_owned(), true, Some(words.unwrap_or("").to_owned()))
            );
            assert_eq!(host.first_pictures.lock().unwrap().last().unwrap().len(), 1);
        }
        // /new in between drops a prompt still asked for.
        ask_resume(&bridge, &transport);
        press(&bridge, &transport, "2. api");
        flush(&bridge);
        press(&bridge, &transport, control::RESUME_BACKGROUND);
        flush(&bridge);
        type_text(&bridge, "/new", None);
        flush(&bridge);
        assert!(bridge.state.lock().unwrap().resuming.is_none());
        // Recent's own problem, in words.
        *host.resume_fails.lock().unwrap() = Some("folderGone".into());
        ask_resume(&bridge, &transport);
        press(&bridge, &transport, "3. Old one");
        flush(&bridge);
        press(&bridge, &transport, control::RESUME_TERMINAL);
        eventually("failed", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "Couldn’t resume it: Its folder is gone.")
        });
    }

    /// /model in a session's thread switches its model and effort from its
    /// next turn (#497); a session that can't says so, and outside a
    /// thread it says where to write it.
    #[test]
    fn model_switches_the_session_of_its_thread() {
        let (bridge, transport, host) = threaded(false);
        let mut claude = working("s1", "web");
        claude.model = Some("claude-opus-5-5".into());
        claude.effort = Some("high".into());
        let mut codex = working("s2", "api");
        codex.provider = Provider::Codex;
        let tui = working("s3", "cli");
        bridge.publish(&[claude, codex, tui]);
        {
            let mut state = bridge.state.lock().unwrap();
            state.topics.insert("s1".into(), topic(71, "web"));
            state.topics.insert("s2".into(), topic(72, "api"));
            state.topics.insert("s3".into(), topic(73, "cli"));
        }
        host.models
            .lock()
            .unwrap()
            .insert(Provider::Claude, claude_listed());
        host.models.lock().unwrap().insert(
            Provider::Codex,
            vec![
                listed(None, "", &["low", "high"], Some("low")),
                listed(Some("gpt-5.5"), "GPT-5.5", &["low", "high"], Some("low")),
                listed(Some("gpt-5.4-mini"), "GPT-5.4 mini", &[], None),
            ],
        );
        host.changes
            .lock()
            .unwrap()
            .insert("s1".into(), ModelChange::Claude);
        host.changes
            .lock()
            .unwrap()
            .insert("s2".into(), ModelChange::Codex);
        let last = || sent_messages(&transport).last().cloned().unwrap();
        bridge.handle(&in_thread("/model", 71));
        flush(&bridge);
        assert_eq!(text(&last()), "Which model for <b>web</b>?");
        assert_eq!(thread_in(&last()), Some(71));
        assert_eq!(
            titles(&last()),
            [vec!["✓ Opus 5.5", "Default (Opus 5.5)"], vec!["Haiku 5.5"]],
            "the model it runs first"
        );
        press(&bridge, &transport, "✓ Opus 5.5");
        flush(&bridge);
        assert_eq!(text(&last()), "Which effort for <b>Opus 5.5</b>?");
        assert_eq!(titles(&last())[0], ["✓ High", "Default (High)"]);
        press(&bridge, &transport, "Max");
        eventually("switched", || {
            host.switched.lock().unwrap().as_slice()
                == [(
                    "s1".to_owned(),
                    Some("opus".to_owned()),
                    Some("max".to_owned()),
                )]
        });
        eventually("told so", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "web goes on with <b>Opus 5.5 · Max</b> from its next turn.")
        });
        // An effort from a /model already done does nothing.
        press(&bridge, &transport, "Low");
        eventually("settled", || tap_answered(&transport, messages::SETTLED));
        assert_eq!(host.switched.lock().unwrap().len(), 1);
        // Codex: listed models and levels only, no "default".
        bridge.handle(&in_thread("/model", 72));
        flush(&bridge);
        assert_eq!(titles(&last()), [vec!["GPT-5.5", "GPT-5.4 mini"]]);
        press(&bridge, &transport, "GPT-5.4 mini");
        eventually("switched with no effort", || {
            host.switched.lock().unwrap().last()
                == Some(&("s2".to_owned(), Some("gpt-5.4-mini".to_owned()), None))
        });
        bridge.handle(&in_thread("/model", 72));
        flush(&bridge);
        press(&bridge, &transport, "GPT-5.5");
        flush(&bridge);
        assert_eq!(titles(&last()), [vec!["Low", "High"]]);
        // A session that can't take another model.
        bridge.handle(&in_thread("/model", 73));
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "The model of cli can’t be changed from the phone."
        );
        // Outside a session's thread.
        type_text(&bridge, "/model", None);
        flush(&bridge);
        assert_eq!(text(&last()), messages::MODEL_WHERE);
        // At work, Claude Code says so before any button.
        host.model_refusals
            .lock()
            .unwrap()
            .insert("s1".into(), "working");
        bridge.handle(&in_thread("/model", 71));
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "web is working. Change its model once its turn ends."
        );
        assert!(titles(&last()).is_empty());
        host.model_refusals.lock().unwrap().clear();
        // A switch Claude Code didn't take says so.
        *host.switch_result.lock().unwrap() = Some(ModelSwitch::Unchanged);
        bridge.handle(&in_thread("/model", 71));
        flush(&bridge);
        press(&bridge, &transport, "Haiku 5.5");
        eventually("didn't switch", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "web didn’t switch. Check it on the computer.")
        });
        *host.switch_result.lock().unwrap() = Some(ModelSwitch::ModelOnly);
        bridge.handle(&in_thread("/model", 71));
        flush(&bridge);
        press(&bridge, &transport, "✓ Opus 5.5");
        flush(&bridge);
        press(&bridge, &transport, "Low");
        eventually("its effort didn't", || {
            sent_messages(&transport).iter().any(|m| {
                text(m)
                    == "web goes on with <b>Opus 5.5</b>, but its effort didn’t change. Check it on the computer."
            })
        });
    }

    #[test]
    fn the_test_messages_buttons_answer_nothing() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.send_test();
        flush(&bridge);
        let test = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&test), messages::TEST);
        assert_eq!(titles(&test), [["Deny", "Allow"]]);
        press(&bridge, &transport, "Allow");
        eventually("allow", || tap_answered(&transport, "Test: Allow works."));
        press(&bridge, &transport, "Deny");
        eventually("deny", || tap_answered(&transport, "Test: Deny works."));
        assert!(host.decided.lock().unwrap().is_empty());
    }

    /// The bot has threads on, and the island draws the figures.
    fn threaded(feed: bool) -> (Arc<Bridge>, Arc<FakeTransport>, Arc<FakeHost>) {
        let (bridge, transport, host) = bridge_with(400.0, feed);
        bridge.state.lock().unwrap().threads = true;
        *transport.topics.lock().unwrap() = true;
        *host.figure.lock().unwrap() = Some(FIGURE.to_vec());
        (bridge, transport, host)
    }

    const FIGURE: &[u8] = b"\x89PNG figure";

    /// The thread a call went to: a number in JSON, a string in a form.
    fn thread_in(body: &Value) -> Option<i64> {
        let thread = &body["message_thread_id"];
        thread.as_i64().or_else(|| thread.as_str()?.parse().ok())
    }

    /// The messages a 👍 was put on.
    fn reacted(transport: &FakeTransport) -> Vec<i64> {
        calls(transport, "setMessageReaction")
            .iter()
            .map(|c| {
                assert_eq!(c["reaction"], json!([{"type": "emoji", "emoji": "👍"}]));
                c["message_id"].as_i64().unwrap()
            })
            .collect()
    }

    fn methods(transport: &FakeTransport) -> Vec<String> {
        transport
            .calls
            .lock()
            .unwrap()
            .iter()
            .map(|(m, _)| m.clone())
            .collect()
    }

    fn topic(thread: i64, name: &str) -> Topic {
        Topic {
            thread: Some(thread),
            name: name.into(),
            intro: true,
            used: 1.0,
            ..Default::default()
        }
    }

    /// The linked person writes in a thread; Telegram makes it a reply to
    /// the thread's first message.
    fn in_thread(text: &str, thread: i64) -> Value {
        json!({"update_id": 4, "message": {"message_id": 9, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555}, "text": text,
            "message_thread_id": thread, "is_topic_message": true,
            "reply_to_message": {"message_id": thread}}})
    }

    #[test]
    fn a_session_gets_its_own_thread_once_with_its_figure_first() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        bridge.publish(&[s.clone()]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(
            calls(&transport, "createForumTopic"),
            [json!({"chat_id": 555, "name": "web", "icon_color": messages::topic_color("s1")})]
        );
        let thread = bridge.state.lock().unwrap().topics["s1"].thread.unwrap();
        assert_eq!(
            methods(&transport),
            ["createForumTopic", "sendPhoto"],
            "at work: its thread and figure at once, and no card"
        );
        let (_, fields, files) = transport.uploads.lock().unwrap()[0].clone();
        for field in [
            ("message_thread_id", thread.to_string()),
            ("caption", "<b>Claude Code</b> · web".to_owned()),
            ("parse_mode", "HTML".to_owned()),
            ("disable_notification", "true".to_owned()),
        ] {
            assert!(
                fields.contains(&(field.0.to_owned(), field.1.clone())),
                "{field:?} in {fields:?}"
            );
        }
        assert_eq!(files[0].field, "photo");
        assert_eq!(files[0].name, "figure.png");
        assert_eq!(files[0].data, FIGURE);
        // A request, then the turn's end: the same thread, no other, no second figure.
        s.permission = waiting(false).permission;
        bridge.publish(&[s.clone()]);
        later(&host, 2.0);
        bridge.sync();
        flush(&bridge);
        s.permission = None;
        s.phase = crate::sessions::models::SessionPhase::Finished;
        s.turn_completed = true;
        s.turn_ended_at = Some(1003.0);
        s.last_text = Some("All done.".into());
        bridge.publish(&[s.clone()]);
        later(&host, 2.0);
        bridge.sync();
        flush(&bridge);
        // No transcript yet with those words: the end gives it 2 s.
        later(&host, 2.0);
        bridge.sync();
        flush(&bridge);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 2, "request, end");
        // In its own thread it reads like a chat: no header, no label.
        assert_eq!(text(&sent[0]), "<b>Can I run this?</b>\n\n<pre>ls</pre>");
        assert_eq!(text(&sent[1]), "All done.");
        for message in &sent {
            assert_eq!(thread_in(message), Some(thread), "{message}");
        }
        assert_eq!(calls(&transport, "createForumTopic").len(), 1);
        assert_eq!(calls(&transport, "sendPhoto").len(), 1);
        // "typing…" while it worked, in its thread.
        let typing = calls(&transport, "sendChatAction");
        assert_eq!(
            typing,
            [json!({"chat_id": 555, "message_thread_id": thread, "action": "typing"})]
        );
        // A reply to the figure reaches the session, and the place is kept.
        let remembered = bridge.state.lock().unwrap().message_sessions.clone();
        assert_eq!(
            remembered.values().filter(|s| *s == "s1").count(),
            3,
            "the figure, the request and the end"
        );
        let saved = host.saved.lock().unwrap().clone().unwrap();
        assert_eq!(saved.topics["s1"].thread, Some(thread));
        assert!(saved.topics["s1"].intro);
        assert_eq!(saved.topics["s1"].name, "web");
    }

    #[test]
    fn what_is_written_in_a_sessions_thread_goes_to_that_session() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        {
            let mut state = bridge.state.lock().unwrap();
            state.topics.insert("s2".into(), topic(77, "api"));
            state.write_target = Some("s1".into());
        }
        bridge.handle(&in_thread("run the tests", 77));
        eventually("reaches api, whatever Write picked", || {
            host.replied.lock().unwrap().as_slice()
                == [("s2".to_owned(), "run the tests".to_owned())]
        });
        eventually("a 👍 says it arrived", || reacted(&transport) == [9]);
        assert!(
            sent_messages(&transport).is_empty(),
            "no words about it in a chat"
        );
        // A thread Openbar doesn't know is the chat: Write's session takes it.
        bridge.handle(&in_thread("and lint", 99));
        eventually("reaches web", || host.replied.lock().unwrap().len() == 2);
        assert_eq!(host.replied.lock().unwrap()[1].0, "s1");
        eventually("told so in words, not its thread", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "Sent to web." && thread_in(m) == Some(99))
        });
        // Telegram won't take the reaction: the words instead.
        *transport.no_reactions.lock().unwrap() = true;
        bridge.handle(&in_thread("and the docs", 77));
        eventually("told so", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "Sent to api." && thread_in(m) == Some(77))
        });
        // A command answers in the thread it came from.
        bridge.handle(&in_thread("/sessions", 77));
        flush(&bridge);
        let list = sent_messages(&transport)
            .into_iter()
            .find(|m| text(m).starts_with("<b>Sessions on PC</b>"))
            .unwrap();
        assert_eq!(thread_in(&list), Some(77));
        // A tap answers in the thread of the message tapped.
        let mut tapped = list.clone();
        tapped["message_thread_id"] = json!(77);
        let data = tapped["reply_markup"]["inline_keyboard"][1][0]["callback_data"].clone();
        bridge.handle(
            &json!({"update_id": 8, "callback_query": {"id": "q", "from": {"id": 555},
            "message": {"message_id": 101, "chat": {"id": 555, "type": "private"},
                        "message_thread_id": 77, "is_topic_message": true}, "data": data}}),
        );
        flush(&bridge);
        let asked = sent_messages(&transport).last().cloned().unwrap();
        assert!(
            text(&asked).starts_with("Writing to <b>api</b>."),
            "{asked}"
        );
        assert_eq!(thread_in(&asked), Some(77));
    }

    #[test]
    fn without_threads_from_telegram_sessions_share_the_chat() {
        let (bridge, transport, _) = threaded(false);
        *transport.no_threads.lock().unwrap() = Some("Bad Request: the chat is not a forum".into());
        assert!(bridge.status().threads);
        bridge.publish(&[waiting(false)]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "createForumTopic").len(), 1);
        assert!(!bridge.status().threads, "Settings says so");
        assert_eq!(bridge.status().problem, None, "no problem shown");
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 1);
        assert_eq!(thread_in(&sent[0]), None);
        // The figure still goes first, once, in the chat, saying how to write there.
        assert_eq!(
            methods(&transport),
            ["createForumTopic", "sendPhoto", "sendMessage"]
        );
        let figure = &calls(&transport, "sendPhoto")[0];
        assert_eq!(thread_in(figure), None);
        assert_eq!(
            figure["caption"],
            "<b>Claude Code</b> · web\n\n<i>Reply to its messages to write to it.</i>"
        );
        // Another session: no second try this run, and its own figure.
        let mut other = waiting(false);
        other.id = "s2".into();
        other.permission.as_mut().unwrap().request_id = "r2".into();
        bridge.publish(&[waiting(false), other]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "createForumTopic").len(), 1);
        assert_eq!(sent_messages(&transport).len(), 2);
        assert_eq!(calls(&transport, "sendPhoto").len(), 2);
        let state = bridge.state.lock().unwrap();
        assert!(state.topics["s1"].intro && state.topics["s2"].intro);
        assert_eq!(state.topics["s1"].thread, None);
    }

    #[test]
    fn a_thread_the_person_deleted_is_made_again() {
        let (bridge, transport, _) = threaded(false);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(50, "web"));
        transport.lost.lock().unwrap().0.insert(50);
        bridge.publish(&[waiting(false)]);
        bridge.sync();
        flush(&bridge);
        let sent = sent_messages(&transport);
        assert_eq!(
            sent.len(),
            2,
            "refused in the old thread, then sent in a new one"
        );
        assert_eq!(thread_in(&sent[0]), Some(50));
        let thread = bridge.state.lock().unwrap().topics["s1"].thread.unwrap();
        assert_ne!(thread, 50);
        assert_eq!(thread_in(&sent[1]), Some(thread));
        assert_eq!(
            calls(&transport, "sendPhoto").len(),
            1,
            "its figure opens the new thread"
        );
        assert!(
            bridge.state.lock().unwrap().sent[&key("s1", "r1")]
                .message
                .is_some()
        );
        assert_eq!(bridge.status().problem, None, "not taken for a blocked bot");
        // Every thread gone, the new one too: Telegram won't keep threads, so
        // the message isn't sent, and the next look sends it to the chat.
        let mut next = waiting(false);
        next.permission.as_mut().unwrap().request_id = "r2".into();
        transport.lost.lock().unwrap().1 = true;
        bridge.publish(&[next]);
        bridge.sync();
        flush(&bridge);
        assert!(
            !bridge
                .state
                .lock()
                .unwrap()
                .sent
                .contains_key(&key("s1", "r2"))
        );
        assert_eq!(bridge.state.lock().unwrap().topics["s1"].thread, None);
        assert!(!bridge.status().threads, "sessions share the chat this run");
        assert_eq!(bridge.status().problem, None);
        transport.lost.lock().unwrap().1 = false;
        bridge.sync();
        flush(&bridge);
        assert_eq!(
            calls(&transport, "createForumTopic").len(),
            2,
            "no third thread"
        );
        let state = bridge.state.lock().unwrap();
        assert!(state.sent[&key("s1", "r2")].message.is_some());
        assert!(
            state.topics["s1"].intro,
            "its figure went first, in the chat"
        );
        assert_eq!(thread_in(sent_messages(&transport).last().unwrap()), None);
        assert_eq!(
            thread_in(calls(&transport, "sendPhoto").last().unwrap()),
            None
        );
    }

    #[test]
    fn a_thread_made_is_kept_when_what_follows_fails() {
        let (bridge, transport, _) = threaded(false);
        *transport.revoke_uploads.lock().unwrap() = true;
        bridge.publish(&[waiting(false)]);
        bridge.sync();
        flush(&bridge);
        let made = bridge.state.lock().unwrap().topics["s1"].thread;
        assert!(made.is_some(), "kept though its figure failed");
        assert!(!bridge.state.lock().unwrap().topics["s1"].intro);
        assert!(sent_messages(&transport).is_empty());
        *transport.revoke_uploads.lock().unwrap() = false;
        bridge.sync();
        flush(&bridge);
        assert_eq!(
            calls(&transport, "createForumTopic").len(),
            1,
            "no second thread"
        );
        assert_eq!(thread_in(&calls(&transport, "sendPhoto")[1]), made);
        assert_eq!(thread_in(sent_messages(&transport).last().unwrap()), made);
    }

    const VOICE_EN: &[u8] = include_bytes!("voice_fixtures/en-20ms.ogg");
    const VOICE_QUIET: &[u8] = include_bytes!("voice_fixtures/silence.ogg");
    const HEARD: &str = "Run the tests and tell me which ones fail.";

    /// A voice note from the phone, in a thread or the chat, maybe a reply.
    fn voice_note(file: &str, duration: u64, thread: Option<i64>, reply_to: Option<i64>) -> Value {
        let mut message = json!({"message_id": 9, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
            "voice": {"file_id": file, "file_unique_id": "u", "duration": duration,
                      "mime_type": "audio/ogg", "file_size": 4886}});
        if let Some(thread) = thread {
            message["message_thread_id"] = json!(thread);
            message["is_topic_message"] = json!(true);
            message["reply_to_message"] = json!({"message_id": thread});
        } else if let Some(id) = reply_to {
            message["reply_to_message"] = json!({"message_id": id});
        }
        json!({"update_id": 30, "message": message})
    }

    fn said_in(transport: &FakeTransport, words: &str, thread: Option<i64>) -> bool {
        sent_messages(transport)
            .iter()
            .any(|m| text(m) == words && thread_in(m) == thread)
    }

    #[test]
    fn a_voice_note_in_a_sessions_thread_goes_there_as_its_words() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v1".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok(format!("  {HEARD}  ")));
        bridge.handle(&voice_note("v1", 2, Some(77), None));
        eventually("reaches api, as words", || {
            host.replied.lock().unwrap().as_slice() == [("s2".to_owned(), HEARD.to_owned())]
        });
        // Heard on this computer: the note's 2.14 s, at 16 kHz.
        let sounds = host.sounds.lock().unwrap().clone();
        assert_eq!(sounds.len(), 1);
        assert!((33_500..34_700).contains(&sounds[0]), "{sounds:?}");
        // Its words are shown back where it was sent, in italics; a 👍 on it.
        eventually("shown back", || {
            flush(&bridge);
            said_in(&transport, &format!("<i>{HEARD}</i>"), Some(77))
        });
        eventually("a 👍 on the note", || reacted(&transport) == [9]);
        assert_eq!(calls(&transport, "getFile").len(), 1);
        assert!(
            !sent_messages(&transport)
                .iter()
                .any(|m| text(m) == messages::NOT_PICTURE),
            "a voice note is no longer turned away"
        );
    }

    /// The linked person writes in a session's thread.
    fn type_in_thread(bridge: &Bridge, text: &str, thread: i64) {
        bridge.handle(
            &json!({"update_id": 31, "message": {"message_id": 10, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555}, "text": text,
            "message_thread_id": thread, "is_topic_message": true,
            "reply_to_message": {"message_id": thread}}}),
        );
    }

    #[test]
    fn what_comes_after_a_voice_note_waits_for_its_words() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v1".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok(HEARD.into()));
        *host.hear_takes.lock().unwrap() = Duration::from_millis(400);
        bridge.handle(&voice_note("v1", 2, Some(77), None));
        // Typed while the note is still being heard: it waits behind it.
        type_in_thread(&bridge, "and then this", 77);
        assert!(
            host.replied.lock().unwrap().is_empty(),
            "nothing overtakes it"
        );
        // A command carries nothing for a session: it doesn't wait.
        type_text(&bridge, "/help", None);
        flush(&bridge);
        assert!(said_in(&transport, messages::HELP, None));
        eventually("both, in the order sent", || {
            host.replied.lock().unwrap().as_slice()
                == [
                    ("s2".to_owned(), HEARD.to_owned()),
                    ("s2".to_owned(), "and then this".to_owned()),
                ]
        });
    }

    #[test]
    fn a_voice_note_that_never_finishes_doesnt_hold_the_rest() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v1".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok(HEARD.into()));
        // Longer than HEARING_LIMIT (1.5 s in tests).
        *host.hear_takes.lock().unwrap() = Duration::from_millis(2200);
        bridge.handle(&voice_note("v1", 2, Some(77), None));
        type_in_thread(&bridge, "and then this", 77);
        eventually("what waited goes once the limit passes", || {
            flush(&bridge);
            host.replied.lock().unwrap().as_slice()
                == [("s2".to_owned(), "and then this".to_owned())]
                && said_in(&transport, messages::VOICE_FAILED, Some(77))
        });
        // The late words go nowhere.
        thread::sleep(Duration::from_millis(1200));
        flush(&bridge);
        assert_eq!(host.replied.lock().unwrap().len(), 1);
        assert!(!said_in(&transport, &format!("<i>{HEARD}</i>"), Some(77)));
    }

    /// The linked person writes `text` in a session's thread, as message `id`.
    fn write_in_thread(bridge: &Bridge, text: &str, thread: i64, id: i64) {
        bridge.handle(
            &json!({"update_id": 100 + id, "message": {"message_id": id, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555}, "text": text,
            "message_thread_id": thread, "is_topic_message": true,
            "reply_to_message": {"message_id": thread}}}),
        );
    }

    #[test]
    fn replies_reach_a_session_in_order_and_a_slow_one_holds_no_other_up() {
        let (bridge, _transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        {
            let mut state = bridge.state.lock().unwrap();
            state.topics.insert("s1".into(), topic(71, "web"));
            state.topics.insert("s2".into(), topic(77, "api"));
        }
        host.reply_takes
            .lock()
            .unwrap()
            .insert("slow first".into(), Duration::from_millis(500));
        write_in_thread(&bridge, "slow first", 77, 41);
        write_in_thread(&bridge, "then this", 77, 42);
        write_in_thread(&bridge, "elsewhere", 71, 43);
        // Another session's reply doesn't wait behind a slow one.
        eventually("web's goes at once", || {
            host.replied
                .lock()
                .unwrap()
                .contains(&("s1".to_owned(), "elsewhere".to_owned()))
        });
        assert!(
            !host
                .replied
                .lock()
                .unwrap()
                .iter()
                .any(|(session, _)| session == "s2"),
            "api's first is still on its way"
        );
        // One session's replies land in the order they were written.
        eventually("api's, in order", || {
            host.replied
                .lock()
                .unwrap()
                .iter()
                .filter(|(session, _)| session == "s2")
                .map(|(_, text)| text.as_str())
                .collect::<Vec<_>>()
                == ["slow first", "then this"]
        });
    }

    #[test]
    fn what_a_voice_note_held_back_reaches_its_session_in_order() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v1".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok(HEARD.into()));
        *host.hear_takes.lock().unwrap() = Duration::from_millis(300);
        // The note's words take long to land; what waited behind them must not pass them.
        host.reply_takes
            .lock()
            .unwrap()
            .insert(HEARD.into(), Duration::from_millis(500));
        bridge.handle(&voice_note("v1", 2, Some(77), None));
        write_in_thread(&bridge, "and then this", 77, 44);
        eventually("both, in the order sent", || {
            host.replied.lock().unwrap().len() == 2
        });
        assert_eq!(
            host.replied.lock().unwrap().as_slice(),
            [
                ("s2".to_owned(), HEARD.to_owned()),
                ("s2".to_owned(), "and then this".to_owned()),
            ]
        );
    }

    #[test]
    fn what_waited_behind_a_voice_note_isnt_typed_over_its_words() {
        // Linux, two runs of two: a note, a line, a note; the line got
        // "Couldn't reach" as it was typed while the note's words still were.
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v1".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok(HEARD.into()));
        *host.hear_takes.lock().unwrap() = Duration::from_millis(300);
        *host.one_at_a_time.lock().unwrap() = true;
        host.reply_takes
            .lock()
            .unwrap()
            .insert(HEARD.into(), Duration::from_millis(300));
        bridge.handle(&voice_note("v1", 20, Some(77), None));
        write_in_thread(&bridge, "and then this", 77, 46);
        eventually("both reach it", || host.replied.lock().unwrap().len() == 2);
        flush(&bridge);
        assert!(
            !sent_messages(&transport)
                .iter()
                .any(|m| text(m).starts_with("Couldn’t reach")),
            "nothing was refused"
        );
        assert_eq!(
            host.replied.lock().unwrap().as_slice(),
            [
                ("s2".to_owned(), HEARD.to_owned()),
                ("s2".to_owned(), "and then this".to_owned()),
            ]
        );
    }

    #[test]
    fn a_photo_captioned_like_a_command_waits_behind_a_voice_note() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v1".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok(HEARD.into()));
        *host.hear_takes.lock().unwrap() = Duration::from_millis(400);
        bridge.handle(&voice_note("v1", 2, Some(77), None));
        // A photo is for a session, whatever its caption starts with.
        bridge.handle(
            &json!({"update_id": 45, "message": {"message_id": 45, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
            "caption": "/tmp/shot.png looks off",
            "message_thread_id": 77, "is_topic_message": true,
            "reply_to_message": {"message_id": 77},
            "photo": [{"file_id": "big", "width": 1280, "height": 853}]}}),
        );
        thread::sleep(Duration::from_millis(150));
        assert!(
            host.replied.lock().unwrap().is_empty(),
            "nothing overtakes the voice note"
        );
        eventually("both, in the order sent", || {
            host.replied.lock().unwrap().len() == 2
        });
        assert_eq!(
            host.replied.lock().unwrap().as_slice(),
            [
                ("s2".to_owned(), HEARD.to_owned()),
                ("s2".to_owned(), "/tmp/shot.png looks off".to_owned()),
            ]
        );
    }

    #[test]
    fn a_voice_note_replying_to_a_sessions_message_goes_to_that_session() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .message_sessions
            .insert(500, "s1".into());
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v2".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok(HEARD.into()));
        bridge.handle(&voice_note("v2", 2, None, Some(500)));
        eventually("reaches web", || {
            host.replied.lock().unwrap().as_slice() == [("s1".to_owned(), HEARD.to_owned())]
        });
        eventually("shown back in the chat", || {
            flush(&bridge);
            said_in(&transport, &format!("<i>{HEARD}</i>"), None)
        });
    }

    #[test]
    fn a_voice_note_can_be_a_new_sessions_prompt() {
        let (bridge, transport, host) = bridge(10.0);
        *host.folders.lock().unwrap() = vec![RecentFolder {
            path: "/p/web".into(),
            name: "web".into(),
            config_home: None,
            used: Some(1.0),
        }];
        *host.agents.lock().unwrap() = vec![Provider::Claude];
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v3".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok("add a readme".into()));
        bridge.handle(&voice_note("v3", 2, None, None));
        eventually("started with its words", || {
            host.started.lock().unwrap().as_slice()
                == [(
                    "/p/web".to_owned(),
                    Provider::Claude,
                    "add a readme".to_owned(),
                    None,
                    None,
                )]
        });
    }

    #[test]
    fn a_voice_notes_words_are_never_a_command() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.publish(&[working("s1", "web")]);
        *host.folders.lock().unwrap() = vec![RecentFolder {
            path: "/p/web".into(),
            name: "web".into(),
            config_home: None,
            used: Some(1.0),
        }];
        transport
            .voices
            .lock()
            .unwrap()
            .insert("v4".into(), VOICE_EN.to_vec());
        *host.heard.lock().unwrap() = Some(Ok("/new please".into()));
        bridge.handle(&voice_note("v4", 2, None, None));
        eventually("the words reach web", || {
            host.replied.lock().unwrap().as_slice() == [("s1".to_owned(), "/new please".to_owned())]
        });
        flush(&bridge);
        assert!(
            !said_in(&transport, messages::NEW_WHERE, None),
            "/new wasn't run"
        );
    }

    #[test]
    fn a_voice_note_that_cant_be_heard_says_why_and_goes_nowhere() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.publish(&[working("s1", "web")]);
        {
            let mut voices = transport.voices.lock().unwrap();
            voices.insert("good".into(), VOICE_EN.to_vec());
            voices.insert("quiet".into(), VOICE_QUIET.to_vec());
            voices.insert("bad".into(), b"ID3 not an ogg file".to_vec());
        }
        transport.missing.lock().unwrap().insert("gone".into());
        // Too long, or not Ogg: not even fetched.
        bridge.handle(&voice_note("good", 301, None, None));
        let mut mp3 = voice_note("good", 3, None, None);
        mp3["message"]["voice"]["mime_type"] = json!("audio/mpeg");
        bridge.handle(&mp3);
        flush(&bridge);
        assert!(said_in(&transport, messages::VOICE_TOO_LONG, None));
        assert!(said_in(&transport, messages::VOICE_UNREADABLE, None));
        assert!(calls(&transport, "getFile").is_empty());
        // Fetched, but not sound, or not there.
        for (file, why) in [
            ("bad", messages::VOICE_UNREADABLE),
            ("gone", messages::VOICE_UNREADABLE),
            // Silence isn't handed to the model, which would make words up.
            ("quiet", messages::VOICE_EMPTY),
        ] {
            let before = sent_messages(&transport).len();
            bridge.handle(&voice_note(file, 2, None, None));
            eventually(why, || {
                flush(&bridge);
                sent_messages(&transport)[before..]
                    .iter()
                    .any(|m| text(m) == why)
            });
        }
        assert!(host.sounds.lock().unwrap().is_empty(), "nothing heard yet");
        // Heard, but the model isn't there, fails, or hears nothing.
        for (heard, why) in [
            (Err(VoiceFailure::NoModel), messages::VOICE_NO_MODEL),
            (Err(VoiceFailure::Failed), messages::VOICE_FAILED),
            (Ok("  ".to_owned()), messages::VOICE_EMPTY),
        ] {
            *host.heard.lock().unwrap() = Some(heard);
            let before = sent_messages(&transport).len();
            bridge.handle(&voice_note("good", 2, None, None));
            eventually(why, || {
                flush(&bridge);
                sent_messages(&transport)[before..]
                    .iter()
                    .any(|m| text(m) == why)
            });
        }
        assert_eq!(host.sounds.lock().unwrap().len(), 3);
        thread::sleep(Duration::from_millis(50));
        assert!(host.replied.lock().unwrap().is_empty(), "nothing went");
        // Unlinked while it was heard: its words go nowhere.
        *host.heard.lock().unwrap() = Some(Ok(HEARD.into()));
        bridge.state.lock().unwrap().link = None;
        bridge.handle(&voice_note("good", 2, None, None));
        thread::sleep(Duration::from_millis(300));
        assert!(host.replied.lock().unwrap().is_empty());
    }

    #[test]
    fn voice_echoes_match_the_mac() {
        let cases: Value = serde_json::from_str(include_str!("phone_cases.json")).unwrap();
        for item in cases["voice"]["echo"].as_array().unwrap() {
            assert_eq!(
                messages::voice_echo(
                    item["words"].as_str().unwrap(),
                    item["cut"].as_bool().unwrap_or(false)
                ),
                item["expect"].as_str().unwrap()
            );
        }
        // A long one shows one short line of its start.
        let long = &cases["voice"]["echoLong"];
        let words = long["repeat"]
            .as_str()
            .unwrap()
            .repeat(long["times"].as_u64().unwrap() as usize);
        let echo = messages::voice_echo(&words, false);
        let ending = long["endsWith"].as_str().unwrap();
        let shown = &echo["<i>".len()..echo.len() - ending.len()];
        assert!(echo.ends_with(ending) && !echo.contains('\n'));
        assert!(shown.encode_utf16().count() <= long["shows"].as_u64().unwrap() as usize);
        for item in cases["voice"]["joined"].as_array().unwrap() {
            let pieces: Vec<&str> = item["pieces"]
                .as_array()
                .unwrap()
                .iter()
                .map(|p| p.as_str().unwrap())
                .collect();
            assert_eq!(voice::joined(&pieces), item["expect"].as_str().unwrap());
        }
        for item in cases["voice"]["spoken"].as_array().unwrap() {
            let words = match item["words"].as_str() {
                Some(words) => words.to_owned(),
                None => item["repeat"]
                    .as_str()
                    .unwrap()
                    .repeat(item["times"].as_u64().unwrap() as usize),
            };
            let (text, cut) = voice::spoken(&words);
            match item["text"].as_str() {
                Some(expected) => assert_eq!(text, expected),
                None => assert_eq!(
                    text.encode_utf16().count() as u64,
                    item["length"].as_u64().unwrap()
                ),
            }
            assert_eq!(cut, item["cut"].as_bool().unwrap(), "{item}");
            // What reaches the session is all the echo says went: no more is cut
            // on the way, and the cut notice shows exactly when some was left out.
            assert_eq!(
                crate::sessions::service::reply_text(&text),
                text,
                "delivered as heard: {item}"
            );
            assert_eq!(
                messages::voice_echo(&text, cut).contains(messages::VOICE_CUT),
                cut,
                "{item}"
            );
        }
    }

    #[test]
    fn a_new_sessions_prompt_comes_from_where_new_was_asked() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        *host.folders.lock().unwrap() = vec![RecentFolder {
            path: "/p/web".into(),
            name: "web".into(),
            config_home: None,
            used: Some(1.0),
        }];
        *host.agents.lock().unwrap() = vec![Provider::Claude];
        type_text(&bridge, "/new", None);
        flush(&bridge);
        press(&bridge, &transport, "web");
        flush(&bridge);
        press(&bridge, &transport, "Claude Code");
        flush(&bridge);
        // Written in api's thread, not as an answer to the question: it is for api.
        bridge.handle(&in_thread("run the tests", 77));
        eventually("reaches api", || {
            host.replied.lock().unwrap().as_slice()
                == [("s2".to_owned(), "run the tests".to_owned())]
        });
        assert!(host.started.lock().unwrap().is_empty());
        // In the chat /new was asked in, the next words are the prompt.
        type_text(&bridge, "add a readme", None);
        eventually("started", || {
            host.started.lock().unwrap().as_slice()
                == [(
                    "/p/web".to_owned(),
                    Provider::Claude,
                    "add a readme".to_owned(),
                    None,
                    None,
                )]
        });
    }

    #[test]
    fn a_reply_in_a_thread_goes_to_the_session_it_answers() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        // /sessions in api's thread, then Write for web from that list.
        bridge.handle(&in_thread("/sessions", 77));
        flush(&bridge);
        let list = sent_messages(&transport).last().cloned().unwrap();
        let data = list["reply_markup"]["inline_keyboard"][0][0]["callback_data"].clone();
        bridge.handle(
            &json!({"update_id": 8, "callback_query": {"id": "q", "from": {"id": 555},
            "message": {"message_id": 101, "chat": {"id": 555, "type": "private"},
                        "message_thread_id": 77, "is_topic_message": true}, "data": data}}),
        );
        flush(&bridge);
        let asked = sent_messages(&transport).last().cloned().unwrap();
        assert!(
            text(&asked).starts_with("Writing to <b>web</b>."),
            "{asked}"
        );
        let prompt = bridge
            .state
            .lock()
            .unwrap()
            .message_sessions
            .iter()
            .find(|(_, s)| *s == "s1")
            .map(|(id, _)| *id)
            .unwrap();
        // The answer to that question, in api's thread, is for web.
        let mut answer = in_thread("fix the login", 77);
        answer["message"]["reply_to_message"] = json!({"message_id": prompt});
        bridge.handle(&answer);
        eventually("reaches web", || {
            host.replied.lock().unwrap().as_slice()
                == [("s1".to_owned(), "fix the login".to_owned())]
        });
        // Not an answer: the thread's own session, whatever Write picked.
        bridge.handle(&in_thread("and the docs", 77));
        eventually("reaches api", || host.replied.lock().unwrap().len() == 2);
        assert_eq!(host.replied.lock().unwrap()[1].0, "s2");
        // With Don't send code on, no pictures go back: the agent isn't told
        // they would (#497).
        bridge.state.lock().unwrap().settings.hide_code = true;
        bridge.handle(&in_thread("and the tests", 77));
        eventually("reaches api again", || {
            host.replied.lock().unwrap().len() == 3
        });
        assert_eq!(*host.hid_code.lock().unwrap(), [false, false, true]);
    }

    #[test]
    fn what_is_written_in_a_gone_sessions_thread_reaches_no_other() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s9".into(), topic(90, "old"));
        bridge.handle(&in_thread("yes, delete it", 90));
        flush(&bridge);
        let said = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&said), messages::NO_SESSION);
        assert_eq!(thread_in(&said), Some(90));
        thread::sleep(Duration::from_millis(50));
        assert!(host.replied.lock().unwrap().is_empty());
    }

    #[test]
    fn a_renamed_session_renames_its_thread_once() {
        let (bridge, transport, host) = threaded(false);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(50, "web"));
        let mut s = working("s1", "web");
        s.name = "Fix the tests".into();
        bridge.publish(&[s]);
        bridge.sync();
        bridge.sync();
        flush(&bridge);
        assert_eq!(
            calls(&transport, "editForumTopic"),
            [json!({"chat_id": 555, "message_thread_id": 50, "name": "web · Fix the tests"})]
        );
        let saved = host.saved.lock().unwrap().clone().unwrap();
        assert_eq!(saved.topics["s1"].name, "web · Fix the tests");
        assert_eq!(saved.topics["s1"].former, ["web"]);
        // Kept between runs, and a file from before has none.
        let text = serde_json::to_string(&saved).unwrap();
        assert_eq!(serde_json::from_str::<Stored>(&text).unwrap(), saved);
        let old: Topic = serde_json::from_str(r#"{"thread":50,"name":"web"}"#).unwrap();
        assert!(old.former.is_empty());
    }

    /// A notification names the thread as it was called when its message
    /// came, moments before the session got a name of its own.
    #[test]
    fn a_thread_is_found_by_the_name_it_had() {
        let (bridge, transport, _) = threaded(false);
        let mut renamed = topic(50, "web · session-21");
        renamed.rename("web · Fix the tests".into());
        {
            let mut state = bridge.state.lock().unwrap();
            state.transport = Some(transport.clone());
            state.topics.insert("s1".into(), renamed);
            state.topics.insert("s2".into(), topic(51, "api"));
        }
        assert_eq!(bridge.thread_now("web"), NamedThread::Unknown);
        // The chat doesn't say: the name last set here.
        assert_eq!(
            bridge.thread_now("web · session-21"),
            NamedThread::Now("web · Fix the tests".into())
        );
        // The person renamed it there, which only the chat knows.
        *transport.thread_name.lock().unwrap() = Some("My tests".into());
        for name in ["web · session-21", "Web · Fix The Tests"] {
            assert_eq!(
                bridge.thread_now(name),
                NamedThread::Now("My tests".into()),
                "{name}"
            );
        }
        assert_eq!(
            calls(&transport, "getThreadName").last().unwrap(),
            &json!({"message_thread_id": 50})
        );
        // Another session's thread has the name now: neither is guessed.
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s3".into(), topic(52, "web · session-21"));
        assert_eq!(bridge.thread_now("web · session-21"), NamedThread::Several);
    }

    #[test]
    fn a_threads_earlier_names_are_kept_once_and_ten_at_most() {
        let mut kept = topic(50, "a");
        for name in ["b", "a", "b"] {
            kept.rename(name.into());
        }
        assert_eq!(
            (kept.name.as_str(), &kept.former[..]),
            ("b", &["a".to_owned()][..])
        );
        for i in 0..20 {
            kept.rename(format!("n{i}"));
        }
        assert_eq!(kept.former.len(), FORMER_KEPT);
        assert_eq!(kept.former.last().unwrap(), "n18");
    }

    #[test]
    fn places_are_kept_two_hundred_at_most_and_go_with_unlink() {
        let (bridge, _, host) = bridge(10.0);
        {
            let mut state = bridge.state.lock().unwrap();
            for i in 0..205 {
                let mut kept = topic(i, "");
                kept.used = i as f64;
                state.topics.insert(format!("s{i}"), kept);
            }
            bridge.keep_topics(&mut state);
        }
        let saved = host.saved.lock().unwrap().clone().unwrap();
        assert_eq!(saved.topics.len(), 200);
        assert!(!saved.topics.contains_key("s4"), "the oldest go");
        assert!(saved.topics.contains_key("s5"));
        // Kept in phone.json and read back as they were; a file from before has none.
        let text = serde_json::to_string(&saved).unwrap();
        assert_eq!(serde_json::from_str::<Stored>(&text).unwrap(), saved);
        assert!(
            serde_json::from_str::<Stored>(r#"{"bot":"b"}"#)
                .unwrap()
                .topics
                .is_empty()
        );
        // Unlinked while an album still comes: it goes nowhere, and what this
        // run learned of the chat goes with the link.
        bridge.publish(&[working("s1", "web")]);
        bridge.handle(&album_photo(1, "g1", "a", Some("look")));
        bridge
            .state
            .lock()
            .unwrap()
            .figure_missed
            .insert("s1".into(), 1000.0);
        bridge.unlink();
        {
            let state = bridge.state.lock().unwrap();
            assert!(state.topics.is_empty());
            assert!(state.albums.is_empty() && state.figure_missed.is_empty());
            assert_eq!((state.threads_seen, state.threads_failed), (None, None));
        }
        assert_eq!(*host.saved.lock().unwrap(), Some(Stored::default()));
        thread::sleep(ALBUM_WAIT * 2);
        assert!(host.replied.lock().unwrap().is_empty());
    }

    #[test]
    fn a_bots_token_says_whether_it_has_threads() {
        let (bridge, transport, _) = bridge(10.0);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(5, "web"));
        *transport.topics.lock().unwrap() = true;
        assert!(bridge.use_token(TOKEN).threads);
        assert_eq!(
            bridge.state.lock().unwrap().topics.len(),
            1,
            "the same bot keeps its threads"
        );
        bridge.state.lock().unwrap().bot = Some("other_bot".into());
        *transport.topics.lock().unwrap() = false;
        assert!(!bridge.use_token(TOKEN).threads);
        assert!(
            bridge.state.lock().unwrap().topics.is_empty(),
            "another bot's threads aren't in its chat"
        );
        // An answer about the bot before, that comes after this token was given, says nothing.
        bridge.saw_bot(
            &json!({"has_topics_enabled": true}),
            Some("999:AAoldtokenoldtokenoldtokenoldtoken00"),
        );
        assert!(!bridge.status().threads);
        bridge.saw_bot(&json!({"has_topics_enabled": true}), Some(TOKEN));
        assert!(bridge.status().threads);
        // A token read from the store: getMe says, also while nothing is listened to.
        let transport = Arc::new(FakeTransport::default());
        *transport.topics.lock().unwrap() = true;
        let bridge = Bridge::new(
            Arc::new(FakeHost::default()),
            Arc::new(FakeApi(transport)),
            Stored::default(),
            None,
            Settings::default(),
        );
        bridge.token_loaded(Some(TOKEN.into()));
        eventually("threads", || bridge.status().threads);
        // An answer that comes after Unlink says nothing.
        bridge.unlink();
        bridge.saw_bot(&json!({"has_topics_enabled": true}), Some(TOKEN));
        assert!(!bridge.status().threads);
    }

    #[test]
    fn a_photo_from_the_phone_goes_to_its_session_with_its_caption() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.publish(&[working("s1", "web")]);
        bridge.handle(
            &json!({"update_id": 5, "message": {"message_id": 9, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
            "caption": "what’s wrong here?",
            "photo": [{"file_id": "small", "width": 90, "height": 60},
                      {"file_id": "big", "width": 1280, "height": 853}]}}),
        );
        eventually("delivered", || host.replied.lock().unwrap().len() == 1);
        assert_eq!(
            host.replied.lock().unwrap()[0],
            ("s1".to_owned(), "what’s wrong here?".to_owned())
        );
        assert_eq!(host.pictures.lock().unwrap()[0], ["/tmp/phone-1.jpg"]);
        assert_eq!(
            calls(&transport, "getFile")[0]["file_id"],
            "big",
            "the largest size"
        );
        assert_eq!(calls(&transport, "download"), [json!("photos/big.jpg")]);
        assert_eq!(*host.kept.lock().unwrap(), [4]);
        eventually("told so", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "Sent to web with a picture.")
        });
        // An image sent as a file, without words, waits while two sessions could take it.
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        bridge.handle(
            &json!({"update_id": 6, "message": {"message_id": 10, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
            "document": {"file_id": "doc", "mime_type": "image/png"}}}),
        );
        // It waits a moment for words that may follow it first.
        eventually("asked", || {
            flush(&bridge);
            text(sent_messages(&transport).last().unwrap()) == messages::WHICH_ONE
        });
        assert_eq!(host.replied.lock().unwrap().len(), 1, "it waits");
        press(&bridge, &transport, "Claude Code · api");
        eventually("delivered", || host.replied.lock().unwrap().len() == 2);
        assert_eq!(
            host.replied.lock().unwrap()[1],
            ("s2".to_owned(), String::new())
        );
        assert_eq!(host.pictures.lock().unwrap()[1], ["/tmp/phone-2.jpg"]);
        // A file that isn't a picture: neither it nor its words go, and the
        // person is told so where they sent it.
        bridge.handle(
            &json!({"update_id": 7, "message": {"message_id": 11, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
            "message_thread_id": 77, "is_topic_message": true, "caption": "read this",
            "document": {"file_id": "zip", "mime_type": "application/zip"}}}),
        );
        flush(&bridge);
        let said = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&said), messages::NOT_PICTURE);
        assert_eq!(
            text(&said),
            "Only photos and voice notes reach a session from here. That file stayed in Telegram."
        );
        assert_eq!(thread_in(&said), Some(77));
        thread::sleep(Duration::from_millis(50));
        assert_eq!(host.replied.lock().unwrap().len(), 2);
        assert_eq!(calls(&transport, "getFile").len(), 2);
        // Nor a picture of a kind a session can't be given (HEIC), a PDF or a video.
        let before = sent_messages(&transport).len();
        for (n, kind, file) in [
            (
                12,
                "document",
                json!({"file_id": "heic", "mime_type": "image/heic"}),
            ),
            (
                13,
                "document",
                json!({"file_id": "pdf", "mime_type": "application/pdf"}),
            ),
            (14, "video", json!({"file_id": "mov", "duration": 3})),
        ] {
            let mut message = json!({"update_id": n, "message": {"message_id": n, "date": 1000,
                "chat": {"id": 555, "type": "private"}, "from": {"id": 555}, "caption": "look"}});
            message["message"][kind] = file;
            bridge.handle(&message);
        }
        flush(&bridge);
        thread::sleep(Duration::from_millis(50));
        assert_eq!(calls(&transport, "getFile").len(), 2);
        assert_eq!(host.replied.lock().unwrap().len(), 2);
        let said = sent_messages(&transport);
        assert_eq!(said.len(), before + 3);
        assert!(
            said[before..]
                .iter()
                .all(|m| text(m) == messages::NOT_PICTURE)
        );
        // A photo in a session's thread goes to that session.
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(77, "web"));
        let mut photo = in_thread("", 77);
        photo["message"]["caption"] = json!("and this one");
        photo["message"]["photo"] = json!([{"file_id": "third", "width": 10, "height": 10}]);
        photo["message"].as_object_mut().unwrap().remove("text");
        bridge.handle(&photo);
        eventually("delivered", || host.replied.lock().unwrap().len() == 3);
        assert_eq!(
            host.replied.lock().unwrap()[2],
            ("s1".to_owned(), "and this one".to_owned())
        );
        assert_eq!(host.pictures.lock().unwrap()[2], ["/tmp/phone-3.jpg"]);
        eventually("a 👍 in the thread", || reacted(&transport) == [9]);
    }

    #[test]
    fn screen_sends_a_screenshot_unless_settings_say_no() {
        let (bridge, transport, host) = bridge(10.0);
        let ask = in_thread("/screen", 42);
        bridge.state.lock().unwrap().settings.screenshots = false;
        bridge.handle(&ask);
        flush(&bridge);
        let off = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&off), messages::SCREEN_OFF);
        assert_eq!(thread_in(&off), Some(42));
        assert!(transport.uploads.lock().unwrap().is_empty());
        // On: the picture, in the thread it was asked in.
        bridge.state.lock().unwrap().settings.screenshots = true;
        *host.screen.lock().unwrap() = Some(b"\x89PNG screen".to_vec());
        bridge.handle(&ask);
        eventually("sent", || !transport.uploads.lock().unwrap().is_empty());
        let (method, fields, files) = transport.uploads.lock().unwrap()[0].clone();
        assert_eq!(method, "sendPhoto");
        assert!(fields.contains(&("caption".into(), "Screen of <b>PC</b> · 10:00".into())));
        assert!(fields.contains(&("parse_mode".into(), "HTML".into())));
        assert!(fields.contains(&("message_thread_id".into(), "42".into())));
        assert_eq!(files[0].name, "screen.png");
        // Refused as a photo: it goes as a file.
        transport.refuse_files.lock().unwrap().insert(
            "sendPhoto".into(),
            "Bad Request: PHOTO_INVALID_DIMENSIONS".into(),
        );
        bridge.handle(&ask);
        eventually("as a file", || {
            transport
                .uploads
                .lock()
                .unwrap()
                .iter()
                .any(|u| u.0 == "sendDocument" && u.2[0].field == "document")
        });
        // Too big for a photo: a file at once.
        transport.refuse_files.lock().unwrap().clear();
        let before = transport.uploads.lock().unwrap().len();
        let mut big = b"\x89PNG".to_vec();
        big.resize(PHOTO_LIMIT as usize + 1, 0);
        *host.screen.lock().unwrap() = Some(big);
        bridge.handle(&ask);
        eventually("one file", || {
            transport.uploads.lock().unwrap().len() == before + 1
        });
        assert_eq!(transport.uploads.lock().unwrap()[before].0, "sendDocument");
        // Not taken: it says so.
        *host.screen.lock().unwrap() = None;
        bridge.handle(&ask);
        eventually("said", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == messages::SCREEN_FAILED && thread_in(m) == Some(42))
        });
        // On Wayland with no tool that can take it, it says why.
        *host.no_screen.lock().unwrap() = Some(ShotFailure::NoTool);
        bridge.handle(&ask);
        eventually("said why", || {
            sent_messages(&transport).iter().any(|m| {
                text(m) == "Couldn’t take a screenshot. On Wayland Openbar needs grim or Spectacle."
                    && thread_in(m) == Some(42)
            })
        });
        // With Don't send code on, no screenshot is taken, and it says so.
        let shots = *host.shots.lock().unwrap();
        let uploads = transport.uploads.lock().unwrap().len();
        *host.screen.lock().unwrap() = Some(b"\x89PNG screen".to_vec());
        bridge.state.lock().unwrap().settings.hide_code = true;
        bridge.handle(&ask);
        flush(&bridge);
        thread::sleep(Duration::from_millis(50));
        let said = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(
            text(&said),
            "Screenshots from the phone are off while Don’t send code is on."
        );
        assert_eq!(thread_in(&said), Some(42));
        assert_eq!(*host.shots.lock().unwrap(), shots);
        assert_eq!(transport.uploads.lock().unwrap().len(), uploads);
    }

    /// git in a test's checkout, with someone to commit as.
    fn git_in(folder: &std::path::Path, args: &[&str]) {
        let git = crate::sessions::worktree::git_executable().expect("git for the test");
        let done = std::process::Command::new(git)
            .arg("-C")
            .arg(folder)
            .args(args)
            .env("GIT_CONFIG_NOSYSTEM", "1")
            .env("GIT_AUTHOR_NAME", "t")
            .env("GIT_AUTHOR_EMAIL", "t@t")
            .env("GIT_COMMITTER_NAME", "t")
            .env("GIT_COMMITTER_EMAIL", "t@t")
            .output()
            .unwrap();
        assert!(done.status.success(), "git {args:?}");
    }

    #[test]
    fn diff_sends_a_sessions_changes_in_its_thread() {
        let base = picture_folder("diff", &[]);
        let repo = base.join("web");
        std::fs::create_dir_all(&repo).unwrap();
        std::fs::write(repo.join("a.txt"), "one\n").unwrap();
        git_in(&repo, &["init", "-q"]);
        git_in(&repo, &["add", "-A"]);
        git_in(&repo, &["commit", "-q", "-m", "first"]);
        let (bridge, transport, _host) = threaded(false);
        let mut web = working("s1", "web");
        web.cwd = repo.to_string_lossy().into_owned();
        let mut far = working("s2", "far");
        far.remote = Some("build-box".into());
        let mut loose = working("s3", "loose");
        loose.cwd = base.to_string_lossy().into_owned();
        bridge.publish(&[web, far, loose]);
        {
            let mut state = bridge.state.lock().unwrap();
            state.topics.insert("s1".into(), topic(71, "web"));
            state.topics.insert("s2".into(), topic(72, "far"));
            state.topics.insert("s3".into(), topic(73, "loose"));
        }
        let last = || sent_messages(&transport).last().cloned().unwrap();
        // Not in a session's thread: where to write it.
        type_text(&bridge, "/diff", None);
        flush(&bridge);
        assert_eq!(text(&last()), super::super::diff::WHERE);
        // Nothing changed yet.
        bridge.handle(&in_thread("/diff", 71));
        eventually("no changes", || {
            text(&last()) == "web has no uncommitted changes."
        });
        assert_eq!(thread_in(&last()), Some(71));
        // A short change: under its summary, colored as a diff.
        std::fs::write(repo.join("a.txt"), "one\ntwo <b>\n").unwrap();
        bridge.handle(&in_thread("/diff", 71));
        eventually("the diff", || text(&last()).contains("language-diff"));
        assert!(
            text(&last()).starts_with(
                "<b>web</b> · 1 file · +1 −0\n+1 −0 a.txt\n\n<pre><code class=\"language-diff\">"
            ),
            "{}",
            text(&last())
        );
        assert!(text(&last()).contains("+two &lt;b&gt;"), "escaped");
        assert_eq!(thread_in(&last()), Some(71));
        assert!(
            transport.uploads.lock().unwrap().is_empty(),
            "no file for a short one"
        );
        // Four files: the summary, then the diff as a file in the same thread.
        for name in ["b.txt", "c.txt", "d.txt"] {
            std::fs::write(repo.join(name), "new\n").unwrap();
        }
        bridge.handle(&in_thread("/diff", 71));
        eventually("the file", || !transport.uploads.lock().unwrap().is_empty());
        assert!(
            text(&last()).starts_with("<b>web</b> · 4 files · +4 −0"),
            "{}",
            text(&last())
        );
        let (method, fields, files) = transport.uploads.lock().unwrap()[0].clone();
        assert_eq!(method, "sendDocument");
        assert_eq!(files[0].field, "document");
        assert_eq!(files[0].name, "web.diff");
        assert_eq!(files[0].mime, "text/x-diff");
        assert!(String::from_utf8_lossy(&files[0].data).contains("+new"));
        assert!(fields.contains(&("message_thread_id".into(), "71".into())));
        // Another host's session, a folder outside git, and Don't send code.
        bridge.handle(&in_thread("/diff", 72));
        flush(&bridge);
        assert_eq!(
            text(&last()),
            "far runs on another computer. Look at its changes there."
        );
        bridge.handle(&in_thread("/diff", 73));
        eventually("not a repo", || {
            text(&last()) == "loose’s folder isn’t a git repository."
        });
        bridge.state.lock().unwrap().settings.hide_code = true;
        bridge.handle(&in_thread("/diff", 71));
        flush(&bridge);
        assert_eq!(text(&last()), super::super::diff::HIDDEN);
        assert_eq!(
            transport.uploads.lock().unwrap().len(),
            1,
            "nothing more went"
        );
        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn a_diff_doesnt_go_when_dont_send_code_came_on_while_git_ran() {
        let base = picture_folder("diff-late", &[]);
        let repo = base.join("web");
        std::fs::create_dir_all(&repo).unwrap();
        std::fs::write(repo.join("a.txt"), "one\n").unwrap();
        git_in(&repo, &["init", "-q"]);
        git_in(&repo, &["add", "-A"]);
        git_in(&repo, &["commit", "-q", "-m", "first"]);
        for name in ["a.txt", "b.txt", "c.txt", "d.txt"] {
            std::fs::write(repo.join(name), "changed\n").unwrap();
        }
        let changes = super::super::diff::collect(&repo.to_string_lossy()).unwrap();
        let (bridge, transport, _host) = threaded(false);
        let to = To {
            chat: 555,
            thread: Some(71),
        };
        // Collected while it was off; on by the time the diff would go.
        bridge.state.lock().unwrap().settings.hide_code = true;
        let said = bridge.send_diff(transport.as_ref(), to, &changes);
        assert_eq!(said.as_deref(), Some(super::super::diff::HIDDEN));
        assert!(
            calls(&transport, "sendMessage").is_empty(),
            "no summary went"
        );
        assert!(transport.uploads.lock().unwrap().is_empty(), "no file went");
        // Off again: the summary and the file go.
        bridge.state.lock().unwrap().settings.hide_code = false;
        assert_eq!(bridge.send_diff(transport.as_ref(), to, &changes), None);
        assert_eq!(calls(&transport, "sendMessage").len(), 1);
        assert_eq!(transport.uploads.lock().unwrap().len(), 1);
        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn a_turn_sends_only_the_files_its_own_words_name() {
        let dir = picture_folder("own-words", &[("report.pdf", 9)]);
        let d = dir.to_string_lossy().into_owned();
        let mut s = working("s1", "web");
        s.cwd = d.clone();
        s.turn_started = Some(10.0);
        s.last_text = Some(format!("Done: [report]({d}/report.pdf)"));
        // Said in the turn before: this turn only ran a command.
        s.last_text_at = Some(2.0);
        let names = |s: &Session| -> Vec<String> {
            turn_pictures(s, &home(), false)
                .iter()
                .map(|p| p.path.rsplit('/').next().unwrap_or_default().to_owned())
                .collect()
        };
        assert!(
            names(&s).is_empty(),
            "the turn before's file doesn't go again"
        );
        s.last_text_at = Some(12.0);
        assert_eq!(
            names(&s),
            vec!["report.pdf".to_owned()],
            "its own words' file goes"
        );
    }

    #[test]
    fn files_a_turn_links_go_as_documents_after_its_pictures() {
        let dir = picture_folder(
            "linked",
            &[
                ("report.pdf", 9),
                ("build.log", 9),
                ("a.png", 9),
                ("credentials.json", 9),
                ("v.txt", 9),
                ("w.txt", 9),
                ("x.txt", 9),
                ("y.txt", 9),
                ("z.txt", 9),
            ],
        );
        std::fs::create_dir_all(dir.join(".cache")).unwrap();
        std::fs::write(dir.join(".cache").join("r.pdf"), [7u8; 9]).unwrap();
        let d = dir.to_string_lossy().into_owned();
        let (bridge, transport, host) = bridge(400.0);
        let mut s = working("s1", "web");
        s.cwd = d.clone();
        let said = format!(
            "Done: [report]({d}/report.pdf), [log](<{d}/build.log>), see a.png, \
             [hidden]({d}/.cache/r.pdf), [secret]({d}/credentials.json) and `[not this]({d}/v.txt)`."
        );
        turn(&bridge, &host, &mut s, 990.0, &said);
        let pairs = |from: usize| uploaded(&transport, from);
        let owned = |list: &[(&str, &str)]| -> Vec<(String, Vec<String>)> {
            list.iter()
                .map(|(m, n)| ((*m).to_owned(), vec![(*n).to_owned()]))
                .collect()
        };
        assert_eq!(
            pairs(0),
            owned(&[
                ("sendPhoto", "a.png"),
                ("sendDocument", "report.pdf"),
                ("sendDocument", "build.log")
            ]),
            "the picture, then the files; nothing hidden, secret or shown as code"
        );
        {
            let uploads = transport.uploads.lock().unwrap();
            assert_eq!(uploads[1].2[0].field, "document");
            assert_eq!(uploads[1].2[0].mime, "application/pdf");
            assert_eq!(uploads[2].2[0].mime, "text/plain");
        }
        // Don't send code: no pictures, and of the files only the PDF.
        bridge.state.lock().unwrap().settings.hide_code = true;
        turn(&bridge, &host, &mut s, 1010.0, &said);
        assert_eq!(pairs(3), owned(&[("sendDocument", "report.pdf")]));
        bridge.state.lock().unwrap().settings.hide_code = false;
        // Four files a turn.
        turn(
            &bridge,
            &host,
            &mut s,
            1030.0,
            &format!("[v]({d}/v.txt) [w]({d}/w.txt) [x]({d}/x.txt) [y]({d}/y.txt) [z]({d}/z.txt)"),
        );
        assert_eq!(
            pairs(4),
            owned(&[
                ("sendDocument", "v.txt"),
                ("sendDocument", "w.txt"),
                ("sendDocument", "x.txt"),
                ("sendDocument", "y.txt")
            ])
        );
        // A session on another host links its own files, not this computer's.
        s.remote = Some("build-box".into());
        turn(&bridge, &host, &mut s, 1050.0, &said);
        assert_eq!(transport.uploads.lock().unwrap().len(), 8);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A folder of pictures for a turn to name, made fresh.
    fn picture_folder(name: &str, files: &[(&str, usize)]) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("openbar-phone-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        for (file, size) in files {
            std::fs::write(dir.join(file), vec![7u8; *size]).unwrap();
        }
        dir
    }

    /// Made long before any turn the tests run.
    fn age(path: std::path::PathBuf) {
        std::fs::File::options()
            .write(true)
            .open(path)
            .unwrap()
            .set_modified(UNIX_EPOCH + Duration::from_secs(100))
            .unwrap();
    }

    /// A turn of `s` that starts at `began` and ends saying `said`.
    fn turn(bridge: &Bridge, host: &FakeHost, s: &mut Session, began: f64, said: &str) {
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.turn_started = Some(began);
        s.turn_completed = false;
        bridge.publish(std::slice::from_ref(s));
        later(host, 1.0);
        bridge.sync();
        flush(bridge);
        s.phase = crate::sessions::models::SessionPhase::Finished;
        s.turn_completed = true;
        // Ended now, after the bridge started, however early it began.
        s.turn_ended_at = Some((began + 8.0).max(host.now()));
        s.last_text = Some(said.into());
        bridge.publish(std::slice::from_ref(s));
        later(host, 1.0);
        bridge.sync();
        flush(bridge);
    }

    fn uploaded(transport: &FakeTransport, from: usize) -> Vec<(String, Vec<String>)> {
        transport.uploads.lock().unwrap()[from..]
            .iter()
            .map(|u| (u.0.clone(), u.2.iter().map(|f| f.name.clone()).collect()))
            .collect()
    }

    #[test]
    fn a_turns_pictures_follow_the_message_about_its_end() {
        let dir = picture_folder(
            "pictures",
            &[
                ("a.png", 9),
                ("b.jpg", 9),
                ("c.png", 9),
                ("d.png", 9),
                ("early.png", 9),
                ("old.png", 9),
                ("stale.png", 9),
                ("empty.png", 0),
                ("big.png", PHOTO_LIMIT as usize + 1),
            ],
        );
        // The reply's pictures go whatever their date; a command's only if it made them.
        age(dir.join("old.png"));
        age(dir.join("stale.png"));
        let (bridge, transport, host) = bridge(400.0);
        let mut s = working("s1", "web");
        s.cwd = dir.to_string_lossy().into_owned();
        s.timeline = vec![
            // Before the turn: not its command.
            crate::sessions::models::ToolUse::new(
                "t0",
                "Bash",
                Some("open early.png".into()),
                900.0,
            ),
            crate::sessions::models::ToolUse::new(
                "t1",
                "Bash",
                Some("ls stale.png empty.png && convert x.svg b.jpg && cp b.jpg c.png".into()),
                995.0,
            ),
        ];
        turn(
            &bridge,
            &host,
            &mut s,
            990.0,
            "Saved the chart as `a.png`. Also old.png, big.png and d.png.",
        );
        let order = methods(&transport);
        let end = order.iter().position(|m| m == "sendMessage").unwrap();
        let album = order.iter().position(|m| m == "sendMediaGroup").unwrap();
        assert!(end < album, "after the end: {order:?}");
        let (_, fields, files) = transport.uploads.lock().unwrap()[0].clone();
        let names: Vec<&str> = files.iter().map(|f| f.name.as_str()).collect();
        // Not the one over 10 MB, the empty one, the command's old one, nor one
        // past four (c.png).
        assert_eq!(names, ["a.png", "old.png", "d.png", "b.jpg"]);
        let parts: Vec<&str> = files.iter().map(|f| f.field.as_str()).collect();
        assert_eq!(parts, ["f0", "f1", "f2", "f3"]);
        assert_eq!(files[0].mime, "image/png");
        assert_eq!(files[3].mime, "image/jpeg");
        let media = &fields.iter().find(|(k, _)| k == "media").unwrap().1;
        assert_eq!(
            serde_json::from_str::<Value>(media).unwrap(),
            json!([{"type": "photo", "media": "attach://f0"}, {"type": "photo", "media": "attach://f1"},
                   {"type": "photo", "media": "attach://f2"}, {"type": "photo", "media": "attach://f3"}])
        );
        assert!(fields.contains(&("disable_notification".into(), "false".into())));
        // Don't send code: no pictures either.
        s.timeline.clear();
        bridge.state.lock().unwrap().settings.hide_code = true;
        turn(&bridge, &host, &mut s, 1010.0, "See a.png");
        assert_eq!(transport.uploads.lock().unwrap().len(), 1);
        // One picture Telegram won't take as a photo goes as a file.
        bridge.state.lock().unwrap().settings.hide_code = false;
        transport.refuse_files.lock().unwrap().insert(
            "sendPhoto".into(),
            "Bad Request: PHOTO_INVALID_DIMENSIONS".into(),
        );
        turn(&bridge, &host, &mut s, 1030.0, "See a.png");
        assert_eq!(
            uploaded(&transport, 1),
            [
                ("sendPhoto".to_owned(), vec!["a.png".to_owned()]),
                ("sendDocument".to_owned(), vec!["a.png".to_owned()])
            ]
        );
        assert_eq!(transport.uploads.lock().unwrap()[2].2[0].field, "document");
        // An album Telegram won't take: each picture on its own.
        {
            let mut refused = transport.refuse_files.lock().unwrap();
            refused.clear();
            refused.insert("sendMediaGroup".into(), "Bad Request: wrong file".into());
        }
        turn(&bridge, &host, &mut s, 1050.0, "See `a.png` and `d.png`.");
        assert_eq!(
            uploaded(&transport, 3),
            [
                (
                    "sendMediaGroup".to_owned(),
                    vec!["a.png".to_owned(), "d.png".to_owned()]
                ),
                ("sendPhoto".to_owned(), vec!["a.png".to_owned()]),
                ("sendPhoto".to_owned(), vec!["d.png".to_owned()])
            ]
        );
        // A session on another host names its own files, not this computer's.
        transport.refuse_files.lock().unwrap().clear();
        s.remote = Some("build-box".into());
        turn(&bridge, &host, &mut s, 1070.0, "See a.png");
        assert_eq!(transport.uploads.lock().unwrap().len(), 6);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_turns_pictures_go_in_its_thread() {
        let dir = picture_folder("thread-pictures", &[("chart.png", 9)]);
        let (bridge, transport, host) = threaded(false);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(50, "web"));
        let mut s = working("s1", "web");
        s.cwd = dir.to_string_lossy().into_owned();
        turn(&bridge, &host, &mut s, 990.0, "Drew `chart.png`.");
        let (method, fields, files) = transport.uploads.lock().unwrap()[0].clone();
        assert_eq!(
            (method.as_str(), files[0].name.as_str()),
            ("sendPhoto", "chart.png")
        );
        assert!(fields.contains(&("message_thread_id".into(), "50".into())));
        assert_eq!(
            thread_in(sent_messages(&transport).last().unwrap()),
            Some(50)
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A session `id` waiting on request `request`.
    fn asking(id: &str, request: &str) -> Session {
        let mut s = waiting(false);
        s.id = id.into();
        s.permission.as_mut().unwrap().request_id = request.into();
        s
    }

    #[test]
    fn threads_turned_on_in_botfather_are_found_within_a_minute() {
        let (bridge, transport, host) = bridge(400.0);
        *host.figure.lock().unwrap() = Some(FIGURE.to_vec());
        // Turned on after the start, when getMe said there were none.
        *transport.topics.lock().unwrap() = true;
        bridge.publish(&[asking("s1", "r1")]);
        bridge.sync();
        flush(&bridge);
        assert!(
            calls(&transport, "getMe").is_empty(),
            "not asked again within the minute"
        );
        assert_eq!(thread_in(sent_messages(&transport).last().unwrap()), None);
        assert!(!bridge.status().threads);
        // A minute on, the next session's first message asks first, and opens its thread.
        later(&host, 61.0);
        bridge.publish(&[asking("s1", "r1"), asking("s2", "r2")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "getMe").len(), 1);
        assert!(bridge.status().threads);
        let thread = bridge.state.lock().unwrap().topics["s2"].thread.unwrap();
        assert_eq!(
            thread_in(sent_messages(&transport).last().unwrap()),
            Some(thread)
        );
        assert_eq!(
            thread_in(calls(&transport, "sendPhoto").last().unwrap()),
            Some(thread),
            "its figure opens it"
        );
        // Threads on: not asked again, a minute on or not.
        later(&host, 61.0);
        bridge.publish(&[asking("s2", "r3")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "getMe").len(), 1);
    }

    #[test]
    fn settings_recheck_finds_threads_on_without_sending_a_message_and_stops() {
        let (bridge, transport, host) = bridge(400.0);
        bridge.state.lock().unwrap().transport = Some(transport.clone());
        *transport.topics.lock().unwrap() = true;
        later(&host, 10.0);
        bridge.check_threads_for_settings();
        assert_eq!(calls(&transport, "getMe").len(), 1);
        assert!(bridge.status().threads, "BotFather's yes shows right away");
        assert!(
            sent_messages(&transport).is_empty()
                && calls(&transport, "createForumTopic").is_empty(),
            "only getMe went out, nothing to the chat"
        );
        later(&host, 10.0);
        bridge.check_threads_for_settings();
        assert_eq!(
            calls(&transport, "getMe").len(),
            1,
            "threads on: not asked again"
        );
    }

    #[test]
    fn settings_recheck_spaces_out_its_asks_and_stops_when_unlinked() {
        let (bridge, transport, host) = bridge(400.0);
        bridge.state.lock().unwrap().transport = Some(transport.clone());
        later(&host, 10.0);
        bridge.check_threads_for_settings();
        bridge.check_threads_for_settings();
        assert_eq!(
            calls(&transport, "getMe").len(),
            1,
            "focus and timer close together ask once"
        );
        later(&host, 2.0);
        bridge.check_threads_for_settings();
        assert_eq!(
            calls(&transport, "getMe").len(),
            1,
            "still within a few seconds"
        );
        later(&host, 3.0);
        bridge.check_threads_for_settings();
        assert_eq!(
            calls(&transport, "getMe").len(),
            2,
            "a moment later it asks again"
        );

        *transport.me_offline.lock().unwrap() = true;
        later(&host, 10.0);
        bridge.check_threads_for_settings();
        assert_eq!(
            calls(&transport, "getMe").len(),
            3,
            "the failed ask still counts for spacing"
        );
        later(&host, 1.0);
        bridge.check_threads_for_settings();
        assert_eq!(calls(&transport, "getMe").len(), 3);
        *transport.me_offline.lock().unwrap() = false;

        bridge.unlink();
        later(&host, 30.0);
        bridge.check_threads_for_settings();
        assert_eq!(
            calls(&transport, "getMe").len(),
            3,
            "unlinked: nothing more is asked"
        );
    }

    #[test]
    fn a_bot_that_made_no_thread_tries_again_once_getme_says_threads_are_on() {
        let (bridge, transport, host) = threaded(false);
        *transport.no_threads.lock().unwrap() = Some("Bad Request: the chat is not a forum".into());
        bridge.publish(&[asking("s1", "r1")]);
        bridge.sync();
        flush(&bridge);
        assert!(!bridge.status().threads);
        // Telegram makes threads again (turned off and on in BotFather, say).
        *transport.no_threads.lock().unwrap() = None;
        later(&host, 30.0);
        bridge.publish(&[asking("s1", "r1"), asking("s2", "r2")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(
            calls(&transport, "createForumTopic").len(),
            1,
            "not within the minute"
        );
        later(&host, 31.0);
        bridge.publish(&[asking("s1", "r1"), asking("s2", "r2"), asking("s3", "r3")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "getMe").len(), 1);
        assert!(bridge.status().threads, "getMe's yes clears the refusal");
        let thread = bridge.state.lock().unwrap().topics["s3"].thread.unwrap();
        assert_eq!(
            thread_in(sent_messages(&transport).last().unwrap()),
            Some(thread)
        );
    }

    #[test]
    fn a_start_before_telegram_answered_asks_before_the_first_message() {
        let (bridge, transport, _) = threaded(false);
        {
            let mut state = bridge.state.lock().unwrap();
            state.threads = false;
            state.threads_seen = None;
        }
        bridge.publish(&[asking("s1", "r1")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(
            methods(&transport),
            ["getMe", "createForumTopic", "sendPhoto", "sendMessage"],
            "its figure in its thread, not in the chat"
        );
        let thread = bridge.state.lock().unwrap().topics["s1"].thread;
        assert!(thread.is_some());
        assert_eq!(thread_in(&sent_messages(&transport)[0]), thread);
        // Offline at the start: asked again a moment later, not before every message.
        let (bridge, transport, host) = threaded(false);
        {
            let mut state = bridge.state.lock().unwrap();
            state.threads = false;
            state.threads_seen = None;
        }
        *transport.me_offline.lock().unwrap() = true;
        bridge.publish(&[asking("s1", "r1")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "getMe").len(), 1);
        assert_eq!(thread_in(&sent_messages(&transport)[0]), None);
        later(&host, 2.0);
        bridge.publish(&[asking("s1", "r1"), asking("s2", "r2")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "getMe").len(), 1, "not within moments");
        *transport.me_offline.lock().unwrap() = false;
        later(&host, 4.0);
        bridge.publish(&[asking("s1", "r1"), asking("s2", "r2"), asking("s3", "r3")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(calls(&transport, "getMe").len(), 2);
        assert!(bridge.status().threads);
        let thread = bridge.state.lock().unwrap().topics["s3"].thread;
        assert!(thread.is_some());
        assert_eq!(thread_in(sent_messages(&transport).last().unwrap()), thread);
    }

    #[test]
    fn a_blocked_bot_keeps_its_threads() {
        let (bridge, transport, _) = threaded(false);
        *transport.no_threads.lock().unwrap() =
            Some("Forbidden: bot was blocked by the user".into());
        bridge.publish(&[asking("s1", "r1")]);
        bridge.sync();
        flush(&bridge);
        assert!(bridge.status().threads, "threads stay on");
        assert_eq!(bridge.status().problem.as_deref(), Some("blocked"));
        assert!(sent_messages(&transport).is_empty());
        assert!(calls(&transport, "sendPhoto").is_empty());
        bridge.sync();
        flush(&bridge);
        assert_eq!(
            calls(&transport, "createForumTopic").len(),
            1,
            "not tried again at every look"
        );
    }

    #[test]
    fn a_blocked_bot_shows_the_figure_once_unblocked() {
        let (bridge, transport, host) = bridge(400.0);
        *host.figure.lock().unwrap() = Some(FIGURE.to_vec());
        let blocked = "Forbidden: bot was blocked by the user";
        transport
            .refuse_files
            .lock()
            .unwrap()
            .insert("sendPhoto".into(), blocked.into());
        *transport.refuse.lock().unwrap() = Some(blocked.into());
        bridge.publish(&[asking("s1", "r1")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(bridge.status().problem.as_deref(), Some("blocked"));
        assert!(!bridge.state.lock().unwrap().topics["s1"].intro);
        assert!(sent_messages(&transport).is_empty());
        // Unblocked: the next message brings the figure first.
        transport.refuse_files.lock().unwrap().clear();
        *transport.refuse.lock().unwrap() = None;
        later(&host, 2.0);
        bridge.publish(&[asking("s1", "r2")]);
        bridge.sync();
        flush(&bridge);
        let tail: Vec<String> = methods(&transport).into_iter().rev().take(2).collect();
        assert_eq!(tail, ["sendMessage", "sendPhoto"]);
        assert!(bridge.state.lock().unwrap().topics["s1"].intro);
        assert_eq!(bridge.status().problem, None);
    }

    #[test]
    fn a_deleted_or_closed_topic_is_made_again() {
        assert!(lost_thread("Bad Request: message thread not found"));
        assert!(lost_thread("Bad Request: TOPIC_DELETED"));
        assert!(lost_thread("Bad Request: topic_closed"));
        assert!(!lost_thread("Forbidden: bot was blocked by the user"));
        for (n, reason) in ["Bad Request: TOPIC_DELETED", "Bad Request: TOPIC_CLOSED"]
            .into_iter()
            .enumerate()
        {
            let (bridge, transport, _) = threaded(false);
            bridge
                .state
                .lock()
                .unwrap()
                .topics
                .insert("s1".into(), topic(50, "web"));
            transport.lost.lock().unwrap().0.insert(50);
            *transport.gone_reason.lock().unwrap() = Some(reason.into());
            bridge.publish(&[asking("s1", &format!("r{n}"))]);
            bridge.sync();
            flush(&bridge);
            let thread = bridge.state.lock().unwrap().topics["s1"].thread.unwrap();
            assert_ne!(thread, 50, "{reason}");
            let sent = sent_messages(&transport);
            assert_eq!(sent.len(), 2, "{reason}");
            assert_eq!(thread_in(&sent[1]), Some(thread), "{reason}");
            assert_eq!(bridge.status().problem, None);
        }
    }

    #[test]
    fn a_thread_not_made_for_the_network_leaves_the_end_and_its_pictures_in_the_chat() {
        let dir = picture_folder("offline-thread", &[("chart.png", 9)]);
        // Offline, or Telegram says "too many requests" twice.
        for failure in [Failure::Network, Failure::TooMany(0)] {
            let (bridge, transport, host) = threaded(false);
            *transport.threads_offline.lock().unwrap() = Some(failure.clone());
            let mut s = working("s1", "web");
            s.cwd = dir.to_string_lossy().into_owned();
            turn(&bridge, &host, &mut s, 990.0, "Drew `chart.png`.");
            let end = sent_messages(&transport).last().cloned().unwrap();
            assert!(text(&end).contains("Finished."), "{end}");
            assert_eq!(thread_in(&end), None, "in the chat this time: {failure:?}");
            assert_eq!(
                uploaded(&transport, 0),
                [("sendPhoto".to_owned(), vec!["chart.png".to_owned()])]
            );
            assert_eq!(thread_in(&calls(&transport, "sendPhoto")[0]), None);
            assert!(bridge.state.lock().unwrap().topics["s1"].thread.is_none());
            // A request meanwhile isn't lost either: the chat too.
            s.permission = waiting(false).permission;
            bridge.publish(&[s.clone()]);
            later(&host, 2.0);
            bridge.sync();
            flush(&bridge);
            let asked = sent_messages(&transport).last().cloned().unwrap();
            assert!(text(&asked).contains("<pre>ls</pre>"), "{asked}");
            assert_eq!(thread_in(&asked), None);
            // Back online: the next message makes the thread, its figure first.
            *transport.threads_offline.lock().unwrap() = None;
            s.permission.as_mut().unwrap().request_id = "r2".into();
            bridge.publish(&[s.clone()]);
            later(&host, 2.0);
            bridge.sync();
            flush(&bridge);
            let thread = bridge.state.lock().unwrap().topics["s1"].thread.unwrap();
            let tail: Vec<String> = methods(&transport).into_iter().rev().take(3).collect();
            assert_eq!(tail, ["sendMessage", "sendPhoto", "createForumTopic"]);
            assert_eq!(
                thread_in(calls(&transport, "sendPhoto").last().unwrap()),
                Some(thread)
            );
            assert_eq!(
                thread_in(sent_messages(&transport).last().unwrap()),
                Some(thread)
            );
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn without_threads_an_old_thread_is_not_posted_in() {
        let (bridge, transport, _) = bridge(400.0);
        {
            let mut state = bridge.state.lock().unwrap();
            state.topics.insert("s1".into(), topic(50, "web"));
            state.topics.insert("s9".into(), topic(90, "old"));
        }
        // Renamed meanwhile: its thread isn't renamed while it isn't posted in.
        let mut renamed = asking("s1", "r1");
        renamed.name = "Fix the tests".into();
        bridge.publish(&[renamed]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(thread_in(&sent_messages(&transport)[0]), None);
        assert!(calls(&transport, "createForumTopic").is_empty());
        assert!(calls(&transport, "editForumTopic").is_empty());
        let state = bridge.state.lock().unwrap();
        assert_eq!(
            state.topics["s1"].thread,
            Some(50),
            "kept for when threads are back"
        );
        drop(state);
        // Nor a gone session's.
        assert_eq!(bridge.place(transport.as_ref(), "s9"), Ok(None));
        bridge.state.lock().unwrap().threads = true;
        assert_eq!(bridge.place(transport.as_ref(), "s9"), Ok(Some(90)));
        // Threads back: the thread takes the new name, once.
        bridge.sync();
        bridge.sync();
        flush(&bridge);
        assert_eq!(
            calls(&transport, "editForumTopic"),
            [json!({"chat_id": 555, "message_thread_id": 50, "name": "web · Fix the tests"})]
        );
    }

    #[test]
    fn a_figure_the_island_didnt_draw_is_asked_for_again_a_minute_later() {
        let (bridge, transport, host) = threaded(false);
        *host.figure.lock().unwrap() = None;
        bridge.publish(&[asking("s1", "r1")]);
        bridge.sync();
        flush(&bridge);
        let thread = bridge.state.lock().unwrap().topics["s1"].thread;
        assert!(thread.is_some());
        assert_eq!(
            thread_in(&sent_messages(&transport)[0]),
            thread,
            "the message goes on its own"
        );
        assert_eq!(*host.figures_asked.lock().unwrap(), 1);
        assert!(!bridge.state.lock().unwrap().topics["s1"].intro);
        // Within the minute: not asked again, so no message waits on the island.
        later(&host, 30.0);
        bridge.publish(&[asking("s1", "r2")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(*host.figures_asked.lock().unwrap(), 1);
        assert!(calls(&transport, "sendPhoto").is_empty());
        // A minute on, the island draws it: it goes before the next message.
        later(&host, 31.0);
        *host.figure.lock().unwrap() = Some(FIGURE.to_vec());
        bridge.publish(&[asking("s1", "r3")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(*host.figures_asked.lock().unwrap(), 2);
        let tail: Vec<String> = methods(&transport).into_iter().rev().take(2).collect();
        assert_eq!(tail, ["sendMessage", "sendPhoto"]);
        assert_eq!(thread_in(&calls(&transport, "sendPhoto")[0]), thread);
        assert!(bridge.state.lock().unwrap().topics["s1"].intro);
        // Shown: never again.
        later(&host, 61.0);
        bridge.publish(&[asking("s1", "r4")]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(*host.figures_asked.lock().unwrap(), 2);
    }

    #[test]
    fn the_figures_caption_fits_telegram() {
        let caption = |s: &Session, thread| messages::figure_caption(s, &display_name(s), thread);
        let mut s = working("s1", "web");
        // A long name is clipped; one that still doesn't fit stays out.
        s.name = "x".repeat(2000);
        assert_eq!(
            caption(&s, true),
            format!("<b>Claude Code</b> · web\n<i>{}</i>", "x".repeat(300))
        );
        s.name = "&".repeat(2000);
        assert_eq!(caption(&s, true), "<b>Claude Code</b> · web");
        assert_eq!(
            caption(&s, false),
            "<b>Claude Code</b> · web\n\n<i>Reply to its messages to write to it.</i>"
        );
        // A project too long for it: the tip alone, or nothing in a thread.
        s.project = "&".repeat(300);
        assert_eq!(caption(&s, true), "");
        assert_eq!(
            caption(&s, false),
            "<i>Reply to its messages to write to it.</i>"
        );
        for thread in [true, false] {
            assert!(caption(&s, thread).encode_utf16().count() <= messages::CAPTION_LIMIT);
        }
    }

    #[test]
    fn a_codex_or_powershell_command_names_its_pictures_too() {
        let dir = picture_folder(
            "shells",
            &[
                ("bash.png", 9),
                ("codex.png", 9),
                ("ps.png", 9),
                ("other.png", 9),
            ],
        );
        let (bridge, transport, host) = bridge(400.0);
        let mut s = working("s1", "web");
        s.cwd = dir.to_string_lossy().into_owned();
        s.timeline = vec![
            crate::sessions::models::ToolUse::new(
                "t1",
                "Bash",
                Some("cp a bash.png".into()),
                995.0,
            ),
            crate::sessions::models::ToolUse::new(
                "t2",
                "Command",
                Some("cp a codex.png".into()),
                995.0,
            ),
            crate::sessions::models::ToolUse::new(
                "t3",
                "PowerShell",
                Some("Copy-Item a ps.png".into()),
                995.0,
            ),
            crate::sessions::models::ToolUse::new("t4", "Read", Some("other.png".into()), 995.0),
        ];
        turn(&bridge, &host, &mut s, 990.0, "Done.");
        assert_eq!(
            uploaded(&transport, 0),
            [(
                "sendMediaGroup".to_owned(),
                vec![
                    "bash.png".to_owned(),
                    "codex.png".to_owned(),
                    "ps.png".to_owned()
                ]
            )]
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A photo of album `group` from the linked person.
    fn album_photo(n: i64, group: &str, file: &str, caption: Option<&str>) -> Value {
        let mut message = json!({"message_id": n, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
            "media_group_id": group, "photo": [{"file_id": file, "width": 10, "height": 10}]});
        if let Some(caption) = caption {
            message["caption"] = json!(caption);
        }
        json!({"update_id": n, "message": message})
    }

    #[test]
    fn an_album_goes_to_its_session_once_with_all_its_pictures() {
        let (bridge, transport, host) = bridge(10.0);
        bridge.publish(&[working("s1", "web")]);
        bridge.handle(&album_photo(1, "g1", "a", None));
        bridge.handle(&album_photo(2, "g1", "b", Some("two shots of the form")));
        eventually("delivered", || host.replied.lock().unwrap().len() == 1);
        assert_eq!(
            host.replied.lock().unwrap()[0],
            ("s1".to_owned(), "two shots of the form".to_owned()),
            "with the caption of whichever photo has one"
        );
        assert_eq!(
            host.pictures.lock().unwrap()[0],
            ["/tmp/phone-1.jpg", "/tmp/phone-2.jpg"]
        );
        eventually("told so", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "Sent to web with 2 pictures.")
        });
        thread::sleep(ALBUM_WAIT * 2);
        assert_eq!(host.replied.lock().unwrap().len(), 1, "once");
        // Two sessions could take it: one question for the whole album.
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        for (n, file) in [(3, "c"), (4, "d"), (5, "e")] {
            bridge.handle(&album_photo(n, "g2", file, None));
        }
        eventually("asked", || {
            flush(&bridge);
            sent_messages(&transport)
                .iter()
                .filter(|m| text(m) == messages::WHICH_ONE)
                .count()
                == 1
        });
        thread::sleep(ALBUM_WAIT * 2);
        flush(&bridge);
        assert_eq!(
            sent_messages(&transport)
                .iter()
                .filter(|m| text(m) == messages::WHICH_ONE)
                .count(),
            1
        );
        press(&bridge, &transport, "Claude Code · api");
        eventually("delivered", || host.replied.lock().unwrap().len() == 2);
        assert_eq!(
            host.replied.lock().unwrap()[1],
            ("s2".to_owned(), String::new())
        );
        assert_eq!(host.pictures.lock().unwrap()[1].len(), 3);
        eventually("told so", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == "Sent to api with 3 pictures.")
        });
        // Five at most, as a reply takes.
        bridge.publish(&[working("s1", "web")]);
        for n in 0..7 {
            bridge.handle(&album_photo(10 + n, "g3", &format!("f{n}"), None));
        }
        eventually("delivered", || host.replied.lock().unwrap().len() == 3);
        assert_eq!(host.pictures.lock().unwrap()[2].len(), PHONE_PICTURES);
        assert_eq!(calls(&transport, "getFile").len(), 2 + 3 + 5);
        // One that comes long after the last is another message.
        bridge.handle(&album_photo(20, "g4", "late1", Some("first")));
        later(&host, 2.0);
        bridge.handle(&album_photo(21, "g4", "late2", Some("second")));
        eventually("both", || host.replied.lock().unwrap().len() == 5);
        let mut late: Vec<String> = host.replied.lock().unwrap()[3..]
            .iter()
            .map(|r| r.1.clone())
            .collect();
        late.sort();
        assert_eq!(late, ["first", "second"]);
        let said = |words: &str| {
            sent_messages(&transport)
                .iter()
                .filter(|m| text(m) == words)
                .count()
        };
        // One can't be fetched: the others go, and the answer counts them.
        let one = said("Sent to web with a picture.");
        transport.missing.lock().unwrap().insert("m2".into());
        bridge.handle(&album_photo(30, "g5", "m1", None));
        bridge.handle(&album_photo(31, "g5", "m2", None));
        eventually("delivered", || host.replied.lock().unwrap().len() == 6);
        assert_eq!(host.pictures.lock().unwrap()[5].len(), 1);
        eventually("told so", || said("Sent to web with a picture.") == one + 1);
        // None can: it says so, and the words that came with them still go.
        transport
            .missing
            .lock()
            .unwrap()
            .extend(["m3".into(), "m4".into(), "m5".into()]);
        bridge.handle(&album_photo(32, "g6", "m3", Some("look")));
        bridge.handle(&album_photo(33, "g6", "m4", None));
        eventually("said", || said(messages::PICTURE_FAILED) == 1);
        eventually("the words alone", || {
            host.replied.lock().unwrap().len() == 7
        });
        assert_eq!(
            host.replied.lock().unwrap()[6],
            ("s1".to_owned(), "look".to_owned())
        );
        assert!(host.pictures.lock().unwrap()[6].is_empty());
        eventually("told so", || said("Sent to web.") == 1);
        // No words with them: only that it couldn't.
        bridge.handle(&album_photo(34, "g8", "m5", None));
        eventually("said", || said(messages::PICTURE_FAILED) == 2);
        thread::sleep(Duration::from_millis(100));
        assert_eq!(host.replied.lock().unwrap().len(), 7);
        // Files that aren't pictures, sent together: answered once.
        for n in 40..43 {
            bridge.handle(
                &json!({"update_id": n, "message": {"message_id": n, "date": 1000,
                "chat": {"id": 555, "type": "private"}, "from": {"id": 555},
                "media_group_id": "g7", "caption": "read these",
                "document": {"file_id": format!("pdf{n}"), "mime_type": "application/pdf"}}}),
            );
        }
        flush(&bridge);
        assert_eq!(said(messages::NOT_PICTURE), 1);
        thread::sleep(ALBUM_WAIT * 2);
        assert_eq!(host.replied.lock().unwrap().len(), 7);
    }

    #[test]
    fn an_album_in_a_thread_goes_to_its_session_and_is_answered_there() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web"), working("s2", "api")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s2".into(), topic(77, "api"));
        for (n, file) in [(1, "a"), (2, "b")] {
            let mut photo = album_photo(n, "g1", file, None);
            photo["message"]["message_thread_id"] = json!(77);
            photo["message"]["is_topic_message"] = json!(true);
            photo["message"]["reply_to_message"] = json!({"message_id": 77});
            bridge.handle(&photo);
        }
        eventually("delivered", || host.replied.lock().unwrap().len() == 1);
        assert_eq!(host.replied.lock().unwrap()[0].0, "s2");
        eventually("told so in the thread", || {
            sent_messages(&transport).is_empty() && {
                let mut ids = reacted(&transport);
                ids.sort();
                ids == [1, 2]
            }
        });
    }

    /// The agent writes entry `id` in `s`'s chat, now.
    fn say(s: &mut Session, host: &FakeHost, id: i64, text: &str, ends_turn: bool) {
        s.chat.push(crate::sessions::models::ChatMessage {
            id,
            role: ChatRole::Assistant,
            text: text.into(),
            images: Vec::new(),
            at: host.now(),
            ends_turn,
        });
    }

    /// Looks again a moment later, and sends what it would.
    fn look(bridge: &Bridge, host: &FakeHost, s: &Session, seconds: f64) {
        bridge.publish(std::slice::from_ref(s));
        later(host, seconds);
        bridge.sync();
        flush(bridge);
    }

    /// The session ends its turn; with `turn` its words are its chat's.
    fn finish(s: &mut Session) {
        s.phase = crate::sessions::models::SessionPhase::Finished;
        s.turn_completed = true;
        s.turn_ended_at = Some(1100.0);
    }

    #[test]
    fn what_a_session_writes_goes_to_its_thread_once_written() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        say(&mut s, &host, 1, "Words from before.", false);
        s.chat[0].at = 990.0;
        look(&bridge, &host, &s, 0.0);
        let thread = bridge.state.lock().unwrap().topics["s1"].thread;
        assert!(thread.is_some());
        assert!(
            sent_messages(&transport).is_empty(),
            "what was there already never comes"
        );
        // A reply with one after it is written: it goes, quietly, as written.
        say(&mut s, &host, 2, "Looking at **login.ts** & co.", false);
        say(&mut s, &host, 3, "Still", false);
        look(&bridge, &host, &s, 1.0);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 1);
        assert_eq!(text(&sent[0]), "Looking at <b>login.ts</b> &amp; co.");
        assert_eq!(thread_in(&sent[0]), thread);
        assert_eq!(sent[0]["disable_notification"], true);
        assert!(
            sent[0]["reply_markup"]["inline_keyboard"]
                .as_array()
                .unwrap()
                .is_empty()
        );
        // The last one may still grow: it goes once it stayed the same 4 s.
        look(&bridge, &host, &s, 2.0);
        assert_eq!(sent_messages(&transport).len(), 1);
        s.chat[2].text = "Still going".into();
        look(&bridge, &host, &s, 3.0);
        assert_eq!(
            sent_messages(&transport).len(),
            1,
            "it grew: it waits again"
        );
        look(&bridge, &host, &s, 3.0);
        assert_eq!(sent_messages(&transport).len(), 1);
        look(&bridge, &host, &s, 1.5);
        assert_eq!(
            text(sent_messages(&transport).last().unwrap()),
            "Still going"
        );
        // The words the turn ends on: only the end's message carries them, once.
        say(&mut s, &host, 4, "All **done**.", true);
        look(&bridge, &host, &s, 5.0);
        look(&bridge, &host, &s, 5.0);
        assert_eq!(sent_messages(&transport).len(), 2, "not on its own");
        finish(&mut s);
        look(&bridge, &host, &s, 1.0);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 3);
        assert_eq!(text(&sent[2]), "All <b>done</b>.");
        assert_eq!(thread_in(&sent[2]), thread);
        assert_eq!(sent[2]["disable_notification"], false, "a turn's end rings");
        look(&bridge, &host, &s, 10.0);
        assert_eq!(sent_messages(&transport).len(), 3);
        assert!(calls(&transport, "deleteMessage").is_empty());
        // Back at the computer: nothing; away again: from the newest on.
        *host.idle.lock().unwrap() = 0.0;
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.turn_completed = false;
        s.turn_started = Some(1200.0);
        say(&mut s, &host, 5, "Done while you were here.", false);
        say(&mut s, &host, 6, "This too.", false);
        look(&bridge, &host, &s, 1.0);
        *host.idle.lock().unwrap() = 400.0;
        look(&bridge, &host, &s, 1.0);
        look(&bridge, &host, &s, 5.0);
        assert_eq!(sent_messages(&transport).len(), 3, "no backlog");
        say(&mut s, &host, 7, "New after you left.", false);
        say(&mut s, &host, 8, "And this.", false);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(
            text(sent_messages(&transport).last().unwrap()),
            "New after you left."
        );
    }

    #[test]
    fn what_a_session_wrote_comes_before_what_it_asks() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "I'll push the branch.", false);
        look(&bridge, &host, &s, 1.0);
        assert!(sent_messages(&transport).is_empty(), "it may still grow");
        // It stops to ask: its words are written, and go before the request.
        let mut ask = waiting(false).permission.unwrap();
        ask.since = host.now();
        s.permission = Some(ask);
        s.phase = crate::sessions::models::SessionPhase::WaitingPermission;
        look(&bridge, &host, &s, 0.2);
        look(&bridge, &host, &s, 1.6);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 2);
        assert_eq!(text(&sent[0]), "I'll push the branch.");
        assert!(text(&sent[1]).starts_with("<b>Can I run this?</b>"));
    }

    #[test]
    fn a_reply_that_went_gives_way_to_the_end_that_carries_it() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        // Codex wrote its last words, the same for 4 s, before the turn was seen to end.
        say(&mut s, &host, 1, "Fixed it.", false);
        look(&bridge, &host, &s, 1.0);
        look(&bridge, &host, &s, 4.5);
        let went = sent_messages(&transport);
        assert_eq!(went.len(), 1);
        assert_eq!(text(&went[0]), "Fixed it.");
        finish(&mut s);
        look(&bridge, &host, &s, 1.0);
        // The quiet one gives way to the end, which rings.
        let first = methods(&transport)
            .iter()
            .position(|m| m == "sendMessage")
            .unwrap() as i64;
        assert_eq!(
            calls(&transport, "deleteMessage"),
            [json!({"chat_id": 555, "message_id": 101 + first})]
        );
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 2);
        assert_eq!(text(&sent[1]), "Fixed it.");
        assert_eq!(sent[1]["disable_notification"], false);
        let order = methods(&transport);
        assert!(
            order.iter().position(|m| m == "deleteMessage")
                < order.iter().rposition(|m| m == "sendMessage")
        );
    }

    #[test]
    fn the_end_carries_the_words_the_stop_hook_gave_before_the_chat_has_them() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "Working on it.", false);
        say(&mut s, &host, 2, "Running the tests.", false);
        look(&bridge, &host, &s, 1.0);
        look(&bridge, &host, &s, 4.5);
        assert_eq!(sent_messages(&transport).len(), 2);
        // The Stop hook says how the turn ended; the transcript hasn't caught up.
        let wrote = host.now();
        finish(&mut s);
        s.last_text = Some("All **done**.".into());
        look(&bridge, &host, &s, 1.0);
        assert_eq!(
            sent_messages(&transport).len(),
            2,
            "a moment for the transcript"
        );
        look(&bridge, &host, &s, 2.0);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 3);
        assert_eq!(text(&sent[2]), "All <b>done</b>.", "not the reply before");
        assert!(
            calls(&transport, "deleteMessage").is_empty(),
            "the reply that went was another"
        );
        // Now it has: those words came with the end, not again.
        say(&mut s, &host, 3, "All **done**.", false);
        s.chat[2].at = wrote;
        look(&bridge, &host, &s, 5.0);
        assert_eq!(sent_messages(&transport).len(), 3);
        // The next turn's words go on as before, past them.
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.turn_completed = false;
        s.turn_started = Some(host.now());
        later(&host, 1.0);
        say(&mut s, &host, 4, "Next turn.", false);
        say(&mut s, &host, 5, "More.", false);
        look(&bridge, &host, &s, 1.0);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 4, "the end's words not again: {sent:?}");
        assert_eq!(text(&sent[3]), "Next turn.");
    }

    #[test]
    fn words_written_on_the_way_go_before_the_end() {
        // The transcript has the turn's last words, or hasn't caught up yet.
        for caught_up in [true, false] {
            let (bridge, transport, host) = threaded(true);
            let mut s = working("s1", "web");
            look(&bridge, &host, &s, 0.0);
            say(&mut s, &host, 1, "Writing the tests.", false);
            look(&bridge, &host, &s, 1.0);
            assert!(sent_messages(&transport).is_empty(), "it may still grow");
            if caught_up {
                say(&mut s, &host, 2, "Added two tests.", false);
            }
            finish(&mut s);
            s.last_text = Some("Added two tests.".into());
            look(&bridge, &host, &s, 1.0);
            look(&bridge, &host, &s, 5.0);
            let sent = sent_messages(&transport);
            let said: Vec<(&str, bool)> = sent
                .iter()
                .map(|m| (text(m), m["disable_notification"] == true))
                .collect();
            assert_eq!(
                said,
                [("Writing the tests.", true), ("Added two tests.", false)],
                "caught up: {caught_up}"
            );
            assert!(calls(&transport, "deleteMessage").is_empty());
        }
    }

    fn ran(
        id: &str,
        name: &str,
        summary: &str,
        host: &FakeHost,
    ) -> crate::sessions::models::ToolUse {
        crate::sessions::models::ToolUse::new(id, name, Some(summary.into()), host.now())
    }

    fn texts_from(transport: &FakeTransport, from: usize) -> Vec<String> {
        sent_messages(transport)[from..]
            .iter()
            .map(|m| text(m).to_owned())
            .collect()
    }

    #[test]
    fn what_a_session_runs_goes_to_its_thread_between_its_words() {
        use crate::sessions::models::SessionPhase;
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        let thread = bridge.state.lock().unwrap().topics["s1"].thread;
        // It writes, then runs a tool: a tool after them says the words are
        // written, so they go at once. The step waits three seconds, for
        // words its transcript may still owe, then goes below them.
        say(&mut s, &host, 1, "Let me run the tests.", false);
        later(&host, 0.5);
        s.timeline
            .push(ran("t1", "Bash", "bun test\n  src/auth", &host));
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 0.1);
        assert_eq!(texts_from(&transport, 0), ["Let me run the tests."]);
        look(&bridge, &host, &s, 3.0);
        assert_eq!(
            texts_from(&transport, 0),
            [
                "Let me run the tests.",
                "◌ Bash <code>bun test src/auth</code>"
            ]
        );
        let sent = sent_messages(&transport);
        assert_eq!(thread_in(&sent[1]), thread);
        assert_eq!(sent[1]["disable_notification"], true, "steps never ring");
        // It ends and the next starts: the same message says so, edited, no
        // sooner than three seconds after it went.
        s.timeline[0].finished = Some(host.now());
        s.timeline.push(ran("t2", "Read", "src/a.ts", &host));
        look(&bridge, &host, &s, 1.0);
        assert!(calls(&transport, "editMessageText").is_empty(), "not yet");
        look(&bridge, &host, &s, 2.5);
        let edits = calls(&transport, "editMessageText");
        assert_eq!(edits.len(), 1);
        assert_eq!(
            text(&edits[0]),
            "✓ Bash <code>bun test src/auth</code>\n◌ Read <code>src/a.ts</code>"
        );
        assert_eq!(sent_messages(&transport).len(), 2, "no message more");
        // More words: what it runs next goes below them, and the turn's end
        // doesn't wait for it: its last steps go at once, before the end rings.
        s.timeline[1].finished = Some(host.now());
        say(&mut s, &host, 2, "Found it.", false);
        later(&host, 0.2);
        s.timeline.push(ran("t3", "Edit", "src/a.ts", &host));
        look(&bridge, &host, &s, 0.1);
        assert_eq!(texts_from(&transport, 2), ["Found it."]);
        s.timeline[2].finished = Some(host.now());
        s.timeline[2].failed = true;
        say(&mut s, &host, 3, "Fixed the login.", true);
        finish(&mut s);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(
            texts_from(&transport, 3),
            ["✗ Edit <code>src/a.ts</code>", "Fixed the login."]
        );
        let sent = sent_messages(&transport);
        assert_eq!(sent[3]["disable_notification"], true);
        assert_eq!(sent[4]["disable_notification"], false);
        // The first message said how its steps ended before the words below it.
        assert_eq!(
            text(calls(&transport, "editMessageText").last().unwrap()),
            "✓ Bash <code>bun test src/auth</code>\n✓ Read <code>src/a.ts</code>"
        );
        // Nothing more once it ended.
        let calls_then = transport.calls.lock().unwrap().len();
        look(&bridge, &host, &s, 10.0);
        assert_eq!(transport.calls.lock().unwrap().len(), calls_then);
    }

    #[test]
    fn steps_stay_below_the_words_written_before_them() {
        use crate::sessions::models::SessionPhase;
        // The hook told of the tool before the transcript gave the words
        // written just before it: the step waits for them.
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        let wrote = host.now();
        later(&host, 0.3);
        s.timeline.push(ran("t1", "Bash", "ls", &host));
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 0.1);
        assert!(sent_messages(&transport).is_empty(), "the step waits");
        say(&mut s, &host, 1, "Listing the folder.", false);
        s.chat[0].at = wrote;
        look(&bridge, &host, &s, 1.0);
        assert_eq!(texts_from(&transport, 0), ["Listing the folder."]);
        look(&bridge, &host, &s, 2.0);
        assert_eq!(
            texts_from(&transport, 0),
            ["Listing the folder.", "◌ Bash <code>ls</code>"]
        );
        assert!(calls(&transport, "deleteMessage").is_empty());
        // Words later still: the step that went moves below them.
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        let wrote = host.now();
        later(&host, 0.3);
        s.timeline.push(ran("t1", "Bash", "ls", &host));
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 3.1);
        assert_eq!(texts_from(&transport, 0), ["◌ Bash <code>ls</code>"]);
        say(&mut s, &host, 1, "Listing the folder.", false);
        s.chat[0].at = wrote;
        look(&bridge, &host, &s, 0.5);
        assert_eq!(
            texts_from(&transport, 1),
            ["Listing the folder.", "◌ Bash <code>ls</code>"]
        );
        assert_eq!(
            calls(&transport, "deleteMessage").len(),
            1,
            "the step above goes"
        );
    }

    #[test]
    fn steps_go_only_as_words_do() {
        use crate::sessions::models::SessionPhase;
        // Don't send code: "typing…" only.
        let (bridge, transport, host) = threaded(true);
        bridge.state.lock().unwrap().settings.hide_code = true;
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        later(&host, 0.5);
        s.timeline.push(ran("t1", "Bash", "rm -rf build", &host));
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 4.0);
        assert!(sent_messages(&transport).is_empty());
        assert!(!calls(&transport, "sendChatAction").is_empty());
        // At the computer: what ran meanwhile never comes once you're away.
        let (bridge, transport, host) = threaded(true);
        *host.idle.lock().unwrap() = 0.0;
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        later(&host, 0.5);
        s.timeline.push(ran("t1", "Bash", "ls", &host));
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 1.0);
        *host.idle.lock().unwrap() = 400.0;
        look(&bridge, &host, &s, 1.0);
        assert!(sent_messages(&transport).is_empty(), "no backlog");
        s.timeline[0].finished = Some(host.now());
        s.timeline.push(ran("t2", "Read", "a.ts", &host));
        look(&bridge, &host, &s, 3.5);
        assert_eq!(texts_from(&transport, 0), ["◌ Read <code>a.ts</code>"]);
        // Without threads the card tells of it instead.
        let (bridge, transport, host) = bridge_with(400.0, true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        s.timeline.push(ran("t1", "Bash", "ls", &host));
        s.current_tool = Some(s.timeline[0].clone());
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 5.0);
        assert!(
            sent_messages(&transport)
                .iter()
                .all(|m| !text(m).starts_with('◌'))
        );
    }

    #[test]
    fn steps_not_shown_yet_stay_home_once_code_may_not_go() {
        use crate::sessions::models::SessionPhase;
        // Sent always: Don't send code turned on while a step waits its
        // three seconds. It never goes.
        let (bridge, transport, host) = threaded(true);
        bridge.state.lock().unwrap().settings.send_always = true;
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        later(&host, 0.5);
        s.timeline.push(ran("t1", "Bash", "cat .env", &host));
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 1.0);
        bridge.state.lock().unwrap().settings.hide_code = true;
        look(&bridge, &host, &s, 3.0);
        assert!(sent_messages(&transport).is_empty(), "nothing went");
        // A message that went keeps what it showed: its last edit marks how
        // those steps ended, and the step not shown yet stays out of it.
        let (bridge, transport, host) = threaded(true);
        bridge.state.lock().unwrap().settings.send_always = true;
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        later(&host, 0.5);
        s.timeline.push(ran("t1", "Bash", "ls", &host));
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 3.0);
        assert_eq!(texts_from(&transport, 0), ["◌ Bash <code>ls</code>"]);
        s.timeline[0].finished = Some(host.now());
        s.timeline.push(ran("t2", "Bash", "cat .env", &host));
        look(&bridge, &host, &s, 1.0);
        assert!(calls(&transport, "editMessageText").is_empty(), "not yet");
        bridge.state.lock().unwrap().settings.hide_code = true;
        look(&bridge, &host, &s, 3.0);
        let edits: Vec<String> = calls(&transport, "editMessageText")
            .iter()
            .map(|m| text(m).to_owned())
            .collect();
        assert_eq!(edits, ["✓ Bash <code>ls</code>"]);
        assert_eq!(sent_messages(&transport).len(), 1);
    }

    #[test]
    fn steps_wait_with_the_end_for_the_words_the_transcript_owes() {
        use crate::sessions::models::SessionPhase;
        // It writes, runs a quick tool and ends: the Stop hook tells of the
        // end before the transcript has the words written before the tool.
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        let wrote = host.now();
        later(&host, 0.2);
        s.timeline.push(ran("t1", "Bash", "ls", &host));
        s.phase = SessionPhase::RunningTool;
        look(&bridge, &host, &s, 0.3);
        s.timeline[0].finished = Some(host.now());
        finish(&mut s);
        s.last_text = Some("Fixed it.".into());
        look(&bridge, &host, &s, 0.5);
        assert!(sent_messages(&transport).is_empty(), "the end waits");
        // It catches up: the words, the step after them, then the end.
        say(&mut s, &host, 1, "Writing the fix.", false);
        say(&mut s, &host, 2, "Fixed it.", true);
        s.chat[0].at = wrote;
        look(&bridge, &host, &s, 0.5);
        assert_eq!(
            texts_from(&transport, 0),
            ["Writing the fix.", "✓ Bash <code>ls</code>", "Fixed it."]
        );
        assert!(calls(&transport, "deleteMessage").is_empty());
        // It never catches up: the step goes with the end, before it, 2 s on.
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        s.timeline.push(ran("t1", "Bash", "ls", &host));
        s.timeline[0].finished = Some(host.now());
        finish(&mut s);
        s.last_text = Some("Fixed it.".into());
        look(&bridge, &host, &s, 0.5);
        look(&bridge, &host, &s, 1.0);
        assert!(sent_messages(&transport).is_empty());
        look(&bridge, &host, &s, 1.0);
        assert_eq!(
            texts_from(&transport, 0),
            ["✓ Bash <code>ls</code>", "Fixed it."]
        );
    }

    #[test]
    fn last_words_that_went_on_their_own_dont_come_again_with_an_unwanted_end() {
        let (bridge, transport, host) = threaded(true);
        bridge
            .state
            .lock()
            .unwrap()
            .settings
            .events
            .remove(&messages::Event::of_end(messages::End::Finished));
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "All done here.", false);
        look(&bridge, &host, &s, 1.0);
        look(&bridge, &host, &s, 4.5);
        assert_eq!(sent_messages(&transport).len(), 1, "the same for 4 s");
        finish(&mut s);
        s.last_text = Some("All done here.".into());
        look(&bridge, &host, &s, 1.0);
        look(&bridge, &host, &s, 5.0);
        assert_eq!(sent_messages(&transport).len(), 1, "not again");
    }

    #[test]
    fn words_before_a_stopped_turn_still_go() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "Halfway through the tests.", false);
        look(&bridge, &host, &s, 1.0);
        assert!(sent_messages(&transport).is_empty(), "it may still grow");
        // Esc or /stop: the turn stops with no end message to carry them.
        s.phase = crate::sessions::models::SessionPhase::Finished;
        s.turn_completed = false;
        look(&bridge, &host, &s, 1.0);
        assert!(messages::terminal(&s).is_none());
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 1);
        assert_eq!(text(&sent[0]), "Halfway through the tests.");
    }

    #[test]
    fn a_session_that_goes_and_comes_back_says_nothing_twice() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "Looking at the logs.", false);
        say(&mut s, &host, 2, "Found it.", false);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(sent_messages(&transport).len(), 1);
        // Its host went away a moment and came back with the same chat.
        bridge.publish(&[]);
        later(&host, 1.0);
        bridge.sync();
        flush(&bridge);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(sent_messages(&transport).len(), 1, "nothing again");
        say(&mut s, &host, 3, "Fixed.", false);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(text(sent_messages(&transport).last().unwrap()), "Found it.");
        // Places of sessions long gone go first, past the limit.
        {
            let mut state = bridge.state.lock().unwrap();
            for i in 0..SPOKEN_KEPT + 5 {
                state.spoken.insert(
                    format!("gone{i}"),
                    Spoken {
                        seen: i as f64,
                        ..Default::default()
                    },
                );
            }
        }
        look(&bridge, &host, &s, 1.0);
        let state = bridge.state.lock().unwrap();
        assert_eq!(state.spoken.len(), SPOKEN_KEPT);
        assert!(state.spoken.contains_key("s1"));
        assert!(!state.spoken.contains_key("gone5"));
        assert!(state.spoken.contains_key("gone6"));
    }

    #[test]
    fn typing_shows_with_dont_send_code_on() {
        let (bridge, transport, host) = threaded(true);
        bridge.state.lock().unwrap().settings.hide_code = true;
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        look(&bridge, &host, &s, 0.5);
        assert_eq!(calls(&transport, "sendChatAction").len(), 1);
        say(&mut s, &host, 1, "Reading `secret.rs`.", false);
        say(&mut s, &host, 2, "More.", false);
        look(&bridge, &host, &s, 5.0);
        assert!(sent_messages(&transport).is_empty(), "its words stay");
    }

    #[test]
    fn words_that_come_to_nothing_dont_go() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "```", false);
        say(&mut s, &host, 2, "Next.", false);
        say(&mut s, &host, 3, "After.", false);
        look(&bridge, &host, &s, 1.0);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 1, "{sent:?}");
        assert_eq!(text(&sent[0]), "Next.");
        finish(&mut s);
        s.last_text = Some("```".into());
        say(&mut s, &host, 4, "```", false);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(text(sent_messages(&transport).last().unwrap()), "Done.");
    }

    #[test]
    fn the_end_waits_a_moment_for_the_transcript() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "Looking.", false);
        say(&mut s, &host, 2, "Still looking.", false);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(sent_messages(&transport).len(), 1);
        // The Stop hook says the turn ended before the transcript has its last words.
        let wrote = host.now();
        finish(&mut s);
        s.last_text = Some("Fixed it.".into());
        look(&bridge, &host, &s, 0.5);
        assert_eq!(sent_messages(&transport).len(), 1, "it waits");
        let resync = bridge.state.lock().unwrap().resync_at;
        assert!(resync.is_some_and(|at| at - host.now() <= 0.5));
        // It catches up: the words on the way go, then the end.
        say(&mut s, &host, 3, "Writing the fix.", false);
        say(&mut s, &host, 4, "Fixed it.", false);
        s.chat[2].at = wrote;
        s.chat[3].at = wrote;
        look(&bridge, &host, &s, 0.5);
        let said: Vec<String> = sent_messages(&transport)
            .iter()
            .map(|m| text(m).to_owned())
            .collect();
        assert_eq!(
            said,
            [
                "Looking.",
                "Still looking.",
                "Writing the fix.",
                "Fixed it."
            ]
        );
        // It never catches up: the end goes anyway, 2 s on.
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        finish(&mut s);
        s.last_text = Some("Done for now.".into());
        look(&bridge, &host, &s, 0.5);
        look(&bridge, &host, &s, 1.0);
        assert!(sent_messages(&transport).is_empty());
        look(&bridge, &host, &s, 1.0);
        assert_eq!(
            text(sent_messages(&transport).last().unwrap()),
            "Done for now."
        );
    }

    #[test]
    fn a_session_first_seen_while_away_keeps_what_it_wrote_since_the_start() {
        let (bridge, transport, host) = threaded(true);
        later(&host, 5.0);
        let mut s = working("s2", "api");
        say(&mut s, &host, 1, "First words.", false);
        say(&mut s, &host, 2, "Second.", false);
        look(&bridge, &host, &s, 1.0);
        let thread = bridge.state.lock().unwrap().topics["s2"].thread;
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 1);
        assert_eq!(text(&sent[0]), "First words.");
        assert_eq!(thread_in(&sent[0]), thread);
    }

    #[test]
    fn with_its_end_unwanted_the_last_words_still_come_quietly() {
        let (bridge, transport, host) = threaded(true);
        bridge
            .state
            .lock()
            .unwrap()
            .settings
            .events
            .remove(&messages::Event::of_end(messages::End::Finished));
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "All done.", true);
        finish(&mut s);
        look(&bridge, &host, &s, 1.0);
        let sent = sent_messages(&transport);
        assert_eq!(sent.len(), 1);
        assert_eq!(text(&sent[0]), "All done.");
        assert_eq!(sent[0]["disable_notification"], true);
    }

    /// What went out from call `from` on: each message's words, each
    /// upload's files.
    fn sends(transport: &FakeTransport, from: usize) -> Vec<String> {
        let calls = transport.calls.lock().unwrap().clone();
        let uploads = transport.uploads.lock().unwrap().clone();
        let is_upload = |m: &str| matches!(m, "sendPhoto" | "sendMediaGroup" | "sendDocument");
        let mut next = calls[..from].iter().filter(|(m, _)| is_upload(m)).count();
        let mut out = Vec::new();
        for (method, body) in &calls[from..] {
            if method == "sendMessage" {
                out.push(format!("sendMessage {}", text(body)));
            } else if is_upload(method) {
                let names: Vec<String> = uploads[next].2.iter().map(|f| f.name.clone()).collect();
                next += 1;
                out.push(format!("{method} {}", names.join(",")));
            }
        }
        out
    }

    fn words(text: &str) -> String {
        format!("sendMessage {}", messages::agent_words(text))
    }

    #[test]
    fn pictures_named_on_the_way_follow_their_words_and_dont_come_again_at_the_end() {
        let dir = picture_folder(
            "on-the-way",
            &[
                ("a.png", 9),
                ("b.png", 9),
                ("c.png", 9),
                ("d.png", 9),
                ("e.png", 9),
            ],
        );
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        s.cwd = dir.to_string_lossy().into_owned();
        look(&bridge, &host, &s, 0.0);
        let thread = bridge.state.lock().unwrap().topics["s1"].thread.unwrap();
        let from = transport.calls.lock().unwrap().len();
        let uploads_from = transport.uploads.lock().unwrap().len();
        let first = "First try: file://localhost/a.png? No, `a.png`.";
        let second = "Then ![both](b.png) and c.png.";
        say(&mut s, &host, 1, first, false);
        say(&mut s, &host, 2, second, false);
        say(&mut s, &host, 3, "Checking.", false);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(
            sends(&transport, from),
            [
                words(first),
                "sendPhoto a.png".into(),
                words(second),
                "sendMediaGroup b.png,c.png".into(),
            ]
        );
        for (_, fields, _) in &transport.uploads.lock().unwrap()[uploads_from..] {
            assert!(fields.contains(&("disable_notification".into(), "true".into())));
            assert!(fields.contains(&("message_thread_id".into(), thread.to_string())));
        }
        // The end names them again and two more: one more goes, four a turn in all.
        let last = "Done: a.png, b.png, d.png and e.png.";
        say(&mut s, &host, 4, last, true);
        finish(&mut s);
        s.last_text = Some(last.into());
        look(&bridge, &host, &s, 1.0);
        let end = format!(
            "sendMessage {}",
            messages::chat_ended(messages::End::Finished, Some(last), false)
        );
        assert_eq!(
            sends(&transport, from)[4..],
            [words("Checking."), end, "sendPhoto d.png".into()]
        );
        // The next turn starts afresh.
        let from = transport.calls.lock().unwrap().len();
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.turn_completed = false;
        s.turn_started = Some(host.now());
        later(&host, 1.0);
        let again = "Again `a.png`.";
        say(&mut s, &host, 5, again, true);
        finish(&mut s);
        s.turn_ended_at = Some(host.now());
        s.last_text = Some(again.into());
        look(&bridge, &host, &s, 1.0);
        let end = format!(
            "sendMessage {}",
            messages::chat_ended(messages::End::Finished, Some(again), false)
        );
        assert_eq!(sends(&transport, from), [end, "sendPhoto a.png".into()]);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_picture_any_reply_of_the_turn_named_goes_with_its_end() {
        let dir = picture_folder(
            "any-reply",
            &[("early.png", 9), ("shot.png", 9), ("old.png", 9)],
        );
        // Without threads nothing goes on the way: the end brings them all.
        let (bridge, transport, host) = bridge_with(400.0, true);
        let mut s = working("s1", "web");
        s.cwd = dir.to_string_lossy().into_owned();
        say(&mut s, &host, 1, "Before this turn: old.png", false);
        s.chat[0].at = 980.0;
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 2, "Saved ![the result](<shot.png>)", false);
        say(&mut s, &host, 3, "And `early.png`.", false);
        look(&bridge, &host, &s, 5.0);
        assert!(
            transport.uploads.lock().unwrap().is_empty(),
            "the card tells it instead"
        );
        finish(&mut s);
        s.last_text = Some("All done.".into());
        look(&bridge, &host, &s, 1.0);
        let order = methods(&transport);
        let end = order.iter().rposition(|m| m == "sendMessage").unwrap();
        let album = order.iter().position(|m| m == "sendMediaGroup").unwrap();
        assert!(end < album, "after the end: {order:?}");
        assert_eq!(
            uploaded(&transport, 0),
            [(
                "sendMediaGroup".to_owned(),
                vec!["shot.png".to_owned(), "early.png".to_owned()]
            )]
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn with_its_end_unwanted_the_turns_pictures_still_come_quietly() {
        let dir = picture_folder("unwanted", &[("shot.png", 9)]);
        let unwanted = |bridge: &Bridge| {
            bridge
                .state
                .lock()
                .unwrap()
                .settings
                .events
                .remove(&messages::Event::of_end(messages::End::Finished));
        };
        let (bridge, transport, host) = threaded(true);
        unwanted(&bridge);
        let mut s = working("s1", "web");
        s.cwd = dir.to_string_lossy().into_owned();
        look(&bridge, &host, &s, 0.0);
        let from = transport.calls.lock().unwrap().len();
        let here = "Here: ![result](<shot.png>)";
        say(&mut s, &host, 1, here, true);
        finish(&mut s);
        look(&bridge, &host, &s, 1.0);
        assert_eq!(
            sends(&transport, from),
            [words(here), "sendPhoto shot.png".into()]
        );
        let (_, fields, _) = transport.uploads.lock().unwrap().last().cloned().unwrap();
        assert!(fields.contains(&("disable_notification".into(), "true".into())));
        // Its last words went on their own already, before the picture they
        // named was made: the picture still comes, alone.
        let from = transport.calls.lock().unwrap().len();
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.turn_completed = false;
        s.turn_started = Some(host.now());
        later(&host, 1.0);
        say(&mut s, &host, 2, "I'll save it as later.png", false);
        say(&mut s, &host, 3, "Saved.", false);
        look(&bridge, &host, &s, 1.0);
        look(&bridge, &host, &s, 5.0);
        std::fs::write(dir.join("later.png"), [7u8; 9]).unwrap();
        finish(&mut s);
        s.turn_ended_at = Some(host.now());
        look(&bridge, &host, &s, 1.0);
        assert_eq!(
            sends(&transport, from),
            [
                words("I'll save it as later.png"),
                words("Saved."),
                "sendPhoto later.png".into()
            ]
        );
        // Without threads, or with Don't send code, nothing comes.
        for threads in [false, true] {
            let (bridge, transport, host) = if threads {
                threaded(true)
            } else {
                bridge_with(400.0, true)
            };
            unwanted(&bridge);
            bridge.state.lock().unwrap().settings.hide_code = threads;
            let mut s = working("s1", "web");
            s.cwd = dir.to_string_lossy().into_owned();
            look(&bridge, &host, &s, 0.0);
            say(&mut s, &host, 1, "Here: shot.png", true);
            finish(&mut s);
            look(&bridge, &host, &s, 1.0);
            assert!(
                transport
                    .uploads
                    .lock()
                    .unwrap()
                    .iter()
                    .all(|(_, _, files)| files.iter().all(|f| f.name != "shot.png")),
                "threads {threads}"
            );
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// The agent's entry `id` in `s`'s chat, written at `at`.
    fn said_at(s: &mut Session, id: i64, at: f64, text: &str, ends_turn: bool) {
        s.chat.push(crate::sessions::models::ChatMessage {
            id,
            role: ChatRole::Assistant,
            text: text.into(),
            images: Vec::new(),
            at,
            ends_turn,
        });
    }

    #[test]
    fn a_clock_set_back_leaves_what_comes_after_it_news() {
        for threads in [false, true] {
            let (bridge, transport, host) = if threads {
                threaded(true)
            } else {
                bridge(400.0)
            };
            bridge.publish(&[]);
            bridge.sync();
            flush(&bridge);
            // The clock goes back an hour.
            later(&host, -3600.0);
            let mut s = working("s1", "web");
            s.turn_started = Some(host.now());
            look(&bridge, &host, &s, 0.0);
            // What it writes now goes to its thread...
            say(&mut s, &host, 1, "Looking at login.ts.", false);
            say(&mut s, &host, 2, "Still", false);
            look(&bridge, &host, &s, 1.0);
            if threads {
                assert!(
                    sent_messages(&transport)
                        .iter()
                        .any(|m| text(m) == "Looking at login.ts."),
                    "{:?}",
                    sent_messages(&transport)
                );
            }
            // ...and the end of its turn goes.
            later(&host, 2.0);
            s.phase = crate::sessions::models::SessionPhase::Finished;
            s.turn_completed = true;
            s.turn_ended_at = Some(host.now());
            s.last_text = Some("Fixed the build.".into());
            say(&mut s, &host, 3, "Fixed the build.", true);
            look(&bridge, &host, &s, 1.0);
            assert!(
                sent_messages(&transport)
                    .iter()
                    .any(|m| text(m).contains("Fixed the build")),
                "threads {threads}: {:?}",
                sent_messages(&transport)
            );
        }
    }

    #[test]
    fn an_end_from_before_the_start_never_goes_however_late_its_session_shows() {
        // Right after a restart the island may list a session only some looks
        // after the first, which saw nothing to mark as old.
        for threads in [false, true] {
            let (bridge, transport, host) = if threads {
                threaded(true)
            } else {
                bridge(400.0)
            };
            bridge.publish(&[]);
            bridge.sync();
            flush(&bridge);
            later(&host, 15.0);
            let mut old = working("s1", "web");
            old.phase = crate::sessions::models::SessionPhase::Finished;
            old.turn_completed = true;
            old.turn_started = Some(900.0);
            old.turn_ended_at = Some(950.0);
            old.last_text = Some("Done, approved-3.txt is there.".into());
            said_at(&mut old, 1, 950.0, "Done, approved-3.txt is there.", true);
            look(&bridge, &host, &old, 1.0);
            look(&bridge, &host, &old, 5.0);
            assert!(
                sent_messages(&transport)
                    .iter()
                    .all(|m| !text(m).contains("approved-3")),
                "threads {threads}: {:?}",
                sent_messages(&transport)
            );
            // A turn that begins and ends between two looks after the start still goes.
            let mut new = working("s2", "api");
            new.turn_started = Some(host.now());
            later(&host, 2.0);
            new.phase = crate::sessions::models::SessionPhase::Finished;
            new.turn_completed = true;
            new.turn_ended_at = Some(host.now());
            new.last_text = Some("Fixed the build.".into());
            said_at(&mut new, 1, host.now(), "Fixed the build.", true);
            bridge.publish(&[old.clone(), new]);
            later(&host, 1.0);
            bridge.sync();
            flush(&bridge);
            let ends: Vec<Value> = sent_messages(&transport)
                .into_iter()
                .filter(|m| text(m).contains("Fixed the build") || text(m).contains("approved-3"))
                .collect();
            assert_eq!(ends.len(), 1, "threads {threads}: {ends:?}");
            assert!(text(&ends[0]).contains("Fixed the build"));
        }
        // Switched off and on again: what ended meanwhile stays unsaid, listed late or not.
        let (bridge, transport, host) = bridge(400.0);
        bridge.publish(&[]);
        bridge.sync();
        flush(&bridge);
        let on = bridge.state.lock().unwrap().settings.clone();
        bridge.set_settings(Settings {
            enabled: false,
            ..on.clone()
        });
        later(&host, 30.0);
        let ended_at = host.now();
        later(&host, 30.0);
        bridge.set_settings(on);
        bridge.publish(&[]);
        bridge.sync();
        flush(&bridge);
        later(&host, 5.0);
        let mut off = working("s3", "docs");
        off.phase = crate::sessions::models::SessionPhase::Finished;
        off.turn_completed = true;
        off.turn_started = Some(ended_at - 10.0);
        off.turn_ended_at = Some(ended_at);
        off.last_text = Some("Wrote the docs.".into());
        look(&bridge, &host, &off, 1.0);
        assert!(
            sent_messages(&transport)
                .iter()
                .all(|m| !text(m).contains("Wrote the docs")),
            "{:?}",
            sent_messages(&transport)
        );
    }

    #[test]
    fn words_from_before_the_start_never_go_however_late_the_transcript_is_read() {
        let (bridge, transport, host) = threaded(true);
        // Listed at the first look before its transcript was read: no words yet.
        let mut s = working("s1", "web");
        s.phase = crate::sessions::models::SessionPhase::Idle;
        s.turn_started = Some(900.0);
        look(&bridge, &host, &s, 0.0);
        later(&host, 15.0);
        said_at(
            &mut s,
            1,
            900.0,
            "Taking a screenshot of the result.",
            false,
        );
        said_at(&mut s, 2, 905.0, "Here it is.", true);
        said_at(&mut s, 3, 930.0, "I'll create the file.", false);
        said_at(&mut s, 4, 935.0, "Done, approved-3.txt is there.", true);
        look(&bridge, &host, &s, 1.0);
        look(&bridge, &host, &s, 5.0);
        assert!(
            sent_messages(&transport).is_empty(),
            "{:?}",
            sent_messages(&transport)
        );
        // The next turn's words go, and only they.
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.turn_started = Some(host.now());
        say(&mut s, &host, 5, "Looking at it now.", false);
        say(&mut s, &host, 6, "Still looking.", false);
        look(&bridge, &host, &s, 1.0);
        let sent: Vec<String> = sent_messages(&transport)
            .iter()
            .map(|m| text(m).to_owned())
            .collect();
        assert_eq!(sent, ["Looking at it now."]);
    }

    #[test]
    fn turn_pictures_tell_one_turn_from_the_next() {
        let mut pictured = TurnPictures::default();
        pictured.add(["a".to_owned(), "b".to_owned(), "a".to_owned()], Some(1.0));
        assert_eq!(pictured.sent(Some(1.0)), ["a", "b"]);
        assert!(pictured.sent(Some(2.0)).is_empty());
        assert!(pictured.sent(None).is_empty());
        pictured.add(["c".to_owned()], Some(2.0));
        assert_eq!(pictured.sent(Some(2.0)), ["c"]);
        assert!(pictured.sent(Some(1.0)).is_empty());
        // A turn whose start isn't known keeps nothing, so no later one loses a picture.
        pictured.add(["d".to_owned()], None);
        assert!(pictured.sent(None).is_empty());
        assert_eq!(pictured.sent(Some(2.0)), ["c"]);
    }

    #[test]
    fn without_threads_a_sessions_words_stay_out_of_the_chat() {
        let (bridge, transport, host) = bridge_with(400.0, true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        say(&mut s, &host, 1, "Looking.", false);
        say(&mut s, &host, 2, "Still.", false);
        look(&bridge, &host, &s, 5.0);
        look(&bridge, &host, &s, 5.0);
        assert!(
            sent_messages(&transport)
                .iter()
                .all(|m| !text(m).starts_with("Looking")),
            "the card tells it instead"
        );
        assert!(calls(&transport, "sendChatAction").is_empty());
        // The end as before: its header and its words in a quote.
        finish(&mut s);
        s.last_text = Some("Still.".into());
        look(&bridge, &host, &s, 1.0);
        let end = sent_messages(&transport).last().cloned().unwrap();
        assert!(text(&end).starts_with("<b>Claude Code</b> · web"), "{end}");
        assert!(text(&end).contains("Finished."));
    }

    #[test]
    fn typing_shows_only_while_a_session_works_in_its_thread() {
        let (bridge, transport, host) = threaded(true);
        let mut s = working("s1", "web");
        look(&bridge, &host, &s, 0.0);
        let thread = bridge.state.lock().unwrap().topics["s1"].thread.unwrap();
        let typing = |transport: &FakeTransport| calls(transport, "sendChatAction").len();
        look(&bridge, &host, &s, 0.5);
        assert_eq!(typing(&transport), 1);
        assert_eq!(
            calls(&transport, "sendChatAction")[0],
            json!({"chat_id": 555, "message_thread_id": thread, "action": "typing"})
        );
        look(&bridge, &host, &s, 2.0);
        assert_eq!(typing(&transport), 1, "it lasts a few seconds");
        look(&bridge, &host, &s, 2.6);
        assert_eq!(typing(&transport), 2, "said again before it lapses");
        // Waiting on the person, muted, or with the person back: not working for the phone.
        s.phase = crate::sessions::models::SessionPhase::WaitingInput;
        look(&bridge, &host, &s, 5.0);
        s.phase = crate::sessions::models::SessionPhase::Generating;
        s.quiet = Some(crate::sessions::quiet::Quiet {
            mode: crate::sessions::quiet::Mode::Mute,
            by_folder: false,
        });
        look(&bridge, &host, &s, 5.0);
        s.quiet = None;
        *host.idle.lock().unwrap() = 0.0;
        look(&bridge, &host, &s, 5.0);
        assert_eq!(typing(&transport), 2);
        *host.idle.lock().unwrap() = 400.0;
        look(&bridge, &host, &s, 5.0);
        assert_eq!(typing(&transport), 3);
    }

    /// A session waiting on a question of its own.
    fn asks_a_question(s: &mut Session, request: &str) {
        let mut p = Permission::new(request, "AskUserQuestion", None, false, 0.0);
        p.questions = vec![crate::sessions::models::Question {
            question: "Which color?".into(),
            header: None,
            options: vec![crate::sessions::models::QuestionOption {
                label: "Red".into(),
                description: None,
                preview: None,
            }],
            multi_select: false,
        }];
        s.permission = Some(p);
        s.phase = crate::sessions::models::SessionPhase::WaitingInput;
    }

    #[test]
    fn a_message_in_a_thread_answers_the_thread_not_a_message() {
        // Telegram makes each message in a thread a reply to the service
        // message that made it, whose number isn't the thread's.
        let (bridge, transport, host) = threaded(false);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(812, "web"));
        let mut s = working("s1", "web");
        asks_a_question(&mut s, "q1");
        look(&bridge, &host, &s, 2.0);
        assert_eq!(
            thread_in(sent_messages(&transport).last().unwrap()),
            Some(812)
        );
        let mut answer = in_thread("Blue", 812);
        answer["message"]["reply_to_message"] = json!({"message_id": 88,
            "forum_topic_created": {"name": "web", "icon_color": 7322096}});
        bridge.handle(&answer);
        assert_eq!(
            host.decided.lock().unwrap()[0].2,
            Decision::Answer(BTreeMap::from([(
                "Which color?".to_owned(),
                vec!["Blue".to_owned()]
            )]))
        );
        thread::sleep(Duration::from_millis(50));
        assert!(host.replied.lock().unwrap().is_empty());
        // A real reply in the thread is still one.
        let mut reply = in_thread("about this", 812);
        reply["message"]["reply_to_message"] = json!({"message_id": 90});
        bridge
            .state
            .lock()
            .unwrap()
            .message_sessions
            .insert(90, "s1".into());
        s.permission = None;
        s.phase = crate::sessions::models::SessionPhase::Generating;
        look(&bridge, &host, &s, 2.0);
        bridge.handle(&reply);
        eventually("delivered", || host.replied.lock().unwrap().len() == 1);
    }

    #[test]
    fn written_in_a_waiting_sessions_thread_it_answers_its_question() {
        let (bridge, transport, host) = threaded(false);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(50, "web"));
        let mut s = working("s1", "web");
        asks_a_question(&mut s, "q1");
        look(&bridge, &host, &s, 2.0);
        let asked = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&asked), "<b>Which color?</b>");
        assert_eq!(thread_in(&asked), Some(50));
        bridge.handle(&in_thread("Green, please", 50));
        assert_eq!(
            host.decided.lock().unwrap()[0].2,
            Decision::Answer(BTreeMap::from([(
                "Which color?".to_owned(),
                vec!["Green, please".to_owned()]
            )]))
        );
        assert!(host.replied.lock().unwrap().is_empty());
        flush(&bridge);
        assert_eq!(
            text(calls(&transport, "editMessageText").last().unwrap()),
            "<b>Which color?</b>\n\n<i>✓ Green, please</i>",
            "as it went in the thread, with how it went"
        );
        // Asked to be allowed something: not yet.
        s.permission = waiting(false).permission;
        s.phase = crate::sessions::models::SessionPhase::WaitingPermission;
        look(&bridge, &host, &s, 2.0);
        bridge.handle(&in_thread("and then the docs", 50));
        flush(&bridge);
        let said = sent_messages(&transport).last().cloned().unwrap();
        assert_eq!(text(&said), "Answer the request above first.");
        assert_eq!(thread_in(&said), Some(50));
        thread::sleep(Duration::from_millis(50));
        assert!(host.replied.lock().unwrap().is_empty());
    }

    /// The linked person sends message `id`, in `thread` or the chat: words or a photo.
    fn from_phone(id: i64, thread: Option<i64>, text: &str, photo: Option<&str>) -> Value {
        let mut message = json!({"message_id": id, "date": 1000,
            "chat": {"id": 555, "type": "private"}, "from": {"id": 555}});
        if let Some(thread) = thread {
            message["message_thread_id"] = json!(thread);
            message["is_topic_message"] = json!(true);
            message["reply_to_message"] = json!({"message_id": thread});
        }
        match photo {
            Some(file) => {
                message["photo"] = json!([{"file_id": file, "width": 10, "height": 10}]);
                if !text.is_empty() {
                    message["caption"] = json!(text);
                }
            }
            None => message["text"] = json!(text),
        }
        json!({"update_id": id, "message": message})
    }

    #[test]
    fn a_photo_takes_the_words_that_follow_it() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(77, "web"));
        bridge.handle(&from_phone(10, Some(77), "", Some("p1")));
        thread::sleep(Duration::from_millis(50));
        assert!(
            host.replied.lock().unwrap().is_empty(),
            "it waits for words"
        );
        bridge.handle(&from_phone(11, Some(77), "what's wrong here?", None));
        eventually("together", || host.replied.lock().unwrap().len() == 1);
        assert_eq!(
            host.replied.lock().unwrap()[0],
            ("s1".to_owned(), "what's wrong here?".to_owned())
        );
        assert_eq!(host.pictures.lock().unwrap()[0].len(), 1);
        eventually("a 👍 on both", || {
            let mut ids = reacted(&transport);
            ids.sort();
            ids == [10, 11]
        });
        // No words within the moment: it goes alone.
        bridge.handle(&from_phone(12, Some(77), "", Some("p2")));
        eventually("alone", || host.replied.lock().unwrap().len() == 2);
        assert_eq!(host.replied.lock().unwrap()[1].1, "");
        // A command first: the photo goes alone, then the command is answered.
        bridge.handle(&from_phone(13, Some(77), "", Some("p3")));
        bridge.handle(&from_phone(14, Some(77), "/sessions", None));
        eventually("alone", || host.replied.lock().unwrap().len() == 3);
        assert_eq!(host.replied.lock().unwrap()[2].1, "");
        flush(&bridge);
        assert!(
            sent_messages(&transport)
                .iter()
                .any(|m| text(m).starts_with("<b>Sessions on PC</b>"))
        );
        // Words somewhere else: the photo alone, the words to their own place.
        bridge.handle(&from_phone(15, Some(77), "", Some("p4")));
        bridge.handle(&from_phone(16, None, "and this", None));
        eventually("both", || host.replied.lock().unwrap().len() == 5);
        let replied = host.replied.lock().unwrap().clone();
        assert!(replied[3..].contains(&("s1".to_owned(), String::new())));
        assert!(replied[3..].contains(&("s1".to_owned(), "and this".to_owned())));
        // Another photo: the first goes alone, the second waits.
        bridge.handle(&from_phone(17, Some(77), "", Some("p5")));
        bridge.handle(&from_phone(18, Some(77), "", Some("p6")));
        eventually("the first", || host.replied.lock().unwrap().len() == 6);
        eventually("the second", || host.replied.lock().unwrap().len() == 7);
    }

    #[test]
    fn a_file_with_words_after_a_photo_is_still_a_file() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(77, "web"));
        bridge.handle(&from_phone(10, Some(77), "", Some("p1")));
        let mut file = from_phone(11, Some(77), "", None);
        let message = file["message"].as_object_mut().unwrap();
        message.remove("text");
        message.insert("caption".into(), json!("read this"));
        message.insert(
            "document".into(),
            json!({"file_id": "pdf", "mime_type": "application/pdf"}),
        );
        bridge.handle(&file);
        eventually("the photo alone", || {
            host.replied.lock().unwrap().len() == 1
        });
        assert_eq!(
            host.replied.lock().unwrap()[0],
            ("s1".to_owned(), String::new())
        );
        flush(&bridge);
        let said = sent_messages(&transport)
            .into_iter()
            .find(|m| text(m) == messages::NOT_PICTURE)
            .expect("the file is answered");
        assert_eq!(thread_in(&said), Some(77));
        thread::sleep(HOLD_WAIT + Duration::from_millis(100));
        assert_eq!(
            host.replied.lock().unwrap().len(),
            1,
            "its words go nowhere"
        );
    }

    #[test]
    fn words_in_a_thread_answer_its_question_before_what_it_asks_to_be_allowed() {
        let (bridge, transport, host) = threaded(false);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(50, "web"));
        let mut s = working("s1", "web");
        asks_a_question(&mut s, "q1");
        let question = s.permission.take().unwrap();
        let mut ask = waiting(false).permission.unwrap();
        ask.since = 0.0;
        s.permission = Some(ask);
        let mut question = question;
        question.since = 0.5;
        s.later_asks = vec![question];
        look(&bridge, &host, &s, 2.0);
        assert_eq!(sent_messages(&transport).len(), 2, "both asked");
        bridge.handle(&in_thread("Blue", 50));
        assert_eq!(
            host.decided.lock().unwrap().as_slice(),
            [(
                "s1".to_owned(),
                "q1".to_owned(),
                Decision::Answer(BTreeMap::from([(
                    "Which color?".to_owned(),
                    vec!["Blue".to_owned()]
                )])),
                None
            )]
        );
    }

    #[test]
    fn stop_stops_the_turn_of_the_thread_it_is_written_in() {
        let (bridge, transport, host) = threaded(false);
        bridge.publish(&[working("s1", "web")]);
        bridge
            .state
            .lock()
            .unwrap()
            .topics
            .insert("s1".into(), topic(77, "web"));
        bridge.handle(&in_thread("/stop", 77));
        eventually("stopped", || {
            host.stopped.lock().unwrap().as_slice() == ["s1"]
        });
        eventually("told so in the thread", || {
            sent_messages(&transport)
                .iter()
                .any(|m| text(m) == messages::stopped("web") && thread_in(m) == Some(77))
        });
        // Outside a session's thread: where to write it.
        type_text(&bridge, "/stop", None);
        bridge.handle(&in_thread("/stop@openbar_test_bot", 99));
        flush(&bridge);
        let said: Vec<(String, Option<i64>)> = sent_messages(&transport)
            .iter()
            .filter(|m| text(m) == "Write /stop in a session’s thread.")
            .map(|m| (text(m).to_owned(), thread_in(m)))
            .collect();
        assert_eq!(said.len(), 2);
        assert_eq!(said[1].1, Some(99));
        assert_eq!(host.stopped.lock().unwrap().len(), 1);
    }

    #[test]
    fn a_read_left_hanging_by_sleep_or_the_network_is_let_go() {
        let quick = Duration::from_millis(5);
        let now = || (Duration::ZERO, Duration::ZERO);
        assert_eq!(
            watched(POLL, POLL_GRACE, quick, &now, || 7),
            Watched::Done(7)
        );
        let hang = || {
            thread::sleep(Duration::from_secs(3));
            7
        };
        // The clock on the wall ran on while the other stood: the computer slept.
        let started = std::time::Instant::now();
        let slept = || (Duration::from_secs(2), Duration::from_secs(40));
        assert_eq!(
            watched(POLL, POLL_GRACE, quick, &slept, hang),
            Watched::Slept
        );
        // Past its time and the grace: stuck.
        let late = || (Duration::from_secs(96), Duration::from_secs(96));
        assert_eq!(
            watched(POLL, POLL_GRACE, quick, &late, hang),
            Watched::Stuck
        );
        assert!(
            started.elapsed() < Duration::from_secs(2),
            "neither waits for it"
        );
        // A clock set back is no sleep; within its time it's waited for.
        let set_back = || (Duration::from_secs(10), Duration::ZERO);
        assert_eq!(
            watched(POLL, POLL_GRACE, quick, &set_back, || {
                thread::sleep(Duration::from_millis(30));
                7
            }),
            Watched::Done(7)
        );
    }

    #[test]
    fn tokens_look_like_botfathers() {
        assert!(valid_token(TOKEN));
        assert!(!valid_token("123:short"));
        assert!(!valid_token("abc:AAtesttokentesttokentesttokentest00"));
        assert!(!valid_token(
            "123456789:AAtest token with spaces and more text"
        ));
    }

    // MARK: Discord's seams

    const DISCORD_TOKEN: &str =
        "MTMxMTExMTExMTExMTExMDk5OQ.GaBcD.abcdefghijklmnopqrstuvwxyz0123456789AB";

    fn discord_bridge(stored: Stored) -> (Arc<Bridge>, Arc<FakeTransport>, Arc<FakeHost>) {
        let transport = Arc::new(FakeTransport::default());
        *transport.me_extra.lock().unwrap() =
            json!({"application_id": "1311111111111110999", "member_count": 3});
        let host = Arc::new(FakeHost::default());
        let bridge = Bridge::for_channel(
            Channel::Discord,
            host.clone(),
            Arc::new(FakeApi(transport.clone())),
            stored,
            None,
            Settings::default(),
        );
        bridge.state.lock().unwrap().running = true;
        (bridge, transport, host)
    }

    #[test]
    fn a_discord_bridge_takes_a_bots_token_and_offers_its_invite() {
        let (bridge, transport, host) = discord_bridge(Stored::default());
        // Telegram's token isn't Discord's.
        assert_eq!(
            bridge.use_token(TOKEN).problem.as_deref(),
            Some("invalidToken")
        );
        // Pasted with the `Bot ` of Discord's header, it is the token all the same.
        let status = bridge.use_token(&format!(" Bot {DISCORD_TOKEN}\n"));
        assert_eq!(status.problem, None);
        assert_eq!(
            bridge.state.lock().unwrap().token.as_deref(),
            Some(DISCORD_TOKEN)
        );
        let invite = "https://discord.com/oauth2/authorize?client_id=1311111111111110999&scope=bot%20applications.commands&permissions=377957239872";
        assert_eq!(status.invite.as_deref(), Some(invite));
        let linking = status.linking.unwrap();
        assert_eq!(linking.link, invite, "the code is written in the channel");
        assert_eq!(linking.qr, None);
        assert_eq!(status.members, None, "not linked yet");
        assert_eq!(
            host.saved.lock().unwrap().as_ref().unwrap().app.as_deref(),
            Some("1311111111111110999")
        );
        // Linked in a channel: getMe is asked again with it, and says threads and people.
        let code = linking.code;
        bridge.handle(
            &json!({"update_id": 2, "message": {"message_id": 1, "date": 1000,
            "chat": {"id": 777, "type": "private"}, "from": {"id": 778, "username": "dawid"},
            "text": code}}),
        );
        assert_eq!(bridge.status().linked.as_deref(), Some("@dawid"));
        assert!(bridge.state.lock().unwrap().threads_seen.is_none());
        *transport.topics.lock().unwrap() = true;
        bridge.ask_threads(transport.as_ref());
        assert_eq!(
            calls(&transport, "getMe").last().unwrap(),
            &json!({"chat_id": 777, "user_id": 778})
        );
        let status = bridge.status();
        assert!(status.threads);
        assert_eq!(status.members, Some(3));
        assert_eq!(*host.enabled.lock().unwrap(), Some(true));
        assert_eq!(*host.sending.lock().unwrap(), Some(true));
        // Switched off in Settings: it no longer reaches the person.
        bridge.set_settings(Settings::default());
        assert_eq!(*host.sending.lock().unwrap(), Some(false));
        bridge.set_settings(Settings {
            enabled: true,
            ..Default::default()
        });
        assert_eq!(*host.sending.lock().unwrap(), Some(true));
        // Telegram's getMe asks nothing more, linked or not.
        let (telegram, transport, _) = bridge_with(400.0, false);
        telegram.ask_threads(transport.as_ref());
        assert_eq!(calls(&transport, "getMe"), [json!({})]);
        assert_eq!(telegram.status().invite, None);
        // Unlinked: the application goes too.
        bridge.unlink();
        assert_eq!(bridge.status().invite, None);
        assert_eq!(*host.saved.lock().unwrap(), Some(Stored::default()));
    }

    #[test]
    fn on_discord_a_word_not_to_the_bot_is_no_try_but_the_right_code_links() {
        let (bridge, transport, _) = discord_bridge(Stored::default());
        let code = bridge.use_token(DISCORD_TOKEN).linking.unwrap().code;
        let word = |text: &str, addressed: Option<bool>| {
            let mut message = json!({"message_id": 1, "date": 1000,
                "chat": {"id": 777, "type": "private"}, "from": {"id": 900, "username": "someone"},
                "text": text});
            if let Some(addressed) = addressed {
                message["addressed"] = json!(addressed);
            }
            json!({"update_id": 2, "message": message})
        };
        // Someone else's words that look like codes, in a server channel: nothing.
        for _ in 0..(messages::CODE_TRIES + 1) {
            bridge.handle(&word("HAHAHAHA", Some(false)));
        }
        flush(&bridge);
        assert!(
            sent_messages(&transport).is_empty(),
            "no answer in their channel"
        );
        assert_eq!(
            bridge.state.lock().unwrap().linking.as_ref().unwrap().tries,
            0
        );
        // A wrong code to the bot is a try, answered.
        bridge.handle(&word("ZZZZ2345", None));
        flush(&bridge);
        assert_eq!(
            bridge.state.lock().unwrap().linking.as_ref().unwrap().tries,
            1
        );
        assert_eq!(text(&sent_messages(&transport)[0]), messages::WRONG_CODE);
        // The right code links, mentioned or not.
        bridge.handle(&word(&code, Some(false)));
        assert_eq!(bridge.status().linked.as_deref(), Some("@someone"));
    }

    #[test]
    fn a_problem_in_the_bots_setup_shows_and_clears_once_a_message_goes() {
        let (bridge, transport, host) = bridge(400.0);
        *transport.fail.lock().unwrap() = Some(Failure::Problem("missingAccess".into()));
        for _ in 0..3 {
            bridge.publish(&[waiting(false)]);
            bridge.sync();
            flush(&bridge);
        }
        assert_eq!(
            sent_messages(&transport).len(),
            1,
            "refused for good, not sent again"
        );
        assert_eq!(bridge.status().problem.as_deref(), Some("missingAccess"));
        assert_eq!(
            *host.sending.lock().unwrap(),
            Some(false),
            "the bot reaches no one: Discord's webhook speaks"
        );
        *transport.fail.lock().unwrap() = None;
        let mut next = waiting(false);
        next.permission.as_mut().unwrap().request_id = "r2".into();
        bridge.publish(&[next]);
        bridge.sync();
        flush(&bridge);
        assert_eq!(bridge.status().problem, None);
        assert_eq!(*host.sending.lock().unwrap(), Some(true));
        // Blocked, likewise; with Message Content Intent off it still sends.
        bridge.set_problem("blocked");
        assert_eq!(*host.sending.lock().unwrap(), Some(false));
        bridge.set_problem("intentOff");
        assert_eq!(*host.sending.lock().unwrap(), Some(true));
        // A call's problem shows too; reading's shows even while linking.
        let (bridge, _, _) = bridge_with(400.0, false);
        bridge.set_problem("intentOff");
        assert_eq!(bridge.status().problem.as_deref(), Some("intentOff"));
        let (bridge, _, _) = discord_bridge(Stored::default());
        bridge.failed(Failure::Problem("intentOff".into()), &mut 0);
        assert_eq!(bridge.status().problem.as_deref(), Some("intentOff"));
    }

    // MARK: The bridge over Discord's transport, on a stand-in Discord

    mod discord_shim {
        use super::*;
        use crate::phone::discord::fake::{self, BOT, CHAT, FakeDiscord, PERSON};
        use std::sync::atomic::Ordering::Relaxed;

        /// Waits up to ten seconds for what the bridge's threads do.
        fn wait(what: &str, done: impl Fn() -> bool) {
            for _ in 0..1000 {
                if done() {
                    return;
                }
                thread::sleep(Duration::from_millis(10));
            }
            panic!("never happened: {what}");
        }

        fn running(discord: &Arc<FakeDiscord>) -> (Arc<Bridge>, Arc<FakeHost>) {
            let host = Arc::new(FakeHost::default());
            *host.idle.lock().unwrap() = 400.0;
            *host.figure.lock().unwrap() = Some(FIGURE.to_vec());
            let bridge = Bridge::for_channel(
                Channel::Discord,
                host.clone(),
                Arc::new(fake::api(discord)),
                Stored::default(),
                None,
                Settings::default(),
            );
            bridge.start();
            (bridge, host)
        }

        /// A Discord bridge running on the stand-in, linked by its code in
        /// the server's channel.
        fn linked(discord: &Arc<FakeDiscord>) -> (Arc<Bridge>, Arc<FakeHost>) {
            let (bridge, host) = running(discord);
            let status = bridge.use_token(fake::TOKEN);
            let code = status.linking.expect("a code to link with").code;
            wait("the Gateway identifies", || {
                discord.identifies.load(Relaxed) >= 1
            });
            discord.dispatch(
                "MESSAGE_CREATE",
                discord.message(CHAT, &format!("<@{BOT}> {code}")),
            );
            wait("linked", || bridge.status().linked.is_some());
            wait("threads, in a server's channel", || bridge.status().threads);
            (bridge, host)
        }

        fn request_in(discord: &FakeDiscord, channel: i64) -> Option<fake::Request> {
            discord
                .posted(channel)
                .into_iter()
                .find(|r| !r.buttons().is_empty())
        }

        #[test]
        fn a_bare_code_links_and_others_words_burn_no_tries() {
            let discord = FakeDiscord::new();
            let (bridge, _) = running(&discord);
            let code = bridge.use_token(fake::TOKEN).linking.unwrap().code;
            wait("the Gateway identifies", || {
                discord.identifies.load(Relaxed) >= 1
            });
            // Someone in another channel of the server writes words like codes.
            let other = 1311111111111111999i64;
            for _ in 0..(messages::CODE_TRIES + 1) {
                let mut word = discord.message(other, "HAHAHAHA");
                word["author"]["id"] = json!("1311111111111111998");
                discord.dispatch("MESSAGE_CREATE", word);
            }
            // A wrong code to the bot is a try, answered where it was written.
            discord.dispatch(
                "MESSAGE_CREATE",
                discord.message(CHAT, &format!("<@{BOT}> ZZZZ2345")),
            );
            wait("told it doesn't match", || {
                discord
                    .posted(CHAT)
                    .iter()
                    .any(|r| r.content().starts_with("That code doesn’t match."))
            });
            // The code, as typed in the channel, no mention: linked.
            discord.dispatch("MESSAGE_CREATE", discord.message(CHAT, &code));
            wait("linked", || bridge.status().linked.is_some());
            assert_eq!(bridge.status().problem, None, "the words burnt no tries");
            assert!(
                discord.posted(other).is_empty(),
                "nothing said in their channel"
            );
            wait("threads, in the channel it was linked in", || {
                bridge.status().threads
            });
        }

        #[test]
        fn a_code_links_and_a_tap_answers_a_request_in_its_private_thread() {
            let discord = FakeDiscord::new();
            let (bridge, host) = linked(&discord);
            let status = bridge.status();
            assert_eq!(status.linked.as_deref(), Some("@dawid"));
            assert_eq!(status.bot.as_deref(), Some("openbar"));
            assert_eq!(status.members, Some(1), "the person, the bot left out");
            assert!(
                status
                    .invite
                    .unwrap()
                    .contains("client_id=1311111111111110999")
            );
            wait("Connected, said in the channel", || {
                discord
                    .posted(CHAT)
                    .iter()
                    .any(|r| r.content().starts_with("**Connected to PC.**"))
            });
            wait("its slash commands", || {
                !discord
                    .commands
                    .lock()
                    .unwrap()
                    .as_array()
                    .unwrap()
                    .is_empty()
            });
            let names: Vec<String> = discord
                .commands
                .lock()
                .unwrap()
                .as_array()
                .unwrap()
                .iter()
                .map(|c| c["name"].as_str().unwrap().to_owned())
                .collect();
            assert_eq!(
                names,
                [
                    "sessions", "new", "stop", "model", "diff", "mode", "compact", "usage",
                    "resume", "screen", "help"
                ]
            );
            // A request while away: the session's own private thread, the
            // person in it, its figure first, then the request.
            bridge.publish(&[waiting(false)]);
            wait("the request in a thread", || {
                discord
                    .threads()
                    .first()
                    .is_some_and(|t| request_in(&discord, *t).is_some())
            });
            let thread = discord.threads()[0];
            let made = discord.requests("POST", &format!("/channels/{CHAT}/threads"));
            assert_eq!(made[0].json["type"], 12);
            assert_eq!(made[0].json["name"], "web");
            assert_eq!(
                discord
                    .requests(
                        "PUT",
                        &format!("/channels/{thread}/thread-members/{PERSON}")
                    )
                    .len(),
                1
            );
            let posted = discord.posted(thread);
            assert_eq!(posted[0].files, ["figure.png"], "its figure first");
            assert_eq!(posted[0].json["flags"], 4096, "quietly");
            let request = request_in(&discord, thread).unwrap();
            assert_eq!(
                request.content(),
                "**Can I run this?**\n\n```\nls\n```\n\u{200B}",
                "a line between the code and the buttons"
            );
            let buttons = request.buttons();
            let labels: Vec<&str> = buttons.iter().map(|(l, _)| l.as_str()).collect();
            assert_eq!(labels, ["Deny", "Always", "Allow"]);
            assert!(
                discord.posted(CHAT).iter().all(|r| r.buttons().is_empty()),
                "nothing about it in the channel itself"
            );
            // Allow, tapped: Discord hears back at once, the session gets
            // it, and the request says so with its buttons gone.
            let message = request.made();
            discord.dispatch(
                "INTERACTION_CREATE",
                discord.tap(thread, message, &buttons[2].1),
            );
            wait("decided", || host.decided.lock().unwrap().len() == 1);
            assert_eq!(host.decided.lock().unwrap()[0].2, Decision::Allow);
            assert!(
                discord
                    .requests("POST", "/interactions/")
                    .iter()
                    .any(|r| r.json == json!({"type": 6}))
            );
            wait("settled", || {
                discord
                    .requests("PATCH", &format!("/channels/{thread}/messages/{message}"))
                    .iter()
                    .any(|r| {
                        r.content().ends_with("*✓ Allowed*") && r.json["components"] == json!([])
                    })
            });
            assert_eq!(
                bridge.status().problem,
                None,
                "its own messages aren't another computer's"
            );
        }

        #[test]
        fn a_sessions_thread_reads_like_a_chat_with_a_thumbs_up_and_an_album() {
            let discord = FakeDiscord::new();
            let (bridge, host) = linked(&discord);
            bridge.publish(&[working("s1", "web")]);
            wait("its thread", || discord.threads().len() == 1);
            let thread = discord.threads()[0];
            wait("kept", || {
                bridge
                    .state
                    .lock()
                    .unwrap()
                    .topics
                    .get("s1")
                    .is_some_and(|t| t.thread == Some(thread))
            });
            // The next look (the session changed) says "typing…" there.
            bridge.publish(&[working("s1", "web")]);
            wait("typing… in it", || {
                !discord
                    .requests("POST", &format!("/channels/{thread}/typing"))
                    .is_empty()
            });
            let words = discord.message(thread, "run the tests");
            let id = words["id"].as_str().unwrap().to_owned();
            discord.dispatch("MESSAGE_CREATE", words);
            wait("the session gets it", || {
                host.replied.lock().unwrap().as_slice()
                    == [("s1".to_owned(), "run the tests".to_owned())]
            });
            wait("a 👍 on it, in its thread", || {
                !discord
                    .requests(
                        "PUT",
                        &format!("/channels/{thread}/messages/{id}/reactions/%F0%9F%91%8D/@me"),
                    )
                    .is_empty()
            });
            // Two pictures in one message: one reply with both, one 👍.
            let album = discord.pictures(thread, "both of these", 2);
            let album_id = album["id"].as_str().unwrap().to_owned();
            discord.dispatch("MESSAGE_CREATE", album);
            wait("both pictures reach it", || {
                host.pictures
                    .lock()
                    .unwrap()
                    .last()
                    .is_some_and(|p| p.len() == 2)
            });
            assert_eq!(
                host.replied.lock().unwrap().last().unwrap(),
                &("s1".to_owned(), "both of these".to_owned())
            );
            assert_eq!(
                *host.kept.lock().unwrap(),
                [fake::PICTURE.len(), fake::PICTURE.len()]
            );
            wait("a 👍 on the album", || {
                !discord
                    .requests(
                        "PUT",
                        &format!("/channels/{thread}/messages/{album_id}/reactions"),
                    )
                    .is_empty()
            });
            thread::sleep(Duration::from_millis(400));
            assert_eq!(
                discord
                    .requests(
                        "PUT",
                        &format!("/channels/{thread}/messages/{album_id}/reactions")
                    )
                    .len(),
                1,
                "once for the album"
            );
            assert!(
                discord
                    .posted(thread)
                    .iter()
                    .all(|r| !r.content().starts_with("Sent to")),
                "no words about it: the 👍 says it"
            );
        }

        /// The issue as it was reported (#597): on Discord the prompt after
        /// /new, sent as a picture and no reply, starts the session with it.
        #[test]
        fn new_takes_a_picture_as_its_prompt() {
            let discord = FakeDiscord::new();
            let (_bridge, host) = linked(&discord);
            *host.folders.lock().unwrap() = vec![RecentFolder {
                path: "/p/web".into(),
                name: "web".into(),
                config_home: None,
                used: Some(5.0),
            }];
            *host.agents.lock().unwrap() = vec![Provider::Codex];
            // The buttons of the /new's answers, wherever Discord showed them.
            let tap = |title: &str| {
                let found = || {
                    let requests = discord.requests.lock().unwrap();
                    requests.iter().rev().find_map(|r| {
                        let (_, data) = r.buttons().into_iter().find(|(l, _)| l == title)?;
                        Some((r.made(), data))
                    })
                };
                wait(title, || found().is_some());
                let (message, data) = found().unwrap();
                discord.dispatch("INTERACTION_CREATE", discord.tap(CHAT, message, &data));
            };
            for (at, words) in ["what’s wrong here?", ""].into_iter().enumerate() {
                discord.requests.lock().unwrap().clear();
                discord.dispatch("INTERACTION_CREATE", discord.command(CHAT, "new"));
                tap("web");
                tap("Codex");
                wait("the prompt asked for", || {
                    discord.posted(CHAT).iter().any(|r| {
                        r.content()
                            .starts_with("Send the prompt for **Codex** in **web**")
                    })
                });
                // Its number is known once Discord has answered.
                thread::sleep(Duration::from_millis(100));
                discord.dispatch("MESSAGE_CREATE", discord.pictures(CHAT, words, 1));
                wait("started", || host.started.lock().unwrap().len() == at + 1);
                assert_eq!(host.started.lock().unwrap()[at].2, words);
                assert_eq!(host.first_pictures.lock().unwrap()[at].len(), 1);
                wait("said so", || {
                    discord
                        .posted(CHAT)
                        .iter()
                        .any(|r| r.content().starts_with("Started **Codex** in **web**"))
                });
                assert!(discord.posted(CHAT).iter().all(|r| {
                    !r.content().contains("before Openbar restarted")
                        && !r.content().contains("can’t tell which session")
                }));
            }
        }

        #[test]
        fn a_voice_message_in_a_sessions_thread_becomes_its_words() {
            let discord = FakeDiscord::new();
            let (bridge, host) = linked(&discord);
            bridge.publish(&[working("s1", "web")]);
            wait("its thread", || discord.threads().len() == 1);
            let thread = discord.threads()[0];
            wait("kept", || {
                bridge
                    .state
                    .lock()
                    .unwrap()
                    .topics
                    .get("s1")
                    .is_some_and(|t| t.thread == Some(thread))
            });
            *host.heard.lock().unwrap() = Some(Ok(HEARD.into()));
            let note = discord.voice(thread, VOICE_EN, 2.138);
            let id = note["id"].as_str().unwrap().to_owned();
            discord.dispatch("MESSAGE_CREATE", note);
            wait("the session gets its words", || {
                host.replied.lock().unwrap().as_slice() == [("s1".to_owned(), HEARD.to_owned())]
            });
            // The Ogg file came from the CDN and was heard whole.
            assert!((33_500..34_700).contains(&host.sounds.lock().unwrap()[0]));
            wait("its words shown back in the thread", || {
                discord
                    .posted(thread)
                    .iter()
                    .any(|r| r.content() == format!("*{HEARD}*"))
            });
            wait("a 👍 on it", || {
                !discord
                    .requests(
                        "PUT",
                        &format!("/channels/{thread}/messages/{id}/reactions/%F0%9F%91%8D/@me"),
                    )
                    .is_empty()
            });
            // Over five minutes: said so, and the CDN not asked.
            let asked = discord.requests("GET", "https://cdn.discordapp.com").len();
            discord.dispatch("MESSAGE_CREATE", discord.voice(thread, VOICE_EN, 301.0));
            wait("too long, said in the thread", || {
                discord
                    .posted(thread)
                    .iter()
                    .any(|r| r.content().starts_with("Voice notes up to 5 minutes"))
            });
            assert_eq!(
                discord.requests("GET", "https://cdn.discordapp.com").len(),
                asked
            );
            assert_eq!(host.replied.lock().unwrap().len(), 1);
        }

        #[test]
        fn a_thread_deleted_on_discord_is_made_again() {
            let discord = FakeDiscord::new();
            let (bridge, _) = linked(&discord);
            bridge.publish(&[waiting(false)]);
            wait("the first thread's request", || {
                discord
                    .threads()
                    .first()
                    .is_some_and(|t| request_in(&discord, *t).is_some())
            });
            let first = discord.threads()[0];
            discord.gone.lock().unwrap().insert(first);
            let mut next = waiting(false);
            next.permission.as_mut().unwrap().request_id = "r2".into();
            bridge.publish(&[next]);
            wait("the request in a new thread", || {
                discord.threads().len() == 2 && request_in(&discord, discord.threads()[1]).is_some()
            });
            let second = discord.threads()[1];
            assert_eq!(discord.posted(second)[0].files, ["figure.png"]);
            assert_eq!(
                bridge.state.lock().unwrap().topics["s1"].thread,
                Some(second)
            );
            assert_eq!(bridge.status().problem, None);
        }

        #[test]
        fn write_from_sessions_in_another_sessions_thread_goes_to_the_one_picked() {
            let discord = FakeDiscord::new();
            let (bridge, host) = linked(&discord);
            bridge.publish(&[working("s1", "web"), working("s2", "api")]);
            wait("two threads", || discord.threads().len() == 2);
            wait("both kept", || {
                bridge.state.lock().unwrap().topics.len() == 2
            });
            let web = bridge.state.lock().unwrap().topics["s1"].thread.unwrap();
            discord.dispatch("MESSAGE_CREATE", discord.message(web, "/sessions"));
            wait("the list, in web's thread", || {
                discord
                    .posted(web)
                    .iter()
                    .any(|r| r.content().starts_with("**Sessions on PC**"))
            });
            let list = discord
                .posted(web)
                .into_iter()
                .find(|r| r.content().starts_with("**Sessions on PC**"))
                .unwrap();
            let write = list
                .buttons()
                .into_iter()
                .find(|(label, _)| label == "2. Write")
                .unwrap()
                .1;
            discord.dispatch("INTERACTION_CREATE", discord.tap(web, list.made(), &write));
            wait("asked for the message, in web's thread", || {
                discord
                    .posted(web)
                    .iter()
                    .any(|r| r.content().starts_with("Writing to **api**."))
            });
            // Written there, not as a reply: it still goes to api.
            discord.dispatch("MESSAGE_CREATE", discord.message(web, "deploy it"));
            wait("api takes it", || {
                host.replied.lock().unwrap().last()
                    == Some(&("s2".to_owned(), "deploy it".to_owned()))
            });
            // The next one written there is web's own again.
            discord.dispatch("MESSAGE_CREATE", discord.message(web, "and run the tests"));
            wait("web takes it", || {
                host.replied.lock().unwrap().last()
                    == Some(&("s1".to_owned(), "and run the tests".to_owned()))
            });
        }

        #[test]
        fn a_slash_command_is_answered_in_place_of_thinking() {
            let discord = FakeDiscord::new();
            let (_bridge, _) = linked(&discord);
            discord.dispatch("INTERACTION_CREATE", discord.command(CHAT, "sessions"));
            wait("thinking…, at once", || {
                discord
                    .requests("POST", "/interactions/")
                    .iter()
                    .any(|r| r.json == json!({"type": 5}))
            });
            wait("the list in its place", || {
                discord
                    .requests("PATCH", &format!("/webhooks/{}/", fake::APP))
                    .iter()
                    .any(|r| {
                        r.path.ends_with("/messages/@original")
                            && r.content() == "No sessions are running on PC."
                    })
            });
            assert!(
                discord
                    .posted(CHAT)
                    .iter()
                    .all(|r| r.content() != "No sessions are running on PC."),
                "not a second message"
            );
        }

        #[test]
        fn the_same_bot_on_another_computer_says_so() {
            let discord = FakeDiscord::new();
            let (bridge, _) = linked(&discord);
            wait("Connected, said and seen", || {
                !discord.posted(CHAT).is_empty()
            });
            thread::sleep(Duration::from_millis(300));
            assert_eq!(bridge.status().problem, None);
            discord.dispatch(
                "MESSAGE_CREATE",
                json!({"id": discord.id().to_string(), "channel_id": CHAT.to_string(),
                       "guild_id": fake::GUILD.to_string(), "type": 0, "content": "Hi",
                       "author": {"id": BOT.to_string(), "username": "openbar", "bot": true},
                       "nonce": "another-computer"}),
            );
            wait("shared", || {
                bridge.status().problem.as_deref() == Some("sharedChannel")
            });
        }

        #[test]
        fn the_message_content_intent_off_says_so_while_linking() {
            let discord = FakeDiscord::new();
            *discord.refuse_identify.lock().unwrap() = Some(4014);
            let (bridge, _) = running(&discord);
            assert!(bridge.use_token(fake::TOKEN).linking.is_some());
            wait("intentOff", || {
                bridge.status().problem.as_deref() == Some("intentOff")
            });
            // Not tried again and again: Discord counts new sessions.
            thread::sleep(Duration::from_millis(500));
            assert_eq!(discord.identifies.load(Relaxed), 1);
        }

        #[test]
        fn a_dropped_gateway_resumes_and_what_comes_after_still_arrives() {
            let discord = FakeDiscord::new();
            let (bridge, host) = linked(&discord);
            bridge.publish(&[working("s1", "web")]);
            wait("its thread", || discord.threads().len() == 1);
            let thread = discord.threads()[0];
            discord.drop_connection();
            wait("resumed", || discord.resumes.load(Relaxed) == 1);
            assert_eq!(discord.identifies.load(Relaxed), 1, "not identified again");
            assert_eq!(discord.gateway_sent()[0]["d"]["session_id"], "session");
            discord.dispatch("MESSAGE_CREATE", discord.message(thread, "still there?"));
            wait("the session gets it", || {
                host.replied.lock().unwrap().last()
                    == Some(&("s1".to_owned(), "still there?".to_owned()))
            });
            assert_eq!(bridge.status().problem, None);
        }
    }
}
