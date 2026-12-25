// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Discord as a second bot for the phone bridge (#497): the same bridge as
//! Telegram's, through a transport that answers the bridge's Bot API calls
//! with Discord's REST API and its Gateway. `dialect.rs` says what each call
//! and event becomes; this keeps what that takes: the updates the Gateway
//! brings until the bridge reads them, the channel each message is in, the
//! taps and commands Discord waits to hear back on, the prompt the person's
//! next message answers, and Discord's limits on typing and on renaming
//! threads.
//!
//! The Gateway opens with the bridge's first read and closes a while after
//! its last, on a thread of its own that holds the transport only weakly,
//! so a transport the bridge let go (Unlink, another token) goes with it.

pub mod dialect;
pub mod gateway;
pub mod rest;
#[cfg(any(windows, target_os = "linux"))]
pub mod ws;

use std::collections::{HashMap, HashSet, VecDeque};
use std::hash::Hash;
use std::sync::atomic::{AtomicBool, AtomicI64, Ordering};
use std::sync::{Arc, Condvar, Mutex, Weak};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{Value, json};

use super::bridge::{Api, Failure, Transport, Upload};
use dialect::{Scope, Seen, Target, snow};
use gateway::{Dial, Ended, Fatal};
use rest::Rest;

/// The Gateway closes this long after the bridge last read.
const IDLE: Duration = Duration::from_secs(120);
/// "typing…" lasts ten seconds on Discord: said again at most this often.
const TYPING_EVERY: Duration = Duration::from_secs(8);
/// After a prompt (Write, New session's), the person's next message
/// answers it for this long.
const STICKY_FOR: Duration = Duration::from_secs(600);
/// A slash command's answer, "thinking…" meanwhile, waits this long for
/// the bridge's own; then it goes.
const DEFERRED_FOR: Duration = if cfg!(test) {
    Duration::from_millis(1500)
} else {
    Duration::from_secs(10)
};
/// An interaction's token works for 15 minutes.
const TOKEN_FOR: Duration = Duration::from_secs(14 * 60);
/// How long a command's answer waits for Discord to have heard of its
/// "thinking…" (answered on a thread of its own), before it can replace it.
const HEARD_WAIT: Duration = if cfg!(test) {
    Duration::from_millis(300)
} else {
    Duration::from_secs(3)
};
/// How long a "thinking…" to take back waits for Discord to have it first.
const TAKE_BACK_WAIT: Duration = Duration::from_secs(5);
/// Old taps, prompts and answers are let go this often.
const TIDY_EVERY: Duration = Duration::from_secs(60);
/// Discord renames a thread twice in ten minutes at most.
const RENAMES: usize = 2;
const RENAME_WINDOW: Duration = Duration::from_secs(600);
/// What came while the Gateway was away is fetched this far back at most.
const BACKFILL_MS: i64 = 10 * 60 * 1000;
/// After Discord refused the intents, the Gateway waits this long at
/// first before trying again, then twice as long, ten minutes at most.
const INTENT_WAIT: Duration = Duration::from_secs(60);
const INTENT_WAIT_MOST: Duration = Duration::from_secs(600);
/// An empty message from the person may mean the Message Content Intent
/// went off: the Gateway identifies again to find out, this often at most.
const INTENT_CHECK: Duration = Duration::from_secs(600);
/// How long a lost session waits before identifying again, at least, and
/// how much longer at random.
const IDENTIFY_PAUSE: (Duration, Duration) = if cfg!(test) {
    (Duration::from_millis(10), Duration::from_millis(20))
} else {
    (Duration::from_millis(500), Duration::from_secs(4))
};
/// A mention of the person on messages that ring. Off: a thread's members
/// hear of it anyway; on if a phone shows it doesn't ring without one.
pub const MENTION_ON_RING: bool = false;
/// Where people's files come from.
const FILES_FROM: [&str; 2] = [
    "https://cdn.discordapp.com/",
    "https://media.discordapp.net/",
];

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as i64)
}

/// A snowflake made at a moment (milliseconds since 1970), for "messages after".
fn snowflake_at(ms: i64) -> i64 {
    (ms - 1_420_070_400_000).max(0) << 22
}

fn refused() -> Failure {
    Failure::Refused(dialect::REFUSED.into())
}

/// A map that keeps its newest entries, `cap` at most.
struct Kept<K, V> {
    map: HashMap<K, V>,
    order: VecDeque<K>,
    cap: usize,
}

impl<K: Eq + Hash + Clone, V> Kept<K, V> {
    fn new(cap: usize) -> Self {
        Kept {
            map: HashMap::new(),
            order: VecDeque::new(),
            cap,
        }
    }

    fn insert(&mut self, key: K, value: V) {
        if self.map.insert(key.clone(), value).is_none() {
            self.order.push_back(key);
            while self.order.len() > self.cap {
                if let Some(old) = self.order.pop_front() {
                    self.map.remove(&old);
                }
            }
        }
    }

    fn get(&self, key: &K) -> Option<&V> {
        self.map.get(key)
    }

    fn contains(&self, key: &K) -> bool {
        self.map.contains_key(key)
    }
}

/// A channel as far as Openbar needs it.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Known {
    kind: u64,
    parent: Option<i64>,
    guild: Option<i64>,
}

fn known_of(channel: &Value) -> Option<(i64, Known)> {
    Some((
        snow(&channel["id"])?,
        Known {
            kind: channel["type"].as_u64()?,
            parent: snow(&channel["parent_id"]),
            guild: snow(&channel["guild_id"]),
        },
    ))
}

fn is_thread(kind: u64) -> bool {
    (10..=12).contains(&kind)
}

/// A server's text channel: private threads can be made in it (an
/// announcement channel takes only its own kind).
fn has_threads(kind: u64) -> bool {
    kind == 0
}

/// Whether a message is to the bot: it mentions the bot, or the role a
/// server gives it (which people often pick instead).
fn mentions(d: &Value, bot: Option<i64>, roles: &HashSet<i64>) -> bool {
    let Some(bot) = bot else {
        return false;
    };
    let content = d["content"].as_str().unwrap_or("");
    d["mentions"]
        .as_array()
        .into_iter()
        .flatten()
        .any(|user| snow(&user["id"]) == Some(bot))
        || content.contains(&format!("<@{bot}>"))
        || content.contains(&format!("<@!{bot}>"))
        || d["mention_roles"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(snow)
            .any(|role| roles.contains(&role))
        || roles
            .iter()
            .any(|role| content.contains(&format!("<@&{role}>")))
}

/// A server channel whose threads are its own (text, announcement).
fn has_own_threads(kind: u64) -> bool {
    kind == 0 || kind == 5
}

/// Takes a command's "thinking…" back once Discord has it (taken back
/// before, Discord would make it after and it would stay).
fn take_back_later(rest: Arc<Rest>, app: String, token: String, heard: Arc<Mutex<Option<bool>>>) {
    thread::spawn(move || {
        let deadline = Instant::now() + TAKE_BACK_WAIT;
        let made = loop {
            if let Some(heard) = *heard.lock().unwrap() {
                break heard;
            }
            if Instant::now() >= deadline {
                break true;
            }
            thread::sleep(Duration::from_millis(20));
        };
        if made {
            let path = format!("/webhooks/{app}/{token}/messages/@original");
            let _ = rest.call("DELETE", &path, None, Scope::Other);
        }
    });
}

/// A thread's renames lately, and the name it waits to be given.
#[derive(Default)]
struct Rename {
    done: VecDeque<Instant>,
    wanted: Option<String>,
}

impl Rename {
    fn room(&mut self, now: Instant) -> bool {
        while self
            .done
            .front()
            .is_some_and(|at| now.duration_since(*at) >= RENAME_WINDOW)
        {
            self.done.pop_front();
        }
        self.done.len() < RENAMES
    }
}

/// A slash command's "thinking…", waiting for the bridge's answer.
struct Deferred {
    token: String,
    until: Instant,
    /// Whether Discord took the "thinking…": none while that's under way.
    heard: Arc<Mutex<Option<bool>>>,
}

struct Shared {
    bot: Option<i64>,
    app: Option<String>,
    /// The linked chat and its person, as the bridge's getMe says.
    chat: Option<i64>,
    user: Option<i64>,
    // The Gateway.
    running: bool,
    ready: bool,
    /// Why it isn't connected, for the bridge's next read.
    failure: Option<Failure>,
    /// Not tried again before this (Discord refused the intents).
    cool_until: Option<Instant>,
    intent_wait: Duration,
    /// Reads under way, and when one last started or ended.
    reading: usize,
    last_read: Option<Instant>,
    /// A session was ready before: one identified afresh fetches what came meanwhile.
    had_session: bool,
    backfill_due: bool,
    /// The newest message seen in the linked chat and its threads.
    newest: Option<i64>,
    intent_checked: Option<Instant>,
    identify_again: bool,
    // What waits for the bridge.
    raw: VecDeque<(String, Value)>,
    out: Vec<Value>,
    problem: Option<String>,
    // What Openbar knows.
    channels: HashMap<i64, Known>,
    members: HashMap<i64, u64>,
    messages: Kept<i64, i64>,
    files: Kept<String, u64>,
    nonces: Kept<String, ()>,
    /// Taps Discord heard back on, by id: their token, for an answer only the person sees.
    taps: HashMap<String, (String, Instant)>,
    /// Slash commands' answers waiting for the bridge's, by channel.
    deferred: HashMap<i64, Deferred>,
    /// Messages that are a command's answer, edited through its token, by id.
    responses: HashMap<i64, (String, Instant)>,
    /// The prompt the person's next message in a channel answers, until when.
    sticky: HashMap<i64, (i64, Instant)>,
    typing: HashMap<i64, Instant>,
    renames: HashMap<i64, Rename>,
    commands: Option<Value>,
    tidied: Instant,
    /// The roles servers give the bot, so mentioning one is mentioning it.
    bot_roles: HashSet<i64>,
}

impl Shared {
    fn new() -> Shared {
        Shared {
            bot: None,
            app: None,
            chat: None,
            user: None,
            running: false,
            ready: false,
            failure: None,
            cool_until: None,
            intent_wait: INTENT_WAIT,
            reading: 0,
            last_read: None,
            had_session: false,
            backfill_due: false,
            newest: None,
            intent_checked: None,
            identify_again: false,
            raw: VecDeque::new(),
            out: Vec::new(),
            problem: None,
            channels: HashMap::new(),
            members: HashMap::new(),
            messages: Kept::new(5000),
            files: Kept::new(500),
            nonces: Kept::new(500),
            taps: HashMap::new(),
            deferred: HashMap::new(),
            responses: HashMap::new(),
            sticky: HashMap::new(),
            typing: HashMap::new(),
            renames: HashMap::new(),
            commands: None,
            tidied: Instant::now(),
            bot_roles: HashSet::new(),
        }
    }

    /// The linked chat, or one of its threads.
    fn in_reach(&self, channel: i64) -> bool {
        self.chat.is_some()
            && (Some(channel) == self.chat
                || self.channels.get(&channel).and_then(|k| k.parent) == self.chat)
    }

    fn keep_channel(&mut self, id: i64, known: Known) {
        if self.channels.len() > 10_000 {
            self.channels.retain(|_, k| is_thread(k.kind));
        }
        self.channels.insert(id, known);
    }
}

/// How Openbar reaches Discord: its REST API and its Gateway, or stand-ins.
pub struct Discord {
    net: Arc<dyn rest::Net>,
    dial: Arc<dyn Dial>,
    api: String,
    gateway: Option<String>,
    idle: Duration,
}

impl Discord {
    /// Discord itself. A development build may point at a stand-in
    /// (`OPENBAR_DISCORD_API`, `OPENBAR_DISCORD_GATEWAY`).
    #[cfg(any(windows, target_os = "linux"))]
    pub fn live() -> Discord {
        let setting = |name: &str| {
            std::env::var(name)
                .ok()
                .map(|v| v.trim().trim_end_matches('/').to_owned())
                .filter(|v| !v.is_empty() && cfg!(debug_assertions))
        };
        Discord {
            net: Arc::new(rest::Live),
            dial: Arc::new(ws::Live),
            api: setting("OPENBAR_DISCORD_API").unwrap_or_else(|| rest::DEFAULT_API.to_owned()),
            gateway: setting("OPENBAR_DISCORD_GATEWAY"),
            idle: IDLE,
        }
    }

    /// Stand-ins, for tests.
    #[cfg(test)]
    pub fn with(
        net: Arc<dyn rest::Net>,
        dial: Arc<dyn Dial>,
        api: &str,
        gateway: Option<&str>,
    ) -> Discord {
        Discord {
            net,
            dial,
            api: api.trim_end_matches('/').to_owned(),
            gateway: gateway.map(str::to_owned),
            idle: IDLE,
        }
    }

    /// The Gateway closes this long after the last read (tests make it short).
    #[cfg(test)]
    pub fn idle_after(mut self, idle: Duration) -> Discord {
        self.idle = idle;
        self
    }
}

impl Api for Discord {
    fn connect(&self, token: &str) -> Arc<dyn Transport> {
        Arc::new(Client(Inner::new(self, token)))
    }
}

struct Client(Arc<Inner>);

struct Inner {
    me: Weak<Inner>,
    rest: Arc<Rest>,
    dial: Arc<dyn Dial>,
    token: String,
    gateway: Option<String>,
    idle: Duration,
    /// Where files may be fetched from: Discord's CDN, and a stand-in's own.
    files_from: Vec<String>,
    state: Mutex<Shared>,
    wake: Condvar,
    next_update: AtomicI64,
    chores: AtomicBool,
}

/// A read under way, for the Gateway's idle clock.
struct Reading<'a>(&'a Inner);

impl<'a> Reading<'a> {
    fn new(inner: &'a Inner) -> Self {
        let mut state = inner.state.lock().unwrap();
        state.reading += 1;
        state.last_read = Some(Instant::now());
        Reading(inner)
    }
}

impl Drop for Reading<'_> {
    fn drop(&mut self) {
        let mut state = self.0.state.lock().unwrap();
        state.reading = state.reading.saturating_sub(1);
        state.last_read = Some(Instant::now());
    }
}

/// Waits, a little at a time, while the transport is still wanted.
fn pause(weak: &Weak<Inner>, wait: Duration) {
    let until = Instant::now() + wait;
    while Instant::now() < until {
        match weak.upgrade() {
            Some(inner) if !inner.idle() => {}
            _ => return,
        }
        thread::sleep(
            until
                .saturating_duration_since(Instant::now())
                .min(Duration::from_millis(250)),
        );
    }
}

/// A wait that grows with the tries, with some jitter.
fn backoff(tries: u32) -> Duration {
    let base = 2f64.powi(tries.min(6) as i32).min(60.0);
    Duration::from_secs_f64(base * (0.5 + gateway::jitter()))
}

/// The Gateway's thread: connects, resumes or identifies again, backs off,
/// and stops once nothing reads (or Discord won't have the bot).
fn read_gateway(weak: Weak<Inner>) {
    let Some((dial, token)) = weak.upgrade().map(|i| (i.dial.clone(), i.token.clone())) else {
        return;
    };
    let mut session = gateway::Session::new(&token);
    let mut tries = 0u32;
    loop {
        let Some(inner) = weak.upgrade() else {
            return;
        };
        if inner.stop_if_idle() {
            return;
        }
        let address = match session.resume_url.clone().filter(|_| session.resumable()) {
            Some(url) => Ok(url),
            None => inner.address(),
        };
        let address = match address {
            Ok(address) => address,
            Err(Failure::Unauthorized) => {
                inner.stopped(Some(Fatal::Unauthorized));
                return;
            }
            Err(failure) => {
                inner.failing();
                drop(inner);
                tries += 1;
                let wait = match failure {
                    Failure::TooMany(seconds) => Duration::from_secs(seconds.min(600)),
                    _ => backoff(tries),
                };
                pause(&weak, wait);
                continue;
            }
        };
        drop(inner);
        let Some(mut socket) = dial.dial(&gateway::address(&address)) else {
            if let Some(inner) = weak.upgrade() {
                inner.failing();
            }
            tries += 1;
            // A resume address that doesn't answer: start afresh.
            if tries >= 3 {
                session.forget();
            }
            pause(&weak, backoff(tries));
            continue;
        };
        let (on_event, on_keep, on_tick) = (weak.clone(), weak.clone(), weak.clone());
        let ended = gateway::run(
            socket.as_mut(),
            &mut session,
            &mut |name, d| {
                if let Some(inner) = on_event.upgrade() {
                    inner.dispatch(name, d);
                }
            },
            &|| on_keep.upgrade().is_some_and(|inner| inner.keeps()),
            &mut || {
                if let Some(inner) = on_tick.upgrade() {
                    inner.tick();
                }
            },
        );
        drop(socket);
        let Some(inner) = weak.upgrade() else {
            return;
        };
        if inner.disconnected() {
            tries = 0;
        }
        match ended {
            Ended::Resume => {}
            Ended::Identify => {
                session.forget();
                drop(inner);
                let (least, more) = IDENTIFY_PAUSE;
                pause(&weak, least + more.mul_f64(gateway::jitter()));
                continue;
            }
            Ended::Dropped => inner.failing(),
            Ended::Fatal(fatal) => {
                inner.stopped(Some(fatal));
                return;
            }
            Ended::Stopped if inner.stop_if_idle() => return,
            // Asked to identify again (to check the intents).
            Ended::Stopped => {
                session.forget();
                continue;
            }
        }
        drop(inner);
        if tries > 0 {
            pause(&weak, backoff(tries));
        }
        tries += 1;
    }
}

impl Inner {
    fn new(config: &Discord, token: &str) -> Arc<Inner> {
        let mut files_from: Vec<String> = FILES_FROM.iter().map(|s| (*s).to_owned()).collect();
        if config.api != rest::DEFAULT_API
            && let Ok(url) = url::Url::parse(&config.api)
        {
            files_from.push(format!("{}/", url.origin().ascii_serialization()));
        }
        Arc::new_cyclic(|me| Inner {
            me: me.clone(),
            rest: Arc::new(Rest::new(config.net.clone(), &config.api, token)),
            dial: config.dial.clone(),
            token: token.to_owned(),
            gateway: config.gateway.clone(),
            idle: config.idle,
            files_from,
            state: Mutex::new(Shared::new()),
            wake: Condvar::new(),
            next_update: AtomicI64::new(now_ms()),
            chores: AtomicBool::new(false),
        })
    }

    // MARK: The Gateway

    fn idle(&self) -> bool {
        let state = self.state.lock().unwrap();
        state.reading == 0 && state.last_read.is_none_or(|at| at.elapsed() > self.idle)
    }

    /// Stops when nothing reads any more, in one step, so a read that starts
    /// meanwhile finds it stopped and starts it again.
    fn stop_if_idle(&self) -> bool {
        let mut state = self.state.lock().unwrap();
        let idle = state.reading == 0 && state.last_read.is_none_or(|at| at.elapsed() > self.idle);
        if idle {
            state.running = false;
            state.ready = false;
            state.failure = None;
        }
        idle
    }

    /// Whether the connection goes on: something still reads, and no check
    /// of the intents asks for a fresh session.
    fn keeps(&self) -> bool {
        if self.idle() {
            return false;
        }
        !std::mem::take(&mut self.state.lock().unwrap().identify_again)
    }

    /// Where to connect: the stand-in's, else what `/gateway/bot` says,
    /// once Discord's daily limit on new sessions allows.
    fn address(&self) -> Result<String, Failure> {
        if let Some(address) = &self.gateway {
            return Ok(address.clone());
        }
        let found = self.rest.call("GET", "/gateway/bot", None, Scope::Other)?;
        let limit = &found["session_start_limit"];
        if limit["remaining"].as_u64() == Some(0) {
            let wait = limit["reset_after"].as_u64().unwrap_or(60_000) / 1000;
            return Err(Failure::TooMany(wait.max(1)));
        }
        found["url"]
            .as_str()
            .map(str::to_owned)
            .ok_or(Failure::Network)
    }

    fn ensure_gateway(&self) {
        let mut state = self.state.lock().unwrap();
        if state.running || state.failure == Some(Failure::Unauthorized) {
            return;
        }
        if state.cool_until.is_some_and(|until| Instant::now() < until) {
            return;
        }
        state.running = true;
        // A problem still shows until a session proves it gone.
        if !matches!(state.failure, Some(Failure::Problem(_))) {
            state.failure = None;
        }
        drop(state);
        let weak = self.me.clone();
        if thread::Builder::new()
            .name("discord-gateway".into())
            .spawn(move || read_gateway(weak))
            .is_err()
        {
            self.state.lock().unwrap().running = false;
        }
    }

    /// Couldn't connect: the bridge's read says so, unless connected meanwhile.
    fn failing(&self) {
        let mut state = self.state.lock().unwrap();
        if !state.ready && !matches!(state.failure, Some(Failure::Problem(_))) {
            state.failure = Some(Failure::Network);
        }
        drop(state);
        self.wake.notify_all();
    }

    /// A connection ended: whether it had been ready.
    fn disconnected(&self) -> bool {
        std::mem::take(&mut self.state.lock().unwrap().ready)
    }

    fn stopped(&self, fatal: Option<Fatal>) {
        let mut state = self.state.lock().unwrap();
        state.running = false;
        state.ready = false;
        match fatal {
            Some(Fatal::Unauthorized) => state.failure = Some(Failure::Unauthorized),
            Some(Fatal::IntentOff) => {
                state.failure = Some(Failure::Problem(dialect::INTENT_OFF.into()));
                state.cool_until = Some(Instant::now() + state.intent_wait);
                state.intent_wait = (state.intent_wait * 2).min(INTENT_WAIT_MOST);
            }
            None => state.failure = None,
        }
        drop(state);
        self.wake.notify_all();
    }

    /// One dispatch, on the Gateway's thread: kept for the bridge, or what
    /// Openbar learns of channels and servers. Taps and commands are
    /// answered at once (Discord waits three seconds).
    fn dispatch(&self, name: &str, d: &Value) {
        let mut state = self.state.lock().unwrap();
        match name {
            "READY" => {
                state.ready = true;
                state.failure = None;
                state.cool_until = None;
                state.intent_wait = INTENT_WAIT;
                if let Some(bot) = snow(&d["user"]["id"]) {
                    state.bot = Some(bot);
                }
                if let Some(app) = d["application"]["id"].as_str() {
                    state.app = Some(app.to_owned());
                }
                state.backfill_due = state.had_session;
                state.had_session = true;
            }
            "RESUMED" => {
                state.ready = true;
                state.failure = None;
            }
            "GUILD_CREATE" => {
                let guild = snow(&d["id"]);
                if let (Some(guild), Some(count)) = (guild, d["member_count"].as_u64()) {
                    state.members.insert(guild, count);
                }
                let bot = state.bot;
                for role in d["roles"].as_array().into_iter().flatten() {
                    if bot.is_some()
                        && snow(&role["tags"]["bot_id"]) == bot
                        && let Some(id) = snow(&role["id"])
                    {
                        state.bot_roles.insert(id);
                    }
                }
                for channel in d["channels"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .chain(d["threads"].as_array().into_iter().flatten())
                {
                    if let Some((id, mut known)) = known_of(channel) {
                        known.guild = known.guild.or(guild);
                        state.keep_channel(id, known);
                    }
                }
            }
            "CHANNEL_CREATE" | "CHANNEL_UPDATE" | "THREAD_CREATE" | "THREAD_UPDATE" => {
                if let Some((id, known)) = known_of(d) {
                    state.keep_channel(id, known);
                }
            }
            "THREAD_LIST_SYNC" => {
                for thread in d["threads"].as_array().into_iter().flatten() {
                    if let Some((id, known)) = known_of(thread) {
                        state.keep_channel(id, known);
                    }
                }
            }
            "CHANNEL_DELETE" | "THREAD_DELETE" => {
                if let Some(id) = snow(&d["id"]) {
                    state.channels.remove(&id);
                }
            }
            "MESSAGE_CREATE" => self.saw_message(&mut state, d),
            "INTERACTION_CREATE" => self.saw_interaction(&mut state, d),
            _ => return,
        }
        drop(state);
        self.wake.notify_all();
    }

    fn saw_message(&self, state: &mut Shared, d: &Value) {
        let (Some(id), Some(channel)) = (snow(&d["id"]), snow(&d["channel_id"])) else {
            return;
        };
        let reach = state.in_reach(channel);
        // Seen already (fetched after a fresh session): not handed on twice.
        let seen = state.messages.contains(&id);
        // Where messages are, kept for edits and reactions: the linked
        // chat's, a DM's, and any while linking, not the whole server's.
        if reach || d["guild_id"].is_null() || state.chat.is_none() {
            state.messages.insert(id, channel);
        }
        if reach {
            state.newest = Some(state.newest.map_or(id, |n| n.max(id)));
        }
        let author = snow(&d["author"]["id"]);
        let kind = d["type"].as_u64().unwrap_or(0);
        if d["author"]["bot"].as_bool() == Some(true) || !d["webhook_id"].is_null() {
            // The bot's own message in the linked chat that this computer
            // didn't send: another computer posts with the same bot.
            let ours = d["nonce"]
                .as_str()
                .is_some_and(|n| state.nonces.contains(&n.to_owned()));
            if reach
                && author.is_some()
                && author == state.bot
                && (kind == 0 || kind == 19)
                && d["webhook_id"].is_null()
                && d["interaction_metadata"].is_null()
                && d["interaction"].is_null()
                && !ours
            {
                state.problem = Some(dialect::SHARED_CHANNEL.into());
            }
            return;
        }
        if (kind != 0 && kind != 19) || seen {
            return;
        }
        // The person's message came empty: maybe the Message Content Intent
        // went off. A fresh session says (Discord refuses it if so).
        let empty = |field: &str| d[field].as_array().is_none_or(|a| a.is_empty());
        if !d["guild_id"].is_null()
            && reach
            && author == state.user
            && d["content"].as_str().is_none_or(str::is_empty)
            && empty("attachments")
            && empty("sticker_items")
            && empty("embeds")
            && empty("components")
            && empty("message_snapshots")
            && d["poll"].is_null()
            && state
                .intent_checked
                .is_none_or(|at| at.elapsed() >= INTENT_CHECK)
        {
            state.intent_checked = Some(Instant::now());
            state.identify_again = true;
        }
        state.raw.push_back(("MESSAGE_CREATE".into(), d.clone()));
    }

    fn saw_interaction(&self, state: &mut Shared, d: &Value) {
        let (Some(id), Some(token)) = (d["id"].as_str(), d["token"].as_str()) else {
            return;
        };
        if state.app.is_none() {
            state.app = d["application_id"].as_str().map(str::to_owned);
        }
        if let Some((channel, known)) = known_of(&d["channel"]) {
            state.keep_channel(channel, known);
        }
        let channel = snow(&d["channel_id"]).or_else(|| snow(&d["channel"]["id"]));
        // Only taps and commands in this computer's chat (or anywhere before
        // it's known): another computer with the same bot answers its own,
        // and Discord takes one answer. A server's channel not known yet may
        // be a thread of the chat.
        let elsewhere = state.chat.is_some()
            && channel.is_none_or(|c| {
                !state.in_reach(c) && (d["guild_id"].is_null() || state.channels.contains_key(&c))
            });
        if elsewhere {
            return;
        }
        // The message tapped is where its edits go.
        if let (Some(message), Some(channel)) = (snow(&d["message"]["id"]), channel) {
            state.messages.insert(message, channel);
        }
        let heard = Arc::new(Mutex::new(None));
        let user = snow(&d["member"]["user"]["id"]).or_else(|| snow(&d["user"]["id"]));
        let stranger = state.user.is_some() && user != state.user;
        // Taken back right after, on the same thread: an earlier command's
        // "thinking…" replaced here, or a stranger's own.
        let mut take_back: Option<String> = None;
        let answer = match d["type"].as_u64() {
            // A tap: heard, with nothing changed (the bridge edits what it wants).
            Some(3) => {
                state
                    .taps
                    .insert(id.to_owned(), (token.to_owned(), Instant::now()));
                json!({"type": 6})
            }
            // A stranger's command: "thinking…" only they see, then gone.
            Some(2) if stranger => {
                take_back = Some(token.to_owned());
                json!({"type": 5, "data": {"flags": dialect::EPHEMERAL}})
            }
            // A command: "thinking…" until the bridge answers.
            Some(2) => {
                if let Some(channel) = channel
                    && let Some(old) = state.deferred.insert(
                        channel,
                        Deferred {
                            token: token.to_owned(),
                            until: Instant::now() + DEFERRED_FOR,
                            heard: heard.clone(),
                        },
                    )
                    && let Some(app) = state.app.clone()
                {
                    take_back_later(self.rest.clone(), app, old.token, old.heard);
                }
                json!({"type": 5})
            }
            _ => return,
        };
        let rest = self.rest.clone();
        let path = format!("/interactions/{id}/{token}/callback");
        let app = state.app.clone();
        thread::spawn(move || {
            // Once more after a moment, if Discord didn't take it (it waits three seconds).
            let mut sent = rest.call("POST", &path, Some(&answer), Scope::Other);
            if matches!(sent, Err(Failure::Network | Failure::TooMany(_))) {
                let timed_out = sent == Err(Failure::Network);
                thread::sleep(Duration::from_millis(300));
                sent = rest.call("POST", &path, Some(&answer), Scope::Other);
                // Refused after a call that got no answer: Discord had that
                // one already (an interaction is answered once).
                if timed_out && matches!(sent, Err(Failure::Refused(_))) {
                    sent = Ok(Value::Null);
                }
            }
            *heard.lock().unwrap() = Some(sent.is_ok());
            if let (Some(token), Some(app), true) = (take_back, app, sent.is_ok()) {
                let path = format!("/webhooks/{app}/{token}/messages/@original");
                let _ = rest.call("DELETE", &path, None, Scope::Other);
            }
        });
        state
            .raw
            .push_back(("INTERACTION_CREATE".into(), d.clone()));
    }

    /// About once a second on the Gateway's thread: chores that are due go
    /// on a thread of their own, so the heartbeat never waits on them.
    fn tick(&self) {
        let due = {
            let state = self.state.lock().unwrap();
            let now = Instant::now();
            state.deferred.values().any(|d| d.until <= now)
                || state.renames.values().any(|r| r.wanted.is_some())
                || now.duration_since(state.tidied) >= TIDY_EVERY
        };
        if due && !self.chores.swap(true, Ordering::AcqRel) {
            let me = self.me.clone();
            thread::spawn(move || {
                if let Some(inner) = me.upgrade() {
                    inner.chores();
                    inner.chores.store(false, Ordering::Release);
                }
            });
        }
    }

    /// Commands nobody answered lose their "thinking…"; renames that waited
    /// for Discord's limit go; old tokens and prompts are let go.
    fn chores(&self) {
        let now = Instant::now();
        let (expired, renames, app) = {
            let mut state = self.state.lock().unwrap();
            state.tidied = now;
            let expired: Vec<String> = state
                .deferred
                .values()
                .filter(|d| d.until <= now)
                .map(|d| d.token.clone())
                .collect();
            state.deferred.retain(|_, d| d.until > now);
            state
                .taps
                .retain(|_, (_, at)| now.duration_since(*at) < TOKEN_FOR);
            state
                .responses
                .retain(|_, (_, at)| now.duration_since(*at) < TOKEN_FOR);
            state.sticky.retain(|_, (_, until)| *until > now);
            state
                .typing
                .retain(|_, at| now.duration_since(*at) < TYPING_EVERY * 2);
            let renames: Vec<(i64, String)> = state
                .renames
                .iter_mut()
                .filter_map(|(thread, rename)| {
                    if rename.wanted.is_some() && rename.room(now) {
                        rename.wanted.take().map(|name| (*thread, name))
                    } else {
                        None
                    }
                })
                .collect();
            (expired, renames, state.app.clone())
        };
        if let Some(app) = app {
            for token in expired {
                self.delete_answer(&app, &token);
            }
        }
        for (thread, name) in renames {
            self.rename_now(thread, name);
        }
    }

    fn delete_answer(&self, app: &str, token: &str) {
        let _ = self.rest.call(
            "DELETE",
            &format!("/webhooks/{app}/{token}/messages/@original"),
            None,
            Scope::Other,
        );
    }

    // MARK: Updates

    fn updates(&self, body: &Value) -> Result<Value, Failure> {
        let offset = body["offset"].as_i64().unwrap_or(0);
        let timeout = Duration::from_secs(body["timeout"].as_u64().unwrap_or(0).min(60));
        // Numbers never fall behind what the bridge read (a clock set back).
        self.next_update.fetch_max(offset, Ordering::Relaxed);
        let _reading = Reading::new(self);
        self.ensure_gateway();
        if offset < 0 {
            // Telegram's way of starting afresh: what waited is let go.
            let mut state = self.state.lock().unwrap();
            state.raw.clear();
            state.out.clear();
            return Ok(json!([]));
        }
        let deadline = Instant::now() + timeout;
        loop {
            self.backfill();
            let raw = {
                let mut state = self.state.lock().unwrap();
                state
                    .out
                    .retain(|u| u["update_id"].as_i64().unwrap_or(0) >= offset);
                if let Some(problem) = state.problem.take() {
                    return Err(Failure::Problem(problem));
                }
                std::mem::take(&mut state.raw)
            };
            let fresh: Vec<Value> = raw
                .into_iter()
                .flat_map(|(name, d)| self.convert(&name, &d))
                .collect();
            let mut state = self.state.lock().unwrap();
            state.out.extend(fresh);
            if !state.out.is_empty() {
                return Ok(Value::Array(state.out.iter().take(100).cloned().collect()));
            }
            if !state.ready
                && let Some(failure) = state.failure.clone()
            {
                return Err(failure);
            }
            let now = Instant::now();
            if now >= deadline {
                return Ok(json!([]));
            }
            if state.raw.is_empty() && state.problem.is_none() && !state.backfill_due {
                let wait = (deadline - now).min(Duration::from_secs(1));
                drop(self.wake.wait_timeout(state, wait).unwrap());
            }
        }
    }

    /// An event as the bridge's updates, each its own number.
    fn convert(&self, name: &str, d: &Value) -> Vec<Value> {
        let channel = snow(&d["channel_id"]).or_else(|| snow(&d["channel"]["id"]));
        let parent = channel.and_then(|c| self.parent_of(c));
        let mut seen = Seen {
            parent,
            ..Default::default()
        };
        let updates: Vec<Value> = {
            let mut state = self.state.lock().unwrap();
            seen.bot = state.bot;
            match name {
                "MESSAGE_CREATE" => {
                    // While linking, a server channel's message that isn't
                    // to the bot says so: its right code links, but a wrong
                    // one is someone else's word, not a try (a DM always is one).
                    let addressed = state.chat.is_some()
                        || d["guild_id"].is_null()
                        || mentions(d, state.bot, &state.bot_roles);
                    // Mentioning the bot's role is mentioning the bot: left out of the words.
                    let roles: Vec<i64> = state.bot_roles.iter().copied().collect();
                    let stripped;
                    let d = if roles.is_empty() {
                        d
                    } else {
                        let mut copy = d.clone();
                        if let Some(content) = d["content"].as_str() {
                            let mut content = content.to_owned();
                            for role in &roles {
                                content = content.replace(&format!("<@&{role}>"), "");
                            }
                            copy["content"] = json!(content);
                        }
                        stripped = copy;
                        &stripped
                    };
                    // The chat's message (in a thread only learnt now): kept for its 👍.
                    if let (Some(id), Some(channel)) = (snow(&d["id"]), channel)
                        && state.chat.is_some()
                        && (parent == state.chat || Some(channel) == state.chat)
                    {
                        state.messages.insert(id, channel);
                    }
                    let author = snow(&d["author"]["id"]);
                    // The person's next message after a prompt answers it.
                    let said = d["content"].as_str().is_some_and(|c| !c.trim().is_empty())
                        || d["attachments"].as_array().is_some_and(|a| !a.is_empty());
                    if d["message_reference"].is_null()
                        && said
                        && author.is_some()
                        && (state.user.is_none() || author == state.user)
                        && let Some(channel) = channel
                        && let Some((prompt, until)) = state.sticky.remove(&channel)
                        && until > Instant::now()
                    {
                        seen.sticky = Some(prompt);
                    }
                    for file in d["attachments"].as_array().into_iter().flatten() {
                        if let (Some(url), Some(size)) =
                            (file["url"].as_str(), file["size"].as_u64())
                        {
                            state.files.insert(url.to_owned(), size);
                        }
                    }
                    dialect::messages_of(d, &seen)
                        .into_iter()
                        .map(|mut m| {
                            if !addressed {
                                m["addressed"] = json!(false);
                            }
                            json!({"message": m})
                        })
                        .collect()
                }
                "INTERACTION_CREATE" => dialect::interaction_of(d, &seen).into_iter().collect(),
                _ => Vec::new(),
            }
        };
        updates
            .into_iter()
            .map(|mut update| {
                update["update_id"] = json!(self.next_update.fetch_add(1, Ordering::Relaxed));
                update
            })
            .collect()
    }

    /// What a channel is: kept, else asked of Discord once.
    fn known(&self, channel: i64) -> Option<Known> {
        if let Some(known) = self.state.lock().unwrap().channels.get(&channel) {
            return Some(*known);
        }
        let found = self
            .rest
            .call("GET", &format!("/channels/{channel}"), None, Scope::Other)
            .ok()?;
        let (_, known) = known_of(&found)?;
        self.state.lock().unwrap().keep_channel(channel, known);
        Some(known)
    }

    /// The chat a thread belongs to, when it is a thread of a text channel;
    /// a forum's post is a chat of its own.
    fn parent_of(&self, channel: i64) -> Option<i64> {
        let known = self.known(channel)?;
        if !is_thread(known.kind) {
            return None;
        }
        let parent = known.parent?;
        match self.known(parent) {
            Some(p) if !has_own_threads(p.kind) => None,
            _ => Some(parent),
        }
    }

    /// After the bot identified afresh: the person's messages in the linked
    /// chat and its threads since the last one seen, ten minutes back at most.
    fn backfill(&self) {
        let (user, after, channels) = {
            let mut state = self.state.lock().unwrap();
            if !std::mem::take(&mut state.backfill_due) {
                return;
            }
            let (Some(chat), Some(user)) = (state.chat, state.user) else {
                return;
            };
            let floor = snowflake_at(now_ms() - BACKFILL_MS);
            let after = state.newest.unwrap_or(floor).max(floor);
            // The newest threads (a snowflake grows with time).
            let mut threads: Vec<i64> = state
                .channels
                .iter()
                .filter(|(_, k)| k.parent == Some(chat) && is_thread(k.kind))
                .map(|(id, _)| *id)
                .collect();
            threads.sort_unstable_by(|a, b| b.cmp(a));
            threads.truncate(20);
            let mut channels = vec![chat];
            channels.extend(threads);
            (user, after, channels)
        };
        for channel in channels {
            let Ok(found) = self.rest.call(
                "GET",
                &format!("/channels/{channel}/messages?after={after}&limit=50"),
                None,
                Scope::Other,
            ) else {
                continue;
            };
            let mut found: Vec<Value> = found.as_array().cloned().unwrap_or_default();
            found.sort_by_key(|m| snow(&m["id"]).unwrap_or(0));
            let mut state = self.state.lock().unwrap();
            for mut message in found {
                let Some(id) = snow(&message["id"]) else {
                    continue;
                };
                if snow(&message["author"]["id"]) != Some(user) || state.messages.contains(&id) {
                    continue;
                }
                state.messages.insert(id, channel);
                message["channel_id"] = json!(channel.to_string());
                state.raw.push_back(("MESSAGE_CREATE".into(), message));
            }
        }
    }

    // MARK: Calls

    fn nonce(&self) -> String {
        let nonce: String = super::messages::random_bytes(12)
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect();
        self.state.lock().unwrap().nonces.insert(nonce.clone(), ());
        nonce
    }

    fn remember(&self, message: i64, channel: i64) {
        self.state.lock().unwrap().messages.insert(message, channel);
    }

    fn message_channel(&self, message: i64) -> Option<i64> {
        self.state.lock().unwrap().messages.get(&message).copied()
    }

    fn known_thread(&self, channel: i64) -> bool {
        self.state
            .lock()
            .unwrap()
            .channels
            .get(&channel)
            .is_some_and(|k| is_thread(k.kind))
    }

    /// A call in a thread Discord archived: opened again and tried once
    /// more; still refused, the thread reads as lost.
    fn unarchived(
        &self,
        thread: i64,
        attempt: impl Fn() -> Result<Value, Failure>,
    ) -> Result<Value, Failure> {
        match attempt() {
            Err(Failure::Refused(words)) if words == dialect::ARCHIVED => {
                let _ = self.rest.call(
                    "PATCH",
                    &format!("/channels/{thread}"),
                    Some(&json!({"archived": false})),
                    Scope::Thread,
                );
                attempt().map_err(|failure| match failure {
                    Failure::Refused(words) if words == dialect::ARCHIVED => {
                        Failure::Refused(dialect::THREAD_GONE.into())
                    }
                    other => other,
                })
            }
            other => other,
        }
    }

    /// A slash command's "thinking…" in a channel the bridge's message can
    /// take the place of: still in time (a late one the chores take back),
    /// and heard by Discord first.
    fn take_deferred(&self, channel: i64) -> Option<(String, String)> {
        let (deferred, app) = {
            let mut state = self.state.lock().unwrap();
            if state
                .deferred
                .get(&channel)
                .is_none_or(|d| d.until <= Instant::now())
            {
                return None;
            }
            (state.deferred.remove(&channel)?, state.app.clone())
        };
        let deadline = Instant::now() + HEARD_WAIT;
        let heard = loop {
            if let Some(heard) = *deferred.heard.lock().unwrap() {
                break Some(heard);
            }
            if Instant::now() >= deadline {
                break None;
            }
            thread::sleep(Duration::from_millis(20));
        };
        match (heard, app) {
            (Some(true), Some(app)) => Some((app, deferred.token)),
            // Discord didn't take it: there's nothing to replace.
            (Some(false), _) => None,
            // Not heard yet, or no application known: the chores take it
            // back once its time is up, unless a newer command came
            // meanwhile (that one stays): then it is taken back now.
            (_, app) => {
                let mut state = self.state.lock().unwrap();
                match state.deferred.entry(channel) {
                    std::collections::hash_map::Entry::Vacant(slot) => {
                        slot.insert(deferred);
                    }
                    std::collections::hash_map::Entry::Occupied(_) => {
                        drop(state);
                        if let Some(app) = app {
                            take_back_later(self.rest.clone(), app, deferred.token, deferred.heard);
                        }
                    }
                }
                None
            }
        }
    }

    fn send_message(&self, body: &Value) -> Result<Value, Failure> {
        let channel = dialect::channel_of(body).ok_or_else(refused)?;
        let thread = snow(&body["message_thread_id"]).is_some();
        let scope = if thread { Scope::Thread } else { Scope::Chat };
        let asks = body["reply_markup"]["force_reply"].as_bool() == Some(true);
        let answer = |id: i64| {
            json!({"message_id": id, "date": dialect::made_at(id),
                   "chat": {"id": snow(&body["chat_id"])}})
        };
        // The bridge's answer to a slash command takes the place of its "thinking…".
        if let Some((app, token)) = self.take_deferred(channel) {
            let mut edit = dialect::message(body, None, true);
            if let Some(fields) = edit.as_object_mut() {
                fields.remove("flags");
            }
            let path = format!("/webhooks/{app}/{token}/messages/@original");
            match self.rest.call("PATCH", &path, Some(&edit), Scope::Other) {
                Ok(sent) if snow(&sent["id"]).is_some() => {
                    let id = snow(&sent["id"]).unwrap_or(0);
                    let mut state = self.state.lock().unwrap();
                    state.messages.insert(id, channel);
                    state.responses.insert(id, (token, Instant::now()));
                    if asks {
                        state
                            .sticky
                            .insert(channel, (id, Instant::now() + STICKY_FOR));
                    }
                    return Ok(answer(id));
                }
                _ => self.delete_answer(&app, &token),
            }
        }
        let nonce = self.nonce();
        let mut json = dialect::message(body, Some(&nonce), false);
        if MENTION_ON_RING
            && thread
            && !body["disable_notification"].as_bool().unwrap_or(false)
            && let Some(content) = json["content"].as_str().map(str::to_owned)
            && let Some(user) = self.state.lock().unwrap().user
        {
            json["content"] = json!(format!("<@{user}> {content}"));
            json["allowed_mentions"] = json!({"parse": [], "users": [user.to_string()]});
        }
        let path = format!("/channels/{channel}/messages");
        let call = || self.rest.call("POST", &path, Some(&json), scope);
        let sent = if thread {
            self.unarchived(channel, call)
        } else {
            call()
        }?;
        let id = snow(&sent["id"]).ok_or(Failure::Network)?;
        let mut state = self.state.lock().unwrap();
        state.messages.insert(id, channel);
        if asks {
            state
                .sticky
                .insert(channel, (id, Instant::now() + STICKY_FOR));
        }
        Ok(answer(id))
    }

    /// editMessageText, editMessageReplyMarkup, deleteMessage: in the channel
    /// the message is in, through its token while it is a command's answer.
    fn edit(&self, method: &str, body: &Value) -> Result<Value, Failure> {
        let id = snow(&body["message_id"]).ok_or_else(refused)?;
        let done = || {
            if method == "deleteMessage" {
                json!(true)
            } else {
                json!({"message_id": id})
            }
        };
        let response = {
            let state = self.state.lock().unwrap();
            state
                .responses
                .get(&id)
                .filter(|(_, at)| at.elapsed() < TOKEN_FOR)
                .map(|(token, _)| token.clone())
                .zip(state.app.clone())
        };
        if let Some((token, app)) = response {
            let path = format!("/webhooks/{app}/{token}/messages/{id}");
            let result = match method {
                "deleteMessage" => self.rest.call("DELETE", &path, None, Scope::Message),
                "editMessageReplyMarkup" => self.rest.call(
                    "PATCH",
                    &path,
                    Some(
                        &json!({"components": dialect::components(&body["reply_markup"]["inline_keyboard"])}),
                    ),
                    Scope::Message,
                ),
                _ => {
                    let mut edit = dialect::message(body, None, true);
                    if let Some(fields) = edit.as_object_mut() {
                        fields.remove("flags");
                    }
                    self.rest.call("PATCH", &path, Some(&edit), Scope::Message)
                }
            };
            return result.map(|_| done());
        }
        let channel = self.message_channel(id).or_else(|| snow(&body["chat_id"]));
        let request = dialect::request(
            method,
            body,
            &Target {
                channel,
                ..Default::default()
            },
        )
        .ok_or_else(refused)?;
        let call = || {
            self.rest.call(
                request.verb,
                &request.path,
                request.json.as_ref(),
                Scope::Message,
            )
        };
        match channel.filter(|c| self.known_thread(*c)) {
            Some(thread) => self.unarchived(thread, call),
            None => call(),
        }
        .map(|_| done())
    }

    fn typing(&self, body: &Value) -> Result<Value, Failure> {
        let channel = dialect::channel_of(body).ok_or_else(refused)?;
        {
            let mut state = self.state.lock().unwrap();
            if state
                .typing
                .get(&channel)
                .is_some_and(|at| at.elapsed() < TYPING_EVERY)
            {
                return Ok(json!(true));
            }
            state.typing.insert(channel, Instant::now());
        }
        let request =
            dialect::request("sendChatAction", body, &Target::default()).ok_or_else(refused)?;
        let scope = if snow(&body["message_thread_id"]).is_some() {
            Scope::Thread
        } else {
            Scope::Chat
        };
        self.rest
            .call(request.verb, &request.path, None, scope)
            .map(|_| json!(true))
    }

    fn react(&self, body: &Value) -> Result<Value, Failure> {
        let channel = snow(&body["message_id"])
            .and_then(|id| self.message_channel(id))
            .or_else(|| snow(&body["chat_id"]));
        let Some(request) = dialect::request(
            "setMessageReaction",
            body,
            &Target {
                channel,
                ..Default::default()
            },
        ) else {
            return Ok(json!(true));
        };
        let call = || {
            self.rest
                .call(request.verb, &request.path, None, Scope::Message)
        };
        match channel.filter(|c| self.known_thread(*c)) {
            Some(thread) => self.unarchived(thread, call),
            None => call(),
        }
        .map(|_| json!(true))
    }

    /// A session's thread: private, seen by the bot and the person only,
    /// public where the bot may not make a private one; the person is
    /// added to it, so it shows in their list and its messages reach them.
    fn make_thread(&self, body: &Value) -> Result<Value, Failure> {
        let chat = snow(&body["chat_id"]).ok_or_else(refused)?;
        let name = body["name"].as_str().unwrap_or("");
        let private =
            dialect::request("createForumTopic", body, &Target::default()).ok_or_else(refused)?;
        let public = || {
            let public = dialect::public_thread(chat, name);
            self.rest
                .call(public.verb, &public.path, public.json.as_ref(), Scope::Chat)
        };
        // A private thread only its members see: without the person known
        // (getMe tells), they couldn't be added, so it would stay hidden.
        let person_known = self.state.lock().unwrap().user.is_some();
        let made = if !person_known {
            public()
        } else {
            match self.rest.call(
                private.verb,
                &private.path,
                private.json.as_ref(),
                Scope::Chat,
            ) {
                Err(Failure::Problem(_)) => public(),
                Err(Failure::Refused(words)) if !super::bridge::blocked(&words) => public(),
                other => other,
            }
        }?;
        let thread = snow(&made["id"]).ok_or(Failure::Network)?;
        let user = {
            let mut state = self.state.lock().unwrap();
            let guild = state.channels.get(&chat).and_then(|k| k.guild);
            state.keep_channel(
                thread,
                Known {
                    kind: made["type"].as_u64().unwrap_or(dialect::PRIVATE_THREAD),
                    parent: Some(chat),
                    guild: snow(&made["guild_id"]).or(guild),
                },
            );
            state.user
        };
        if let Some(user) = user {
            let _ = self.rest.call(
                "PUT",
                &format!("/channels/{thread}/thread-members/{user}"),
                None,
                Scope::Thread,
            );
        }
        Ok(json!({"message_thread_id": thread, "name": made["name"],
                  "icon_color": body["icon_color"]}))
    }

    /// A thread renamed, within Discord's two renames in ten minutes: a
    /// name that has to wait goes once there's room, the latest one only.
    fn rename(&self, body: &Value) -> Result<Value, Failure> {
        let thread = snow(&body["message_thread_id"]).ok_or_else(refused)?;
        let name = dialect::thread_name(body["name"].as_str().unwrap_or(""));
        let now = {
            let mut state = self.state.lock().unwrap();
            let rename = state.renames.entry(thread).or_default();
            if rename.room(Instant::now()) {
                rename.wanted = None;
                true
            } else {
                rename.wanted = Some(name.clone());
                false
            }
        };
        if now {
            self.rename_now(thread, name);
        }
        Ok(json!(true))
    }

    /// What a thread is called now, by whoever renamed it last.
    fn name_of(&self, body: &Value) -> Result<Value, Failure> {
        let thread = snow(&body["message_thread_id"]).ok_or_else(refused)?;
        let found = self
            .rest
            .call("GET", &format!("/channels/{thread}"), None, Scope::Thread)?;
        let name = found["name"].as_str().ok_or_else(refused)?;
        Ok(json!({"name": name}))
    }

    fn rename_now(&self, thread: i64, name: String) {
        let result = self.unarchived(thread, || {
            self.rest.call(
                "PATCH",
                &format!("/channels/{thread}"),
                Some(&json!({"name": name})),
                Scope::Thread,
            )
        });
        let mut state = self.state.lock().unwrap();
        if state.renames.len() > 500 {
            state.renames.retain(|_, r| r.wanted.is_some());
        }
        let rename = state.renames.entry(thread).or_default();
        match result {
            Ok(_) => rename.done.push_back(Instant::now()),
            // Not now: tried again later, unless a newer name waits already.
            Err(Failure::TooMany(_) | Failure::Network) => {
                rename.done.push_back(Instant::now());
                if rename.wanted.is_none() {
                    rename.wanted = Some(name);
                }
            }
            Err(_) => {}
        }
    }

    fn answer_tap(&self, body: &Value) -> Result<Value, Failure> {
        let id = body["callback_query_id"].as_str().unwrap_or("");
        let target = {
            let state = self.state.lock().unwrap();
            Target {
                app: state.app.clone(),
                token: state.taps.get(id).map(|(token, _)| token.clone()),
                ..Default::default()
            }
        };
        if let Some(request) = dialect::request("answerCallbackQuery", body, &target) {
            self.rest.call(
                request.verb,
                &request.path,
                request.json.as_ref(),
                Scope::Other,
            )?;
        }
        Ok(json!(true))
    }

    /// The bot's application: kept, else asked of Discord.
    fn app(&self) -> Result<String, Failure> {
        if let Some(app) = self.state.lock().unwrap().app.clone() {
            return Ok(app);
        }
        let found = self
            .rest
            .call("GET", "/oauth2/applications/@me", None, Scope::Other)?;
        let app = found["id"]
            .as_str()
            .map(str::to_owned)
            .ok_or(Failure::Network)?;
        self.state.lock().unwrap().app = Some(app.clone());
        Ok(app)
    }

    /// The slash commands, set only when they changed: Discord allows few
    /// new ones a day.
    fn set_commands(&self, body: &Value) -> Result<Value, Failure> {
        let wanted = dialect::commands(&body["commands"]);
        if self.state.lock().unwrap().commands.as_ref() == Some(&wanted) {
            return Ok(json!(true));
        }
        let path = format!("/applications/{}/commands", self.app()?);
        let current = self.rest.call("GET", &path, None, Scope::Other)?;
        let said = |list: &Value| {
            let mut said: Vec<(String, String)> = list
                .as_array()
                .into_iter()
                .flatten()
                .map(|c| {
                    (
                        c["name"].as_str().unwrap_or("").to_owned(),
                        c["description"].as_str().unwrap_or("").to_owned(),
                    )
                })
                .collect();
            said.sort();
            said
        };
        if said(&current) != said(&wanted) {
            self.rest.call("PUT", &path, Some(&wanted), Scope::Other)?;
        }
        self.state.lock().unwrap().commands = Some(wanted);
        Ok(json!(true))
    }

    /// The bot, as Telegram's getMe tells it: a bot's token only. Told the
    /// linked chat, it says whether that has threads (a server's text
    /// channel does, a DM doesn't) and how many people its server has.
    fn me(&self, body: &Value) -> Result<Value, Failure> {
        let user = self.rest.call("GET", "/users/@me", None, Scope::Other)?;
        if user["bot"].as_bool() != Some(true) {
            return Err(Failure::Refused(dialect::NOT_BOT.into()));
        }
        let bot = snow(&user["id"]);
        let app = self.app().ok().or_else(|| bot.map(|b| b.to_string()));
        let chat = snow(&body["chat_id"]);
        {
            let mut state = self.state.lock().unwrap();
            state.bot = bot.or(state.bot);
            if state.app.is_none() {
                state.app = app.clone();
            }
            if chat.is_some() {
                state.chat = chat;
                state.user = snow(&body["user_id"]).or(state.user);
            }
        }
        let username = user["username"].as_str().unwrap_or("");
        let shown = user["global_name"]
            .as_str()
            .filter(|n| !n.trim().is_empty())
            .unwrap_or(username);
        let mut answer = json!({"id": bot, "is_bot": true, "username": username,
            "first_name": shown, "has_topics_enabled": false, "application_id": app});
        if let Some(known) = chat.and_then(|chat| self.known(chat)) {
            answer["has_topics_enabled"] = json!(has_threads(known.kind));
            // The people who see the channel: the server's members but the bot.
            if let Some(count) = known.guild.and_then(|guild| self.members_of(guild)) {
                answer["member_count"] = json!(count.saturating_sub(1));
            }
        }
        Ok(answer)
    }

    /// A server's members, the bot among them.
    fn members_of(&self, guild: i64) -> Option<u64> {
        if let Some(count) = self.state.lock().unwrap().members.get(&guild) {
            return Some(*count);
        }
        let found = self
            .rest
            .call(
                "GET",
                &format!("/guilds/{guild}?with_counts=true"),
                None,
                Scope::Other,
            )
            .ok()?;
        let count = found["approximate_member_count"].as_u64()?;
        self.state.lock().unwrap().members.insert(guild, count);
        Some(count)
    }

    /// A file's "path" is its address on Discord's CDN.
    fn file(&self, body: &Value) -> Result<Value, Failure> {
        let id = body["file_id"].as_str().ok_or_else(refused)?;
        let size = self
            .state
            .lock()
            .unwrap()
            .files
            .get(&id.to_owned())
            .copied();
        Ok(json!({"file_id": id, "file_path": id, "file_size": size}))
    }
}

impl Transport for Client {
    fn call(&self, method: &str, body: &Value, _: Duration) -> Result<Value, Failure> {
        let inner = &self.0;
        match method {
            "getUpdates" => inner.updates(body),
            "getMe" => inner.me(body),
            "getFile" => inner.file(body),
            "sendMessage" => inner.send_message(body),
            "editMessageText" | "editMessageReplyMarkup" | "deleteMessage" => {
                inner.edit(method, body)
            }
            "sendChatAction" => inner.typing(body),
            "setMessageReaction" => inner.react(body),
            "createForumTopic" => inner.make_thread(body),
            "editForumTopic" => inner.rename(body),
            "getThreadName" => inner.name_of(body),
            "answerCallbackQuery" => inner.answer_tap(body),
            "setMyCommands" => inner.set_commands(body),
            _ => Ok(json!(true)),
        }
    }

    /// sendPhoto, sendDocument and sendMediaGroup: one message with its files.
    fn upload(
        &self,
        method: &str,
        fields: &[(String, String)],
        files: &[Upload],
    ) -> Result<Value, Failure> {
        let inner = &self.0;
        let nonce = inner.nonce();
        let form = dialect::form(fields, files, Some(&nonce)).ok_or_else(refused)?;
        let thread = fields.iter().any(|(name, _)| name == "message_thread_id");
        let scope = if thread { Scope::Thread } else { Scope::Chat };
        let path = format!("/channels/{}/messages", form.channel);
        let call = || inner.rest.upload(&path, &form.payload, &form.files, scope);
        let sent = if thread {
            inner.unarchived(form.channel, call)
        } else {
            call()
        }?;
        let id = snow(&sent["id"]).ok_or(Failure::Network)?;
        inner.remember(id, form.channel);
        // A slash command's "thinking…" here gives way to what it asked for.
        if let Some((app, token)) = inner.take_deferred(form.channel) {
            inner.delete_answer(&app, &token);
        }
        Ok(if method == "sendMediaGroup" {
            json!([{"message_id": id}])
        } else {
            json!({"message_id": id})
        })
    }

    /// A file the person sent, from Discord's CDN only.
    fn download(&self, file_path: &str) -> Result<Vec<u8>, Failure> {
        let inner = &self.0;
        if !inner
            .files_from
            .iter()
            .any(|from| file_path.starts_with(from))
            || file_path.contains(['\\', '\r', '\n'])
        {
            return Err(Failure::Refused("bad file path".into()));
        }
        inner.rest.fetch(file_path)
    }
}

#[cfg(test)]
pub mod fake;

#[cfg(test)]
mod tests {
    use super::fake::{self, CHAT, FakeDiscord, PERSON};
    use super::*;
    use std::sync::atomic::Ordering::Relaxed;

    fn wait(what: &str, done: impl Fn() -> bool) {
        for _ in 0..500 {
            if done() {
                return;
            }
            thread::sleep(Duration::from_millis(10));
        }
        panic!("never happened: {what}");
    }

    fn connect(discord: &Arc<FakeDiscord>) -> Arc<dyn Transport> {
        fake::api(discord).connect(fake::TOKEN)
    }

    /// The transport told the link (the bridge's getMe once linked), its Gateway up.
    fn linked(discord: &Arc<FakeDiscord>) -> Arc<dyn Transport> {
        let transport = connect(discord);
        let me = transport
            .call(
                "getMe",
                &json!({"chat_id": CHAT, "user_id": PERSON}),
                rest::STEP,
            )
            .unwrap();
        assert_eq!(me["has_topics_enabled"], true);
        // The server has the person and the bot: one person sees the channel.
        assert_eq!(me["member_count"], 1);
        transport
            .call(
                "getUpdates",
                &json!({"offset": -1, "timeout": 0}),
                rest::STEP,
            )
            .unwrap();
        wait("identified", || discord.identifies.load(Relaxed) == 1);
        transport
    }

    fn poll(transport: &Arc<dyn Transport>) -> Vec<Value> {
        transport
            .call(
                "getUpdates",
                &json!({"offset": 0, "timeout": 2}),
                rest::STEP,
            )
            .unwrap()
            .as_array()
            .cloned()
            .unwrap_or_default()
    }

    #[test]
    fn getme_says_who_the_bot_is_and_refuses_a_persons_token() {
        let discord = FakeDiscord::new();
        let me = connect(&discord)
            .call("getMe", &json!({}), rest::STEP)
            .unwrap();
        assert_eq!(me["username"], "openbar");
        assert_eq!(me["first_name"], "Openbar");
        assert_eq!(me["is_bot"], true);
        assert_eq!(me["application_id"], fake::APP);
        assert_eq!(me["has_topics_enabled"], false, "no chat, no threads");
        assert!(me.get("member_count").is_none());
        // A DM has no threads.
        let dm = 1311111111111111400i64;
        discord
            .channels
            .lock()
            .unwrap()
            .insert(dm, json!({"id": dm.to_string(), "type": 1}));
        let me = connect(&discord)
            .call(
                "getMe",
                &json!({"chat_id": dm, "user_id": PERSON}),
                rest::STEP,
            )
            .unwrap();
        assert_eq!(me["has_topics_enabled"], false);
        // No Gateway yet: it opens with the first read.
        assert_eq!(discord.dials.load(Relaxed), 0);
    }

    #[test]
    fn updates_come_numbered_and_a_read_from_minus_one_lets_old_ones_go() {
        let discord = FakeDiscord::new();
        let transport = linked(&discord);
        discord.dispatch("MESSAGE_CREATE", discord.message(CHAT, "one"));
        discord.dispatch("MESSAGE_CREATE", discord.message(CHAT, "two"));
        wait("both", || poll(&transport).len() == 2);
        let updates = poll(&transport);
        let first = updates[0]["update_id"].as_i64().unwrap();
        assert!(
            first > 1_700_000_000_000,
            "numbered from the clock: {first}"
        );
        assert_eq!(updates[1]["update_id"].as_i64().unwrap(), first + 1);
        assert_eq!(updates[1]["message"]["text"], "two");
        // Read again from the next number: nothing is given twice.
        let next = transport
            .call(
                "getUpdates",
                &json!({"offset": first + 2, "timeout": 0}),
                rest::STEP,
            )
            .unwrap();
        assert_eq!(next, json!([]));
        // What waits is let go by a read from -1.
        discord.dispatch("MESSAGE_CREATE", discord.message(CHAT, "three"));
        thread::sleep(Duration::from_millis(100));
        transport
            .call(
                "getUpdates",
                &json!({"offset": -1, "timeout": 0}),
                rest::STEP,
            )
            .unwrap();
        let after = transport
            .call(
                "getUpdates",
                &json!({"offset": first + 2, "timeout": 0}),
                rest::STEP,
            )
            .unwrap();
        assert_eq!(after, json!([]));
    }

    #[test]
    fn slash_commands_are_written_only_when_discord_has_others() {
        let discord = FakeDiscord::new();
        let path = format!("/applications/{}/commands", fake::APP);
        let set = |transport: &Arc<dyn Transport>, commands: Value| {
            transport
                .call("setMyCommands", &json!({"commands": commands}), rest::STEP)
                .unwrap();
        };
        let two = json!([
            {"command": "new", "description": "Start a session"},
            {"command": "stop", "description": "Stop the turn"},
        ]);
        let transport = connect(&discord);
        set(&transport, two.clone());
        assert_eq!(discord.requests("PUT", &path).len(), 1);
        // The same again in this run: Discord isn't asked at all.
        set(&transport, two.clone());
        assert_eq!(discord.requests("GET", &path).len(), 1);
        assert_eq!(discord.requests("PUT", &path).len(), 1);
        // After a restart Discord already has them, in any order: read, not written.
        let again = connect(&discord);
        set(
            &again,
            json!([
                {"command": "stop", "description": "Stop the turn"},
                {"command": "new", "description": "Start a session"},
            ]),
        );
        assert_eq!(discord.requests("GET", &path).len(), 2);
        assert_eq!(
            discord.requests("PUT", &path).len(),
            1,
            "Discord allows few new commands a day"
        );
        // A description that changed is written.
        set(
            &again,
            json!([
                {"command": "new", "description": "Start a session"},
                {"command": "stop", "description": "Stop what it does"},
            ]),
        );
        let written = discord.requests("PUT", &path);
        assert_eq!(written.len(), 2);
        assert_eq!(written[1].json[1]["description"], "Stop what it does");
    }

    #[test]
    fn typing_is_said_once_in_eight_seconds_and_renames_wait_for_discords_limit() {
        let discord = FakeDiscord::new();
        let transport = connect(&discord);
        let typing = json!({"chat_id": CHAT, "message_thread_id": 77, "action": "typing"});
        for _ in 0..3 {
            transport
                .call("sendChatAction", &typing, rest::STEP)
                .unwrap();
        }
        assert_eq!(discord.requests("POST", "/channels/77/typing").len(), 1);
        // Two renames in ten minutes; the third name waits, the latest only.
        for name in ["a", "b", "c", "d"] {
            transport
                .call(
                    "editForumTopic",
                    &json!({"chat_id": CHAT, "message_thread_id": 77, "name": name}),
                    rest::STEP,
                )
                .unwrap();
        }
        let renames = discord.requests("PATCH", "/channels/77");
        let names: Vec<&str> = renames
            .iter()
            .map(|r| r.json["name"].as_str().unwrap())
            .collect();
        assert_eq!(names, ["a", "b"]);
    }

    #[test]
    fn a_threads_name_is_read_from_discord() {
        let discord = FakeDiscord::new();
        let transport = connect(&discord);
        discord.channels.lock().unwrap().insert(
            77,
            json!({"id": "77", "type": dialect::PRIVATE_THREAD, "name": "Renamed there"}),
        );
        let ask = |thread: i64| {
            transport.call(
                "getThreadName",
                &json!({"message_thread_id": thread}),
                rest::STEP,
            )
        };
        assert_eq!(ask(77).unwrap(), json!({"name": "Renamed there"}));
        assert!(ask(78).is_err(), "a thread that's gone has no name");
    }

    #[test]
    fn a_rename_past_the_limit_waits_with_the_latest_name() {
        let discord = FakeDiscord::new();
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        let transport = Client(inner.clone());
        for name in ["a", "b", "c", "d"] {
            transport
                .call(
                    "editForumTopic",
                    &json!({"chat_id": CHAT, "message_thread_id": 77, "name": name}),
                    rest::STEP,
                )
                .unwrap();
        }
        assert_eq!(
            inner.state.lock().unwrap().renames[&77].wanted.as_deref(),
            Some("d")
        );
        // Room again (as ten minutes later): the waiting name goes.
        inner
            .state
            .lock()
            .unwrap()
            .renames
            .get_mut(&77)
            .unwrap()
            .done
            .clear();
        inner.chores();
        let renames = discord.requests("PATCH", "/channels/77");
        assert_eq!(renames.last().unwrap().json["name"], "d");
        assert_eq!(renames.len(), 3);
    }

    #[test]
    fn a_private_thread_falls_back_to_a_public_one_and_the_person_is_added() {
        let discord = FakeDiscord::new();
        let transport = linked(&discord);
        *discord.no_private.lock().unwrap() = true;
        let made = transport
            .call(
                "createForumTopic",
                &json!({"chat_id": CHAT, "name": "web", "icon_color": 1}),
                rest::STEP,
            )
            .unwrap();
        let thread = made["message_thread_id"].as_i64().unwrap();
        let tries = discord.requests("POST", &format!("/channels/{CHAT}/threads"));
        let kinds: Vec<&Value> = tries.iter().map(|r| &r.json["type"]).collect();
        assert_eq!(kinds, [&json!(12), &json!(11)]);
        assert_eq!(
            discord
                .requests(
                    "PUT",
                    &format!("/channels/{thread}/thread-members/{PERSON}")
                )
                .len(),
            1
        );
        // Not told who the person is: a public thread, so they can see it.
        let unknown = connect(&discord);
        unknown
            .call(
                "createForumTopic",
                &json!({"chat_id": CHAT, "name": "api"}),
                rest::STEP,
            )
            .unwrap();
        let last = discord.requests("POST", &format!("/channels/{CHAT}/threads"));
        assert_eq!(last.last().unwrap().json["type"], 11);
        // A message there is the chat's thread, as Telegram's topics are.
        discord.dispatch("MESSAGE_CREATE", discord.message(thread, "hi"));
        wait("it", || !poll(&transport).is_empty());
        let message = &poll(&transport)[0]["message"];
        assert_eq!(message["chat"]["id"], CHAT);
        assert_eq!(message["message_thread_id"], thread);
        assert_eq!(message["is_topic_message"], true);
    }

    #[test]
    fn an_archived_thread_is_opened_again_for_an_edit() {
        let discord = FakeDiscord::new();
        let transport = linked(&discord);
        let made = transport
            .call(
                "createForumTopic",
                &json!({"chat_id": CHAT, "name": "web"}),
                rest::STEP,
            )
            .unwrap();
        let thread = made["message_thread_id"].as_i64().unwrap();
        let sent = transport
            .call(
                "sendMessage",
                &json!({"chat_id": CHAT, "message_thread_id": thread, "text": "x", "parse_mode": "HTML"}),
                rest::STEP,
            )
            .unwrap();
        let id = sent["message_id"].as_i64().unwrap();
        discord.archived.lock().unwrap().insert(thread);
        transport
            .call(
                "editMessageText",
                &json!({"chat_id": CHAT, "message_id": id, "text": "y", "parse_mode": "HTML"}),
                rest::STEP,
            )
            .unwrap();
        let opened: Vec<_> = discord
            .requests("PATCH", &format!("/channels/{thread}"))
            .into_iter()
            .filter(|r| r.path == format!("/channels/{thread}"))
            .collect();
        assert_eq!(opened.last().unwrap().json, json!({"archived": false}));
        assert_eq!(
            discord
                .requests("PATCH", &format!("/channels/{thread}/messages/{id}"))
                .len(),
            2,
            "tried once more"
        );
    }

    #[test]
    fn another_channels_taps_and_commands_are_left_to_its_computer() {
        // Two computers with one bot, a channel each: Discord takes one
        // answer, so each answers only its own chat's.
        let discord = FakeDiscord::new();
        let transport = linked(&discord);
        discord.dispatch(
            "CHANNEL_CREATE",
            json!({"id": "42", "type": 0, "guild_id": fake::GUILD.to_string()}),
        );
        let tap = discord.tap(42, discord.id(), "k3x9ab:1");
        let command = discord.command(42, "help");
        let mut dm = discord.tap(77, discord.id(), "k3x9ab:2");
        dm.as_object_mut().unwrap().remove("guild_id");
        // A thread of the chat not seen yet: the tap tells whose it is.
        let mut threaded = discord.tap(55, discord.id(), "k3x9ab:3");
        threaded["channel"] = json!({"id": "55", "type": 11, "parent_id": CHAT.to_string(),
                                     "guild_id": fake::GUILD.to_string()});
        let own = discord.command(CHAT, "sessions");
        for event in [&tap, &command, &dm, &threaded, &own] {
            discord.dispatch("INTERACTION_CREATE", event.clone());
        }
        let answered = |event: &Value| {
            let path = format!("/interactions/{}/", event["id"].as_str().unwrap());
            !discord.requests("POST", &path).is_empty()
        };
        wait("the chat's own answered", || {
            answered(&own) && answered(&threaded)
        });
        let read = poll(&transport);
        assert_eq!(read.len(), 2, "{read:?}");
        for event in [&tap, &command, &dm] {
            assert!(!answered(event), "{event}");
        }
    }

    #[test]
    fn a_command_nobody_answers_loses_its_thinking() {
        let discord = FakeDiscord::new();
        let transport = linked(&discord);
        discord.dispatch("INTERACTION_CREATE", discord.command(CHAT, "help"));
        wait("read", || !poll(&transport).is_empty());
        wait("thinking… taken back", || {
            discord
                .requests("DELETE", &format!("/webhooks/{}/", fake::APP))
                .iter()
                .any(|r| r.path.ends_with("/messages/@original"))
        });
        // Too late now: the bridge's answer goes as a message of its own.
        transport
            .call(
                "sendMessage",
                &json!({"chat_id": CHAT, "text": "Help", "parse_mode": "HTML"}),
                rest::STEP,
            )
            .unwrap();
        assert_eq!(discord.posted(CHAT).last().unwrap().content(), "Help");
    }

    #[test]
    fn what_came_while_the_gateway_was_away_is_fetched_once_it_identifies_again() {
        let discord = FakeDiscord::new();
        let transport = linked(&discord);
        let seen = discord.message(CHAT, "seen");
        discord.dispatch("MESSAGE_CREATE", seen.clone());
        wait("seen", || poll(&transport).len() == 1);
        // The session is lost: the next connection identifies afresh, and
        // the person's message from meanwhile is fetched, the seen one not again.
        let missed = discord.message(CHAT, "missed");
        discord
            .history
            .lock()
            .unwrap()
            .extend([seen.clone(), missed.clone()]);
        discord.invalidate_session();
        wait("identified again", || discord.identifies.load(Relaxed) == 2);
        wait("the missed one", || {
            poll(&transport)
                .iter()
                .any(|u| u["message"]["text"] == "missed")
        });
        let texts: Vec<Value> = poll(&transport)
            .iter()
            .map(|u| u["message"]["text"].clone())
            .collect();
        assert_eq!(texts.iter().filter(|t| **t == "seen").count(), 1);
    }

    #[test]
    fn files_come_only_from_discords_cdn() {
        let discord = FakeDiscord::new();
        let transport = connect(&discord);
        assert_eq!(
            transport.download("https://cdn.discordapp.com/attachments/1/2/a.png"),
            Ok(fake::PICTURE.to_vec())
        );
        for url in [
            "https://example.com/a.png",
            "http://cdn.discordapp.com/a.png",
            "file:///etc/passwd",
            "https://cdn.discordapp.com.evil.test/a.png",
        ] {
            assert!(transport.download(url).is_err(), "{url}");
        }
        // The stand-in's own address too, for a development build's tests.
        assert!(
            transport
                .download("https://discord.test/attachments/1/x.png")
                .is_ok()
        );
    }

    #[test]
    fn an_empty_message_from_the_person_checks_the_intents_with_a_fresh_session() {
        let discord = FakeDiscord::new();
        let transport = linked(&discord);
        discord.dispatch("MESSAGE_CREATE", discord.message(CHAT, ""));
        wait("identified again", || discord.identifies.load(Relaxed) == 2);
        // Once in a while only.
        discord.dispatch("MESSAGE_CREATE", discord.message(CHAT, ""));
        thread::sleep(Duration::from_millis(300));
        assert_eq!(discord.identifies.load(Relaxed), 2);
        drop(transport);
    }

    #[test]
    fn the_gateway_closes_once_nothing_reads_and_goes_with_its_transport() {
        let discord = FakeDiscord::new();
        let transport = fake::api(&discord)
            .idle_after(Duration::from_millis(200))
            .connect(fake::TOKEN);
        transport
            .call(
                "getUpdates",
                &json!({"offset": -1, "timeout": 0}),
                rest::STEP,
            )
            .unwrap();
        wait("identified", || discord.identifies.load(Relaxed) == 1);
        wait("closed when idle", || discord.closed.load(Relaxed) == 1);
        // Read again: it opens again.
        transport
            .call(
                "getUpdates",
                &json!({"offset": -1, "timeout": 0}),
                rest::STEP,
            )
            .unwrap();
        wait("identified again", || discord.identifies.load(Relaxed) == 2);
        // Let go by the bridge (Unlink, another token): it closes with it.
        let discord = FakeDiscord::new();
        let transport = connect(&discord);
        transport
            .call(
                "getUpdates",
                &json!({"offset": -1, "timeout": 0}),
                rest::STEP,
            )
            .unwrap();
        wait("identified", || discord.identifies.load(Relaxed) == 1);
        drop(transport);
        wait("closed with it", || discord.closed.load(Relaxed) == 1);
    }

    #[test]
    fn a_thread_messages_channel_is_kept_whatever_the_rest_of_the_server_says() {
        let discord = FakeDiscord::new();
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        let transport = Client(inner.clone());
        transport
            .call(
                "getMe",
                &json!({"chat_id": CHAT, "user_id": PERSON}),
                rest::STEP,
            )
            .unwrap();
        let thread = 1311111111111111300i64;
        inner.dispatch(
            "THREAD_CREATE",
            &json!({"id": thread.to_string(), "type": 12, "parent_id": CHAT.to_string()}),
        );
        let card = discord.message(thread, "card");
        let id: i64 = card["id"].as_str().unwrap().parse().unwrap();
        inner.dispatch("MESSAGE_CREATE", &card);
        // Another channel of the server talks a lot.
        for _ in 0..5001 {
            inner.dispatch("MESSAGE_CREATE", &discord.message(42, "chatter"));
        }
        transport
            .call(
                "editMessageText",
                &json!({"chat_id": CHAT, "message_id": id, "text": "x", "parse_mode": "HTML"}),
                rest::STEP,
            )
            .unwrap();
        assert_eq!(
            discord.requests("PATCH", "/channels/").last().unwrap().path,
            format!("/channels/{thread}/messages/{id}")
        );
        // A tapped message from before is where the tap says it is.
        let old = discord.id();
        inner.dispatch("INTERACTION_CREATE", &discord.tap(thread, old, "k3x9ab:1"));
        transport
            .call(
                "editMessageReplyMarkup",
                &json!({"chat_id": CHAT, "message_id": old, "reply_markup": {"inline_keyboard": []}}),
                rest::STEP,
            )
            .unwrap();
        assert_eq!(
            discord.requests("PATCH", "/channels/").last().unwrap().path,
            format!("/channels/{thread}/messages/{old}")
        );
    }

    #[test]
    fn a_message_seen_twice_is_handed_on_once() {
        let discord = FakeDiscord::new();
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        inner.state.lock().unwrap().chat = Some(CHAT);
        let message = discord.message(CHAT, "once");
        inner.dispatch("MESSAGE_CREATE", &message);
        // Fetched after a fresh session, and then its event comes too.
        inner.dispatch("MESSAGE_CREATE", &message);
        assert_eq!(inner.state.lock().unwrap().raw.len(), 1);
    }

    #[test]
    fn a_commands_answer_waits_for_discord_to_hear_of_its_thinking() {
        let discord = FakeDiscord::new();
        // Slow, but well inside HEARD_WAIT (300 ms in tests): as long as it
        // was, a busy machine missed the wait and the test failed by chance.
        *discord.slow_callbacks.lock().unwrap() = Duration::from_millis(120);
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        let transport = Client(inner.clone());
        transport.call("getMe", &json!({}), rest::STEP).unwrap();
        inner.dispatch("INTERACTION_CREATE", &discord.command(CHAT, "sessions"));
        transport
            .call(
                "sendMessage",
                &json!({"chat_id": CHAT, "text": "No sessions.", "parse_mode": "HTML"}),
                rest::STEP,
            )
            .unwrap();
        let order: Vec<String> = discord
            .requests
            .lock()
            .unwrap()
            .iter()
            .map(|r| format!("{} {}", r.verb, r.path))
            .filter(|r| r.contains("/interactions/") || r.contains("/webhooks/"))
            .collect();
        assert_eq!(order.len(), 2, "{order:?}");
        assert!(order[0].starts_with("POST /interactions/"), "{order:?}");
        assert!(order[1].ends_with("/messages/@original"), "{order:?}");
        assert!(
            discord.posted(CHAT).is_empty(),
            "in its place, not beside it"
        );
    }

    #[test]
    fn a_late_command_answer_leaves_its_thinking_to_be_taken_back() {
        let discord = FakeDiscord::new();
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        inner.state.lock().unwrap().app = Some(fake::APP.into());
        inner.state.lock().unwrap().deferred.insert(
            CHAT,
            Deferred {
                token: "late".into(),
                until: Instant::now() - Duration::from_secs(1),
                heard: Arc::new(Mutex::new(Some(true))),
            },
        );
        assert_eq!(inner.take_deferred(CHAT), None);
        inner.chores();
        assert_eq!(
            discord
                .requests(
                    "DELETE",
                    &format!("/webhooks/{}/late/messages/@original", fake::APP)
                )
                .len(),
            1
        );
    }

    #[test]
    fn a_strangers_command_thinks_only_for_them_and_an_earlier_one_gives_way() {
        let discord = FakeDiscord::new();
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        {
            let mut state = inner.state.lock().unwrap();
            state.app = Some(fake::APP.into());
            state.user = Some(PERSON);
        }
        let mut stranger = discord.command(CHAT, "new");
        stranger["member"]["user"]["id"] = json!("1311111111111111999");
        let token = stranger["token"].as_str().unwrap().to_owned();
        inner.dispatch("INTERACTION_CREATE", &stranger);
        wait("only they saw it, and it went", || {
            !discord
                .requests(
                    "DELETE",
                    &format!("/webhooks/{}/{token}/messages/@original", fake::APP),
                )
                .is_empty()
        });
        let callback = discord.requests("POST", "/interactions/");
        assert_eq!(callback[0].json, json!({"type": 5, "data": {"flags": 64}}));
        assert!(inner.state.lock().unwrap().deferred.is_empty());
        // The person's two commands in one channel: the first gives way.
        let first = discord.command(CHAT, "sessions");
        let first_token = first["token"].as_str().unwrap().to_owned();
        inner.dispatch("INTERACTION_CREATE", &first);
        inner.dispatch("INTERACTION_CREATE", &discord.command(CHAT, "help"));
        wait("the first's thinking taken back", || {
            !discord
                .requests(
                    "DELETE",
                    &format!("/webhooks/{}/{first_token}/messages/@original", fake::APP),
                )
                .is_empty()
        });
        assert_eq!(inner.state.lock().unwrap().deferred.len(), 1);
    }

    #[test]
    fn an_earlier_commands_thinking_is_taken_back_after_discord_has_it() {
        let discord = FakeDiscord::new();
        *discord.slow_callbacks.lock().unwrap() = Duration::from_millis(300);
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        inner.state.lock().unwrap().app = Some(fake::APP.into());
        let first = discord.command(CHAT, "sessions");
        let first_token = first["token"].as_str().unwrap().to_owned();
        inner.dispatch("INTERACTION_CREATE", &first);
        inner.dispatch("INTERACTION_CREATE", &discord.command(CHAT, "help"));
        wait("taken back", || {
            !discord
                .requests("DELETE", &format!("/webhooks/{}/{first_token}/", fake::APP))
                .is_empty()
        });
        let order: Vec<String> = discord
            .requests
            .lock()
            .unwrap()
            .iter()
            .map(|r| format!("{} {}", r.verb, r.path))
            .collect();
        let callback = order
            .iter()
            .position(|r| r.starts_with("POST /interactions/") && r.contains(&first_token))
            .unwrap();
        let delete = order
            .iter()
            .position(|r| r.starts_with("DELETE") && r.contains(&first_token))
            .unwrap();
        assert!(callback < delete, "{order:?}");
    }

    #[test]
    fn a_thinking_not_heard_in_time_gives_way_to_a_newer_command() {
        let discord = FakeDiscord::new();
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        inner.state.lock().unwrap().app = Some(fake::APP.into());
        let slow = Arc::new(Mutex::new(None));
        inner.state.lock().unwrap().deferred.insert(
            CHAT,
            Deferred {
                token: "slow".into(),
                until: Instant::now() + Duration::from_secs(10),
                heard: slow.clone(),
            },
        );
        let waiting = {
            let inner = inner.clone();
            thread::spawn(move || inner.take_deferred(CHAT))
        };
        thread::sleep(Duration::from_millis(50));
        // A newer command meanwhile.
        inner.state.lock().unwrap().deferred.insert(
            CHAT,
            Deferred {
                token: "newer".into(),
                until: Instant::now() + Duration::from_secs(10),
                heard: Arc::new(Mutex::new(Some(true))),
            },
        );
        assert_eq!(waiting.join().unwrap(), None);
        assert_eq!(inner.state.lock().unwrap().deferred[&CHAT].token, "newer");
        // Discord had the slow one after all: it is taken back.
        *slow.lock().unwrap() = Some(true);
        wait("the slow one taken back", || {
            !discord
                .requests("DELETE", &format!("/webhooks/{}/slow/", fake::APP))
                .is_empty()
        });
        assert!(
            discord
                .requests("DELETE", &format!("/webhooks/{}/newer/", fake::APP))
                .is_empty()
        );
    }

    #[test]
    fn a_thread_learnt_from_its_message_gets_the_thumbs_up_there() {
        let discord = FakeDiscord::new();
        let transport = linked(&discord);
        // A thread the person made while the Gateway was away: unknown here.
        let thread = discord.id();
        discord.channels.lock().unwrap().insert(
            thread,
            json!({"id": thread.to_string(), "type": 11, "parent_id": CHAT.to_string()}),
        );
        let message = discord.message(thread, "in my own thread");
        let id: i64 = message["id"].as_str().unwrap().parse().unwrap();
        discord.dispatch("MESSAGE_CREATE", message);
        wait("read", || !poll(&transport).is_empty());
        assert_eq!(poll(&transport)[0]["message"]["message_thread_id"], thread);
        transport
            .call(
                "setMessageReaction",
                &json!({"chat_id": CHAT, "message_id": id, "reaction": [{"type": "emoji", "emoji": "👍"}]}),
                rest::STEP,
            )
            .unwrap();
        assert!(
            discord
                .requests(
                    "PUT",
                    &format!("/channels/{thread}/messages/{id}/reactions")
                )
                .len()
                == 1
        );
    }

    /// What the bridge reads of one dispatched message.
    fn read(inner: &Inner, d: &Value) -> Value {
        inner.convert("MESSAGE_CREATE", d)[0]["message"].clone()
    }

    #[test]
    fn while_linking_a_server_message_not_to_the_bot_says_so() {
        let discord = FakeDiscord::new();
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        {
            let mut state = inner.state.lock().unwrap();
            state.bot = Some(fake::BOT);
            // Channels Discord told of, so nothing is asked of it here.
            for channel in [CHAT, 42] {
                state.keep_channel(
                    channel,
                    Known {
                        kind: 0,
                        parent: None,
                        guild: Some(fake::GUILD),
                    },
                );
            }
        }
        // Anyone's words in a server channel reach the bridge (a bare code
        // links), marked as not to the bot.
        let bare = read(&inner, &discord.message(42, "ABCD2345"));
        assert_eq!(bare["text"], "ABCD2345");
        assert_eq!(bare["addressed"], false);
        // To the bot, in a channel, or in its DM: a try at the code.
        let to_bot = read(
            &inner,
            &discord.message(CHAT, &format!("<@{}> ABCD2345", fake::BOT)),
        );
        assert_eq!(to_bot["text"], "ABCD2345");
        assert!(to_bot.get("addressed").is_none());
        let mut dm = discord.message(77, "ABCD2345");
        dm.as_object_mut().unwrap().remove("guild_id");
        inner.state.lock().unwrap().keep_channel(
            77,
            Known {
                kind: 1,
                parent: None,
                guild: None,
            },
        );
        assert!(read(&inner, &dm).get("addressed").is_none());
        // Linked: nothing is marked.
        inner.state.lock().unwrap().chat = Some(CHAT);
        assert!(
            read(&inner, &discord.message(42, "HAHAHAHA"))
                .get("addressed")
                .is_none()
        );
    }

    #[test]
    fn mentioning_the_bots_role_while_linking_is_mentioning_the_bot() {
        let discord = FakeDiscord::new();
        let inner = Inner::new(&fake::api(&discord), fake::TOKEN);
        inner.state.lock().unwrap().bot = Some(fake::BOT);
        inner.dispatch(
            "GUILD_CREATE",
            &json!({"id": fake::GUILD.to_string(), "member_count": 2,
                    "channels": [{"id": CHAT.to_string(), "type": 0}],
                    "roles": [{"id": "77", "tags": {"bot_id": fake::BOT.to_string()}},
                              {"id": "78", "tags": {}}]}),
        );
        let mut other_role = discord.message(CHAT, "<@&78> ABCD2345");
        other_role["mention_roles"] = json!(["78"]);
        assert_eq!(read(&inner, &other_role)["addressed"], false);
        let mut bot_role = discord.message(CHAT, "<@&77> ABCD2345");
        bot_role["mention_roles"] = json!(["77"]);
        let read_bot_role = read(&inner, &bot_role);
        assert!(read_bot_role.get("addressed").is_none());
        assert_eq!(
            read_bot_role["text"], "ABCD2345",
            "the role's mention left out"
        );
    }
}
