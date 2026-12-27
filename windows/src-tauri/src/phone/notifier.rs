// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Notifications away from the computer through Discord (#214), next to
//! Telegram's own bridge, as the Mac's `AwayNotifier.swift` does them.
//! While the person is away, each request and end of turn the channel is
//! set to hear of goes out there, and a request's message is edited to say
//! how it ended.
//!
//! One thread looks at the sessions when they change and every few
//! seconds, and one per channel sends, in order. The network and the
//! system are behind `Web` and `Host`, so the logic is tested without either.

use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::Duration;

use serde::Serialize;
use serde_json::Value;

use super::bridge::{display_name, key, revision};
use super::channels::{self, ChannelSettings, Kind, Notice, Secret};
use super::messages::{self, Delivery, Event, Moment, Outcome, Settings};
use crate::sessions::models::{Permission, Session};

/// The network the channels go through.
pub trait Web: Send + Sync {
    /// Sends JSON with `method`: the status and the JSON that came back, or
    /// none when no answer came.
    fn send(&self, method: &str, url: &str, body: &Value) -> Option<(u16, Value)>;
}

/// What the notifier needs from the app and the system.
pub trait Host: Send + Sync {
    fn locked(&self) -> bool;
    fn idle(&self) -> f64;
    /// Minutes since midnight, local time.
    fn minute(&self) -> u32;
    /// Today, 0 for Sunday, as quiet hours count days.
    fn weekday(&self) -> u32;
    /// Do Not Disturb, or none where the system doesn't tell.
    fn focus_on(&self) -> Option<bool>;
    fn now(&self) -> f64;
    /// Keeps a channel's secret, or deletes it with none: the problem to
    /// show when it couldn't.
    fn keep_secret(&self, kind: Kind, text: Option<&str>) -> Result<(), String>;
    /// Settings shows what changed.
    fn changed(&self, status: &AwayStatus);
}

/// One channel as Settings shows it, whether added or not.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AwayChannelStatus {
    pub kind: String,
    /// Its secret is in the store (or a test build's stand-in).
    pub has_secret: bool,
    /// What went wrong last, a code (channels.rs) Settings puts into words.
    pub problem: Option<String>,
    /// A save or a test under way.
    pub busy: bool,
    /// Its bot took over (Discord's, on and linked): the webhook stays quiet.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub held: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AwayStatus {
    pub channels: Vec<AwayChannelStatus>,
}

impl AwayStatus {
    /// Every channel, none added: where nothing runs.
    pub fn none() -> AwayStatus {
        AwayStatus {
            channels: Kind::ALL
                .into_iter()
                .map(|kind| AwayChannelStatus {
                    kind: kind.name().into(),
                    has_secret: false,
                    problem: None,
                    busy: false,
                    held: false,
                })
                .collect(),
        }
    }
}

/// A request told of, so its message can say how it ended.
struct Open {
    session: String,
    request: String,
    revision: Option<String>,
    notice: Notice,
    settled: bool,
}

enum Job {
    /// A notice to the channel; a test's result shows in Settings, and a
    /// request's message is kept for its edit.
    Post {
        notice: Notice,
        key: Option<String>,
        test: bool,
    },
    /// Discord's message edited to say how its request ended. It is found
    /// when the edit runs, after its post in the same queue.
    Edit { key: String, body: Value },
}

struct Queued {
    kind: Kind,
    /// The channel's secret when queued; a newer one, or none, drops it.
    generation: u64,
    job: Job,
}

struct State {
    running: bool,
    channels: Vec<ChannelSettings>,
    settings: Settings,
    secrets: HashMap<Kind, Secret>,
    /// Removed since the start: what the store held then no longer counts.
    touched: HashSet<Kind>,
    problems: HashMap<Kind, String>,
    busy: HashSet<Kind>,
    generations: HashMap<Kind, u64>,
    open: HashMap<String, Open>,
    /// The message Discord made for each request, by request, until its edit.
    discord: HashMap<String, String>,
    ends: HashSet<String>,
    ends_ready: bool,
    sessions: Arc<Vec<Session>>,
    /// The sessions came since they were last let go, so they say how things stand.
    snapshot: bool,
    resync_at: Option<f64>,
    /// Requests whose post failed, by request: the tries so far and when the next may go.
    retries: HashMap<String, (u32, f64)>,
    /// Kinds whose bot took over (#497): nothing goes to their webhook.
    held: HashSet<Kind>,
    /// Requests that waited while a channel was held: once it is let go,
    /// they are its bot's, not news for the webhook.
    skipped: HashSet<String>,
    shown: Option<AwayStatus>,
}

impl State {
    /// The channels that can go out now: on, with all they need.
    fn targets(&self) -> Vec<ChannelSettings> {
        self.channels
            .iter()
            .filter(|c| {
                c.enabled
                    && !self.held.contains(&c.kind)
                    && self
                        .secrets
                        .get(&c.kind)
                        .is_some_and(|s| s.complete(c.kind))
            })
            .cloned()
            .collect()
    }

    fn generation(&self, kind: Kind) -> u64 {
        self.generations.get(&kind).copied().unwrap_or(0)
    }
}

pub struct Notifier {
    host: Arc<dyn Host>,
    web: Arc<dyn Web>,
    state: Mutex<State>,
    outbox: Mutex<VecDeque<Queued>>,
    outbox_wake: Condvar,
    look: Mutex<bool>,
    look_wake: Condvar,
    copies: AtomicBool,
}

/// A moment first, for what the island answers by itself.
const SETTLING: f64 = 1.5;
/// A request whose post failed is posted again this long after, times the try.
const RETRY_AFTER: f64 = 20.0;
/// How many times a failed post is tried again before it is left to the computer.
const RETRIES: u32 = 3;

impl Notifier {
    pub fn new(
        host: Arc<dyn Host>,
        web: Arc<dyn Web>,
        settings: Settings,
        channels: Vec<ChannelSettings>,
    ) -> Arc<Self> {
        Arc::new(Notifier {
            host,
            web,
            state: Mutex::new(State {
                running: false,
                channels,
                settings,
                secrets: HashMap::new(),
                touched: HashSet::new(),
                problems: HashMap::new(),
                busy: HashSet::new(),
                generations: HashMap::new(),
                open: HashMap::new(),
                discord: HashMap::new(),
                ends: HashSet::new(),
                ends_ready: false,
                sessions: Arc::new(Vec::new()),
                snapshot: false,
                resync_at: None,
                retries: HashMap::new(),
                held: HashSet::new(),
                skipped: HashSet::new(),
                shown: None,
            }),
            outbox: Mutex::new(VecDeque::new()),
            outbox_wake: Condvar::new(),
            look: Mutex::new(false),
            look_wake: Condvar::new(),
            copies: AtomicBool::new(false),
        })
    }

    /// Starts the threads; they run for the app's life.
    pub fn start(self: &Arc<Self>) {
        {
            let mut state = self.state.lock().unwrap();
            state.running = true;
            self.refresh(&mut state);
        }
        let me = self.clone();
        thread::Builder::new()
            .name("away-look".into())
            .spawn(move || me.look_loop())
            .ok();
        for kind in Kind::ALL {
            let me = self.clone();
            thread::Builder::new()
                .name(format!("away-{}", kind.name()))
                .spawn(move || me.send_jobs(kind))
                .ok();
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

    /// Prefs changed: the channels, and when anything goes out at all.
    pub fn set_prefs(&self, channels: Vec<ChannelSettings>, settings: Settings) {
        let mut state = self.state.lock().unwrap();
        if state.channels == channels && state.settings == settings {
            return;
        }
        let was_on: HashSet<Kind> = state
            .channels
            .iter()
            .filter(|c| c.enabled)
            .map(|c| c.kind)
            .collect();
        // A channel switched on starts from now: nothing seen before goes out later.
        if channels
            .iter()
            .any(|c| c.enabled && !was_on.contains(&c.kind))
        {
            state.ends_ready = false;
        }
        // Switched off, gone, or Don't send code turned on: what still waits
        // to go there doesn't.
        for old in state.channels.clone() {
            let now = channels.iter().find(|c| c.kind == old.kind);
            if old.enabled && now.is_none_or(|c| !c.enabled || (c.hide_code && !old.hide_code)) {
                *state.generations.entry(old.kind).or_default() += 1;
            }
        }
        state.channels = channels;
        state.settings = settings;
        self.refresh(&mut state);
        drop(state);
        self.wake_look();
    }

    /// The secrets the store held at the start; any removed since stays removed.
    pub fn secrets_loaded(&self, found: HashMap<Kind, Secret>) {
        let mut state = self.state.lock().unwrap();
        for (kind, secret) in found {
            if !state.touched.contains(&kind) {
                state.secrets.insert(kind, secret);
            }
        }
        self.refresh(&mut state);
        drop(state);
        self.wake_look();
    }

    pub fn status(&self) -> AwayStatus {
        let state = self.state.lock().unwrap();
        status_of(&state)
    }

    /// The kind's own bot reaches the person (Discord's, on, linked and
    /// able to send, #497): its webhook keeps quiet meanwhile, so nothing
    /// comes twice; what waited to go there doesn't.
    pub fn hold(&self, kind: Kind, held: bool) {
        let mut state = self.state.lock().unwrap();
        let changed = if held {
            state.held.insert(kind)
        } else {
            state.held.remove(&kind)
        };
        if !changed {
            return;
        }
        *state.generations.entry(kind).or_default() += 1;
        // Back from being held, it starts from now, as when switched on:
        // neither the ends nor the requests that came meanwhile go out.
        if !held {
            state.ends_ready = false;
            state.skipped = state
                .sessions
                .iter()
                .flat_map(|s| {
                    s.permission
                        .iter()
                        .chain(&s.later_asks)
                        .map(move |ask| key(&s.id, &ask.request_id))
                })
                .collect();
        }
        self.refresh(&mut state);
        drop(state);
        self.wake_look();
    }

    /// The messages Discord made that wait for their edit, for http.rs's
    /// test against a real server.
    #[cfg(all(test, target_os = "linux"))]
    pub(super) fn pending_edits(&self) -> Vec<String> {
        self.state
            .lock()
            .unwrap()
            .discord
            .values()
            .cloned()
            .collect()
    }

    /// Takes a channel out: it stops at once and its secret is deleted.
    pub fn remove(&self, kind: Kind) -> AwayStatus {
        let status = {
            let mut state = self.state.lock().unwrap();
            state.touched.insert(kind);
            state.secrets.remove(&kind);
            state.problems.remove(&kind);
            state.busy.remove(&kind);
            *state.generations.entry(kind).or_default() += 1;
            state.channels.retain(|c| c.kind != kind);
            self.outbox.lock().unwrap().retain(|q| q.kind != kind);
            self.refresh(&mut state);
            status_of(&state)
        };
        let _ = self.host.keep_secret(kind, None);
        status
    }

    /// A test notification to the channel.
    pub fn send_test(&self, kind: Kind) -> AwayStatus {
        let mut state = self.state.lock().unwrap();
        if state.secrets.contains_key(&kind) {
            state.busy.insert(kind);
            let notice = channels::test();
            self.enqueue(
                &state,
                kind,
                Job::Post {
                    notice,
                    key: None,
                    test: true,
                },
            );
            self.changed(&mut state);
        }
        status_of(&state)
    }

    // MARK: Status

    /// Tells Settings, when anything it shows changed.
    fn changed(&self, state: &mut State) {
        let status = status_of(state);
        if state.shown.as_ref() != Some(&status) {
            self.host.changed(&status);
            state.shown = Some(status);
        }
    }

    /// Whether to copy the sessions, and tells Settings.
    fn refresh(&self, state: &mut State) {
        let copies = state.running && state.channels.iter().any(|c| c.enabled);
        if !copies {
            state.sessions = Arc::new(Vec::new());
            state.open.clear();
            state.discord.clear();
            state.ends_ready = false;
        }
        // Turned on or off: what was copied before is old news.
        if self.copies.swap(copies, Ordering::Relaxed) != copies {
            state.snapshot = false;
        }
        self.changed(state);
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

    /// How things stand, read with no lock held.
    fn moment(&self, focus: bool) -> Moment {
        Moment {
            locked: self.host.locked(),
            idle: self.host.idle(),
            minute: self.host.minute(),
            weekday: self.host.weekday(),
            focus_on: if focus { self.host.focus_on() } else { None },
        }
    }

    /// Looks at what waits and what ended, and tells the channels.
    pub fn sync(&self) {
        let focus = {
            let mut state = self.state.lock().unwrap();
            state.resync_at = None;
            if !state.running || !state.snapshot {
                return;
            }
            state.settings.hours.focus
        };
        let moment = self.moment(focus);
        let mut state = self.state.lock().unwrap();
        if !state.running || !state.snapshot {
            return;
        }
        let targets = state.targets();
        if targets.is_empty() {
            // Only held (its bot speaks): what went out before keeps its
            // place, so it still gets its edit and nothing goes twice when
            // the bot can't send for a moment.
            let held_only = state.channels.iter().any(|c| {
                c.enabled
                    && state.held.contains(&c.kind)
                    && state
                        .secrets
                        .get(&c.kind)
                        .is_some_and(|s| s.complete(c.kind))
            });
            if !held_only {
                state.open.clear();
                state.discord.clear();
            }
            state.ends_ready = false;
            return;
        }
        let sessions = state.sessions.clone();
        let mut live: HashMap<String, (&Session, &Permission)> = HashMap::new();
        for session in sessions
            .iter()
            .filter(|s| s.id != crate::sessions::sample::ID)
        {
            for ask in session.permission.iter().chain(&session.later_asks) {
                live.insert(key(&session.id, &ask.request_id), (session, ask));
            }
        }
        state.retries.retain(|k, _| live.contains_key(k));
        state.skipped.retain(|k| live.contains_key(k));
        let keys: Vec<String> = state.open.keys().cloned().collect();
        for k in keys {
            let entry = &state.open[&k];
            let now = live.get(&k);
            if now.is_some_and(|(_, ask)| !entry.settled && revision(ask) == entry.revision) {
                continue;
            }
            if !entry.settled {
                // Answered from Telegram reads as answered from the phone.
                let outcome = if now.is_some() {
                    Outcome::Changed
                } else {
                    Outcome::ended(
                        &entry.request,
                        sessions.iter().find(|s| s.id == entry.session),
                    )
                };
                self.settle(&mut state, &k, &outcome, &targets);
            }
            state.open.remove(&k);
        }
        let away = messages::sends(&state.settings, moment.locked, moment.idle);
        let now = self.host.now();
        if away {
            let mut fresh = false;
            let mut retry: Option<f64> = None;
            let mut waiting: Vec<(&String, &(&Session, &Permission))> = live.iter().collect();
            waiting.sort_by(|a, b| a.1.1.since.total_cmp(&b.1.1.since).then(a.0.cmp(b.0)));
            for (k, (session, ask)) in waiting {
                if state.open.contains_key(k) || state.skipped.contains(k) {
                    continue;
                }
                // A post that failed goes again once its wait is over.
                if let Some(&(_, at)) = state.retries.get(k)
                    && at > now
                {
                    retry = Some(retry.map_or(at, |r| r.min(at)));
                    continue;
                }
                let event = Event::of_ask(ask);
                let delivery = moment.delivery(session, event, &state.settings.hours);
                let wanted: Vec<&ChannelSettings> = targets
                    .iter()
                    .filter(|c| c.events.contains(&event))
                    .collect();
                if delivery == Delivery::Skip || wanted.is_empty() {
                    continue;
                }
                if now - ask.since < SETTLING {
                    fresh = true;
                    continue;
                }
                let name = display_name(session);
                let silent = delivery == Delivery::Silent;
                state.open.insert(
                    k.clone(),
                    Open {
                        session: session.id.clone(),
                        request: ask.request_id.clone(),
                        revision: revision(ask),
                        notice: channels::request(ask, session, &name, false, silent),
                        settled: false,
                    },
                );
                // In quiet hours it arrives without a sound.
                for channel in wanted {
                    let notice = channels::request(ask, session, &name, channel.hide_code, silent);
                    self.enqueue(
                        &state,
                        channel.kind,
                        Job::Post {
                            notice,
                            key: Some(k.clone()),
                            test: false,
                        },
                    );
                }
            }
            let settled = fresh.then_some(now + SETTLING + 0.1);
            state.resync_at = match (settled, retry) {
                (Some(a), Some(b)) => Some(a.min(b)),
                (a, b) => a.or(b),
            };
        }
        // Ends seen when the channels start, or while the person was here,
        // are never sent later.
        let mut current = HashSet::new();
        for session in sessions
            .iter()
            .filter(|s| s.id != crate::sessions::sample::ID)
        {
            let Some((end, at)) = messages::terminal(session) else {
                continue;
            };
            // One message a turn: its end can still move a moment.
            let turn = session.turn_started.unwrap_or(at);
            let id = format!("{}\u{1}{turn}", session.id);
            let event = Event::of_turn(end, session);
            if state.ends_ready && away && !state.ends.contains(&id) {
                let delivery = moment.delivery(session, event, &state.settings.hours);
                let silent = delivery == Delivery::Silent;
                if delivery != Delivery::Skip {
                    let name = display_name(session);
                    for channel in targets.iter().filter(|c| c.events.contains(&event)) {
                        let notice =
                            channels::ended(end, session, &name, channel.hide_code, silent);
                        self.enqueue(
                            &state,
                            channel.kind,
                            Job::Post {
                                notice,
                                key: None,
                                test: false,
                            },
                        );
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
            if state.ends_ready && away && !state.ends.contains(&id) {
                let delivery = moment.delivery(session, Event::Continued, &state.settings.hours);
                if delivery != Delivery::Skip {
                    let name = display_name(session);
                    let silent = delivery == Delivery::Silent;
                    for channel in targets
                        .iter()
                        .filter(|c| c.events.contains(&Event::Continued))
                    {
                        self.enqueue(
                            &state,
                            channel.kind,
                            Job::Post {
                                notice: channels::continued(session, &name, late, silent),
                                key: None,
                                test: false,
                            },
                        );
                    }
                }
            }
            current.insert(id);
        }
        state.ends.extend(current.iter().cloned());
        if state.ends.len() > 2048 {
            state.ends = current;
        }
        state.ends_ready = true;
    }

    /// Edits the request's message to say how it ended.
    fn settle(&self, state: &mut State, k: &str, outcome: &Outcome, targets: &[ChannelSettings]) {
        let Some(entry) = state.open.get_mut(k).filter(|e| !e.settled) else {
            return;
        };
        entry.settled = true;
        let mut notice = entry.notice.clone();
        notice.outcome = Some(channels::outcome(outcome).to_owned());
        let event = notice.event.unwrap_or(Event::Permission);
        for channel in targets.iter().filter(|c| c.events.contains(&event)) {
            let mut edited = notice.clone();
            if channel.hide_code {
                edited.detail = None;
            }
            let mut body = channels::discord(&edited);
            // An edit makes no sound either way, and Discord takes few flags on one.
            if let Some(fields) = body.as_object_mut() {
                fields.remove("flags");
            }
            let key = k.to_owned();
            self.enqueue(state, channel.kind, Job::Edit { key, body });
        }
    }

    fn enqueue(&self, state: &State, kind: Kind, job: Job) {
        self.outbox.lock().unwrap().push_back(Queued {
            kind,
            generation: state.generation(kind),
            job,
        });
        self.outbox_wake.notify_all();
    }

    /// One channel's jobs, one at a time, in order.
    fn send_jobs(self: Arc<Self>, kind: Kind) {
        loop {
            let job = {
                let mut outbox = self.outbox.lock().unwrap();
                loop {
                    if let Some(at) = outbox.iter().position(|q| q.kind == kind) {
                        break outbox.remove(at).unwrap();
                    }
                    outbox = self.outbox_wake.wait(outbox).unwrap();
                }
            };
            self.run_job(job);
        }
    }

    fn run_job(&self, queued: Queued) {
        let Queued {
            kind,
            generation,
            job,
        } = queued;
        let (secret, message) = {
            let mut state = self.state.lock().unwrap();
            let message = match &job {
                Job::Edit { key, .. } => state.discord.remove(key),
                Job::Post { .. } => None,
            };
            match state.secrets.get(&kind).cloned() {
                Some(secret) if state.generation(kind) == generation => (secret, message),
                _ => {
                    if matches!(job, Job::Post { test: true, .. }) {
                        state.busy.remove(&kind);
                        self.changed(&mut state);
                    }
                    return;
                }
            }
        };
        match job {
            Job::Edit { body, .. } => {
                // None when its post failed or never went.
                let Some(url) = message.and_then(|message| {
                    channels::discord_message(secret.url.as_deref()?, &message)
                }) else {
                    return;
                };
                let _ = self.web.send("PATCH", &url, &body);
            }
            Job::Post { notice, key, test } => {
                let (failed, message) = self.post(&notice, kind, &secret);
                let mut state = self.state.lock().unwrap();
                if test {
                    state.busy.remove(&kind);
                }
                if state.generation(kind) != generation {
                    self.changed(&mut state);
                    return;
                }
                let problem = channels::FAILED.to_owned();
                if failed {
                    state.problems.insert(kind, problem);
                    // Posted again a little later, a few times; the request stays open meanwhile.
                    if let Some(key) = key.as_ref().filter(|_| !test) {
                        let tries = state.retries.get(key).map_or(0, |r| r.0) + 1;
                        if tries <= RETRIES && state.open.get(key).is_some_and(|o| !o.settled) {
                            state.open.remove(key);
                            let at = self.host.now() + RETRY_AFTER * f64::from(tries);
                            state.retries.insert(key.clone(), (tries, at));
                            self.wake_look();
                        }
                    }
                } else if test || state.problems.get(&kind) == Some(&problem) {
                    state.problems.remove(&kind);
                }
                if !failed && let Some(key) = &key {
                    state.retries.remove(key);
                }
                if let (Some(key), Some(message)) = (key, message) {
                    // Left by requests whose edit never came (Discord off by then).
                    if state.discord.len() > 500 {
                        state.discord.clear();
                    }
                    state.discord.insert(key, message);
                }
                self.changed(&mut state);
            }
        }
    }

    /// Posts one notice: whether it failed, and the id of the message
    /// Discord made.
    fn post(&self, notice: &Notice, kind: Kind, secret: &Secret) -> (bool, Option<String>) {
        let send = |url: &str, body: Value| {
            let mut answer = self.web.send("POST", url, &body);
            // Too many at once: Discord says how long to wait; one more try after it.
            if let Some((429, reply)) = &answer {
                let wait = reply["retry_after"]
                    .as_f64()
                    .unwrap_or(1.0)
                    .clamp(0.2, 10.0);
                std::thread::sleep(Duration::from_secs_f64(wait));
                answer = self.web.send("POST", url, &body);
            }
            match answer {
                Some((status, reply)) if (200..300).contains(&status) => {
                    (false, reply["id"].as_str().map(str::to_owned))
                }
                _ => (true, None),
            }
        };
        match kind {
            Kind::Discord => match secret.url.as_deref().and_then(channels::discord_waiting) {
                Some(url) => send(&url, channels::discord(notice)),
                None => (true, None),
            },
        }
    }
}

fn status_of(state: &State) -> AwayStatus {
    AwayStatus {
        channels: Kind::ALL
            .into_iter()
            .map(|kind| AwayChannelStatus {
                kind: kind.name().into(),
                has_secret: state.secrets.contains_key(&kind),
                problem: state.problems.get(&kind).cloned(),
                busy: state.busy.contains(&kind),
                held: state.held.contains(&kind),
            })
            .collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sessions::hook_message::Decision;
    use crate::sessions::models::{Provider, SessionPhase};
    use serde_json::json;
    use std::sync::Mutex as StdMutex;

    /// A call: its method, address and body.
    type Call = (String, String, Value);

    const HOOK: &str = "https://discord.com/api/webhooks/1/abc";

    /// What a fake Discord was sent; it answers with message 777, or a status set.
    #[derive(Default)]
    struct FakeWeb {
        sent: StdMutex<Vec<Call>>,
        status: StdMutex<Option<u16>>,
    }

    impl Web for FakeWeb {
        fn send(&self, method: &str, url: &str, body: &Value) -> Option<(u16, Value)> {
            self.sent
                .lock()
                .unwrap()
                .push((method.into(), url.into(), body.clone()));
            let status = self.status.lock().unwrap().unwrap_or(200);
            Some((status, json!({"id": "777"})))
        }
    }

    #[derive(Default)]
    struct FakeHost {
        idle: StdMutex<f64>,
        minute: StdMutex<u32>,
        later: StdMutex<f64>,
        kept: StdMutex<Vec<(Kind, Option<String>)>>,
    }

    impl Host for FakeHost {
        fn locked(&self) -> bool {
            false
        }
        fn idle(&self) -> f64 {
            *self.idle.lock().unwrap()
        }
        fn minute(&self) -> u32 {
            *self.minute.lock().unwrap()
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
        fn keep_secret(&self, kind: Kind, text: Option<&str>) -> Result<(), String> {
            self.kept.lock().unwrap().push((kind, text.map(Into::into)));
            Ok(())
        }
        fn changed(&self, _: &AwayStatus) {}
    }

    fn discord_on(events: &[Event], hide_code: bool) -> Vec<ChannelSettings> {
        vec![ChannelSettings {
            kind: Kind::Discord,
            enabled: true,
            events: events.iter().copied().collect(),
            hide_code,
        }]
    }

    /// Discord on, with its address, the person away for `idle` seconds.
    fn notifier(idle: f64, settings: Settings) -> (Arc<Notifier>, Arc<FakeWeb>, Arc<FakeHost>) {
        notifier_with(
            idle,
            settings,
            discord_on(
                &[Event::Permission, Event::Question, Event::Finished],
                false,
            ),
        )
    }

    fn notifier_with(
        idle: f64,
        settings: Settings,
        channels: Vec<ChannelSettings>,
    ) -> (Arc<Notifier>, Arc<FakeWeb>, Arc<FakeHost>) {
        let web = Arc::new(FakeWeb::default());
        let host = Arc::new(FakeHost::default());
        *host.idle.lock().unwrap() = idle;
        *host.minute.lock().unwrap() = 600;
        let notifier = Notifier::new(host.clone(), web.clone(), settings, channels);
        notifier.state.lock().unwrap().running = true;
        notifier.secrets_loaded(HashMap::from([(
            Kind::Discord,
            Secret {
                url: Some(HOOK.into()),
            },
        )]));
        (notifier, web, host)
    }

    fn waiting() -> Session {
        let mut s = crate::sessions::sample::waiting(1, "/w", 0.0);
        s.id = "s1".into();
        s.project = "web".into();
        s.name = "fix login".into();
        s.provider = Provider::Claude;
        s.via = None;
        let mut p = Permission::new("r1", "Bash", Some("ls"), true, 0.0);
        p.set_content("ls -la", true, Some(6));
        p.detail = "ls -la".into();
        s.permission = Some(p);
        s.later_asks = Vec::new();
        s
    }

    fn finished(turn: f64) -> Session {
        let mut s = waiting();
        s.permission = None;
        s.phase = SessionPhase::Finished;
        s.turn_started = Some(turn);
        s.turn_completed = true;
        s.turn_ended_at = Some(turn + 5.0);
        s.last_text = Some("All done.".into());
        s
    }

    /// Runs what the sender's thread would.
    fn flush(notifier: &Notifier) {
        loop {
            let job = notifier.outbox.lock().unwrap().pop_front();
            match job {
                Some(job) => notifier.run_job(job),
                None => break,
            }
        }
    }

    fn look(notifier: &Notifier, sessions: &[Session]) {
        notifier.publish(sessions);
        notifier.sync();
        flush(notifier);
    }

    fn sent(web: &FakeWeb) -> Vec<Call> {
        std::mem::take(&mut *web.sent.lock().unwrap())
    }

    fn content(call: &Call) -> &str {
        call.2["content"].as_str().unwrap_or("")
    }

    #[test]
    fn a_failed_post_goes_again_a_little_later_then_is_edited() {
        let (notifier, web, host) = self::notifier(400.0, Settings::default());
        *web.status.lock().unwrap() = Some(500);
        look(&notifier, &[waiting()]);
        assert_eq!(sent(&web).len(), 1);
        // Too soon for another try, and a look is booked for when it's due.
        look(&notifier, &[waiting()]);
        assert!(sent(&web).is_empty());
        assert!(notifier.state.lock().unwrap().resync_at.is_some());
        *web.status.lock().unwrap() = None;
        *host.later.lock().unwrap() = RETRY_AFTER + 1.0;
        look(&notifier, &[waiting()]);
        let calls = sent(&web);
        assert_eq!(calls.len(), 1, "{calls:?}");
        assert_eq!(calls[0].0, "POST");
        assert!(
            notifier.status().channels[0].problem.is_none(),
            "the problem clears"
        );
        // Answered: its post gets the outcome.
        look(&notifier, &[]);
        let calls = sent(&web);
        assert_eq!(calls.len(), 1, "{calls:?}");
        assert_eq!(calls[0].0, "PATCH");
    }

    #[test]
    fn a_post_that_keeps_failing_stops_after_a_few_tries() {
        let (notifier, web, host) = self::notifier(400.0, Settings::default());
        *web.status.lock().unwrap() = Some(500);
        for step in 0..10 {
            *host.later.lock().unwrap() = f64::from(step) * RETRY_AFTER * f64::from(RETRIES);
            look(&notifier, &[waiting()]);
        }
        assert_eq!(sent(&web).len(), 1 + RETRIES as usize);
    }

    #[test]
    fn a_request_reaches_discord_while_away_and_nothing_while_here() {
        let (notifier, web, _) = notifier(10.0, Settings::default());
        look(&notifier, &[waiting()]);
        assert!(sent(&web).is_empty(), "the person is here");

        let (notifier, web, _) = self::notifier(400.0, Settings::default());
        look(&notifier, &[waiting()]);
        let sent = sent(&web);
        assert_eq!(sent.len(), 1, "{sent:?}");
        assert_eq!(sent[0].0, "POST");
        assert_eq!(sent[0].1, format!("{HOOK}?wait=true"));
        assert_eq!(
            content(&sent[0]),
            "**Claude Code · web · fix login**\nWants to run a command.\n```\nls -la\n```"
        );
        assert_eq!(sent[0].2["allowed_mentions"], json!({"parse": []}));
        assert!(sent[0].2.get("flags").is_none(), "with a sound");
        // Told once.
        look(&notifier, &[waiting()]);
        assert!(self::sent(&web).is_empty());
    }

    #[test]
    fn a_fresh_request_waits_a_moment() {
        let (notifier, web, host) = notifier(400.0, Settings::default());
        let mut s = waiting();
        s.permission.as_mut().unwrap().since = 999.5;
        look(&notifier, std::slice::from_ref(&s));
        assert!(sent(&web).is_empty());
        assert!(notifier.state.lock().unwrap().resync_at.is_some());
        *host.later.lock().unwrap() = 2.0;
        look(&notifier, &[s]);
        assert_eq!(sent(&web).len(), 1);
    }

    #[test]
    fn quiet_hours_arrive_without_a_sound() {
        let mut settings = Settings::default();
        settings.hours.on = true;
        settings.hours.asks_through = false;
        // 22:00 to 08:00; it is 23:00.
        let (notifier, web, host) = notifier(400.0, settings.clone());
        *host.minute.lock().unwrap() = 23 * 60;
        look(&notifier, &[waiting()]);
        assert_eq!(sent(&web)[0].2["flags"], 4096);
        // A permission ask still sounds where the island lets it.
        settings.hours.asks_through = true;
        let (notifier, web, host) = self::notifier(400.0, settings);
        *host.minute.lock().unwrap() = 23 * 60;
        look(&notifier, &[waiting()]);
        assert!(sent(&web)[0].2.get("flags").is_none());
    }

    #[test]
    fn a_muted_session_sends_nothing() {
        let (notifier, web, _) = notifier(400.0, Settings::default());
        let mut s = waiting();
        s.quiet = Some(crate::sessions::quiet::Quiet {
            mode: crate::sessions::quiet::Mode::Mute,
            by_folder: true,
        });
        look(&notifier, &[s]);
        assert!(sent(&web).is_empty());
    }

    #[test]
    fn it_hears_of_its_own_events_and_hides_code_where_asked() {
        let (notifier, web, _) = notifier_with(
            400.0,
            Settings::default(),
            discord_on(&[Event::Question], false),
        );
        look(&notifier, &[waiting()]);
        assert!(sent(&web).is_empty(), "permissions aren't asked for");
        let (notifier, web, _) = notifier_with(
            400.0,
            Settings::default(),
            discord_on(&[Event::Permission], true),
        );
        look(&notifier, &[waiting()]);
        assert_eq!(
            content(&sent(&web)[0]),
            "**Claude Code · web · fix login**\nWants to run a command."
        );
    }

    #[test]
    fn its_message_is_edited_when_a_request_ends() {
        let (notifier, web, _) = notifier(400.0, Settings::default());
        look(&notifier, &[waiting()]);
        sent(&web);
        let mut answered = waiting();
        answered.permission = None;
        look(&notifier, &[answered]);
        let sent = sent(&web);
        assert_eq!(sent.len(), 1, "{sent:?}");
        assert_eq!(sent[0].0, "PATCH");
        assert_eq!(sent[0].1, format!("{HOOK}/messages/777"));
        assert_eq!(
            content(&sent[0]),
            "**Claude Code · web · fix login**\nWants to run a command.\n```\nls -la\n```\n*Answered on the computer*"
        );
        // Answered from Telegram reads as from the phone; a session gone, as gone.
        let (notifier, web, _) = self::notifier(400.0, Settings::default());
        let s = waiting();
        look(&notifier, std::slice::from_ref(&s));
        self::sent(&web);
        let mut answered = s.clone();
        answered.permission = None;
        answered.phone_answers = vec![crate::phone::answers::PhoneAnswer::new(
            s.permission.as_ref(),
            "r1",
            &Decision::Allow,
            1000.0,
        )];
        look(&notifier, &[answered]);
        assert!(content(&self::sent(&web)[0]).ends_with("*Allowed from your phone*"));
        let (notifier, web, _) = self::notifier(400.0, Settings::default());
        look(&notifier, &[waiting()]);
        self::sent(&web);
        look(&notifier, &[]);
        assert!(content(&self::sent(&web)[0]).ends_with("*No longer waiting*"));
        // The same request saying something else: the old message says so,
        // and a new one goes out.
        let (notifier, web, _) = self::notifier(400.0, Settings::default());
        let s = waiting();
        look(&notifier, std::slice::from_ref(&s));
        self::sent(&web);
        let mut changed = s.clone();
        changed
            .permission
            .as_mut()
            .unwrap()
            .set_content("rm -rf /", true, Some(8));
        look(&notifier, &[changed]);
        let sent = self::sent(&web);
        assert_eq!(sent[0].0, "PATCH");
        assert!(content(&sent[0]).ends_with("*The request changed*"));
        assert_eq!(sent[1].0, "POST");
        // With Don't send code on, the edit carries none either.
        let (notifier, web, _) = notifier_with(
            400.0,
            Settings::default(),
            discord_on(&[Event::Permission], true),
        );
        look(&notifier, &[waiting()]);
        self::sent(&web);
        look(&notifier, &[]);
        assert_eq!(
            content(&self::sent(&web)[0]),
            "**Claude Code · web · fix login**\nWants to run a command.\n*No longer waiting*"
        );
    }

    #[test]
    fn its_message_is_edited_even_when_the_request_ends_before_the_post_returns() {
        let mut settings = Settings::default();
        settings.hours.on = true;
        settings.hours.asks_through = false;
        let (notifier, web, host) = notifier(400.0, settings);
        *host.minute.lock().unwrap() = 23 * 60;
        // The request goes out quietly, and is answered before anything is sent.
        notifier.publish(&[waiting()]);
        notifier.sync();
        let mut answered = waiting();
        answered.permission = None;
        notifier.publish(&[answered]);
        notifier.sync();
        flush(&notifier);
        let sent = sent(&web);
        assert_eq!(sent.len(), 2, "{sent:?}");
        assert_eq!(sent[0].0, "POST");
        assert_eq!(sent[0].2["flags"], 4096);
        assert_eq!(sent[1].0, "PATCH");
        assert_eq!(sent[1].1, format!("{HOOK}/messages/777"));
        assert!(sent[1].2.get("flags").is_none(), "no flags on an edit");
        assert!(notifier.state.lock().unwrap().discord.is_empty());
        // A post that failed leaves nothing to edit.
        let (notifier, web, _) = self::notifier(400.0, Settings::default());
        *web.status.lock().unwrap() = Some(500);
        look(&notifier, &[waiting()]);
        look(&notifier, &[]);
        let sent = self::sent(&web);
        assert_eq!(sent.len(), 1, "{sent:?}");
        assert_eq!(
            notifier.status().channels[0].problem,
            Some(channels::FAILED.to_owned())
        );
    }

    #[test]
    fn ends_go_out_once_a_turn_and_never_for_what_ended_before() {
        let (notifier, web, _) = notifier(400.0, Settings::default());
        // Ended before the channel started: never told.
        look(&notifier, &[finished(900.0)]);
        assert!(sent(&web).is_empty());
        let mut working = finished(900.0);
        working.phase = SessionPhase::Generating;
        working.turn_started = Some(990.0);
        working.turn_completed = false;
        look(&notifier, &[working]);
        assert!(sent(&web).is_empty());
        look(&notifier, &[finished(990.0)]);
        let sent = sent(&web);
        assert_eq!(sent.len(), 1, "{sent:?}");
        assert_eq!(
            content(&sent[0]),
            "**Claude Code · web · fix login**\nFinished.\n```\nAll done.\n```"
        );
        // The same end again, and a moment later, is not news.
        look(&notifier, &[finished(990.0)]);
        let mut moved = finished(990.0);
        moved.turn_ended_at = Some(997.0);
        look(&notifier, &[moved]);
        assert!(self::sent(&web).is_empty());
    }

    #[test]
    fn remove_stops_the_channel_at_once() {
        let (notifier, web, host) = notifier(400.0, Settings::default());
        notifier.publish(&[waiting()]);
        notifier.sync();
        // Queued but not sent yet when Remove comes.
        let status = notifier.remove(Kind::Discord);
        flush(&notifier);
        assert!(sent(&web).is_empty());
        assert_eq!(
            host.kept.lock().unwrap().last(),
            Some(&(Kind::Discord, None))
        );
        assert!(!status.channels[0].has_secret);
        // Nothing more goes there: not the request's end, not the next one.
        let mut next = waiting();
        next.permission.as_mut().unwrap().request_id = "r2".into();
        look(&notifier, &[next]);
        assert!(sent(&web).is_empty());
    }

    #[test]
    fn a_late_read_of_the_store_doesnt_undo_a_remove() {
        let (notifier, _, _) = notifier_with(400.0, Settings::default(), Vec::new());
        notifier.remove(Kind::Discord);
        notifier.secrets_loaded(HashMap::from([(
            Kind::Discord,
            Secret {
                url: Some(HOOK.into()),
            },
        )]));
        assert!(!notifier.status().channels[0].has_secret);
        assert_eq!(
            serde_json::to_value(AwayStatus::none()).unwrap(),
            json!({"channels": [{"kind": "discord", "hasSecret": false, "problem": null, "busy": false}]})
        );
    }

    #[test]
    fn send_test_shows_how_it_went() {
        let (notifier, web, _) = notifier(10.0, Settings::default());
        *web.status.lock().unwrap() = Some(404);
        assert!(notifier.send_test(Kind::Discord).channels[0].busy);
        flush(&notifier);
        let status = notifier.status();
        assert!(!status.channels[0].busy);
        assert_eq!(
            status.channels[0].problem,
            Some(channels::FAILED.to_owned())
        );
        let sent = sent(&web);
        assert_eq!(sent[0].1, format!("{HOOK}?wait=true"));
        assert!(content(&sent[0]).starts_with("**Openbar · Test**\nTest from Openbar."));
        // Fixed: the next test clears the problem.
        *web.status.lock().unwrap() = None;
        notifier.send_test(Kind::Discord);
        flush(&notifier);
        assert_eq!(notifier.status().channels[0].problem, None);
        // Without an address there is nothing to test.
        notifier.remove(Kind::Discord);
        assert!(!notifier.send_test(Kind::Discord).channels[0].busy);
    }

    #[test]
    fn a_channel_switched_on_starts_from_now_and_off_drops_what_waits() {
        let mut channels = discord_on(&[Event::Permission, Event::Finished], false);
        channels[0].enabled = false;
        let (notifier, web, _) = notifier_with(400.0, Settings::default(), channels.clone());
        assert!(
            !notifier.copies.load(Ordering::Relaxed),
            "off: nothing copied"
        );
        let mut working = finished(990.0);
        working.phase = SessionPhase::Generating;
        working.turn_completed = false;
        look(&notifier, &[working]);
        // On now, after the turn began; the end seen then is old news.
        channels[0].enabled = true;
        notifier.set_prefs(channels.clone(), Settings::default());
        look(&notifier, &[finished(980.0)]);
        assert!(sent(&web).is_empty(), "seen as it came on");
        look(&notifier, &[finished(990.0)]);
        assert_eq!(sent(&web).len(), 1);
        // Queued, then switched off: it doesn't go.
        notifier.publish(&[waiting()]);
        notifier.sync();
        channels[0].enabled = false;
        notifier.set_prefs(channels.clone(), Settings::default());
        flush(&notifier);
        assert!(sent(&web).is_empty());
        // Queued, then Don't send code turned on: it doesn't go with the code.
        channels[0].enabled = true;
        notifier.set_prefs(channels.clone(), Settings::default());
        let mut next = waiting();
        next.permission.as_mut().unwrap().request_id = "r2".into();
        notifier.publish(&[next]);
        notifier.sync();
        channels[0].hide_code = true;
        notifier.set_prefs(channels, Settings::default());
        flush(&notifier);
        assert!(sent(&web).is_empty());
    }

    #[test]
    fn nothing_is_looked_at_before_the_sessions_come() {
        let (notifier, web, _) = notifier(400.0, Settings::default());
        // A look before any snapshot: nothing seen yet, so nothing counts as seen.
        notifier.sync();
        assert!(!notifier.state.lock().unwrap().ends_ready);
        look(&notifier, &[finished(900.0)]);
        assert!(sent(&web).is_empty(), "an old end is not news");
    }

    #[test]
    fn a_linked_discord_bot_keeps_the_webhook_quiet() {
        let (notifier, web, _) = self::notifier(400.0, Settings::default());
        notifier.hold(Kind::Discord, true);
        assert!(notifier.status().channels[0].held);
        look(&notifier, &[waiting()]);
        assert!(
            sent(&web).is_empty(),
            "the bot says it, not the webhook too"
        );
        // Unlinked: the webhook speaks again, from now.
        notifier.hold(Kind::Discord, false);
        assert!(!notifier.status().channels[0].held);
        let mut next = waiting();
        next.permission.as_mut().unwrap().request_id = "r2".into();
        look(&notifier, &[next]);
        assert_eq!(sent(&web).len(), 1);
        let json = serde_json::to_value(notifier.status()).unwrap();
        assert!(json["channels"][0].get("held").is_none(), "{json}");
    }

    #[test]
    fn a_hold_that_comes_and_goes_posts_nothing_twice() {
        let (notifier, web, _) = self::notifier(400.0, Settings::default());
        look(&notifier, &[waiting()]);
        assert_eq!(sent(&web).len(), 1, "the webhook tells of the request");
        // The bot can send again, then can't, then can: the hold flaps.
        notifier.hold(Kind::Discord, true);
        look(&notifier, &[waiting()]);
        notifier.hold(Kind::Discord, false);
        look(&notifier, &[waiting()]);
        notifier.hold(Kind::Discord, true);
        let mut later = waiting();
        later.permission.as_mut().unwrap().request_id = "r2".into();
        look(&notifier, &[waiting(), later.clone()]);
        notifier.hold(Kind::Discord, false);
        look(&notifier, &[waiting(), later]);
        assert!(
            sent(&web).is_empty(),
            "neither the first request nor one that came while held goes again"
        );
        // Answered: the first post still gets its edit.
        look(&notifier, &[]);
        let calls = sent(&web);
        assert_eq!(calls.len(), 1, "{calls:?}");
        assert_eq!(calls[0].0, "PATCH");
    }
}
