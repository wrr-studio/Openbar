// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! The island's connection to Codex's app-server daemon (spec 07 §3): a
//! WebSocket over the daemon's user-only AF_UNIX socket, speaking its
//! JSON-RPC dialect. It never starts the daemon; while there is none it
//! looks again every few seconds. It joins a thread (`thread/resume`) only
//! while the thread works or waits, so a closed terminal's thread can unload.

use std::collections::{HashMap, HashSet};
use std::io::{Read, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use serde_json::{Value, json};
use tungstenite::Message;

use super::state::{Answer, State};
use crate::sessions::models::{ContentPolicy, HostKind, Session, SessionEvent, Time};
use crate::sessions::wsl;

const RETRY: Duration = Duration::from_secs(3);
const POLL: Duration = Duration::from_millis(100);
/// The largest answer taken, as on the Mac. Codex sends an answer as one
/// frame, for which tungstenite's own limit is 16 MiB.
const PAYLOAD_LIMIT: usize = 64 << 20;

/// Streamed text and output the island never shows, asked not to be sent
/// (`capabilities.optOutNotificationMethods`): a turn streams them by the
/// token. Names as Codex 0.163 and 0.164 send them.
pub const QUIET_NOTIFICATIONS: [&str; 10] = [
    "item/agentMessage/delta",
    "item/plan/delta",
    "item/reasoning/textDelta",
    "item/reasoning/summaryTextDelta",
    "item/reasoning/summaryPartAdded",
    "item/commandExecution/outputDelta",
    "item/fileChange/outputDelta",
    "thread/realtime/item/transcript/delta",
    "thread/realtime/transcript/delta",
    "thread/realtime/outputAudio/delta",
];

/// `initialize`'s params: who the island is, and what it would rather not hear.
fn initialize_params() -> Value {
    json!({
        "clientInfo": {"name": "openbar", "title": "Openbar", "version": env!("CARGO_PKG_VERSION")},
        "capabilities": {"experimentalApi": true, "optOutNotificationMethods": QUIET_NOTIFICATIONS}
    })
}

/// `%CODEX_HOME%`, or `%USERPROFILE%\.codex`.
pub fn codex_home() -> Option<PathBuf> {
    if let Some(home) = std::env::var_os("CODEX_HOME").filter(|h| !h.is_empty()) {
        return Some(PathBuf::from(home));
    }
    crate::hooks::installer::home_dir().map(|h| h.join(".codex"))
}

fn socket_path() -> Option<PathBuf> {
    Some(
        codex_home()?
            .join("app-server-control")
            .join("app-server-control.sock"),
    )
}

/// What a response answers.
enum Waiting {
    Initialize,
    LoadedList,
    Read,
    Resume,
    /// The newest turn of a thread joined while it worked (`running_turn`).
    Turns(String),
    /// A thread the island asked for, its first prompt, the effort it starts
    /// at, and who waits: None once Codex has it, else Codex's words.
    Started(Value, Vec<String>, Option<String>, Sender<Option<String>>),
    /// An ended thread the island brings back from Recent (#332), the prompt
    /// it goes on with, and who waits: None once Codex has it.
    Revived(Value, Sender<Option<String>>),
    /// A call whose answer the phone waits on (#497): None once Codex took
    /// it, else its words ("" when it said none).
    Answered(Sender<Option<String>>),
    Other,
}

/// `thread/start`'s params: the folder and model, and no approval or sandbox
/// overrides, so the thread runs as the person's `config.toml` says.
pub fn thread_start_params(cwd: &str, model: Option<&str>) -> Value {
    let mut params = json!({"cwd": cwd});
    if let Some(model) = model.filter(|m| !m.is_empty()) {
        params["model"] = json!(model);
    }
    params
}

/// A new thread's first turn. `thread/start` takes no effort, so it goes
/// here, where Codex keeps it for the turns after too (#289).
pub fn first_turn_params(thread: &str, input: &Value, effort: Option<&str>) -> Value {
    let mut params = json!({"threadId": thread, "input": input});
    if let Some(effort) = effort.filter(|e| crate::sessions::background::is_effort(e)) {
        params["effort"] = json!(effort);
    }
    params
}

struct Shared {
    /// The SSH alias of the host whose Codex this is; None for this PC's.
    remote: Option<String>,
    state: State,
    inspection: crate::sessions::inspection::Gate,
    next_id: i64,
    waiting: HashMap<i64, Waiting>,
    /// The calls among them that asked for a thread's history, by thread.
    histories: HashMap<i64, String>,
    /// Threads whose history was too large to receive: read without it from
    /// then on, or every reconnect would ask for the same answer again.
    without_history: HashSet<String>,
    outbox: Option<Sender<Value>>,
    /// Session pages open in the island, kept joined while open.
    focused: HashSet<String>,
    connected: bool,
    version: Option<String>,
    /// The safe commands of threads New session started (#270).
    grants: crate::sessions::safe_commands::Grants,
    /// Threads the island runs with no terminal: started from New session
    /// or brought back from Recent. Only these take the hint about pictures
    /// (#497); a terminal's Codex shows it as part of the prompt.
    unseen: HashSet<String>,
}

impl Shared {
    fn new() -> Shared {
        Shared {
            remote: None,
            state: State::default(),
            inspection: Default::default(),
            next_id: 0,
            waiting: HashMap::new(),
            histories: HashMap::new(),
            without_history: HashSet::new(),
            outbox: None,
            focused: HashSet::new(),
            connected: false,
            version: None,
            grants: Default::default(),
            unseen: HashSet::new(),
        }
    }

    /// The daemon went away: nothing it said holds any more.
    fn reset(&mut self) {
        self.connected = false;
        self.outbox = None;
        // A start the daemon never answered failed.
        for (_, waiting) in self.waiting.drain() {
            if let Waiting::Started(_, _, _, done)
            | Waiting::Revived(_, done)
            | Waiting::Answered(done) = waiting
            {
                let _ = done.send(Some(String::new()));
            }
        }
        self.histories.clear();
        self.focused.clear();
        self.state = State::default();
        self.inspection = Default::default();
    }

    fn send(&mut self, message: Value) {
        if let Some(outbox) = &self.outbox {
            let _ = outbox.send(message);
        }
    }

    fn call(&mut self, method: &str, params: Value, waiting: Waiting) {
        self.next_id += 1;
        let id = self.next_id;
        self.waiting.insert(id, waiting);
        self.send(json!({"id": id, "method": method, "params": params}));
    }

    /// Whether to ask for a thread's turns along with it.
    fn wants_history(&self, thread: &str) -> bool {
        self.state.previews && !self.without_history.contains(thread)
    }

    fn read_thread(&mut self, thread: &str) {
        let history = self.wants_history(thread);
        self.call(
            "thread/read",
            json!({"threadId": thread, "includeTurns": history}),
            Waiting::Read,
        );
        if history {
            self.histories.insert(self.next_id, thread.to_owned());
        }
    }

    /// Joins a thread. No overrides: with them Codex would change the
    /// person's thread.
    fn resume_thread(&mut self, thread: &str, waiting: Waiting) {
        let history = self.wants_history(thread);
        self.call(
            "thread/resume",
            json!({"threadId": thread, "excludeTurns": !history}),
            waiting,
        );
        if history {
            self.histories.insert(self.next_id, thread.to_owned());
        }
    }

    /// After an answer too large to receive: it doesn't say whose it was, so
    /// every history still on its way is left out next time.
    fn spare_history(&mut self) {
        self.without_history
            .extend(self.histories.drain().map(|(_, thread)| thread));
    }

    /// Joins threads that work or wait, and leaves the quiet ones nobody
    /// looks at. Codex's helper threads are never joined, nor a thread
    /// before a read says what it is.
    fn follow(&mut self) {
        let mut join = Vec::new();
        let mut leave = Vec::new();
        for (id, thread) in &self.state.threads {
            let active =
                thread.status.as_ref().is_some_and(|s| s.is_active()) || !thread.pending.is_empty();
            let wanted =
                thread.described && !thread.ephemeral && (active || self.focused.contains(id));
            if wanted && !thread.subscribed {
                join.push(id.clone());
            } else if !wanted && thread.subscribed {
                leave.push(id.clone());
            }
        }
        for id in join {
            if let Some(t) = self.state.threads.get_mut(&id) {
                t.subscribed = true;
            }
            self.resume_thread(&id, Waiting::Resume);
        }
        for id in leave {
            if let Some(t) = self.state.threads.get_mut(&id) {
                t.subscribed = false;
            }
            self.call(
                "thread/unsubscribe",
                json!({"threadId": id}),
                Waiting::Other,
            );
        }
    }
}

/// A connection to a daemon, read with a short timeout so what the island
/// queues goes out between reads.
pub trait Duplex: Read + Write + Send {}
impl<T: Read + Write + Send> Duplex for T {}

/// Opens a connection to a daemon; None while there is none to open.
pub type Connector = Box<dyn Fn() -> Option<Result<Box<dyn Duplex>, String>> + Send>;

pub struct CodexClient {
    shared: Arc<Mutex<Shared>>,
    stopped: Arc<AtomicBool>,
}

impl CodexClient {
    /// Starts looking for this PC's daemon; `changed` runs whenever sessions may have changed.
    pub fn start(changed: impl Fn() + Send + Sync + 'static) -> Arc<CodexClient> {
        let connector: Connector = Box::new(|| {
            let path = socket_path().filter(|p| p.exists())?;
            Some(connect(&path).map(|stream| Box::new(stream) as Box<dyn Duplex>))
        });
        Self::start_with(None, connector, changed)
    }

    /// Codex on a remote host (issue #200): `connector` opens a connection
    /// to its daemon while the host's link says it runs there. Its threads
    /// wear the host's name, and it never logs a host that went away.
    pub fn start_remote(
        alias: &str,
        connector: Connector,
        changed: impl Fn() + Send + Sync + 'static,
    ) -> Arc<CodexClient> {
        Self::start_with(Some(alias.to_owned()), connector, changed)
    }

    fn start_with(
        remote: Option<String>,
        connector: Connector,
        changed: impl Fn() + Send + Sync + 'static,
    ) -> Arc<CodexClient> {
        let mut shared = Shared::new();
        shared.remote = remote.clone();
        let client = Arc::new(CodexClient {
            shared: Arc::new(Mutex::new(shared)),
            stopped: Arc::new(AtomicBool::new(false)),
        });
        let shared = client.shared.clone();
        let stopped = client.stopped.clone();
        let changed = Arc::new(changed);
        let name = match &remote {
            Some(alias) => format!("codex-{alias}"),
            None => "codex-app-server".into(),
        };
        thread::Builder::new()
            .name(name)
            .spawn(move || {
                while !stopped.load(Ordering::Relaxed) {
                    if let Some(opened) = connector() {
                        let result =
                            opened.and_then(|stream| session(stream, &shared, &*changed, &stopped));
                        if let Err(error) = result
                            && remote.is_none()
                        {
                            eprintln!("Codex session disconnected: {error}");
                        }
                        shared.lock().unwrap().reset();
                        changed();
                    }
                    let until = std::time::Instant::now() + RETRY;
                    while std::time::Instant::now() < until && !stopped.load(Ordering::Relaxed) {
                        thread::sleep(Duration::from_millis(100));
                    }
                }
            })
            .expect("codex thread");
        client
    }

    /// Leaves the daemon and stops looking for it.
    pub fn stop(&self) {
        self.stopped.store(true, Ordering::Relaxed);
    }

    pub fn snapshot(&self, now: Time, policy: ContentPolicy) -> (Vec<Session>, Vec<SessionEvent>) {
        let mut shared = self.shared.lock().unwrap();
        shared.state.auto_settings = crate::sessions::auto_mode::settings();
        if shared.state.previews != policy.previews {
            shared.state.previews = policy.previews;
            if policy.previews {
                let ids: Vec<_> = shared.state.threads.keys().cloned().collect();
                for id in ids {
                    shared.read_thread(&id);
                }
            } else {
                for thread in shared.state.threads.values_mut() {
                    thread.chat.clear();
                    thread.handoff.purge();
                }
            }
        }
        let (mut sessions, events) = shared.state.snapshot(now, policy);
        let live = sessions
            .iter()
            // Every ask a session holds keeps its inspection, not only the first (#269).
            .flat_map(|s| {
                s.permission.iter().chain(&s.later_asks).filter_map(|p| {
                    p.content
                        .as_ref()
                        .map(|c| (s.id.clone(), c.metadata(p).revision))
                })
            })
            .collect::<Vec<_>>();
        shared.inspection.retain(&live);
        // A host's threads wear its name, as its Claude Code sessions do.
        if let Some(alias) = &shared.remote {
            for session in &mut sessions {
                session.host = HostKind::Remote;
                session.host_name = Some(crate::sessions::remote::host_title(alias));
                session.remote = Some(alias.clone());
            }
        }
        (sessions, events)
    }

    pub fn owns(&self, session: &str) -> bool {
        self.shared
            .lock()
            .unwrap()
            .state
            .threads
            .contains_key(session)
    }

    pub fn acknowledge(&self, session: &str, now: Time) {
        self.shared.lock().unwrap().state.acknowledge(session, now);
    }

    /// The name Codex gives the thread, whatever the previews: Open looks
    /// for it in terminal titles, where Codex writes it, and never shows it.
    pub fn thread_name(&self, session: &str) -> Option<String> {
        self.shared.lock().unwrap().thread_name(session)
    }

    /// Keeps a thread joined while its page is open, so its tools and turns show.
    pub fn focus(&self, session: Option<&str>) {
        let mut s = self.shared.lock().unwrap();
        s.focused = session.into_iter().map(str::to_owned).collect();
        s.follow();
    }

    /// Answers the request with this island id, the session's own or one of
    /// its subagents'; false when it is gone or of another kind.
    pub fn answer(&self, session: &str, request_id: &str, answer: Answer) -> bool {
        let mut shared = self.shared.lock().unwrap();
        let revision = shared
            .state
            .answerable(session, request_id)
            .and_then(|(_, pending)| {
                let p = super::state::permission(&pending);
                p.content.as_ref().map(|c| c.metadata(&p).revision)
            });
        shared.answer(
            session,
            request_id,
            &answer,
            revision.as_deref(),
            None,
            crate::sessions::inspection::Origin::Island,
        )
    }

    pub fn inspect(
        &self,
        session: &str,
        request: &str,
        revision: &str,
    ) -> Option<crate::sessions::inspection::Inspection> {
        let mut s = self.shared.lock().unwrap();
        // Any request the row holds: the queue opens them in any order (#269).
        let (_, pending) = s.state.answerable(session, request)?;
        let p = super::state::permission(&pending);
        s.inspection.open(session, &p, revision)
    }

    pub fn close_inspection(&self, token: &str) {
        self.shared.lock().unwrap().inspection.close(token);
    }

    pub fn answer_inspected(
        &self,
        session: &str,
        request: &str,
        answer: Answer,
        revision: Option<&str>,
        token: Option<&str>,
        origin: crate::sessions::inspection::Origin,
    ) -> bool {
        self.shared
            .lock()
            .unwrap()
            .answer(session, request, &answer, revision, token, origin)
    }

    /// A prompt for an idle thread, or one queued after the current turn of a working one.
    pub fn reply(&self, session: &str, text: &str, images: &[String]) -> bool {
        self.reply_with(session, text, images, None)
    }

    /// Whether the island runs the thread with no terminal (New session or
    /// Recent started it this run): only such a thread takes another model
    /// from the phone, which a terminal's Codex wouldn't show (#497).
    pub fn runs_alone(&self, session: &str) -> bool {
        self.shared.lock().unwrap().runs_alone(session)
    }

    /// The model and effort for the thread's turns from the next one on, as
    /// Codex's own picker sets them (`thread/settings/update`). False when
    /// the thread isn't one the island runs alone.
    pub fn change_settings(
        &self,
        session: &str,
        model: Option<&str>,
        effort: Option<&str>,
    ) -> bool {
        self.shared
            .lock()
            .unwrap()
            .change_settings(session, model, effort)
    }

    /// A thread the island runs alone takes these settings from its next
    /// turn (#497): /mode's approval and sandbox. The receiver gets None
    /// once Codex took them, else its words. None when the thread isn't one
    /// the island runs alone.
    pub fn apply_settings(&self, session: &str, params: Value) -> Option<Receiver<Option<String>>> {
        let mut s = self.shared.lock().unwrap();
        if !s.runs_alone(session) || params.get("threadId").and_then(Value::as_str) != Some(session)
        {
            return None;
        }
        let (done, receiver) = channel();
        s.call("thread/settings/update", params, Waiting::Answered(done));
        Some(receiver)
    }

    /// Compacts a thread the island runs alone (`thread/compact/start`,
    /// #497). The receiver as for `apply_settings`.
    pub fn compact(&self, session: &str) -> Option<Receiver<Option<String>>> {
        let mut s = self.shared.lock().unwrap();
        if !s.runs_alone(session) {
            return None;
        }
        let (done, receiver) = channel();
        s.call(
            "thread/compact/start",
            json!({"threadId": session}),
            Waiting::Answered(done),
        );
        Some(receiver)
    }

    /// `reply`, with `hint` as a text of its own after the prompt, which the
    /// island never shows (#497), to a thread the island runs with no
    /// terminal only: Codex's terminal UI shows it as part of the prompt.
    pub fn reply_with(
        &self,
        session: &str,
        text: &str,
        images: &[String],
        hint: Option<&str>,
    ) -> bool {
        self.shared
            .lock()
            .unwrap()
            .reply(session, text, images, hint)
    }

    /// Starts a thread in a folder with no terminal, and its first turn. The
    /// receiver gets None once Codex has the thread, or Codex's words. None
    /// when not connected or there is neither a prompt nor a picture.
    #[allow(clippy::too_many_arguments)]
    pub fn start_thread(
        &self,
        cwd: &str,
        model: Option<&str>,
        effort: Option<&str>,
        prompt: &str,
        images: &[String],
        safe_commands: Vec<String>,
        hint: Option<&str>,
    ) -> Option<Receiver<Option<String>>> {
        let mut s = self.shared.lock().unwrap();
        let mut input = turn_input(prompt, images);
        if !s.connected || input.is_empty() {
            return None;
        }
        input.extend(hint.map(hint_input));
        let input = json!(input);
        let (done, receiver) = channel();
        s.call(
            "thread/start",
            thread_start_params(cwd, model),
            Waiting::Started(input, safe_commands, effort.map(str::to_owned), done),
        );
        Some(receiver)
    }

    /// Loads a thread that ended back into Codex's app server and goes on
    /// with `prompt` (Recent, #332). No overrides: it runs as it did.
    pub fn revive_thread(
        &self,
        thread: &str,
        prompt: &str,
        images: &[String],
        hint: Option<&str>,
    ) -> Option<Receiver<Option<String>>> {
        let mut s = self.shared.lock().unwrap();
        let mut input = turn_input(prompt.trim(), images);
        if !s.connected || input.is_empty() {
            return None;
        }
        input.extend(hint.map(hint_input));
        let input = json!(input);
        let (done, receiver) = channel();
        s.resume_thread(thread, Waiting::Revived(input, done));
        Some(receiver)
    }

    /// Safe commands for the next thread a console starts in `cwd`, which
    /// the island can't name before it exists (#270).
    pub fn expect_safe_commands(&self, cwd: &str, commands: Vec<String>) {
        let mut s = self.shared.lock().unwrap();
        let known = s.state.threads.keys().cloned().collect();
        s.grants
            .expect(cwd, commands, std::time::Instant::now(), known);
    }

    /// Joined to Codex's app-server right now.
    pub fn connected(&self) -> bool {
        self.shared.lock().unwrap().connected
    }

    pub fn version(&self) -> Option<String> {
        self.shared.lock().unwrap().version.clone()
    }
}

/// What Codex reads after the prompt and the island never shows (#497, #658).
fn hint_input(hint: &str) -> Value {
    json!({"type": "text", "text": hint, "text_elements": []})
}

/// What a turn gives Codex: its words, unless there are none, then each
/// picture (five at most) as the file Codex reads it from.
fn turn_input(text: &str, images: &[String]) -> Vec<Value> {
    let words = (!text.trim().is_empty())
        .then(|| json!({"type": "text", "text": text, "text_elements": []}));
    let pictures = images
        .iter()
        .take(5)
        .map(|path| json!({"type": "localImage", "path": path}));
    words.into_iter().chain(pictures).collect()
}

impl Shared {
    fn thread_name(&self, session: &str) -> Option<String> {
        self.state.threads.get(session)?.name.clone()
    }

    fn answer(
        &mut self,
        session: &str,
        request_id: &str,
        answer: &Answer,
        revision: Option<&str>,
        token: Option<&str>,
        origin: crate::sessions::inspection::Origin,
    ) -> bool {
        // Any request the row holds: the queue answers them in any order (#269).
        let Some((_, pending)) = self.state.answerable(session, request_id) else {
            return false;
        };
        let permission = super::state::permission(&pending);
        if matches!(answer, Answer::Allow | Answer::AllowForSession)
            && !self
                .inspection
                .allows_from(session, &permission, revision, token, origin)
        {
            return false;
        }
        let Some(body) = super::state::result(&pending, answer) else {
            return false;
        };
        if self.state.take_pending(session, request_id).is_none() {
            return false;
        }
        if let Some(token) = token {
            self.inspection.close(token);
        }
        self.send(json!({"id": pending.rpc_id, "result": body}));
        true
    }

    /// Answers a command approval of a thread New session started with a
    /// list of safe commands (#270) "for this session", when the command is
    /// one of them, so it never reaches the island.
    fn allow_safe(&mut self, thread: &str, rpc_id: &Value, now: Time) {
        let Some(pending) = self.state.threads.get(thread).and_then(|t| {
            t.pending
                .iter()
                .rev()
                .find(|p| {
                    &p.rpc_id == rpc_id && p.method == "item/commandExecution/requestApproval"
                })
                .cloned()
        }) else {
            return;
        };
        let Some(command) = pending.params.get("command").and_then(Value::as_str) else {
            return;
        };
        let row = self.state.row_of(thread);
        let cwd = self
            .state
            .threads
            .get(&row)
            .map(|t| t.cwd.clone())
            .unwrap_or_default();
        let Some(allowed) = self.grants.commands(&row, &cwd, std::time::Instant::now()) else {
            return;
        };
        if !crate::sessions::safe_commands::matches(command, &allowed) {
            return;
        }
        let Some(body) = super::state::result(&pending, &Answer::AllowForSession) else {
            return;
        };
        if self
            .state
            .take_pending(&row, &pending.request_id())
            .is_none()
        {
            return;
        }
        self.state.proceeded(thread, now);
        self.send(json!({"id": pending.rpc_id, "result": body}));
    }

    /// Answers an approval one of the person's rules allows or denies (#513)
    /// as it comes, and lists it on the session's page. True when a rule
    /// held: an Ask rule keeps the card, past auto mode and safe commands.
    fn apply_rules(&mut self, thread: &str, rpc_id: &Value, now: Time) -> bool {
        let Some(pending) = self.state.threads.get(thread).and_then(|t| {
            t.pending
                .iter()
                .rev()
                .find(|p| &p.rpc_id == rpc_id && p.answerable() && !p.asks())
                .cloned()
        }) else {
            return false;
        };
        let row = self.state.row_of(thread);
        let cwd = self
            .state
            .threads
            .get(&row)
            .map(|t| t.cwd.clone())
            .unwrap_or_default();
        let permission = super::state::permission(&pending);
        let Some(outcome) = crate::sessions::rules::ruling(
            crate::sessions::models::Provider::Codex,
            &cwd,
            &permission,
            self.remote.as_deref(),
        ) else {
            return false;
        };
        let answer = match outcome.action {
            crate::sessions::rules::Action::Ask => return true,
            crate::sessions::rules::Action::Allow => Answer::Allow,
            crate::sessions::rules::Action::Deny => Answer::Deny,
        };
        let Some(body) = super::state::result(&pending, &answer) else {
            return false;
        };
        if self
            .state
            .take_pending(&row, &pending.request_id())
            .is_none()
        {
            return false;
        }
        self.state.proceeded(thread, now);
        self.send(json!({"id": pending.rpc_id, "result": body}));
        crate::sessions::auto_mode::LOG.add(
            crate::sessions::auto_mode::LetThrough::ruled(&permission, now, &outcome),
            &row,
        );
        true
    }

    /// Answers an approval of a session the island lets run without asking
    /// (#234) as it comes, and lists it on the session's page.
    fn let_through(&mut self, thread: &str, rpc_id: &Value, now: Time) {
        let Some(reason) = self.state.lets_through(thread) else {
            return;
        };
        let Some(pending) = self.state.threads.get(thread).and_then(|t| {
            t.pending
                .iter()
                .rev()
                .find(|p| &p.rpc_id == rpc_id && p.answerable() && !p.asks())
                .cloned()
        }) else {
            return;
        };
        let Some(body) = super::state::result(&pending, &Answer::Allow) else {
            return;
        };
        let row = self.state.row_of(thread);
        if self
            .state
            .take_pending(&row, &pending.request_id())
            .is_none()
        {
            return;
        }
        self.state.proceeded(thread, now);
        self.send(json!({"id": pending.rpc_id, "result": body}));
        crate::sessions::auto_mode::LOG.add(
            crate::sessions::auto_mode::LetThrough::of(
                &super::state::permission(&pending),
                now,
                reason,
            ),
            &row,
        );
    }

    fn runs_alone(&self, session: &str) -> bool {
        self.connected && self.state.threads.contains_key(session) && self.unseen.contains(session)
    }

    fn change_settings(
        &mut self,
        session: &str,
        model: Option<&str>,
        effort: Option<&str>,
    ) -> bool {
        if !self.runs_alone(session) {
            return false;
        }
        let Some(params) = settings_update(session, model, effort) else {
            return false;
        };
        self.call("thread/settings/update", params, Waiting::Other);
        true
    }

    fn reply(&mut self, session: &str, text: &str, images: &[String], hint: Option<&str>) -> bool {
        if !self.connected || !self.state.pending(session).is_empty() {
            return false;
        }
        let Some(thread) = self.state.threads.get(session) else {
            return false;
        };
        let active = thread.status.as_ref().is_some_and(|st| st.is_active());
        // Images are files on this PC, which a host's Codex can't open; one in
        // WSL gets them by the path it sees them at (#657).
        let images = if self.remote.as_deref().is_some_and(|a| !wsl::is_wsl(a)) {
            &[][..]
        } else {
            images
        };
        let mut input = turn_input(text, images);
        if input.is_empty() {
            return false;
        }
        // A host's Codex makes its files there: the hint about pictures isn't for it.
        if let Some(hint) = hint.filter(|_| self.remote.is_none() && self.unseen.contains(session))
        {
            input.push(hint_input(hint));
        }
        if active {
            let id = uuid_v7();
            self.call(
                "thread/queue/add",
                json!({"threadId": session, "input": input, "clientUserMessageId": id}),
                Waiting::Other,
            );
        } else {
            self.call(
                "turn/start",
                json!({"threadId": session, "input": input}),
                Waiting::Other,
            );
        }
        true
    }
}

/// `thread/settings/update`'s params: only what is set; None when nothing is.
pub fn settings_update(thread: &str, model: Option<&str>, effort: Option<&str>) -> Option<Value> {
    let mut params = serde_json::Map::new();
    params.insert("threadId".into(), json!(thread));
    if let Some(model) = model.filter(|m| !m.is_empty()) {
        params.insert("model".into(), json!(model));
    }
    if let Some(effort) = effort.filter(|e| crate::sessions::background::is_effort(e)) {
        params.insert("effort".into(), json!(effort));
    }
    (params.len() > 1).then_some(Value::Object(params))
}

/// One connection, from handshake to the daemon going away.
fn session(
    stream: Box<dyn Duplex>,
    shared: &Arc<Mutex<Shared>>,
    changed: &(dyn Fn() + Send + Sync),
    stopped: &AtomicBool,
) -> Result<(), String> {
    let mut socket = upgrade(stream)?;
    let (tx, rx): (Sender<Value>, Receiver<Value>) = channel();
    {
        let mut s = shared.lock().unwrap();
        s.outbox = Some(tx);
        s.connected = true;
        s.call("initialize", initialize_params(), Waiting::Initialize);
    }
    while !stopped.load(Ordering::Relaxed) {
        // Everything queued for the daemon goes out between reads.
        while let Ok(message) = rx.try_recv() {
            socket
                .send(Message::text(message.to_string()))
                .map_err(|e| e.to_string())?;
        }
        match socket.read() {
            Ok(Message::Text(text)) => {
                if handle(&text, shared) {
                    changed();
                }
            }
            Ok(Message::Close(_)) => return Ok(()),
            Ok(_) => {}
            Err(tungstenite::Error::Io(e))
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                ) => {}
            Err(e) => {
                if matches!(e, tungstenite::Error::Capacity(_)) {
                    shared.lock().unwrap().spare_history();
                }
                return Err(e.to_string());
            }
        }
    }
    Ok(())
}

/// The WebSocket upgrade over a stream read with a timeout: a host's answer
/// takes a round trip, so a read that times out is waited on, ten seconds at most.
fn upgrade(stream: Box<dyn Duplex>) -> Result<tungstenite::WebSocket<Box<dyn Duplex>>, String> {
    use tungstenite::HandshakeError;
    let deadline = std::time::Instant::now() + Duration::from_secs(10);
    let config = tungstenite::protocol::WebSocketConfig::default()
        .max_message_size(Some(PAYLOAD_LIMIT))
        .max_frame_size(Some(PAYLOAD_LIMIT));
    let mut attempt =
        tungstenite::client::client_with_config("ws://localhost/rpc", stream, Some(config));
    loop {
        match attempt {
            Ok((socket, _)) => return Ok(socket),
            Err(HandshakeError::Failure(e)) => return Err(e.to_string()),
            Err(HandshakeError::Interrupted(mid)) => {
                if std::time::Instant::now() > deadline {
                    return Err("no upgrade answer".into());
                }
                attempt = mid.handshake();
            }
        }
    }
}

/// Handles one message; true when what the island shows may have changed.
fn handle(text: &str, shared: &Arc<Mutex<Shared>>) -> bool {
    let now = crate::sessions::service::now();
    handle_at(text, &mut shared.lock().unwrap(), now)
}

fn handle_at(text: &str, s: &mut Shared, now: Time) -> bool {
    let Ok(message) = serde_json::from_str::<Value>(text) else {
        return false;
    };
    let method = message
        .get("method")
        .and_then(Value::as_str)
        .map(str::to_owned);
    let params = message.get("params").cloned().unwrap_or(Value::Null);
    match (method, message.get("id").cloned()) {
        // A request: approvals and questions the island may answer.
        (Some(method), Some(id)) => {
            if let Some(thread) = params.get("threadId").and_then(Value::as_str) {
                let row = s.state.row_of(thread);
                if let Some((_, old)) = s.state.answerable(&row, &format!("codex:{id}")) {
                    let p = super::state::permission(&old);
                    if let Some(content) = &p.content {
                        s.inspection
                            .invalidate_revision(&row, &content.metadata(&p).revision);
                    }
                }
            }
            s.state.auto_settings = crate::sessions::auto_mode::settings();
            let kept = s.state.request(id.clone(), &method, &params, now);
            if kept
                && let Some(thread) = params.get("threadId").and_then(Value::as_str)
                && !s.apply_rules(thread, &id, now)
            {
                s.let_through(thread, &id, now);
                s.allow_safe(thread, &id, now);
            }
            s.follow();
            kept
        }
        (Some(method), None) => {
            let notified = s.state.notify(&method, &params, now);
            if let Some(new) = notified.read {
                s.read_thread(&new);
            }
            // A page's thread that closed or unloaded is no longer kept.
            if let Some(thread) = params.get("threadId").and_then(Value::as_str)
                && !s.state.threads.contains_key(thread)
            {
                s.focused.remove(thread);
            }
            s.follow();
            notified.changed
        }
        (None, Some(id)) => {
            let waiting = id.as_i64().and_then(|id| {
                s.histories.remove(&id);
                s.waiting.remove(&id)
            });
            let result = message.get("result").cloned().unwrap_or(Value::Null);
            if let Some(Waiting::Answered(done)) = &waiting {
                let words = message.get("error").map(|e| {
                    e.get("message")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_owned()
                });
                let _ = done.send(words);
                return false;
            }
            if let Some(Waiting::Revived(input, done)) = &waiting {
                let thread = result.get("thread").filter(|t| t.is_object());
                let id = thread
                    .and_then(|t| t.get("id"))
                    .and_then(Value::as_str)
                    .map(str::to_owned);
                if let (Some(thread), Some(id)) = (thread, id) {
                    s.state.upsert_thread(thread);
                    s.state
                        .set_approval_policy(&id, result.get("approvalPolicy"));
                    if let Some(t) = s.state.threads.get_mut(&id) {
                        t.subscribed = true;
                    }
                    s.unseen.insert(id.clone());
                    s.call(
                        "turn/start",
                        first_turn_params(&id, input, None),
                        Waiting::Other,
                    );
                    let _ = done.send(None);
                } else {
                    let words = message
                        .pointer("/error/message")
                        .and_then(Value::as_str)
                        .unwrap_or("");
                    let _ = done.send(Some(words.to_owned()));
                }
                return true;
            }
            if let Some(Waiting::Started(input, safe, effort, done)) = &waiting {
                let thread = result.pointer("/thread/id").and_then(Value::as_str);
                if let Some(thread) = thread {
                    s.grants.grant(thread, safe.clone());
                    s.unseen.insert(thread.to_owned());
                    let params = first_turn_params(thread, input, effort.as_deref());
                    s.call("turn/start", params, Waiting::Other);
                    let _ = done.send(None);
                } else {
                    let words = message
                        .pointer("/error/message")
                        .and_then(Value::as_str)
                        .unwrap_or("");
                    let _ = done.send(Some(words.to_owned()));
                }
                return false;
            }
            match &waiting {
                Some(Waiting::Initialize) => {
                    s.version = result
                        .get("userAgent")
                        .and_then(Value::as_str)
                        .map(str::to_owned);
                    s.send(json!({"method": "initialized"}));
                    s.call("thread/loaded/list", json!({}), Waiting::LoadedList);
                    false
                }
                Some(Waiting::LoadedList) => {
                    let ids: Vec<String> = result
                        .get("data")
                        .and_then(Value::as_array)
                        .into_iter()
                        .flatten()
                        .filter_map(|v| v.as_str().map(str::to_owned))
                        .collect();
                    for id in ids {
                        s.read_thread(&id);
                    }
                    if let Some(cursor) = result.get("nextCursor").and_then(Value::as_str) {
                        s.call(
                            "thread/loaded/list",
                            json!({"cursor": cursor}),
                            Waiting::LoadedList,
                        );
                    }
                    false
                }
                Some(Waiting::Read) | Some(Waiting::Resume) => {
                    let Some(thread) = result.get("thread") else {
                        return false;
                    };
                    s.state.upsert_thread(thread);
                    // Only a resume says how the thread asks for approvals (#234).
                    if matches!(waiting, Some(Waiting::Resume))
                        && let Some(id) = thread.get("id").and_then(Value::as_str)
                    {
                        s.state
                            .set_approval_policy(id, result.get("approvalPolicy"));
                    }
                    // Joined without its history (previews off): ask for the
                    // newest turn alone, without items, for when it started.
                    let no_turns = thread
                        .get("turns")
                        .and_then(Value::as_array)
                        .is_none_or(Vec::is_empty);
                    if matches!(waiting, Some(Waiting::Resume))
                        && no_turns
                        && let Some(id) = thread.get("id").and_then(Value::as_str)
                        && s.state
                            .threads
                            .get(id)
                            .is_some_and(|t| t.status.as_ref().is_some_and(|s| s.is_active()))
                    {
                        s.call(
                            "thread/turns/list",
                            json!({"threadId": id, "limit": 1, "sortDirection": "desc", "itemsView": "notLoaded"}),
                            Waiting::Turns(id.to_string()),
                        );
                    }
                    // Read back unloaded, it left the list: a page no longer keeps it.
                    if let Some(id) = thread.get("id").and_then(Value::as_str)
                        && !s.state.threads.contains_key(id)
                    {
                        s.focused.remove(id);
                    }
                    s.follow();
                    true
                }
                Some(Waiting::Turns(id)) => {
                    let turns = result.get("data").and_then(Value::as_array);
                    s.state.running_turn(id, turns.map_or(&[], Vec::as_slice))
                }
                _ => false,
            }
        }
        _ => false,
    }
}

#[cfg(windows)]
fn connect(path: &PathBuf) -> Result<impl Read + Write + Send + use<>, String> {
    let stream = uds_windows::UnixStream::connect(path).map_err(|e| e.to_string())?;
    stream
        .set_read_timeout(Some(POLL))
        .map_err(|e| e.to_string())?;
    Ok(stream)
}

#[cfg(unix)]
fn connect(path: &PathBuf) -> Result<impl Read + Write + Send + use<>, String> {
    let stream = std::os::unix::net::UnixStream::connect(path).map_err(|e| e.to_string())?;
    stream
        .set_read_timeout(Some(POLL))
        .map_err(|e| e.to_string())?;
    Ok(stream)
}

/// A UUIDv7 for Codex's client message ids: time-ordered, the rest random.
fn uuid_v7() -> String {
    let millis = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).unwrap_or_default();
    bytes[..6].copy_from_slice(&millis.to_be_bytes()[2..]);
    bytes[6] = (bytes[6] & 0x0f) | 0x70;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    let h: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
    format!(
        "{}-{}-{}-{}-{}",
        &h[..8],
        &h[8..12],
        &h[12..16],
        &h[16..20],
        &h[20..]
    )
}

/// `Openbar.exe --codex-probe`: connects like the island does and prints
/// every message for a few seconds, to see what Codex says on this machine.
pub fn probe() -> ! {
    let code = (|| -> Result<(), String> {
        let path = socket_path().ok_or("no CODEX_HOME")?;
        println!("socket {}", path.display());
        let stream = connect(&path)?;
        println!("connected");
        let (mut socket, _) =
            tungstenite::client::client("ws://localhost/rpc", stream).map_err(|e| e.to_string())?;
        println!("websocket up");
        let send = |socket: &mut tungstenite::WebSocket<_>, v: Value| {
            socket
                .send(Message::text(v.to_string()))
                .map_err(|e: tungstenite::Error| e.to_string())
        };
        send(
            &mut socket,
            json!({"id": 1, "method": "initialize", "params": {"clientInfo": {"name": "openbar-probe", "title": "Openbar", "version": env!("CARGO_PKG_VERSION")}, "capabilities": {"experimentalApi": true}}}),
        )?;
        let deadline = std::time::Instant::now() + Duration::from_secs(8);
        while std::time::Instant::now() < deadline {
            match socket.read() {
                Ok(Message::Text(text)) => {
                    let line: String = text.chars().take(1500).collect();
                    println!("<- {line}");
                    if let Ok(v) = serde_json::from_str::<Value>(&text)
                        && v.get("id") == Some(&json!(1))
                    {
                        send(&mut socket, json!({"method": "initialized"}))?;
                        send(
                            &mut socket,
                            json!({"id": 2, "method": "thread/loaded/list", "params": {}}),
                        )?;
                    }
                    if let Ok(v) = serde_json::from_str::<Value>(&text)
                        && v.get("id") == Some(&json!(2))
                    {
                        let ids: Vec<Value> =
                            v["result"]["data"].as_array().cloned().unwrap_or_default();
                        for (i, id) in ids.into_iter().enumerate() {
                            send(
                                &mut socket,
                                json!({"id": 100 + i, "method": "thread/read", "params": {"threadId": id, "includeTurns": false}}),
                            )?;
                        }
                    }
                }
                Ok(other) => println!("<- {other:?}"),
                Err(tungstenite::Error::Io(e))
                    if matches!(
                        e.kind(),
                        std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                    ) => {}
                Err(e) => return Err(e.to_string()),
            }
        }
        Ok(())
    })();
    if let Err(e) = &code {
        println!("error: {e}");
    }
    std::process::exit(if code.is_ok() { 0 } else { 1 })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A client as if joined to a daemon, with what it sends kept in a channel.
    /// No socket: messages from the daemon go straight to `handle_at`.
    fn joined() -> (Shared, Receiver<Value>) {
        let (tx, rx) = channel();
        let mut s = Shared::new();
        s.outbox = Some(tx);
        s.connected = true;
        (s, rx)
    }

    fn sent(rx: &Receiver<Value>) -> Vec<Value> {
        rx.try_iter().collect()
    }

    /// A host's Codex (issue #200): joined only once its link says so, its
    /// threads wear the host's name, and images stay on this PC.
    #[cfg(unix)]
    #[test]
    fn a_hosts_codex_wears_its_name_and_keeps_images_here() {
        use std::os::unix::net::UnixStream;
        use std::sync::atomic::AtomicBool;
        let (ours, theirs) = UnixStream::pair().unwrap();
        ours.set_read_timeout(Some(POLL)).unwrap();
        let ours = Mutex::new(Some(ours));
        let ready = Arc::new(AtomicBool::new(false));
        let gate = ready.clone();
        let connector: Connector = Box::new(move || {
            if !gate.load(Ordering::Relaxed) {
                return None;
            }
            let stream = ours.lock().unwrap().take()?;
            Some(Ok(Box::new(stream) as Box<dyn Duplex>))
        });
        let client = CodexClient::start_remote("box", connector, || {});
        thread::sleep(Duration::from_millis(300));
        assert!(
            !client.connected(),
            "not joined before the link says Codex runs there"
        );
        let (turns, received) = channel();
        thread::spawn(move || {
            let mut ws = tungstenite::accept(theirs).unwrap();
            let next = |ws: &mut tungstenite::WebSocket<UnixStream>| loop {
                if let Message::Text(text) = ws.read().unwrap() {
                    return serde_json::from_str::<Value>(&text).unwrap();
                }
            };
            let init = next(&mut ws);
            ws.send(Message::text(
                json!({"id": init["id"], "result": {}}).to_string(),
            ))
            .unwrap();
            let _initialized = next(&mut ws);
            let list = next(&mut ws);
            ws.send(Message::text(
                json!({"id": list["id"], "result": {"data": ["r1"]}}).to_string(),
            ))
            .unwrap();
            let read = next(&mut ws);
            let thread =
                json!({"id": "r1", "cwd": "/home/dev/project", "status": {"type": "idle"}});
            ws.send(Message::text(
                json!({"id": read["id"], "result": {"thread": thread}}).to_string(),
            ))
            .unwrap();
            loop {
                let message = next(&mut ws);
                {
                    if message["method"] == "turn/start" {
                        let _ = turns.send(message);
                        break;
                    }
                }
            }
        });
        ready.store(true, Ordering::Relaxed);
        let deadline = std::time::Instant::now() + Duration::from_secs(10);
        let session = loop {
            let (sessions, _) = client.snapshot(0.0, ContentPolicy::default());
            if let Some(session) = sessions.into_iter().next() {
                break session;
            }
            assert!(
                std::time::Instant::now() < deadline,
                "the host's thread shows"
            );
            thread::sleep(Duration::from_millis(20));
        };
        assert_eq!(session.host, HostKind::Remote);
        assert_eq!(session.remote.as_deref(), Some("box"));
        assert_eq!(session.host_name.as_deref(), Some("box"));
        assert!(
            session.accepts_replies,
            "replies go through Codex's server, not the host's tmux"
        );
        assert!(client.reply("r1", "go on", &["C:\\shot.png".to_owned()]));
        let turn = received.recv_timeout(Duration::from_secs(5)).unwrap();
        let input = turn["params"]["input"].as_array().unwrap();
        assert_eq!(input.len(), 1, "the image is a file on this PC: {input:?}");
        assert_eq!(input[0]["type"], "text");
        assert!(!client.reply("r1", " ", &["C:\\shot.png".to_owned()]));
        client.stop();
    }

    /// With previews on, a thread whose history passes the limit ends the
    /// connection. The island comes back asking for that thread without its
    /// history, not for the same answer again every few seconds.
    #[test]
    fn a_history_too_large_is_left_out_after_the_reconnect() {
        use std::net::{TcpListener, TcpStream};
        type Socket = tungstenite::WebSocket<TcpStream>;

        fn next(ws: &mut Socket) -> Value {
            loop {
                if let Message::Text(text) = ws.read().unwrap() {
                    return serde_json::from_str(&text).unwrap();
                }
            }
        }
        fn answer(ws: &mut Socket, call: &Value, result: Value) {
            ws.send(Message::text(
                json!({"id": call["id"], "result": result}).to_string(),
            ))
            .unwrap();
        }
        /// Answers up to the list of loaded threads, and returns the last
        /// read of each that the island sends until it is quiet.
        fn join(listener: &TcpListener) -> (Socket, HashMap<String, Value>) {
            let (stream, _) = listener.accept().unwrap();
            let mut ws = tungstenite::accept(stream).unwrap();
            let init = next(&mut ws);
            answer(&mut ws, &init, json!({}));
            let _initialized = next(&mut ws);
            let list = next(&mut ws);
            answer(&mut ws, &list, json!({"data": ["big", "small"]}));
            let mut reads = HashMap::new();
            for _ in 0..2 {
                let read = next(&mut ws);
                assert_eq!(read["method"], "thread/read");
                reads.insert(read["params"]["threadId"].as_str().unwrap().into(), read);
            }
            (ws, reads)
        }
        fn thread(id: &str, text: &str) -> Value {
            json!({"thread": {"id": id, "cwd": "/code", "status": {"type": "idle"},
                "turns": [{"items": [{"type": "agentMessage", "id": "a", "text": text}]}]}})
        }

        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let ready = Arc::new(AtomicBool::new(false));
        let gate = ready.clone();
        let connector: Connector = Box::new(move || {
            if !gate.load(Ordering::Relaxed) {
                return None;
            }
            let stream = TcpStream::connect(address).unwrap();
            stream.set_read_timeout(Some(POLL)).unwrap();
            Some(Ok(Box::new(stream) as Box<dyn Duplex>))
        });
        let client = CodexClient::start_remote("box", connector, || {});
        let shows = |id: &str| {
            let deadline = std::time::Instant::now() + Duration::from_secs(20);
            loop {
                let (sessions, _) = client.snapshot(0.0, ContentPolicy { previews: true });
                if let Some(session) = sessions.into_iter().find(|s| s.id == id) {
                    return session;
                }
                assert!(std::time::Instant::now() < deadline, "{id} shows");
                thread::sleep(Duration::from_millis(20));
            }
        };
        client.snapshot(0.0, ContentPolicy { previews: true });
        ready.store(true, Ordering::Relaxed);

        let (mut ws, reads) = join(&listener);
        assert_eq!(reads["big"]["params"]["includeTurns"], true);
        assert_eq!(reads["small"]["params"]["includeTurns"], true);
        // Over tungstenite's own 16 MiB for a frame, under the island's limit.
        answer(
            &mut ws,
            &reads["small"],
            thread("small", &"x".repeat(17 << 20)),
        );
        assert_eq!(shows("small").chat.len(), 1);
        // The header of a frame one byte past the limit is enough to refuse it.
        let mut header = vec![0x81, 127];
        header.extend((PAYLOAD_LIMIT as u64 + 1).to_be_bytes());
        ws.get_mut().write_all(&header).unwrap();
        // Codex went away: every session goes with the connection.
        let deadline = std::time::Instant::now() + Duration::from_secs(10);
        while client.connected() {
            assert!(std::time::Instant::now() < deadline, "the connection ends");
            thread::sleep(Duration::from_millis(5));
        }
        // The service asks for a snapshot then, which turns previews on again.
        client.snapshot(0.0, ContentPolicy { previews: true });

        let (mut ws, reads) = join(&listener);
        assert_eq!(
            reads["big"]["params"]["includeTurns"], false,
            "the thread that was too large is read without its history"
        );
        assert_eq!(
            reads["small"]["params"]["includeTurns"], true,
            "the other keeps its own"
        );
        answer(&mut ws, &reads["big"], thread("big", ""));
        answer(&mut ws, &reads["small"], thread("small", "Answer"));
        shows("big");
        shows("small");
        thread::sleep(Duration::from_millis(300));
        assert!(client.connected(), "and the connection stays");
        client.stop();
    }

    #[test]
    fn enabling_previews_loads_history_and_disabling_discards_it() {
        let (mut shared, rx) = joined();
        shared
            .state
            .upsert_thread(&json!({"id": "t1", "cwd": "C:\\code", "status": {"type": "idle"}}));
        let client = CodexClient {
            shared: Arc::new(Mutex::new(shared)),
            stopped: Arc::new(AtomicBool::new(false)),
        };
        client.snapshot(1.0, ContentPolicy { previews: true });
        let reads = sent(&rx);
        assert_eq!(reads.len(), 1);
        assert_eq!(reads[0]["method"], "thread/read");
        assert_eq!(reads[0]["params"]["includeTurns"], true);
        client.shared.lock().unwrap().state.upsert_thread(
            &json!({"id": "t1", "turns": [{"items": [
                {"type": "agentMessage", "id": "a", "text": "Answer"}
            ]}]}),
        );
        assert_eq!(
            client.snapshot(2.0, ContentPolicy { previews: true }).0[0]
                .chat
                .len(),
            1
        );
        assert!(
            sent(&rx).is_empty(),
            "unchanged preference does not reload history"
        );
        client.snapshot(3.0, ContentPolicy { previews: false });
        let shared = client.shared.lock().unwrap();
        assert!(!shared.state.previews);
        assert!(shared.state.threads["t1"].chat.is_empty());
    }

    fn methods(messages: &[Value]) -> Vec<&str> {
        messages
            .iter()
            .filter_map(|m| m.get("method").and_then(Value::as_str))
            .collect()
    }

    fn deliver(s: &mut Shared, message: Value) -> bool {
        handle_at(&message.to_string(), s, 1_000.0)
    }

    /// Answers the call named `method` among `messages` with `result`.
    fn respond(s: &mut Shared, messages: &[Value], method: &str, result: Value) -> bool {
        let call = messages
            .iter()
            .find(|m| m.get("method").and_then(Value::as_str) == Some(method))
            .unwrap_or_else(|| panic!("no {method} in {messages:?}"));
        deliver(s, json!({"id": call["id"], "result": result}))
    }

    fn read_thread(s: &mut Shared, rx: &Receiver<Value>, thread: Value) -> Vec<Value> {
        let id = thread["id"].clone();
        deliver(
            s,
            json!({"method": "thread/status/changed", "params": {"threadId": id, "status": thread["status"]}}),
        );
        let reads = sent(rx);
        assert_eq!(methods(&reads), ["thread/read"]);
        respond(s, &reads, "thread/read", json!({"thread": thread}));
        sent(rx)
    }

    #[test]
    fn initialize_opts_out_of_streamed_deltas() {
        let params = initialize_params();
        assert_eq!(params["capabilities"]["experimentalApi"], json!(true));
        let opted: Vec<&str> = params["capabilities"]["optOutNotificationMethods"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(Value::as_str)
            .collect();
        assert_eq!(opted, QUIET_NOTIFICATIONS);
        assert!(opted.contains(&"item/agentMessage/delta"));
        assert_eq!(params["clientInfo"]["name"], json!("openbar"));
    }

    #[test]
    fn deltas_and_unknown_methods_raise_no_change() {
        let (mut s, rx) = joined();
        read_thread(
            &mut s,
            &rx,
            json!({"id": "t1", "cwd": "C:\\code\\app", "status": {"type": "idle"}}),
        );
        for index in 0..20 {
            assert!(!deliver(
                &mut s,
                json!({"method": "item/agentMessage/delta",
                       "params": {"threadId": "t1", "turnId": "u", "itemId": "m", "delta": format!("word{index} ")}})
            ));
        }
        assert!(!deliver(
            &mut s,
            json!({"method": "what/ever", "params": {"threadId": "t1"}})
        ));
        assert!(!deliver(
            &mut s,
            json!({"method": "turn/started", "params": {"threadId": "nobody"}})
        ));
        assert!(
            !deliver(
                &mut s,
                json!({"method": "thread/status/changed", "params": {"threadId": "t1", "status": {"type": "idle"}}})
            ),
            "the same status again changes nothing"
        );
        assert!(sent(&rx).is_empty(), "and nothing is sent for them");
        assert!(deliver(
            &mut s,
            json!({"method": "thread/name/updated", "params": {"threadId": "t1", "threadName": "Ship it"}})
        ));
    }

    #[test]
    fn only_described_threads_that_are_not_helpers_are_joined() {
        let (mut s, rx) = joined();
        // A working thread seen only by its status is read before it is joined.
        assert!(deliver(
            &mut s,
            json!({"method": "thread/status/changed", "params": {"threadId": "t1", "status": {"type": "active", "activeFlags": []}}})
        ));
        let first = sent(&rx);
        assert_eq!(methods(&first), ["thread/read"], "no resume before a read");
        respond(
            &mut s,
            &first,
            "thread/read",
            json!({"thread": {"id": "t1", "cwd": "C:\\code\\app", "status": {"type": "active", "activeFlags": []}}}),
        );
        assert_eq!(
            methods(&sent(&rx)),
            ["thread/resume"],
            "a read one is joined"
        );
        // An ephemeral helper that works is never joined.
        let after = read_thread(
            &mut s,
            &rx,
            json!({"id": "e1", "cwd": "C:\\code\\app", "ephemeral": true, "status": {"type": "active", "activeFlags": []}}),
        );
        assert!(
            !methods(&after).contains(&"thread/resume"),
            "an ephemeral helper thread is not joined: {after:?}"
        );
        // Nor when a page asks for it.
        s.focused.insert("e1".into());
        s.follow();
        assert!(sent(&rx).is_empty());
    }

    #[test]
    fn a_thread_joined_midway_asks_for_its_running_turns_start() {
        let (mut s, rx) = joined();
        let thread = json!({"id": "t1", "cwd": "C:\\code\\app", "status": {"type": "active", "activeFlags": []}});
        let after = read_thread(&mut s, &rx, thread.clone());
        assert_eq!(methods(&after), ["thread/resume"]);
        // Previews off: the join has no history, so only the newest turn is asked for.
        let mut resumed = thread.clone();
        resumed["turns"] = json!([]);
        respond(&mut s, &after, "thread/resume", json!({"thread": resumed}));
        let asked = sent(&rx);
        assert_eq!(methods(&asked), ["thread/turns/list"]);
        assert_eq!(
            asked[0]["params"],
            json!({"threadId": "t1", "limit": 1, "sortDirection": "desc", "itemsView": "notLoaded"})
        );
        assert!(respond(
            &mut s,
            &asked,
            "thread/turns/list",
            json!({"data": [{"id": "u1", "status": "inProgress", "startedAt": 900, "items": []}]})
        ));
        assert_eq!(s.state.threads["t1"].turn_started, Some(900.0));
    }

    #[test]
    fn a_closed_threads_page_no_longer_keeps_it() {
        let (mut s, rx) = joined();
        read_thread(
            &mut s,
            &rx,
            json!({"id": "t1", "cwd": "C:\\code\\app", "status": {"type": "idle"}}),
        );
        s.focused = HashSet::from(["t1".to_string()]);
        s.follow();
        assert_eq!(methods(&sent(&rx)), ["thread/resume"], "focus joins t1");
        assert!(deliver(
            &mut s,
            json!({"method": "thread/closed", "params": {"threadId": "t1"}})
        ));
        assert!(
            !s.focused.contains("t1"),
            "closing lets the page's thread go"
        );
        // It comes back idle: read, but not joined for a page long gone.
        let back = read_thread(
            &mut s,
            &rx,
            json!({"id": "t1", "cwd": "C:\\code\\app", "status": {"type": "idle"}}),
        );
        assert!(!methods(&back).contains(&"thread/resume"), "{back:?}");

        // A read that finds the thread unloaded lets it go too.
        s.focused = HashSet::from(["t1".to_string()]);
        s.follow();
        let resume = sent(&rx);
        assert_eq!(methods(&resume), ["thread/resume"]);
        assert!(respond(
            &mut s,
            &resume,
            "thread/resume",
            json!({"thread": {"id": "t1", "status": {"type": "notLoaded"}}})
        ));
        assert!(!s.state.threads.contains_key("t1"));
        assert!(s.focused.is_empty());

        // A reply with no thread changes nothing.
        s.call("thread/read", json!({"threadId": "x"}), Waiting::Read);
        let read = sent(&rx);
        assert!(!respond(&mut s, &read, "thread/read", json!({})));
    }

    #[test]
    fn open_looks_for_the_threads_own_name_with_previews_off() {
        let (mut s, rx) = joined();
        read_thread(
            &mut s,
            &rx,
            json!({"id": "t1", "cwd": "C:\\code\\app", "name": "Fix checkout", "status": {"type": "idle"}}),
        );
        let shown = s
            .state
            .snapshot(1_000.0, ContentPolicy { previews: false })
            .0;
        // The list names it by its folder, which Open used to look for in
        // window titles, where Codex writes "<spinner> Fix checkout | app".
        assert_eq!(shown[0].name, "app");
        assert_eq!(s.thread_name("t1").as_deref(), Some("Fix checkout"));
        assert_eq!(s.thread_name("gone"), None);
    }

    #[test]
    fn a_disconnect_forgets_the_focus() {
        let (mut s, _rx) = joined();
        s.focused.insert("t1".into());
        s.waiting.insert(1, Waiting::Other);
        s.reset();
        assert!(!s.connected && s.outbox.is_none());
        assert!(s.focused.is_empty() && s.waiting.is_empty() && s.state.threads.is_empty());
    }

    #[test]
    fn replies_deliver_images_to_codex_for_idle_and_running_threads() {
        let (mut s, rx) = joined();
        read_thread(
            &mut s,
            &rx,
            json!({"id": "t1", "cwd": "C:\\code", "status": {"type": "idle"}}),
        );
        let paths = vec!["C:\\Temp\\photo.png".to_string()];
        assert!(s.reply("t1", "", &paths, None));
        let messages = sent(&rx);
        assert_eq!(messages[0]["method"], "turn/start");
        assert_eq!(
            messages[0]["params"]["input"],
            json!([{"type": "localImage", "path": paths[0]}])
        );
        s.state
            .upsert_thread(&json!({"id": "t1", "status": {"type": "active", "activeFlags": []}}));
        assert!(s.reply("t1", "Look at this", &paths, None));
        let messages = sent(&rx);
        assert_eq!(messages[0]["method"], "thread/queue/add");
        assert_eq!(
            messages[0]["params"]["input"],
            json!([
                {"type": "text", "text": "Look at this", "text_elements": []},
                {"type": "localImage", "path": paths[0]}
            ])
        );
        assert!(!s.reply("t1", "", &[], None));
        // A reply from the phone carries the hint as a text of its own (#497),
        // in a thread the island runs with no terminal only.
        let hint = crate::sessions::phone_hint::HINT;
        assert!(s.reply("t1", "Show me", &paths, Some(hint)));
        assert_eq!(
            sent(&rx)[0]["params"]["input"],
            json!([
                {"type": "text", "text": "Show me", "text_elements": []},
                {"type": "localImage", "path": paths[0]}
            ]),
            "a terminal's thread would show it as part of the prompt"
        );
        s.unseen.insert("t1".into());
        assert!(s.reply("t1", "Show me", &paths, Some(hint)));
        assert_eq!(
            sent(&rx)[0]["params"]["input"],
            json!([
                {"type": "text", "text": "Show me", "text_elements": []},
                {"type": "localImage", "path": paths[0]},
                {"type": "text", "text": hint, "text_elements": []}
            ])
        );
        assert!(
            !s.reply("t1", " ", &[], Some(hint)),
            "the hint alone is no reply"
        );
        // A host's Codex makes its files there: no hint about pictures for it.
        s.remote = Some("box".into());
        assert!(s.reply("t1", "Show me", &[], Some(hint)));
        assert_eq!(
            sent(&rx)[0]["params"]["input"],
            json!([{"type": "text", "text": "Show me", "text_elements": []}])
        );
    }

    /// The phone switches the model of a thread the island runs (#497),
    /// never a terminal's, through Codex's own thread settings.
    #[test]
    fn the_phone_switches_the_model_of_threads_the_island_runs() {
        let (mut s, rx) = joined();
        s.state
            .upsert_thread(&json!({"id": "t1", "status": {"type": "idle"}}));
        assert!(!s.runs_alone("t1"));
        assert!(
            !s.change_settings("t1", Some("gpt-5.5"), Some("high")),
            "a terminal's thread"
        );
        assert!(sent(&rx).is_empty());
        s.unseen.insert("t1".into());
        assert!(s.runs_alone("t1"));
        assert!(s.change_settings("t1", Some("gpt-5.5"), Some("high")));
        let messages = sent(&rx);
        assert_eq!(messages[0]["method"], "thread/settings/update");
        assert_eq!(
            messages[0]["params"],
            json!({"threadId": "t1", "model": "gpt-5.5", "effort": "high"})
        );
        assert!(s.change_settings("t1", None, Some("low")));
        assert_eq!(
            sent(&rx)[0]["params"],
            json!({"threadId": "t1", "effort": "low"})
        );
        assert!(
            !s.change_settings("t1", None, Some("no way")),
            "nothing to set"
        );
        assert!(
            !s.change_settings("t2", Some("gpt-5.5"), None),
            "no such thread"
        );
    }

    /// /mode's and /compact's calls hear back once (#497): None when Codex
    /// took it, its words when it refused, and a word when it went away.
    #[test]
    fn a_phone_calls_answer_comes_back_once() {
        let (s, rx) = joined();
        let shared = Arc::new(Mutex::new(s));
        let ask = |method: &str| {
            let (done, answer) = channel();
            shared
                .lock()
                .unwrap()
                .call(method, json!({"threadId": "t1"}), Waiting::Answered(done));
            let id = sent(&rx).last().unwrap()["id"].clone();
            (id, answer)
        };
        let (id, took) = ask("thread/compact/start");
        handle(&json!({"id": id, "result": {}}).to_string(), &shared);
        assert_eq!(took.recv().unwrap(), None);
        let (id, refused) = ask("thread/settings/update");
        handle(
            &json!({"id": id, "error": {"code": -32600, "message": "no such thread"}}).to_string(),
            &shared,
        );
        assert_eq!(refused.recv().unwrap().as_deref(), Some("no such thread"));
        // Codex went away before it answered: the wait ends, not with a yes.
        let (_, gone) = ask("thread/compact/start");
        shared.lock().unwrap().reset();
        assert!(gone.recv().unwrap().is_some());
        // Nothing waits any more: a late answer for it is no one's.
        assert!(shared.lock().unwrap().waiting.is_empty());
    }

    /// Only threads the island runs with no terminal take the hint (#497):
    /// one New session started, one Recent brought back, never one a
    /// terminal shows.
    #[test]
    fn the_threads_the_island_runs_take_the_hint() {
        let (mut s, rx) = joined();
        for id in ["tui", "bg"] {
            read_thread(
                &mut s,
                &rx,
                json!({"id": id, "cwd": "C:\\code", "status": {"type": "idle"}}),
            );
        }
        let prompt = json!([{"type": "text", "text": "go", "text_elements": []}]);
        let (done, started) = channel();
        s.call(
            "thread/start",
            json!({"cwd": "C:\\code"}),
            Waiting::Started(prompt.clone(), Vec::new(), None, done),
        );
        respond(
            &mut s,
            &sent(&rx),
            "thread/start",
            json!({"thread": {"id": "bg"}}),
        );
        assert_eq!(started.try_recv(), Ok(None));
        let (done, revived) = channel();
        s.call(
            "thread/resume",
            json!({"threadId": "old"}),
            Waiting::Revived(prompt, done),
        );
        respond(
            &mut s,
            &sent(&rx),
            "thread/resume",
            json!({"thread": {"id": "old", "cwd": "C:\\code", "status": {"type": "idle"}}}),
        );
        assert_eq!(revived.try_recv(), Ok(None));
        let _ = sent(&rx);
        let hint = crate::sessions::phone_hint::HINT;
        for (thread, told) in [("bg", true), ("old", true), ("tui", false)] {
            assert!(s.reply(thread, "and now?", &[], Some(hint)), "{thread}");
            let input = sent(&rx)[0]["params"]["input"].clone();
            assert_eq!(
                input.as_array().unwrap().len(),
                if told { 2 } else { 1 },
                "{thread}: {input}"
            );
        }
    }

    #[test]
    fn subagent_requests_are_answered_through_the_parents_row() {
        let (mut s, rx) = joined();
        let active = json!({"type": "active", "activeFlags": []});
        read_thread(
            &mut s,
            &rx,
            json!({"id": "t1", "cwd": "C:\\code\\app", "status": active}),
        );
        read_thread(
            &mut s,
            &rx,
            json!({"id": "c1", "cwd": "C:\\code\\app", "parentThreadId": "t1", "status": active}),
        );
        assert!(deliver(
            &mut s,
            json!({"id": 21, "method": "item/fileChange/requestApproval", "params": {"threadId": "c1"}})
        ));
        sent(&rx);
        assert!(
            !s.reply("t1", "go on", &[], None),
            "no reply while the row waits"
        );
        assert!(sent(&rx).is_empty());
        assert!(
            !s.answer(
                "t1",
                "codex:99",
                &Answer::Allow,
                None,
                None,
                Default::default()
            ),
            "an unknown id"
        );
        assert!(
            !s.answer(
                "t1",
                "codex:21",
                &Answer::Questions(HashMap::new()),
                None,
                None,
                Default::default()
            ),
            "an answer of another kind"
        );
        let (_, pending) = s.state.answerable("t1", "codex:21").unwrap();
        let p = super::super::state::permission(&pending);
        let revision = p.content.as_ref().unwrap().metadata(&p).revision;
        assert!(s.answer(
            "t1",
            "codex:21",
            &Answer::Allow,
            Some(&revision),
            None,
            Default::default()
        ));
        assert_eq!(
            sent(&rx),
            [json!({"id": 21, "result": {"decision": "accept"}})]
        );
        assert!(s.state.threads["c1"].pending.is_empty());
        assert!(
            !s.answer(
                "t1",
                "codex:21",
                &Answer::Allow,
                None,
                None,
                Default::default()
            ),
            "answered once"
        );
        assert!(
            s.reply("t1", "go on", &[], None),
            "the row takes replies again"
        );
        assert_eq!(methods(&sent(&rx)), ["thread/queue/add"]);
        s.connected = false;
        assert!(!s.reply("t1", "go on", &[], None), "not while disconnected");
    }

    #[test]
    fn a_later_request_is_answered_before_the_first() {
        // #269: the queue answers a row's requests in any order.
        let (mut s, rx) = joined();
        let active = json!({"type": "active", "activeFlags": []});
        read_thread(
            &mut s,
            &rx,
            json!({"id": "t1", "cwd": "/w/app", "status": active}),
        );
        for (id, command) in [(30, "ls"), (31, "pwd")] {
            assert!(deliver(
                &mut s,
                json!({"id": id, "method": "item/commandExecution/requestApproval",
                       "params": {"threadId": "t1", "command": command}})
            ));
        }
        sent(&rx);
        let (sessions, _) = s.state.snapshot(1e9, ContentPolicy::default());
        let row = sessions.iter().find(|r| r.id == "t1").unwrap();
        assert_eq!(row.permission.as_ref().unwrap().request_id, "codex:30");
        assert_eq!(
            row.later_asks
                .iter()
                .map(|p| p.request_id.as_str())
                .collect::<Vec<_>>(),
            ["codex:31"]
        );
        let (_, pending) = s.state.answerable("t1", "codex:31").unwrap();
        let p = super::super::state::permission(&pending);
        let revision = p.content.as_ref().unwrap().metadata(&p).revision;
        assert!(s.answer(
            "t1",
            "codex:31",
            &Answer::Allow,
            Some(&revision),
            None,
            Default::default()
        ));
        assert_eq!(
            sent(&rx),
            [json!({"id": 31, "result": {"decision": "accept"}})]
        );
        assert!(s.answer(
            "t1",
            "codex:30",
            &Answer::Deny,
            None,
            None,
            Default::default()
        ));
        assert_eq!(
            sent(&rx),
            [json!({"id": 30, "result": {"decision": "decline"}})]
        );
    }

    #[test]
    fn a_thread_starts_with_its_folder_and_model_only() {
        assert_eq!(
            thread_start_params("C:/w", Some("gpt-a")),
            json!({"cwd": "C:/w", "model": "gpt-a"})
        );
        assert_eq!(
            thread_start_params("C:/w", Some("")),
            json!({"cwd": "C:/w"})
        );
        assert_eq!(thread_start_params("C:/w", None), json!({"cwd": "C:/w"}));
    }

    #[test]
    fn a_new_threads_first_turn_carries_its_effort() {
        let input = json!([{"type": "text", "text": "go"}]);
        assert_eq!(
            first_turn_params("t1", &input, Some("ultra")),
            json!({"threadId": "t1", "input": input, "effort": "ultra"})
        );
        // The default sends none, nor anything that isn't a level.
        assert_eq!(
            first_turn_params("t1", &input, None),
            json!({"threadId": "t1", "input": input})
        );
        assert_eq!(
            first_turn_params("t1", &input, Some("a b")),
            json!({"threadId": "t1", "input": input})
        );
    }
    #[test]
    fn security_command_approval_boundary_rejects_bypasses_and_stale_inspection() {
        let (mut s, rx) = joined();
        read_thread(
            &mut s,
            &rx,
            json!({"id":"t1","cwd":"C:/code","status":{"type":"active","activeFlags":[]}}),
        );
        let command = format!(
            "{}\nprintf 'HIDDEN_SUFFIX_FIXTURE'",
            "# harmless\n".repeat(1000)
        );
        let request = json!({"id":224, "method":"item/commandExecution/requestApproval", "params":{"threadId":"t1","command":command}});
        assert!(deliver(&mut s, request.clone()));
        sent(&rx);
        assert!(!s.answer(
            "t1",
            "codex:224",
            &Answer::Allow,
            None,
            None,
            Default::default()
        ));
        assert!(!s.answer(
            "t1",
            "codex:224",
            &Answer::AllowForSession,
            None,
            None,
            Default::default()
        ));
        assert!(!s.answer(
            "t1",
            "codex:224",
            &Answer::Allow,
            None,
            Some("forged"),
            Default::default()
        ));
        let (_, pending) = s.state.answerable("t1", "codex:224").unwrap();
        let p = super::super::state::permission(&pending);
        let revision = p.content.as_ref().unwrap().metadata(&p).revision;
        let inspection = s.inspection.open("t1", &p, &revision).unwrap();
        assert_eq!(inspection.text, command);
        assert!(s.answer(
            "t1",
            "codex:224",
            &Answer::Allow,
            Some(&revision),
            Some(&inspection.token),
            Default::default()
        ));
        assert_eq!(
            sent(&rx),
            [json!({"id":224,"result":{"decision":"accept"}})]
        );
        assert!(!s.answer(
            "t1",
            "codex:224",
            &Answer::Allow,
            Some(&revision),
            Some(&inspection.token),
            Default::default()
        ));
        assert!(deliver(&mut s, request));
        assert!(!s.answer(
            "t1",
            "codex:224",
            &Answer::Allow,
            Some(&revision),
            Some(&inspection.token),
            Default::default()
        ));
        assert!(s.answer(
            "t1",
            "codex:224",
            &Answer::Deny,
            None,
            None,
            Default::default()
        ));
        sent(&rx);
        let short = json!({"id":225,"method":"item/commandExecution/requestApproval","params":{"threadId":"t1","command":"  echo 'ok'  "}});
        assert!(deliver(&mut s, short));
        let (_, pending) = s.state.answerable("t1", "codex:225").unwrap();
        let p = super::super::state::permission(&pending);
        let revision = p.content.as_ref().unwrap().metadata(&p).revision;
        assert!(s.answer(
            "t1",
            "codex:225",
            &Answer::AllowForSession,
            Some(&revision),
            None,
            Default::default()
        ));
        assert!(deliver(
            &mut s,
            json!({"id":226,"method":"item/commandExecution/requestApproval","params":{"threadId":"t1"}})
        ));
        assert!(!s.answer(
            "t1",
            "codex:226",
            &Answer::Allow,
            None,
            None,
            Default::default()
        ));
        assert!(s.answer(
            "t1",
            "codex:226",
            &Answer::Deny,
            None,
            None,
            Default::default()
        ));
    }
}

#[cfg(test)]
mod auto_mode_tests {
    use super::*;
    use serde_json::json;
    use std::sync::mpsc::channel;

    fn deliver(s: &mut Shared, message: Value) -> bool {
        handle_at(&message.to_string(), s, 1_000.0)
    }

    /// A `--yolo` session (#234): Codex says approvals are off when the island
    /// joins it, and an approval that still comes is accepted at once.
    #[test]
    fn approvals_of_a_session_with_approvals_off_go_through_at_once() {
        let (tx, rx) = channel();
        let mut s = Shared::new();
        s.outbox = Some(tx);
        s.connected = true;
        let id = "auto-t1";
        let active = json!({"type": "active", "activeFlags": []});
        let thread = json!({"id": id, "cwd": "C:\\code\\app", "status": active});
        deliver(
            &mut s,
            json!({"method": "thread/status/changed", "params": {"threadId": id, "status": active}}),
        );
        let reads: Vec<Value> = rx.try_iter().collect();
        let read = reads
            .iter()
            .find(|m| m["method"] == "thread/read")
            .expect("the thread is read");
        deliver(
            &mut s,
            json!({"id": read["id"], "result": {"thread": thread}}),
        );
        let joins: Vec<Value> = rx.try_iter().collect();
        let resume = joins
            .iter()
            .find(|m| m["method"] == "thread/resume")
            .expect("an active thread is joined");
        deliver(
            &mut s,
            json!({"id": resume["id"], "result": {"thread": thread, "approvalPolicy": "never",
                                                              "sandbox": {"type": "dangerFullAccess"}}}),
        );
        let _: Vec<Value> = rx.try_iter().collect();
        assert_eq!(
            s.state.threads[id].approval_policy.as_deref(),
            Some("never")
        );
        let (sessions, _) = s.state.snapshot(1_000.0, ContentPolicy { previews: false });
        assert!(
            sessions.iter().any(|x| x.id == id && x.auto_mode),
            "marked auto"
        );

        assert!(deliver(
            &mut s,
            json!({"id": 31, "method": "item/commandExecution/requestApproval",
                                        "params": {"threadId": id, "command": "rm -rf build"}})
        ));
        let answers: Vec<Value> = rx.try_iter().collect();
        assert!(
            answers.contains(&json!({"id": 31, "result": {"decision": "accept"}})),
            "{answers:?}"
        );
        assert!(s.state.pending(id).is_empty(), "no card waits");
        let listed = crate::sessions::auto_mode::LOG.entries(id);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].tool, "Command");
        assert_eq!(
            listed[0].reason,
            crate::sessions::auto_mode::Reason::AutoMode
        );

        // A question is never answered for the person.
        deliver(
            &mut s,
            json!({"id": 32, "method": "item/tool/requestUserInput", "params": {"threadId": id,
            "questions": [{"id": "q", "header": "Pick", "question": "Which?", "options": [{"label": "A", "description": "a"}]}]}}),
        );
        assert!(rx.try_iter().all(|m| m.get("id") != Some(&json!(32))));
        assert_eq!(
            s.state.pending(id).len(),
            1,
            "the question waits on the island"
        );

        // Back to asking: the next approval waits for the person.
        deliver(
            &mut s,
            json!({"method": "thread/settings/updated", "params": {"threadId": id,
            "threadSettings": {"approvalPolicy": "on-request"}}}),
        );
        deliver(
            &mut s,
            json!({"id": 33, "method": "item/commandExecution/requestApproval",
                               "params": {"threadId": id, "command": "ls"}}),
        );
        assert!(rx.try_iter().all(|m| m.get("id") != Some(&json!(33))));
        assert_eq!(s.state.pending(id).len(), 2);
        assert_eq!(crate::sessions::auto_mode::LOG.entries(id).len(), 1);
    }
}
